using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using Aside.Core;
using Windows.ApplicationModel.DataTransfer;
using Windows.Data.Pdf;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;

namespace Aside.Files;

/// <summary>Reads files and images with the decoders of Windows.</summary>
internal static class AttachmentReader
{
    /// <summary>Claude's own limit for the longest side. It would scale down anything larger.</summary>
    private const double LongestSide = 2576;
    /// <summary>The strictest limit for one image is 5 MB as base64, which adds a third.</summary>
    private const int ImageSizeLimit = 3_750_000;
    private const int WrongPassword = unchecked((int)0x8007052B);

    /// <summary>False if the clipboard should be pasted as text. Office copies text together with a picture of it.</summary>
    public static bool HasFiles(DataPackageView data) =>
        data.Contains(StandardDataFormats.StorageItems)
        || data.Contains(StandardDataFormats.Bitmap) && !data.Contains(StandardDataFormats.Text);

    /// <summary>One function for each file, so one that cannot be read does not stop the others.</summary>
    public static async Task<IEnumerable<Func<Task<Attachment>>>> Open(DataPackageView data)
    {
        if (data.Contains(StandardDataFormats.StorageItems))
            return (await data.GetStorageItemsAsync()).Select<IStorageItem, Func<Task<Attachment>>>(item => () => Read(item));
        var bitmap = await data.GetBitmapAsync();
        return Enumerable.Repeat(async () =>
        {
            using var stream = await bitmap.OpenReadAsync();
            return await ReadImage(null, stream);
        }, 1);
    }

    public static async Task<Attachment> Read(string path) => await Read(await StorageFile.GetFileFromPathAsync(path));

    private static async Task<Attachment> Read(IStorageItem item)
    {
        if (item is not StorageFile file || Attachment.KindOf(file.Name) is not { } kind) throw Attachment.Unsupported(item.Name);
        var name = Attachment.Shorten(file.Name);
        try
        {
            if ((await file.GetBasicPropertiesAsync()).Size > Attachment.SizeLimit) throw new Refusal($"{name} is too big. The limit is 10 MB.");
            var data = (await FileIO.ReadBufferAsync(file)).ToArray();
            if (kind == Attachment.Kind.Text) return Attachment.FromText(file.Name, data);
            using var stream = new MemoryStream(data).AsRandomAccessStream();
            if (kind == Attachment.Kind.Image) return await ReadImage(file.Name, stream);
            return Attachment.FromPdf(file.Name, data, (int)(await PdfDocument.LoadFromStreamAsync(stream)).PageCount);
        }
        catch (Exception error) when (error.HResult == WrongPassword)
        {
            throw new Refusal($"{name} is protected with a password. Add a copy without one.");
        }
        catch (Exception error) when (error is not Refusal)
        {
            // Windows reports a damaged file in many ways.
            throw new Refusal($"{name} can't be read.");
        }
    }

    private static async Task<Attachment> ReadImage(string? name, IRandomAccessStream stream)
    {
        var decoder = await BitmapDecoder.CreateAsync(stream);
        // Turns photos the right way up.
        using var bitmap = await decoder.GetSoftwareBitmapAsync(
            BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, new BitmapTransform(),
            ExifOrientationMode.RespectExifOrientation, ColorManagementMode.ColorManageToSRgb);
        return await FromBitmap(name, bitmap);
    }

    /// <summary>Makes the image small enough to send. It also loses what a photo says about its place.</summary>
    public static async Task<Attachment> FromBitmap(string? name, SoftwareBitmap bitmap)
    {
        var png = await Encode(bitmap, BitmapEncoder.PngEncoderId, []);
        if (png.Length <= ImageSizeLimit) return Attachment.FromImage(name, png, "image/png");
        foreach (var quality in new[] { 0.8f, 0.3f })
        {
            var jpeg = await Encode(bitmap, BitmapEncoder.JpegEncoderId,
                new BitmapPropertySet { ["ImageQuality"] = new BitmapTypedValue(quality, Windows.Foundation.PropertyType.Single) });
            if (jpeg.Length <= ImageSizeLimit) return Attachment.FromImage(name, jpeg, "image/jpeg");
        }
        throw new Refusal("The image is too big.");
    }

    private static async Task<byte[]> Encode(SoftwareBitmap bitmap, Guid format, BitmapPropertySet options)
    {
        using var stream = new InMemoryRandomAccessStream();
        var encoder = await BitmapEncoder.CreateAsync(format, stream, options);
        encoder.SetSoftwareBitmap(bitmap);
        var scale = Math.Min(1, LongestSide / Math.Max(bitmap.PixelWidth, bitmap.PixelHeight));
        if (scale < 1)
        {
            encoder.BitmapTransform.ScaledWidth = (uint)Math.Max(1, bitmap.PixelWidth * scale);
            encoder.BitmapTransform.ScaledHeight = (uint)Math.Max(1, bitmap.PixelHeight * scale);
            encoder.BitmapTransform.InterpolationMode = BitmapInterpolationMode.Fant;
        }
        await encoder.FlushAsync();
        var data = new byte[stream.Size];
        await stream.ReadAsync(data.AsBuffer(), (uint)data.Length, InputStreamOptions.None);
        return data;
    }
}

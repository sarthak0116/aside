using System.Text;
using System.Text.Json.Nodes;

namespace Aside.Core;

/// <summary>Why a file was not added, in words for the user.</summary>
public sealed class Refusal(string reason) : Exception(reason);

/// <summary>
/// A file or image the user added, to ask about. Aside reads it once and keeps it in memory only.
/// claude receives the contents, never the path.
/// </summary>
public sealed class Attachment
{
    public const int CountLimit = 5;
    public const int SizeLimit = 10_000_000;
    /// <summary>For all files of one question together.</summary>
    public const int CharacterLimit = 100_000;
    /// <summary>For all files of one question together. It is Anthropic's limit for models with a small context window.</summary>
    public const int PageLimit = 100;

    public enum Kind { Image, Pdf, Text }

    private readonly JsonObject source;

    /// <summary>Null for a pasted image or a screenshot, which has no file.</summary>
    public string? Name { get; }
    public Kind Type { get; }
    /// <summary>What an image looks like, and otherwise null.</summary>
    public byte[]? Image { get; }
    /// <summary>What a text file says, and otherwise null.</summary>
    internal string? Text { get; }
    /// <summary>The page count of a PDF, or the size of any other file.</summary>
    public string Detail { get; }
    public int PageCount { get; }

    private Attachment(Kind type, string? name, string detail, JsonObject source, byte[]? image = null, string? text = null, int pageCount = 0) =>
        (Type, Name, Detail, this.source, Image, Text, PageCount) = (type, name, detail, source, image, text, pageCount);

    public static Attachment FromImage(string? name, byte[] data, string mediaType) =>
        new(Kind.Image, name, SizeOf(data.Length), Base64(data, mediaType), image: data);

    public static Attachment FromPdf(string name, byte[] data, int pageCount) =>
        new(Kind.Pdf, name, pageCount == 1 ? "1 page" : $"{pageCount} pages", Base64(data, "application/pdf"), pageCount: pageCount);

    public static Attachment FromText(string name, byte[] data)
    {
        string text;
        try
        {
            // The start of the file tells if it is UTF-16, which older tools of Windows write.
            using var reader = new StreamReader(new MemoryStream(data), new UTF8Encoding(false, throwOnInvalidBytes: true));
            text = reader.ReadToEnd();
        }
        catch (DecoderFallbackException) { throw Unsupported(name); }
        if (text.Contains('\0')) throw Unsupported(name);
        if (string.IsNullOrWhiteSpace(text)) throw new Refusal($"{Shorten(name)} is empty.");
        var source = new JsonObject { ["type"] = "text", ["media_type"] = "text/plain", ["data"] = text };
        return new(Kind.Text, name, SizeOf(data.Length), source, text: text);
    }

    public string ShortName => Name is null ? "The image" : Shorten(Name);

    /// <summary>The attachment in the format of the Messages API.</summary>
    internal JsonObject Block()
    {
        var block = new JsonObject { ["type"] = Type == Kind.Image ? "image" : "document", ["source"] = source.DeepClone() };
        if (Type != Kind.Image) block["title"] = Name;
        return block;
    }

    /// <summary>Null if the type cannot be added. Many kinds of source code have no known type, so reading the file tells.</summary>
    public static Kind? KindOf(string file) => Path.GetExtension(file).ToLowerInvariant() switch
    {
        ".png" or ".jpg" or ".jpeg" or ".jfif" or ".gif" or ".bmp" or ".webp" or ".heic" or ".heif" or ".avif" or ".tif" or ".tiff" or ".ico" => Kind.Image,
        ".pdf" => Kind.Pdf,
        // Rich text is full of formatting codes.
        ".rtf" => null,
        _ => Kind.Text,
    };

    public static Refusal Unsupported(string name) => new($"{Shorten(name)} can't be added. Choose an image, a PDF or a text file.");

    /// <summary>Keeps the start and the end, which has the file type.</summary>
    public static string Shorten(string name) => name.Length > 24 ? $"{name[..12]}…{name[^10..]}" : name;

    private static string SizeOf(int bytes) => bytes switch
    {
        < 1000 => $"{bytes} bytes",
        < 1_000_000 => $"{bytes / 1000.0:0} KB",
        _ => $"{bytes / 1_000_000.0:0.0} MB",
    };

    private static JsonObject Base64(byte[] data, string mediaType) =>
        new() { ["type"] = "base64", ["media_type"] = mediaType, ["data"] = Convert.ToBase64String(data) };
}

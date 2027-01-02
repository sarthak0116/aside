using System.Runtime.InteropServices.WindowsRuntime;
using Aside.Core;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace Aside.Box;

/// <summary>The files of a question, three in a row.</summary>
internal sealed partial class AttachmentsView : StackPanel
{
    private readonly Action<Attachment>? onRemove;
    private IReadOnlyList<Attachment> shown = [];

    /// <param name="onRemove">Null after sending.</param>
    public AttachmentsView(Action<Attachment>? onRemove = null)
    {
        this.onRemove = onRemove;
        Spacing = 4;
        Visibility = Visibility.Collapsed;
    }

    public void Show(IReadOnlyList<Attachment> attachments)
    {
        if (shown.SequenceEqual(attachments)) return;
        shown = attachments.ToArray();
        Children.Clear();
        foreach (var files in shown.Chunk(3))
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4, HorizontalAlignment = HorizontalAlignment };
            foreach (var file in files) row.Children.Add(Make(file));
            Children.Add(row);
        }
        Visibility = shown.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private Border Make(Attachment file)
    {
        var name = file.Name ?? "Image";
        var text = new StackPanel
        {
            VerticalAlignment = VerticalAlignment.Center,
            Children =
            {
                new TextBlock { Text = Attachment.Shorten(name), TextTrimming = TextTrimming.CharacterEllipsis, FontSize = 12 },
                new TextBlock { Text = file.Detail, Style = Look.Secondary, FontSize = 12 },
            },
        };
        var content = new Grid
        {
            ColumnSpacing = 8, Padding = new Thickness(7, 0, onRemove is null ? 11 : 3, 0),
            ColumnDefinitions = { new ColumnDefinition { Width = GridLength.Auto }, new ColumnDefinition(), new ColumnDefinition { Width = GridLength.Auto } },
            Children = { MakePicture(file), text },
        };
        Grid.SetColumn(text, 1);
        if (onRemove is not null)
        {
            var remove = Look.IconButton("\uE711", $"Remove {name}");
            ((FontIcon)remove.Content).FontSize = 12;
            remove.Click += (_, _) => onRemove(file);
            Grid.SetColumn(remove, 2);
            content.Children.Add(remove);
        }
        var chip = new Border { Style = Look.Card, Height = 48, MaxWidth = 196, Child = content };
        AutomationProperties.SetName(chip, $"Attached file: {name}, {file.Detail}");
        ToolTipService.SetToolTip(chip, name);
        return chip;
    }

    private static FrameworkElement MakePicture(Attachment file)
    {
        if (file.Image is null) return new FontIcon { Glyph = file.Type == Attachment.Kind.Pdf ? "\uEA90" : "\uE8A5", FontSize = 20, Width = 32 };
        var picture = new BitmapImage { DecodePixelHeight = 32, DecodePixelType = DecodePixelType.Logical };
        _ = picture.SetSourceAsync(new MemoryStream(file.Image).AsRandomAccessStream());
        return new Border
        {
            Width = 32, Height = 32, CornerRadius = new CornerRadius(4),
            Background = new ImageBrush { ImageSource = picture, Stretch = Stretch.UniformToFill },
        };
    }
}

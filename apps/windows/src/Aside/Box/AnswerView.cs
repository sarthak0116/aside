using Aside.Core;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;

namespace Aside.Box;

/// <summary>A formatted answer. While it is being written, only the blocks that changed are made again.</summary>
internal sealed partial class AnswerView : StackPanel
{
    private static readonly FontFamily CodeFont = new("Cascadia Code, Cascadia Mono, Consolas");
    private IReadOnlyList<AnswerBlock> blocks = [];

    public AnswerView() => Spacing = 12;

    public void Show(string answer)
    {
        var old = blocks;
        blocks = AnswerBlock.Parse(answer);
        var same = old.Zip(blocks).TakeWhile(pair => pair.First == pair.Second).Count();
        while (Children.Count > same) Children.RemoveAt(Children.Count - 1);
        foreach (var block in blocks.Skip(same)) Children.Add(Make(block));
    }

    private static FrameworkElement Make(AnswerBlock block) => block switch
    {
        AnswerBlock.Code code => MakeCode(code),
        AnswerBlock.Item item => MakeItem(item),
        AnswerBlock.Paragraph paragraph => MakeText(paragraph.Text),
        _ => throw new InvalidOperationException(),
    };

    private static RichTextBlock MakeText(string text)
    {
        var paragraph = new Paragraph();
        foreach (var span in TextSpan.Parse(text))
        {
            var run = new Run { Text = span.Text };
            if (span.IsBold) run.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold;
            if (span.IsItalic) run.FontStyle = Windows.UI.Text.FontStyle.Italic;
            if (span.IsCode) run.FontFamily = CodeFont;
            if (span.Link is null)
            {
                paragraph.Inlines.Add(run);
                continue;
            }
            var link = new Hyperlink { NavigateUri = span.Link };
            link.Inlines.Add(run);
            paragraph.Inlines.Add(link);
        }
        var view = new RichTextBlock { TextWrapping = TextWrapping.Wrap };
        view.Blocks.Add(paragraph);
        return view;
    }

    /// <summary>Lines that wrap stay to the right of the bullet or number.</summary>
    private static Grid MakeItem(AnswerBlock.Item item)
    {
        var grid = new Grid
        {
            ColumnSpacing = 8, Margin = new Thickness(item.Level * 20, 0, 0, 0),
            ColumnDefinitions = { new ColumnDefinition { Width = GridLength.Auto, MinWidth = 12 }, new ColumnDefinition() },
        };
        var text = MakeText(item.Text);
        Grid.SetColumn(text, 1);
        grid.Children.Add(new TextBlock { Text = item.Marker });
        grid.Children.Add(text);
        return grid;
    }

    private static Border MakeCode(AnswerBlock.Code code)
    {
        var copy = Look.IconButton("\uE8C8", "Copy");
        copy.HorizontalAlignment = HorizontalAlignment.Right;
        copy.Click += (_, _) => Copy(code.Text, copy);
        var header = new Grid
        {
            Height = 40, Padding = new Thickness(16, 0, 4, 0),
            Children =
            {
                new TextBlock { Text = code.Language, Style = Look.Secondary, FontSize = 12, VerticalAlignment = VerticalAlignment.Center },
                copy,
            },
        };
        var text = new ScrollViewer
        {
            HorizontalScrollMode = ScrollMode.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollMode = ScrollMode.Disabled, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Content = new TextBlock { Text = code.Text, FontFamily = CodeFont, IsTextSelectionEnabled = true, Margin = new Thickness(16, 0, 16, 12) },
        };
        return new Border { Style = Look.Card, Child = new StackPanel { Children = { header, text } } };
    }

    private static void Copy(string text, Button button)
    {
        var package = new DataPackage();
        package.SetText(text);
        Clipboard.SetContent(package);

        var icon = (FontIcon)button.Content;
        icon.Glyph = "\uE8FB";
        var timer = button.DispatcherQueue.CreateTimer();
        timer.Interval = TimeSpan.FromSeconds(1.5);
        timer.IsRepeating = false;
        timer.Tick += (_, _) => icon.Glyph = "\uE8C8";
        timer.Start();
    }
}

using System.Text.RegularExpressions;

namespace Aside.Core;

/// <summary>A piece of an answer.</summary>
public abstract partial record AnswerBlock
{
    public sealed record Paragraph(string Text) : AnswerBlock;
    /// <param name="Level">How deep the item is in the list, from 0.</param>
    /// <param name="Marker">A bullet or a number such as "1."</param>
    public sealed record Item(int Level, string Marker, string Text) : AnswerBlock;
    public sealed record Code(string Language, string Text) : AnswerBlock;

    /// <summary>Splits Markdown. A fence that is still open counts as code, so code looks right while it is being written.</summary>
    public static IReadOnlyList<AnswerBlock> Parse(string markdown)
    {
        var blocks = new List<AnswerBlock>();
        var lines = new List<string>();
        string? language = null;
        // Code inside a list item is indented like the item. That is not part of it.
        var fenceIndent = 0;

        void FinishParagraph()
        {
            if (lines.Count > 0) blocks.Add(new Paragraph(string.Join("\n", lines)));
            lines.Clear();
        }

        foreach (var line in markdown.ReplaceLineEndings("\n").Split('\n'))
        {
            var trimmed = line.Trim();
            var indent = line.Length - line.TrimStart(' ').Length;
            if (trimmed.StartsWith("```", StringComparison.Ordinal))
            {
                if (language is null)
                {
                    FinishParagraph();
                    language = trimmed.TrimStart('`');
                    fenceIndent = indent;
                }
                else
                {
                    blocks.Add(new Code(language, string.Join("\n", lines)));
                    lines.Clear();
                    language = null;
                }
            }
            else if (language is not null)
            {
                lines.Add(line[Math.Min(fenceIndent, indent)..]);
            }
            else if (trimmed.Length == 0)
            {
                FinishParagraph();
            }
            else if (ListItem().Match(line) is { Success: true } item)
            {
                FinishParagraph();
                var marker = item.Groups[1].Value;
                blocks.Add(new Item(indent / 2, char.IsDigit(marker[0]) ? marker : "•", item.Groups[2].Value));
            }
            else if (indent > 0 && lines.Count == 0 && blocks.LastOrDefault() is Item last)
            {
                // An indented line still belongs to the item above it.
                blocks[^1] = last with { Text = last.Text + "\n" + trimmed };
            }
            else
            {
                lines.Add(trimmed);
            }
        }
        if (language is not null) blocks.Add(new Code(language, string.Join("\n", lines)));
        else FinishParagraph();
        return blocks;
    }

    [GeneratedRegex(@"^\s*([-*+]|\d{1,3}[.)])\s+(.*)$")]
    private static partial Regex ListItem();
}

/// <summary>Text within a line that has one look.</summary>
public sealed partial record TextSpan(string Text, bool IsBold = false, bool IsItalic = false, bool IsCode = false, Uri? Link = null)
{
    /// <summary>Formats headings, bold, italic, code and links. Symbols without a partner stay as they are.</summary>
    public static IReadOnlyList<TextSpan> Parse(string text)
    {
        var spans = new List<TextSpan>();
        foreach (var (index, line) in text.Split('\n').Index())
        {
            if (index > 0) spans.Add(new TextSpan("\n"));
            var heading = Heading().Match(line);
            Add(spans, line[heading.Length..], new TextSpan("", IsBold: heading.Success));
        }
        return spans;
    }

    private static void Add(List<TextSpan> spans, string text, TextSpan look)
    {
        var end = 0;
        foreach (Match match in Inline().Matches(text))
        {
            if (match.Index > end) spans.Add(look with { Text = text[end..match.Index] });
            end = match.Index + match.Length;
            if (match.Groups["code"] is { Success: true } code) spans.Add(look with { Text = code.Value, IsCode = true });
            else if (match.Groups["bold"] is { Success: true } bold) Add(spans, bold.Value, look with { IsBold = true });
            else if (match.Groups["italic"] is { Success: true } italic) Add(spans, italic.Value, look with { IsItalic = true });
            // An answer can contain any link. Only open web pages.
            else if (Uri.TryCreate(match.Groups["url"].Value, UriKind.Absolute, out var link) && link.Scheme is "http" or "https")
                spans.Add(look with { Text = match.Groups["label"].Value, Link = link });
            else spans.Add(look with { Text = match.Value });
        }
        if (end < text.Length) spans.Add(look with { Text = text[end..] });
    }

    [GeneratedRegex(@"^#{1,6} +")]
    private static partial Regex Heading();

    [GeneratedRegex(@"`(?<code>[^`]+)`|\*\*(?<bold>(?=\S).+?(?<=\S))\*\*|(?<![\w*])\*(?<italic>(?=[^\s*]).+?(?<=[^\s*]))\*(?![\w*])|\[(?<label>[^\]]+)\]\((?<url>[^)\s]+)\)")]
    private static partial Regex Inline();
}

using Aside.Core;

namespace Aside.Core.Tests;

public class AnswerBlockTests
{
    [Fact]
    public void SplitsParagraphsListsAndCode() => Assert.Equal(
        [
            new AnswerBlock.Paragraph("One\ntwo"),
            new AnswerBlock.Item(0, "•", "a\nstill a"),
            new AnswerBlock.Item(1, "2.", "b"),
            new AnswerBlock.Code("csharp", "if (x)\n    y();\n\nz"),
            new AnswerBlock.Paragraph("End"),
        ],
        AnswerBlock.Parse("One\r\ntwo\n\n- a\n  still a\n  2. b\n  ```csharp\n  if (x)\n      y();\n\n  z\n  ```\nEnd\n"));

    [Fact]
    public void ShowsUnfinishedCodeAsCode() =>
        Assert.Equal([new AnswerBlock.Code("", "x = 1")], AnswerBlock.Parse("```\nx = 1"));

    [Fact]
    public void FormatsText() => Assert.Equal(
        [
            new TextSpan("Title", IsBold: true), new TextSpan("\n"),
            new TextSpan("a "), new TextSpan("b ", IsBold: true), new TextSpan("c", IsBold: true, IsCode: true), new TextSpan(" "),
            new TextSpan("d", IsItalic: true), new TextSpan(" "), new TextSpan("e", Link: new Uri("https://example.com/")),
        ],
        TextSpan.Parse("## Title\na **b `c`** *d* [e](https://example.com/)"));

    [Theory]
    [InlineData("2 * 3 * 4")]
    [InlineData("a*b*c")]
    [InlineData("**not closed")]
    [InlineData("[file](file:///C:/Windows/System32/calc.exe)")]
    [InlineData("[script](javascript:alert)")]
    public void LeavesOtherTextAlone(string text) => Assert.Equal(text, string.Concat(TextSpan.Parse(text).Select(span => span.Text)));

    [Fact]
    public void OpensOnlyWebPages() => Assert.All(TextSpan.Parse("[a](file:///C:/x.exe) [b](ms-settings:)"), span => Assert.Null(span.Link));
}

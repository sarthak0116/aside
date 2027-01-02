using System.Text;
using Aside.Core;

namespace Aside.Core.Tests;

public sealed class AttachmentTests
{
    [Fact]
    public void ReadsTextInTheEncodingsOfWindows()
    {
        foreach (var encoding in new Encoding[] { new UTF8Encoding(false), new UTF8Encoding(true), Encoding.Unicode, Encoding.BigEndianUnicode })
            Assert.Equal("héllo", Attachment.FromText("a.txt", [.. encoding.GetPreamble(), .. encoding.GetBytes("héllo")]).Text);
    }

    [Theory]
    [InlineData(new byte[] { 0xFF, 0x41 }, "a.docx can't be added. Choose an image, a PDF or a text file.")]
    [InlineData(new byte[] { 0x41, 0 }, "a.docx can't be added. Choose an image, a PDF or a text file.")]
    [InlineData(new byte[] { 0x20, 0x0A }, "a.docx is empty.")]
    public void SaysWhyAFileIsRefused(byte[] data, string reason) =>
        Assert.Equal(reason, Assert.Throws<Refusal>(() => Attachment.FromText("a.docx", data)).Message);

    [Theory]
    [InlineData("a.PNG", Attachment.Kind.Image)]
    [InlineData("a.pdf", Attachment.Kind.Pdf)]
    [InlineData(".gitignore", Attachment.Kind.Text)]
    [InlineData("a.rtf", null)]
    public void KnowsTheKind(string file, Attachment.Kind? kind) => Assert.Equal(kind, Attachment.KindOf(file));

    [Fact]
    public void ShortensLongNames() => Assert.Equal("aaaaaaaaaaaa…aaaaaa.txt", Attachment.Shorten(new string('a', 40) + ".txt"));
}

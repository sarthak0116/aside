using System.Collections.Concurrent;
using Aside.Core;

namespace Aside.Core.Tests;

public sealed class ChatTests : IDisposable
{
    private readonly BlockingCollection<Action> queue = [];
    private readonly Chat chat;

    public ChatTests() => chat = new Chat(queue.Add, () => ClaudeLocator.Find([AppContext.BaseDirectory]));

    public void Dispose() => chat.Quit();

    /// <summary>Runs what the chat posts, on this thread, until the condition is true.</summary>
    private void WaitFor(Func<bool> condition)
    {
        var deadline = DateTime.UtcNow.AddSeconds(20);
        while (!condition())
        {
            Assert.True(DateTime.UtcNow < deadline, "It took too long.");
            if (queue.TryTake(out var action, 100)) action();
        }
    }

    private Turn Ask(string question)
    {
        chat.Send(question);
        WaitFor(() => !chat.IsAnswering);
        return chat.Turns[^1];
    }

    [Fact]
    public void AnswersAndTakesFollowUps()
    {
        chat.Send("  capital of australia? ");
        Assert.True(chat.IsAnswering);
        WaitFor(() => !chat.IsAnswering);
        Ask("again");
        Assert.Equal(["capital of australia?", "again"], chat.Turns.Select(turn => turn.Question));
        Assert.Equal(["Canberra", "Canberra"], chat.Turns.Select(turn => turn.Answer));
    }

    [Fact]
    public void KeepsSpecialCharacters() => Assert.Equal("echo \"é\" 日本 x² & %PATH%\nline", Ask("echo \"é\" 日本 x² & %PATH%\nline").Answer);

    [Fact]
    public void IgnoresEmptyQuestionsAndQuestionsDuringAnAnswer()
    {
        chat.Send("  \n");
        Assert.Empty(chat.Turns);
        chat.Send("hang");
        chat.Send("another");
        Assert.Single(chat.Turns);
    }

    [Fact]
    public void StopsAndIgnoresWhatComesLate()
    {
        chat.Send("hang");
        WaitFor(() => chat.Turns[0].Answer == "partial");
        chat.Stop();
        Assert.False(chat.IsAnswering);
        Assert.True(chat.Turns[0].WasStopped);
        Assert.Equal("Canberra", Ask("capital of australia?").Answer);
        Assert.Equal("partial", chat.Turns[0].Answer);
    }

    [Fact]
    public void ShowsWhatClaudeIsDoing()
    {
        chat.Send("only search");
        WaitFor(() => chat.Activity == Activity.Searching);
        chat.Stop();
        Assert.Equal(Activity.None, chat.Activity);
        Assert.Equal("found", Ask("search").Answer);
    }

    [Fact]
    public void ExplainsProblems()
    {
        Assert.IsType<Problem.LoggedOut>(Ask("logout").Problem);
        Assert.Equal(new Problem.LimitReached(DateTimeOffset.FromUnixTimeSeconds(1_800_000_000)), Ask("limit").Problem);
        Assert.IsType<Problem.Offline>(Ask("offline").Problem);
        Assert.Equal(new Problem.Other("Claude stopped unexpectedly.\nthe reason"), Ask("crash").Problem);
    }

    [Fact]
    public void SaysWhenClaudeIsNotInstalled()
    {
        var chat = new Chat(queue.Add, () => null);
        chat.Send("hello");
        Assert.False(chat.IsAnswering);
        Assert.IsType<Problem.NotInstalled>(chat.Turns[0].Problem);
    }

    [Fact]
    public void RemindsANewProcessOfTheChat()
    {
        Ask("capital of australia?");
        Ask("crash");
        Assert.Equal("reminded", Ask("and now?").Answer);
    }

    [Fact]
    public void RetryReplacesTheLastAnswer()
    {
        Ask("capital of australia?");
        chat.Retry();
        WaitFor(() => !chat.IsAnswering);
        Assert.Equal("Canberra", Assert.Single(chat.Turns).Answer);
    }

    [Fact]
    public void NewChatForgetsTheOldOne()
    {
        Ask("capital of australia?");
        chat.StartNewChat();
        Assert.Empty(chat.Turns);
        Assert.Equal("Canberra", Ask("capital of australia?").Answer);
    }

    [Fact]
    public void SendsFilesWithTheQuestionAndAgainWithRetry()
    {
        chat.Add(Attachment.FromText("a.cs", "class A;"u8.ToArray()));
        chat.Add(Attachment.FromImage(null, [1], "image/png"));
        Assert.Equal("document a.cs text/plain, image  image/png", Ask("which files").Answer);
        Assert.Empty(chat.Attachments);
        chat.Retry();
        WaitFor(() => !chat.IsAnswering);
        Assert.Equal("document a.cs text/plain, image  image/png", chat.Turns[0].Answer);
        Assert.Equal("", Ask("which files").Answer);
    }

    [Fact]
    public void RefusesFilesThatDoNotFit()
    {
        static string ReasonOf(Action add) => Assert.Throws<Refusal>(add).Message;
        Attachment big = Attachment.FromText("big.txt", [.. Enumerable.Repeat((byte)'a', 60_000)]);
        chat.Add(big);
        Assert.Equal($"big.txt doesn't fit. All files together can have up to {100_000:N0} characters.", ReasonOf(() => chat.Add(big)));
        chat.Add(Attachment.FromPdf("a.pdf", [1], 60));
        Assert.Equal("a.pdf doesn't fit. All files together can have up to 100 pages.", ReasonOf(() => chat.Add(Attachment.FromPdf("a.pdf", [1], 41))));
        foreach (var _ in Enumerable.Range(0, 3)) chat.Add(Attachment.FromImage(null, [1], "image/png"));
        Assert.Equal("Only 5 files fit in one question.", ReasonOf(() => chat.Add(Attachment.FromImage(null, [1], "image/png"))));
        chat.Remove(big);
        Assert.Equal(4, chat.Attachments.Count);
        chat.StartNewChat();
        Assert.Empty(chat.Attachments);
    }

    [Fact]
    public void ReminderHasTextFilesAndNamesTheOthers()
    {
        var turn = new Turn("what?", [Attachment.FromText("a.txt", "inside"u8.ToArray()), Attachment.FromImage(null, [1], "image/png")]) { Answer = "that" };
        Assert.Contains(
            "Me: (I sent this with files that are no longer available: an image.) I added the file a.txt:\n\n<file>\ninside\n</file>\n\nwhat?\n\nYou: that",
            Chat.Reminder([turn]));
        Assert.Contains("no longer available: a.txt, an image.) what?", Chat.Reminder([turn], limit: 110));
    }

    [Fact]
    public void ChangesTheModelDuringAChat()
    {
        Assert.Equal("sonnet", Ask("which model").Answer);
        chat.Model = ClaudeModel.Haiku;
        Assert.Equal("haiku", Ask("which model").Answer);
        chat.StartNewChat();
        Assert.Equal("haiku", Ask("which model").Answer);
        Assert.Equal("Opus 5.6", chat.NameOf(ClaudeModel.Opus));
        Assert.Equal("Haiku", chat.NameOf(ClaudeModel.Haiku));
    }

    [Theory]
    [InlineData("open page", "deny")]
    [InlineData("open page example.com/b", "deny")]
    [InlineData("open page (see example.com/a).", "allow")]
    [InlineData("open page https://example.com/a", "allow")]
    public void OpensOnlyPagesTheUserWrote(string question, string decision) => Assert.Equal(decision, Ask(question).Answer);

    [Fact]
    public void TellsTheTimeInEnglish()
    {
        var zone = TimeZoneInfo.CreateCustomTimeZone("Asia/Kolkata", TimeSpan.FromHours(5.5), null, null);
        Assert.Equal(
            "(Sent by Aside: it is Saturday, January 2, 2027 at 12:30 AM, time zone Asia/Kolkata.)\n\n",
            Chat.Clock(new DateTimeOffset(2027, 1, 1, 19, 0, 0, TimeSpan.Zero), zone));
    }

    [Fact]
    public void ReminderKeepsTheNewestAnswers()
    {
        Turn[] turns = [new("old") { Answer = "a" }, new("failed"), new("new") { Answer = "b" }];
        Assert.Contains("Me: old\n\nYou: a\n\nMe: new\n\nYou: b", Chat.Reminder(turns));
        Assert.DoesNotContain("failed", Chat.Reminder(turns));
        Assert.DoesNotContain("old", Chat.Reminder(turns, limit: 20));
        Assert.Equal("", Chat.Reminder(turns, limit: 1));
    }
}

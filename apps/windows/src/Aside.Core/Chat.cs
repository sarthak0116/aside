using System.Globalization;
using System.Text.RegularExpressions;

namespace Aside.Core;

public abstract record Problem
{
    public sealed record NotInstalled : Problem;
    public sealed record LoggedOut : Problem;
    public sealed record Offline : Problem;
    public sealed record LimitReached(DateTimeOffset? ResetsAt) : Problem;
    public sealed record Other(string Message) : Problem;
}

public sealed class Turn(string question, IReadOnlyList<Attachment>? attachments = null)
{
    public string Question { get; } = question;
    public IReadOnlyList<Attachment> Attachments { get; } = attachments ?? [];
    public string Answer { get; internal set; } = "";
    public Problem? Problem { get; internal set; }
    public bool WasStopped { get; internal set; }
}

/// <summary>What Claude is doing instead of writing.</summary>
public enum Activity { None, Searching, Reading }

/// <summary>The chat shown in the box. Use it from one thread, the one that <c>post</c> runs its actions on.</summary>
public sealed partial class Chat(Action<Action> post, Func<string?>? findClaude = null)
{
    private readonly List<Turn> turns = [];
    private readonly List<Attachment> attachments = [];
    private readonly Func<string?> findClaude = findClaude ?? (() => ClaudeLocator.Find());
    /// <summary>The links the user wrote since Aside started.</summary>
    private readonly HashSet<string> userLinks = [];
    private IReadOnlyDictionary<ClaudeModel, string> modelNames = new Dictionary<ClaudeModel, string>();
    private ClaudeProcess? process;
    /// <summary>Questions claude has not finished yet. A stopped question counts until claude confirms it.</summary>
    private int unfinished;
    /// <summary>True when claude was restarted during a chat, so it does not know the earlier turns.</summary>
    private bool needsReminder;

    /// <summary>Something that the box shows is different now.</summary>
    public event Action? Changed;

    public IReadOnlyList<Turn> Turns => turns;
    /// <summary>These go with the next question.</summary>
    public IReadOnlyList<Attachment> Attachments => attachments;
    public bool IsAnswering { get; private set; }
    public Activity Activity { get; private set; }

    public ClaudeModel Model
    {
        get;
        set
        {
            field = value;
            process?.SetModel(value);
            Changed?.Invoke();
        }
    }

    /// <summary>With the version, as soon as claude has told it.</summary>
    public string NameOf(ClaudeModel model) => modelNames.GetValueOrDefault(model) ?? model.ToString();

    /// <summary>Starts claude early so the first answer comes quickly.</summary>
    public void Prepare()
    {
        if (process is null) Start();
    }

    /// <exception cref="Refusal">There is no room for it.</exception>
    public void Add(Attachment attachment)
    {
        if (attachments.Count == Attachment.CountLimit) throw new Refusal($"Only {Attachment.CountLimit} files fit in one question.");
        if (attachments.Append(attachment).Sum(file => file.Text?.Length ?? 0) > Attachment.CharacterLimit)
            throw new Refusal($"{attachment.ShortName} doesn't fit. All files together can have up to {Attachment.CharacterLimit:N0} characters.");
        if (attachments.Append(attachment).Sum(file => file.PageCount) > Attachment.PageLimit)
            throw new Refusal($"{attachment.ShortName} doesn't fit. All files together can have up to {Attachment.PageLimit} pages.");
        attachments.Add(attachment);
        Changed?.Invoke();
    }

    public void Remove(Attachment attachment)
    {
        attachments.Remove(attachment);
        Changed?.Invoke();
    }

    public void Send(string text)
    {
        if (string.IsNullOrWhiteSpace(text) || IsAnswering) return;
        Attachment[] files = [.. attachments];
        attachments.Clear();
        Ask(text.Trim(), files);
    }

    private void Ask(string question, IReadOnlyList<Attachment> files)
    {
        RememberLinks(question);
        // A process started while logged out does not notice a later login.
        if (turns.LastOrDefault()?.Problem is Problem.LoggedOut) Quit();
        Prepare();

        var reminder = needsReminder ? Reminder(turns) : "";
        var turn = new Turn(question, files);
        turns.Add(turn);
        if (process is null)
        {
            turn.Problem = new Problem.NotInstalled();
        }
        else
        {
            IsAnswering = true;
            unfinished++;
            process.Ask(Clock(DateTimeOffset.Now, TimeZoneInfo.Local) + reminder + question, files);
            needsReminder = false;
        }
        Changed?.Invoke();
    }

    /// <summary>Asks the last question again. The new answer replaces the old one.</summary>
    public void Retry()
    {
        if (IsAnswering || turns.LastOrDefault() is not { } last) return;
        turns.Remove(last);
        // A new process does not know the old answer, so it cannot repeat it or refer to it.
        Quit();
        Ask(last.Question, last.Attachments);
    }

    /// <summary>Stops the answer and keeps what has arrived.</summary>
    public void Stop()
    {
        if (!IsAnswering) return;
        turns[^1].WasStopped = true;
        Interrupt();
        Changed?.Invoke();
    }

    public void StartNewChat()
    {
        Quit();
        turns.Clear();
        attachments.Clear();
        Start();
        Changed?.Invoke();
    }

    public void Quit()
    {
        process?.Quit();
        process = null;
        unfinished = 0;
        IsAnswering = false;
        Activity = Activity.None;
    }

    private void Interrupt()
    {
        process?.Interrupt();
        IsAnswering = false;
        Activity = Activity.None;
    }

    private void Start()
    {
        if (findClaude() is not { } executable) return;
        needsReminder = turns.Count > 0;
        try
        {
            process = new ClaudeProcess(executable, ClaudeProcess.Arguments(Model), post, Handle, HandleExit);
        }
        // The file is damaged, or Windows does not allow it to run.
        catch (Exception error) when (error is System.ComponentModel.Win32Exception or InvalidOperationException or IOException) { }
    }

    private void Handle(ClaudeProcess sender, ClaudeEvent received)
    {
        if (sender != process) return;
        switch (received)
        {
            case ClaudeEvent.ModelNames names:
                modelNames = names.Names;
                Changed?.Invoke();
                return;
            case ClaudeEvent.Permission question:
                var isAllowed = question.Tool == "WebFetch" && IsFromUser(question.Input["url"]?.ToString() ?? "");
                sender.Reply(question, isAllowed ? null :
                    "Aside opens only pages whose exact link the user wrote. Use a web search, or ask the user to paste the link.");
                return;
            case ClaudeEvent.Finished:
                unfinished--;
                break;
        }
        // While an earlier, stopped question is still finishing, its events are not for the current turn.
        var isForCurrentTurn = unfinished == (received is ClaudeEvent.Finished ? 0 : 1);
        if (!IsAnswering || !isForCurrentTurn) return;

        var turn = turns[^1];
        switch (received)
        {
            case ClaudeEvent.TextStarted:
                if (turn.Answer.Length > 0) turn.Answer += "\n\n";
                break;
            case ClaudeEvent.Text text:
                turn.Answer += text.Value;
                // Not at TextStarted, because there is nothing to read until the first words arrive.
                Activity = Activity.None;
                break;
            case ClaudeEvent.Searching:
                Activity = Activity.Searching;
                break;
            case ClaudeEvent.Reading:
                Activity = Activity.Reading;
                break;
            case ClaudeEvent.LoggedOut:
                turn.Problem = new Problem.LoggedOut();
                break;
            case ClaudeEvent.LimitReached limit:
                if (turn.Problem is not Problem.LimitReached { ResetsAt: not null }) turn.Problem = new Problem.LimitReached(limit.ResetsAt);
                break;
            case ClaudeEvent.Offline:
                turn.Problem = new Problem.Offline();
                Interrupt();
                break;
            case ClaudeEvent.Finished finished:
                if (finished.Error is { } error) turn.Problem ??= new Problem.Other(error);
                IsAnswering = false;
                Activity = Activity.None;
                break;
        }
        Changed?.Invoke();
    }

    private void HandleExit(ClaudeProcess sender)
    {
        if (sender != process) return;
        if (IsAnswering)
            turns[^1].Problem ??= new Problem.Other(string.Join("\n", new[] { "Claude stopped unexpectedly.", sender.LastError }.OfType<string>()));
        Quit();
        Changed?.Invoke();
    }

    /// <summary>Goes with each question, because claude starts long before it and has no clock.</summary>
    internal static string Clock(DateTimeOffset date, TimeZoneInfo zone)
    {
        var time = TimeZoneInfo.ConvertTime(date, zone).ToString("dddd, MMMM d, yyyy 'at' h:mm tt", CultureInfo.InvariantCulture);
        return $"(Sent by Aside: it is {time}, time zone {zone.Id}.)\n\n";
    }

    /// <summary>The answered turns as text. The newest are kept if the chat is too long to send again.</summary>
    internal static string Reminder(IReadOnlyList<Turn> turns, int limit = 100_000)
    {
        var parts = new List<string>();
        var count = 0;
        foreach (var turn in turns.Reverse().Where(turn => turn.Answer.Length > 0))
        {
            // The text of a long file must not push out the chat itself.
            var part = new[] { Recap(turn, withText: true), Recap(turn, withText: false) }.FirstOrDefault(part => count + part.Length <= limit);
            if (part is null) break;
            count += part.Length;
            parts.Insert(0, part);
        }
        return parts.Count == 0 ? "" : $"This is our chat so far:\n\n<chat>\n{string.Join("\n\n", parts)}\n</chat>\n\nMy next message:\n\n";
    }

    /// <summary>PDFs and images are not sent again, because that would be slow. Without a note claude would guess what they showed.</summary>
    private static string Recap(Turn turn, bool withText)
    {
        var kept = turn.Attachments.Where(file => withText && file.Text is not null).ToList();
        var missing = string.Join(", ", turn.Attachments.Except(kept).Select(file => file.Name ?? "an image"));
        var note = missing.Length == 0 ? "" : $"(I sent this with files that are no longer available: {missing}.) ";
        var texts = string.Concat(kept.Select(file => $"I added the file {file.Name}:\n\n<file>\n{file.Text}\n</file>\n\n"));
        return $"Me: {note}{texts}{turn.Question}\n\nYou: {turn.Answer}";
    }

    /// <summary>
    /// True if the user wrote this link. A page could otherwise make Claude open another one and put what it knows about
    /// the user into the address.
    /// </summary>
    internal bool IsFromUser(string link) => userLinks.Contains(KeyOf(link));

    private void RememberLinks(string text)
    {
        foreach (Match match in Link().Matches(text)) userLinks.Add(KeyOf(match.Value.TrimEnd('.', ',', ';', ':', '!', '?', ')', ']', '"', '\'')));
    }

    /// <summary>People leave these parts out, and Claude adds them.</summary>
    private static string KeyOf(string link) => LinkStart().Replace(link, "").TrimEnd('/');

    [GeneratedRegex(@"https?://[^\s<>""]+|\b[\w-]+(\.[\w-]+)+(/[^\s<>""]*)?", RegexOptions.IgnoreCase)]
    private static partial Regex Link();

    [GeneratedRegex(@"^https?://(www\.)?|^www\.", RegexOptions.IgnoreCase)]
    private static partial Regex LinkStart();
}

using Aside.Core;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;

namespace Aside.Box;

/// <summary>One question on the right, with its answer or problem below on the left.</summary>
internal sealed partial class TurnView : StackPanel
{
    private readonly AnswerView answer = new();
    private readonly TextBlock status = new() { Style = Look.Secondary };
    private readonly ProgressRing ring = new() { Width = 16, Height = 16, MinWidth = 16, MinHeight = 16 };
    private readonly StackPanel statusRow = new() { Orientation = Orientation.Horizontal, Spacing = 8 };
    private readonly InfoBar info = new() { IsClosable = false };
    private readonly Action onRetry;

    public Turn Turn { get; }

    public TurnView(Turn turn, Action onRetry)
    {
        (Turn, this.onRetry) = (turn, onRetry);
        Spacing = 12;
        statusRow.Children.Add(ring);
        statusRow.Children.Add(status);
        // Narrator reads changes aloud.
        AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
        Children.Add(new Border
        {
            Style = Look.Card, Padding = new Thickness(11, 7, 11, 7), HorizontalAlignment = HorizontalAlignment.Right, MaxWidth = 480,
            Child = new TextBlock { Text = turn.Question, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true },
        });
        var files = new AttachmentsView { HorizontalAlignment = HorizontalAlignment.Right };
        files.Show(turn.Attachments);
        if (turn.Attachments.Count > 0) Children.Insert(0, files);
        Children.Add(answer);
        Children.Add(statusRow);
        Children.Add(info);
    }

    /// <param name="activity">Null if Claude is not answering this question now.</param>
    /// <param name="isLast">Only the newest question can be asked again.</param>
    public void Update(Activity? activity, bool isLast)
    {
        answer.Show(Turn.Answer);
        SetVisible(answer, Turn.Answer.Length > 0);

        var title = Turn.WasStopped ? "Stopped" : activity switch
        {
            Activity.Searching => "Searching the web…",
            Activity.Reading => "Reading the page…",
            Activity.None when Turn.Answer.Length == 0 => "Thinking…",
            _ => null,
        };
        if (title is not null) status.Text = title;
        ring.IsActive = title is not null && !Turn.WasStopped;
        SetVisible(ring, ring.IsActive);
        SetVisible(statusRow, title is not null);

        if (Turn.Problem is { } problem) Show(problem, isLast);
        info.IsOpen = Turn.Problem is not null;
        // A closed bar would still take the space between two parts.
        SetVisible(info, info.IsOpen);
    }

    private void Show(Problem problem, bool isLast)
    {
        info.Severity = problem is Problem.Other ? InfoBarSeverity.Error : InfoBarSeverity.Warning;
        (info.Title, info.Message) = problem switch
        {
            Problem.NotInstalled => ("Can't find Claude Code", "Install it and log in, then try again."),
            Problem.LoggedOut => ("You're logged out", "Type claude in Terminal, press Enter and log in. Then try again."),
            Problem.Offline => ("You're offline", "Connect to the internet, then try again."),
            Problem.LimitReached { ResetsAt: { } date } => ("You've hit your usage limit", $"You can ask again after {Format(date.LocalDateTime)}."),
            Problem.LimitReached => ("You've hit your usage limit", "Try again later."),
            Problem.Other other => ("Something went wrong", other.Message),
            _ => throw new InvalidOperationException(),
        };
        if (!isLast)
        {
            info.ActionButton = null;
            info.Content = null;
            return;
        }
        if (info.ActionButton is not null) return;
        var retry = new Button { Content = "Try again" };
        retry.Click += (_, _) => onRetry();
        info.ActionButton = retry;
        if (problem is Problem.NotInstalled)
            info.Content = new HyperlinkButton { Content = "Get Claude Code", NavigateUri = new Uri("https://code.claude.com"), Margin = new Thickness(-12, 0, 0, 8) };
    }

    private static string Format(DateTime date) => date.Date == DateTime.Today ? date.ToShortTimeString() : $"{date:M}, {date:t}";

    private static void SetVisible(UIElement element, bool isVisible) =>
        element.Visibility = isVisible ? Visibility.Visible : Visibility.Collapsed;
}

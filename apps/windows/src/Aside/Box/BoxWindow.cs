using Aside.Core;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.Graphics;
using Windows.UI.Core;
using VirtualKey = Windows.System.VirtualKey;
using VirtualKeyModifiers = Windows.System.VirtualKeyModifiers;

namespace Aside.Box;

/// <summary>The box: a flyout above the taskbar that grows upwards with the chat.</summary>
internal sealed partial class BoxWindow : Window
{
    private const double BoxWidth = 640, MaxChatHeight = 420, Gap = 12;
    private const string SendGlyph = "\uE74A", StopGlyph = "\uE71A";

    private readonly Chat chat;
    private readonly StackPanel turns = new() { Spacing = 20, Padding = new Thickness(16, 0, 16, 16) };
    private readonly ScrollViewer conversation = new() { MaxHeight = MaxChatHeight };
    private readonly Border chatArea = new() { Style = Look.Layer, Visibility = Visibility.Collapsed };
    private readonly InfoBar notice = new() { Severity = InfoBarSeverity.Warning, Margin = new Thickness(8, 8, 8, 0), Visibility = Visibility.Collapsed };
    private readonly TextBox input = new()
    {
        AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MinHeight = 40, MaxHeight = 120, VerticalAlignment = VerticalAlignment.Bottom,
    };
    private readonly DropDownButton modelButton = new() { Height = 32, Padding = new Thickness(11, 0, 11, 0) };
    private readonly Button sendButton = Look.IconButton(SendGlyph, "Send", "Enter");
    private readonly StackPanel content = new() { Width = BoxWidth };
    private DisplayArea? display;
    private bool isUpdatePlanned;
    /// <summary>The chat scrolls with the answer until the user scrolls up.</summary>
    private bool isFollowing = true;

    public nint Handle { get; }

    public BoxWindow(Chat chat)
    {
        this.chat = chat;
        Handle = WinRT.Interop.WindowNative.GetWindowHandle(this);
        Title = "Aside";
        AppWindow.IsShownInSwitchers = false;
        var presenter = OverlappedPresenter.Create();
        presenter.IsAlwaysOnTop = true;
        presenter.IsResizable = presenter.IsMaximizable = presenter.IsMinimizable = false;
        // Without a border, Windows gives the window no round corners and no shadow.
        presenter.SetBorderAndTitleBar(hasBorder: true, hasTitleBar: false);
        AppWindow.SetPresenter(presenter);
        // Alt+F4 hides the box. Quit is in the menu of the icon near the clock.
        AppWindow.Closing += (_, args) =>
        {
            args.Cancel = true;
            AppWindow.Hide();
        };

        MakeContent();
        // A canvas lets its content be as high as it wants, and the window follows.
        var root = new Canvas { Children = { content } };
        AddKeys(root);
        Content = root;
        SystemBackdrop = new ThinAcrylic();

        content.SizeChanged += (_, _) => Place();
        chat.Changed += PlanUpdate;
        Update();
    }

    public void Toggle()
    {
        if (AppWindow.IsVisible) AppWindow.Hide();
        else ShowBox();
    }

    public void ShowBox()
    {
        Native.GetCursorPos(out var point);
        display = DisplayArea.GetFromPoint(new PointInt32(point.X, point.Y), DisplayAreaFallback.Nearest);
        // Once to get the scale of this screen, and once to use it.
        Place();
        Place();
        Activate();
        Native.SetForegroundWindow(Handle);
        input.Focus(FocusState.Programmatic);
    }

    public void ShowNotice(string title, string message)
    {
        (notice.Title, notice.Message) = (title, message);
        notice.IsOpen = true;
        notice.Visibility = Visibility.Visible;
    }

    /// <summary>Keeps the lower edge where it is, just above the taskbar.</summary>
    private void Place()
    {
        if (display is null) return;
        var scale = Native.GetDpiForWindow(Handle) / 96.0;
        var area = display.WorkArea;
        conversation.MaxHeight = Math.Min(MaxChatHeight, area.Height / scale - 200);
        // Windows adds an invisible frame on the left, on the right and below.
        var frames = AppWindow.Size.Width - AppWindow.ClientSize.Width;
        var width = (int)Math.Ceiling(BoxWidth * scale) + frames;
        var height = (int)Math.Ceiling(content.ActualHeight * scale) + AppWindow.Size.Height - AppWindow.ClientSize.Height;
        AppWindow.MoveAndResize(new RectInt32(
            area.X + (area.Width - width) / 2, area.Y + area.Height - height + frames / 2 - (int)(Gap * scale), width, height));
    }

    private void MakeContent()
    {
        var newChat = Look.IconButton("\uE70F", "New chat", "Ctrl+N");
        newChat.HorizontalAlignment = HorizontalAlignment.Right;
        newChat.Margin = new Thickness(8);
        newChat.Click += (_, _) => StartNewChat();
        conversation.Content = turns;
        conversation.ViewChanged += (_, _) => isFollowing = conversation.VerticalOffset >= conversation.ScrollableHeight - 8;
        turns.SizeChanged += (_, _) =>
        {
            if (isFollowing) conversation.ChangeView(null, double.MaxValue, null, disableAnimation: true);
        };
        chatArea.Child = new StackPanel { Children = { newChat, conversation } };

        AutomationProperties.SetName(input, "Question");
        input.TextChanged += (_, _) => UpdateButtons();
        // KeyDown is too late, because the text box has already added the new line.
        input.PreviewKeyDown += (_, args) =>
        {
            if (args.Key != VirtualKey.Enter || IsDown(VirtualKey.Shift)) return;
            args.Handled = true;
            Send();
        };

        modelButton.Style = Look.SubtleButton;
        AutomationProperties.SetName(modelButton, "Model");
        modelButton.Flyout = new MenuFlyout { Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.TopEdgeAlignedRight };
        sendButton.Style = Look.AccentButton;
        sendButton.Click += (_, _) =>
        {
            if (chat.IsAnswering) chat.Stop();
            else Send();
        };
        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal, Spacing = 4, Margin = new Thickness(4),
            HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom,
            Children = { modelButton, sendButton },
        };
        // The text ends before the buttons, which lie over the text box.
        buttons.SizeChanged += (_, args) => input.Padding = new Thickness(11, 9, args.NewSize.Width + 8, 10);

        content.Children.Add(chatArea);
        content.Children.Add(notice);
        content.Children.Add(new Grid { Padding = new Thickness(8), Children = { input, buttons } });
        notice.Closed += (_, _) => notice.Visibility = Visibility.Collapsed;
    }

    private void AddKeys(UIElement root)
    {
        void Add(VirtualKey key, VirtualKeyModifiers modifiers, Action action)
        {
            var accelerator = new KeyboardAccelerator { Key = key, Modifiers = modifiers };
            accelerator.Invoked += (_, args) =>
            {
                args.Handled = true;
                action();
            };
            root.KeyboardAccelerators.Add(accelerator);
        }
        root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;
        Add(VirtualKey.Escape, VirtualKeyModifiers.None, AppWindow.Hide);
        Add(VirtualKey.N, VirtualKeyModifiers.Control, StartNewChat);
        // The key with the full stop has no name here.
        Add((VirtualKey)190, VirtualKeyModifiers.Control, chat.Stop);
    }

    private void Send()
    {
        if (chat.IsAnswering || string.IsNullOrWhiteSpace(input.Text)) return;
        isFollowing = true;
        // A text box separates lines with \r.
        var question = input.Text.ReplaceLineEndings("\n");
        input.Text = "";
        chat.Send(question);
    }

    private void StartNewChat()
    {
        chat.StartNewChat();
        input.Focus(FocusState.Programmatic);
    }

    /// <summary>Many words can arrive at once. They are drawn together.</summary>
    private void PlanUpdate()
    {
        if (isUpdatePlanned) return;
        isUpdatePlanned = true;
        DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () =>
        {
            isUpdatePlanned = false;
            Update();
        });
    }

    private void Update()
    {
        // Only the last turn can be replaced, but New chat removes all.
        for (var index = turns.Children.Count - 1; index >= 0; index--)
            if (index >= chat.Turns.Count || ((TurnView)turns.Children[index]).Turn != chat.Turns[index]) turns.Children.RemoveAt(index);
        foreach (var turn in chat.Turns.Skip(turns.Children.Count)) turns.Children.Add(new TurnView(turn, chat.Retry));
        foreach (var (index, view) in turns.Children.Cast<TurnView>().Index())
        {
            var isLast = index == chat.Turns.Count - 1;
            view.Update(isLast && chat.IsAnswering ? chat.Activity : null, isLast);
        }
        chatArea.Visibility = chat.Turns.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        input.PlaceholderText = chat.Turns.Count > 0 ? "Ask a follow-up…" : "Ask Claude…";
        UpdateButtons();
        UpdateModels();
    }

    private void UpdateButtons()
    {
        sendButton.IsEnabled = chat.IsAnswering || !string.IsNullOrWhiteSpace(input.Text);
        ((FontIcon)sendButton.Content).Glyph = chat.IsAnswering ? StopGlyph : SendGlyph;
        Look.SetName(sendButton, chat.IsAnswering ? "Stop" : "Send", chat.IsAnswering ? "Ctrl+." : "Enter");
    }

    private void UpdateModels()
    {
        modelButton.Content = chat.Model.ToString();
        var items = ((MenuFlyout)modelButton.Flyout).Items;
        foreach (var (index, model) in Enum.GetValues<ClaudeModel>().Index())
        {
            if (index == items.Count)
            {
                var item = new RadioMenuFlyoutItem { KeyboardAcceleratorTextOverride = model.Purpose() };
                item.Click += (_, _) => chat.Model = model;
                items.Add(item);
            }
            ((RadioMenuFlyoutItem)items[index]).Text = chat.NameOf(model);
            ((RadioMenuFlyoutItem)items[index]).IsChecked = model == chat.Model;
        }
    }

    private static bool IsDown(VirtualKey key) =>
        InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(CoreVirtualKeyStates.Down);
}

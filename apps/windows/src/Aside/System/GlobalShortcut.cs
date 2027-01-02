namespace Aside;

/// <summary>Listens for one shortcut in every app.</summary>
internal sealed class GlobalShortcut
{
    public const string Title = "Alt+Shift+Space";

    private const uint HotKeyMessage = 0x0312;
    private const uint Alt = 0x1, Shift = 0x4, NoRepeat = 0x4000, Space = 0x20;

    /// <summary>A field, because Windows keeps calling it.</summary>
    private readonly Native.SubclassProc proc;

    /// <summary>False when another app uses the shortcut.</summary>
    public bool IsRegistered { get; }

    public GlobalShortcut(nint window, Action onPress)
    {
        proc = (handle, message, wParam, lParam, _, _) =>
        {
            if (message == HotKeyMessage) onPress();
            return Native.DefSubclassProc(handle, message, wParam, lParam);
        };
        Native.SetWindowSubclass(window, proc, 1, 0);
        IsRegistered = Native.RegisterHotKey(window, 1, Alt | Shift | NoRepeat, Space);
    }
}

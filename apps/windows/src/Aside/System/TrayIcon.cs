using System.Runtime.InteropServices;

namespace Aside;

/// <summary>The icon near the clock. A click opens the box, and a right click opens a menu.</summary>
internal sealed class TrayIcon : IDisposable
{
    private const uint Add = 0, Delete = 2;
    private const uint HasMessage = 0x1, HasIcon = 0x2, HasTip = 0x4;
    private const uint CallbackMessage = 0x8001, LeftButtonUp = 0x0202, RightButtonUp = 0x0205;
    private const uint ReturnCommand = 0x0100, RightButton = 0x0002;
    /// <summary>The compiler gives the icon of the app this number.</summary>
    private const int AppIcon = 32512;

    /// <summary>A field, because Windows keeps calling it.</summary>
    private readonly Native.SubclassProc proc;
    private readonly (string Title, Action Action)[] items;
    private Native.NotifyIconData data;

    public TrayIcon(nint window, Action onClick, (string Title, Action Action)[] items)
    {
        this.items = items;
        data = new Native.NotifyIconData
        {
            Size = Marshal.SizeOf<Native.NotifyIconData>(),
            Window = window,
            Id = 1,
            Flags = HasMessage | HasIcon | HasTip,
            CallbackMessage = CallbackMessage,
            Icon = Native.LoadIconW(Native.GetModuleHandleW(null), AppIcon),
            Tip = $"Aside ({GlobalShortcut.Title})",
            Info = "",
            InfoTitle = "",
        };
        // Explorer forgets all icons when it restarts.
        var taskbarCreated = Native.RegisterWindowMessageW("TaskbarCreated");
        proc = (handle, message, wParam, lParam, _, _) =>
        {
            if (message == taskbarCreated) Native.Shell_NotifyIconW(Add, ref data);
            if (message == CallbackMessage && lParam == LeftButtonUp) onClick();
            if (message == CallbackMessage && lParam == RightButtonUp) ShowMenu();
            return Native.DefSubclassProc(handle, message, wParam, lParam);
        };
        Native.SetWindowSubclass(window, proc, 2, 0);
        Native.Shell_NotifyIconW(Add, ref data);
    }

    public void Dispose() => Native.Shell_NotifyIconW(Delete, ref data);

    private void ShowMenu()
    {
        var menu = Native.CreatePopupMenu();
        foreach (var (index, item) in items.Index()) Native.AppendMenuW(menu, 0, (nuint)index + 1, item.Title);
        Native.GetCursorPos(out var point);
        // Otherwise a click next to the menu does not close it.
        Native.SetForegroundWindow(data.Window);
        var chosen = Native.TrackPopupMenuEx(menu, ReturnCommand | RightButton, point.X, point.Y, data.Window, 0);
        Native.DestroyMenu(menu);
        if (chosen > 0) items[chosen - 1].Action();
    }
}

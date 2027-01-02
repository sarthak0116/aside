using System.Runtime.InteropServices;

namespace Aside;

/// <summary>The parts of Windows that have no .NET equivalent.</summary>
internal static class Native
{
    public const int AnyProcess = -1;

    public delegate nint SubclassProc(nint window, uint message, nint wParam, nint lParam, nuint id, nint data);

    [DllImport("comctl32.dll")]
    public static extern bool SetWindowSubclass(nint window, SubclassProc proc, nuint id, nint data);

    [DllImport("comctl32.dll")]
    public static extern nint DefSubclassProc(nint window, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll")]
    public static extern bool RegisterHotKey(nint window, int id, uint modifiers, uint key);

    [DllImport("user32.dll")]
    public static extern bool AllowSetForegroundWindow(int process);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(nint window);

    [DllImport("user32.dll")]
    public static extern uint GetDpiForWindow(nint window);

    [DllImport("user32.dll")]
    public static extern bool GetCursorPos(out Point point);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern uint RegisterWindowMessageW(string name);

    [DllImport("user32.dll")]
    public static extern nint LoadIconW(nint module, nint name);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    public static extern nint GetModuleHandleW(string? name);

    [DllImport("user32.dll")]
    public static extern nint CreatePopupMenu();

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern bool AppendMenuW(nint menu, uint flags, nuint id, string text);

    [DllImport("user32.dll")]
    public static extern int TrackPopupMenuEx(nint menu, uint flags, int x, int y, nint window, nint area);

    [DllImport("user32.dll")]
    public static extern bool DestroyMenu(nint menu);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    public static extern bool Shell_NotifyIconW(uint action, ref NotifyIconData data);

    [DllImport("user32.dll")]
    private static extern nint GetDC(nint window);

    [DllImport("user32.dll")]
    private static extern int ReleaseDC(nint window, nint context);

    [DllImport("gdi32.dll")]
    private static extern nint CreateCompatibleDC(nint context);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteDC(nint context);

    [DllImport("gdi32.dll")]
    private static extern nint CreateCompatibleBitmap(nint context, int width, int height);

    [DllImport("gdi32.dll")]
    private static extern nint SelectObject(nint context, nint item);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(nint item);

    [DllImport("gdi32.dll")]
    private static extern bool BitBlt(nint target, int x, int y, int width, int height, nint source, int sourceX, int sourceY, uint operation);

    [DllImport("gdi32.dll")]
    private static extern int GetDIBits(nint context, nint bitmap, uint start, uint lines, byte[] pixels, ref BitmapInfo info, uint usage);

    /// <summary>A part of the screen as rows of blue, green, red and alpha, from the top.</summary>
    public static byte[] CaptureScreen(int x, int y, int width, int height)
    {
        const uint copy = 0x00CC0020;
        var pixels = new byte[width * height * 4];
        var screen = GetDC(0);
        var memory = CreateCompatibleDC(screen);
        var bitmap = CreateCompatibleBitmap(screen, width, height);
        var old = SelectObject(memory, bitmap);
        BitBlt(memory, 0, 0, width, height, screen, x, y, copy);
        SelectObject(memory, old);
        // A negative height puts the first row at the top.
        var info = new BitmapInfo { Size = 40, Width = width, Height = -height, Planes = 1, BitCount = 32 };
        GetDIBits(memory, bitmap, 0, (uint)height, pixels, ref info, 0);
        DeleteObject(bitmap);
        DeleteDC(memory);
        ReleaseDC(0, screen);
        // GDI does not know about transparency and leaves it at zero.
        for (var index = 3; index < pixels.Length; index += 4) pixels[index] = 255;
        return pixels;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapInfo
    {
        public int Size, Width, Height;
        public short Planes, BitCount;
        public int Compression, ImageSize, XPixelsPerMeter, YPixelsPerMeter, ColorsUsed, ColorsImportant;
        /// <summary>The start of a list of colours, which GDI may write to.</summary>
        public int Color;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct Point
    {
        public int X, Y;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct NotifyIconData
    {
        public int Size;
        public nint Window;
        public uint Id, Flags, CallbackMessage;
        public nint Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
        public uint State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
        public uint Version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
        public uint InfoFlags;
        public Guid Guid;
        public nint BalloonIcon;
    }
}

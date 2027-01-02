using System.Runtime.InteropServices.WindowsRuntime;
using Aside.Box;
using Microsoft.UI;
using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using Windows.Foundation;
using Windows.Graphics;
using Windows.Graphics.Imaging;
using Path = Microsoft.UI.Xaml.Shapes.Path;
using VirtualKey = Windows.System.VirtualKey;

namespace Aside.Files;

/// <summary>
/// Shows a picture of the screen, on which the user drags over the part to ask about.
/// shortcut: only the screen with the pointer, until somebody needs a part that goes over two screens.
/// </summary>
internal sealed partial class ScreenPicker : Window
{
    private const string Hint = "Drag over what you want to ask about. Enter takes the whole screen, Esc cancels.";

    private readonly TaskCompletionSource<SoftwareBitmap?> result = new();
    private readonly byte[] pixels;
    private readonly RectInt32 bounds;
    private readonly RectangleGeometry hole = new(), edge = new();
    private readonly Surface surface = new() { IsTabStop = true, UseSystemFocusVisuals = false };
    private Point? start;

    /// <summary>Gives null if the user pressed Esc or went to another app.</summary>
    public static Task<SoftwareBitmap?> Pick()
    {
        Native.GetCursorPos(out var point);
        var display = DisplayArea.GetFromPoint(new PointInt32(point.X, point.Y), DisplayAreaFallback.Nearest);
        return new ScreenPicker(display.OuterBounds).result.Task;
    }

    private ScreenPicker(RectInt32 bounds)
    {
        this.bounds = bounds;
        pixels = Native.CaptureScreen(bounds.X, bounds.Y, bounds.Width, bounds.Height);

        Title = "Take a screenshot";
        AppWindow.IsShownInSwitchers = false;
        var presenter = OverlappedPresenter.Create();
        presenter.IsAlwaysOnTop = true;
        presenter.IsResizable = false;
        presenter.SetBorderAndTitleBar(hasBorder: false, hasTitleBar: false);
        AppWindow.SetPresenter(presenter);

        var picture = new WriteableBitmap(bounds.Width, bounds.Height);
        using (var stream = picture.PixelBuffer.AsStream()) stream.Write(pixels);
        var shade = new RectangleGeometry();
        surface.Content = new Grid
        {
            Children =
            {
                new Image { Source = picture, Stretch = Stretch.Fill },
                new Path
                {
                    Fill = new SolidColorBrush(Colors.Black) { Opacity = 0.4 },
                    Data = new GeometryGroup { FillRule = FillRule.EvenOdd, Children = { shade, hole } },
                },
                new Path { Stroke = new SolidColorBrush(Colors.White), StrokeThickness = 1, Data = edge },
                new Border
                {
                    Style = Look.Flyout, Padding = new Thickness(16, 8, 16, 8), Margin = new Thickness(0, 24, 0, 0),
                    HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, IsHitTestVisible = false,
                    Child = new TextBlock { Text = Hint },
                },
            },
        };
        surface.SizeChanged += (_, args) => shade.Rect = new Rect(default, args.NewSize);
        AutomationProperties.SetName(surface, Hint);
        AddHandlers();
        Content = surface;

        AppWindow.MoveAndResize(bounds);
        Activate();
        Native.SetForegroundWindow(WinRT.Interop.WindowNative.GetWindowHandle(this));
        surface.Loaded += (_, _) => surface.Focus(FocusState.Programmatic);
    }

    private void AddHandlers()
    {
        surface.PointerPressed += (_, args) =>
        {
            start = args.GetCurrentPoint(surface).Position;
            surface.CapturePointer(args.Pointer);
        };
        surface.PointerMoved += (_, args) =>
        {
            if (start is { } corner) hole.Rect = edge.Rect = new Rect(corner, args.GetCurrentPoint(surface).Position);
        };
        surface.PointerReleased += (_, args) =>
        {
            if (start is not { } corner) return;
            start = null;
            var area = new Rect(corner, args.GetCurrentPoint(surface).Position);
            // A click, or a hand that shook.
            if (area.Width >= 4 && area.Height >= 4) Finish(area);
        };
        surface.KeyDown += (_, args) =>
        {
            if (args.Key == VirtualKey.Escape) Finish(null);
            if (args.Key == VirtualKey.Enter) Finish(new Rect(0, 0, surface.ActualWidth, surface.ActualHeight));
        };
        Activated += (_, args) =>
        {
            if (args.WindowActivationState == WindowActivationState.Deactivated) Finish(null);
        };
        Closed += (_, _) => result.TrySetResult(null);
    }

    private void Finish(Rect? area)
    {
        if (!result.TrySetResult(area is { } part ? Cut(part) : null)) return;
        // Closing a window while it handles its own event confuses WinUI.
        DispatcherQueue.TryEnqueue(Close);
    }

    private SoftwareBitmap Cut(Rect area)
    {
        var scale = bounds.Width / surface.ActualWidth;
        var left = Math.Clamp((int)(area.Left * scale), 0, bounds.Width - 1);
        var top = Math.Clamp((int)(area.Top * scale), 0, bounds.Height - 1);
        var width = Math.Clamp((int)(area.Width * scale), 1, bounds.Width - left);
        var height = Math.Clamp((int)(area.Height * scale), 1, bounds.Height - top);
        var part = new byte[width * height * 4];
        for (var row = 0; row < height; row++)
            Buffer.BlockCopy(pixels, ((top + row) * bounds.Width + left) * 4, part, row * width * 4, width * 4);
        return SoftwareBitmap.CreateCopyFromBuffer(part.AsBuffer(), BitmapPixelFormat.Bgra8, width, height, BitmapAlphaMode.Premultiplied);
    }

    /// <summary>Only a control can have the keyboard, and only a subclass can change the pointer.</summary>
    private sealed partial class Surface : UserControl
    {
        public Surface() => ProtectedCursor = InputSystemCursor.Create(InputSystemCursorShape.Cross);
    }
}

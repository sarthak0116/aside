using Microsoft.UI.Composition;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace Aside.Box;

/// <summary>The clearest glass of Windows 11. Unlike DesktopAcrylicBackdrop, it also stays clear while another app is active.</summary>
internal sealed partial class ThinAcrylic : SystemBackdrop
{
    private DesktopAcrylicController? controller;

    protected override void OnTargetConnected(ICompositionSupportsSystemBackdrop target, XamlRoot xamlRoot)
    {
        base.OnTargetConnected(target, xamlRoot);
        var content = (FrameworkElement)xamlRoot.Content;
        var configuration = new SystemBackdropConfiguration { IsInputActive = true, Theme = ThemeOf(content) };
        content.ActualThemeChanged += (_, _) => configuration.Theme = ThemeOf(content);
        controller = new DesktopAcrylicController { Kind = DesktopAcrylicKind.Thin };
        controller.SetSystemBackdropConfiguration(configuration);
        controller.AddSystemBackdropTarget(target);
    }

    protected override void OnTargetDisconnected(ICompositionSupportsSystemBackdrop target)
    {
        base.OnTargetDisconnected(target);
        controller?.Dispose();
        controller = null;
    }

    private static SystemBackdropTheme ThemeOf(FrameworkElement element) =>
        element.ActualTheme == ElementTheme.Dark ? SystemBackdropTheme.Dark : SystemBackdropTheme.Light;
}

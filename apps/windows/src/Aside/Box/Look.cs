using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;

namespace Aside.Box;

/// <summary>Styles with the colours of Windows. They follow light mode, dark mode and high contrast.</summary>
internal static class Look
{
    public static Style Layer { get; } = Load("Border",
        ("Background", "{ThemeResource LayerFillColorDefaultBrush}"),
        ("BorderBrush", "{ThemeResource DividerStrokeColorDefaultBrush}"), ("BorderThickness", "0,0,0,1"));

    public static Style Card { get; } = Load("Border",
        ("Background", "{ThemeResource CardBackgroundFillColorDefaultBrush}"),
        ("BorderBrush", "{ThemeResource CardStrokeColorDefaultBrush}"), ("BorderThickness", "1"),
        ("CornerRadius", "{ThemeResource ControlCornerRadius}"));

    /// <summary>For text that floats over something else, without glass.</summary>
    public static Style Flyout { get; } = Load("Border",
        ("Background", "{ThemeResource SolidBackgroundFillColorBaseBrush}"),
        ("BorderBrush", "{ThemeResource SurfaceStrokeColorFlyoutBrush}"), ("BorderThickness", "1"),
        ("CornerRadius", "{ThemeResource OverlayCornerRadius}"));

    public static Style Secondary { get; } = Load("TextBlock",
        ("Foreground", "{ThemeResource TextFillColorSecondaryBrush}"), ("TextWrapping", "Wrap"));

    public static Style SubtleButton => (Style)Application.Current.Resources["SubtleButtonStyle"];
    public static Style AccentButton => (Style)Application.Current.Resources["AccentButtonStyle"];

    /// <summary>A 32 by 32 button with a symbol of Segoe Fluent Icons. The tip also names it for Narrator.</summary>
    public static Button IconButton(string glyph, string name, string? keys = null)
    {
        var button = new Button
        {
            Style = SubtleButton, Width = 32, Height = 32, Padding = new Thickness(0),
            Content = new FontIcon { Glyph = glyph, FontSize = 16 },
        };
        SetName(button, name, keys);
        return button;
    }

    public static void SetName(Button button, string name, string? keys = null)
    {
        AutomationProperties.SetName(button, name);
        ToolTipService.SetToolTip(button, keys is null ? name : $"{name} ({keys})");
    }

    /// <summary>Only XAML can follow the theme, and these few styles are not worth a XAML file.</summary>
    private static Style Load(string target, params (string Property, string Value)[] setters) => (Style)XamlReader.Load(
        $"<Style xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" TargetType=\"{target}\">"
        + string.Concat(setters.Select(setter => $"<Setter Property=\"{setter.Property}\" Value=\"{setter.Value}\" />"))
        + "</Style>");
}

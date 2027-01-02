using Aside.Box;
using Aside.Core;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.XamlTypeInfo;

namespace Aside;

/// <summary>There are no XAML files, so Aside can be compiled on any system. This class does what the XAML compiler would add.</summary>
public sealed partial class App : Application, IXamlMetadataProvider
{
    private readonly XamlControlsXamlMetaDataProvider provider = new();
    private BoxWindow? box;
    private TrayIcon? trayIcon;
    private GlobalShortcut? shortcut;

    [STAThread]
    private static void Main()
    {
        // Opening Aside again shows the box of the one that runs.
        using var opened = new EventWaitHandle(false, EventResetMode.AutoReset, "Aside.Opened", out var isFirst);
        if (!isFirst)
        {
            Native.AllowSetForegroundWindow(Native.AnyProcess);
            opened.Set();
            return;
        }
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Start(_ =>
        {
            var queue = DispatcherQueue.GetForCurrentThread();
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(queue));
            var app = new App();
            // Windows closes the app without a word about the reason.
            app.UnhandledException += (_, args) => Console.Error.WriteLine($"{args.Message}\n{args.Exception}");
            ThreadPool.RegisterWaitForSingleObject(
                opened, (_, _) => queue.TryEnqueue(() => app.box?.ShowBox()), null, Timeout.Infinite, executeOnlyOnce: false);
        });
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Resources.MergedDictionaries.Add(new XamlControlsResources());

        var queue = DispatcherQueue.GetForCurrentThread();
        var chat = new Chat(action => queue.TryEnqueue(() => action()));
        box = new BoxWindow(chat);
        shortcut = new GlobalShortcut(box.Handle, box.Toggle);
        trayIcon = new TrayIcon(box.Handle, box.Toggle,
        [
            ("Open Aside", box.ShowBox),
            ("Ask about a screenshot", box.TakeScreenshot),
            ("New chat", () => { chat.StartNewChat(); box.ShowBox(); }),
            ("Quit", () =>
            {
                chat.Quit();
                trayIcon?.Dispose();
                Exit();
            }),
        ]);
        chat.Prepare();
        if (!shortcut.IsRegistered) box.ShowNotice($"Another app uses {GlobalShortcut.Title}", "Open Aside from its icon near the clock.");
        box.ShowBox();
    }

    public IXamlType GetXamlType(Type type) => provider.GetXamlType(type);
    public IXamlType GetXamlType(string fullName) => provider.GetXamlType(fullName);
    public XmlnsDefinition[] GetXmlnsDefinitions() => provider.GetXmlnsDefinitions();
}

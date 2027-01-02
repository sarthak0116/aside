namespace Aside.Core;

/// <summary>Finds the claude command-line tool.</summary>
public static class ClaudeLocator
{
    private static string FileName => OperatingSystem.IsWindows() ? "claude.exe" : "claude";

    /// <summary>
    /// The usual install folders, then the PATH. Aside can have started before an installer changed the PATH.
    /// npm also adds a claude.cmd, but the command prompt would change some characters of the instructions.
    /// </summary>
    public static IEnumerable<string> DefaultFolders =>
    [
        Path.Combine(Folder(Environment.SpecialFolder.UserProfile), ".local", "bin"),
        Path.Combine(Folder(Environment.SpecialFolder.ApplicationData), "npm", "node_modules", "@anthropic-ai", "claude-code", "bin"),
        .. (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries),
    ];

    public static string? Find(IEnumerable<string>? folders = null) =>
        (folders ?? DefaultFolders).Where(Path.IsPathFullyQualified).Select(folder => Path.Combine(folder, FileName)).FirstOrDefault(File.Exists);

    private static string Folder(Environment.SpecialFolder folder) => Environment.GetFolderPath(folder);
}

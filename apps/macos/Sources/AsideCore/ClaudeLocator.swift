import Foundation

/// Finds the `claude` command-line tool.
///
/// Apps opened from Finder do not get the shell's PATH, so the usual install
/// folders are checked directly.
public enum ClaudeLocator {
    public static let website = URL(string: "https://code.claude.com")!

    public static var defaultFolders: [String] {
        let home = NSHomeDirectory()
        return [
            "\(home)/.local/bin",
            "\(home)/.claude/local",
            "/opt/homebrew/bin",
            "/usr/local/bin",
        ]
    }

    public static func find(in folders: [String] = defaultFolders) -> URL? {
        folders
            .map { URL(fileURLWithPath: $0).appendingPathComponent("claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

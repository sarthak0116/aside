import AppKit
import Combine
import os

/// Something Claude built so that it can see or change one thing on this Mac. The user has read what it can do and
/// allowed it. `AbilityRun` enforces exactly this access, whatever the code tries.
public struct Ability: Codable, Equatable, Identifiable {
    public let name: String
    /// What it does, in Claude's words.
    public let summary: String
    public let code: String
    public var calendar = false
    public var reminders = false
    /// The bundle identifiers of the apps it controls.
    public var apps: [String] = []
    /// The hosts it reads from.
    public var websites: [String] = []
    /// Full paths.
    public var foldersToRead: [String] = []
    public var foldersToChange: [String] = []

    public var id: String { name.lowercased() }

    /// Aside cannot see what a script changes in an app or a folder, so the user allows each use.
    public var asksEachTime: Bool { !apps.isEmpty || !foldersToChange.isEmpty }

    /// Reads what Claude sent, and refuses what no ability may do.
    init(_ arguments: [String: Any]) throws {
        func text(_ key: String, limit: Int) throws -> String {
            let value = (arguments[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count <= limit else { throw Refusal("\(key) must have 1 to \(limit) characters.") }
            return value
        }
        func list(_ key: String) -> [String] { arguments[key] as? [String] ?? [] }

        name = try text("name", limit: 40)
        // The name is part of a question to the user, so it must not look like more text of that question.
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }) else {
            throw Refusal("name can only have letters, numbers, spaces and hyphens.")
        }
        summary = try text("summary", limit: 300).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        code = try text("code", limit: 50_000)
        calendar = arguments["calendar"] as? Bool ?? false
        reminders = arguments["reminders"] as? Bool ?? false
        apps = list("apps")
        websites = list("websites").map { $0.lowercased() }
        foldersToRead = list("folders_to_read").map(Self.fullPath)
        foldersToChange = list("folders_to_change").map(Self.fullPath)
        try check()
    }

    /// Also done before each use, because folders and apps can change after the user allowed the ability.
    func check() throws {
        for app in apps { _ = try Self.app(app) }
        for website in websites { try Self.check(website: website) }
        for folder in foldersToRead + foldersToChange { try Self.check(folder: folder) }
        guard websites.isEmpty || !(calendar || reminders || asksEachTime || !foldersToRead.isEmpty) else {
            throw Refusal("An ability that uses a website cannot also use the calendar, reminders, apps or folders, because it could send them out.")
        }
    }

    private static func fullPath(_ path: String) -> String {
        let path = (path as NSString).expandingTildeInPath
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    // MARK: Apps

    /// They can run any command or script, or change any file, so one of them would open the whole Mac.
    private static let forbiddenApps = [
        "com.apple.finder", "com.apple.systemevents", "com.apple.shortcuts", "com.apple.shortcuts.events", "com.apple.automator",
        "com.apple.scripteditor2", "com.apple.systempreferences", "com.apple.terminal", "com.googlecode.iterm2",
        "com.mitchellh.ghostty", "dev.warp.warp-stable", "com.anthropic.claudefordesktop", "io.github.sarthak0116.aside",
    ]

    /// Finds an app that an ability may control.
    static func app(_ id: String) throws -> URL {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let bundle = Bundle(url: url) else {
            throw Refusal("There is no app with the bundle identifier \(id).")
        }
        // The identifier goes into the rules of the lock, so take the app's own spelling.
        guard bundle.bundleIdentifier == id else { throw Refusal("The bundle identifier must be \(bundle.bundleIdentifier ?? "exact").") }
        guard !forbiddenApps.contains(id.lowercased()), id != Bundle.main.bundleIdentifier else {
            throw Refusal("No ability may control \(name(of: url)), because it could do anything on this Mac.")
        }
        guard let file = bundle.object(forInfoDictionaryKey: "OSAScriptingDefinition") as? String,
              let commands = ["", ".sdef"].lazy.compactMap({
                  try? String(contentsOf: url.appending(path: "Contents/Resources/\(file)\($0)"), encoding: .utf8)
              }).first else { throw Refusal("\(name(of: url)) cannot be controlled by scripts.") }
        // Such as "do script" or "execute".
        guard commands.range(of: #"<command[^>]* name="(do |execute|eval|run )"#, options: [.regularExpression, .caseInsensitive]) == nil else {
            throw Refusal("No ability may control \(name(of: url)), because it can run scripts.")
        }
        return url
    }

    private static func name(of app: URL) -> String { app.deletingPathExtension().lastPathComponent }

    // MARK: Websites

    static func check(website host: String) throws {
        // A name and not an address, so an ability cannot reach the router or a server on this Mac.
        guard host.range(of: #"^([a-z0-9-]+\.)+[a-z]{2,}$"#, options: .regularExpression) != nil,
              !["local", "localhost", "internal", "lan", "home"].contains(host.split(separator: ".").last ?? "") else {
            throw Refusal("\(host) is not a public website. Use only the host, such as api.example.com.")
        }
    }

    // MARK: Folders

    /// Aside's own source code, on the Mac where it was built.
    private static let source = URL(filePath: #filePath).appending(path: "../../../../..").standardizedFileURL.path

    static func check(folder: String, home: URL = .homeDirectory, source: String = source) throws {
        let home = fullPath(home.path)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
            throw Refusal("There is no folder at \(folder).")
        }
        // It could have been replaced by a link to another folder.
        guard fullPath(folder) == folder, folder.hasPrefix(home + "/") else {
            throw Refusal("Only folders inside the home folder can be used.")
        }
        let parts = folder.dropFirst(home.count + 1).split(separator: "/")
        // Passwords, settings, programs that start on their own, and Aside's own files.
        guard parts.first?.lowercased() != "library", !parts.contains(where: { $0.hasPrefix(".") || $0.lowercased().hasSuffix(".app") }) else {
            throw Refusal("No ability may use hidden folders, apps or the Library folder.")
        }
        let (a, b) = (folder.lowercased() + "/", source.lowercased() + "/")
        guard !a.hasPrefix(b), !b.hasPrefix(a) else { throw Refusal("No ability may use the folder with Aside's own source code.") }
    }

    // MARK: What the user reads

    /// What the ability can and cannot do. This comes from what `AbilityRun` enforces and not from Claude.
    public var limits: [String] {
        func short(_ paths: [String]) -> String {
            paths.map { ($0 as NSString).abbreviatingWithTildeInPath }.formatted(.list(type: .and))
        }
        var limits: [String] = []
        if calendar { limits.append("Can read your calendar. Asks before each change.") }
        if reminders { limits.append("Can read your reminders. Asks before each change.") }
        if !apps.isEmpty {
            let names = apps.map { (try? Self.app($0)).map(Self.name(of:)) ?? $0 }
            limits.append("Can control \(names.formatted(.list(type: .and))). Asks each time.")
        }
        if !foldersToRead.isEmpty { limits.append("Can read all files in \(short(foldersToRead)).") }
        if !foldersToChange.isEmpty { limits.append("Can read, change and delete files in \(short(foldersToChange)). Asks each time.") }
        if !websites.isEmpty { limits.append("Can read from \(websites.formatted(.list(type: .and))).") }
        if limits.isEmpty { limits.append("Can read facts about this Mac, such as battery and disk space. Asks before it opens or starts anything.") }
        limits.append(websites.isEmpty ? "What it reads goes to Claude. It can't use the internet itself." : "Can't read your files.")
        return limits
    }
}

/// The abilities the user has allowed. Use it from the main thread.
public final class AbilityStore: ObservableObject {
    @Published public private(set) var abilities: [Ability] = []
    private let file: URL
    /// True if the file is damaged or comes from a newer version of Aside. Saving then keeps it under another name.
    private var isUnreadable = false

    public static var defaultFile: URL { .applicationSupportDirectory.appending(path: "Aside/abilities.json") }

    public init(file: URL = defaultFile) {
        self.file = file
        do {
            abilities = try JSONDecoder().decode([Ability].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            // Nothing was saved yet.
        } catch {
            isUnreadable = true
            Logger.aside.error("Reading the abilities failed: \(error)")
        }
    }

    public func ability(named name: String) -> Ability? { abilities.first { $0.id == name.lowercased() } }

    /// Replaces an ability with the same name.
    func add(_ ability: Ability) throws {
        try save(abilities.filter { $0.id != ability.id } + [ability])
    }

    public func remove(_ ability: Ability) throws {
        try save(abilities.filter { $0.id != ability.id })
    }

    private func save(_ new: [Ability]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if isUnreadable, FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("\(UUID().uuidString).json"))
            isUnreadable = false
        }
        try JSONEncoder().encode(new).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        abilities = new
    }
}

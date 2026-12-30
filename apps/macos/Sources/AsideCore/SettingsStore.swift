import Combine
import Foundation

/// Keeps the settings and the settings file the same, in both directions. Use it from the main thread.
public final class SettingsStore: ObservableObject {
    @Published public private(set) var settings = Settings()
    /// Why the file cannot be used or saved, or nil.
    @Published public private(set) var problem: String?

    public let file: URL
    /// True when there was no settings file yet, so this is the first launch.
    public let isNew: Bool
    private var folderWatcher: DispatchSourceFileSystemObject?
    private var fileWatcher: DispatchSourceFileSystemObject?
    private var pendingLoad: DispatchWorkItem?

    public static var defaultFile: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appending(path: ".config/aside/settings.json")
    }

    public init(file: URL = defaultFile) {
        self.file = file
        isNew = !FileManager.default.fileExists(atPath: file.path)
        if isNew { save() }
        // The user may have turned saving off in a file that cannot be read now, so save nothing until it can.
        if !isNew { settings.saveChats = false }
        load()
        // Some editors replace the file and others write into it, so watch both the folder and the file.
        folderWatcher = watch(file.deletingLastPathComponent())
        fileWatcher = watch(file)
    }

    public func update(_ change: (inout Settings) -> Void) {
        var new = settings
        change(&new)
        guard new != settings else { return }
        settings = new
        save()
    }

    public func load() {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            // The file is briefly missing while some editors save.
            return
        } catch {
            problem = "Aside can't read the file. \(error.localizedDescription)"
            return
        }
        let result = Settings.read(data, current: settings)
        let newProblem = result.problems.isEmpty ? nil
            : result.problems.joined(separator: "\n") + "\n\nAside is using the last working value."
        if result.settings != settings { settings = result.settings }
        if newProblem != problem { problem = newProblem }
    }

    private func save() {
        var json: [String: Any] = [:]
        do {
            // Never overwrite a file the user is still fixing.
            guard let existing = Settings.parse(try Data(contentsOf: file)) else { return load() }
            json = existing
        } catch CocoaError.fileReadNoSuchFile {
            // The first launch, or the user deleted it.
        } catch {
            return load()
        }
        // Merging keeps settings that this version does not know.
        json.merge(settings.json) { $1 }
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return }
        // Resolving keeps the link when the file is a symlink into a dotfiles folder.
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (data + Data("\n".utf8)).write(to: file.resolvingSymlinksInPath(), options: .atomic)
        } catch {
            problem = "Aside can't save changes to the file. \(error.localizedDescription)"
        }
    }

    private func watch(_ url: URL) -> DispatchSourceFileSystemObject? {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename], queue: .main
        )
        source.setEventHandler { [weak self] in self?.loadSoon() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    /// Waits a moment so a half-written file is not read.
    private func loadSoon() {
        pendingLoad?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            fileWatcher?.cancel()
            fileWatcher = watch(file)
            load()
        }
        pendingLoad = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    deinit {
        folderWatcher?.cancel()
        fileWatcher?.cancel()
    }
}

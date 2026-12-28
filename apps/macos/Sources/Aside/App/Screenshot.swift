import AppKit
import AsideCore

/// Lets the user take a picture of a part of the screen with the tool of macOS, which also handles its keys and looks.
enum Screenshot {
    static let refusal = """
        Aside may not take screenshots yet. Allow it in System Settings > Privacy & Security > Screen & System Audio Recording, \
        then quit Aside and open it again.
        """

    /// Asks macOS for permission the first time. Without it, a picture would show an empty desktop.
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() }

    /// Gives nil if the user pressed Esc.
    static func take(
        with tool: URL = URL(filePath: "/usr/sbin/screencapture"), completion: @escaping (Attachment.Source?) -> Void
    ) {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = tool
        // Interactive, and without the sound.
        process.arguments = ["-i", "-x", file.path]
        process.terminationHandler = { _ in
            let data = try? Data(contentsOf: file)
            // The picture stays in memory only, like every other attachment.
            try? FileManager.default.removeItem(at: file)
            let image = data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
            DispatchQueue.main.async { completion(image.map { .image($0) }) }
        }
        do { try process.run() } catch { completion(nil) }
    }
}

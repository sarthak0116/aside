import AppKit

/// Notices when the user scrolls, clicks or types in another app. Counting this needs no permission, because macOS does
/// not say what was typed or where. A page that moves by itself, such as a video, is not noticed.
final class PageWatch {
    /// Something that can move the page.
    var onChange: () -> Void = {}
    /// True while the user works in the lens itself.
    var isOwn: (CGEventType) -> Bool = { _ in false }
    var count: (CGEventType) -> UInt32 = { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
    private static let types: [CGEventType] = [.scrollWheel, .leftMouseDown, .rightMouseDown, .keyDown]
    private var counts: [UInt32] = []
    private var timer: Timer?
    private var appChange: NSObjectProtocol?

    func start() {
        stop()
        counts = Self.types.map(count)
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.check() }
        // Common mode, so it also runs while the user drags something.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        appChange = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] in
            let app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app != .current { self?.onChange() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        appChange.map(NSWorkspace.shared.notificationCenter.removeObserver)
        appChange = nil
    }

    func check() {
        let new = Self.types.map(count)
        let changed = zip(Self.types, zip(counts, new)).contains { type, count in count.0 != count.1 && !isOwn(type) }
        counts = new
        if changed { onChange() }
    }

    deinit { stop() }
}

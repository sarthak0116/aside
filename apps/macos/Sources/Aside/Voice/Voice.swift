import AppKit
import AsideCore

/// Turns speech into text. `SpeechListener` does it with the microphone, and tests without one.
protocol Listener: AnyObject {
    /// Returns when it listens. `onSound` gets how loud each moment is, from 0 to 1, and `onWords` all words so far.
    func start(onSound: @escaping ([Double]) -> Void, onWords: @escaping (String) -> Void) async throws
    /// Stops listening and gives the final text.
    func finish() async throws -> String
    func cancel()
}

/// The voice mode of the input. Use it from the main thread.
final class Voice: ObservableObject {
    @Published private(set) var isOn = false
    /// What has been understood so far. It can still change.
    @Published private(set) var words = ""
    let sound = Sound()
    var onText: (String) -> Void = { _ in }
    var onRefuse: (String) -> Void = { _ in }
    private let makeListener: () -> Listener
    private let patience: TimeInterval
    private var listener: Listener?
    private var starting: Task<Void, Never>?
    private var isFinishing = false

    init(patience: TimeInterval = 3, makeListener: @escaping () -> Listener = { SpeechListener() }) {
        self.patience = patience
        self.makeListener = makeListener
    }

    func start() {
        guard !isOn else { return }
        let listener = makeListener()
        self.listener = listener
        words = ""
        sound.clear()
        isFinishing = false
        isOn = true
        starting = Task { @MainActor [weak self] in
            do {
                try await listener.start(
                    onSound: { levels in DispatchQueue.main.async { self?.sound.add(levels) } },
                    onWords: { words in DispatchQueue.main.async { if self?.listener === listener { self?.words = words } } }
                )
            } catch {
                listener.cancel()
                guard let self, self.listener === listener else { return }
                end()
                onRefuse(error.localizedDescription)
            }
        }
    }

    /// Puts the words in the input. The first ones count even if the key is released before the listener is ready.
    func finish() {
        guard isOn, !isFinishing, let listener else { return }
        isFinishing = true
        Task { @MainActor [starting] in
            await starting?.value
            // The final text might never come. A slow start does not count, or the words would be lost.
            DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in self?.complete(nil, of: listener) }
            let text = try? await listener.finish()
            complete(text, of: listener)
        }
    }

    private func complete(_ text: String?, of listener: Listener) {
        guard self.listener === listener else { return }
        let text = (text ?? words).trimmingCharacters(in: .whitespacesAndNewlines)
        end()
        if !text.isEmpty { onText(text) }
    }

    func cancel() {
        guard isOn, let listener else { return }
        // Waits, because a start that is still on its way would turn the microphone on again.
        Task { @MainActor [starting] in
            await starting?.value
            listener.cancel()
        }
        end()
    }

    private func end() {
        listener = nil
        starting = nil
        isOn = false
    }

    /// Gets every key in the box first. Returns true if the box must not get it too.
    func handle(_ event: NSEvent) -> Bool {
        guard isOn, event.type == .keyDown, !event.modifierFlags.contains(.command) else { return false }
        let returnKey: UInt16 = 36, enterKey: UInt16 = 76, escapeKey: UInt16 = 53
        switch event.keyCode {
        case escapeKey: cancel()
        // Holding the space bar sends it again and again.
        case returnKey, enterKey, BoxPanel.spaceBar: if !event.isARepeat { finish() }
        default: break
        }
        return true
    }
}

/// How loud the last moments were. The picture reads it for each frame, so it is not published.
final class Sound {
    /// How long one level lasts.
    static let step = 0.025
    private(set) var levels: [(time: Double, level: Double)] = []

    func clear() { levels = [] }

    /// They come several at once, so each gets a time of its own.
    func add(_ new: [Double], at now: Double = Date.timeIntervalSinceReferenceDate) {
        let start = max(levels.last.map { $0.time + Self.step } ?? 0, now - Double(new.count) * Self.step)
        for (index, level) in new.enumerated() { levels.append((start + Double(index) * Self.step, level)) }
        // More than the widest box can show.
        levels.removeFirst(max(0, levels.count - 800))
    }

    /// The loudness now, without jumps.
    func level(at time: Double) -> Double {
        let recent = levels.suffix(12).filter { $0.time > time - 0.3 }
        return recent.isEmpty ? 0 : recent.map(\.level).reduce(0, +) / Double(recent.count)
    }
}

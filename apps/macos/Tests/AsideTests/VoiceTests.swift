import AppKit
@testable import AsideCore
import AVFoundation
import Testing
@testable import Aside

/// Never uses the microphone.
@MainActor
struct VoiceTests {
    private final class FakeListener: Listener {
        var readyAfter = 0.0, finalText: String? = "hello there", error: Refusal?
        private(set) var isListening = false, wasCancelled = false

        func start(onSound: @escaping ([Double]) -> Void, onWords: @escaping (String) -> Void) async throws {
            try await Task.sleep(for: .seconds(readyAfter))
            if let error { throw error }
            isListening = true
            onSound([0.5, 1])
            onWords("hello")
        }

        func finish() async throws -> String {
            isListening = false
            guard let finalText else { try await Task.sleep(for: .seconds(60)); return "" }
            return finalText
        }

        func cancel() { (isListening, wasCancelled) = (false, true) }
    }

    private let listener = FakeListener()

    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<1500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(isDone())
    }

    @Test func givesTheFinalTextAlsoWhenReleasedBeforeItIsReady() async throws {
        listener.readyAfter = 0.2
        let voice = Voice(patience: 60) { [listener] in listener }
        var texts: [String] = []
        voice.onText = { texts.append($0) }
        voice.start()
        voice.finish()
        voice.finish()
        #expect(voice.isOn)
        try await wait { !voice.isOn }
        #expect(texts == ["hello there"])
        #expect(!listener.isListening)
    }

    @Test func keepsTheWordsIfTheFinalTextNeverComes() async throws {
        listener.finalText = nil
        let voice = Voice(patience: 0.3) { [listener] in listener }
        var text = ""
        voice.onText = { text = $0 }
        voice.start()
        try await wait { voice.words == "hello" }
        #expect(voice.sound.levels.map(\.level) == [0.5, 1])
        voice.finish()
        try await wait { text == "hello" }
    }

    @Test func aSlowStartDoesNotCountAsWaiting() async throws {
        listener.readyAfter = 0.5
        listener.finalText = nil
        let voice = Voice(patience: 0.1) { [listener] in listener }
        var text = ""
        voice.onText = { text = $0 }
        voice.start()
        voice.finish()
        try await wait { !voice.isOn }
        #expect(text == "hello")
    }

    @Test func cancelTurnsTheMicrophoneOffAlsoDuringTheStart() async throws {
        listener.readyAfter = 0.2
        let voice = Voice { [listener] in listener }
        voice.onText = { _ in Issue.record("text after cancel") }
        voice.start()
        voice.cancel()
        #expect(!voice.isOn)
        try await wait { listener.wasCancelled }
        #expect(!listener.isListening)
    }

    @Test func saysWhyItCannotListen() async throws {
        listener.error = Refusal("No microphone was found.")
        let voice = Voice { [listener] in listener }
        var reason = ""
        voice.onRefuse = { reason = $0 }
        voice.start()
        try await wait { reason == "No microphone was found." }
        #expect(!voice.isOn && listener.wasCancelled)
    }

    // MARK: In the box

    /// With a plain text view, because SwiftUI moves the focus between the boxes of tests that run at the same time.
    private func makeBox() -> (panel: BoxPanel, voice: Voice, input: NSTextView) {
        let voice = Voice(patience: 60) { [listener] in listener }
        let input = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
        let panel = BoxPanel(content: input)
        panel.onEvent = { voice.handle($0) }
        panel.onHold = { voice.start() }
        panel.onRelease = { voice.finish() }
        voice.onText = { [weak panel] in panel?.insert($0) }
        panel.makeFirstResponder(input)
        return (panel, voice, input)
    }

    private func send(_ type: NSEvent.EventType, _ text: String = " ", key: UInt16 = BoxPanel.spaceBar, isRepeat: Bool = false, to panel: BoxPanel) throws {
        panel.sendEvent(try #require(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: isRepeat, keyCode: key
        )))
    }

    @Test func holdingSpaceListensUntilItIsReleased() async throws {
        let (panel, voice, input) = makeBox()
        for (text, key) in [("h", UInt16(4)), ("i", 34)] { try send(.keyDown, text, key: key, to: panel) }
        try send(.keyDown, to: panel)
        #expect(input.string == "hi ")
        for _ in 0..<200 where !voice.isOn {
            try await Task.sleep(for: .milliseconds(50))
            try send(.keyDown, isRepeat: true, to: panel)
        }
        #expect(voice.isOn)
        // The space that was typed first is gone.
        #expect(input.string == "hi")
        try send(.keyDown, isRepeat: true, to: panel)
        try send(.keyUp, to: panel)
        try await wait { !voice.isOn }
        #expect(input.string == "hi hello there")
    }

    @Test func aShortPressTypesASpace() async throws {
        let (panel, voice, input) = makeBox()
        try send(.keyDown, to: panel)
        try send(.keyUp, to: panel)
        // Fast typing presses the next key before it releases the space bar.
        try send(.keyDown, to: panel)
        try send(.keyDown, "a", key: 0, to: panel)
        try await Task.sleep(for: .seconds(BoxPanel.holdTime + 0.2))
        #expect(!voice.isOn)
        #expect(input.string == "  a")
    }

    @Test func escCancelsAndKeepsTheDraft() async throws {
        let (panel, voice, input) = makeBox()
        try send(.keyDown, "a", key: 0, to: panel)
        voice.start()
        try await wait { listener.isListening }
        try send(.keyDown, "b", key: 11, to: panel)
        try send(.keyDown, "\u{1b}", key: 53, to: panel)
        #expect(!voice.isOn)
        #expect(input.string == "a")
        try await wait { !listener.isListening }
    }

    @Test func measuresHowLoudItIs() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2400))
        buffer.frameLength = 2400
        for index in 0..<2400 { buffer.floatChannelData![0][index] = index < 1200 ? 0 : 0.5 }
        #expect(SpeechListener.levels(of: buffer) == [0, 1])
    }
}

import AsideCore
import AVFoundation
import Speech

/// Where the sound comes from.
protocol SoundSource: AnyObject {
    func start(_ onBuffer: @escaping (AVAudioPCMBuffer) -> Void) async throws
    func stop()
}

/// Understands speech with the model of macOS, which runs on this Mac. No sound is saved or sent anywhere.
final class SpeechListener: Listener {
    private let source: SoundSource
    private var buffers: AsyncStream<AVAudioPCMBuffer>.Continuation?
    private var text: Task<String, Error>?

    init(source: SoundSource = Microphone()) { self.source = source }

    func start(onSound: @escaping ([Double]) -> Void, onWords: @escaping (String) -> Void) async throws {
        // The sound waits in the stream while the model gets ready, so the first word is not lost.
        let (stream, buffers) = AsyncStream.makeStream(of: AVAudioPCMBuffer.self)
        self.buffers = buffers
        try await source.start {
            onSound(Self.levels(of: $0))
            buffers.yield($0)
        }
        guard let locale = await Self.locale() else { throw Refusal("macOS can't understand speech in your language yet.") }
        let transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: []
        )
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            Task { try? await download.downloadAndInstall() }
            throw Refusal("macOS is getting what it needs to understand your language. Try again in a minute.")
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw Refusal("macOS can't understand speech now.")
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let results = Task {
            var final = ""
            for try await result in transcriber.results {
                let words = String(result.text.characters)
                if result.isFinal { final += words }
                onWords(result.isFinal ? final : final + words)
            }
            return final
        }
        let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await analyzer.start(inputSequence: inputs)
        text = Task {
            var converter: AVAudioConverter?
            for await buffer in stream {
                if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
                if let converter, let converted = Self.convert(buffer, with: converter) { input.yield(AnalyzerInput(buffer: converted)) }
            }
            input.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            return try await results.value
        }
    }

    func finish() async throws -> String {
        source.stop()
        buffers?.finish()
        return try await text?.value ?? ""
    }

    func cancel() {
        source.stop()
        buffers?.finish()
    }

    /// The language of macOS as it is spoken in the user's region, for example English in India.
    private static func locale() async -> Locale? {
        let current = Locale.current
        if let language = current.language.languageCode, let region = current.region,
           let local = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(languageCode: language, languageRegion: region)) {
            return local
        }
        return await SpeechTranscriber.supportedLocale(equivalentTo: current)
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let result = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        var isUsed = false
        converter.convert(to: result, error: nil) { _, status in
            status.pointee = isUsed ? .noDataNow : .haveData
            defer { isUsed = true }
            return isUsed ? nil : buffer
        }
        return result.frameLength > 0 ? result : nil
    }

    /// One level for each `Sound.step`. A quiet room is 0 and loud speech is 1.
    static func levels(of buffer: AVAudioPCMBuffer) -> [Double] {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return [] }
        let step = max(1, Int(buffer.format.sampleRate * Sound.step)), count = Int(buffer.frameLength)
        return stride(from: 0, to: count, by: step).map { start in
            let part = UnsafeBufferPointer(start: samples + start, count: min(step, count - start))
            let power = part.reduce(0) { $0 + Double($1 * $1) } / Double(part.count)
            return min(max((10 * log10(max(power, 1e-10)) + 55) / 45, 0), 1)
        }
    }
}

final class Microphone: SoundSource {
    private let engine = AVAudioEngine()
    private var isRunning = false

    func start(_ onBuffer: @escaping (AVAudioPCMBuffer) -> Void) async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            // The user lets go of the key to answer the question of macOS, so this time is over.
            if await AVCaptureDevice.requestAccess(for: .audio) { throw Refusal("Aside can hear you now. Hold Space and speak.") }
            fallthrough
        default:
            throw Refusal("Aside may not use the microphone. Allow it in System Settings > Privacy & Security > Microphone.")
        }
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw Refusal("No microphone was found.") }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in onBuffer(buffer) }
        isRunning = true
        try engine.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

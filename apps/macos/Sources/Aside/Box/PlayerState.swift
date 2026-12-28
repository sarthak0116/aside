import AppKit
import AsideCore

/// The steps of one player, the step on screen, and what the user has typed.
final class PlayerState: ObservableObject {
    typealias Run = (String, [String: PlayerInput]) async throws -> PlayerSteps

    static let speeds = [0.5, 1, 2]

    let player: Player
    @Published private(set) var steps: PlayerSteps?
    /// For each step, which value stands at each place of the array.
    private(set) var ids: [[Int]] = []
    private(set) var range = 0.0...1
    @Published private(set) var index = 0
    @Published private(set) var isPlaying = false
    /// Why what the user typed cannot run.
    @Published private(set) var problem: String?
    @Published var speed = 1.0
    /// What is in the field of each input.
    @Published var texts: [String]
    /// Nil until the user has chosen between bars and boxes.
    @Published var showsBars: Bool?
    @Published var showsScript = false
    var stepTime = 0.9
    /// Gets what VoiceOver should say. Not while playing, because it could not keep up.
    var onStep: (String) -> Void = { NSApp?.keyWindow?.announce($0) }

    private let run: Run
    private var loading: Task<Void, Never>?
    private var playing: Task<Void, Never>?

    init(_ player: Player, run: @escaping Run = PlayerRun.run) {
        (self.player, self.run) = (player, run)
        texts = player.inputs.map(\.text)
    }

    deinit {
        loading?.cancel()
        playing?.cancel()
    }

    var step: PlayerStep? { steps?.steps[index] }
    /// Bars, unless Claude or the user wants boxes.
    var isShowingBars: Bool { showsBars ?? (step?.array?.look != "boxes") }
    private var last: Int { max((steps?.steps.count ?? 0) - 1, 0) }

    /// Does nothing the second time, for example when the panel is taken out of the chat.
    @MainActor func start() async {
        if loading == nil { await load(after: .zero) }
    }

    /// Waits for a moment, because the user may still be typing.
    @MainActor func change() async { await load(after: .milliseconds(300)) }

    @MainActor func shuffle() async {
        guard let place = player.inputs.firstIndex(where: { $0 == player.shuffled }) else { return }
        let input = player.inputs[place]
        if case .list(let values) = (try? input.read(texts[place])) ?? input.value {
            texts[place] = PlayerInput.list(values.shuffled()).text
        }
        await load(after: .zero)
    }

    func move(to index: Int) {
        guard let steps, steps.steps.indices.contains(index) else { return }
        pause()
        guard index != self.index else { return }
        self.index = index
        onStep("Step \(index + 1) of \(steps.steps.count). \(steps.steps[index].note)")
    }

    func play() {
        guard last > 0 else { return }
        if index == last { index = 0 }
        isPlaying = true
        playing?.cancel()
        playing = Task { @MainActor [weak self] in
            while let time = self.map({ $0.stepTime / $0.speed }) {
                try? await Task.sleep(for: .seconds(time))
                guard !Task.isCancelled, let self else { return }
                index += 1
                if index == last { return isPlaying = false }
            }
        }
    }

    func pause() {
        playing?.cancel()
        isPlaying = false
    }

    @MainActor private func load(after wait: Duration) async {
        loading?.cancel()
        let task = Task { @MainActor in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            do {
                let values = try zip(player.inputs, texts).map { ($0.name, try $0.read($1)) }
                let result = try await run(player.runs[0].script, Dictionary(values) { first, _ in first })
                // A newer run has begun. A process can also end just before it is stopped.
                guard !Task.isCancelled else { return }
                show(result)
            } catch {
                if !Task.isCancelled { problem = (error as? Refusal)?.localizedDescription ?? "This can't run with these values." }
            }
        }
        loading = task
        await task.value
    }

    private func show(_ result: PlayerSteps) {
        pause()
        let filled = PlayerStep.filled(result.steps)
        ids = PlayerStep.identities(filled)
        range = PlayerBars.range(of: filled)
        index = 0
        steps = PlayerSteps(steps: filled, isCut: result.isCut)
        problem = nil
    }
}

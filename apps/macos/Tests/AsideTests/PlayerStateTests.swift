import AsideCore
import Foundation
import Testing
@testable import Aside

@MainActor
struct PlayerStateTests {
    private static let player = try! JSONDecoder().decode(Player.self, from: Data("""
        {"code":"a","script":"b","inputs":[{"name":"a","label":"Numbers","value":[3,1,2]}]}
        """.utf8))

    private static func steps(_ notes: String...) -> PlayerSteps {
        PlayerSteps(steps: notes.map { PlayerStep.read(Data(#"{"note":"\#($0)"}"#.utf8))! }, isCut: false)
    }

    private func state(_ run: @escaping PlayerState.Run = { _, _ in steps("One.", "Two.", "Three.") }) -> PlayerState {
        let state = PlayerState(Self.player, run: run)
        state.stepTime = 0.01
        return state
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 { if condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        Issue.record("It never happened.")
    }

    @Test func startsPausedOnTheFirstStep() async {
        var runs = 0
        let state = state { _, inputs in
            runs += 1
            #expect(inputs == ["a": .list([.number(3), .number(1), .number(2)])])
            return Self.steps("One.", "Two.")
        }
        await state.start()
        #expect(state.steps?.steps.count == 2)
        #expect(state.index == 0)
        #expect(!state.isPlaying)
        // The view appears again when the panel is taken out of the chat.
        state.move(to: 1)
        await state.start()
        #expect(runs == 1)
        #expect(state.index == 1)
    }

    @Test func playsToTheEndAndStops() async throws {
        let state = state()
        await state.start()
        state.play()
        try await waitUntil { !state.isPlaying }
        #expect(state.index == 2)
        state.stepTime = 10
        state.play()
        #expect(state.index == 0)
        #expect(state.isPlaying)
        state.pause()
        #expect(!state.isPlaying)
    }

    @Test func movingByHandPausesAndSpeaks() async throws {
        let state = state()
        var spoken: [String] = []
        state.onStep = { spoken.append($0) }
        await state.start()
        state.play()
        try await waitUntil { !state.isPlaying }
        #expect(spoken.isEmpty)
        state.stepTime = 10
        state.play()
        state.move(to: 1)
        #expect(!state.isPlaying)
        #expect(spoken == ["Step 2 of 3. Two."])
        state.move(to: 3)
        state.move(to: -1)
        #expect(state.index == 1)
    }

    @Test func keepsOldStepsAfterAProblem() async {
        let state = state { _, inputs in
            guard case .list(let values) = inputs["a"], values.count > 1 else { throw Refusal("Too short.") }
            return Self.steps("One.", "Two.")
        }
        await state.start()
        state.move(to: 1)
        for (text, problem) in [("x", "Use numbers only."), ("", "Type at least one value."), ("1", "Too short.")] {
            state.texts[0] = text
            await state.change()
            #expect(state.problem == problem)
            #expect(state.steps?.steps.count == 2)
            #expect(state.index == 1)
        }
        state.texts[0] = "1 2"
        await state.change()
        #expect(state.problem == nil)
        #expect(state.index == 0)
    }

    @Test func showsOnlyTheNewestRun() async {
        let state = state { _, inputs in
            guard case .list(let values) = inputs["a"], values.count == 1 else { return Self.steps("New.") }
            // Slow, and it does not end when it is cancelled.
            await withCheckedContinuation { next in DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { next.resume() } }
            return Self.steps("Old.")
        }
        state.texts[0] = "1"
        async let old: Void = state.change()
        try? await Task.sleep(for: .milliseconds(350))
        state.texts[0] = "1 2"
        await state.change()
        await old
        try? await Task.sleep(for: .milliseconds(300))
        #expect(state.steps?.steps.first?.note == "New.")
    }

    @Test func shuffleKeepsTheSameNumbers() async throws {
        var last: PlayerInput?
        let state = state { _, inputs in last = inputs["a"]; return Self.steps("One.") }
        // Also when the field holds something that cannot run.
        for text in ["9, 8, 8", "x"] {
            state.texts[0] = text
            await state.shuffle()
            guard case .list(let values) = try #require(last) else { throw Refusal("no list") }
            #expect(values.map(\.text).sorted() == (text == "x" ? ["1", "2", "3"] : ["8", "8", "9"]))
            #expect(try Self.player.inputs[0].read(state.texts[0]) == last)
        }
    }

    /// The whole way, with the real lock.
    @Test func runsARealScript() async throws {
        let player = try JSONDecoder().decode(Player.self, from: Data(#"""
            {"code":"a","script":"function run({a}, show) { a.sort((x, y) => x - y); show({note: a.join(' ')}); }",
             "inputs":[{"name":"a","label":"Numbers","value":[3,1,2]}]}
            """#.utf8))
        let state = PlayerState(player)
        await state.start()
        #expect(state.steps?.steps.map(\.note) == ["1 2 3"])
        #expect(state.problem == nil)
    }
}

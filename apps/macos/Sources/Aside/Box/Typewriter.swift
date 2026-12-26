import AppKit
import AsideCore

/// Types out the newest answer. Text arrives from `claude` in uneven chunks, so it is shown at a steady pace instead.
final class Typewriter: ObservableObject {
    @Published private(set) var shownCount = 0

    var isEnabled = true
    private var turnID: Turn.ID?
    private var answerCount = 0
    private var timer: Timer?

    func update(with turn: Turn?) {
        if turn?.id != turnID {
            turnID = turn?.id
            shownCount = 0
        }
        answerCount = turn?.answer.count ?? 0
        if !isEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            shownCount = answerCount
        } else if shownCount < answerCount, timer == nil {
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.type() }
            // Common mode keeps the typing going while the user scrolls.
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            // The first character replaces "Thinking…" at once, so there is never a moment with neither.
            if shownCount == 0 { type() }
        }
    }

    func visibleAnswer(of turn: Turn) -> String {
        turn.id == turnID ? String(turn.answer.prefix(shownCount)) : turn.answer
    }

    private func type() {
        shownCount = Self.nextCount(shown: shownCount, of: answerCount)
        if shownCount >= answerCount {
            timer?.invalidate()
            timer = nil
        }
    }

    /// One character at a time, and faster when far behind so long answers do not lag.
    static func nextCount(shown: Int, of total: Int) -> Int {
        min(total, shown + 1 + max(0, total - shown) / 30)
    }
}

import AppKit
import AsideCore

/// Types out the newest answer. Text arrives from `claude` in uneven chunks, so it is shown at a steady pace instead.
final class Typewriter: ObservableObject {
    @Published private(set) var shownCount = 0

    var isEnabled = true
    private var turnID: Turn.ID?
    private var answer = ""
    private var answerCount = 0
    /// Checked when text arrives, because searching a long answer in every frame is slow.
    private var mayHaveDrawing = false
    /// Formulas appear whole, because half of one is only LaTeX.
    private var formulas: [Range<Int>] = []
    /// Where the typing waits, for the rest of a formula.
    private var limit = 0
    private var timer: Timer?

    func update(with turn: Turn?, isAnswering: Bool = false) {
        if turn?.id != turnID {
            turnID = turn?.id
            // A new turn has no answer yet. One that was brought back has, and it was already typed out once.
            shownCount = turn?.answer.count ?? 0
        }
        answer = turn?.answer ?? ""
        answerCount = answer.count
        mayHaveDrawing = answer.contains("```svg") || answer.contains("```panel") || answer.hasSuffix("```")
        let (formulas, openStart) = Formula.ranges(in: answer)
        self.formulas = formulas
        limit = isAnswering ? openStart ?? answerCount : answerCount
        if !isEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            shownCount = min(answerCount, max(shownCount, limit))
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
        let next = min(limit, Self.skipFormula(formulas, shown: Self.nextCount(shown: shownCount, of: answerCount)))
        // More text starts the timer again. What is on screen already stays there.
        guard next > shownCount else { return stop() }
        shownCount = mayHaveDrawing ? Self.skipDrawing(in: answer, shown: next) : next
        if shownCount >= answerCount { stop() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    static func skipFormula(_ formulas: [Range<Int>], shown: Int) -> Int {
        formulas.first { $0.lowerBound < shown && shown < $0.upperBound }?.upperBound ?? shown
    }

    /// One character at a time, and faster when far behind so long answers do not lag.
    static func nextCount(shown: Int, of total: Int) -> Int {
        min(total, shown + 1 + max(0, total - shown) / 30)
    }

    /// Goes to the end of a drawing or a panel at once, because its source is never on screen.
    static func skipDrawing(in answer: String, shown: Int) -> Int {
        var index = answer.index(answer.startIndex, offsetBy: shown)
        let line = answer[..<index].lastIndex(of: "\n").map(answer.index(after:)) ?? answer.startIndex
        // Show the start of a code block whole, or its first characters would show as text.
        for fence in ["```", "```svg", "```panel"] where line < index && answer[line...].hasPrefix(fence) {
            index = max(index, answer.index(line, offsetBy: fence.count))
        }
        var end = index
        let isHidden = switch AnswerBlock.parse(String(answer[..<index])).last {
        case .drawing(_, isComplete: false), .panel(_, isComplete: false): true
        default: false
        }
        if isHidden {
            // The closing fence can arrive in two parts, so look a little further back.
            let start = answer.index(index, offsetBy: -4)
            end = answer[start...].firstRange(of: "\n```")?.upperBound ?? answer.endIndex
        }
        return answer.distance(from: answer.startIndex, to: end)
    }
}

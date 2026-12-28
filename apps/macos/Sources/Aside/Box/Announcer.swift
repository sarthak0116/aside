import AppKit
import AsideCore
import Combine

/// Tells VoiceOver users when Claude starts, is slow, finishes or fails, and why a file was not added. Without this,
/// an answer arrives silently.
final class Announcer {
    private var subscription: AnyCancellable?

    init(chat: Chat, window: NSWindow) {
        subscription = chat.$turns.combineLatest(chat.$isAnswering, chat.$isSlow)
            // Trying again changes all three at once. Only the result is announced, not the steps between.
            .debounce(for: .zero, scheduler: DispatchQueue.main)
            .map { Self.announcement(for: $0.last, isAnswering: $1, isSlow: $2) }
            // An answer arrives in many pieces, but each announcement is made once.
            .removeDuplicates()
            .compactMap { $0 }
            .merge(
                with: chat.$refusal.compactMap { $0 },
                chat.$requests.compactMap(\.first).removeDuplicates().map {
                    ([$0.title, $0.summary].compactMap { $0 } + $0.details).joined(separator: " ")
                },
                chat.$attachments.map(\.count).scan((0, 0)) { ($0.1, $1) }.filter { $1 > $0 }.map { _ in "File added" }
            )
            .sink { [weak window] text in
                guard let window, window.isVisible else { return }
                window.announce(text)
            }
    }

    static func announcement(for turn: Turn?, isAnswering: Bool, isSlow: Bool = false) -> String? {
        guard let turn else { return nil }
        if isAnswering { return isSlow ? Status.slow.title : "Thinking" }
        if let problem = turn.problem { return "\(problem.title). \(problem.message)" }
        if turn.wasStopped { return "Stopped" }
        return turn.answer.isEmpty ? nil : AnswerBlock.plainText(turn.answer)
    }
}

extension NSWindow {
    /// Makes VoiceOver say the text now.
    func announce(_ text: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

import AppKit
import AsideCore
import Combine

/// Tells VoiceOver users when Claude starts, finishes or fails. Without this, an answer arrives silently.
final class Announcer {
    private var subscription: AnyCancellable?

    init(chat: Chat, window: NSWindow) {
        subscription = chat.$turns.combineLatest(chat.$isAnswering)
            .receive(on: DispatchQueue.main)
            .map { Self.announcement(for: $0.last, isAnswering: $1) }
            // An answer arrives in many pieces, but each announcement is made once.
            .removeDuplicates()
            .compactMap { $0 }
            .sink { [weak window] text in
                guard let window, window.isVisible else { return }
                window.announce(text)
            }
    }

    static func announcement(for turn: Turn?, isAnswering: Bool) -> String? {
        guard let turn else { return nil }
        if isAnswering { return "Thinking" }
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

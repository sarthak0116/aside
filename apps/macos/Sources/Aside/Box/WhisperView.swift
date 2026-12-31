import AsideCore
import SwiftUI

/// Finds the whisper for what is in the input.
final class Whispers: ObservableObject {
    @Published private(set) var whisper: Whisper?
    private var memory = QuestionMemory([])
    private var draft = ""
    private var remembers = false

    /// Old chats fit only at the start of a chat, and only a question without a file or a selection.
    func update(draft: String, remembers: Bool) {
        (self.draft, self.remembers) = (draft, remembers)
        let new = Whisper.sum(draft).map(Whisper.number) ?? (remembers ? memory.match(draft).map(Whisper.asked) : nil)
        if new != whisper { whisper = new }
    }

    func use(_ memory: QuestionMemory) {
        self.memory = memory
        update(draft: draft, remembers: remembers)
    }
}

/// One line above the input, so the input stays in its place when the line appears.
struct WhisperView: View {
    static let copyID = "whisper"
    @ObservedObject var whispers: Whispers
    @ObservedObject var copier: Copier
    let textSize: Double
    let onAccept: () -> Void

    var body: some View {
        if let whisper = whispers.whisper {
            let isCopied = copier.copiedID == Self.copyID
            Button(action: onAccept) {
                HStack(spacing: 8) {
                    Text(isCopied ? "Copied" : Self.text(of: whisper))
                        .lineLimit(1)
                        .monospacedDigit()
                    Spacer(minLength: 0)
                    Text("↓")
                        .padding(.horizontal, 6)
                        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 5))
                        .accessibilityHidden(true)
                }
                .font(.system(size: textSize - 1, weight: .medium))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .contentShape(.rect)
            }
            .buttonStyle(HoverStyle(lightsUp: false))
            .tip(Self.tip(for: whisper), keys: "↓")
            .padding(EdgeInsets(top: 9, leading: 16, bottom: 0, trailing: 14))
        }
    }

    static func text(of whisper: Whisper, in locale: Locale = .current, calendar: Calendar = .current, now: Date = .now) -> String {
        switch whisper {
        // With the decimal separator that the user types.
        case .number(let number): return "= " + number.replacing(".", with: locale.decimalSeparator ?? ".")
        case .asked(let asked):
            // An old answer can be out of date, so the date is always there.
            let isThisYear = calendar.isDate(asked.date, equalTo: now, toGranularity: .year)
            var style = Date.FormatStyle(locale: locale, calendar: calendar).day().month(.abbreviated)
            if !isThisYear { style = style.year() }
            let day = calendar.isDate(asked.date, inSameDayAs: now) ? "today" : "on \(asked.date.formatted(style))"
            return "You asked this \(day): “\(asked.text.split(whereSeparator: \.isWhitespace).joined(separator: " "))”"
        }
    }

    private static func tip(for whisper: Whisper) -> String {
        switch whisper {
        case .number: "Copy the Result"
        case .asked: "Open That Chat"
        }
    }
}

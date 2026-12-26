import AppKit
import AsideCore
import SwiftUI

/// One question in a bubble on the right, with its answer or problem below on the left.
struct TurnView: View {
    let turn: Turn
    /// The part of the answer typed out so far.
    let answer: String
    let status: String?
    let textSize: Double
    let isFinished: Bool
    let isLast: Bool
    let copier: Copier
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !turn.attachments.isEmpty {
                AttachmentsView(attachments: turn.attachments, textSize: textSize)
                    .padding(.bottom, -4)
            }
            if let quote = turn.quote {
                QuotePreview(quote: quote, textSize: textSize)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 80)
                    .padding(.bottom, -4)
            }
            Text(turn.question)
                .accessibilityLabel("You asked: \(turn.question)")
                .font(.system(size: textSize))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(nsColor: .labelColor).opacity(0.12), in: .rect(cornerRadius: 15))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 80)
            ForEach(Array(AnswerBlock.parse(answer).enumerated()), id: \.offset) { index, block in
                switch block {
                case .text(let text):
                    Text(Self.format(text)).font(.system(size: textSize)).lineSpacing(3)
                case .code(let language, let code):
                    CodeView(language: language, code: code, textSize: textSize, id: "\(turn.id)-\(index)", copier: copier)
                }
            }
            if let status {
                Text(status).font(.system(size: textSize)).foregroundStyle(Color(nsColor: .labelColor))
            }
            if isFinished, !turn.answer.isEmpty {
                CopyButton(text: turn.answer, id: "\(turn.id)", textSize: textSize, copier: copier)
                    .padding(.vertical, -6)
                    .help("Copy the answer (Cmd+Shift+C)")
                    // After a problem, the button below the answer does the same.
                    .modifier(RetryModifier(isShown: isLast && turn.problem == nil, textSize: textSize, onRetry: onRetry))
            }
            if let problem = turn.problem {
                ProblemView(problem: problem, textSize: textSize, onRetry: onRetry)
            }
        }
        .textSelection(.enabled)
    }

    /// Links are underlined in the text colour, because blue is hard to read on glass.
    private static func format(_ text: String) -> AttributedString {
        var result = AnswerBlock.format(text)
        for run in result.runs where run.link != nil {
            result[run.range].foregroundColor = Color(nsColor: .labelColor)
            result[run.range].underlineStyle = .single
        }
        return result
    }
}

private struct CodeView: View {
    let language: String
    let code: String
    let textSize: Double
    let id: String
    let copier: Copier

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language).foregroundStyle(Color(nsColor: .labelColor))
                Spacer()
                CopyButton(text: code, id: id, textSize: textSize, copier: copier)
                    .padding(.vertical, -5)
            }
            .font(.system(size: textSize - 2, weight: .medium))
            ScrollView(.horizontal) {
                Text(code).font(.system(size: textSize - 1, design: .monospaced)).lineSpacing(3)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 10, trailing: 12))
        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 10))
        .padding(.vertical, 4)
    }
}

private struct ProblemView: View {
    let problem: Problem
    let textSize: Double
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(problem.title).fontWeight(.semibold)
                Text(problem.message).foregroundStyle(Color(nsColor: .labelColor))
            }
            .font(.system(size: textSize))
            Spacer(minLength: 0)
            Button(action: act) {
                Text(actionTitle)
                    .font(.system(size: textSize - 2, weight: .medium))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Color(nsColor: .labelColor).opacity(0.08), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    private var actionTitle: String {
        switch problem {
        case .notInstalled: "Get Claude Code"
        case .loggedOut: "Open Terminal"
        default: "Try again"
        }
    }

    private func act() {
        switch problem {
        case .notInstalled:
            NSWorkspace.shared.open(URL(string: "https://code.claude.com")!)
        case .loggedOut:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
        default:
            onRetry()
        }
    }
}

extension Problem {
    var title: String {
        switch self {
        case .notInstalled: "Claude Code isn't installed"
        case .loggedOut: "You're logged out"
        case .offline: "You're offline"
        case .limitReached: "You've hit your usage limit"
        case .other: "Something went wrong"
        }
    }

    var message: String {
        switch self {
        case .notInstalled: "Aside needs it to answer your questions."
        case .loggedOut: "Run claude in Terminal and log in."
        case .offline: "Connect to the internet, then try again."
        case .limitReached(.some(let date)): "You can ask again after \(Self.format(date))."
        case .limitReached(nil): "Try again later."
        case .other(let message): message
        }
    }

    private static func format(_ date: Date) -> String {
        let isToday = Calendar.current.isDateInToday(date)
        return date.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened)
    }
}

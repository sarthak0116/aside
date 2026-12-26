import AppKit
import AsideCore
import SwiftUI

/// One question with its answer or problem.
struct TurnView: View {
    let turn: Turn
    let status: String?
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(turn.question)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            ForEach(Array(AnswerBlock.parse(turn.answer).enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text):
                    Text(AnswerBlock.format(text)).font(.system(size: 15)).lineSpacing(4)
                case .code(let language, let code):
                    CodeView(language: language, code: code)
                }
            }
            if let status {
                Text(status).font(.system(size: 15)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            if let problem = turn.problem {
                ProblemView(problem: problem, onRetry: onRetry)
            }
        }
        .textSelection(.enabled)
    }
}

private struct CodeView: View {
    let language: String
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language).foregroundStyle(Color(nsColor: .secondaryLabelColor))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                } label: {
                    Text("Copy").foregroundStyle(Color(nsColor: .labelColor))
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 13, weight: .medium))
            ScrollView(.horizontal) {
                Text(code).font(.system(size: 13, design: .monospaced)).lineSpacing(5)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 14))
        .padding(.vertical, 4)
    }
}

private struct ProblemView: View {
    let problem: Problem
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(message).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            .font(.system(size: 15))
            Spacer(minLength: 0)
            Button(action: act) {
                Text(actionTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .padding(.horizontal, 15)
                    .frame(height: 32)
                    .background(Color(nsColor: .labelColor).opacity(0.08), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    private var title: String {
        switch problem {
        case .notInstalled: "Claude Code isn't installed"
        case .loggedOut: "You're logged out"
        case .offline: "You're offline"
        case .limitReached: "You've hit your usage limit"
        case .other: "Something went wrong"
        }
    }

    private var message: String {
        switch problem {
        case .notInstalled: "Aside needs it to answer your questions."
        case .loggedOut: "Run claude in Terminal and log in."
        case .offline: "Connect to the internet, then try again."
        case .limitReached(.some(let date)): "You can ask again after \(Self.format(date))."
        case .limitReached(nil): "Try again later."
        case .other(let message): message
        }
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

    private static func format(_ date: Date) -> String {
        let isToday = Calendar.current.isDateInToday(date)
        return date.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened)
    }
}

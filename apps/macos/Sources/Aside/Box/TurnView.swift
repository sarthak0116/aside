import AppKit
import AsideCore
import SwiftUI

/// One question in a bubble on the right, with its answer or problem below on the left.
struct TurnView: View {
    let turn: Turn
    /// The part of the answer typed out so far.
    let answer: String
    let status: String?
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(turn.question)
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(nsColor: .labelColor).opacity(0.12), in: .rect(cornerRadius: 15))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 80)
            ForEach(Array(AnswerBlock.parse(answer).enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text):
                    Text(AnswerBlock.format(text)).font(.system(size: 13)).lineSpacing(3)
                case .code(let language, let code):
                    CodeView(language: language, code: code)
                }
            }
            if let status {
                Text(status).font(.system(size: 13)).foregroundStyle(Color(nsColor: .secondaryLabelColor))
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
        VStack(alignment: .leading, spacing: 6) {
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
            .font(.system(size: 11, weight: .medium))
            ScrollView(.horizontal) {
                Text(code).font(.system(size: 12, design: .monospaced)).lineSpacing(3)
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
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(message).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            .font(.system(size: 13))
            Spacer(minLength: 0)
            Button(action: act) {
                Text(actionTitle)
                    .font(.system(size: 11, weight: .medium))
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

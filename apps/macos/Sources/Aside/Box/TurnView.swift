import AppKit
import AsideCore
import SwiftUI

/// One question in a bubble on the right, with its answer or problem below on the left.
struct TurnView: View {
    let turn: Turn
    let onFollow: ([AnswerStep]) -> Void
    let onEdit: () -> Void
    /// The part of the answer typed out so far.
    let answer: String
    let status: Status?
    /// What Claude waits for.
    let request: Request?
    let shownCode: ShownCode
    let onAnswer: (Request, Bool) -> Void
    /// Sends the question of a button in a panel. Nil while Claude is answering.
    let onAsk: ((String) -> Void)?
    let onPeel: (Peel, PanelState) -> Void
    /// The selected text that this answer is about.
    let original: Quote?
    let rewrites: Rewrites
    /// Nil if a rewrite cannot take the place of the selected text.
    let onSwapIn: ((Int, String) -> Void)?
    let isSlow: Bool
    let textSize: Double
    let formulaWidth: Double
    let isFinished: Bool
    let isLast: Bool
    let flight: Flight
    let copier: Copier
    let onRetry: () -> Void
    /// Nil if this answer did not replace another one.
    let onBringBack: (() -> Void)?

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
                // Text that can be selected ignores a label of its own.
                .accessibilityElement(children: .combine)
                .accessibilityLabel("You asked: \(turn.question)")
                .accessibilityAddTraits(.isHeader)
                .font(.system(size: textSize))
                .padding(.horizontal, Flight.bubblePadding.width)
                .padding(.vertical, Flight.bubblePadding.height)
                .background(Color(nsColor: .labelColor).opacity(0.12 * flight.progress), in: .rect(cornerRadius: 15))
                .modifier(FlightGlass(animatableData: flight.progress))
                .modifier(flight)
                .modifier(EditableQuestion(isEditable: isLast && isFinished, onEdit: onEdit))
            ForEach(Array(AnswerBlock.parse(answer).enumerated()), id: \.offset) { index, block in
                switch block {
                case .text(let text):
                    AnswerText(text: text, textSize: textSize, formulaWidth: formulaWidth)
                // This may become a drawing, so do not show an empty code block first.
                case .code(let language, "") where ["svg", "panel", "rewrite"].contains { $0.hasPrefix(language) }: EmptyView()
                case .list(let items):
                    ListView(items: items, textSize: textSize, formulaWidth: formulaWidth)
                case .table(let rows):
                    TableView(rows: rows, textSize: textSize, formulaWidth: formulaWidth)
                case .quote(let text):
                    AnswerText(text: text, textSize: textSize, formulaWidth: formulaWidth)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color(nsColor: .labelColor).opacity(0.25)).frame(width: 3)
                        }
                case .rule:
                    Color(nsColor: .separatorColor).frame(height: 1).padding(.vertical, 4)
                case .code(let language, let code):
                    CodeView(language: language, code: code, textSize: textSize, id: "\(turn.id)-\(index)", copier: copier)
                case .math(let latex):
                    FormulaView(latex: latex, textSize: textSize)
                case .rewrite(let text, let isComplete):
                    RedlineView(
                        text: text, original: original, isComplete: isComplete, isFinished: isFinished && answer == turn.answer,
                        isLast: isLast, textSize: textSize, id: Rewrites.id(of: turn, at: index), rewrites: rewrites, copier: copier,
                        onSwapIn: onSwapIn.map { swapIn in { swapIn(index, text) } }
                    )
                case .panel(let json, let isComplete):
                    PanelView(
                        json: isComplete ? json : nil, isFinished: isFinished && answer == turn.answer, textSize: textSize, onAsk: onAsk,
                        onPeel: onPeel
                    )
                case .drawing(let svg, let isComplete):
                    DrawingView(
                        svg: isComplete ? svg : nil, isFinished: isFinished && answer == turn.answer,
                        textSize: textSize, id: "\(turn.id)-\(index)", copier: copier
                    )
                }
            }
            if isSlow {
                SlowView(textSize: textSize, onRetry: onRetry)
                    .transition(.appearing)
            } else if let request {
                RequestView(request: request, textSize: textSize, code: shownCode, copier: copier) { onAnswer(request, $0) }
                    .transition(.appearing)
            } else if status == .stopped {
                StatusView(status: .stopped, textSize: textSize)
            }
            if isWorking || showsCopy || showsRetry {
                foot
                    // One height for all it shows, so nothing moves when the answer is done.
                    .frame(height: max(24, textSize + 9) - 12)
                    // Further away than a paragraph, so the buttons do not look like part of the answer.
                    .padding(.top, 6)
                    .opacity(flight.progress)
                    .followsFlight(flight)
                    .transition(.appearing)
            }
            if let problem = turn.problem {
                ProblemView(problem: problem, textSize: textSize, showsAction: isLast, onRetry: onRetry)
                    .opacity(flight.progress)
                    .followsFlight(flight)
                    .transition(.appearing)
            }
        }
        .textSelection(.enabled)
    }

    /// The orb stays in its place below the newest answer. Beside it is what Claude is doing, and then the buttons.
    private var foot: some View {
        HStack(spacing: 6) {
            if isLast {
                StatusSymbol(status: isWorking ? status : nil, size: textSize)
                    .frame(width: textSize + 3, height: textSize + 3)
                    .accessibilityHidden(true)
            }
            if isWorking, let status, !status.title.isEmpty {
                Text(status.title)
                    .font(.system(size: textSize))
                    .contentTransition(.opacity)
                    .animation(Motion.fading, value: status)
                    .transition(.makingRoom)
            }
            if showsCopy {
                CopyButton(label: "Copy Answer", keys: isLast ? "⇧⌘C" : "", id: "\(turn.id)", textSize: textSize, copier: copier) {
                    copier.copy(answer: turn.answer, id: "\(turn.id)")
                }
                    .padding(.vertical, -6)
                    .modifier(FollowModifier(answer: turn.answer, textSize: textSize, onFollow: onFollow))
                    // After a problem, the button below the answer does the same.
                    .modifier(RetryModifier(isShown: isLast && turn.problem == nil, buttons: retryButtons))
                    // Lines the first symbol up with the text.
                    .padding(.leading, -6)
                    // Paler than the answer.
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .transition(.appearing)
            } else if showsRetry {
                // The answer is only a drawing or has a rewrite, which have their own buttons, or was stopped before its first word.
                retryButtons
                    .padding(.leading, -6)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .transition(.appearing)
            }
        }
    }

    private var retryButtons: RetryButtons { RetryButtons(textSize: textSize, onRetry: onRetry, onBringBack: onBringBack) }

    private var isWorking: Bool {
        guard let status, status != .stopped, !isSlow, request == nil else { return false }
        guard status == .writing else { return true }
        // These show an orb of their own until they are complete.
        return switch AnswerBlock.parse(answer).last {
        case .drawing(_, isComplete: false), .panel(_, isComplete: false): false
        default: true
        }
    }

    private var showsCopy: Bool {
        isFinished && !turn.answer.isEmpty && AnswerBlock.onlyDrawing(in: turn.answer) == nil && AnswerBlock.rewrite(in: turn.answer) == nil
    }

    private var showsRetry: Bool { isFinished && isLast && turn.problem == nil && !showsCopy }
}

/// Lines that wrap stay to the right of the bullet or number. A single `Text` cannot do that.
private struct ListView: View {
    let items: [ListItem]
    let textSize: Double
    let formulaWidth: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(item.marker).monospacedDigit().frame(minWidth: markerWidth(of: item), alignment: .leading)
                    AnswerText(text: item.text, textSize: textSize, formulaWidth: formulaWidth)
                }
                .padding(.leading, Double(item.indent) * textSize / 2)
                // Combining would hide links from VoiceOver.
                .accessibilityElement(children: item.text.contains("http") ? .contain : .combine)
            }
        }
        .font(.system(size: textSize))
    }

    /// The same for all items of one level, so that 9 and 10 line up.
    private func markerWidth(of item: ListItem) -> Double {
        Double(items.filter { $0.indent == item.indent }.map(\.marker.count).max() ?? 0) * textSize * 0.55
    }
}

/// Long cells wrap inside their column.
private struct TableView: View {
    let rows: [[String]]
    let textSize: Double
    let formulaWidth: Double

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        // Empty text has no baseline, which would push the rest of its row up.
                        AnswerText(text: cell.isEmpty ? " " : cell, textSize: textSize, formulaWidth: formulaWidth)
                            .bold(index == 0)
                    }
                }
                if index == 0 { Color(nsColor: .separatorColor).frame(height: 1).gridCellUnsizedAxes(.horizontal) }
            }
        }
    }
}

struct CodeView: View {
    let language: String
    let code: String
    let textSize: Double
    let id: String
    let copier: Copier

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(language)
                Spacer()
                CopyButton(label: "Copy Code", id: id, textSize: textSize, copier: copier) { copier.copy(code, id: id) }
                    .padding(.vertical, -5)
                    .padding(.trailing, -6)
            }
            .font(.system(size: textSize - 2, weight: .medium))
            ScrollView(.horizontal) {
                CodeText(language: language, code: code, textSize: textSize)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // Long lines run to the edge of the block, which shows that there is more.
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .padding(.horizontal, -12)
        }
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 10, trailing: 12))
        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 10))
        .padding(.vertical, 4)
    }
}

private struct ProblemView: View {
    let problem: Problem
    let textSize: Double
    /// Only the newest question can be asked again.
    let showsAction: Bool
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(problem.title).fontWeight(.semibold)
                Text(problem.message)
            }
            .font(.system(size: textSize))
            Spacer(minLength: 0)
            if showsAction {
                VStack(alignment: .trailing, spacing: 6) {
                    CapsuleButton(title: actionTitle, textSize: textSize, action: act)
                    // The button above only opens another app. The user comes back here afterwards.
                    if problem == .notInstalled || problem == .loggedOut { CapsuleButton(title: "Try Again", textSize: textSize, action: onRetry) }
                }
            }
        }
        .padding(.top, 4)
    }

    private var actionTitle: String {
        switch problem {
        case .notInstalled: "Get Claude Code"
        case .loggedOut: "Open Terminal"
        default: "Try Again"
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
        case .notInstalled: "Can't find Claude Code"
        case .loggedOut: "You're logged out"
        case .offline: "You're offline"
        case .limitReached: "You've hit your usage limit"
        case .other: "Something went wrong"
        }
    }

    var message: String {
        switch self {
        case .notInstalled: "Install it and log in, then try again."
        case .loggedOut: "Type claude in Terminal, press Return and log in. Then try again."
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

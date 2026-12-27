import AsideCore
import SwiftUI

/// The steps of one answer, and the step on screen.
final class StepsState: ObservableObject {
    @Published private(set) var steps: [AnswerStep] = []
    @Published private(set) var index = 0
    /// Gets what VoiceOver should say about the new step.
    var onStep: (String) -> Void = { _ in }
    var onHeightChange: (CGFloat) -> Void = { _ in }

    var isLast: Bool { index == steps.count - 1 }

    func start(_ steps: [AnswerStep]) {
        index = 0
        self.steps = steps
        move(by: 0)
    }

    func move(by count: Int) {
        guard steps.indices.contains(index + count) else { return }
        index += count
        onStep("Step \(index + 1) of \(steps.count). \(AnswerBlock.plainText(steps[index].text))")
    }
}

/// One step at a time, in a box of one to three lines.
struct StepsView: View {
    @ObservedObject var steps: StepsState
    @ObservedObject var box: BoxState
    @ObservedObject var copier: Copier
    let onClose: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 10) {
            if steps.steps.indices.contains(steps.index) { row(for: steps.steps[steps.index]) }
        }
        .foregroundStyle(Color(nsColor: .labelColor))
        .padding(EdgeInsets(top: 9, leading: 16, bottom: 9, trailing: 10))
        .frame(width: BoxView.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { steps.onHeightChange($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        // The same tint as the box.
        .background {
            GeometryReader { view in
                Color(nsColor: .windowBackgroundColor)
                    .opacity(contrast == .increased || reduceTransparency ? max(box.glassTint, 0.85) : box.glassTint)
                    .clipShape(.rect(cornerRadius: BoxPanel.cornerRadius(forHeight: view.size.height)))
            }
        }
    }

    @ViewBuilder private func row(for step: AnswerStep) -> some View {
        Text("\(steps.index + 1) of \(steps.steps.count)")
            .font(.system(size: box.textSize - 2, weight: .medium).monospacedDigit())
            .fixedSize()
        Text(Self.format(step.text))
            .font(.system(size: box.textSize))
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(AnswerBlock.plainText(step.markdown))
        if let code = step.code {
            let id = "step-\(steps.index)"
            textButton(copier.copiedID == id ? "Copied" : "Copy") { copier.copy(code, id: id) }
                .help("Copy the code in this step")
        }
        HStack(spacing: 2) {
            iconButton("chevron.left", "Previous Step") { steps.move(by: -1) }
                .disabled(steps.index == 0)
                .opacity(steps.index == 0 ? 0.3 : 1)
            if steps.isLast {
                textButton("Done", action: onClose)
            } else {
                iconButton("chevron.right", "Next Step") { steps.move(by: 1) }
            }
            iconButton("xmark", "Back to the Chat", action: onClose)
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: box.textSize - 2, weight: .medium))
                .frame(minHeight: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    /// Links stay in the chat, because a click here should only move between steps.
    private static func format(_ text: String) -> AttributedString {
        var result = AnswerBlock.format(text)
        result.link = nil
        return result
    }
}

/// Adds a Follow button beside the Copy button if the answer is a list of steps.
struct FollowModifier: ViewModifier {
    let answer: String
    let textSize: Double
    let onFollow: ([AnswerStep]) -> Void

    func body(content: Content) -> some View {
        HStack(spacing: 14) {
            content
            // Looks for steps only when the answer changes, not each time the chat is drawn.
            FollowButton(answer: answer, textSize: textSize, onFollow: onFollow).equatable()
        }
    }
}

private struct FollowButton: View, Equatable {
    let answer: String
    let textSize: Double
    let onFollow: ([AnswerStep]) -> Void

    static func == (old: Self, new: Self) -> Bool { old.answer == new.answer && old.textSize == new.textSize }

    var body: some View {
        let steps = AnswerStep.parse(answer)
        if !steps.isEmpty {
            Button { onFollow(steps) } label: {
                Text("Follow")
                    .font(.system(size: textSize - 2, weight: .medium))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .frame(minHeight: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.vertical, -6)
            .help("Show one step at a time over your other apps")
        }
    }
}

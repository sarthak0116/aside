import AppKit
import AsideCore
import SwiftUI

/// The changes in the rewrites of a chat, and which of them the user took back.
final class Rewrites: ObservableObject {
    @Published private(set) var redlines: [String: Redline] = [:]
    @Published private(set) var takenBack: [String: Set<Int>] = [:]

    /// The place of a rewrite in its answer is part of the name, because an answer can have several.
    static func id(of turn: Turn, at index: Int) -> String { "\(turn.id)-\(index)" }

    @MainActor func compare(_ original: String, with text: String, id: String) async {
        guard redlines[id] == nil else { return }
        redlines[id] = await Task.detached(priority: .userInitiated) { Redline(from: original, to: text) }.value
    }

    func toggle(_ change: Int, in id: String) {
        takenBack[id, default: []].formSymmetricDifference([change])
        NSApp?.keyWindow?.announce(takenBack[id]?.contains(change) == true ? "Taken back" : "Changed")
    }

    /// The text that the user sees, without what is struck.
    func result(of id: String, for text: String) -> String {
        redlines[id]?.text(without: takenBack[id] ?? []) ?? text
    }
}

/// A new version of the selected text, with its changes marked. A click on a change takes it back.
struct RedlineView: View {
    private static let scheme = "aside-change"

    let text: String
    /// Nil if nothing was selected.
    let original: Quote?
    /// False while it arrives, or if it was cut off.
    let isComplete: Bool
    let isFinished: Bool
    let isLast: Bool
    let textSize: Double
    let id: String
    @ObservedObject var rewrites: Rewrites
    let copier: Copier
    /// Nil if the text cannot take the place of the selection.
    let onSwapIn: (() -> Void)?

    var body: some View {
        let redline = rewrites.redlines[id]
        let takenBack = rewrites.takenBack[id] ?? []
        VStack(alignment: .leading, spacing: 8) {
            Text(redline.map { Self.format($0, without: takenBack) } ?? AttributedString(text))
                .font(.system(size: textSize))
                .lineSpacing(3)
                .environment(\.openURL, OpenURLAction { url in
                    guard let change = Self.change(in: url) else { return .discarded }
                    rewrites.toggle(change, in: id)
                    return .handled
                })
            if isFinished {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let redline {
                            if redline.isTooDifferent {
                                Text("Too different to show the changes")
                            } else {
                                // It can wrap, and the buttons would move with its height.
                                SteadyText(
                                    text: Self.summary(changeCount: redline.changeCount, takenBack: takenBack.count),
                                    widest: [Self.summary(changeCount: redline.changeCount, takenBack: 0)]
                                )
                            }
                        }
                        // Pasted over the selection, it would delete the rest.
                        if original?.isShortened == true { Text("This is only the first part of your text.") }
                    }
                    .font(.system(size: textSize - 2, weight: .medium))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    Spacer(minLength: 8)
                    CopyButton(label: "Copy New Text", keys: isLast ? "⇧⌘C" : "", id: id, textSize: textSize, copier: copier) {
                        copier.copy(rewrites.result(of: id, for: text), id: id)
                    }
                    if isComplete, let onSwapIn, redline?.changeCount != 0 {
                        CapsuleButton(title: "Copy to Replace", textSize: textSize, isMain: true, action: onSwapIn)
                            .tip("Copy It and Go Back to Your Selection", keys: isLast ? "⌘↩" : "")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 10))
        .padding(.vertical, 4)
        .task(id: isFinished && isComplete) {
            if isFinished, isComplete, let original { await rewrites.compare(original.text, with: text, id: id) }
        }
    }

    static func summary(changeCount: Int, takenBack: Int) -> String {
        switch (changeCount, takenBack) {
        case (0, _): "Nothing changed"
        case (1, 0): "1 change. Click it to take it back."
        case (_, 0): "\(changeCount) changes. Click one to take it back."
        default: "\(changeCount - takenBack) of \(changeCount) changes kept"
        }
    }

    /// What is struck is not in the text, and what is underlined is, so the marks do not depend on color. Each change is a
    /// link, so the text stays one piece that wraps and can be selected, and VoiceOver finds the changes.
    static func format(_ redline: Redline, without takenBack: Set<Int>) -> AttributedString {
        if redline.isTooDifferent { return AttributedString(redline.text(without: [])) }
        return redline.parts.reduce(into: AttributedString()) { result, part in
            switch part {
            case .same(let text): result += AttributedString(text)
            case .change(let id, let old, let new):
                let isTakenBack = takenBack.contains(id)
                for (text, isIn) in [(old, isTakenBack), (new, !isTakenBack)] where !text.isEmpty {
                    // A line break that is not in the text must not break the line, but both must be seen.
                    let isBlank = text.allSatisfy(\.isNewline)
                    var mark = AttributedString(isIn ? (isBlank ? "↵" + text : text) : String(text.map { $0.isNewline ? "↵" : $0 }))
                    mark.link = URL(string: "\(scheme):\(id)")
                    mark.foregroundColor = Color(nsColor: isIn ? .textColor : .secondaryLabelColor)
                    if isIn { mark.underlineStyle = .single } else { mark.strikethroughStyle = .single }
                    if isIn, !isTakenBack { mark.backgroundColor = Color(nsColor: .systemGreen).opacity(0.18) }
                    result += mark
                }
            }
        }
    }

    static func change(in url: URL) -> Int? {
        url.scheme == scheme ? Int(url.absoluteString.dropFirst(scheme.count + 1)) : nil
    }
}

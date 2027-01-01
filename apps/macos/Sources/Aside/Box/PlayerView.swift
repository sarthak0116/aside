import AsideCore
import SwiftUI

/// Code that runs one step at a time, with its data as a picture.
struct PlayerView: View {
    @ObservedObject var state: PlayerState
    let textSize: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !state.player.inputs.isEmpty { inputs }
            if let problem = state.problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: textSize - 1, weight: .medium))
            }
            // Without the inputs, where the arrow keys move the cursor.
            VStack(alignment: .leading, spacing: 10) {
                code
                if let steps = state.steps, let step = state.step {
                    PlayerDataView(state: state, steps: steps.steps, step: step, textSize: textSize)
                    note(of: step, in: steps)
                    PlayerVariables(vars: step.vars, steps: steps.steps, textSize: textSize)
                    controls(steps.steps.count)
                }
            }
            .modifier(PlayerKeys(state: state))
        }
        .task { await state.start() }
    }

    private var inputs: some View {
        VStack(spacing: 8) {
            ForEach(Array(state.player.inputs.enumerated()), id: \.offset) { place, input in
                HStack(spacing: 8) {
                    Text(input.label.text)
                    TextField(input.label.text, text: Binding(get: { state.texts[place] }, set: { text in
                        guard text != state.texts[place] else { return }
                        state.texts[place] = text
                        Task { await state.change() }
                    }))
                    .textFieldStyle(.plain)
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .frame(height: textSize + 11)
                    .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 6))
                    if input == state.player.shuffled {
                        IconButton(symbol: "shuffle", label: "Shuffle", size: textSize - 1) { Task { await state.shuffle() } }
                    }
                }
            }
        }
    }

    private var code: some View {
        let run = state.player.runs[0]
        let canShowBars = state.step?.array.map(PlayerBars.canShow) == true
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                Text(state.showsScript ? "javascript" : state.player.language)
                Spacer()
                if canShowBars {
                    IconButton(
                        symbol: state.isShowingBars ? "square.split.2x1" : "chart.bar",
                        label: state.isShowingBars ? "Show as Boxes" : "Show as Bars", size: textSize - 1
                    ) { state.showsBars = !state.isShowingBars }
                }
                IconButton(symbol: "curlybraces", label: state.showsScript ? "Show the Code" : "Show the Script", size: textSize - 1) {
                    state.showsScript.toggle()
                }
            }
            .font(.system(size: textSize - 2, weight: .medium))
            // The script has other lines than the code.
            PlayerCodeView(
                code: state.showsScript ? run.script : run.code, language: state.showsScript ? "javascript" : state.player.language,
                line: state.showsScript ? nil : state.step?.line, textSize: textSize
            )
            .id(state.showsScript)
        }
    }

    /// As high as the longest note, so that the buttons below stay under the pointer.
    private func note(of step: PlayerStep, in steps: PlayerSteps) -> some View {
        let isLast = state.index == steps.steps.count - 1
        let cut = "Only the first \(steps.steps.count) steps are shown."
        let longest = steps.steps.map(\.note).max { $0.count < $1.count } ?? ""
        return ZStack(alignment: .topLeading) {
            Text(steps.isCut ? "\(longest) \(cut)" : longest).hidden()
            Text(steps.isCut && isLast ? "\(step.note) \(cut)" : step.note)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controls(_ count: Int) -> some View {
        HStack(spacing: 2) {
            button("backward.end.fill", "First Step", isOn: state.index > 0) { state.move(to: 0) }
            button("chevron.left", "Previous Step", isOn: state.index > 0) { state.move(to: state.index - 1) }
            button(state.isPlaying ? "pause.fill" : "play.fill", state.isPlaying ? "Pause" : "Play", isOn: count > 1) {
                if state.isPlaying { state.pause() } else { state.play() }
            }
            button("chevron.right", "Next Step", isOn: state.index < count - 1) { state.move(to: state.index + 1) }
            // Rounded here, because a slider with steps draws a mark for each.
            Slider(value: Binding(get: { Double(state.index) }, set: { state.move(to: Int($0.rounded())) }), in: 0...Double(max(count - 1, 1))) {
                Text("Step")
            }
            .labelsHidden()
            .controlSize(.small)
            .disabled(count < 2)
            .padding(.horizontal, 6)
            SteadyText(text: "\(state.index + 1) of \(count)", widest: ["\(count) of \(count)"], alignment: .trailing)
                .font(.system(size: textSize - 1, weight: .medium))
                .fixedSize()
            // As wide as the widest speed, so that the slider keeps its width.
            ZStack(alignment: .trailing) {
                ForEach(PlayerState.speeds, id: \.self) { speedPicker(.constant($0)).hidden() }
                speedPicker($state.speed)
            }
        }
    }

    private func speedPicker(_ speed: Binding<Double>) -> some View {
        Picker("Speed", selection: speed) {
            ForEach(PlayerState.speeds, id: \.self) { Text("\($0.formatted())x") }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .buttonStyle(.borderless)
        .fixedSize()
    }

    private func button(_ symbol: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        IconButton(symbol: symbol, label: label, size: textSize - 1, action: action).disabled(!isOn).opacity(isOn ? 1 : 0.3)
    }
}

/// The arrow keys move between the steps after a click on the player. Before that they belong to the input of the box.
private struct PlayerKeys: ViewModifier {
    let state: PlayerState

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { move(by: -1) }
            .onKeyPress(.rightArrow) { move(by: 1) }
    }

    private func move(by count: Int) -> KeyPress.Result {
        state.move(to: state.index + count)
        return .handled
    }
}

/// Code with a mark at the line that runs.
private struct PlayerCodeView: View {
    let code: String
    let language: String
    let line: Int?
    let textSize: Double
    @StateObject private var lines: PlayerCodeLines

    init(code: String, language: String, line: Int?, textSize: Double) {
        (self.code, self.language, self.line, self.textSize) = (code, language, line, textSize)
        _lines = StateObject(wrappedValue: PlayerCodeLines(code, language: language))
    }

    private var lineHeight: Double { textSize + 5 }

    var body: some View {
        GeometryReader { view in
            ScrollViewReader { reader in
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.lines.enumerated()), id: \.offset) { index, text in
                            let isCurrent = index + 1 == line
                            HStack(spacing: 8) {
                                Group {
                                    if isCurrent { Image(systemName: "arrowtriangle.right.fill") } else { Text("\(index + 1)").opacity(0.55) }
                                }
                                .font(.system(size: textSize - 3).monospacedDigit())
                                .frame(width: textSize + 4, alignment: .trailing)
                                Text(text).font(.system(size: textSize - 1, design: .monospaced)).fixedSize()
                                Spacer(minLength: 8)
                            }
                            .frame(height: lineHeight)
                            .background(Color(nsColor: .labelColor).opacity(isCurrent ? 0.12 : 0), in: .rect(cornerRadius: 4))
                            .id(index + 1)
                        }
                    }
                    .frame(minWidth: view.size.width, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
                .onChange(of: line) {
                    // Only down or up. Code that is wide stays where the user has put it.
                    if let line, lines.lines.count > Self.visibleLines, lines.lines.indices.contains(line - 1) { reader.scrollTo(line) }
                }
            }
        }
        .frame(height: lineHeight * Double(min(lines.lines.count, Self.visibleLines)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(code)
    }

    private static let visibleLines = 12
}

/// Colors the code once, and not at each step.
private final class PlayerCodeLines: ObservableObject {
    let lines: [AttributedString]

    init(_ code: String, language: String) {
        let formatter = CodeFormatter()
        let text = formatter.format(code.trimmingCharacters(in: .newlines), language: language)
        lines = text.characters.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { AttributedString(text[$0.startIndex..<$0.endIndex]) }
    }
}

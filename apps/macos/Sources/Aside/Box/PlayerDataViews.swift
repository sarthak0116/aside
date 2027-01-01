import AsideCore
import SwiftUI

/// The data of a step. Each part is as high as it gets in any step, so nothing jumps.
struct PlayerDataView: View {
    @ObservedObject var state: PlayerState
    let steps: [PlayerStep]
    let step: PlayerStep
    let textSize: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let row = step.array {
                PlayerArrayView(
                    row: row, ids: state.ids[state.index], range: state.range, asBars: state.isShowingBars && PlayerBars.canShow(row), textSize: textSize
                )
            }
            if step.calls != nil || step.stack != nil {
                HStack(alignment: .bottom, spacing: 16) {
                    if let calls = step.calls { PlayerPile(title: "Calls", values: calls, most: most(\.calls), textSize: textSize) }
                    if let stack = step.stack { PlayerPile(title: "Stack", values: stack, most: most(\.stack), textSize: textSize) }
                }
            }
            if let queue = step.queue { PlayerQueue(values: queue, textSize: textSize) }
            if let grid = step.grid { PlayerGrid(grid: grid, textSize: textSize) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func most(_ list: KeyPath<PlayerStep, [PlayerValue]?>) -> Int { steps.map { $0[keyPath: list]?.count ?? 0 }.max() ?? 0 }
}

struct PlayerVariables: View {
    let vars: [PlayerStep.Variable]
    let steps: [PlayerStep]
    let textSize: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            row(of: longest).hidden()
            row(of: vars)
        }
    }

    private var longest: [PlayerStep.Variable] {
        func length(_ step: PlayerStep) -> Int { step.vars.reduce(0) { $0 + $1.name.count + $1.value.text.count + 4 } }
        return steps.max { length($0) < length($1) }?.vars ?? []
    }

    private func row(of vars: [PlayerStep.Variable]) -> some View {
        WrappingRow(spacing: 6) {
            ForEach(Array(vars.enumerated()), id: \.offset) { _, variable in
                HStack(spacing: 5) {
                    Text(variable.name)
                    Text(variable.value.text).fontWeight(.bold)
                }
                .font(.system(size: textSize - 1, design: .monospaced))
                .lineLimit(1)
                .padding(.horizontal, 7)
                .frame(height: textSize + 8)
                .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 5))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The calls of a function or a stack, with the newest on top.
private struct PlayerPile: View {
    private static let shown = 8

    let title: String
    let values: [PlayerValue]
    /// The most values it has in any step.
    let most: Int
    let textSize: Double

    var body: some View {
        let height = textSize + 11, hidden = max(values.count - Self.shown, 0)
        VStack(alignment: .leading, spacing: 4) {
            VStack(spacing: 3) {
                Spacer(minLength: 0)
                ForEach(Array(values.enumerated().dropFirst(hidden).reversed()), id: \.offset) { index, value in
                    let isTop = index == values.count - 1
                    Text(value.text)
                        .font(.system(size: textSize - 1, weight: isTop ? .bold : .medium, design: .monospaced))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: 200)
                        .frame(height: height)
                        .background(isTop ? .yellow.opacity(0.45) : Color(nsColor: .labelColor).opacity(0.12), in: .rect(cornerRadius: 6))
                        .transition(.opacity)
                }
            }
            .frame(height: Double(min(most, Self.shown)) * (height + 3))
            .animation(Motion.isReduced ? nil : Motion.fading, value: values)
            Text(hidden > 0 ? "\(title), \(hidden) more below" : values.isEmpty ? "\(title), empty" : title)
                .font(.system(size: textSize - 2, weight: .medium))
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(values.isEmpty ? "Empty" : values.reversed().map(\.text).joined(separator: ", "))
    }
}

private struct PlayerQueue: View {
    let values: [PlayerValue]
    let textSize: Double

    var body: some View {
        HStack(spacing: 6) {
            Text(values.isEmpty ? "Queue, empty" : "Front").font(.system(size: textSize - 2, weight: .medium)).fixedSize()
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                        Text(value.text)
                            .font(.system(size: textSize - 1, weight: index == 0 ? .bold : .medium, design: .monospaced))
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .frame(height: textSize + 11)
                            .background(index == 0 ? .yellow.opacity(0.45) : Color(nsColor: .labelColor).opacity(0.12), in: .rect(cornerRadius: 6))
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(.never)
            .frame(height: textSize + 11)
            .fixedSize(horizontal: values.count < 6, vertical: false)
            if !values.isEmpty { Text("Back").font(.system(size: textSize - 2, weight: .medium)).fixedSize() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Queue")
        .accessibilityValue(values.isEmpty ? "Empty" : values.map(\.text).joined(separator: ", "))
    }
}

private struct PlayerGrid: View {
    let grid: PlayerStep.Grid
    let textSize: Double

    var body: some View {
        let height = textSize + 9
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            ForEach(Array(grid.cells.enumerated()), id: \.offset) { row, cells in
                GridRow {
                    ForEach(Array(cells.enumerated()), id: \.offset) { column, value in
                        let isAt = grid.at.contains([row, column]), isDone = grid.done.contains([row, column])
                        Text(value.text)
                            .font(.system(size: textSize - 2, weight: isAt ? .bold : .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: 44, minHeight: height, maxHeight: height)
                            .background(
                                isAt ? .yellow.opacity(0.6) : isDone ? .green.opacity(0.45) : Color(nsColor: .labelColor).opacity(0.1),
                                in: .rect(cornerRadius: 4)
                            )
                            // Not only by its color.
                            .overlay { if isAt { RoundedRectangle(cornerRadius: 4).strokeBorder(Color(nsColor: .labelColor), lineWidth: 1.5) } }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grid")
        .accessibilityValue(grid.cells.map { $0.map(\.text).joined(separator: ", ") }.joined(separator: "; "))
    }
}

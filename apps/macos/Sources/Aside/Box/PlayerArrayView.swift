import AsideCore
import SwiftUI

/// An array as bars, where the height is the value, or as boxes, where the place matters more.
struct PlayerArrayView: View {
    private static let barHeight = 110.0

    let row: PlayerStep.Row
    /// Which value stands at each place. A value that moves keeps its id, so it slides.
    let ids: [Int]
    /// The same for all steps, so that bars keep their size while the code runs.
    let range: ClosedRange<Double>
    let asBars: Bool
    let textSize: Double

    var body: some View {
        GeometryReader { view in
            let count = Double(max(row.values.count, 1))
            let width = min(max(view.size.width / count, asBars ? 0 : textSize * 1.7), 44)
            ScrollView(.horizontal) {
                ZStack(alignment: .topLeading) {
                    if asBars, range.lowerBound < 0 {
                        Color(nsColor: .labelColor).opacity(0.3).frame(width: width * count, height: 1).offset(y: zero)
                    }
                    ForEach(places, id: \.id) { place in
                        column(at: place.index, width: width).offset(x: width * Double(place.index))
                    }
                    // These belong to a place and not to a value, so they do not slide with it.
                    ForEach(Array(row.values.indices), id: \.self) { index in
                        marks(at: index, width: width).offset(x: width * Double(index), y: top)
                    }
                }
                .frame(width: width * count, height: height, alignment: .topLeading)
                .frame(minWidth: view.size.width)
                .animation(Motion.isReduced ? nil : Motion.moving, value: ids)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(.never)
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.values.isEmpty ? "Empty" : row.values.map(\.text).joined(separator: ", "))
        .accessibilityValue(row.pointers.map { "\($0.name) at \(row.values[$0.index].text)" }.joined(separator: ", "))
    }

    /// In the order of the ids, because SwiftUI slides only what keeps its place in the list.
    private var places: [(id: Int, index: Int)] {
        zip(ids, row.values.indices).map { (id: $0, index: $1) }.sorted { $0.id < $1.id }
    }

    private var lineHeight: Double { textSize + 3 }
    private var showsValues: Bool { row.values.count <= 20 }
    private var boxHeight: Double { textSize + 15 }
    /// Where the marks begin.
    private var top: Double { asBars ? Self.barHeight + (showsValues ? lineHeight : 0) + 3 : boxHeight + 3 }
    private var height: Double { top + 2 * lineHeight }
    private var zero: Double { range.upperBound / (range.upperBound - range.lowerBound) * Self.barHeight }

    @ViewBuilder private func column(at index: Int, width: Double) -> some View {
        let value = row.values[index]
        Group {
            if asBars, case .number(let number) = value {
                let height = PlayerBars.height(number, in: range, of: Self.barHeight)
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: min(4, width / 4))
                        .fill(color(at: index))
                        .frame(width: max(width - (width > 12 ? 4 : 1), 1), height: height)
                        .offset(y: number < 0 ? zero : zero - height)
                    if showsValues { label(value.text, width: width).offset(y: Self.barHeight + 2) }
                }
            } else {
                label(value.text, width: width - 6)
                    .frame(width: width - 3, height: boxHeight)
                    .background(color(at: index), in: .rect(cornerRadius: 6))
                    .frame(width: width)
            }
        }
        .frame(width: width, alignment: .top)
        .opacity(row.dim.contains(index) ? 0.4 : 1)
    }

    private func label(_ text: String, width: Double) -> some View {
        Text(text).font(.system(size: textSize - 1, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).frame(width: width)
    }

    /// Says the same as the colors, for those who cannot tell them apart.
    private func marks(at index: Int, width: Double) -> some View {
        VStack(spacing: 0) {
            Group {
                if let symbol = symbol(at: index) { Image(systemName: symbol) }
            }
            .font(.system(size: min(textSize - 4, width), weight: .semibold))
            .frame(height: lineHeight)
            Text(row.pointers.filter { $0.index == index }.map(\.name).joined(separator: " "))
                .font(.system(size: textSize - 2, weight: .medium, design: .monospaced))
                .fixedSize()
                .frame(height: lineHeight)
        }
        .frame(width: width)
    }

    private func symbol(at index: Int) -> String? {
        if row.swap.contains(index) { return "arrow.left.arrow.right" }
        if row.compare.contains(index) { return "arrowtriangle.up.fill" }
        if row.pivot.contains(index) { return "diamond.fill" }
        return row.done.contains(index) ? "checkmark" : nil
    }

    private func color(at index: Int) -> Color {
        if row.swap.contains(index) { return .red.opacity(0.75) }
        if row.compare.contains(index) { return .yellow.opacity(0.75) }
        if row.pivot.contains(index) { return .purple.opacity(0.65) }
        return row.done.contains(index) ? .green.opacity(0.65) : Color(nsColor: .labelColor).opacity(asBars ? 0.25 : 0.12)
    }
}

enum PlayerBars {
    /// From the lowest to the highest value of all steps, with zero in it, or the heights would mislead.
    static func range(of steps: [PlayerStep]) -> ClosedRange<Double> {
        let numbers = steps.flatMap { $0.array?.values ?? [] }.compactMap { if case .number(let number) = $0 { number } else { nil } }
        let low = min(numbers.min() ?? 0, 0), high = max(numbers.max() ?? 0, 0)
        return low...(low == high ? 1 : high)
    }

    static func height(_ value: Double, in range: ClosedRange<Double>, of height: Double) -> Double {
        max(2, abs(value) / (range.upperBound - range.lowerBound) * height)
    }

    static func canShow(_ row: PlayerStep.Row) -> Bool { !row.values.isEmpty && row.values.allSatisfy(\.isNumber) }
}

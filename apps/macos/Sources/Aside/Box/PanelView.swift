import AsideCore
import Charts
import SwiftUI

/// Draws a panel as separate pieces of glass, like Control Center.
struct PanelView: View {
    /// Nil until the whole panel has arrived.
    let json: String?
    let isFinished: Bool
    let textSize: Double
    let onAsk: ((String) -> Void)?
    let onPeel: (Peel, PanelState) -> Void

    var body: some View {
        if let json, let panel = Panel(json: json) {
            PanelContent(state: PanelState(panel), panel: panel, textSize: textSize, onAsk: onAsk, onPeel: onPeel)
                .transition(.appearing)
        } else if json == nil, !isFinished {
            StatusView(status: .arranging, textSize: textSize)
        } else {
            Text(json == nil ? "This view was not finished." : "This view can't be shown.").font(.system(size: textSize))
        }
    }
}

/// What the user has set. It lives here because `@State` needs full Xcode.
/// A panel keeps it when the user takes it out of the chat.
final class PanelState: ObservableObject {
    enum Place { case chat, moving, desktop }

    let panel: Panel
    @Published var place = Place.chat
    @Published var values: PanelValues
    /// The boxes the user has ticked or cleared, by the place of the item and the row.
    @Published var ticks: [[Int]: Bool] = [:]
    private var players: [Int: PlayerState] = [:]

    init(_ panel: Panel) {
        self.panel = panel
        values = PanelValues(panel)
    }

    func player(_ player: Player, at place: Int) -> PlayerState {
        if let state = players[place] { return state }
        let state = PlayerState(player)
        players[place] = state
        return state
    }
}

struct PanelContent: View {
    let panel: Panel
    let textSize: Double
    let onAsk: ((String) -> Void)?
    /// Nil outside the chat.
    let onPeel: ((Peel, PanelState) -> Void)?
    /// Nil in the chat.
    let onClose: (() -> Void)?
    @StateObject private var state: PanelState

    init(
        state: @autoclosure @escaping () -> PanelState, panel: Panel, textSize: Double, onAsk: ((String) -> Void)?,
        onPeel: ((Peel, PanelState) -> Void)?, onClose: (() -> Void)? = nil
    ) {
        (self.panel, self.textSize, self.onAsk, self.onPeel, self.onClose) = (panel, textSize, onAsk, onPeel, onClose)
        _state = StateObject(wrappedValue: state())
    }

    private enum Piece {
        case item(Panel.Item)
        /// Inputs and their results belong together, so they share one piece of glass.
        case form([Panel.Item])
    }

    private var pieces: [Piece] {
        panel.items.reduce(into: []) { pieces, item in
            switch item {
            case .input, .result:
                if case .form(let items) = pieces.last {
                    pieces[pieces.count - 1] = .form(items + [item])
                } else {
                    pieces.append(.form([item]))
                }
            default: pieces.append(.item(item))
            }
        }
    }

    var body: some View {
        if let onPeel, state.place == .desktop {
            Button { onPeel(.putBack, state) } label: {
                HStack(spacing: 6) {
                    SymbolImage(name: panel.symbol).foregroundStyle(paint(panel.color))
                    Text("\(panel.title?.text ?? "This view") is on your desktop")
                    Spacer(minLength: 0)
                    Image(systemName: "pip.exit").fontWeight(.medium).accessibilityHidden(true)
                }
                .font(.system(size: textSize))
                .modifier(GlassPiece())
                .contentShape(.rect)
            }
            .buttonStyle(HoverStyle(lightsUp: false))
            .tip("Put Back in the Chat")
        } else {
            // Not removed during the drag, which would end with it.
            content.opacity(onPeel != nil && state.place == .moving ? 0 : 1)
        }
    }

    @ViewBuilder private var header: some View {
        let title = HStack(spacing: 6) {
            SymbolImage(name: panel.symbol).foregroundStyle(paint(panel.color))
            Text(panel.title?.text ?? "")
        }
        .font(.system(size: textSize + 1, weight: .semibold))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(panel.title == nil)
        if let onPeel {
            title.modifier(PeelRow { [state] in onPeel($0, state) })
        } else if let onClose {
            HStack(spacing: 6) {
                title
                Spacer(minLength: 0)
                IconButton(symbol: "xmark", label: "Close", size: 11, action: onClose)
            }
        }
    }

    private var content: some View {
        GlassEffectContainer(spacing: 4) {
            VStack(alignment: .leading, spacing: 8) {
                header
                ForEach(Array(pieces.enumerated()), id: \.offset) { place, piece in
                    switch piece {
                    case .item(let item): view(of: item, at: place)
                    case .form(let items):
                        VStack(spacing: 10) {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, item in view(of: item, at: place) }
                        }
                        .modifier(GlassPiece())
                    }
                }
            }
        }
        .font(.system(size: textSize))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(of item: Panel.Item, at place: Int) -> some View {
        switch item {
        case .text(let text): Text(AnswerBlock.format(text))
        case .tiles(let tiles): TilesView(tiles: tiles, textSize: textSize, color: panel.color)
        case .list(let rows): list(rows, at: place)
        case .chart(let chart): ChartView(chart: chart, color: paint(chart.color ?? panel.color ?? "blue"), textSize: textSize).modifier(GlassPiece())
        case .gauge(let gauge): self.gauge(gauge).modifier(GlassPiece())
        case .countdown(let label, let end): countdown(label, end).modifier(GlassPiece())
        case .input(let input): InputView(input: input, values: $state.values, textSize: textSize)
        case .result(let result):
            HStack(alignment: .firstTextBaseline) {
                Text(result.label.text)
                Spacer()
                Text(state.values.text(of: result))
                    .font(.system(size: textSize + 5, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(Motion.isReduced ? nil : Motion.fading, value: state.values)
            }
            .accessibilityElement(children: .combine)
        case .buttons(let buttons):
            WrappingRow(spacing: 8) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { _, button in
                    let question = state.values.fill(button.ask, in: panel)
                    Button { onAsk?(question) } label: {
                        HStack(spacing: 5) {
                            SymbolImage(name: button.symbol)
                            Text(button.title.text).lineLimit(1)
                        }
                        .font(.system(size: textSize - 1, weight: .medium))
                        .padding(.horizontal, 12)
                        .frame(height: max(28, textSize + 15))
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(HoverStyle())
                    // The title may say less than the question.
                    .tip("Asks: \(question)")
                }
            }
            .disabled(onAsk == nil)
        case .player(let player): PlayerView(state: state.player(player, at: place), textSize: textSize).modifier(GlassPiece())
        }
    }

    private func list(_ rows: [Panel.Row], at place: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Color(nsColor: .separatorColor).frame(height: 1).padding(.vertical, 7) }
                if let ask = row.ask, let onAsk {
                    Button { onAsk(ask) } label: { RowView(row: row, isDone: row.done, textSize: textSize).contentShape(.rect) }
                        .buttonStyle(HoverStyle(lightsUp: false))
                        .tip("Asks: \(ask)")
                } else if row.ask == nil, let done = row.done {
                    let isDone = state.ticks[[place, index]] ?? done
                    Button { state.ticks[[place, index]] = !isDone } label: {
                        RowView(row: row, isDone: isDone, textSize: textSize).contentShape(.rect)
                    }
                    .buttonStyle(HoverStyle(lightsUp: false))
                } else {
                    RowView(row: row, isDone: row.done, textSize: textSize)
                }
            }
        }
        .modifier(GlassPiece())
    }

    private func gauge(_ gauge: Panel.Gauge) -> some View {
        let share = min(max(gauge.value / max(gauge.max ?? 100, .leastNonzeroMagnitude), 0), 1)
        return VStack(spacing: 7) {
            HStack {
                Text(gauge.label?.text ?? "")
                Spacer()
                Text(gauge.text?.text ?? share.formatted(.percent.precision(.fractionLength(0)))).fontWeight(.semibold).monospacedDigit()
            }
            // The bar of macOS turns grey in a window that is not active, which the box often is.
            Capsule().fill(Color(nsColor: .labelColor).opacity(0.12))
                .overlay(alignment: .leading) {
                    GeometryReader { bar in
                        Capsule().fill(paint(gauge.color ?? panel.color ?? "blue")).frame(width: max(bar.size.height, bar.size.width * share))
                    }
                }
                .frame(height: 6)
        }
        .accessibilityElement(children: .combine)
    }

    private func countdown(_ label: String?, _ end: Date) -> some View {
        // Ticks on its own and stops at zero.
        VStack(spacing: 2) {
            if let label { Text(label) }
            Text(timerInterval: min(.now, end)...end, countsDown: true)
                .font(.system(size: textSize + 19, weight: .light, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// One piece of glass.
private struct GlassPiece: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Glass on glass alone is hard to read.
            .background(Color(nsColor: .labelColor).opacity(0.05), in: .rect(cornerRadius: 16))
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }
}

private struct TilesView: View {
    let tiles: [Panel.Tile]
    let textSize: Double
    let color: String?

    var body: some View {
        // A lone last tile would leave a hole, so four stand in pairs.
        let columns = tiles.count == 4 ? 2 : min(tiles.count, 3)
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: max(columns, 1))), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + columns, tiles.count), id: \.self) { tile(tiles[$0]) }
                }
            }
        }
    }

    private func tile(_ tile: Panel.Tile) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let label = tile.label?.text {
                HStack(spacing: 5) {
                    SymbolImage(name: tile.symbol).foregroundStyle(paint(tile.color ?? color))
                    Text(label).lineLimit(1)
                }
                .font(.system(size: textSize - 2, weight: .medium))
            }
            Text(tile.value.text)
                .font(.system(size: textSize + 7, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .modifier(GlassPiece())
        .accessibilityElement(children: .combine)
    }
}

private struct RowView: View {
    let row: Panel.Row
    let isDone: Bool?
    let textSize: Double

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            if let symbol = isDone.map({ $0 ? "checkmark.circle.fill" : "circle" }) ?? row.symbol {
                SymbolImage(name: symbol).foregroundStyle(paint(row.color)).frame(width: textSize + 5)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title.text).fontWeight(.medium).strikethrough(isDone == true)
                if let detail = row.detail?.text { Text(detail).font(.system(size: textSize - 1)) }
            }
            Spacer(minLength: 8)
            if let value = row.value?.text { Text(value).monospacedDigit().multilineTextAlignment(.trailing) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone.map { $0 ? "Done" : "Not done" } ?? "")
    }
}

private struct ChartView: View {
    let chart: Panel.Chart
    let color: Color
    let textSize: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label = chart.label?.text { Text(label).fontWeight(.medium) }
            // By position, because two points can have the same label.
            Charts.Chart(Array(chart.points.prefix(200).enumerated()), id: \.offset) { index, point in
                if chart.kind == "line" {
                    AreaMark(x: .value("Label", "\(index)"), yStart: .value("Lowest", lowest), yEnd: .value("Value", point.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Label", "\(index)"), y: .value("Value", point.value)).interpolationMethod(.monotone)
                } else {
                    BarMark(x: .value("Label", "\(index)"), y: .value("Value", point.value), width: .ratio(0.6))
                        .cornerRadius(4)
                        .annotation(position: .top, spacing: 2) {
                            if chart.points.count <= 8 {
                                Text(Panel.add(chart.unit, to: Self.short(point.value)))
                                    .font(.system(size: textSize - 3, weight: .medium))
                                    .foregroundStyle(Color(nsColor: .labelColor))
                                    .fixedSize()
                            }
                        }
                }
            }
            .foregroundStyle(color)
            // Bars start at zero, or their lengths would mislead.
            .chartYScale(domain: .automatic(includesZero: chart.kind != "line"))
            .chartXAxis {
                // As many labels as fit.
                AxisMarks(values: stride(from: 0, to: chart.points.count, by: chart.points.count / 8 + 1).map { "\($0)" }) { mark in
                    AxisValueLabel {
                        if let index = mark.as(String.self).flatMap(Int.init), chart.points.indices.contains(index) {
                            Text(chart.points[index].label.text).font(.system(size: textSize - 3)).foregroundStyle(Color(nsColor: .labelColor))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { mark in
                    AxisGridLine()
                    AxisValueLabel {
                        if let value = mark.as(Double.self) {
                            // A long unit is above the bars or in the label already.
                            Text(Panel.add(chart.unit.flatMap { $0.count < 3 ? $0 : nil }, to: Self.short(value)))
                                .font(.system(size: textSize - 3)).foregroundStyle(Color(nsColor: .labelColor))
                        }
                    }
                }
            }
            .frame(height: 130)
        }
    }

    /// The bottom of the area below a line, a little below its lowest point.
    private var lowest: Double {
        let values = chart.points.map(\.value), low = values.min() ?? 0
        return low - ((values.max() ?? 0) - low) * 0.15
    }

    /// 12K for a big number, but 1,477 as it is, because its unit can be "million".
    private static func short(_ value: Double) -> String {
        abs(value) < 10_000 ? value.formatted(.number.precision(.fractionLength(0...(abs(value) < 100 ? 2 : 0))))
            : value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }
}

private struct InputView: View {
    let input: Panel.Input
    @Binding var values: PanelValues
    let textSize: Double

    private var number: Binding<Double> {
        Binding(get: { values.numbers[input.id] ?? 0 }, set: { values.numbers[input.id] = $0 })
    }

    var body: some View {
        switch input.kind {
        case .slider:
            VStack(spacing: 3) {
                title(value: values.text(of: input))
                // Rounded here, because a slider with steps draws a mark for each.
                Slider(value: Binding(get: { number.wrappedValue }, set: { number.wrappedValue = round($0) }), in: input.range) { Text(input.label.text) }
                    .labelsHidden()
            }
        case .stepper:
            HStack {
                title(value: values.text(of: input))
                Stepper(input.label.text, value: number, in: input.range, step: step).labelsHidden()
            }
        case .toggle:
            Toggle(isOn: Binding(get: { number.wrappedValue == 1 }, set: { number.wrappedValue = $0 ? 1 : 0 })) {
                Text(input.label.text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
        case .choice:
            let choices = input.choices?.map(\.text) ?? []
            let choice = Binding(get: { values.texts[input.id] ?? "" }, set: { values.choose($0, in: input) })
            HStack {
                Text(input.label.text)
                Spacer()
                let picker = Picker(input.label.text, selection: choice) {
                    ForEach(choices, id: \.self) { Text($0) }
                }
                .labelsHidden()
                .fixedSize()
                if choices.count <= 4, choices.reduce(0, { $0 + $1.count }) <= 28 { picker.pickerStyle(.segmented) } else { picker.pickerStyle(.menu) }
            }
        case .text:
            HStack {
                Text(input.label.text)
                TextField(input.label.text, text: Binding(get: { values.texts[input.id] ?? "" }, set: { values.type($0, in: input) }))
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                if let unit = input.unit { Text(unit) }
            }
        }
    }

    private func title(value: String) -> some View {
        HStack {
            Text(input.label.text)
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit()
        }
    }

    private var step: Double { max(input.step ?? 1, .leastNonzeroMagnitude) }

    private func round(_ value: Double) -> Double {
        let low = input.range.lowerBound
        let step = input.step.flatMap { $0 > 0 ? $0 : nil } ?? (input.range.upperBound - low > 10 ? 1 : 0.1)
        // Without the last step, 0.1 + 0.2 would show as 0.30000000000000004.
        return min(((low + ((value - low) / step).rounded() * step) * 1e6).rounded() / 1e6, input.range.upperBound)
    }
}

/// Nothing if macOS has no symbol with this name.
private struct SymbolImage: View {
    let name: String?

    var body: some View {
        if let name, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            Image(systemName: name).accessibilityHidden(true)
        }
    }
}

/// Puts what does not fit on the next line.
struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(of: subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(of subviews: Subviews, width: CGFloat) -> [CGRect] {
        var place = CGPoint.zero, height: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if place.x > 0, place.x + size.width > width { place = CGPoint(x: 0, y: place.y + height + spacing); height = 0 }
            defer { place.x += size.width + spacing; height = max(height, size.height) }
            return CGRect(origin: place, size: size)
        }
    }
}

private func paint(_ name: String?) -> Color {
    switch name?.lowercased() {
    case "red": .red
    case "orange": .orange
    case "yellow": .yellow
    case "green": .green
    case "mint": .mint
    case "teal": .teal
    case "blue": .blue
    case "indigo": .indigo
    case "purple": .purple
    case "pink": .pink
    default: Color(nsColor: .labelColor)
    }
}

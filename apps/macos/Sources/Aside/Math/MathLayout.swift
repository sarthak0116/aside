import AppKit
import AsideCore

/// A part of a formula with its position. Zero is on the baseline, at the left, and up is positive.
struct MathBox {
    enum Item {
        case glyph(CGGlyph, CTFont, CGPoint)
        case line(CTLine, CGPoint)
        case rule(CGRect)
    }

    var width: CGFloat = 0
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    /// Included in the width. Subscripts tuck in below it.
    var italic: CGFloat = 0
    var accentPosition: CGFloat?
    var items: [Item] = []

    var height: CGFloat { ascent + descent }

    /// Draws another box in this one. The width stays the same.
    mutating func add(_ box: MathBox, x: CGFloat = 0, y: CGFloat = 0) {
        ascent = max(ascent, box.ascent + y)
        descent = max(descent, box.descent - y)
        items += box.items.map { item in
            switch item {
            case .glyph(let glyph, let font, let point): .glyph(glyph, font, CGPoint(x: point.x + x, y: point.y + y))
            case .line(let line, let point): .line(line, CGPoint(x: point.x + x, y: point.y + y))
            case .rule(let rect): .rule(rect.offsetBy(dx: x, dy: y))
            }
        }
    }

    mutating func addRule(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        ascent = max(ascent, y + height)
        descent = max(descent, -y)
        items.append(.rule(CGRect(x: x, y: y, width: width, height: height)))
    }
}

/// Lays out a formula by the rules that TeX uses, with the measurements in the font.
struct MathLayout {
    private let fonts: [MathFont]

    init?(size: CGFloat) {
        guard let font = MathFont(size: size), let script = MathFont(size: size * font.scriptScale),
              let scriptOfScript = MathFont(size: size * font.scriptOfScriptScale) else { return nil }
        fonts = [font, font, script, scriptOfScript]
    }

    typealias Style = MathNode.MathStyle

    func box(for node: MathNode, style: Style) -> MathBox {
        let font = fonts[style.rawValue]
        switch node {
        case .symbol(let text, let kind): return symbol(text, isOperator: kind == .op, style: style)
        case .text(let text, let look, _): return line(text, font: textFont(look, size: font.size))
        case .row(let nodes): return row(nodes, style: style)
        case .fraction(let top, let bottom, let hasLine, let own):
            return fraction(top, bottom, hasLine: hasLine, style: fractionStyle(own, in: style))
        case .root(let content, let degree): return root(content, degree: degree, style: style)
        case .scripts(let base, let sub, let sup, let limits):
            return scripts(on: base, sub: sub, sup: sup, hasLimits: hasLimits(base, limits, style: style), style: style)
        case .accent(let base, let accent, let isWide): return self.accent(accent, on: base, isWide: isWide, style: style)
        case .stretched(let content, let symbol, let isAbove):
            return stretched(symbol, over: box(for: content, style: style), isAbove: isAbove, font: font)
        case .arrow(let symbol, let label): return arrow(symbol, label: box(for: label, style: style.script), font: font)
        case .fenced(let left, let parts, let delimiters):
            return fenced(left, parts.map { box(for: $0, style: style) }, delimiters, font: font)
        case .delimiter(let symbol, let scale, _): return delimiter(symbol, height: scale * font.size, font: font)
        case .table(let rows, let kind): return table(rows, kind: kind, style: style)
        case .space(let ems): return MathBox(width: ems * font.size)
        case .styled(let style, let content): return box(for: content, style: style)
        case .boxed(let content):
            let inner = box(for: content, style: style), gap = font.size * 0.3, line = font[.fractionRuleThickness]
            var box = MathBox(width: inner.width + 2 * gap)
            box.add(inner, x: gap)
            let bottom = -inner.descent - gap, height = inner.height + 2 * gap
            box.addRule(x: 0, y: bottom, width: box.width, height: line)
            box.addRule(x: 0, y: bottom + height - line, width: box.width, height: line)
            box.addRule(x: 0, y: bottom, width: line, height: height)
            box.addRule(x: box.width - line, y: bottom, width: line, height: height)
            return box
        }
    }

    /// \dfrac and \tfrac choose their own style, but in scripts they stay small.
    private func fractionStyle(_ own: Style?, in style: Style) -> Style {
        style.rawValue < Style.script.rawValue ? own ?? style : style
    }

    // MARK: Symbols and words

    private func symbol(_ text: String, isOperator: Bool, style: Style) -> MathBox {
        let font = fonts[style.rawValue]
        guard var glyph = font.glyph(for: text) else { return line(text, font: font.font) }
        guard isOperator else { return box(for: glyph, font: font) }
        if style == .display {
            let variants = font.variants(of: glyph, isVertical: true)
            glyph = variants.first { font.bounds(of: $0).height >= font.displayOperatorHeight } ?? variants.last ?? glyph
        }
        return centred(box(for: glyph, font: font), font: font)
    }

    private func box(for glyph: CGGlyph, font: MathFont) -> MathBox {
        let bounds = font.bounds(of: glyph), italic = font.italicCorrection(of: glyph)
        return MathBox(
            width: font.width(of: glyph) + italic, ascent: max(0, bounds.maxY), descent: max(0, -bounds.minY),
            italic: italic, accentPosition: font.accentPosition(of: glyph), items: [.glyph(glyph, font.font, .zero)]
        )
    }

    /// Moves a box so that its middle is where the line of a fraction goes.
    private func centred(_ content: MathBox, font: MathFont) -> MathBox {
        var box = MathBox(width: content.width, italic: content.italic)
        let shift = font[.axisHeight] - (content.ascent - content.descent) / 2
        box.add(content, y: shift)
        return box
    }

    private func textFont(_ look: MathNode.TextStyle, size: CGFloat) -> CTFont {
        switch look {
        case .upright: CTFontCreateWithName("STIXTwoMath-Regular" as CFString, size, nil)
        case .bold: CTFontCreateWithName("STIXTwoText-Bold" as CFString, size, nil)
        case .italic: CTFontCreateWithName("STIXTwoText-Italic" as CFString, size, nil)
        case .monospaced: NSFont.monospacedSystemFont(ofSize: size * 0.85, weight: .regular)
        }
    }

    /// Words, and characters that the font does not have, which macOS finds in another font.
    private func line(_ text: String, font: CTFont) -> MathBox {
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorFromContextAttributeName: true] as [CFString: Any]
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return MathBox(
            width: CTLineGetTypographicBounds(line, nil, nil, nil), ascent: max(0, bounds.isNull ? 0 : bounds.maxY),
            descent: max(0, bounds.isNull ? 0 : -bounds.minY), items: [.line(line, .zero)]
        )
    }

    // MARK: Rows

    private func row(_ nodes: [MathNode], style: Style) -> MathBox {
        let font = fonts[style.rawValue]
        var kinds = nodes.map(kind)
        // A plus or minus without something on both sides is a sign, not an operation.
        var previous: Int?
        for index in kinds.indices {
            guard let kind = kinds[index] else { continue }
            let before = previous.flatMap { kinds[$0] }
            if kind == .binary, before.map({ [.op, .binary, .relation, .open, .punctuation].contains($0) }) ?? true {
                kinds[index] = .ordinary
            } else if before == .binary, let previous, [.relation, .close, .punctuation].contains(kind) {
                kinds[previous] = .ordinary
            }
            previous = index
        }
        if let previous, kinds[previous] == .binary { kinds[previous] = .ordinary }

        var row = MathBox(), last: MathClass?
        for (node, kind) in zip(nodes, kinds) {
            let box = box(for: node, style: style)
            if let last, let kind { row.width += space(between: last, and: kind, isScript: style.rawValue >= 2) * font.size }
            row.add(box, x: row.width)
            row.width += box.width
            if let kind { last = kind }
            if nodes.count == 1 { row.italic = box.italic }
        }
        return row
    }

    /// How a part is spaced, or nil for a space.
    private func kind(of node: MathNode) -> MathClass? {
        switch node {
        case .symbol(_, let kind), .text(_, _, let kind), .delimiter(_, _, let kind): kind
        case .scripts(let base, _, _, _): kind(of: base)
        case .fraction, .fenced: .inner
        case .arrow: .relation
        case .space: nil
        default: .ordinary
        }
    }

    private func space(between left: MathClass, and right: MathClass, isScript: Bool) -> CGFloat {
        let thin = 3.0 / 18, medium = 4.0 / 18, thick = 5.0 / 18
        switch (left, right) {
        case (.op, .ordinary), (.op, .op), (.ordinary, .op), (.close, .op), (.inner, .op): return thin
        case _ where isScript: return 0
        case (.relation, .relation), (.open, _), (.relation, .close), (.relation, .punctuation): return 0
        case (.punctuation, _): return thin
        case (.relation, _), (_, .relation): return thick
        case (.binary, _), (_, .binary): return medium
        case (_, .close), (_, .punctuation): return left == .inner && right == .punctuation ? thin : 0
        case (.inner, _), (_, .inner): return thin
        default: return 0
        }
    }

    // MARK: Fractions and roots

    private func fraction(_ top: MathNode, _ bottom: MathNode, hasLine: Bool, style: Style) -> MathBox {
        let font = fonts[style.rawValue], isDisplay = style == .display
        let inner: Style = isDisplay ? .text : style.script
        let top = box(for: top, style: inner), bottom = box(for: bottom, style: inner)
        let line = hasLine ? font[.fractionRuleThickness] : 0, axis = font[.axisHeight]
        var up: CGFloat, down: CGFloat
        if hasLine {
            up = font[isDisplay ? .fractionNumeratorDisplayStyleShiftUp : .fractionNumeratorShiftUp]
            down = font[isDisplay ? .fractionDenominatorDisplayStyleShiftDown : .fractionDenominatorShiftDown]
            up = max(up, axis + line / 2 + font[isDisplay ? .fractionNumDisplayStyleGapMin : .fractionNumeratorGapMin] + top.descent)
            down = max(down, line / 2 - axis + font[isDisplay ? .fractionDenomDisplayStyleGapMin : .fractionDenominatorGapMin] + bottom.ascent)
        } else {
            up = font[isDisplay ? .stackTopDisplayStyleShiftUp : .stackTopShiftUp]
            down = font[isDisplay ? .stackBottomDisplayStyleShiftDown : .stackBottomShiftDown]
            let missing = font[isDisplay ? .stackDisplayStyleGapMin : .stackGapMin] - (up - top.descent + down - bottom.ascent)
            up += max(0, missing) / 2
            down += max(0, missing) / 2
        }
        let width = max(top.width, bottom.width), side = hasLine ? font.size * 0.1 : 0
        var box = MathBox(width: width + 2 * side)
        box.add(top, x: side + (width - top.width) / 2, y: up)
        box.add(bottom, x: side + (width - bottom.width) / 2, y: -down)
        if hasLine { box.addRule(x: side, y: axis - line / 2, width: width, height: line) }
        return box
    }

    private func root(_ content: MathNode, degree: MathNode?, style: Style) -> MathBox {
        let font = fonts[style.rawValue], content = box(for: content, style: style)
        let line = font[.radicalRuleThickness]
        var gap = font[style == .display ? .radicalDisplayStyleVerticalGap : .radicalVerticalGap]
        let sign = stretch("√", to: content.height + gap + line, isVertical: true, font: font).box
        gap += max(0, sign.height - content.height - gap - line) / 2
        let top = content.ascent + gap + line

        var box = MathBox(), x: CGFloat = 0
        if let degree {
            let degree = self.box(for: degree, style: .scriptOfScript)
            x = max(0, font[.radicalKernBeforeDegree] + degree.width + font[.radicalKernAfterDegree])
            box.add(degree, x: max(0, font[.radicalKernBeforeDegree]), y: top - sign.height * (1 - font.degreeRaise) + degree.descent)
        }
        box.add(sign, x: x, y: top - sign.ascent)
        x += sign.width
        box.addRule(x: x, y: top - line, width: content.width, height: line)
        box.add(content, x: x)
        box.width = x + content.width
        box.ascent = max(box.ascent, top + font[.radicalExtraAscender])
        return box
    }

    // MARK: Scripts

    private func hasLimits(_ base: MathNode, _ limits: Bool?, style: Style) -> Bool {
        if let limits { return limits }
        switch base {
        case .symbol(let text, .op): return style == .display && !"∫∬∭∮∯".contains(text)
        // The parser marks names such as lim, and braces, in this way.
        case .scripts(_, nil, nil, let limits): return limits ?? (style == .display)
        default: return false
        }
    }

    private func scripts(on base: MathNode, sub: MathNode?, sup: MathNode?, hasLimits: Bool, style: Style) -> MathBox {
        let font = fonts[style.rawValue], isSymbol = if case .symbol(_, let kind) = base { kind != .op } else { false }
        let base = box(for: base, style: style)
        guard sub != nil || sup != nil else { return base }
        // The font draws a prime at its height and size already.
        let isPrime = if case .symbol(let text, _)? = sup { text.hasPrefix("′") } else { false }
        let below = sub.map { self.box(for: $0, style: style.script) }
        let above = sup.map { self.box(for: $0, style: isPrime ? style : style.script) }

        if hasLimits {
            let width = max(base.width, below?.width ?? 0, above?.width ?? 0)
            var box = MathBox(width: width)
            box.add(base, x: (width - base.width) / 2)
            if let above {
                let y = base.ascent + max(font[.upperLimitBaselineRiseMin], font[.upperLimitGapMin] + above.descent)
                box.add(above, x: (width - above.width + base.italic) / 2, y: y)
            }
            if let below {
                let y = base.descent + max(font[.lowerLimitBaselineDropMin], font[.lowerLimitGapMin] + below.ascent)
                box.add(below, x: (width - below.width - base.italic) / 2, y: -y)
            }
            return box
        }

        var up: CGFloat = 0, down: CGFloat = 0
        if let above, !isPrime {
            up = max(font[.superscriptShiftUp], above.descent + font[.superscriptBottomMin])
            if !isSymbol { up = max(up, base.ascent - font[.superscriptBaselineDropMax]) }
        }
        if let below {
            down = max(font[.subscriptShiftDown], below.ascent - font[.subscriptTopMax])
            if !isSymbol { down = max(down, base.descent + font[.subscriptBaselineDropMin]) }
        }
        if let above, let below, !isPrime {
            let missing = font[.subSuperscriptGapMin] - (up - above.descent + down - below.ascent)
            if missing > 0 {
                let raise = min(missing, max(0, font[.superscriptBottomMaxWithSubscript] - (up - above.descent)))
                up += raise
                down += missing - raise
            }
        }
        var box = MathBox()
        box.add(base)
        if let above { box.add(above, x: base.width, y: up) }
        if let below { box.add(below, x: base.width - base.italic, y: -down) }
        box.width = max(base.width + (above?.width ?? 0), base.width - base.italic + (below?.width ?? 0)) + font[.spaceAfterScript]
        return box
    }

    // MARK: Things that grow

    private func accent(_ accent: String, on node: MathNode, isWide: Bool, style: Style) -> MathBox {
        let font = fonts[style.rawValue]
        var node = node
        // The dot of an i would touch the accent.
        if case .symbol(let text, let kind) = node, let dotless = ["𝑖": "𝚤", "𝑗": "𝚥"][text] { node = .symbol(dotless, kind) }
        let base = box(for: node, style: style)
        guard var glyph = font.glyph(for: accent) else { return base }
        if isWide {
            glyph = font.variants(of: glyph, isVertical: false).last { font.bounds(of: $0).width <= base.width } ?? glyph
        }
        let mark = box(for: glyph, font: font)
        var box = base
        box.accentPosition = nil
        box.add(
            mark, x: (base.accentPosition ?? base.width / 2) - font.accentPosition(of: glyph),
            y: base.ascent - min(base.ascent, font[.accentBaseHeight])
        )
        box.descent = base.descent
        return box
    }

    private func stretched(_ symbol: String, over content: MathBox, isAbove: Bool, font: MathFont) -> MathBox {
        let gap = font[.overbarVerticalGap]
        var box = content
        box.italic = 0
        box.accentPosition = nil
        if symbol == "‾" || symbol == "_" {
            let line = font[.overbarRuleThickness]
            box.addRule(x: 0, y: isAbove ? content.ascent + gap : -content.descent - gap - line, width: content.width, height: line)
            return box
        }
        let mark = stretch(symbol, to: content.width, isVertical: false, font: font)
        let y = isAbove ? content.ascent + gap - mark.bottom : -content.descent - gap - mark.top
        box.add(mark.box, x: (content.width - mark.box.width) / 2, y: y)
        // These glyphs are drawn far above or below the baseline.
        box.ascent = isAbove ? y + mark.top : content.ascent
        box.descent = isAbove ? content.descent : -(y + mark.bottom)
        return box
    }

    private func arrow(_ symbol: String, label: MathBox, font: MathFont) -> MathBox {
        let mark = stretch(symbol, to: max(label.width + font.size * 0.6, font.size * 1.5), isVertical: false, font: font)
        var box = MathBox(width: mark.box.width)
        box.add(mark.box)
        box.add(label, x: (box.width - label.width) / 2, y: mark.top + font[.upperLimitGapMin] + label.descent)
        return box
    }

    private func fenced(_ left: String, _ parts: [MathBox], _ delimiters: [String], font: MathFont) -> MathBox {
        let axis = font[.axisHeight]
        let height = 2 * (parts.map { max($0.ascent - axis, $0.descent + axis) }.max() ?? 0)
        var box = delimiter(left, height: height, font: font)
        for (part, symbol) in zip(parts, delimiters) {
            box.add(part, x: box.width)
            box.width += part.width
            let mark = delimiter(symbol, height: height, font: font)
            box.add(mark, x: box.width)
            box.width += mark.width
        }
        return box
    }

    private func delimiter(_ symbol: String, height: CGFloat, font: MathFont) -> MathBox {
        guard !symbol.isEmpty else { return MathBox(width: font.size * 0.12) }
        return centred(stretch(symbol, to: height, isVertical: true, font: font).box, font: font)
    }

    /// A glyph that is at least this high or wide. If the font has none, it is put together from parts.
    private func stretch(_ symbol: String, to length: CGFloat, isVertical: Bool, font: MathFont) -> (box: MathBox, top: CGFloat, bottom: CGFloat) {
        guard let glyph = font.glyph(for: symbol) else {
            let box = line(symbol, font: font.font)
            return (box, box.ascent, -box.descent)
        }
        let variants = font.variants(of: glyph, isVertical: isVertical)
        let parts = font.parts(of: glyph, isVertical: isVertical)
        func size(_ glyph: CGGlyph) -> CGFloat { isVertical ? font.bounds(of: glyph).height : font.bounds(of: glyph).width }
        if let match = variants.first(where: { size($0) >= length }) ?? (parts.isEmpty ? variants.last ?? glyph : nil) {
            var box = box(for: match, font: font)
            let bounds = font.bounds(of: match)
            box.width -= box.italic
            box.italic = 0
            if isVertical { (box.ascent, box.descent) = (bounds.maxY, -bounds.minY) }
            return (box, bounds.maxY, bounds.minY)
        }

        let least = font.partOverlap
        let fixed = parts.filter { !$0.repeats }, repeating = parts.filter(\.repeats)
        let added = repeating.reduce(0) { $0 + $1.length - least }
        let start = fixed.reduce(least) { $0 + $1.length - least }
        // No formula that is short enough to be drawn needs more than this.
        let count = added > 0 ? Int(min(1000, max(0, ((length - start) / added).rounded(.up)))) : 0
        let pieces = parts.flatMap { Array(repeating: $0, count: $0.repeats ? count : 1) }
        let total = start + CGFloat(count) * added
        let extra = pieces.count > 1 ? max(0, total - length) / CGFloat(pieces.count - 1) : 0

        var box = MathBox(), position: CGFloat = 0, previous: MathFont.Part?
        var top = -CGFloat.infinity, bottom = CGFloat.infinity
        for piece in pieces {
            if let previous { position -= min(least + extra, max(least, min(previous.end, piece.start))) }
            let bounds = font.bounds(of: piece.glyph)
            let point = isVertical ? CGPoint(x: 0, y: position - bounds.minY) : CGPoint(x: position - bounds.minX, y: 0)
            box.items.append(.glyph(piece.glyph, font.font, point))
            if isVertical { box.width = max(box.width, font.width(of: piece.glyph)) }
            (top, bottom) = (max(top, bounds.maxY), min(bottom, bounds.minY))
            position += piece.length
            previous = piece
        }
        if isVertical {
            box.ascent = position
            return (box, position, 0)
        }
        box.width = position
        (box.ascent, box.descent) = (max(0, top), max(0, -bottom))
        return (box, top, bottom)
    }

    // MARK: Tables

    private func table(_ rows: [[MathNode]], kind: MathNode.TableKind, style: Style) -> MathBox {
        let cellStyle: Style = switch kind {
        case .aligned, .centred: style
        case .small: .script
        case .matrix, .cases: style == .display ? .text : style
        }
        let font = fonts[cellStyle.rawValue], em = font.size
        let isAligned = kind == .aligned
        let cells = rows.map { row in
            row.enumerated().map { index, node in
                // In aligned lines the = starts a cell, and needs its space.
                box(for: isAligned && index % 2 == 1 ? .row([.row([])] + (node.children ?? [node])) : node, style: cellStyle)
            }
        }
        let count = cells.map(\.count).max() ?? 0
        let widths = (0..<count).map { column in cells.map { column < $0.count ? $0[column].width : 0 }.max() ?? 0 }
        var columns = Array(repeating: Character("c"), count: count), lines: [Int] = []
        if case .matrix(let format) = kind {
            var column = 0
            for letter in format {
                if letter == "|" { lines.append(column) } else if column < count { columns[column] = letter; column += 1 }
            }
        }

        // The left edge of each column.
        var x: [CGFloat] = [], width: CGFloat = 0
        for column in 0..<count {
            if column > 0 {
                let gap: CGFloat = switch kind {
                case .aligned: column % 2 == 1 ? 0 : 2 * em
                case .small: em * 0.5
                default: em
                }
                width += gap
            }
            x.append(width)
            width += widths[column]
        }

        let spacing = em * (isAligned || kind == .centred ? 1.5 : 1.3), gap = em * (isAligned || kind == .centred ? 0.35 : 0.2)
        var content = MathBox(width: width), y: CGFloat = 0, previousDescent: CGFloat = 0
        for (index, row) in cells.enumerated() {
            let ascent = row.map(\.ascent).max() ?? 0
            if index > 0 { y -= max(spacing, previousDescent + gap + ascent) }
            for (column, cell) in row.enumerated() {
                let free = widths[column] - cell.width
                let shift: CGFloat = switch kind {
                case .cases: 0
                case .aligned: column % 2 == 0 ? free : 0
                default: columns[column] == "l" ? 0 : columns[column] == "r" ? free : free / 2
                }
                content.add(cell, x: x[column] + shift, y: y)
            }
            previousDescent = row.map(\.descent).max() ?? 0
        }
        let (top, bottom) = (content.ascent + gap / 2, -content.descent - gap / 2)
        for column in lines {
            let middle = column == 0 ? -em / 4 : column == count ? width + em / 4 : x[column] - em / 2
            content.addRule(x: middle, y: bottom, width: font[.fractionRuleThickness], height: top - bottom)
        }
        return centred(content, font: font)
    }
}

private extension MathNode.MathStyle {
    var script: Self { rawValue < Self.script.rawValue ? .script : .scriptOfScript }
}

private extension MathNode {
    var children: [MathNode]? { if case .row(let nodes) = self { nodes } else { nil } }
}

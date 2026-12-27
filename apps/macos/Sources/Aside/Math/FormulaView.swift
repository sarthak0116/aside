import AppKit
import AsideCore
import SwiftUI

/// A formula drawn as an image, so that it can also stand in a sentence.
final class FormulaImage {
    let image: NSImage
    /// How far the formula goes below the baseline of the text.
    let descent: CGFloat

    /// Laying out a formula takes longer than drawing it, and the box is drawn again for every typed character.
    private static let cache = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 500
        return cache
    }()

    private final class Entry {
        let formula: FormulaImage?
        init(_ formula: FormulaImage?) { self.formula = formula }
    }

    /// The formula, or nil if it cannot be drawn. Then its source is shown.
    static func make(_ latex: String, isDisplay: Bool, textSize: Double) -> FormulaImage? {
        let key = "\(textSize) \(isDisplay) \(latex)" as NSString
        if let entry = cache.object(forKey: key) { return entry.formula }
        let formula = FormulaImage(latex, isDisplay: isDisplay, textSize: textSize)
        cache.setObject(Entry(formula), forKey: key)
        return formula
    }

    private init?(_ latex: String, isDisplay: Bool, textSize: Double) {
        // Letters in the font are smaller than in the system font of the same size.
        guard let node = MathParser.parse(latex), let layout = MathLayout(size: textSize * 1.12) else { return nil }
        let box = layout.box(for: node, style: isDisplay ? .display : .text)
        // Glyphs can reach a little outside their width.
        let bounds = box.items.reduce(CGRect(x: 0, y: -box.descent, width: box.width, height: box.height)) { bounds, item in
            guard case .glyph(var glyph, let font, let point) = item else { return bounds }
            return bounds.union(CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1).offsetBy(dx: point.x, dy: point.y))
        }
        // Whole points keep the baseline sharp. A larger image than this may not be drawn at all.
        let frame = bounds.insetBy(dx: -0.5, dy: -0.5).integral
        guard box.width > 0, frame.width < 6000, frame.height < 6000 else { return nil }

        descent = -frame.minY
        image = NSImage(size: frame.size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: -frame.minX, y: -frame.minY)
            context.setFillColor(.black)
            for item in box.items {
                switch item {
                case .glyph(var glyph, let font, var point):
                    // Drawing a line moves this.
                    context.textMatrix = .identity
                    CTFontDrawGlyphs(font, &glyph, &point, 1, context)
                case .rule(let rect): context.fill(rect)
                case .line(let line, let point):
                    context.textMatrix = .identity
                    context.textPosition = point
                    CTLineDraw(line, context)
                }
            }
            return true
        }
        // It takes the colour of the text around it, in light and dark.
        image.isTemplate = true
    }
}

/// A formula on its own lines. One that is too wide scrolls sideways, as code does.
struct FormulaView: View {
    let latex: String
    let textSize: Double

    var body: some View {
        if let formula = FormulaImage.make(latex, isDisplay: true, textSize: textSize) {
            ScrollView(.horizontal) {
                Image(nsImage: formula.image).accessibilityLabel(latex)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // A wide formula runs to the edge of the box, which shows that there is more.
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
            .padding(.vertical, 2)
        } else {
            Text(latex).font(.system(size: textSize - 1, design: .monospaced)).lineSpacing(3)
        }
    }
}

extension Text {
    /// Looks the same as the text around it. In dark mode SwiftUI draws a translucent image in a text too dark.
    private static let formulaColor = Color(nsColor: NSColor(name: nil) { appearance in
        var color = NSColor.labelColor
        appearance.performAsCurrentDrawingAppearance { color = NSColor(cgColor: NSColor.labelColor.cgColor) ?? color }
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return isDark ? color.withAlphaComponent(pow(color.alphaComponent, 0.44)) : color
    })

    /// Text in which the formulas are drawn. One that cannot be drawn stays as it was written.
    init(_ text: AttributedString, textSize: Double, maximumWidth: CGFloat = 400) {
        var parts = LocalizedStringKey.StringInterpolation(literalCapacity: 0, interpolationCount: 1)
        var start = text.startIndex
        for (formula, range) in text.runs[FormulaAttribute.self] {
            guard let formula, let drawn = FormulaImage.make(formula.latex, isDisplay: formula.isDisplay, textSize: textSize) else { continue }
            // A formula cannot go on in the next line, so a wide one is made smaller, but not so small that it is hard to read.
            let scale = min(1, maximumWidth / drawn.image.size.width)
            guard scale >= 0.6 else { continue }
            if start < range.lowerBound { parts.appendInterpolation(Text(AttributedString(text[start..<range.lowerBound]))) }
            let image = scale == 1 ? Image(nsImage: drawn.image) : Image(nsImage: drawn.scaled(by: scale))
            parts.appendInterpolation(
                Text(image).foregroundStyle(Self.formulaColor).baselineOffset(-drawn.descent * scale).accessibilityLabel(Text(formula.latex))
            )
            start = range.upperBound
        }
        if start == text.startIndex {
            self.init(text)
        } else {
            if start < text.endIndex { parts.appendInterpolation(Text(AttributedString(text[start...]))) }
            self.init(LocalizedStringKey(stringInterpolation: parts))
        }
    }
}

private extension FormulaImage {
    func scaled(by scale: CGFloat) -> NSImage {
        let copy = image.copy() as! NSImage
        copy.size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        return copy
    }
}

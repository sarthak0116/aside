import CoreText
import Foundation

/// STIX Two Math, which comes with macOS, and its measurements for formulas.
/// They are in the MATH table: https://learn.microsoft.com/en-us/typography/opentype/spec/math
final class MathFont {
    /// The values at the start of the table, in its order. Only the ones used here have a name.
    enum Constant: Int {
        case axisHeight = 1, accentBaseHeight = 2
        case subscriptShiftDown = 4, subscriptTopMax, subscriptBaselineDropMin
        case superscriptShiftUp = 7, superscriptBottomMin = 9, superscriptBaselineDropMax
        case subSuperscriptGapMin = 11, superscriptBottomMaxWithSubscript, spaceAfterScript
        case upperLimitGapMin = 14, upperLimitBaselineRiseMin, lowerLimitGapMin, lowerLimitBaselineDropMin
        case stackTopShiftUp = 18, stackTopDisplayStyleShiftUp, stackBottomShiftDown, stackBottomDisplayStyleShiftDown
        case stackGapMin = 22, stackDisplayStyleGapMin
        case fractionNumeratorShiftUp = 28, fractionNumeratorDisplayStyleShiftUp
        case fractionDenominatorShiftDown = 30, fractionDenominatorDisplayStyleShiftDown
        case fractionNumeratorGapMin = 32, fractionNumDisplayStyleGapMin, fractionRuleThickness
        case fractionDenominatorGapMin = 35, fractionDenomDisplayStyleGapMin
        case overbarVerticalGap = 39, overbarRuleThickness
        case radicalVerticalGap = 45, radicalDisplayStyleVerticalGap, radicalRuleThickness, radicalExtraAscender
        case radicalKernBeforeDegree = 49, radicalKernAfterDegree
    }

    struct Part {
        let glyph: CGGlyph
        let start: CGFloat, end: CGFloat, length: CGFloat
        let repeats: Bool
    }

    /// The table, which is the same for every size. Nil if this Mac does not have the font.
    private static let table: [UInt8]? = {
        let font = CTFontCreateWithName(name as CFString, 1000, nil)
        guard CTFontCopyPostScriptName(font) as String == name,
              let data = CTFontCopyTable(font, CTFontTableTag(kCTFontTableMATH), []) else { return nil }
        return [UInt8](data as Data)
    }()
    private static let name = "STIXTwoMath-Regular"

    let font: CTFont
    let size: CGFloat
    private let table: [UInt8]
    private let scale: CGFloat

    init?(size: CGFloat) {
        guard let table = Self.table else { return nil }
        self.table = table
        self.size = size
        font = CTFontCreateWithName(Self.name as CFString, size, nil)
        scale = size / CGFloat(CTFontGetUnitsPerEm(font))
    }

    subscript(constant: Constant) -> CGFloat { value(at: word(4) + 8 + constant.rawValue * 4) }
    /// How much smaller the scripts are, and the scripts of scripts.
    var scriptScale: CGFloat { CGFloat(word(word(4))) / 100 }
    var scriptOfScriptScale: CGFloat { CGFloat(word(word(4) + 2)) / 100 }
    var degreeRaise: CGFloat { CGFloat(word(word(4) + 8 + 51 * 4)) / 100 }
    var displayOperatorHeight: CGFloat { CGFloat(word(word(4) + 6)) * scale }

    func glyph(for character: String) -> CGGlyph? {
        let units = Array(character.utf16)
        guard character.unicodeScalars.count == 1 else { return nil }
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count) && glyphs[0] != 0 ? glyphs[0] : nil
    }

    func width(of glyph: CGGlyph) -> CGFloat {
        var glyph = glyph
        return CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1)
    }

    func bounds(of glyph: CGGlyph) -> CGRect {
        var glyph = glyph
        return CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)
    }

    /// How far the top of a slanted glyph leans over its right edge.
    func italicCorrection(of glyph: CGGlyph) -> CGFloat { glyphValue(glyph, list: 0) ?? 0 }
    /// Where the middle of an accent goes.
    func accentPosition(of glyph: CGGlyph) -> CGFloat { glyphValue(glyph, list: 2) ?? width(of: glyph) / 2 }

    /// Larger versions of a glyph, from small to large.
    func variants(of glyph: CGGlyph, isVertical: Bool) -> [CGGlyph] {
        guard let start = construction(of: glyph, isVertical: isVertical) else { return [glyph] }
        return (0..<word(start + 2)).map { CGGlyph(word(start + 4 + $0 * 4)) }
    }

    /// The parts for a version of any size.
    func parts(of glyph: CGGlyph, isVertical: Bool) -> [Part] {
        guard let start = construction(of: glyph, isVertical: isVertical), word(start) != 0 else { return [] }
        let assembly = start + word(start)
        return (0..<word(assembly + 4)).map {
            let part = assembly + 6 + $0 * 10
            return Part(
                glyph: CGGlyph(word(part)), start: CGFloat(word(part + 2)) * scale, end: CGFloat(word(part + 4)) * scale,
                length: CGFloat(word(part + 6)) * scale, repeats: word(part + 8) & 1 == 1
            )
        }
    }

    var partOverlap: CGFloat { CGFloat(word(word(8))) * scale }

    // MARK: Reading the table

    private func word(_ offset: Int) -> Int {
        offset + 1 < table.count ? Int(table[offset]) << 8 | Int(table[offset + 1]) : 0
    }

    private func value(at offset: Int) -> CGFloat { CGFloat(Int16(truncatingIfNeeded: word(offset))) * scale }

    private func glyphValue(_ glyph: CGGlyph, list: Int) -> CGFloat? {
        let info = word(6), start = info + word(info + list)
        return coverageIndex(of: glyph, at: start + word(start)).map { value(at: start + 4 + $0 * 4) }
    }

    private func construction(of glyph: CGGlyph, isVertical: Bool) -> Int? {
        let start = word(8)
        guard let index = coverageIndex(of: glyph, at: start + word(start + (isVertical ? 2 : 4))) else { return nil }
        return start + word(start + 10 + (isVertical ? index : index + word(start + 6)) * 2)
    }

    private func coverageIndex(of glyph: CGGlyph, at start: Int) -> Int? {
        let glyph = Int(glyph), count = word(start + 2)
        if word(start) == 1 { return (0..<count).first { word(start + 4 + $0 * 2) == glyph } }
        for range in 0..<count {
            let offset = start + 4 + range * 6
            if (word(offset)...max(word(offset), word(offset + 2))).contains(glyph) { return word(offset + 4) + glyph - word(offset) }
        }
        return nil
    }
}

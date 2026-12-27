import AppKit
import AsideCore
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct MathLayoutTests {
    private func box(_ latex: String, _ style: MathNode.MathStyle = .display) throws -> MathBox {
        try #require(MathLayout(size: 20)).box(for: try #require(MathParser.parse(latex)), style: style)
    }

    /// Fails if this version of macOS does not have the font, and then every formula would show as LaTeX.
    @Test func findsTheFont() throws {
        let font = try #require(MathFont(size: 1000))
        #expect(font[.axisHeight] > 200 && font[.axisHeight] < 350)
        #expect(font.scriptScale > 0.6 && font.scriptScale < 0.8)
        #expect(try font.variants(of: #require(font.glyph(for: "(")), isVertical: true).count > 5)
    }

    @Test func givesEveryPartItsRoom() throws {
        let x = try box("x"), fraction = try box(#"\frac{x}{x}"#), tall = try box(#"\left(\frac{x}{\frac{x}{\frac{x}{x}}}\right)"#)
        #expect(fraction.height > 2 * x.height)
        #expect(tall.height > fraction.height)
        #expect(try box(#"\sqrt{\frac{x}{x}}"#).ascent > fraction.ascent)
        #expect(try box("x^2").ascent > x.ascent)
        #expect(try box("x_2").descent > x.descent)
        // Limits go above and below only when the formula has its own line.
        #expect(try box(#"\sum_{n=1}^x"#).height > box(#"\sum_{n=1}^x"#, .text).height)
        #expect(try box("a+b").width > box("{a}{+}{b}").width)
        #expect(try box("-b").width < box("a-b").width - box("a").width)
        // Brackets of any size are put together from parts.
        let rows = Array(repeating: "x", count: 30).joined(separator: #"\\"#)
        #expect(try box("\\begin{pmatrix}\(rows)\\end{pmatrix}").height >= box("\\begin{matrix}\(rows)\\end{matrix}").height)
    }

    @Test func drawsOrRefuses() throws {
        let formula = try #require(FormulaImage.make("x^2", isDisplay: false, textSize: 13))
        #expect(formula.image.isTemplate)
        #expect(formula === FormulaImage.make("x^2", isDisplay: false, textSize: 13))
        #expect(FormulaImage.make(#"\frac{1}"#, isDisplay: false, textSize: 13) == nil)
        // Too wide to be drawn as one image.
        #expect(FormulaImage.make(String(repeating: "x+", count: 1000), isDisplay: true, textSize: 18) == nil)
    }

    @Test func survivesDeepAndLongFormulas() {
        for (start, end) in [(#"\frac{x}{"#, "}"), (#"\sqrt{"#, "}"), ("x^{", "}"), (#"\left("#, #"\right)"#), (#"\begin{matrix}"#, #"\end{matrix}"#), ("{", "}")] {
            for depth in 1...45 {
                _ = FormulaImage.make(String(repeating: start, count: depth) + "x" + String(repeating: end, count: depth), isDisplay: true, textSize: 13)
            }
        }
        _ = FormulaImage.make(String(repeating: #"x\\"#, count: 1300), isDisplay: true, textSize: 13)
        _ = FormulaImage.make(String(repeating: "&", count: 3900), isDisplay: true, textSize: 13)
        _ = FormulaImage.make(String(repeating: #"\text{あ}"#, count: 400), isDisplay: true, textSize: 13)
    }

    /// The box can be as narrow as 360 points.
    @Test func neverMakesTextWiderThanTheBox() throws {
        let formula = (1...7).map { "x_{\($0)}" }.joined(separator: "+")
        let natural = try #require(FormulaImage.make(formula, isDisplay: false, textSize: 13)).image.size.width
        for width in [natural + 1, natural * 0.7] {
            let view = NSHostingView(rootView: AnswerText(text: "\\(\(formula)\\)", textSize: 13, formulaWidth: width))
            #expect(view.fittingSize.width <= width + 2)
            #expect(view.fittingSize.width > width * 0.9)
        }
        // Smaller than this is hard to read. The source is text, which goes on in the next line.
        let text = AnswerBlock.format("\\(\(formula)\\)")
        #expect(Text(text, textSize: 13, maximumWidth: natural * 0.5) == Text(text))
        #expect(natural > 100)
    }

    @Test func putsFormulasInTheTextOnlyWhenTheyCanBeDrawn() {
        func text(_ markdown: String) -> Text { Text(AnswerBlock.format(markdown), textSize: 13, maximumWidth: 400) }
        #expect(text(#"a \(x\) b"#) != Text(AnswerBlock.format(#"a \(x\) b"#)))
        for markdown in [#"a \(\frac{1}\) b"#, "a $5 and $10", "a", #"\("# + String(repeating: "x+", count: 200) + #"x\)"#] {
            #expect(text(markdown) == Text(AnswerBlock.format(markdown)))
        }
    }
}

import Testing
@testable import AsideCore

struct MathParserTests {
    private let x = MathNode.symbol("𝑥", .ordinary), one = MathNode.symbol("1", .ordinary), two = MathNode.symbol("2", .ordinary)

    @Test func readsTheStructure() {
        #expect(MathParser.parse(#"\frac{1}{x}"#) == .fraction(one, x, hasLine: true, nil))
        #expect(MathParser.parse(#"\frac12"#) == .fraction(one, two, hasLine: true, nil))
        #expect(MathParser.parse("x_1^2") == .scripts(x, sub: one, sup: two, limits: nil))
        #expect(MathParser.parse(#"\sqrt[2]{x}"#) == .root(x, degree: two))
        #expect(MathParser.parse(#"\left(x\right]"#) == .fenced("(", [x], ["]"]))
        #expect(MathParser.parse(#"\begin{pmatrix}1&2\\x&1\\\end{pmatrix}"#)
            == .fenced("(", [.table([[one, two], [x, one]], .matrix(""))], [")"]))
        #expect(MathParser.parse(#"\sum\limits_x"#) == .scripts(.symbol("∑", .op), sub: x, sup: nil, limits: true))
        #expect(MathParser.parse(#"\text{if } x"#) == .row([.text("if ", .upright, .ordinary), x]))
        #expect(MathParser.parse(#"x \\ x"#) == .table([[x], [x]], .centred))
    }

    @Test func usesTheRightLetters() {
        #expect(MathParser.parse(#"\mathbb{R}"#) == .symbol("ℝ", .ordinary))
        #expect(MathParser.parse(#"\mathcal{L}"#) == .symbol("ℒ", .ordinary))
        #expect(MathParser.parse("h") == .symbol("ℎ", .ordinary))
        #expect(MathParser.parse(#"\mathbf{A}"#) == .symbol("𝐀", .ordinary))
        #expect(MathParser.parse(#"\alpha"#) == .symbol("𝛼", .ordinary))
        #expect(MathParser.parse(#"\mathrm{d}"#) == .symbol("d", .ordinary))
    }

    /// Each of these is shown as its source instead.
    @Test(arguments: [
        "", " ", #"\unknown"#, #"\frac{1}"#, "{x", "x}", "x^", "x^1^2", #"\left(x"#, #"x\right)"#, #"\begin{pmatrix}1"#,
        #"\begin{pmatrix}1\end{bmatrix}"#, #"\begin{tikzpicture}x\end{tikzpicture}"#, #"\sqrt[2"#, "\\", "x % y", "#1",
        #"\def\x{\x\x}\x"#, #"\newcommand{\x}{1}\x"#, #"\input{/etc/passwd}"#, #"\xrightarrow[a]{b}"#, #"\href{https://example.com}{x}"#,
    ])
    func refusesWhatItCannotDraw(latex: String) {
        #expect(MathParser.parse(latex) == nil)
    }

    @Test func survivesHostileInput() {
        for piece in ["{", #"\frac{"#, #"\sqrt"#, #"\sqrt["#, "x^", "x_{", #"\left("#, #"\begin{matrix}"#, "'", #"\hat"#, #"\displaystyle "#] {
            #expect(MathParser.parse(String(repeating: piece, count: 300)) == nil || piece == "'")
            #expect(MathParser.parse(String(repeating: piece, count: 100_000)) == nil)
        }
        let deep = String(repeating: "{", count: 5000) + "x" + String(repeating: "}", count: 5000)
        #expect(MathParser.parse(deep) == nil)
    }
}

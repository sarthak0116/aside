import AppKit
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct CodeTextTests {
    private let code = "/* a\nb */ let x = \"é\" // c\n\nfunc f() -> Int { 1 }\n"

    @Test func looksTheSameAtEveryLength() {
        let typed = CodeFormatter()
        for length in 0...code.count {
            let part = String(code.prefix(length)), formatted = typed.format(part, language: "swift")
            #expect(formatted == CodeFormatter().format(part, language: "swift"))
            #expect(String(formatted.characters) == part)
        }
    }

    @Test func followsCodeThatIsCutOrReplaced() {
        let formatter = CodeFormatter()
        for part in ["let a\n/* b\nc", "let a\n/*", "let", "", "var b\n1"] {
            #expect(formatter.format(part, language: "swift") == CodeFormatter().format(part, language: "swift"))
        }
        #expect(formatter.format("var b\n1", language: "sql") == CodeFormatter().format("var b\n1", language: "sql"))
    }

    @Test func leavesUnknownLanguagesPlain() {
        #expect(CodeFormatter().format(code, language: "") == AttributedString(code))
    }

    @Test func usesOtherColoursInDarkMode() throws {
        func red(_ name: NSAppearance.Name) throws -> CGFloat {
            var red: CGFloat?
            try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
                red = CodeFormatter.color(of: .keyword).usingColorSpace(.sRGB)?.redComponent
            }
            return try #require(red)
        }
        #expect(try red(.aqua) < red(.darkAqua))
    }
}

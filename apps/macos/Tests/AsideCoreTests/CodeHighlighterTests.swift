import Testing
@testable import AsideCore

struct CodeHighlighterTests {
    /// The coloured parts, such as "keyword:let".
    private func parts(_ code: String, _ language: String) throws -> [String] {
        var highlighter = try #require(CodeHighlighter(language: language))
        return code.split(separator: "\n", omittingEmptySubsequences: false).flatMap { line in
            highlighter.tokens(in: line).map { "\($0.kind):\(line[$0.range])" }
        }
    }

    @Test func coloursEachKind() throws {
        #expect(try parts("let a: Int = 1.5 // one\nprint(\"hi\")", "swift") == [
            "keyword:let", "type:Int", "number:1.5", "comment:// one", "string:\"hi\"",
        ])
    }

    @Test func remembersWhatIsOpenOnTheNextLine() throws {
        #expect(try parts("/* a\nlet */ let", "swift") == ["comment:/* a", "comment:let */", "keyword:let"])
        #expect(try parts("x = \"\"\"a\nif\n\"\"\"\nif", "python") == [
            "string:\"\"\"a", "string:if", "string:\"\"\"", "keyword:if",
        ])
        // An ordinary string ends with its line.
        #expect(try parts("\"a\nlet", "swift") == ["string:\"a", "keyword:let"])
    }

    @Test func keepsMarksInsideStringsAndComments() throws {
        #expect(try parts(#"f("a \" // b") // "c""#, "js") == [#"string:"a \" // b""#, #"comment:// "c""#])
        #expect(try parts(#"f("\"#, "js") == [#"string:"\"#])
    }

    @Test func leavesLookalikesAlone() throws {
        #expect(try parts("a.default 0...5 letter", "swift") == ["number:0", "number:5"])
        #expect(try parts("echo don't $# a#b # c", "bash") == ["comment:# c"])
        #expect(try parts("fn f<'a>(x: &'a str)", "rust") == ["keyword:fn", "keyword:str"])
        #expect(try parts("<p>don't stop 5</p>", "html") == ["keyword:p", "keyword:p"])
    }

    @Test func knowsWhatIsSpecialInALanguage() throws {
        #expect(try parts("f'a' b", "py") == ["string:'a'"])
        #expect(try parts("select 1 -- x", "sql") == ["keyword:select", "number:1", "comment:-- x"])
        #expect(try parts("#include <a>", "c") == ["keyword:#include"])
        #expect(try parts("@media { color: #fff; }", "css") == ["keyword:@media", "number:#fff"])
        #expect(try parts("@State var", "swift") == ["keyword:@State", "keyword:var"])
        #expect(try parts("<!-- a\nb --><a href=\"b\">", "xml") == [
            "comment:<!-- a", "comment:b -->", "keyword:a", "string:\"b\"",
        ])
    }

    @Test func readsTheNameOfTheLanguage() {
        for name in ["swift", "JS title=app.js", "c++", "tsx {1,3}", "yml"] { #expect(CodeHighlighter(language: name) != nil) }
        for name in ["", " ", "text", "brainfuck"] { #expect(CodeHighlighter(language: name) == nil) }
    }

    /// Unfinished code of every length must not crash, and tokens must be in order.
    @Test(arguments: ["swift", "js", "python", "sh", "html", "css", "sql", "c", "rust", "json", "yaml"])
    func survivesAnyText(language: String) throws {
        let code = "\"\"\"é👩‍👩‍👧\\\n'''/*<!-- @ # #fff 1. 1.5x .5 `a\n--> */ \\\\\" ' <a </b @x #y _z 9_9 ``` -- //"
        for length in 0...code.count {
            var highlighter = try #require(CodeHighlighter(language: language))
            for line in code.prefix(length).split(separator: "\n", omittingEmptySubsequences: false) {
                var end = line.startIndex
                for token in highlighter.tokens(in: line) {
                    #expect(end <= token.range.lowerBound && !token.range.isEmpty)
                    end = token.range.upperBound
                }
                #expect(end <= line.endIndex)
            }
        }
    }
}

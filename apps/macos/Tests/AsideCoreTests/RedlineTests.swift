import Testing
@testable import AsideCore

struct RedlineTests {
    /// Removed text in [ ], new text in { }.
    private func marks(_ old: String, _ new: String) -> String {
        Redline(from: old, to: new).parts.map {
            switch $0 {
            case .same(let text): text
            case .change(_, let old, let new): (old.isEmpty ? "" : "[\(old)]") + (new.isEmpty ? "" : "{\(new)}")
            }
        }.joined()
    }

    @Test func marksWholeWords() {
        #expect(marks("The build is broken.", "The build is fixed.") == "The build is [broken]{fixed}.")
        #expect(marks("a very good day", "a good day") == "a [very ]good day")
        #expect(marks("a good day", "a good day, Sam") == "a good day{, Sam}")
        #expect(marks("same", "same") == "same")
    }

    /// The space before a word is the same in both.
    @Test func leavesSpacesOutOfTheMarks() {
        #expect(marks("The build is broken since yesterday.", "The build has been broken since yesterday.") == "The build [is]{has been} broken since yesterday.")
        #expect(marks("Look at it at some point. Thanks", "Look at it today? Thanks") == "Look at it [at some point.]{today?} Thanks")
    }

    /// Many small marks next to each other cannot be read.
    @Test func joinsChangesThatHaveLittleBetweenThem() {
        #expect(marks("I would like to ask you", "Can we ask you") == "[I would like to]{Can we} ask you")
        // But not across lines, so that each paragraph can be taken back on its own.
        #expect(marks("one\ntwo", "1\n2") == "[one]{1}\n[two]{2}")
    }

    @Test(arguments: [
        ("The build is broken.", "The build is fixed."), ("a b c d", "d c b a"), ("one\n\ntwo\n", "one\ntwo"),
        ("👨‍👩‍👧 hello 🇮🇳", "👨‍👩‍👧 bye 🇫🇷"), ("今日は天気がいいです。", "今日は天気が悪いです。"), ("Straße, é", "Strasse; e"),
        ("a\r\nb\r\nc", "a\r\nx\r\nc"), ("same", "same"), ("a", ""), ("", "a"), ("  two  spaces ", "two spaces"),
        ("let a = b[0]\n\tprint(a)", "let a = b.first\n\tprint(a!)"),
    ]) func everyChangeCanBeKeptOrTakenBack(old: String, new: String) {
        let redline = Redline(from: old, to: new)
        #expect(redline.text(without: []) == new)
        #expect(redline.text(without: Set(0..<redline.changeCount)) == old)
    }

    @Test func takesBackOneChange() {
        let redline = Redline(from: "The red fox saw the lazy dog", to: "The brown fox saw the happy dog")
        #expect(redline.changeCount == 2)
        #expect(redline.text(without: [0]) == "The red fox saw the happy dog")
        #expect(redline.text(without: [1]) == "The brown fox saw the lazy dog")
    }

    @Test func findsWordsWithoutSpaces() {
        #expect(marks("今日は天気がいいです。", "明日は天気がいいです。") == "[今日]{明日}は天気がいいです。")
    }

    /// Claude writes ordinary line breaks. Otherwise each line of the text would count as changed.
    @Test func keepsWindowsLineBreaks() {
        #expect(marks("a\r\nb\r\nc", "a\nx\nc") == "a\r\n[b]{x}\r\nc")
    }

    /// For example a translation. Everything would be marked, and nothing could be read.
    @Test func knowsWhenMarksWouldBeInTheWay() {
        #expect(Redline(from: "Good morning Maria, how are you today?", to: "Guten Morgen Maria, wie geht es dir heute?").isTooDifferent)
        #expect(Redline(from: String(repeating: "a long story ", count: 50), to: "a long story").isTooDifferent)
        #expect(!Redline(from: "The build is broken.", to: "The build is fixed.").isTooDifferent)
        #expect(!Redline(from: "same", to: "same").isTooDifferent)
    }
}

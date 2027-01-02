import AppKit
import SwiftUI
import Testing
@testable import Aside
@testable import AsideCore

@MainActor
struct FindTests {
    private let find = Find()

    private func turn(_ question: String, _ answer: String) -> Turn { Turn(question: question, answer: answer) }

    @Test func findsWhatTheChatShows() {
        let turns = [
            turn("Where is Café Uno?", "A **caf**e.\n\n- one cafe\n- [two](https://cafe.example)\n\n```swift\nlet cafe = 1\n```"), turn("Thanks", "")
        ]
        let places = Find.matches(of: "cafe", in: turns).map(\.place)
        // Not the address of the link, which is not on screen.
        #expect(places == [
            Find.place(of: turns[0]), Find.place(of: turns[0], block: 0), Find.place(of: turns[0], block: 1), Find.place(of: turns[0], block: 2),
        ])
        #expect(Find.matches(of: "", in: turns).isEmpty)
        #expect(Find.matches(of: "s", in: [turn("s---s", "")]).map(\.depth) == [0, 0.8])
    }

    @Test func goesAroundAndCloses() {
        var shown: [CGFloat] = [], closes = 0
        let turns = [turn("one", "one"), turn("two", "one")]
        find.onShow = { shown.append($0) }
        find.onClose = { closes += 1 }
        find.follow(turns)
        for (index, place) in [Find.place(of: turns[0]), Find.place(of: turns[0], block: 0), Find.place(of: turns[1], block: 0)].enumerated() {
            find.frames[place] = CGRect(x: 0, y: 100 * index, width: 10, height: 20)
        }
        find.open()
        find.text = "ONE"
        #expect(find.status == "1 of 3")
        find.move(by: -1)
        #expect(find.status == "3 of 3")
        find.move(by: 1)
        #expect(shown == [0, 200, 0])
        find.text = "three"
        #expect(find.status == "None")
        find.move(by: 1)
        find.follow([])
        #expect(!find.isOpen && find.text.isEmpty && closes == 1)
        #expect(!find.close())
    }

    @Test func marksOnlyTheMatches() {
        let text = Find.mark("b", in: AttributedString("abcB"))
        #expect(text.runs.filter { $0.backgroundColor != nil }.map { String(text[$0.range].characters) } == ["b", "B"])
    }
}

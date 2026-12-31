import Foundation
import Testing
@testable import AsideCore

struct PanelTests {
    @Test func readsItemsAndSkipsWrongOnes() throws {
        let panel = try #require(Panel(json: """
            {"title": "Today", "new": 1, "items": [
                {"type": "tiles", "tiles": [{"value": 17.5, "label": "Now"}]},
                {"type": "list", "rows": [{"title": "Milk", "done": true}]},
                {"type": "hologram"}, {"type": "chart", "points": []}, {"type": "gauge"}, 7,
                {"type": "chart", "points": [{"label": "a", "value": 1.7e308}, {"label": "b", "value": -1.7e308}]},
                {"type": "countdown", "until": "2026-12-29T16:30:00+05:30"},
                {"type": "buttons", "buttons": [{"title": "Next", "ask": "Next day"}]}
            ]}
            """))
        #expect(panel.items.count == 4)
        #expect(panel.items[2] == .countdown(label: nil, until: Date(timeIntervalSince1970: 1_798_542_000)))
        #expect(panel.plainText.hasPrefix("Today\nNow: 17.5\nMilk, done\n"))
        for json in ["", "{", "[]", "{}", #"{"items": []}"#, #"{"items": [{"type": "x"}]}"#] { #expect(Panel(json: json) == nil) }
    }

    @Test func resultsFollowTheInputs() throws {
        let panel = try #require(Panel(json: """
            {"items": [
                {"type": "input", "id": "bill", "kind": "text", "label": "Bill", "value": "2,450"},
                {"type": "input", "id": "tip", "kind": "choice", "label": "Tip", "value": "10%", "choices": ["10%", "20%"]},
                {"type": "input", "id": "people", "kind": "stepper", "label": "People", "value": 90, "min": 1, "max": 5},
                {"type": "input", "id": "plan", "kind": "choice", "label": "Plan", "choices": ["Slow", "Fast"]},
                {"type": "result", "label": "Each", "formula": "bill * (1 + tip / 100) / people", "prefix": "₹", "decimals": 0}
            ]}
            """))
        guard case .input(let tip) = panel.items[1], case .input(let plan) = panel.items[3], case .result(let each) = panel.items[4] else {
            throw Refusal("other items")
        }
        var values = PanelValues(panel)
        #expect(values.numbers == ["bill": 2450, "tip": 10, "people": 5, "plan": 0])
        #expect(values.text(of: each) == "₹539")
        values.choose("20%", in: tip)
        values.choose("Fast", in: plan)
        #expect(values.text(of: each) == "₹588")
        #expect(values.numbers["plan"] == 1)
        #expect(values.fill("Pay {bill} for {people}, {other}", in: panel) == "Pay 2,450 for 5, {other}")
    }

    @Test func putsUnitsWherePeopleWriteThem() {
        #expect(["₹", "%", "°C", "years", " kg ", "", nil].map { Panel.add($0, to: "5") } == ["₹5", "5%", "5°C", "5 years", "5 kg", "5", "5"])
    }

    @Test(arguments: [
        ("1 + 2 * 3", 7), ("(1 + 2) * 3", 9), ("2 ^ 3 ^ 2", 512), ("-2 ^ 2", -4), ("10 / 4 - 1", 1.5), ("a * 2", 6), ("8 - 3 - 2", 3),
        ("max(1, a, 2)", 3), ("round(2.6) + floor(2.6) + ceil(2.1)", 8), ("sqrt(16) + abs(-1) + pow(2, 3)", 13),
    ]) func calculates(formula: String, result: Double) {
        #expect(Calculator(formula, ["a": 3]).result == result)
    }

    @Test(arguments: ["", "1 +", "(1", "b", "1 2)", "run(1)", "a.b", "1..2", "import x", String(repeating: "(", count: 400) + "1"])
    func refusesWhatIsNoFormula(text: String) {
        #expect(Calculator(text, ["a": 3]).result == nil)
    }

    @Test func aPanelIsABlockOfItsOwn() {
        #expect(AnswerBlock.parse("Hi\n```panel\n{}\n```") == [.text("Hi"), .panel(json: "{}", isComplete: true)])
        #expect(AnswerBlock.parse("```panel\n{\"it") == [.panel(json: "{\"it", isComplete: false)])
        #expect(AnswerBlock.plainText("```panel\n{\"items\": [{\"type\": \"text\", \"text\": \"Hello\"}]}\n```") == "Hello")
    }
}

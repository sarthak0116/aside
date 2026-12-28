import Foundation
import Testing
@testable import AsideCore

struct PlayerTests {
    static let json = #"""
        {"title":"Bubble sort","items":[{"type":"text","text":"Watch"},
         {"type":"player","language":"python","code":"for i in a:\n  pass",
          "inputs":[{"name":"a","label":"Numbers","value":[5,2,4]}],
          "script":"function run({a}, show) { show({line: 1, array: a}); }"}]}
        """#

    private func input(_ value: String) throws -> Player.Input {
        try JSONDecoder().decode(Player.Input.self, from: Data(#"{"name":"a","label":"A","value":\#(value)}"#.utf8))
    }

    private func reason(_ text: String, for value: String) throws -> String? {
        do { _ = try input(value).read(text) } catch { return error.localizedDescription }
        return nil
    }

    @Test func readsAPlayer() throws {
        let panel = try #require(Panel(json: Self.json))
        guard case .player(let player) = panel.items.last else { throw Refusal("no player") }
        #expect(player.language == "python")
        #expect(player.runs.map(\.code) == ["for i in a:\n  pass"])
        #expect(player.inputs.map(\.value) == [.list([.number(5), .number(2), .number(4)])])
        #expect(player.canShuffle)
        // Without code or a script there is nothing to play, but the rest of the panel stays.
        for key in ["code", "script"] {
            #expect(Panel(json: Self.json.replacing("\"\(key)\"", with: "\"x\""))?.items == [.text("Watch")])
        }
        let long = String(repeating: "a", count: 20_001)
        #expect(Panel(json: Self.json.replacing("for i in a:", with: long))?.items.count == 1)
    }

    @Test func readsWhatTheUserTypes() throws {
        #expect(try input("[1]").read("5, 2 4,,") == .list([.number(5), .number(2), .number(4)]))
        #expect(try input(#"["x"]"#).read("New York, a") == .list([.text("New York"), .text("a")]))
        #expect(try input("3").read(" 7 ") == .one(.number(7)))
        #expect(try input(#""cat""#).read("a, b") == .one(.text("a, b")))
        #expect(try reason("", for: "[1]") == "Type at least one value.")
        #expect(try reason(" , ", for: "[1]") == "Type at least one value.")
        #expect(try reason("", for: "3") == "Type at least one value.")
        for text in ["5, x", "inf", "nan"] { #expect(try reason(text, for: "[1]") == "Use numbers only.", "\(text)") }
        #expect(try reason(Array(repeating: "1", count: 61).joined(separator: " "), for: "[1]") == "Use up to 60 values.")
    }

    /// What is in the field must mean the same when it is read again.
    @Test(arguments: ["[1000, 2.125, -3]", "[1]", #"["b", "a"]"#, "1500", #""New York""#])
    func textCanBeReadAgain(value: String) throws {
        let input = try input(value)
        #expect(try input.read(input.text) == input.value)
    }

    @Test func shufflesOnlyNumbers() throws {
        for value in ["[1]", #"["b", "a"]"#, "3"] {
            let player = try JSONDecoder().decode(Player.self, from: Data(#"{"code":"a","script":"b","inputs":[{"name":"a","label":"A","value":\#(value)}]}"#.utf8))
            #expect(!player.canShuffle, "\(value)")
        }
    }

    @Test func copiesTitleAndCode() {
        #expect(Panel(json: Self.json)?.plainText == "Bubble sort\nWatch\nfor i in a:\n  pass")
    }
}

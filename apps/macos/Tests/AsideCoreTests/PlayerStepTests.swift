import Foundation
import Testing
@testable import AsideCore

struct PlayerStepTests {
    private func read(_ json: String) -> PlayerStep? { PlayerStep.read(Data(json.utf8)) }

    private func ids(_ arrays: [Int]...) throws -> [[Int]] {
        PlayerStep.identities(try arrays.map { try #require(read(#"{"array":{"values":\#($0)}}"#)) })
    }

    @Test func readsAStep() throws {
        let step = try #require(read("""
            {"line":3,"note":"Swap","vars":[{"name":"i","value":0}],
             "array":{"values":[5,2],"swap":[0,1],"pointers":[{"name":"j","index":0}]}}
            """))
        #expect(step.line == 3)
        #expect(step.note == "Swap")
        #expect(step.vars == [.init(name: "i", value: .number(0))])
        let array = try #require(step.array)
        #expect(array.values == [.number(5), .number(2)])
        #expect(array.swap == [0, 1])
        #expect(array.compare.isEmpty)
        #expect(array.pointers == [.init(name: "j", index: 0)])
        #expect(step.calls == nil)
    }

    @Test func dropsMarksOutsideTheArray() throws {
        let array = try #require(read("""
            {"array":{"values":[1,2],"compare":[1,2,-1],"pointers":[{"name":"i","index":1},{"name":"n","index":2}]}}
            """)?.array)
        #expect(array.compare == [1])
        #expect(array.pointers.map(\.name) == ["i"])
    }

    @Test func cutsWhatIsTooLong() throws {
        let row = Array(repeating: 1, count: 70), long = String(repeating: "a", count: 400)
        let step = try #require(read(#"{"note":"\#(long)","array":{"values":\#(row)},"grid":{"cells":\#(Array(repeating: row, count: 30))}}"#))
        #expect(step.note.count == 300)
        #expect(step.array?.values.count == 60)
        #expect(step.grid?.cells.map(\.count) == Array(repeating: 20, count: 20))
    }

    @Test func keepsTheNewestCalls() throws {
        let step = try #require(read(#"{"calls":\#(Array(0..<70)),"queue":\#(Array(0..<70))}"#))
        #expect(step.calls?.last == .number(69))
        #expect(step.calls?.count == 60)
        #expect(step.queue?.first == .number(0))
    }

    @Test func whatIsLeftOutStaysTheSame() throws {
        let steps = try [#"{"line":1,"note":"a","vars":[{"name":"i","value":0}],"array":{"values":[1]},"stack":[2]}"#, #"{"line":2,"stack":[]}"#]
            .map { try #require(read($0)) }
        let last = try #require(PlayerStep.filled(steps).last)
        #expect(last.array?.values == [.number(1)])
        #expect(last.vars.map(\.name) == ["i"])
        // An empty stack is not a missing one, and a note belongs to its step.
        #expect(last.stack == [])
        #expect(last.note == "")
        #expect(last.line == 2)
    }

    @Test func refusesWhatIsNoStep() {
        for json in ["", "[]", "7"] { #expect(read(json) == nil) }
        // One wrong part must not hide the others.
        let step = read(#"{"line":"x","note":"Hi","array":{"values":{}}}"#)
        #expect(step?.note == "Hi")
        #expect(step?.line == nil)
        #expect(step?.array == nil)
    }

    @Test func dropsMarksOutsideTheGrid() throws {
        let grid = try #require(read(#"{"grid":{"cells":[[1,2],[3]],"at":[[0,1],[1,1],[99,-1],[]],"done":[[0],[5,5,5],[1,0]]}}"#)?.grid)
        #expect(grid.at == [[0, 1]])
        #expect(grid.done == [[1, 0]])
    }

    @Test(arguments: [(0.001, "0.001"), (2024, "2024"), (-3, "-3"), (1234567, "1234567"), (12345.678, "12345.678"), (1.0 / 3, "0.333"), (1e300, "1E300")])
    func numbersReadAsInCode(number: Double, text: String) {
        #expect(PlayerValue.number(number).text == text)
    }

    @Test func textOfValues() {
        #expect([PlayerValue.number(3), .number(2.5), .text("a"), .text("Infinity"), .text("-Infinity")].map(\.text) == ["3", "2.5", "a", "∞", "-∞"])
    }

    @Test func aSwapKeepsBothBars() throws {
        #expect(try ids([5, 2, 4], [2, 5, 4], [2, 4, 5]) == [[0, 1, 2], [1, 0, 2], [1, 2, 0]])
    }

    @Test func equalValuesAndOverwritesKeepTheirPlace() throws {
        #expect(try ids([3, 3], [3, 3]) == [[0, 1], [0, 1]])
        #expect(try ids([5, 2], [2, 2]) == [[0, 1], [0, 1]])
        #expect(try ids([2, 1], [1, 2], [7, 8, 9]) == [[0, 1], [1, 0], [0, 1, 2]])
    }
}

import AsideCore
import Foundation
import Testing
@testable import Aside

struct PlayerArrayTests {
    private func steps(_ arrays: String...) throws -> [PlayerStep] {
        try arrays.map { try #require(PlayerStep.read(Data(#"{"array":{"values":\#($0)}}"#.utf8))) }
    }

    @Test func rangeIncludesZero() throws {
        #expect(PlayerBars.range(of: try steps("[3, 9]", "[4, 5]")) == 0...9)
        #expect(PlayerBars.range(of: try steps("[-4, 5]")) == -4...5)
        #expect(PlayerBars.range(of: try steps("[-4, -5]")) == -5...0)
        #expect(PlayerBars.range(of: try steps("[0, 0]")) == 0...1)
        #expect(PlayerBars.range(of: try steps("[]", #"["x"]"#)) == 0...1)
    }

    @Test func everyBarCanBeSeen() {
        #expect(PlayerBars.height(0, in: 0...9, of: 90) == 2)
        #expect(PlayerBars.height(5, in: -4...5, of: 90) == 50)
        #expect(PlayerBars.height(-4, in: -4...5, of: 90) == 40)
    }

    @Test func barsNeedNumbers() throws {
        let rows = try steps("[1, 2]", #"[1, "Infinity"]"#, "[]").compactMap(\.array)
        #expect(rows.map(PlayerBars.canShow) == [true, false, false])
    }
}

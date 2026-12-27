import AppKit
import AsideCore
import Testing
@testable import Aside

@MainActor
struct SelectionServiceTests {
    /// Uses a private pasteboard, so the user's clipboard is never touched.
    private func quotes(selecting text: String) -> [Quote] {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString(text, forType: .string)
        var quotes: [Quote] = []
        var error = NSString()
        SelectionService { quotes.append($0) }.askAboutSelection(pasteboard, userData: nil, error: &error)
        return quotes
    }

    @Test func handsOverTheSelection() {
        #expect(quotes(selecting: "error 42") == [Quote("error 42")])
    }

    @Test func ignoresAnEmptySelection() {
        #expect(quotes(selecting: " \n ").isEmpty)
    }

    /// macOS finds the method by the name in Info.plist, so a mismatch would fail silently.
    @Test func matchesInfoPlist() throws {
        let file = URL(filePath: #filePath).appending(path: "../../../Resources/Info.plist").standardized
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any]
        let service = try #require((info?["NSServices"] as? [[String: Any]])?.first)
        let message = try #require(service["NSMessage"] as? String)
        #expect(SelectionService.instancesRespond(to: Selector(message + ":userData:error:")))
        #expect(service["NSSendTypes"] as? [String] == [NSPasteboard.PasteboardType.string.rawValue])
        #expect(service["NSPortName"] as? String == info?["CFBundleName"] as? String)
    }
}

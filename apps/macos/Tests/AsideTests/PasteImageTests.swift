import AppKit
import AsideCore
import Testing
import UniformTypeIdentifiers
@testable import Aside

@MainActor
struct PasteImageTests {
    private static let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    private static let png = picture.representation(using: .png, properties: [:])!

    /// Uses a private pasteboard, so the user's clipboard is never touched.
    private func hasImage(_ fill: (NSPasteboard) -> Void) -> Bool {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        fill(pasteboard)
        return pasteboard.imageSource != nil
    }

    /// Copies a file the way Finder does: its address, its name and a picture of its icon.
    private func hasImage(copyingFile name: String, _ contents: Data, withName: Bool = true) throws -> Bool {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: name)
        try contents.write(to: file)
        return hasImage {
            $0.setString(file.absoluteString, forType: .fileURL)
            if withName { $0.setString(name, forType: .string) }
            $0.setData(Self.png, forType: .png)
        }
    }

    @Test func findsAnImage() {
        #expect(hasImage { $0.setData(Self.png, forType: .png) })
        #expect(hasImage { $0.setData(Self.picture.tiffRepresentation, forType: .tiff) })
        #expect(hasImage {
            let jpeg = Self.picture.representation(using: .jpeg, properties: [:])
            $0.setData(jpeg, forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier))
        })
    }

    @Test func textWinsOverAnImage() {
        #expect(!hasImage { _ in })
        #expect(!hasImage { $0.setString("text", forType: .string) })
        #expect(!hasImage {
            $0.setData(Self.png, forType: .png)
            $0.setString("text", forType: .string)
        })
    }

    /// Browsers copy an image together with its address.
    @Test func anImageWinsOverItsWebAddress() {
        func imageWins(over text: String) -> Bool {
            hasImage {
                $0.setData(Self.png, forType: .png)
                $0.setString(text, forType: .string)
            }
        }
        #expect(imageWins(over: "https://example.com/chart.png?size=2"))
        #expect(imageWins(over: "HTTP://example.com/chart.png\n"))
        #expect(!imageWins(over: "See https://example.com/chart.png"))
        #expect(!imageWins(over: "https://example.com/a.png\nhttps://example.com/b.png"))
        #expect(!imageWins(over: "https://example.com/a.png is broken"))
        #expect(!imageWins(over: "https:"))
        #expect(!imageWins(over: "file:///chart.png"))
        #expect(!hasImage { $0.setString("https://example.com/chart.png", forType: .string) })
    }

    /// macOS can ask for permission when an app reads the clipboard, so plain text is left to the text field.
    @Test func doesNotReadPlainText() {
        final class Owner: NSObject {
            var wasRead = false
            @objc func pasteboard(_ sender: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
                wasRead = true
                sender.setString("text", forType: type)
            }
        }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let owner = Owner()
        pasteboard.declareTypes([.string], owner: owner)
        #expect(pasteboard.imageSource == nil)
        #expect(!owner.wasRead)
        #expect(pasteboard.string(forType: .string) == "text")
        #expect(owner.wasRead)
    }

    @Test func onlyImageFilesWinOverTheirName() throws {
        #expect(try hasImage(copyingFile: "chart.png", Self.png))
        #expect(try !hasImage(copyingFile: "notes.txt", Data("text".utf8)))
        #expect(try !hasImage(copyingFile: "notes.txt", Data("text".utf8), withName: false))
    }

    @Test func returnWaitsForThePastedImage() async throws {
        let chat = Chat(findClaude: { nil })
        let state = BoxState()
        chat.attach(try #require(CGImageSourceCreateWithData(Self.png as CFData, nil)))
        state.draft = "what is this?"
        state.submit(to: chat)
        #expect(chat.turns.isEmpty)
        for _ in 0..<500 where chat.turns.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(chat.turns.map(\.question) == ["what is this?"])
        #expect(chat.turns.first?.image != nil)
        #expect(state.draft.isEmpty)
    }

    @Test func returnKeepsTheQuestionWhenTheImageIsUnreadable() async throws {
        let chat = Chat(findClaude: { nil })
        let state = BoxState()
        chat.attach(try #require(CGImageSourceCreateWithData(Data(repeating: 0, count: 100) as CFData, nil)))
        state.draft = "what is this?"
        state.submit(to: chat)
        #expect(await chat.loadingImage?.value == false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(chat.turns.isEmpty)
        #expect(state.draft == "what is this?")
    }
}

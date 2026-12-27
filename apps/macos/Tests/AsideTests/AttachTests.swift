import AppKit
import AsideCore
import Testing
import UniformTypeIdentifiers
@testable import Aside

@MainActor
struct AttachTests {
    private static let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    private static let png = picture.representation(using: .png, properties: [:])!

    /// Uses a private pasteboard, so the user's clipboard is never touched.
    private func hasAttachment(_ fill: (NSPasteboard) -> Void) -> Bool {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        fill(pasteboard)
        return !pasteboard.attachments.isEmpty
    }

    /// Copies a file the way Finder does: its address, its name and a picture of its icon.
    private func hasAttachment(copyingFile name: String, _ contents: Data, withName: Bool = true) throws -> Bool {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: name)
        try contents.write(to: file)
        return hasAttachment {
            $0.setString(file.absoluteString, forType: .fileURL)
            if withName { $0.setString(name, forType: .string) }
            $0.setData(Self.png, forType: .png)
        }
    }

    @Test func findsAnImage() {
        #expect(hasAttachment { $0.setData(Self.png, forType: .png) })
        #expect(hasAttachment { $0.setData(Self.picture.tiffRepresentation, forType: .tiff) })
        #expect(hasAttachment {
            let jpeg = Self.picture.representation(using: .jpeg, properties: [:])
            $0.setData(jpeg, forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier))
        })
    }

    @Test func textWinsOverAnImage() {
        #expect(!hasAttachment { _ in })
        #expect(!hasAttachment { $0.setString("text", forType: .string) })
        #expect(!hasAttachment {
            $0.setData(Self.png, forType: .png)
            $0.setString("text", forType: .string)
        })
    }

    /// Browsers copy an image together with its address.
    @Test func anImageWinsOverItsWebAddress() {
        func imageWins(over text: String) -> Bool {
            hasAttachment {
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
        #expect(!hasAttachment { $0.setString("https://example.com/chart.png", forType: .string) })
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
        #expect(pasteboard.attachments.isEmpty)
        #expect(!owner.wasRead)
        #expect(pasteboard.string(forType: .string) == "text")
        #expect(owner.wasRead)
    }

    @Test func filesWinOverTheirName() throws {
        for name in ["chart.png", "notes.txt", "letter.docx"] {
            #expect(try hasAttachment(copyingFile: name, Self.png))
            #expect(try hasAttachment(copyingFile: name, Self.png, withName: false))
        }
    }

    @Test func findsAllCopiedFiles() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let files = [URL(filePath: "/tmp/a.txt"), URL(filePath: "/tmp/b.pdf")]
        pasteboard.writeObjects(files as [NSURL])
        #expect(pasteboard.fileURLs == files)
        #expect(pasteboard.attachments.count == 2)
    }

    /// The box must not cover the text field for clicks, only for files.
    @Test func dropTargetLetsClicksThrough() {
        let target = DropTarget(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
        #expect(target.hitTest(NSPoint(x: 50, y: 20)) == nil)
        #expect(target.registeredDraggedTypes == [.fileURL])
    }

    @Test func hintNamesTheAttachments() async throws {
        let chat = Chat(findClaude: { nil })
        #expect(BoxView.hint(for: chat.attachments) == nil)
        chat.attach([.image(try #require(CGImageSourceCreateWithData(Self.png as CFData, nil)))])
        _ = await chat.loading?.value
        #expect(BoxView.hint(for: chat.attachments) == "Ask about the image…")
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        try Data("text".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        chat.attach([.file(file)])
        _ = await chat.loading?.value
        #expect(BoxView.hint(for: chat.attachments) == "Ask about 2 files…")
        #expect(BoxView.hint(for: [chat.attachments[1]]) == "Ask about \(chat.attachments[1].shortName)…")
    }

    @Test func returnWaitsForAttachments() async throws {
        let chat = Chat(findClaude: { nil })
        let state = BoxState()
        chat.attach([.image(try #require(CGImageSourceCreateWithData(Self.png as CFData, nil)))])
        state.draft = "what is this?"
        state.submit(to: chat)
        #expect(chat.turns.isEmpty)
        for _ in 0..<500 where chat.turns.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(chat.turns.map(\.question) == ["what is this?"])
        #expect(chat.turns.first?.attachments.count == 1)
        #expect(state.draft.isEmpty)
    }

    @Test func returnKeepsTheQuestionWhenTheImageIsUnreadable() async throws {
        let chat = Chat(findClaude: { nil })
        let state = BoxState()
        chat.attach([.image(try #require(CGImageSourceCreateWithData(Data(repeating: 0, count: 100) as CFData, nil)))])
        state.draft = "what is this?"
        state.submit(to: chat)
        #expect(await chat.loading?.value == false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(chat.turns.isEmpty)
        #expect(state.draft == "what is this?")
    }
}

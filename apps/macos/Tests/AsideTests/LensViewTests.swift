import AppKit
import AsideCore
import Combine
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct LensViewTests {
    private static let fakeClaude = #"""
    #!/bin/sh
    text() { printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"'"$1"'"}}}'; }
    while read -r line; do
      case "$line" in *catch*)
        text '{\"quote\":\"60 days\",\"note\":\"Long.\"}\n{\"quote\":\"90 days\",\"note\":\"Gone.\"}\n'
        [ -n "$slow" ] || echo '{"type":"result","is_error":false}' ;;
      esac
    done
    """#

    private func reader() throws -> LensReader {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "claude")
        try Self.fakeClaude.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return LensReader(findClaude: { file })
    }

    /// "60 days" takes the part from 10 to 20 % of the width and from 50 to 60 % of the height.
    private let page = ReadPicture(text: ScreenText(lines: ["Cancel 60 days before."])) { _ in CGRect(x: 0.1, y: 0.5, width: 0.1, height: 0.1) }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    @Test func putsMarksWhereTheWordsAre() async throws {
        let lens = LensState(reader: try reader())
        lens.question = " catch "
        lens.ask(in: CGSize(width: 500, height: 200), model: .haiku) { page }
        #expect(lens.isLooking)
        #expect(lens.status == "Reading the page…")
        try await wait { lens.reader.state == .done }
        #expect(lens.marks.keys.sorted() == [0])
        let mark = try #require(lens.marks[0]?.first)
        #expect(abs(mark.minX - 50) < 0.01 && abs(mark.minY - 100) < 0.01 && abs(mark.width - 50) < 0.01)
        #expect(lens.status == "2 found")
    }

    @Test func aMovedPageLosesItsMarksButKeepsItsNotes() async throws {
        let lens = LensState(reader: try reader())
        lens.question = "catch"
        lens.ask(in: CGSize(width: 500, height: 200), model: .haiku) { page }
        // Before Claude has answered.
        lens.pageMoved()
        try await wait { lens.reader.state == .done }
        #expect(lens.marks.isEmpty)
        #expect(lens.reader.findings.count == 2)
        #expect(lens.status.contains("Press Return to look again"))
        lens.ask(in: CGSize(width: 500, height: 200), model: .haiku) { page }
        try await wait { lens.reader.state == .done }
        #expect(lens.marks.count == 1)
        lens.pageMoved()
        #expect(lens.marks.isEmpty)
    }

    @Test func saysWhyItCannotRead() async throws {
        let lens = LensState(reader: try reader())
        lens.ask(in: .zero, model: .haiku) { page }
        #expect(!lens.isLooking)
        lens.question = "catch"
        lens.ask(in: .zero, model: .haiku) { throw Refusal("Not allowed.") }
        try await wait { !lens.isLooking }
        #expect(lens.status == "Not allowed.")
    }

    @Test func watchesOnlyOtherApps() {
        let watch = PageWatch()
        var counts: [CGEventType: UInt32] = [:], changes = 0, isOwn = true
        watch.count = { counts[$0, default: 0] }
        watch.isOwn = { _ in isOwn }
        watch.onChange = { changes += 1 }
        watch.start()
        watch.check()
        #expect(changes == 0)
        counts[.scrollWheel] = 1
        watch.check()
        #expect(changes == 0)
        isOwn = false
        watch.check()
        #expect(changes == 0)
        counts[.keyDown] = 1
        watch.check()
        watch.check()
        #expect(changes == 1)
        watch.stop()
    }

    @Test func measuresFromTheTopLeftOfTheRightScreen() {
        let second = NSRect(x: 1710, y: -200, width: 1920, height: 1080)
        #expect(ScreenReader.fromTopLeft(NSRect(x: 1810, y: 580, width: 300, height: 200), in: second) == CGRect(x: 100, y: 100, width: 300, height: 200))
    }

    @Test func theFootStaysOnTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let area = NSRect(x: 100, y: 300, width: 400, height: 200)
        #expect(LensController.footFrame(under: area, height: 100, gap: 4, in: screen) == NSRect(x: 100, y: 196, width: 400, height: 100))
        #expect(LensController.footFrame(under: area.offsetBy(dx: 0, dy: -260), height: 100, gap: 4, in: screen).minY == 0)
        #expect(LensController.footFrame(under: area, height: 900, gap: 4, in: screen).height == 400)
    }

    @Test func theWindowsMoveTogetherAndLetClicksThrough() async throws {
        let lens = LensState(reader: try reader())
        let controller = LensController(state: BoxState(), lens: lens, model: { .haiku }) { _ in page }
        controller.open(question: "catch")
        defer { controller.close() }
        #expect(controller.sheet.ignoresMouseEvents)
        #expect(controller.sheet.frame == controller.area)
        controller.ask()
        try await wait { lens.marks.count == 1 }
        let old = controller.area
        controller.bar.setFrameOrigin(NSPoint(x: controller.bar.frame.minX + 30, y: controller.bar.frame.minY - 20))
        try await wait { controller.area != old }
        #expect(controller.area == old.offsetBy(dx: 30, dy: -20))
        #expect(controller.sheet.frame == controller.area)
        #expect(lens.marks.isEmpty)
        controller.close()
        #expect(controller.windows.allSatisfy { !$0.isVisible })
        #expect(lens.question.isEmpty)
    }

    /// The whole way from a picture to a place, with the real text recognition.
    @Test func readsWhereTheWordsAre() async throws {
        let size = NSSize(width: 520, height: 80)
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1040, pixelsHigh: 160, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let font: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]
        ("Cancel " as NSString).draw(at: NSPoint(x: 20, y: 40), withAttributes: font)
        let before = ("Cancel " as NSString).size(withAttributes: font).width
        ("60 days before the end." as NSString).draw(at: NSPoint(x: 20 + before, y: 40), withAttributes: font)
        NSGraphicsContext.restoreGraphicsState()
        let read = try await ScreenReader.read(try #require(rep.cgImage))
        let place = try #require(read.text.find("60 days")?.first)
        let frame = try #require(read.frame(place))
        #expect(abs(frame.minX * size.width - 20 - before) < 4)
        #expect(abs(frame.width * size.width - ("60 days" as NSString).size(withAttributes: font).width) < 6)
        #expect(frame.minY * size.height > 15 && frame.maxY * size.height < 45)
    }
}

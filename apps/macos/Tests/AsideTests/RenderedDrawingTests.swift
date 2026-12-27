import AppKit
import SwiftUI
import Testing
@testable import Aside

@MainActor
struct RenderedDrawingTests {
    private func svg(title: String) -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 20 10\"><title>\(title)</title><rect width=\"20\" height=\"10\"/></svg>"
    }

    private func picture(title: String = "A fox") async throws -> RenderedDrawing {
        try #require(await RenderedDrawing.make(from: svg(title: title)))
    }

    @Test func rendersEachDrawingOnce() async throws {
        #expect(try await picture() === picture())
        #expect(await RenderedDrawing.make(from: "<svg>") == nil)
    }

    @Test func copiesASharpPNG() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        let copier = Copier(pasteboard: pasteboard)
        copier.copy("earlier", id: "a")
        copier.copy(try await picture(), id: "b")
        let png = try #require(pasteboard.data(forType: .png))
        #expect(NSBitmapImageRep(data: png)?.pixelsWide == 1600)
        #expect(pasteboard.string(forType: .string) == nil)
        #expect(copier.copiedID == "b")
    }

    @Test func savesAsPNGOrSVG() async throws {
        let picture = try await picture()
        let file = try picture.makeFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        #expect(file.lastPathComponent == "A fox.png")
        #expect(try Data(contentsOf: file) == picture.png)
        let svgFile = file.deletingPathExtension().appendingPathExtension("svg")
        try picture.write(to: svgFile)
        #expect(try String(contentsOf: svgFile, encoding: .utf8) == svg(title: "A fox"))
    }

    @Test(arguments: [("TCP/IP: a map", "TCP-IP- a map"), ("../x", "Drawing"), (" ", "Drawing")])
    func makesSafeFileNames(title: String, name: String) async throws {
        #expect(try await picture(title: title).fileName == name)
    }

    @Test func draggingThePictureDoesNotMoveTheBox() async throws {
        #expect(try await !DragSourceView(picture: picture()).mouseDownCanMoveWindow)
    }
}

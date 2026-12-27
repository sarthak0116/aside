import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import AsideCore

/// Testing has an Attachment too.
typealias Attachment = AsideCore.Attachment

/// Every file is generated in a temporary folder.
struct AttachmentTests {
    static func file(_ name: String, _ contents: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: name)
        try contents.write(to: file)
        return file
    }

    static func pdf(pages: Int, password: String? = nil) throws -> Data {
        let data = NSMutableData()
        let options = password.map { [kCGPDFContextUserPassword: $0, kCGPDFContextOwnerPassword: $0] as CFDictionary }
        let context = try #require(CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: nil, options))
        for _ in 0..<pages {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// The message shown when the file is refused.
    private func refusal(_ name: String, _ contents: Data) throws -> String? {
        let file = try Self.file(name, contents)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            _ = try Attachment(.file(file))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @Test(arguments: ["a.txt", "a.md", "a.csv", "a.json", "a.log", "a.swift", "a.html", "a.svg", "a.ts", "a.toml", ".gitignore"])
    func readsTextFiles(name: String) throws {
        let file = try Self.file(name, Data("héllo".utf8))
        #expect(Attachment.canAdd(file))
        let attachment = try Attachment(.file(file))
        #expect(attachment.name == name)
        #expect(attachment.size == 6)
        #expect(attachment.characterCount == 5)
        #expect(attachment.block as NSDictionary == [
            "type": "document", "title": name,
            "source": ["type": "text", "media_type": "text/plain", "data": "héllo"],
        ])
    }

    @Test func readsPDFs() throws {
        let pdf = try Self.pdf(pages: 3)
        let attachment = try Attachment(.file(Self.file("report.pdf", pdf)))
        #expect(attachment.pageCount == 3)
        #expect(attachment.block as NSDictionary == [
            "type": "document", "title": "report.pdf",
            "source": ["type": "base64", "media_type": "application/pdf", "data": pdf.base64EncodedString()],
        ])
    }

    @Test(arguments: [("a.heic", UTType.heic), ("a.gif", .gif), ("a.jpg", .jpeg)])
    func convertsImages(name: String, type: UTType) throws {
        let image = try #require(CGImageSourceCreateImageAtIndex(AttachedImageTests.source(width: 40, height: 20), 0, nil))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let attachment = try Attachment(.file(Self.file(name, data as Data)))
        let source = try #require(attachment.block["source"] as? [String: String])
        #expect(attachment.block["type"] as? String == "image")
        #expect(source["media_type"] == "image/png")
    }

    @Test(arguments: ["a.docx", "a.rtf", "a.zip", "a.mp3", "a.mov"])
    func refusesOtherTypes(name: String) throws {
        #expect(try !Attachment.canAdd(Self.file(name, Data("text".utf8))))
        #expect(try refusal(name, Data("text".utf8)) == "\(name) can't be added. Choose an image, a PDF or a text file.")
    }

    @Test func refusesFolders() throws {
        let folder = try Self.file("a.txt", Data()).deletingLastPathComponent()
        #expect(!Attachment.canAdd(folder))
        #expect(throws: Refusal.self) { try Attachment(.file(folder)) }
    }

    @Test func saysWhyAFileIsRefused() throws {
        #expect(try refusal("fits.txt", Data(repeating: 97, count: 10_000_000)) == nil)
        #expect(try refusal("a.txt", Data(repeating: 97, count: 10_000_001)) == "a.txt is too big. The limit is 10 MB.")
        #expect(try refusal("a.txt", Data(" \n".utf8)) == "a.txt is empty.")
        #expect(try refusal("a.txt", Data([0xFF, 0x00]))?.hasPrefix("a.txt can't be added.") == true)
        #expect(try refusal("a.txt", Data([97, 0]))?.hasPrefix("a.txt can't be added.") == true)
        #expect(try refusal("a.png", Data("text".utf8)) == "a.png can't be read.")
        #expect(try refusal("a.pdf", Data("text".utf8)) == "a.pdf can't be read.")
        #expect(try refusal("a.pdf", Self.pdf(pages: 1, password: "secret")) == "a.pdf is protected with a password. Add a copy without one.")
    }

    @Test func shortensLongNames() throws {
        let name = String(repeating: "a", count: 40) + ".txt"
        #expect(try Attachment(.file(Self.file(name, Data("text".utf8)))).shortName == "aaaaaaaaaaaa…aaaaaa.txt")
    }
}

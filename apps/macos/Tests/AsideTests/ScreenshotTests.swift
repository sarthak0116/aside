import AppKit
import AsideCore
import Testing
@testable import Aside

/// Uses scripts in place of the tool of macOS, so nothing takes a picture of the screen.
@MainActor
struct ScreenshotTests {
    private func take(_ script: String) async throws -> (source: AsideCore.Attachment.Source?, file: String) {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tool = folder.appending(path: "tool"), log = folder.appending(path: "log")
        try "#!/bin/sh\necho \"$3\" > '\(log.path)'\n\(script)".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
        let source = await withCheckedContinuation { done in Screenshot.take(with: tool) { done.resume(returning: $0) } }
        return (source, try String(contentsOf: log, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test func givesThePictureAndLeavesNoFile() async throws {
        let icon = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/AppIcon.icns")
        let (source, file) = try await take("cp '\(icon.path)' \"$3\"")
        guard case .image = source else { throw Refusal("no picture") }
        #expect(!file.isEmpty && !FileManager.default.fileExists(atPath: file))
    }

    @Test func givesNothingAfterEsc() async throws {
        #expect(try await take("exit 1").source == nil)
    }
}

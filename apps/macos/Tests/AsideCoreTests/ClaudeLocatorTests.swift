import Foundation
import Testing
@testable import AsideCore

struct ClaudeLocatorTests {
    private func makeFolder(claudePermissions: Int?) throws -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let claudePermissions {
            FileManager.default.createFile(
                atPath: folder.appendingPathComponent("claude").path,
                contents: Data(),
                attributes: [.posixPermissions: claudePermissions]
            )
        }
        return folder.path
    }

    @Test func returnsNilWhenMissing() throws {
        #expect(ClaudeLocator.find(in: [try makeFolder(claudePermissions: nil)]) == nil)
    }

    @Test func skipsFilesThatCannotRun() throws {
        #expect(ClaudeLocator.find(in: [try makeFolder(claudePermissions: 0o644)]) == nil)
    }

    @Test func returnsFirstMatch() throws {
        let empty = try makeFolder(claudePermissions: nil)
        let first = try makeFolder(claudePermissions: 0o755)
        let second = try makeFolder(claudePermissions: 0o755)
        #expect(ClaudeLocator.find(in: [empty, first, second])?.path == "\(first)/claude")
    }
}

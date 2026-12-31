import Foundation
import Testing
@testable import AsideCore

@MainActor
struct SettingsTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/settings.json")

    private func write(_ text: String, atomically: Bool = true) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: atomically ? .atomic : [])
    }

    private func readFile() throws -> [String: Any] { try #require(Settings.parse(Data(contentsOf: file))) }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    @Test func createsTheFileWithDefaults() throws {
        let store = SettingsStore(file: file)
        #expect(store.settings == Settings())
        #expect(store.problem == nil)
        #expect(store.isNew)
        #expect(!SettingsStore(file: file).isNew)
        #expect(Set(try readFile().keys) == Set(Settings().json.keys))
    }

    @Test func missingSettingsGetDefaults() throws {
        try write(#"{"model": "Opus"}"#)
        let store = SettingsStore(file: file)
        #expect(store.settings.model == .opus)
        #expect(store.settings.shortcut == .standard)
    }

    @Test func wrongValuesKeepTheCurrentOnes() {
        var current = Settings()
        current.model = .haiku
        let result = Settings.read(Data(#"{"model": "gpt", "typingAnimation": 0, "shortcut": "cmd+k"}"#.utf8), current: current)
        #expect(result.settings.model == .haiku)
        #expect(result.settings.typingAnimation)
        #expect(result.settings.shortcut.text == "cmd+k")
        #expect(result.problems.count == 2)
    }

    @Test func checksNumbers() {
        func read(_ json: String) -> (settings: Settings, problems: [String]) {
            Settings.read(Data(json.utf8), current: Settings())
        }
        let good = read(#"{"glassTint": 1, "textSize": 16, "saveChats": false, "width": 700, "height": 900, "hideInScreenshots": true}"#)
        #expect(!good.settings.saveChats)
        #expect(good.settings.glassTint == 1)
        #expect(good.settings.textSize == 16)
        #expect(good.settings.width == 700)
        #expect(good.settings.hideInScreenshots)
        #expect(good.settings.height == 900)
        #expect(good.problems.isEmpty)
        let bad = read(#"{"glassTint": true, "textSize": 40, "width": 10, "height": 10}"#)
        #expect(bad.settings == Settings())
        #expect(bad.problems.count == 4)
    }

    @Test func acceptsCurlyQuotes() {
        #expect(Settings.read(Data("{“model”: “opus”}".utf8), current: Settings()).settings.model == .opus)
    }

    @Test(arguments: [true, false]) func followsEditsToTheFile(atomically: Bool) async throws {
        let store = SettingsStore(file: file)
        try write(#"{"model": "opus"}"#, atomically: atomically)
        try await wait { store.settings.model == .opus }
        try write(#"{"model": "haiku"}"#, atomically: atomically)
        try await wait { store.settings.model == .haiku }
    }

    @Test func neverOverwritesABrokenFile() async throws {
        let store = SettingsStore(file: file)
        try write(#"{"model": "opus""#)
        try await wait { store.problem != nil }
        store.update { $0.model = .haiku }
        #expect(store.settings.model == .haiku)
        #expect(try String(contentsOf: file, encoding: .utf8) == #"{"model": "opus""#)
        try write(#"{"model": "opus"}"#)
        try await wait { store.problem == nil && store.settings.model == .opus }
    }

    @Test func savesNoChatsUntilTheFileCanBeRead() async throws {
        for broken in [#"{ "saveChats": false, "#, #"{ "saveChats": "no" }"#] {
            try write(broken)
            let store = SettingsStore(file: file)
            #expect(!store.settings.saveChats)
            try write("{}")
            try await wait { store.settings.saveChats }
        }
    }

    @Test func savingKeepsUnknownSettings() throws {
        try write(#"{"fromTheFuture": 1}"#)
        SettingsStore(file: file).update { $0.model = .haiku }
        #expect(try readFile()["fromTheFuture"] as? Int == 1)
        #expect(try readFile()["model"] as? String == "haiku")
    }

    @Test func savingKeepsASymlink() throws {
        let target = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: target)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        SettingsStore(file: file).update { $0.model = .haiku }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == target.path)
        #expect(try readFile()["model"] as? String == "haiku")
    }

    @Test func savesNumbersTheWayPeopleWriteThem() throws {
        let store = SettingsStore(file: file)
        store.update { $0.glassTint = 0.55 }
        #expect(try String(contentsOf: file, encoding: .utf8).contains("\"glassTint\" : 0.55,"))
        #expect(SettingsStore(file: file).settings.glassTint == 0.55)
    }

    @Test func saysWhenAChangeCannotBeSaved() throws {
        try write("{}")
        let store = SettingsStore(file: file)
        let folder = file.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        store.update { $0.model = .haiku }
        #expect(store.problem != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        store.load()
        #expect(store.problem == nil)
        #expect(store.settings.model == .sonnet)
    }

    @Test func neverOverwritesAFileItCannotOpen() throws {
        try write(#"{"instructions": "mine"}"#)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let store = SettingsStore(file: file)
        #expect(store.problem != nil)
        store.update { $0.model = .haiku }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(try String(contentsOf: file, encoding: .utf8) == #"{"instructions": "mine"}"#)
        store.load()
        #expect(store.problem == nil)
        #expect(store.settings.instructions == "mine")
    }

    @Test func noticesABrokenFileWhenSaving() throws {
        let store = SettingsStore(file: file)
        try write("{")
        store.update { $0.model = .haiku }
        #expect(store.problem != nil)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{")
    }
}

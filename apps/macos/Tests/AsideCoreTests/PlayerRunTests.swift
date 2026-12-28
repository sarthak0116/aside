import Foundation
import Testing
@testable import AsideCore

/// These tests run scripts in the real lock. The attacks would do no harm if they got out.
struct PlayerRunTests {
    private func run(_ body: String, _ inputs: [String: PlayerInput] = [:]) async throws -> PlayerSteps {
        try await PlayerRun.run("function run(inputs, show) {\n\(body)\n}", inputs: inputs)
    }

    private func isRunning(_ mark: String) throws -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/pgrep")
        process.arguments = ["-f", mark]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    @Test func recordsARealRun() async throws {
        let sort = """
            const a = inputs.a;
            for (let i = 0; i < a.length; i++) for (let j = 0; j < a.length - 1 - i; j++) {
                show({line: 3, note: `${a[j]} and ${a[j + 1]}`, vars: {i, j}, array: {values: a, compare: [j, j + 1], pointers: {j}}});
                if (a[j] > a[j + 1]) { [a[j], a[j + 1]] = [a[j + 1], a[j]]; show({line: 4, array: a}); }
            }
            """
        let result = try await run(sort, ["a": .list([.number(3), .number(1), .number(2)])])
        #expect(!result.isCut)
        // The first step keeps the array as it was then.
        #expect(result.steps.first?.array?.values == [.number(3), .number(1), .number(2)])
        #expect(result.steps.first?.array?.compare == [0, 1])
        #expect(result.steps.first?.array?.pointers == [.init(name: "j", index: 0)])
        #expect(result.steps.first?.note == "3 and 1")
        #expect(result.steps.last?.array?.values == [.number(1), .number(2), .number(3)])
    }

    @Test func keepsTheOrderOfVariablesAndShowsEveryKindOfValue() async throws {
        let step = try #require(try await run("""
            const loop = {}; loop.self = loop;
            show({vars: {z: 1, a: Infinity, on: true, none: undefined, list: [1, 2], loop}, array: ['x', NaN, null], grid: {cells: [[1, 2]], at: [0, 1]}});
            """).steps.first)
        #expect(step.vars.map(\.name) == ["z", "a", "on", "none", "list", "loop"])
        #expect(step.vars.prefix(5).map(\.value.text) == ["1", "∞", "true", "undefined", "[1,2]"])
        #expect(step.array?.values.map(\.text) == ["x", "NaN", "null"])
        #expect(step.grid?.at == [[0, 1]])
    }

    @Test func cannotReachAnything() async throws {
        let folder = URL(filePath: "/private/tmp").appending(path: "aside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let secret = folder.appending(path: "secret").path
        try "secret".write(toFile: secret, atomically: true, encoding: .utf8)
        for file in ["/etc/passwd", "/private/etc/passwd", secret, NSHomeDirectory(), "/usr/share/dict/words"] {
            let notes = try await run("""
                for (const name of ['read', 'readFile', 'load']) {
                    // Without the function, the test would say nothing about the lock.
                    let note = typeof globalThis[name];
                    try { globalThis[name](inputs.file); note += ' got in'; } catch { note += ' refused'; }
                    show({note});
                }
                """, ["file": .one(.text(file))]).steps.map(\.note)
            #expect(notes == Array(repeating: "function refused", count: 3), "\(file)")
        }
        let types = try await run("""
            let note = typeof globalThis.writeFile;
            try { globalThis.writeFile(inputs.file, 'x'); } catch {}
            show({note});
            """, ["file": .one(.text(folder.appending(path: "new").path))])
        #expect(types.steps.map(\.note) == ["function"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["secret"])
    }

    @Test(arguments: ["for (;;);", "show({note: 'a'}); for (;;);", "const a = []; for (;;) a.push(new Array(1e6).fill(1.5));"])
    func endsWhatNeverEnds(body: String) async throws {
        let start = Date.now
        await #expect(throws: Refusal.self) { try await run(body) }
        #expect(Date.now.timeIntervalSince(start) < 5)
    }

    @Test func stopsAtTheLastStep() async throws {
        let result = try await run("for (let i = 0; i < 600; i++) show({vars: {i}});")
        #expect(result.steps.count == 500)
        #expect(result.isCut)
        // The script may not go on, even if it catches the error.
        #expect(try await run("for (;;) try { show({}); } catch {}").isCut)
    }

    @Test(arguments: ["}{", "throw Error('no');", "show({note: 'a'}); throw Error('no');", "return 1;", "show({note: 'a'.repeat(2e6)});", "show(null);"])
    func refusesWhatDoesNotWork(body: String) async throws {
        await #expect(throws: Refusal.self) { try await run(body) }
    }

    @Test func cancellingEndsTheProcess() async throws {
        let mark = UUID().uuidString
        let task = Task { try await run("for (;;);", ["mark": .one(.text(mark))]) }
        var tries = 0
        while try !isRunning(mark), tries < 100 { tries += 1 }
        #expect(tries < 100)
        let start = Date.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date.now.timeIntervalSince(start) < 0.5)
        #expect(try !isRunning(mark))
    }
}

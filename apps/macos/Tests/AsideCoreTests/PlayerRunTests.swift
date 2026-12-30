import Foundation
import Testing
@testable import AsideCore

/// These tests run scripts in the real lock. The attacks would do no harm if they got out.
/// One at a time, because one test starts many scripts and others measure time.
@Suite(.serialized) struct PlayerRunTests {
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
        #expect(step.vars.prefix(5).map(\.value.text) == ["1", "∞", "true", "undefined", "[1, 2]"])
        #expect(step.array?.values.map(\.text) == ["x", "NaN", "null"])
        #expect(step.grid?.at == [[0, 1]])
    }

    /// The picture must not contradict the code.
    @Test func showsTheUsualKindsOfData() async throws {
        let step = try #require(try await run("""
            const seen = new Set([1, 2]);
            show({
                vars: {seen, map: new Map([['a', 1], ['b', [2]]]), distances: [0, Infinity], point: {x: 1}, big: 10n},
                array: {values: Int32Array.of(3, 1, 2), done: seen, compare: 0}, queue: new Set(['a']), grid: {cells: [[1]], at: [], done: []},
            });
            """).steps.first)
        #expect(step.vars.map(\.value.text) == ["{1, 2}", "{a: 1, b: [2]}", "[0, ∞]", "{x: 1}", "10"])
        #expect(step.array?.values == [.number(3), .number(1), .number(2)])
        #expect(step.array?.done == [1, 2])
        #expect(step.array?.compare == [0])
        #expect(step.queue == [.text("a")])
        #expect(step.grid?.at == [])
    }

    @Test(arguments: [
        "const run = ({a}, show) => show({note: a});", "let run = function ({a}, show) { show({note: a}); }",
        "const load = 0.75; let read = 0; function run({a}, show) { console.log(load, read); show({note: a}); }",
        "'use strict'; function run({a}, show) { show({note: a}); } // the end",
        "function run({a}, show) { ['b', 'a'].sort((x, y) => x.localeCompare(y)); (1234).toLocaleString(); show({note: a}); }",
    ]) func runsOrdinaryScripts(script: String) async throws {
        #expect(try await PlayerRun.run(script, inputs: ["a": .one(.text("yes"))]).steps.map(\.note) == ["yes"])
    }

    /// The rules must stop a program that can do more than `jsc`.
    @Test func theRulesAllowNoProgramsAndNoNetwork() throws {
        func attempt(_ program: String, _ arguments: [String], locked: Bool) throws -> Bool {
            let process = Process()
            process.executableURL = URL(filePath: locked ? "/usr/bin/sandbox-exec" : program)
            process.arguments = (locked ? ["-D", "JSC=\(program)", "-p", PlayerRun.rules, program] : []) + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationReason == .exit && process.terminationStatus == 0
        }
        #expect(try attempt("/bin/bash", ["-c", "exit 0"], locked: true))
        #expect(try attempt("/bin/bash", ["-c", "/usr/bin/true; exit $?"], locked: false))
        #expect(try !attempt("/bin/bash", ["-c", "/usr/bin/true; exit $?"], locked: true))
        // Something that answers on this Mac.
        let server = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(server) }
        var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                #expect(bind(server, address, size) == 0)
                #expect(listen(server, 5) == 0)
                #expect(getsockname(server, address, &size) == 0)
            }
        }
        let port = "\(UInt16(bigEndian: address.sin_port))"
        #expect(try attempt("/usr/bin/nc", ["-z", "127.0.0.1", port], locked: false))
        #expect(try !attempt("/usr/bin/nc", ["-z", "127.0.0.1", port], locked: true))
    }

    @Test func cannotReachAnything() async throws {
        let folder = URL(filePath: "/private/tmp").appending(path: "aside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let secret = folder.appending(path: "secret").path
        try "secret".write(toFile: secret, atomically: true, encoding: .utf8)
        for file in ["/etc/passwd", "/private/etc/passwd", secret, "/usr/share/dict/words", "/private/var/db/DarwinDirectory/local/recordStore.data"] {
            // Not every macOS has all of them.
            guard FileManager.default.isReadableFile(atPath: file) else { continue }
            let notes = try await run("""
                for (const name of ['read', 'readFile']) {
                    // Without the function, the test would say nothing about the lock.
                    let note = typeof globalThis[name];
                    try { globalThis[name](inputs.file); note += ' got in'; } catch { note += ' refused'; }
                    show({note});
                }
                """, ["file": .one(.text(file))]).steps.map(\.note)
            #expect(notes == Array(repeating: "function refused", count: 2), "\(file)")
        }
        let types = try await run("""
            let note = typeof globalThis.writeFile;
            try { globalThis.writeFile(inputs.file, 'x'); } catch {}
            show({note});
            """, ["file": .one(.text(folder.appending(path: "new").path))])
        #expect(types.steps.map(\.note) == ["function"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["secret"])
    }

    /// Each limit ends its script well before the next limit would. The fastest of a few tries, because the Mac can be busy.
    @Test(arguments: [
        ("globalThis.sleepSeconds(10);", 5.0), ("for (;;);", 2.5), ("show({note: 'a'}); for (;;);", 2.5),
        ("const a = []; for (;;) a.push(new Array(1e6).fill(1.5));", 0.8),
    ]) func endsWhatNeverEnds(body: String, limit: Double) async throws {
        var fastest = Double.infinity
        for _ in 0..<3 where fastest > limit {
            let start = Date.now
            await #expect(throws: Refusal.self) { try await run(body) }
            fastest = min(fastest, Date.now.timeIntervalSince(start))
        }
        #expect(fastest < limit)
    }

    @Test func limitsHoldForManyRunsAtOnce() async throws {
        let start = Date.now
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<80 { group.addTask { _ = try? await run("globalThis.sleepSeconds(12);") } }
        }
        #expect(Date.now.timeIntervalSince(start) < 9)
    }

    @Test func stopsAtTheLastStep() async throws {
        let result = try await run("for (let i = 0; i < 600; i++) show({vars: {i}});")
        #expect(result.steps.count == 500)
        #expect(result.isCut)
        // The script may not go on, even if it catches the error.
        #expect(try await run("for (;;) try { show({}); } catch {}").isCut)
    }

    @Test(arguments: ["}{", "throw Error('no');", "show({note: 'a'}); throw Error('no');", "return 1;", "return Promise.resolve();", "/* \0 */ show({note: 'a'});", "show({note: 'a'.repeat(2e6)});", "show(null);"])
    func refusesWhatDoesNotWork(body: String) async throws {
        await #expect(throws: Refusal.self) { try await run(body) }
    }

    /// The fastest of a few tries, because the Mac can be busy.
    @Test func cancellingEndsTheProcess() async throws {
        var fastest = Double.infinity
        for _ in 0..<3 where fastest > 0.5 {
            let mark = UUID().uuidString
            let task = Task { try await run("for (;;);", ["mark": .one(.text(mark))]) }
            var tries = 0
            while try !isRunning(mark), tries < 100 { tries += 1 }
            #expect(tries < 100)
            let start = Date.now
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            fastest = min(fastest, Date.now.timeIntervalSince(start))
            #expect(try !isRunning(mark))
        }
        #expect(fastest < 0.5)
    }
}

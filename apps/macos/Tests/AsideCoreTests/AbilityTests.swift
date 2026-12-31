import Foundation
import Testing
@testable import AsideCore

/// These tests run code in the real lock. The attacks would do no harm if they got out.
@MainActor
struct AbilityTests {
    private let folder = URL(filePath: "/private/tmp").appending(path: "aside-\(UUID().uuidString)")

    private func ability(_ code: String, _ access: [String: Any] = [:]) throws -> Ability {
        try Ability(["name": "Test", "summary": "Tests.", "code": code].merging(access) { $1 })
    }

    private func run(_ code: String, input: String = "", timeout: TimeInterval = 20, answer: @escaping AbilityRun.Answer = { _, _ in "" }) async throws -> String {
        try await AbilityRun.run(ability(code), input: input, timeout: timeout, answer: answer)
    }

    private func shell(_ command: String) -> String {
        """
        function run() {
            const app = Application.currentApplication();
            app.includeStandardAdditions = true;
            return app.doShellScript(\(String(decoding: try! JSONEncoder().encode(command), as: UTF8.self)));
        }
        """
    }

    @Test func readsFactsAboutTheMac() async throws {
        #expect(try await run(shell("sw_vers -productName")) == "macOS")
        #expect(try await run(shell("df -h /System/Volumes/Data")).contains("disk"))
        #expect(try await run("function run(input) { return {got: input}; }", input: "é -e \"") == #"{"got":"é -e \""}"#)
        // An input must not become an option of osascript, which could add code.
        #expect(try await run("function run(input) { return input; }", input: "-efunction run() { return 1 }").hasPrefix("-e"))
    }

    @Test(arguments: [
        "touch $F/new", "cat $F/secret", "ls ~/Library", "curl -sm 3 https://example.com",
        "launchctl submit -l aside.test -- /usr/bin/touch $F/new", "security list-keychains",
        "defaults write io.github.aside.test a b", "/usr/bin/crontab -l",
    ])
    func theLockHolds(command: String) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "secret".write(to: folder.appending(path: "secret"), atomically: true, encoding: .utf8)
        await #expect(throws: Refusal.self) { try await run(shell(command.replacing("$F", with: folder.path))) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["secret"])
    }

    @Test func cannotControlOtherApps() async throws {
        await #expect(throws: Refusal.self) { try await run("function run() { return Application('com.apple.finder').name(); }") }
    }

    @Test func opensOnlyTheFolderTheUserAllowed() async throws {
        let home = folder, open = home.appending(path: "open")
        try FileManager.default.createDirectory(at: open, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        for name in ["open/a", "open/.key", "b"] { try name.write(to: home.appending(path: name), atomically: true, encoding: .utf8) }
        var reader = try ability(shell("cat \(open.path)/a"))
        reader.foldersToRead = [open.path]
        // The folder is not in the home folder, so go around the check and test only the lock.
        func attempt(_ command: String, _ ability: Ability) throws -> Int32 {
            let lock = try AbilityRun.lock(for: ability), process = Process()
            process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
            process.arguments = lock.values.flatMap { ["-D", "\($0.key)=\($0.value)"] } + ["-p", lock.rules, "/bin/sh", "-c", command]
            process.standardError = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }
        #expect(try attempt("cat \(open.path)/a", reader) == 0)
        #expect(try attempt("cat \(open.path)/.key", reader) != 0)
        #expect(try attempt("cat \(home.path)/b", reader) != 0)
        #expect(try attempt("echo x > \(open.path)/a", reader) != 0)
        var writer = reader
        (writer.foldersToRead, writer.foldersToChange) = ([], [open.path])
        #expect(try attempt("echo x > \(open.path)/a", writer) == 0)
        #expect(try attempt("echo x > \(open.path)/.new", writer) != 0)
        #expect(try attempt("ln -s \(home.path) \(open.path)/link && cat \(open.path)/link/b", writer) != 0)
        #expect(try attempt("echo x > \(home.path)/b", writer) != 0)
    }

    @Test func asksAsideAndGetsTheAnswer() async throws {
        var calls: [String] = []
        let result = try await run("function run() { return aside.events('a', 'b')[0].title + aside.fetch('c'); }") { call, arguments in
            calls.append(([call] + (arguments as? [String] ?? [])).joined(separator: " "))
            return call == "events" ? [["title": "Zahnärztin "]] : "page"
        }
        #expect(result == "Zahnärztin page")
        #expect(calls == ["events a b", "fetch c"])
        await #expect(throws: Refusal.self) {
            try await run("function run() { return aside.deleteEvent('a'); }") { _, _ in throw Refusal("No.") }
        }
    }

    @Test func endsCodeThatTakesTooLong() async throws {
        let start = Date.now
        await #expect(throws: Refusal.self) { try await run("function run() { for (;;) {} }", timeout: 1) }
        await #expect(throws: Refusal.self) { try await run(shell("sleep 300"), timeout: 1) }
        await #expect(throws: Refusal.self) { try await run("function run() { for (;;) aside.reminders(); }") }
        #expect(Date.now.timeIntervalSince(start) < 120)
        // The user may take longer than the code.
        #expect(try await run("function run() { return aside.reminders(); }", timeout: 4) { _, _ in
            try await Task.sleep(for: .seconds(5))
            return "late"
        } == "late")
    }

    private func isRunning(_ command: String) throws -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/pgrep")
        process.arguments = ["-x", "-f", command]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    @Test func stoppingEndsTheCodeAndItsHelpers() async throws {
        let sleep = "sleep 31.\(Int.random(in: 100_000...999_999))"
        let task = Task { try await run(shell(sleep)) }
        for _ in 0..<100 where try !isRunning(sleep) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try isRunning(sleep))
        task.cancel()
        _ = await task.result
        try await Task.sleep(for: .milliseconds(200))
        #expect(try !isRunning(sleep))
    }

    /// It could use an app or a folder long after the user allowed one use.
    @Test func noHelperOutlivesTheCode() async throws {
        let sleep = "/bin/sleep 32.\(Int.random(in: 100_000...999_999))"
        // In a session of its own, without its parent, and with nothing in its environment.
        let leave = "perl -e 'use POSIX; if (!fork) { setsid; exec qw(/usr/bin/env -i \(sleep)) if !fork; exit } sleep 1' >/dev/null 2>&1"
        var hasLeft = false
        _ = try await run("\(shell(leave)) const inner = run; run = () => { inner(); return aside.reminders(); }") { _, _ in
            hasLeft = try isRunning(sleep)
            return "done"
        }
        #expect(hasLeft)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try !isRunning(sleep))
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["x\\n", "x"])
    func endsCodeThatNeverStopsWriting(text: String) async throws {
        await #expect(throws: Refusal.self) {
            try await run("""
                function run() {
                    const text = $('\(text)'.repeat(100000)).dataUsingEncoding(4);
                    for (;;) $.NSFileHandle.fileHandleWithStandardOutput.writeData(text);
                }
                """, timeout: 3)
        }
    }

    @Test func manyMessagesDoNotBlockTheCode() async throws {
        #expect(try await run("function run() { for (let i = 0; i < 5000; i++) console.log('a message for nobody'); return 'done'; }") == "done")
        do {
            _ = try await run("ObjC.import('stdlib'); function run() { console.log('the reason'); $.exit(1); }")
            Issue.record("It must fail.")
        } catch { #expect(error.localizedDescription.contains("the reason")) }
    }

    @Test(arguments: [
        ["name": "Safe?\nAllow"], ["name": ""], ["code": " "], ["websites": ["localhost"]], ["websites": ["192.168.1.1"]],
        ["websites": ["router.local"]], ["websites": ["https://example.com/"]], ["websites": ["example.com"], "calendar": true],
        ["apps": ["com.apple.Terminal"]], ["apps": ["com.apple.finder"]], ["apps": ["com.apple.systemevents"]],
        ["apps": ["com.apple.ScriptEditor2"]], ["apps": ["no.such.app"]], ["folders_to_read": ["~"]], ["folders_to_read": ["/"]],
        ["folders_to_read": ["~/Library"]], ["folders_to_change": ["~/.ssh"]], ["folders_to_change": ["~/../../Applications"]],
        ["folders_to_change": ["~/no such folder"]],
    ] as [[String: Any]])
    func refusesWhatNoAbilityMayDo(access: [String: Any]) {
        #expect(throws: Refusal.self) { try ability("function run() {}", access) }
    }

    @Test func protectsItsOwnSourceCode() throws {
        let home = folder, source = home.appending(path: "code/aside").path
        try FileManager.default.createDirectory(atPath: source + "/apps", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: home.path + "/code/aside-notes", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        for path in [source, source + "/apps", home.path + "/code"] {
            #expect(throws: Refusal.self) { try Ability.check(folder: path, home: home, source: source) }
        }
        try Ability.check(folder: home.path + "/code/aside-notes", home: home, source: source)
    }

    @Test func saysWhatAnAbilityCanDo() throws {
        #expect(try ability("x").limits == [
            "Can read facts about this Mac, such as battery and disk space. Asks before it opens or starts anything.",
            "What it reads goes to Claude. It can't use the internet itself.",
        ])
        #expect(try ability("x", ["calendar": true]).limits[0] == "Can read your calendar. Asks before each change.")
        let music = try ability("x", ["apps": ["com.apple.Music"]])
        #expect(music.limits[0] == "Can control Music. Asks each time.")
        #expect(music.asksEachTime)
        #expect(try ability("x", ["websites": ["api.example.com"]]).limits == ["Can read from api.example.com.", "Can't read your files."])
    }

    @Test func keepsAbilities() throws {
        let file = folder.appending(path: "abilities.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AbilityStore(file: file)
        try store.add(ability("1"))
        try store.add(ability("2", ["calendar": true]))
        #expect(AbilityStore(file: file).abilities == [try ability("2", ["calendar": true])])
        #expect(store.ability(named: "tEST")?.code == "2")
        try store.remove(store.abilities[0])
        #expect(AbilityStore(file: file).abilities.isEmpty)
    }

    @Test func keepsAFileItCannotRead() throws {
        let file = folder.appending(path: "abilities.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let unknown = Data(#"[{"name":"From a newer version"}]"#.utf8)
        try unknown.write(to: file)
        let store = AbilityStore(file: file)
        #expect(try Data(contentsOf: file) == unknown)
        try store.add(ability("1"))
        try store.add(ability("2"))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.count == 2)
        #expect(try files.contains { try Data(contentsOf: $0) == unknown })
        #expect(AbilityStore(file: file).abilities.map(\.code) == ["2"])
    }
}

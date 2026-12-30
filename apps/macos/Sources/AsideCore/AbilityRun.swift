import Foundation
import LockCheck
import os

/// Runs the code of an ability in a locked `osascript`.
///
/// Everything is forbidden unless a rule below allows it: files, the internet, other apps and starting programs outside
/// the lock. For the calendar, reminders and websites, the code asks Aside, which answers or asks the user.
enum AbilityRun {
    /// Gets the name of a function of `aside` and its arguments.
    typealias Answer = (_ call: String, _ arguments: [Any]) async throws -> Any

    static let outputLimit = 50_000
    private static let callLimit = 100

    static func run(
        _ ability: Ability, input: String, timeout: TimeInterval = 20, answer: @escaping Answer
    ) async throws -> String {
        try ability.check()
        let (rules, values) = try lock(for: ability)
        // The name of a service that does not exist. Only this run may look it up, which tells its processes from all others.
        let mark = "io.github.sarthak0116.aside.run.\(UUID().uuidString)"
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        process.arguments = values.flatMap { ["-D", "\($0.key)=\($0.value)"] }
            + ["-D", "MARK=\(mark)", "-p", rules + "(allow mach-lookup (global-name (param \"MARK\")))", "/usr/bin/osascript", "-l", "JavaScript", "-e", script(for: ability), "--", input]
        process.currentDirectoryURL = URL(filePath: "/")
        // Aside's own environment can hold secrets.
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "HOME": NSHomeDirectory()]
        let (requests, replies, errors) = (Pipe(), Pipe(), Pipe())
        process.standardOutput = requests
        process.standardInput = replies
        process.standardError = errors
        signal(SIGPIPE, SIG_IGN)
        // Reads all the time, because a full pipe would block the code.
        let lastErrors = OSAllocatedUnfairLock(initialState: Data()), errorsEnded = DispatchSemaphore(value: 0)
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                errorsEnded.signal()
            } else {
                lastErrors.withLock { $0 = Data(($0 + data).suffix(2000)) }
            }
        }
        try process.run()
        let id = process.processIdentifier
        // The code can start helpers, which are in the same process group. The group outlives its first process.
        let hasGroup = getpgid(id) == id
        let kill = {
            if hasGroup || process.isRunning { _ = Darwin.kill(hasGroup ? -id : id, SIGKILL) }
            endHelpers(with: mark)
        }

        return try await withTaskCancellationHandler {
            defer { kill() }
            var calls = 0
            var output = Data()
            // Only the code's own time counts, not the time the user takes to answer.
            var timeLeft = timeout
            while true {
                let start = Date.now
                let timer = DispatchWorkItem(block: kill)
                DispatchQueue.global().asyncAfter(deadline: .now() + timeLeft, execute: timer)
                let line = await read(from: requests.fileHandleForReading, into: &output)
                timer.cancel()
                timeLeft -= Date.now.timeIntervalSince(start)
                try Task.checkCancellation()
                guard let line else {
                    if timeLeft <= 0 { throw Refusal("It took longer than \(Int(timeout)) seconds.") }
                    // Code that wrote too much still runs.
                    kill()
                    await withCheckedContinuation { next in
                        DispatchQueue.global().async {
                            _ = errorsEnded.wait(timeout: .now() + 0.5)
                            next.resume()
                        }
                    }
                    throw Refusal("The code failed. \(String(decoding: lastErrors.withLock { $0 }, as: UTF8.self))")
                }
                guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                if let result = message["result"] as? String {
                    return result.count > outputLimit ? result.prefix(outputLimit) + "\n(The rest was cut off.)" : result
                }
                if let error = message["error"] as? String { throw Refusal(String(error.prefix(2000))) }
                guard let call = message["call"] as? String, let arguments = message["arguments"] as? [Any] else { continue }
                calls += 1
                guard calls <= callLimit else { throw Refusal("It asked Aside more than \(callLimit) times.") }
                var reply: [String: Any]
                do { reply = ["value": try await answer(call, arguments)] } catch { reply = ["error": error.localizedDescription] }
                try Task.checkCancellation()
                if !JSONSerialization.isValidJSONObject(reply) { reply = ["value": NSNull()] }
                try? replies.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: reply) + Data("\n".utf8))
            }
        } onCancel: { kill() }
    }

    /// A helper can leave the process group, but not the lock.
    private static func endHelpers(with mark: String) {
        var ids = [pid_t](repeating: 0, count: 32_768)
        // One can start another at the same moment, so look until there are none.
        for _ in 0..<100 {
            let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
            let helpers = ids.prefix(Int(max(0, count))).filter { isLocked($0, mark) }
            if helpers.isEmpty { return }
            helpers.forEach { _ = Darwin.kill($0, SIGKILL) }
        }
    }

    /// The next line, or nil at the end of the output.
    private static func read(from handle: FileHandle, into buffer: inout Data) async -> Data? {
        while true {
            if let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                defer { buffer = Data(buffer[(end + 1)...]) }
                return Data(buffer[..<end])
            }
            let data = await withCheckedContinuation { next in
                DispatchQueue.global().async { next.resume(returning: handle.availableData) }
            }
            // Code that never stops writing must not fill the memory.
            guard !data.isEmpty, buffer.count < 5_000_000 else { return nil }
            buffer += data
        }
    }

    /// The rules of the lock, and the paths and names in them. These are separate, so that no path can add a rule.
    static func lock(for ability: Ability) throws -> (rules: String, values: [String: String]) {
        var rules = """
            (version 1)
            (deny default)
            (import "system.sb")
            (allow process-fork)
            (allow process-exec (subpath "/bin") (subpath "/usr/bin") (subpath "/usr/sbin") (subpath "/sbin"))
            (allow file-read* (literal "/") (subpath "/System") (subpath "/usr") (subpath "/bin") (subpath "/sbin")
                (subpath "/Library/Apple") (subpath "/private/etc") (subpath "/private/var/db/timezone")
                (literal "/etc") (literal "/var") (literal "/tmp"))
            (allow file-read-metadata)
            (allow sysctl-read)
            (allow iokit-get-properties)
            (allow iokit-open-user-client (iokit-user-client-class "RootDomainUserClient"))
            (allow mach-lookup (global-name "com.apple.PowerManagement.control")
                (global-name "com.apple.cfprefsd.daemon") (global-name "com.apple.cfprefsd.agent"))
            (allow user-preference-read (preference-domain "kCFPreferencesAnyApplication"))
            (allow signal (target self))

            """
        var values: [String: String] = [:]
        func add(_ rule: String, _ value: String) {
            let name = "V\(values.count)"
            values[name] = value
            rules += rule.replacing("$", with: "(param \"\(name)\")") + "\n"
        }
        for folder in ability.foldersToRead { add("(allow file-read* (subpath $))", folder) }
        for folder in ability.foldersToChange { add("(allow file-read* file-write* (subpath $))", folder) }
        // Hidden files hold passwords and keys, and some of them run on their own, such as those of git.
        if !values.isEmpty { rules += "(deny file-read-data file-write* (regex #\"/\\.\"))\n" }
        if !ability.apps.isEmpty {
            rules += """
                (allow mach-lookup (global-name "com.apple.coreservices.appleevents")
                    (global-name "com.apple.coreservices.launchservicesd") (global-name "com.apple.CoreServices.coreservicesd")
                    (global-name "com.apple.lsd.mapdb") (global-name "com.apple.tccd") (global-name "com.apple.tccd.system"))

                """
        }
        for app in ability.apps {
            add("(allow file-read* (subpath $))", try Ability.app(app).path)
            add("(allow appleevent-send (appleevent-destination $))", app)
        }
        return (rules, values)
    }

    /// Adds `aside` in front of Claude's code, and sends the result the same way as the calls.
    private static func script(for ability: Ability) -> String {
        """
        ObjC.import('Foundation');
        const aside = {};
        const send = message => $.NSFileHandle.fileHandleWithStandardOutput
            .writeData($(JSON.stringify(message) + '\\n').dataUsingEncoding(4));
        for (const call of \(AbilityTools.functions)) aside[call] = (...values) => {
            send({call, arguments: values});
            const reply = $.NSMutableData.data;
            for (;;) {
                const part = $.NSFileHandle.fileHandleWithStandardInput.availableData;
                if (!part.length) throw Error('Aside has stopped this ability.');
                reply.appendData(part);
                const text = $.NSString.alloc.initWithDataEncoding(reply, 4);
                if (text.isNil() || !text.js.endsWith('\\n')) continue;
                const {value, error} = JSON.parse(text.js);
                if (error) throw Error(error);
                return value;
            }
        };
        const ability = (() => {
        \(ability.code)
        return run;
        })();
        function run(input) {
            try {
                const result = ability(input[0]);
                send({result: typeof result === 'string' ? result : JSON.stringify(result) ?? 'Done.'});
            } catch (error) { send({error: String(error)}); }
        }
        """
    }
}

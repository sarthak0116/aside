import Foundation

/// A value that the user can change before the code runs again.
public enum PlayerInput: Codable, Hashable {
    case one(PlayerValue)
    case list([PlayerValue])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let list = try? value.decode([PlayerValue].self) {
            self = .list(Array(list.prefix(PlayerStep.longestList)))
        } else {
            self = .one(try value.decode(PlayerValue.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .one(let one): try value.encode(one)
        case .list(let list): try value.encode(list)
        }
    }
}

public struct PlayerSteps: Equatable {
    public let steps: [PlayerStep]
    /// True if the code had more steps than a player shows.
    public let isCut: Bool

    public init(steps: [PlayerStep], isCut: Bool) { (self.steps, self.isCut) = (steps, isCut) }
}

/// Runs a script that Claude wrote for a player, without asking the user, so the lock allows nothing: no files except
/// the libraries of macOS, no internet, no other apps or programs. What it writes goes only to the player.
public enum PlayerRun {
    private static let stepLimit = 500
    private static let outputLimit = 1_000_000
    private static let memoryLimit = 300_000_000
    private static let timeout = 3.0

    /// The JavaScript of Safari as a program. The lock compares real paths, and this one has links in it.
    private static let program = realpath("/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc", nil)
        .map { path in defer { free(path) }; return String(cString: path) }

    /// The last rule that fits wins. The rules of macOS allow a few files that a script does not need. Without `icu`,
    /// comparing two texts in the order of a language ends `jsc`.
    static let rules = """
        (version 1)
        (deny default)
        (import "system.sb")
        (allow process-exec* (literal (param "JSC")))
        (deny file-read* (subpath "/private/etc") (subpath "/usr/share")
            (subpath "/private/var/db/eligibilityd") (subpath "/private/var/db/DarwinDirectory"))
        (allow file-read* (subpath "/usr/share/icu"))
        """

    /// Throws a `Refusal` with a sentence for the user, or a `CancellationError`.
    public static func run(_ script: String, inputs: [String: PlayerInput]) async throws -> PlayerSteps {
        guard let program else { throw Refusal("This Mac can't run the steps.") }
        // An argument with a zero character is an exception that Swift cannot catch.
        guard !script.contains("\0"), let values = try? JSONEncoder().encode(inputs) else { throw cannotRun }
        try Task.checkCancellation()
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", #"ulimit -t 1; exec /usr/bin/sandbox-exec -D JSC="$1" -p "$2" "$1" -e "$3" -- "$4""#, "sh",
            program, rules, frame(script), String(decoding: values, as: UTF8.self),
        ]
        process.currentDirectoryURL = URL(filePath: "/")
        process.environment = [:]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // `waitUntilExit` can wait forever here if the process is killed at the same moment.
        let exit = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exit.signal() }
        do { try process.run() } catch { throw cannotRun }

        let id = process.processIdentifier
        let kill = { if process.isRunning { _ = Darwin.kill(id, SIGKILL) } }
        // macOS cannot limit the memory of a process, and a script can fill several GB in its second.
        let start = Date.now
        // On queues of their own, because many runs at once use up the threads of the shared one.
        let watch = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "player limits", qos: .userInitiated))
        watch.schedule(deadline: .now(), repeating: .milliseconds(10))
        watch.setEventHandler { if memory(of: id) > memoryLimit || Date.now.timeIntervalSince(start) > timeout { kill() } }
        watch.resume()
        defer { watch.cancel() }

        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { next in
                DispatchQueue(label: "player output", qos: .userInitiated).async {
                    let result = read(output.fileHandleForReading)
                    kill()
                    exit.wait()
                    next.resume(returning: result)
                }
            }
        } onCancel: { kill() }
        try Task.checkCancellation()
        switch result.end {
        case .done where !result.steps.isEmpty: return PlayerSteps(steps: result.steps, isCut: false)
        case .cut where !result.steps.isEmpty: return PlayerSteps(steps: result.steps, isCut: true)
        case nil where process.terminationReason == .uncaughtSignal: throw Refusal("This took too long with these values.")
        default: throw cannotRun
        }
    }

    private static let cannotRun = Refusal("This can't run with these values.")

    private enum End { case done, cut, failed }

    /// Reads until the script ends or has written enough.
    private static func read(_ output: FileHandle) -> (steps: [PlayerStep], end: End?) {
        var steps: [PlayerStep] = [], rest = Data(), count = 0
        while true {
            let part = output.availableData
            if part.isEmpty { return (steps, nil) }
            count += part.count
            let lines = (rest + part).split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            rest = Data(lines.last ?? Data())
            for line in lines.dropLast() where !line.isEmpty {
                switch Data(line) {
                case Data("end".utf8): return (steps, .done)
                case Data("cut".utf8): return (steps, .cut)
                case Data("error".utf8): return (steps, .failed)
                default: if let step = PlayerStep.read(Data(line)) { steps.append(step) }
                }
                if steps.count > stepLimit { return (Array(steps.prefix(stepLimit)), .cut) }
            }
            if count > outputLimit { return (steps, .cut) }
        }
    }

    private static func memory(of id: pid_t) -> UInt64 {
        var usage = rusage_info_v0()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(id, RUSAGE_INFO_V0, $0) }
        }
        return result == 0 ? usage.ri_phys_footprint : 0
    }

    /// Puts JavaScript around the script. It gives the script `show`, which writes one step in a line of its own.
    private static func frame(_ script: String) -> String {
        """
        (() => {
        const write = print;
        const inner = (value, depth) => {
            if (typeof value === 'number' && Math.abs(value) === Infinity) return value > 0 ? '∞' : '-∞';
            if (value === null || typeof value !== 'object') return String(value);
            if (depth > 2) return '…';
            const some = (values, each) => Array.from(values).slice(0, 20).map(each).join(', ');
            const next = value => inner(value, depth + 1);
            if (value instanceof Map) return `{${some(value, ([key, value]) => `${next(key)}: ${next(value)}`)}}`;
            if (value instanceof Set) return `{${some(value, next)}}`;
            if (Symbol.iterator in value) return `[${some(value, next)}]`;
            return `{${some(Object.entries(value), ([key, value]) => `${key}: ${next(value)}`)}}`;
        };
        const text = value => typeof value === 'number' && Number.isFinite(value) ? value
            : typeof value === 'number' ? String(value) : inner(value, 0).slice(0, 40);
        const list = values => values == null ? undefined : Array.from(values, text);
        const places = value => (value == null ? [] : typeof value === 'object' ? Array.from(value) : [value]).filter(Number.isInteger);
        // As lists, because Swift does not keep the order of an object.
        const vars = object => Object.entries(object ?? {}).map(([name, value]) => ({name, value: text(value)}));
        const pointers = object => Object.entries(object ?? {}).filter(([, index]) => Number.isInteger(index)).map(([name, index]) => ({name, index}));
        const row = array => {
            if (array == null) return undefined;
            const {values, compare, swap, done, dim, pivot, look, pointers: names} = Symbol.iterator in array ? {values: array} : array;
            return {
                values: list(values), compare: places(compare), swap: places(swap), done: places(done), dim: places(dim),
                pivot: places(pivot), pointers: pointers(names), look,
            };
        };
        const spots = value => {
            const all = Array.from(value ?? []);
            return all.length && !Array.isArray(all[0]) ? [all] : all;
        };
        const table = grid => {
            if (grid == null) return undefined;
            const {cells, at, done} = Array.isArray(grid) ? {cells: grid} : grid;
            return {cells: cells.slice(0, 20).map(cells => list(cells.slice(0, 20))), at: spots(at), done: spots(done)};
        };
        let count = 0;
        const show = step => {
            if (count++ === \(stepLimit)) write('cut');
            if (count > \(stepLimit)) throw Error('Too many steps.');
            const {line, note} = step;
            write(JSON.stringify({
                line, note, vars: vars(step.vars), array: row(step.array), grid: table(step.grid),
                calls: list(step.calls), stack: list(step.stack), queue: list(step.queue),
            }));
        };
        const console = new Proxy({}, {get: () => () => {}});
        // The lock is what protects. Hiding these only avoids accidents. The script is in a function of its own, so that
        // it can use the same names for something else.
        const script = ((print, read, readFile, load, run, writeFile, openFile, loadString, runString, readline, quit) => (() => {
        \(script)
        ;return run;
        })())();
        try {
            // What an async function does later would be lost.
            write(script(JSON.parse(arguments[0]), show) instanceof Promise ? 'error' : 'end');
        } catch { write('error'); }
        })();
        """
    }
}

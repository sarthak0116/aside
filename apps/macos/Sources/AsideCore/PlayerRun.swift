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

    /// The last rule that fits wins. The rules of macOS allow a few files that a script does not need.
    private static let rules = """
        (version 1)
        (deny default)
        (import "system.sb")
        (allow process-exec* (literal (param "JSC")))
        (deny file-read* (subpath "/private/etc") (subpath "/usr/share"))
        """

    /// Throws a `Refusal` with a sentence for the user, or a `CancellationError`.
    public static func run(_ script: String, inputs: [String: PlayerInput]) async throws -> PlayerSteps {
        guard let program else { throw Refusal("This Mac can't run the steps.") }
        try Task.checkCancellation()
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", #"ulimit -t 1; exec /usr/bin/sandbox-exec -D JSC="$1" -p "$2" "$1" -e "$3" -- "$4""#, "sh",
            program, rules, frame(script), String(decoding: try JSONEncoder().encode(inputs), as: UTF8.self),
        ]
        process.currentDirectoryURL = URL(filePath: "/")
        process.environment = [:]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // `waitUntilExit` can wait forever here if the process is killed at the same moment.
        let exit = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exit.signal() }
        try process.run()

        let id = process.processIdentifier
        let kill = { if process.isRunning { _ = Darwin.kill(id, SIGKILL) } }
        // macOS cannot limit the memory of a process, and a script can fill several GB in its second.
        let start = Date.now
        let watch = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        watch.schedule(deadline: .now(), repeating: .milliseconds(50))
        watch.setEventHandler { if memory(of: id) > memoryLimit || Date.now.timeIntervalSince(start) > timeout { kill() } }
        watch.resume()
        defer { watch.cancel() }

        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { next in
                DispatchQueue.global(qos: .userInitiated).async {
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
        default: throw Refusal("This can't run with these values.")
        }
    }

    private enum End { case done, cut, failed }

    /// Reads until the script ends or has written enough.
    private static func read(_ output: FileHandle) -> (steps: [PlayerStep], end: End?) {
        var steps: [PlayerStep] = [], rest = Data(), count = 0
        while true {
            let part = output.availableData
            if part.isEmpty { return (steps, nil) }
            count += part.count
            rest += part
            while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(rest[..<end])
                rest = Data(rest[(end + 1)...])
                switch line {
                case Data("end".utf8): return (steps, .done)
                case Data("cut".utf8): return (steps, .cut)
                case Data("error".utf8): return (steps, .failed)
                default: if let step = PlayerStep.read(line) { steps.append(step) }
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
        const text = value => {
            if (typeof value === 'number') return Number.isFinite(value) ? value : String(value);
            if (value === null || typeof value !== 'object') return String(value);
            try { return JSON.stringify(value).slice(0, 40); } catch { return '…'; }
        };
        const list = values => values == null ? undefined : Array.from(values, text);
        const places = value => [value ?? []].flat().filter(Number.isInteger);
        // As lists, because Swift does not keep the order of an object.
        const vars = object => Object.entries(object ?? {}).map(([name, value]) => ({name, value: text(value)}));
        const pointers = object => Object.entries(object ?? {}).filter(([, index]) => Number.isInteger(index)).map(([name, index]) => ({name, index}));
        const row = array => {
            if (array == null) return undefined;
            const {values, compare, swap, done, dim, pivot, pointers: names} = Array.isArray(array) ? {values: array} : array;
            return {
                values: list(values), compare: places(compare), swap: places(swap), done: places(done), dim: places(dim),
                pivot: places(pivot), pointers: pointers(names),
            };
        };
        const spots = value => value == null ? [] : Array.isArray(value[0]) ? value : [value];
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
        // The lock is what protects. Hiding these only avoids accidents.
        const script = ((print, read, readFile, load, run, writeFile, openFile, loadString, runString, readline, quit) => {
        \(script)
        ;return run;
        })();
        try {
            script(JSON.parse(arguments[0]), show);
            write('end');
        } catch { write('error'); }
        })();
        """
    }
}

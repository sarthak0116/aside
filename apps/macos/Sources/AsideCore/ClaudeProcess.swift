import Foundation

/// One running `claude` process, which holds one chat. Callbacks arrive on the main queue.
final class ClaudeProcess {
    private let process = Process()
    private let input = Pipe()
    private var unreadOutput = Data()

    init(
        executable: URL,
        model: ClaudeModel,
        onEvent: @escaping (ClaudeProcess, ClaudeEvent) -> Void,
        onExit: @escaping (ClaudeProcess) -> Void
    ) throws {
        // Writing to a process that has quit must not quit Aside too.
        signal(SIGPIPE, SIG_IGN)

        process.executableURL = executable
        process.arguments = Self.arguments(model: model)
        process.currentDirectoryURL = try Self.workingFolder()
        var environment = ProcessInfo.processInfo.environment
        let folders = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"]
        environment["PATH"] = (folders + [environment["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        process.environment = environment

        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else {
                handle.readabilityHandler = nil
                return
            }
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { onExit(self) }
                return
            }
            for event in self.events(from: data) {
                DispatchQueue.main.async { onEvent(self, event) }
            }
        }
        try process.run()
    }

    static func arguments(model: ClaudeModel) -> [String] {
        [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--model", model.rawValue,
            // Web search only: no file access and no commands.
            "--tools", "WebSearch",
            "--allowedTools", "WebSearch",
            // Skip the user's settings, hooks, plugins and MCP servers.
            "--setting-sources", "",
            "--strict-mcp-config",
            "--disable-slash-commands",
            "--no-session-persistence",
            "--system-prompt", systemPrompt,
        ]
    }

    private static var systemPrompt: String {
        """
        You are Claude, answering in a small floating box on the user's Mac. \
        Answer directly and keep it short unless the user asks for more. \
        Use simple Markdown: paragraphs, lists and code blocks, but no tables. \
        \(drawingPrompt) \
        Search the web when the answer depends on current information. \
        Today is \(Date.now.formatted(date: .complete, time: .omitted)).
        """
    }

    /// Leaves out the parts of SVG that macOS does not draw, such as markers, or draws in the wrong place.
    private static let drawingPrompt = """
        When the user asks for a drawing, diagram, icon, logo or simple chart, answer with one complete SVG \
        in a ```svg code block and at most one short sentence. Aside shows it as a picture. \
        Keep it short, with a viewBox, a <title> and a solid background that fills it. \
        Make diagrams and charts wide, about 480 by 200, with text of size 12 or more that fits inside its shape. \
        Connect boxes with horizontal and vertical lines, and leave space so no label touches a line. \
        Use only basic shapes, paths, linear and radial gradients, hex colors, \
        and one <text> with its own x and y for each line of text, in Helvetica, Georgia or Menlo. \
        Draw each arrowhead as a small filled path at the end of its line, pointing the way the line goes. \
        Never use markers, tspan, textPath, dominant-baseline, filters, foreignObject, CSS, scripts, links or other files. \
        You cannot make photos. If the user wants one, say that Aside can only make drawings, and offer to draw it instead.
        """

    private static func workingFolder() throws -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: "Aside")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func ask(_ question: String) {
        send(["type": "user", "message": ["role": "user", "content": question]])
    }

    func interrupt() {
        control(["subtype": "interrupt"])
    }

    func setModel(_ model: ClaudeModel) {
        control(["subtype": "set_model", "model": model.rawValue])
    }

    func quit() {
        process.terminate()
    }

    private func control(_ request: [String: Any]) {
        send(["type": "control_request", "request_id": UUID().uuidString, "request": request])
    }

    private func send(_ message: [String: Any]) {
        guard var line = try? JSONSerialization.data(withJSONObject: message) else { return }
        line.append(UInt8(ascii: "\n"))
        // If the process has quit, its closed output reports that through onExit.
        try? input.fileHandleForWriting.write(contentsOf: line)
    }

    private func events(from data: Data) -> [ClaudeEvent] {
        unreadOutput.append(data)
        var lines = unreadOutput.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        unreadOutput = Data(lines.removeLast())
        return lines.compactMap { ClaudeEvent(line: Data($0)) }
    }
}

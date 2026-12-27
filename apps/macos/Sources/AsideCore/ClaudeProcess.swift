import Foundation

/// One running `claude` process, which holds one chat. Callbacks arrive on the main queue.
final class ClaudeProcess {
    private let process = Process()
    private let input = Pipe()
    /// An image does not fit in the pipe, so writing waits until `claude` reads it. The box must not wait too.
    private let writing = DispatchQueue(label: "ClaudeProcess.writing")
    private var unreadOutput = Data()
    /// The end of the error output. Used only on the main queue.
    private var lastErrors = Data()

    init(
        executable: URL,
        model: ClaudeModel,
        onOutput: @escaping (ClaudeProcess) -> Void,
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
        let errors = Pipe()
        process.standardError = errors
        let errorsEnded = DispatchSemaphore(value: 0)
        // Reads until the end, because a full pipe would block `claude`.
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                errorsEnded.signal()
                return
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastErrors = Data((self.lastErrors + data).suffix(2048))
            }
        }
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else {
                handle.readabilityHandler = nil
                return
            }
            if data.isEmpty {
                handle.readabilityHandler = nil
                // The last errors can arrive after the output ends. A helper that still runs can keep them open.
                _ = errorsEnded.wait(timeout: .now() + 0.5)
                DispatchQueue.main.async { onExit(self) }
                return
            }
            DispatchQueue.main.async { onOutput(self) }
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
        Search the web when the answer depends on current information. \
        Today is \(Date.now.formatted(date: .complete, time: .omitted)).
        """
    }

    private static func workingFolder() throws -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: "Aside")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// The last line `claude` wrote to its error output, which usually says why it quit.
    var lastError: String? {
        String(decoding: lastErrors, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
    }

    func ask(_ question: String, image: PastedImage?) {
        send(["type": "user", "message": ["role": "user", "content": Self.content(question, image: image)]])
    }

    /// Anthropic recommends putting the image before the question.
    static func content(_ question: String, image: PastedImage?) -> Any {
        guard let image else { return question }
        return [
            ["type": "image", "source": [
                "type": "base64", "media_type": image.mediaType, "data": image.data.base64EncodedString(),
            ]],
            ["type": "text", "text": question],
        ] as [[String: Any]]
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
        writing.async { [input] in try? input.fileHandleForWriting.write(contentsOf: line) }
    }

    private func events(from data: Data) -> [ClaudeEvent] {
        unreadOutput.append(data)
        var lines = unreadOutput.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        unreadOutput = Data(lines.removeLast())
        return lines.compactMap { ClaudeEvent(line: Data($0)) }
    }
}

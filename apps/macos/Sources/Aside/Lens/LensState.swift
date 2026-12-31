import AppKit
import AsideCore
import Combine

/// What a lens shows. The windows of the lens follow it.
final class LensState: ObservableObject {
    typealias Look = @MainActor (NSRect) async throws -> ReadPicture

    static let suggestions = ["What's the catch?", "What do they want from me?", "What looks wrong?", "Explain the hard words"]

    @Published var question = ""
    @Published var showsSent = false
    /// The note under the pointer. Its mark stands out.
    @Published var pointed: Int?
    /// From the moment the picture is taken until Claude has the text.
    @Published private(set) var isLooking = false
    @Published private(set) var problem: String?
    /// The places of each finding, from the top left of the lens.
    @Published private(set) var marks: [Int: [CGRect]] = [:]
    /// The page has probably moved since the picture, so the marks are gone.
    @Published private(set) var isOld = false
    /// Goes up when the question should get the keyboard.
    @Published var focusCount = 0
    let reader: LensReader

    private var looking: Task<Void, Never>?
    private var findings: AnyCancellable?

    init(reader: LensReader = LensReader()) { self.reader = reader }

    /// True while a change of the page matters.
    var isWatching: Bool { !isOld && (isLooking || reader.state == .reading || !marks.isEmpty) }

    var status: String {
        if let problem { return problem }
        if isLooking { return "Reading the page…" }
        switch reader.state {
        case .idle: return "Lay the lens over something, then press Return."
        case .failed(let reason): return reason
        case .reading where reader.findings.isEmpty: return "Looking…"
        case .reading, .done:
            let found = reader.findings.isEmpty ? "Nothing found" : "\(reader.findings.count) found"
            return isOld ? "\(found). The page may have moved. Press Return to look again." : found
        }
    }

    func ask(in size: CGSize, model: ClaudeModel, look: @escaping @MainActor () async throws -> ReadPicture) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return focusCount += 1 }
        clear()
        isLooking = true
        looking = Task { @MainActor [weak self] in
            do {
                let page = try await look()
                guard !Task.isCancelled, let self else { return }
                isLooking = false
                follow(page, in: size)
                reader.ask(question, about: page.text, model: model)
            } catch {
                guard !Task.isCancelled, let self else { return }
                isLooking = false
                problem = (error as? Refusal)?.localizedDescription ?? "Aside can't read the screen here. Try again."
            }
        }
    }

    private func follow(_ page: ReadPicture, in size: CGSize) {
        // Published values arrive before they are stored, so this uses what it gets.
        findings = reader.$findings.sink { [weak self] findings in
            guard let self, !isOld else { return }
            for finding in findings where marks[finding.id] == nil {
                let frames = (finding.places ?? []).compactMap(page.frame).map {
                    CGRect(x: $0.minX * size.width, y: $0.minY * size.height, width: $0.width * size.width, height: $0.height * size.height)
                }
                if !frames.isEmpty { marks[finding.id] = frames }
            }
        }
    }

    func refuse(_ reason: String) {
        clear()
        problem = reason
    }

    /// A mark in the wrong place is worse than none.
    func pageMoved() {
        guard isWatching else { return }
        isOld = true
        marks = [:]
    }

    func clear() {
        looking?.cancel()
        findings = nil
        reader.clear()
        (isLooking, problem, marks, isOld, showsSent, pointed) = (false, nil, [:], false, false, nil)
    }
}

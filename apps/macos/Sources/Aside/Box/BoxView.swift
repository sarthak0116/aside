import AsideCore
import SwiftUI

/// View state lives here because `@State` needs a macro that ships only with full Xcode.
final class BoxState: ObservableObject {
    @Published var draft = "" {
        // A changed question is not finished yet.
        didSet { if draft != oldValue, waitsFor != nil { waitsFor = nil } }
    }
    /// The answer after which the question in the input is sent.
    @Published var waitsFor: Turn.ID?
    /// Shown in the empty input until the first question.
    @Published var hint: String?
    @Published var textSize = 13.0
    @Published var glassTint = 0.5
    @Published var conversationHeight: CGFloat = 0
    @Published var composerHeight: CGFloat = 0 { didSet { reader.maxHeight = maxConversationHeight } }
    @Published var width: CGFloat = AsideCore.Settings().width
    /// The height the user gave the box, or 0 if it fits the chat.
    @Published var height: CGFloat = 0 { didSet { reader.maxHeight = maxConversationHeight } }
    let reader = ReadingPosition()
    let copier: Copier
    let rewrites = Rewrites()
    let whispers = Whispers()
    /// Copies the result or opens the old chat.
    var onWhisper: () -> Void = {}
    let tips = Tips()
    let shownCode = ShownCode()
    /// How high the chat can get before it scrolls.
    var maxConversationHeight: CGFloat {
        height == 0 ? BoxView.maxConversationHeight : max(height - composerHeight - BoxView.headerHeight, BoxView.minConversationHeight)
    }
    var onFollow: ([AnswerStep]) -> Void = { _ in }
    var onPeel: (Peel, PanelState) -> Void = { _, _ in }
    /// Gets the turn, the place of the rewrite in its answer, and the rewrite.
    var onSwapIn: (Turn, Int, String) -> Void = { _, _, _ in }
    /// Goes up each time the box opens, so the input can take focus.
    @Published var openCount = 0
    var onAdd: () -> Void = {}
    @Published var edit: QuestionEdit?
    var unusedEdit: UnusedEdit?
    var onEdit: () -> Void = {}
    /// Where the text in the input starts, measured from the bottom left of the box, which does not move.
    var inputOrigin = CGPoint.zero
    @Published private(set) var flight = Flight()

    init(copier: Copier = Copier()) { self.copier = copier }

    func submit(to chat: Chat, reduceMotion: Bool = Motion.isReduced) {
        guard !chat.isAnswering else { return waitToSend(to: chat) }
        // A file added a moment ago must not miss its question, so wait for it.
        if let loading = chat.loading {
            let question = draft, turn = edit?.turn
            Task { @MainActor in
                if await loading.value, draft == question, edit?.turn == turn { submit(to: chat) }
            }
            return
        }
        let lastID = chat.turns.last?.id
        if let edit {
            submit(edit, to: chat)
        } else {
            chat.send(draft)
            draft = ""
        }
        hint = nil
        if chat.turns.last?.id != lastID, !reduceMotion {
            flight = Flight(progress: 0, start: inputOrigin, startScale: (textSize + 1) / textSize)
        }
    }

    /// Lets the new question fly once it is on screen at its starting point.
    func startFlight() {
        if flight.progress == 0 { withAnimation(Motion.moving) { flight.progress = 1 } }
    }
}

struct BoxView: View {
    /// In a box that fits its chat.
    static let maxConversationHeight: CGFloat = 420
    /// What stays visible of the chat when a low box has a high input.
    static let minConversationHeight: CGFloat = 60
    /// The row above a chat that holds the New Chat button.
    static let headerHeight: CGFloat = 34
    static let conversationSpace = "conversation"
    static let space = "box"
    private static let topFade: CGFloat = 8

    @ObservedObject var chat: Chat
    @ObservedObject var state: BoxState
    @ObservedObject var typewriter: Typewriter
    @ObservedObject var reader: ReadingPosition
    @ObservedObject var menu: ModelMenu
    @ObservedObject var voice: Voice
    @ObservedObject var find: Find
    let onNewChat: () -> Void
    let onStop: () -> Void
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if !chat.turns.isEmpty {
                    // New Chat fades the old one out. The first question brings its own animation.
                    VStack(spacing: 0) {
                        header
                        conversation
                    }
                    .transition(.asymmetric(insertion: .identity, removal: .appearing))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
            // An old chat must not show behind the input that glides up over it.
            .clipShape(Rectangle().inset(by: chat.turns.isEmpty ? 0 : -state.composerHeight))
            VStack(spacing: 0) {
                if !chat.turns.isEmpty {
                    Color(nsColor: .separatorColor).frame(height: 1)
                        // The line is new with the first question, which starts on top of it.
                        .opacity(chat.turns.count == 1 ? state.flight.progress : 1)
                        .followsFlight(state.flight)
                }
                if !chat.attachments.isEmpty {
                    AttachmentsView(attachments: chat.attachments, textSize: state.textSize, onRemove: chat.remove)
                        .padding(EdgeInsets(top: 11, leading: 16, bottom: 0, trailing: 16))
                }
                if let refusal = chat.refusal {
                    HStack(alignment: .top, spacing: 8) {
                        Text(refusal)
                            .font(.system(size: state.textSize - 1, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        RemoveButton(label: "Dismiss", action: chat.dismissRefusal)
                            .padding(.top, -4)
                    }
                    .padding(EdgeInsets(top: 11, leading: 16, bottom: 0, trailing: 11))
                }
                if let quote = chat.quote {
                    QuoteView(quote: quote, textSize: state.textSize) { chat.quote = nil }
                }
                if state.edit != nil {
                    QuestionEditView(textSize: state.textSize) { state.cancelEdit() }
                }
                if state.waitsFor != nil {
                    WaitingView(textSize: state.textSize) { state.cancelWaiting() }
                }
                WhisperView(whispers: state.whispers, copier: state.copier, textSize: state.textSize) { state.onWhisper() }
                composer
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { state.composerHeight = $0 }
        }
        .frame(maxWidth: .infinity)
        // The input stays on the bottom edge while the height glides, and the chat fills the rest.
        .frame(maxHeight: .infinity, alignment: .bottom)
        .onChange(of: chat.turns.isEmpty) { if $1 { state.conversationHeight = 0 } }
        .modifier(BoxTint(tint: state.glassTint))
        .onChange(of: state.openCount) { isInputFocused = true }
        .onChange(of: chat.turns.last) { typewriter.update(with: $1, isAnswering: chat.isAnswering) }
        .onChange(of: chat.isAnswering) { typewriter.update(with: chat.turns.last, isAnswering: $1) }
        .onChange(of: chat.turns.last?.id) {
            reader.startTurn()
            state.startFlight()
        }
        .coordinateSpace(.named(Self.space))
        .environment(\.tips, state.tips)
        .environment(\.find, find)
        .environment(\.findText, find.text)
        .environment(\.openURL, Self.openWebPage)
    }

    /// Answers can contain any link. Only open web pages.
    static let openWebPage = OpenURLAction { url in
        ["http", "https"].contains(url.scheme?.lowercased()) ? .systemAction : .discarded
    }

    private var visibleConversationHeight: CGFloat { min(state.conversationHeight, state.maxConversationHeight) }

    /// Longer lines are hard to read, so in a wide box the chat is a column in the middle.
    private var columnWidth: CGFloat { state.textSize * 56 + 32 }

    /// A row of its own, because questions are on the right too and would scroll under the button.
    private var header: some View {
        HStack(spacing: 4) {
            if find.isOpen { FindBar(find: find, textSize: state.textSize).padding(.leading, 16).transition(.appearing) }
            IconButton(symbol: "square.and.pencil", label: "New Chat", keys: "⌘N", action: onNewChat)
        }
        // As far from the round corner as the send button.
        .padding(.trailing, 11)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: Self.headerHeight, alignment: .bottom)
        // New with the first question, like the line above the input.
        .opacity(chat.turns.count == 1 ? state.flight.progress : 1)
        .followsFlight(state.flight)
    }

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(chat.turns) { turn in
                    TurnView(
                        turn: turn,
                        onFollow: state.onFollow,
                        onEdit: state.onEdit,
                        answer: typewriter.visibleAnswer(of: turn),
                        status: status(of: turn),
                        request: turn.id == chat.turns.last?.id ? chat.requests.first : nil,
                        shownCode: state.shownCode,
                        onAnswer: { chat.answer($0, allow: $1) },
                        onAsk: chat.isAnswering ? nil : { chat.send($0, isFromButton: true) },
                        onPeel: state.onPeel,
                        original: chat.original(of: turn),
                        rewrites: state.rewrites,
                        onSwapIn: chat.canSwapIn(turn) ? { state.onSwapIn(turn, $0, $1) } : nil,
                        isSlow: chat.isSlow && turn.id == chat.turns.last?.id,
                        textSize: state.textSize,
                        // Leaves room for the margins and for a list that is indented.
                        formulaWidth: min(state.width, columnWidth) - 120,
                        isFinished: turn.id != chat.turns.last?.id || !(chat.isAnswering || isTyping),
                        isLast: turn.id == chat.turns.last?.id,
                        flight: turn.id == chat.turns.last?.id ? state.flight : Flight(),
                        copier: state.copier,
                        onRetry: chat.retry,
                        onBringBack: turn.id == chat.turns.last?.id && chat.older != nil ? chat.bringBackOlder : nil
                    )
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.conversationSpace)).minY }) {
                        if turn.id == chat.turns.last?.id { reader.turnTop = $0 }
                    }
                }
            }
            .padding(EdgeInsets(top: Self.topFade, leading: 16, bottom: 13, trailing: 16))
            .frame(maxWidth: columnWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .coordinateSpace(.named(Self.conversationSpace))
            .onGeometryChange(for: CGFloat.self, of: \.size.height) {
                state.conversationHeight = $0
                reader.contentHeight = $0
            }
        }
        .frame(height: visibleConversationHeight)
        .scrollBounceBehavior(.basedOnSize)
        .modifier(FlightRoom(animatableData: state.flight.progress))
        .scrollPosition($reader.position)
        .onScrollGeometryChange(for: CGRect.self, of: \.visibleRect) { reader.visible = $1 }
        .onScrollPhaseChange { if $1 == .interacting { reader.userScrolled() } }
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .mask {
            VStack(spacing: 0) {
                // Text that scrolls up fades out below the header.
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: Self.topFade)
                Color.black
                // Fades the last lines, so the button below stays readable.
                LinearGradient(colors: [.black, reader.hasMoreBelow ? .clear : .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 48)
                    .animation(Motion.fading, value: reader.hasMoreBelow)
            }
            .modifier(MaskRoom(animatableData: state.flight.progress, height: state.composerHeight))
        }
        .overlay(alignment: .bottom) {
            if reader.hasMoreBelow { moreButton.transition(.appearing) }
        }
    }

    private var moreButton: some View {
        Button(action: reader.showMore) {
            MoreLabel(copier: state.copier, answers: chat.turns.map { "\($0.id)" })
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Color(nsColor: .windowBackgroundColor).opacity(0.7), in: .capsule)
                .glassEffect(.regular, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(HoverStyle())
        .padding(.bottom, 8)
    }

    /// The whole answer can arrive before it is typed out.
    private var isTyping: Bool { typewriter.shownCount < chat.turns.last?.answer.count ?? 0 }

    private func status(of turn: Turn) -> Status? {
        if turn.wasStopped { return .stopped }
        guard chat.isAnswering || isTyping, turn.id == chat.turns.last?.id else { return nil }
        switch chat.activity {
        case .searching: return .searching
        case .reading: return .reading
        case .building: return .building
        case .using(let name): return .using(name)
        case nil: break
        }
        // An answer can start with a formula, which is not shown before all of it is there.
        return turn.answer.isEmpty || typewriter.shownCount == 0 ? .thinking : .writing
    }

    private var composer: some View {
        // The buttons stay beside the last line of a long question.
        let row = max(26, state.textSize + 10)
        return HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                // Reading can take a while, for example if a file is still in iCloud.
                IconButton(
                    symbol: chat.loading == nil ? "plus" : "hourglass", label: chat.loading == nil ? "Add Files or a Screenshot" : "Adding Files…",
                    size: 13, lightsUp: false, action: state.onAdd
                )
                    .frame(height: row)
                TextField(
                    "Question",
                    text: $state.draft,
                    prompt: Text(state.edit.map { _ in "Your question…" } ?? Self.hint(for: chat.attachments) ?? state.hint ?? (chat.turns.isEmpty ? "Ask Claude…" : "Ask a follow-up…"))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor)),
                    axis: .vertical
                )
                    .textFieldStyle(.plain)
                    .font(.system(size: state.textSize + 1))
                    // The default is paler than the prompt in light mode.
                    .foregroundStyle(Color(nsColor: .textColor))
                    .lineLimit(1...5)
                    .focused($isInputFocused)
                    .modifier(PromptFade(animatableData: state.flight.progress, isEmpty: state.draft.isEmpty))
                    .followsFlight(state.flight)
                    .onGeometryChange(for: CGPoint.self, of: { input in
                        let origin = input.frame(in: .named(Self.space)).origin
                        return CGPoint(x: origin.x, y: origin.y - (input.bounds(of: .named(Self.space))?.height ?? 0))
                    }) { state.inputOrigin = $0 }
                    // Keeps a second line away from the rounded corners. One line stays no taller than the buttons.
                    .padding(.vertical, 2)
                    .frame(minHeight: row)
                if chat.turns.isEmpty, !chat.lastChat.isEmpty {
                    IconButton(symbol: "arrow.uturn.backward", label: "Bring Back Last Chat", keys: "⇧⌘T", lightsUp: false) {
                        chat.bringBackLastChat()
                        state.openCount += 1
                    }
                    .frame(height: row)
                }
                IconButton(symbol: "mic", label: "Speak", keys: "Hold Space", lightsUp: false, action: voice.start)
                    .frame(height: row)
                modelButton.frame(height: row)
            }
            // Stays in place, so the input keeps its text, its height and the keyboard.
            .opacity(voice.isOn ? 0 : 1)
            .allowsHitTesting(!voice.isOn)
            .accessibilityHidden(voice.isOn)
            .overlay(alignment: .bottom) {
                if voice.isOn { VoiceView(voice: voice, textSize: state.textSize).frame(height: row).transition(.appearing) }
            }
            .animation(Motion.fading, value: voice.isOn)
            sendButton.frame(height: row)
        }
        .padding(EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 10))
        .background { GlassHighlight(tips: state.tips) }
    }

    static func hint(for attachments: [Attachment]) -> String? {
        guard let first = attachments.first else { return nil }
        return "Ask about \(attachments.count == 1 ? first.shortName : "\(attachments.count) files")…"
    }

    private var modelButton: some View {
        let name = chat.name(of: chat.model)
        return Button(action: menu.toggle) {
            HStack(spacing: 4) {
                SteadyText(text: name, widest: ClaudeModel.allCases.map(chat.name), alignment: .trailing)
                    .font(.system(size: 12, weight: .medium))
                    .contentTransition(.numericText())
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .rotationEffect(.degrees(menu.isOpen ? 180 : 0))
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 24)
            .contentShape(.rect)
        }
        .buttonStyle(HoverStyle(lightsUp: false))
        .animation(Motion.isReduced ? nil : Motion.moving, value: name)
        .animation(Motion.isReduced ? nil : Motion.moving, value: menu.isOpen)
        .onGeometryChange(for: CGRect.self, of: { $0.placeInBox }) { menu.button = $0 }
        .tip("Choose Model")
        .accessibilityLabel("Model: \(name)")
    }

    private var sendButton: some View {
        let isEmpty = state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isActive = voice.isOn || chat.isAnswering || !isEmpty
        return Button {
            if voice.isOn { voice.finish() } else if chat.isAnswering { onStop() } else { state.submit(to: chat) }
        } label: {
            Image(systemName: voice.isOn ? "checkmark" : chat.isAnswering ? "stop.fill" : "arrow.up")
                .font(.system(size: chat.isAnswering && !voice.isOn ? 9 : 12, weight: .semibold))
                .foregroundStyle(Color(nsColor: isActive ? .windowBackgroundColor : .secondaryLabelColor))
                .frame(width: 26, height: 26)
                .background(Color(nsColor: .labelColor).opacity(isActive ? 1 : 0.08), in: .circle)
                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
                .animation(Motion.fading, value: [isActive, chat.isAnswering, voice.isOn])
                // Only the look fades. The button stays in line with the rest of the row.
                .geometryGroup()
                .contentShape(.circle)
        }
        .buttonStyle(HoverStyle(lightsUp: false))
        .disabled(!isActive)
        .tip(voice.isOn ? "Done" : chat.isAnswering ? "Stop" : "Send", keys: chat.isAnswering && !voice.isOn ? "⌘." : "↩")
        .accessibilityLabel(voice.isOn ? "Done" : chat.isAnswering ? "Stop" : "Send")
    }
}

/// Cmd+Shift+C copies an answer whose Copy button can be below the edge, so this says that it worked.
private struct MoreLabel: View {
    @ObservedObject var copier: Copier
    let answers: [String]

    var body: some View {
        let isCopied = copier.copiedID.map(answers.contains) == true
        Label(isCopied ? "Copied" : "More", systemImage: isCopied ? "checkmark" : "arrow.down")
    }
}

extension ClaudeModel {
    var symbol: String {
        switch self {
        case .haiku: "bolt"
        case .sonnet: "sparkles"
        case .opus: "brain"
        }
    }

    var purpose: String {
        switch self {
        case .haiku: "fastest"
        case .sonnet: "for most questions"
        case .opus: "for hard questions"
        }
    }
}

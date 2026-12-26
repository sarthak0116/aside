import AsideCore
import SwiftUI

/// View state lives here because `@State` needs a macro that ships only with full Xcode.
final class BoxState: ObservableObject {
    @Published var draft = ""
    /// Shown in the empty input until the first question.
    @Published var hint: String?
    @Published var textSize = 13.0
    @Published var glassTint = 0.5
    @Published var conversationHeight: CGFloat = 0
    @Published var composerHeight: CGFloat = 0
    let reader = ReadingPosition()
    let copier = Copier()
    /// Goes up each time the box opens, so the input can take focus.
    @Published var openCount = 0
    var onHeightChange: (CGFloat) -> Void = { _ in }
    /// Where the text in the input starts.
    var inputOrigin = CGPoint.zero
    @Published private(set) var flight = Flight()

    func submit(to chat: Chat, reduceMotion: Bool = Motion.isReduced) {
        guard !chat.isAnswering else { return }
        let lastID = chat.turns.last?.id
        chat.send(draft)
        draft = ""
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
    static let width: CGFloat = 520
    private static let maxConversationHeight: CGFloat = 320
    private static let conversationSpace = "conversation"
    static let space = "box"

    @ObservedObject var chat: Chat
    @ObservedObject var state: BoxState
    @ObservedObject var typewriter: Typewriter
    @ObservedObject var reader: ReadingPosition
    let onNewChat: () -> Void
    let onStop: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if !chat.turns.isEmpty {
                    // New Chat fades the old one out. The first question brings its own animation.
                    conversation.transition(.asymmetric(insertion: .identity, removal: .appearing))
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
                composer
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { state.composerHeight = $0 }
        }
        .frame(width: Self.width)
        // The input stays on the bottom edge while the height glides, and the chat fills the rest.
        .frame(maxHeight: .infinity, alignment: .bottom)
        .onChange(of: fullHeight, initial: true) { state.onHeightChange($1) }
        .onChange(of: chat.turns.isEmpty) { if $1 { state.conversationHeight = 0 } }
        // Clear glass over a busy screen makes text hard to read.
        .background {
            GeometryReader { box in
                Color(nsColor: .windowBackgroundColor).opacity(tint)
                    .clipShape(.rect(cornerRadius: BoxPanel.cornerRadius(forHeight: box.size.height)))
            }
        }
        .onChange(of: state.openCount) { isInputFocused = true }
        .onChange(of: chat.turns.last) { typewriter.update(with: $1) }
        .onChange(of: chat.turns.last?.id) {
            reader.startTurn()
            state.startFlight()
        }
        .coordinateSpace(.named(Self.space))
        .environment(\.openURL, OpenURLAction { url in
            // Answers can contain any link. Only open web pages.
            ["http", "https"].contains(url.scheme?.lowercased()) ? .systemAction : .discarded
        })
    }

    private var tint: Double {
        contrast == .increased || reduceTransparency ? max(state.glassTint, 0.85) : state.glassTint
    }

    private var visibleConversationHeight: CGFloat { min(state.conversationHeight, Self.maxConversationHeight) }

    /// The height the box needs. It is not measured from the box itself, which can still be gliding there.
    private var fullHeight: CGFloat {
        state.composerHeight + (chat.turns.isEmpty ? 0 : visibleConversationHeight)
    }

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(chat.turns) { turn in
                    TurnView(
                        turn: turn,
                        answer: typewriter.visibleAnswer(of: turn),
                        status: status(of: turn),
                        textSize: state.textSize,
                        isFinished: turn.id != chat.turns.last?.id || !(chat.isAnswering || isTyping),
                        flight: turn.id == chat.turns.last?.id ? state.flight : Flight(),
                        copier: state.copier,
                        onRetry: chat.retry
                    )
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.conversationSpace)).minY }) {
                        if turn.id == chat.turns.last?.id { reader.turnTop = $0 }
                    }
                }
            }
            .padding(EdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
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
            Label("More", systemImage: "arrow.down")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(nsColor: .labelColor))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Color(nsColor: .windowBackgroundColor), in: .capsule)
                .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 8)
    }

    /// The whole answer can arrive before it is typed out.
    private var isTyping: Bool { typewriter.shownCount < chat.turns.last?.answer.count ?? 0 }

    private func status(of turn: Turn) -> Status? {
        if turn.wasStopped { return .stopped }
        guard chat.isAnswering, turn.id == chat.turns.last?.id else { return nil }
        if chat.isSearching { return .searching }
        return turn.answer.isEmpty ? .thinking : nil
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField(
                "Question",
                text: $state.draft,
                prompt: Text(state.hint ?? (chat.turns.isEmpty ? "Ask Claude…" : "Ask a follow-up…"))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor)),
                axis: .vertical
            )
                .textFieldStyle(.plain)
                .font(.system(size: state.textSize + 1))
                .lineLimit(1...5)
                .focused($isInputFocused)
                .modifier(PromptFade(animatableData: state.flight.progress, isEmpty: state.draft.isEmpty))
                .followsFlight(state.flight)
                .onGeometryChange(for: CGPoint.self, of: { $0.frame(in: .named(Self.space)).origin }) { state.inputOrigin = $0 }
            if !chat.turns.isEmpty { newChatButton }
            modelPicker
            sendButton
        }
        .padding(EdgeInsets(top: 9, leading: 16, bottom: 9, trailing: 10))
    }

    private var newChatButton: some View {
        Button(action: onNewChat) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(nsColor: .labelColor))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("New Chat (Cmd+N)")
        .accessibilityLabel("New Chat")
    }

    private var modelPicker: some View {
        Menu {
            Picker("Model", selection: $chat.model) {
                ForEach(ClaudeModel.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text(chat.model.name)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color(nsColor: .labelColor))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Color(nsColor: .labelColor).opacity(0.08), in: .capsule)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Model: \(chat.model.name)")
    }

    private var sendButton: some View {
        let isEmpty = state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isActive = chat.isAnswering || !isEmpty
        return Button {
            if chat.isAnswering { onStop() } else { state.submit(to: chat) }
        } label: {
            Image(systemName: chat.isAnswering ? "stop.fill" : "arrow.up")
                .font(.system(size: chat.isAnswering ? 9 : 12, weight: .semibold))
                .foregroundStyle(Color(nsColor: isActive ? .windowBackgroundColor : .secondaryLabelColor))
                .frame(width: 26, height: 26)
                .background(Color(nsColor: .labelColor).opacity(isActive ? 1 : 0.08), in: .circle)
                .contentTransition(.opacity)
                .animation(Motion.fading, value: [isActive, chat.isAnswering])
                // Only the look fades. The button stays in line with the rest of the row.
                .geometryGroup()
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .help(chat.isAnswering ? "Stop (Cmd+.)" : "Send (Return)")
        .accessibilityLabel(chat.isAnswering ? "Stop" : "Send")
    }
}

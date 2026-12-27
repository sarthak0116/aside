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
    let reader = ReadingPosition()
    let copier = Copier()
    var onFollow: ([AnswerStep]) -> Void = { _ in }
    /// Goes up each time the box opens, so the input can take focus.
    @Published var openCount = 0
    var onHeightChange: (CGFloat) -> Void = { _ in }
    var onAddFiles: () -> Void = {}

    func submit(to chat: Chat) {
        guard !chat.isAnswering else { return }
        // A file added a moment ago must not miss its question, so wait for it.
        if let loading = chat.loading {
            let question = draft
            Task { @MainActor in
                if await loading.value, draft == question { submit(to: chat) }
            }
            return
        }
        chat.send(draft)
        draft = ""
        hint = nil
    }
}

struct BoxView: View {
    static let width: CGFloat = 520
    private static let maxConversationHeight: CGFloat = 320
    private static let conversationSpace = "conversation"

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
            if !chat.turns.isEmpty {
                conversation
                Color(nsColor: .separatorColor).frame(height: 1)
            }
            if !chat.attachments.isEmpty {
                AttachmentsView(attachments: chat.attachments, textSize: state.textSize, onRemove: chat.remove)
                    .padding(EdgeInsets(top: 11, leading: 16, bottom: 0, trailing: 16))
            }
            if let refusal = chat.refusal {
                Text(refusal)
                    .font(.system(size: state.textSize - 1, weight: .medium))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 11, leading: 16, bottom: 0, trailing: 16))
            }
            if let quote = chat.quote {
                QuoteView(quote: quote, textSize: state.textSize) { chat.quote = nil }
            }
            composer
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { state.onHeightChange($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        // Clear glass over a busy screen makes text hard to read.
        .background {
            GeometryReader { box in
                Color(nsColor: .windowBackgroundColor).opacity(tint)
                    .clipShape(.rect(cornerRadius: BoxPanel.cornerRadius(forHeight: box.size.height)))
            }
        }
        .onChange(of: state.openCount) { isInputFocused = true }
        .onChange(of: chat.turns.last) { typewriter.update(with: $1) }
        .onChange(of: chat.turns.last?.id) { reader.startTurn() }
        .environment(\.openURL, OpenURLAction { url in
            // Answers can contain any link. Only open web pages.
            ["http", "https"].contains(url.scheme?.lowercased()) ? .systemAction : .discarded
        })
    }

    private var tint: Double {
        contrast == .increased || reduceTransparency ? max(state.glassTint, 0.85) : state.glassTint
    }

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(chat.turns) { turn in
                    TurnView(
                        turn: turn,
                        onFollow: state.onFollow,
                        answer: typewriter.visibleAnswer(of: turn),
                        status: status(of: turn),
                        isSlow: chat.isSlow && turn.id == chat.turns.last?.id,
                        textSize: state.textSize,
                        isFinished: turn.id != chat.turns.last?.id || !chat.isAnswering,
                        isLast: turn.id == chat.turns.last?.id,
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
        .frame(height: min(state.conversationHeight, Self.maxConversationHeight))
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($reader.position)
        .onScrollGeometryChange(for: CGRect.self, of: \.visibleRect) { reader.visible = $1 }
        .onScrollPhaseChange { if $1 == .interacting { reader.userScrolled() } }
        .mask {
            VStack(spacing: 0) {
                Color.black
                // Fades the last lines, so the button below stays readable.
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: reader.hasMoreBelow ? 48 : 0)
            }
        }
        .overlay(alignment: .bottom) {
            if reader.hasMoreBelow { moreButton }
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

    private func status(of turn: Turn) -> String? {
        if turn.wasStopped { return "Stopped" }
        guard chat.isAnswering, turn.id == chat.turns.last?.id else { return nil }
        if chat.isSearching { return "Searching the web…" }
        // Checking the typed text, not the received text, avoids a moment with neither.
        return typewriter.visibleAnswer(of: turn).isEmpty ? "Thinking…" : nil
    }

    private var composer: some View {
        HStack(spacing: 8) {
            addButton
            TextField(
                "Question",
                text: $state.draft,
                prompt: Text(Self.hint(for: chat.attachments) ?? state.hint ?? (chat.turns.isEmpty ? "Ask Claude…" : "Ask a follow-up…"))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor)),
                axis: .vertical
            )
                .textFieldStyle(.plain)
                .font(.system(size: state.textSize + 1))
                .lineLimit(1...5)
                .focused($isInputFocused)
            if !chat.turns.isEmpty {
                iconButton("square.and.pencil", "New Chat", help: "New Chat (Cmd+N)", action: onNewChat)
            } else if !chat.lastChat.isEmpty {
                iconButton("arrow.uturn.backward", "Bring Back Last Chat", help: "Bring Back Last Chat (Cmd+Shift+T)") {
                    chat.bringBackLastChat()
                    state.openCount += 1
                }
            }
            modelPicker
            sendButton
        }
        .padding(EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 10))
    }

    static func hint(for attachments: [Attachment]) -> String? {
        guard let first = attachments.first else { return nil }
        return "Ask about \(attachments.count == 1 ? first.shortName : "\(attachments.count) files")…"
    }

    private var addButton: some View {
        Button(action: state.onAddFiles) {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(nsColor: .labelColor))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Add Files (Cmd+O)")
        .accessibilityLabel("Add Files")
    }

    private func iconButton(
        _ symbol: String, _ label: String, help: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(nsColor: .labelColor))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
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
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .help(chat.isAnswering ? "Stop (Cmd+.)" : "Send (Return)")
        .accessibilityLabel(chat.isAnswering ? "Stop" : "Send")
    }
}

import AsideCore
import SwiftUI

/// View state lives here because `@State` needs a macro that ships only with full Xcode.
final class BoxState: ObservableObject {
    @Published var draft = ""
    @Published var conversationHeight: CGFloat = 0
    /// Goes up each time the box opens, so the input can take focus.
    @Published var openCount = 0
    var onHeightChange: (CGFloat) -> Void = { _ in }

    func submit(to chat: Chat) {
        guard !chat.isAnswering else { return }
        chat.send(draft)
        draft = ""
    }
}

struct BoxView: View {
    static let width: CGFloat = 520
    private static let maxConversationHeight: CGFloat = 420

    @ObservedObject var chat: Chat
    @ObservedObject var state: BoxState
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !chat.turns.isEmpty {
                conversation
                Color(nsColor: .separatorColor).frame(height: 1)
            }
            composer
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { state.onHeightChange($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: state.openCount) { isInputFocused = true }
        .environment(\.openURL, OpenURLAction { url in
            // Answers can contain any link. Only open web pages.
            ["http", "https"].contains(url.scheme?.lowercased()) ? .systemAction : .discarded
        })
    }

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(chat.turns) { turn in
                    TurnView(turn: turn, status: status(of: turn), onRetry: chat.retry)
                }
            }
            .padding(EdgeInsets(top: 18, leading: 22, bottom: 20, trailing: 22))
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { state.conversationHeight = $0 }
        }
        .frame(height: min(state.conversationHeight, Self.maxConversationHeight))
        .defaultScrollAnchor(.bottom)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func status(of turn: Turn) -> String? {
        guard chat.isAnswering, turn.id == chat.turns.last?.id else { return nil }
        if chat.isSearching { return "Searching the web…" }
        return turn.answer.isEmpty ? "Thinking…" : nil
    }

    private var composer: some View {
        let isNewChat = chat.turns.isEmpty
        return VStack(spacing: 20) {
            HStack(spacing: 12) {
                TextField(isNewChat ? "Ask Claude…" : "Ask a follow-up…", text: $state.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .lineLimit(1...6)
                    .focused($isInputFocused)
                if !isNewChat {
                    modelPicker
                    sendButton
                }
            }
            if isNewChat {
                HStack {
                    modelPicker.padding(.leading, -4)
                    Spacer()
                    sendButton
                }
            }
        }
        .padding(EdgeInsets(top: isNewChat ? 20 : 16, leading: 22, bottom: 16, trailing: 16))
    }

    private var modelPicker: some View {
        Menu {
            Picker("Model", selection: $chat.model) {
                ForEach(ClaudeModel.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(chat.model.name)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color(nsColor: .labelColor))
            .padding(.horizontal, 12)
            .frame(height: 30)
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
            if chat.isAnswering { chat.stop() } else { state.submit(to: chat) }
        } label: {
            Image(systemName: chat.isAnswering ? "stop.fill" : "arrow.up")
                .font(.system(size: chat.isAnswering ? 11 : 14, weight: .semibold))
                .foregroundStyle(Color(nsColor: isActive ? .windowBackgroundColor : .secondaryLabelColor))
                .frame(width: 32, height: 32)
                .background(Color(nsColor: .labelColor).opacity(isActive ? 1 : 0.08), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isActive)
        .accessibilityLabel(chat.isAnswering ? "Stop" : "Send")
    }
}

import AppKit
import AsideCore
import SwiftUI

/// What the window for old chats shows.
final class ChatsState: ObservableObject {
    @Published var search = ""
    /// Nil until they have been read.
    @Published var chats: [RecentChats.Contents]?
    /// Changes when the window opens, so the search field gets the keyboard each time.
    @Published var openCount = 0
    var onOpen: (UUID) -> Void = { _ in }
    var onDelete: (RecentChats.Entry) -> Void = { _ in }

    var found: [RecentChats.Contents] { (chats ?? []).filter { $0.matches(search) } }
}

/// Finds, opens and deletes old chats. It is hidden when closed and used again.
final class ChatsWindow: NormalWindow {
    private let recentChats: RecentChats
    private let state = ChatsState()
    /// The chat in the box, which the list leaves out.
    private let currentID: () -> UUID?

    init(recentChats: RecentChats, currentID: @escaping () -> UUID?, onOpen: @escaping (UUID) -> Void) {
        self.recentChats = recentChats
        self.currentID = currentID
        super.init(title: "Search Chats", content: ChatsView(state: state))
        state.onOpen = { [weak self] in
            self?.close()
            onOpen($0)
        }
        state.onDelete = { [weak self] in self?.askToDelete($0) }
    }

    override func open() {
        if !isVisible { state.search = "" }
        state.openCount += 1
        load()
        super.open()
    }

    override func close() {
        super.close()
        // The texts of all chats need not stay in memory.
        state.chats = nil
    }

    override func cancelOperation(_ sender: Any?) { close() }

    private func load() {
        recentChats.readAll { [weak self] chats in
            guard let self else { return }
            state.chats = chats.filter { $0.id != self.currentID() }
        }
    }

    private func askToDelete(_ chat: RecentChats.Entry) {
        let alert = NSAlert()
        alert.messageText = "Delete “\(chat.title)”?"
        alert.informativeText = "You can't undo this."
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: self) { [weak self] in
            guard let self, $0 == .alertFirstButtonReturn else { return }
            recentChats.delete(chat.id)
            state.chats?.removeAll { $0.id == chat.id }
        }
    }
}

struct ChatsView: View {
    @ObservedObject var state: ChatsState
    @FocusState private var isSearching: Bool

    var body: some View {
        let found = state.found
        VStack(spacing: 0) {
            TextField("Search", text: $state.search, prompt: Text("Search your chats"))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($isSearching)
                .onSubmit { if let first = found.first, !state.search.isEmpty { state.onOpen(first.id) } }
                .padding(12)
            if found.isEmpty {
                Text(state.chats == nil ? "" : state.search.isEmpty ? "No Other Chats" : "No Results")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(found) { row(for: $0) }
                    .scrollContentBackground(.hidden)
            }
        }
        .frame(width: 460, height: 420)
        .onAppear { isSearching = true }
        .onChange(of: state.openCount) { isSearching = true }
    }

    private func row(for chat: RecentChats.Contents) -> some View {
        HStack(spacing: 8) {
            Button { state.onOpen(chat.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(chat.entry.title).lineLimit(1)
                        Spacer()
                        Text(chat.entry.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                    }
                    if let excerpt = chat.excerpt(for: state.search) {
                        Text(excerpt).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button { state.onDelete(chat.entry) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Delete")
                .accessibilityLabel("Delete \(chat.entry.title)")
        }
        .padding(.vertical, 4)
    }
}

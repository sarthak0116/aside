import AsideCore
import SwiftUI

/// One thing that Aside can do.
struct TourItem {
    let symbol: String
    let name: String
    let text: String
    var keys = ""
    var hasDownload = false
}

struct TourPage {
    let title: String
    let text: String
    let items: [TourItem]

    /// The shortcut is nil if macOS refused it.
    static func all(shortcut: Shortcut?, hasClaude: Bool = true) -> [TourPage] {
        [
            TourPage(
                title: "Ask Claude from anywhere",
                text: shortcut == nil
                    ? "Choose Open Aside from the menu bar icon, in any app. Set a shortcut for it in Settings."
                    : "Press this in any app to open Aside. Press it again to hide it.",
                items: [
                    TourItem(symbol: "text.cursor", name: "Type and press Return", text: "The answer appears in the same box. Then ask a follow-up."),
                    TourItem(symbol: "menubar.rectangle", name: "Look in the menu bar", text: "The Aside icon has your recent chats, Settings and this tour."),
                    hasClaude
                        ? TourItem(symbol: "person.crop.circle", name: "Use your own Claude", text: "Aside uses Claude Code and its login. Questions count towards your usual limits.")
                        : TourItem(symbol: "exclamationmark.triangle", name: "Install Claude Code first", text: "Aside can't find it on this Mac. Install it, log in, then ask.", hasDownload: true),
                ]
            ),
            // Only what is useful on the first day. The rest is in the README, because nobody reads a long tour.
            TourPage(
                title: "Try these next",
                text: "All of it can wait. Aside is ready.",
                items: [
                    TourItem(symbol: "text.quote", name: "Ask about selected text", text: "Right-click it in any app and choose Services > Ask Aside."),
                    TourItem(symbol: "camera.viewfinder", name: "Ask about your screen", text: "Drag over the part you mean. For files, press the + button.", keys: "⇧⌘S"),
                    TourItem(symbol: "mic", name: "Speak", text: "Hold the space bar, talk, and let go.", keys: "Hold Space"),
                    TourItem(symbol: "clock", name: "Find an old chat", text: "Aside keeps your last 200 chats on this Mac.", keys: "⇧⌘F"),
                    TourItem(symbol: "wand.and.stars", name: "Teach it more", text: "Ask “What's on my calendar today?”. Claude builds the ability, and you decide if it may."),
                ]
            ),
        ]
    }
}

final class TourState: ObservableObject {
    @Published private(set) var pages: [TourPage] = []
    @Published private(set) var index = 0
    private(set) var shortcut: Shortcut?
    /// Gets what VoiceOver should say about the new page.
    var onPage: (String) -> Void = { _ in }
    var onHeightChange: (CGFloat) -> Void = { _ in }
    var onFinish: () -> Void = {}

    var isLast: Bool { index == pages.count - 1 }

    func start(shortcut: Shortcut?, hasClaude: Bool = true) {
        self.shortcut = shortcut
        index = 0
        pages = TourPage.all(shortcut: shortcut, hasClaude: hasClaude)
        move(by: 0)
    }

    func move(by count: Int) {
        guard pages.indices.contains(index + count) else { return }
        index += count
        onPage("\(pages[index].title). Page \(index + 1) of \(pages.count).")
    }

    func next() { if isLast { onFinish() } else { move(by: 1) } }
}

/// Shows a new user what Aside can do, one page at a time.
struct TourView: View {
    @ObservedObject var tour: TourState
    @ObservedObject var box: BoxState

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // All pages are always there, so the glass has the height of the highest and the buttons never move.
            ZStack(alignment: .topLeading) {
                ForEach(tour.pages.indices, id: \.self) { index in
                    let isShown = index == tour.index
                    page(tour.pages[index], isFirst: index == 0)
                        .opacity(isShown ? 1 : 0)
                        .offset(x: isShown || Motion.isReduced ? 0 : index < tour.index ? -24 : 24)
                        .allowsHitTesting(isShown)
                        .accessibilityHidden(!isShown)
                }
            }
            .animation(Motion.isReduced ? Motion.fading : Motion.scrolling, value: tour.index)
            footer
        }
        .padding(EdgeInsets(top: 24, leading: 24, bottom: 16, trailing: 24))
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { tour.onHeightChange($0) }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .modifier(BoxTint(tint: box.glassTint))
    }

    private func page(_ page: TourPage, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(page.title)
                    .font(.system(size: box.textSize + 7, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(page.text)
                    .font(.system(size: box.textSize))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            if isFirst, let shortcut = tour.shortcut { bigKeys(shortcut) }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(page.items, id: \.name) { row($0) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bigKeys(_ shortcut: Shortcut) -> some View {
        HStack(spacing: 8) {
            ForEach(Self.keys(of: shortcut), id: \.self) { key in
                Text(key)
                    .font(.system(size: box.textSize + 5, weight: .medium))
                    .padding(.horizontal, 16)
                    .frame(minWidth: 52, minHeight: 52)
                    .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 12))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shortcut.text.replacing("+", with: " "))
    }

    /// Each key by itself, such as ⌥, ⇧ and Space.
    static func keys(of shortcut: Shortcut) -> [String] {
        let modifierCount = shortcut.text.split(separator: "+").count - 1
        return shortcut.title.prefix(modifierCount).map(String.init) + [String(shortcut.title.dropFirst(modifierCount))]
    }

    private func row(_ item: TourItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.symbol)
                .font(.system(size: box.textSize, weight: .medium))
                .frame(width: box.textSize + 19, height: box.textSize + 19)
                .background(Color(nsColor: .labelColor).opacity(0.08), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: box.textSize, weight: .medium))
                Text(item.text)
                    .font(.system(size: box.textSize - 1))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.hasDownload {
                CapsuleButton(title: "Get Claude Code", textSize: box.textSize) { NSWorkspace.shared.open(ClaudeLocator.website) }
                    .fixedSize()
            }
            if !item.keys.isEmpty {
                Text(item.keys)
                    .font(.system(size: box.textSize - 1, weight: .medium))
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .frame(minHeight: 22)
                    .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 6))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(tour.pages.indices, id: \.self) { index in
                    Capsule()
                        .fill(Color(nsColor: .labelColor).opacity(index == tour.index ? 0.8 : 0.2))
                        .frame(width: index == tour.index ? 18 : 6, height: 6)
                }
            }
            .animation(Motion.isReduced ? nil : Motion.moving, value: tour.index)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Page \(tour.index + 1) of \(tour.pages.count)")
            Spacer()
            // Skip and Back take turns in one place, so nothing moves.
            button(tour.index == 0 ? "Skip" : "Back", widest: ["Skip", "Back"]) {
                if tour.index == 0 { tour.onFinish() } else { tour.move(by: -1) }
            }
            button(tour.isLast ? "Start Asking" : "Next", widest: ["Start Asking", "Next"], isMain: true, action: tour.next)
        }
    }

    private func button(_ title: String, widest: [String], isMain: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SteadyText(text: title, widest: widest, alignment: .center)
                .font(.system(size: box.textSize, weight: .medium))
                .foregroundStyle(Color(nsColor: isMain ? .windowBackgroundColor : .labelColor))
                .padding(.horizontal, 14)
                .frame(minHeight: 30)
                .background(Color(nsColor: .labelColor).opacity(isMain ? 1 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(HoverStyle())
        .fixedSize()
        .accessibilityLabel(title)
    }
}

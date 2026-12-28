import AppKit
import AsideCore
import Combine
import SwiftUI

/// What the settings window shows and does that is not in the settings file.
final class SettingsState: ObservableObject {
    @Published var startsAtLogin = false
    /// The shortcut from the settings if macOS did not accept it.
    @Published var refusedShortcut: Shortcut?
    var readStartsAtLogin: () -> Bool = { false }
    var onToggleStartAtLogin: () -> Void = {}
    var onChangeShortcut: () -> Void = {}
    var onOpenFile: () -> Void = {}
}

/// The one settings window. It is hidden when closed and used again.
final class SettingsWindow: NSWindow {
    private let store: SettingsStore
    private let state: SettingsState
    /// The app to go back to when the window closes.
    private var previousApp: NSRunningApplication?
    private var appChanges: AnyCancellable?

    init(store: SettingsStore, state: SettingsState, abilities: AbilityStore) {
        self.store = store
        self.state = state
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        contentViewController = NSHostingController(rootView: SettingsView(store: store, state: state, abilities: abilities))
        title = "Aside Settings"
        isReleasedWhenClosed = false
        collectionBehavior = .moveToActiveSpace
    }

    func open() {
        if !isVisible {
            // Forget an earlier failure to save, so the user can try again.
            store.load()
            layoutIfNeeded()
            center()
            // The user can visit other apps while the window is open, for example to edit the file.
            appChanges = NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.didActivateApplicationNotification)
                .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
                .prepend([NSWorkspace.shared.frontmostApplication].compactMap { $0 })
                .filter { $0 != .current }
                .sink { [weak self] in self?.previousApp = $0 }
        }
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    /// Reads what can change outside Aside, such as in System Settings.
    func refresh() { state.startsAtLogin = state.readStartsAtLogin() }

    override func becomeKey() {
        super.becomeKey()
        refresh()
    }

    override func close() {
        super.close()
        appChanges = nil
        // Without a menu bar of its own, Aside would stay active with nothing to type in.
        if NSApp.isActive, let previousApp {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate(from: .current)
        }
        previousApp = nil
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var state: SettingsState
    @ObservedObject var abilities: AbilityStore

    private let standard = AsideCore.Settings()

    func binding<Value>(_ path: WritableKeyPath<AsideCore.Settings, Value>) -> Binding<Value> {
        Binding(get: { store.settings[keyPath: path] }, set: { value in store.update { $0[keyPath: path] = value } })
    }

    /// Whole percents, so dragging does not write a long number for every point.
    var glassTint: Binding<Double> {
        let exact = binding(\.glassTint)
        return Binding(get: { exact.wrappedValue }, set: { exact.wrappedValue = ($0 * 100).rounded() / 100 })
    }

    var instructions: Binding<String> {
        let exact = binding(\.instructions)
        return Binding(get: { exact.wrappedValue }, set: {
            exact.wrappedValue = String($0.prefix(AsideCore.Settings.instructionsLimit))
        })
    }

    /// Shows what macOS says after the change, because it can refuse or ask the user first.
    var startsAtLogin: Binding<Bool> {
        Binding(get: { state.startsAtLogin }, set: { _ in
            state.onToggleStartAtLogin()
            state.startsAtLogin = state.readStartsAtLogin()
        })
    }

    var body: some View {
        Form {
            if let problem = store.problem {
                Section {
                    Label {
                        Text("There's a problem in settings.json")
                        Text(problem + "\n\nYou can change these settings again when the file is fixed.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }
            Group {
                Section {
                    Picker("Model", selection: binding(\.model)) {
                        ForEach(ClaudeModel.allCases) { Text("\($0.name), \($0.purpose)").tag($0) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("About you")
                        TextField("About you", text: instructions, prompt: Text("For example: I live in Delhi. Keep answers short."), axis: .vertical)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...6)
                        Text("Claude knows this in every new chat. It goes to Claude with your questions.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Toggle(isOn: binding(\.saveChats)) {
                        Text("Save recent chats")
                        if !store.settings.saveChats {
                            Text("Saved chats stay on this Mac until you choose Recent Chats > Clear Recent Chats from the menu bar icon.")
                        }
                    }
                    Toggle(isOn: binding(\.hideInScreenshots)) {
                        Text("Hide in screenshots")
                        Text("Also in recordings and shared screens. Some apps may still show the box, so test yours first. After you turn this off, quit Aside and open it again.")
                    }
                }
                Section {
                    Slider(value: binding(\.textSize), in: AsideCore.Settings.textSizes, step: 1) {
                        Text("Text size")
                    } minimumValueLabel: {
                        Text("A").font(.system(size: 11)).accessibilityLabel("Small")
                    } maximumValueLabel: {
                        Text("A").font(.system(size: 20)).accessibilityLabel("Large")
                    }
                    Slider(value: glassTint, in: 0...1) {
                        Text("Glass tint")
                    } minimumValueLabel: {
                        Text("Clear")
                    } maximumValueLabel: {
                        Text("Solid")
                    }
                    Toggle("Typing animation", isOn: binding(\.typingAnimation))
                    LabeledContent("Box size") {
                        Button("Reset") { store.update { ($0.width, $0.height) = (standard.width, standard.height) } }
                            .disabled(store.settings.width == standard.width && store.settings.height == standard.height)
                    }
                }
                Section {
                    LabeledContent {
                        Text(store.settings.shortcut.title)
                        Button("Change…") { state.onChangeShortcut() }
                    } label: {
                        Text("Shortcut")
                        if state.refusedShortcut == store.settings.shortcut {
                            Text("This shortcut doesn't work. Another app may be using it.")
                        }
                    }
                }
            }
            // A change could not be saved, or would replace what the user is still fixing.
            .disabled(store.problem != nil)
            Section {
                Toggle("Start at login", isOn: startsAtLogin)
            } footer: {
                HStack {
                    Spacer()
                    Button("Open settings.json") { state.onOpenFile() }
                }
            }
            // Last, because the list can get long.
            Section("Abilities") {
                if abilities.abilities.isEmpty {
                    Text("Ask Claude for something it can't do yet, such as “What's on my calendar today?”. It can build an ability for that, and you decide if it may.")
                }
                ForEach(abilities.abilities) { ability in
                    LabeledContent {
                        Button("Delete") { try? abilities.remove(ability) }
                            .accessibilityLabel("Delete \(ability.name)")
                    } label: {
                        Text(ability.name)
                        Text(([ability.summary] + ability.limits).joined(separator: "\n"))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

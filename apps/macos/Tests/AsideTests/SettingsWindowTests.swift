import AppKit
import SwiftUI
import Testing
@testable import Aside
@testable import AsideCore

@MainActor
struct SettingsWindowTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/settings.json")
    private let state = SettingsState()

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func readFile() throws -> String { try String(contentsOf: file, encoding: .utf8) }

    /// The sliders, switches and pop-up buttons, as macOS shows them. The view is in no window, so nothing appears.
    private func controls(_ store: SettingsStore) async throws -> [NSControl] {
        let view = NSHostingView(rootView: SettingsView(store: store, state: state, abilities: AbilityStore(file: file)))
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        view.layoutSubtreeIfNeeded()
        func all(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap { all(in: $0) } }
        return all(in: view).compactMap { $0 as? NSControl }.filter { $0 is NSSlider || $0 is NSSwitch || $0 is NSPopUpButton }
    }

    @Test func savesChangesAtOnce() throws {
        try write("{}")
        let store = SettingsStore(file: file)
        let view = SettingsView(store: store, state: state, abilities: AbilityStore(file: file))
        view.binding(\.saveChats).wrappedValue = false
        view.binding(\.model).wrappedValue = .opus
        view.glassTint.wrappedValue = 0.5512
        #expect(!view.binding(\.saveChats).wrappedValue)
        let saved = SettingsStore(file: file).settings
        #expect(!saved.saveChats)
        #expect(saved.model == .opus)
        #expect(saved.glassTint == 0.55)
    }

    @Test func showingTheSettingsDoesNotChangeTheFile() async throws {
        let text = #"{"textSize": 13.5, "glassTint": 0.123}"#
        try write(text)
        let controls = try await controls(SettingsStore(file: file))
        try #require(!controls.isEmpty)
        #expect(controls.allSatisfy { $0.isEnabled })
        #expect(try readFile() == text)
    }

    @Test(arguments: [#"{"model": "opus""#, #"{"textSize": 40}"#])
    func aBrokenFileTurnsTheControlsOff(text: String) async throws {
        try write(text)
        let controls = try await controls(SettingsStore(file: file))
        try #require(!controls.isEmpty)
        // Start at Login is not in the file, so it still works.
        #expect(controls.filter(\.isEnabled).count == 1)
        #expect(try readFile() == text)
    }

    @Test func saysWhenTheTextAboutTheUserIsFull() {
        let limit = AsideCore.Settings.instructionsLimit
        func note(_ count: Int) -> String? { SettingsView.lengthNote(for: String(repeating: "a", count: count)) }
        #expect(note(0) == nil)
        #expect(note(limit - 201) == nil)
        #expect(note(limit - 1)?.contains(limit.formatted()) == true)
        #expect(note(limit)?.hasSuffix("There is no room for more.") == true)
    }

    @Test func asksBeforeItDeletesAnAbility() throws {
        let abilities = AbilityStore(file: file)
        let ability = try Ability(["name": "Greeter", "summary": "Greets.", "code": "function run() { return 1; }"])
        try abilities.add(ability)
        let window = SettingsWindow(store: SettingsStore(file: file.appendingPathExtension("2")), state: state, abilities: abilities)
        window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for (button, count) in [(NSApplication.ModalResponse.alertSecondButtonReturn, 1), (.alertFirstButtonReturn, 0)] {
            state.onDeleteAbility(ability)
            let sheet = try #require(window.attachedSheet)
            #expect(abilities.abilities.count == 1)
            window.endSheet(sheet, returnCode: button)
            #expect(abilities.abilities.count == count)
        }
    }

    @Test func startAtLoginShowsWhatMacOSSays() {
        let store = SettingsStore(file: file)
        let window = SettingsWindow(store: store, state: state, abilities: AbilityStore(file: file))
        var isOn = true
        state.readStartsAtLogin = { isOn }
        window.refresh()
        #expect(state.startsAtLogin)
        // macOS can refuse the change, or wait for the user to allow it.
        var toggles = 0
        state.onToggleStartAtLogin = { toggles += 1 }
        SettingsView(store: store, state: state, abilities: AbilityStore(file: file)).startsAtLogin.wrappedValue = false
        #expect(toggles == 1)
        #expect(state.startsAtLogin)
        isOn = false
        window.refresh()
        #expect(!state.startsAtLogin)
        #expect(!window.isVisible)
    }
}

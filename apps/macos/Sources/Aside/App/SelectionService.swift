import AppKit
import AsideCore

/// Receives the text when the user chooses "Ask Aside" from the Services menu in any app. macOS hands over
/// the selection, so no Accessibility permission is needed.
final class SelectionService: NSObject {
    private let onSelect: (Quote) -> Void

    init(onSelect: @escaping (Quote) -> Void) {
        self.onSelect = onSelect
    }

    /// The name must match NSMessage in Info.plist.
    @objc func askAboutSelection(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let quote = pasteboard.string(forType: .string).flatMap(Quote.init) else { return }
        onSelect(quote)
    }
}

import AppKit
import AsideCore
import UniformTypeIdentifiers

/// A drawing that is ready to show, copy, save and drag.
@MainActor
final class RenderedDrawing {
    let svg: String
    let png: Data
    let image: NSImage
    let title: String?

    /// Lets Cmd+Shift+C use the picture on screen. macOS empties it when memory is low.
    private static let finished = {
        let cache = NSCache<NSString, RenderedDrawing>()
        cache.countLimit = 20
        return cache
    }()

    private init?(svg: String, png: Data) {
        guard let image = NSImage(data: png) else { return nil }
        self.svg = svg
        self.png = png
        self.image = image
        title = Drawing.title(of: svg)
    }

    /// Renders the SVG the first time. Returns nil if it cannot be shown.
    static func make(from svg: String) async -> RenderedDrawing? {
        if let picture = finished.object(forKey: svg as NSString) { return picture }
        guard let png = await Drawing(svg: svg)?.png(), let picture = RenderedDrawing(svg: svg, png: png) else { return nil }
        finished.setObject(picture, forKey: svg as NSString)
        return picture
    }

    var fileName: String {
        let name = (title ?? "").components(separatedBy: CharacterSet(charactersIn: "/:\n")).joined(separator: "-").prefix(80)
        // A dot at the start would hide the file.
        return name.isEmpty || name.hasPrefix(".") ? "Drawing" : String(name)
    }

    func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .svg]
        panel.showsContentTypes = true
        panel.nameFieldStringValue = fileName
        PreviousApp.activateAside()
        defer { PreviousApp.giveBack() }
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do { try write(to: file) } catch { NSAlert(error: error).runModal() }
    }

    /// Writes the SVG if the file is named so, otherwise the PNG.
    func write(to file: URL) throws {
        try (file.pathExtension.lowercased() == "svg" ? Data(svg.utf8) : png).write(to: file)
    }

    /// The PNG as a temporary file, for dragging. macOS removes old temporary files.
    func makeFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: fileName + ".png")
        try write(to: file)
        return file
    }
}

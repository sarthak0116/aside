import Foundation
import ImageIO

/// A picture Claude wrote as SVG. Claude may have copied it from a web page, so it is not trusted:
/// a separate process renders it, because some SVG uses all memory or never finishes.
public struct Drawing {
    /// The longest side in pixels, about three times the width of the box so copies are sharp too.
    private static let longestSide = 1600.0
    private static let maximumLength = 100_000

    private let svg: String
    private let width: Int
    private let height: Int

    /// Returns nil if the SVG has no usable size, is too long or defines its own entities, which can grow without end.
    public init?(svg: String) {
        guard svg.utf8.count <= Self.maximumLength, !svg.contains("<!ENTITY"),
              let root = svg.firstMatch(of: #/<svg\b[^<>]*>/#),
              let box = Self.box(of: String(root.output)) else { return nil }
        let scale = Self.longestSide / max(box.width, box.height)
        guard scale.isFinite else { return nil }
        width = max(1, Int(box.width * scale))
        height = max(1, Int(box.height * scale))

        // Replace every size on the root, or the SVG could ask for a picture of any size.
        var tag = String(root.output)
        for size in [#"\s(width|height|viewBox)\s*=\s*("[^"]*"|'[^']*')"#, #"(?<![\w-])(width|height)\s*:[^;"']*;?"#] {
            tag = tag.replacingOccurrences(of: size, with: "", options: .regularExpression)
        }
        let size = " width=\"\(width)\" height=\"\(height)\" viewBox=\"\(box.minX) \(box.minY) \(box.width) \(box.height)\""
        tag.insert(contentsOf: size, at: tag.index(tag.startIndex, offsetBy: 4))
        self.svg = svg.replacingCharacters(in: root.range, with: tag)
    }

    /// What VoiceOver says for a drawing.
    public static func label(of svg: String) -> String {
        title(of: svg).map { "Drawing: \($0)" } ?? "Drawing"
    }

    public static func title(of svg: String) -> String? {
        guard let match = svg.firstMatch(of: #/<title[^<>]*>([^<]+)</title>/#) else { return nil }
        var title = match.1.trimmingCharacters(in: .whitespacesAndNewlines)
        // "&amp;" is last, so "&amp;lt;" becomes "&lt;".
        for (code, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&amp;", "&")] {
            title = title.replacingOccurrences(of: code, with: character)
        }
        return title.isEmpty ? nil : title
    }

    /// The picture, or nil if the SVG is broken or takes too long.
    public func png() async -> Data? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "drawing.svg"), output = folder.appending(path: "drawing.png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(svg.utf8).write(to: input)
            try await Self.render(input, to: output)
        } catch { return nil }
        // Check the size before anything decodes the picture.
        guard let png = try? Data(contentsOf: output),
              let source = CGImageSourceCreateWithData(png as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == width,
              properties[kCGImagePropertyPixelHeight] as? Int == height else { return nil }
        return png
    }

    /// `sips` is part of macOS and loads nothing from the network or other files.
    /// `ulimit` ends it after 3 seconds of work, even if Aside has quit. Normal drawings take 0.1 seconds.
    private static func render(_ input: URL, to output: URL) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", "ulimit -t 3; exec /usr/bin/sips -s format png \"$1\" --out \"$2\"", "sh", input.path, output.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in done.resume() }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                done.resume(throwing: error)
            }
        }
    }

    /// The part of the drawing area to show, from `viewBox` or from the width and height.
    private static func box(of root: String) -> CGRect? {
        func value(_ name: String) -> String? {
            root.firstMatch(of: try! Regex("\\s\(name)\\s*=\\s*[\"']([^\"']*)[\"']", as: (Substring, Substring).self)).map { String($0.1) }
        }
        func number(_ name: String) -> Double? {
            value(name).flatMap { Double($0.replacing("px", with: "")) }
        }
        let numbers = value("viewBox")?.split { $0 == "," || $0.isWhitespace }.compactMap { Double($0) }
            ?? [0, 0, number("width"), number("height")].compactMap { $0 }
        guard numbers.count == 4, numbers.allSatisfy(\.isFinite), numbers[2] > 0, numbers[3] > 0 else { return nil }
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }
}

import AsideCore
import ScreenCaptureKit
import Vision

/// The text in a picture, and where each part of it is.
struct ReadPicture {
    let text: ScreenText
    /// Gives a part of a line its place, from 0 to 1 and from the top left of the picture. Nil if macOS does not know it.
    let frame: (ScreenText.Place) -> CGRect?
}

/// Reads the text on a part of the screen. The picture never leaves the Mac and is never saved.
enum ScreenReader {
    /// The part of a screen under a lens, without the windows of Aside.
    static func picture(of area: NSRect, on screen: NSScreen) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw CocoaError(.fileReadUnknown) }
        let own = content.applications.filter { $0.processID == getpid() }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = fromTopLeft(area, in: screen.frame)
        configuration.width = Int(area.width * screen.backingScaleFactor)
        configuration.height = Int(area.height * screen.backingScaleFactor)
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []), configuration: configuration
        )
    }

    /// AppKit measures from the bottom left, and the pictures from the top left.
    static func fromTopLeft(_ rect: NSRect, in frame: NSRect) -> CGRect {
        CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    static func read(_ picture: CGImage) async throws -> ReadPicture {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            // It would change what is there, such as a typing mistake that the user looks for.
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: picture).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence > 0.2 }
            return ReadPicture(text: ScreenText(lines: lines.map(\.string))) { place in
                guard let box = try? lines[place.line].boundingBox(for: place.range)?.boundingBox else { return nil }
                return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            }
        }.value
    }

    /// The first time after an update of Aside, macOS prepares for about a minute. Later it takes a moment.
    static func prepare() {
        Task.detached(priority: .utility) {
            let size = 64
            guard let context = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ), let picture = context.makeImage() else { return }
            _ = try? await read(picture)
        }
    }
}

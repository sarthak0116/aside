import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Why a file was not added or an ability not used, in words for the user or for Claude.
public struct Refusal: LocalizedError {
    public let errorDescription: String?

    public init(_ reason: String) { errorDescription = reason }
}

/// A file or image the user added, to ask about. Aside reads it once and keeps it in memory only.
/// `claude` receives the contents, never the path.
public final class Attachment: Identifiable, Equatable {
    static let countLimit = 5
    static let sizeLimit = 10_000_000
    /// For all files of one question together.
    static let characterLimit = 100_000
    /// For all files of one question together. It is Anthropic's limit for models with a small context window.
    static let pageLimit = 100

    public enum Source {
        case file(URL)
        case image(CGImageSource)
    }

    public enum Content {
        case image(AttachedImage)
        case pdf(Data)
        case text(String)
        /// Added before Aside was restarted. Files are not saved, so only the name is left.
        case unavailable
    }

    public let content: Content
    /// Nil for a pasted image, which has no file.
    public let name: String?
    /// The size of the file in bytes.
    public private(set) var size = 0
    public private(set) var pageCount = 0
    private(set) var characterCount = 0

    /// Reads the file. This is too slow for the main thread.
    init(_ source: Source) throws {
        switch source {
        case .image(let image):
            guard let image = AttachedImage(image) else { throw Refusal("The image can't be read.") }
            name = nil
            content = .image(image)
        case .file(let file):
            let name = file.lastPathComponent
            let shortName = Self.shorten(name)
            let unsupported = Refusal("\(shortName) can't be added. Choose an image, a PDF or a text file.")
            guard let kind = Self.kind(of: file) else { throw unsupported }
            // One byte more than allowed is enough to know that the file is too big.
            guard let handle = try? FileHandle(forReadingFrom: file),
                  let data = try? handle.read(upToCount: Self.sizeLimit + 1) ?? Data() else {
                throw Refusal("\(shortName) can't be read.")
            }
            guard data.count <= Self.sizeLimit else { throw Refusal("\(shortName) is too big. The limit is 10 MB.") }
            self.name = name
            size = data.count
            switch kind {
            case .image:
                guard let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap(AttachedImage.init) else {
                    throw Refusal("\(shortName) can't be read.")
                }
                content = .image(image)
            case .pdf:
                guard let pdf = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init) else {
                    throw Refusal("\(shortName) can't be read.")
                }
                guard !pdf.isEncrypted else { throw Refusal("\(shortName) is protected with a password. Add a copy without one.") }
                content = .pdf(data)
                pageCount = pdf.numberOfPages
            case .text:
                guard let text = String(data: data, encoding: .utf8), !text.contains("\0") else { throw unsupported }
                guard text.contains(where: { !$0.isWhitespace }) else { throw Refusal("\(shortName) is empty.") }
                content = .text(text)
                characterCount = text.count
            }
        }
    }

    init(unavailable name: String?) {
        self.name = name
        content = .unavailable
    }

    public static func == (a: Attachment, b: Attachment) -> Bool { a === b }

    public var shortName: String { name.map(Self.shorten) ?? "the image" }

    /// Keeps the start and the end, which has the file type.
    private static func shorten(_ name: String) -> String {
        name.count > 24 ? "\(name.prefix(12))…\(name.suffix(10))" : name
    }

    /// True when the type of the file fits. It does not open the file.
    public static func canAdd(_ file: URL) -> Bool { kind(of: file) != nil }

    private enum Kind { case image, pdf, text }

    private static func kind(of file: URL) -> Kind? {
        guard let values = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey, .isRegularFileKey]),
              values.isRegularFile == true, let type = values.contentType else { return nil }
        if type.conforms(to: .pdf) { return .pdf }
        // Rich text is full of formatting codes.
        if type.conforms(to: .text) { return type.conforms(to: .rtf) ? nil : .text }
        if type.conforms(to: .image) { return .image }
        // macOS does not know many kinds of source code, and takes TypeScript for video. Reading the file tells.
        return type.isDynamic || type == .data || type == .mpeg2TransportStream ? .text : nil
    }

    public var isAvailable: Bool {
        if case .unavailable = content { false } else { true }
    }

    /// The attachment in the format of the Messages API. Empty if there is nothing left to send.
    var block: [String: Any] {
        switch content {
        case .image(let image):
            ["type": "image", "source": Self.base64(image.data, image.mediaType)]
        case .pdf(let data):
            ["type": "document", "title": name ?? "", "source": Self.base64(data, "application/pdf")]
        case .text(let text):
            ["type": "document", "title": name ?? "", "source": ["type": "text", "media_type": "text/plain", "data": text]]
        case .unavailable:
            [:]
        }
    }

    private static func base64(_ data: Data, _ mediaType: String) -> [String: String] {
        ["type": "base64", "media_type": mediaType, "data": data.base64EncodedString()]
    }
}

extension Turn {
    /// The answered turn as text, for a new `claude` process. PDFs and images are not sent again, because that
    /// would be slow. Without a note `claude` would guess what they showed.
    func recap(withText: Bool) -> String {
        var texts = ""
        var missing: [Attachment] = []
        for file in attachments {
            if withText, let name = file.name, case .text(let text) = file.content {
                texts += "I added the file \(name):\n\n<file-\(id)>\n\(text)\n</file-\(id)>\n\n"
            } else {
                missing.append(file)
            }
        }
        return "User: \(Self.note(about: missing))\(texts)\(prompt)\n\nYou: \(answer)"
    }

    static func note(about missing: [Attachment]) -> String {
        let list = missing.map { $0.name ?? "an image" }.joined(separator: ", ")
        return missing.isEmpty ? "" : "(I sent this with files that are no longer available: \(list).) "
    }
}

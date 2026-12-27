import AppKit
import AsideCore
import SwiftUI

/// Files and images, three in a row, or two if their names are long. All of them always show, so nobody sends one by accident.
struct AttachmentsView: View {
    let attachments: [Attachment]
    let textSize: Double
    /// Nil after sending.
    var onRemove: ((Attachment) -> Void)?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            rows(of: 3)
            rows(of: 2)
        }
        .frame(maxWidth: .infinity, alignment: side)
    }

    private var side: Alignment { onRemove == nil ? .trailing : .leading }

    private func rows(of count: Int) -> some View {
        VStack(alignment: side.horizontal, spacing: 6) {
            ForEach(Array(stride(from: 0, to: attachments.count, by: count)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(attachments.dropFirst(start).prefix(count)) { attachment in
                        if case .image(let image) = attachment.content {
                            thumbnail(image, of: attachment)
                        } else {
                            chip(attachment)
                        }
                    }
                }
            }
        }
    }

    private func thumbnail(_ image: AttachedImage, of attachment: Attachment) -> some View {
        let (width, height) = (CGFloat(image.thumbnail.width), CGFloat(image.thumbnail.height))
        let scale = min(120 / width, 48 / height, 1)
        return Image(image.thumbnail, scale: 1, label: Text(attachment.name.map { "Attached image: \($0)" } ?? "Pasted image"))
            .resizable()
            .frame(width: width * scale, height: height * scale)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
            .help(attachment.name ?? "")
            .overlay(alignment: .topTrailing) {
                removeButton(attachment)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.85), in: .circle.inset(by: 3))
            }
    }

    private func chip(_ attachment: Attachment) -> some View {
        HStack(spacing: 6) {
            Image(systemName: attachment.pageCount > 0 ? "doc.richtext" : "doc.text").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name == nil ? "Pasted image" : attachment.shortName).fontWeight(.medium).truncationMode(.middle)
                Text(attachment.detail)
            }
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Attached file: \(attachment.name ?? "Pasted image"), \(attachment.detail)")
            removeButton(attachment)
        }
        .font(.system(size: textSize - 2))
        .padding(EdgeInsets(top: 0, leading: 9, bottom: 0, trailing: onRemove == nil ? 9 : 2))
        .frame(height: max(48, textSize * 2 + 18))
        .background(Color(nsColor: .labelColor).opacity(0.08), in: .rect(cornerRadius: 10))
        .help(attachment.name ?? "")
    }

    @ViewBuilder private func removeButton(_ attachment: Attachment) -> some View {
        if let onRemove {
            RemoveButton(label: "Remove \(attachment.name ?? "the pasted image")") { onRemove(attachment) }
        }
    }
}

extension Attachment {
    /// The page count of a PDF, or the size of any other file.
    var detail: String {
        if !isAvailable { return "No longer available" }
        return switch pageCount {
        case 0: size.formatted(.byteCount(style: .file))
        case 1: "1 page"
        default: "\(pageCount) pages"
        }
    }
}

extension NSPasteboard {
    var fileURLs: [URL] {
        readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// What to attach, or nothing if the clipboard should be pasted as text.
    var attachments: [Attachment.Source] {
        // macOS can ask for permission when an app reads the clipboard, so look only at the types first.
        let types = types ?? []
        let readable = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
        let imageType = types.first { readable.contains($0.rawValue) }
        // Finder also copies a file's name as text and a picture of its icon, so files come first.
        if types.contains(.fileURL) { return fileURLs.map { .file($0) } }
        guard let imageType else { return [] }

        // Browsers copy an image together with its address. Any other text is what the user wants to paste.
        let text = (string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty || Self.isWebAddress(text),
              let image = data(forType: imageType).flatMap({ CGImageSourceCreateWithData($0 as CFData, nil) })
        else { return [] }
        return [.image(image)]
    }

    private static func isWebAddress(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased()) && url.host() != nil
    }
}

import AppKit
import AsideCore
import SwiftUI
import UniformTypeIdentifiers

/// The pasted image above the input. It is always shown, so nobody sends an image by accident.
struct PastedImageView: View {
    let image: PastedImage
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            PastedImagePreview(image: image)
                .frame(maxWidth: .infinity, alignment: .leading)
            RemoveButton(label: "Remove the pasted image", action: onRemove)
        }
        .padding(EdgeInsets(top: 11, leading: 16, bottom: 0, trailing: 11))
    }
}

/// A small copy of a pasted image.
struct PastedImagePreview: View {
    let image: PastedImage

    var body: some View {
        let (width, height) = (CGFloat(image.thumbnail.width), CGFloat(image.thumbnail.height))
        let scale = min(120 / width, 48 / height, 1)
        Image(image.thumbnail, scale: 1, label: Text("Pasted image"))
            .resizable()
            .frame(width: width * scale, height: height * scale)
            .clipShape(.rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

extension NSPasteboard {
    /// The image to attach, or nil if the clipboard should be pasted as text.
    var imageSource: CGImageSource? {
        // macOS can ask for permission when an app reads the clipboard, so look only at the types first.
        let types = types ?? []
        let readable = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
        let imageType = types.first { readable.contains($0.rawValue) }
        guard types.contains(.fileURL) || imageType != nil else { return nil }

        let imageFiles: [ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        // Finder also copies the file's name as text, so look for an image file before text.
        if let file = readObjects(forClasses: [NSURL.self], options: imageFiles)?.first as? URL {
            return CGImageSourceCreateWithURL(file as CFURL, nil)
        }
        // For any other file, the image is only a picture of its icon.
        guard !types.contains(.fileURL), let imageType else { return nil }
        // Browsers copy an image together with its address. Any other text is what the user wants to paste.
        let text = (string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty || Self.isWebAddress(text) else { return nil }
        return data(forType: imageType).flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
    }

    private static func isWebAddress(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased()) && url.host() != nil
    }
}

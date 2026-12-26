import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image the user pasted, to ask about. It lives in memory only.
public final class PastedImage: Equatable {
    /// Claude's own limit for the longest side. It would scale down anything larger.
    private static let longestSide = 2576
    /// The strictest limit for one image is 5 MB as base64, which adds a third.
    private static let sizeLimit = 3_750_000

    let data: Data
    let mediaType: String
    /// A small copy for showing in the box, sharp on Retina screens.
    public let thumbnail: CGImage

    /// Returns nil when the image cannot be read. This is too slow for the main thread.
    init?(_ source: CGImageSource) {
        guard let image = Self.scale(source, to: Self.longestSide),
              let thumbnail = Self.scale(source, to: 240) else { return nil }
        self.thumbnail = thumbnail
        if let png = Self.encode(image, as: .png), png.count <= Self.sizeLimit {
            (data, mediaType) = (png, "image/png")
        } else if let jpeg = [0.8, 0.3].lazy.compactMap({ Self.encode(image, as: .jpeg, quality: $0) })
            .first(where: { $0.count <= Self.sizeLimit }) {
            (data, mediaType) = (jpeg, "image/jpeg")
        } else {
            return nil
        }
    }

    /// Each paste is its own image. Comparing the data would be slow while an answer is typed out.
    public static func == (a: PastedImage, b: PastedImage) -> Bool { a === b }

    /// Turns photos the right way up. Images that are already small enough keep their size.
    private static func scale(_ source: CGImageSource, to side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }

    private static func encode(_ image: CGImage, as type: UTType, quality: Double = 1) -> Data? {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}

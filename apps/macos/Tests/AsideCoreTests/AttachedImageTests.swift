import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import AsideCore

struct AttachedImageTests {
    /// A generated picture. Noise cannot be compressed, so it makes the largest possible files.
    static func source(width: Int, height: Int, isNoise: Bool = false) throws -> CGImageSource {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        if isNoise {
            arc4random_buf(context.data, width * height * 4)
        } else {
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let data = NSMutableData()
        let tiff = try #require(CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(tiff, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(tiff))
        return try #require(CGImageSourceCreateWithData(data, nil))
    }

    private func size(of image: AttachedImage) throws -> [Int] {
        let source = try #require(CGImageSourceCreateWithData(image.data as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return [decoded.width, decoded.height]
    }

    @Test func keepsSmallImagesAtTheirSize() throws {
        let image = try #require(AttachedImage(Self.source(width: 40, height: 20)))
        #expect(image.mediaType == "image/png")
        #expect(try size(of: image) == [40, 20])
        #expect(image.thumbnail.width == 40)
    }

    @Test func scalesDownLargeImages() throws {
        let image = try #require(AttachedImage(Self.source(width: 1000, height: 5152)))
        #expect(try size(of: image) == [500, 2576])
        #expect(image.thumbnail.height == 240)
    }

    @Test func usesJPEGWhenThePNGIsTooLarge() throws {
        let image = try #require(AttachedImage(Self.source(width: 2576, height: 2576, isNoise: true)))
        #expect(image.mediaType == "image/jpeg")
        #expect(image.data.base64EncodedString().count <= 5_000_000)
    }

    @Test func refusesDataThatIsNotAnImage() {
        #expect(CGImageSourceCreateWithData(Data("text".utf8) as CFData, nil).flatMap(AttachedImage.init) == nil)
    }

    @Test func sendsTheImageBeforeTheQuestion() throws {
        let attachment = try Attachment(.image(Self.source(width: 4, height: 4)))
        guard case .image(let image) = attachment.content else { throw Refusal("not an image") }
        #expect(ClaudeProcess.content("why?", with: []) as? String == "why?")
        #expect(ClaudeProcess.content("why?", with: [attachment]) as? NSArray == [
            ["type": "image", "source": [
                "type": "base64", "media_type": "image/png", "data": image.data.base64EncodedString(),
            ]],
            ["type": "text", "text": "why?"],
        ])
    }
}

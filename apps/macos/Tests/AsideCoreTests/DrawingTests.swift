import Foundation
import ImageIO
import Testing
@testable import AsideCore

struct DrawingTests {
    private static let square = "<rect width=\"100\" height=\"100\" fill=\"#ff0000\"/>"

    private func svg(_ content: String = square, root: String = "viewBox=\"0 0 200 100\"") -> String {
        "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" \(root)>\(content)</svg>"
    }

    private func image(_ svg: String) async throws -> CGImage {
        let png = try #require(await Drawing(svg: svg)?.png())
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The red, green, blue and alpha of one point, with 0, 0 at the top left and 1, 1 at the bottom right.
    private func colour(of image: CGImage, x: Double, y: Double) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let width = Double(image.width), height = Double(image.height)
        context.draw(image, in: CGRect(x: -x * width, y: (y - 1) * height, width: width, height: height))
        return pixel
    }

    @Test func rendersSharply() async throws {
        let image = try await image(svg())
        #expect(image.width == 1600 && image.height == 800)
        #expect(colour(of: image, x: 0.25, y: 0.5) == [255, 0, 0, 255])
        #expect(colour(of: image, x: 0.75, y: 0.5)[3] == 0)
    }

    @Test(arguments: [
        "width=\"200\" height=\"100\"",
        "width='100%' height='100%' viewBox='0,0,200,100'",
        "viewBox=\"0 0 200 100\" style=\"width: 90000px; height:90000px; stroke-width:2\"",
        "viewBox=\"0 0 2e8 1e8\"",
    ])
    func decidesTheSizeItself(root: String) async throws {
        let image = try await image(svg(root: root))
        #expect(image.width == 1600 && image.height == 800)
    }

    @Test(arguments: ["", "viewBox=\"0 0 0 0\"", "viewBox=\"0 0 -5 nan\"", "viewBox=\"0 0 inf 5\"", "viewBox=\"0 0 1e-310 1e-310\"", "viewBox=\"0 0 5\""])
    func needsASize(root: String) {
        #expect(Drawing(svg: svg(root: root)) == nil)
    }

    @Test func readsTheTitle() {
        #expect(Drawing.title(of: svg("<title>Cats &amp; dogs</title>")) == "Cats & dogs")
        #expect(Drawing.title(of: svg("<title id=\"t\">\n  Two\n</title>")) == "Two")
        #expect(Drawing.title(of: svg("<title></title>")) == nil)
        #expect(Drawing.title(of: svg()) == nil)
    }

    @Test func refusesTooMuchAndEntities() {
        #expect(Drawing(svg: svg(String(repeating: Self.square, count: 5000))) == nil)
        #expect(Drawing(svg: "<!DOCTYPE svg [<!ENTITY a \"b\">]>" + svg("<text>&a;</text>")) == nil)
    }

    /// Looking for the end of each of these would take minutes.
    @Test(.timeLimit(.minutes(1))) func readsManyOpenTagsQuickly() {
        #expect(Drawing(svg: String(repeating: "<svg ", count: 19_000)) == nil)
        #expect(Drawing.title(of: String(repeating: "<title ", count: 14_000)) == nil)
    }

    @Test func givesNothingForBrokenDrawings() async {
        #expect(await Drawing(svg: "<svg viewBox=\"0 0 9 9\"><rect width=\"5\"")?.png() == nil)
    }

    @Test func survivesDeepNesting() async {
        let count = 10_000
        let deep = String(repeating: "<g>", count: count) + String(repeating: "</g>", count: count)
        _ = await Drawing(svg: svg(deep))?.png()
    }

    /// Ten copies of ten copies and so on never end on macOS 27. macOS 26 stops by itself and gives a picture.
    @Test(.timeLimit(.minutes(1))) func endsEndlessWork() async throws {
        let levels = (1...9).map { level in
            "<g id=\"a\(level)\">" + String(repeating: "<use xlink:href=\"#a\(level - 1)\"/>", count: 10) + "</g>"
        }
        let bomb = "<defs><g id=\"a0\">\(Self.square)</g>\(levels.joined())</defs><use xlink:href=\"#a9\"/>"
        _ = await (try #require(Drawing(svg: svg(bomb)))).png()
    }

    @Test func loadsNothingFromFiles() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        try #require(await Drawing(svg: svg("<rect width=\"200\" height=\"100\" fill=\"#0000ff\"/>"))?.png()).write(to: file)
        let link = "<image xlink:href=\"\(file.absoluteString)\" href=\"\(file.absoluteString)\" width=\"200\" height=\"100\"/>"
        let image = try await image(svg(link))
        #expect(colour(of: image, x: 0.6, y: 0.3) != [0, 0, 255, 255])
    }

    @Test func loadsNothingFromTheNetwork() async throws {
        let server = try LocalServer()
        // Shows that the server would notice a request.
        _ = try? await URLSession.shared.data(from: server.url)
        let countBefore = server.requestCount
        #expect(countBefore > 0)
        let url = server.url.absoluteString
        _ = await Drawing(svg: svg("""
        <style>@import url("\(url)"); @font-face { font-family: x; src: url("\(url)"); } text { font-family: x; }</style>
        <image href="\(url)" xlink:href="\(url)" width="50" height="50"/><use href="\(url)#a" xlink:href="\(url)#a"/>
        <script href="\(url)"/><rect width="9" height="9" fill="url(\(url)#a)"/><text y="50">hi</text>
        """))?.png()
        #expect(server.requestCount == countBefore)
    }
}

/// Counts connections on this Mac and closes them.
private final class LocalServer {
    let url: URL
    private let descriptor: Int32
    private let lock = NSLock()
    private var count = 0
    var requestCount: Int { lock.withLock { count } }

    init() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isListening = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, size) == 0 && listen(descriptor, 5) == 0 && getsockname(descriptor, $0, &size) == 0
            }
        }
        try #require(isListening)
        self.descriptor = descriptor
        url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/a.png")!
        Thread.detachNewThread { [weak self] in
            while case let connection = accept(descriptor, nil, nil), connection >= 0 {
                self?.lock.withLock { self?.count += 1 }
                close(connection)
            }
        }
    }

    deinit { close(descriptor) }
}

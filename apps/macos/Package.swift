// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Aside",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Aside", dependencies: ["AsideCore"]),
        .target(name: "AsideCore", dependencies: ["LockCheck"]),
        .target(name: "LockCheck"),
        .testTarget(name: "AsideTests", dependencies: ["Aside"]),
        .testTarget(name: "AsideCoreTests", dependencies: ["AsideCore"]),
    ],
    swiftLanguageModes: [.v5]
)

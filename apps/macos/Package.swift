// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Dekka",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic: models, parsing, state derivation. No AppKit, fully testable.
        .target(name: "DekkaCore"),
        // The menu bar app: providers, HTTP server, actions.
        .executableTarget(name: "Dekka", dependencies: ["DekkaCore"]),
        // Renders the icons from DekatronArt: `swift run IconGen`.
        .executableTarget(name: "IconGen", dependencies: ["DekkaCore"]),
        .testTarget(name: "DekkaCoreTests", dependencies: ["DekkaCore"]),
    ],
    swiftLanguageModes: [.v5]
)

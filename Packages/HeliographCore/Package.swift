// swift-tools-version:6.0
// The protocol, the cryptography and the QR encoder of Heliograph, with no
// dependency on the interface. Everything here runs on any Apple platform,
// so the conformance tests run with `swift test` on a Mac as well.
import PackageDescription

let package = Package(
    name: "HeliographCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HeliographCore", targets: ["HeliographCore"]),
    ],
    targets: [
        .target(
            name: "HeliographCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "HeliographCoreTests",
            dependencies: ["HeliographCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ],
    swiftLanguageModes: [.v5]
)

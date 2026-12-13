// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "screen-snap",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "screen-snap", targets: ["ScreenSnap"])],
    targets: [
        .target(name: "ScreenSnapCore"),
        .executableTarget(name: "ScreenSnap", dependencies: ["ScreenSnapCore"],
                          resources: [.process("Resources")]),
        .testTarget(name: "ScreenSnapCoreTests", dependencies: ["ScreenSnapCore"]),
    ],
    swiftLanguageModes: [.v5]
)

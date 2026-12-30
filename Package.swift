// swift-tools-version:6.2
import PackageDescription

// Built into an app, signed and installed by build.sh. Needs macOS 26 for Liquid Glass.
let package = Package(
    name: "Ledge",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "Ledge", path: "Sources/Ledge"),
        .testTarget(name: "LedgeTests", dependencies: ["Ledge"], path: "Tests/LedgeTests"),
    ],
    swiftLanguageModes: [.v5]
)

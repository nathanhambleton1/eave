// swift-tools-version:6.2
import PackageDescription

// Built into an app, signed and installed by build.sh. Needs macOS 26 for Liquid Glass.
let package = Package(
    name: "Eave",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "Eave", path: "Sources/Eave"),
        .testTarget(name: "EaveTests", dependencies: ["Eave"], path: "Tests/EaveTests"),
    ],
    swiftLanguageModes: [.v5]
)

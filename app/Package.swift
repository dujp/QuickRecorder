// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuickRecorderRS",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "QuickRecorderRS", targets: ["QuickRecorderRS"]),
    ],
    targets: [
        .executableTarget(
            name: "QuickRecorderRS",
            path: "Sources/QuickRecorderRS"
        ),
        .testTarget(
            name: "QuickRecorderRSTests",
            dependencies: ["QuickRecorderRS"],
            path: "Tests/QuickRecorderRSTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)

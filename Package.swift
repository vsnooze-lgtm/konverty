// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Konverty",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Konverty",
            path: "Sources/Konverty"
        )
    ],
    swiftLanguageVersions: [.v5]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Typewriter",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Typewriter", path: "Sources/Typewriter")
    ]
)

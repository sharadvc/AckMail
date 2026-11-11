// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "AckMail",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "AckMail", path: "Sources/Boop")]
)

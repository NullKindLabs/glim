// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Glim", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "Glim"),
    .testTarget(name: "GlimTests", dependencies: ["Glim"])
])

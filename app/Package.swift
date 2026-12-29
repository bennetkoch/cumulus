// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Kontur",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "KonturCore", targets: ["KonturCore"]), .executable(name: "Kontur", targets: ["Kontur"]),
    ],
    targets: [
        .target(name: "KonturCore"),
        .executableTarget(name: "Kontur", dependencies: ["KonturCore"]),
        .testTarget(name: "KonturCoreTests", dependencies: ["KonturCore"]),
    ],
    swiftLanguageModes: [.v6]
)

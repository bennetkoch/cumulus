// swift-tools-version: 6.2
// Test-only Linux package, staged by check.py. Never link it into the apps.
import PackageDescription

let package = Package(
    name: "CumulusChecks",
    dependencies: [.package(path: "../swift-crypto")],
    targets: [
        .target(name: "KonturCore", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
        .testTarget(name: "KonturCoreTests", dependencies: [
            "KonturCore", .product(name: "Crypto", package: "swift-crypto"),
        ]),
        .executableTarget(name: "SampleMCP", dependencies: ["KonturCore"]),
        .executableTarget(name: "BackupProbe", dependencies: ["KonturCore"]),
    ],
    swiftLanguageModes: [.v6]
)

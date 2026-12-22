// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TeamViewer-IDC-macOS",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "IDCChecks", targets: ["IDCChecks"]),
        .library(name: "IDCUI", targets: ["IDCUI"]),
        .executable(name: "IDCPreview", targets: ["IDCPreview"]),
    ],
    targets: [
        .target(name: "IDCChecks"),
        .target(name: "IDCUI", dependencies: ["IDCChecks"]),
        .executableTarget(name: "IDCPreview", dependencies: ["IDCChecks", "IDCUI"]),
        .testTarget(name: "IDCChecksTests", dependencies: ["IDCChecks"]),
    ]
)

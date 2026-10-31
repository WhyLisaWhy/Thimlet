// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "PersonalBoost", platforms: [.macOS(.v14)],
    products: [.executable(name: "PersonalBoost", targets: ["PersonalBoost"])],
    targets: [
        .target(name: "PersonalBoostCore"),
        .executableTarget(name: "PersonalBoost", dependencies: ["PersonalBoostCore"])
    ], swiftLanguageModes: [.v5]
)

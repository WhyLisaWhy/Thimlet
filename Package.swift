// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Thimlet", platforms: [.macOS(.v14)],
    products: [.executable(name: "Thimlet", targets: ["Thimlet"])],
    targets: [
        .target(name: "ThimletCore"),
        .executableTarget(name: "Thimlet", dependencies: ["ThimletCore", "Sparkle"],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .binaryTarget(name: "Sparkle", url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
                      checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a")
    ], swiftLanguageModes: [.v5]
)

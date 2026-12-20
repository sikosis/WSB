// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WSB",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "wsb", targets: ["WSB"]),
        .executable(name: "WSBApp", targets: ["WSBApp"])
    ],
    targets: [
        .target(name: "WSBCore"),
        .executableTarget(name: "WSB", dependencies: ["WSBCore"], resources: [.copy("VERSION")]),
        .executableTarget(name: "WSBApp", dependencies: ["WSBCore"]),
        .testTarget(name: "WSBCoreTests", dependencies: ["WSBCore"])
    ]
)

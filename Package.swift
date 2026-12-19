// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "tinycast-ezdict",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(name: "ezdict", targets: ["ezdict"]),
        .library(name: "TinycastProtocol", targets: ["TinycastProtocol"]),
        .library(name: "EzdictCore", targets: ["EzdictCore"]),
    ],
    targets: [
        .target(
            name: "TinycastProtocol",
            path: "Sources/TinycastProtocol"
        ),
        .target(
            name: "EzdictCore",
            dependencies: ["TinycastProtocol"],
            path: "Sources/EzdictCore"
        ),
        .executableTarget(
            name: "ezdict",
            dependencies: ["EzdictCore", "TinycastProtocol"],
            path: "Sources/ezdict"
        ),
        .testTarget(
            name: "EzdictCoreTests",
            dependencies: ["EzdictCore", "TinycastProtocol"],
            path: "Tests/EzdictCoreTests"
        ),
    ]
)

// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Zstd",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "Zstd", targets: ["Zstd"]),
    ],
    targets: [
        .target(name: "Zstd"),
        .testTarget(
            name: "ZstdTests",
            dependencies: ["Zstd"],
            resources: [
                .copy("Conformance"),
            ]
        ),
    ]
)

// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Deflate",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "Deflate", targets: ["Deflate"]),
    ],
    targets: [
        .target(name: "Deflate"),
        .testTarget(
            name: "DeflateTests",
            dependencies: ["Deflate"],
            path: "Tests",
            resources: [.copy("Fixtures")]
        ),
    ]
)

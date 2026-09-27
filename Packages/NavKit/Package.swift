// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NavKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "NavKit", targets: ["NavKit"])
    ],
    targets: [
        .target(name: "NavKit"),
        .testTarget(name: "NavKitTests", dependencies: ["NavKit"])
    ]
)

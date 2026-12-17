// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BikeKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "BikeKit", targets: ["BikeKit"])
    ],
    dependencies: [
        .package(path: "../BikeProtocol")
    ],
    targets: [
        .target(name: "BikeKit", dependencies: ["BikeProtocol"]),
        .testTarget(name: "BikeKitTests", dependencies: ["BikeKit", "BikeProtocol"])
    ]
)

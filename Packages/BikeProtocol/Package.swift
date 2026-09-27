// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BikeProtocol",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "BikeProtocol", targets: ["BikeProtocol"])
    ],
    targets: [
        .target(name: "BikeProtocol"),
        .testTarget(name: "BikeProtocolTests", dependencies: ["BikeProtocol"])
    ]
)

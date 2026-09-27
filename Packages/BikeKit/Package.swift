// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BikeKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "BikeKit", targets: ["BikeKit"])
    ],
    targets: [
        .target(name: "BikeKit"),
        .testTarget(name: "BikeKitTests", dependencies: ["BikeKit"])
    ]
)

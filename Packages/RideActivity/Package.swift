// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RideActivity",
    platforms: [.iOS(.v26), .watchOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "RideActivity", targets: ["RideActivity"])
    ],
    targets: [
        .target(name: "RideActivity"),
        .testTarget(name: "RideActivityTests", dependencies: ["RideActivity"])
    ]
)

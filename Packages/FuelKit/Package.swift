// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FuelKit",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "FuelKit", targets: ["FuelKit"])
    ],
    targets: [
        .target(name: "FuelKit"),
        .testTarget(name: "FuelKitTests", dependencies: ["FuelKit"])
    ]
)

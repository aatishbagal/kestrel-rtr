// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WatchLink",
    platforms: [.iOS(.v26), .watchOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "WatchLink", targets: ["WatchLink"])
    ],
    dependencies: [
        .package(path: "../RideActivity")
    ],
    targets: [
        .target(name: "WatchLink", dependencies: ["RideActivity"]),
        .testTarget(name: "WatchLinkTests", dependencies: ["WatchLink"])
    ]
)

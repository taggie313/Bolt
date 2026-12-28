// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Bolt",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "GodoxKit", targets: ["GodoxKit"]),
        .executable(name: "boltctl", targets: ["boltctl"]),
        .executable(name: "BoltApp", targets: ["BoltApp"]),
    ],
    targets: [
        .target(name: "GodoxKit"),
        .executableTarget(name: "boltctl", dependencies: ["GodoxKit"]),
        .executableTarget(name: "BoltApp", dependencies: ["GodoxKit"]),
        .testTarget(name: "BoltAppTests", dependencies: ["BoltApp", "GodoxKit"]),
        .testTarget(name: "GodoxKitTests", dependencies: ["GodoxKit"]),
    ]
)

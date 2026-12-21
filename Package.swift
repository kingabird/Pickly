// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Pickly",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Pickly", targets: ["Pickly"])
    ],
    targets: [
        .executableTarget(name: "Pickly"),
        .testTarget(name: "PicklyTests", dependencies: ["Pickly"])
    ]
)

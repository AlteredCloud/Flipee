// swift-tools-version:5.9
// Only for testing the price logic without a Mac. The app itself is built from project.yml.
import PackageDescription

let package = Package(
    name: "Core",
    targets: [
        .target(name: "Core", path: "Core"),
        .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests/CoreTests"),
    ]
)

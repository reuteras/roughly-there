// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "RoughlyThereCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "RoughlyThereCore", targets: ["RoughlyThereCore"])],
    targets: [
        .target(name: "RoughlyThereCore", resources: [.process("Resources")]),
        .testTarget(name: "RoughlyThereCoreTests", dependencies: ["RoughlyThereCore"])
    ]
)

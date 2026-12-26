// swift-tools-version:5.9
// Tube Timer's rules, schedule and timer engine. Shared by the iPhone app; tests run on macOS and Linux.
import PackageDescription

let package = Package(
    name: "TubeTimerCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "TubeTimerCore", targets: ["TubeTimerCore"])],
    targets: [
        .target(name: "TubeTimerCore"),
        .testTarget(name: "TubeTimerCoreTests", dependencies: ["TubeTimerCore"]),
    ]
)

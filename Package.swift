// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PkgDrop",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "PkgDropCore"),
        .target(name: "PkgDropUI", dependencies: ["PkgDropCore"]),
        .executableTarget(name: "PkgDrop", dependencies: ["PkgDropUI"]),
        .testTarget(name: "PkgDropCoreTests", dependencies: ["PkgDropCore"]),
        .testTarget(name: "PkgDropUITests", dependencies: ["PkgDropUI", "PkgDropCore"]),
    ]
)

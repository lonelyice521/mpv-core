// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MPVCore",
    platforms: [.macOS(.v12), .iOS(.v15), .tvOS(.v15)],
    products: [
        .library(name: "MPVCore", targets: ["MPVCore"]),
        .executable(name: "mpv-smoke", targets: ["mpv-smoke"]),
    ],
    targets: [
        .target(
            name: "MPVCore",
            dependencies: ["mpv"],
            path: "Sources/MPVCore"
        ),
        .executableTarget(
            name: "mpv-smoke",
            dependencies: ["MPVCore"],
            path: "Sources/mpv-smoke"
        ),
        .binaryTarget(
            name: "mpv",
            path: "../../dist/mpv-core.xcframework"
        ),
    ]
)
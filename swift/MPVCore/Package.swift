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
        .executableTarget(
            name: "mpv-pgs-test",
            dependencies: ["MPVCore"],
            path: "Sources/mpv-pgs-test"
        ),
        .executableTarget(
            name: "mpv-window-test",
            dependencies: ["MPVCore"],
            path: "Sources/mpv-window-test",
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("QuartzCore"), .linkedFramework("Metal")]
        ),
        .testTarget(
            name: "MPVCoreTests",
            dependencies: ["MPVCore"],
            path: "Tests/MPVCoreTests"
        ),
        .binaryTarget(
            name: "mpv",
            path: "../../dist/mpv-core.xcframework"
        ),
    ]
)
// 测试宿主配置（iOS/tvOS 真机测试需要）
// 由于 xcframework 无模拟器 slice，真机测试需要宿主 app
// 这里用 build-for-testing + 手动部署的方式

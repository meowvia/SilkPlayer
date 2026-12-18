// swift-tools-version: 6.0
import PackageDescription
import Foundation

let package = Package(
    name: "SilkPlayer",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SilkPlayer", targets: ["SilkPlayer"])
    ],
    dependencies: [],
    targets: [
        .binaryTarget(
            name: "Libavcodec",
            path: "Packages/Libavcodec.xcframework"
        ),
        .binaryTarget(
            name: "Libavformat",
            path: "Packages/Libavformat.xcframework"
        ),
        .binaryTarget(
            name: "Libavutil",
            path: "Packages/Libavutil.xcframework"
        ),
        .binaryTarget(
            name: "Libswresample",
            path: "Packages/Libswresample.xcframework"
        ),
        .binaryTarget(
            name: "Libswscale",
            path: "Packages/Libswscale.xcframework"
        ),
        .binaryTarget(
            name: "Libfribidi",
            path: "Packages/Libfribidi.xcframework"
        ),
        .binaryTarget(
            name: "Libass",
            path: "Packages/Libass.xcframework"
        ),
        (ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true"
            && FileManager.default.fileExists(atPath: "Packages/SilkCoreKit.xcframework"))
            ? .binaryTarget(
                name: "SilkCoreKit",
                path: "Packages/SilkCoreKit.xcframework"
            )
            : .target(
                name: "SilkCoreKit",
                path: "Sources/SilkCoreKitMock",
                swiftSettings: [
                    .swiftLanguageMode(.v6)
                ]
            ),
        .executableTarget(
            name: "SilkPlayer",
            dependencies: (ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true"
                && FileManager.default.fileExists(atPath: "Packages/SilkCoreKit.xcframework"))
                ? [
                    "Libavcodec",
                    "Libavformat",
                    "Libavutil",
                    "Libswresample",
                    "Libswscale",
                    "Libfribidi",
                    "Libass",
                    "SilkCoreKit"
                ]
                : [
                    "SilkCoreKit"
                ],
            path: "Sources/SilkPlayer",
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("Metal"),
                .linkedFramework("MetalFX"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Cocoa"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("Security"),
                .linkedFramework("IOKit"),
                .linkedFramework("NetFS"),
                .linkedFramework("Network"),
                .linkedLibrary("sqlite3"),
                .linkedLibrary("z"),
                .linkedLibrary("bz2"),
                .linkedLibrary("iconv")
            ]
        ),
        .testTarget(
            name: "SilkPlayerTests",
            dependencies: ["SilkPlayer", "SilkCoreKit"],
            path: "Tests/SilkPlayerTests",
            swiftSettings: (ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != "true"
                && FileManager.default.fileExists(atPath: "Packages/SilkCoreKit.xcframework"))
                ? [
                    .swiftLanguageMode(.v6)
                ]
                : [
                    .swiftLanguageMode(.v6),
                    .define("GITHUB_ACTIONS")
                ]
        )
    ]
)

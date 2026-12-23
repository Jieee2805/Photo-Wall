// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YohakuAppleEngine",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(name: "YohakuEngine", targets: ["YohakuEngine"]),
        .library(name: "YohakuCoreBridge", targets: ["YohakuCoreBridge"]),
        .library(name: "YohakuDesignSystem", targets: ["YohakuDesignSystem"]),
        .executable(name: "yohaku-engine", targets: ["YohakuEngineCLI"]),
    ],
    targets: [
        .target(
            name: "YohakuEngine",
            path: "Sources/YohakuEngine",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreText"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("ImageIO"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("SceneKit"),
                .linkedFramework("Photos"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .executableTarget(
            name: "YohakuEngineCLI",
            dependencies: ["YohakuEngine"],
            path: "Sources/YohakuEngineCLI",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "YohakuCoreBridge",
            dependencies: ["YohakuEngine"],
            path: "Sources/YohakuCoreBridge",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ],
            linkerSettings: [
                .linkedFramework("JavaScriptCore"),
                .linkedFramework("CoreText"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedLibrary("z"),
            ]
        ),
        .target(
            name: "YohakuDesignSystem",
            path: "Sources/YohakuDesignSystem",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
            ]
        ),
        .testTarget(
            name: "YohakuCoreBridgeTests",
            dependencies: ["YohakuCoreBridge", "YohakuEngine"],
            path: "Tests/YohakuCoreBridgeTests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)

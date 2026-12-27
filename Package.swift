// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Holdpad",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HoldpadCore",
            targets: ["HoldpadCore"]
        ),
        .executable(
            name: "Holdpad",
            targets: ["Holdpad"]
        )
    ],
    targets: [
        .target(
            name: "HoldpadCore",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "Holdpad",
            dependencies: ["HoldpadCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "HoldpadCoreTests",
            dependencies: ["HoldpadCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)

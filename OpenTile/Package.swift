// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OpenTile",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "OpenTile", targets: ["OpenTile"]),
        .library(name: "TileCore", targets: ["TileCore"]),
    ],
    targets: [
        // Pure Swift layout engine + configuration model. No AppKit, fully unit tested.
        .target(name: "TileCore"),
        // The macOS menu-bar app: Accessibility, hotkeys, overlays, settings UI.
        .executableTarget(
            name: "OpenTile",
            dependencies: ["TileCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(name: "TileCoreTests", dependencies: ["TileCore"]),
    ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XFinder",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "XFinder",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "XFinderTests",
            dependencies: ["XFinder"],
            path: "Tests"
        )
    ]
)

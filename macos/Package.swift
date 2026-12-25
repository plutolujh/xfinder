// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XFinder",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", from: "1.2.0"),
    ],
    targets: [
        .executableTarget(
            name: "XFinder",
            dependencies: [
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVKit"),
                .linkedFramework("PDFKit"),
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

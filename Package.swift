// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Folio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "FolioCore", targets: ["FolioCore"]),
        .executable(name: "FolioApp", targets: ["FolioApp"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "FolioCore",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "FolioApp",
            dependencies: ["FolioCore"],
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "FolioCoreTests",
            dependencies: ["FolioCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)

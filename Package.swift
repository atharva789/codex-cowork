// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "CodexCowork",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CoworkCore",
            targets: ["CoworkCore"]
        ),
        .executable(
            name: "CoworkDesktop",
            targets: ["CoworkDesktop"]
        ),
        .executable(
            name: "CoworkImportCLI",
            targets: ["CoworkImportCLI"]
        ),
    ],
    targets: [
        .target(
            name: "CoworkCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .executableTarget(
            name: "CoworkDesktop",
            dependencies: ["CoworkCore"]
        ),
        .executableTarget(
            name: "CoworkImportCLI",
            dependencies: ["CoworkCore"]
        ),
        .testTarget(
            name: "CoworkCoreTests",
            dependencies: ["CoworkCore"]
        ),
    ]
)

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AssistantDemo",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
    ],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "AssistantDemo",
            dependencies: [
                .product(name: "AssistantKit", package: "AssistantKit"),
                .product(name: "AssistantUI", package: "AssistantKit"),
            ]
        ),
    ]
)

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AssistantDemo",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "AssistantDemoShared",
            targets: ["AssistantDemoShared"]
        ),
        .executable(
            name: "AssistantDemo",
            targets: ["AssistantDemo"]
        ),
    ],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .target(
            name: "AssistantDemoShared",
            dependencies: [
                .product(name: "AssistantKit", package: "AssistantKit"),
                .product(name: "AssistantUI", package: "AssistantKit"),
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .executableTarget(
            name: "AssistantDemo",
            dependencies: [
                "AssistantDemoShared",
                .product(name: "AssistantKit", package: "AssistantKit"),
                .product(name: "AssistantUI", package: "AssistantKit"),
            ]
        ),
    ]
)

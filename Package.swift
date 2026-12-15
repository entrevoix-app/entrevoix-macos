// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Entrevoix",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(
            name: "Entrevoix",
            targets: ["Entrevoix"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/entrevoix-app/entrevoix-core.git",
            exact: "0.1.0"
        ),
        .package(
            url: "https://github.com/sindresorhus/KeyboardShortcuts.git",
            exact: "1.10.0"
        ),
        .package(
            url: "https://github.com/sparkle-project/Sparkle",
            exact: "2.9.5"
        )
    ],
    targets: [
        .executableTarget(
            name: "Entrevoix",
            dependencies: [
                .product(name: "EntrevoixKit", package: "entrevoix-core"),
                .product(name: "EntrevoixAppleKit", package: "entrevoix-core"),
                .product(name: "EntrevoixFFI", package: "entrevoix-core"),
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
                .product(name: "Sparkle", package: "Sparkle")
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "EntrevoixTests",
            dependencies: [
                "Entrevoix",
                .product(name: "EntrevoixKit", package: "entrevoix-core"),
                .product(name: "EntrevoixAppleKit", package: "entrevoix-core"),
                .product(name: "EntrevoixFFI", package: "entrevoix-core")
            ]
        )
    ]
)

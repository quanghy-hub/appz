// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TranslatZ",
    platforms: [
        .macOS("14.4")
    ],
    dependencies: [
        .package(path: "../shared/AppzKit")
    ],
    targets: [
        .target(
            name: "TranslatZCore",
            path: "Sources/TranslatZCore"
        ),
        .executableTarget(
            name: "TranslatZ",
            dependencies: [
                "TranslatZCore",
                .product(name: "AppzPermissions", package: "AppzKit"),
                .product(name: "AppzFoundation", package: "AppzKit"),
                .product(name: "AppzUI", package: "AppzKit"),
                .product(name: "AppzHotKey", package: "AppzKit"),
                .product(name: "AppzHub", package: "AppzKit"),
                .product(name: "AppzClipboard", package: "AppzKit"),
                .product(name: "AppzTranslation", package: "AppzKit")
            ],
            exclude: [
                "Info.plist"
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "TranslatZTests",
            dependencies: [
                "TranslatZ",
                .product(name: "AppzPermissions", package: "AppzKit")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)

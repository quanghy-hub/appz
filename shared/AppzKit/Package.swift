// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AppzKit",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AppzPermissions",
            type: .static,
            targets: ["AppzPermissions"]
        ),
        .library(
            name: "AppzFoundation",
            type: .static,
            targets: ["AppzFoundation"]
        ),
        .library(
            name: "AppzUI",
            type: .static,
            targets: ["AppzUI"]
        ),
        .library(
            name: "AppzHotKey",
            type: .static,
            targets: ["AppzHotKey"]
        ),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "AppzFoundation",
            dependencies: []
        ),
        .target(
            name: "AppzPermissions",
            dependencies: ["AppzFoundation", "AppzUI"]
        ),
        .target(
            name: "AppzUI",
            dependencies: ["AppzFoundation"]
        ),
        .target(
            name: "AppzHotKey",
            dependencies: ["AppzFoundation", "AppzUI"]
        ),
        .testTarget(
            name: "AppzFoundationTests",
            dependencies: ["AppzFoundation"]
        ),
        .testTarget(
            name: "AppzPermissionsTests",
            dependencies: ["AppzPermissions", "AppzFoundation"]
        ),
        .testTarget(
            name: "AppzUITests",
            dependencies: ["AppzUI", "AppzFoundation"]
        ),
        .testTarget(
            name: "AppzHotKeyTests",
            dependencies: ["AppzHotKey", "AppzFoundation"]
        ),
    ],
    swiftLanguageModes: [.v6]
)

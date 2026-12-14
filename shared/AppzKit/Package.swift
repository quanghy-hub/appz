// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AppzKit",
    platforms: [
        .macOS("14.4")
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
        .library(
            name: "AppzHub",
            type: .static,
            targets: ["AppzHub"]
        ),
        .library(
            name: "AppzClipboard",
            type: .static,
            targets: ["AppzClipboard"]
        ),
        .library(
            name: "AppzPasteboard",
            type: .static,
            targets: ["AppzPasteboard"]
        ),
        .library(
            name: "AppzTranslation",
            type: .static,
            targets: ["AppzTranslation"]
        ),
        .library(
            name: "AppzKitTestSupport",
            type: .static,
            targets: ["AppzKitTestSupport"]
        )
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
            dependencies: []
        ),
        .target(
            name: "AppzHotKey",
            dependencies: ["AppzUI"]
        ),
        .target(
            name: "AppzHub",
            dependencies: ["AppzUI", "AppzFoundation"]
        ),
        .target(
            name: "AppzClipboard",
            dependencies: []
        ),
        .target(
            name: "AppzPasteboard",
            dependencies: []
        ),
        .target(
            name: "AppzTranslation",
            dependencies: ["AppzFoundation"]
        ),
        .target(
            name: "AppzKitTestSupport",
            dependencies: ["AppzTranslation"]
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
        .testTarget(
            name: "AppzHubTests",
            dependencies: ["AppzHub"]
        ),
        .testTarget(
            name: "AppzPasteboardTests",
            dependencies: ["AppzPasteboard"]
        ),
        .testTarget(
            name: "AppzTranslationTests",
            dependencies: ["AppzTranslation", "AppzFoundation", "AppzKitTestSupport"]
        ),
        .testTarget(
            name: "AppzClipboardTests",
            dependencies: ["AppzClipboard"]
        )
    ],
    swiftLanguageModes: [.v6]
)

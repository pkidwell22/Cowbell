// swift-tools-version:6.0
// Cowbell — a macOS menu bar app + MCP server that rings a cowbell
// when an agent finishes a long-horizon task.
//
// "I gotta have more cowbell!" 🐮🔔

import PackageDescription

let package = Package(
    name: "Cowbell",
    platforms: [
        .macOS("14.0"),
    ],
    products: [
        // The MCP server (stdio). Agents call its tools to ring the bell.
        .executable(name: "cowbell", targets: ["cowbell"]),
        // The menu bar app. Runs persistently and listens for rings.
        .executable(name: "CowbellApp", targets: ["CowbellApp"]),
        // Shared constants + ring-event model.
        .library(name: "CowbellCore", targets: ["CowbellCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.11.0"),
    ],
    targets: [
        // Shared library: notification name, RingEvent payload, helpers.
        .target(
            name: "CowbellCore",
            path: "Sources/CowbellCore"
        ),

        // MCP server (stdio transport).
        // Exposes `ring_cowbell` and `test_cowbell` tools.
        // Posts a distributed notification that the menu bar app observes.
        .executableTarget(
            name: "cowbell",
            dependencies: [
                "CowbellCore",
                .product(name: "MCP", package: "swift-sdk"),
            ],
            path: "Sources/cowbell"
        ),

        // macOS menu bar app (SwiftUI MenuBarExtra).
        // Listens for distributed notifications, plays a cowbell sound,
        // shows a system notification, and keeps a history of recent rings.
        .executableTarget(
            name: "CowbellApp",
            dependencies: [
                "CowbellCore",
            ],
            path: "Sources/CowbellApp"
        ),
    ]
)
// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Dos2Achievements",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "Dos2PatchCore", targets: ["Dos2PatchCore"]),
        .executable(name: "Dos2AchievementsApp", targets: ["Dos2AchievementsApp"]),
    ],
    targets: [
        .target(name: "Dos2PatchCore"),
        .executableTarget(
            name: "Dos2AchievementsApp",
            dependencies: ["Dos2PatchCore"]
        ),
        .testTarget(
            name: "Dos2PatchCoreTests",
            dependencies: ["Dos2PatchCore"]
        ),
    ]
)

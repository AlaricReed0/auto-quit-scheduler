// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AutoQuitScheduler",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "AutoQuitCore",
            targets: ["AutoQuitCore"]
        ),
        .executable(
            name: "AutoQuit",
            targets: ["AutoQuit"]
        )
    ],
    targets: [
        .target(
            name: "AutoQuitCore",
            path: "Sources/AutoQuitCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "AutoQuit",
            dependencies: ["AutoQuitCore"],
            path: "Sources/AutoQuit",
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "AutoQuitTestRunner",
            dependencies: ["AutoQuitCore"],
            path: "Sources/AutoQuitTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)

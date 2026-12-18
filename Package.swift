// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "OrcaNeedsYou",
    defaultLocalization: "en",
    platforms: [.macOS("26")],
    dependencies: [
        // Pin the newest DragonKit tag (CONFORMANCE §R10). Direct-download app, so it links
        // both DragonKit and DragonKitUpdates (Sparkle).
        .package(url: "https://github.com/teddychan/dragon-kit", from: "4.6.0"),
    ],
    targets: [
        // Pure logic: the Orca source, the Needs-you store, the notifier's decisions and the
        // opener's plan. No AppKit, so every behaviour is tested headless through one seam.
        .target(name: "NeedsYouCore"),
        .executableTarget(
            name: "OrcaNeedsYou",
            dependencies: [
                "NeedsYouCore",
                .product(name: "DragonKit", package: "dragon-kit"),
                .product(name: "DragonKitUpdates", package: "dragon-kit"),
            ],
            resources: [.process("Resources")],
            // The packaged app carries Sparkle.framework in Contents/Frameworks.
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../Frameworks"])
            ]
        ),
        .testTarget(
            name: "NeedsYouCoreTests",
            dependencies: ["NeedsYouCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)

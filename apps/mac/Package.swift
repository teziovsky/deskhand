// swift-tools-version: 6.2
import PackageDescription

/// Approachable Concurrency: `nonisolated async` runs on the caller's actor; isolated conformances are inferred.
let approachableConcurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]
/// App-layer modules run on the main actor unless a declaration says otherwise.
let mainActorByDefault: [SwiftSetting] = approachableConcurrency + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Deskhand",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Deskhand", targets: ["Deskhand"]),
    ],
    dependencies: [
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", exact: "0.63.3"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .target(
            name: "DeskhandCore",
            swiftSettings: approachableConcurrency,
            plugins: [.plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")]
        ),
        .target(name: "HIDShim"),
        .target(
            name: "DeskhandApp",
            dependencies: ["DeskhandCore", "HIDShim", .product(name: "Sparkle", package: "Sparkle")],
            resources: [.process("Resources")],
            swiftSettings: mainActorByDefault,
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ApplicationServices"),
            ],
            plugins: [.plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")]
        ),
        .executableTarget(
            name: "Deskhand",
            dependencies: ["DeskhandApp"],
            swiftSettings: mainActorByDefault,
            // Sparkle.framework travels in Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "DeskhandCoreTests",
            dependencies: ["DeskhandCore"],
            swiftSettings: approachableConcurrency
        ),
        .testTarget(
            name: "DeskhandTests",
            dependencies: ["DeskhandApp"],
            // Not main-actor by default: XCTestCase initializers are nonisolated. Suites opt in with @MainActor.
            swiftSettings: approachableConcurrency
        ),
    ],
    swiftLanguageModes: [.v6]
)

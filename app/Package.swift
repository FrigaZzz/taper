// swift-tools-version: 5.10
import PackageDescription

let strictConcurrency: [SwiftSetting] = [
    .enableUpcomingFeature("StrictConcurrency")
]

let package = Package(
    name: "Taper",
    platforms: [
        .macOS("14.2") // Core Audio Process Taps floor; keep in sync with Info.plist LSMinimumSystemVersion
    ],
    products: [
        .library(name: "TaperDomain", targets: ["TaperDomain"]),
        .library(name: "TaperHAL", targets: ["TaperHAL"]),
        .library(name: "TaperComposition", targets: ["TaperComposition"]),
        .executable(name: "TaperApp", targets: ["TaperApp"]),
        .executable(name: "taper-probe", targets: ["TaperProbe"]),
        .executable(name: "taper-tone-gen", targets: ["TaperToneGen"]),
        .executable(name: "taper-mcp", targets: ["TaperDevMCP"])
    ],
    targets: [
        // 1. Pure C11 real-time DSP kernel (zero allocations, zero locks)
        .target(
            name: "CTaperDSP",
            publicHeadersPath: "include"
        ),

        // 2. Pure Swift domain core (ZERO CoreAudio, AudioToolbox, AppKit, SwiftUI, or IOKit imports)
        .target(
            name: "TaperDomain",
            swiftSettings: strictConcurrency
        ),

        // 3. Plain-text ~/.config/taper/config.json persistence & live watcher
        .target(
            name: "TaperPersistence",
            dependencies: ["TaperDomain"],
            swiftSettings: strictConcurrency
        ),

        // 4. Core Audio Process Taps HAL adapter (only production Swift target importing CoreAudio)
        .target(
            name: "TaperHAL",
            dependencies: ["TaperDomain", "CTaperDSP"],
            swiftSettings: strictConcurrency,
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AppKit")
            ]
        ),

        // 5. Isolated Opt-In Hardware Lab (Apple Silicon IMU + Lid Angle, OFF by default)
        .target(
            name: "TaperLab",
            dependencies: ["TaperDomain"],
            swiftSettings: strictConcurrency,
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),

        // 6. Composition Root & @MainActor MixerStore coordinator
        .target(
            name: "TaperComposition",
            dependencies: ["TaperDomain", "TaperPersistence", "TaperHAL", "TaperLab"],
            swiftSettings: strictConcurrency
        ),

        // 7. Thin SwiftUI + AppKit Menu Bar application (ZERO CoreAudio imports)
        .executableTarget(
            name: "TaperApp",
            dependencies: ["TaperDomain", "TaperComposition"],
            swiftSettings: strictConcurrency,
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon")
            ]
        ),

        // 8. Dev CLI diagnostics probe (never bundled into Taper.app)
        .executableTarget(
            name: "TaperProbe",
            dependencies: ["TaperDomain", "TaperHAL", "TaperLab", "TaperComposition"],
            swiftSettings: strictConcurrency
        ),

        // 9. Standalone separate-PID sine tone emitter for autonomous audio testing
        .executableTarget(
            name: "TaperToneGen",
            swiftSettings: strictConcurrency,
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio")
            ]
        ),

        // 10. Zero-dependency stdio JSON-RPC 2.0 MCP server for autonomous OS/audio/sensor debugging
        .executableTarget(
            name: "TaperDevMCP",
            dependencies: ["TaperDomain", "TaperHAL", "TaperLab", "TaperPersistence", "TaperComposition"],
            swiftSettings: strictConcurrency,
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),

        // Test Suites
        .testTarget(
            name: "CTaperDSPTests",
            dependencies: ["CTaperDSP"]
        ),
        .testTarget(
            name: "TaperDomainTests",
            dependencies: ["TaperDomain", "TaperPersistence", "TaperLab"],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "TaperCompositionTests",
            dependencies: ["TaperComposition", "TaperDomain", "TaperPersistence"],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "TaperAppTests",
            dependencies: ["TaperApp"],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "TaperDevMCPTests",
            dependencies: ["TaperDomain", "TaperLab", "TaperPersistence"],
            swiftSettings: strictConcurrency
        )
    ]
)

// swift-tools-version: 6.2
// Restructure (phase 2, PigTV docs/specs/restructure-plan.md): the app's code, moved in unchanged. One library target
// (the coarse first cut); the end-state targets (PigAPI, PigCore, PigUI, Feature*) are extracted in phase 4.
// Sources/PigShared (TopShelfSnapshot.swift) is compiled into PigKit here and into the Top Shelf extension by the
// Xcode project, as Shared/ was before the move.
import PackageDescription

// The app target's settings before the move: Swift 6, MainActor by default, approachable concurrency
// (SWIFT_APPROACHABLE_CONCURRENCY), member import visibility.
let settings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "PigKit",
    platforms: [.iOS("26.5"), .tvOS("26.5")],
    products: [
        // Dynamic: the app and its hosted unit tests share one copy (a static copy in each would duplicate state).
        .library(name: "PigKit", type: .dynamic, targets: ["PigKit"]),
    ],
    targets: [
        .target(
            name: "PigKit",
            path: "Sources",
            sources: ["PigShared", "PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "SearchCore", "PigState", "PlayerUI", "SportUI", "RecordingsUI", "GuideUI", "SearchUI", "SettingsUI", "PigKit"],
            swiftSettings: settings,
            // PigTVApp loads AVKit on tvOS (see PigTVApp.init); the app target links it too.
            linkerSettings: [.linkedFramework("AVKit", .when(platforms: [.tvOS]))]
        ),
    ],
    swiftLanguageModes: [.v6]
)

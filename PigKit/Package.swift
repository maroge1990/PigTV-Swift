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

// The split by area, lowest first: each area uses only areas above it in this list. A change in one area can only reach
// the areas that use it, which is what the area test runs rely on.
let areas: [(name: String, uses: [String])] = [
    ("PigShared", []),
    ("PigBase", ["PigShared"]),
    ("SportCore", ["PigBase"]),
    ("RecordingsCore", ["PigShared", "PigBase", "SportCore"]),
    ("PlayerCore", ["PigBase", "SportCore"]),
    ("GuideCore", ["PigBase", "SportCore", "RecordingsCore"]),
    ("SearchCore", ["PigBase", "SportCore", "GuideCore"]),
    ("PigState", ["PigShared", "PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "SearchCore"]),
    ("PlayerUI", ["PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "PigState"]),
    ("SportUI", ["PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "PigState", "PlayerUI"]),
    ("RecordingsUI", ["PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "PigState", "PlayerUI", "SportUI"]),
    ("GuideUI", ["PigShared", "PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "SearchCore", "PigState", "PlayerUI", "SportUI", "RecordingsUI"]),
    ("SearchUI", ["PigBase", "SportCore", "PlayerCore", "GuideCore", "SearchCore", "PigState", "PlayerUI", "SportUI", "RecordingsUI", "GuideUI"]),
    ("SettingsUI", ["PigShared", "PigBase", "SportCore", "RecordingsCore", "PlayerCore", "GuideCore", "PigState", "PlayerUI", "SportUI", "GuideUI"]),
    ("PigKit", ["PigShared", "PigBase", "SportCore", "RecordingsCore", "PlayerCore", "PigState", "PlayerUI", "SportUI", "RecordingsUI", "GuideUI", "SearchUI", "SettingsUI"]),
]

let package = Package(
    name: "PigKit",
    platforms: [.iOS("26.5"), .tvOS("26.5")],
    products: [
        // Dynamic: the app and its hosted unit tests share one copy (a static copy in each would duplicate state).
        .library(name: "PigKit", type: .dynamic, targets: areas.map(\.name)),
    ],
    targets: areas.map { area in
        .target(
            name: area.name,
            dependencies: area.uses.map { .init(stringLiteral: $0) },
            path: "Sources/\(area.name)",
            swiftSettings: settings,
            // PigTVApp loads AVKit on tvOS (see PigTVApp.init); the app target links it too.
            linkerSettings: area.name == "PigKit" ? [.linkedFramework("AVKit", .when(platforms: [.tvOS]))] : []
        )
    },
    swiftLanguageModes: [.v6]
)

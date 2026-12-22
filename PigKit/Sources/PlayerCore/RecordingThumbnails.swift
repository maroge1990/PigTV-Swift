import PigBase
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// #378: what the player's thumbnail store does when a sheet fails. A 404 means the manifest names a superseded
/// generation (the server made the sheets again, under new URLs): drop it and ask for a fresh one, at most
/// `maxRefetches` times per player, then show no previews. Any other failure skips that sheet only.
nonisolated package enum ThumbnailSheetFailure: Equatable, Sendable {
    case skipSheet
    case refetchManifest
    case giveUp

    package static let maxRefetches = 2

    package static func after(status: Int?, refetches: Int) -> ThumbnailSheetFailure {
        guard status == 404 else { return .skipSheet }
        return refetches < maxRefetches ? .refetchManifest : .giveUp
    }
}


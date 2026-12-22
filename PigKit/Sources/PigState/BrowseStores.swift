import Foundation
import Observation
import PigBase
import SportCore

/// Favourites. Nothing draws the load's busy state, so it is a plain property: a load that finds nothing new publishes
/// nothing. The error is published: the Guide's Favourites chip shows it (#355).
@MainActor @Observable
final package class LibraryStore: ChangeSuppressing {
    package var favourites: [Channel] = []
    /// The favourites' first answer (or failure) has come (#342: the Guide's Favourites chip waits for it).
    package var favouritesAnswered = false
    @ObservationIgnored package var favouritesBusy = false
    package var favouritesError: String?
}

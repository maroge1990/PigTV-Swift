import Foundation
import Observation
import PigBase
import SportCore

/// The transient result of a schedule, cancel or delete.
@MainActor @Observable
final package class ActionState: ChangeSuppressing {
    package var mutationBusy = false
    package var actionMessage: String?
    package var actionError: String?

    package init() {}
}

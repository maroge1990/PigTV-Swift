import Foundation

/// What every part of one signed-in session reads (the guide's, the recordings' and Sport's data): its client, whether it
/// is the offline fixture and whether it has ended. One object, so no part can hold its own copy of any of them.
@MainActor
final package class AccountSession {
    package let client: APIClient
    /// Set only by the offline UI fixtures: Home then makes no requests.
    package var isFixture = false
    /// #357 (Codex sign-off of 359-364, high): signed out or switched to another server: nothing more is sent on this
    /// session's token, whatever was already under way (`BrowseModel.retirePrivateCaches`).
    private(set) package var isRetired = false

    package init(client: APIClient) { self.client = client }

    package func retire() { isRetired = true }
}

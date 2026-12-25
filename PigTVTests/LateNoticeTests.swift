#if os(iOS)
import SwiftUI
import XCTest
@testable import PigBase
@testable import PigState

/// #618: a failure told after the viewer has moved on waits for any pop-up, whoever opened it: it is never drawn over a
/// card's buttons, nor read out while the viewer is in one.
@MainActor
final class LateNoticeTests: XCTestCase {
    private var screen: HostedScreen?

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    @Observable final class Site { var shown = false }

    private struct Page: View {
        @Bindable var site: Site
        let host: PigPopUpHost
        let presenter: AppPresenter

        var body: some View {
            Color.black
                .pigPopUp(isPresented: $site.shown) {
                    Text("A card").accessibilityIdentifier("a.card")
                        .pigPopUpWidth(500).pigPopUpSurface().pigPopUpPresentation(width: .narrow)
                }
                .pigPopUpHost(host)
                .overlay(alignment: .bottom) { UndoToast(presenter: presenter) }
        }
    }

    func testANoticeWaitsForAPagesOwnPopUp() async throws {
        let site = Site(), host = PigPopUpHost(), presenter = AppPresenter()
        let screen = try HostedScreen(Page(site: site, host: host, presenter: presenter))
        self.screen = screen
        site.shown = true
        try await screen.until("the card is open") { host.stage == .open && screen.exists("a.card") }
        XCTAssertTrue(PigPopUpsUp.shared.any)
        presenter.tell("Arsenal v Spurs: That couldn’t be confirmed.")
        XCTAssertNotNil(presenter.notice, "the presenter has nothing of its own up")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(screen.exists("notice.toast"), "not over the card")
        site.shown = false
        try await screen.until("told once the card has gone") { screen.exists("notice.toast") }
        XCTAssertFalse(PigPopUpsUp.shared.any)
    }
}
#endif

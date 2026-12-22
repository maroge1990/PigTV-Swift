import SwiftUI

// D-44 batch 5 (Apple 114), remade to Mark's final design (#358, 20 Nov 2026; the web's Record window, server 0882): the
// one record page, opened from the long-press menu's More options… (the TV Guide and Sport alike) and from every Record
// button. A centred sheet on Apple TV and iPad, a half-height sheet on iPhone. Its main page: the header (the date and
// time once), What (this one, or a rule: every new episode / every episode; every <team> game / every <league> game) as a
// switch, then two rows: Channel (a page of the channels that carry it) and Extra time (a page of two steppers, Start
// early and Finish late), then Record and Cancel. A programme already scheduled opens as "Set to record": its padding can
// change (C-M since 0444, `PUT recordings/scheduled/:id`; Finish late only once it records) with Done, and Cancel
// recording acts at once with the 10 s Undo. The choices are pure (`RecordPlan`, tested in RecordPageTests and
// RecordSheetTests).
// 1.12.0 (items 2 and 12, Mark 15 Dec): on the Apple TV a game's pop-up has no What pills (header, Quality, Extra time,
// one Record button); a show keeps its three, in one row of one width, never cut (`RecordPopUpRules`). The Channel row
// is Quality there (S17, Q6 A): the feed's quality over its channel's name, ›, opening the ✓ list of feeds inside the card
// (`FeedQualityLabel`).

/// A team on the page's header (a Sport card's competitor) and the name "Every <team> game" follows.
nonisolated package struct RecordTeam: Equatable, Sendable {
    package let name: String
    /// A cached same-server logo, or nil (a monogram disc).
    package var logo: String? = nil

    package init(name: String, logo: String? = nil) {
        self.name = name
        self.logo = logo
    }
}

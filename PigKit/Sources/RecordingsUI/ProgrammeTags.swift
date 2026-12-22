import SwiftUI
import PigBase
import PigState
import PlayerCore
import SportUI

// #56 (Apple half): a programme's Live and New tags and its episode ("S2 E5 · The One Where…"), from the server's guide
// fields. Drawn small, in brand roles only, on the guide's cells, the programme page's hero and Search's rows; nothing is
// drawn for a programme without them (an older server).

/// What a programme carries beyond its title. Pure; tested (ProgrammeTagsTests).
nonisolated package struct ProgrammeTags: Equatable, Sendable {
    package var live = false
    package var new = false
    package var episode: String?
    package var subtitle: String?
    /// N7 (D-85): whether the programme is on air now (started and not ended). A live flag on one still to come, or one
    /// that has ended, is grey words with no red dot, and is not read as "live".
    package var onAir = true

    package init(live: Bool = false, new: Bool = false, episode: String? = nil, subtitle: String? = nil, onAir: Bool = true) {
        self.live = live
        self.new = new
        self.episode = episode
        self.subtitle = subtitle
        self.onAir = onAir
    }

    /// Codex review of 465 (finding 4): on air means both bounds (`isLive(at:)`), at the caller's clock.
    package init(_ programme: GuideProgramme, now: Date = Date()) {
        self.init(programme, onAir: programme.isLive(at: now))
    }

    /// The guide's cells pass what their clock says (on air: the cell has progress).
    package init(_ programme: GuideProgramme, onAir: Bool) {
        self.init(live: programme.liveBroadcast == true, new: programme.isNew == true, episode: programme.episode,
                  subtitle: programme.subtitle, onAir: onAir)
    }

    /// Nothing to draw.
    package var isEmpty: Bool { !live && !new && episodeLine() == nil }

    /// One live marker on a programme row (#57): its LIVE badge when the guide says it is a live broadcast, else an
    /// "On now" marker while it is on.
    package static func showsOnNow(live isOn: Bool, tags: ProgrammeTags) -> Bool { isOn && !tags.live }

    /// The badges, in order: LIVE before NEW.
    package var badges: [Badge] { (live ? [Badge.live] : []) + (new ? [Badge.new] : []) }

    /// "S2 E5 · The One Where…", "S2 E5", "The One Where…", or nil. A subtitle that only repeats the title is left out.
    package func episodeLine(title: String? = nil) -> String? {
        let named = self.subtitle.flatMap { text -> String? in
            guard let title else { return text }
            return text.caseInsensitiveCompare(title) == .orderedSame ? nil : text
        }
        let parts = [episode, named].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What VoiceOver reads after the title: "live, new, S2 E5".
    package func spoken(title: String? = nil) -> String? {
        let words = badges.map { $0 == .live && !onAir ? "live broadcast" : $0.spoken } + [episodeLine(title: title)].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }

    nonisolated package enum Badge: String, Equatable, Sendable {
        case live = "Live", new = "New"
        package var spoken: String { self == .live ? "live" : "new" }
    }
}

/// One tag. S1 (D-85): Live is the red dot and red words (`PigLiveLabel`), no badge; before the programme starts it is
/// grey words with no dot (N7). S7: New is the accent words on the selection tint, no outline (as the web's
/// `.search-badge-new`). The type is the platform's caption role (PigType.caption on the TV, the 23 pt floor).
package struct ProgrammeTagBadge: View {
    package let badge: ProgrammeTags.Badge
    package var onAir = true

    package var body: some View {
        switch badge {
        case .live:
            PigLiveLabel(text: badge.rawValue, upcoming: !onAir, font: Self.font)
                .accessibilityHidden(true)
        case .new:
            Text(badge.rawValue)
                .font(Self.font)
                .padding(.horizontal, PigSpacing.xs).padding(.vertical, PigSpacing.xxs)
                .foregroundStyle(Color.pigAccentText)
                .background(Color.pigSelection, in: Capsule())
                .fixedSize()
                .accessibilityHidden(true)
                .accessibilityIdentifier("programme.badge.\(badge.rawValue)")
        }
    }

    private static var font: Font {
        #if os(tvOS)
        .system(size: PigType.caption, weight: .semibold)
        #else
        .caption2.weight(.semibold)
        #endif
    }

    package init(badge: ProgrammeTags.Badge, onAir: Bool = true) {
        self.badge = badge
        self.onAir = onAir
    }
}

/// The badges, then the episode line in the secondary colour; nothing when the programme has neither.
package struct ProgrammeTagsRow: View {
    package let tags: ProgrammeTags
    package var title: String? = nil
    package var font: Font = DetailType.meta

    package var body: some View {
        if !tags.isEmpty {
            HStack(spacing: PigSpacing.s) {
                ForEach(tags.badges, id: \.self) { ProgrammeTagBadge(badge: $0, onAir: tags.onAir) }
                if let line = tags.episodeLine(title: title) {
                    Text(line).font(font).foregroundStyle(Color.pigSecondary).lineLimit(1)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tags.spoken(title: title) ?? "")
        }
    }

    package init(tags: ProgrammeTags, title: String? = nil, font: Font = DetailType.meta) {
        self.tags = tags
        self.title = title
        self.font = font
    }
}

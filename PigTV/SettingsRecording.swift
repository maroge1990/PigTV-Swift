import SwiftUI

// 1.13.0 (team-recording/SPEC.md, Mark picked B, 17 Dec 2026): Settings › Recording on the Apple TV and the iPad. One
// section, "Record every game": every followed team across sports, under its sport's heading in the account's sport
// order; the person sports are left out (no empty heading). Each row is the 1.12.0 SportTeamRow switch unchanged (disc,
// name, rose mark; Select or a tap flips it; "(set by Name)" as before), without ★ and without Unfollow (following lives in
// Settings › Sport, whose sport pages keep their rows: one shared state, the model's rules). The iPhone has no Recording
// item and keeps its toggle under each team on the sport page.

/// What Settings › Recording shows (pure, `SettingsRecordingTests`).
nonisolated enum SettingsRecording {
    /// One sport's heading and its followed teams, in the account's order.
    struct Group: Equatable, Sendable {
        let entry: SportFollows.Entry
        var sport: String { entry.sport }
        var teams: [String] { entry.teams }
    }

    static let title = "Recording"
    static let heading = "Record every game"
    /// Spec item 5: no follows with teams.
    static let noTeams = "Follow a team in Settings › Sport to record all its games."

    /// Spec item 1: on the Apple TV and the iPad, where the server keeps the account's sports (the teams come from them).
    static func isShown(sportFollows: Bool, isTV: Bool, isPad: Bool) -> Bool { sportFollows && (isTV || isPad) }

    /// Spec item 2: the sports with followed teams, in the account's order. A sport that follows people (what its leagues'
    /// names answers say, `kinds`: league -> kind; else the fixed list, Tennis, Golf, Combat and Motorsport) and a sport
    /// with no teams have no heading. The menu's value line and the TV summary have no answers to hand (the fixed list).
    static func groups(_ follows: SportFollows, kinds: [String: String] = [:]) -> [Group] {
        follows.sports.filter { !$0.teams.isEmpty && !SportFollowLogic.followsPeople($0, kinds: kinds) }.map(Group.init)
    }

    /// Spec item 5: rows carry their mark only where the rules are offered and have been read; until then (or when they
    /// could not be read) the rows have no mark and the existing rules line says why.
    static func showsMarks(rulesAvailable: Bool, rulesKnown: Bool) -> Bool { rulesAvailable && rulesKnown }

    /// A team's row: the 1.12.0 switch, its rules unchanged.
    static func row(_ name: String, marks: Bool, rule: RecordingRule?, canEdit: Bool, busy: Bool, me: String?) -> SportTeamRow {
        SportTeamRow(name: name, records: marks, on: rule?.isOn == true, canEdit: canEdit, busy: busy,
                     by: rule?.createdByName.flatMap { $0 != me ? " (set by \($0))" : nil } ?? "")
    }

    /// The menu row's value line: "5 teams", "No teams"; nil before the follows are read.
    static func summary(_ follows: SportFollows?) -> String? {
        guard let follows else { return nil }
        let teams = groups(follows).reduce(0) { $0 + $1.teams.count }
        return teams == 0 ? "No teams" : "\(teams) team\(teams == 1 ? "" : "s")"
    }

    /// The Apple TV's summary beside the menu: each sport with its teams (no ★), as many as fit.
    static func lines(_ follows: SportFollows?) -> [SettingsSummaryLine] {
        guard let follows else { return [SettingsSummaryLine(label: "Your teams load when the page opens")] }
        let all = groups(follows)
        guard !all.isEmpty else { return [SettingsSummaryLine(label: "Teams", value: "None followed", muted: true)] }
        let room = SettingsMenu.summaryLines
        let shown = all.count > room ? room - 1 : all.count
        return all.prefix(shown).map { SettingsSummaryLine(label: $0.sport, value: $0.teams.joined(separator: ", ")) }
            + (all.count > shown ? [SettingsSummaryLine(label: "and \(all.count - shown) more")] : [])
    }
}

/// Settings › Recording's page (Apple TV, iPad).
struct SettingsRecordingPage: View {
    @ObservedObject var model: SportFollowSettingsModel
    let me: String?
    /// The loaded Sport front page's follows, for their cached logos.
    var frontFollows: [SportFront.Follow] = []
    @StateObject private var questions = SportQuestionPresenter()

    var body: some View {
        SettingsPageBody(title: SettingsRecording.title, showsTitle: false) { content }
            .sportQuestions(questions)
            .task { await model.loadRecording() }
    }

    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: PigSpacing.s) {
            statusLines
            if let follows = model.follows { sections(follows) } else { failed }
        }
        #else
        Section { statusLines }
        if let follows = model.follows { sections(follows) } else { Section { failed } }
        #endif
    }

    /// What the last change did, the follows' offline notice, and the rules' own line when they could not be read.
    @ViewBuilder
    private var statusLines: some View {
        if !model.message.isEmpty {
            SportStatusLine(text: model.message).accessibilityIdentifier("settings.recording.message")
        }
        if model.follows != nil, model.offline {
            PigStaleNotice(since: nil, retry: { await model.load() }, identifier: "settings.recording.offline")
        }
        if model.follows != nil, model.rulesAvailable, let error = model.ruleStore.rulesError {
            SportStatusLine(text: error).accessibilityIdentifier("settings.recording.rulesError")
        }
    }

    /// Neither an answer nor a copy: the follows' error, with its retry. Spec item 6: no placeholder.
    @ViewBuilder
    private var failed: some View {
        if let failure = model.state.failure {
            PigErrorState(failure: failure, retry: { await model.load() }, identifier: "settings.recording.failed")
                #if os(iOS)
                .listRowBackground(Color.clear)
                #endif
        }
    }

    @ViewBuilder
    private func sections(_ follows: SportFollows) -> some View {
        let groups = SettingsRecording.groups(follows, kinds: model.kinds)
        let marks = SettingsRecording.showsMarks(rulesAvailable: model.rulesAvailable, rulesKnown: model.rulesKnown)
        if groups.isEmpty {
            #if os(tvOS)
            SportStatusLine(text: SettingsRecording.noTeams).accessibilityIdentifier("settings.recording.none")
            #else
            Section { SportStatusLine(text: SettingsRecording.noTeams).accessibilityIdentifier("settings.recording.none") }
            #endif
        } else {
            #if os(tvOS)
            Text(SettingsRecording.heading).font(SettingsSportType.heading).foregroundStyle(Color.pigText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settings.recording.heading")
            ForEach(groups, id: \.sport) { group in
                sportHeading(group.sport).padding(.top, PigSpacing.xs)
                rows(group, marks: marks, first: group.sport == groups.first?.sport)
            }
            #else
            Section {
                ForEach(groups, id: \.sport) { group in
                    sportHeading(group.sport).listRowBackground(Color.clear)
                    rows(group, marks: marks, first: false)
                }
            } header: {
                Text(SettingsRecording.heading).accessibilityIdentifier("settings.recording.heading")
            }
            #endif
        }
    }

    private func sportHeading(_ sport: String) -> some View {
        Text(sport).font(DetailType.rowDetail).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("settings.recording.sport.\(sport)")
    }

    private func rows(_ group: SettingsRecording.Group, marks: Bool, first: Bool) -> some View {
        ForEach(SettingsSportLogos.names(group.entry, follows: frontFollows), id: \.name) { team in
            let rule = model.rule(group.sport, team.name)
            let row = SettingsRecording.row(team.name, marks: marks, rule: rule, canEdit: model.canEdit,
                                            busy: model.ruleIsBusy(group.sport, team.name), me: me)
            teamRow(row, sport: group.sport, logo: team.logo)
                .settingsFirstFocus(first && team.name == group.teams.first)
        }
    }

    /// The 1.12.0 switch: Select (a tap) flips "record every game" with the same request as Settings › Sport. No hold, no
    /// swipe, no menu: Unfollow is not offered here.
    @ViewBuilder
    private func teamRow(_ row: SportTeamRow, sport: String, logo: String?) -> some View {
        let flip = {
            if case .setRecording(let on) = row.select { Task { await model.setRecording(sport, row.name, on: on, ask: questions.ask) } }
        }
        Button(action: flip) {
            SportTeamRowLabel(row: row, logo: logo, client: model.client)
                #if os(tvOS)
                .font(DetailType.rowTitle)
                .padding(.horizontal, PigSpacing.l).padding(.vertical, PigSpacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                #endif
        }
        #if os(tvOS)
        .buttonStyle(PigSurfaceButtonStyle())
        #else
        .buttonStyle(.plain)
        .listRowBackground(Color.pigRaised)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityAddTraits(row.records ? .isToggle : [])
        .accessibilityIdentifier("settings.recording.\(sport).\(row.name)")
        .modifier(TeamRowValue(value: row.accessibilityValue))
    }
}

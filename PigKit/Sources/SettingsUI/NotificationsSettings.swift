import SwiftUI
import UIKit
import PigBase
import PigState
import SportUI

// C-AD: Settings › Notifications (the alerts design board 2, A): this device's switch, then one switch for each kind of
// alert the account can have, then quiet hours and a test. The iPhone and iPad only.

/// The page's rows: the server's kinds under their headings, in words (pure, `AlertPageTests`).
nonisolated enum AlertPageRows {
    struct Row: Equatable, Identifiable {
        let id: String
        let title: String
        /// The server's kinds this switch turns (the four server problems share one).
        let kinds: [String]
        let on: Bool
    }

    struct Section: Equatable, Identifiable {
        let title: String
        let rows: [Row]
        var id: String { title }
    }

    /// The app's own alert, beside the server's recording kinds.
    static let download = "downloadFinished"
    static let problems = ["providerDown", "diskLow", "subscriptionEnding", "dataStale"]

    private static let layout: [(title: String, rows: [(title: String, kinds: [String])])] = [
        ("Sport", [("Game starting", ["gameStarting"]), ("Game moved or called off", ["gameChanged"]),
                   ("Your sport this weekend", ["sportWeekend"])]),
        ("Recordings", [("No channel for a recording", ["gameNoChannel"]), ("Ready to watch", ["recordingReady"]), ("Failed or missed", ["recordingProblem"]),
                        ("Clashes", ["recordingClash"]), ("Download finished", [download])]),
        ("Server", [("Problems", problems), ("Recorder stopped", ["recorderOff"]), ("New device signed in", ["newDevice"]), ("Backup failed", ["backupFailed"]), ("Channel and guide updates", ["updates"])]),
    ]

    /// A kind the app has no words for is left alone; a row shows only the kinds the server listed (admins' own are not
    /// listed for others). A shared switch is on when any of its kinds is.
    static func sections(_ kinds: [AlertSettings.Kind], downloadsOn: Bool) -> [Section] {
        let states = Dictionary(kinds.map { ($0.id, $0.on) }, uniquingKeysWith: { first, _ in first })
        return layout.compactMap { section in
            let rows: [Row] = section.rows.compactMap { row in
                if row.kinds == [download] { return Row(id: download, title: row.title, kinds: [download], on: downloadsOn) }
                let listed = row.kinds.filter { states[$0] != nil }
                guard !listed.isEmpty else { return nil }
                return Row(id: row.kinds[0], title: row.title, kinds: listed, on: listed.contains { states[$0] == true })
            }
            return rows.isEmpty ? nil : Section(title: section.title, rows: rows)
        }
    }

    /// "22:00" as today's time, and back.
    static func time(_ text: String, calendar: Calendar = .current, now: Date = Date()) -> Date {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return now }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: now) ?? now
    }

    static func text(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

#if os(iOS)
struct NotificationsSettingsPage: View {
    var showsTitle = true
    private var alerts: AlertCenter { AlertCenter.shared }
    @Environment(\.openURL) private var openURL

    private var deviceWord: String { PadIdiom.isPad ? "iPad" : "iPhone" }

    var body: some View {
        SettingsPageBody(title: "Notifications", showsTitle: showsTitle) {
            Section {
                row("Notifications on this \(deviceWord)", on: alerts.deviceOn, id: "device") {
                    await alerts.setDevice(on: !alerts.deviceOn)
                }
                if alerts.permission == .denied {
                    Button("Allow them in the Settings app") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .listRowBackground(Color.pigRaised)
                }
            } footer: {
                if let message = alerts.message { Text(message) }
                else if alerts.deviceOn, !alerts.confirmed { Text("Not set up with your server yet.") }
            }
            if let settings = alerts.settings {
                ForEach(AlertPageRows.sections(settings.kinds, downloadsOn: alerts.downloadsOn)) { section in
                    Section(section.title) {
                        ForEach(section.rows) { item in
                            row(item.title, on: item.on, id: item.id) {
                                if item.kinds == [AlertPageRows.download] { alerts.downloadsOn = !item.on }
                                else { await alerts.set(kinds: item.kinds, on: !item.on) }
                            }
                        }
                    }
                }
                quietHours(settings.quietHours)
                if alerts.deviceOn {
                    Section {
                        Button("Send a test") { Task { await alerts.sendTest() } }
                            .listRowBackground(Color.pigRaised)
                            .accessibilityIdentifier("notifications.test")
                    }
                }
            }
        }
        .task { await alerts.refresh() }
    }

    private func quietHours(_ quiet: AlertSettings.QuietHours) -> some View {
        Section("Quiet hours") {
            row("Quiet hours", on: quiet.on, id: "quiet") { await alerts.set(quiet: .init(on: !quiet.on)) }
            if quiet.on {
                time("From", quiet.from) { AlertSettingsUpdate.Quiet(from: $0) }
                time("To", quiet.to) { AlertSettingsUpdate.Quiet(to: $0) }
            }
        }
    }

    private func time(_ title: String, _ value: String,
                      update: @escaping (String) -> AlertSettingsUpdate.Quiet) -> some View {
        QuietTimeRow(title: title, value: value) { new in Task { await alerts.set(quiet: update(new)) } }
            .listRowBackground(Color.pigRaised)
    }

    private func row(_ title: String, on: Bool, id: String, action: @escaping () async -> Void) -> some View {
        PigTouchSwitchRow(on: on, action: { Task { await action() } }) { Text(title) }
            .listRowBackground(Color.pigRaised)
            .pigSwitchAccessibility(title, on: on)
            .accessibilityIdentifier("notifications.\(id)")
    }
}

/// A quiet-hours time: sent once the picker has stopped moving, not for every minute it passes.
private struct QuietTimeRow: View {
    let title: String
    let value: String
    let changed: (String) -> Void
    @State private var date: Date

    init(title: String, value: String, changed: @escaping (String) -> Void) {
        self.title = title
        self.value = value
        self.changed = changed
        _date = State(initialValue: AlertPageRows.time(value))
    }

    var body: some View {
        DatePicker(title, selection: $date, displayedComponents: .hourAndMinute)
            .task(id: date) {
                let text = AlertPageRows.text(date)
                guard text != value else { return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                changed(text)
            }
            .onChange(of: value) { _, now in date = AlertPageRows.time(now) }
            .onDisappear {
                let text = AlertPageRows.text(date)
                if text != value { changed(text) }
            }
    }
}
#endif

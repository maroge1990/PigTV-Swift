import SwiftUI
import PigBase
import PigState
import PlayerUI
import RecordingsCore
import SportCore
import SportUI

#if os(iOS)
/// A downloaded recording to play from this device.
struct RecordingDownloadPlay: Identifiable {
    let recording: Recording
    let media: RecordingOfflineMedia
    let client: APIClient
    var id: Int { recording.id }
}

/// iPad offline downloads: the downloaded and downloading recordings, newest first. From Recordings (signed in: this
/// account's) and from the Offline screen (`offline`: the saved server's, played with nothing asked of the server).
package struct RecordingDownloadsPage: View {
    package let client: APIClient
    package var offline = false
    /// Offline: the saved sign-in's fingerprint (`AppModel.savedCredentialFingerprint`); its owner's downloads only.
    package var credential: String?
    /// Shown as Done in the bar when the page is presented on its own (the Offline screen).
    package var close: (() -> Void)? = nil
    @State private var playing: RecordingDownloadPlay?
    private var downloads: RecordingDownloads { .shared }

    package init(client: APIClient, offline: Bool = false, credential: String? = nil, close: (() -> Void)? = nil) {
        self.client = client
        self.offline = offline
        self.credential = credential
        self.close = close
    }

    private var rows: [RecordingDownload] {
        offline ? downloads.list(server: client.address, credential: credential) : RecordingDownloads.scope(client).map { downloads.list(scope: $0) } ?? []
    }

    package var body: some View {
        List {
            if downloads.manifestUnreadable {
                ContentUnavailableView("Downloads unavailable", systemImage: "exclamationmark.circle",
                                       description: Text(RecordingDownloadsText.unreadable))
                    .listRowBackground(Color.clear)
            } else if rows.isEmpty {
                ContentUnavailableView("No downloads", systemImage: "arrow.down.circle",
                                       description: Text("Download a finished recording from its page to watch it without Wi-Fi."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(rows) { item in
                        row(item)
                            .swipeActions {
                                Button(role: .destructive) { downloads.remove(item) } label: { Label("Remove", systemImage: "trash") }
                            }
                    }
                } footer: {
                    Text(RecordingDownloadsText.footer(rows))
                }
            }
        }
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let close {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close).accessibilityIdentifier("downloads.done") }
            }
        }
        .accessibilityIdentifier("downloads.page")
        .fullScreenCover(item: $playing) { play in
            RecordingPlayerScreen(recording: play.recording, client: play.client, download: play.media)
        }
    }

    private func row(_ item: RecordingDownload) -> some View {
        Button { open(item) } label: {
            HStack(spacing: PigSpacing.m) {
                Image(systemName: RecordingDownloadsText.symbol(item))
                    .font(.title2)
                    .foregroundStyle(item.state == .failed ? Color.pigDanger : Color.accentColor)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: PigSpacing.xs) {
                    Text(item.recording.title).font(.headline).lineLimit(2)
                    let eyebrow = RecordingFacts.eyebrow(item.recording)
                    if !eyebrow.isEmpty { Text(eyebrow).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    Text(RecordingDownloadRules.status(item)).font(.subheadline).pigFigures()
                        .foregroundStyle(item.state == .failed ? Color.pigDanger : Color.secondary)
                    if item.state == .downloading, let fraction = item.fraction {
                        PigProgressBar(fraction: fraction, height: 4).frame(maxWidth: 360)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("downloads.row.\(item.recording.id)")
    }

    private func open(_ item: RecordingDownload) {
        switch item.state {
        case .done:
            guard let media = downloads.media(item, offline: offline) else { return }
            // Offline: a client for this account's saved positions only (no token: it asks the server nothing).
            let player = offline
                ? APIClient(address: client.address, token: nil, accountID: RecordingDownloadRules.accountID(scope: item.scope))
                : client
            playing = RecordingDownloadPlay(recording: item.recording, media: media, client: player)
        case .failed where !offline:
            downloads.download(item.recording, client: client)
        default: break
        }
    }
}

/// The download control on a recording's page (iPad and iPhone): Download, its progress (tap to stop), Downloaded (a menu
/// to remove it), or Try again.
struct RecordingDownloadButton: View {
    let recording: Recording
    let client: APIClient
    var fills = false
    /// The iPhone's recording card (Mark, 9 Dec 2026: Download on the Recordings screen too): the symbol alone, its words
    /// in the accessibility label.
    var iconOnly = false
    private var downloads: RecordingDownloads { .shared }

    var body: some View {
        if RecordingDownloadRules.canDownload(recording) {
            let item = downloads.item(recording, client: client)
            Group {
                switch item?.state {
                case nil:
                    Button { downloads.download(recording, client: client) } label: {
                        Label("Download", systemImage: "arrow.down.circle").frame(maxWidth: fills ? .infinity : nil)
                    }
                    .accessibilityIdentifier("recording.download")
                    .disabled(downloads.manifestUnreadable) // its list could not be read: nothing new is saved
                case .preparing, .downloading:
                    Button { if let item { downloads.remove(item) } } label: {
                        // 1.12.1 (item D): the words say what the press does ("Stop download · 42%"), not the progress alone.
                        Label(RecordingDownloadsText.stopTitle(item), systemImage: "stop.circle").pigFigures()
                            .frame(maxWidth: fills ? .infinity : nil)
                    }
                    .accessibilityLabel("Stop downloading")
                    .accessibilityIdentifier("recording.download.stop")
                case .failed:
                    Button { downloads.download(recording, client: client) } label: {
                        Label(item?.resumable == true ? "Resume download" : "Download again", systemImage: "arrow.clockwise")
                            .frame(maxWidth: fills ? .infinity : nil)
                    }
                    .accessibilityIdentifier("recording.download.retry")
                case .done:
                    Menu {
                        Button("Remove download", systemImage: "trash", role: .destructive) { if let item { downloads.remove(item) } }
                    } label: {
                        Label("Downloaded", systemImage: "checkmark.circle.fill").frame(maxWidth: fills ? .infinity : nil)
                    }
                    .accessibilityIdentifier("recording.download.done")
                }
            }
            .labelStyle(iconOnly ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
        }
    }
}

/// The same choices as RecordingDownloadButton, as menu items: a recording card's long-press menu on the Recordings screen
/// (Mark, 9 Dec 2026).
struct RecordingDownloadMenuItems: View {
    let recording: Recording
    let client: APIClient
    private var downloads: RecordingDownloads { .shared }

    var body: some View {
        if RecordingDownloadRules.canDownload(recording) {
            let item = downloads.item(recording, client: client)
            switch item?.state {
            case nil:
                Button("Download", systemImage: "arrow.down.circle") { downloads.download(recording, client: client) }
                    .disabled(downloads.manifestUnreadable)
            case .preparing, .downloading:
                Button("Stop downloading", systemImage: "stop.circle") { if let item { downloads.remove(item) } }
            case .failed:
                Button(item?.resumable == true ? "Resume download" : "Download again", systemImage: "arrow.clockwise") {
                    downloads.download(recording, client: client)
                }
            case .done:
                Button("Remove download", systemImage: "trash", role: .destructive) { if let item { downloads.remove(item) } }
            }
        }
    }
}

/// A recording card's corner mark once it is downloaded or downloading on this device (nothing otherwise).
struct RecordingDownloadMark: View {
    let recording: Recording
    let client: APIClient

    var body: some View {
        if let item = RecordingDownloads.shared.item(recording, client: client) {
            Image(systemName: RecordingDownloadsText.symbol(item))
                .font(.caption.weight(.bold))
                .foregroundStyle(item.state == .failed ? Color.pigDanger : Color.pigAccentText)
                .padding(PigSpacing.xs)
                .background(Color.pigCanvas, in: Circle())
                .accessibilityLabel(RecordingDownloadRules.status(item))
                .accessibilityIdentifier("recordings.card.download")
        }
    }
}

/// Words and symbols for the downloads (pure, `RecordingDownloadsTests`).
nonisolated enum RecordingDownloadsText {
    /// The downloads list on this device could not be read (Codex round 7 of #374): kept as it is, nothing deleted.
    static let unreadable = "This device couldn’t read its list of downloads. They’re kept as they are; signing out removes them."

    static func progress(_ item: RecordingDownload?) -> String {
        guard let item, item.state == .downloading, let fraction = item.fraction else { return "Preparing…" }
        return "Downloading \(Int((fraction * 100).rounded(.down)))%"
    }

    /// 1.12.1 (FIXES.md item D, Mark 16 Dec): the button that stops a download in progress says so, its progress beside
    /// ("Stop download · 42%"; "Stop download" while it prepares). It said only the progress ("Downloading 42%").
    static func stopTitle(_ item: RecordingDownload?) -> String {
        guard let item, item.state == .downloading, let fraction = item.fraction else { return "Stop download" }
        return "Stop download · \(Int((fraction * 100).rounded(.down)))%"
    }

    static func symbol(_ item: RecordingDownload) -> String {
        switch item.state {
        case .done: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle"
        case .preparing, .downloading: "arrow.down.circle"
        }
    }

    static func footer(_ items: [RecordingDownload]) -> String {
        let total = items.filter { $0.state == .done }.reduce(Int64(0)) { $0 + $1.received }
        return "Downloads use Wi-Fi only and carry on in the background. \(RecordingDownloadRules.bytes(total)) on this device."
    }
}
#endif

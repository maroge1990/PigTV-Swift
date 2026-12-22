import Foundation

// Contract C-F: Settings → Labs. Persistent opt-in switches for risky
// behaviour, all off by default, so Mark can turn them on during testing.
// Keys live here only; the settings screen and feature code both read them.
nonisolated package enum Labs {
    /// Roadmap A4.2: codec/resolution/fps/bitrate/dropped frames in the info overlay.
    package static let streamInfo = "pigtv.labs.streamInfo"
    /// #268: the live player's "Sound out of step" button, which stamps the moment into the server log (`av-desync`).
    package static let syncMarker = "pigtv.labs.syncMarker"

    package struct Toggle: Identifiable {
        package let key: String
        package let title: String
        package let detail: String
        package var id: String { key }

        package init(key: String, title: String, detail: String) {
            self.key = key
            self.title = title
            self.detail = detail
        }
    }

    /// Settings order and wording.
    package static let toggles: [Toggle] = [
        Toggle(key: streamInfo, title: "Stream info overlay",
               detail: "Shows codec, resolution, frame rate, bitrate and dropped frames in the player's info overlay."),
        Toggle(key: syncMarker, title: "Sync marker button",
               detail: "Adds “Sound out of step” to the live player. Press it when the sound drifts from the picture: the server notes the moment.")
    ]

    package static func isOn(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key)
    }
}

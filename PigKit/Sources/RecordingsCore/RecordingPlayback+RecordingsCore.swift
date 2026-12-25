import SwiftUI
import AVKit
import Combine
import PigBase

/// #374 (Codex round 7): position sends, one queue per recording (its local resume key: server, account, recording),
/// shared by every player of it.
@MainActor
package enum PositionSends {
    private static var last: [String: Task<Void, Never>] = [:]

    /// A send queued for `key` has not landed yet.
    package static func waiting(_ key: String) -> Bool { last[key] != nil }

    /// Once every send queued for `key` so far has landed.
    package static func settled(_ key: String) async {
        await last[key]?.value
    }

    @discardableResult
    package static func enqueue(_ key: String, _ send: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = last[key]
        let next = Task { @MainActor in
            await previous?.value
            await send()
        }
        last[key] = next
        Task { @MainActor in // forgotten once it is the last and done
            await next.value
            if last[key] == next { last[key] = nil }
        }
        return next
    }
}

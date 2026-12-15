import Foundation

/// 1.12.0 (Codex R1 #9): a source scan scoped to one platform. Item 11 (no Jump to) and Q5b (the team row is the switch)
/// are Apple TV decisions; the iPhone keeps its own code under `#if os(iOS)`. `appleTV(_:)` is the text the tvOS build
/// compiles: lines under `#if os(iOS)` / `#if !os(tvOS)` (or the `#else` of `#if os(tvOS)`) are left out; any other
/// condition (DEBUG, …) keeps both branches, so a scan never misses a line the TV might compile.
nonisolated enum SourceScope {
    static func appleTV(_ text: String) -> String {
        // Each open #if: whether its current branch is compiled on the TV (nil: not a platform condition, keep it).
        var frames: [(tv: Bool?, taken: Bool)] = []
        var kept: [Substring] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") {
                let tv = onTV(String(trimmed.dropFirst(4)))
                frames.append((tv, tv ?? false))
                continue
            }
            if trimmed.hasPrefix("#elseif "), let last = frames.popLast() {
                if last.tv == nil { frames.append(last); continue }
                let tv = last.taken ? false : onTV(String(trimmed.dropFirst(8)))
                frames.append((tv, last.taken || (tv ?? false)))
                continue
            }
            if trimmed == "#else" || trimmed.hasPrefix("#else "), let last = frames.popLast() {
                frames.append((last.tv == nil ? nil : !last.taken, true))
                continue
            }
            if trimmed.hasPrefix("#endif") { _ = frames.popLast(); continue }
            if frames.allSatisfy({ $0.tv != false }) { kept.append(line) }
        }
        return kept.joined(separator: "\n")
    }

    /// Whether a condition holds on tvOS, or nil when it does not name the platform.
    static func onTV(_ condition: String) -> Bool? {
        let code = condition.components(separatedBy: "//")[0]
        let c = code.replacingOccurrences(of: " ", with: "")
        switch c {
        case "os(tvOS)", "!os(iOS)": return true
        case "os(iOS)", "!os(tvOS)", "os(macOS)", "os(visionOS)", "os(watchOS)": return false
        default: return nil
        }
    }
}

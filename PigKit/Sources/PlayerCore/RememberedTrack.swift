import Foundation

/// PigTV #616: a sound or subtitle track the viewer chose, found again in a reconnected stream (its options are new objects).
/// Pure (`RememberedTrackTests`).
nonisolated package struct RememberedTrack: Equatable, Sendable {
    package let index: Int
    package let name: String

    package init(index: Int, name: String) {
        self.index = index
        self.name = name
    }

    /// Its place among `names`: where it was, else the only one of that name (two of the same name cannot be told apart).
    package func find(in names: [String]) -> Int? {
        if names.indices.contains(index), names[index] == name { return index }
        let same = names.indices.filter { names[$0] == name }
        return same.count == 1 ? same[0] : nil
    }
}

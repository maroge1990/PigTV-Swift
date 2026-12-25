#!/bin/bash
# The old code with the new tests: what they call that is new answers as the old code did.
set -eu
git checkout 59201d789e665d3f4b68c82c9fc59359868b81aa -- PigKit/Sources PigTVTests
git checkout "$GITHUB_SHA" -- PigTVTests/GuideLoadReviewTests.swift PigTVTests/GuideGridCorrectionTests.swift PigTVTests/GuideGridRevisionTests.swift
sed -i '' 's/ rowsRevision: GuideGridRevision(programmes: guide, loadedAt: nil),//' PigTVTests/GuideGridRevisionTests.swift
cat > PigTVTests/OldCodeShim.swift <<'S'
@testable import PigBase
@testable import PigState
extension BrowseModel {
    func programmes(of channel: GuideChannel, near programme: GuideProgramme) -> [GuideProgramme] { programmes(of: channel) }
    func schedule(of channel: GuideChannel) -> [GuideProgramme] { programmes(of: channel) }
}
S

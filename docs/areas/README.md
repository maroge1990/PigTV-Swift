# Area guides

One short page per area: which files, which tests, which part of the long documents. **Read the one page for your area before
you search the code**, then go straight to the file.

[Sport](sport.md) · [Guide](guide.md) · [Player](player.md) · [Recordings](recordings.md) ·
[Search, Settings and sign-in](search-settings.md) · [Shared parts](shared.md) (state, server calls, pop-ups, looks, Top Shelf)

- **Finding a file:** the pages name files, not folders: `git ls-files '*/GuideView.swift'`. Until 1.23.0 the code is in
  `PigKit/Sources/PigKit`; from then each area has its own folders in `PigKit/Sources` (`SportCore`, `SportUI`, …) and `X+Area.swift` is the part of
  `X.swift` that belongs to that area.
  `GuideData`, `RecordingsData`, `SportData` and `AccountSession` come with the page data's split; until then that code is in
  `BrowseModel.swift` (and `BrowseModelCrossingTests` does not exist).
- The pages point; they hold no history and set no rules: a "Watch for" only reminds. The rules are in
  [`AGENTS.md`](../../AGENTS.md), which wins.
- [`docs/ARCHITECTURE.md`](../ARCHITECTURE.md) is long (about 36,000 tokens): `grep -n '^##' docs/ARCHITECTURE.md`, then read the
  section named, or `grep -n` it for the file. A later build's paragraph overrides an earlier one.
- Tests are `PigTVTests/<Name>.swift` (unit) and `PigTVUITests/<Name>.swift` (screens): one suite is
  `-only-testing:PigTVTests/<Name>` (AGENTS.md › Commands). `Tools/mac-gate.sh changed` picks the suites for a push.
- A page that is wrong or misses a new file is fixed in the commit that made it so. Keep each page under 45 lines.

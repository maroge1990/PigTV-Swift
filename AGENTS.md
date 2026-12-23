# PigTV Apple client: agent guide

The native PigTV client for Apple TV (first), iPad and iPhone: SwiftUI, a UIKit guide grid, AVFoundation playback, a Top Shelf
extension. The server is `../PigTV`, and its [`AGENTS.md`](../PigTV/AGENTS.md) is the home of everything shared by both
repos: the session checklist, how sessions are run cheaply, work tracking in [GitHub Issues](https://github.com/maroge1990/PigTV/issues)
(label `apple`), reviews, and the test tiers. `docs/archive/` is frozen history, not instructions.

The app's code is in the local package `PigKit/`, one folder and target per area under `Sources/`, lowest first in
`Package.swift`: an area uses only those above it in that list. Shared: `PigShared` (the Top Shelf extension compiles it too),
`PigBase` (looks, words, the server's models), `PigState` (the app's state) and `PigKit` (the root: tabs, pop-ups, links).
Areas: `Sport`, `Recordings`, `Player`, `Guide`, `Search` (each `…Core`, rules and models, and `…UI`, screens) and
`SettingsUI`. `X+<Area>.swift` is the part of `X.swift` that belongs to that area. `PigTV/` holds the app target: its entry
point, asset catalog, icon and entitlements.

## Map of the docs

| File | Holds |
|---|---|
| [`docs/areas/`](docs/areas/README.md) | **Read first: one page per area** (sport, guide, player, recordings, search and settings, shared parts): files, tests, what to read |
| [`docs/RELEASING.md`](docs/RELEASING.md) | TestFlight, app versions, tags, installing on a device: read before any of them |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Targets, screens, guide grid and focus model, players, Top Shelf, sport, performance, branding, crash lessons, known limitations |
| [`TESTING.md`](TESTING.md) | What each suite covers, offline fixtures, measuring on the Apple TV |
| [`../PigTV/docs/CLIENT-CONTRACT.md`](../PigTV/docs/CLIENT-CONTRACT.md) | What the server promises: `/api/info` flags, frozen shapes, contracts |
| [`../PigTV/ROADMAP.md`](../PigTV/ROADMAP.md) | The joint roadmap and current state; open work is in the server repo's issues |
| [`../PigTV/docs/TESTING.md`](../PigTV/docs/TESTING.md) | Test tiers T1–T5, who runs what, device checks, evidence rules |
| `../PigTV/docs/` | Product, design, decisions and architecture shared by both apps |

## Commands

`xcode-select` on the MacBook points at the Command Line Tools, so every Xcode command needs `DEVELOPER_DIR` (don't change the
system setting). Simulators are named, not UDIDs (they differ per Mac); the 26.5 runtimes are gone, so tests run on tvOS 27.

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

sh Tools/test.sh fast      # contract checks, then the unit tests: while developing (~1 min after the build)
sh Tools/test.sh push      # fast, then the regression UI tests (the changed tier's fallback; a resumable full run)
sh Tools/mac-gate.sh changed  # THE push gate (Mark, 19 Dec): contracts, every unit test (Apple TV), then only the UI suites the change touched on Apple TV, iPhone (Cloud's plan) and iPad, no screenshot suites (21 Dec); resumes a failed run
sh Tools/mac-gate.sh record   # record the test impact map (Tools/test-impact-map.json; hours, in a free Mac slot); commit it (test-only)
sh Tools/test.sh visual    # screenshot/appearance UI tests: before a release or a brand change
sh Tools/mac-gate.sh release  # the one full run before a TestFlight (Mark, 23 Dec): every suite and unit test on all three devices, nothing reused, then the Apple TV screenshot suites (~2 h 15); the only run that unlocks Tools/testflight.sh
sh Tools/mac-gate.sh light  # before a fix-only TestFlight (x.y.z, z above 0): unit tests, the changed areas' UI suites and the smoke tests; refuses anything that needs `release` and says why
sh Tools/test.sh all       # fast, regression and visual, on the Apple TV only
sh Tools/test.sh cloud     # the Xcode Cloud plan on an iPhone, as Cloud's Test - iOS: once before every tf tag (1.16.0)
python3 Tools/upgrade-check.py <old> <new>  # the new build installed over the old keeps the sign-in and settings (Apple TV, iPhone, iPad)
sh Tools/test.sh perf      # only the speed suites (GuidePerfUITests' GUIDE-SCROLL lines, the 1,000-channel tab switch; TESTING.md)

xcodebuild test -project PigTV.xcodeproj -scheme PigTV \
  -destination 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=27.0' \
  -only-testing:PigTVTests/RealPlaybackTests                                      # one suite
xcodebuild build -project PigTV.xcodeproj -scheme PigTV -destination 'generic/platform=iOS Simulator'   # iOS build
xcodebuild test -project PigTV.xcodeproj -scheme PigTV -only-testing:PigTVTests \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5),OS=27.0'        # iPad unit tests
sh Tools/bump-build.sh                                                            # next build number, all four configurations
```

`Tools/test.sh` builds once, runs the tiers cheapest first (stopping at the first failure) and shuts the simulator down at
the end: a booted tvOS simulator left running crash-loops its daemons and loads the Mac. Do the same (`xcrun simctl shutdown
all`) after a plain `xcodebuild test`. A new UI suite runs in the push tier unless it is listed in `VISUAL` in the script.

## TestFlight and installing on Mark's devices

**Read [`docs/RELEASING.md`](docs/RELEASING.md) before a `tf/` tag, a TestFlight upload, an app version change or an install on a
device;** its rules are as binding as these. In short: during the restructure the Mac uploads first and Xcode Cloud is the
backup (Mark, 21 Dec); every TestFlight raises `MARKETING_VERSION`, a Cloud tag goes on its own about a
minute after `main` (`sh Tools/tf-release.sh <build>`), and Mark types his Mac password himself, never in chat.

## How changes ship

**Commit to `main`; push once the batch has passed its reviews** (server D-34, D-51). Work on `main`; `git pull --rebase`
first, push with `git push origin main` after the MacBook gate and Codex review (GitHub's Apple CI is not waited for). Never force-push. Work in
batches by area (server D-35, its `AGENTS.md` › Work in batches): a batch is Swift-only where possible, each fix its own
commit and build number; the MacBook gate before every push (D-77). Session start and end follow the
server's `AGENTS.md` › Session checklist (issues first; the end-of-session docs check; ask Mark about pushed-but-open issues).

**Keep each change in one area** (Mark, 22 Dec: "ensure that we compartmentalise builds, especially cross area fixes"). A fix that
crosses areas is one commit per area, and shared code it needs is a small commit of its own, first. A build takes changes
from one area, or from areas that belong together; unrelated areas wait for their own build. Before writing to `PigBase` or
`PigState`, ask whether it can live in the area: a change there reaches every screen and runs every suite. Never move
code and change what it does in one commit.

1. Before every commit: `sh Tools/test.sh fast` passes, plus the iOS build when shared code changed. Before every
   push the MacBook gate runs (`ssh mac`, tree rsynced to `~/pigtv-build/`, never git in the Mac's checkouts) (D-77). If it
   can't run, say so; if the MacBook can't be reached, ask Mark and do not push ungated. **What it runs (Mark, 19 Dec
   2026):** `sh Tools/mac-gate.sh changed`: the contract checks and every unit test (once, on the Apple TV), then only the
   UI suites the change touched, never the screenshot suites (`VISUAL`, the visual pass's; Mark 21 Dec) (`Tools/test-impact.py`: the suites that ran a changed file in the last recording, per Apple TV, iPhone and
   iPad; it falls back to a platform's whole set when it can't judge). After a failure, fix and run `changed` again: it
   reruns the failures and what the fix touched, and reuses what passed. Before a `tf/` tag: `sh Tools/mac-gate.sh cloud`
   once on the tagged commit (Xcode Cloud's iPhone plan; the full Apple TV run caught none of Cloud's failures, which were
   all iPhone). A Mac upload
   (`Tools/testflight.sh`) needs `sh Tools/mac-gate.sh release` instead, once, on the commit: it replaces `changed`, `push` and `all` there,
   and the upload is refused unless the clone's files have the fingerprint that run tested. A fix-only version may take `light` instead,
   on top of the last `release` run that passed; `release` runs on `main` every night and finds what `light` left out.
   Re-record the map (`mac-gate.sh record`) when `select` says it is too old (60 commits) or a big change lands.
2. A commit that changes app code runs `sh Tools/bump-build.sh` (`CURRENT_PROJECT_VERSION`, both app targets) and its
   subject starts with the build number (`63: what changed`); Settings → Version identifies the installed copy.
3. Commits write `Refs maroge1990/PigTV#n`, never `Fixes`/`Closes`; issues close as the server's `AGENTS.md` › Work
   tracking says (once the build is on TestFlight, D-78).
4. GitHub CI (`.github/workflows/ci.yml`) builds, runs the contract, unit and playback tests on every push and PR, with the
   server's `test/golden` checked out. It is a backstop after the push: not blocking, not watched (D-77). A docs-only push
   skips it (D-38).
5. Device-dependent work ends with numbered device steps for Mark, a guide to what changed, not a gate (D-78). A
   simulator pass is not a device pass.

## Rules

- **Never call an AVKit-only API on tvOS without checking it exists** (a category on an AVFoundation class, e.g.
  `AVPlayerItem.externalMetadata`, `UIWindow.avDisplayManager`); AVKit is linked explicitly for tvOS
  ([`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) › Crash lessons).
- **Nothing may await before `replaceCurrentItem`/`play()` except the resolve and the audio session.**
- Every AVFoundation/KVO/notification callback is `@Sendable`/nonisolated and hops to the main actor (Swift 6). Keep pure
  helpers `nonisolated` so the Swift 5 test targets can call them.
- **New playback code gets a test in the real-playback harness** (`PigTVTests/RealPlaybackTests.swift`).
- Never send `force: true` automatically: a takeover needs an explicit choice. Browsing and focus must never acquire a provider
  stream. Preserve same-origin auth, media URL allow-listing and capability negotiation. Release-before-switch is being
  removed (server D-27, [#36](https://github.com/maroge1990/PigTV/issues/36)): the server already ends a device's previous
  stream first; change it only with that issue's fake-provider proof.
- **Test, don't ask:** builds, unit and UI tests, and driving the simulators (attach, screenshots, input) touch no real
  provider, so run them (server `docs/TESTING.md`, tiers T1–T3). Ask Mark before downloading SDKs or dependencies,
  changing the production server, or opening a real provider connection.
- Server changes are made in `../PigTV` under its `AGENTS.md`; a new endpoint this client calls needs an entry in the server's
  `APPLE_CLIENT_ROUTES`.
- The lead session may delegate to sub-agents and reviews every diff before it's committed.
- **Adversarial review:** the server's `AGENTS.md` › Reviews (Claude launches Codex itself; one round, a second only on
  a high; every fix for a finding goes back to Codex for sign-off, never Claude's own; sport and web batches fix highs
  only, D-51). For this repo the threshold is any functional change to playback, the caches or other shared
  ownership/accounting, the Top Shelf, pairing/auth, or anything the server's `docs/CLIENT-CONTRACT.md` covers; any fix
  for a review finding; or more than ~150 changed non-test lines. Docs-only and test-only commits are exempt.
- Docs describe the present and are edited in place; open work goes in issues, never in a doc.

## Gotchas

- Physical devices need development signing and the App Group `group.au.markrogers.PigTV` registered for both `PigTV` and
  `PigTVTopShelf`; without it the Top Shelf shows the static image.
- If Xcode re-saves `project.pbxproj` while you edit it by hand, check `platformFilters = (tvos)` survived on the extension's
  dependency and embed entries (the iOS build fails without it). Xcode also re-saves it with reordered lines after test runs:
  restore it, but not over an uncommitted build bump (re-run `bump-build.sh <n>`).
- `PIGTV_SYNTHETIC_TESTS=1` is listed in the scheme but not applied (the Run action's environment overrides it), and the test plans set nothing: don't rely on it to stop the test host restoring a saved real-server session.
- The simulators can overload the MacBook (one simulator job at a time; clean build folders after each run); then timing tests (e.g. `ChannelWarmerTests`) fail spuriously: rerun them
  alone, shut simulators down after a run, and don't run the server suite at the same time. `xcodebuild` can sit idle
  after a UI run while it collects diagnostics; the results are already in the log.
- In zsh, a `$VAR` holding several `-skip-testing:` arguments is not word-split.
- No secrets live in this repo; the server address and pairing are entered in the app.

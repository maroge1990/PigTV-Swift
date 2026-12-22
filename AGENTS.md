# PigTV Apple client: agent guide

The native PigTV client for Apple TV (first), iPad and iPhone: SwiftUI, a UIKit guide grid, AVFoundation playback, a Top Shelf
extension. The server is `../PigTV`, and its [`AGENTS.md`](../PigTV/AGENTS.md) is the home of everything shared by both
repos: the session checklist, work tracking in [GitHub Issues](https://github.com/maroge1990/PigTV/issues) (label
`apple`), reviews, and the test tiers. `docs/archive/` is frozen history, not instructions.

The app's code is in the local package `PigKit/`, one folder and target per area under `Sources/`, lowest first in
`Package.swift`: an area uses only those above it in that list. Shared: `PigShared` (the Top Shelf extension compiles it too),
`PigBase` (looks, words, the server's models), `PigState` (the app's state) and `PigKit` (the root: tabs, pop-ups, links).
Areas: `Sport`, `Recordings`, `Player`, `Guide`, `Search` (each `…Core`, rules and models, and `…UI`, screens) and
`SettingsUI`. `X+<Area>.swift` is the part of `X.swift` that belongs to that area. `PigTV/` holds the app target: its entry
point, asset catalog, icon and entitlements.

## Map of the docs

| File | Holds |
|---|---|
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

When Mark asks for a build on a device, sync this tree to `mac:~/pigtv-build/b3-swift` (only when no test run uses it),
then run the installer **in the Claude desktop app's Terminal panel** (`run_in_terminal`), never through Bash:
`ssh -t mac 'cd ~/pigtv-build/b3-swift && sh Tools/install-device.sh "iPad"'`. Signing needs the Mac's login keychain,
which a plain SSH session cannot unlock (`errSecInternalComponent`): the script asks for the Mac password in that tab,
and Mark types it there (tell him: open the tab, type the password, nothing shows, press Return). Never ask for the
password in chat or store it. Devices by name: `iPad`, `PiGPhone`, `Downstairs Living Room`, `Upstairs Living Room`,
`Mark Office`; on, awake, on the home network. Quote the `~` (else the local shell expands it). On the free team a
build stops opening after 7 days; installing again renews it.

TestFlight builds come only from Xcode Cloud (server D-75): once Mark says the current set of Apple builds is complete,
push an annotated `tf/<build>` tag on a commit that passed the MacBook gate; the "TestFlight release" workflow tests with
`XcodeCloud.xctestplan` (the scheme's default; the Mac and GitHub CI pass `-testPlan PigTV`), archives both apps and
uploads them. Watch the workflow's check runs on the commit (`gh api repos/maroge1990/PigTV-Swift/commits/<sha>/check-runs`);
the upload is a post-action only App Store Connect shows. Xcode Cloud numbers builds itself, so a release note gives
the version and both numbers (1.1.0, Apple 520 / TestFlight 409). One run per finished set (about an hour of the 25 free
hours a month), never per push. `Tools/testflight.sh` (Mac upload, D-64) is the last fallback, after the API start
below: it uploads under the project's build number.

The app version (Mark, 11 Dec): `MARKETING_VERSION` is x.y.z in every target and configuration, set with
`sh Tools/set-version.sh x.y.z` on the release commit before each `tf/` tag. MAJOR: a rework that needs a new server or
drops support. MINOR: a TestFlight with new features or design changes. PATCH: a fixes-only TestFlight. Every
TestFlight raises it at least one PATCH, so each version starts a fresh build-number train and the cloud's numbers
(about 409) and a Mac upload's (the project's, 510) never collide. 1.0 shipped as builds 504 and 510 (Mac uploads); the
next TestFlight (build 2, the design changes) is 1.1.0.

Pushing the tag (Mark, 11 Dec, after tf/504 and tf/510 never started a run): push `main` first, then the tag **on its
own about a minute later** (every tag that started nothing went 1–3 s after `main`; App Store Connect had no build run
for it at all, not even a cancelled one). Then check App Store Connect for the tag's run (`ciProducts/<id>/buildRuns`,
read with the Mac's key in `~/.pigtv-testflight.env`, never printed): when none exists within 5 minutes, start one
through the API (`POST /v1/ciBuildRuns` for the "TestFlight release" workflow on that tag) instead of a Mac upload.
`sh Tools/tf-release.sh <build>` does all of this once `main` is on origin: it waits a minute, pushes the annotated
`tf/<build>` tag alone (through the gate hook), watches for the run for 5 minutes and then starts one through the API
(`Tools/asc-ci.py`, run on the Mac over `ssh mac` unless the key file is local). It starts a run only after a clean
"none found" and stops on any API error or a tag on origin that differs from the local one; `sh Tools/test-tf-release.sh`
tests it offline.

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
   and the upload is refused unless the clone's files have the fingerprint that run tested.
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

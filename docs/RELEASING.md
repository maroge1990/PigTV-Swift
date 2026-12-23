# TestFlight and installing on Mark's devices

Moved here word for word from [`AGENTS.md`](../AGENTS.md) on 23 Dec 2026. These are rules, as binding as the ones there.

**During the restructure the route is the other way round** (Mark, 21 Dec 2026, decision 6 of the server's
[`restructure-plan.md`](../../PigTV/docs/specs/restructure-plan.md)): the Mac upload (`pigtv-testflight`) goes first, and Xcode Cloud
is the backup. An upload from the Mac needs one `sh Tools/mac-gate.sh release` pass on its commit (Mark, 23 Dec). Everything else below still holds.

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

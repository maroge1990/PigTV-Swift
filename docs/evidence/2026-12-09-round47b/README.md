# Round 47b screenshots (9 Dec 2026)

Taken on the Mac from PigTV-Swift 30a6203 (round 47 Codex fixes), Xcode 27 simulators, test fixtures only (no provider).

- `tvos-dark/`: Apple TV 4K (3rd generation), tvOS 27.0, the Sport UI suites (SportBannerUITests, SportFrontUITests, SportRedesignShotsUITests and the other Sport* suites).
- `tvos-light/`: the same Apple TV, SportRedesignShotsUITests with the app in light appearance (a local, uncommitted test tweak sets PIGTV_UI_TEST_APPEARANCE to light; the tvOS simulator has no light/dark switch).
- `iphone/`: iPhone 17e, iOS 27.0, the Sport* suites.

There is no Settings screenshot: SettingsUITests takes none, and it runs on tvOS only (0 tests on iPhone).

Gate results for 30a6203: iOS generic build passed; `Tools/test.sh fast` passed; tvOS Sport* UI 23 tests, 0 failures; iPhone Sport* UI 14 tests (5 skipped), 0 failures; tvOS SettingsUITests 6 tests, 0 failures; tvOS light shots 2 tests, 0 failures.

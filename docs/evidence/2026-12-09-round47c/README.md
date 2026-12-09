# Round 47c screenshots (9 Dec 2026)

Apple TV Sport front page from PigTV-Swift b737baf (live row fixedSize vertically, 140-tall tiles, 24 section gap), Apple TV 4K (3rd generation) simulator, tvOS 27.0, test fixtures only. `tv-front-down2.png` is a focused live tile, open.

- `tvos-dark/`: SportRedesignShotsUITests, dark.
- `tvos-light/`: the same suite in light appearance (a local, uncommitted test tweak sets PIGTV_UI_TEST_APPEARANCE to light).

Gate results for b737baf: iOS generic build passed; `Tools/test.sh fast` passed; tvOS SportFitUITests, SportFrontUITests, SportRedesignShotsUITests and SettingsUITests 13 tests, 0 failures; light shots 2 tests, 0 failures.

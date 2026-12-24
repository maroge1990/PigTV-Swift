# Shared parts

Used by every area, so a change here is tested everywhere. First ask whether it can live in the area.

| Looking for | File |
|---|---|
| Start, tabs, links | `PigTVApp`, `ContentView`, `LibraryView`, `LinkGate`, `AppFreshness` |
| The signed-in app; the pages' data | `AppModel`; `BrowseModel` (hands on to `GuideData`, `RecordingsData`, `SportData`), `BrowseStores` |
| Server calls and shapes | `APIClient`, `AccountSession`, `Models`, `DVRModels`; generated client: `Tools/generate-pigapi.sh` |
| What is presented over the tabs | `AppPresenter`; pop-ups `PigPopUp`, `PigPopUpHost`, `PigPopUpMotion`, `PigPopUpFlow`; the iPhone's sheet `PigPopUpSheet` |
| Loading, empty, error, offline | `PageState`, `PageStateViews`, `PagePlaceholders` |
| Looks: roles, cards, buttons, focus | `PigBrandRoles`, `CardStyles`, `TVActionStyle`, `PigFocus`, `PigChoice`, `PigSwitch`, `PigMotion`, `BrandLayout` |
| Headers, tab bar, splash | `PigRootHeader`, `PigCornerMark`, `TabBarStyle`, `TabPush`, `BrandSplash` |
| Logos and caches | `ChannelArtwork`, `PrivateCaches`, `ChannelQuality` |
| Top Shelf | `TopShelfExport`, `TopShelfCards`, `TopShelfSnapshot` (`PigShared`), the `PigTVTopShelf/` extension |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Project and targets, Concurrency, Caches, Top Shelf, Branding implementation,
Using the server contract · server [design guide](../../../PigTV/docs/DESIGN.md) for looks and words.

**Unit tests:**
- State: `AppModelObservationTests`, `ObservationTests`, `StoreObservationTests`, `BrowseModelCrossingTests`, `SharedModelRedrawTests`, `SharedFetchesTests`, `CacheTests`
- Presenting: `AppPresenterTests`, `LinkGateTests`, `PigPopUp*Tests`, `TabPushTests`
- Looks: `BrandRulesTests` (large: `grep -n 'func test'` first), `Pig*Tests`, `PageState*Tests`, `AssetSymbolsTests`, `SplashTimelineTests`
- Top Shelf: `TopShelf*Tests`; server shapes: `ContractChecks` (`sh Tools/test-contracts.sh`), `GoldenChecks`

**Screen tests:** `PigTVUITests`, `TabPushUITests`, `TabSwitchUITests`, `TouchLayoutUITests`, `PageHeaderPlacementUITests`, `BrandSplashUITests`,
`TopShelfCardsUITests`.

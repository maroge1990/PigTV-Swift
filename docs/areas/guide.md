# Guide

The TV Guide: a UIKit grid on Apple TV and iPad, on iPhone a list of what is on now upright and the grid sideways, with categories and programme cards.

| Looking for | File |
|---|---|
| The page and its focus | `GuideView`, `GuideChrome`, `GuideDayStrip` |
| The grid | `GuideGridView`, `GuideGridLayout`, `GuideGridCells`, `GuideGridSupport`; its sums `GuideGridMath` |
| Loading, paging, keeping it fresh | `GuideData`; what screens observe: `BrowseStores` (`GuideStore`) |
| Categories and headings | `GuideCategories`, `GuideHeadings` |
| Cards for a programme or channel | Apple TV `GuideTVCards`, `GuideTVCardRules`; iPad `GuidePadCards`, `GuidePadViews`, `GuidePadRules` |
| iPhone | upright `OnNowList`; sideways the grid under `GuidePhoneBand` (`GuidePhoneViews`); cards `GuidePhoneCards`; sizes and words `GuidePhoneRules` |
| Search's page and routes, Apple TV's long press | `GuidePages`, `GuideSheets`, `ProgrammeMenu`, `GuideWatchOnCard` |
| Speed readout | `GuidePerfProbe`, `GuidePerf`, `GuideSpeedReadout` |
| Fixture data | `GuideFixtures`, `GuideFixturesProduction` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Guide grid and focus model, Caches, Performance · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) §2, C-A numbers, C-X quality, C-AB categories.

**Unit tests:**
- Grid: `GuideGridMathTests`, `GuideGridStoreTests`, `GuideGridCorrectionTests`, `GuideNoJumpTests`
- Loading: `GuideFirstPageTests`, `GuideRefreshSwapTests`, `GuideExtendOffMainTests`, `GuideLoadReviewTests`, `GuideRetryPagingTests`, `CacheTests`
- Categories and headings: `GuideCategoriesTests`, `GuideHeading*Tests`, `ChannelGroupingTests`
- Cards and pages: `GuideTVCard*Tests`, `GuideTVChannelCardTests`, `GuidePadTests`, `GuidePagesTests`, `ProgrammeMenu*Tests`, `OnNow*Tests`, `GuidePhoneTests`
- Favourites: `FavouritesChipStateTests`, `FavouritesRetryTests`

**Screen tests:** `GuideGridNavigationUITests`, `GuideCategoriesUITests`, `GuideHeadingsUITests`, `GuidePagesUITests`,
`GuideFastScrollUITests`, `IPadGuideUITests`, `PhoneGuide*UITests`. Speed: `GuidePerfUITests` (`sh Tools/test.sh perf`).

**Watch for:** the grid's sideways position changes only through `GuideGridCollectionView.setX` or its animator. A timing test
that fails on a loaded Mac is run again alone (AGENTS.md › Gotchas).

# Sport

The Sport tab, a sport's pages, the banners, follows and hide-scores. The server decides what is a game; the app draws it.

| Looking for | File |
|---|---|
| The tab: which layout a device gets | `SportsLandingView`, `SportFrontView` |
| Home | `SportHomePage`, `SportHomeCards`, `SportHomePhone` (iPhone), `SportFrontPadPage` (the iPad's pig); rules `SportHomeRules`, `SportHomeColumns` |
| The iPhone's old home | `SportFrontPhonePage`, `SportFrontPhoneCards`, `SportPhoneModels` |
| Banners | `SportFrontBanners`; `SportFrontBannerModels`, `SportFrontBannerRules` |
| Home's data and refresh | `SportFrontModel`, `SportFrontModels`, `SportData` |
| Full lists: Live now, Coming up | `SportLiveGrid`, `SportListFilter`, `SportScheduleViews`; `SportLiveGridRules`, `SportListCardRules`, `SportScheduleRules`, `SportUpcomingPaging`, `SportPlannedRecord` |
| A game card, its colours, its long press | `SportGameCard`, `SportCardTint`, `SportsGameModels`, `SportHoldMenu` |
| A sport's pages (iPhone only) | `SportPages`, `SportPageView`, `SportPageParts`; `LeaguePageModel`, `NFLPageModel`, `F1PageModel`, `CricketPageModel`, `SportEventsPageModel` |
| Follows | `SportFollowSettingsView`, `SportFollowSettingsModel`, `SportFollowModels`, `SettingsSportHomeView`, `SettingsSport` |
| Loading shapes, line art, sizes | `SportSkeletonViews`, `SportSkeletonModels`, `SportLineArt`, `SportMetrics` |
| "Watch on…" for a guide event | `SportModel`, `SportModels`, `SportChannelCard` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Sport, and Settings › Sport · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) C-I events, C-R home, C-Z banners, C-U follows, C-AC upcoming, C-AA skeleton,
C-P/C-Q/C-S/C-T/C-V pages.

**Unit tests:**
- Home: `SportHomeRulesTests`, `SportHomeColumnsTests`, `SportHomePhoneTests`, `SportFrontTests`, `SportFrontLayoutTests`, `SportFrontPhoneTests`
- Banners: `SportFrontBannersTests`
- Lists and cards: `SportScheduleRulesTests`, `SportUpcomingPagingTests`, `SportPlannedRecordTests`, `SportLiveGridRulesTests`, `SportCard*Tests`, `SportListFilterTests`
- Pages: `SportPage*Tests`, `CricketPageTests`, `F1PageTests`, `NFLPageTests`, `SportEventsTests`
- Follows, hidden scores: `SportFollowTests`, `SettingsSport*Tests`, `SportSpoiler*Tests`, `SportHideScoresWriterTests`

**Screen tests:** `SportHomeUITests`, `SportFrontUITests`, `SportUpcomingUITests`,
`SportSettingsUITests`, `IPadSport*UITests`, `SportPhoneFrontUITests`, `PhoneUprightUITests`.

**Watch for:** a score must never show where scores are hidden. Recording a game belongs to [Recordings](recordings.md).

# Sport

The Sport tab, a sport's pages, the banners, follows and hide-scores. The server decides what is a game; the app draws it.

| Looking for | File |
|---|---|
| The tab: which layout a device gets | `SportsLandingView`, `SportFrontView` |
| Home on Apple TV and iPad | `SportHomePage`, `SportHomeCards`, `SportFrontTVPage`, `SportFrontPadPage`; rules `SportHomeRules`, `SportHomeColumns` |
| Home on iPhone | `SportFrontPhonePage`, `SportFrontPhoneCards`, `SportPhoneModels` |
| Banners | `SportFrontBanners`; `SportFrontBannerModels`, `SportFrontBannerRules`, `SportBannerPad` |
| Home's data and refresh | `SportFrontModel`, `SportFrontModels`, `SportData` |
| Full lists: Live now, Coming up | `SportLiveGrid`, `SportListFilter`, `SportScheduleViews`; `SportLiveGridRules`, `SportListCardRules`, `SportScheduleRules`, `SportUpcomingPaging`, `SportPlannedRecord` |
| A game card, its colours, its long press | `SportGameCard`, `SportCardTint`, `SportsGameModels`, `SportHoldMenu` |
| A sport's pages | `SportPages`, `SportPageView`, `SportPageParts`; `LeaguePageModel`, `NFLPageModel`, `F1PageModel`, `CricketPageModel`, `SportEventsPageModel` |
| Follows | `SportFollowSettingsView`, `SportFollowSettingsModel`, `SportFollowModels`, `SettingsSportHomeView`, `SettingsSport` |
| Loading shapes, line art, sizes | `SportSkeletonViews`, `SportSkeletonModels`, `SportLineArt`, `SportMetrics` |
| "Watch on…" for a guide event | `SportModel`, `SportModels`, `SportChannelCard` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Sport, and Settings › Sport · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) C-I events, C-R home, C-Z banners, C-U follows, C-AC upcoming, C-AA skeleton,
C-P/C-Q/C-S/C-T/C-V pages.

**Unit tests:**
- Home: `SportHomeRulesTests`, `SportHomeColumnsTests`, `SportFrontTests`, `SportFrontLayoutTests`, `SportFrontPhoneTests`, `SportPadHomeLayoutTests`
- Banners: `SportFrontBannersTests`, `SportBannerSessionBoxTests`
- Lists and cards: `SportScheduleRulesTests`, `SportUpcomingPagingTests`, `SportPlannedRecordTests`, `SportLiveGridRulesTests`, `SportCard*Tests`, `SportListFilterTests`
- Pages: `SportPage*Tests`, `CricketPageTests`, `F1PageTests`, `NFLPageTests`, `SportEventsTests`
- Follows, hidden scores: `SportFollowTests`, `SettingsSport*Tests`, `SportSpoiler*Tests`, `SportHideScoresWriterTests`

**Screen tests:** `SportHomeUITests`, `SportFrontUITests`, `SportBannerUITests`, `SportUpcomingUITests`, `SportPagesUITests`,
`SportSettingsUITests`, `IPadSport*UITests`, `SportPhoneFrontUITests`.

**Watch for:** a score must never show where scores are hidden. Recording a game belongs to [Recordings](recordings.md).

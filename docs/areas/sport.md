# Sport

The Sport tab, follows and hide-scores. The server decides what is a game; the app draws it.

| Looking for | File |
|---|---|
| The tab: which layout a device gets | `SportsLandingView`, `SportFrontView` |
| Home | `SportHomePage`, `SportHomeCards`, `SportHomePhone` (iPhone), `SportFrontPadPage` (the iPad's pig); rules `SportHomeRules`, `SportHomeColumns` |
| Banners' data (a Top Shelf link, a recording's game) | `SportFrontBannerModels`, `SportFrontBannerRules`; `SportFrontBanners` (what a press does) |
| Home's data and refresh | `SportFrontModel`, `SportFrontModels`, `SportData` |
| Full lists: Live now, Coming up | `SportLiveGrid`, `SportListFilter`, `SportScheduleViews`; `SportLiveGridRules`, `SportListCardRules`, `SportScheduleRules`, `SportScheduleMemo`, `SportUpcomingPaging`, `SportPlannedRecord` |
| A game card, its colours, its long press | `SportGameCard`, `SportCardTint`, `SportsGameModels`, `SportHoldMenu` |
| Pages' data, no page draws it since the sport pages went | `LeaguePageModel`, `NFLPageModel`, `F1PageModel` (also Hide scores), `CricketPageModel`, `SportEventsPageModel` |
| Follows | `SportFollowSettingsView`, `SportFollowSettingsModel`, `SportFollowModels`, `SettingsSportHomeView`, `SettingsSport` |
| Shared rows' words, line art, sizes | `SportSkeletonModels`, `SportPageParts`, `SportLineArt`, `SportMetrics` |
| "Remind me" at the start | `AppModel.remindWhenStarts` (PigState; looks the game up again: `SportStartCheck`), `WatchReminderAlert` (PigKit) |
| "Remind me" and the server's alert | kept by the server too (`AppModel.tellServer`); with the app open only the question shows: `ReminderAlerts` (PigState) |
| "Watch on…" for a guide event | `SportModel`, `SportModels`, `SportChannelCard` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Sport, and Settings › Sport · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) C-I events, C-R home, C-Z banners, C-U follows, C-AC upcoming, C-AA skeleton,
C-P/C-Q/C-S/C-T/C-V pages.

**Unit tests:**
- Home: `SportHomeRulesTests`, `SportHomeColumnsTests`, `SportHomePhoneTests`, `SportStartGapTests`, `SportFrontTests`, `SportFrontLayoutTests`, `SportFrontPhoneTests`
- Banners: `SportFrontBannersTests`
- Lists and cards: `SportScheduleRulesTests`, `SportScheduleMemoTests`, `SportUpcomingPagingTests`, `SportPlannedRecordTests`, `SportLiveGridRulesTests`, `SportCard*Tests`, `SportListFilterTests`
- Pages: `SportPage*Tests`, `CricketPageTests`, `F1PageTests`, `NFLPageTests`, `SportEventsTests`
- Remind me: `WatchReminderTests`, `SportStartCheckTests`
- Follows, hidden scores: `SportFollowTests`, `SettingsSport*Tests`, `SportSpoiler*Tests`, `SportHideScoresWriterTests`

**Screen tests:** `SportHomeUITests`, `SportFrontUITests`, `SportUpcomingUITests`, `SportSeasonUITests`,
`SportSettingsUITests`, `IPadSport*UITests`, `PhoneUprightUITests`, `WatchReminderUITests`.

**Watch for:** a score must never show where scores are hidden. Recording a game belongs to [Recordings](recordings.md).

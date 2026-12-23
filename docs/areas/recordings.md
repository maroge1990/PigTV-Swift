# Recordings

The Recordings tab, the Record pop-up, rules, and downloads to an iPad or iPhone. The server records; the app asks and shows.

| Looking for | File |
|---|---|
| The page | `RecordingsView`; Apple TV `RecordingsTV`, iPad `RecordingsPad`; `RecordedPage` (its iPhone parts `RecordedPhone`), `ScheduledSection`, `ScheduledRows` |
| Its data; what is shown first | `RecordingsData`, `RecordingsHome`; `RecordedRules`, `ScheduledRules` |
| The Record pop-up | `RecordPage`; rules `RecordPopUpRules` |
| Play, watched, delete, cancel, undo | `RecordingActions`, `RecordingsHome` (removals not yet confirmed) |
| One recording's page and details | `RecordingView`, `DetailScreens`, `DetailComponents`, `ProgrammeTags` |
| Progress and marks | `RecordingProgress`, `PigRecordingMark` |
| Downloads | `RecordingDownloads`, `RecordingDownloadsView` |
| The server's recording and rule shapes | `DVRModels` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Screens (`grep -n -i record`), Recording player · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) C-M rules, clashes, cancel and rows; C-N artwork; C-L watching while it records.

**Unit tests:**
- Record: `RecordPage*Tests`, `RecordPopUpRulesTests`, `RecordSheetTests`, `RecordPress*Tests`, `RecordAfter*Tests`, `QuickRecordPressReadTests`
- Schedules, clashes, rules: `Schedule*Tests`, `ScheduledRulesTests`, `RecordingClash*Tests`, `RecordingRuleActionTests`, `RecordingMoveTests`
- Cancel, delete, undo: `RecordingCancelCommittedTests`, `RecordedDeleteTests`, `RecordingUndoTests`, `Reconcile*Tests`, `Cancelling*Tests`, `RefusedAiring*Tests`
- The page: `RecordingsHome*Tests`, `RecordingsTVTests`, `RecordingsPadTests`, `RecordingsRowsTests`, `RecordedRulesTests`, `RecordingsPhoneTests`, `WatchedToggle*Tests`
- Downloads: `RecordingDownloadsTests`, `RemoveDownloadUndoTests`

**Screen tests:** `RecordingsUITests`, `RecordPageUITests`, `IPadRecordingsUITests`.

**Watch for:** the server sends some times in milliseconds and some in seconds. Playing a recording is in [Player](player.md).

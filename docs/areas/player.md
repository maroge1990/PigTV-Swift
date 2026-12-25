# Player

Live TV, live sport and recordings play in PigTV's own players on every device.

| Looking for | File |
|---|---|
| Starting, switching, recovering, stopping a play | `PlaybackModel` (the owner), `PlaybackFallback`, `PlaybackCapabilities` |
| The Apple TV player | `CustomPlayer`, `PlayerTVViews`, `PlayerRemoteInput`; rules `PlayerTVModel` |
| The iPad player | `PadPlayerChrome`, `PadPlayerViews`; rules `PadPlayerModel` |
| The iPhone player (the iPad's, as a slim card) | `PlayerPhone` |
| Scrub bar and press on touch; Picture in Picture, turning | `PlayerExtras`; `PlaybackWindow` |
| Buttons, tracks, shared parts | `PlayerButtons`, `PlayerShared` |
| The card while a channel tunes | `TuningCardContent` |
| Recordings playing | `RecordingPlayer`, `RecordingPlayback`, `RecordingTouchChrome`; `RecordingResume`, `RecordingThumbnails`, `PlayerThumbnailStore` |
| Frame rate and HDR on the TV | `DisplayMode`, `DisplayModeHold` |
| Stream info, warming the next channel | `StreamInfo`; `ChannelWarmer` |

**Before a change:** read AGENTS.md › Rules (nothing awaits before `play()`; no AVKit-only call on tvOS unchecked; never `force: true`
by itself). New playback code gets a test in `RealPlaybackTests`. Always the Codex review.

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Player, Recording player, Labs and stream info, Crash lessons, Concurrency · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) §2, C-B errors, C-J provider, C-L watching while it records, C-W live pause.

**Unit tests:**
- Playing for real: `RealPlaybackTests`, `PlaybackLifecycleTests`, `PlaceholderFallbackTests`, `ProviderFailoverTests`
- Controls: `PlayerTVModelTests`, `PadPlayerModelTests`, `PlayerPhoneTests`, `PlayerButtonsTests`, `LiveViewingTests`, `PlayerSharedTests`, `PlayerRowPanelTests`, `PlayerGamesTests`
- Tracks and quality: `PlayerTrackKeyTests`, `PlayerQualityListTests`, `StreamInfoTests`
- Tuning, display, turning: `PlayerTuningCardTests`, `PlayerCoverTests`, `DisplayMode*Tests`, `OrientationLockTests`
- A call or Siri, the sound: `PlaybackInterruptionTests`, `PlayerAudioSessionTests`
- Recordings: `RecordingStopTests` (stopping, ending), `RecordingPlaceTests`, `RecordingResumeTests`, `RecordingThumbnailsTests`; warming: `ChannelWarmerTests`

**Screen tests:** `PlayerButtonsUITests`, `PlayerTuning*UITests`, `PlayerSlowStartUITests`, `PadPlayerUITests`, `TouchPlayerButtonsUITests`,
`OutsidePlayUITests`, `ReturnFromBackgroundUITests`.

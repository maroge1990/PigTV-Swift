# Search, Settings and sign-in

| Looking for | File |
|---|---|
| Search tab | Apple TV `SearchTab`, iPad `SearchTabPad`; results and order `LibrarySearch`, `LibrarySearchModels`; from the Guide `AppSearchHost` |
| Settings | `SettingsView` (menu and pages), iPad `SettingsPad` |
| Settings › Sport | `SettingsSportHomeView`, `SportFollowSettingsView`; see [Sport](sport.md) |
| Sign in and pairing | `SignInView`; keeping the sign-in: `KeychainStore`, `AppModel` |
| Labs switches | `Labs` |
| Licence reminders | `ProviderReminders`, `ProviderReminderModel` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Settings, Sign in and Offline; Settings › Sport; Labs and stream info · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) §1 flags, C-Y search, C-U follows, C-K reminders, C-F Labs.

**Unit tests:**
- Search: `LibrarySearchTests`, `SearchTabListTests`, `SearchPadLayoutTests`
- Settings: `SettingsMenuTests`, `SettingsPadTests`, `SettingsRecordingLoadTests`, `SettingsSport*Tests`
- Sign in: `SignIn*Tests`, `SessionTeardownTests`, `MinimumServerTests`, `ClientIdentityTests`

**Screen tests:** `SearchTabUITests`, `IPadSearchUITests`, `SettingsUITests`, `IPadSettingsUITests`, `SettingsSportPopUpsUITests`, `SignInUITests`,
`OfflineUITests`.

**Watch for:** pairing and sign-in always need the Codex review (AGENTS.md › Rules).

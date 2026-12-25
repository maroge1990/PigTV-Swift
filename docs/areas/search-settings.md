# Search, Settings and sign-in

| Looking for | File |
|---|---|
| Search | Apple TV `SearchTab`, iPad `SearchTabPad`, iPhone `SearchPhone` (over the tabs, opened in `LibraryView`); what both touch pages share `SearchTouchModel`; results and order `LibrarySearch`, `LibrarySearchModels` |
| Settings | `SettingsView` (menu and pages), iPad `SettingsPad`, iPhone `SettingsPhone` (its menu, a page's header) |
| Settings › Sport | `SettingsSportHomeView`, `SportFollowSettingsView`; see [Sport](sport.md) |
| Sign in and pairing | `SignInView`; keeping the sign-in: `KeychainStore`, `AppModel` |
| Labs switches | `Labs` |
| Licence reminders | `ProviderReminders`, `ProviderReminderModel` |

**Read as needed:** [`ARCHITECTURE.md`](../ARCHITECTURE.md) › Settings, Sign in and Offline; Settings › Sport; Labs and stream info · server
[contract](../../../PigTV/docs/CLIENT-CONTRACT.md) §1 flags, C-Y search, C-U follows, C-K reminders, C-F Labs.

**Unit tests:**
- Search: `LibrarySearchTests`, `SearchTabListTests`, `SearchPadLayoutTests`, `SearchPhoneTests`
- Settings: `SettingsMenuTests`, `SettingsPadTests`, `SettingsPhone*Tests`, `SettingsRecordingLoadTests`, `SettingsSport*Tests`
- Sign in: `SignIn*Tests`, `SessionTeardownTests`, `MinimumServerTests`, `ClientIdentityTests`

**Screen tests:** `SearchTabUITests`, `IPadSearchUITests`, `SettingsUITests`, `IPadSettingsUITests`, `SettingsSportPopUpsUITests`, `SignInUITests`,
`OfflineUITests`, `OfflineTouchUITests`.

**Watch for:** pairing and sign-in always need the Codex review (AGENTS.md › Rules).

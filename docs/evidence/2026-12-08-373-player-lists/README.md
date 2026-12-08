# #373: the player's two lists on Apple TV and iPad (build 419, 8 Dec 2026)

T3 screenshots from the Mac simulators, on the offline player fixture: `PIGTV_UI_TEST_SCREEN=player-games`,
`PIGTV_UI_TEST_GAME_CHANNELS=1` (the game playing is on three channels), `PIGTV_UI_TEST_MEDIA` a local test movie
(`Tools/generate-brand-review-media.sh`). The Other channels panel adds `PIGTV_UI_TEST_LIST=other-channels`.

| Shot | Shows |
|---|---|
| `appletv-list-live-games.jpg` | Apple TV 4K: Up opens the list on Live games (left tab), the other live games with scores, the game playing marked. |
| `appletv-list-other-channels.jpg` | After Right: Other channels, the channels showing the game (Fox Footy 504, playing; beIN Sports 1; HBO). |
| `appletv-list-back-to-live-games.jpg` | After Left: back on Live games. |
| `ipad-landscape-live-games-panel.jpg` | iPad Pro 13-inch landscape: the Live games side panel, its backdrop fading into the picture; the top bar's two pills. |
| `ipad-landscape-other-channels-panel.jpg` | The same with the Other channels panel. |

Codex adversarial review, round 1: 3 mediums. Fixed: the TV heading when the open section empties (M2) and the iPad
rows' edge fade under Reduce Transparency (M3). M1 (the TV cursor held by index across a live refresh) predates this
batch and is logged on maroge1990/PigTV#373. Sign-off of the fixes: approve, no findings.

The first T3 run caught Other channels on Apple TV still drawing the live games' rows; fixed with the column's
`.id(listSection)` before these shots.

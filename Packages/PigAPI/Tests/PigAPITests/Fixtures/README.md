# PigAPITests fixtures

All from PigTV commit `f9913ef0266562dd2448da24a7e2d5df6a5f1413` (Tools/server-contract.rev). Refresh them when that commit moves.

| File | Source |
|---|---|
| library-guide.json | test/golden/library-guide.json |
| playback-resolve-200.json | test/golden/playback-resolve-200.json |
| playback-resolve-409.json | test/golden/playback-resolve-409.json |
| recordings.json | test/golden/recordings.json |
| sports-pages-preferences.json | test/golden/sports-pages-preferences.json |
| sports-page-f1.json | test/golden/sports-page-f1.json |
| sports-page-nfl.json | test/golden/sports-page-nfl.json |
| auth-me.json | test/fixtures/real-shaped/auth_me.json |
| library-favourites-empty.json | test/fixtures/real-shaped/library_favourites.json |
| library-favourites-200.json | test/openapi-contract.test.js BRANCHES: favourites, a measured channel with an unknown frame rate |
| library-guide-unnumbered.json | test/openapi-contract.test.js BRANCHES: guideChannelRow(), unnumbered channel with no stable identity |
| playback-resolve-200-direct.json | test/openapi-contract.test.js BRANCHES: a direct decision |
| playback-resolve-409-recording.json | test/openapi-contract.test.js BRANCHES: recording-in-progress conflict, fractional endsAt |
| auth-login-200.json | no golden; shaped as server/routes/auth.js answers POST /api/auth/login |

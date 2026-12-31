# Changelog

## 1.1.12 (Android version code 25, iOS build 15), 2026-12-31

- **More Games cross-promotion refresh (`data/config/cross_promo.json`, 20 locales):** replaced draft titles (`LiShi Block`, `LiShi Jigsaw`) with our 3 store-approved sister games (`Garden Guardians`, `Catchi`, `Riftstrike`, 100 bonus coins each), fixed `Garden Guardians` Android package ID (`com.gardenguardians`), and updated `more_games_sub` and all game descriptions across all 20 locales.
- **Touch scrolling across every dialog and screen:**
  - Upgraded `TouchScroll` with `scroll_deadzone = 10`, pass-through `mouse_filter` for `ColorRect`/`TextureRect`/`Label`/`RichTextLabel` in addition to buttons and panels, and a `ready` hook so child `_ready()` cannot restore `MOUSE_FILTER_STOP`.
  - Switched `MoreGamesDialog` (with taller `0.54` viewport scroll height and `SCROLL_MODE_AUTO`), `DailyRewardsDialog`, and `BloomPassDialog` to `TouchScroll`.
  - Fixed non-interactive `BoardView` previews (`StudioScreen` Create tab) to use `MOUSE_FILTER_IGNORE` so drags over the board preview scroll smoothly.
  - Added compact-height (`< 860`) scrolling on `HomeScreen` so short 3:4 screens (e.g. iPads) scroll cleanly without clipping the bottom navigation bar.

## 1.1.11 (Android version code 24, iOS build 13), 2026-12-31

- **Calm, timer-free Zen gameplay:** removed the 3-second combo countdown (`COMBO_WINDOW_MS`) and replaced it with timer-free Harmony Flow (solo combo grows on clean pairs, resets after two unmatched picks; Duet chain combo unchanged). The win multiplier bar is now a calm static bonus offer from level 5+; tray danger uses calm amber instead of red flashing; fail feedback is muted; full-tray rescue no longer breaks the win streak.
- **Removed Auto-Finish:** the Auto-Finish button and board/session helpers are gone; players match every pair themselves.
- **Smoother first minutes:** Boot goes straight into Level 1 with an inline, non-blocking guide (no 5-screen tutorial, no pre-level popup, consent deferred until after Level 1 or Home). Levels 1–3 are rebuilt 2-layer 3D boards with dead-end-free solver verification; stars recalibrated so a clean board always earns at least 2 stars.
- **Retention & store-release polish:** cumulative never-resetting play days, earlier Bloom discoveries (2/5/9/14 Lights), Sakura theme at 6 Lights, progressive Home disclosure, interstitials start at level 9 with spacing, notifications prompt at level 6, native In-App Review prompt at levels 12/28, and fixed early analytics grant/cloud flags.
- **Readability & performance:** win modal text/RTL fixes (no clipped Hebrew, no unnecessary scrolling), native Android/iOS In-App Review plugin, lazy SFX loading and bilinear texture filtering for faster startup.
- Store listings and release notes updated in all 20 locales; Android release uploaded to Play production (100% rollout, update priority 5) and iOS submitted with 100% immediate release.

## 1.1.10 (Android version code 23), 2026-12-30

- **Standing & League Transparency Polish:** replaced personal-style rival names with game-themed Mahjong/Garden handles (`JadeFox`, `Lotus88`, `BambooZen`, etc.), updated per-board solve copy to transparent board-mastery percentages across all 20 locales, added an offline-benchmark note in `StandingDialog`, and synchronized `PRIVACY_AND_COMPLIANCE.md` and `mahjong.bylishi.com/privacy/`.

## 1.1.9 (Android version code 22), 2026-12-29

- **Player Standing, Percentile & 50-Player Division Leaderboards (`StandingService`, `StandingDialog`):**
  - Upward-only Harmony points earned from completed levels (world, stars, no-hint mastery) and Daily Puzzles — timer-free, never lost on breaks or retries.
  - 6 themed leagues (Blossom, Bamboo, Lotus, Pearl, Jade, Grandmaster), each with a 50-player bracket, customizable local nickname & Mahjong tile emblem, auto-scroll to the player's row, and exact points-to-pass-next-rival motivation.
  - Global `Top X%` / `Ahead of Y%` curve (supporting remote overrides via `MonetizationConfig`) and adaptive per-board quality percentile on the win modal and Daily Puzzle screen/share card.
- **Monetization Control Center & Native LevelPlay Updates:** signed remote config (`MonetizationConfigService`), batched telemetry (`MonetizationTelemetryService`), remote cross-promo campaigns, and updated `LevelPlayBanner` Android/iOS bridges.

## Unreleased

- **Appetize:** the standalone iOS zip is an arm64 simulator build with LevelPlay
  (ironSource) linked. Meta's `FBAudienceNetwork` binary is device-only, so it is left
  out of this zip. The previous zip stubbed ads out because the stock Godot simulator
  library is x86_64 only and IronSource has no x86_64 slice.

## 1.1.4 (Android version code 17), 2026-11-25

- **iOS ads:** point the iOS build at the LevelPlay app that is linked to App Store id
  `6824438042` (`29de696ad`) so the ironSource bidder can fill. Production stats on the old
  temp key showed Meta-only checks with zero fill and no ironSource participation; Android was
  already fine on `28d197415` and is unchanged.

## 1.1.3 (Android version code 16), 2026-11-24

- **Shop scroll:** keep the shop list position when ads or the store catalog finish loading, so
  the screen no longer jumps back to the top mid-scroll.

## 1.1.2 (Android version code 15), 2026-11-24

- **iOS Meta ads:** add `FacebookAppID` and `FacebookClientToken` to the iOS Info.plist so
  Meta Audience Network can fill through LevelPlay (Android already had both in the plugin
  manifest).

## 1.1.1 (Android version code 14), 2026-11-23

- **Pearl Coast redesign:** new world pack under `art/lishi_worlds/pearl_coast/`
  (`tools/import_pearl_coast.ps1`) — world/gameplay backgrounds, level nodes, chapter badge and
  Bloom props. Pearl Coast is now a pack world like Jade/Sunset/Frost; legacy
  `pearl_coast_original_art` backgrounds removed.

## 1.1.0 (Android version code 13), 2026-11-14

- **Google Play:** uploaded to production (full rollout, in Google's review) on 2026-11-14, signed
  with the upload key; release notes in 11 listing languages (`publish-play-release.mjs` in the
  site folder). Play went from 0.1.10 straight to 1.1.0, so its notes also name Play Together and
  Board Studio. The Play listing text (title, short and full description, 11 languages) was
  replaced the same day with the 1.0/1.1 text from `docs/STORE_LISTINGS` (`publish-play-listing.mjs`
  in the site folder); its graphics and screenshots are still the 0.1.x ones.
- **App Store:** not submitted; waits for the review of 1.0.0.

- **600 levels: every world has 100 (owner request 2026-11-14).** Each world keeps its 50 boards
  from 1.0 in the same order, then 50 new ones (300 new levels). 1.0 level `50(w-1)+k` is now
  level `100(w-1)+k` (`LevelCatalog.new_id`).
  - The new halves are built by `tools/build_levels.gd --range=w1..w6`. Each starts where the
    world's level 50 ends and ramps 40% of the way to where the next world's 1.0 levels end (the
    last world extends its own climb), so every world ends a little harder and the next one opens
    with a short breather. Reports: `docs/reports/levels_w<N>_051_100.md`.
  - From world 3 on, random play is stuck on almost every board, so those worlds also ramp on a
    new careful-player measure, `DifficultyAnalyzer.skilled_fail_rate` (stored as
    `metrics.skill_fail_rate` on the new levels).
  - Tile floors follow each level's place on the 1.0 scale (`LevelCatalog.legacy_position`).
  - The game reads one minified file per world, `data/levels/world_1.json` … `world_6.json`,
    written by the new `tools/build_catalog.gd`. `test_levels` checks that the files still match
    their sources. The source files (`data/levels/levels_*`) no longer ship in the app
    (`export_presets.cfg` exclude filter).
- **Save schema 6** (`GameState.migrate_level_ids`, runs once). Every saved level number moves to
  the new numbering:
  - completed levels with their stars and scores, Lights, first-clear coin and win-double grants,
    the streak attempt, and a level board in progress (it resumes on its new number);
  - a world a 1.0 player had reached stays open (`progress.open`), and Play continues after the
    furthest level completed (`GameState.next_level`);
  - themes and tile backs earned at their 1.0 unlock levels stay earned (`cosmetics.granted`);
  - players from 1.0 see a one-time note about the new levels on Home (10 languages).
- **Unlocks and rewards follow the worlds:**
  - first-clear coins are 20/30/40/50/60/70 per world (1.0 paid nothing past level 300);
  - Crystal Nocturne's tile theme now unlocks at level 200, the end of world 2;
  - the tile backs of worlds 4-6 unlock at levels 400, 500 and 600;
  - finishing a world doesn't announce the next one again when it was already open.
- **Fixed: closing and reopening the game reset the win streak and dropped a level in
  progress.** 1.0.0 wrote save envelope version 2 around schema-5 data, and loading trusted the
  envelope, so the v<3 and v<4 migration steps ran again on every launch. The payload's own
  version now wins, and envelopes carry it (`SaveService`). Regression tests in `test_services`.
- **Store text for 1.1.0** (`tools/store_listings/build_listings.js`): "600 levels in 6 worlds",
  and What's New / release notes in 10 languages. `publish-asc.mjs` (site repo) takes
  `--version=`, adds What's New, and opens the next version only when none is in review.

## 1.0.0 (Android version code 12), 2026-11-14

- **Play Together (new):** two players share one phone, one board and one tray, and take turns
  one tile at a time. Whose turn it is comes from the move history (`DuetTurns`), so Undo,
  rewinding, saving and resuming stay in step. Finishing the pair whose twin your partner put in
  the tray is a Team-up (+5). Combos are chains of consecutive matches (a phone hand-off would
  break a 3-second window). A turn bar, a "Pass to …" cue and a short input pause at each change;
  dots under tray tiles show who placed them. Names and colours stay on the device. Easy / Medium /
  Hard boards are Studio presets, made and proven winnable on a worker thread. Helpers are free
  with a small allowance per board (`economy.json` `free_play_limits`); no coins, ads after the
  board, Lights, streak, levels or Daily Tasks are touched (`BoardController.tracked()`).
- **Board Studio (new):** choose one of 10 shapes, tiles, layers, width and style with a live
  preview of the exact shape; Check & Play builds the faces and proves the board can be cleared
  (adjusting the variation or a few tiles when needed). Every board has a share code
  `LS-XXXX-XXXX` (Crockford base-32, Luhn mod-32 check character, forgiving input, localized
  errors). My boards keeps up to 30 codes (own and friends'). A code rebuilds the same board on
  every device and version: seeds, area and generator settings are pinned in `StudioBoard`, and
  5 fingerprints are pinned in `tests/test_studio_code.gd`.
- **Home:** Play Together and Board Studio cards (with "New" chips) under the Play button.
- **Save schema 5:** separate resume slots for Play Together and Studio boards, so neither can
  replace a level in progress. Duet and Studio sections are added on load.
- **Release polish:** About shows only the app name and version (the content build id is debug
  only); the disabled analytics switch is hidden; the shop shows real-money products and Restore
  only where the store has them (no "isn't available in this version" text); a real gear icon
  for Settings; podspec homepages point to mahjong.bylishi.com.
- 107 new strings in all 10 languages; Router screens `duet`, `studio`, `freeplay`.
- Tests: `test_studio_code.gd` (14) and `test_duet.gd` (13). ScreenshotTour `--together` captures
  the new screens.

## 0.1.10 (build 11), 2026-10-22

- **Real layered boards (owner request 2026-10-22):** boards no longer look like a flat grid.
  The geometry, the content and the renderer changed together:
  - **Stacked projection** (`BoardFit`, new `BoardProjection`): every tile shows its face plus a
    bottom side (the art's thickness band) and a right side (new, a darker ivory lip and jade
    back). Each layer up is drawn one tile thickness up-left, so a tile resting on others shows
    their sides beneath it and a half-offset tile visibly straddles two or four tiles. Same-layer
    tiles sit one face apart with a hairline gap. Raised tiles drop a soft contact shadow; lower
    layers are shaded slightly darker (6% per layer, was 7%).
  - **Draw order** is layer by layer, lowest first (then `gx + gy`), so a higher tile is never
    drawn behind a lower one and a neighbour always covers the side it hides. Tested on shipped
    boards: no tile is drawn over one physically in front of it.
  - **Touch**: a tap picks the front-most tile whose face or sides contain it (never a shadow
    or transparent padding, never a lower tile through a higher one). Blocking is unchanged:
    nothing on top and the left or right side open.
  - **Layout templates** (new `LayoutTemplates`, "tpl-1"): ten structure families (pyramid,
    ziggurat, turtle, bridge, cross, twin, frame, brick, terraces, ridge) built from a ground
    shape and explicit per-layer rules with half-tile offsets, every upper tile resting on the
    layer below, mirror-symmetric, then carved to the level's tile count. They replace the dense
    grids of `LayoutGenerator.generate_dense` (removed).
  - **Levels 4-300 rebuilt** from templates (`levels-4-50-v6`, `levels-51-150-v10`,
    `levels-151-300-v3`): 2-3 layers in world 1, 3-5 later, 4-5 from 151. Same tile counts
    floor, screen-fill and tile-size gates, validation (witness + solver, tray witness) and
    difficulty ordering. Daily boards are templates too (`daily-5`). Progress is kept by level
    number; a board saved mid-game on an old layout starts fresh (layout fingerprint).
  - **Performance:** each tile's shadow, sides and face are one drawn canvas item, so a whole
    board batches: 21 draw calls for a full frame with a 136-tile board (separate TextureRects
    measured ~520), and about 30% fewer nodes.
  - Debug builds: `--board-debug` tags every tile with its layer and free / side-blocked /
    covered state; the screenshot tour gains `--layouts=` (template boards) and `--picks=N`.
  - New `tests/test_board_layout.gd` (20 tests); board tests updated for the new projection.
    Full suite: 165 passed. Validator: 300/300 levels, 60/60 daily boards. Smallest tile across
    levels 4-300 is 91 px, least screen fill 93%.
  - Before/after captures of the running game (several phone sizes, Hebrew, debug overlay) in
    `docs/screenshots/layered_boards/`.
  - Levels 1-3 (the supplied pack's flat boards) and the tutorial boards are unchanged.

## 0.1.9 (build 10), 2026-10-22

- **Boards grow with the journey (owner request):** later levels no longer fall back to small
  boards (level 24 had 26 tiles). `LevelCatalog.min_tiles` sets a floor rising from 24 tiles at
  level 4 to 60 at 50, 64-112 over 51-150 and 112-128 over 151-300; all three builds apply it
  (`levels-4-50-v5`, `levels-51-150-v9`, `levels-151-300-v2`) and `test_levels` enforces it.
  Every level from 4 to 300 is a new board; progress is kept by level number.

## 0.1.8 (build 9), 2026-10-21

- Closed-testing build of the 0.1.7 game: levels 151-300 in three new worlds, and tile backs
  earned by finishing them.

## 0.1.7 (build 8), 2026-10-21

- **150 new levels (151-300) in three new worlds (owner request):** Jade Bamboo Valley
  (151-200), Sunset Lotus Palace (201-250) and Frostlight Village (251-300), with art from the
  owner's "Three New Worlds" pack (`tools/import_lishi_worlds.ps1` → `art/lishi_worlds/`).
  - Harder through traps, same big tiles: 96-144 tiles, 4-6 layers, less ground, twins placed
    far apart. Random-play dead-end rate climbs from 0.88 (level 150) to 1.00, score from 90 to
    111, average layers from 4.3 to 5.4. Same gates as 4-150 (tiles ≥ 84 px, ≥ 88% screen fill),
    every board validated and tray-solvable under the left/right rule.
  - `tools/build_levels.gd -- --range=151-300` (`levels-151-300-v1`, deterministic) writes
    `data/levels/levels_151_300_generated.json`; the default range (51-150, v8) is unchanged.
    Levels 1-150 are untouched.
  - World map and Bloom show the six worlds as two rows of tabs. The new worlds use the pack's
    level nodes and world badge; their map shows the world art (the pack's map art has a
    painted route of round markers that looked like level buttons).
  - Music reuses the existing loops (Jade = Aurora Garden, Sunset = Pearl Coast, Frostlight =
    Crystal Nocturne). First-clear coins 50 / 60 / 70 per world.
  - Bloom: 10 discoveries per new world from the pack's props (60 in all), with names and
    stories in every language.
- **Tile backs (owner request):** finishing each new world earns its tile back (Collections →
  Tile Backs). With a back equipped, a new board starts face-down and flips face-up in a quick
  wave (after the level-start dialog; not on a resumed board or with reduced motion).

## 0.1.6 (build 7), 2026-10-21

- **Left/right rule (owner request):** a tile with neighbours on both its left and right sides
  can no longer be picked. This is the standard Mahjong Solitaire rule: a tile is free when
  nothing lies on top of it and its left or right side is open. Every level and daily board was
  already validated with this rule, so all stay clearable. The blocked-tile message and the
  tutorial explain it in every language.
- **No board shake on combos:** a combo of 4+ no longer jolts the whole board (the other tiles
  shook, only on some matches).
- **Score checks:** undoing a match now also takes back its best combo (the win screen could
  show a combo that was undone, also after resuming a saved board). The combo window and its
  bar now pause while the game is paused or a dialog is open. A new test plays random boards
  with undo, full trays, second chances, shuffles and resumes and checks that the score always
  equals the points of the matches still made.

## 0.1.5 (build 6), 2026-10-20

- **Match sound:** a pair now plays the owner's `01_Match_Pop_Success_RECOMMENDED.wav` (copied
  unchanged as `sfx/match_pop.wav`), the same for every match.

## 0.1.4 (build 5), 2026-10-20

- **Stacked tiles no longer look like they cover the row above:** higher layers shift only
  left now, not up, and the lower row is drawn in front whenever two tiles don't actually sit
  on each other. A free tile above a second-layer tile used to look half covered.
- **Tray tiles after coming back to a level:** tiles already in the tray were restored before
  the tray had its width and stayed invisible (near-zero size); they now take their real size.

## 0.1.3 (build 4), 2026-10-20

- **Debug APK installs next to the store app:** the `Android` preset now exports as
  `com.lishimahjong.app.debug` ("LiShi Debug"), so a QA build no longer replaces the Play Store
  install. Play Billing products don't exist for that ID (see docs/ANDROID_BUILD.md).
- **Match sound:** a pair now plays the asset pack's `select.wav` (copied unchanged as
  `sfx/match_select.wav`) instead of its `match.wav`. Every match now sounds the same: the
  pitch no longer climbs on streaks.
- **Bigger tray tiles:** tiles fill their slot's width and stand a little proud of its top and
  bottom, about 25% bigger than before.
- **Scrolling lists:** the shop and the other scrolling screens now drag from anywhere, cards
  and buttons included; a drag that scrolls never presses the button it started on.
- **Sharper tiles:** with tiles now 90-112 logical px (2-3x on phones), the 96 px atlas was
  upscaled and looked pixelated, especially in the tray and on phones the game treats as Low
  graphics. Board and tray now always draw the 192 px atlas (the pack's largest), and the tile
  atlases and state overlays are imported with mipmaps so small screens stay smooth.

## Unreleased

- **Match sound:** a pair now plays the owner's own asset-pack sound
  (`VeyaMahjong_AssetPack_v1/audio/sfx/match.wav`, copied unchanged as `sfx/match_pack.wav`),
  replacing the synthesized one. The generated `burst` layer no longer plays on top; the pitch
  still rises with the combo.

- **Boards fill the screen (owner request 2026-10-19).**
  - No bottom banner during gameplay or the tutorial (`AdsService.set_banner_suppressed`). It
    stays on the other screens; interstitials and rewarded ads are unchanged.
  - Compact gameplay chrome: 6 px side margins, a 52 px HUD, a 6 px progress bar and a lower
    toolbar.
  - Rows overlap for a 3D slab look (`BoardFit.STEP_Y` 0.885 → 0.82).
  - **Levels 4-150 rebuilt** as dense, screen-filling boards
    (`LayoutGenerator.generate_dense`):
    - 5-6 columns, the rows that fill the play area, 1-5 layers, some layers half-shifted.
    - Every board covers ≥ 88% of the play area's width AND height with tiles ≥ 84 px.
      Today's levels have 89-112 px tiles, against a 66 px median before.
    - Builds: `levels-4-50-v4` and `levels-51-150-v8`.
  - Daily puzzle `daily-4` uses the same boards.
  - Levels 1-3 (the supplied pack) are unchanged.
  - Saves: snapshots carry a layout fingerprint, and save schema v4 drops a level board saved
    mid-game, so it starts fresh on the new board. Progress, stars and coins are untouched.
- **Premium tray frame.** The owner's 5-slot design (jade, gold, sakura) is the only source.
  - `tools/make_tray_art.gd` builds the 4- and 6-slot frames from it: it cuts at the divider
    gems, repeats one slot segment, rebuilds the plain bands and re-centres the ornaments with
    feathered blends, so every size looks alike.
  - `tools/measure_tray_art.gd` records the slots in `data/config/tray_slots.json`.
  - The tray is now 128 px on screen, with tiles fitted inside the painted slots. The danger and
    full-tray red tint the painted slots, and the combo bar sits under the frame.
  - New test `test_tray_art_slots_fit_tiles`.

- **Stars and best score.**
  - On a win the score gets a clean-board bonus (+5 per pair with no Undo and no full tray).
  - It earns 1-3 stars against the board's base score: 1.6× for 2 stars, 3× for 3 (`Scoring`).
  - `ProgressionService.complete_level` keeps the best score and stars per level.
  - The win dialog pops the stars in and marks a new best; the level map shows stars under
    cleared levels. Levels cleared before stars keep their check mark.
- **Win streak.**
  - Counts consecutive first-try wins of new levels. Replays and the daily never change it.
  - A full tray ends it, and so does a fresh restart of the level being attempted (the restart
    dialog warns first). The full-tray dialog says when it ended.
  - At 3+ every new level starts with a free extra tray slot. Reaching 5 gives a Hint and
    reaching 7 a Shuffle: fixed, disclosed gifts paid once per streak (ledger id per run).
  - A drawn flame (`StreakFlame`) shows it in the HUD and on Home.
  - Save schema v3 (adds `streak`, with a migration).
- **Extra Slot booster.**
  - Adds a tray slot for the rest of the board (max 6 with the streak slot). It is not part of
    the history, so Undo keeps it.
  - Offered in a level-start dialog (shown only when you own one or the streak slot is on;
    "Play" stays the default) and first in the full-tray dialog.
  - Sold in the shop (200 / 5 for 800). Everyone gets 2 once (`intro_grants`).
- **Strings and tests.** New strings in 10 languages; new `tests/test_engagement.gd`; the
  screenshot tour shows the level-start dialog, map stars and the streak.

- **Tray play replaces classic pair play.**
  - Any tile with nothing on top can be tapped; side neighbours no longer block.
  - A tapped tile flies into a 4-slot tray above the board. Two identical tiles burst. A tray
    that fills with 4 unmatched tiles loses the board.
  - Second chance: "Send 3 tiles back" returns the newest tray tiles to their board places.
    The first use per board is free, then 100 and 200 coins (`economy.json: continue_costs`).
    Undo, Try again and Home are always offered.
- **Rules and solvers.**
  - New `TrayRules` and `TraySolver`.
  - `GameSession` is rebuilt around single picks (`Tap.TO_TRAY` / `MATCHED` / `FAILED`).
  - Hints name the next 1-2 picks.
  - Shuffle keeps the tray and stays solvable by construction.
  - The background check uses the tray solver.
- **Saves.** Saves are now `v:2` (tray, score, picks). In-progress `v:1` saves convert: each
  pair becomes two picks.
- **Content is unchanged.**
  - Generator, validator, analyzer and the classic `BoardSolver` keep the classic rules, so
    levels and daily puzzles are the same.
  - Every shipped witness is proven to be a tray witness (test + validator).
  - `DifficultyAnalyzer.tray_fail_rate` measures tray pressure for future "Hard" badges.
- **Juice.**
  - Arc flights with squash and stretch; twins pull together, flash, hit-stop, and burst
    (CPU particles, `match_sparkle` / `petal_pop` flipbooks, ring shockwave).
  - Floating `+points`; combo praise ("Good! / Great! / Amazing! / Incredible!") with a
    draining combo bar; board shake from combo 4.
  - Red pulsing last slot; tray shake on a loss; confetti on win; score count-up in the win
    dialog.
  - All of it respects Reduced Motion and Low graphics.
- **Score.** 10 × combo per pair; the score shows in the HUD and the best combo in the win
  dialog.
- **Audio.** New SFX `burst`, `tray_alert` and `fail` (D pentatonic, `tools/audio/make_audio.mjs
  --only=...` regenerates single effects). The match sound now plays at the burst. New haptics
  `combo` and `fail`.
- **Tutorial.** Rewritten for the tray: tray and burst, uncovered tiles, the 4-slot limit, and
  Flowers/Seasons. Strings are in 10 languages.
- **Board size.** The tray costs the board about 124 px on a 20:9 phone. Most levels keep
  64-66 px tiles; the tallest layouts drop to about 58 px (`BoardFit.PLAY_AREA`, new test
  `test_boards_stay_readable_with_the_tray`).

- Appetize run: Codemagic **iOS — Simulator (Appetize)** and GitHub Actions **iOS — Godot Appetize** build an unsigned x86_64 Simulator `.app` (Godot's simulator slice) with `LiShiMahjong.app` at the zip root. No App Store Connect secrets.
- iOS TestFlight CI on GitHub Actions and Codemagic (same three App Store Connect
  secrets as Riftstrike). See `.github/GITHUB_ACTIONS_SETUP.md`. The unsigned
  Simulator compile check in `.github/workflows/ios.yml` is unchanged.
- New app icon (v4, owner-supplied): blossom tile in a gold ring with "LiShi MAHJONG". Every size
  regenerated by tools/make_app_icons.gd from `assets/source_art/app_icon_v4_source.webp` (iOS,
  Play Store, Android adaptive + themed + legacy, project/window icon, favicon); no upscaling now.
  See docs/BRANDING.md.
- Layer shading: tiles below the board's top layer are drawn 7% darker per layer (floor 82%), and
  the raised-tile shadow is a little stronger, so the top of every stack stands out at a glance
  (`TileView.set_layer_depth`). It shows height only, not whether a tile is free.
- Clearer layers: each layer up is shifted further up-left (BoardFit `LAYER_DX/DY` -0.095/-0.085,
  was -0.07/-0.055) and raised tiles (layer > 0) cast a soft shadow on the tiles below
  (`TileView.set_depth_shadow`). Smallest level tile stays >= 66 px on the reference screen.
- Consent without Google UMP: UMP and every AdMob app id dependency removed from GDScript and
  both native plugins (Android plugin + gdap, iOS pod/podspec + Godot glue,
  `GADApplicationIdentifier` in the iOS plist, the UMP checks in the iOS CI). New in-game dialog
  (scripts/ui/ConsentDialog.gd, logic in PrivacyService): shown once at launch only where the
  device region (OS locale) is in the EEA/UK/Switzerland or the time zone is European
  (new native `device_time_zone()`); elsewhere consent is `not_required` (personalized, no
  dialog), re-asked if the device later moves into Europe/UK. Accept and Decline equally
  prominent; Decline = non-personalized ads, every format still runs. Settings > Privacy choices
  reopens it for everyone. iOS ATT follows the answer. Analytics event `ads_consent`, strings in
  10 languages. Not an IAB TCF CMP: fine while no Google demand is in the LevelPlay waterfall.
  Native API: `consent_request`, `privacy_options_required`, `show_privacy_options` and
  `consent_result` removed. Android AAR rebuilt; **the iOS plugin was not rebuilt or compiled**
  (needs the CI workflow). See docs/PRIVACY_AND_COMPLIANCE.md and docs/NATIVE_ADS_API.md.
- Rewarded ads and interstitials on: LevelPlay ad units `rewarded_bonus_coins`,
  `rewarded_bloom_bonus` and `interstitial_level_complete` on Android and iOS
  (data/config/levelplay.json). Meta Audience Network bidding is connected to those units and to
  the banners on both platforms (each instance only in that unit's All Countries group, with the
  ironSource bidder). The publisher API still cannot create Meta instances (ERR-1401); these were
  added in the LevelPlay dashboard.
- Booster economy (owner-approved): Hint, Shuffle and Undo are boosters with counts on the
  toolbar; coins from first clears (20/30/40), world completion (250), daily (50) and tasks (75)
  buy more (data/config/economy.json). Free ways forward stay: restart, rewind to the last
  solvable point, one free rescue Shuffle per board, the first 2 Undos per board; Hints are
  charged only when a useful pair is shown. Start pack for new players, welcome pack + one-time
  explanation for existing players (save schema v2). Shop rebuilt (boosters for coins, free coins
  by video, starter bundle, coin packs, Remove Ads). Rewarded placements win_double / booster /
  shop_coins / bloom_bonus and "balanced" interstitials (from level 6, every 2 levels, 90 s floor)
  in AdsService + LevelPlayAdProvider (flags off until the native plugin is verified). Consumable
  IAP with an idempotent ledger, UMP consent + ATT wiring, Privacy choices in Settings. Store
  listings no longer promise free helpers. See docs/MONETIZATION.md and docs/NATIVE_ADS_API.md.
- Blocked tiles are no longer dimmed by default (it gave away which tiles are free). "Dim Blocked
  Tiles" stays in Settings as an opt-in assist. Existing saves are switched off once (settings
  rev 1, `GameState.migrate`); a player who turns it back on keeps it.
- Graphics refresh (LiShi v2 pack, graphics only): new tiles in four themes, state overlays as
  separate nodes, buttons/panels/tabs/chips/switches/progress bars from text-free sprites with
  live localized text, new icons, level nodes, backgrounds (540x960 and pre-blurred boards for
  low profile), logo and splash, and Bloom props for Aurora Garden and Crystal Nocturne. Five
  miscounted pack faces (bamboo 5/6/8, circle 7/8) rebuilt at import. Theme ids, save data,
  rules, levels and translations unchanged; Pearl Coast stays on legacy art. New app icon: the
  pack's 發 tile, every size regenerated by tools/make_app_icons.gd (docs/BRANDING.md). See
  docs/LISHI_V2_GRAPHICS_MIGRATION.md; tests `test_art.gd`.
- Boards now fill a portrait phone screen: every generated level and daily board is portrait-shaped
  (best of original vs. turned layout, procedural layouts 5-8 columns x 8-11 rows) and must reach
  >= 66 px tiles on the reference phone area. Typical tile width went from 55-68 px to 76-77 px
  (level 7: 55 -> 109 px). Rebuilt `levels-4-50-v3`, `levels-51-150-v7`, daily `daily-3`. Shared
  fit math in `scripts/core/BoardFit.gd`; tests `test_boards_fill_a_portrait_screen`.
- New audio (all original, generated by tools/audio/make_audio.mjs): softer tile clacks with
  round-robin variants, a tuned match chime that climbs the pentatonic on streaks, a gentle
  in-key "blocked" sound, new jingles that duck the music, and two 2.5-3 min pieces per world
  with silence between them (was one 24 s loop). See docs/AUDIO.md.
- Rule change (owner): every tile, Flowers and Seasons included, matches only an identical tile.
  Levels 1-3 keep their pack geometry/witness with identical bonus pairs; levels 4-150 rebuilt
  (`levels-4-50-v2`, `levels-51-150-v6`); daily boards bumped to `daily-2` (completions are kept by
  date); tutorial step 4 now teaches the rule (10 languages).
- Renamed to **LiShi Mahjong** (was Veya Mahjong): app name, all 10 translations (LiShi Bloom,
  LiShi Light), new logo, store listing drafts and docs. Package/bundle ID changed to com.lishimahjong.app; ads re-registration
  checklist in docs/MONETIZATION.md.
- Levels 4-50: pack shapes kept, faces re-scattered (the pack placed ~74% of tiles opposite their
  identical twin), ordered by measured difficulty (`levels-4-50-v1`). Levels 1-3 unchanged.
- Levels 51-150 replaced by generated, validated boards; trickiness and score ramp together
  from where level 50 ends (`levels-51-150-v5`).
- Content version `pack-v1(1-3)+levels-4-50-v1+levels-51-150-v5+daily-1`.
- Daily-board fingerprints pinned by a test.
- New app icon (owner-supplied) on every surface: Android launcher (adaptive, legacy, themed),
  Android 12+ launch screen, iOS, Play listing icon, project/window icon. Generated by
  tools/make_app_icons.gd; see docs/BRANDING.md.
- Fixed (RTL / Hebrew): the selection and hint frames were drawn one tile to the left of the
  tapped tile; match sparkles, Bloom decorations and level checkmarks were affected by the same
  cause (a control positioned before being attached gets mirrored in RTL). Regression test:
  tests/test_ui_rtl.gd.

## 0.1.0 (build 1), 2026-10-18 — first playable

- Content version `pack-v1+gen-1+daily-1`.
- Complete Mahjong Solitaire engine, 150 pack levels, tutorial, all screens, LiShi Bloom, themes,
  daily puzzle and tasks, 10 locales (AI translations pending native review), accessibility
  options, crash-safe saves.
- Ads/IAP facades present and disabled; no third-party SDKs.

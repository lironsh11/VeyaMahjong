extends Node
## Player standing, percentile curve, and 50-player division leaderboard.
##
## Design principles:
## - Upward-only: Harmony Points are derived deterministically from completed levels, stars,
##   clean/no-hint mastery, and Daily Puzzles — never from speed/timers, and never lost on
##   breaks or retries.
## - Adaptive positive framing: per-board performance percentile celebrates clean/combo play
##   (>= 55%) without shaming players who struggled on a hard board.
## - Works 100% offline with realistic seeded division brackets, while allowing optional
##   remote percentile curve overrides from MonetizationConfig.

signal standing_changed

const BRACKET_SIZE := 50
const MIN_POSITIVE_BOARD_PCT := 55

const DIVISIONS: Array = [
	{"id": "blossom", "name_key": "standing_div_blossom", "min_pts": 0, "max_pts": 800, "tile": "flower_plum"},
	{"id": "bamboo", "name_key": "standing_div_bamboo", "min_pts": 800, "max_pts": 2500, "tile": "bamboo_1"},
	{"id": "lotus", "name_key": "standing_div_lotus", "min_pts": 2500, "max_pts": 6000, "tile": "flower_orchid"},
	{"id": "pearl", "name_key": "standing_div_pearl", "min_pts": 6000, "max_pts": 13000, "tile": "circle_1"},
	{"id": "jade", "name_key": "standing_div_jade", "min_pts": 13000, "max_pts": 24000, "tile": "dragon_green"},
	{"id": "grandmaster", "name_key": "standing_div_grandmaster", "min_pts": 24000, "max_pts": 44000, "tile": "dragon_red"},
]

const PLAYER_AVATARS: Array = [
	"flower_plum",
	"bamboo_1",
	"flower_orchid",
	"circle_1",
	"dragon_green",
	"dragon_red",
	"flower_chrysanthemum",
	"season_spring",
]

const RIVAL_AVATARS: Array = [
	"flower_plum", "flower_orchid", "flower_chrysanthemum", "flower_bamboo_flower",
	"season_spring", "season_summer", "season_autumn", "season_winter",
	"dragon_red", "dragon_green", "dragon_white",
	"bamboo_1", "circle_1", "circle_5", "character_1", "wind_east",
]

const RIVAL_NAMES: Array = [
	"JadeFox", "Lotus88", "BambooZen", "PlumTea", "MoonKoi", "SilkCrane", "PearlWind", "Sakura7",
	"Bonsai9", "OrchidMist", "GoldenKoi", "MistyPine", "StarTile", "RiverJade", "CalmBreeze", "SnowLotus",
	"TeaLeaf", "AmberTile", "CloudNine", "SpringPlum", "ZenPanda", "SilverBell", "IvoryTile", "CoralWave",
	"MapleWind", "QuietPond", "Emerald7", "DawnPetal", "MoonBridge", "ReedFlute", "SunPetal", "FrostBell",
	"CedarFox", "Pebble8", "VelvetLily", "SkyHeron", "LilyPad", "WarmTea", "JadeOwl", "MintLeaf",
	"OpalMoon", "PineCone", "RainDrop", "SandPearl", "SilkFan", "SoftMoss", "StarrySky", "StoneLamp",
	"SunnyPond", "SweetPlum", "TidePool", "TwinBamboo", "VioletMist", "WaterLily", "WhiteCrane", "WildOrchid",
	"WillowWind", "WindChime", "WinterPlum", "ZenGarden", "AzureKoi", "Blossom99", "BreezeTile", "CalmWaters",
	"CherryLeaf", "ClearBrook", "CloudCrane", "CozyTea", "CrystalDew", "DuskLotus", "EastWind7", "FernLeaf",
	"Firefly8", "FloatPetal", "ForestJade", "GentleWave", "GlowLamp", "GoldBamboo", "GreenTea7", "BayPearl",
	"HoneyPlum", "IrisBloom", "JadePebble", "KindPanda", "LakeMirror", "SoftBreeze", "LotusPond", "LuckyTile",
	"MellowMoon", "MorningDew", "MossGarden", "NightLotus", "NorthStar7", "OceanPearl", "PeaceTile", "RiverStone",
]

## Piecewise-linear [harmony_pts, top_pct] calibrated to casual tile-match progression funnels.
const DEFAULT_PERCENTILE_KNOTS: Array = [
	[0, 99],
	[55, 82],
	[180, 66],
	[330, 52],
	[540, 40],
	[950, 30],
	[1600, 22],
	[2600, 15],
	[4200, 10],
	[6500, 6],
	[10000, 4],
	[14000, 3],
	[21000, 2],
	[30000, 1],
]

var _rival_cache: Dictionary = {}  # "%d:%d" % [seed, div_idx] -> Array[Dictionary]


func _state() -> Dictionary:
	if not GameState.data.has("standing") or typeof(GameState.data.standing) != TYPE_DICTIONARY:
		GameState.data["standing"] = {"seed": 0, "nickname": "", "avatar": "flower_plum", "daily_pct": {}}
	var s: Dictionary = GameState.data.standing
	if not s.has("daily_pct") or typeof(s.daily_pct) != TYPE_DICTIONARY:
		s["daily_pct"] = {}
	return s


func _ensure_seed() -> int:
	var s := _state()
	var cur := int(s.get("seed", 0))
	if cur <= 0:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		cur = int(rng.randi_range(100000, 999999999))
		s["seed"] = cur
		GameState.request_save()
	return cur


func set_seed_for_tests(seed_val: int) -> void:
	_rival_cache.clear()
	_state()["seed"] = maxi(1, seed_val)


# --- Player profile (local-only, zero PII sent anywhere) -----------------------------

func player_nickname() -> String:
	return str(_state().get("nickname", "")).strip_edges()


func player_display_name() -> String:
	var n := player_nickname()
	return n if n != "" else LocalizationService.t("standing_you")


func set_player_nickname(raw_name: String) -> void:
	var clean := raw_name.strip_edges().left(16)
	_state()["nickname"] = clean
	GameState.save_now()
	standing_changed.emit()


func player_avatar() -> String:
	var av := str(_state().get("avatar", "flower_plum"))
	return av if PLAYER_AVATARS.has(av) else "flower_plum"


func cycle_player_avatar() -> String:
	var cur := player_avatar()
	var idx := PLAYER_AVATARS.find(cur)
	var next_av: String = PLAYER_AVATARS[(idx + 1) % PLAYER_AVATARS.size()]
	_state()["avatar"] = next_av
	GameState.save_now()
	standing_changed.emit()
	return next_av


# --- Harmony Points & Global Percentile ----------------------------------------------

func harmony_points() -> int:
	var total := 0
	var completed: Dictionary = GameState.completed_levels()
	for k in completed:
		var lid := int(str(k))
		if lid < 1:
			continue
		var rec_v: Variant = completed[k]
		var rec: Dictionary = rec_v if typeof(rec_v) == TYPE_DICTIONARY else {}
		var world_idx := clampi((lid - 1) / LevelCatalog.PER_WORLD, 0, LevelCatalog.WORLDS - 1)
		var stars := clampi(int(rec.get("stars", 1)), 1, 3)
		var star_pts := 30 if stars == 3 else (15 if stars == 2 else 5)
		var clean_pts := 10 if bool(rec.get("no_hint", false)) else 0
		total += 25 + world_idx * 5 + star_pts + clean_pts
	var daily_done: Variant = GameState.data.get("daily", {}).get("completed", {})
	if typeof(daily_done) == TYPE_DICTIONARY:
		for dk in (daily_done as Dictionary):
			var drec_v: Variant = daily_done[dk]
			var drec: Dictionary = drec_v if typeof(drec_v) == TYPE_DICTIONARY else {}
			var dstars := clampi(int(drec.get("stars", 1)), 1, 3)
			var dstar_pts := 25 if dstars == 3 else (15 if dstars == 2 else 5)
			total += 40 + dstar_pts
	return total


func _percentile_knots() -> Array:
	if MonetizationConfig != null and typeof(MonetizationConfig.effective_policy) == TYPE_DICTIONARY:
		var custom: Variant = MonetizationConfig.effective_policy.get("standing_percentile_knots")
		if typeof(custom) == TYPE_ARRAY and (custom as Array).size() >= 2:
			return custom
	return DEFAULT_PERCENTILE_KNOTS


func top_percent(pts: int = -1) -> int:
	var p := harmony_points() if pts < 0 else maxi(0, pts)
	var knots := _percentile_knots()
	if p <= int(knots[0][0]):
		return clampi(int(knots[0][1]), 1, 99)
	for i in range(1, knots.size()):
		var a: Array = knots[i - 1]
		var b: Array = knots[i]
		var x0 := float(a[0])
		var x1 := float(b[0])
		if p <= x1 and x1 > x0:
			var t := (float(p) - x0) / (x1 - x0)
			return clampi(int(round(lerpf(float(a[1]), float(b[1]), t))), 1, 99)
	return clampi(int(knots.back()[1]), 1, 99)


func ahead_percent(pts: int = -1) -> int:
	return clampi(100 - top_percent(pts), 1, 99)


func points_for_top_percent(target_top_pct: int) -> int:
	## Minimum Harmony Points required to reach `target_top_pct` (e.g. Top 15%).
	var target := clampi(target_top_pct, 1, 99)
	var knots := _percentile_knots()
	for i in range(1, knots.size()):
		var a: Array = knots[i - 1]
		var b: Array = knots[i]
		var y0 := float(a[1])
		var y1 := float(b[1])
		if target <= int(y0) and target >= int(y1) and y0 > y1:
			var ratio := (y0 - float(target)) / (y0 - y1)
			return int(ceil(lerpf(float(a[0]), float(b[0]), ratio)))
	return int(knots.back()[0])


# --- Divisions & 50-Player Leaderboard Table -----------------------------------------

func division_count() -> int:
	return DIVISIONS.size()


func division_def(div_idx: int) -> Dictionary:
	return DIVISIONS[clampi(div_idx, 0, DIVISIONS.size() - 1)]


func division_index_for_points(pts: int = -1) -> int:
	var p := harmony_points() if pts < 0 else maxi(0, pts)
	for i in range(DIVISIONS.size() - 1, -1, -1):
		if p >= int(DIVISIONS[i].min_pts):
			return i
	return 0


func current_division_index() -> int:
	return division_index_for_points(harmony_points())


func _rivals_for_division(div_idx: int) -> Array:
	var idx := clampi(div_idx, 0, DIVISIONS.size() - 1)
	var seed_val := _ensure_seed()
	var cache_key := "%d:%d" % [seed_val, idx]
	if _rival_cache.has(cache_key):
		return _rival_cache[cache_key]

	var d := division_def(idx)
	var lo := int(d.min_pts)
	var hi := int(d.max_pts)
	var rng := SeededRng.new(absi(seed_val ^ ((idx + 1) * 0x5BD1E995)) + 17)

	# Pick 49 distinct names deterministically
	var name_pool := RIVAL_NAMES.duplicate()
	rng.shuffle(name_pool)

	var rival_count := BRACKET_SIZE - 1
	var scores: Array = []
	var span := maxi(rival_count * 10, hi - lo - 25)
	for i in rival_count:
		# Slightly denser near the bottom of the bracket so newly promoted players climb right away
		var frac := float(i + 1) / float(rival_count + 1)
		var curved := pow(frac, 1.12)
		var raw := lo + 10 + int(round(curved * float(span)))
		var jitter := rng.rand_int(-2, 2) * 5
		var quantized := int(round(float(raw + jitter) / 5.0)) * 5
		quantized = clampi(quantized, lo + 5, hi - 5)
		scores.append(quantized)
	scores.sort()
	# Ensure strictly increasing rival scores (at least 5 pts apart) within [lo + 5, hi - 5]
	for i in range(1, scores.size()):
		if int(scores[i]) <= int(scores[i - 1]):
			scores[i] = mini(hi - 5, int(scores[i - 1]) + 5)

	var rivals: Array = []
	for i in rival_count:
		var rname := str(name_pool[i % name_pool.size()])
		if rname.length() > 0:
			rname = rname.substr(0, 1).to_upper() + rname.substr(1)
		var av := str(RIVAL_AVATARS[rng.rand_int(0, RIVAL_AVATARS.size() - 1)])
		rivals.append({
			"name": rname,
			"avatar": av,
			"points": int(scores[i]),
			"is_you": false,
		})
	_rival_cache[cache_key] = rivals
	return rivals


func division_table(div_idx: int = -1, pts_override: int = -1) -> Array:
	## Returns sorted leaderboard rows [{rank, name, avatar, points, is_you}] for `div_idx`.
	## The player row is included in their active division (and in completed divisions as #1).
	var pts := harmony_points() if pts_override < 0 else maxi(0, pts_override)
	var active_div := division_index_for_points(pts)
	var idx := active_div if div_idx < 0 else clampi(div_idx, 0, DIVISIONS.size() - 1)
	var rivals := _rivals_for_division(idx)
	var rows: Array = []
	for r in rivals:
		rows.append((r as Dictionary).duplicate())

	if idx <= active_div:
		rows.append({
			"name": player_display_name(),
			"avatar": player_avatar(),
			"points": pts,
			"is_you": true,
		})
	else:
		# Locked higher division: fill #50 with one extra seeded rival so the preview has 50 rows
		var extra_rng := SeededRng.new(absi(_ensure_seed() ^ ((idx + 1) * 0x27D4EB2D)) + 99)
		rows.append({
			"name": str(RIVAL_NAMES[(idx * 7 + 3) % RIVAL_NAMES.size()]),
			"avatar": str(RIVAL_AVATARS[extra_rng.rand_int(0, RIVAL_AVATARS.size() - 1)]),
			"points": int(division_def(idx).min_pts) + 5,
			"is_you": false,
		})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a.points)
		var pb := int(b.points)
		if pa != pb:
			return pa > pb
		# Ties break in favour of the player so reaching a rival's score passes them
		return bool(a.is_you) and not bool(b.is_you)
	)
	for i in rows.size():
		rows[i]["rank"] = i + 1
	return rows


func player_rank_in_division(pts: int = -1) -> int:
	var p := harmony_points() if pts < 0 else maxi(0, pts)
	var div_idx := division_index_for_points(p)
	for row in division_table(div_idx, p):
		if bool(row.is_you):
			return int(row.rank)
	return BRACKET_SIZE


func next_goal(pts: int = -1) -> Dictionary:
	## Returns the most immediate upward target in the player's division table:
	## - If rank > 1: {kind: "rival", rank, name, points_needed, target_points}
	## - If rank == 1 and not in highest division: {kind: "promote", next_div_idx, points_needed, target_points}
	## - If rank == 1 in Grandmaster: {kind: "champion", points_needed: 0, target_points: pts}
	var p := harmony_points() if pts < 0 else maxi(0, pts)
	var div_idx := division_index_for_points(p)
	var rows := division_table(div_idx, p)
	var my_idx := -1
	for i in rows.size():
		if bool(rows[i].is_you):
			my_idx = i
			break
	if my_idx > 0:
		var above: Dictionary = rows[my_idx - 1]
		var target_p := int(above.points)
		var need := maxi(1, target_p - p)
		return {
			"kind": "rival",
			"rank": int(above.rank),
			"name": str(above.name),
			"points_needed": need,
			"target_points": target_p,
		}
	if div_idx + 1 < DIVISIONS.size():
		var next_min := int(DIVISIONS[div_idx + 1].min_pts)
		return {
			"kind": "promote",
			"next_div_idx": div_idx + 1,
			"points_needed": maxi(1, next_min - p),
			"target_points": next_min,
		}
	return {
		"kind": "champion",
		"points_needed": 0,
		"target_points": p,
	}


func division_progress(pts: int = -1) -> Vector2i:
	## (points inside current division, span of current division) for progress bars.
	var p := harmony_points() if pts < 0 else maxi(0, pts)
	var div_idx := division_index_for_points(p)
	var d := division_def(div_idx)
	var lo := int(d.min_pts)
	var hi := int(d.max_pts)
	var span := maxi(1, hi - lo)
	return Vector2i(clampi(p - lo, 0, span), span)


# --- Per-Board Percentile & Win Delta Snapshot ---------------------------------------

func board_ahead_percent(board_key: String, stats: Dictionary, tiles_count: int) -> int:
	## Quality-based percentile (12..98) for a single board — ignores elapsed time completely!
	var rng := SeededRng.new(SeededRng.hash_string(board_key) + 31)
	var center := float(rng.rand_int(58, 65))
	var base := float(maxi(1, Scoring.base_score(maxi(2, tiles_count))))
	var ratio := clampf(float(stats.get("score", int(base))) / base, 1.0, 3.6)
	var combo_lift := (ratio - 1.0) * 10.5
	var hints := int(stats.get("hints", 0))
	var undos := int(stats.get("undos", 0))
	var shuffles := int(stats.get("shuffles", 0))
	var fails := int(stats.get("fails", 0))
	var clean_lift := 7.0 if (undos == 0 and fails == 0) else 0.0
	var hint_adj := 4.0 if hints == 0 else float(-4 * mini(hints, 3))
	var penalty := float(6 * mini(shuffles, 3) + 8 * mini(fails, 2) + 2 * mini(undos, 3))
	var pct := int(round(center + combo_lift + clean_lift + hint_adj - penalty))
	return clampi(pct, 12, 98)


func daily_ahead_percent(date: String) -> int:
	var rec: Variant = _state().daily_pct.get(date, 0)
	return int(rec)


func snapshot() -> Dictionary:
	var pts := harmony_points()
	var div_idx := division_index_for_points(pts)
	return {
		"points": pts,
		"div_idx": div_idx,
		"rank": player_rank_in_division(pts),
		"top_pct": top_percent(pts),
		"ahead_pct": ahead_percent(pts),
	}


func evaluate_after_win(before: Dictionary, mode: String, level_id: int, date: String, stats: Dictionary, tiles_count: int) -> Dictionary:
	var after := snapshot()
	var board_key := ("daily:" + date) if mode == "daily" else ("level:%d" % level_id)
	var board_pct := board_ahead_percent(board_key, stats, tiles_count)
	if mode == "daily" and date != "":
		var prev_daily := daily_ahead_percent(date)
		if board_pct > prev_daily:
			_state().daily_pct[date] = board_pct
			GameState.request_save()
		else:
			board_pct = prev_daily
	var promoted := int(after.div_idx) > int(before.get("div_idx", 0))
	var ranks_climbed := 0
	if promoted:
		ranks_climbed = maxi(1, int(before.get("rank", 1)))
	else:
		ranks_climbed = maxi(0, int(before.get("rank", after.rank)) - int(after.rank))
	var out := {
		"mode": mode,
		"points_before": int(before.get("points", 0)),
		"points_after": int(after.points),
		"points_gained": maxi(0, int(after.points) - int(before.get("points", 0))),
		"div_before": int(before.get("div_idx", 0)),
		"div_after": int(after.div_idx),
		"promoted": promoted,
		"rank_before": int(before.get("rank", after.rank)),
		"rank_after": int(after.rank),
		"ranks_climbed": ranks_climbed,
		"top_pct_before": int(before.get("top_pct", after.top_pct)),
		"top_pct_after": int(after.top_pct),
		"ahead_pct_after": int(after.ahead_pct),
		"board_ahead_pct": board_pct,
		"show_board_pct": board_pct >= MIN_POSITIVE_BOARD_PCT,
		"next_goal": next_goal(int(after.points)),
	}
	standing_changed.emit()
	return out

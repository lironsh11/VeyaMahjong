extends Node
## Earned progression. Everything here is idempotent and derived from immutable records:
## - A LiShi Light is recorded by its SOURCE key ("level:12", "daily:2026-10-18",
##   "tasks:2026-10-18", "ad:<grant id>"). Recording the same source twice is a no-op, so
##   replays, double taps, crashes-and-reloads and duplicate callbacks cannot farm Lights.
## - Bloom discoveries unlocked = floor(lights / lights_per_discovery) (capped), and tile
##   theme unlocks are computed from progress + verified entitlements. Lights are never a
##   mutable balance. (Coins are: see EconomyService, which is idempotent by grant id.)

signal light_awarded(source: String, total: int)
signal discovery_unlocked(discovery: Dictionary)
signal theme_unlocked(theme_id: String)


func lights() -> int:
	return GameState.lights()


func award_light(source: String) -> bool:
	if source == "" or GameState.has_light_source(source):
		return false
	var before_disc := discoveries_unlocked_count()
	var before_themes := unlocked_theme_ids()
	GameState.data.progress.light_sources.append(source)
	var total := lights()
	light_awarded.emit(source, total)
	var after_disc := discoveries_unlocked_count()
	var all := ContentService.all_discoveries()
	for i in range(before_disc, after_disc):
		discovery_unlocked.emit(all[i])
		AnalyticsService.track("bloom_item_unlocked", {"item": str(all[i].id), "lights": total})
	for t in unlocked_theme_ids():
		if not before_themes.has(t):
			theme_unlocked.emit(t)
	GameState.progress_changed.emit()
	return true


func complete_level(id: int, stats: Dictionary) -> Dictionary:
	## Records a level completion. Safe to call repeatedly for the same level.
	var completed: Dictionary = GameState.completed_levels()
	var key := str(id)
	var first := not completed.has(key)
	var before_disc := discoveries_unlocked_count()
	var before_themes := unlocked_theme_ids()
	var before_backs := unlocked_back_ids()
	var no_hint := int(stats.get("hints", 0)) == 0
	var score := int(stats.get("score", 0))
	var stars_now := clampi(int(stats.get("stars", 0)), 0, 3)
	var prev_best := 0
	if first:
		completed[key] = {"t": int(Time.get_unix_time_from_system()), "best_moves": int(stats.get("moves", 0)), "no_hint": no_hint,
			"best_score": score, "stars": stars_now}
	else:
		var rec: Dictionary = completed[key]
		rec["no_hint"] = bool(rec.get("no_hint", false)) or no_hint
		prev_best = int(rec.get("best_score", 0))
		rec["best_score"] = maxi(prev_best, score)
		rec["stars"] = maxi(int(rec.get("stars", 0)), stars_now)
	var light := award_light("level:%d" % id) if first else false
	var result := _result(first, light, before_disc, before_themes)
	result["stars"] = stars_now
	result["best_score"] = maxi(prev_best, score)
	result["new_best"] = not first and score > prev_best
	result["backs"] = unlocked_back_ids().filter(func(b: String) -> bool: return not before_backs.has(b))
	result.merge(_record_streak_win(id, first, stats), true)
	var w := ContentService.world_for_level(id)
	# (A 1.0 player already had the next world open: no second "world unlocked" moment.)
	if first and not w.is_empty() and id == int(w.levels[1]) and not GameState.is_level_completed(id + 1) and not GameState.is_level_opened(id + 1):
		var nw := ContentService.world_for_level(id + 1)
		if not nw.is_empty() and nw.id != w.id:
			result["world_unlocked"] = nw.id
	if first:
		var coins := EconomyService.level_reward(id)
		if coins > 0 and EconomyService.grant("level:%d" % id, {"coins": coins}, "level"):
			result["coins"] = coins
			if RetentionService.is_weekend_rush_now():
				var pct := EconomyService.reward("weekend_rush_pct")
				if pct <= 0:
					pct = 50
				var extra := ceili(float(coins) * float(pct) / 100.0)
				if extra > 0 and EconomyService.grant("weekend:%d" % id, {"coins": extra}, "weekend_rush"):
					result["weekend_bonus"] = extra
		if not w.is_empty() and id == int(w.levels[1]):
			var bonus := EconomyService.reward("world_complete")
			if bonus > 0 and EconomyService.grant("world:" + str(w.id), {"coins": bonus}, "world"):
				result["world_bonus"] = bonus
			var world_card := RetentionService.grant_random_card("world_clear")
			if world_card != "":
				result["album_card"] = world_card
		var harmony := Scoring.harmony_bonus(
			int(stats.get("best_combo", 0)),
			EconomyService.reward("harmony_bonus_4"),
			EconomyService.reward("harmony_bonus_6"),
			EconomyService.reward("harmony_bonus_8")
		)
		if harmony > 0 and EconomyService.grant("harmony:%d" % id, {"coins": harmony}, "harmony"):
			result["harmony_bonus"] = harmony
		if id >= 1:
			result["piggy_added"] = EconomyService.add_piggy_coins("piggy:%d" % id, EconomyService.PIGGY_PER_LEVEL)
		SeasonPassService.add_points("level:%d" % id, SeasonPassService.points_per_level())
	if bool(stats.get("golden_cleared", false)) or int(stats.get("golden_cleared", 0)) > 0:
		var golden_bonus := EconomyService.reward("golden_pair_bonus")
		if golden_bonus > 0 and EconomyService.grant("golden:%d" % id, {"coins": golden_bonus}, "golden_pair"):
			result["golden_bonus"] = golden_bonus
	_count_board(stats)
	RetentionService.record_daily_play()
	GameState.save_now()
	return result


func level_stars(id: int) -> int:
	var rec: Variant = GameState.completed_levels().get(str(id))
	return int(rec.get("stars", 0)) if typeof(rec) == TYPE_DICTIONARY else 0


# --- Win streak -----------------------------------------------------------------------
# Consecutive first-try wins of NEW levels. A full tray, or a fresh restart of the level being
# attempted, ends the streak. Replays of completed levels and the daily puzzle never change
# it. At 3+ every new level starts with a free extra tray slot; reaching 5 and 7 pays a fixed,
# disclosed gift (a Hint, a Shuffle) once per streak (EconomyService ledger id per run).

const STREAK_SLOT_AT := 3
const STREAK_GIFTS := {5: {"hint": 1}, 7: {"shuffle": 1}}


func _streak() -> Dictionary:
	return GameState.data.streak


func streak_count() -> int:
	return int(_streak().get("count", 0))


func streak_best() -> int:
	return int(_streak().get("best", 0))


func streak_bonus_active() -> bool:
	return streak_count() >= STREAK_SLOT_AT


func start_attempt(level_id: int) -> bool:
	## Called when a level starts FRESH (not resumed). Returns true when this is a retry of the
	## level already being attempted, which ends the streak. Completed levels are ignored.
	if GameState.is_level_completed(level_id):
		return false
	var s := _streak()
	if int(s.get("attempt", 0)) == level_id:
		break_streak("retry")
		return true
	s["attempt"] = level_id
	GameState.request_save()
	return false


func break_streak(reason: String) -> int:
	## Ends the current streak. Returns how long it was (0 if there was none).
	var s := _streak()
	var n := int(s.get("count", 0))
	if n > 0:
		AnalyticsService.track("win_streak_lost", {"count": n, "reason": reason})
		s["count"] = 0
		s["run"] = int(s.get("run", 0)) + 1
		GameState.save_now()
	return n


func restore_streak(count: int) -> void:
	if count <= 0:
		return
	var s := _streak()
	s["count"] = count
	s["best"] = maxi(int(s.get("best", 0)), count)
	s["run"] = maxi(0, int(s.get("run", 0)) - 1)
	GameState.save_now()


func _record_streak_win(id: int, first: bool, stats: Dictionary) -> Dictionary:
	## {"streak": count after this win (0 = not counted), "streak_gift": contents or {}}
	## Calm streak rule: using Undo, Extra Slot, or Send-Back continue and finishing the board
	## keeps the streak alive; only a full board restart (`retry > 0`) resets it.
	var s := _streak()
	if int(s.get("attempt", 0)) == id:
		s["attempt"] = 0
	if not first:
		return {"streak": 0, "streak_gift": {}}
	if int(stats.get("retry", 0)) > 0:
		return {"streak": 0, "streak_gift": {}}
	var n := int(s.get("count", 0)) + 1
	s["count"] = n
	s["best"] = maxi(int(s.get("best", 0)), n)
	var gift: Dictionary = STREAK_GIFTS.get(n, {}).duplicate()
	if not gift.is_empty():
		if not EconomyService.grant("streak:%d:%d" % [int(s.get("run", 0)), n], gift, "streak"):
			gift = {}
	AnalyticsService.track("win_streak", {"count": n})
	return {"streak": n, "streak_gift": gift}


func complete_daily(date: String, stats: Dictionary) -> Dictionary:
	var before_disc := discoveries_unlocked_count()
	var before_themes := unlocked_theme_ids()
	var done: Dictionary = GameState.data.daily.completed
	var first := not done.has(date)
	var stars_now := clampi(int(stats.get("stars", 1)), 1, 3)
	var score_now := int(stats.get("score", 0))
	if first:
		done[date] = {"t": int(Time.get_unix_time_from_system()), "moves": int(stats.get("moves", 0)), "hints": int(stats.get("hints", 0)),
			"stars": stars_now, "best_score": score_now}
	elif typeof(done[date]) == TYPE_DICTIONARY:
		var drec: Dictionary = done[date]
		drec["stars"] = maxi(int(drec.get("stars", 1)), stars_now)
		drec["best_score"] = maxi(int(drec.get("best_score", 0)), score_now)
	var light := award_light("daily:" + date) if first else false
	var result := _result(first, light, before_disc, before_themes)
	var coins := EconomyService.reward("daily_first_clear")
	if first and coins > 0 and EconomyService.grant("daily:" + date, {"coins": coins}, "daily"):
		result["coins"] = coins
	if first:
		var daily_card := RetentionService.grant_random_card("daily")
		if daily_card != "":
			result["album_card"] = daily_card
		SeasonPassService.add_points("daily:%s" % date, SeasonPassService.points_per_daily())
	_count_board(stats)
	RetentionService.record_daily_play()
	GameState.save_now()
	return result


func _count_board(stats: Dictionary) -> void:
	GameState.add_stat("boards_completed")
	GameState.add_stat("hints", int(stats.get("hints", 0)))
	GameState.add_stat("shuffles", int(stats.get("shuffles", 0)))
	GameState.add_stat("undos", int(stats.get("undos", 0)))


func _result(first: bool, light: bool, before_disc: int, before_themes: Array) -> Dictionary:
	var after := discoveries_unlocked_count()
	var all := ContentService.all_discoveries()
	var new_disc: Array = []
	for i in range(before_disc, after):
		new_disc.append(all[i])
	var new_themes: Array = []
	for t in unlocked_theme_ids():
		if not before_themes.has(t):
			new_themes.append(t)
	return {
		"first_time": first, "light_awarded": light, "lights": lights(),
		"next_progress": lights_progress(), "discoveries": new_disc, "themes": new_themes,
		"world_unlocked": "", "coins": 0, "world_bonus": 0,
		"harmony_bonus": 0, "golden_bonus": 0, "weekend_bonus": 0, "album_card": "", "piggy_added": 0,
	}


# --- Bloom --------------------------------------------------------------------------
# Early Bloom ramp: 1st discovery at 2 Lights (end of Level 2!), 2nd at 5 Lights, 3rd at 9 Lights,
# 4th at 14 Lights, then +lights_per_discovery (5) per discovery thereafter.

const EARLY_DISCOVERY_THRESHOLDS := [2, 5, 9, 14]


func lights_for_discovery_index(index: int) -> int:
	if index < 0:
		return 0
	if index < EARLY_DISCOVERY_THRESHOLDS.size():
		return int(EARLY_DISCOVERY_THRESHOLDS[index])
	var per := maxi(1, ContentService.lights_per_discovery())
	var base := int(EARLY_DISCOVERY_THRESHOLDS.back())
	return base + (index - EARLY_DISCOVERY_THRESHOLDS.size() + 1) * per


func discoveries_unlocked_count() -> int:
	var total_disc := ContentService.all_discoveries().size()
	var l := lights()
	var unlocked := 0
	for i in total_disc:
		if l >= lights_for_discovery_index(i):
			unlocked = i + 1
		else:
			break
	return unlocked


func is_discovery_unlocked(index: int) -> bool:
	return index < discoveries_unlocked_count()


func next_discovery_def() -> Dictionary:
	var all := ContentService.all_discoveries()
	var n := discoveries_unlocked_count()
	return all[n] if n >= 0 and n < all.size() else {}


func lights_progress() -> Vector2i:
	## (lights earned toward next discovery, lights needed for this step); x == -1 when all found.
	var per := maxi(1, ContentService.lights_per_discovery())
	var n := discoveries_unlocked_count()
	if n >= ContentService.all_discoveries().size():
		return Vector2i(-1, per)
	var prev_req := 0 if n == 0 else lights_for_discovery_index(n - 1)
	var next_req := lights_for_discovery_index(n)
	var span := maxi(1, next_req - prev_req)
	return Vector2i(clampi(lights() - prev_req, 0, span), span)


func mark_discovery_seen(id: String) -> void:
	var seen: Array = GameState.data.bloom.seen
	if not seen.has(id):
		seen.append(id)
		GameState.request_save()


func unseen_discoveries() -> int:
	var n := 0
	var seen: Array = GameState.data.bloom.seen
	var all := ContentService.all_discoveries()
	for i in discoveries_unlocked_count():
		if not seen.has(all[i].id):
			n += 1
	return n


# --- Tile themes --------------------------------------------------------------------

func is_theme_unlocked(theme_id: String) -> bool:
	var t := ContentService.theme_def(theme_id)
	if t.is_empty():
		return false
	var ent := str(t.get("entitlement", ""))
	if ent != "" and IAPService.has_entitlement(ent):
		return true
	var u: Dictionary = t.get("unlock", {})
	match str(u.get("type", "")):
		"default":
			return true
		"lights":
			return lights() >= int(u.value)
		"level":
			return GameState.is_level_completed(int(u.value)) or is_granted(theme_id)
	return false


func is_granted(cosmetic_id: String) -> bool:
	## Earned under the 1.0 unlock levels (GameState.migrate_level_ids); kept for good.
	var g: Variant = GameState.data.cosmetics.get("granted", [])
	return typeof(g) == TYPE_ARRAY and (g as Array).has(cosmetic_id)


func unlocked_theme_ids() -> Array:
	var out: Array = []
	for t in ContentService.themes():
		if is_theme_unlocked(t.id):
			out.append(t.id)
	return out


func theme_unlock_hint(theme_id: String) -> String:
	var u: Dictionary = ContentService.theme_def(theme_id).get("unlock", {})
	match str(u.get("type", "")):
		"lights":
			return LocalizationService.t("unlock_by_lights", {"count": int(u.value), "have": lights()})
		"level":
			return LocalizationService.t("unlock_by_level", {"level": int(u.value)})
	return ""


func equipped_theme() -> String:
	var id := str(GameState.data.cosmetics.get("equipped_theme", "classic"))
	return id if is_theme_unlocked(id) else "classic"


func equip_theme(theme_id: String) -> bool:
	if not is_theme_unlocked(theme_id):
		return false
	GameState.data.cosmetics.equipped_theme = theme_id
	GameState.save_now()
	AnalyticsService.track("cosmetic_equipped", {"theme": theme_id})
	return true


# --- Tile backs ---------------------------------------------------------------------
# One per "Three New Worlds" world, earned by completing that world's last level. Derived from
# progress like themes, so it can never be lost or duplicated.

func is_back_unlocked(back_id: String) -> bool:
	if not ContentService.has_tile_back(back_id):
		return false
	return GameState.is_level_completed(ContentService.world_range(back_id).y) or is_granted(back_id)


func unlocked_back_ids() -> Array:
	var out: Array = []
	for b in ContentService.tile_backs():
		if is_back_unlocked(str(b.id)):
			out.append(str(b.id))
	return out


func equipped_back() -> String:
	## "" = no back: boards appear face-up at once, as before tile backs existed.
	var id := str(GameState.data.cosmetics.get("equipped_back", ""))
	return id if is_back_unlocked(id) else ""


func equip_back(back_id: String) -> bool:
	## back_id "" takes the back off.
	if back_id != "" and not is_back_unlocked(back_id):
		return false
	GameState.data.cosmetics.equipped_back = back_id
	GameState.save_now()
	AnalyticsService.track("tile_back_equipped", {"back": back_id if back_id != "" else "none"})
	return true


# --- Smart rating prompt ------------------------------------------------------------

func should_prompt_rating(level_id: int, first_time: bool = true, clean_win: bool = true) -> bool:
	if not first_time or not clean_win:
		return false
	var r: Variant = GameState.data.get("rating", {})
	if typeof(r) != TYPE_DICTIONARY:
		return false
	if bool(r.get("rated", false)):
		return false
	var prompted := int(r.get("prompted", 0))
	if prompted >= 2:
		return false
	var last_level := int(r.get("last_level", 0))
	if level_id == 12 and prompted == 0 and last_level < 12:
		return true
	if level_id == 28 and prompted <= 1 and last_level < 28:
		return true
	return false


func record_rating_prompt(level_id: int, rated: bool) -> void:
	var r: Variant = GameState.data.get("rating", {})
	if typeof(r) != TYPE_DICTIONARY:
		r = {"prompted": 0, "rated": false, "last_level": 0}
		GameState.data["rating"] = r
	r["prompted"] = int(r.get("prompted", 0)) + 1
	if rated:
		r["rated"] = true
	r["last_level"] = maxi(int(r.get("last_level", 0)), level_id)
	GameState.save_now()

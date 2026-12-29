extends Node
## Retention & Meta-Game Engines (Phase 3):
## - 7-Day Progressive Login Calendar
## - Lucky Blossom Spin (1 free/day + up to 3 rewarded ad spins/day)
## - Star Chest (every 20 earned stars across levels)
## - Garden Harvest (LiShi Bloom passive daily coins per unlocked discovery)
## - Blossom Postcard Album (36 cards across 6 world sets)
## - Weekend Blossom Rush (offline calendar Fri/Sat/Sun +50% level first-clear coins)
##
## Every coin/booster grant flows through EconomyService.grant() with a deterministic unique
## grant_id and high-water cap_day() so clock rollbacks, retries and duplicate callbacks
## cannot double-grant.

signal retention_changed

const ALBUM_PATH := "res://data/config/album.json"
const STARS_PER_CHEST := 20
const CHEST_BOOSTERS := ["hint", "shuffle", "undo", "extra_slot"]

const DAILY_STREAK_MILESTONES := {
	3: {"coins": 150, "hint": 1},
	7: {"coins": 400, "shuffle": 1, "extra_slot": 1},
	14: {"coins": 750, "hint": 2, "shuffle": 1},
	30: {"coins": 1500, "hint": 3, "shuffle": 3, "extra_slot": 2},
}
const DAILY_STREAK_ORDER := [3, 7, 14, 30]

const LOGIN_REWARDS: Array = [
	{"coins": 100},
	{"undo": 2},
	{"hint": 2},
	{"shuffle": 2},
	{"coins": 250},
	{"extra_slot": 2},
	{"coins": 500, "hint": 1, "shuffle": 1, "extra_slot": 1},
]

const SPIN_PRIZES: Array = [
	{"id": "coins_60", "coins": 60},
	{"id": "hint_1", "hint": 1},
	{"id": "coins_120", "coins": 120},
	{"id": "shuffle_1", "shuffle": 1},
	{"id": "extra_slot_1", "extra_slot": 1},
	{"id": "album_card", "card": 1},
]

var _album: Dictionary = {}
var _card_index: Dictionary = {}   # card_id -> {id, discovery_id, world}
var _rng := RandomNumberGenerator.new()
var today_override: String = ""    # tests only


func _ready() -> void:
	_rng.randomize()
	reload_config()


func reload_config() -> void:
	_card_index.clear()
	if not FileAccess.file_exists(ALBUM_PATH):
		_album = {"sets": [], "set_reward": {"coins": 500, "hint": 2, "shuffle": 2}}
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ALBUM_PATH))
	_album = parsed if typeof(parsed) == TYPE_DICTIONARY else {"sets": [], "set_reward": {"coins": 500, "hint": 2, "shuffle": 2}}
	for s in _album.get("sets", []):
		var wid := str(s.get("world", ""))
		for c in s.get("cards", []):
			var cid := str(c.get("id", ""))
			if cid != "":
				_card_index[cid] = {
					"id": cid,
					"discovery_id": str(c.get("discovery_id", "")),
					"world": wid,
				}


func _ret() -> Dictionary:
	if not GameState.data.has("retention") or typeof(GameState.data.retention) != TYPE_DICTIONARY:
		GameState.data["retention"] = GameState.defaults().retention.duplicate(true)
	return GameState.data.retention


func today() -> String:
	if today_override != "":
		return today_override
	return Time.get_date_string_from_system(false)


func _cap_day() -> String:
	return EconomyService.cap_day(today())


# --- 7-Day Progressive Login Calendar -------------------------------------------------

func login_day() -> int:
	return clampi(int(_ret().get("login_day", 0)), 0, LOGIN_REWARDS.size() - 1)


func login_cycle() -> int:
	return int(_ret().get("login_cycle", 0))


func login_reward_for(day_idx: int) -> Dictionary:
	return LOGIN_REWARDS[clampi(day_idx, 0, LOGIN_REWARDS.size() - 1)].duplicate()


func can_claim_login() -> bool:
	return str(_ret().get("login_last_day", "")) != _cap_day()


func claim_login() -> Dictionary:
	var cap := _cap_day()
	var r := _ret()
	if str(r.get("login_last_day", "")) == cap:
		return {}
	var day := login_day()
	var cycle := login_cycle()
	var reward := login_reward_for(day)
	var gid := "login:%d:%d:%s" % [cycle, day, cap]
	if not EconomyService.grant(gid, reward, "daily_login"):
		return {}
	r["login_last_day"] = cap
	r["login_last_claimed_day_idx"] = day
	r["login_last_claimed_cycle"] = cycle
	if day >= LOGIN_REWARDS.size() - 1:
		r["login_day"] = 0
		r["login_cycle"] = cycle + 1
	else:
		r["login_day"] = day + 1
	AnalyticsService.track("daily_login_claimed", {"day": day + 1, "cycle": cycle})
	GameState.save_now()
	retention_changed.emit()
	return {"day": day, "cycle": cycle, "reward": reward}


func can_double_login_today() -> bool:
	var cap := _cap_day()
	var r := _ret()
	return str(r.get("login_last_day", "")) == cap and str(r.get("login_doubled_day", "")) != cap


func double_login_today(grant_id: String) -> Dictionary:
	if grant_id == "" or not can_double_login_today():
		return {}
	var cap := _cap_day()
	var r := _ret()
	var fallback_idx := (login_day() - 1 + LOGIN_REWARDS.size()) % LOGIN_REWARDS.size()
	var day_idx := clampi(int(r.get("login_last_claimed_day_idx", fallback_idx)), 0, LOGIN_REWARDS.size() - 1)
	var cycle := int(r.get("login_last_claimed_cycle", login_cycle()))
	var reward := login_reward_for(day_idx)
	if not EconomyService.grant(grant_id, reward, "ad_login_double"):
		return {}
	r["login_doubled_day"] = cap
	AnalyticsService.track("daily_login_doubled", {"day": day_idx + 1, "cycle": cycle})
	GameState.save_now()
	retention_changed.emit()
	return reward


func should_auto_open_daily_rewards() -> bool:
	return GameState.highest_completed() >= 3 \
		and (can_claim_login() or can_repair_daily_streak()) \
		and str(_ret().get("login_popup_day", "")) != _cap_day()


func mark_daily_rewards_auto_opened() -> void:
	_ret()["login_popup_day"] = _cap_day()
	GameState.request_save()


# --- True Daily Play Streak -----------------------------------------------------------

func _sync_daily_streak() -> void:
	var r := _ret()
	var cap := _cap_day()
	var broken_day := str(r.get("daily_streak_broken_day", ""))
	if broken_day != "" and broken_day != cap:
		if str(r.get("daily_streak_last_day", "")) == broken_day:
			r["daily_streak_run"] = int(r.get("daily_streak_run", 0)) + 1
			r["daily_streak_claimed"] = []
		r["daily_streak_broken_count"] = 0
		r["daily_streak_broken_day"] = ""
	var last := str(r.get("daily_streak_last_day", ""))
	var cur := int(r.get("daily_streak", 0))
	if last != "" and cur > 0 and DailyGenerator.is_valid_date(last):
		var gap := DailyService.days_between(last, cap)
		if gap == 2:
			if cur >= 2:
				r["daily_streak_broken_count"] = cur
				r["daily_streak_broken_day"] = cap
			r["daily_streak"] = 0
		elif gap > 2:
			r["daily_streak"] = 0
			r["daily_streak_broken_count"] = 0
			r["daily_streak_broken_day"] = ""


func daily_play_streak() -> int:
	_sync_daily_streak()
	return int(_ret().get("daily_streak", 0))


func daily_play_streak_best() -> int:
	return int(_ret().get("daily_streak_best", 0))


func record_daily_play() -> int:
	_sync_daily_streak()
	var r := _ret()
	var d := _cap_day()
	var last := str(r.get("daily_streak_last_day", ""))
	if last == d:
		return int(r.get("daily_streak", 0))
	if last == "":
		r["daily_streak"] = 1
	elif DailyGenerator.is_valid_date(last) and DailyService.days_between(last, d) == 1:
		r["daily_streak"] = int(r.get("daily_streak", 0)) + 1
	else:
		r["daily_streak"] = 1
		if str(r.get("daily_streak_broken_day", "")) != d:
			r["daily_streak_run"] = int(r.get("daily_streak_run", 0)) + 1
			r["daily_streak_claimed"] = []
	r["daily_streak_last_day"] = d
	var cur := int(r.get("daily_streak", 0))
	r["daily_streak_best"] = maxi(int(r.get("daily_streak_best", 0)), cur)
	AnalyticsService.track("daily_streak_updated", {"count": cur})
	GameState.request_save()
	retention_changed.emit()
	return cur


func can_repair_daily_streak() -> bool:
	_sync_daily_streak()
	var r := _ret()
	return int(r.get("daily_streak_broken_count", 0)) >= 2 and str(r.get("daily_streak_broken_day", "")) == _cap_day()


func broken_daily_streak_count() -> int:
	if not can_repair_daily_streak():
		return 0
	return int(_ret().get("daily_streak_broken_count", 0))


func repair_daily_streak(method: String, grant_id: String = "") -> bool:
	if not can_repair_daily_streak():
		return false
	if method == "coins":
		var cost := EconomyService.reward("daily_streak_repair_coins")
		if cost <= 0:
			cost = 150
		if not EconomyService.spend_coins(cost, "daily_streak_repair"):
			return false
	elif method == "ad":
		if grant_id == "" or not EconomyService.grant(grant_id, {}, "daily_streak_repair"):
			return false
	else:
		return false
	var r := _ret()
	var cap := _cap_day()
	var broken := int(r.get("daily_streak_broken_count", 0))
	var played_today := str(r.get("daily_streak_last_day", "")) == cap
	r["daily_streak"] = broken + (1 if played_today else 0)
	if not played_today:
		r["daily_streak_last_day"] = DailyService.add_days(cap, -1)
	r["daily_streak_broken_count"] = 0
	r["daily_streak_broken_day"] = ""
	var cur := int(r.get("daily_streak", 0))
	r["daily_streak_best"] = maxi(int(r.get("daily_streak_best", 0)), cur)
	AnalyticsService.track("daily_streak_repaired", {"count": cur, "method": method})
	GameState.save_now()
	retention_changed.emit()
	return true


func is_daily_streak_milestone_claimed(days: int) -> bool:
	var claimed: Variant = _ret().get("daily_streak_claimed", [])
	if typeof(claimed) != TYPE_ARRAY:
		return false
	for x in claimed:
		if int(x) == days:
			return true
	return false


func can_claim_daily_streak_milestone(days: int) -> bool:
	if not DAILY_STREAK_MILESTONES.has(days):
		return false
	if daily_play_streak() < days:
		return false
	return not is_daily_streak_milestone_claimed(days)


func has_claimable_daily_streak_milestone() -> bool:
	for d in DAILY_STREAK_ORDER:
		if can_claim_daily_streak_milestone(d):
			return true
	return false


func claim_daily_streak_milestone(days: int) -> Dictionary:
	if not can_claim_daily_streak_milestone(days):
		return {}
	var r := _ret()
	var run := int(r.get("daily_streak_run", 0))
	var reward: Dictionary = (DAILY_STREAK_MILESTONES[days] as Dictionary).duplicate()
	var gid := "dstreak:%d:%d" % [run, days]
	if not EconomyService.grant(gid, reward, "daily_streak"):
		return {}
	var claimed: Variant = r.get("daily_streak_claimed", [])
	if typeof(claimed) != TYPE_ARRAY:
		claimed = []
		r["daily_streak_claimed"] = claimed
	(claimed as Array).append(days)
	AnalyticsService.track("daily_streak_milestone", {"days": days, "run": run})
	GameState.save_now()
	retention_changed.emit()
	return reward


# --- Lucky Blossom Spin ---------------------------------------------------------------

func _ensure_spin_day() -> String:
	var cap := _cap_day()
	var r := _ret()
	if str(r.get("spin_day", "")) != cap:
		r["spin_day"] = cap
		r["spin_free_used"] = false
		r["spin_ad_count"] = 0
		GameState.request_save()
	return cap


func can_free_spin() -> bool:
	_ensure_spin_day()
	return not bool(_ret().get("spin_free_used", false))


func ad_spins_left() -> int:
	_ensure_spin_day()
	var daily_limit := int(EconomyService.rewarded_cfg("lucky_spin").get("daily_cap", 3))
	var used_ret := int(_ret().get("spin_ad_count", 0))
	return mini(maxi(0, daily_limit - used_ret), AdsService.placement_remaining_today("lucky_spin"))


func spin(free: bool, grant_id: String = "", prize_index_override: int = -1) -> Dictionary:
	var cap := _ensure_spin_day()
	var r := _ret()
	if free:
		if bool(r.get("spin_free_used", false)):
			return {}
	else:
		if ad_spins_left() <= 0:
			return {}
	var ad_idx := int(r.get("spin_ad_count", 0)) + 1
	var gid := ("spin:free:%s" % cap) if free else (grant_id if grant_id != "" else "spin:ad:%s:%d" % [cap, ad_idx])
	if EconomyService.has_grant(gid):
		return {}
	var idx := prize_index_override if (prize_index_override >= 0 and prize_index_override < SPIN_PRIZES.size()) else _rng.randi_range(0, SPIN_PRIZES.size() - 1)
	var prize: Dictionary = SPIN_PRIZES[idx]
	var prize_id := str(prize.get("id", ""))
	var actual_reward: Dictionary = {}
	var card_id := ""
	var fallback_coins := 0
	if prize_id == "album_card":
		card_id = grant_random_card("spin")
		if card_id != "":
			if not EconomyService.grant(gid, {}, "lucky_spin"):
				return {}
		else:
			fallback_coins = 100
			actual_reward = {"coins": fallback_coins}
			if not EconomyService.grant(gid, actual_reward, "lucky_spin"):
				return {}
	else:
		for k in prize:
			if k != "id":
				actual_reward[k] = int(prize[k])
		if not EconomyService.grant(gid, actual_reward, "lucky_spin"):
			return {}
	if free:
		r["spin_free_used"] = true
	else:
		r["spin_ad_count"] = ad_idx
	AnalyticsService.track("lucky_spin_used", {"free": free, "reward": prize_id})
	GameState.save_now()
	retention_changed.emit()
	return {
		"index": idx,
		"id": prize_id,
		"reward": actual_reward,
		"card": card_id,
		"fallback_coins": fallback_coins,
	}


# --- Star Chest -----------------------------------------------------------------------

func total_stars() -> int:
	var sum := 0
	var completed := GameState.completed_levels()
	for k in completed:
		var rec: Variant = completed[k]
		if typeof(rec) == TYPE_DICTIONARY:
			sum += clampi(int(rec.get("stars", 0)), 0, 3)
	return sum


func star_chests_opened() -> int:
	return int(_ret().get("star_chests_opened", 0))


func star_chests_available() -> int:
	return maxi(0, (total_stars() / STARS_PER_CHEST) - star_chests_opened())


func star_chest_progress() -> Vector2i:
	var rem := maxi(0, total_stars() - star_chests_opened() * STARS_PER_CHEST)
	return Vector2i(mini(rem, STARS_PER_CHEST), STARS_PER_CHEST)


func open_star_chest() -> Dictionary:
	if star_chests_available() <= 0:
		return {}
	var r := _ret()
	var chest_num := star_chests_opened() + 1
	var coins := EconomyService.reward("star_chest_coins")
	if coins <= 0:
		coins = 150
	var booster: String = CHEST_BOOSTERS[(chest_num - 1) % CHEST_BOOSTERS.size()]
	var contents := {"coins": coins}
	contents[booster] = 1
	if not EconomyService.grant("star_chest:%d" % chest_num, contents, "star_chest"):
		return {}
	r["star_chests_opened"] = chest_num
	var card := grant_random_card("star_chest")
	AnalyticsService.track("star_chest_opened", {"chest": chest_num, "doubled": false})
	GameState.save_now()
	retention_changed.emit()
	return {"chest_num": chest_num, "coins": coins, "booster": booster, "card": card}


func double_star_chest_coins(chest_num: int, grant_id: String, coins: int) -> bool:
	if chest_num <= 0 or coins <= 0 or grant_id == "":
		return false
	if not EconomyService.grant(grant_id, {"coins": coins}, "star_chest_double"):
		return false
	AnalyticsService.track("star_chest_opened", {"chest": chest_num, "doubled": true})
	retention_changed.emit()
	return true


# --- Garden Harvest (LiShi Bloom passive daily yield) ---------------------------------

func harvest_amount() -> int:
	var per := EconomyService.reward("garden_coins_per_discovery")
	if per <= 0:
		per = 3
	return ProgressionService.discoveries_unlocked_count() * per


func can_claim_harvest() -> bool:
	return harvest_amount() > 0 and str(_ret().get("harvest_last_day", "")) != _cap_day()


func claim_harvest() -> int:
	var amt := harvest_amount()
	if amt <= 0:
		return 0
	var cap := _cap_day()
	var r := _ret()
	if str(r.get("harvest_last_day", "")) == cap:
		return 0
	if not EconomyService.grant("harvest:%s" % cap, {"coins": amt}, "garden_harvest"):
		return 0
	r["harvest_last_day"] = cap
	AnalyticsService.track("garden_harvest_claimed", {"coins": amt, "discoveries": ProgressionService.discoveries_unlocked_count()})
	GameState.save_now()
	retention_changed.emit()
	return amt


# --- Blossom Album --------------------------------------------------------------------

func album_sets() -> Array:
	return _album.get("sets", [])


func album_set_reward() -> Dictionary:
	var r: Variant = _album.get("set_reward", {})
	return r.duplicate() if typeof(r) == TYPE_DICTIONARY and not (r as Dictionary).is_empty() else {"coins": 500, "hint": 2, "shuffle": 2}


func owned_cards() -> Array:
	var c: Variant = _ret().get("album_cards", [])
	return c if typeof(c) == TYPE_ARRAY else []


func total_cards_count() -> int:
	return _card_index.size()


func has_card(card_id: String) -> bool:
	return owned_cards().has(card_id)


func grant_card(card_id: String, source: String) -> bool:
	if card_id == "" or not _card_index.has(card_id) or has_card(card_id):
		return false
	var cards := owned_cards()
	cards.append(card_id)
	_ret()["album_cards"] = cards
	AnalyticsService.track("album_card_earned", {"card": card_id, "source": source})
	GameState.save_now()
	retention_changed.emit()
	return true


func grant_random_card(source: String) -> String:
	var missing: Array = []
	for s in album_sets():
		for c in s.get("cards", []):
			var cid := str(c.get("id", ""))
			if cid != "" and not has_card(cid):
				missing.append(cid)
	if missing.is_empty():
		return ""
	var picked: String = missing[_rng.randi_range(0, missing.size() - 1)]
	return picked if grant_card(picked, source) else ""


func set_card_ids(world_id: String) -> Array:
	var out: Array = []
	for s in album_sets():
		if str(s.get("world", "")) == world_id:
			for c in s.get("cards", []):
				out.append(str(c.get("id", "")))
	return out


func is_set_complete(world_id: String) -> bool:
	var ids := set_card_ids(world_id)
	if ids.is_empty():
		return false
	for cid in ids:
		if not has_card(cid):
			return false
	return true


func is_set_claimed(world_id: String) -> bool:
	var claimed: Variant = _ret().get("album_sets_claimed", [])
	return typeof(claimed) == TYPE_ARRAY and (claimed as Array).has(world_id)


func claim_set_reward(world_id: String) -> bool:
	if not is_set_complete(world_id) or is_set_claimed(world_id):
		return false
	var reward := album_set_reward()
	if not EconomyService.grant("album_set:" + world_id, reward, "album_set"):
		return false
	var claimed: Array = _ret().get("album_sets_claimed", [])
	if not claimed.has(world_id):
		claimed.append(world_id)
	_ret()["album_sets_claimed"] = claimed
	AnalyticsService.track("album_set_claimed", {"world": world_id})
	GameState.save_now()
	retention_changed.emit()
	return true


func card_discovery(card_id: String) -> Dictionary:
	var info: Variant = _card_index.get(card_id)
	if typeof(info) != TYPE_DICTIONARY:
		return {}
	var did := str(info.get("discovery_id", ""))
	for d in ContentService.all_discoveries():
		if str(d.get("id", "")) == did:
			return d
	return {}


# --- Weekend Blossom Rush -------------------------------------------------------------

static func is_weekend_rush(date_str: String = "") -> bool:
	var d := date_str if date_str != "" else Time.get_date_string_from_system(false)
	if not DailyGenerator.is_valid_date(d):
		return false
	var unix := Time.get_unix_time_from_datetime_string(d + "T12:00:00")
	var dt := Time.get_datetime_dict_from_unix_time(unix)
	var wd := int(dt.get("weekday", -1))
	return wd in [Time.WEEKDAY_FRIDAY, Time.WEEKDAY_SATURDAY, Time.WEEKDAY_SUNDAY]


func is_weekend_rush_now() -> bool:
	return is_weekend_rush(today())

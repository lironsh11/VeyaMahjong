extends Node
## Daily Puzzle and optional Daily Tasks, fully offline.
##
## Dates are LOCAL calendar dates ("YYYY-MM-DD"). Puzzles are deterministic per date
## (DailyGenerator), so a clock change or timezone/DST shift just means a different date is
## "today"; nothing is invalidated and completions are keyed by date so each date can be
## claimed once. Players may freely play the last ARCHIVE_DAYS days, so missing a day never
## costs anything and there is no streak to lose.

signal tasks_changed

const ARCHIVE_DAYS := 30
const TASKS_PATH := "res://data/config/daily_tasks.json"
const CROWN_TIERS := [
	{"id": "bronze", "need": 5, "reward": {"coins": 100}},
	{"id": "silver", "need": 15, "reward": {"coins": 300, "hint": 1}},
	{"id": "gold", "need": -1, "reward": {"coins": 750, "shuffle": 2, "extra_slot": 1}},
]

var _boards: Dictionary = {}     # date -> LevelDefinition (memory cache)
var _task_defs: Array = []
var _per_day: int = 3
var today_override: String = ""  # tests only


func _ready() -> void:
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(TASKS_PATH))
	if typeof(j) == TYPE_DICTIONARY:
		_task_defs = j.get("tasks", [])
		_per_day = int(j.get("per_day", 3))


func today() -> String:
	if today_override != "":
		return today_override
	return Time.get_date_string_from_system(false)


static func add_days(date: String, days: int) -> String:
	var unix := Time.get_unix_time_from_datetime_string(date + "T12:00:00")
	return Time.get_date_string_from_unix_time(unix + days * 86400)


static func days_between(a: String, b: String) -> int:
	var ua := Time.get_unix_time_from_datetime_string(a + "T12:00:00")
	var ub := Time.get_unix_time_from_datetime_string(b + "T12:00:00")
	return int(round((ub - ua) / 86400.0))


func is_playable(date: String) -> bool:
	if not DailyGenerator.is_valid_date(date):
		return false
	var d := days_between(date, today())
	return d >= 0 and d <= ARCHIVE_DAYS


func is_completed(date: String) -> bool:
	return GameState.data.daily.completed.has(date)


func is_archive_unlocked(date: String) -> bool:
	if date == today() or is_completed(date) or IAPService.has_entitlement("remove_ads") or SeasonPassService.is_vip():
		return true
	if str(GameState.active_session().get("key", "")) == "daily:" + date:
		return true
	var unlocked: Variant = GameState.data.daily.get("unlocked_archive", [])
	return typeof(unlocked) == TYPE_ARRAY and (unlocked as Array).has(date)


func needs_archive_unlock(date: String) -> bool:
	return is_playable(date) and not is_archive_unlocked(date)


func unlock_archive_date(date: String, method: String, grant_id: String = "") -> bool:
	if not is_playable(date):
		return false
	if is_archive_unlocked(date):
		return true
	if method == "coins":
		var cost := EconomyService.reward("daily_archive_unlock_coins")
		if cost <= 0:
			cost = 50
		if not EconomyService.spend_coins(cost, "daily_archive"):
			return false
	elif method == "ad":
		if grant_id == "" or not EconomyService.grant(grant_id, {}, "ad_daily_archive"):
			return false
	else:
		return false
	var unlocked: Variant = GameState.data.daily.get("unlocked_archive", [])
	if typeof(unlocked) != TYPE_ARRAY:
		unlocked = []
		GameState.data.daily["unlocked_archive"] = unlocked
	if not (unlocked as Array).has(date):
		(unlocked as Array).append(date)
	GameState.save_now()
	AnalyticsService.track("daily_archive_unlocked", {"date": date, "method": method})
	tasks_changed.emit()
	return true


func completed_in_month(year: int, month: int) -> int:
	var prefix := "%04d-%02d-" % [year, month]
	var count := 0
	for k in GameState.data.daily.completed:
		if str(k).begins_with(prefix):
			count += 1
	return count


func crown_target(year: int, month: int, tier_id: String) -> int:
	for t in CROWN_TIERS:
		if str(t.id) == tier_id:
			var n := int(t.need)
			return DailyGenerator.days_in_month(year, month) if n == -1 else n
	return 0


func crown_reward(tier_id: String) -> Dictionary:
	for t in CROWN_TIERS:
		if str(t.id) == tier_id:
			return (t.reward as Dictionary).duplicate()
	return {}


func is_crown_claimed(year: int, month: int, tier_id: String) -> bool:
	var key := "%04d-%02d:%s" % [year, month, tier_id]
	var claimed: Variant = GameState.data.daily.get("monthly_crowns_claimed", [])
	return typeof(claimed) == TYPE_ARRAY and (claimed as Array).has(key)


func can_claim_crown(year: int, month: int, tier_id: String) -> bool:
	var target := crown_target(year, month, tier_id)
	if target <= 0 or is_crown_claimed(year, month, tier_id):
		return false
	return completed_in_month(year, month) >= target


func claim_monthly_crown(year: int, month: int, tier_id: String) -> Dictionary:
	if not can_claim_crown(year, month, tier_id):
		return {}
	var reward := crown_reward(tier_id)
	if reward.is_empty():
		return {}
	var key := "%04d-%02d:%s" % [year, month, tier_id]
	if not EconomyService.grant("crown:" + key, reward, "monthly_crown"):
		return {}
	var claimed: Variant = GameState.data.daily.get("monthly_crowns_claimed", [])
	if typeof(claimed) != TYPE_ARRAY:
		claimed = []
		GameState.data.daily["monthly_crowns_claimed"] = claimed
	if not (claimed as Array).has(key):
		(claimed as Array).append(key)
	GameState.save_now()
	AnalyticsService.track("monthly_crown_claimed", {"month": "%04d-%02d" % [year, month], "tier": tier_id})
	tasks_changed.emit()
	return reward


func board_cached(date: String) -> LevelDefinition:
	return _boards.get(date)


func request_board(date: String, on_ready: Callable) -> void:
	## Generation + validation run on a worker thread; never blocks the UI.
	if _boards.has(date):
		on_ready.call(_boards[date])
		return
	Jobs.run(func() -> LevelDefinition: return DailyGenerator.build(date),
		func(L: Variant) -> void:
			if L != null:
				_boards[date] = L
			on_ready.call(L))


func level_for_key(key: String) -> LevelDefinition:
	## Synchronous fallback used when restoring a saved daily session.
	var date := key.trim_prefix("daily:")
	if not _boards.has(date):
		var L := DailyGenerator.build(date)
		if L == null:
			return null
		_boards[date] = L
	return _boards[date]


# --- tasks --------------------------------------------------------------------------

func _ensure_day() -> void:
	var d: Dictionary = GameState.data.daily
	if str(d.get("tasks_date", "")) != today():
		d.tasks_date = today()
		d.task_stats = {}
		d.tasks_claimed = false
		GameState.request_save()


func tasks_today() -> Array:
	_ensure_day()
	var pool := _task_defs.duplicate()
	var rng := SeededRng.new(SeededRng.hash_string("tasks|" + today()))
	rng.shuffle(pool)
	return pool.slice(0, mini(_per_day, pool.size()))


func task_progress(task: Dictionary) -> int:
	_ensure_day()
	return mini(int(GameState.data.daily.task_stats.get(task.stat, 0)), int(task.target))


func all_tasks_done() -> bool:
	for t in tasks_today():
		if task_progress(t) < int(t.target):
			return false
	return true


func tasks_claimed() -> bool:
	_ensure_day()
	return bool(GameState.data.daily.tasks_claimed)


func claim_tasks_reward() -> bool:
	if not FeatureFlags.enabled("daily_tasks_enabled") or not all_tasks_done() or tasks_claimed():
		return false
	GameState.data.daily.tasks_claimed = true
	var ok := ProgressionService.award_light("tasks:" + today())
	var coins := EconomyService.reward("daily_tasks_claim")
	if coins > 0:
		EconomyService.grant("tasks:" + today(), {"coins": coins}, "tasks")
	GameState.save_now()
	tasks_changed.emit()
	return ok


func _bump(stat: String, amount: int = 1) -> void:
	_ensure_day()
	var s: Dictionary = GameState.data.daily.task_stats
	s[stat] = int(s.get(stat, 0)) + amount


func record_match(face: String) -> void:
	_bump("matches")
	if MahjongRules.is_flower(face):
		_bump("flowers_cleared", 2)
	elif MahjongRules.is_season(face):
		_bump("seasons_cleared", 2)
	GameState.add_stat("matches")


func record_board_complete(hints_used: int, is_daily: bool) -> void:
	_bump("boards_completed")
	if hints_used == 0:
		_bump("boards_no_hints")
	if is_daily:
		_bump("daily_completed")
	GameState.request_save()
	tasks_changed.emit()

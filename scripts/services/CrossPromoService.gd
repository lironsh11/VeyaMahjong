extends Node
## Cross-Promotion Engine (Stage 3).
## Showcases sister LiShi / ByLiShi games with policy-safe one-time visit bonuses
## (rewards checking out the store page, never gated on install) and UTM/campaign attribution.

signal promo_changed

const CONFIG_PATH := "res://data/config/cross_promo.json"

var _apps: Array = []


func _ready() -> void:
	reload_config()


func reload_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		_apps = []
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("apps")) == TYPE_ARRAY:
		_apps = parsed.get("apps", [])
	else:
		_apps = []


func _cp() -> Dictionary:
	if not GameState.data.has("cross_promo") or typeof(GameState.data.cross_promo) != TYPE_DICTIONARY:
		GameState.data["cross_promo"] = {"visited": [], "house_impressions": 0}
	var cp: Dictionary = GameState.data.cross_promo
	if not cp.has("visited") or typeof(cp.visited) != TYPE_ARRAY:
		cp["visited"] = []
	if not cp.has("house_impressions"):
		cp["house_impressions"] = 0
	return cp


func enabled() -> bool:
	return FeatureFlags.enabled("cross_promo_enabled") and not _apps.is_empty()


func apps() -> Array:
	return _apps.duplicate(true)


func app_by_id(app_id: String) -> Dictionary:
	for a in _apps:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("id", "")) == app_id:
			return a
	return {}


func is_visited(app_id: String) -> bool:
	return (_cp().get("visited", []) as Array).has(app_id)


func unvisited_reward_count() -> int:
	var n := 0
	for a in _apps:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var aid := str(a.get("id", ""))
		if aid != "" and not is_visited(aid) and int(a.get("reward_coins", 0)) > 0:
			n += 1
	return n


func store_url(app: Dictionary, placement: String = "more_games") -> String:
	if OS.has_feature("ios"):
		return "https://apps.apple.com/app/id%s?pt=lishi&ct=lishi_mahjong_%s&mt=8" % [str(app.get("ios_app_id", "")), placement]
	return "https://play.google.com/store/apps/details?id=%s&utm_source=lishi_mahjong&utm_medium=crosspromo&utm_campaign=%s" % [str(app.get("android_package", "")), placement]


func android_market_url(app: Dictionary, placement: String = "more_games") -> String:
	return "market://details?id=%s&referrer=utm_source%%3Dlishi_mahjong%%26utm_medium%%3Dcrosspromo%%26utm_campaign%%3D%s" % [str(app.get("android_package", "")), placement]


func visit_app(app_id: String, placement: String = "more_games", open_external: bool = true) -> int:
	if not enabled():
		return -1
	var app := app_by_id(app_id)
	if app.is_empty():
		return -1
	if open_external:
		if OS.has_feature("android"):
			if OS.shell_open(android_market_url(app, placement)) != OK:
				OS.shell_open(store_url(app, placement))
		else:
			OS.shell_open(store_url(app, placement))
	var coins := int(app.get("reward_coins", 0))
	var granted := 0
	if not is_visited(app_id):
		var cp := _cp()
		var visited: Array = cp.get("visited", [])
		visited.append(app_id)
		cp["visited"] = visited
		if coins > 0 and EconomyService.grant("xpromo:" + app_id, {"coins": coins}, "cross_promo"):
			granted = coins
	GameState.save_now()
	AnalyticsService.track("cross_promo_clicked", {"app": app_id, "placement": placement, "rewarded": granted > 0})
	promo_changed.emit()
	return granted


func featured_house_app(day_override: String = "") -> Dictionary:
	if _apps.is_empty():
		return {}
	for a in _apps:
		if typeof(a) == TYPE_DICTIONARY and bool(a.get("featured", false)) and not is_visited(str(a.get("id", ""))):
			return a
	for a in _apps:
		if typeof(a) == TYPE_DICTIONARY and not is_visited(str(a.get("id", ""))):
			return a
	var day_str := day_override if day_override != "" else Time.get_date_string_from_system(false)
	var parts := day_str.split("-")
	var day_idx := 0
	if parts.size() == 3:
		day_idx = int(parts[0]) * 366 + int(parts[1]) * 31 + int(parts[2])
	else:
		day_idx = absi(day_str.hash())
	return _apps[day_idx % _apps.size()]


func record_house_impression(app_id: String, placement: String) -> void:
	var cp := _cp()
	cp["house_impressions"] = int(cp.get("house_impressions", 0)) + 1
	GameState.request_save()
	AnalyticsService.track("cross_promo_impression", {"app": app_id, "placement": placement})

extends Node
## Cross-Promotion Engine (Stage 3 + Control Center remote campaigns).
## Showcases sister LiShi / ByLiShi games with policy-safe one-time visit bonuses
## (rewards checking out the store page, never gated on install) and remote house campaigns.
## Cross-promotion views/clicks are NEVER reported as paid ad_impression revenue.

signal promo_changed

const CONFIG_PATH := "res://data/config/cross_promo.json"
const REQUEST_TIMEOUT_S := 6.0

var auto_network_enabled: bool = true

var _apps: Array = []
var _remote_campaigns: Array = []
var _remote_fetched_this_session: bool = false
var _remote_fetch_in_flight: bool = false
var _remote_session_impressions: Dictionary = {}


func _ready() -> void:
	auto_network_enabled = DisplayServer.get_name() != "headless"
	reload_config()
	if MonetizationConfig and not MonetizationConfig.policy_changed.is_connected(_on_monetization_policy_changed):
		MonetizationConfig.policy_changed.connect(_on_monetization_policy_changed)
	if auto_network_enabled and enabled():
		fetch_remote_campaigns()


func _on_monetization_policy_changed() -> void:
	if auto_network_enabled and not _remote_fetched_this_session and enabled():
		fetch_remote_campaigns()
	promo_changed.emit()


func reload_config() -> void:
	if not FileAccess.file_exists(CONFIG_PATH):
		_apps = []
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("apps")) == TYPE_ARRAY:
		_apps = parsed.get("apps", [])
	else:
		_apps = []


func reset_for_tests() -> void:
	_remote_campaigns.clear()
	_remote_fetched_this_session = false
	_remote_fetch_in_flight = false
	_remote_session_impressions.clear()


func _cp() -> Dictionary:
	if not GameState.data.has("cross_promo") or typeof(GameState.data.cross_promo) != TYPE_DICTIONARY:
		GameState.data["cross_promo"] = {"visited": [], "house_impressions": 0}
	var cp: Dictionary = GameState.data.cross_promo
	if not cp.has("visited") or typeof(cp.visited) != TYPE_ARRAY:
		cp["visited"] = []
	if not cp.has("house_impressions"):
		cp["house_impressions"] = 0
	return cp


func _today() -> String:
	return EconomyService.cap_day(Time.get_date_string_from_system(false))


func _campaign_daily_counts() -> Dictionary:
	var cp := _cp()
	if not cp.has("campaign_daily") or typeof(cp["campaign_daily"]) != TYPE_DICTIONARY:
		cp["campaign_daily"] = {"day": _today(), "counts": {}}
	var cd: Dictionary = cp["campaign_daily"]
	if str(cd.get("day", "")) != _today():
		cd["day"] = _today()
		cd["counts"] = {}
	if not cd.has("counts") or typeof(cd["counts"]) != TYPE_DICTIONARY:
		cd["counts"] = {}
	return cd["counts"]


func enabled() -> bool:
	if MonetizationConfig and not MonetizationConfig.cross_promotion_enabled():
		return false
	if not FeatureFlags.enabled("cross_promo_enabled"):
		return false
	return not _apps.is_empty() or not _remote_campaigns.is_empty()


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


# --- Remote Control Center campaigns ------------------------------------------------

func fetch_remote_campaigns(force: bool = false) -> void:
	if not MonetizationConfig or not MonetizationConfig.cross_promotion_enabled() or not FeatureFlags.enabled("cross_promo_enabled"):
		return
	if _remote_fetch_in_flight or (_remote_fetched_this_session and not force):
		return
	_remote_fetch_in_flight = true
	_run_fetch_remote_campaigns()


func _run_fetch_remote_campaigns() -> void:
	var plat := MonetizationConfig.platform_name()
	var url := "%s/v1/cross-promo/%s/%s" % [MonetizationConfig.base_url.trim_suffix("/"), MonetizationConfig.APP_ID, plat]
	var req := HTTPRequest.new()
	req.timeout = REQUEST_TIMEOUT_S
	add_child(req)
	var err := req.request(url, PackedStringArray(["Accept: application/json"]), HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		_remote_fetch_in_flight = false
		return
	var completed: Array = await req.request_completed
	req.queue_free()
	_remote_fetch_in_flight = false
	if completed.size() < 4 or int(completed[0]) != HTTPRequest.RESULT_SUCCESS:
		return
	var status_code := int(completed[1])
	if status_code < 200 or status_code >= 300:
		return
	var body_str := (completed[3] as PackedByteArray).get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(body_str)
	if typeof(parsed) == TYPE_DICTIONARY:
		_remote_fetched_this_session = true
		apply_remote_campaigns_response(parsed)


func apply_remote_campaigns_response(data: Dictionary) -> Array:
	var raw_list: Variant = data.get("campaigns", [])
	var normalized: Array = []
	if typeof(raw_list) == TYPE_ARRAY:
		for item in (raw_list as Array):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var c := (item as Dictionary).duplicate(true)
			if str(c.get("campaignId", "")) == "":
				continue
			normalized.append(c)
	normalized.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("priority", 0)) > int(b.get("priority", 0)))
	_remote_campaigns = normalized
	promo_changed.emit()
	return _remote_campaigns.duplicate(true)


func remote_campaigns() -> Array:
	return _remote_campaigns.duplicate(true)


func _find_remote_campaign(campaign_id: String) -> Dictionary:
	for c in _remote_campaigns:
		if typeof(c) == TYPE_DICTIONARY and str(c.get("campaignId", "")) == campaign_id:
			return c
	return {}


func is_campaign_eligible(campaign: Dictionary, placement: String = "") -> bool:
	if not enabled():
		return false
	var cid := str(campaign.get("campaignId", ""))
	if cid == "":
		return false
	var c_plc := str(campaign.get("placement", "")).strip_edges()
	if placement != "" and c_plc != "" and c_plc != "all" and c_plc != placement:
		return false
	var cap_sess_val: Variant = campaign.get("frequencyCapSession", null)
	if cap_sess_val != null:
		var cap_sess := int(cap_sess_val)
		if cap_sess >= 0 and int(_remote_session_impressions.get(cid, 0)) >= cap_sess:
			return false
	var cap_day_val: Variant = campaign.get("frequencyCapDay", null)
	if cap_day_val != null:
		var cap_day := int(cap_day_val)
		if cap_day >= 0 and int(_campaign_daily_counts().get(cid, 0)) >= cap_day:
			return false
	return true


func eligible_campaigns(placement: String = "") -> Array:
	if not enabled():
		return []
	var out: Array = []
	for c in _remote_campaigns:
		if typeof(c) == TYPE_DICTIONARY and is_campaign_eligible(c, placement):
			out.append((c as Dictionary).duplicate(true))
	return out


func top_campaign_for_placement(placement: String = "") -> Dictionary:
	var list := eligible_campaigns(placement)
	return list[0] if not list.is_empty() else {}


func localized_campaign_copy(campaign: Dictionary, locale: String = "") -> Dictionary:
	var loc := locale if locale != "" else LocalizationService.current
	var copy_map: Variant = campaign.get("copy", {})
	var chosen: Dictionary = {}
	if typeof(copy_map) == TYPE_DICTIONARY:
		var cm: Dictionary = copy_map
		if cm.has(loc) and typeof(cm[loc]) == TYPE_DICTIONARY:
			chosen = cm[loc]
		elif loc.contains("-") and cm.has(loc.get_slice("-", 0)) and typeof(cm[loc.get_slice("-", 0)]) == TYPE_DICTIONARY:
			chosen = cm[loc.get_slice("-", 0)]
		elif cm.has("en") and typeof(cm["en"]) == TYPE_DICTIONARY:
			chosen = cm["en"]
		else:
			for k in cm:
				if typeof(cm[k]) == TYPE_DICTIONARY:
					chosen = cm[k]
					break
	var app_name := str(campaign.get("promotedAppName", ""))
	return {
		"title": str(chosen.get("title", app_name)),
		"description": str(chosen.get("description", "")),
		"cta": str(chosen.get("cta", LocalizationService.t("open"))),
	}


func record_campaign_impression(campaign_id: String, placement: String = "more_games") -> bool:
	var c := _find_remote_campaign(campaign_id)
	if c.is_empty() or not is_campaign_eligible(c, placement):
		return false
	_remote_session_impressions[campaign_id] = int(_remote_session_impressions.get(campaign_id, 0)) + 1
	var daily := _campaign_daily_counts()
	daily[campaign_id] = int(daily.get(campaign_id, 0)) + 1
	GameState.request_save()
	AnalyticsService.track("cross_promo_impression", {"app": campaign_id, "placement": placement})
	return true


static func is_valid_store_url(url: String) -> bool:
	var u := url.strip_edges()
	return u.begins_with("https://") or u.begins_with("market://") or u.begins_with("itms-apps://")


func open_campaign(campaign_id: String, placement: String = "more_games", open_external: bool = true) -> bool:
	if not enabled():
		return false
	var c := _find_remote_campaign(campaign_id)
	if c.is_empty():
		return false
	var url := str(c.get("storeUrl", "")).strip_edges()
	if not is_valid_store_url(url):
		return false
	if open_external:
		OS.shell_open(url)
	AnalyticsService.track("cross_promo_clicked", {"app": campaign_id, "placement": placement, "rewarded": false})
	promo_changed.emit()
	return true

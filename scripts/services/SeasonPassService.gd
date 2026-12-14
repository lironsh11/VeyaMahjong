extends Node
## Bloom Pass: Monthly 20-tier Season Pass (Phase 4).
## - Auto-resets at the start of each calendar month ("YYYY-MM").
## - Points are earned idempotently from first-time level clears (+10) and daily clears (+15).
## - Free track is available to all players; VIP track unlocks for the active season via "bloom_pass" IAP
##   (and grants ad-free interstitials/banners during that active season).

signal pass_changed

const PATH := "res://data/config/season_pass.json"
const MAX_GRANTS := 500

var cfg: Dictionary = {}
var season_override: String = ""  # tests only


func _ready() -> void:
	reload_config()


func reload_config() -> void:
	if not FileAccess.file_exists(PATH):
		cfg = {"points_per_tier": 50, "max_tiers": 20, "points_per_level": 10, "points_per_daily": 15, "tiers": []}
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {"points_per_tier": 50, "max_tiers": 20, "points_per_level": 10, "points_per_daily": 15, "tiers": []}


func current_season() -> String:
	if season_override != "":
		return season_override
	return Time.get_date_string_from_system(false).left(7)


func _ensure_season() -> Dictionary:
	if not GameState.data.has("season_pass") or typeof(GameState.data.season_pass) != TYPE_DICTIONARY:
		GameState.data["season_pass"] = GameState.defaults().season_pass.duplicate(true)
	var sp: Dictionary = GameState.data.season_pass
	var cur := current_season()
	if str(sp.get("season", "")) != cur:
		sp["season"] = cur
		sp["points"] = 0
		sp["claimed_free"] = []
		sp["claimed_vip"] = []
		sp["grants"] = []
		if str(sp.get("vip_season", "")) != cur:
			sp["vip_season"] = ""
		GameState.request_save()
	return sp


func points_per_tier() -> int:
	return maxi(1, int(cfg.get("points_per_tier", 50)))


func max_tiers() -> int:
	return maxi(1, int(cfg.get("max_tiers", 20)))


func points_per_level() -> int:
	return maxi(0, int(cfg.get("points_per_level", 10)))


func points_per_daily() -> int:
	return maxi(0, int(cfg.get("points_per_daily", 15)))


func tiers() -> Array:
	var t: Variant = cfg.get("tiers", [])
	return t if typeof(t) == TYPE_ARRAY else []


func tier_def(tier: int) -> Dictionary:
	for item in tiers():
		if typeof(item) == TYPE_DICTIONARY and int(item.get("tier", 0)) == tier:
			return item
	return {}


func points() -> int:
	return int(_ensure_season().get("points", 0))


func current_tier() -> int:
	return mini(max_tiers(), points() / points_per_tier())


func tier_progress() -> Vector2i:
	var per := points_per_tier()
	if current_tier() >= max_tiers():
		return Vector2i(per, per)
	return Vector2i(points() % per, per)


func is_vip() -> bool:
	var sp := _ensure_season()
	return str(sp.get("vip_season", "")) == current_season()


func add_points(source_id: String, amount: int) -> bool:
	if source_id == "" or amount <= 0:
		return false
	var sp := _ensure_season()
	var grants: Array = sp.get("grants", []) if typeof(sp.get("grants")) == TYPE_ARRAY else []
	if grants.has(source_id):
		return false
	grants.append(source_id)
	if grants.size() > MAX_GRANTS:
		grants = grants.slice(grants.size() - MAX_GRANTS)
	sp["grants"] = grants
	sp["points"] = int(sp.get("points", 0)) + amount
	GameState.save_now()
	pass_changed.emit()
	return true


func activate_vip(tx: String) -> bool:
	if tx == "":
		return false
	var sp := _ensure_season()
	if is_vip() or GameState.data.processed_transactions.has(tx):
		return false
	sp["vip_season"] = current_season()
	GameState.save_now()
	AnalyticsService.track("bloom_pass_vip_activated", {"season": current_season()})
	pass_changed.emit()
	return true


func is_tier_claimed(tier: int, vip: bool) -> bool:
	var sp := _ensure_season()
	var key := "claimed_vip" if vip else "claimed_free"
	var arr: Variant = sp.get(key, [])
	if typeof(arr) != TYPE_ARRAY:
		return false
	for x in arr:
		if int(x) == tier:
			return true
	return false


func can_claim_tier(tier: int, vip: bool) -> bool:
	if tier < 1 or tier > current_tier():
		return false
	if vip and not is_vip():
		return false
	if is_tier_claimed(tier, vip):
		return false
	return not tier_def(tier).is_empty()


func claim_tier(tier: int, vip: bool) -> Dictionary:
	if not can_claim_tier(tier, vip):
		return {}
	var def := tier_def(tier)
	var track_key := "vip" if vip else "free"
	var rw_raw: Variant = def.get(track_key, {})
	if typeof(rw_raw) != TYPE_DICTIONARY or (rw_raw as Dictionary).is_empty():
		return {}
	var rw: Dictionary = (rw_raw as Dictionary).duplicate(true)
	var season := current_season()
	var grant_id := "sp_claim:%s:%d:%s" % [season, tier, track_key]
	var econ_rw: Dictionary = {}
	for k in ["coins", "hint", "shuffle", "undo", "extra_slot"]:
		if int(rw.get(k, 0)) > 0:
			econ_rw[k] = int(rw[k])
	if not EconomyService.grant(grant_id, econ_rw, "bloom_pass"):
		return {}
	var card_id := ""
	if int(rw.get("card", 0)) > 0:
		card_id = RetentionService.grant_random_card("season_pass")
		if card_id == "":
			# Album full fallback: +100 coins
			EconomyService.grant("sp_card_fb:%s:%d:%s" % [season, tier, track_key], {"coins": 100}, "bloom_pass")
	var sp := _ensure_season()
	var claimed_key := "claimed_vip" if vip else "claimed_free"
	var claimed: Array = sp.get(claimed_key, []) if typeof(sp.get(claimed_key)) == TYPE_ARRAY else []
	claimed.append(tier)
	sp[claimed_key] = claimed
	AnalyticsService.track("bloom_pass_claimed", {"tier": tier, "vip": vip})
	GameState.save_now()
	pass_changed.emit()
	return {"tier": tier, "vip": vip, "reward": rw, "card": card_id}


func claim_all() -> Array:
	var out: Array = []
	for t in range(1, current_tier() + 1):
		for vip in [false, true]:
			if can_claim_tier(t, vip):
				var res := claim_tier(t, vip)
				if not res.is_empty():
					out.append(res)
	return out


func unclaimed_count() -> int:
	var n := 0
	for t in range(1, current_tier() + 1):
		if can_claim_tier(t, false):
			n += 1
		if can_claim_tier(t, true):
			n += 1
	return n

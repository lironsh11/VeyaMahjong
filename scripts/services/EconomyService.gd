extends Node
## Coins and booster inventory (hint, shuffle, undo). Numbers live in data/config/economy.json.
##
## Rules that keep the economy safe:
## - grant() is the ONLY way coins or boosters are added. Every grant has a unique id that is
##   recorded in a ledger before it is saved, so retries, duplicate SDK callbacks, IAP replays
##   and double taps never pay twice.
## - Balances never go negative and are clamped to the configured limits.
## - Spending (buy/consume) is synchronous and tied to an action that already happened.
## - The flag "economy_enabled" is a kill switch: when off, helpers are free and unlimited.
##
## Grant id namespaces: start_v1, welcome_existing_v1, level:<id>, world:<id>, daily:<date>,
## tasks:<date>, ad:<placement>:<seq>, iap:<transaction>.

signal wallet_changed
signal inventory_changed(item: String)

const PATH := "res://data/config/economy.json"
const AD_LEDGER_KEEP := 400  ## newest ad grant ids kept (ids are monotonic, so old ones can't recur)
const PIGGY_MIN := 1200
const PIGGY_MAX := 3000
const PIGGY_PER_LEVEL := 25

var cfg: Dictionary = {}


func _ready() -> void:
	reload_config()
	GameState.data_reset.connect(_apply_start_grants)
	_apply_start_grants()
	_prune_ad_ledger()


func reload_config() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	cfg = parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _econ() -> Dictionary:
	return GameState.data.economy


func _apply_start_grants() -> void:
	var start: Dictionary = cfg.get("start_grant", {})
	if not start.is_empty():
		grant(str(start.id), start, "start")
	# Everyone (new and existing players) gets a few of each booster added after launch.
	for g in cfg.get("intro_grants", []):
		grant(str(g.id), g, "intro")
	var e := _econ()
	if bool(e.get("legacy_player", false)):
		var welcome: Dictionary = cfg.get("legacy_welcome_grant", {})
		if not welcome.is_empty():
			grant(str(welcome.id), welcome, "welcome")


# --- state ----------------------------------------------------------------------------

func helpers_free() -> bool:
	return not FeatureFlags.enabled("economy_enabled")


func items() -> Array:
	return cfg.get("items", ["hint", "shuffle", "undo"])


func coins() -> int:
	return int(_econ().get("coins", 0))


func count(item: String) -> int:
	return int(_econ().inv.get(item, 0))


func has_grant(grant_id: String) -> bool:
	return _econ().ledger.has(grant_id)


# --- Jade Piggy Bank ------------------------------------------------------------------

func piggy_coins() -> int:
	return int(_econ().get("piggy_coins", 0))


func piggy_broken() -> int:
	return int(_econ().get("piggy_broken", 0))


func piggy_is_ready() -> bool:
	return piggy_coins() >= PIGGY_MIN


func piggy_is_full() -> bool:
	return piggy_coins() >= PIGGY_MAX


func add_piggy_coins(grant_id: String, amount: int) -> int:
	if grant_id == "" or amount <= 0 or has_grant(grant_id):
		return 0
	var e := _econ()
	var cur := piggy_coins()
	var next := mini(PIGGY_MAX, cur + amount)
	var added := maxi(0, next - cur)
	e["piggy_coins"] = next
	e.ledger[grant_id] = int(Time.get_unix_time_from_system())
	GameState.save_now()
	if added > 0:
		wallet_changed.emit()
	return added


func break_piggy_bank(tx: String) -> int:
	if tx == "":
		return 0
	var payout := maxi(PIGGY_MIN, piggy_coins())
	if not grant("iap:" + tx, {"coins": payout}, "piggy_bank"):
		return 0
	var e := _econ()
	e["piggy_coins"] = 0
	e["piggy_broken"] = piggy_broken() + 1
	GameState.save_now()
	AnalyticsService.track("piggy_bank_broken", {"coins": payout})
	wallet_changed.emit()
	return payout


# --- adding ---------------------------------------------------------------------------

func grant(grant_id: String, contents: Dictionary, source: String) -> bool:
	## Adds coins/items from `contents` (keys: coins, hint, shuffle, undo) once per grant id.
	## Returns false (and changes nothing) if this id was already granted.
	if grant_id == "" or has_grant(grant_id):
		return false
	var e := _econ()
	var limits: Dictionary = cfg.get("limits", {})
	var added_coins := int(contents.get("coins", 0))
	if added_coins > 0:
		e.coins = mini(coins() + added_coins, int(limits.get("max_coins", 999999)))
	var changed_items: Array = []
	for item in items():
		var n := int(contents.get(item, 0))
		if n > 0:
			e.inv[item] = mini(count(item) + n, int(limits.get("max_item", 999)))
			changed_items.append(item)
	e.ledger[grant_id] = int(Time.get_unix_time_from_system())
	GameState.save_now()
	if added_coins > 0:
		AnalyticsService.track("currency_earned", {"source": source, "amount": added_coins})
		wallet_changed.emit()
	for item in changed_items:
		inventory_changed.emit(item)
	return true


# --- spending -------------------------------------------------------------------------

func price(item: String, qty: int) -> int:
	## Coin price for a pack of `qty`, or -1 if that pack is not sold.
	var table: Dictionary = cfg.get("prices", {}).get(item, {})
	return int(table.get(str(qty), -1))


func pack_sizes(item: String) -> Array:
	var out: Array = []
	for k in cfg.get("prices", {}).get(item, {}):
		out.append(int(k))
	out.sort()
	return out


func can_afford(item: String, qty: int) -> bool:
	var p := price(item, qty)
	return p >= 0 and coins() >= p


func buy(item: String, qty: int) -> bool:
	var p := price(item, qty)
	if p < 0 or coins() < p:
		return false
	var e := _econ()
	e.coins = coins() - p
	e.inv[item] = mini(count(item) + qty, int(cfg.get("limits", {}).get("max_item", 999)))
	GameState.save_now()
	AnalyticsService.track("currency_spent", {"item": item, "qty": qty, "amount": p})
	wallet_changed.emit()
	inventory_changed.emit(item)
	return true


func consume(item: String) -> bool:
	## Uses one booster. Always succeeds (without spending) when the economy is off.
	if helpers_free():
		return true
	if count(item) <= 0:
		return false
	_econ().inv[item] = count(item) - 1
	GameState.request_save()
	inventory_changed.emit(item)
	return true


func spend_coins(amount: int, reason: String) -> bool:
	## Coins paid for an action rather than an item (continuing after a full tray).
	if amount <= 0 or helpers_free():
		return true
	if coins() < amount:
		return false
	_econ().coins = coins() - amount
	GameState.save_now()
	AnalyticsService.track("currency_spent", {"item": reason, "qty": 1, "amount": amount})
	wallet_changed.emit()
	return true


# --- rewards and config ---------------------------------------------------------------

func level_reward(level_id: int) -> int:
	for band in cfg.get("rewards", {}).get("level_first_clear", []):
		if level_id >= int(band.from) and level_id <= int(band.to):
			return int(band.coins)
	return 0


func reward(key: String) -> int:
	## world_complete, daily_first_clear, daily_tasks_claim
	return int(cfg.get("rewards", {}).get(key, 0))


func free_undos_per_board() -> int:
	return 0 if helpers_free() else int(cfg.get("free_undos_per_board", 0))


func free_rescue_shuffles_per_board() -> int:
	return int(cfg.get("free_rescue_shuffles_per_board", 0))


func free_rescue_shuffles_for_level(level_id: int) -> int:
	if helpers_free():
		return 0
	var max_lvl := int(cfg.get("free_rescue_shuffle_max_level", 999999))
	return free_rescue_shuffles_per_board() if (level_id > 0 and level_id <= max_lvl) else 0


func free_play_limits() -> Dictionary:
	var d: Variant = cfg.get("free_play_limits", {})
	return d if typeof(d) == TYPE_DICTIONARY else {}


func continue_costs() -> Array:
	## Coin price of the n-th "send tiles back" on one board (0 = free).
	return cfg.get("continue_costs", [0, 100, 200])


func rewarded_cfg(placement: String) -> Dictionary:
	return cfg.get("rewarded", {}).get(placement, {})


func rewarded_placements() -> Array:
	return cfg.get("rewarded", {}).keys()


func booster_placement(item: String) -> String:
	var p := "rv_" + item
	return p if cfg.get("rewarded", {}).has(p) else "booster"


func booster_ad_qty(item: String) -> int:
	return maxi(1, int(rewarded_cfg(booster_placement(item)).get("item_qty", 1)))


func ad_unit_for(placement: String) -> String:
	## App placement (win_double, booster, shop_coins, bloom_bonus, interstitial) -> ad unit name.
	if placement == "interstitial":
		return str(cfg.get("interstitial", {}).get("ad_unit", ""))
	return str(rewarded_cfg(placement).get("ad_unit", ""))


func iap_contents(product_id: String) -> Dictionary:
	return cfg.get("iap_contents", {}).get(product_id, {})


func starter_bundle_min_level() -> int:
	return int(cfg.get("starter_bundle_min_level", 0))


func welcome_contents() -> Dictionary:
	return cfg.get("legacy_welcome_grant", {})


func welcome_notice_pending() -> bool:
	return bool(_econ().get("welcome_notice_pending", false))


func clear_welcome_notice() -> void:
	_econ().welcome_notice_pending = false
	GameState.request_save()


func cap_day(today: String) -> String:
	## Day used for daily ad caps: never earlier than the latest day seen, so turning the
	## clock back cannot reset a cap.
	var e := _econ()
	var hw := str(e.get("clock_hw_day", ""))
	if today > hw:
		e.clock_hw_day = today
		return today
	return hw


func _prune_ad_ledger() -> void:
	var e := _econ()
	var ad_ids: Array = []
	for k in e.ledger:
		if str(k).begins_with("ad:"):
			ad_ids.append(k)
	if ad_ids.size() <= AD_LEDGER_KEEP:
		return
	ad_ids.sort_custom(func(a: String, b: String) -> bool: return int(e.ledger[a]) < int(e.ledger[b]))
	for i in ad_ids.size() - AD_LEDGER_KEEP:
		e.ledger.erase(ad_ids[i])

extends Node
## Advertising facade: rewarded ads, interstitials and the bottom banner.
##
## Rules enforced here, independent of any provider:
## - Rewarded ads are opt-in. App placements (win_double, booster, shop_coins, bloom_bonus) map
##   to ad units in data/config/economy.json, each with its own daily cap plus a global cap.
## - A reward is granted at most once per grant_id (persisted), so duplicate SDK callbacks,
##   app restarts mid-ad or double taps cannot double-grant. Grant ids from next_grant_id()
##   use a lifetime sequence, so turning the clock back cannot replay one. Daily caps count by
##   EconomyService.cap_day(), which never moves backwards.
## - Interstitials only at "Next level" after a win, from level `interstitial_first_level`, at
##   least `interstitial_min_levels_between` levels and `fullscreen_min_seconds_between`
##   seconds after the previous full-screen ad (rewarded included; app start counts as one),
##   never right after a rewarded ad in the same level, never in the tutorial or for Remove
##   Ads owners, capped per day. The continue callback always runs exactly once.
## - Signed remote policy from MonetizationConfig layers additional kill switches,
##   first-ad delay, global/format/placement cooldowns, session/day caps, and everyNthEvent
##   cadence ON TOP of local safety gates without ever weakening privacy, IAP, or readiness.

signal rewarded_result(placement: String, status: String)  # granted | not_completed | failed | unavailable | duplicate | capped | busy
signal availability_changed   # a rewarded/interstitial unit finished loading or failed
signal banner_layout_changed

enum State { DISABLED, NO_PROVIDER, WAITING_CONSENT, READY }

const LEVELPLAY_CONFIG := "res://data/config/levelplay.json"
const RETRY_STEPS_S := [30, 60, 120, 300]
const INTERSTITIAL_RESUME_GRACE_S := 8.0
const INTERSTITIAL_HARD_TIMEOUT_S := 150.0

var state: int = State.DISABLED
var state_reason: String = ""
var provider: AdProviderBase = null
var banner_height_px: int = 0
var _banner_started: bool = false
var _banner_visible_now: bool = false
var _banner_visibility_impression_counted: bool = false
var _showing: bool = false
var _rewarded_since_level_start: bool = false
var _last_fullscreen_ticks: int = 0      ## msec ticks; app start counts as a full-screen moment
var _session_start_ticks: int = 0
var _last_actual_fullscreen_ticks: int = -1
var _retry_index: Dictionary = {}       ## unit -> index into RETRY_STEPS_S
var _pending_close: Callable = Callable()
var _close_serial: int = 0

var _format_session_impressions: Dictionary = {}      ## format -> count in current session
var _last_format_impression_ticks: Dictionary = {}    ## format -> msec ticks
var _last_placement_impression_ticks: Dictionary = {} ## resolved placement key -> msec ticks
var _placement_event_counts: Dictionary = {}          ## resolved placement key -> count
var _last_requested_placement_by_unit: Dictionary = {}
var _first_ad_delay_timer: Timer = null


func _ready() -> void:
	_session_start_ticks = Time.get_ticks_msec()
	_last_fullscreen_ticks = _session_start_ticks
	initialize()
	_debug_log_state()
	if not PrivacyService.consent_changed.is_connected(_on_consent_changed):
		PrivacyService.consent_changed.connect(_on_consent_changed)
	if not IAPService.entitlements_changed.is_connected(_sync_banner):
		IAPService.entitlements_changed.connect(_sync_banner)
	if not SeasonPassService.pass_changed.is_connected(_sync_banner):
		SeasonPassService.pass_changed.connect(_sync_banner)
	if not GameState.progress_changed.is_connected(_sync_banner):
		GameState.progress_changed.connect(_sync_banner)
	if MonetizationConfig and not MonetizationConfig.policy_changed.is_connected(_on_monetization_policy_changed):
		MonetizationConfig.policy_changed.connect(_on_monetization_policy_changed)
	call_deferred("_connect_lifecycle")
	_schedule_first_ad_delay_timer()
	_sync_banner()


func _connect_lifecycle() -> void:
	if not Router.app_paused.is_connected(_on_banner_pause):
		Router.app_paused.connect(_on_banner_pause)
	if not Router.app_resumed.is_connected(_on_app_resumed):
		Router.app_resumed.connect(_on_app_resumed)


func _on_monetization_policy_changed() -> void:
	_schedule_first_ad_delay_timer()
	_sync_banner()
	preload_all()
	availability_changed.emit()


func _schedule_first_ad_delay_timer() -> void:
	if _first_ad_delay_timer != null and is_instance_valid(_first_ad_delay_timer):
		_first_ad_delay_timer.stop()
		_first_ad_delay_timer.queue_free()
		_first_ad_delay_timer = null
	if not is_inside_tree() or not MonetizationConfig:
		return
	var delay := MonetizationConfig.first_ad_delay_seconds()
	if delay <= 0:
		return
	var remaining := float(delay) - seconds_since_session_start()
	if remaining <= 0.0:
		return
	_first_ad_delay_timer = Timer.new()
	_first_ad_delay_timer.one_shot = true
	_first_ad_delay_timer.wait_time = remaining + 0.05
	_first_ad_delay_timer.timeout.connect(_on_first_ad_delay_elapsed)
	add_child(_first_ad_delay_timer)
	_first_ad_delay_timer.start()


func _on_first_ad_delay_elapsed() -> void:
	if _first_ad_delay_timer != null and is_instance_valid(_first_ad_delay_timer):
		_first_ad_delay_timer.queue_free()
		_first_ad_delay_timer = null
	_sync_banner()
	preload_all()
	availability_changed.emit()


func _on_consent_changed() -> void:
	_sync_banner()
	if state == State.WAITING_CONSENT:
		initialize()
	elif provider:
		provider.set_personalized(_personalized())


func _personalized() -> bool:
	return PrivacyService.ads_consent() in ["obtained", "not_required"]


func _consent_allows() -> bool:
	if PrivacyService.can_initialize_ads():
		return true
	return FeatureFlags.enabled("ads_allow_unset_consent") and PrivacyService.ads_consent() == "unset"


func initialize() -> void:
	if not FeatureFlags.enabled("ads_enabled"):
		state = State.DISABLED
		state_reason = "feature_flag_off"
		return
	if provider == null:
		if FeatureFlags.enabled("qa_mock_services") and OS.is_debug_build():
			provider = MockAdProvider.new()
		elif LevelPlayAdProvider.available():
			provider = LevelPlayAdProvider.new()
		else:
			state = State.NO_PROVIDER
			state_reason = "no_native_ad_plugin_integrated"
			return
		provider.load_state_changed.connect(_on_load_state)
	if not _consent_allows():
		state = State.WAITING_CONSENT
		state_reason = "consent_not_recorded"
		return
	_connect_native_telemetry_signals()
	provider.initialize(_personalized())
	state = State.READY
	state_reason = ""
	_schedule_first_ad_delay_timer()
	preload_all()


func _debug_log_state() -> void:
	if OS.is_debug_build():
		print("AdsService state=%s reason=%s consent=%s tz=%s region=%s" % [State.keys()[state], state_reason,
			PrivacyService.ads_consent(), PrivacyService.device_time_zone(), PrivacyService.device_region()])


func set_consent(personalized: bool) -> void:
	if provider:
		provider.set_personalized(personalized)


func _today() -> String:
	return EconomyService.cap_day(Time.get_date_string_from_system(false))


func _now_unix() -> int:
	return int(Time.get_unix_time_from_system())


# --- remote policy helpers -----------------------------------------------------------

func seconds_since_session_start() -> float:
	return maxf(0.0, (Time.get_ticks_msec() - _session_start_ticks) / 1000.0)


func _first_ad_delay_satisfied() -> bool:
	if not MonetizationConfig:
		return true
	var delay := MonetizationConfig.first_ad_delay_seconds()
	return delay <= 0 or seconds_since_session_start() >= float(delay)


func _global_min_interval_satisfied() -> bool:
	if not MonetizationConfig:
		return true
	var interval := MonetizationConfig.global_min_interval_seconds()
	if interval <= 0 or _last_actual_fullscreen_ticks < 0:
		return true
	return ((Time.get_ticks_msec() - _last_actual_fullscreen_ticks) / 1000.0) >= float(interval)


func _format_daily_counts() -> Dictionary:
	var a: Dictionary = GameState.data.ads
	if not a.has("format_daily") or typeof(a["format_daily"]) != TYPE_DICTIONARY:
		a["format_daily"] = {"day": _today(), "counts": {}}
	var fd: Dictionary = a["format_daily"]
	if str(fd.get("day", "")) != _today():
		fd["day"] = _today()
		fd["counts"] = {}
	if not fd.has("counts") or typeof(fd["counts"]) != TYPE_DICTIONARY:
		fd["counts"] = {}
	return fd["counts"]


func _record_format_impression(fmt: String, resolved_placement_key: String = "") -> void:
	_format_session_impressions[fmt] = int(_format_session_impressions.get(fmt, 0)) + 1
	var daily := _format_daily_counts()
	daily[fmt] = int(daily.get(fmt, 0)) + 1
	var now_ticks := Time.get_ticks_msec()
	_last_format_impression_ticks[fmt] = now_ticks
	if resolved_placement_key != "":
		_last_placement_impression_ticks[resolved_placement_key] = now_ticks


func resolve_placement_rule(placement_key: String, fmt: String) -> Dictionary:
	if not MonetizationConfig:
		return {"key": "", "rule": {}}
	var placements := MonetizationConfig.placements_policy()
	if placements.is_empty():
		return {"key": "", "rule": {}}
	var candidates: Array[String] = [placement_key]
	if placement_key in ["level_complete_continue", "level_complete_exit", "daily_complete_exit"]:
		candidates.append("level_complete")
		candidates.append("interstitial_level_complete")
	candidates.append("default_" + fmt)
	for key in candidates:
		if placements.has(key) and typeof(placements[key]) == TYPE_DICTIONARY:
			return {"key": key, "rule": placements[key]}
	return {"key": "", "rule": {}}


func is_format_allowed(fmt: String, check_interval: bool = true) -> bool:
	if not MonetizationConfig:
		return true
	if not MonetizationConfig.ads_enabled():
		return false
	if not _first_ad_delay_satisfied():
		return false
	var fp := MonetizationConfig.format_policy(fmt)
	if not bool(fp.get("enabled", true)):
		return false
	var max_sess := int(fp.get("maxPerSession", -1))
	if max_sess >= 0 and int(_format_session_impressions.get(fmt, 0)) >= max_sess:
		return false
	var max_day := int(fp.get("maxPerDay", -1))
	if max_day >= 0 and int(_format_daily_counts().get(fmt, 0)) >= max_day:
		return false
	if check_interval:
		var min_int := int(fp.get("minIntervalSeconds", 0))
		if min_int > 0 and _last_format_impression_ticks.has(fmt):
			var elapsed := (Time.get_ticks_msec() - int(_last_format_impression_ticks[fmt])) / 1000.0
			if elapsed < float(min_int):
				return false
	return true


func is_placement_allowed(placement_key: String, fmt: String, check_nth_peek: bool = true, check_interval: bool = true) -> bool:
	if not is_format_allowed(fmt, check_interval):
		return false
	var res := resolve_placement_rule(placement_key, fmt)
	var rule: Dictionary = res.rule
	if rule.is_empty():
		return true
	if rule.has("enabled") and not bool(rule["enabled"]):
		return false
	if check_interval and rule.has("minIntervalSeconds") and rule["minIntervalSeconds"] != null:
		var p_int := maxi(0, int(rule["minIntervalSeconds"]))
		if p_int > 0 and _last_placement_impression_ticks.has(res.key):
			var elapsed := (Time.get_ticks_msec() - int(_last_placement_impression_ticks[res.key])) / 1000.0
			if elapsed < float(p_int):
				return false
	if check_nth_peek and rule.has("everyNthEvent") and rule["everyNthEvent"] != null:
		var nth := int(rule["everyNthEvent"])
		if nth > 1:
			var next_count := int(_placement_event_counts.get(res.key, 0)) + 1
			if (next_count % nth) != 0:
				return false
	return true


func peek_placement_nth_allowed(placement_key: String, fmt: String) -> bool:
	var res := resolve_placement_rule(placement_key, fmt)
	var rule: Dictionary = res.rule
	if rule.is_empty() or not rule.has("everyNthEvent") or rule["everyNthEvent"] == null:
		return true
	var nth := int(rule["everyNthEvent"])
	if nth <= 1:
		return true
	var next_count := int(_placement_event_counts.get(res.key, 0)) + 1
	return (next_count % nth) == 0


func record_placement_event(placement_key: String, fmt: String) -> bool:
	var res := resolve_placement_rule(placement_key, fmt)
	var rule: Dictionary = res.rule
	if rule.is_empty() or not rule.has("everyNthEvent") or rule["everyNthEvent"] == null:
		return true
	var nth := int(rule["everyNthEvent"])
	if nth <= 1:
		return true
	var count := int(_placement_event_counts.get(res.key, 0)) + 1
	_placement_event_counts[res.key] = count
	return (count % nth) == 0


func _has_remote_every_nth(placement_key: String, fmt: String) -> bool:
	if not MonetizationConfig or not MonetizationConfig.has_remote_policy:
		return false
	var res := resolve_placement_rule(placement_key, fmt)
	var rule: Dictionary = res.rule
	return not rule.is_empty() and rule.has("everyNthEvent") and rule["everyNthEvent"] != null and int(rule["everyNthEvent"]) >= 1


# --- rewarded -----------------------------------------------------------------------

func unit_for(placement: String) -> String:
	return EconomyService.ad_unit_for(placement)


func _counts() -> Dictionary:
	## Today's per-placement counts (reset when the cap day changes).
	var a: Dictionary = GameState.data.ads
	if str(a.get("rewarded_day", "")) != _today():
		a.rewarded_day = _today()
		a.rewarded_count = 0
		a.rewarded_counts = {}
	return a.rewarded_counts


func rewarded_remaining_today() -> int:
	_counts()
	var local_rem := maxi(0, FeatureFlags.get_int("rewarded_daily_cap") - int(GameState.data.ads.rewarded_count))
	if MonetizationConfig and MonetizationConfig.has_remote_policy:
		if not MonetizationConfig.ads_enabled():
			return 0
		var fp := MonetizationConfig.format_policy("rewarded")
		if not bool(fp.get("enabled", true)):
			return 0
		var max_sess := int(fp.get("maxPerSession", -1))
		if max_sess >= 0:
			local_rem = mini(local_rem, maxi(0, max_sess - int(_format_session_impressions.get("rewarded", 0))))
		var max_day := int(fp.get("maxPerDay", -1))
		if max_day >= 0 and not FeatureFlags.has_override("rewarded_daily_cap"):
			local_rem = mini(local_rem, maxi(0, max_day - int(_format_daily_counts().get("rewarded", 0))))
	return local_rem


func placement_remaining_today(placement: String) -> int:
	var cap := int(EconomyService.rewarded_cfg(placement).get("daily_cap", 0))
	var used := int(_counts().get(placement, 0))
	return mini(maxi(0, cap - used), rewarded_remaining_today())


func next_grant_id(placement: String) -> String:
	## Unique for every watched ad of a placement over the app's lifetime.
	return "ad:%s:%d" % [placement, int(GameState.data.ads.placement_seq.get(placement, 0)) + 1]


func load_rewarded(placement: String) -> void:
	if state != State.READY or not FeatureFlags.enabled("rewarded_ads_enabled"):
		return
	if MonetizationConfig:
		if not MonetizationConfig.ads_enabled():
			return
		var fp := MonetizationConfig.format_policy("rewarded")
		if not bool(fp.get("enabled", true)):
			return
		var pr: Dictionary = resolve_placement_rule(placement, "rewarded").rule
		if pr.has("enabled") and not bool(pr["enabled"]):
			return
	var unit := unit_for(placement)
	if unit != "" and not provider.is_rewarded_loaded(unit):
		_last_requested_placement_by_unit[unit] = placement
		if MonetizationTelemetry:
			MonetizationTelemetry.track_ad_event("ad_requested", "rewarded", placement)
		provider.load_rewarded(unit)


func is_rewarded_ready(placement: String) -> bool:
	if state != State.READY or not FeatureFlags.enabled("rewarded_ads_enabled") or _showing:
		return false
	if placement_remaining_today(placement) <= 0:
		return false
	if not _global_min_interval_satisfied():
		return false
	if not is_placement_allowed(placement, "rewarded", true, true):
		return false
	var unit := unit_for(placement)
	return unit != "" and provider.is_rewarded_loaded(unit)


func show_rewarded(placement: String, grant_id: String, on_granted: Callable) -> void:
	## on_granted is called at most once per grant_id across the app's lifetime.
	if GameState.data.ads.reward_grants.has(grant_id):
		rewarded_result.emit(placement, "duplicate")
		return
	if _showing:
		rewarded_result.emit(placement, "busy")
		return
	var unit := unit_for(placement)
	var base_ready := (state == State.READY and FeatureFlags.enabled("rewarded_ads_enabled")
		and placement_remaining_today(placement) > 0
		and _global_min_interval_satisfied()
		and is_placement_allowed(placement, "rewarded", false, true)
		and unit != "" and provider.is_rewarded_loaded(unit))
	if not base_ready:
		rewarded_result.emit(placement, "unavailable" if placement_remaining_today(placement) > 0 else "capped")
		load_rewarded(placement)
		return
	if not record_placement_event(placement, "rewarded"):
		rewarded_result.emit(placement, "unavailable")
		return
	_showing = true
	AnalyticsService.track("rewarded_ad_offered", {"placement": placement})
	if _banner_plugin() == null and MonetizationTelemetry:
		MonetizationTelemetry.track_ad_event("ad_displayed", "rewarded", placement)
	var done := [false]
	provider.show_rewarded(unit, placement, func(earned: bool, show_failed: bool) -> void:
		# The first callback decides; a later duplicate only matters if it carries the reward
		# (the grant id still prevents a second grant).
		if done[0] and not earned:
			return
		done[0] = true
		_on_reward_callback(placement, grant_id, earned, show_failed, on_granted))


func _on_reward_callback(placement: String, grant_id: String, earned: bool, show_failed: bool, on_granted: Callable) -> void:
	_showing = false
	_stamp_fullscreen()
	if not show_failed:
		var res := resolve_placement_rule(placement, "rewarded")
		_record_format_impression("rewarded", str(res.key))
	if not earned:
		if show_failed:
			AnalyticsService.track("rewarded_ad_failed", {"placement": placement, "reason": "show_failed"})
			if MonetizationTelemetry:
				MonetizationTelemetry.track_ad_event("ad_load_failed", "rewarded", placement, {"error_code": "show_failed"})
		elif MonetizationTelemetry:
			MonetizationTelemetry.track_ad_event("ad_closed", "rewarded", placement)
		rewarded_result.emit(placement, "failed" if show_failed else "not_completed")
		load_rewarded(placement)
		return
	var a: Dictionary = GameState.data.ads
	if a.reward_grants.has(grant_id):
		rewarded_result.emit(placement, "duplicate")  # duplicate SDK callback
		return
	a.reward_grants.append(grant_id)
	if a.reward_grants.size() > 400:
		a.reward_grants = a.reward_grants.slice(a.reward_grants.size() - 400)
	var counts := _counts()
	counts[placement] = int(counts.get(placement, 0)) + 1
	a.rewarded_count = int(a.rewarded_count) + 1
	a.placement_seq[placement] = int(a.placement_seq.get(placement, 0)) + 1
	_rewarded_since_level_start = true
	GameState.save_now()
	AnalyticsService.track("rewarded_ad_completed", {"placement": placement})
	if MonetizationTelemetry:
		MonetizationTelemetry.track_ad_event("ad_reward_earned", "rewarded", placement)
		MonetizationTelemetry.track_ad_event("ad_closed", "rewarded", placement)
	if on_granted.is_valid():
		on_granted.call()
	rewarded_result.emit(placement, "granted")
	load_rewarded(placement)


func _stamp_fullscreen() -> void:
	var now := Time.get_ticks_msec()
	_last_fullscreen_ticks = now
	_last_actual_fullscreen_ticks = now
	GameState.data.ads.last_fullscreen_unix = _now_unix()


func preload_all() -> void:
	## Keeps every unit the player can currently use loaded (the SDK caches one ad each).
	if state != State.READY:
		return
	if MonetizationConfig and not MonetizationConfig.ads_enabled():
		return
	if FeatureFlags.enabled("rewarded_ads_enabled"):
		for p in EconomyService.rewarded_placements():
			if placement_remaining_today(p) > 0:
				load_rewarded(p)
	if _interstitial_eligible_soon():
		load_interstitial()


func _on_load_state(unit: String, loaded: bool, failed: bool) -> void:
	var fmt := "interstitial" if unit == unit_for("interstitial") else "rewarded"
	var placement := str(_last_requested_placement_by_unit.get(unit, unit))
	if loaded:
		_retry_index.erase(unit)
		if MonetizationTelemetry:
			MonetizationTelemetry.track_ad_event("ad_loaded", fmt, placement)
	elif failed:
		if MonetizationTelemetry and provider:
			var code := provider.last_error_code(unit)
			MonetizationTelemetry.track_ad_event("ad_load_failed", fmt, placement, {
				"error_code": str(code) if code >= 0 else "no_fill",
			})
		if is_inside_tree():
			var i := int(_retry_index.get(unit, 0))
			_retry_index[unit] = mini(i + 1, RETRY_STEPS_S.size() - 1)
			get_tree().create_timer(RETRY_STEPS_S[i]).timeout.connect(preload_all)
	availability_changed.emit()


# --- interstitials ------------------------------------------------------------------

func on_level_started() -> void:
	_rewarded_since_level_start = false


func on_level_finished() -> void:
	GameState.data.ads.levels_since_interstitial = int(GameState.data.ads.levels_since_interstitial) + 1


func _ad_free() -> bool:
	return IAPService.has_entitlement("remove_ads") or SeasonPassService.is_vip()


func _interstitial_eligible_soon() -> bool:
	if MonetizationConfig:
		if not MonetizationConfig.ads_enabled():
			return false
		if not bool(MonetizationConfig.format_policy("interstitial").get("enabled", true)):
			return false
	return FeatureFlags.enabled("interstitials_enabled") and not _ad_free() \
		and bool(GameState.data.get("tutorial_done", false)) \
		and GameState.highest_completed() + 1 >= FeatureFlags.get_int("interstitial_first_level")


func _seconds_since_fullscreen() -> float:
	var in_session := (Time.get_ticks_msec() - _last_fullscreen_ticks) / 1000.0
	var across := float(_now_unix() - int(GameState.data.ads.get("last_fullscreen_unix", 0)))
	if across < 0.0:
		across = 0.0  # clock moved back: treat as "just now"
	return minf(in_session, across)


func _can_show_interstitial_base(context: String, level_id: int) -> bool:
	if context not in ["level_complete_continue", "level_complete_exit", "daily_complete_exit"]:
		return false
	if state != State.READY or not FeatureFlags.enabled("interstitials_enabled") or _showing:
		return false
	if _ad_free():
		return false
	if not bool(GameState.data.get("tutorial_done", false)):
		return false
	var effective_level := maxi(level_id, GameState.highest_completed()) if context == "daily_complete_exit" else level_id
	if effective_level < FeatureFlags.get_int("interstitial_first_level"):
		return false
	if _rewarded_since_level_start:
		return false
	if not _global_min_interval_satisfied():
		return false
	if not is_placement_allowed(context, "interstitial", false, true):
		return false
	if _seconds_since_fullscreen() < FeatureFlags.get_int("fullscreen_min_seconds_between"):
		return false
	var a: Dictionary = GameState.data.ads
	if not _has_remote_every_nth(context, "interstitial") or FeatureFlags.has_override("interstitial_min_levels_between"):
		if int(a.levels_since_interstitial) < FeatureFlags.get_int("interstitial_min_levels_between"):
			return false
	var count := int(a.interstitial_count) if str(a.interstitial_day) == _today() else 0
	if count >= FeatureFlags.get_int("interstitial_daily_cap"):
		return false
	return provider.is_interstitial_loaded(unit_for("interstitial"))


func can_show_interstitial_now(context: String, level_id: int = 0) -> bool:
	## context must be a natural post-board break; never mid-board/tutorial.
	if not _can_show_interstitial_base(context, level_id):
		return false
	return peek_placement_nth_allowed(context, "interstitial")


func load_interstitial() -> void:
	if state != State.READY or not FeatureFlags.enabled("interstitials_enabled"):
		return
	if MonetizationConfig:
		if not MonetizationConfig.ads_enabled():
			return
		if not bool(MonetizationConfig.format_policy("interstitial").get("enabled", true)):
			return
	var unit := unit_for("interstitial")
	if unit != "" and not provider.is_interstitial_loaded(unit):
		_last_requested_placement_by_unit[unit] = "level_complete"
		if MonetizationTelemetry:
			MonetizationTelemetry.track_ad_event("ad_requested", "interstitial", "level_complete")
		provider.load_interstitial(unit)


func show_interstitial(context: String, level_id: int, on_closed: Callable) -> void:
	## on_closed runs exactly once: right away when no ad is due, else when the ad closes.
	if not _can_show_interstitial_base(context, level_id):
		load_interstitial()
		on_closed.call()
		return
	if not record_placement_event(context, "interstitial"):
		load_interstitial()
		on_closed.call()
		return
	var a: Dictionary = GameState.data.ads
	if str(a.interstitial_day) != _today():
		a.interstitial_day = _today()
		a.interstitial_count = 0
	a.interstitial_count = int(a.interstitial_count) + 1
	a.levels_since_interstitial = 0
	_stamp_fullscreen()
	var res := resolve_placement_rule(context, "interstitial")
	_record_format_impression("interstitial", str(res.key))
	GameState.save_now()
	AnalyticsService.track("interstitial_shown", {"level": level_id})
	if _banner_plugin() == null and MonetizationTelemetry:
		MonetizationTelemetry.track_ad_event("ad_displayed", "interstitial", context)
	_showing = true
	_close_serial += 1
	var serial := _close_serial
	_pending_close = on_closed
	if is_inside_tree():
		get_tree().create_timer(INTERSTITIAL_HARD_TIMEOUT_S).timeout.connect(_finish_interstitial.bind(serial))
	provider.show_interstitial(unit_for("interstitial"), "interstitial_level_complete", _finish_interstitial.bind(serial))


func _finish_interstitial(serial: int) -> void:
	if serial != _close_serial or not _pending_close.is_valid():
		return
	var cb := _pending_close
	_pending_close = Callable()
	_showing = false
	_stamp_fullscreen()
	if MonetizationTelemetry:
		MonetizationTelemetry.track_ad_event("ad_closed", "interstitial", "level_complete")
	GameState.data.ads["interstitials_lifetime"] = int(GameState.data.ads.get("interstitials_lifetime", 0)) + 1
	var life := int(GameState.data.ads.get("interstitials_lifetime", 1))
	if not _ad_free() and str(GameState.data.ads.get("no_ads_offer_last_day", "")) != _today() \
			and (life in [2, 6] or (life > 6 and life % 6 == 0)):
		GameState.data.ads["first_interstitial_offer_pending"] = true
	GameState.save_now()
	cb.call()
	load_interstitial()


func _on_app_resumed() -> void:
	_on_banner_resume()
	# If the SDK never reports the close (rare), continue shortly after the app is back.
	if _pending_close.is_valid() and is_inside_tree():
		get_tree().create_timer(INTERSTITIAL_RESUME_GRACE_S).timeout.connect(_finish_interstitial.bind(_close_serial))


func dispose() -> void:
	if provider:
		provider.dispose()
	provider = null
	state = State.DISABLED
	_showing = false
	_pending_close = Callable()
	_rewarded_since_level_start = false
	_retry_index.clear()
	_session_start_ticks = Time.get_ticks_msec()
	_last_actual_fullscreen_ticks = -1
	_format_session_impressions.clear()
	_last_format_impression_ticks.clear()
	_last_placement_impression_ticks.clear()
	_placement_event_counts.clear()
	_last_requested_placement_by_unit.clear()
	_banner_visible_now = false
	_banner_visibility_impression_counted = false
	if _first_ad_delay_timer != null and is_instance_valid(_first_ad_delay_timer):
		_first_ad_delay_timer.stop()
		_first_ad_delay_timer.queue_free()
		_first_ad_delay_timer = null


# --- bottom banner (LevelPlay + Meta) ------------------------------------------------

var _banner_suppress_count: int = 0  ## screens that hide the banner (gameplay, tutorial)


func set_banner_suppressed(on: bool) -> void:
	## Gameplay hides the bottom banner so the board gets the whole screen. Counted, so a
	## gameplay screen replacing another (next level, restart) never flashes the banner.
	var before := _banner_suppress_count > 0
	_banner_suppress_count = maxi(0, _banner_suppress_count + (1 if on else -1))
	if (_banner_suppress_count > 0) != before:
		_sync_banner()


func banner_allowed() -> bool:
	if _banner_suppress_count > 0:
		return false
	if not FeatureFlags.enabled("banner_ads_enabled"):
		return false
	if _ad_free():
		return false
	if GameState.highest_completed() < FeatureFlags.get_int("banner_first_level"):
		return false
	# "unset" only means a Europe/UK device that has not answered the consent dialog yet.
	# A decline still allows non-personalized ads.
	if PrivacyService.ads_consent() == "unset":
		return false
	return is_placement_allowed("banner", "banner", false, true)


func banner_canvas_inset(vp: Viewport) -> int:
	## Extra bottom margin, in canvas pixels, once a real banner is on screen.
	if banner_height_px <= 0 or not banner_allowed():
		return 0
	var win := DisplayServer.window_get_size()
	if win.y <= 0:
		return 0
	return int(ceil(float(banner_height_px) * vp.get_visible_rect().size.y / float(win.y)))


func _sync_banner() -> void:
	var plugin := _banner_plugin()
	if not banner_allowed():
		banner_height_px = 0
		_banner_visible_now = false
		_banner_visibility_impression_counted = false
		if plugin:
			plugin.set_enabled(false)
		banner_layout_changed.emit()
		return
	if plugin == null:
		return
	_connect_native_telemetry_signals()
	var cfg := _levelplay_config()
	if cfg.is_empty():
		return
	var personalized := PrivacyService.ads_consent() in ["obtained", "not_required"]
	if not _banner_started:
		if not plugin.banner_visibility.is_connected(_on_banner_visibility):
			plugin.banner_visibility.connect(_on_banner_visibility)
		if MonetizationTelemetry:
			MonetizationTelemetry.track_ad_event("ad_requested", "banner", "banner")
		plugin.start(str(cfg.app_key), str(cfg.banner_ad_unit_id), personalized)
		_banner_started = true
	else:
		plugin.set_personalized(personalized)
		plugin.set_enabled(true)


func _levelplay_config() -> Dictionary:
	if not (OS.has_feature("android") or OS.has_feature("ios")):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEVELPLAY_CONFIG))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var section: Variant = parsed.get("ios" if OS.has_feature("ios") else "android", {})
	if typeof(section) != TYPE_DICTIONARY:
		return {}
	if str(section.get("app_key", "")) == "" or str(section.get("banner_ad_unit_id", "")) == "":
		return {}
	return section


func _banner_plugin() -> Object:
	if Engine.has_singleton("LevelPlayBanner"):
		return Engine.get_singleton("LevelPlayBanner")
	return null


func _connect_native_telemetry_signals() -> void:
	var plugin := _banner_plugin()
	if plugin == null:
		return
	if plugin.has_signal("ad_impression") and not plugin.is_connected("ad_impression", _on_native_ad_impression):
		plugin.connect("ad_impression", _on_native_ad_impression)
	if plugin.has_signal("ad_displayed") and not plugin.is_connected("ad_displayed", _on_native_ad_displayed):
		plugin.connect("ad_displayed", _on_native_ad_displayed)
	if plugin.has_signal("ad_clicked") and not plugin.is_connected("ad_clicked", _on_native_ad_clicked):
		plugin.connect("ad_clicked", _on_native_ad_clicked)
	if plugin.has_signal("banner_load_failed") and not plugin.is_connected("banner_load_failed", _on_native_banner_load_failed):
		plugin.connect("banner_load_failed", _on_native_banner_load_failed)


func _on_native_ad_impression(ad_format: String, ad_unit_id: String, ad_network: String, placement: String, auction_id: String, revenue_str: String, country: String) -> void:
	if MonetizationTelemetry:
		var fields := {
			"network": ad_network,
			"impression_id": auction_id,
			"country_code": country,
		}
		if revenue_str != "" and revenue_str.is_valid_float():
			fields["impression_revenue"] = float(revenue_str)
			fields["currency"] = "USD"
		MonetizationTelemetry.track_ad_event("ad_impression", ad_format, placement if placement != "" else ad_unit_id, fields)
		if MonetizationTelemetry.normalize_ad_format(ad_format) == "banner":
			if _banner_visibility_impression_counted:
				_banner_visibility_impression_counted = false
			else:
				var res := resolve_placement_rule("banner", "banner")
				_record_format_impression("banner", str(res.key))
			if not banner_allowed():
				_sync_banner()


func _on_native_ad_displayed(ad_format: String, ad_unit_id: String, ad_network: String, placement: String, auction_id: String, country: String) -> void:
	if not MonetizationTelemetry:
		return
	MonetizationTelemetry.track_ad_event("ad_displayed", ad_format, placement if placement != "" else ad_unit_id, {
		"network": ad_network,
		"impression_id": auction_id,
		"country_code": country,
	})


func _on_native_ad_clicked(ad_format: String, ad_unit_id: String, ad_network: String, placement: String, auction_id: String) -> void:
	if not MonetizationTelemetry:
		return
	MonetizationTelemetry.track_ad_event("ad_clicked", ad_format, placement if placement != "" else ad_unit_id, {
		"network": ad_network,
		"impression_id": auction_id,
	})


func _on_native_banner_load_failed(_ad_unit_id: String, error_code: int) -> void:
	if MonetizationTelemetry:
		MonetizationTelemetry.track_ad_event("ad_load_failed", "banner", "banner", {
			"error_code": str(error_code) if error_code >= 0 else "no_fill",
		})


func _on_banner_visibility(visible: bool, height_px: int) -> void:
	var shown := visible and banner_allowed()
	banner_height_px = height_px if shown else 0
	if shown and not _banner_visible_now:
		_banner_visible_now = true
		_banner_visibility_impression_counted = true
		var res := resolve_placement_rule("banner", "banner")
		_record_format_impression("banner", str(res.key))
		if MonetizationTelemetry:
			MonetizationTelemetry.track_ad_event("ad_loaded", "banner", "banner")
	elif not shown:
		_banner_visible_now = false
		_banner_visibility_impression_counted = false
	banner_layout_changed.emit()


func _on_banner_pause() -> void:
	var plugin := _banner_plugin()
	if plugin:
		plugin.on_pause()


func _on_banner_resume() -> void:
	var plugin := _banner_plugin()
	if plugin and banner_allowed():
		plugin.on_resume()

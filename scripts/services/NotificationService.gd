extends Node
## Smart Local Notifications (Phase 4).
## - Pure, deterministic scheduling planner (`build_schedule_plan`) usable in tests and on desktop.
## - Bridges cleanly to native `LiShiNotifications` singleton on Android/iOS if present, without
##   failing on desktop or builds without the native module.
## - Syncs automatically when the app pauses/backgrounds (`Router.app_paused`).

signal permission_changed(granted: bool)
signal schedule_synced(plan: Array)

const SINGLETON := "LiShiNotifications"
const MIN_GAP_SECONDS := 22 * 3600

var last_scheduled: Array = []


func _ready() -> void:
	call_deferred("_connect_lifecycle")


func _connect_lifecycle() -> void:
	if not Router.app_paused.is_connected(_on_app_paused):
		Router.app_paused.connect(_on_app_paused)
	if Engine.has_singleton(SINGLETON):
		var plugin := Engine.get_singleton(SINGLETON)
		if plugin.has_signal("permission_result") and not plugin.permission_result.is_connected(_on_native_permission):
			plugin.permission_result.connect(_on_native_permission)


func _on_app_paused() -> void:
	sync_schedule()


func _notifs() -> Dictionary:
	if not GameState.data.has("notifications") or typeof(GameState.data.notifications) != TYPE_DICTIONARY:
		GameState.data["notifications"] = GameState.defaults().notifications.duplicate(true)
	return GameState.data.notifications


func is_enabled() -> bool:
	return bool(_notifs().get("enabled", true))


func permission_state() -> String:
	return str(_notifs().get("permission", "unset"))


func preferred_hour() -> int:
	return clampi(int(_notifs().get("preferred_hour", 19)), 8, 21)


func set_enabled(on: bool) -> void:
	var n := _notifs()
	if bool(n.get("enabled", true)) == on:
		return
	n["enabled"] = on
	GameState.save_now()
	if on and Engine.has_singleton(SINGLETON) and permission_state() in ["unset", "denied"]:
		request_permission(true)
		return
	sync_schedule()


func should_ask_permission(level_id: int) -> bool:
	var n := _notifs()
	return level_id >= 6 and not bool(n.get("asked", false)) and str(n.get("permission", "unset")) == "unset"


func request_permission(allow_os: bool = true) -> void:
	var n := _notifs()
	n["asked"] = true
	if allow_os and Engine.has_singleton(SINGLETON):
		var plugin := Engine.get_singleton(SINGLETON)
		# Note: Android JNISingleton.has_method() returns false for Java plugin methods.
		if OS.has_feature("android") or OS.has_feature("ios") or plugin.has_method("request_permission"):
			GameState.save_now()
			plugin.request_permission()
			return
	_apply_permission_result(allow_os)


func _on_native_permission(granted: bool) -> void:
	_apply_permission_result(granted)


func _apply_permission_result(granted: bool) -> void:
	var n := _notifs()
	n["asked"] = true
	n["permission"] = "granted" if granted else "denied"
	GameState.save_now()
	AnalyticsService.track("notification_permission_result", {"granted": granted})
	permission_changed.emit(granted)
	sync_schedule()


static func _next_preferred_time(min_unix: int, hour: int) -> int:
	var dt := Time.get_datetime_dict_from_unix_time(min_unix)
	dt["hour"] = hour
	dt["minute"] = 0
	dt["second"] = 0
	var candidate := int(Time.get_unix_time_from_datetime_dict(dt))
	if candidate < min_unix:
		candidate += 86400
	return candidate


func build_schedule_plan(now_unix: int = -1) -> Array:
	if now_unix < 0:
		now_unix = int(Time.get_unix_time_from_system())
	if not is_enabled() or permission_state() == "denied":
		return []
	var hour := preferred_hour()
	var plan: Array = []

	# 1. Calm context-aware daily reminder (+22h minimum)
	var t1 := _next_preferred_time(now_unix + 22 * 3600, hour)
	var np := ProgressionService.lights_progress()
	var body1 := LocalizationService.t("notif_daily_body")
	if np.x >= 0 and (np.y - np.x) == 1:
		body1 = LocalizationService.t("notif_lights_close_body")
	plan.append({
		"id": 1001,
		"tag": "daily_reminder",
		"fire_at_unix": t1,
		"delay_sec": maxi(1, t1 - now_unix),
		"title": LocalizationService.t("notif_daily_title"),
		"body": body1,
	})
	var prev_t := t1

	# 2. Win streak reminder (+46h minimum, only if streak >= 3)
	var streak := ProgressionService.streak_count()
	if streak >= 3:
		var t2 := _next_preferred_time(maxi(now_unix + 46 * 3600, prev_t + MIN_GAP_SECONDS), hour)
		plan.append({
			"id": 1002,
			"tag": "streak_reminder",
			"fire_at_unix": t2,
			"delay_sec": maxi(1, t2 - now_unix),
			"title": LocalizationService.t("notif_streak_title"),
			"body": LocalizationService.t("notif_streak_body", {"count": streak}),
		})
		prev_t = t2

	# 3. Garden re-engagement (+72h minimum, only if player has unlocked >= 1 Bloom discovery)
	if ProgressionService.discoveries_unlocked_count() > 0:
		var t3 := _next_preferred_time(maxi(now_unix + 72 * 3600, prev_t + MIN_GAP_SECONDS), hour)
		plan.append({
			"id": 1003,
			"tag": "garden_reengage",
			"fire_at_unix": t3,
			"delay_sec": maxi(1, t3 - now_unix),
			"title": LocalizationService.t("notif_garden_title"),
			"body": LocalizationService.t("notif_garden_body"),
		})

	return plan


func sync_schedule(now_unix: int = -1) -> Array:
	var plan := build_schedule_plan(now_unix)
	last_scheduled = plan.duplicate(true)
	if Engine.has_singleton(SINGLETON):
		var plugin := Engine.get_singleton(SINGLETON)
		var is_mobile := OS.has_feature("android") or OS.has_feature("ios")
		if is_mobile or plugin.has_method("cancel_all"):
			plugin.cancel_all()
		if is_mobile or plugin.has_method("schedule"):
			for item in plan:
				plugin.schedule(int(item.id), str(item.tag), int(item.delay_sec), str(item.title), str(item.body))
	schedule_synced.emit(last_scheduled)
	return last_scheduled


func request_in_app_review() -> bool:
	## Opens the OS-native In-App Review sheet (Google Play ReviewManager / Apple SKStoreReviewController)
	## without leaving the game. Returns false when running on desktop or without the native module.
	if Engine.has_singleton(SINGLETON):
		var plugin := Engine.get_singleton(SINGLETON)
		if OS.has_feature("android") or OS.has_feature("ios") or plugin.has_method("request_review"):
			return bool(plugin.request_review())
	return false

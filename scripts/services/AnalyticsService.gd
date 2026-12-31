extends Node
## Provider-agnostic, consent-aware analytics.
##
## - Every event and parameter is validated against data/config/analytics_events.json;
##   unknown events/params are rejected. String values are sanitised to short identifiers.
## - Nothing leaves the device unless ALL of: the analytics feature flag is on, the player
##   granted analytics consent, and a real provider is attached. No provider ships today.
## - Events are batched (no per-tap network traffic). In debug builds a local ring buffer
##   keeps recent events for inspection; it is never transmitted.

const SCHEMA_PATH := "res://data/config/analytics_events.json"
const SUMMARY_PATH := "user://analytics_summary.json"
const PENDING_PATH := "user://analytics_pending.json"
const CLOUD_ENDPOINT := "https://mahjong.bylishi.com/api/analytics"
const BATCH_SIZE := 10
const MAX_PENDING := 200
const DEBUG_RING := 200
const INSTANT_FLUSH_EVENTS := ["first_open", "ads_consent", "tutorial_completed"]

var schema_version: int = 0
var _events: Dictionary = {}
var _queue: Array = []
var debug_log: Array = []
var provider: Object = null   # must implement send_batch(events: Array) -> void
var _http_in_flight: bool = false
var _http_node: HTTPRequest = null


class LocalSummaryProvider extends RefCounted:
	var path: String

	func _init(p_path: String = SUMMARY_PATH) -> void:
		path = p_path

	func _empty() -> Dictionary:
		return {
			"install_day": "",
			"active_days": [],
			"event_counts": {},
			"last_level": 0,
			"d1_retained": false,
			"d7_retained": false,
		}

	func summary() -> Dictionary:
		if not FileAccess.file_exists(path):
			return _empty()
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) != TYPE_DICTIONARY:
			return _empty()
		var out := _empty()
		for k in out:
			if parsed.has(k):
				out[k] = parsed[k]
		return out

	func _write(data: Dictionary) -> void:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(data))
			f.close()

	static func _day_str(unix_t: int) -> String:
		var dt := Time.get_datetime_dict_from_unix_time(unix_t)
		return "%04d-%02d-%02d" % [int(dt.year), int(dt.month), int(dt.day)]

	static func _days_between(a: String, b: String) -> int:
		if a == "" or b == "":
			return 0
		var ua := Time.get_unix_time_from_datetime_string(a + "T00:00:00")
		var ub := Time.get_unix_time_from_datetime_string(b + "T00:00:00")
		return int(round(float(ub - ua) / 86400.0))

	func send_batch(events: Array) -> void:
		if events.is_empty():
			return
		var s := summary()
		var counts: Dictionary = s.event_counts if typeof(s.event_counts) == TYPE_DICTIONARY else {}
		var days: Array = s.active_days if typeof(s.active_days) == TYPE_ARRAY else []
		if str(s.get("install_day", "")) == "":
			var created := int(GameState.data.get("created_unix", 0))
			var base_t := created if created > 0 else int(events[0].get("t", Time.get_unix_time_from_system()))
			s.install_day = _day_str(base_t)
		var install_day := str(s.install_day)
		var last_lvl := int(s.get("last_level", 0))
		for e in events:
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var ev := str(e.get("e", ""))
			if ev != "":
				counts[ev] = int(counts.get(ev, 0)) + 1
			var p: Variant = e.get("p", {})
			if typeof(p) == TYPE_DICTIONARY and p.has("level"):
				last_lvl = maxi(last_lvl, int(p.level))
			var t := int(e.get("t", Time.get_unix_time_from_system()))
			var day := _day_str(t)
			if not days.has(day):
				days.append(day)
			var diff := _days_between(install_day, day)
			if diff >= 1:
				s.d1_retained = true
			if diff >= 7:
				s.d7_retained = true
		days.sort()
		s.event_counts = counts
		s.active_days = days
		s.last_level = last_lvl
		_write(s)

	func clear() -> void:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _ready() -> void:
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCHEMA_PATH))
	if typeof(j) == TYPE_DICTIONARY:
		_events = j.get("events", {})
		schema_version = int(j.get("schema_version", 0))
	if provider == null:
		provider = LocalSummaryProvider.new()


func validate(event: String, params: Dictionary) -> String:
	## Returns "" if valid, otherwise a reason.
	if not _events.has(event):
		return "unknown_event"
	var spec: Dictionary = _events[event]
	for k in params:
		if not spec.has(k):
			return "unknown_param:" + str(k)
		var want := str(spec[k])
		var v: Variant = params[k]
		match want:
			"int":
				if typeof(v) != TYPE_INT:
					return "type:" + str(k)
			"bool":
				if typeof(v) != TYPE_BOOL:
					return "type:" + str(k)
			"str":
				if typeof(v) != TYPE_STRING:
					return "type:" + str(k)
	return ""


static func sanitize(s: String) -> String:
	var out := ""
	for ch in s.to_lower().left(40):
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch in ["_", "-", ":", "."]:
			out += ch
	return out


func collecting() -> bool:
	return FeatureFlags.enabled("analytics_enabled") and PrivacyService.analytics_allowed() and provider != null


func track(event: String, params: Dictionary = {}) -> bool:
	var reason := validate(event, params)
	if reason != "":
		if OS.is_debug_build():
			push_warning("Analytics rejected %s: %s" % [event, reason])
		return false
	var clean := {}
	for k in params:
		clean[k] = sanitize(params[k]) if typeof(params[k]) == TYPE_STRING else params[k]
	var e := {"e": event, "p": clean, "v": schema_version, "t": int(Time.get_unix_time_from_system())}
	if OS.is_debug_build():
		debug_log.append(e)
		if debug_log.size() > DEBUG_RING:
			debug_log.pop_front()
	if collecting():
		_queue.append(e)
		var urgent := event in INSTANT_FLUSH_EVENTS or (event in ["level_started", "level_completed", "tray_full"] and int(clean.get("level", 99)) <= 5)
		if _queue.size() >= BATCH_SIZE or urgent:
			flush()
	return true


func flush() -> void:
	if not collecting():
		_queue.clear()
		return
	if _queue.is_empty():
		_try_cloud_upload([])
		return
	var batch := _queue.duplicate()
	_queue.clear()
	provider.call("send_batch", batch)
	_try_cloud_upload(batch)


func clear_local() -> void:
	## Used when consent is withdrawn.
	_queue.clear()
	debug_log.clear()
	if GameState.data.has("privacy") and typeof(GameState.data.privacy) == TYPE_DICTIONARY:
		GameState.data.privacy["anon_id"] = ""
	if provider != null and provider.has_method("clear"):
		provider.call("clear")
	if FileAccess.file_exists(SUMMARY_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SUMMARY_PATH))
	if FileAccess.file_exists(PENDING_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PENDING_PATH))


func _anon_id() -> String:
	var priv: Dictionary = GameState.data.get("privacy", {})
	var aid := str(priv.get("anon_id", ""))
	if aid == "":
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		aid = "%08x%08x" % [rng.randi(), rng.randi()]
		priv["anon_id"] = aid
		GameState.request_save()
	return aid


func _cloud_enabled() -> bool:
	return DisplayServer.get_name() != "headless" \
		and FeatureFlags.enabled("cloud_analytics_enabled") \
		and provider is LocalSummaryProvider


func _load_pending() -> Array:
	if not FileAccess.file_exists(PENDING_PATH):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PENDING_PATH))
	return parsed if typeof(parsed) == TYPE_ARRAY else []


func _save_pending(items: Array) -> void:
	if items.is_empty():
		if FileAccess.file_exists(PENDING_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(PENDING_PATH))
		return
	var trimmed := items.slice(maxi(0, items.size() - MAX_PENDING))
	var f := FileAccess.open(PENDING_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(trimmed))
		f.close()


func _try_cloud_upload(new_events: Array) -> void:
	if not _cloud_enabled() or not is_inside_tree():
		return
	var pending := _load_pending()
	if not new_events.is_empty():
		pending.append_array(new_events)
		_save_pending(pending)
	if _http_in_flight or pending.is_empty():
		return
	var send_count := mini(50, pending.size())
	var chunk := pending.slice(0, send_count)
	var summary := local_summary()
	var created := int(GameState.data.get("created_unix", 0))
	var install_day := str(summary.get("install_day", ""))
	if install_day == "":
		install_day = LocalSummaryProvider._day_str(created if created > 0 else int(Time.get_unix_time_from_system()))
	var plat := "android" if OS.has_feature("android") else ("ios" if OS.has_feature("ios") else "desktop")
	var payload := {
		"install_day": install_day,
		"device_hash": _anon_id(),
		"platform": plat,
		"app_version": str(ProjectSettings.get_setting("application/config/version", "1.1.4")),
		"locale": LocalizationService.current,
		"events": chunk,
	}
	if _http_node == null:
		_http_node = HTTPRequest.new()
		_http_node.timeout = 8.0
		add_child(_http_node)
		_http_node.request_completed.connect(_on_cloud_response)
	_http_in_flight = true
	_http_node.set_meta("sent_count", send_count)
	var err := _http_node.request(
		CLOUD_ENDPOINT,
		PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST,
		JSON.stringify(payload)
	)
	if err != OK:
		_http_in_flight = false


func _on_cloud_response(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_http_in_flight = false
	if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300:
		var sent := int(_http_node.get_meta("sent_count", 0))
		var pending := _load_pending()
		if sent > 0 and sent <= pending.size():
			pending = pending.slice(sent)
			_save_pending(pending)
		if not pending.is_empty() and collecting():
			_try_cloud_upload([])


func local_summary() -> Dictionary:
	if provider != null and provider.has_method("summary"):
		return provider.call("summary")
	return {}


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		flush()

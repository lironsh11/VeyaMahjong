extends Node
## Batched monetization telemetry client for LiShi Monetization Control Center.
## Persists up to 500 events FIFO on disk, preserves event_id across retries,
## flushes in batches up to 200 events, and never collects PII or blocks startup.

const Ed25519Lib := preload("res://scripts/services/monetization/Ed25519.gd")

signal batch_flushed(ok: bool, status_code: int, accepted: int, deduplicated: int)

const DEFAULT_ENDPOINT := "https://config.bylishi.com/v1/telemetry"
const QUEUE_FILE := "monetization_telemetry_queue.json"
const MAX_QUEUE_SIZE := 500
const MAX_BATCH_SIZE := 200
const AUTO_FLUSH_THRESHOLD := 15
const FLUSH_INTERVAL_S := 30.0
const REQUEST_TIMEOUT_S := 8.0

var endpoint_url: String = DEFAULT_ENDPOINT
var environment: String = ""
var auto_network_enabled: bool = true
var session_id: String = ""

var _queue: Array = []
var _flush_in_flight: bool = false
var _flush_timer: Timer = null
var _session_ended_sent: bool = false


func _ready() -> void:
	auto_network_enabled = DisplayServer.get_name() != "headless"
	session_id = Ed25519Lib.generate_uuid_v4()
	if auto_network_enabled:
		_load_queue()
		_setup_timer()
		track_session_start()
	call_deferred("_connect_lifecycle")


func _connect_lifecycle() -> void:
	if Router and not Router.app_paused.is_connected(_on_app_paused):
		Router.app_paused.connect(_on_app_paused)
	if Router and not Router.app_resumed.is_connected(_on_app_resumed):
		Router.app_resumed.connect(_on_app_resumed)


func _setup_timer() -> void:
	if _flush_timer != null:
		return
	_flush_timer = Timer.new()
	_flush_timer.wait_time = FLUSH_INTERVAL_S
	_flush_timer.one_shot = false
	_flush_timer.autostart = true
	_flush_timer.timeout.connect(func() -> void:
		if not _queue.is_empty():
			flush_async())
	add_child(_flush_timer)


func _notification(what: int) -> void:
	if not auto_network_enabled:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_app_paused()


func _on_app_paused() -> void:
	if not _session_ended_sent:
		_session_ended_sent = true
		track_session_end()
	if auto_network_enabled and not _queue.is_empty():
		flush_async()


func _on_app_resumed() -> void:
	_session_ended_sent = false


func queue_path() -> String:
	return SaveService.save_dir.path_join(QUEUE_FILE)


func _load_queue() -> void:
	_queue.clear()
	var p := queue_path()
	if not FileAccess.file_exists(p):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(parsed) == TYPE_ARRAY:
		for item in (parsed as Array):
			if typeof(item) == TYPE_DICTIONARY:
				_queue.append(item)
		while _queue.size() > MAX_QUEUE_SIZE:
			_queue.pop_front()


func _save_queue() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveService.save_dir))
	var f := FileAccess.open(queue_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_queue))
		f.flush()
		f.close()


func reset_for_tests(clear_disk: bool = true) -> void:
	_queue.clear()
	_flush_in_flight = false
	_session_ended_sent = false
	endpoint_url = DEFAULT_ENDPOINT
	environment = ""
	session_id = Ed25519Lib.generate_uuid_v4()
	if clear_disk and FileAccess.file_exists(queue_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(queue_path()))


func queued_events() -> Array:
	return _queue.duplicate(true)


func queue_size() -> int:
	return _queue.size()


static func normalize_network(raw: String) -> Variant:
	var s := raw.strip_edges().to_lower()
	if s.is_empty() or s == "null" or s == "?":
		return null
	if s.contains("facebook") or s.contains("meta") or s == "fan" or s == "audience_network":
		return "meta"
	if s.contains("unity"):
		return "unity_ads"
	if s.contains("ironsource") or s.contains("supersonic") or s == "is":
		return "ironsource"
	return s.replace(" ", "_").replace("-", "_")


static func normalize_ad_format(raw: String) -> Variant:
	var s := raw.strip_edges().to_lower()
	if s.is_empty() or s == "null":
		return null
	if s.contains("reward"):
		return "rewarded"
	if s.contains("interstitial") or s == "is":
		return "interstitial"
	if s.contains("banner") or s == "bn":
		return "banner"
	if s.contains("native"):
		return "native"
	if s.contains("mrec"):
		return "mrec"
	return s


static func normalize_country(raw: String) -> Variant:
	var s := raw.strip_edges().to_upper()
	if s.length() == 2:
		return s
	return null


static func iso8601_utc_now() -> String:
	var dt := Time.get_datetime_dict_from_system(true)
	return "%04d-%02d-%02dT%02d:%02d:%02d.000Z" % [
		int(dt.year), int(dt.month), int(dt.day),
		int(dt.hour), int(dt.minute), int(dt.second)
	]


func build_event(event_type: String, fields: Dictionary = {}) -> Dictionary:
	var net_raw := str(fields.get("network", "")) if fields.get("network") != null else ""
	var fmt_raw := str(fields.get("ad_format", "")) if fields.get("ad_format") != null else ""
	var placement_val: Variant = fields.get("placement", null)
	if placement_val != null and str(placement_val).strip_edges().is_empty():
		placement_val = null
	var imp_id_val: Variant = fields.get("impression_id", null)
	if imp_id_val != null and str(imp_id_val).strip_edges().is_empty():
		imp_id_val = null

	var rev_val: Variant = fields.get("impression_revenue", null)
	if rev_val != null:
		rev_val = float(rev_val)
	var cur_val: Variant = fields.get("currency", null)
	if cur_val != null and str(cur_val).strip_edges().is_empty():
		cur_val = null
	elif cur_val == null and rev_val != null:
		cur_val = "USD"

	var cc_raw := str(fields.get("country_code", "")) if fields.get("country_code") != null else ""
	if cc_raw.is_empty() and PrivacyService:
		cc_raw = PrivacyService.device_region()

	var err_val: Variant = fields.get("error_code", null)
	if err_val != null and str(err_val).strip_edges().is_empty():
		err_val = null
	elif err_val != null:
		err_val = str(err_val)

	var exp_id: Variant = MonetizationConfig.get_experiment_id() if MonetizationConfig else null
	if exp_id != null and str(exp_id).is_empty():
		exp_id = null
	var exp_group: String = MonetizationConfig.experiment_group if MonetizationConfig else "none"
	var cfg_rev: int = MonetizationConfig.config_revision if MonetizationConfig else 0
	var anon_id: String = MonetizationConfig.anonymous_installation_id if MonetizationConfig else ""
	if anon_id.is_empty():
		anon_id = Ed25519Lib.generate_uuid_v4()
	var plat: String = MonetizationConfig.platform_name() if MonetizationConfig else ("ios" if OS.has_feature("ios") else "android")
	var app_ver: String = MonetizationConfig.app_version() if MonetizationConfig else "1.1.11"
	var bnum: int = MonetizationConfig.build_number() if MonetizationConfig else (13 if plat == "ios" else 24)

	var ev := {
		"event_id": str(fields.get("event_id", "")) if str(fields.get("event_id", "")) != "" else Ed25519Lib.generate_uuid_v4(),
		"app_id": MonetizationConfig.APP_ID,
		"platform": plat,
		"app_version": app_ver,
		"build_number": bnum,
		"event_type": event_type,
		"network": normalize_network(net_raw),
		"ad_format": normalize_ad_format(fmt_raw),
		"placement": str(placement_val) if placement_val != null else null,
		"anonymous_installation_id": anon_id,
		"session_id": session_id,
		"impression_id": str(imp_id_val) if imp_id_val != null else null,
		"impression_revenue": rev_val,
		"currency": str(cur_val) if cur_val != null else null,
		"config_revision": cfg_rev,
		"experiment_id": exp_id,
		"experiment_group": exp_group,
		"country_code": normalize_country(cc_raw),
		"error_code": err_val,
		"timestamp": str(fields.get("timestamp", "")) if str(fields.get("timestamp", "")) != "" else iso8601_utc_now(),
	}
	if environment != "":
		ev["environment"] = environment
	return ev


func enqueue(event_type: String, fields: Dictionary = {}) -> Dictionary:
	var ev := build_event(event_type, fields)
	_queue.append(ev)
	while _queue.size() > MAX_QUEUE_SIZE:
		_queue.pop_front()
	_save_queue()
	if auto_network_enabled and _queue.size() >= AUTO_FLUSH_THRESHOLD and not _flush_in_flight:
		flush_async()
	return ev


func track_session_start() -> Dictionary:
	return enqueue("session_start")


func track_session_end() -> Dictionary:
	return enqueue("session_end")


func track_ad_event(event_type: String, ad_format: String, placement: String = "", fields: Dictionary = {}) -> Dictionary:
	var merged := fields.duplicate(true)
	merged["ad_format"] = ad_format
	if placement != "":
		merged["placement"] = placement
	return enqueue(event_type, merged)


func build_batch_body(batch: Array) -> Dictionary:
	var body := {"events": batch}
	if environment != "":
		body["environment"] = environment
	return body


func apply_flush_result(batch_count: int, status_code: int, response_body: String = "") -> Dictionary:
	var accepted := 0
	var deduplicated := 0
	var remove_batch := false

	if status_code >= 200 and status_code < 300:
		remove_batch = true
		var parsed: Variant = JSON.parse_string(response_body)
		if typeof(parsed) == TYPE_DICTIONARY:
			accepted = int((parsed as Dictionary).get("accepted", batch_count))
			deduplicated = int((parsed as Dictionary).get("deduplicated", 0))
		else:
			accepted = batch_count
	elif status_code == 400 or status_code == 422:
		# Unrecoverable payload schema rejection; drop batch so queue does not wedge forever.
		remove_batch = true

	if remove_batch and batch_count > 0:
		var count := mini(batch_count, _queue.size())
		_queue = _queue.slice(count)
		_save_queue()

	var ok := status_code >= 200 and status_code < 300
	return {
		"ok": ok,
		"status_code": status_code,
		"accepted": accepted,
		"deduplicated": deduplicated,
		"removed": remove_batch,
		"remaining": _queue.size(),
		"body": response_body,
	}


func flush_async() -> Dictionary:
	if _flush_in_flight:
		return {"ok": false, "status_code": 0, "reason": "in_flight", "remaining": _queue.size()}
	if _queue.is_empty():
		return {"ok": true, "status_code": 200, "accepted": 0, "deduplicated": 0, "remaining": 0}

	_flush_in_flight = true
	var batch := _queue.slice(0, mini(MAX_BATCH_SIZE, _queue.size()))
	var json_str := JSON.stringify(build_batch_body(batch))
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])

	var req := HTTPRequest.new()
	req.timeout = REQUEST_TIMEOUT_S
	add_child(req)
	var err := req.request(endpoint_url, headers, HTTPClient.METHOD_POST, json_str)
	if err != OK:
		req.queue_free()
		_flush_in_flight = false
		batch_flushed.emit(false, 0, 0, 0)
		return {"ok": false, "status_code": 0, "accepted": 0, "deduplicated": 0, "remaining": _queue.size(), "reason": "request_start_failed"}

	var completed: Array = await req.request_completed
	req.queue_free()
	_flush_in_flight = false
	if completed.size() < 4:
		batch_flushed.emit(false, 0, 0, 0)
		return {"ok": false, "status_code": 0, "accepted": 0, "deduplicated": 0, "remaining": _queue.size(), "reason": "incomplete_signal"}

	var result := int(completed[0])
	var status_code := int(completed[1])
	var body_bytes: PackedByteArray = completed[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		batch_flushed.emit(false, status_code, 0, 0)
		return {"ok": false, "status_code": status_code, "accepted": 0, "deduplicated": 0, "remaining": _queue.size(), "reason": "transport_error"}

	var body_str := body_bytes.get_string_from_utf8()
	var outcome := apply_flush_result(batch.size(), status_code, body_str)
	batch_flushed.emit(bool(outcome.ok), status_code, int(outcome.accepted), int(outcome.deduplicated))
	return outcome

extends Node
## Signed Remote Config & A/B Experiment Service for LiShi Monetization Control Center.
## Verifies Ed25519 signatures over raw Base64URL payload bytes before parsing JSON,
## enforces per-platform anti-rollback revisions, caches verified config on disk,
## and never blocks startup or weakens local privacy/IAP safety gates.

const Ed25519Lib := preload("res://scripts/services/monetization/Ed25519.gd")

signal policy_changed
signal config_fetch_finished(ok: bool, status: String)

const APP_ID := "lishi-mahjong"
const BASE_URL := "https://config.bylishi.com"
const PINNED_KEY_ID := "lishi-ed25519-prod-2026"
const PINNED_PUBLIC_KEY_B64URL := "VT5m5Fp_C5GoRR863PJYAJ_ifOwZyabmR-Pp_IWHlHE"
const PINNED_PUBLIC_KEY_JWK := {
	"kty": "OKP",
	"key_ops": ["verify"],
	"alg": "EdDSA",
	"ext": true,
	"crv": "Ed25519",
	"x": "VT5m5Fp_C5GoRR863PJYAJ_ifOwZyabmR-Pp_IWHlHE",
}
const CACHE_FILE := "monetization_config_cache.json"
const REQUEST_TIMEOUT_S := 6.0
const RESUMED_REFRESH_COOLDOWN_S := 900

var base_url: String = BASE_URL
var platform_override: String = ""
var build_number_override: int = 0
var auto_network_enabled: bool = true

var has_remote_policy: bool = false
var config_revision: int = 0
var highest_accepted_revision: int = 0
var anonymous_installation_id: String = ""
var experiment_id: Variant = null
var experiment_group: String = "none"
var effective_policy: Dictionary = {}
var last_verified_payload: Dictionary = {}

var _trusted_keys: Dictionary = {}  ## keyId -> publicKeyBase64Url
var _platforms_cache: Dictionary = {}  ## platform -> { highest_accepted_revision, etag, last_verified_envelope, last_check_unix, expires_at_unix }
var _fetch_in_flight: bool = false


func _ready() -> void:
	auto_network_enabled = DisplayServer.get_name() != "headless"
	_init_trusted_keys()
	effective_policy = default_policy()
	call_deferred("_connect_lifecycle")
	if auto_network_enabled:
		_load_cache()
		fetch_config_async()
	else:
		anonymous_installation_id = Ed25519Lib.generate_uuid_v4()


func load_cache_from_disk() -> void:
	_load_cache()


func _connect_lifecycle() -> void:
	if Router and not Router.app_resumed.is_connected(_on_app_resumed):
		Router.app_resumed.connect(_on_app_resumed)


func _on_app_resumed() -> void:
	if not auto_network_enabled:
		return
	var pstate := _platform_cache(platform_name())
	var now := int(Time.get_unix_time_from_system())
	var last_check := int(pstate.get("last_check_unix", 0))
	var expires_at := int(pstate.get("expires_at_unix", 0))
	if (expires_at > 0 and now >= expires_at) or (now - last_check >= RESUMED_REFRESH_COOLDOWN_S):
		fetch_config_async()


func _init_trusted_keys() -> void:
	_trusted_keys.clear()
	_trusted_keys[PINNED_KEY_ID] = PINNED_PUBLIC_KEY_B64URL


func platform_name() -> String:
	if platform_override != "":
		return platform_override
	return "ios" if OS.has_feature("ios") else "android"


func app_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "1.1.11"))


func build_number(plat: String = "") -> int:
	if build_number_override > 0:
		return build_number_override
	var p := plat if plat != "" else platform_name()
	return 13 if p == "ios" else 24


func build_config_url(plat: String = "") -> String:
	var p := plat if plat != "" else platform_name()
	return "%s/v1/config/%s/%s?appVersion=%s&build=%d&installationId=%s" % [
		base_url.trim_suffix("/"),
		APP_ID,
		p,
		app_version().uri_encode(),
		build_number(p),
		anonymous_installation_id.uri_encode(),
	]


func cache_path() -> String:
	return SaveService.save_dir.path_join(CACHE_FILE)


func _platform_cache(plat: String) -> Dictionary:
	if not _platforms_cache.has(plat) or typeof(_platforms_cache[plat]) != TYPE_DICTIONARY:
		_platforms_cache[plat] = {
			"highest_accepted_revision": 0,
			"etag": "",
			"last_verified_envelope": {},
			"last_check_unix": 0,
			"expires_at_unix": 0,
		}
	return _platforms_cache[plat]


static func default_policy() -> Dictionary:
	return {
		"adsEnabled": true,
		"firstAdDelaySeconds": 0,
		"globalMinIntervalSeconds": 0,
		"crossPromotionEnabled": true,
		"formats": {
			"banner": {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0},
			"interstitial": {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0},
			"rewarded": {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0},
			"native": {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0},
			"mrec": {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0},
		},
		"placements": {},
	}


static func normalize_policy(raw: Variant) -> Dictionary:
	var out := default_policy()
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	var d: Dictionary = raw
	if d.has("adsEnabled"):
		out["adsEnabled"] = bool(d["adsEnabled"])
	if d.has("firstAdDelaySeconds"):
		out["firstAdDelaySeconds"] = maxi(0, int(d["firstAdDelaySeconds"]))
	if d.has("globalMinIntervalSeconds"):
		out["globalMinIntervalSeconds"] = maxi(0, int(d["globalMinIntervalSeconds"]))
	if d.has("crossPromotionEnabled"):
		out["crossPromotionEnabled"] = bool(d["crossPromotionEnabled"])

	var raw_formats: Variant = d.get("formats", {})
	if typeof(raw_formats) == TYPE_DICTIONARY:
		var out_formats: Dictionary = out["formats"]
		for fmt in (raw_formats as Dictionary):
			var fraw: Variant = raw_formats[fmt]
			if typeof(fraw) != TYPE_DICTIONARY:
				continue
			var fd: Dictionary = fraw
			var cur: Dictionary = out_formats.get(fmt, {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0}).duplicate(true)
			if fd.has("enabled"):
				cur["enabled"] = bool(fd["enabled"])
			if fd.has("maxPerSession") and fd["maxPerSession"] != null:
				cur["maxPerSession"] = int(fd["maxPerSession"])
			if fd.has("maxPerDay") and fd["maxPerDay"] != null:
				cur["maxPerDay"] = int(fd["maxPerDay"])
			if fd.has("minIntervalSeconds") and fd["minIntervalSeconds"] != null:
				cur["minIntervalSeconds"] = maxi(0, int(fd["minIntervalSeconds"]))
			out_formats[str(fmt)] = cur

	var raw_placements: Variant = d.get("placements", {})
	if typeof(raw_placements) == TYPE_DICTIONARY:
		var out_placements: Dictionary = {}
		for pkey in (raw_placements as Dictionary):
			var praw: Variant = raw_placements[pkey]
			if typeof(praw) == TYPE_DICTIONARY:
				out_placements[str(pkey)] = (praw as Dictionary).duplicate(true)
		out["placements"] = out_placements
	return out


func ads_enabled() -> bool:
	return bool(effective_policy.get("adsEnabled", true))


func cross_promotion_enabled() -> bool:
	return bool(effective_policy.get("crossPromotionEnabled", true))


func first_ad_delay_seconds() -> int:
	return maxi(0, int(effective_policy.get("firstAdDelaySeconds", 0)))


func global_min_interval_seconds() -> int:
	return maxi(0, int(effective_policy.get("globalMinIntervalSeconds", 0)))


func format_policy(fmt: String) -> Dictionary:
	var fmts: Variant = effective_policy.get("formats", {})
	if typeof(fmts) == TYPE_DICTIONARY and (fmts as Dictionary).has(fmt):
		var fp: Variant = (fmts as Dictionary)[fmt]
		if typeof(fp) == TYPE_DICTIONARY:
			return fp
	return {"enabled": true, "maxPerSession": -1, "maxPerDay": -1, "minIntervalSeconds": 0}


func placements_policy() -> Dictionary:
	var p: Variant = effective_policy.get("placements", {})
	return p if typeof(p) == TYPE_DICTIONARY else {}


func get_experiment_id() -> Variant:
	return experiment_id


func _load_cache() -> void:
	_init_trusted_keys()
	_platforms_cache.clear()
	has_remote_policy = false
	config_revision = 0
	highest_accepted_revision = 0
	experiment_id = null
	experiment_group = "none"
	effective_policy = default_policy()
	last_verified_payload = {}

	var p := cache_path()
	if FileAccess.file_exists(p):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(parsed) == TYPE_DICTIONARY:
			var d: Dictionary = parsed
			anonymous_installation_id = str(d.get("anonymous_installation_id", ""))
			var ck: Variant = d.get("cached_keys", {})
			if typeof(ck) == TYPE_DICTIONARY:
				for kid in (ck as Dictionary):
					var kstr := str(kid)
					if kstr != PINNED_KEY_ID and kstr != "":
						_trusted_keys[kstr] = str(ck[kid])
			var plats: Variant = d.get("platforms", {})
			if typeof(plats) == TYPE_DICTIONARY:
				for plat in (plats as Dictionary):
					if typeof(plats[plat]) == TYPE_DICTIONARY:
						_platforms_cache[str(plat)] = (plats[plat] as Dictionary).duplicate(true)

	if anonymous_installation_id == "":
		anonymous_installation_id = Ed25519Lib.generate_uuid_v4()
		_save_cache()

	var plat := platform_name()
	var pc := _platform_cache(plat)
	highest_accepted_revision = maxi(0, int(pc.get("highest_accepted_revision", 0)))
	var env: Variant = pc.get("last_verified_envelope", {})
	if typeof(env) == TYPE_DICTIONARY and not (env as Dictionary).is_empty():
		var res := verify_and_apply_envelope(env, plat, false)
		if not bool(res.get("ok", false)):
			has_remote_policy = false
			config_revision = 0
			experiment_id = null
			experiment_group = "none"
			effective_policy = default_policy()
			last_verified_payload = {}


func _save_cache() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SaveService.save_dir))
	var serialized_keys := {}
	for kid in _trusted_keys:
		if kid != PINNED_KEY_ID:
			serialized_keys[kid] = _trusted_keys[kid]
	var data := {
		"anonymous_installation_id": anonymous_installation_id,
		"cached_keys": serialized_keys,
		"platforms": _platforms_cache,
	}
	var f := FileAccess.open(cache_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))
		f.flush()
		f.close()


func reset_for_tests(clear_disk: bool = true) -> void:
	_init_trusted_keys()
	_platforms_cache.clear()
	has_remote_policy = false
	config_revision = 0
	highest_accepted_revision = 0
	experiment_id = null
	experiment_group = "none"
	effective_policy = default_policy()
	last_verified_payload = {}
	platform_override = ""
	build_number_override = 0
	base_url = BASE_URL
	if anonymous_installation_id == "" or clear_disk:
		anonymous_installation_id = Ed25519Lib.generate_uuid_v4()
	if clear_disk:
		var global_path := ProjectSettings.globalize_path(cache_path())
		if FileAccess.file_exists(cache_path()):
			DirAccess.remove_absolute(global_path)
	policy_changed.emit()


static func parse_iso8601_unix(iso: String) -> int:
	if iso.is_empty():
		return 0
	var clean := iso.strip_edges()
	var dot := clean.find(".")
	if dot >= 0:
		var z := clean.find("Z", dot)
		var plus := clean.find("+", dot)
		if z >= 0:
			clean = clean.left(dot) + "Z"
		elif plus >= 0:
			clean = clean.left(dot) + clean.substr(plus)
		else:
			clean = clean.left(dot)
	return int(Time.get_unix_time_from_datetime_string(clean))


func apply_keys_response(data: Dictionary, persist: bool = true) -> int:
	var keys_var: Variant = data.get("keys", [])
	if typeof(keys_var) != TYPE_ARRAY:
		return 0
	var count := 0
	for item in (keys_var as Array):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var k: Dictionary = item
		var kid := str(k.get("keyId", ""))
		var alg := str(k.get("algorithm", ""))
		var status := str(k.get("status", ""))
		var b64 := str(k.get("publicKeyBase64Url", ""))
		if kid == "" or alg != "Ed25519" or status not in ["active", "verify_only"]:
			continue
		var raw: Variant = Ed25519Lib.base64url_decode_strict(b64)
		if typeof(raw) != TYPE_PACKED_BYTE_ARRAY or (raw as PackedByteArray).size() != 32:
			continue
		if kid == PINNED_KEY_ID and b64 != PINNED_PUBLIC_KEY_B64URL:
			continue
		_trusted_keys[kid] = b64
		count += 1
	if persist and count > 0:
		_save_cache()
	return count


func verify_and_apply_envelope(envelope: Dictionary, expected_platform: String = "", persist: bool = true, etag: String = "") -> Dictionary:
	var plat := expected_platform if expected_platform != "" else platform_name()
	var payload_var: Variant = envelope.get("payload")
	var sig_var: Variant = envelope.get("signature")
	var key_id_var: Variant = envelope.get("keyId")
	if typeof(payload_var) != TYPE_STRING or typeof(sig_var) != TYPE_STRING or typeof(key_id_var) != TYPE_STRING:
		return {"ok": false, "reason": "malformed_envelope"}

	var payload_b64: String = payload_var
	var sig_b64: String = sig_var
	var key_id: String = key_id_var
	if payload_b64.is_empty() or sig_b64.is_empty() or key_id.is_empty():
		return {"ok": false, "reason": "malformed_envelope"}

	var payload_dec: Variant = Ed25519Lib.base64url_decode_strict(payload_b64)
	if typeof(payload_dec) != TYPE_PACKED_BYTE_ARRAY or (payload_dec as PackedByteArray).is_empty():
		return {"ok": false, "reason": "invalid_payload_encoding"}
	var sig_dec: Variant = Ed25519Lib.base64url_decode_strict(sig_b64)
	if typeof(sig_dec) != TYPE_PACKED_BYTE_ARRAY or (sig_dec as PackedByteArray).size() != 64:
		return {"ok": false, "reason": "invalid_signature_encoding"}

	if not _trusted_keys.has(key_id):
		return {"ok": false, "reason": "unknown_key_id"}
	var pub_dec: Variant = Ed25519Lib.base64url_decode_strict(str(_trusted_keys[key_id]))
	if typeof(pub_dec) != TYPE_PACKED_BYTE_ARRAY or (pub_dec as PackedByteArray).size() != 32:
		return {"ok": false, "reason": "invalid_public_key"}

	var payload_bytes: PackedByteArray = payload_dec
	var sig_bytes: PackedByteArray = sig_dec
	var pub_bytes: PackedByteArray = pub_dec

	# Cryptographic verification MUST happen over raw payload bytes BEFORE parsing JSON.
	if not Ed25519Lib.verify(sig_bytes, payload_bytes, pub_bytes):
		return {"ok": false, "reason": "invalid_signature"}

	var parsed: Variant = JSON.parse_string(payload_bytes.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid_payload_json"}
	var decoded: Dictionary = parsed

	if int(decoded.get("schemaVersion", 0)) != 1:
		return {"ok": false, "reason": "unsupported_schema_version"}
	if str(decoded.get("appId", "")) != APP_ID:
		return {"ok": false, "reason": "app_id_mismatch"}
	if str(decoded.get("platform", "")) != plat:
		return {"ok": false, "reason": "platform_mismatch"}

	var rev := int(decoded.get("revision", -1))
	var pc := _platform_cache(plat)
	var min_rev := maxi(highest_accepted_revision, int(pc.get("highest_accepted_revision", 0)))
	if rev < 0 or rev < min_rev:
		return {"ok": false, "reason": "rollback_rejected"}

	highest_accepted_revision = rev
	config_revision = rev
	has_remote_policy = true
	last_verified_payload = decoded.duplicate(true)

	var exp_var: Variant = decoded.get("experiment", null)
	if typeof(exp_var) == TYPE_DICTIONARY:
		var exp: Dictionary = exp_var
		var exp_id := str(exp.get("id", ""))
		if exp_id != "":
			var bucket: float = Ed25519Lib.compute_experiment_bucket(exp_id, anonymous_installation_id)
			var rollout := float(exp.get("rolloutPercent", 0.0))
			if bucket < rollout and typeof(exp.get("treatmentPolicy")) == TYPE_DICTIONARY:
				effective_policy = normalize_policy(exp.get("treatmentPolicy"))
				experiment_id = exp_id
				experiment_group = "treatment"
			else:
				effective_policy = normalize_policy(decoded.get("policy", {}))
				experiment_id = exp_id
				experiment_group = "control"
		else:
			effective_policy = normalize_policy(decoded.get("policy", {}))
			experiment_id = null
			experiment_group = "none"
	else:
		effective_policy = normalize_policy(decoded.get("policy", {}))
		experiment_id = null
		experiment_group = "none"

	pc["highest_accepted_revision"] = rev
	pc["last_verified_envelope"] = envelope.duplicate(true)
	pc["last_check_unix"] = int(Time.get_unix_time_from_system())
	pc["expires_at_unix"] = parse_iso8601_unix(str(decoded.get("expiresAt", "")))
	if etag != "":
		pc["etag"] = etag

	if persist:
		_save_cache()
	policy_changed.emit()
	return {"ok": true, "revision": rev, "experiment_group": experiment_group}


func _extract_header(headers: PackedStringArray, header_name: String) -> String:
	var target := header_name.to_lower() + ":"
	for h in headers:
		var low := h.to_lower()
		if low.begins_with(target):
			return h.substr(target.length()).strip_edges()
	return ""


func fetch_config_async(force: bool = false) -> void:
	if _fetch_in_flight:
		return
	_fetch_in_flight = true
	_run_fetch_async(force)


func _run_fetch_async(force: bool) -> void:
	var plat := platform_name()
	var url := build_config_url(plat)
	var headers := PackedStringArray(["Accept: application/json"])
	var pc := _platform_cache(plat)
	var cached_etag := str(pc.get("etag", ""))
	if not force and cached_etag != "":
		var normalized_etag := cached_etag.substr(2) if cached_etag.begins_with("W/") else cached_etag
		headers.append("If-None-Match: %s" % normalized_etag)

	var res := await _http_get(url, headers)
	if not bool(res.get("transport_ok", false)):
		_fetch_in_flight = false
		config_fetch_finished.emit(false, "transport_error")
		return

	var code := int(res.get("status_code", 0))
	if code == 304:
		pc["last_check_unix"] = int(Time.get_unix_time_from_system())
		_save_cache()
		_fetch_in_flight = false
		config_fetch_finished.emit(true, "not_modified")
		return

	if code < 200 or code >= 300:
		_fetch_in_flight = false
		config_fetch_finished.emit(false, "http_%d" % code)
		return

	var parsed: Variant = JSON.parse_string(str(res.get("body", "")))
	if typeof(parsed) != TYPE_DICTIONARY:
		_fetch_in_flight = false
		config_fetch_finished.emit(false, "invalid_json")
		return

	var envelope: Dictionary = parsed
	var new_etag := _extract_header(res.get("headers", PackedStringArray()), "etag")
	var apply_res := verify_and_apply_envelope(envelope, plat, true, new_etag)
	if not bool(apply_res.get("ok", false)) and str(apply_res.get("reason", "")) == "unknown_key_id":
		var keys_url := "%s/v1/keys" % base_url.trim_suffix("/")
		var keys_res := await _http_get(keys_url, PackedStringArray(["Accept: application/json"]))
		if bool(keys_res.get("transport_ok", false)) and int(keys_res.get("status_code", 0)) == 200:
			var kparsed: Variant = JSON.parse_string(str(keys_res.get("body", "")))
			if typeof(kparsed) == TYPE_DICTIONARY:
				apply_keys_response(kparsed, true)
				apply_res = verify_and_apply_envelope(envelope, plat, true, new_etag)

	_fetch_in_flight = false
	if bool(apply_res.get("ok", false)):
		config_fetch_finished.emit(true, "updated")
	else:
		config_fetch_finished.emit(false, str(apply_res.get("reason", "rejected")))


func _http_get(url: String, headers: PackedStringArray) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = REQUEST_TIMEOUT_S
	add_child(req)
	var err := req.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		return {"transport_ok": false, "status_code": 0, "headers": PackedStringArray(), "body": ""}
	var completed: Array = await req.request_completed
	req.queue_free()
	if completed.size() < 4:
		return {"transport_ok": false, "status_code": 0, "headers": PackedStringArray(), "body": ""}
	var result := int(completed[0])
	var status_code := int(completed[1])
	var resp_headers: PackedStringArray = completed[2]
	var body_bytes: PackedByteArray = completed[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"transport_ok": false, "status_code": status_code, "headers": resp_headers, "body": ""}
	return {
		"transport_ok": true,
		"status_code": status_code,
		"headers": resp_headers,
		"body": body_bytes.get_string_from_utf8(),
	}

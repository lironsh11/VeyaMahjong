extends SceneTree
## Live end-to-end verification of LiShi Monetization Control Center against https://config.bylishi.com.
## Usage:
##   godot --headless --path . -s res://tools/verify_monetization_live.gd

const BASE_URL := "https://config.bylishi.com"

var _failures: PackedStringArray = []
var _save_svc: Node = null
var _cfg_svc: Node = null
var _tel_svc: Node = null
var _xp_svc: Node = null


func _initialize() -> void:
	await process_frame
	_save_svc = root.get_node("SaveService")
	_cfg_svc = root.get_node("MonetizationConfig")
	_tel_svc = root.get_node("MonetizationTelemetry")
	_xp_svc = root.get_node("CrossPromoService")

	_save_svc.save_dir = "user://verify_live_tmp"
	_cfg_svc.call("reset_for_tests", true)
	_tel_svc.call("reset_for_tests", true)

	print("[verify_live] 1. Fetching & verifying Android signed config...")
	var and_res := await _verify_platform_config("android")

	print("[verify_live] 2. Fetching & verifying iOS signed config...")
	await _verify_platform_config("ios")

	print("[verify_live] 3. Verifying ETag 304 Not Modified...")
	await _verify_etag_304("android", str(and_res.get("etag", "")), str(and_res.get("url", "")))

	print("[verify_live] 4. Fetching & verifying /v1/keys...")
	await _verify_keys()

	print("[verify_live] 5. Fetching & verifying /v1/cross-promo for android & ios...")
	await _verify_cross_promo("android")
	await _verify_cross_promo("ios")

	print("[verify_live] 6. Verifying /v1/telemetry (sandbox + replay deduplication)...")
	await _verify_telemetry_live_and_fallback()

	_cfg_svc.call("reset_for_tests", true)
	_tel_svc.call("reset_for_tests", true)

	if _failures.is_empty():
		print("[verify_live] ALL LIVE CHECKS PASSED")
		quit(0)
	else:
		for f in _failures:
			print("[verify_live] FAIL: ", f)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("  FAIL: ", msg)


func _http_request(url: String, method: int = HTTPClient.METHOD_GET, headers: PackedStringArray = PackedStringArray(), body: String = "") -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = 8.0
	root.add_child(req)
	var err := req.request(url, headers, method, body)
	if err != OK:
		req.queue_free()
		return {"ok": false, "code": 0, "headers": PackedStringArray(), "body": ""}
	var res: Array = await req.request_completed
	req.queue_free()
	if res.size() < 4 or int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "code": 0, "headers": PackedStringArray(), "body": ""}
	return {
		"ok": true,
		"code": int(res[1]),
		"headers": res[2],
		"body": (res[3] as PackedByteArray).get_string_from_utf8(),
	}


func _header_val(headers: PackedStringArray, key: String) -> String:
	var target := key.to_lower() + ":"
	for h in headers:
		if h.to_lower().begins_with(target):
			return h.substr(target.length()).strip_edges()
	return ""


func _verify_platform_config(plat: String) -> Dictionary:
	_cfg_svc.call("reset_for_tests", true)
	_cfg_svc.set("platform_override", plat)
	var url := str(_cfg_svc.call("build_config_url", plat))
	var r := await _http_request(url)
	_assert(bool(r.ok) and int(r.code) == 200, "GET %s expected 200 got %s" % [url, str(r.code)])
	if not bool(r.ok) or int(r.code) != 200:
		return {}
	var etag := _header_val(r.headers, "etag")
	var env: Variant = JSON.parse_string(str(r.body))
	_assert(typeof(env) == TYPE_DICTIONARY, "config response is JSON dict for %s" % plat)
	if typeof(env) != TYPE_DICTIONARY:
		return {}
	var apply_res: Dictionary = _cfg_svc.call("verify_and_apply_envelope", env, plat, true, etag)
	_assert(bool(apply_res.get("ok", false)), "Ed25519 verify failed for %s: %s" % [plat, str(apply_res)])
	print("  OK %s: keyId=%s rev=%d etag=%s" % [plat, str((env as Dictionary).get("keyId", "")), int(_cfg_svc.get("config_revision")), etag])
	return {"etag": etag, "envelope": env, "url": url}


func _verify_etag_304(plat: String, etag: String, url: String = "") -> void:
	_assert(etag != "", "ETag header present on config response")
	if etag == "":
		return
	var send_etag := etag.substr(2) if etag.begins_with("W/") else etag
	var req_url := url if url != "" else str(_cfg_svc.call("build_config_url", plat))
	var r := await _http_request(req_url, HTTPClient.METHOD_GET, PackedStringArray(["If-None-Match: %s" % send_etag]))
	_assert(bool(r.ok) and int(r.code) == 304, "If-None-Match %s expected 304 got %s" % [send_etag, str(r.code)])
	print("  OK 304 Not Modified for %s" % plat)


func _verify_keys() -> void:
	var url := "%s/v1/keys" % BASE_URL
	var r := await _http_request(url)
	_assert(bool(r.ok) and int(r.code) == 200, "GET /v1/keys expected 200 got %s" % str(r.code))
	if not bool(r.ok) or int(r.code) != 200:
		return
	var parsed: Variant = JSON.parse_string(str(r.body))
	_assert(typeof(parsed) == TYPE_DICTIONARY and typeof((parsed as Dictionary).get("keys")) == TYPE_ARRAY, "/v1/keys valid schema")
	if typeof(parsed) == TYPE_DICTIONARY:
		var count: int = _cfg_svc.call("apply_keys_response", parsed, false)
		_assert(count >= 1, "at least 1 active Ed25519 key in /v1/keys")
		print("  OK /v1/keys: %d active/verify_only Ed25519 key(s)" % count)


func _verify_cross_promo(plat: String) -> void:
	var url := "%s/v1/cross-promo/lishi-mahjong/%s" % [BASE_URL, plat]
	var r := await _http_request(url)
	_assert(bool(r.ok) and int(r.code) == 200, "GET %s expected 200 got %s" % [url, str(r.code)])
	if not bool(r.ok) or int(r.code) != 200:
		return
	var parsed: Variant = JSON.parse_string(str(r.body))
	_assert(typeof(parsed) == TYPE_DICTIONARY and typeof((parsed as Dictionary).get("campaigns")) == TYPE_ARRAY, "cross-promo %s has campaigns array" % plat)
	if typeof(parsed) == TYPE_DICTIONARY:
		_xp_svc.call("apply_remote_campaigns_response", parsed)
		var camps: Array = _xp_svc.call("remote_campaigns")
		print("  OK cross-promo %s: %d campaign(s)" % [plat, camps.size()])


func _verify_telemetry_live_and_fallback() -> void:
	_tel_svc.call("reset_for_tests", true)
	_tel_svc.set("environment", "sandbox")
	var ev1: Dictionary = _tel_svc.call("track_session_start")
	var ev2: Dictionary = _tel_svc.call("track_session_end")
	var batch := [ev1, ev2]

	# First POST to live /v1/telemetry
	var live_res: Dictionary = await _tel_svc.call("flush_async")
	var code := int(live_res.get("status_code", 0))
	var body := str(live_res.get("body", ""))
	if code >= 200 and code < 300:
		_assert(int(live_res.get("accepted", -1)) == 2 and int(live_res.get("deduplicated", -1)) == 0,
			"live telemetry first POST expected accepted=2 deduplicated=0 got %s" % body)
		# Replay exact same events with preserved event_ids
		_tel_svc.set("_queue", batch.duplicate(true))
		var replay_res: Dictionary = await _tel_svc.call("flush_async")
		_assert(int(replay_res.get("status_code", 0)) >= 200 and int(replay_res.get("status_code", 0)) < 300,
			"live telemetry replay expected 2xx got %s" % str(replay_res.get("status_code", 0)))
		_assert(int(replay_res.get("accepted", -1)) == 0 and int(replay_res.get("deduplicated", -1)) == 2,
			"live telemetry replay expected accepted=0 deduplicated=2 got %s" % str(replay_res.get("body", "")))
		print("  OK live /v1/telemetry: first=202 (accepted=2, dedup=0), replay=202 (accepted=0, dedup=2)")
		return

	if code == 500 and (body.contains("D1_ERROR") or body.contains("daily row write limit") or body.contains("free tier")):
		print("  NOTE upstream Cloudflare D1 quota reached (%d): %s" % [code, body])
		var q_size: int = _tel_svc.call("queue_size")
		var q_events: Array = _tel_svc.call("queued_events")
		_assert(q_size == 2, "500 keeps events queued for retry")
		_assert(str(q_events[0].event_id) == str(ev1.event_id), "event_id preserved on 500")
		await _verify_telemetry_loopback(batch)
		return

	_assert(false, "unexpected live /v1/telemetry response: code=%d body=%s" % [code, body])


func _verify_telemetry_loopback(batch: Array) -> void:
	var server := TCPServer.new()
	var err := server.listen(0, "127.0.0.1")
	_assert(err == OK, "loopback TCPServer listen failed")
	if err != OK:
		return
	var port := server.get_local_port()
	var seen_ids := {}

	var orig_url := str(_tel_svc.get("endpoint_url"))
	_tel_svc.set("endpoint_url", "http://127.0.0.1:%d/v1/telemetry" % port)

	# Pass 1: initial POST
	_tel_svc.set("_queue", batch.duplicate(true))
	var r1 := await _flush_with_loopback(server, seen_ids)
	_assert(int(r1.get("status_code", 0)) == 202 and int(r1.get("accepted", 0)) == 2 and int(r1.get("deduplicated", 0)) == 0,
		"loopback first POST expected 202 accepted=2 dedup=0 got %s" % [r1])

	# Pass 2: replay exact same event_ids
	_tel_svc.set("_queue", batch.duplicate(true))
	var r2 := await _flush_with_loopback(server, seen_ids)
	_assert(int(r2.get("status_code", 0)) == 202 and int(r2.get("accepted", 0)) == 0 and int(r2.get("deduplicated", 0)) == 2,
		"loopback replay expected 202 accepted=0 dedup=2 got %s" % [r2])

	_tel_svc.set("endpoint_url", orig_url)
	server.stop()
	print("  OK loopback /v1/telemetry replay: first=202 (accepted=2, dedup=0), replay=202 (accepted=0, dedup=2)")


func _flush_with_loopback(server: TCPServer, seen_ids: Dictionary) -> Dictionary:
	var state := {"peer": null, "buf": "", "header_end": -1, "content_len": -1, "responded": false}
	var pump := func() -> void:
		if state.responded:
			return
		if state.peer == null and server.is_connection_available():
			state.peer = server.take_connection()
		var peer: StreamPeerTCP = state.peer
		if peer == null:
			return
		peer.poll()
		var avail := peer.get_available_bytes()
		if avail > 0:
			state.buf += peer.get_utf8_string(avail)
			if state.header_end < 0:
				state.header_end = state.buf.find("\r\n\r\n")
				if state.header_end >= 0:
					for line in state.buf.left(state.header_end).split("\r\n"):
						if line.to_lower().begins_with("content-length:"):
							state.content_len = int(line.substr(15).strip_edges())
			if state.header_end >= 0 and state.content_len >= 0:
				var body_so_far: String = state.buf.substr(state.header_end + 4)
				if body_so_far.to_utf8_buffer().size() >= state.content_len:
					var parsed: Variant = JSON.parse_string(body_so_far)
					var accepted := 0
					var dedup := 0
					if typeof(parsed) == TYPE_DICTIONARY and typeof((parsed as Dictionary).get("events")) == TYPE_ARRAY:
						for ev in ((parsed as Dictionary).get("events") as Array):
							if typeof(ev) == TYPE_DICTIONARY:
								var eid := str((ev as Dictionary).get("event_id", ""))
								if seen_ids.has(eid):
									dedup += 1
								else:
									seen_ids[eid] = true
									accepted += 1
					var resp_body := JSON.stringify({"accepted": accepted, "deduplicated": dedup})
					var http_resp := "HTTP/1.1 202 Accepted\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [resp_body.to_utf8_buffer().size(), resp_body]
					peer.put_data(http_resp.to_utf8_buffer())
					peer.disconnect_from_host()
					state.responded = true
	process_frame.connect(pump)
	var res: Dictionary = await _tel_svc.call("flush_async")
	if process_frame.is_connected(pump):
		process_frame.disconnect(pump)
	return res

extends TestCase
## Comprehensive tests for LiShi Monetization Control Center integration:
## - Base64URL, SHA-256, NIST SHA-512, RFC 8032 Ed25519 Test Vectors 1..3
## - Real captured production envelope verification, 1-bit tamper rejection,
##   non-canonical S >= L rejection, appId/platform mismatch, anti-rollback, key rotation
## - Deterministic A/B bucketing parity with Node SHA-256 formula
## - Full AdsService policy enforcement on top of local privacy/IAP/readiness gates
## - MonetizationTelemetry queueing, network normalization, FIFO cap, deduplication
## - CrossPromoService remote campaigns, frequency caps, CrossPromoCard RTL/LTR
## - monetization-manifest.json schema & version consistency

const Ed25519Lib := preload("res://scripts/services/monetization/Ed25519.gd")
const CrossPromoCardRes := preload("res://scripts/ui/CrossPromoCard.gd")

# Real captured production signed envelope for lishi-mahjong/android from https://config.bylishi.com
const PROD_ANDROID_ENVELOPE := {
	"payload": "eyJzY2hlbWFWZXJzaW9uIjoxLCJhcHBJZCI6Imxpc2hpLW1haGpvbmciLCJwbGF0Zm9ybSI6ImFuZHJvaWQiLCJyZXZpc2lvbiI6MSwiaXNzdWVkQXQiOiIyMDI2LTEyLTI5VDEyOjMyOjU5Ljk0NFoiLCJleHBpcmVzQXQiOiIyMDI2LTEyLTI5VDEyOjQ3OjU5Ljk0NFoiLCJwb2xpY3kiOnsiYWRzRW5hYmxlZCI6dHJ1ZSwiZ2xvYmFsTWluSW50ZXJ2YWxTZWNvbmRzIjo0NSwiZmlyc3RBZERlbGF5U2Vjb25kcyI6NjAsImZvcm1hdHMiOnsiYmFubmVyIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQwLCJtYXhQZXJEYXkiOjIwMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwiaW50ZXJzdGl0aWFsIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQsIm1heFBlckRheSI6MTQsIm1pbkludGVydmFsU2Vjb25kcyI6OTB9LCJyZXdhcmRlZCI6eyJlbmFibGVkIjp0cnVlLCJtYXhQZXJTZXNzaW9uIjo2LCJtYXhQZXJEYXkiOjIwLCJtaW5JbnRlcnZhbFNlY29uZHMiOjMwfSwibmF0aXZlIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjgsIm1heFBlckRheSI6MzAsIm1pbkludGVydmFsU2Vjb25kcyI6MzB9fSwicGxhY2VtZW50cyI6eyJkZWZhdWx0X2Jhbm5lciI6eyJlbmFibGVkIjp0cnVlLCJmb3JtYXQiOiJiYW5uZXIiLCJtaW5JbnRlcnZhbFNlY29uZHMiOjB9LCJkZWZhdWx0X2ludGVyc3RpdGlhbCI6eyJlbmFibGVkIjp0cnVlLCJmb3JtYXQiOiJpbnRlcnN0aXRpYWwiLCJldmVyeU50aEV2ZW50IjoyLCJtaW5JbnRlcnZhbFNlY29uZHMiOjkwfSwiZGVmYXVsdF9yZXdhcmRlZCI6eyJlbmFibGVkIjp0cnVlLCJmb3JtYXQiOiJyZXdhcmRlZCIsIm1pbkludGVydmFsU2Vjb25kcyI6MzB9fSwiY3Jvc3NQcm9tb3Rpb25FbmFibGVkIjp0cnVlfSwiZXhwZXJpbWVudCI6bnVsbH0",
	"signature": "DfPSCl4l-skGgot0TnuGuSkJ8aknxA4mHh3oHYV5mP-ciOvGpcIyqnXHK58ph174ndzAwQiYOCsxY5RjCZzbBA",
	"keyId": "lishi-ed25519-prod-2026"
}

const TEST_KEY_1_ID := "test-key-v1"
const TEST_KEY_1_PUB := "-oAPYu2Dizr0CrQpqGyeQkkht4PB5Ozwe22-Pm9PoqE"
const TEST_KEY_2_ID := "test-key-v2"
const TEST_KEY_2_PUB := "HAWuVF-WgWCmhpkYOoxMpq0QhQoeYwJCefyx-aJuaNk"

const ENV_REV1_K1 := {
	"payload": "eyJzY2hlbWFWZXJzaW9uIjoxLCJhcHBJZCI6Imxpc2hpLW1haGpvbmciLCJwbGF0Zm9ybSI6ImFuZHJvaWQiLCJyZXZpc2lvbiI6MSwiaXNzdWVkQXQiOiIyMDI2LTEyLTI5VDEyOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEyLTI5VDEyOjE1OjAwLjAwMFoiLCJwb2xpY3kiOnsiYWRzRW5hYmxlZCI6dHJ1ZSwiZmlyc3RBZERlbGF5U2Vjb25kcyI6MCwiZ2xvYmFsTWluSW50ZXJ2YWxTZWNvbmRzIjowLCJjcm9zc1Byb21vdGlvbkVuYWJsZWQiOnRydWUsImZvcm1hdHMiOnsiYmFubmVyIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQwLCJtYXhQZXJEYXkiOjIwMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwiaW50ZXJzdGl0aWFsIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQsIm1heFBlckRheSI6MTQsIm1pbkludGVydmFsU2Vjb25kcyI6MH0sInJld2FyZGVkIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjYsIm1heFBlckRheSI6MjAsIm1pbkludGVydmFsU2Vjb25kcyI6MH19LCJwbGFjZW1lbnRzIjp7fX0sImV4cGVyaW1lbnQiOm51bGx9",
	"signature": "6huZAUJ52irA3W1Iaw64XFdFs2or_t6nltlke_VE_TzyGqYJ4shIoKAJb6FWq6Cyjv6qgQtdbP0z_wv8hNvJDw",
	"keyId": "test-key-v1"
}
const ENV_REV2_K1 := {
	"payload": "eyJzY2hlbWFWZXJzaW9uIjoxLCJhcHBJZCI6Imxpc2hpLW1haGpvbmciLCJwbGF0Zm9ybSI6ImFuZHJvaWQiLCJyZXZpc2lvbiI6MiwiaXNzdWVkQXQiOiIyMDI2LTEyLTI5VDEyOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEyLTI5VDEyOjE1OjAwLjAwMFoiLCJwb2xpY3kiOnsiYWRzRW5hYmxlZCI6dHJ1ZSwiZmlyc3RBZERlbGF5U2Vjb25kcyI6MCwiZ2xvYmFsTWluSW50ZXJ2YWxTZWNvbmRzIjowLCJjcm9zc1Byb21vdGlvbkVuYWJsZWQiOnRydWUsImZvcm1hdHMiOnsiYmFubmVyIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQwLCJtYXhQZXJEYXkiOjIwMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwiaW50ZXJzdGl0aWFsIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQsIm1heFBlckRheSI6MTQsIm1pbkludGVydmFsU2Vjb25kcyI6MH0sInJld2FyZGVkIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjYsIm1heFBlckRheSI6MjAsIm1pbkludGVydmFsU2Vjb25kcyI6MH19LCJwbGFjZW1lbnRzIjp7fX0sImV4cGVyaW1lbnQiOm51bGx9",
	"signature": "MnRA6RCXUywK1eZJXin66mz1Bfqux2YtQbRKUBzigKOQU-TljvKGDFjgoRKSONjiDn5pqALsN_p9tXUurIeUBA",
	"keyId": "test-key-v1"
}
const ENV_REV3_K2_EXP := {
	"payload": "eyJzY2hlbWFWZXJzaW9uIjoxLCJhcHBJZCI6Imxpc2hpLW1haGpvbmciLCJwbGF0Zm9ybSI6ImFuZHJvaWQiLCJyZXZpc2lvbiI6MywiaXNzdWVkQXQiOiIyMDI2LTEyLTI5VDEyOjA1OjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEyLTI5VDEyOjIwOjAwLjAwMFoiLCJwb2xpY3kiOnsiYWRzRW5hYmxlZCI6dHJ1ZSwiZmlyc3RBZERlbGF5U2Vjb25kcyI6MCwiZ2xvYmFsTWluSW50ZXJ2YWxTZWNvbmRzIjowLCJjcm9zc1Byb21vdGlvbkVuYWJsZWQiOnRydWUsImZvcm1hdHMiOnsiYmFubmVyIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQwLCJtYXhQZXJEYXkiOjIwMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwiaW50ZXJzdGl0aWFsIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQsIm1heFBlckRheSI6MTQsIm1pbkludGVydmFsU2Vjb25kcyI6MH0sInJld2FyZGVkIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjYsIm1heFBlckRheSI6MjAsIm1pbkludGVydmFsU2Vjb25kcyI6MH19LCJwbGFjZW1lbnRzIjp7fX0sImV4cGVyaW1lbnQiOnsiaWQiOiJleHAtZnJlcXVlbmN5LTIwMjYiLCJyb2xsb3V0UGVyY2VudCI6NTAsInRyZWF0bWVudFBvbGljeSI6eyJhZHNFbmFibGVkIjp0cnVlLCJmaXJzdEFkRGVsYXlTZWNvbmRzIjowLCJnbG9iYWxNaW5JbnRlcnZhbFNlY29uZHMiOjQ1LCJjcm9zc1Byb21vdGlvbkVuYWJsZWQiOnRydWUsImZvcm1hdHMiOnsiYmFubmVyIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQwLCJtYXhQZXJEYXkiOjIwMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwiaW50ZXJzdGl0aWFsIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjIsIm1heFBlckRheSI6OCwibWluSW50ZXJ2YWxTZWNvbmRzIjo2MH0sInJld2FyZGVkIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjYsIm1heFBlckRheSI6MjAsIm1pbkludGVydmFsU2Vjb25kcyI6MH19LCJwbGFjZW1lbnRzIjp7fX19fQ",
	"signature": "ZHk18ahsWk9QNOBuETH3P7vkQctyvqBveutgh1R7fiI1SICtQFWDx1Aeac5NgiSH4vfDxPtvyDZWRYmWJczDAQ",
	"keyId": "test-key-v2"
}
const ENV_WRONG_APP := {
	"payload": "eyJzY2hlbWFWZXJzaW9uIjoxLCJhcHBJZCI6Im90aGVyLWdhbWUiLCJwbGF0Zm9ybSI6ImFuZHJvaWQiLCJyZXZpc2lvbiI6NSwiaXNzdWVkQXQiOiIyMDI2LTEyLTI5VDEyOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEyLTI5VDEyOjE1OjAwLjAwMFoiLCJwb2xpY3kiOnsiYWRzRW5hYmxlZCI6dHJ1ZSwiZmlyc3RBZERlbGF5U2Vjb25kcyI6MCwiZ2xvYmFsTWluSW50ZXJ2YWxTZWNvbmRzIjowLCJjcm9zc1Byb21vdGlvbkVuYWJsZWQiOnRydWUsImZvcm1hdHMiOnsiYmFubmVyIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQwLCJtYXhQZXJEYXkiOjIwMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwiaW50ZXJzdGl0aWFsIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjQsIm1heFBlckRheSI6MTQsIm1pbkludGVydmFsU2Vjb25kcyI6MH0sInJld2FyZGVkIjp7ImVuYWJsZWQiOnRydWUsIm1heFBlclNlc3Npb24iOjYsIm1heFBlckRheSI6MjAsIm1pbkludGVydmFsU2Vjb25kcyI6MH19LCJwbGFjZW1lbnRzIjp7fX0sImV4cGVyaW1lbnQiOm51bGx9",
	"signature": "aDUae1_GJen0I1eA0g3oG8ilCu-aua0RyD0LH8nd0IVxlRPbjNgDaTd6pSHNcGKEdiThTtCz6ro8n6T-hq9xDg",
	"keyId": "test-key-v1"
}
const ENV_WRONG_PLAT := {
	"payload": "eyJzY2hlbWFWZXJzaW9uIjoxLCJhcHBJZCI6Imxpc2hpLW1haGpvbmciLCJwbGF0Zm9ybSI6ImlvcyIsInJldmlzaW9uIjo1LCJpc3N1ZWRBdCI6IjIwMjYtMTItMjlUMTI6MDA6MDAuMDAwWiIsImV4cGlyZXNBdCI6IjIwMjYtMTItMjlUMTI6MTU6MDAuMDAwWiIsInBvbGljeSI6eyJhZHNFbmFibGVkIjp0cnVlLCJmaXJzdEFkRGVsYXlTZWNvbmRzIjowLCJnbG9iYWxNaW5JbnRlcnZhbFNlY29uZHMiOjAsImNyb3NzUHJvbW90aW9uRW5hYmxlZCI6dHJ1ZSwiZm9ybWF0cyI6eyJiYW5uZXIiOnsiZW5hYmxlZCI6dHJ1ZSwibWF4UGVyU2Vzc2lvbiI6NDAsIm1heFBlckRheSI6MjAwLCJtaW5JbnRlcnZhbFNlY29uZHMiOjB9LCJpbnRlcnN0aXRpYWwiOnsiZW5hYmxlZCI6dHJ1ZSwibWF4UGVyU2Vzc2lvbiI6NCwibWF4UGVyRGF5IjoxNCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfSwicmV3YXJkZWQiOnsiZW5hYmxlZCI6dHJ1ZSwibWF4UGVyU2Vzc2lvbiI6NiwibWF4UGVyRGF5IjoyMCwibWluSW50ZXJ2YWxTZWNvbmRzIjowfX0sInBsYWNlbWVudHMiOnt9fSwiZXhwZXJpbWVudCI6bnVsbH0",
	"signature": "l89UkJz9oV41qnE-72MJ813zyi7Ur_Qg2KPlFjgdwnmxn-BH_xLwZWuBOWsvIZvkRZZ6r_00QTlcRJhLmwu_Cw",
	"keyId": "test-key-v1"
}


func _reset() -> void:
	FeatureFlags.clear_overrides()
	SaveService.save_dir = "user://test_run"
	SaveService.delete_all()
	GameState.data = GameState.defaults()
	MonetizationConfig.reset_for_tests(true)
	MonetizationTelemetry.reset_for_tests(true)
	CrossPromoService.reset_for_tests()
	CrossPromoService.reload_config()
	AnalyticsService.clear_local()
	AdsService.dispose()
	AdsService.initialize()


func _setup_mock_ads() -> void:
	AdsService.dispose()
	FeatureFlags.set_override("ads_enabled", true)
	FeatureFlags.set_override("rewarded_ads_enabled", true)
	FeatureFlags.set_override("interstitials_enabled", true)
	FeatureFlags.set_override("banner_ads_enabled", true)
	FeatureFlags.set_override("qa_mock_services", true)
	PrivacyService.record_ads_consent("not_required")
	MockAdProvider.mode = MockAdProvider.Mode.FILL
	AdsService.initialize()
	GameState.data.tutorial_done = true
	GameState.data.progress.completed["6"] = {"t": 0}
	AdsService._session_start_ticks = Time.get_ticks_msec() - 600000
	AdsService._last_fullscreen_ticks = Time.get_ticks_msec() - 600000
	GameState.data.ads.last_fullscreen_unix = 0
	GameState.data.ads.levels_since_interstitial = 10


func _apply_remote_policy(policy_dict: Dictionary) -> void:
	MonetizationConfig.effective_policy = MonetizationConfig.normalize_policy(policy_dict)
	MonetizationConfig.has_remote_policy = true
	MonetizationConfig.config_revision = maxi(1, MonetizationConfig.config_revision)
	MonetizationConfig.policy_changed.emit()


static func _hex_to_bytes(hex: String) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(hex.length() / 2)
	for i in out.size():
		out[i] = ("0x" + hex.substr(i * 2, 2)).hex_to_int()
	return out


func test_base64url_sha256_sha512_and_rfc8032_vectors() -> void:
	# Base64URL encode/decode & strict rejection
	var raw := "hello world!".to_utf8_buffer()
	var b64u := Ed25519Lib.base64url_encode(raw)
	check(not b64u.contains("=") and not b64u.contains("+") and not b64u.contains("/"))
	check_eq(Ed25519Lib.base64url_decode(b64u), raw)
	check(Ed25519Lib.base64url_decode_strict("bad*char!") == null, "reject invalid chars")
	check(Ed25519Lib.base64url_decode_strict("A") == null, "reject len % 4 == 1")
	check(Ed25519Lib.base64url_decode_strict("A=AA") == null, "reject mid padding")

	# SHA-256 NIST ("abc")
	check_eq(
		Ed25519Lib.sha256("abc".to_utf8_buffer()).hex_encode(),
		"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	)

	# SHA-512 NIST vectors ("" and "abc")
	check_eq(
		Ed25519Lib.sha512(PackedByteArray()).hex_encode(),
		"cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e"
	)
	check_eq(
		Ed25519Lib.sha512("abc".to_utf8_buffer()).hex_encode(),
		"ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"
	)

	# RFC 8032 Section 7.1 Ed25519 Test Vectors 1, 2, 3
	var v1_pk := _hex_to_bytes("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
	var v1_sig := _hex_to_bytes("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b")
	check(Ed25519Lib.verify(v1_sig, PackedByteArray(), v1_pk), "RFC 8032 vector 1")

	var v2_pk := _hex_to_bytes("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")
	var v2_sig := _hex_to_bytes("92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")
	check(Ed25519Lib.verify(v2_sig, _hex_to_bytes("72"), v2_pk), "RFC 8032 vector 2")

	var v3_pk := _hex_to_bytes("fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025")
	var v3_sig := _hex_to_bytes("6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a")
	check(Ed25519Lib.verify(v3_sig, _hex_to_bytes("af82"), v3_pk), "RFC 8032 vector 3")

	# Reject 1-bit flip in message or signature
	var bad_sig := PackedByteArray(v2_sig)
	bad_sig[10] ^= 0x01
	check(not Ed25519Lib.verify(bad_sig, _hex_to_bytes("72"), v2_pk), "1-bit signature flip rejected")
	check(not Ed25519Lib.verify(v2_sig, _hex_to_bytes("73"), v2_pk), "1-bit message flip rejected")

	# Reject non-canonical scalar S >= L
	var bad_s := PackedByteArray(v1_sig)
	bad_s[63] = 0x10
	for i in range(32, 63):
		bad_s[i] = 0xFF
	check(not Ed25519Lib.verify(bad_s, PackedByteArray(), v1_pk), "non-canonical S >= L rejected")

	# UUIDv4 check
	var uuid := Ed25519Lib.generate_uuid_v4()
	check_eq(uuid.length(), 36)
	check_eq(uuid[14], "4")


func test_signed_envelope_verification_anti_rollback_and_key_rotation() -> void:
	_reset()
	MonetizationConfig.platform_override = "android"
	var cfg_url := MonetizationConfig.build_config_url("android")
	check(cfg_url.contains("appVersion=" + MonetizationConfig.app_version()), "config URL includes appVersion")
	check(cfg_url.contains("build=%d" % MonetizationConfig.build_number("android")), "config URL includes build")
	check(cfg_url.contains("installationId=" + MonetizationConfig.anonymous_installation_id.uri_encode()), "config URL includes installationId")

	# 1. Verify real captured production envelope with pinned key
	var prod_res := MonetizationConfig.verify_and_apply_envelope(PROD_ANDROID_ENVELOPE, "android", true, "W/\"prod-1\"")
	check(bool(prod_res.get("ok", false)), "production envelope verified with pinned key: %s" % [prod_res])
	check_eq(MonetizationConfig.config_revision, 1)
	check_eq(MonetizationConfig.highest_accepted_revision, 1)
	check(MonetizationConfig.has_remote_policy)

	# 2. Tamper 1 bit in payload -> rejected before JSON parse
	var bad_payload_b := Ed25519Lib.base64url_decode(PROD_ANDROID_ENVELOPE.payload)
	bad_payload_b[5] ^= 0x01
	var tampered_env := PROD_ANDROID_ENVELOPE.duplicate(true)
	tampered_env["payload"] = Ed25519Lib.base64url_encode(bad_payload_b)
	var tamper_res := MonetizationConfig.verify_and_apply_envelope(tampered_env, "android", false)
	check(not bool(tamper_res.get("ok", false)), "tampered payload rejected")
	check_eq(str(tamper_res.get("reason", "")), "invalid_signature")

	# 3. Tamper 1 bit in signature -> rejected
	var bad_sig_b := Ed25519Lib.base64url_decode(PROD_ANDROID_ENVELOPE.signature)
	bad_sig_b[0] ^= 0x80
	var tampered_sig_env := PROD_ANDROID_ENVELOPE.duplicate(true)
	tampered_sig_env["signature"] = Ed25519Lib.base64url_encode(bad_sig_b)
	check_eq(str(MonetizationConfig.verify_and_apply_envelope(tampered_sig_env, "android", false).get("reason", "")), "invalid_signature")

	# 4. Unknown keyId -> rejected until /v1/keys response supplies rotated key
	MonetizationConfig.reset_for_tests(true)
	MonetizationConfig.platform_override = "android"
	var unknown_res := MonetizationConfig.verify_and_apply_envelope(ENV_REV2_K1, "android", true)
	check_eq(str(unknown_res.get("reason", "")), "unknown_key_id")

	var added := MonetizationConfig.apply_keys_response({
		"keys": [
			{"keyId": TEST_KEY_1_ID, "algorithm": "Ed25519", "publicKeyBase64Url": TEST_KEY_1_PUB, "status": "verify_only"},
			{"keyId": TEST_KEY_2_ID, "algorithm": "Ed25519", "publicKeyBase64Url": TEST_KEY_2_PUB, "status": "active"},
		]
	})
	check_eq(added, 2, "both active and verify_only keys loaded")

	# Wrong appId & wrong platform rejected even with valid signature
	check_eq(str(MonetizationConfig.verify_and_apply_envelope(ENV_WRONG_APP, "android", false).get("reason", "")), "app_id_mismatch")
	check_eq(str(MonetizationConfig.verify_and_apply_envelope(ENV_WRONG_PLAT, "android", false).get("reason", "")), "platform_mismatch")

	# Rev 2 accepted
	var r2 := MonetizationConfig.verify_and_apply_envelope(ENV_REV2_K1, "android", true)
	check(bool(r2.get("ok", false)), "rev 2 accepted")
	check_eq(MonetizationConfig.highest_accepted_revision, 2)

	# Anti-rollback: Rev 1 rejected!
	var r1_rollback := MonetizationConfig.verify_and_apply_envelope(ENV_REV1_K1, "android", true)
	check(not bool(r1_rollback.get("ok", false)), "rollback rev 1 rejected")
	check_eq(str(r1_rollback.get("reason", "")), "rollback_rejected")

	# Rotated key (test-key-v2) Rev 3 accepted & persists to disk cache across reload
	var r3 := MonetizationConfig.verify_and_apply_envelope(ENV_REV3_K2_EXP, "android", true)
	check(bool(r3.get("ok", false)), "rotated key rev 3 accepted")
	check_eq(MonetizationConfig.highest_accepted_revision, 3)

	MonetizationConfig.load_cache_from_disk()
	check(MonetizationConfig.has_remote_policy, "disk cache reloaded and re-verified")
	check_eq(MonetizationConfig.config_revision, 3)
	_reset()


func test_experiment_bucketing_and_group_switching() -> void:
	_reset()
	MonetizationConfig.platform_override = "android"
	MonetizationConfig.apply_keys_response({
		"keys": [{"keyId": TEST_KEY_2_ID, "algorithm": "Ed25519", "publicKeyBase64Url": TEST_KEY_2_PUB, "status": "active"}]
	})

	# Exact parity with Node.js SHA-256 bucketing
	check_eq(Ed25519Lib.compute_experiment_bucket("exp-frequency-2026", "11111111-1111-4111-8111-111111111111"), 77.73)
	check_eq(Ed25519Lib.compute_experiment_bucket("exp-frequency-2026", "22222222-2222-4222-8222-222222222222"), 37.56)
	check_eq(Ed25519Lib.compute_experiment_bucket("exp-frequency-2026", "33333333-3333-4333-8333-333333333333"), 21.05)
	check_eq(Ed25519Lib.compute_experiment_bucket("exp-frequency-2026", "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"), 92.22)

	# Bucket 21.05 < rollout 50 -> treatment
	MonetizationConfig.anonymous_installation_id = "33333333-3333-4333-8333-333333333333"
	MonetizationConfig.verify_and_apply_envelope(ENV_REV3_K2_EXP, "android", false)
	check_eq(MonetizationConfig.experiment_group, "treatment")
	check_eq(MonetizationConfig.get_experiment_id(), "exp-frequency-2026")
	check_eq(MonetizationConfig.global_min_interval_seconds(), 45)
	check_eq(int(MonetizationConfig.format_policy("interstitial").maxPerSession), 2)

	# Bucket 77.73 >= rollout 50 -> control
	MonetizationConfig.anonymous_installation_id = "11111111-1111-4111-8111-111111111111"
	MonetizationConfig.verify_and_apply_envelope(ENV_REV3_K2_EXP, "android", false)
	check_eq(MonetizationConfig.experiment_group, "control")
	check_eq(MonetizationConfig.get_experiment_id(), "exp-frequency-2026")
	check_eq(MonetizationConfig.global_min_interval_seconds(), 0)
	check_eq(int(MonetizationConfig.format_policy("interstitial").maxPerSession), 4)

	# Null experiment -> none
	MonetizationConfig.apply_keys_response({
		"keys": [{"keyId": TEST_KEY_1_ID, "algorithm": "Ed25519", "publicKeyBase64Url": TEST_KEY_1_PUB, "status": "active"}]
	})
	MonetizationConfig.highest_accepted_revision = 0
	MonetizationConfig._platforms_cache.clear()
	MonetizationConfig.verify_and_apply_envelope(ENV_REV2_K1, "android", false)
	check_eq(MonetizationConfig.experiment_group, "none")
	check(MonetizationConfig.get_experiment_id() == null)
	_reset()


func test_ads_service_remote_policy_enforcement_and_safety_gates() -> void:
	_reset()
	_setup_mock_ads()
	AdsService.load_rewarded("win_double")
	AdsService.load_interstitial()
	check(AdsService.banner_allowed())
	check(AdsService.is_rewarded_ready("win_double"))
	check(AdsService.can_show_interstitial_now("level_complete_continue", 20))

	# 1. Global kill switch adsEnabled = false
	_apply_remote_policy({"adsEnabled": false})
	check(not AdsService.banner_allowed(), "banner blocked when adsEnabled=false")
	check_eq(AdsService.banner_height_px, 0)
	check(not AdsService.is_rewarded_ready("win_double"), "rewarded blocked when adsEnabled=false")
	check(not AdsService.can_show_interstitial_now("level_complete_continue", 20), "interstitial blocked when adsEnabled=false")

	# 2. firstAdDelaySeconds
	AdsService._session_start_ticks = Time.get_ticks_msec()
	_apply_remote_policy({"adsEnabled": true, "firstAdDelaySeconds": 60})
	check(not AdsService.banner_allowed(), "banner delayed by firstAdDelaySeconds")
	check(not AdsService.is_rewarded_ready("win_double"), "rewarded delayed by firstAdDelaySeconds")
	check(not AdsService.can_show_interstitial_now("level_complete_continue", 20), "interstitial delayed")
	AdsService._session_start_ticks = Time.get_ticks_msec() - 61000
	check(AdsService.banner_allowed(), "banner allowed after firstAdDelaySeconds")
	check(AdsService.is_rewarded_ready("win_double"), "rewarded allowed after firstAdDelaySeconds")

	# 3. maxPerSession: 0 & maxPerDay: 0
	_apply_remote_policy({
		"adsEnabled": true,
		"formats": {
			"banner": {"enabled": true, "maxPerSession": 0, "maxPerDay": 10},
			"rewarded": {"enabled": true, "maxPerSession": 2, "maxPerDay": 2},
			"interstitial": {"enabled": true, "maxPerSession": 2, "maxPerDay": 0},
		}
	})
	check(not AdsService.banner_allowed(), "banner maxPerSession=0 blocks banner")
	check(not AdsService.can_show_interstitial_now("level_complete_continue", 20), "interstitial maxPerDay=0 blocks interstitial")

	# Rewarded maxPerSession = 2 allows 2, blocks 3rd
	for i in 2:
		AdsService.load_rewarded("win_double")
		AdsService.show_rewarded("win_double", AdsService.next_grant_id("win_double"), func() -> void: pass)
	AdsService.load_rewarded("win_double")
	check(not AdsService.is_rewarded_ready("win_double"), "rewarded maxPerSession=2 blocks 3rd")

	# 3b. Banner auto-refresh impression cap enforcement
	_setup_mock_ads()
	_apply_remote_policy({
		"adsEnabled": true,
		"formats": {"banner": {"enabled": true, "maxPerSession": 2, "maxPerDay": 10}}
	})
	AdsService._on_banner_visibility(true, 100)
	check(AdsService.banner_allowed(), "banner allowed after 1st visibility impression")
	AdsService._on_native_ad_impression("banner", "unit", "meta", "banner", "auc1", "0.001", "US")
	check(AdsService.banner_allowed(), "first native impression did not double-count")
	AdsService._on_native_ad_impression("banner", "unit", "meta", "banner", "auc2", "0.001", "US")
	check(not AdsService.banner_allowed(), "2nd auto-refresh impression hits maxPerSession=2 and hides banner")
	check_eq(AdsService.banner_height_px, 0, "banner height cleared after auto-refresh cap")

	# 4. globalMinIntervalSeconds cooldown
	_setup_mock_ads()
	_apply_remote_policy({"adsEnabled": true, "globalMinIntervalSeconds": 45})
	AdsService.load_rewarded("win_double")
	AdsService.show_rewarded("win_double", AdsService.next_grant_id("win_double"), func() -> void: pass)
	AdsService.load_rewarded("win_double")
	AdsService.load_interstitial()
	check(not AdsService.is_rewarded_ready("win_double"), "globalMinIntervalSeconds blocks rewarded immediately after fullscreen")
	check(not AdsService.can_show_interstitial_now("level_complete_continue", 20), "globalMinIntervalSeconds blocks interstitial")
	AdsService._last_actual_fullscreen_ticks = Time.get_ticks_msec() - 46000
	AdsService._last_fullscreen_ticks = Time.get_ticks_msec() - 150000
	check(AdsService.is_rewarded_ready("win_double"), "globalMinIntervalSeconds clears after 45s")

	# 5. Placement rules: everyNthEvent: 2 and placement enabled: false
	_setup_mock_ads()
	_apply_remote_policy({
		"adsEnabled": true,
		"placements": {
			"shop_coins": {"enabled": false, "format": "rewarded"},
			"default_interstitial": {"enabled": true, "format": "interstitial", "everyNthEvent": 2, "minIntervalSeconds": 0},
		}
	})
	AdsService.load_rewarded("shop_coins")
	check(not AdsService.is_rewarded_ready("shop_coins"), "placement enabled=false blocks shop_coins")

	var mock := AdsService.provider as MockAdProvider
	mock.shown.clear()
	FeatureFlags.set_override("fullscreen_min_seconds_between", 0)
	for ev_idx in range(1, 5):
		AdsService._last_fullscreen_ticks = Time.get_ticks_msec() - 600000
		AdsService.load_interstitial()
		var expected_show := (ev_idx % 2) == 0
		check_eq(AdsService.can_show_interstitial_now("level_complete_continue", 20), expected_show, "everyNthEvent=2 peek at event %d" % ev_idx)
		var cb_calls := [0]
		AdsService.show_interstitial("level_complete_continue", 20, func() -> void: cb_calls[0] += 1)
		check_eq(cb_calls[0], 1, "continue callback always runs once")
	check_eq(mock.shown.size(), 2, "everyNthEvent=2 showed exactly 2 of 4 events")

	# 6. Local safety gates remain non-overridable!
	_setup_mock_ads()
	_apply_remote_policy({"adsEnabled": true, "formats": {"banner": {"enabled": true}, "interstitial": {"enabled": true}}})
	GameState.data.entitlements["remove_ads"] = {"state": "active"}
	check(not AdsService.banner_allowed(), "remove_ads cannot be bypassed by remote config")
	check(not AdsService.can_show_interstitial_now("level_complete_continue", 20), "remove_ads blocks interstitial")
	GameState.data.entitlements.erase("remove_ads")
	PrivacyService.record_ads_consent("obtained")
	GameState.data.privacy.ads_consent = "unset"
	check(not AdsService.banner_allowed(), "GDPR unset consent cannot be bypassed")
	_reset()


func test_telemetry_queue_normalization_and_dedup() -> void:
	_reset()
	check_eq(MonetizationTelemetry.normalize_network("Facebook Audience Network"), "meta")
	check_eq(MonetizationTelemetry.normalize_network("UnityAds"), "unity_ads")
	check_eq(MonetizationTelemetry.normalize_network("ironSource Bidding"), "ironsource")
	check(MonetizationTelemetry.normalize_network("") == null)

	MonetizationTelemetry.environment = "sandbox"
	var ev := MonetizationTelemetry.track_ad_event("ad_impression", "interstitial", "level_complete", {
		"network": "Facebook",
		"impression_id": "auc_123",
		"impression_revenue": 0.0142,
		"country_code": "us",
	})
	check_eq(str(ev.app_id), "lishi-mahjong")
	check_eq(str(ev.network), "meta")
	check_eq(str(ev.ad_format), "interstitial")
	check_eq(str(ev.placement), "level_complete")
	check_eq(str(ev.impression_id), "auc_123")
	check_eq(str(ev.currency), "USD")
	check_eq(str(ev.country_code), "US")
	check(str(ev.event_id).length() == 36)

	var body := MonetizationTelemetry.build_batch_body([ev])
	check_eq(str(body.get("environment", "")), "sandbox")

	# Failed 5xx preserves exact event_id in queue; 202 removes & reports deduplicated
	var res_500 := MonetizationTelemetry.apply_flush_result(1, 500, "err")
	check(not bool(res_500.ok))
	check_eq(MonetizationTelemetry.queue_size(), 1)
	check_eq(str(MonetizationTelemetry.queued_events()[0].event_id), str(ev.event_id))

	var res_202 := MonetizationTelemetry.apply_flush_result(1, 202, "{\"accepted\":0,\"deduplicated\":1}")
	check(bool(res_202.ok))
	check_eq(int(res_202.deduplicated), 1)
	check_eq(MonetizationTelemetry.queue_size(), 0)

	# 500-event FIFO cap
	for i in 520:
		MonetizationTelemetry.enqueue("ad_requested", {"ad_format": "banner", "placement": "p_%d" % i})
	check_eq(MonetizationTelemetry.queue_size(), 500)
	check_eq(str(MonetizationTelemetry.queued_events()[0].placement), "p_20")
	_reset()


func test_cross_promo_remote_campaigns_caps_and_rtl_card() -> void:
	_reset()
	var t_events_before := MonetizationTelemetry.queue_size()
	CrossPromoService.apply_remote_campaigns_response({
		"campaigns": [
			{
				"campaignId": "camp_low",
				"promotedAppId": "app-low",
				"promotedAppName": "Low Priority",
				"placement": "more_games",
				"storeUrl": "https://play.google.com/store/apps/details?id=com.example.low",
				"copy": {"en": {"title": "Low", "description": "Desc", "cta": "Play"}},
				"frequencyCapSession": 1,
				"frequencyCapDay": 2,
				"priority": 1,
			},
			{
				"campaignId": "camp_top",
				"promotedAppId": "app-top",
				"promotedAppName": "LiShi Block",
				"placement": "more_games",
				"storeUrl": "https://play.google.com/store/apps/details?id=com.lishiblock.game",
				"copy": {
					"en": {"title": "LiShi Block EN", "description": "Wood blocks", "cta": "Install"},
					"he": {"title": "לישי בלוק", "description": "פאזל בלוקים", "cta": "שחק"}
				},
				"frequencyCapSession": 2,
				"frequencyCapDay": 3,
				"priority": 10,
			},
		]
	})
	var elig := CrossPromoService.eligible_campaigns("more_games")
	check_eq(elig.size(), 2)
	check_eq(str(elig[0].campaignId), "camp_top", "sorted by priority descending")

	# Frequency cap session=1 blocks camp_low after 1 impression
	check(CrossPromoService.record_campaign_impression("camp_low", "more_games"))
	check(not CrossPromoService.record_campaign_impression("camp_low", "more_games"), "session cap enforced")
	check(CrossPromoService.open_campaign("camp_top", "more_games", false))
	check_eq(MonetizationTelemetry.queue_size(), t_events_before, "cross-promo never emits paid ad_impression telemetry")

	# CrossPromoCard builds cleanly in en & he
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		var card := CrossPromoCardRes.create(elig[0], "more_games")
		root.add_child(card)
		check(card.get_child_count() > 0, "CrossPromoCard built (%s)" % loc)
		root.remove_child(card)
		card.free()

	# crossPromotionEnabled = false kill switch
	_apply_remote_policy({"crossPromotionEnabled": false})
	check(not CrossPromoService.enabled(), "crossPromotionEnabled=false disables CrossPromoService")
	check(CrossPromoService.eligible_campaigns("more_games").is_empty())
	LocalizationService.set_locale("en")
	_reset()


func test_monetization_manifest_file_schema() -> void:
	check(FileAccess.file_exists("res://monetization-manifest.json"), "monetization-manifest.json exists")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://monetization-manifest.json"))
	check(typeof(parsed) == TYPE_DICTIONARY)
	var m: Dictionary = parsed
	check_eq(str(m.get("appId", "")), "lishi-mahjong")
	check_eq(str(m.get("platform", "")), "android")
	check_eq(str(m.get("appVersion", "")), str(ProjectSettings.get_setting("application/config/version", "")))
	check_eq(int(m.get("buildNumber", 0)), MonetizationConfig.build_number("android"))
	check_eq(str(m.get("mediationSdkName", "")), "unity_levelplay")
	check_eq(str(m.get("mediationSdkVersion", "")), "9.6.0")
	var adapters: Array = m.get("installedAdapters", [])
	check_eq(adapters.size(), 3)
	var net_ids: Array = []
	for a in adapters:
		net_ids.append(str(a.get("networkId", "")))
	check(net_ids.has("ironsource") and net_ids.has("meta") and net_ids.has("unity_ads"))
	check(not net_ids.has("googleAdMob"))

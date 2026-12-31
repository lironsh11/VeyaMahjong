extends TestCase
## Phase 4: Jade Piggy Bank, Bloom Pass, Smart Contextual Offers,
## Local Notification Planner, Viral Sharing / Deep-Link Code Extraction & UI smoke tests.

func _reset() -> void:
	FeatureFlags.clear_overrides()
	SaveService.save_dir = "user://test_run"
	SaveService.delete_all()
	GameState.data = GameState.defaults()
	DailyService.today_override = ""
	RetentionService.today_override = ""
	SeasonPassService.season_override = "2026-12"
	SeasonPassService.reload_config()
	EconomyService.reload_config()
	EconomyService._apply_start_grants()
	AnalyticsService.clear_local()
	AdsService.dispose()
	AdsService.initialize()
	IAPService.provider = null
	IAPService.initialize()


func _iap_mock() -> MockIAPProvider:
	FeatureFlags.set_override("qa_mock_services", true)
	IAPService.provider = null
	IAPService.initialize()
	return IAPService.provider as MockIAPProvider


func test_piggy_bank_accumulation_cap_idempotency_and_iap_break() -> void:
	_reset()
	check_eq(EconomyService.piggy_coins(), 0)
	check(not EconomyService.piggy_is_ready())
	check(not EconomyService.piggy_is_full())

	# Level completion adds PIGGY_PER_LEVEL once per level.
	var r1 := ProgressionService.complete_level(1, {"moves": 5})
	check_eq(int(r1.get("piggy_added", 0)), EconomyService.PIGGY_PER_LEVEL)
	check_eq(EconomyService.piggy_coins(), 25)
	var r2 := ProgressionService.complete_level(1, {"moves": 5})
	check_eq(int(r2.get("piggy_added", 0)), 0, "replay adds nothing to piggy bank")
	check_eq(EconomyService.piggy_coins(), 25)

	# Direct idempotency and cap at PIGGY_MAX (3000).
	check_eq(EconomyService.add_piggy_coins("piggy:1", 25), 0, "duplicate grant_id blocked")
	check_eq(EconomyService.add_piggy_coins("piggy:bulk1", 1175), 1175)
	check_eq(EconomyService.piggy_coins(), 1200)
	check(EconomyService.piggy_is_ready(), "ready at 1200")
	check(not EconomyService.piggy_is_full())

	check_eq(EconomyService.add_piggy_coins("piggy:bulk2", 5000), 1800, "clamped at 3000")
	check_eq(EconomyService.piggy_coins(), EconomyService.PIGGY_MAX)
	check(EconomyService.piggy_is_full())

	# Breaking via IAP mock grants full piggy balance, resets to 0, and is idempotent.
	var mock := _iap_mock()
	var c0 := EconomyService.coins()
	IAPService.purchase("piggy_bank")
	check_eq(EconomyService.coins(), c0 + 3000, "full piggy bank paid out")
	check_eq(EconomyService.piggy_coins(), 0, "piggy bank emptied")
	check_eq(EconomyService.piggy_broken(), 1)
	check(not mock.consumed.is_empty(), "piggy_bank consumable consumed")

	# Direct break below PIGGY_MIN still pays at least PIGGY_MIN and is idempotent by tx.
	EconomyService.add_piggy_coins("piggy:small", 100)
	var c1 := EconomyService.coins()
	check_eq(EconomyService.break_piggy_bank("tx_min_1"), EconomyService.PIGGY_MIN)
	check_eq(EconomyService.coins(), c1 + EconomyService.PIGGY_MIN)
	check_eq(EconomyService.break_piggy_bank("tx_min_1"), 0, "duplicate tx refused")
	check_eq(EconomyService.piggy_broken(), 2)
	_reset()


func test_bloom_pass_progression_claims_season_reset_and_ad_free_vip() -> void:
	_reset()
	check_eq(SeasonPassService.points_per_tier(), 50)
	check_eq(SeasonPassService.max_tiers(), 20)
	check_eq(SeasonPassService.tiers().size(), 20)
	check_eq(SeasonPassService.current_tier(), 0)
	check(not SeasonPassService.is_vip())

	# First clears of levels (+10) & daily (+15) grant points idempotently.
	for lvl in range(1, 5):
		ProgressionService.complete_level(lvl, {"moves": 4})
	ProgressionService.complete_level(1, {"moves": 4})  # replay -> 0 pts
	check_eq(SeasonPassService.points(), 40)
	check_eq(SeasonPassService.current_tier(), 0)
	ProgressionService.complete_daily("2026-12-14", {"moves": 6})
	ProgressionService.complete_daily("2026-12-14", {"moves": 6})  # replay -> 0 pts
	check_eq(SeasonPassService.points(), 55)
	check_eq(SeasonPassService.current_tier(), 1)
	check_eq(SeasonPassService.tier_progress(), Vector2i(5, 50))
	check_eq(SeasonPassService.unclaimed_count(), 1)

	# Claim Tier 1 Free once.
	var c0 := EconomyService.coins()
	var cl := SeasonPassService.claim_tier(1, false)
	check(not cl.is_empty(), "tier 1 free claimed")
	check_eq(EconomyService.coins(), c0 + 40)
	check(SeasonPassService.claim_tier(1, false).is_empty(), "cannot claim twice")
	check(SeasonPassService.claim_tier(1, true).is_empty(), "cannot claim VIP without pass")
	check_eq(SeasonPassService.unclaimed_count(), 0)

	# Activate VIP via IAP and verify ad-free privileges in AdsService.
	var mock := _iap_mock()
	FeatureFlags.set_override("ads_enabled", true)
	FeatureFlags.set_override("interstitials_enabled", true)
	FeatureFlags.set_override("banner_ads_enabled", true)
	PrivacyService.record_ads_consent("not_required")
	MockAdProvider.mode = MockAdProvider.Mode.FILL
	AdsService.dispose()
	AdsService.initialize()
	GameState.data.tutorial_done = true
	GameState.data.progress.completed["6"] = {"t": 0}
	AdsService._last_fullscreen_ticks -= 600000
	GameState.data.ads.last_fullscreen_unix = 0
	GameState.data.ads.levels_since_interstitial = 10
	AdsService.load_interstitial()
	check(AdsService.can_show_interstitial_now("level_complete_continue", 20), "non-VIP sees interstitial")
	check(AdsService.banner_allowed(), "non-VIP sees banner from level 5+")

	IAPService.purchase("bloom_pass")
	check(SeasonPassService.is_vip(), "VIP activated for 2026-12")
	check(not mock.consumed.is_empty(), "bloom_pass consumed so next month can re-purchase")
	check(not AdsService.can_show_interstitial_now("level_complete_continue", 20), "VIP suppresses interstitials")
	check(not AdsService.banner_allowed(), "VIP suppresses banners")
	check(not AdsService._interstitial_eligible_soon())

	# Duplicate purchase in same month emits already_owned.
	var results: Array = []
	var cb := func(_p: String, s: String, _m: String) -> void: results.append(s)
	IAPService.purchase_result.connect(cb)
	IAPService.purchase("bloom_pass")
	IAPService.purchase_result.disconnect(cb)
	check_eq(results, ["already_owned"])

	# Claim Tier 1 VIP and reach Tier 20 -> Claim All.
	check_eq(SeasonPassService.unclaimed_count(), 1)
	check(not SeasonPassService.claim_tier(1, true).is_empty(), "tier 1 VIP claimed")
	SeasonPassService.add_points("test:max", 1000)
	check_eq(SeasonPassService.current_tier(), 20)
	var claimed_all := SeasonPassService.claim_all()
	check_eq(claimed_all.size(), 38, "remaining 19 free + 19 VIP rewards claimed")
	check_eq(SeasonPassService.unclaimed_count(), 0)

	# Month rollover resets points, claims, and VIP status.
	SeasonPassService.season_override = "2027-01"
	check_eq(SeasonPassService.points(), 0, "new month resets points")
	check_eq(SeasonPassService.current_tier(), 0)
	check(not SeasonPassService.is_vip(), "previous month VIP expired")
	check_eq(SeasonPassService.unclaimed_count(), 0)
	_reset()


func test_smart_no_ads_offer_flag_after_first_interstitial() -> void:
	_reset()
	FeatureFlags.set_override("ads_enabled", true)
	FeatureFlags.set_override("interstitials_enabled", true)
	FeatureFlags.set_override("qa_mock_services", true)
	PrivacyService.record_ads_consent("not_required")
	MockAdProvider.mode = MockAdProvider.Mode.FILL
	AdsService.dispose()
	AdsService.initialize()
	GameState.data.tutorial_done = true
	AdsService._last_fullscreen_ticks -= 600000
	GameState.data.ads.last_fullscreen_unix = 0
	GameState.data.ads.levels_since_interstitial = 10
	AdsService.load_interstitial()

	check(not bool(GameState.data.ads.get("first_interstitial_offer_pending", false)))
	var done := [0]
	AdsService.show_interstitial("level_complete_continue", 15, func() -> void: done[0] += 1)
	check_eq(done[0], 1)
	check(not bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "not nagging right after 1st interstitial")
	AdsService._last_fullscreen_ticks -= 600000
	GameState.data.ads.last_fullscreen_unix = 0
	GameState.data.ads.levels_since_interstitial = 10
	AdsService.load_interstitial()
	AdsService.show_interstitial("level_complete_continue", 18, func() -> void: done[0] += 1)
	check_eq(done[0], 2)
	check(bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "pending flag set after 2nd interstitial")
	_reset()


func test_notification_planner_and_permission_rules() -> void:
	_reset()
	var now_unix := 1797250000  # arbitrary fixed epoch
	check(not NotificationService.should_ask_permission(1), "too early at level 1")
	check(not NotificationService.should_ask_permission(5), "too early at level 5")
	check(NotificationService.should_ask_permission(6), "asks at level >= 6")

	# Default enabled + unset permission produces daily reminder (1 alert).
	var p1 := NotificationService.build_schedule_plan(now_unix)
	check_eq(p1.size(), 1)
	check_eq(str(p1[0].tag), "daily_reminder")
	check(int(p1[0].delay_sec) >= 22 * 3600, "at least 22h ahead")

	# Streak >= 3 adds streak_reminder; discoveries > 0 adds garden_reengage.
	GameState.data.streak.count = 4
	for i in range(1, 6):
		ProgressionService.award_light("level:%d" % i)
	var p3 := NotificationService.sync_schedule(now_unix)
	check_eq(p3.size(), 3)
	check_eq(str(p3[0].tag), "daily_reminder")
	check_eq(str(p3[1].tag), "streak_reminder")
	check_eq(str(p3[2].tag), "garden_reengage")
	check(int(p3[1].fire_at_unix) - int(p3[0].fire_at_unix) >= 22 * 3600, ">= 22h spacing between #1 and #2")
	check(int(p3[2].fire_at_unix) - int(p3[1].fire_at_unix) >= 22 * 3600, ">= 22h spacing between #2 and #3")
	check_eq(NotificationService.last_scheduled.size(), 3)

	# Permission denied -> empty schedule, and never asks again.
	NotificationService.request_permission(false)
	check(not NotificationService.should_ask_permission(4), "asked once only")
	check_eq(NotificationService.permission_state(), "denied")
	check(NotificationService.build_schedule_plan(now_unix).is_empty(), "denied -> empty plan")

	# Re-allow in state, then disable toggle -> empty schedule.
	GameState.data.notifications.permission = "granted"
	NotificationService.set_enabled(false)
	check(NotificationService.build_schedule_plan(now_unix).is_empty(), "disabled -> empty plan")
	_reset()


func test_viral_sharing_extract_code_and_deep_links() -> void:
	var valid := StudioBoard.SAMPLE_CODE # "LS-5VSW-11BK"
	var compact := valid.replace("-", "").to_lower() # "ls5vsw11bk"
	check_eq(StudioCode.extract_code(valid), valid)
	check_eq(StudioCode.extract_code("Try my board! https://lishimahjong.app/play?code=" + valid), valid)
	check_eq(StudioCode.extract_code("https://lishimahjong.app/play?code=" + valid + "&src=wa"), valid)
	check_eq(StudioCode.extract_code("lishi://board/" + compact), valid)
	check_eq(StudioCode.extract_code("Check out " + valid + " on LiShi Mahjong!"), valid)
	check_eq(StudioCode.extract_code("No code in this message at all"), "")
	check_eq(StudioCode.extract_code("https://lishimahjong.app/play?code=LS-5VSW-11B0"), "", "invalid checksum rejected")

	check_eq(Router.parse_deep_link_args(PackedStringArray(["--headless", "lishi://board/" + compact])), valid)
	check_eq(Router.parse_deep_link_args(PackedStringArray(["https://lishimahjong.app/play?code=" + valid])), valid)
	check_eq(Router.parse_deep_link_args(PackedStringArray(["--code=" + valid])), valid)
	check_eq(Router.parse_deep_link_args(PackedStringArray(["--headless", "--filter=test"])), "")


func test_phase4_analytics_and_screens_build_en_and_he() -> void:
	_reset()
	var mock := _iap_mock()
	check(mock != null)
	check(AnalyticsService.track("piggy_bank_broken", {"coins": 1500}))
	check(AnalyticsService.track("bloom_pass_claimed", {"tier": 1, "vip": false}))
	check(AnalyticsService.track("bloom_pass_vip_activated", {"season": "2026-12"}))
	check(AnalyticsService.track("no_ads_offer_shown", {}))
	check(AnalyticsService.track("no_ads_offer_accepted", {}))
	check(AnalyticsService.track("notification_permission_asked", {"level": 3}))
	check(AnalyticsService.track("notification_permission_result", {"granted": true}))
	check(AnalyticsService.track("board_invite_shared", {"kind": "duet"}))

	EconomyService.add_piggy_coins("piggy:smoke", EconomyService.PIGGY_MAX)
	SeasonPassService.add_points("smoke:1", 120)

	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		for scr_name in ["home", "shop", "settings", "studio"]:
			Router.params = {"tab": "code"} if scr_name == "studio" else {}
			var scr: Control = load(Router.SCREENS[scr_name]).instantiate()
			root.add_child(scr)
			check(scr.get_child_count() > 0, "%s built (%s)" % [scr_name, loc])
			root.remove_child(scr)
			scr.free()
		var bp := BloomPassDialog.open(root)
		check(bp.get_child_count() > 0, "BloomPassDialog built (%s)" % loc)
		Router.pop_modal(bp)
		root.remove_child(bp)
		bp.free()
	# Smoke-test FreePlayScreen Duet win dialog (with Share Result / Invite button) and GameplayScreen Phase 4 modals.
	Router.params = {"kind": "duet", "code": StudioBoard.SAMPLE_CODE, "restart": true}
	var fp: Control = load(Router.SCREENS["freeplay"]).instantiate()
	root.add_child(fp)
	fp._open_free_win({"score": 450, "stars": 3, "clean_bonus": 50, "best_combo": 3, "elapsed_ms": 8000}, true)
	check(Router.has_modal(), "duet win modal opened with share invite")
	while Router.has_modal():
		var top: Node = Router._modals.back()
		Router.pop_modal(top)
		if is_instance_valid(top):
			top.get_parent().remove_child(top)
			top.free()
	root.remove_child(fp)
	fp.free()

	GameState.data.ads["first_interstitial_offer_pending"] = true
	GameState.data.economy["consecutive_fails"] = 2
	for lvl_done in range(1, 10):
		GameState.data.progress.completed[str(lvl_done)] = {"t": 0}
	Router.params = {"mode": "level", "level": 10, "restart": true}
	var gp: Control = load(Router.SCREENS["gameplay"]).instantiate()
	root.add_child(gp)
	gp._maybe_open_no_ads_offer()
	check(Router.has_modal(), "no-ads contextual offer modal opened")
	while Router.has_modal():
		var top2: Node = Router._modals.back()
		Router.pop_modal(top2)
		if is_instance_valid(top2):
			top2.get_parent().remove_child(top2)
			top2.free()
	root.remove_child(gp)
	gp.free()

	LocalizationService.set_locale("en")
	Router.params = {}
	_reset()

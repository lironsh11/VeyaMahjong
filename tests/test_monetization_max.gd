extends TestCase
## Stage 3: Remove Ads & Starter Bundle Merchandising, Cross-Promotion Engine & UI smoke tests.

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
	CrossPromoService.reload_config()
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


func _setup_interstitial_ads() -> void:
	FeatureFlags.set_override("ads_enabled", true)
	FeatureFlags.set_override("interstitials_enabled", true)
	FeatureFlags.set_override("qa_mock_services", true)
	PrivacyService.record_ads_consent("not_required")
	MockAdProvider.mode = MockAdProvider.Mode.FILL
	AdsService.dispose()
	AdsService.initialize()
	GameState.data.tutorial_done = true


func _fire_interstitial(level_id: int = 15) -> void:
	AdsService._last_fullscreen_ticks -= 600000
	GameState.data.ads.last_fullscreen_unix = 0
	GameState.data.ads.levels_since_interstitial = 10
	AdsService.load_interstitial()
	var done := [0]
	AdsService.show_interstitial("level_complete_continue", level_id, func() -> void: done[0] += 1)
	check_eq(done[0], 1, "interstitial closed callback ran")


func test_starter_bundle_min_level_and_recurring_no_ads_schedule() -> void:
	_reset()
	check_eq(EconomyService.starter_bundle_min_level(), 2, "starter bundle min level lowered to 2")
	_setup_interstitial_ads()

	# Interstitial #1 -> calm: does NOT immediately nag with an IAP popup
	_fire_interstitial()
	check_eq(int(GameState.data.ads.get("interstitials_lifetime", 0)), 1)
	check(not bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "no nag on 1st interstitial")

	# Interstitial #2 -> sets pending offer flag
	_fire_interstitial()
	check_eq(int(GameState.data.ads.get("interstitials_lifetime", 0)), 2)
	check(bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "pending after 2nd interstitial")

	# Simulate offer shown today -> cleared
	GameState.data.ads["first_interstitial_offer_pending"] = false
	GameState.data.ads["no_ads_offer_shown"] = true
	GameState.data.ads["no_ads_offer_last_day"] = AdsService._today()

	# Interstitial #3 -> not pending
	_fire_interstitial()
	check_eq(int(GameState.data.ads.get("interstitials_lifetime", 0)), 3)
	check(not bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "not pending on #3")

	# Roll to another day and simulate #6 and #12 triggering
	GameState.data.ads["interstitials_lifetime"] = 5
	GameState.data.ads["no_ads_offer_last_day"] = "2020-01-01"
	_fire_interstitial()
	check_eq(int(GameState.data.ads.get("interstitials_lifetime", 0)), 6)
	check(bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "re-offered on #6 on a new day")

	GameState.data.ads["first_interstitial_offer_pending"] = false
	GameState.data.ads["no_ads_offer_last_day"] = "2020-01-01"
	GameState.data.ads["interstitials_lifetime"] = 11
	_fire_interstitial()
	check_eq(int(GameState.data.ads.get("interstitials_lifetime", 0)), 12)
	check(bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "re-offered on #12 on a new day")

	# Remove Ads suppresses offer flag
	var mock := _iap_mock()
	check(mock != null)
	IAPService.purchase("remove_ads")
	GameState.data.ads["first_interstitial_offer_pending"] = false
	GameState.data.ads["no_ads_offer_last_day"] = "2020-01-01"
	GameState.data.ads["interstitials_lifetime"] = 17
	AdsService._finish_interstitial(AdsService._close_serial)  # no-op check
	check(not bool(GameState.data.ads.get("first_interstitial_offer_pending", false)), "suppressed when remove_ads owned")
	_reset()


func test_no_ads_dialog_en_he_and_starter_bundle_purchase() -> void:
	_reset()
	var mock := _iap_mock()
	check(mock != null)
	var root: Window = (Engine.get_main_loop() as SceneTree).root

	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		var dlg := NoAdsDialog.open(root, "test")
		check(dlg.get_child_count() > 0, "NoAdsDialog built (%s)" % loc)
		var labels := dlg.find_children("*", "Label", true, false)
		var found_best := false
		var found_single := false
		for l in labels:
			var txt := (l as Label).text
			if txt == LocalizationService.t("best_value_badge"):
				found_best = true
			if txt == LocalizationService.t("product_remove_ads"):
				found_single = true
		check(found_best, "starter bundle best value badge shown (%s)" % loc)
		check(found_single, "remove_ads option shown (%s)" % loc)
		Router.pop_modal(dlg)
		root.remove_child(dlg)
		dlg.free()

	# Purchasing starter_bundle grants remove_ads + coins + boosters
	LocalizationService.set_locale("en")
	var c0 := EconomyService.coins()
	var h0 := EconomyService.count("hint")
	var s0 := EconomyService.count("shuffle")
	var u0 := EconomyService.count("undo")
	IAPService.purchase("starter_bundle")
	check(IAPService.has_entitlement("remove_ads"), "starter_bundle grants remove_ads")
	check_eq(EconomyService.coins(), c0 + 1500)
	check_eq(EconomyService.count("hint"), h0 + 5)
	check_eq(EconomyService.count("shuffle"), s0 + 5)
	check_eq(EconomyService.count("undo"), u0 + 10)
	_reset()


func test_cross_promo_service_rewards_urls_and_rotation() -> void:
	_reset()
	check(CrossPromoService.enabled(), "cross promo enabled")
	var apps := CrossPromoService.apps()
	check_eq(apps.size(), 3, "3 approved sister games loaded")
	check_eq(CrossPromoService.unvisited_reward_count(), 3)
	check_eq(str(CrossPromoService.app_by_id("garden_guardians").get("android_package", "")), "com.gardenguardians", "garden_guardians uses exact Play package id")
	check(CrossPromoService.app_by_id("lishi_block").is_empty(), "lishi_block removed")
	check(CrossPromoService.app_by_id("lishi_jigsaw").is_empty(), "lishi_jigsaw removed")

	var first: Dictionary = apps[0]
	var url := CrossPromoService.store_url(first, "shop")
	check(url.contains("utm_source=lishi_mahjong"), "store_url includes utm_source")
	check(url.contains("utm_campaign=shop") or url.contains("ct=lishi_mahjong_shop"), "store_url includes campaign")

	# Visit each app once (without opening OS browser)
	var total_bonus := 0
	for a in apps:
		var aid := str(a.get("id", ""))
		var expected := int(a.get("reward_coins", 0))
		var c_before := EconomyService.coins()
		var granted := CrossPromoService.visit_app(aid, "test", false)
		check_eq(granted, expected, "first visit grants %d coins for %s" % [expected, aid])
		check_eq(EconomyService.coins(), c_before + expected)
		check(CrossPromoService.is_visited(aid))
		total_bonus += expected

		# Second visit is idempotent (0 coins)
		var second := CrossPromoService.visit_app(aid, "test", false)
		check_eq(second, 0, "repeat visit does not double-grant for %s" % aid)
		check_eq(EconomyService.coins(), c_before + expected)

	check_eq(CrossPromoService.unvisited_reward_count(), 0)
	check(total_bonus == 300, "total cross-promo coins = 300")

	# Deterministic rotation across days once all visited
	var picked := {}
	for d in range(1, 4):
		var app := CrossPromoService.featured_house_app("2026-12-0%d" % d)
		check(not app.is_empty())
		picked[str(app.get("id", ""))] = true
	check_eq(picked.size(), 3, "rotates across all 3 apps over 3 consecutive days")

	# House impression tracking
	CrossPromoService.record_house_impression("garden_guardians", "daily")
	check_eq(int(GameState.data.cross_promo.get("house_impressions", 0)), 1)
	check(AnalyticsService.track("cross_promo_clicked", {"app": "garden_guardians", "placement": "shop", "rewarded": true}))
	check(AnalyticsService.track("cross_promo_impression", {"app": "garden_guardians", "placement": "daily"}))
	_reset()


func test_stage3_screens_and_more_games_dialog_en_and_he() -> void:
	_reset()
	var mock := _iap_mock()
	check(mock != null)
	var root: Window = (Engine.get_main_loop() as SceneTree).root

	# Before level 5, Home hides no_ads_btn so new players get a serene start.
	var home0: Control = load(Router.SCREENS["home"]).instantiate()
	root.add_child(home0)
	check(home0.find_child("no_ads_btn", true, false) == null, "Home top-bar No Ads pill hidden before level 5")
	root.remove_child(home0)
	home0.free()

	for lvl_done in range(1, 6):
		GameState.data.progress.completed[str(lvl_done)] = {"t": 0}

	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		var mg := MoreGamesDialog.open(root, "test")
		check(mg.get_child_count() > 0, "MoreGamesDialog built (%s)" % loc)
		Router.pop_modal(mg)
		root.remove_child(mg)
		mg.free()

		for scr_name in ["home", "shop", "daily", "settings"]:
			Router.params = {"from": "test"} if scr_name == "shop" else {}
			var scr: Control = load(Router.SCREENS[scr_name]).instantiate()
			root.add_child(scr)
			check(scr.get_child_count() > 0, "%s built (%s)" % [scr_name, loc])
			if scr_name == "home":
				check(scr.find_child("no_ads_btn", true, false) != null, "Home top-bar No Ads pill shown from level 5+ (%s)" % loc)
			root.remove_child(scr)
			scr.free()

	# Once remove_ads is owned, Home hides no_ads_btn
	LocalizationService.set_locale("en")
	IAPService.purchase("remove_ads")
	var home: Control = load(Router.SCREENS["home"]).instantiate()
	root.add_child(home)
	check(home.find_child("no_ads_btn", true, false) == null, "Home top-bar No Ads pill hidden after remove_ads")
	root.remove_child(home)
	home.free()

	Router.params = {}
	_reset()


func test_touch_scroll_dialogs_and_studio_board_preview() -> void:
	_reset()
	var root: Window = (Engine.get_main_loop() as SceneTree).root

	var mg := MoreGamesDialog.open(root, "test")
	var mg_scrolls := mg.find_children("*", "ScrollContainer", true, false)
	check(not mg_scrolls.is_empty(), "MoreGamesDialog has ScrollContainer")
	for sc in mg_scrolls:
		check(sc is TouchScroll, "MoreGamesDialog ScrollContainer is TouchScroll")
		check_eq((sc as TouchScroll).scroll_deadzone, 10, "TouchScroll deadzone is 10")
		for card in sc.get_child(0).get_children():
			if card is Control:
				check_eq((card as Control).mouse_filter, Control.MOUSE_FILTER_PASS, "MoreGamesDialog card passes touch drag")
		for pc in sc.find_children("*", "PanelContainer", true, false):
			check((pc as Control).mouse_filter != Control.MOUSE_FILTER_STOP, "MoreGamesDialog panel does not stop touch drag")
		for btn in sc.find_children("*", "BaseButton", true, false):
			check_eq((btn as Control).mouse_filter, Control.MOUSE_FILTER_PASS, "MoreGamesDialog button passes touch drag")
	Router.pop_modal(mg)
	root.remove_child(mg)
	mg.free()

	var dr := DailyRewardsDialog.open(root)
	var dr_scrolls := dr.find_children("*", "ScrollContainer", true, false)
	check(not dr_scrolls.is_empty(), "DailyRewardsDialog has ScrollContainer")
	for sc in dr_scrolls:
		check(sc is TouchScroll, "DailyRewardsDialog ScrollContainer is TouchScroll")
	Router.pop_modal(dr)
	root.remove_child(dr)
	dr.free()

	var bp := BloomPassDialog.open(root)
	var bp_scrolls := bp.find_children("*", "ScrollContainer", true, false)
	check(not bp_scrolls.is_empty(), "BloomPassDialog has ScrollContainer")
	for sc in bp_scrolls:
		check(sc is TouchScroll, "BloomPassDialog ScrollContainer is TouchScroll")
	Router.pop_modal(bp)
	root.remove_child(bp)
	bp.free()

	Router.params = {"tab": "create"}
	var studio: Control = load(Router.SCREENS["studio"]).instantiate()
	root.add_child(studio)
	var boards := studio.find_children("*", "BoardView", true, false)
	check(not boards.is_empty(), "StudioScreen Create tab has BoardView preview")
	for b in boards:
		check_eq((b as BoardView).mouse_filter, Control.MOUSE_FILTER_IGNORE, "StudioScreen BoardView preview ignores mouse")
	root.remove_child(studio)
	studio.free()

	Router.params = {}
	_reset()

extends TestCase
## Phase 3 Retention & Meta-Game Engines:
## 7-Day Login Calendar, Lucky Blossom Spin, Star Chest, Garden Harvest,
## Blossom Postcard Album, Weekend Rush, and UI smoke tests.

func _reset() -> void:
	FeatureFlags.clear_overrides()
	SaveService.save_dir = "user://test_run"
	SaveService.delete_all()
	GameState.data = GameState.defaults()
	DailyService.today_override = ""
	RetentionService.today_override = ""
	EconomyService.reload_config()
	EconomyService._apply_start_grants()
	RetentionService.reload_config()
	AnalyticsService.clear_local()


func test_album_config_and_assets() -> void:
	_reset()
	var sets := RetentionService.album_sets()
	check_eq(sets.size(), 6, "6 album sets for 6 worlds")
	var seen_ids := {}
	for s in sets:
		var cards: Array = s.get("cards", [])
		check_eq(cards.size(), 6, "world %s has 6 cards" % s.get("world", ""))
		for c in cards:
			var cid := str(c.get("id", ""))
			check(cid != "" and not seen_ids.has(cid), "unique card id %s" % cid)
			seen_ids[cid] = true
			var d := RetentionService.card_discovery(cid)
			check(not d.is_empty(), "card %s maps to a bloom discovery" % cid)
			if not d.is_empty():
				check(ContentService.discovery_texture(d, false) != null, "card %s texture resolves" % cid)
	check_eq(seen_ids.size(), 36, "36 total cards")
	var reward := RetentionService.album_set_reward()
	check_eq(int(reward.get("coins", 0)), 500)
	check_eq(int(reward.get("hint", 0)), 2)
	check_eq(int(reward.get("shuffle", 0)), 2)


func test_login_calendar_progression_wrap_and_rollback() -> void:
	_reset()
	# Verify Day 7 reward value exceeds Days 1-4 combined (both coins and total coin-equivalent value).
	var days_1_4_coins := 0
	var days_1_4_value := 0
	for i in 4:
		var rw := RetentionService.login_reward_for(i)
		days_1_4_coins += int(rw.get("coins", 0))
		days_1_4_value += int(rw.get("coins", 0))
		for k in ["hint", "shuffle", "undo", "extra_slot"]:
			if rw.has(k):
				days_1_4_value += int(rw[k]) * EconomyService.price(k, 1)
	var day7 := RetentionService.login_reward_for(6)
	var day7_value := int(day7.get("coins", 0))
	for k in ["hint", "shuffle", "undo", "extra_slot"]:
		if day7.has(k):
			day7_value += int(day7[k]) * EconomyService.price(k, 1)
	check(int(day7.get("coins", 0)) > days_1_4_coins, "Day 7 coins (%d) > Days 1-4 coins (%d)" % [int(day7.get("coins", 0)), days_1_4_coins])
	check(day7_value > days_1_4_value, "Day 7 total value (%d) > Days 1-4 combined (%d)" % [day7_value, days_1_4_value])

	# Claim Days 1..7 sequentially across 7 dates.
	var c0 := EconomyService.coins()
	var u0 := EconomyService.count("undo")
	var h0 := EconomyService.count("hint")
	var s0 := EconomyService.count("shuffle")
	var e0 := EconomyService.count("extra_slot")
	for d in 7:
		RetentionService.today_override = "2099-02-0%d" % (d + 1)
		check(RetentionService.can_claim_login(), "can claim day %d" % (d + 1))
		check_eq(RetentionService.login_day(), d)
		var res := RetentionService.claim_login()
		check(not res.is_empty(), "day %d claimed" % (d + 1))
		check(not RetentionService.can_claim_login(), "cannot claim twice same day")
		check(RetentionService.claim_login().is_empty(), "second claim returns empty")
	check_eq(RetentionService.login_day(), 0, "wraps back to day 0 after day 7")
	check_eq(RetentionService.login_cycle(), 1, "cycle increments after day 7")
	check_eq(EconomyService.coins(), c0 + 100 + 250 + 500)
	check_eq(EconomyService.count("undo"), u0 + 2)
	check_eq(EconomyService.count("hint"), h0 + 3)
	check_eq(EconomyService.count("shuffle"), s0 + 3)
	check_eq(EconomyService.count("extra_slot"), e0 + 3)

	# Clock rollback cannot re-enable claim.
	RetentionService.today_override = "2099-02-02"
	check(not RetentionService.can_claim_login(), "clock rollback blocked by cap_day")
	check(RetentionService.claim_login().is_empty())

	# Next day (cycle 1, day 0) works cleanly.
	RetentionService.today_override = "2099-02-08"
	check(RetentionService.can_claim_login())
	check(not RetentionService.claim_login().is_empty())
	check_eq(RetentionService.login_day(), 1)


func test_lucky_spin_free_ads_and_full_album_fallback() -> void:
	_reset()
	RetentionService.today_override = "2099-01-10"
	check(RetentionService.can_free_spin())
	check_eq(RetentionService.ad_spins_left(), 3)

	var free_res := RetentionService.spin(true, "", 0)
	check_eq(str(free_res.get("id", "")), "coins_60")
	check(not RetentionService.can_free_spin(), "free spin used")
	check(RetentionService.spin(true).is_empty(), "second free spin blocked")

	for i in 3:
		check_eq(RetentionService.ad_spins_left(), 3 - i)
		var r := RetentionService.spin(false, "ad:lucky_spin:%d" % (i + 1), 2)
		check_eq(str(r.get("id", "")), "coins_120")
	check_eq(RetentionService.ad_spins_left(), 0)
	check(RetentionService.spin(false).is_empty(), "ad spin daily cap enforced")

	# Clock rollback keeps spin exhausted.
	RetentionService.today_override = "2099-01-09"
	check(not RetentionService.can_free_spin())
	check_eq(RetentionService.ad_spins_left(), 0)

	# Next day resets free & ad spins; album_card falls back to 100 coins when album full.
	RetentionService.today_override = "2099-01-11"
	check(RetentionService.can_free_spin())
	check_eq(RetentionService.ad_spins_left(), 3)
	var card_res := RetentionService.spin(true, "", 5)
	check(str(card_res.get("card", "")) != "", "album card granted on spin")
	for s in RetentionService.album_sets():
		for c in s.get("cards", []):
			RetentionService.grant_card(str(c.get("id", "")), "test")
	check_eq(RetentionService.owned_cards().size(), 36)
	var c_before := EconomyService.coins()
	var fb := RetentionService.spin(false, "ad:lucky_spin:full", 5)
	check_eq(str(fb.get("card", "")), "")
	check_eq(int(fb.get("fallback_coins", 0)), 100)
	check_eq(EconomyService.coins(), c_before + 100, "full album grants 100 fallback coins")


func test_star_chest_and_double_idempotency() -> void:
	_reset()
	check_eq(RetentionService.total_stars(), 0)
	check_eq(RetentionService.star_chests_available(), 0)
	check(RetentionService.open_star_chest().is_empty())

	for id in range(1, 8):
		GameState.data.progress.completed[str(id)] = {"t": 0, "stars": 3}
	check_eq(RetentionService.total_stars(), 21)
	check_eq(RetentionService.star_chests_available(), 1)
	check_eq(RetentionService.star_chest_progress(), Vector2i(20, 20))

	var c0 := EconomyService.coins()
	var chest := RetentionService.open_star_chest()
	check_eq(int(chest.get("chest_num", 0)), 1)
	check_eq(int(chest.get("coins", 0)), 150)
	check_eq(str(chest.get("booster", "")), "hint")
	check(str(chest.get("card", "")) != "")
	check_eq(EconomyService.coins(), c0 + 150)
	check_eq(RetentionService.star_chests_available(), 0)
	check_eq(RetentionService.star_chest_progress(), Vector2i(1, 20))
	check(RetentionService.open_star_chest().is_empty(), "cannot open same chest twice")

	# Double coins idempotency.
	check(RetentionService.double_star_chest_coins(1, "star_chest_double:1", 150))
	check_eq(EconomyService.coins(), c0 + 300)
	check(not RetentionService.double_star_chest_coins(1, "star_chest_double:1", 150), "same chest double refused")


func test_garden_harvest_proportional_and_daily_idempotent() -> void:
	_reset()
	RetentionService.today_override = "2099-03-14"
	check_eq(RetentionService.harvest_amount(), 0)
	check(not RetentionService.can_claim_harvest())
	check_eq(RetentionService.claim_harvest(), 0)

	# 10 Lights -> 2 discoveries -> 2 * 3 = 6 coins/day.
	for i in range(1, 11):
		ProgressionService.award_light("level:%d" % i)
	check_eq(ProgressionService.discoveries_unlocked_count(), 2)
	check_eq(RetentionService.harvest_amount(), 6)
	check(RetentionService.can_claim_harvest())

	var c0 := EconomyService.coins()
	check_eq(RetentionService.claim_harvest(), 6)
	check_eq(EconomyService.coins(), c0 + 6)
	check(not RetentionService.can_claim_harvest())
	check_eq(RetentionService.claim_harvest(), 0, "cannot harvest twice same day")

	RetentionService.today_override = "2099-03-12"
	check_eq(RetentionService.claim_harvest(), 0, "clock rollback refused")

	RetentionService.today_override = "2099-03-15"
	check(RetentionService.can_claim_harvest())
	check_eq(RetentionService.claim_harvest(), 6)


func test_album_set_completion_and_progression_hooks() -> void:
	_reset()
	RetentionService.today_override = "2026-12-14" # Monday (no weekend bonus)
	# Daily completion awards 1 album card once.
	var d1 := ProgressionService.complete_daily("2026-12-14", {"moves": 10})
	check(str(d1.get("album_card", "")) != "", "daily first clear grants album card")
	var d2 := ProgressionService.complete_daily("2026-12-14", {"moves": 10})
	check_eq(str(d2.get("album_card", "")), "", "daily replay grants no card")

	# World end level (100) awards 1 album card once.
	var l1 := ProgressionService.complete_level(100, {"moves": 10})
	check(str(l1.get("album_card", "")) != "", "world end grants album card")
	var l2 := ProgressionService.complete_level(100, {"moves": 10})
	check_eq(str(l2.get("album_card", "")), "", "world end replay grants no card")

	# Complete aurora_garden set and claim set reward idempotently.
	for cid in RetentionService.set_card_ids("aurora_garden"):
		RetentionService.grant_card(cid, "test")
	check(RetentionService.is_set_complete("aurora_garden"))
	check(not RetentionService.is_set_claimed("aurora_garden"))
	var c0 := EconomyService.coins()
	var h0 := EconomyService.count("hint")
	var s0 := EconomyService.count("shuffle")
	check(RetentionService.claim_set_reward("aurora_garden"))
	check(RetentionService.is_set_claimed("aurora_garden"))
	check_eq(EconomyService.coins(), c0 + 500)
	check_eq(EconomyService.count("hint"), h0 + 2)
	check_eq(EconomyService.count("shuffle"), s0 + 2)
	check(not RetentionService.claim_set_reward("aurora_garden"), "set reward cannot be claimed twice")


func test_weekend_rush_calendar_and_bonus_idempotency() -> void:
	_reset()
	# 2026-12-14 is Monday; 18=Fri, 19=Sat, 20=Sun.
	check(not RetentionService.is_weekend_rush("2026-12-14"), "Monday off")
	check(not RetentionService.is_weekend_rush("2026-12-15"), "Tuesday off")
	check(not RetentionService.is_weekend_rush("2026-12-16"), "Wednesday off")
	check(not RetentionService.is_weekend_rush("2026-12-17"), "Thursday off")
	check(RetentionService.is_weekend_rush("2026-12-18"), "Friday on")
	check(RetentionService.is_weekend_rush("2026-12-19"), "Saturday on")
	check(RetentionService.is_weekend_rush("2026-12-20"), "Sunday on")

	RetentionService.today_override = "2026-12-14"
	var mon := ProgressionService.complete_level(1, {"moves": 5})
	check_eq(int(mon.get("weekend_bonus", 0)), 0, "no weekend bonus on Monday")

	RetentionService.today_override = "2026-12-18"
	var c0 := EconomyService.coins()
	var fri := ProgressionService.complete_level(2, {"moves": 5})
	var base := EconomyService.level_reward(2)
	var extra := ceili(float(base) * 0.5)
	check_eq(int(fri.get("weekend_bonus", 0)), extra, "Friday +50% bonus")
	check_eq(EconomyService.coins(), c0 + base + extra)

	var fri_replay := ProgressionService.complete_level(2, {"moves": 5})
	check_eq(int(fri_replay.get("weekend_bonus", 0)), 0, "replay cannot farm weekend bonus")
	check_eq(EconomyService.coins(), c0 + base + extra)


func test_phase3_analytics_events() -> void:
	_reset()
	check(AnalyticsService.track("daily_login_claimed", {"day": 1, "cycle": 0}))
	check(AnalyticsService.track("lucky_spin_used", {"free": true, "reward": "coins_60"}))
	check(AnalyticsService.track("star_chest_opened", {"chest": 1, "doubled": false}))
	check(AnalyticsService.track("garden_harvest_claimed", {"coins": 6, "discoveries": 2}))
	check(AnalyticsService.track("album_card_earned", {"card": "ag_1", "source": "spin"}))
	check(AnalyticsService.track("album_set_claimed", {"world": "aurora_garden"}))


func test_phase3_screens_and_dialogs_build_en_and_he() -> void:
	_reset()
	RetentionService.today_override = "2026-12-19" # Saturday (Weekend Rush active)
	for i in range(1, 8):
		GameState.data.progress.completed[str(i)] = {"t": 0, "stars": 3}
		ProgressionService.award_light("level:%d" % i)
	RetentionService.grant_card("ag_1", "test")

	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		for scr_name in ["home", "worlds", "bloom", "collection"]:
			Router.params = {}
			var scr: Control = load(Router.SCREENS[scr_name]).instantiate()
			root.add_child(scr)
			check(scr.get_child_count() > 0, "%s built (%s)" % [scr_name, loc])
			root.remove_child(scr)
			scr.free()
		var dlg := DailyRewardsDialog.open(root)
		check(dlg.get_child_count() > 0, "DailyRewardsDialog built (%s)" % loc)
		Router.pop_modal(dlg)
		root.remove_child(dlg)
		dlg.free()
	var sc := StarChestDialog.open(root)
	check(sc != null and sc.get_child_count() > 0, "StarChestDialog opened")
	if sc != null:
		Router.pop_modal(sc)
		root.remove_child(sc)
		sc.free()
	# Also smoke-test GameplayScreen._open_win with weekend_bonus and album_card.
	Router.params = {"mode": "level", "level": 8, "restart": true}
	var gp: Control = load(Router.SCREENS["gameplay"]).instantiate()
	root.add_child(gp)
	gp._open_win({"first_time": true, "light_awarded": true, "lights": 1, "next_progress": Vector2i(1, 5),
		"discoveries": [], "themes": [], "backs": [], "coins": 20, "world_bonus": 0, "harmony_bonus": 0,
		"golden_bonus": 0, "weekend_bonus": 10, "album_card": "ag_1"},
		{"score": 200, "stars": 3, "clean_bonus": 50, "best_combo": 2, "elapsed_ms": 5000})
	check(Router.has_modal(), "win modal opened with weekend_bonus and album_card")
	while Router.has_modal():
		var top: Node = Router._modals.back()
		Router.pop_modal(top)
		if is_instance_valid(top):
			top.get_parent().remove_child(top)
			top.free()
	root.remove_child(gp)
	gp.free()
	LocalizationService.set_locale("en")
	Router.params = {}
	_reset()


func test_daily_play_streak_milestones_repair_and_expiry() -> void:
	_reset()
	RetentionService.today_override = "2099-04-01"
	check_eq(RetentionService.daily_play_streak(), 0)
	# Consecutive days via complete_level / complete_daily / record_daily_play.
	ProgressionService.complete_level(1, {"moves": 4})
	check_eq(RetentionService.daily_play_streak(), 1)
	check_eq(RetentionService.record_daily_play(), 1, "same day does not double-increment")
	RetentionService.today_override = "2099-04-02"
	ProgressionService.complete_daily("2099-04-02", {"moves": 6})
	check_eq(RetentionService.daily_play_streak(), 2)
	RetentionService.today_override = "2099-04-03"
	check_eq(RetentionService.record_daily_play(), 3)
	check_eq(RetentionService.daily_play_streak_best(), 3)

	# Day 3 milestone is claimable and idempotent.
	check(RetentionService.can_claim_daily_streak_milestone(3))
	check(not RetentionService.can_claim_daily_streak_milestone(7))
	var c0 := EconomyService.coins()
	var h0 := EconomyService.count("hint")
	var m3 := RetentionService.claim_daily_streak_milestone(3)
	check_eq(int(m3.get("coins", 0)), 150)
	check_eq(EconomyService.coins(), c0 + 150)
	check_eq(EconomyService.count("hint"), h0 + 1)
	check(not RetentionService.can_claim_daily_streak_milestone(3), "cannot claim milestone twice")
	check(RetentionService.claim_daily_streak_milestone(3).is_empty())

	# Skip 1 day (04-04 missed, arrive on 04-05) -> 1-day repair window opens.
	RetentionService.today_override = "2099-04-05"
	check_eq(RetentionService.daily_play_streak(), 0)
	check(RetentionService.can_repair_daily_streak(), "1-day miss is repairable")
	check_eq(RetentionService.broken_daily_streak_count(), 3)
	check(RetentionService.repair_daily_streak("ad", "ad:rv_streak_save:1"))
	check(not RetentionService.can_repair_daily_streak(), "repair cleared")
	check_eq(RetentionService.daily_play_streak(), 3)
	# Playing on 04-05 now advances 3 -> 4.
	check_eq(RetentionService.record_daily_play(), 4)

	# Skip 1 day again (04-06 missed, arrive on 04-07) and repair via coins after playing 1 board today.
	RetentionService.today_override = "2099-04-07"
	check_eq(RetentionService.record_daily_play(), 1, "played today before repairing")
	check(RetentionService.can_repair_daily_streak(), "still repairable on the same day")
	check_eq(RetentionService.broken_daily_streak_count(), 4)
	GameState.data.economy.coins = 50
	check(not RetentionService.repair_daily_streak("coins"), "insufficient coins refused")
	GameState.data.economy.coins = 500
	check(RetentionService.repair_daily_streak("coins"))
	check_eq(EconomyService.coins(), 350, "spent 150 coins")
	check_eq(RetentionService.daily_play_streak(), 5, "4 broken + 1 played today = 5")

	# Reach Day 7 and claim Day 7 milestone.
	RetentionService.today_override = "2099-04-08"
	check_eq(RetentionService.record_daily_play(), 6)
	RetentionService.today_override = "2099-04-09"
	check_eq(RetentionService.record_daily_play(), 7)
	check(RetentionService.can_claim_daily_streak_milestone(7))
	var s0 := EconomyService.count("shuffle")
	var e0 := EconomyService.count("extra_slot")
	check(not RetentionService.claim_daily_streak_milestone(7).is_empty())
	check_eq(EconomyService.count("shuffle"), s0 + 1)
	check_eq(EconomyService.count("extra_slot"), e0 + 1)

	# Clock rollback safety.
	RetentionService.today_override = "2099-04-01"
	check_eq(RetentionService.daily_play_streak(), 7)
	check_eq(RetentionService.record_daily_play(), 7)

	# >2 day gap expires without repair.
	RetentionService.today_override = "2099-04-13"
	check_eq(RetentionService.daily_play_streak(), 0)
	check(not RetentionService.can_repair_daily_streak(), "gap > 2 days cannot be repaired")


func test_login_double_and_auto_popup() -> void:
	_reset()
	RetentionService.today_override = "2099-05-01"
	check(not RetentionService.should_auto_open_daily_rewards(), "gated below level 3")
	GameState.data.progress.completed["3"] = {"t": 0}
	check(RetentionService.should_auto_open_daily_rewards(), "opens at level 3+ when login ready")
	RetentionService.mark_daily_rewards_auto_opened()
	check(not RetentionService.should_auto_open_daily_rewards(), "at most once per day")

	check(not RetentionService.can_double_login_today(), "cannot double before claiming")
	var c0 := EconomyService.coins()
	var res := RetentionService.claim_login()
	check_eq(int(res.get("reward", {}).get("coins", 0)), 100)
	check(RetentionService.can_double_login_today(), "can double after claiming")
	var dbl := RetentionService.double_login_today("ad:rv_login_double:1")
	check_eq(int(dbl.get("coins", 0)), 100)
	check_eq(EconomyService.coins(), c0 + 200)
	check(not RetentionService.can_double_login_today(), "cannot double twice same day")
	check(RetentionService.double_login_today("ad:rv_login_double:2").is_empty())


func test_stage2_ui_builds_en_and_he() -> void:
	_reset()
	RetentionService.today_override = "2026-10-18"
	DailyService.today_override = "2026-10-18"
	GameState.data.progress.completed["3"] = {"t": 0, "stars": 3}
	GameState.data.retention["daily_streak"] = 3
	GameState.data.retention["daily_streak_last_day"] = "2026-10-18"
	GameState.data.retention["daily_streak_broken_count"] = 4
	GameState.data.retention["daily_streak_broken_day"] = "2026-10-18"
	for d in range(1, 6):
		GameState.data.daily.completed["2026-10-%02d" % d] = {"t": 0}

	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		for selected_date in ["2026-10-18", "2026-10-10"]:
			Router.params = {"date": selected_date}
			var daily_scr: Control = load(Router.SCREENS["daily"]).instantiate()
			root.add_child(daily_scr)
			check(daily_scr.get_child_count() > 0, "DailyScreen built (%s, %s)" % [loc, selected_date])
			root.remove_child(daily_scr)
			daily_scr.free()
		Router.params = {}
		var home_scr: Control = load(Router.SCREENS["home"]).instantiate()
		root.add_child(home_scr)
		check(home_scr.get_child_count() > 0, "HomeScreen built (%s)" % loc)
		root.remove_child(home_scr)
		home_scr.free()
		var dlg := DailyRewardsDialog.open(root)
		check(dlg.get_child_count() > 0, "DailyRewardsDialog built (%s)" % loc)
		Router.pop_modal(dlg)
		root.remove_child(dlg)
		dlg.free()
	LocalizationService.set_locale("en")
	Router.params = {}
	_reset()

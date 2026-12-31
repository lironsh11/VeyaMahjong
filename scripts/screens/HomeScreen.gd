extends Screen
## Home: active world art, prominent Play/Continue, next Bloom discovery and today's puzzle.

var _world: Dictionary


func _ready() -> void:
	var next := GameState.next_level(ContentService.level_count())
	var active := GameState.active_session()
	if not active.is_empty() and str(active.get("mode")) == "level":
		next = int(active.get("level_id", next))
	_world = ContentService.world_for_level(next)
	set_meta("next_level", next)
	super._ready()
	AudioService.play_world_music(str(_world.get("id", "aurora_garden")))
	ContentService.active_world = str(_world.get("id", "aurora_garden"))
	if not IAPService.entitlements_changed.is_connected(_on_iap_changed):
		IAPService.entitlements_changed.connect(_on_iap_changed)
	if not IAPService.products_updated.is_connected(_on_iap_changed):
		IAPService.products_updated.connect(_on_iap_changed)
	if not SeasonPassService.pass_changed.is_connected(_on_iap_changed):
		SeasonPassService.pass_changed.connect(_on_iap_changed)
	if not StandingService.standing_changed.is_connected(_on_iap_changed):
		StandingService.standing_changed.connect(_on_iap_changed)
	if GameState.highest_completed() >= 1:
		PrivacyService.request_tracking_if_ready()
	if EconomyService.welcome_notice_pending():
		_show_welcome.call_deferred()
	elif bool(GameState.data.progress.get("new_levels_notice", false)):
		_show_new_levels.call_deferred()
	elif RetentionService.should_auto_open_daily_rewards():
		RetentionService.mark_daily_rewards_auto_opened()
		_open_auto_daily_rewards.call_deferred()
	elif bool(GameState.data.ads.get("first_interstitial_offer_pending", false)):
		_maybe_open_no_ads_offer.call_deferred()


func _exit_tree() -> void:
	for pair in [
		[IAPService.entitlements_changed, _on_iap_changed],
		[IAPService.products_updated, _on_iap_changed],
		[SeasonPassService.pass_changed, _on_iap_changed],
		[StandingService.standing_changed, _on_iap_changed],
	]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])


func _on_iap_changed() -> void:
	if is_inside_tree():
		_rebuild.call_deferred()


func _open_auto_daily_rewards() -> void:
	if not is_inside_tree() or Router.has_modal():
		return
	var dlg := DailyRewardsDialog.open(self)
	dlg.closed.connect(func(_r: String) -> void:
		if is_inside_tree():
			_rebuild())


func _maybe_open_no_ads_offer() -> void:
	if IAPService.has_entitlement("remove_ads") or SeasonPassService.is_vip():
		GameState.data.ads["first_interstitial_offer_pending"] = false
		return
	if IAPService.status != IAPService.Status.READY:
		return
	if IAPService.price_text("remove_ads") == "" and IAPService.price_text("starter_bundle") == "":
		return
	GameState.data.ads["first_interstitial_offer_pending"] = false
	GameState.data.ads["no_ads_offer_shown"] = true
	GameState.data.ads["no_ads_offer_last_day"] = EconomyService.cap_day(Time.get_date_string_from_system(false))
	GameState.data.ads["no_ads_offer_count"] = int(GameState.data.ads.get("no_ads_offer_count", 0)) + 1
	GameState.save_now()
	NoAdsDialog.open(self, "interstitial")


func _show_new_levels() -> void:
	## One-time note for players from 1.0: every world grew to 100 levels and the numbers moved.
	var m := ModalDialog.open(self, t("new_levels_title"), t("new_levels_body"))
	m.add_action(t("ok"), "ok", "green")
	m.closed.connect(func(_r: String) -> void:
		GameState.data.progress.new_levels_notice = false
		GameState.save_now())


func _show_welcome() -> void:
	## One-time explanation for players from before the booster economy, with their gift.
	var g := EconomyService.welcome_contents()
	var m := ModalDialog.open(self, t("welcome_title"), t("welcome_body", {"coins": int(g.get("coins", 0)),
		"hint": int(g.get("hint", 0)), "shuffle": int(g.get("shuffle", 0)), "undo": int(g.get("undo", 0))}))
	m.add_action(t("ok"), "ok", "green")
	m.closed.connect(func(_r: String) -> void: EconomyService.clear_welcome_notice())
	AudioService.play("reward")


func build_background() -> void:
	UIKit.fullscreen_bg(self, ContentService.world_bg(str(_world.get("id", "aurora_garden")), "world", AccessibilityService.low_profile), 0.0)


func build() -> void:
	var next: int = get_meta("next_level")
	var hi := GameState.highest_completed()
	var active := GameState.active_session()
	var root := UIKit.vbox(10)
	safe.add_child(root)
	# Top row: Bloom shortcut and Settings (progressive disclosure keeps early Home serene)
	var top := UIKit.hbox(10)
	var bloom_btn := UIKit.icon_button("flower", t("veya_bloom"), func() -> void: Router.go("bloom"), 60)
	top.add_child(bloom_btn)
	top.add_child(UIKit.spacer(0, true))
	var coin_btn := UIKit.coin_pill(func() -> void: Router.go("shop", {"from": "home"}))
	top.add_child(coin_btn)
	if EconomyService.piggy_is_full():
		var pb := UIKit.chip(t("piggy_full_badge"), "BadgeGold")
		coin_btn.add_child(pb)
		pb.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 2)
		pb.position.y += 14
		pb.z_index = 1
	if ProgressionService.streak_count() > 0:
		top.add_child(UIKit.streak_pill(ProgressionService.streak_count()))
	if hi >= 5 and not IAPService.has_entitlement("remove_ads") and not SeasonPassService.is_vip() \
			and IAPService.status == IAPService.Status.READY and IAPService.price_text("remove_ads") != "":
		top.add_child(_no_ads_pill_button())
	top.add_child(UIKit.spacer(0, true))
	top.add_child(UIKit.icon_button("settings", t("settings"), func() -> void: Router.go("settings"), 60))
	root.add_child(top)
	var compact_h := get_viewport_rect().size.y > 0.0 and get_viewport_rect().size.y < 860.0
	var body := UIKit.vbox(10) if compact_h else root
	var logo := UIKit.texrect(ContentService.art("branding/logo_ornate_large.png"), Vector2(250, 114))
	body.add_child(logo)
	if not compact_h:
		body.add_child(UIKit.spacer(0, true))
	# Continue card
	var card := UIKit.panel("Card")
	var cv := UIKit.vbox(4)
	card.add_child(cv)
	cv.add_child(UIKit.label(t(ContentService.world_name_key(str(_world.get("id", "")))), UITheme.FONT_H2 + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	var resuming := not active.is_empty()
	var line := ""
	if resuming and str(active.get("mode")) == "daily":
		line = t("continue_daily")
	elif resuming:
		line = t("continue_level_n", {"level": next})
	elif GameState.is_level_completed(ContentService.level_count()):
		line = t("all_levels_done")
	else:
		line = t("level_n", {"level": next})
	cv.add_child(UIKit.label(line, UITheme.FONT_BODY + 1, false, UITheme.TEAL.darkened(0.35), HORIZONTAL_ALIGNMENT_CENTER))
	if ProgressionService.streak_count() > 0:
		var sr := UIKit.hbox(6)
		sr.alignment = BoxContainer.ALIGNMENT_CENTER
		sr.add_child(StreakFlame.make(24.0))
		var key := "streak_home_bonus" if ProgressionService.streak_bonus_active() else "streak_home"
		sr.add_child(UIKit.label(t(key, {"count": ProgressionService.streak_count()}), UITheme.FONT_SMALL, true, Color("D9731C"), HORIZONTAL_ALIGNMENT_CENTER, false))
		cv.add_child(sr)
	if hi >= 8:
		cv.add_child(_standing_home_banner(next, resuming))
	body.add_child(card)
	var play := UIKit.button(t("continue") if resuming else t("play"), "green", "large", func() -> void:
		if resuming:
			Router.go("gameplay", {"resume": true})
		else:
			Router.go("gameplay", {"mode": "level", "level": next}))
	play.custom_minimum_size.y = 84
	play.add_theme_font_size_override("font_size", UITheme.FONT_TITLE)
	body.add_child(play)
	UIKit.focus_initial.call_deferred(play)
	if hi >= 3:
		body.add_child(_retention_row(hi))
	# Play Together & Board Studio unlock gently once the solo loop is established (or if resumed).
	if hi >= 6 or not GameState.session(FreePlayService.SLOT_DUET).is_empty() or not GameState.session(FreePlayService.SLOT_STUDIO).is_empty():
		var sig := UIKit.hbox(10)
		var duet_sub := t("duet_in_progress") if not GameState.session(FreePlayService.SLOT_DUET).is_empty() else t("play_together_sub")
		sig.add_child(_feature_card("duet", t("play_together"), duet_sub, _together_art(), func() -> void: Router.go("duet")))
		sig.add_child(_feature_card("studio", t("board_studio"), t("board_studio_sub"), _studio_art(), func() -> void: Router.go("studio")))
		body.add_child(sig)
	# Bloom progress (+ Daily from level 4)
	var row := UIKit.hbox(10)
	row.add_child(_bloom_card())
	if hi >= 4 or not GameState.data.daily.completed.is_empty():
		row.add_child(_daily_card())
	body.add_child(row)
	if compact_h:
		root.add_child(UIKit.scroll(body))
	root.add_child(UIKit.bottom_nav("home"))


func _bloom_card() -> Control:
	var b := Button.new()
	b.theme_type_variation = "FlatTool"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 104)
	var p := UIKit.panel("CardFlat")
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UIKit.vbox(4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	v.add_child(UIKit.label(t("next_discovery"), UITheme.FONT_SMALL, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	var np := ProgressionService.lights_progress()
	if np.x < 0:
		v.add_child(UIKit.label(t("all_discoveries_found"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	else:
		v.add_child(UIKit.progress_bar(np.x, np.y, 14))
		v.add_child(UIKit.label(t("lights_progress", {"have": np.x, "need": np.y}), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	b.add_child(p)
	var unseen := ProgressionService.unseen_discoveries()
	if unseen > 0:
		var c := UIKit.chip(t("new_badge"), "BadgeRed")
		# Badge floats on the card's top-end corner; Godot mirrors the anchor in RTL.
		b.add_child(c)
		c.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 6)
		c.position.y = -16
		c.z_index = 1
	elif RetentionService.can_claim_harvest():
		var hc := UIKit.chip(t("harvest_badge", {"count": RetentionService.harvest_amount()}), "BadgeGold")
		b.add_child(hc)
		hc.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 6)
		hc.position.y = -16
		hc.z_index = 1
	AccessibilityService.set_access_name(b, t("veya_bloom"))
	b.pressed.connect(func() -> void:
		AudioService.play("button")
		Router.go("bloom"))
	return b


func _daily_card() -> Control:
	var b := Button.new()
	b.theme_type_variation = "FlatTool"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 104)
	var p := UIKit.panel("CardFlat")
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UIKit.vbox(4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(v)
	v.add_child(UIKit.label(t("daily_puzzle"), UITheme.FONT_SMALL, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	var done := DailyService.is_completed(DailyService.today())
	var h := UIKit.hbox(6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(UIKit.texrect(ContentService.icon("calendar_check" if done else "daily"), Vector2(30, 30)))
	h.add_child(UIKit.label(t("daily_done_today") if done else t("daily_ready_today"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false))
	v.add_child(h)
	b.add_child(p)
	var dstreak := RetentionService.daily_play_streak()
	if dstreak > 0:
		var ds_chip := UIKit.chip(t("daily_streak_short", {"count": dstreak}), "BadgeGold")
		b.add_child(ds_chip)
		ds_chip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 6)
		ds_chip.position.y = -16
		ds_chip.z_index = 1
	AccessibilityService.set_access_name(b, t("daily_puzzle"))
	b.pressed.connect(func() -> void:
		AudioService.play("button")
		Router.go("daily"))
	return b


func _feature_card(feature: String, title: String, sub: String, art: Control, on_press: Callable) -> Control:
	## A large card for Play Together / Board Studio, with a "new" chip until first opened.
	var b := Button.new()
	b.theme_type_variation = "FlatTool"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 118)
	var p := UIKit.panel("Card")
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UIKit.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(art)
	var tl := UIKit.label(title, UITheme.FONT_BODY, true, null, HORIZONTAL_ALIGNMENT_CENTER, false)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.fit_label(tl, 200.0, UITheme.FONT_BODY, UITheme.FONT_SMALL - 2)
	v.add_child(tl)
	var sl := UIKit.label(sub, UITheme.FONT_SMALL - 2, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false)
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.fit_label(sl, 200.0, UITheme.FONT_SMALL - 2, 12)
	v.add_child(sl)
	p.add_child(v)
	b.add_child(p)
	if not FreePlayService.seen(feature):
		var c := UIKit.chip(t("new_badge"), "BadgeGold")
		b.add_child(c)
		c.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 6)
		c.position.y = -16
		c.z_index = 1
	AccessibilityService.set_access_name(b, "%s. %s" % [title, sub])
	b.pressed.connect(func() -> void:
		AudioService.play("button")
		on_press.call())
	return b


func _tile(parent: Control, face: String, at: Vector2, w: float) -> TextureRect:
	## Attached before it is positioned: a position set first is mirrored in right-to-left.
	var r := UIKit.texrect(ContentService.tile_texture(ProgressionService.equipped_theme(), face, false), Vector2(w, w * BoardFit.ASPECT))
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	r.position = at
	r.size = Vector2(w, w * BoardFit.ASPECT)
	return r


func _art_box() -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(110, 52)
	c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.layout_direction = Control.LAYOUT_DIRECTION_LTR
	return c


func _together_art() -> Control:
	## A matching pair, one tile from each player (their numbered tokens on top).
	var c := _art_box()
	for k in 2:
		var x := 18.0 + k * 40.0
		_tile(c, "circle_5", Vector2(x, 0), 34.0)
		var tok := TurnBar.token(k + 1, FreePlayService.player_color(k), 20)
		c.add_child(tok)
		tok.position = Vector2(x + 22.0, 30.0)
	return c


func _studio_art() -> Control:
	## A small layered stack: two tiles below, one resting on both.
	var c := _art_box()
	_tile(c, "bamboo_2", Vector2(22, 10), 32.0)
	_tile(c, "character_7", Vector2(54, 10), 32.0)
	_tile(c, "dragon_red", Vector2(38, -2), 32.0)
	return c


func _retention_row(hi: int = 99) -> Control:
	var row := UIKit.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	# Daily Gift & Spin pill
	var gift_ready := RetentionService.can_claim_login() or RetentionService.can_free_spin() \
		or RetentionService.has_claimable_daily_streak_milestone() or RetentionService.can_repair_daily_streak()
	var gift_btn := _retention_pill("gift", t("daily_gift_btn"), gift_ready, func() -> void:
		var dlg := DailyRewardsDialog.open(self)
		dlg.closed.connect(func(_r: String) -> void: _rebuild()))
	row.add_child(gift_btn)

	# Star Chest pill (from level 5+)
	if hi >= 5 or RetentionService.star_chests_available() > 0:
		var chests := RetentionService.star_chests_available()
		var sp := RetentionService.star_chest_progress()
		var chest_txt := t("star_chest_open_btn") if chests > 0 else t("star_chest_progress_short", {"have": sp.x, "need": sp.y})
		var chest_btn := _retention_pill("star", chest_txt, chests > 0, func() -> void:
			if RetentionService.star_chests_available() > 0:
				StarChestDialog.open(self, _rebuild)
			else:
				var cur := RetentionService.star_chest_progress()
				Router.toast(t("star_chest_need_more", {"count": cur.y - cur.x})))
		row.add_child(chest_btn)

	# Bloom Pass pill (from level 10+ or when points/VIP earned)
	if hi >= 10 or SeasonPassService.is_vip() or SeasonPassService.unclaimed_count() > 0:
		var pass_unclaimed := SeasonPassService.unclaimed_count()
		var pass_txt := t("bloom_pass_home_btn", {"tier": SeasonPassService.current_tier(), "max": SeasonPassService.max_tiers()})
		var pass_btn := _retention_pill("flower", pass_txt, pass_unclaimed > 0, func() -> void:
			var dlg := BloomPassDialog.open(self)
			dlg.closed.connect(func(_r: String) -> void: _rebuild()))
		row.add_child(pass_btn)

	if RetentionService.is_weekend_rush_now():
		var rush := UIKit.chip(t("weekend_rush_badge"), "BadgeGold")
		rush.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(rush)

	return row


func _retention_pill(icon_name: String, text: String, highlight: bool, on_press: Callable) -> Control:
	var b := Button.new()
	b.theme_type_variation = "FlatTool"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 54)
	var p := UIKit.panel("CardFlat")
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := UIKit.hbox(6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	h.add_child(UIKit.texrect(ContentService.icon(icon_name), Vector2(24, 24)))
	var l := UIKit.label(text, UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false)
	UIKit.fit_label(l, 150.0, UITheme.FONT_SMALL, 12)
	h.add_child(l)
	b.add_child(p)
	if highlight:
		var c := UIKit.chip(t("ready_short"), "BadgeRed")
		b.add_child(c)
		c.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 4)
		c.position.y = -12
		c.z_index = 1
	AccessibilityService.set_access_name(b, text)
	b.pressed.connect(func() -> void:
		AudioService.play("button")
		on_press.call())
	return b


func _no_ads_pill_button() -> Button:
	var b := Button.new()
	b.name = "no_ads_btn"
	b.theme_type_variation = "FlatTool"
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(88, 52)
	var p := UIKit.panel("BadgeGold")
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var l := UIKit.label(t("no_ads"), UITheme.FONT_SMALL - 1, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UIKit.fit_label(l, 108.0, UITheme.FONT_SMALL - 1, 11)
	p.add_child(l)
	b.add_child(p)
	b.custom_minimum_size.x = maxf(88.0, l.get_minimum_size().x + 28.0)
	AccessibilityService.set_access_name(b, t("no_ads"))
	b.pressed.connect(func() -> void:
		AudioService.play("button")
		NoAdsDialog.open(self, "home_top"))
	return b


func _standing_home_banner(next_lvl: int, resuming: bool) -> Control:
	var pts := StandingService.harmony_points()
	var div_def := StandingService.division_def(StandingService.division_index_for_points(pts))
	var rank := StandingService.player_rank_in_division(pts)
	var top_pct := StandingService.top_percent(pts)

	var b := Button.new()
	b.name = "standing_banner_btn"
	b.theme_type_variation = "FlatTool"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 44)
	b.focus_mode = Control.FOCUS_ALL

	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.TEAL, 0.14), 12, Color(UITheme.GOLD, 0.85), 2, 6))
	b.add_child(bg)

	var h := UIKit.hbox(8)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(h)

	h.add_child(UIKit.texrect(ContentService.tile_texture(ProgressionService.equipped_theme(), str(div_def.tile), false), Vector2(22, 28)))
	var league_txt := t("standing_league_rank", {"league": t(str(div_def.name_key)), "rank": LocalizationService.format_number(rank)})
	var lbl := UIKit.label(league_txt, UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.fit_label(lbl, 210.0, UITheme.FONT_SMALL, 11)
	h.add_child(lbl)

	h.add_child(UIKit.chip(t("standing_top_pct_badge", {"pct": LocalizationService.format_number(top_pct)}), "BadgeGold"))
	var tbl_lbl := UIKit.label(t("standing_open_table_btn"), UITheme.FONT_SMALL - 2, true, UITheme.TEAL.darkened(0.35), HORIZONTAL_ALIGNMENT_CENTER, false)
	h.add_child(tbl_lbl)

	AccessibilityService.set_access_name(b, league_txt + ", " + t("standing_open_table_btn"))
	b.pressed.connect(func() -> void:
		AudioService.play("button")
		var dlg := StandingDialog.open(self, true)
		dlg.closed.connect(func(res: String) -> void:
			if not is_inside_tree():
				return
			if res == "play":
				if resuming:
					Router.go("gameplay", {"resume": true})
				else:
					Router.go("gameplay", {"mode": "level", "level": next_lvl})
			else:
				_rebuild()))
	return b

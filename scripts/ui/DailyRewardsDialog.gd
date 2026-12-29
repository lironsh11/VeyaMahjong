class_name DailyRewardsDialog
extends Control
## Daily Gifts & Lucky Blossom Spin modal (Phase 3).
## Can be opened via DailyRewardsDialog.open(parent) or instantiated in smoke tests.

signal closed(result: String)

var _body_box: VBoxContainer
var _closing: bool = false
var _last_spin_msg: String = ""
var _last_spin_idx: int = -1
var _spin_ad_btn: Button
var _ad_cb: Callable


static func open(parent: Node) -> DailyRewardsDialog:
	var d := DailyRewardsDialog.new()
	parent.add_child(d)
	Router.push_modal(d)
	return d


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	if not AdsService.availability_changed.is_connected(_on_ads_avail):
		AdsService.availability_changed.connect(_on_ads_avail)
	_rebuild()


func _exit_tree() -> void:
	if AdsService.availability_changed.is_connected(_on_ads_avail):
		AdsService.availability_changed.disconnect(_on_ads_avail)
	if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
		AdsService.rewarded_result.disconnect(_ad_cb)


func _on_ads_avail() -> void:
	if is_inside_tree() and not _closing:
		_rebuild.call_deferred()


func _t(key: String, args: Dictionary = {}) -> String:
	return LocalizationService.t(key, args)


func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.1, 0.16, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			try_dismiss())
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var vp := get_viewport_rect().size
	var panel_w := minf(468.0, maxf(300.0, vp.x - 28.0))
	var scroll_h := clampf(vp.y * 0.52, 280.0, 520.0)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Dialog"
	panel.custom_minimum_size = Vector2(panel_w, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var outer := UIKit.vbox(10)
	panel.add_child(outer)

	# Header row with close button
	var hdr := UIKit.hbox(8)
	hdr.add_child(UIKit.spacer(0, false))
	hdr.get_child(0).custom_minimum_size.x = 44
	var title_l := UIKit.label(_t("daily_rewards_title"), UITheme.FONT_H2 + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER, false)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_l)
	hdr.add_child(UIKit.icon_button("close", _t("cancel"), try_dismiss, 44))
	outer.add_child(hdr)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, scroll_h)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	_body_box = UIKit.vbox(12)
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body_box)

	_build_daily_streak_section()
	_build_login_section()
	_build_spin_section()

	var close_btn := UIKit.button(_t("ok"), "cream", "small", try_dismiss)
	outer.add_child(close_btn)
	UIKit.focus_initial.call_deferred(close_btn)


func _build_daily_streak_section() -> void:
	var streak := RetentionService.daily_play_streak()
	var best := RetentionService.daily_play_streak_best()
	var card := UIKit.panel("CardFlat")
	var v := UIKit.vbox(8)
	card.add_child(v)

	var hdr := UIKit.hbox(6)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_child(StreakFlame.make(28.0, streak > 0))
	hdr.add_child(UIKit.label(_t("daily_streak_title", {"count": streak}), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
	if best > 0:
		hdr.add_child(UIKit.chip(_t("daily_streak_best", {"count": best}), "ChipCream"))
	v.add_child(hdr)

	if RetentionService.can_repair_daily_streak():
		var broken := RetentionService.broken_daily_streak_count()
		var repair_panel := PanelContainer.new()
		repair_panel.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.VIOLET, 0.12), 14, UITheme.VIOLET, 2, 8))
		var rv := UIKit.vbox(6)
		repair_panel.add_child(rv)
		rv.add_child(UIKit.label(_t("daily_streak_broken_prompt", {"count": broken}), UITheme.FONT_SMALL, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER))
		if AdsService.is_rewarded_ready("rv_streak_save"):
			var ad_btn := UIKit.button(_t("daily_streak_repair_ad"), "violet", "small")
			ad_btn.pressed.connect(func() -> void:
				ad_btn.disabled = true
				_watch_ad_repair_streak())
			rv.add_child(ad_btn)
		else:
			AdsService.load_rewarded("rv_streak_save")
		var cost := EconomyService.reward("daily_streak_repair_coins")
		if cost <= 0:
			cost = 150
		rv.add_child(UIKit.button(_t("daily_streak_repair_coins", {"coins": cost}), "gold", "small", func() -> void:
			if RetentionService.repair_daily_streak("coins"):
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				Router.toast(_t("daily_streak_repaired_toast"))
				_rebuild()
			else:
				Router.toast(_t("not_enough_coins"))))
		v.add_child(repair_panel)

	var m_row := UIKit.hbox(6)
	for d in RetentionService.DAILY_STREAK_ORDER:
		var rw: Dictionary = RetentionService.DAILY_STREAK_MILESTONES[d]
		var claimed := RetentionService.is_daily_streak_milestone_claimed(d)
		var claimable := RetentionService.can_claim_daily_streak_milestone(d)
		var cell := PanelContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bg := Color(UITheme.GREEN, 0.14) if claimed else (Color(UITheme.GOLD, 0.28) if claimable else Color(UITheme.IVORY, 0.92))
		var border := UITheme.GOLD if claimable else (UITheme.GREEN if claimed else Color("E8CFA0"))
		cell.add_theme_stylebox_override("panel", UITheme.flat(bg, 12, border, 3 if claimable else 1, 6))
		var cv := UIKit.vbox(3)
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_child(cv)
		cv.add_child(UIKit.label(_t("daily_streak_milestone_days", {"days": d}), UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
		var rr := UIKit.hbox(3)
		rr.alignment = BoxContainer.ALIGNMENT_CENTER
		rr.add_child(UIKit.texrect(_reward_icon(rw), Vector2(18, 18)))
		rr.add_child(UIKit.label(_reward_short_text(rw), UITheme.FONT_SMALL - 3, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
		cv.add_child(rr)
		if claimed:
			cv.add_child(UIKit.chip(_t("claimed_short"), "BadgeGreen"))
		elif claimable:
			var cb := UIKit.button(_t("bloom_pass_claim"), "green", "small", func() -> void:
				var got := RetentionService.claim_daily_streak_milestone(d)
				if not got.is_empty():
					AudioService.play("reward")
					AccessibilityService.haptic("win")
					Router.toast(_t("daily_streak_milestone_toast"))
					_rebuild())
			cb.custom_minimum_size = Vector2(0, 40)
			cv.add_child(cb)
		else:
			cv.add_child(UIKit.label("%s/%s" % [LocalizationService.format_number(mini(streak, d)), LocalizationService.format_number(d)], UITheme.FONT_SMALL - 3, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false))
		m_row.add_child(cell)
	v.add_child(m_row)
	_body_box.add_child(card)


func _watch_ad_repair_streak() -> void:
	var gid := AdsService.next_grant_id("rv_streak_save")
	if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
		AdsService.rewarded_result.disconnect(_ad_cb)
	_ad_cb = func(placement: String, status: String) -> void:
		if placement != "rv_streak_save":
			return
		if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
			AdsService.rewarded_result.disconnect(_ad_cb)
		if not is_inside_tree():
			return
		if status == "granted":
			if RetentionService.repair_daily_streak("ad", gid):
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				Router.toast(_t("daily_streak_repaired_toast"))
		elif status != "not_completed":
			Router.toast(_t("ad_unavailable"))
		_rebuild()
	AdsService.rewarded_result.connect(_ad_cb)
	AdsService.show_rewarded("rv_streak_save", gid, Callable())


func _build_login_section() -> void:
	_body_box.add_child(UIKit.label(_t("login_calendar_title"), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER))
	var cur := RetentionService.login_day()
	var can_claim := RetentionService.can_claim_login()
	var cycle := RetentionService.login_cycle()
	var all_done_cycle := (not can_claim) and cur == 0 and cycle > 0

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for d in 6:
		grid.add_child(_day_cell(d, cur, can_claim, all_done_cycle))
	_body_box.add_child(grid)
	_body_box.add_child(_day_cell(6, cur, can_claim, all_done_cycle, true))

	if can_claim:
		if AdsService.is_rewarded_ready("rv_login_double"):
			var dbl_btn := UIKit.button(_t("login_claim_double_ad"), "violet", "small")
			dbl_btn.pressed.connect(func() -> void:
				dbl_btn.disabled = true
				RetentionService.claim_login()
				_watch_ad_double_login())
			_body_box.add_child(dbl_btn)
		else:
			AdsService.load_rewarded("rv_login_double")
		var claim_btn := UIKit.button(_t("claim_reward"), "green", "small", func() -> void:
			var res := RetentionService.claim_login()
			if not res.is_empty():
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				_rebuild())
		_body_box.add_child(claim_btn)
	else:
		_body_box.add_child(UIKit.label(_t("login_claimed_today"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
		if RetentionService.can_double_login_today():
			if AdsService.is_rewarded_ready("rv_login_double"):
				var dbl_after := UIKit.button(_t("login_double_today_ad"), "violet", "small")
				dbl_after.pressed.connect(func() -> void:
					dbl_after.disabled = true
					_watch_ad_double_login())
				_body_box.add_child(dbl_after)
			else:
				AdsService.load_rewarded("rv_login_double")


func _watch_ad_double_login() -> void:
	var gid := AdsService.next_grant_id("rv_login_double")
	if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
		AdsService.rewarded_result.disconnect(_ad_cb)
	_ad_cb = func(placement: String, status: String) -> void:
		if placement != "rv_login_double":
			return
		if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
			AdsService.rewarded_result.disconnect(_ad_cb)
		if not is_inside_tree():
			return
		if status == "granted":
			var got := RetentionService.double_login_today(gid)
			if not got.is_empty():
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				Router.toast(_t("login_doubled_toast"))
		elif status != "not_completed":
			Router.toast(_t("ad_unavailable"))
		_rebuild()
	AdsService.rewarded_result.connect(_ad_cb)
	AdsService.show_rewarded("rv_login_double", gid, Callable())


func _day_cell(day_idx: int, cur: int, can_claim: bool, all_done_cycle: bool, wide: bool = false) -> Control:
	var reward := RetentionService.login_reward_for(day_idx)
	var claimed := all_done_cycle or (day_idx < cur)
	var ready := can_claim and day_idx == cur

	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg := Color(UITheme.GREEN, 0.12) if claimed else (Color(UITheme.GOLD, 0.25) if ready else Color(UITheme.IVORY, 0.92))
	var border := UITheme.GOLD if ready else (UITheme.GREEN if claimed else Color("E8CFA0"))
	p.add_theme_stylebox_override("panel", UITheme.flat(bg, 14, border, 3 if ready else 1, 8))

	var box: BoxContainer = UIKit.hbox(8) if wide else UIKit.vbox(3)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(box)

	var day_lbl := UIKit.label(_t("day_n", {"day": day_idx + 1}), UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false)
	box.add_child(day_lbl)

	var r_row := UIKit.hbox(4)
	r_row.alignment = BoxContainer.ALIGNMENT_CENTER
	r_row.add_child(UIKit.texrect(_reward_icon(reward), Vector2(24, 24)))
	r_row.add_child(UIKit.label(_reward_short_text(reward), UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
	box.add_child(r_row)

	if claimed:
		box.add_child(UIKit.chip(_t("claimed_short"), "BadgeGreen"))
	elif ready:
		box.add_child(UIKit.chip(_t("ready_short"), "BadgeGold"))
	elif wide:
		box.add_child(UIKit.chip(_t("grand_prize"), "ChipCream"))
	return p


func _build_spin_section() -> void:
	_body_box.add_child(UIKit.label(_t("lucky_spin_title"), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	for i in RetentionService.SPIN_PRIZES.size():
		var pr: Dictionary = RetentionService.SPIN_PRIZES[i]
		var won := i == _last_spin_idx
		var cell := PanelContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bg := Color(UITheme.GOLD, 0.28) if won else Color(UITheme.IVORY, 0.92)
		cell.add_theme_stylebox_override("panel", UITheme.flat(bg, 12, UITheme.GOLD if won else Color("E8CFA0"), 3 if won else 1, 6))
		var v := UIKit.vbox(2)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_child(v)
		v.add_child(UIKit.texrect(_spin_icon(pr), Vector2(24, 24)))
		v.add_child(UIKit.label(_spin_short_label(pr), UITheme.FONT_SMALL - 2, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
		grid.add_child(cell)
	_body_box.add_child(grid)

	if _last_spin_msg != "":
		_body_box.add_child(UIKit.label(_last_spin_msg, UITheme.FONT_BODY, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER))

	if RetentionService.can_free_spin():
		_body_box.add_child(UIKit.button(_t("spin_free"), "gold", "small", func() -> void:
			_apply_spin_result(RetentionService.spin(true))))
	else:
		var ad_left := RetentionService.ad_spins_left()
		if ad_left > 0 and AdsService.is_rewarded_ready("lucky_spin"):
			_spin_ad_btn = UIKit.button(_t("spin_watch_ad", {"left": ad_left}), "violet", "small")
			_spin_ad_btn.pressed.connect(_on_watch_spin_ad)
			_body_box.add_child(_spin_ad_btn)
		else:
			if ad_left > 0:
				AdsService.load_rewarded("lucky_spin")
			_body_box.add_child(UIKit.label(_t("spin_used_today"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))


func _on_watch_spin_ad() -> void:
	if is_instance_valid(_spin_ad_btn):
		_spin_ad_btn.disabled = true
	var gid := AdsService.next_grant_id("lucky_spin")
	if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
		AdsService.rewarded_result.disconnect(_ad_cb)
	_ad_cb = func(placement: String, status: String) -> void:
		if placement != "lucky_spin":
			return
		if not is_inside_tree():
			return
		if status == "granted":
			_apply_spin_result(RetentionService.spin(false, gid))
		else:
			if status != "not_completed":
				Router.toast(_t("ad_unavailable"))
			_rebuild()
	AdsService.rewarded_result.connect(_ad_cb, CONNECT_ONE_SHOT)
	AdsService.show_rewarded("lucky_spin", gid, Callable())


func _apply_spin_result(res: Dictionary) -> void:
	if res.is_empty():
		return
	_last_spin_idx = int(res.get("index", -1))
	AudioService.play("reward")
	var card := str(res.get("card", ""))
	if card != "":
		var d := RetentionService.card_discovery(card)
		var cname := _t("disc_" + str(d.get("sprite", ""))) if not d.is_empty() else card
		_last_spin_msg = _t("spin_won", {"prize": _t("album_card_name", {"name": cname})})
	elif int(res.get("fallback_coins", 0)) > 0:
		_last_spin_msg = _t("spin_won", {"prize": _t("spin_prize_coins", {"count": int(res.fallback_coins)})})
	else:
		_last_spin_msg = _t("spin_won", {"prize": _reward_long_text(res.get("reward", {}))})
	_rebuild()


func _reward_icon(reward: Dictionary) -> Texture2D:
	if reward.has("coins"):
		return ContentService.icon("coin")
	for k in ["hint", "shuffle", "undo", "extra_slot"]:
		if reward.has(k):
			return ContentService.icon(k)
	return ContentService.icon("gift")


func _reward_short_text(reward: Dictionary) -> String:
	if int(reward.get("coins", 0)) > 0 and reward.size() == 1:
		return LocalizationService.format_number(int(reward.coins))
	if int(reward.get("coins", 0)) > 0:
		return "%s+" % LocalizationService.format_number(int(reward.coins))
	for k in ["hint", "shuffle", "undo", "extra_slot"]:
		if int(reward.get(k, 0)) > 0:
			return "%s ×%s" % [_t(k), LocalizationService.format_number(int(reward[k]))]
	return ""


func _reward_long_text(reward: Dictionary) -> String:
	var parts: Array = []
	if int(reward.get("coins", 0)) > 0:
		parts.append(_t("spin_prize_coins", {"count": int(reward.coins)}))
	for k in ["hint", "shuffle", "undo", "extra_slot"]:
		if int(reward.get(k, 0)) > 0:
			parts.append(_t("spin_prize_booster", {"count": int(reward[k]), "item": _t(k)}))
	return ", ".join(parts)


func _spin_icon(pr: Dictionary) -> Texture2D:
	if str(pr.get("id", "")) == "album_card":
		return ContentService.icon("collection")
	return _reward_icon(pr)


func _spin_short_label(pr: Dictionary) -> String:
	if str(pr.get("id", "")) == "album_card":
		return _t("spin_prize_card")
	if pr.has("coins"):
		return LocalizationService.format_number(int(pr.coins))
	for k in ["hint", "shuffle", "undo", "extra_slot"]:
		if pr.has(k):
			return "%s ×%s" % [_t(k), LocalizationService.format_number(int(pr[k]))]
	return ""


func try_dismiss() -> void:
	close("dismiss")


func close(result: String = "close") -> void:
	if _closing:
		return
	_closing = true
	Router.pop_modal(self)
	closed.emit(result)
	queue_free()

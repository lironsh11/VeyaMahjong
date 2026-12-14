class_name BloomPassDialog
extends Control
## Bloom Pass: Monthly 20-Tier Season Pass modal (Phase 4).

signal closed(result: String)

var _body_box: VBoxContainer
var _closing: bool = false
var _busy: bool = false


static func open(parent: Node) -> BloomPassDialog:
	var d := BloomPassDialog.new()
	parent.add_child(d)
	Router.push_modal(d)
	return d


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	SeasonPassService.pass_changed.connect(_on_refresh)
	IAPService.products_updated.connect(_on_refresh)
	IAPService.purchase_result.connect(_on_purchase_result)
	_rebuild()


func _exit_tree() -> void:
	for pair in [
		[SeasonPassService.pass_changed, _on_refresh],
		[IAPService.products_updated, _on_refresh],
		[IAPService.purchase_result, _on_purchase_result],
	]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])


func _on_refresh() -> void:
	if is_inside_tree() and not _closing:
		_rebuild.call_deferred()


func _on_purchase_result(pid: String, status: String, _msg: String) -> void:
	_busy = false
	if pid == "bloom_pass" and status == "success":
		AudioService.play("reward")
		AccessibilityService.haptic("win")
		Router.toast(_t("bloom_pass_vip_unlocked_toast"))
	_on_refresh()


func _t(key: String, args: Dictionary = {}) -> String:
	return LocalizationService.t(key, args)


func _season_label() -> String:
	var s := SeasonPassService.current_season()
	var parts := s.split("-")
	if parts.size() == 2 and parts[1].is_valid_int():
		var m := int(parts[1])
		if m >= 1 and m <= 12:
			return _t("month_year", {"month": _t("month_%d" % m), "year": parts[0]})
	return s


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
	var panel_w := minf(480.0, maxf(300.0, vp.x - 28.0))
	var scroll_h := clampf(vp.y * 0.44, 240.0, 420.0)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Dialog"
	panel.custom_minimum_size = Vector2(panel_w, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var outer := UIKit.vbox(10)
	panel.add_child(outer)

	# Header
	var hdr := UIKit.hbox(8)
	hdr.add_child(UIKit.spacer(0, false))
	hdr.get_child(0).custom_minimum_size.x = 44
	var title_l := UIKit.label(_t("bloom_pass_title"), UITheme.FONT_H2 + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER, false)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_l)
	hdr.add_child(UIKit.icon_button("close", _t("cancel"), try_dismiss, 44))
	outer.add_child(hdr)

	# Summary banner
	var summary := UIKit.panel("CardFlat")
	var sv := UIKit.vbox(6)
	summary.add_child(sv)
	var top_row := UIKit.hbox(8)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.add_child(UIKit.label(_season_label(), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
	if SeasonPassService.is_vip():
		top_row.add_child(UIKit.chip(_t("bloom_pass_vip_badge"), "BadgeGold"))
	sv.add_child(top_row)

	var cur_tier := SeasonPassService.current_tier()
	var max_t := SeasonPassService.max_tiers()
	sv.add_child(UIKit.label(_t("bloom_pass_tier_progress", {"tier": cur_tier, "max": max_t}), UITheme.FONT_BODY, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER))
	var tp := SeasonPassService.tier_progress()
	sv.add_child(UIKit.progress_bar(tp.x, tp.y, 14))
	if cur_tier >= max_t:
		sv.add_child(UIKit.label(_t("bloom_pass_max_tier"), UITheme.FONT_SMALL, false, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
	else:
		sv.add_child(UIKit.label(_t("bloom_pass_pts_progress", {"have": tp.x, "need": tp.y}), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))

	if not SeasonPassService.is_vip() and IAPService.status == IAPService.Status.READY and IAPService.price_text("bloom_pass") != "":
		var vip_btn := UIKit.button(_t("bloom_pass_unlock_vip", {"price": IAPService.price_text("bloom_pass")}), "gold", "small", func() -> void:
			if _busy:
				return
			_busy = true
			if not IAPService.purchase("bloom_pass"):
				_busy = false
				Router.toast(_t("shop_error")))
		sv.add_child(vip_btn)
		sv.add_child(UIKit.label(_t("bloom_pass_vip_perks"), UITheme.FONT_SMALL - 2, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))

	var unclaimed := SeasonPassService.unclaimed_count()
	if unclaimed > 0:
		sv.add_child(UIKit.button(_t("bloom_pass_claim_all", {"count": unclaimed}), "green", "small", func() -> void:
			var got := SeasonPassService.claim_all()
			if not got.is_empty():
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				_rebuild()))
	outer.add_child(summary)

	# Scrollable 20-tier list
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, scroll_h)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	_body_box = UIKit.vbox(8)
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body_box)

	for td in SeasonPassService.tiers():
		if typeof(td) == TYPE_DICTIONARY:
			_body_box.add_child(_tier_row(td, cur_tier))

	var close_btn := UIKit.button(_t("ok"), "cream", "small", try_dismiss)
	outer.add_child(close_btn)
	UIKit.focus_initial.call_deferred(close_btn)


func _tier_row(td: Dictionary, cur_tier: int) -> Control:
	var tier := int(td.get("tier", 1))
	var unlocked := tier <= cur_tier
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg := Color(UITheme.GREEN, 0.08) if unlocked else Color(UITheme.IVORY, 0.92)
	var border := UITheme.GREEN if unlocked else Color("E8CFA0")
	p.add_theme_stylebox_override("panel", UITheme.flat(bg, 12, border, 2 if unlocked else 1, 8))

	var row := UIKit.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(row)

	var t_lbl := UIKit.label(_t("bloom_pass_tier_n", {"tier": tier}), UITheme.FONT_SMALL, true, UITheme.NAVY if unlocked else UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false)
	t_lbl.custom_minimum_size.x = 66
	row.add_child(t_lbl)

	row.add_child(_track_cell(tier, false, td.get("free", {}), unlocked))
	row.add_child(_track_cell(tier, true, td.get("vip", {}), unlocked))
	return p


func _track_cell(tier: int, vip: bool, rw: Dictionary, unlocked: bool) -> Control:
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var is_vip := SeasonPassService.is_vip()
	var claimed := SeasonPassService.is_tier_claimed(tier, vip)
	var can_claim := SeasonPassService.can_claim_tier(tier, vip)
	var bg := Color(UITheme.GOLD, 0.16) if vip else Color(Color.WHITE, 0.75)
	var border := UITheme.GOLD if (vip and is_vip) else Color("D9C8A6")
	cell.add_theme_stylebox_override("panel", UITheme.flat(bg, 10, border, 1, 6))

	var v := UIKit.vbox(4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	cell.add_child(v)

	var tag := UIKit.label(_t("bloom_pass_vip_col") if vip else _t("bloom_pass_free_col"), UITheme.FONT_SMALL - 3, true, UITheme.VIOLET if vip else UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false)
	v.add_child(tag)

	var desc := _reward_text(rw)
	var rl := UIKit.label(desc, UITheme.FONT_SMALL - 2, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false)
	UIKit.fit_label(rl, 145.0, UITheme.FONT_SMALL - 2, 11)
	v.add_child(rl)

	if claimed:
		v.add_child(UIKit.chip(_t("claimed_short"), "BadgeGreen"))
	elif can_claim:
		var cb := UIKit.button(_t("bloom_pass_claim"), "gold" if vip else "green", "small", func() -> void:
			var res := SeasonPassService.claim_tier(tier, vip)
			if not res.is_empty():
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				_rebuild())
		cb.custom_minimum_size = Vector2(0, 38)
		v.add_child(cb)
	elif vip and not is_vip:
		v.add_child(UIKit.chip(_t("bloom_pass_vip_badge"), "ChipCream"))
	elif not unlocked:
		v.add_child(UIKit.label("·", UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false))
	return cell


func _reward_text(rw: Dictionary) -> String:
	var parts: Array = []
	if int(rw.get("coins", 0)) > 0:
		parts.append("+%s" % LocalizationService.format_number(int(rw.coins)))
	for k in ["hint", "shuffle", "undo", "extra_slot"]:
		if int(rw.get(k, 0)) > 0:
			parts.append("%s ×%s" % [_t(k), LocalizationService.format_number(int(rw[k]))])
	if int(rw.get("card", 0)) > 0:
		parts.append(_t("spin_prize_card"))
	return " · ".join(parts)


func try_dismiss() -> void:
	close("dismiss")


func close(result: String = "close") -> void:
	if _closing:
		return
	_closing = true
	Router.pop_modal(self)
	closed.emit(result)
	queue_free()

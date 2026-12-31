class_name MoreGamesDialog
extends Control
## Cross-promotion modal displaying sister games with one-time visit coin bonuses (Stage 3)
## and Control Center remote cross-promotion campaigns.

const CrossPromoCardRes := preload("res://scripts/ui/CrossPromoCard.gd")

signal closed(result: String)

var _placement: String = "more_games"
var _closing: bool = false


static func open(parent: Node, placement: String = "more_games") -> MoreGamesDialog:
	var d := MoreGamesDialog.new()
	d._placement = placement
	parent.add_child(d)
	Router.push_modal(d)
	return d


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	if not CrossPromoService.promo_changed.is_connected(_on_promo_changed):
		CrossPromoService.promo_changed.connect(_on_promo_changed)
	_rebuild()


func _exit_tree() -> void:
	if CrossPromoService.promo_changed.is_connected(_on_promo_changed):
		CrossPromoService.promo_changed.disconnect(_on_promo_changed)


func _on_promo_changed() -> void:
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
	var panel_w := minf(480.0, maxf(300.0, vp.x - 28.0))
	var scroll_h := clampf(vp.y * 0.54, 240.0, 500.0)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Dialog"
	panel.custom_minimum_size = Vector2(panel_w, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var outer := UIKit.vbox(10)
	panel.add_child(outer)

	# Header
	var hdr := UIKit.hbox(8)
	var pad_left := UIKit.spacer(0, false)
	pad_left.custom_minimum_size.x = 44
	hdr.add_child(pad_left)
	var title_l := UIKit.label(_t("more_games_title"), UITheme.FONT_H2 + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_l)
	hdr.add_child(UIKit.icon_button("close", _t("ok"), try_dismiss, 44))
	outer.add_child(hdr)

	outer.add_child(UIKit.label(_t("more_games_sub"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))

	var scroll := TouchScroll.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.custom_minimum_size = Vector2(0, scroll_h)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	var list := UIKit.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	for camp in CrossPromoService.eligible_campaigns(_placement):
		if typeof(camp) == TYPE_DICTIONARY:
			var cid := str(camp.get("campaignId", ""))
			list.add_child(CrossPromoCardRes.create(camp, _placement))
			CrossPromoService.record_campaign_impression(cid, _placement)

	for app in CrossPromoService.apps():
		if typeof(app) == TYPE_DICTIONARY:
			list.add_child(_app_card(app))

	var close_btn := UIKit.button(_t("ok"), "cream", "small", try_dismiss)
	outer.add_child(close_btn)
	UIKit.focus_initial.call_deferred(close_btn)


func _app_card(app: Dictionary) -> Control:
	var aid := str(app.get("id", ""))
	var visited := CrossPromoService.is_visited(aid)
	var coins := int(app.get("reward_coins", 0))
	var accent := Color(str(app.get("accent", "#2BA882")))

	var card := UIKit.panel("CardFlat")
	var v := UIKit.vbox(8)
	card.add_child(v)

	var row := UIKit.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var disc := PanelContainer.new()
	disc.custom_minimum_size = Vector2(54, 54)
	disc.add_theme_stylebox_override("panel", UITheme.flat(accent, 27, Color.TRANSPARENT, 0, 10))
	disc.add_child(UIKit.texrect(ContentService.icon(str(app.get("icon", "sparkle")), true), Vector2(30, 30)))
	row.add_child(disc)

	var info := UIKit.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_row := UIKit.hbox(6)
	name_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	name_row.add_child(UIKit.label(str(app.get("name", "")), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false))
	if visited:
		name_row.add_child(UIKit.chip(_t("claimed_short"), "ChipEmerald"))
	elif coins > 0:
		name_row.add_child(UIKit.chip("+%s" % LocalizationService.format_number(coins), "BadgeGold"))
	info.add_child(name_row)
	info.add_child(UIKit.label(_t(str(app.get("desc_key", ""))), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(info)
	v.add_child(row)

	var btn_text := _t("xpromo_visit_bonus", {"coins": coins}) if (not visited and coins > 0) else _t("open")
	var btn_color := "gold" if (not visited and coins > 0) else "green"
	var action := UIKit.button(btn_text, btn_color, "small", func() -> void:
		var granted := CrossPromoService.visit_app(aid, _placement)
		if granted > 0:
			AudioService.play("coin")
			Router.toast(_t("coin_reward", {"count": granted})))
	v.add_child(action)
	return card


func try_dismiss() -> void:
	close("dismiss")


func close(result: String = "close") -> void:
	if _closing:
		return
	_closing = true
	Router.pop_modal(self)
	closed.emit(result)
	queue_free()

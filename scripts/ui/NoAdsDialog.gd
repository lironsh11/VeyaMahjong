class_name NoAdsDialog
extends Control
## High-converting Remove Ads & Starter Bundle comparison dialog (Stage 3).

signal closed(result: String)

var _source: String = "home"
var _closing: bool = false
var _busy: bool = false


static func open(parent: Node, source: String = "home") -> NoAdsDialog:
	var d := NoAdsDialog.new()
	d._source = source
	parent.add_child(d)
	Router.push_modal(d)
	return d


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	if not IAPService.entitlements_changed.is_connected(_on_entitlements_changed):
		IAPService.entitlements_changed.connect(_on_entitlements_changed)
	if not IAPService.products_updated.is_connected(_on_refresh):
		IAPService.products_updated.connect(_on_refresh)
	if not IAPService.purchase_result.is_connected(_on_purchase_result):
		IAPService.purchase_result.connect(_on_purchase_result)
	AnalyticsService.track("no_ads_offer_shown")
	_rebuild()


func _exit_tree() -> void:
	for pair in [
		[IAPService.entitlements_changed, _on_entitlements_changed],
		[IAPService.products_updated, _on_refresh],
		[IAPService.purchase_result, _on_purchase_result],
	]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])


func _t(key: String, args: Dictionary = {}) -> String:
	return LocalizationService.t(key, args)


func _on_refresh(_a: Variant = null) -> void:
	if is_inside_tree() and not _closing:
		_rebuild.call_deferred()


func _on_entitlements_changed() -> void:
	if IAPService.has_entitlement("remove_ads") and not _closing:
		AudioService.play("reward")
		close("purchased")


func _on_purchase_result(_pid: String, status: String, _msg: String) -> void:
	_busy = false
	if status == "success" and IAPService.has_entitlement("remove_ads") and not _closing:
		AudioService.play("reward")
		close("purchased")
	elif status in ["failed", "pending"]:
		Router.toast(_t("purchase_failed_body") if status == "failed" else _t("purchase_pending_body"))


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
	var panel_w := minf(460.0, maxf(300.0, vp.x - 28.0))

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Dialog"
	panel.custom_minimum_size = Vector2(panel_w, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var outer := UIKit.vbox(12)
	panel.add_child(outer)

	# Header
	var hdr := UIKit.hbox(8)
	var pad_left := UIKit.spacer(0, false)
	pad_left.custom_minimum_size.x = 44
	hdr.add_child(pad_left)
	var title_l := UIKit.label(_t("no_ads_offer_title"), UITheme.FONT_H2 + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_l)
	hdr.add_child(UIKit.icon_button("close", _t("not_now"), try_dismiss, 44))
	outer.add_child(hdr)

	outer.add_child(UIKit.label(_t("no_ads_offer_body"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))

	var ready := IAPService.status == IAPService.Status.READY
	var starter_price := IAPService.price_text("starter_bundle") if ready else ""
	var remove_price := IAPService.price_text("remove_ads") if ready else ""
	var owns_no_ads := IAPService.has_entitlement("remove_ads")
	var first_focus: Control = null

	if starter_price != "" and not owns_no_ads:
		var contents := EconomyService.iap_contents("starter_bundle")
		var sb_card := PanelContainer.new()
		sb_card.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.GOLD, 0.14), 16, UITheme.GOLD.darkened(0.1), 3, 14))
		var sv := UIKit.vbox(8)
		sb_card.add_child(sv)
		var sh := UIKit.hbox(8)
		sh.alignment = BoxContainer.ALIGNMENT_CENTER
		sh.add_child(UIKit.chip(_t("best_value_badge"), "BadgeGold"))
		sh.add_child(UIKit.label(_t("product_starter_bundle"), UITheme.FONT_H2, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
		sv.add_child(sh)
		sv.add_child(UIKit.label(_t("no_ads_bundle_pitch", {
			"coins": int(contents.get("coins", 1500)),
			"hint": int(contents.get("hint", 5)),
			"shuffle": int(contents.get("shuffle", 5)),
			"undo": int(contents.get("undo", 10)),
		}), UITheme.FONT_SMALL, false, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER))
		var s_btn := UIKit.button(_t("buy_for", {"price": starter_price}), "gold", "large", func() -> void:
			if _busy:
				return
			_busy = true
			AnalyticsService.track("no_ads_offer_accepted")
			if not IAPService.purchase("starter_bundle"):
				_busy = false
				Router.toast(_t("shop_error")))
		sv.add_child(s_btn)
		first_focus = s_btn
		outer.add_child(sb_card)

	if remove_price != "" and not owns_no_ads:
		var ra_card := UIKit.panel("CardFlat")
		var rv := UIKit.vbox(8)
		ra_card.add_child(rv)
		rv.add_child(UIKit.label(_t("product_remove_ads"), UITheme.FONT_BODY + 2, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER))
		rv.add_child(UIKit.label(_t("no_ads_single_pitch"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
		var r_btn := UIKit.button(_t("buy_for", {"price": remove_price}), "green", "small", func() -> void:
			if _busy:
				return
			_busy = true
			AnalyticsService.track("no_ads_offer_accepted")
			if not IAPService.purchase("remove_ads"):
				_busy = false
				Router.toast(_t("shop_error")))
		rv.add_child(r_btn)
		if first_focus == null:
			first_focus = r_btn
		outer.add_child(ra_card)

	if not ready or (starter_price == "" and remove_price == ""):
		var fb := UIKit.panel("CardFlat")
		var fv := UIKit.vbox(8)
		fb.add_child(fv)
		var msg := _t("shop_connecting") if IAPService.status == IAPService.Status.CONNECTING else _t("shop_error")
		fv.add_child(UIKit.label(msg, UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
		if FeatureFlags.enabled("shop_enabled"):
			var shop_btn := UIKit.button(_t("shop"), "cream", "small", func() -> void:
				close("shop")
				Router.go("shop", {"from": "no_ads_" + _source}))
			fv.add_child(shop_btn)
			if first_focus == null:
				first_focus = shop_btn
		outer.add_child(fb)

	var dismiss_btn := UIKit.button(_t("not_now"), "cream", "small", try_dismiss)
	outer.add_child(dismiss_btn)
	UIKit.focus_initial.call_deferred(first_focus if first_focus != null else dismiss_btn)


func try_dismiss() -> void:
	close("dismiss")


func close(result: String = "close") -> void:
	if _closing:
		return
	_closing = true
	Router.pop_modal(self)
	closed.emit(result)
	queue_free()

class_name CrossPromoCard
extends PanelContainer
## Reusable UI card for Control Center remote cross-promotion campaigns.
## Supports LTR and RTL (Hebrew) layouts, non-blocking async appIconUrl loading,
## and never reports paid ad revenue.

signal campaign_opened(campaign_id: String)

var _campaign: Dictionary = {}
var _placement: String = "more_games"
var _on_opened: Callable = Callable()


static func create(campaign: Dictionary, placement: String = "more_games", on_opened: Callable = Callable()) -> PanelContainer:
	var script_res: GDScript = load("res://scripts/ui/CrossPromoCard.gd")
	var card: PanelContainer = script_res.new()
	card.setup(campaign, placement, on_opened)
	return card


func setup(campaign: Dictionary, placement: String = "more_games", on_opened: Callable = Callable()) -> void:
	_campaign = campaign.duplicate(true)
	_placement = placement
	_on_opened = on_opened
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()

	theme_type_variation = "CardFlat"
	layout_direction = Control.LAYOUT_DIRECTION_RTL if LocalizationService.is_rtl() else Control.LAYOUT_DIRECTION_LTR

	var cid := str(_campaign.get("campaignId", ""))
	var copy := CrossPromoService.localized_campaign_copy(_campaign)
	var app_name := str(_campaign.get("promotedAppName", ""))

	var v := UIKit.vbox(8)
	add_child(v)

	var row := UIKit.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	var disc := PanelContainer.new()
	disc.custom_minimum_size = Vector2(54, 54)
	disc.add_theme_stylebox_override("panel", UITheme.flat(UITheme.TEAL, 27, Color.TRANSPARENT, 0, 10))
	var icon_rect := UIKit.texrect(ContentService.icon("sparkle", true), Vector2(30, 30))
	disc.add_child(icon_rect)
	row.add_child(disc)

	var icon_url := str(_campaign.get("appIconUrl", "")).strip_edges()
	if DisplayServer.get_name() != "headless" and icon_url.begins_with("https://"):
		_fetch_icon_async.call_deferred(icon_url, icon_rect)

	var info := UIKit.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_row := UIKit.hbox(6)
	name_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	name_row.add_child(UIKit.label(str(copy.get("title", app_name)), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false))
	info.add_child(name_row)

	var desc := str(copy.get("description", ""))
	if desc != "":
		info.add_child(UIKit.label(desc, UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(info)
	v.add_child(row)

	var cta_text := str(copy.get("cta", LocalizationService.t("open")))
	var action := UIKit.button(cta_text, "green", "small", func() -> void:
		if CrossPromoService.open_campaign(cid, _placement):
			campaign_opened.emit(cid)
			if _on_opened.is_valid():
				_on_opened.call())
	v.add_child(action)


func _fetch_icon_async(url: String, icon_rect: TextureRect) -> void:
	if not is_inside_tree():
		return
	var req := HTTPRequest.new()
	req.timeout = 5.0
	add_child(req)
	var err := req.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		return
	var res: Array = await req.request_completed
	req.queue_free()
	if res.size() < 4 or int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return
	var code := int(res[1])
	if code < 200 or code >= 300:
		return
	var buf: PackedByteArray = res[3]
	if buf.is_empty():
		return
	var img := Image.new()
	if img.load_png_from_buffer(buf) != OK and img.load_webp_from_buffer(buf) != OK and img.load_jpg_from_buffer(buf) != OK:
		return
	if img.is_empty() or not is_instance_valid(icon_rect):
		return
	icon_rect.texture = ImageTexture.create_from_image(img)
	icon_rect.modulate = Color.WHITE

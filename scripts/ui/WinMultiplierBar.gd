class_name WinMultiplierBar
extends VBoxContainer
## Animated post-win coin multiplier bar: a needle oscillates across ×2 / ×3 / ×5 / ×3 / ×2
## segments. Tapping the Watch Ad button locks the current multiplier and pays the extra
## coins idempotently via EconomyService.grant() after the rewarded video completes.

signal multiplied(mult: int, total_coins: int)

const ZONES := [2, 3, 5, 3, 2]
const ZONE_COLORS := [UITheme.TEAL, UITheme.VIOLET, UITheme.GOLD, UITheme.VIOLET, UITheme.TEAL]
const BAR_HEIGHT := 38.0
const REDUCED_POS := 0.3  ## middle of zone 1 (×3)

var base_coins: int = 0
var grant_id: String = ""

var _t: float = 0.0
var _pos: float = 0.5
var _frozen: bool = false
var _done: bool = false
var _locked_mult: int = 2
var _last_btn_mult: int = -1
var _bar: Control
var _btn: Button


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(360, BAR_HEIGHT + 10.0)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	add_child(_bar)

	_btn = UIKit.button("", "violet", "large", _on_pressed)
	add_child(_btn)


func _ready() -> void:
	if AccessibilityService.reduced_motion():
		_pos = REDUCED_POS
		set_process(false)
	else:
		set_process(true)
	_update_btn()
	_bar.queue_redraw()


func _exit_tree() -> void:
	if AdsService.rewarded_result.is_connected(_on_rewarded_result):
		AdsService.rewarded_result.disconnect(_on_rewarded_result)


func setup(p_base_coins: int, p_grant_id: String) -> void:
	base_coins = maxi(0, p_base_coins)
	grant_id = p_grant_id
	_last_btn_mult = -1
	if AccessibilityService.reduced_motion():
		_pos = REDUCED_POS
	_update_btn()
	if is_instance_valid(_bar):
		_bar.queue_redraw()


static func zone_index_for(pos: float) -> int:
	return clampi(int(floor(clampf(pos, 0.0, 0.9999) * ZONES.size())), 0, ZONES.size() - 1)


func current_mult() -> int:
	return ZONES[zone_index_for(_pos)]


func _process(delta: float) -> void:
	if _frozen or _done:
		return
	if AccessibilityService.reduced_motion():
		_pos = REDUCED_POS
		set_process(false)
		_update_btn()
		_bar.queue_redraw()
		return
	_t += delta
	_pos = 0.5 + 0.5 * sin(_t * 3.4)
	_update_btn()
	_bar.queue_redraw()


func _update_btn() -> void:
	if not is_instance_valid(_btn):
		return
	var mult := current_mult()
	if mult == _last_btn_mult:
		return
	_last_btn_mult = mult
	var total := base_coins * mult
	_btn.text = LocalizationService.t("watch_ad_multiply", {
		"mult": mult,
		"coins": LocalizationService.format_number(total),
	})


func _draw_bar() -> void:
	var w := _bar.size.x
	var h := BAR_HEIGHT
	var top := 8.0
	if w <= 4.0:
		return
	var n := ZONES.size()
	var seg_w := w / float(n)
	var active := zone_index_for(_pos)
	for i in n:
		var rx := float(i) * seg_w
		var rw := seg_w - (2.0 if i < n - 1 else 0.0)
		var col: Color = ZONE_COLORS[i]
		if i == active:
			col = col.lightened(0.14)
		else:
			col = col.darkened(0.08)
		var rect := Rect2(rx, top, rw, h)
		_bar.draw_rect(rect, col, true)
		if i == active:
			_bar.draw_rect(rect.grow(-1.0), Color.WHITE, false, 2.5)
		var label_str := "×%d" % ZONES[i]
		var fg := UITheme.NAVY if ZONES[i] == 5 else Color.WHITE
		var font := UITheme.font_bold
		var fs := UITheme.FONT_BODY
		if font != null:
			var text_sz := font.get_string_size(label_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var tx := rx + (rw - text_sz.x) * 0.5
			var ty := top + (h + text_sz.y * 0.65) * 0.5
			_bar.draw_string(font, Vector2(tx, ty), label_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)
	# Outer frame
	_bar.draw_rect(Rect2(0.0, top, w, h), UITheme.NAVY, false, 2.0)
	# Moving pointer needle + top triangle
	var px := clampf(_pos * w, 4.0, w - 4.0)
	_bar.draw_line(Vector2(px, top - 2.0), Vector2(px, top + h + 2.0), Color.WHITE, 4.0)
	_bar.draw_line(Vector2(px, top - 2.0), Vector2(px, top + h + 2.0), UITheme.NAVY, 1.5)
	var tri := PackedVector2Array([
		Vector2(px - 7.0, 0.0),
		Vector2(px + 7.0, 0.0),
		Vector2(px, top + 2.0),
	])
	_bar.draw_colored_polygon(tri, UITheme.GOLD)


func _on_pressed() -> void:
	if _frozen or _done or base_coins <= 0 or grant_id == "":
		return
	_frozen = true
	if is_instance_valid(_btn):
		_btn.disabled = true
	AudioService.play("tap")
	_locked_mult = current_mult()
	var extra_coins := base_coins * (_locked_mult - 1)
	if not AdsService.rewarded_result.is_connected(_on_rewarded_result):
		AdsService.rewarded_result.connect(_on_rewarded_result)
	AdsService.show_rewarded("win_double", grant_id, EconomyService.grant.bind(grant_id, {"coins": extra_coins}, "ad_win_double"))


func _on_rewarded_result(placement: String, status: String) -> void:
	if placement != "win_double":
		return
	if AdsService.rewarded_result.is_connected(_on_rewarded_result):
		AdsService.rewarded_result.disconnect(_on_rewarded_result)
	if status == "granted":
		_done = true
		set_process(false)
		var extra_coins := base_coins * (_locked_mult - 1)
		var total_coins := base_coins * _locked_mult
		if is_instance_valid(_bar):
			_bar.visible = false
		if is_instance_valid(_btn):
			_btn.visible = false
		var wrap := HBoxContainer.new()
		wrap.alignment = BoxContainer.ALIGNMENT_CENTER
		wrap.add_child(UIKit.chip("+%s" % LocalizationService.format_number(extra_coins), "BadgeGold"))
		add_child(wrap)
		AudioService.play("reward")
		multiplied.emit(_locked_mult, total_coins)
	elif status == "not_completed" or status == "busy":
		_frozen = false
		if is_instance_valid(_btn):
			_btn.disabled = false
	else:
		if status != "duplicate":
			Router.toast(LocalizationService.t("ad_unavailable"))
		visible = false

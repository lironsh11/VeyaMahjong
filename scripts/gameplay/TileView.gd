class_name TileView
extends Control
## Visual for one tile slot. Purely presentational: it never receives input itself
## (BoardView hit-tests logically) and never changes rules state.
##
## The tile itself (contact shadow, right side, face) is ONE canvas item, `body`, that draws its
## parts with per-part colours. With a TextureRect per part, each part's own self_modulate broke
## the Compatibility renderer's batching (about four draw calls per tile, ~520 on a 136-tile
## board); drawn this way a whole board batches into a couple of draw calls. The overlays below
## stay TextureRects: they are hidden except on the few tiles being hinted, dimmed or matched.

## Contact shadow of a raised tile (layer > 0) on the tiles below it, in tile widths: a dark copy
## of the tile peeking out past its right and bottom sides. It makes the layers read at a glance;
## same-layer neighbours are drawn later and simply cover it.
const DEPTH_SHADOW_OFFSET := Vector2(BoardFit.SIDE.x + 0.035, 0.06)
const DEPTH_SHADOW_COLOR := Color(0.03, 0.10, 0.07, 0.42)
## The right side (BoardFit.SIDE.x; the art paints only the bottom side): two tinted copies of the
## tile under its face, shifted right, show an ivory lip and the jade back like the bottom band.
## The tints turn the art's tan rim into the band's colours, a little darker than the face.
const SIDE_LIP_SHARE := 0.4
const SIDE_LIP_TINT := Color(0.88, 0.86, 0.80)
const SIDE_BACK_TINT := Color(0.06, 0.48, 0.55)
## Brightness of a tile per layer below the board's top layer.
const LAYER_SHADE_STEP := 0.06
const LAYER_SHADE_MIN := 0.84
## One tile's flip from its back to its face when a board is dealt.
const DEAL_FLIP_S := 0.22


class TileBody extends Control:
	## Shadow, right side and face of one tile, drawn in one item (see the class doc above).
	var tex: Texture2D
	var face_color := Color.WHITE
	var side_shade := Color.WHITE
	var shadow_on := false
	var golden_border := false

	func _draw() -> void:
		if tex == null:
			return
		var r := Rect2(Vector2.ZERO, size)
		var w := size.x
		if shadow_on:
			draw_texture_rect(tex, Rect2(DEPTH_SHADOW_OFFSET * w, r.size), false, DEPTH_SHADOW_COLOR)
		draw_texture_rect(tex, Rect2(Vector2(BoardFit.SIDE.x * w, 0.0), r.size), false, SIDE_BACK_TINT * side_shade)
		draw_texture_rect(tex, Rect2(Vector2(BoardFit.SIDE.x * SIDE_LIP_SHARE * w, 0.0), r.size), false, SIDE_LIP_TINT * side_shade)
		draw_texture_rect(tex, r, false, face_color)
		if golden_border:
			var face_r := Rect2(BoardFit.BODY.position * size, Vector2(BoardFit.FACE.x * size.x, BoardFit.FACE_FRAC * size.y))
			draw_rect(face_r.grow(-1.5), Color("E0A12E", 0.95), false, 3.0)
			draw_rect(face_r.grow(-3.0), Color("FFF0A6", 0.75), false, 1.5)


var index: int = -1
var body: TileBody           ## first child: the tile under every overlay
var ring: TextureRect        ## "selected" overlay
var hint_ring: TextureRect   ## "hint" overlay
var blocked_ov: TextureRect  ## covered tiles when "highlight free tiles" is on
var match_ov: TextureRect    ## flashes as a matched pair leaves
var pressed_ov: TextureRect  ## tap feedback on a blocked tile
var base_pos: Vector2 = Vector2.ZERO
var gone: bool = false
var _high_contrast: bool = false
var _layer_shade := Color.WHITE
var _tw: Tween
var _hint_tw: Tween
var _mystery_tw: Tween
var _back_rect: TextureRect  ## the tile back while a deal flip is pending (BoardView.play_deal)
var golden_on: bool = false
var mystery_hidden: bool = false
var _golden_badge: TextureRect
var _mystery_ov: Panel
var _mystery_label: Label


func setup(p_index: int, tex: Texture2D, sprite_size: Vector2, hi_res: bool) -> void:
	index = p_index
	# Board visuals never mirror. Note: in an RTL locale Godot mirrors a control's position if it
	# is set before the control is attached, so children are always attached first.
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = sprite_size
	pivot_offset = sprite_size * 0.5
	body = TileBody.new()
	add_child(body)  # attach BEFORE positioning (RTL locales would otherwise mirror the offset)
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.tex = tex
	# Overlays share the tile's slot geometry, so they simply cover the whole tile.
	blocked_ov = _layer()
	pressed_ov = _layer()
	match_ov = _layer()
	ring = _layer()
	hint_ring = _layer()
	set_overlay_res(hi_res)


func _layer() -> TextureRect:
	var r := TextureRect.new()
	add_child(r)  # attach BEFORE positioning (RTL locales would otherwise mirror the offset)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.visible = false
	return r


func set_overlay_res(hi_res: bool) -> void:
	blocked_ov.texture = ContentService.tile_overlay("blocked", hi_res)
	pressed_ov.texture = ContentService.tile_overlay("pressed", hi_res)
	match_ov.texture = ContentService.tile_overlay("match", hi_res)
	ring.texture = ContentService.tile_overlay("selected", hi_res)
	hint_ring.texture = ContentService.tile_overlay("hint", hi_res)


func set_texture(tex: Texture2D) -> void:
	body.tex = tex
	body.queue_redraw()


func set_depth_shadow(on: bool) -> void:
	body.shadow_on = on
	body.queue_redraw()


func set_dimmed(on: bool, high_contrast: bool) -> void:
	blocked_ov.visible = on
	_high_contrast = high_contrast
	_apply_tint()


func _apply_tint() -> void:
	## The pack's selected/hint rings are thin at phone tile sizes, so the face also takes a
	## light tint (gold = selected, jade = hint). High contrast darkens blocked faces too.
	var c := _layer_shade
	if ring.visible:
		c = Color(1.0, 0.94, 0.78)
	elif hint_ring.visible:
		c = Color(0.82, 1.0, 0.94)
	elif blocked_ov.visible and _high_contrast:
		c = Color(0.72, 0.74, 0.78) * _layer_shade
	elif golden_on:
		c = Color(1.0, 0.95, 0.78) * _layer_shade
	if c != body.face_color or _layer_shade != body.side_shade or golden_on != body.golden_border:
		body.face_color = c
		body.side_shade = _layer_shade
		body.golden_border = golden_on
		body.queue_redraw()


func set_layer_depth(below_top: int) -> void:
	## Tiles on lower layers are drawn slightly darker, so the top of every stack stands out
	## (it says how high a tile sits, not whether it is free).
	var v := maxf(LAYER_SHADE_MIN, 1.0 - LAYER_SHADE_STEP * below_top)
	_layer_shade = Color(v, v, v * 0.97)
	_apply_tint()


func _kill() -> void:
	if _tw and _tw.is_valid():
		_tw.kill()
	if _back_rect != null:
		# A deal flip cut short (the tile was tapped, hinted, matched...) ends face-up.
		_back_rect.queue_free()
		_back_rect = null
		scale = Vector2.ONE


func show_back(back_tex: Texture2D) -> void:
	## Covers the tile body with a tile back (a board about to be dealt, BoardView.play_deal).
	_kill()
	_back_rect = TextureRect.new()
	add_child(_back_rect)  # attach BEFORE positioning (RTL locales would otherwise mirror the offset)
	_back_rect.texture = back_tex
	_back_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_back_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_back_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fit_back()


func fit_back() -> void:
	if _back_rect != null:
		_back_rect.position = BoardView.BODY.position * size
		_back_rect.size = BoardView.BODY.size * size
		_back_rect.self_modulate = _layer_shade
		_back_rect.z_index = 2
	fit_special()


func set_golden(on: bool) -> void:
	golden_on = on
	if on and _golden_badge == null:
		_golden_badge = TextureRect.new()
		add_child(_golden_badge)  # attach BEFORE positioning (RTL safety)
		_golden_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_golden_badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_golden_badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_golden_badge.texture = ContentService.tex("ui/rewards/star.png")
		_golden_badge.modulate = Color("FFE48A")
	if _golden_badge != null:
		_golden_badge.visible = on and not gone
		fit_special()
	_apply_tint()


func set_mystery(hidden: bool, animate: bool = true) -> void:
	var was_hidden := mystery_hidden
	mystery_hidden = hidden
	if hidden and _mystery_ov == null:
		_mystery_ov = Panel.new()
		add_child(_mystery_ov)  # attach BEFORE positioning (RTL safety)
		_mystery_ov.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("224C56", 0.94)
		sb.border_color = Color("86D0CC", 0.85)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(6)
		_mystery_ov.add_theme_stylebox_override("panel", sb)
		_mystery_label = Label.new()
		_mystery_label.text = "?"
		_mystery_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_mystery_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_mystery_label.add_theme_color_override("font_color", Color("E8FAF8", 0.92))
		_mystery_label.add_theme_font_override("font", UITheme.font_bold)
		_mystery_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mystery_ov.add_child(_mystery_label)
		_mystery_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _mystery_ov == null:
		return
	if _mystery_tw and _mystery_tw.is_valid():
		_mystery_tw.kill()
	if hidden and not gone:
		fit_special()
		_mystery_ov.visible = true
		_mystery_ov.modulate.a = 1.0
		_mystery_ov.scale = Vector2.ONE
		if _back_rect != null:
			move_child(_back_rect, -1)
	elif was_hidden and not hidden and _mystery_ov.visible and animate and not AccessibilityService.reduced_motion():
		_mystery_ov.pivot_offset = _mystery_ov.size * 0.5
		_mystery_tw = _mystery_ov.create_tween().set_parallel(true)
		_mystery_tw.tween_property(_mystery_ov, "modulate:a", 0.0, 0.22).set_ease(Tween.EASE_OUT)
		_mystery_tw.tween_property(_mystery_ov, "scale", Vector2(1.12, 1.12), 0.22).set_ease(Tween.EASE_OUT)
		_mystery_tw.chain().tween_callback(func() -> void:
			if is_instance_valid(_mystery_ov):
				_mystery_ov.visible = false
				_mystery_ov.scale = Vector2.ONE)
	else:
		_mystery_ov.visible = false
		_mystery_ov.modulate.a = 1.0
		_mystery_ov.scale = Vector2.ONE


func fit_special() -> void:
	if size.x <= 0.0:
		return
	var face_pos := BoardFit.BODY.position * size
	var face_size := Vector2(BoardFit.FACE.x * size.x, BoardFit.FACE_FRAC * size.y)
	if _golden_badge != null:
		var badge_px := clampf(size.x * 0.25, 14.0, 26.0)
		_golden_badge.size = Vector2(badge_px, badge_px)
		_golden_badge.position = Vector2(face_pos.x + face_size.x - badge_px - 2.0, face_pos.y + 2.0)
	if _mystery_ov != null:
		_mystery_ov.position = face_pos + Vector2(2.0, 2.0)
		_mystery_ov.size = (face_size - Vector2(4.0, 4.0)).max(Vector2(8.0, 8.0))
		_mystery_ov.pivot_offset = _mystery_ov.size * 0.5
		if _mystery_label != null:
			_mystery_label.add_theme_font_size_override("font_size", maxi(14, int(face_size.y * 0.48)))


func flip_to_face(delay: float) -> void:
	## Turns a tile shown by show_back() face-up after `delay` seconds.
	if _back_rect == null:
		return
	if _tw and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_interval(delay)
	_tw.tween_property(self, "scale:x", 0.0, DEAL_FLIP_S * 0.5).set_ease(Tween.EASE_IN)
	_tw.tween_callback(func() -> void:
		if _back_rect != null:
			_back_rect.queue_free()
			_back_rect = null)
	_tw.tween_property(self, "scale:x", 1.0, DEAL_FLIP_S * 0.5).set_ease(Tween.EASE_OUT)


func set_selected(on: bool, animate: bool) -> void:
	ring.visible = on
	_apply_tint()
	# Free tiles are never covered, so drawing them above neighbours is visually safe.
	z_index = 1 if (on or hint_ring.visible) else 0
	_kill()
	var target_pos := base_pos + (Vector2(0, -4) if on else Vector2.ZERO)
	var target_scale := Vector2(1.04, 1.04) if on else Vector2.ONE
	if animate:
		_tw = create_tween().set_parallel(true)
		_tw.tween_property(self, "position", target_pos, 0.09)
		_tw.tween_property(self, "scale", target_scale, 0.09)
	else:
		position = base_pos
		scale = Vector2.ONE


func set_hint(on: bool, animate: bool) -> void:
	if hint_ring == null:
		return
	hint_ring.visible = on
	_apply_tint()
	z_index = 1 if (on or ring.visible) else 0
	if _hint_tw and _hint_tw.is_valid():
		_hint_tw.kill()
	hint_ring.modulate.a = 1.0
	if on and animate:
		_hint_tw = create_tween().set_loops(4)
		_hint_tw.tween_property(hint_ring, "modulate:a", 0.35, 0.45)
		_hint_tw.tween_property(hint_ring, "modulate:a", 1.0, 0.45)


func play_remove(animate: bool) -> void:
	gone = true
	ring.visible = false
	hint_ring.visible = false
	blocked_ov.visible = false
	if _golden_badge != null:
		_golden_badge.visible = false
	if _mystery_ov != null:
		_mystery_ov.visible = false
	_apply_tint()
	match_ov.visible = true
	z_index = 0
	_kill()
	if not animate:
		_tw = create_tween()
		_tw.tween_property(self, "modulate:a", 0.0, 0.09)
		_tw.tween_callback(_hide_removed)
		return
	_tw = create_tween()
	_tw.tween_property(self, "scale", Vector2(1.08, 1.08), 0.06)
	_tw.tween_property(self, "scale", Vector2(0.55, 0.55), 0.16).set_ease(Tween.EASE_IN)
	_tw.parallel().tween_property(self, "modulate:a", 0.0, 0.16)
	_tw.tween_callback(_hide_removed)


func _hide_removed() -> void:
	match_ov.visible = false
	hide()


func lift_off() -> void:
	## Picked into the tray: the tray draws the flight, so this copy vanishes at once.
	gone = true
	_kill()
	if ring == null:
		hide()
		return
	ring.visible = false
	hint_ring.visible = false
	blocked_ov.visible = false
	match_ov.visible = false
	if _golden_badge != null:
		_golden_badge.visible = false
	if _mystery_ov != null:
		_mystery_ov.visible = false
	_apply_tint()
	z_index = 0
	position = base_pos
	scale = Vector2.ONE
	hide()


func play_restore(animate: bool) -> void:
	gone = false
	_kill()
	match_ov.visible = false
	if _golden_badge != null:
		_golden_badge.visible = golden_on
	show()
	position = base_pos
	scale = Vector2.ONE
	if animate:
		modulate.a = 0.0
		_tw = create_tween()
		_tw.tween_property(self, "modulate:a", 1.0, 0.14)
	else:
		modulate.a = 1.0


func play_blocked(animate: bool) -> void:
	_kill()
	position = base_pos
	pressed_ov.visible = true
	_tw = create_tween()
	if animate:
		for dx in [-6.0, 6.0, -4.0, 3.0, 0.0]:
			_tw.tween_property(self, "position:x", base_pos.x + dx, 0.035)
	else:
		# Reduced motion: brief static tint instead of a shake.
		body.modulate = Color(1.0, 0.75, 0.75)
		_tw.tween_interval(0.25)
	_tw.tween_callback(func() -> void:
		body.modulate = Color.WHITE
		pressed_ov.visible = false)

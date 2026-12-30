class_name StandingDialog
extends Control
## Player Standing & 50-Player Division Leaderboard modal.
## Shows global percentile, current league progress, editable local nickname & Mahjong tile
## avatar, 6 league tabs, and the full 50-player bracket auto-scrolled to the player's row.

signal closed(result: String)

var _allow_play_cta: bool = false
var _selected_div: int = -1
var _closing: bool = false
var _editing_name: bool = false
var _name_input: LineEdit = null
var _scroll: ScrollContainer = null
var _you_row: Control = null


static func open(parent: Node, allow_play_cta: bool = false) -> StandingDialog:
	var d := StandingDialog.new()
	d._allow_play_cta = allow_play_cta
	parent.add_child(d)
	Router.push_modal(d)
	return d


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 120
	_selected_div = StandingService.current_division_index()
	if not StandingService.standing_changed.is_connected(_on_standing_changed):
		StandingService.standing_changed.connect(_on_standing_changed)
	_rebuild()


func _exit_tree() -> void:
	if StandingService.standing_changed.is_connected(_on_standing_changed):
		StandingService.standing_changed.disconnect(_on_standing_changed)


func _on_standing_changed() -> void:
	if is_inside_tree() and not _closing:
		_rebuild.call_deferred()


func _t(key: String, args: Dictionary = {}) -> String:
	return LocalizationService.t(key, args)


func _rebuild() -> void:
	_you_row = null
	_scroll = null
	for c in get_children():
		remove_child(c)
		c.queue_free()

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.1, 0.16, 0.58)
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
	var panel_w := minf(496.0, maxf(310.0, vp.x - 24.0))
	var scroll_h := clampf(vp.y * 0.37, 200.0, 340.0)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "Dialog"
	panel.custom_minimum_size = Vector2(panel_w, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var outer := UIKit.vbox(8)
	panel.add_child(outer)

	# Header
	var hdr := UIKit.hbox(8)
	hdr.add_child(UIKit.spacer(0, false))
	hdr.get_child(0).custom_minimum_size.x = 44
	var title_l := UIKit.label(_t("standing_title"), UITheme.FONT_H2 + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER, false)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_l)
	hdr.add_child(UIKit.icon_button("close", _t("cancel"), try_dismiss, 44))
	outer.add_child(hdr)

	# Hero standing summary card
	outer.add_child(_build_hero_card())

	# 6-Division selector grid (3x2)
	var active_div := StandingService.current_division_index()
	if _selected_div < 0 or _selected_div >= StandingService.division_count():
		_selected_div = active_div
	outer.add_child(_build_division_tabs(active_div))

	# Locked division hint if previewing a higher league
	if _selected_div > active_div:
		var req_pts := int(StandingService.division_def(_selected_div).min_pts)
		var lock_note := UIKit.label(
			_t("standing_div_locked_note", {"pts": LocalizationService.format_number(req_pts)}),
			UITheme.FONT_SMALL - 2, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER)
		outer.add_child(lock_note)

	# Scrollable 50-player leaderboard table
	var table_box := UIKit.vbox(6)
	table_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows := StandingService.division_table(_selected_div)
	for entry in rows:
		var r_ctrl := _build_row(entry)
		table_box.add_child(r_ctrl)
		if bool(entry.get("is_you", false)):
			_you_row = r_ctrl

	_scroll = UIKit.scroll(table_box)
	_scroll.custom_minimum_size = Vector2(0, scroll_h)
	outer.add_child(_scroll)

	# Transparent offline benchmark disclosure
	var note_lbl := UIKit.label(_t("standing_offline_note"), UITheme.FONT_SMALL - 4, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER)
	outer.add_child(note_lbl)

	# Footer actions
	var next_lvl := GameState.next_level(ContentService.level_count())
	var can_play := _allow_play_cta and not GameState.is_level_completed(ContentService.level_count())
	if can_play:
		var act_row := UIKit.hbox(8)
		var play_btn := UIKit.button(_t("standing_play_climb", {"level": LocalizationService.format_number(next_lvl)}), "green", "small", func() -> void:
			_close("play"))
		play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		act_row.add_child(play_btn)
		var ok_btn := UIKit.button(_t("ok"), "cream", "small", try_dismiss)
		ok_btn.custom_minimum_size.x = 104
		act_row.add_child(ok_btn)
		outer.add_child(act_row)
		UIKit.focus_initial.call_deferred(play_btn)
	else:
		var close_btn := UIKit.button(_t("ok"), "green", "small", try_dismiss)
		outer.add_child(close_btn)
		UIKit.focus_initial.call_deferred(close_btn)

	if _you_row != null and _scroll != null:
		_scroll_to_you.call_deferred()


func _build_hero_card() -> Control:
	var pts := StandingService.harmony_points()
	var active_div := StandingService.division_index_for_points(pts)
	var div_def := StandingService.division_def(active_div)
	var rank := StandingService.player_rank_in_division(pts)
	var top_pct := StandingService.top_percent(pts)
	var ahead_pct := StandingService.ahead_percent(pts)
	var goal := StandingService.next_goal(pts)

	var summary := UIKit.panel("CardFlat")
	var sv := UIKit.vbox(6)
	summary.add_child(sv)

	var profile_row := UIKit.hbox(8)
	profile_row.alignment = BoxContainer.ALIGNMENT_CENTER

	# Tappable Mahjong tile avatar button (cycles through 8 tiles)
	var av_btn := Button.new()
	av_btn.theme_type_variation = "FlatTool"
	av_btn.custom_minimum_size = Vector2(46, 56)
	av_btn.focus_mode = Control.FOCUS_ALL
	var av_bg := Panel.new()
	av_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	av_bg.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.IVORY, 0.98), 10, UITheme.GOLD, 2, 2))
	av_btn.add_child(av_bg)
	var av_center := CenterContainer.new()
	av_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	av_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	av_center.add_child(UIKit.texrect(ContentService.tile_texture(ProgressionService.equipped_theme(), StandingService.player_avatar(), false), Vector2(36, 46)))
	av_btn.add_child(av_center)
	AccessibilityService.set_access_name(av_btn, _t("standing_change_avatar"))
	av_btn.pressed.connect(func() -> void:
		AudioService.play("soft_pop")
		StandingService.cycle_player_avatar())
	profile_row.add_child(av_btn)

	# Name & League rank column
	var info_col := UIKit.vbox(2)
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_row := UIKit.hbox(6)
	name_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var pname := UIKit.label(StandingService.player_display_name(), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false)
	UIKit.fit_label(pname, 150.0, UITheme.FONT_BODY, 14)
	name_row.add_child(pname)
	var edit_btn := UIKit.button(_t("standing_edit_name_btn"), "cream", "small", func() -> void:
		_editing_name = not _editing_name
		_rebuild())
	edit_btn.custom_minimum_size = Vector2(0, 32)
	edit_btn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL - 3)
	name_row.add_child(edit_btn)
	info_col.add_child(name_row)

	var league_line := UIKit.label(
		_t("standing_league_rank", {"league": _t(str(div_def.name_key)), "rank": LocalizationService.format_number(rank)}),
		UITheme.FONT_SMALL, true, UITheme.TEAL.darkened(0.32), HORIZONTAL_ALIGNMENT_LEFT, false)
	UIKit.fit_label(league_line, 210.0, UITheme.FONT_SMALL, 12)
	info_col.add_child(league_line)
	profile_row.add_child(info_col)

	# Global Percentile badge column
	var pct_col := UIKit.vbox(2)
	pct_col.alignment = BoxContainer.ALIGNMENT_CENTER
	pct_col.add_child(UIKit.chip(_t("standing_top_pct_badge", {"pct": LocalizationService.format_number(top_pct)}), "BadgeGold"))
	var ahead_lbl := UIKit.label(_t("standing_ahead_short", {"pct": LocalizationService.format_number(ahead_pct)}), UITheme.FONT_SMALL - 3, true, UITheme.GREEN.darkened(0.2), HORIZONTAL_ALIGNMENT_CENTER, false)
	pct_col.add_child(ahead_lbl)
	profile_row.add_child(pct_col)

	sv.add_child(profile_row)

	# Optional inline nickname editor
	if _editing_name:
		var edit_row := UIKit.hbox(6)
		_name_input = UIKit.text_field(_t("standing_name_placeholder"), 16)
		_name_input.text = StandingService.player_nickname()
		_name_input.custom_minimum_size.y = 48
		edit_row.add_child(_name_input)
		var save_btn := UIKit.button(_t("standing_save_name"), "green", "small", _save_nickname)
		save_btn.custom_minimum_size = Vector2(88, 48)
		edit_row.add_child(save_btn)
		sv.add_child(edit_row)
		_name_input.text_submitted.connect(func(_txt: String) -> void: _save_nickname())

	# Harmony points + League progress bar + Next target motivation
	var pts_row := UIKit.hbox(6)
	var pts_lbl := UIKit.label(_t("standing_harmony_pts", {"pts": LocalizationService.format_number(pts)}), UITheme.FONT_SMALL, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_LEFT, false)
	pts_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pts_row.add_child(pts_lbl)

	var goal_txt := _goal_text(goal)
	var goal_lbl := UIKit.label(goal_txt, UITheme.FONT_SMALL - 1, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_RIGHT, false)
	UIKit.fit_label(goal_lbl, 240.0, UITheme.FONT_SMALL - 1, 11)
	pts_row.add_child(goal_lbl)
	sv.add_child(pts_row)

	var dprog := StandingService.division_progress(pts)
	var pb := UIKit.progress_bar(dprog.x, dprog.y, 12)
	pb.theme_type_variation = "ProgressGreen"
	sv.add_child(pb)

	return summary


func _goal_text(goal: Dictionary) -> String:
	var kind := str(goal.get("kind", "rival"))
	var need := LocalizationService.format_number(int(goal.get("points_needed", 0)))
	if kind == "rival":
		return _t("standing_next_rival", {
			"pts": need,
			"rank": LocalizationService.format_number(int(goal.get("rank", 1))),
			"name": str(goal.get("name", "")),
		})
	if kind == "promote":
		var ndiv := StandingService.division_def(int(goal.get("next_div_idx", 0)))
		return _t("standing_next_league", {
			"pts": need,
			"league": _t(str(ndiv.name_key)),
		})
	return _t("standing_champion")


func _build_division_tabs(active_div: int) -> Control:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	for i in StandingService.division_count():
		var d := StandingService.division_def(i)
		var label_txt := _t(str(d.name_key) + "_short")
		if i < active_div:
			label_txt = label_txt + " ✓"
		var idx := i
		var b := UIKit.tab_button(label_txt, i == _selected_div, func() -> void:
			_selected_div = idx
			_rebuild())
		b.custom_minimum_size = Vector2(0, 44)
		b.add_theme_font_size_override("font_size", UITheme.FONT_SMALL - 2)
		if i > active_div:
			b.icon = UITheme.scaled_tex("ui/icons/emerald/lock.png", 0.22)
		grid.add_child(b)
	return grid


func _build_row(entry: Dictionary) -> Control:
	var rank := int(entry.get("rank", 50))
	var is_you := bool(entry.get("is_you", false))
	var rname := str(entry.get("name", ""))
	var av := str(entry.get("avatar", "flower_plum"))
	var pts := int(entry.get("points", 0))

	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_PASS

	var bg := Color(UITheme.IVORY, 0.94)
	var border := Color("E8CFA0")
	var bw := 1
	if is_you:
		bg = Color(UITheme.GREEN, 0.16)
		border = UITheme.GOLD.darkened(0.08)
		bw = 2
	elif rank == 1:
		bg = Color(UITheme.GOLD, 0.22)
		border = UITheme.GOLD.darkened(0.15)
		bw = 2
	elif rank <= 3:
		bg = Color(UITheme.TEAL, 0.10)
		border = Color(UITheme.TEAL, 0.45)

	p.add_theme_stylebox_override("panel", UITheme.flat(bg, 12, border, bw, 7))

	var row := UIKit.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)

	# Rank pill (#1, #2, #3 get medal colours)
	var rank_pill := PanelContainer.new()
	rank_pill.custom_minimum_size = Vector2(44, 30)
	rank_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_col := Color(UITheme.NAVY, 0.10)
	var pill_fg := UITheme.NAVY
	if rank == 1:
		pill_col = Color("F4C568")
	elif rank == 2:
		pill_col = Color("C8D6E5")
	elif rank == 3:
		pill_col = Color("E5A97C")
	elif is_you:
		pill_col = UITheme.GREEN
		pill_fg = Color.WHITE
	rank_pill.add_theme_stylebox_override("panel", UITheme.flat(pill_col, 8, Color.TRANSPARENT, 0, 4))
	var r_lbl := UIKit.label("#" + LocalizationService.format_number(rank), UITheme.FONT_SMALL - 1, true, pill_fg, HORIZONTAL_ALIGNMENT_CENTER, false)
	r_lbl.text_direction = Control.TEXT_DIRECTION_LTR
	rank_pill.add_child(r_lbl)
	row.add_child(rank_pill)

	# Mahjong tile avatar
	row.add_child(UIKit.texrect(ContentService.tile_texture(ProgressionService.equipped_theme(), av, false), Vector2(26, 34)))

	# Player name (+ "You" badge when highlighted)
	var name_lbl := UIKit.label(rname, UITheme.FONT_BODY - 1, is_you or rank <= 3, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.clip_text = true
	row.add_child(name_lbl)

	if is_you and StandingService.player_nickname() != "":
		row.add_child(UIKit.chip(_t("standing_you"), "BadgeGreen"))

	# Harmony score
	var pts_color := UITheme.GREEN.darkened(0.25) if is_you else UITheme.NAVY
	var pts_lbl := UIKit.label(LocalizationService.format_number(pts), UITheme.FONT_BODY - 1, true, pts_color, HORIZONTAL_ALIGNMENT_RIGHT, false)
	pts_lbl.custom_minimum_size.x = 58
	row.add_child(pts_lbl)

	return p


func _save_nickname() -> void:
	if _name_input != null and is_instance_valid(_name_input):
		StandingService.set_player_nickname(_name_input.text)
	_editing_name = false
	_rebuild()


func _scroll_to_you() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(_you_row) or not is_instance_valid(_scroll):
		return
	var y := _you_row.get_global_rect().position.y - _scroll.get_global_rect().position.y + _scroll.scroll_vertical
	_scroll.scroll_vertical = int(maxf(0.0, y - _scroll.size.y * 0.38))


func try_dismiss() -> void:
	_close("dismiss")


func _close(res: String) -> void:
	if _closing:
		return
	_closing = true
	Router.pop_modal(self)
	closed.emit(res)
	queue_free()

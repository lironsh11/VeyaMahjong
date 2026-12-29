extends Screen
## Main gameplay: minimal HUD with the score, the 4-slot tray, the board as the hero, and an
## icon+text toolbar (Shuffle / Hint / Undo) backed by the booster economy (EconomyService +
## AssistPolicy): each button shows how many the player owns; the first undos of a board, one
## rescue shuffle when the board is proven stuck, the first "send tiles back" after a full
## tray, rewinding to the last solvable point and restarting are free, so a board can never
## be locked behind a price. No timers gate anything; the optional clock is a personal
## statistic hidden by default.
##
## Params: {"mode": "level", "level": int, "restart": bool}  |  {"mode": "daily", "date": "YYYY-MM-DD"}
## If the saved active session matches the requested board it is resumed exactly.

var mode: String = "level"
var date: String = ""
var level: LevelDefinition
var session: GameSession
var controller: BoardController
var board: BoardView
var tray: TrayView
var _hud_tiles: Label
var _hud_score: Label
var _hud_streak: Control
var _hud_timer: Label
var _progress: ProgressBar
var _btn_undo: Button
var _btn_hint: Button
var _btn_shuffle: Button
var _btn_auto_finish: Button
var _auto_finish_row: Control
var _auto_finishing: bool = false
var _auto_finish_timer: Timer
var _banner: PanelContainer
var _banner_label: Label
var _won: bool = false
var _resumed: bool = false
var _dealt: bool = false
var _timer_accum: float = 0.0


func _ready() -> void:
	if not _init_session():
		Router.toast(LocalizationService.t("error_level_unavailable"))
		Router.replace.call_deferred("home")
		return
	# No bottom banner while playing: the board gets the whole screen (owner request).
	AdsService.set_banner_suppressed(true)
	set_meta("banner_suppressed", true)
	super._ready()
	EconomyService.inventory_changed.connect(_on_inventory_changed)
	if not AdsService.availability_changed.is_connected(_refresh_badges):
		AdsService.availability_changed.connect(_refresh_badges)
	if _counts_for_ads():
		AdsService.on_level_started()
	controller.start_clock()
	if has_meta("pre_level"):
		remove_meta("pre_level")
		_open_level_start.call_deferred()
	elif bool(GameState.data.ads.get("first_interstitial_offer_pending", false)):
		_maybe_open_no_ads_offer.call_deferred()
	AudioService.play_world_music(level.world if level.world != "" else "aurora_garden")
	ContentService.active_world = level.world
	ContentService.active_theme = ProgressionService.equipped_theme()
	set_process(true)


func _init_session() -> bool:
	var p := Router.params
	mode = str(p.get("mode", "level"))
	var saved := GameState.active_session()
	if p.get("resume", false) and not saved.is_empty():
		mode = str(saved.get("mode", "level"))
		p = {"mode": mode, "level": int(saved.get("level_id", 0)), "date": str(saved.get("key", "")).trim_prefix("daily:")}
	if mode == "daily":
		date = str(p.get("date", DailyService.today()))
		level = DailyService.board_cached(date)
		if level == null:
			level = DailyService.level_for_key("daily:" + date)
	else:
		level = ContentService.get_level(int(p.get("level", GameState.next_level(ContentService.level_count()))))
	if level == null:
		return false
	session = null
	if not p.get("restart", false) and str(saved.get("key", "")) == level.key:
		session = GameSession.restore(level, saved.get("session", {}))
		_resumed = session != null
	if session == null:
		if not saved.is_empty() and str(saved.get("key", "")) != level.key:
			_track("level_abandoned", {"level": int(saved.get("level_id", 0)), "progress_pct": 0})
		session = GameSession.start(level)
		if mode == "level":
			_start_fresh_attempt()
	controller = BoardController.new(session, mode)
	controller.won.connect(_on_won)
	controller.tray_failed.connect(_on_tray_failed)
	controller.matched.connect(_on_matched)
	controller.solvability.connect(_on_solvability)
	controller.hint_result.connect(_on_hint)
	controller.changed.connect(_refresh_hud)
	controller.blocked_tapped.connect(_on_blocked)
	controller.golden_pair_cleared.connect(_on_golden_pair_cleared)
	var saved_golden := PackedInt32Array()
	if _resumed and typeof(saved.get("golden_tiles")) == TYPE_ARRAY:
		saved_golden = PackedInt32Array(saved.get("golden_tiles", []))
	controller.init_special_tiles(saved_golden)
	if mode == "daily":
		_track("daily_started", {"date": date})
	else:
		_track("level_started", {"level": level.id, "world": level.world, "resumed": _resumed})
	controller.save()
	return true


func _start_fresh_attempt() -> void:
	## A new attempt at a level: a second fresh start of the same new level is a retry (it
	## ends the win streak). A running streak of 3+ gives this board a free extra slot.
	if ProgressionService.start_attempt(level.id):
		session.assists.retry = 1
	elif ProgressionService.streak_bonus_active() and not GameState.is_level_completed(level.id):
		session.add_slot()
		session.assists.streak_slot = 1
	if session.assists.streak_slot == 1 or (_economy_on() and EconomyService.count("extra_slot") > 0):
		set_meta("pre_level", true)


func _streak_applies() -> bool:
	## The streak only counts first clears of levels (never the daily or replays).
	return mode == "level" and not GameState.is_level_completed(level.id)


func build_background() -> void:
	var low := AccessibilityService.low_profile
	var bg := ContentService.world_bg(level.world if level.world != "" else "aurora_garden", "gameplay", low)
	var soften := bool(GameState.setting("soften_background")) or UITheme.high_contrast
	UIKit.fullscreen_bg(self, bg, 0.35 if soften else 0.06, Color(UITheme.NAVY) if soften else Color.WHITE)


func build() -> void:
	var root := UIKit.vbox(4)
	safe.add_child(root)
	# --- HUD ---
	# Compact HUD (52 px): every pixel saved goes to the board.
	var hud := UIKit.hbox(8)
	hud.add_child(UIKit.icon_button("pause", t("a11y_pause"), _open_pause, 52))
	var titles := UIKit.vbox(-4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	var title_text := _title_text()
	var tl := UIKit.label(title_text, UITheme.FONT_BODY + 1, true, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, false)
	tl.add_theme_color_override("font_outline_color", Color(UITheme.NAVY, 0.75))
	tl.add_theme_constant_override("outline_size", 6)
	titles.add_child(tl)
	_hud_score = UIKit.label("", UITheme.FONT_BODY + 2, true, UITheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER, false)
	_hud_score.add_theme_color_override("font_outline_color", Color(UITheme.NAVY, 0.8))
	_hud_score.add_theme_constant_override("outline_size", 6)
	_hud_score.pivot_offset = Vector2(60, 14)
	titles.add_child(_hud_score)
	hud.add_child(titles)
	if _show_coins():
		hud.add_child(UIKit.coin_pill(_open_shop))
	var pill := UIKit.panel("HudPill")
	pill.custom_minimum_size = Vector2(56, 48)
	var pv := UIKit.vbox(0)
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	_hud_tiles = UIKit.label("", UITheme.FONT_BODY, true, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, false)
	pv.add_child(_hud_tiles)
	_hud_timer = UIKit.label("", UITheme.FONT_SMALL, false, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER, false)
	_hud_timer.visible = bool(GameState.setting("show_timer"))
	pv.add_child(_hud_timer)
	pill.add_child(pv)
	hud.add_child(pill)
	if mode == "level" and ProgressionService.streak_count() > 0:
		_hud_streak = UIKit.streak_pill(ProgressionService.streak_count(), 48)
		hud.add_child(_hud_streak)
	root.add_child(hud)
	_progress = UIKit.progress_bar(0, 100, 6)
	root.add_child(_progress)
	_after_progress(root)
	# --- stuck banner (only when the solver PROVES the board is no longer clearable) ---
	_banner = UIKit.panel("CardFlat")
	_banner.visible = false
	var bh := UIKit.hbox(8)
	_banner_label = UIKit.label(t("stuck_banner"), UITheme.FONT_SMALL, true)
	_banner_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(_banner_label)
	bh.add_child(UIKit.button(t("options"), "gold", "small", func() -> void: _open_rescue(false)))
	_banner.add_child(bh)
	root.add_child(_banner)
	# --- tray (drawn above the board so picked tiles can fly over it) ---
	tray = TrayView.new()
	tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(tray)
	# --- board ---
	board = BoardView.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	AccessibilityService.set_access_name(board, t("a11y_board"))
	root.add_child(board)
	board.setup(session.state, ProgressionService.equipped_theme())
	# A newly dealt board flips face-up from the equipped tile back, once per screen (a rebuild
	# for a language or setting change, a resumed board and a won board appear face-up). When the
	# level-start dialog covers the board, the tiles stay face-down until it closes.
	var back := ProgressionService.equipped_back()
	if back != "" and not _dealt and not _resumed and not _won:
		board.play_deal(ContentService.tile_back_texture(back), has_meta("pre_level"))
	_dealt = true
	controller.attach_view(board, tray)
	board.input_enabled = not _won
	if mode == "level" and controller.special_enabled and not controller.mystery_tiles.is_empty() and not bool(GameState.data.get("mystery_hint_seen", false)):
		GameState.data["mystery_hint_seen"] = true
		GameState.request_save()
		Router.toast(t("mystery_tile_hint"), 4.0)
	# --- auto-finish ---
	_auto_finish_row = UIKit.hbox(0)
	_auto_finish_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_auto_finish_row.visible = false
	_btn_auto_finish = UIKit.button(t("auto_finish"), "gold", "small", _on_auto_finish_pressed)
	_btn_auto_finish.name = "auto_finish"
	_btn_auto_finish.custom_minimum_size = Vector2(220, 56)
	_auto_finish_row.add_child(_btn_auto_finish)
	root.add_child(_auto_finish_row)
	# --- toolbar ---
	var bar := UIKit.panel("Toolbar")
	var bh2 := UIKit.hbox(4)
	bh2.alignment = BoxContainer.ALIGNMENT_CENTER
	_btn_shuffle = UIKit.tool_button("shuffle", t("shuffle"), true, 38, _on_shuffle_pressed)
	_btn_hint = UIKit.tool_button("hint", t("hint"), true, 38, _on_hint_pressed)
	_btn_undo = UIKit.tool_button("undo", t("undo"), true, 38, _on_undo_pressed)
	(_btn_undo.get_node("Box/Icon") as TextureRect).flip_h = LocalizationService.is_rtl()
	for b in [_btn_shuffle, _btn_hint, _btn_undo]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(90, 72)
		bh2.add_child(b)
	bar.add_child(bh2)
	root.add_child(bar)
	_refresh_hud()
	_banner.visible = controller.dead_known
	tray.set_danger(session.tray_danger() and not session.failed)
	if session.failed and not session.completed and not has_meta("fail_open"):
		_open_fail.call_deferred()


func _process(delta: float) -> void:
	if _hud_timer == null or not _hud_timer.visible:
		return
	_timer_accum += delta
	if _timer_accum >= 0.5:
		_timer_accum = 0.0
		_hud_timer.text = _fmt_time(controller.elapsed_ms())


static func _fmt_time(ms: int) -> String:
	var s := ms / 1000
	return "%d:%02d" % [s / 60, s % 60]


func _refresh_hud() -> void:
	if _hud_tiles == null or not is_instance_valid(_hud_tiles):
		return
	_hud_tiles.text = LocalizationService.format_number(session.tiles_left())
	AccessibilityService.set_access_name(_hud_tiles, t("tiles_left", {"count": session.tiles_left()}))
	_hud_score.text = LocalizationService.format_number(session.score)
	AccessibilityService.set_access_name(_hud_score, t("score_n", {"score": session.score}))
	_progress.value = session.progress() * 100.0
	if _auto_finishing:
		for b in [_btn_undo, _btn_hint, _btn_shuffle]:
			if b != null:
				b.disabled = true
				b.modulate.a = 0.45
	else:
		_btn_hint.disabled = false
		_btn_hint.modulate.a = 1.0
		_btn_shuffle.disabled = false
		_btn_shuffle.modulate.a = 1.0
		_btn_undo.disabled = not session.can_undo()
		_btn_undo.tooltip_text = t("undo") if session.can_undo() else t("undo_nothing")
		_btn_undo.modulate.a = 1.0 if session.can_undo() else 0.45
	_hud_timer.text = _fmt_time(controller.elapsed_ms())
	if not controller.dead_known and _banner:
		_banner.visible = false
	_refresh_badges()
	_update_auto_finish_visibility()


func _update_auto_finish_visibility() -> void:
	if _auto_finish_row == null or not is_instance_valid(_auto_finish_row):
		return
	var should_show := not _won and not _auto_finishing and controller != null and controller.can_auto_finish()
	if should_show and not _auto_finish_row.visible:
		_auto_finish_row.visible = true
		if not AccessibilityService.reduced_motion():
			_auto_finish_row.modulate.a = 0.0
			var tw := _auto_finish_row.create_tween()
			tw.tween_property(_auto_finish_row, "modulate:a", 1.0, 0.2)
		else:
			_auto_finish_row.modulate.a = 1.0
	elif not should_show and _auto_finish_row.visible:
		_auto_finish_row.visible = false


func _on_auto_finish_pressed() -> void:
	if _won or _auto_finishing or controller == null or not controller.can_auto_finish():
		return
	_auto_finishing = true
	if board != null:
		board.input_enabled = false
	_track("auto_finish_used", {"level": level.id})
	_refresh_hud()
	controller.step_auto_finish()
	if session.completed or _won:
		_stop_auto_finish()
		return
	var step_s := 0.02 if AccessibilityService.reduced_motion() else 0.09
	_auto_finish_timer = Timer.new()
	_auto_finish_timer.wait_time = step_s
	_auto_finish_timer.one_shot = false
	add_child(_auto_finish_timer)
	_auto_finish_timer.timeout.connect(_on_auto_finish_tick)
	_auto_finish_timer.start()


func _on_auto_finish_tick() -> void:
	if not is_inside_tree() or _won or session.completed:
		_stop_auto_finish()
		return
	if not controller.step_auto_finish():
		_stop_auto_finish()
		if not session.completed and is_instance_valid(board):
			board.input_enabled = not _won
			_refresh_hud()


func _stop_auto_finish() -> void:
	_auto_finishing = false
	if _auto_finish_timer != null and is_instance_valid(_auto_finish_timer):
		_auto_finish_timer.stop()
		_auto_finish_timer.queue_free()
		_auto_finish_timer = null


func _economy_on() -> bool:
	return not EconomyService.helpers_free()


func _refresh_badges() -> void:
	if _btn_hint == null or not is_instance_valid(_btn_hint):
		return
	if not _economy_on():
		for b in [_btn_shuffle, _btn_hint, _btn_undo]:
			UIKit.set_tool_badge(b, "", "")
		return
	_set_count_badge(_btn_hint, EconomyService.count("hint"), "hint")
	_set_count_badge(_btn_shuffle, EconomyService.count("shuffle"), "shuffle")
	if AssistPolicy.free_undos_left(session.assists, EconomyService.free_undos_per_board()) > 0:
		UIKit.set_tool_badge(_btn_undo, t("badge_free"), "BadgeGreen")
	else:
		_set_count_badge(_btn_undo, EconomyService.count("undo"), "undo")


func _set_count_badge(b: Button, n: int, item: String = "") -> void:
	if n > 0:
		UIKit.set_tool_badge(b, LocalizationService.format_number(n), "BadgeGold")
	elif item != "" and AdsService.is_rewarded_ready(EconomyService.booster_placement(item)):
		UIKit.set_tool_badge(b, t("badge_ad"), "ChipEmerald")
	else:
		UIKit.set_tool_badge(b, "+", "BadgeRed")


func _on_inventory_changed(_item: String) -> void:
	_refresh_badges()


func _exit_tree() -> void:
	_stop_auto_finish()
	if EconomyService.inventory_changed.is_connected(_on_inventory_changed):
		EconomyService.inventory_changed.disconnect(_on_inventory_changed)
	if AdsService.availability_changed.is_connected(_refresh_badges):
		AdsService.availability_changed.disconnect(_refresh_badges)
	if AdsService.rewarded_result.is_connected(_on_tray_rescue_ad_result):
		AdsService.rewarded_result.disconnect(_on_tray_rescue_ad_result)
	if AdsService.rewarded_result.is_connected(_on_pre_level_slot_ad_result):
		AdsService.rewarded_result.disconnect(_on_pre_level_slot_ad_result)
	if AdsService.rewarded_result.is_connected(_on_rescue_shuffle_ad_result):
		AdsService.rewarded_result.disconnect(_on_rescue_shuffle_ad_result)
	if AdsService.rewarded_result.is_connected(_on_streak_save_ad_result):
		AdsService.rewarded_result.disconnect(_on_streak_save_ad_result)
	if has_meta("banner_suppressed"):
		remove_meta("banner_suppressed")
		AdsService.set_banner_suppressed(false)


# The board is the hero: thin margins so wide boards can use the whole width.
func side_pad() -> int:
	return 6


func top_pad() -> int:
	return 8


func bottom_pad() -> int:
	return 6


func _open_shop() -> void:
	if _won:
		return
	controller.stop_clock()
	controller.save()
	_track("shop_opened", {"from": "gameplay"})
	Router.go("shop")


func _track_booster(item: String, free: bool) -> void:
	_track("booster_used", {"item": item, "level": level.id, "free": free})


# --- toolbar -------------------------------------------------------------------------

func _on_undo_pressed() -> void:
	if not session.can_undo():
		Router.toast(t("undo_nothing"))
		return
	var cost := AssistPolicy.undo_cost(session.assists, EconomyService.free_undos_per_board(), EconomyService.count("undo"), _economy_on())
	if not cost.allowed:
		_open_get_more("undo")
		return
	if not controller.undo():
		return
	if cost.free:
		session.assists.free_undos_used = int(session.assists.free_undos_used) + 1
	else:
		EconomyService.consume("undo")
	controller.save()
	_track_booster("undo", cost.free)
	_refresh_badges()


func _on_hint_pressed() -> void:
	if session.completed:
		return
	if session.failed:
		_open_fail()
		return
	if _economy_on() and EconomyService.count("hint") <= 0 and not controller.can_repeat_hint():
		_open_get_more("hint")
		return
	controller.request_hint()


func _on_hint(res: Dictionary) -> void:
	var charged := AssistPolicy.hint_should_charge(res, _economy_on())
	if charged:
		EconomyService.consume("hint")
		controller.save()
		_track_booster("hint", false)
	_track("hint_used", {"level": level.id, "safe": bool(res.get("safe", false)), "charged": charged})
	if PackedInt32Array(res.get("tiles", [])).is_empty():
		if session.failed:
			_open_fail()
	elif res.get("dead", false):
		Router.toast(t("hint_dead"), 3.5)
	elif not res.get("safe", false) and not res.get("repeat", false):
		Router.toast(t("hint_unverified"), 3.0)


func _on_shuffle_pressed() -> void:
	_try_shuffle(false)


func _shuffle_cost() -> Dictionary:
	return AssistPolicy.shuffle_cost(session.assists, EconomyService.free_rescue_shuffles_for_level(level.id if mode == "level" else 1), controller.dead_known, EconomyService.count("shuffle"), _economy_on())


func _try_shuffle(from_rescue: bool) -> void:
	var cost := _shuffle_cost()
	if not cost.allowed:
		_open_get_more("shuffle", from_rescue)
		return
	_do_shuffle(from_rescue, cost.free)


func _do_shuffle(from_rescue: bool, free: bool) -> void:
	var res := controller.shuffle()
	if res.ok:
		# Charged only for a shuffle that actually happened.
		if free:
			if _economy_on():
				session.assists.rescue_shuffles_used = int(session.assists.rescue_shuffles_used) + 1
		else:
			EconomyService.consume("shuffle")
		controller.save()
		_track_booster("shuffle", free)
		_banner.visible = false
		if from_rescue:
			_track("level_rescued", {"level": level.id, "method": "shuffle"})
		_refresh_hud()
		return
	_open_shuffle_failed()


func _open_get_more(item: String, rescue: bool = false) -> void:
	controller.stop_clock()
	var can_rewind := rescue and session.checkpoint < session.history.size()
	var m := GetMoreDialog.open(self, item, can_rewind, rescue)
	m.closed.connect(_on_get_more_closed.bind(item, rescue))


func _on_get_more_closed(r: String, item: String = "", rescue: bool = false) -> void:
	match r:
		"ad_granted", "bought":
			controller.start_clock()
			_refresh_badges()
			match item:
				"hint":
					_on_hint_pressed()
				"shuffle":
					_try_shuffle(rescue)
				"undo":
					_on_undo_pressed()
		"shop":
			_open_shop()
		"rewind":
			_rewind()
		"restart":
			_confirm_restart()
		_:
			controller.start_clock()
			_refresh_badges()


func _rewind() -> void:
	var n := controller.undo_to_checkpoint()
	_track("level_rescued", {"level": level.id, "method": "rewind"})
	Router.toast(t("rewound_n", {"count": n}))
	controller.start_clock()


func _on_blocked(_i: int) -> void:
	# Explain the rule once per session in a gentle way (restrained feedback otherwise).
	if not has_meta("explained_block"):
		set_meta("explained_block", true)
		Router.toast(t("tile_blocked_help"), 3.0)


func _on_solvability(status: String) -> void:
	if _banner == null:
		return
	_banner.visible = status == "dead" and not session.completed


# --- dialogs -------------------------------------------------------------------------

func _open_pause() -> void:
	controller.stop_clock()
	var m := ModalDialog.open(self, t("pause"))
	m.add_action(t("resume"), "resume", "green")
	m.add_action(t("restart"), "restart", "cream", "small")
	m.add_action(t("settings"), "settings", "cream", "small")
	m.add_action(t("home"), "home", "cream", "small")
	m.closed.connect(_on_pause_closed)


func _on_pause_closed(r: String) -> void:
	match r:
		"restart":
			_confirm_restart()
		"settings":
			controller.save()
			Router.go("settings")
		"home":
			controller.save()
			Router.reset_to("home")
		_:
			controller.start_clock()


func _confirm_restart() -> void:
	var m := ModalDialog.open(self, t("restart_confirm_title"), t("restart_confirm_body"))
	if _streak_applies() and ProgressionService.streak_count() > 0:
		# Honest warning: a fresh restart of a new level ends the win streak.
		m.add_content(_streak_warning(t("restart_ends_streak", {"count": ProgressionService.streak_count()})))
	m.add_action(t("restart"), "yes", "rose")
	m.add_action(t("cancel"), "no", "cream", "small")
	m.closed.connect(func(r: String) -> void:
		if r == "yes":
			_restart()
		else:
			controller.start_clock())


# --- hooks (Play Together and Board Studio boards override these: FreePlayScreen) ------

func _restart() -> void:
	## A fresh copy of this board.
	GameState.clear_active_session()
	Router.replace("gameplay", {"mode": mode, "level": level.id, "date": date, "restart": true})


func _title_text() -> String:
	return t("daily_puzzle") if mode == "daily" else t("level_n", {"level": level.id})


func _show_coins() -> bool:
	return true


func _after_progress(_root: VBoxContainer) -> void:
	pass


func _counts_for_ads() -> bool:
	return true


func _on_matched(_tile: int, _partner: int, combo: int, _points: int) -> void:
	tray.show_combo(combo, BoardController.COMBO_WINDOW_MS / 1000.0)
	if combo in [4, 6, 8] and AccessibilityService.effects_on():
		tray.play_harmony_milestone(combo)
	# No board jolt on big combos (owner request 2026-10-20: the other tiles shaking felt bad).
	if not AccessibilityService.reduced_motion() and _hud_score:
		var tw := _hud_score.create_tween()
		tw.tween_property(_hud_score, "scale", Vector2(1.18, 1.18), 0.08)
		tw.tween_property(_hud_score, "scale", Vector2.ONE, 0.12)


func _on_golden_pair_cleared(tile: int, partner: int) -> void:
	_track("golden_pair_cleared", {"level": level.id})
	if board != null:
		board.play_golden_fx(tile, partner)
	if tray != null:
		tray.float_text(t("golden_pair_toast", {"count": EconomyService.reward("golden_pair_bonus")}), UITheme.GOLD)


func _streak_warning(text: String) -> Control:
	var h := UIKit.hbox(6)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(StreakFlame.make(24.0, false))
	var l := UIKit.label(text, UITheme.FONT_SMALL, true, UITheme.DANGER, HORIZONTAL_ALIGNMENT_CENTER)
	l.custom_minimum_size.x = 320
	h.add_child(l)
	return h


func _on_tray_failed() -> void:
	GameState.data.economy["consecutive_fails"] = int(GameState.data.economy.get("consecutive_fails", 0)) + 1
	GameState.request_save()
	if _streak_applies():
		var lost := ProgressionService.break_streak("fail")
		if lost > 0:
			set_meta("streak_lost", lost)
			if is_instance_valid(_hud_streak):
				_hud_streak.visible = false
	var delay := 0.05 if AccessibilityService.reduced_motion() else 0.7
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if is_inside_tree() and session.failed:
			_open_fail())


func _open_fail() -> void:
	## The tray is full. Ways forward, the free one first: send the newest tiles back to the
	## board (first time per board free, then coins), undo, try again, or leave. Never a
	## dead end and always a plain way out.
	if has_meta("fail_open") or not session.failed:
		return
	set_meta("fail_open", true)
	controller.stop_clock()
	_track("tray_full_dialog", {"level": level.id, "continues_used": int(session.assists.continues_used)})
	var m := ModalDialog.open(self, t("tray_full_title"), t("tray_full_body"), false)
	if has_meta("streak_lost"):
		m.add_content(_streak_warning(t("streak_lost", {"count": int(get_meta("streak_lost"))})))
	if has_meta("streak_lost") and int(get_meta("streak_lost")) >= 3 and int(session.assists.get("streak_saved", 0)) == 0:
		if AdsService.is_rewarded_ready("rv_streak_save"):
			m.add_action(t("watch_ad_save_streak", {"count": int(get_meta("streak_lost"))}), "save_streak_ad", "violet")
		else:
			AdsService.load_rewarded("rv_streak_save")
	var cc := AssistPolicy.continue_cost(session.assists, EconomyService.continue_costs(), EconomyService.coins(), _economy_on())
	# An owned Extra Slot keeps every tile where it is: offered first when there is one.
	if session.capacity < GameSession.MAX_CAPACITY and (not _economy_on() or EconomyService.count("extra_slot") > 0):
		var label := t("use_extra_slot") if not _economy_on() else t("use_extra_slot_n", {"count": EconomyService.count("extra_slot")})
		m.add_action(label, "slot", "green")
	if not cc.free and int(session.assists.get("ad_rescues_used", 0)) == 0:
		if AdsService.is_rewarded_ready("tray_rescue"):
			_track("ad_rescue_offered", {"level": level.id})
			m.add_action(t("watch_ad_send_back", {"count": SEND_BACK}), "send_back_ad", "violet")
		else:
			AdsService.load_rewarded("tray_rescue")
	if cc.free:
		m.add_action(t("send_back_free", {"count": SEND_BACK}), "send_back", "green")
	elif cc.allowed:
		m.add_action(t("send_back_coins", {"count": SEND_BACK, "coins": int(cc.coins)}), "send_back", "green")
	else:
		if int(GameState.data.economy.get("consecutive_fails", 0)) >= 2 and not IAPService.has_entitlement("remove_ads"):
			var has_starter := false
			for prod in IAPService.offered_products():
				if str(prod.get("id", "")) == "starter_bundle":
					has_starter = true
					break
			if has_starter:
				m.add_content(UIKit.label(t("rescue_starter_nudge"), UITheme.FONT_SMALL, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER))
		m.add_action(t("send_back_coins", {"count": SEND_BACK, "coins": int(cc.coins)}), "shop", "gold")
	if session.can_undo():
		m.add_action(t("undo"), "undo", "cream", "small")
	m.add_action(t("try_again"), "restart", "cream", "small")
	m.add_action(t("home"), "home", "cream", "small")
	m.closed.connect(_on_fail_closed.bind(cc))


const SEND_BACK := 3


func _on_fail_closed(r: String, cc: Dictionary) -> void:
	remove_meta("fail_open")
	match r:
		"slot":
			if not _use_extra_slot():
				_open_fail()
				return
			controller.start_clock()
		"send_back_ad":
			_watch_ad_tray_rescue()
		"save_streak_ad":
			_watch_ad_streak_save()
		"send_back":
			if not cc.free and not EconomyService.spend_coins(int(cc.coins), "continue"):
				_open_fail()
				return
			controller.send_back(SEND_BACK)
			session.assists.continues_used = int(session.assists.continues_used) + 1
			controller.save()
			_track("level_continued", {"level": level.id, "free": bool(cc.free), "coins": int(cc.coins)})
			controller.start_clock()
			_refresh_hud()
		"shop":
			_open_shop()
		"undo":
			_on_undo_pressed()
			controller.start_clock()
			if session.failed:
				_open_fail()
		"restart":
			_track("level_failed_restart", {"level": level.id})
			_restart()
		_:
			controller.save()
			Router.reset_to("home")


func _watch_ad_tray_rescue() -> void:
	var gid := AdsService.next_grant_id("tray_rescue")
	if not AdsService.rewarded_result.is_connected(_on_tray_rescue_ad_result):
		AdsService.rewarded_result.connect(_on_tray_rescue_ad_result)
	AdsService.show_rewarded("tray_rescue", gid, Callable())


func _on_tray_rescue_ad_result(placement: String, status: String) -> void:
	if placement != "tray_rescue":
		return
	if AdsService.rewarded_result.is_connected(_on_tray_rescue_ad_result):
		AdsService.rewarded_result.disconnect(_on_tray_rescue_ad_result)
	if not is_inside_tree():
		return
	if status == "granted":
		controller.send_back(SEND_BACK)
		session.assists["ad_rescues_used"] = 1
		controller.save()
		_track("ad_rescue_completed", {"level": level.id})
		controller.start_clock()
		_refresh_hud()
	else:
		if status != "not_completed":
			Router.toast(t("ad_unavailable"))
		_open_fail()


func _watch_ad_streak_save() -> void:
	var gid := AdsService.next_grant_id("rv_streak_save")
	if not AdsService.rewarded_result.is_connected(_on_streak_save_ad_result):
		AdsService.rewarded_result.connect(_on_streak_save_ad_result)
	AdsService.show_rewarded("rv_streak_save", gid, Callable())


func _on_streak_save_ad_result(placement: String, status: String) -> void:
	if placement != "rv_streak_save":
		return
	if AdsService.rewarded_result.is_connected(_on_streak_save_ad_result):
		AdsService.rewarded_result.disconnect(_on_streak_save_ad_result)
	if not is_inside_tree():
		return
	if status == "granted":
		var lost := int(get_meta("streak_lost", 0))
		if lost > 0:
			ProgressionService.restore_streak(lost)
			remove_meta("streak_lost")
		session.assists["streak_saved"] = 1
		controller.send_back(SEND_BACK)
		controller.save()
		if is_instance_valid(_hud_streak):
			_hud_streak.visible = true
		if lost > 0:
			_track("win_streak_saved", {"count": lost})
		controller.start_clock()
		_refresh_hud()
	else:
		if status != "not_completed":
			Router.toast(t("ad_unavailable"))
		_open_fail()


func _use_extra_slot() -> bool:
	## Spends one Extra Slot booster (free when the economy is off) for one more tray slot.
	if session.capacity >= GameSession.MAX_CAPACITY:
		return false
	if _economy_on() and not EconomyService.consume("extra_slot"):
		return false
	if not controller.add_slot():
		return false
	session.assists.extra_slots_used = int(session.assists.extra_slots_used) + 1
	controller.save()
	_track_booster("extra_slot", not _economy_on())
	_refresh_hud()
	return true


func _use_extra_slot_free() -> bool:
	## Adds one tray slot without consuming inventory (e.g. rewarded video).
	if session.capacity >= GameSession.MAX_CAPACITY:
		return false
	if not controller.add_slot():
		return false
	session.assists.extra_slots_used = int(session.assists.extra_slots_used) + 1
	controller.save()
	_track_booster("extra_slot", true)
	_refresh_hud()
	return true


func _open_level_start() -> void:
	## Before a new board: the streak bonus (if any) and the option to add an Extra Slot.
	## "Play" without a booster is the default, and closing the dialog just plays.
	if not is_inside_tree() or session.history.size() > 0 or _won:
		if board != null:
			board.release_deal()
		return
	controller.stop_clock()
	var m := ModalDialog.open(self, t("level_n", {"level": level.id}))
	var box := UIKit.vbox(10)
	if int(session.assists.streak_slot) == 1:
		var row := UIKit.hbox(8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(StreakFlame.make(34.0))
		var l := UIKit.label(t("streak_bonus_slot", {"count": ProgressionService.streak_count()}), UITheme.FONT_BODY, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER)
		l.custom_minimum_size.x = 300
		row.add_child(l)
		box.add_child(row)
	var owned := EconomyService.count("extra_slot")
	var can_add := session.capacity < GameSession.MAX_CAPACITY and owned > 0
	var can_ad_slot := session.capacity < GameSession.MAX_CAPACITY and int(session.assists.get("streak_slot", 0)) == 0 and AdsService.is_rewarded_ready("pre_level_slot")
	if not can_ad_slot and session.capacity < GameSession.MAX_CAPACITY and int(session.assists.get("streak_slot", 0)) == 0:
		AdsService.load_rewarded("pre_level_slot")
	if can_add or can_ad_slot:
		box.add_child(UIKit.label(t("extra_slot_desc"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	m.add_content(box)
	if can_add:
		m.add_action(t("play_with_extra_slot", {"count": owned}), "slot", "gold")
	if can_ad_slot:
		m.add_action(t("watch_ad_extra_slot"), "slot_ad", "violet")
	m.add_action(t("play"), "play", "green")
	m.closed.connect(func(r: String) -> void:
		if r == "slot":
			_use_extra_slot()
		elif r == "slot_ad":
			_watch_ad_pre_level_slot()
			return
		controller.start_clock()
		board.release_deal())


func _watch_ad_pre_level_slot() -> void:
	var gid := AdsService.next_grant_id("pre_level_slot")
	if not AdsService.rewarded_result.is_connected(_on_pre_level_slot_ad_result):
		AdsService.rewarded_result.connect(_on_pre_level_slot_ad_result)
	AdsService.show_rewarded("pre_level_slot", gid, Callable())


func _on_pre_level_slot_ad_result(placement: String, status: String) -> void:
	if placement != "pre_level_slot":
		return
	if AdsService.rewarded_result.is_connected(_on_pre_level_slot_ad_result):
		AdsService.rewarded_result.disconnect(_on_pre_level_slot_ad_result)
	if not is_inside_tree():
		return
	if status == "granted":
		_use_extra_slot_free()
		controller.start_clock()
		if board != null:
			board.release_deal()
	else:
		if status != "not_completed":
			Router.toast(t("ad_unavailable"))
		_open_level_start()


func _open_rescue(no_moves: bool) -> void:
	## Free rescue shuffle when eligible, or Watch Ad / Buy Shuffle as primary CTA; rewind &
	## restart always remain available below.
	var title := t("no_moves") if no_moves else t("stuck_title")
	var m := ModalDialog.open(self, title, t("rescue_body"))
	var sc := _shuffle_cost()
	if sc.free:
		m.add_action(t("shuffle_free"), "shuffle", "green")
	elif sc.allowed:
		m.add_action("%s (%s)" % [t("shuffle"), LocalizationService.format_number(EconomyService.count("shuffle"))], "shuffle", "green")
	else:
		var sh_pl := EconomyService.booster_placement("shuffle")
		if AdsService.is_rewarded_ready(sh_pl):
			m.add_action(t("watch_ad_shuffle"), "shuffle_ad", "violet")
		else:
			AdsService.load_rewarded(sh_pl)
		m.add_action(t("get_shuffles"), "get_shuffle", "gold", "small")
	if session.checkpoint < session.history.size():
		m.add_action(t("rewind_free"), "rewind", "cream", "small")
	if session.can_undo():
		m.add_action(t("undo"), "undo", "cream", "small")
	m.add_action(t("restart"), "restart", "cream", "small")
	m.closed.connect(_on_rescue_closed)


func _on_rescue_closed(r: String) -> void:
	match r:
		"shuffle":
			_try_shuffle(true)
		"shuffle_ad":
			_watch_ad_rescue_shuffle()
		"get_shuffle":
			_open_get_more("shuffle", true)
		"rewind":
			_rewind()
		"undo":
			_on_undo_pressed()
		"restart":
			_confirm_restart()


func _watch_ad_rescue_shuffle() -> void:
	var pl := EconomyService.booster_placement("shuffle")
	var qty := EconomyService.booster_ad_qty("shuffle")
	var gid := AdsService.next_grant_id(pl)
	if not AdsService.rewarded_result.is_connected(_on_rescue_shuffle_ad_result):
		AdsService.rewarded_result.connect(_on_rescue_shuffle_ad_result)
	AdsService.show_rewarded(pl, gid, EconomyService.grant.bind(gid, {"shuffle": qty}, "ad_shuffle"))


func _on_rescue_shuffle_ad_result(placement: String, status: String) -> void:
	if placement != EconomyService.booster_placement("shuffle"):
		return
	if AdsService.rewarded_result.is_connected(_on_rescue_shuffle_ad_result):
		AdsService.rewarded_result.disconnect(_on_rescue_shuffle_ad_result)
	if not is_inside_tree():
		return
	if status == "granted":
		_try_shuffle(true)
	else:
		if status != "not_completed":
			Router.toast(t("ad_unavailable"))
		_open_rescue(controller.dead_known)


func _open_shuffle_failed() -> void:
	var m := ModalDialog.open(self, t("shuffle_failed_title"), t("shuffle_failed_body"))
	if session.checkpoint < session.history.size():
		m.add_action(t("rewind_checkpoint"), "rewind", "green")
	m.add_action(t("restart"), "restart", "cream", "small")
	m.closed.connect(_on_shuffle_failed_closed)


func _on_shuffle_failed_closed(r: String) -> void:
	match r:
		"rewind":
			_rewind()
		"restart":
			_confirm_restart()


# --- winning -------------------------------------------------------------------------

func _on_won() -> void:
	if _won:
		return
	_won = true
	_stop_auto_finish()
	if _auto_finish_row != null:
		_auto_finish_row.visible = false
	board.input_enabled = false
	var stats: Dictionary = session.stats.duplicate()
	stats.elapsed_ms = controller.elapsed_ms()
	var fin := Scoring.final(session.score, level.tiles.size(), session.stats)
	stats.score = int(fin.score)
	stats.clean_bonus = int(fin.bonus)
	stats.stars = int(fin.stars)
	stats.retry = int(session.assists.retry)
	var result: Dictionary
	var standing_before := StandingService.snapshot()
	# Progress is committed BEFORE any celebration so nothing can be lost.
	if mode == "daily":
		result = ProgressionService.complete_daily(date, stats)
		result["standing"] = StandingService.evaluate_after_win(standing_before, mode, 0, date, stats, level.tiles.size())
		AdsService.on_level_finished()
		_track("daily_completed", {"date": date, "first_time": bool(result.first_time)})
	else:
		result = ProgressionService.complete_level(level.id, stats)
		result["standing"] = StandingService.evaluate_after_win(standing_before, mode, level.id, "", stats, level.tiles.size())
		AdsService.on_level_finished()
		_track("level_completed", {"level": level.id, "moves": int(stats.moves), "hints": int(stats.hints), "undos": int(stats.undos), "shuffles": int(stats.shuffles), "first_time": bool(result.first_time)})
	GameState.data.economy["consecutive_fails"] = 0
	DailyService.record_board_complete(int(stats.hints), mode == "daily")
	GameState.clear_active_session()
	GameState.save_now()
	AudioService.play("victory")
	AccessibilityService.haptic("win")
	board.play_win_fx()
	tray.celebrate()
	var delay := 0.05 if AccessibilityService.reduced_motion() else 0.75
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if is_inside_tree():
			_open_win(result, stats))


func _open_win(result: Dictionary, stats: Dictionary) -> void:
	var title := t("daily_solved") if mode == "daily" else t("level_complete")
	var m := ModalDialog.open(self, title, t("beautiful"), false)
	var box := UIKit.vbox(10)
	_add_stars(box, int(stats.get("stars", 1)))
	_add_score_row(box, int(stats.get("score", session.score)), int(stats.get("best_combo", 0)))
	if int(stats.get("clean_bonus", 0)) > 0:
		box.add_child(UIKit.label(t("clean_bonus", {"count": int(stats.clean_bonus)}), UITheme.FONT_SMALL, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER, false))
	if bool(result.get("new_best", false)):
		box.add_child(UIKit.label(t("new_best_score"), UITheme.FONT_SMALL, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER, false))
	_add_streak_rows(box, result)
	_add_standing_card(box, result, stats)
	if result.light_awarded:
		var row := UIKit.hbox(10)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(UIKit.texrect(ContentService.tex("ui/rewards/light.png"), Vector2(44, 44)))
		row.add_child(UIKit.label(t("light_earned"), UITheme.FONT_H2, true, null, HORIZONTAL_ALIGNMENT_CENTER, false))
		box.add_child(row)
		AudioService.play("reward")
	elif not result.first_time:
		box.add_child(UIKit.label(t("replay_no_light"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	_add_coin_rows(box, result)
	var harmony_bonus := int(result.get("harmony_bonus", 0))
	if harmony_bonus > 0:
		var hp := PanelContainer.new()
		hp.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.VIOLET, 0.14), 16, UITheme.GOLD, 2, 10))
		var hh := UIKit.hbox(8)
		hh.alignment = BoxContainer.ALIGNMENT_CENTER
		hh.add_child(UIKit.texrect(ContentService.icon("sparkle", false), Vector2(24, 24)))
		hh.add_child(UIKit.label(t("harmony_bonus", {"count": harmony_bonus}), UITheme.FONT_SMALL, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER, false))
		hp.add_child(hh)
		box.add_child(hp)
	var golden_bonus := int(result.get("golden_bonus", 0))
	if golden_bonus > 0:
		var gp := PanelContainer.new()
		gp.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.GOLD, 0.18), 16, UITheme.GOLD.darkened(0.15), 2, 10))
		var gh := UIKit.hbox(8)
		gh.alignment = BoxContainer.ALIGNMENT_CENTER
		gh.add_child(UIKit.texrect(ContentService.tex("ui/rewards/star.png"), Vector2(24, 24)))
		gh.add_child(UIKit.label(t("golden_bonus", {"count": golden_bonus}), UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
		gp.add_child(gh)
		box.add_child(gp)
	var weekend_bonus := int(result.get("weekend_bonus", 0))
	if weekend_bonus > 0:
		var wp := PanelContainer.new()
		wp.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.GOLD, 0.2), 16, UITheme.GOLD.darkened(0.15), 2, 10))
		var wh := UIKit.hbox(8)
		wh.alignment = BoxContainer.ALIGNMENT_CENTER
		wh.add_child(UIKit.texrect(ContentService.icon("coin"), Vector2(24, 24)))
		wh.add_child(UIKit.label(t("weekend_rush_bonus", {"count": weekend_bonus}), UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false))
		wp.add_child(wh)
		box.add_child(wp)
	var album_card := str(result.get("album_card", ""))
	if album_card != "":
		var d := RetentionService.card_discovery(album_card)
		var ar := UIKit.hbox(8)
		ar.alignment = BoxContainer.ALIGNMENT_CENTER
		if not d.is_empty():
			ar.add_child(UIKit.texrect(ContentService.discovery_texture(d, false), Vector2(36, 36)))
		ar.add_child(UIKit.label(t("album_card_unlocked"), UITheme.FONT_BODY, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER))
		box.add_child(ar)
	if bool(GameState.setting("show_timer")):
		box.add_child(UIKit.label(t("time_taken", {"time": _fmt_time(int(stats.elapsed_ms))}), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	for d in result.discoveries:
		box.add_child(UIKit.label(t("discovery_unlocked", {"name": t("disc_" + str(d.sprite))}), UITheme.FONT_BODY, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER))
	var np: Vector2i = result.next_progress
	if np.x >= 0 and result.discoveries.is_empty():
		box.add_child(UIKit.label(t("lights_to_next", {"count": np.y - np.x, "have": np.x, "need": np.y}), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
		box.add_child(UIKit.progress_bar(np.x, np.y, 14))
	for th in result.themes:
		box.add_child(UIKit.label(t("collection_unlocked") + " " + t("theme_" + str(th)), UITheme.FONT_BODY, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
	for back in result.get("backs", []):
		var brow := UIKit.hbox(10)
		brow.alignment = BoxContainer.ALIGNMENT_CENTER
		brow.add_child(UIKit.texrect(ContentService.tile_back_texture(str(back)), Vector2(36, 45)))
		brow.add_child(UIKit.label(t("tile_back_unlocked", {"world": t(ContentService.world_name_key(str(back)))}), UITheme.FONT_BODY, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
		box.add_child(brow)
	if str(result.get("world_unlocked", "")) != "":
		box.add_child(UIKit.label(t("world_unlock") + " " + t(ContentService.world_name_key(result.world_unlocked)), UITheme.FONT_BODY, true, UITheme.BLUE, HORIZONTAL_ALIGNMENT_CENTER))
		AudioService.play("world_unlock")
	m.add_content(box)
	if mode == "daily":
		m.add_action(t("back_to_daily"), "daily", "green")
	elif level.id < ContentService.level_count():
		m.add_action(t("next_level"), "next", "green")
	if not result.discoveries.is_empty():
		m.add_action(t("see_bloom"), "bloom", "gold", "small")
	m.add_action(t("home"), "home", "cream", "small")
	m.closed.connect(_on_win_closed.bind(result, stats))


func _next_level_id(first_time: bool) -> int:
	## After a first win: the next level not completed yet. Since 1.1.0 a world's new levels
	## come before boards a 1.0 player already finished under their old numbers, and those are
	## skipped. A replay simply goes on to the next number.
	if first_time:
		for id in range(level.id + 1, ContentService.level_count() + 1):
			if not GameState.is_level_completed(id):
				return id
	return mini(level.id + 1, ContentService.level_count())


func _on_win_closed(r: String, result: Dictionary, _stats: Dictionary) -> void:
	match r:
		"next":
			var next_id := _next_level_id(bool(result.get("first_time", false)))
			if mode == "level" and ProgressionService.should_prompt_rating(level.id, bool(result.get("first_time", false))):
				_open_rating_prompt(next_id)
				return
			if mode == "level" and NotificationService.should_ask_permission(level.id):
				_open_notification_prompt(next_id)
				return
			# The continue callback lives on an autoload, so it is safe even if this screen is
			# gone by the time the ad closes.
			AdsService.show_interstitial("level_complete_continue", level.id,
				Router.replace.bind("gameplay", {"mode": "level", "level": next_id}))
		"daily":
			AdsService.show_interstitial("daily_complete_exit", GameState.highest_completed(), Router.replace.bind("daily"))
		"bloom":
			AdsService.show_interstitial("level_complete_exit", level.id, Router.replace.bind("bloom", {"world": str(result.discoveries[0].world)}))
		_:
			var ctx := "daily_complete_exit" if mode == "daily" else "level_complete_exit"
			var lid := GameState.highest_completed() if mode == "daily" else level.id
			AdsService.show_interstitial(ctx, lid, Router.reset_to.bind("home"))


func _open_rating_prompt(next_id: int) -> void:
	_track("rating_prompt_shown", {"level": level.id})
	var m := ModalDialog.open(self, t("rating_title"), t("rating_body"))
	m.add_action(t("rating_rate_now"), "rate_now", "gold")
	m.add_action(t("rating_later"), "later", "cream", "small")
	m.closed.connect(func(choice: String) -> void:
		var rated := choice == "rate_now"
		ProgressionService.record_rating_prompt(level.id, rated)
		_track("rating_prompt_response", {"choice": "rate_now" if rated else "later", "level": level.id})
		if rated:
			var opened := false
			if OS.has_feature("android"):
				opened = OS.shell_open("market://details?id=com.lishimahjong.app") == OK
			if not opened:
				var store_kind := "store_ios" if OS.has_feature("ios") else "store_android"
				if not PrivacyService.open(store_kind):
					PrivacyService.open("store")
			Router.toast(t("rating_thanks"))
		Router.replace("gameplay", {"mode": "level", "level": next_id}))


func _open_notification_prompt(next_id: int) -> void:
	_track("notification_permission_asked", {"level": level.id})
	var m := ModalDialog.open(self, t("notif_ask_title"), t("notif_ask_body"))
	m.add_action(t("notif_ask_allow"), "allow", "green")
	m.add_action(t("notif_ask_later"), "no", "cream", "small")
	m.closed.connect(func(choice: String) -> void:
		if choice == "allow":
			NotificationService.permission_changed.connect(func(granted: bool) -> void:
				if granted:
					Router.toast(LocalizationService.t("notif_enabled_toast")), CONNECT_ONE_SHOT)
		NotificationService.request_permission(choice == "allow")
		AdsService.show_interstitial("level_complete_continue", level.id,
			Router.replace.bind("gameplay", {"mode": "level", "level": next_id})))


func _maybe_open_no_ads_offer() -> void:
	if not is_inside_tree() or _won:
		return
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
	controller.stop_clock()
	var d := NoAdsDialog.open(self, "interstitial")
	d.closed.connect(func(_r: String) -> void:
		if is_instance_valid(controller):
			controller.start_clock())


func _add_stars(box: VBoxContainer, n: int) -> void:
	## Earned stars pop in one after another (static under Reduced Motion).
	var row := UIKit.stars_row(n, 54.0)
	box.add_child(row)
	if AccessibilityService.reduced_motion():
		return
	for k in n:
		var s: TextureRect = row.get_node("Star%d" % k)
		s.scale = Vector2.ZERO
		var tw := s.create_tween()
		tw.tween_interval(0.15 + k * 0.22)
		tw.tween_callback(func() -> void: AudioService.play("soft_pop", 1.0 + k * 0.12))
		tw.tween_property(s, "scale", Vector2(1.25, 1.25), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "scale", Vector2.ONE, 0.08)


func _add_streak_rows(box: VBoxContainer, result: Dictionary) -> void:
	var n := int(result.get("streak", 0))
	if n <= 0:
		return
	var row := UIKit.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(StreakFlame.make(30.0))
	row.add_child(UIKit.label(t("streak_n", {"count": n}), UITheme.FONT_BODY, true, Color("D9731C"), HORIZONTAL_ALIGNMENT_CENTER, false))
	box.add_child(row)
	var gift: Dictionary = result.get("streak_gift", {})
	for item in gift:
		box.add_child(UIKit.label(t("streak_gift", {"item": t(str(item)), "count": int(gift[item])}), UITheme.FONT_SMALL, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER, false))
	if n == ProgressionService.STREAK_SLOT_AT:
		box.add_child(UIKit.label(t("streak_slot_unlocked"), UITheme.FONT_SMALL, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER))


func _add_standing_card(box: VBoxContainer, result: Dictionary, stats: Dictionary) -> void:
	var st_v: Variant = result.get("standing", {})
	var st: Dictionary = st_v if typeof(st_v) == TYPE_DICTIONARY else {}
	if st.is_empty():
		var snap := StandingService.snapshot()
		var tcount := level.tiles.size() if level != null else 30
		var lid := level.id if level != null else 1
		var bkey := ("daily:" + date) if mode == "daily" else ("level:%d" % lid)
		var bpct := StandingService.board_ahead_percent(bkey, stats, tcount)
		st = {
			"mode": mode,
			"div_after": int(snap.div_idx),
			"promoted": false,
			"rank_after": int(snap.rank),
			"ranks_climbed": 0,
			"top_pct_after": int(snap.top_pct),
			"board_ahead_pct": bpct,
			"show_board_pct": bpct >= StandingService.MIN_POSITIVE_BOARD_PCT,
			"next_goal": StandingService.next_goal(int(snap.points)),
		}

	var div_def := StandingService.division_def(int(st.get("div_after", 0)))
	var rank_now := int(st.get("rank_after", 50))
	var climbed := int(st.get("ranks_climbed", 0))
	var promoted := bool(st.get("promoted", false))
	var top_pct := int(st.get("top_pct_after", 99))
	var board_pct := int(st.get("board_ahead_pct", 0))
	var show_board := bool(st.get("show_board_pct", false))
	var goal_v: Variant = st.get("next_goal", {})
	var goal: Dictionary = goal_v if typeof(goal_v) == TYPE_DICTIONARY else {}

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.TEAL, 0.12), 16, UITheme.GOLD.darkened(0.08), 2, 10))
	var cv := UIKit.vbox(6)
	card.add_child(cv)

	# Row 1: League tile + League & Rank + Climb badge + Global Top %
	var top_row := UIKit.hbox(6)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.add_child(UIKit.texrect(ContentService.tile_texture(ProgressionService.equipped_theme(), str(div_def.tile), false), Vector2(24, 31)))
	var l_rank := UIKit.label(
		t("standing_league_rank", {"league": t(str(div_def.name_key)), "rank": LocalizationService.format_number(rank_now)}),
		UITheme.FONT_SMALL, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false)
	l_rank.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.fit_label(l_rank, 195.0, UITheme.FONT_SMALL, 11)
	top_row.add_child(l_rank)

	if promoted:
		top_row.add_child(UIKit.chip(t("standing_promoted_badge"), "BadgeGold"))
	elif climbed > 0:
		var climb_chip := UIKit.chip("▲ +" + LocalizationService.format_number(climbed), "BadgeGreen")
		if climb_chip.get_child_count() > 0 and climb_chip.get_child(0) is Label:
			(climb_chip.get_child(0) as Label).text_direction = Control.TEXT_DIRECTION_LTR
		top_row.add_child(climb_chip)

	top_row.add_child(UIKit.chip(t("standing_top_pct_badge", {"pct": LocalizationService.format_number(top_pct)}), "BadgeGold"))
	cv.add_child(top_row)

	# Row 2: Per-board positive comparison (clean/combo mastery, never timer-based)
	if show_board and board_pct > 0:
		var bkey_str := "standing_daily_beat_pct" if mode == "daily" else "standing_board_beat_pct"
		var bl := UIKit.label(t(bkey_str, {"pct": LocalizationService.format_number(board_pct)}), UITheme.FONT_SMALL - 1, true, UITheme.GREEN.darkened(0.22), HORIZONTAL_ALIGNMENT_CENTER)
		cv.add_child(bl)

	# Row 3: Next rival / promotion goal + "Leaderboard" button
	var bot_row := UIKit.hbox(6)
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var gkind := str(goal.get("kind", "rival"))
	var gtxt := ""
	var gneed := LocalizationService.format_number(int(goal.get("points_needed", 0)))
	if gkind == "rival":
		gtxt = t("standing_next_rival", {"pts": gneed, "rank": LocalizationService.format_number(int(goal.get("rank", 1))), "name": str(goal.get("name", ""))})
	elif gkind == "promote":
		var ndiv := StandingService.division_def(int(goal.get("next_div_idx", 0)))
		gtxt = t("standing_next_league", {"pts": gneed, "league": t(str(ndiv.name_key))})
	else:
		gtxt = t("standing_champion")
	var gl := UIKit.label(gtxt, UITheme.FONT_SMALL - 2, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_LEFT, false)
	gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.fit_label(gl, 235.0, UITheme.FONT_SMALL - 2, 11)
	bot_row.add_child(gl)

	var tbl_btn := UIKit.button(t("standing_open_table_btn"), "cream", "small", func() -> void:
		if is_inside_tree():
			StandingDialog.open(self, false))
	tbl_btn.custom_minimum_size = Vector2(0, 38)
	tbl_btn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL - 2)
	bot_row.add_child(tbl_btn)
	cv.add_child(bot_row)

	box.add_child(card)
	if not AccessibilityService.reduced_motion() and (promoted or climbed > 0):
		card.pivot_offset = Vector2(180, 44)
		card.scale = Vector2(0.95, 0.95)
		var tw := card.create_tween()
		tw.tween_interval(0.25)
		tw.tween_property(card, "scale", Vector2(1.02, 1.02), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(card, "scale", Vector2.ONE, 0.08)


func _add_score_row(box: VBoxContainer, score: int, best_combo: int) -> void:
	## The score counts up when the dialog opens (static under Reduced Motion).
	var l := UIKit.label(t("score_n", {"score": LocalizationService.format_number(score)}), UITheme.FONT_TITLE, true, UITheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER, false)
	l.add_theme_color_override("font_outline_color", Color(UITheme.NAVY, 0.6))
	l.add_theme_constant_override("outline_size", 4)
	box.add_child(l)
	if best_combo >= 2:
		box.add_child(UIKit.label(t("best_combo", {"count": best_combo}), UITheme.FONT_SMALL, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER, false))
	if AccessibilityService.reduced_motion() or score <= 0:
		return
	var tw := l.create_tween()
	tw.tween_method(func(v: float) -> void:
		l.text = t("score_n", {"score": LocalizationService.format_number(int(v))}), 0.0, float(score), 0.9).set_ease(Tween.EASE_OUT)


func _add_coin_rows(box: VBoxContainer, result: Dictionary) -> void:
	var coins := int(result.get("coins", 0))
	if coins <= 0:
		return
	var row := UIKit.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(UIKit.texrect(ContentService.icon("coin"), Vector2(34, 34)))
	var amount := UIKit.label(t("coin_reward", {"count": coins}), UITheme.FONT_H2, true, null, HORIZONTAL_ALIGNMENT_CENTER, false)
	row.add_child(amount)
	box.add_child(row)
	var bonus := int(result.get("world_bonus", 0))
	if bonus > 0:
		box.add_child(UIKit.label(t("world_bonus", {"count": bonus}), UITheme.FONT_BODY, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER))
	AudioService.play("coin")
	# Optional: animated multiplier bar (×2 / ×3 / ×5) by watching a video.
	if not AdsService.is_rewarded_ready("win_double"):
		AdsService.load_rewarded("win_double")
		return
	var key := ("daily:" + date) if mode == "daily" else ("level:%d" % level.id)
	var gid := "ad:win_double:" + key
	var bar := WinMultiplierBar.new()
	bar.setup(coins, gid)
	bar.multiplied.connect(func(_mult: int, total_coins: int) -> void:
		if is_instance_valid(amount):
			amount.text = t("coin_reward", {"count": total_coins})
		AudioService.play("coin"))
	box.add_child(bar)


func on_back() -> bool:
	if _won:
		Router.reset_to("home")
	else:
		_open_pause()
	return true


func save_state() -> void:
	if controller and not _won:
		controller.stop_clock()
		controller.save()
		controller.start_clock()


func _track(event: String, props: Dictionary = {}) -> void:
	## Analytics for levels and the daily only (Play Together and Studio boards send none).
	if controller == null or controller.tracked():
		AnalyticsService.track(event, props)

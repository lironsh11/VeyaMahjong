extends TestCase
## End-to-end tests for Zen Flow (timer-free Clean-Pair Harmony Flow, calm sensory tray,
## non-punitive streaks), Direct-to-Level-1 FTUE inline guide, Scroll-safe ModalDialog,
## and HomeScreen Progressive Disclosure in English & Hebrew RTL.


func _reset() -> void:
	FeatureFlags.clear_overrides()
	SaveService.save_dir = "user://test_run"
	SaveService.delete_all()
	GameState.data = GameState.defaults()
	DailyService.today_override = ""
	RetentionService.today_override = ""
	EconomyService.reload_config()
	EconomyService._apply_start_grants()
	AnalyticsService.clear_local()
	AdsService.dispose()
	AdsService.initialize()


func test_new_intro_levels_1_to_3_valid_and_tray_solvable() -> void:
	for id in [1, 2, 3]:
		var L := ContentService.get_level(id)
		check(L != null and L.is_valid(), "level %d valid" % id)
		var rep := BoardValidator.validate(L, 200000)
		check(rep.ok and rep.witness_legal, "level %d solver + witness valid" % id)
		var picks := TraySolver.flatten(L.solution)
		check(TraySolver.replay_is_legal(L.build_state(), PackedInt32Array(), picks), "level %d tray witness legal" % id)


func test_timer_free_harmony_flow_end_to_end() -> void:
	_reset()
	var row := level_from_rows(
		["X.X.X.X.X.X.X.X"],
		[],
		["circle_1", "circle_1", "bamboo_2", "bamboo_2", "dragon_red", "wind_east", "wind_east", "dragon_red"]
	)
	var session := GameSession.start(row)
	var ctrl := BoardController.new(session, "level", false)
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	var board := BoardView.new()
	board.size = Vector2(520, 700)
	var tray := TrayView.new()
	tray.size = Vector2(520, TrayView.TRAY_H)
	root.add_child(tray)
	root.add_child(board)
	board.setup(session.state, "classic")
	ctrl.attach_view(board, tray)

	# Pair 1 (clean 2-tap): combo = 1
	ctrl._on_tap(0)
	check_eq(ctrl.combo, 0)
	ctrl._on_tap(1)
	check_eq(ctrl.combo, 1)
	check_eq(session.score, 10)

	# Pair 2 (clean 2-tap, zero timer expiry): combo = 2, calm indicator visible & static
	ctrl._on_tap(2)
	check_eq(ctrl.combo, 1, "1st tile of next pair never resets flow")
	ctrl._on_tap(3)
	check_eq(ctrl.combo, 2, "clean 2nd pair advances flow to 2")
	check_eq(session.score, 30)
	tray.show_combo(ctrl.combo)
	check(tray._bar_bg.visible, "harmony bar visible at combo >= 2")
	check(tray._bar.size.x > 0.0, "harmony bar has positive steady width")

	# Digging: put 2 unmatched tiles (4, 5) into tray -> flow resets quietly to 0
	ctrl._on_tap(4)
	check_eq(ctrl.combo, 2, "1st unmatched pick still preserves flow")
	ctrl._on_tap(5)
	check_eq(ctrl.combo, 0, "2nd unmatched pick (digging) resets flow")
	check(not tray._bar_bg.visible or tray._bar_bg.modulate.a <= 1.0)

	# Matching tile 6 (clears waiting tile 5 -> 0 unmatched picks since match): starts new flow at 1
	ctrl._on_tap(6)
	check_eq(ctrl.combo, 1)
	# Immediately matching tile 7 (clears waiting tile 4 -> 0 unmatched picks!): flow climbs to 2!
	ctrl._on_tap(7)
	check_eq(ctrl.combo, 2)
	check(session.completed)

	root.remove_child(board)
	root.remove_child(tray)
	board.free()
	tray.free()


func test_ftue_level_1_inline_guide_and_zero_pre_level_modal() -> void:
	_reset()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	Router.params = {"mode": "level", "level": 1, "ftue": true}
	var gp: Control = load(Router.SCREENS["gameplay"]).instantiate()
	root.add_child(gp)
	gp.size = Vector2(540, 960)
	gp.board.size = Vector2(528, 700)
	gp.board._relayout()

	# Even though new player owns 2 Extra Slots from intro_grants, NO pre-level modal opens!
	check_eq(EconomyService.count("extra_slot"), 2)
	check(not Router.has_modal(), "zero pre-level blocking modal on Level 1")
	check(bool(GameState.data.get("tutorial_done", false)), "Level 1 FTUE marks tutorial_done")

	gp._sync_ftue_guide()
	var bar: PanelContainer = gp.get("_ftue_bar")
	var lbl: Label = gp.get("_ftue_label")
	check(bar != null and bar.visible, "inline FTUE bar shown at start of Level 1")
	check_eq(lbl.text, LocalizationService.t("ftue_guide_match"))

	# Complete 1st witness pair -> guide advances to rules hint
	var p0: Vector2i = gp.level.solution[0]
	gp.controller._on_tap(p0.x)
	gp.controller._on_tap(p0.y)
	check(bar.visible, "FTUE bar still visible on move 1")
	check_eq(lbl.text, LocalizationService.t("ftue_guide_rules"))

	# Complete 2 more pairs -> guide hides automatically
	for k in [1, 2]:
		var pk: Vector2i = gp.level.solution[k]
		gp.controller._on_tap(pk.x)
		gp.controller._on_tap(pk.y)
	check(not bar.visible, "FTUE bar hides after 3 pairs")

	root.remove_child(gp)
	gp.free()
	Router.params = {}
	_reset()


func test_full_tray_rescue_preserves_streak_in_gameplay() -> void:
	_reset()
	for id in [1, 2]:
		ProgressionService.start_attempt(id)
		ProgressionService.complete_level(id, {"moves": 11, "hints": 0, "undos": 0, "fails": 0, "retry": 0})
	check_eq(ProgressionService.streak_count(), 2)

	var root: Window = (Engine.get_main_loop() as SceneTree).root
	Router.params = {"mode": "level", "level": 3, "restart": true}
	var gp: Control = load(Router.SCREENS["gameplay"]).instantiate()
	root.add_child(gp)

	# Simulate tray failure -> streak must NOT be wiped in _on_tray_failed!
	gp._on_tray_failed()
	check_eq(ProgressionService.streak_count(), 2, "tray full does not wipe streak before player rescues")

	root.remove_child(gp)
	gp.free()
	Router.params = {}
	_reset()


func test_home_progressive_disclosure_milestones() -> void:
	_reset()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for hi in [0, 3, 6, 8, 10]:
		for k in range(1, hi + 1):
			GameState.data.progress.completed[str(k)] = {"t": 0, "stars": 3}
		for loc in ["en", "he"]:
			LocalizationService.set_locale(loc)
			var home: Control = load(Router.SCREENS["home"]).instantiate()
			root.add_child(home)
			check(home.get_child_count() > 0, "Home built at hi=%d (%s)" % [hi, loc])
			var has_standing := home.find_child("standing_banner_btn", true, false) != null
			check_eq(has_standing, hi >= 8, "Standing banner gated to hi >= 8 (hi=%d, %s)" % [hi, loc])
			root.remove_child(home)
			home.free()
	LocalizationService.set_locale("en")
	_reset()

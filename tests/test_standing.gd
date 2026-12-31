extends TestCase
## Tests for StandingService, StandingDialog, and Standing/Leaderboard integration.


func _reset() -> void:
	GameState.data = GameState.defaults()
	StandingService.set_seed_for_tests(424242)


func test_harmony_points_and_percentile_monotonic() -> void:
	_reset()
	check_eq(StandingService.harmony_points(), 0, "fresh save starts at 0 Harmony pts")
	check_eq(StandingService.top_percent(), 99, "fresh save starts at Top 99%")
	check_eq(StandingService.player_rank_in_division(), 50, "fresh save starts at #50 in Blossom League")

	var prev_pts := 0
	var prev_top := 99
	for id in range(1, 35):
		ProgressionService.complete_level(id, {"score": 300, "stars": 3, "moves": 20, "hints": 0})
		var pts := StandingService.harmony_points()
		var top_pct := StandingService.top_percent(pts)
		check(pts > prev_pts, "level %d increases Harmony pts (%d -> %d)" % [id, prev_pts, pts])
		check(top_pct <= prev_top, "level %d never worsens Top %% (%d -> %d)" % [id, prev_top, top_pct])
		prev_pts = pts
		prev_top = top_pct
	check(prev_top <= 20, "34 clean 3-star levels reach Top 20%% or better (got %d%%)" % prev_top)
	_reset()


func test_replay_upgrade_increases_points_never_decreases() -> void:
	_reset()
	ProgressionService.complete_level(1, {"score": 80, "stars": 1, "moves": 16, "hints": 2})
	var p1 := StandingService.harmony_points()
	check(p1 > 0, "1-star clear awards positive Harmony pts")

	# Replay worse or same never decreases points
	ProgressionService.complete_level(1, {"score": 60, "stars": 1, "moves": 20, "hints": 3})
	check_eq(StandingService.harmony_points(), p1, "worse replay never reduces Harmony pts")

	# Replay cleaner with 3 stars & no hints increases Harmony pts
	ProgressionService.complete_level(1, {"score": 260, "stars": 3, "moves": 16, "hints": 0})
	var p2 := StandingService.harmony_points()
	check(p2 > p1, "upgrading stars and no-hint increases Harmony pts (%d -> %d)" % [p1, p2])
	_reset()


func test_division_table_invariants_and_promotion() -> void:
	_reset()
	for div_idx in StandingService.division_count():
		var d := StandingService.division_def(div_idx)
		var mid_pts := int(d.min_pts) + int((int(d.max_pts) - int(d.min_pts)) * 0.45)
		var rows := StandingService.division_table(div_idx, mid_pts)
		check_eq(rows.size(), StandingService.BRACKET_SIZE, "division %d has 50 rows" % div_idx)

		var you_count := 0
		var seen_names := {}
		for i in rows.size():
			var r: Dictionary = rows[i]
			check_eq(int(r.rank), i + 1, "rank sequential at index %d" % i)
			if i > 0:
				check(int(rows[i - 1].points) >= int(r.points), "table sorted descending at %d" % i)
			if bool(r.is_you):
				you_count += 1
			else:
				check(not seen_names.has(r.name), "unique rival name %s in div %d" % [r.name, div_idx])
				seen_names[r.name] = true
			check(ContentService.tile_texture("classic", str(r.avatar), false) != null, "valid tile avatar %s" % r.avatar)
		check_eq(you_count, 1, "player appears once in active division %d" % div_idx)

	# Verify next_goal accuracy: gaining `points_needed` always improves rank or promotes
	var pts := 220
	var rank_before := StandingService.player_rank_in_division(pts)
	var goal := StandingService.next_goal(pts)
	check_eq(str(goal.kind), "rival", "mid-bracket player targets next rival")
	var rank_after := StandingService.player_rank_in_division(pts + int(goal.points_needed))
	check(rank_after < rank_before, "earning points_needed overtakes rival (%d -> %d)" % [rank_before, rank_after])
	_reset()


func test_board_percentile_ignores_timer_and_frames_positively() -> void:
	_reset()
	var fast_stats := {"score": 480, "hints": 0, "undos": 0, "shuffles": 0, "fails": 0, "elapsed_ms": 12000}
	var calm_stats := {"score": 480, "hints": 0, "undos": 0, "shuffles": 0, "fails": 0, "elapsed_ms": 600000}
	var p_fast := StandingService.board_ahead_percent("level:12", fast_stats, 32)
	var p_calm := StandingService.board_ahead_percent("level:12", calm_stats, 32)
	check_eq(p_fast, p_calm, "board percentile never penalises slow/relaxed thinking time")
	check(p_calm >= 80 and p_calm <= 98, "clean high-combo solve scores strong realistic percentile (%d%%)" % p_calm)

	# Rough board with multiple shuffles and fails hides per-board % while still climbing overall
	var snap_before := StandingService.snapshot()
	ProgressionService.complete_level(1, {"score": 150, "stars": 1, "moves": 30, "hints": 3})
	var rough_stats := {"score": 150, "hints": 3, "undos": 3, "shuffles": 3, "fails": 2}
	var upd := StandingService.evaluate_after_win(snap_before, "level", 1, "", rough_stats, 30)
	check(int(upd.board_ahead_pct) < StandingService.MIN_POSITIVE_BOARD_PCT, "rough solve lands below positive threshold")
	check(not bool(upd.show_board_pct), "rough solve hides low board percentile instead of shaming")
	check(int(upd.ranks_climbed) > 0, "player still climbs the division table on win")

	# Daily puzzle records best daily percentile
	var d_before := StandingService.snapshot()
	ProgressionService.complete_daily("2026-12-29", {"score": 520, "stars": 3, "moves": 24, "hints": 0})
	var d_upd := StandingService.evaluate_after_win(d_before, "daily", 0, "2026-12-29", fast_stats, 32)
	check(bool(d_upd.show_board_pct), "clean daily solve shows daily percentile")
	check_eq(StandingService.daily_ahead_percent("2026-12-29"), int(d_upd.board_ahead_pct), "daily percentile persisted")
	_reset()


func test_profile_and_standing_ui_locales() -> void:
	_reset()
	ProgressionService.complete_level(1, {"score": 280, "stars": 3, "moves": 16, "hints": 0})
	ProgressionService.complete_level(2, {"score": 320, "stars": 3, "moves": 20, "hints": 0})
	StandingService.set_player_nickname("Liron")
	check_eq(StandingService.player_display_name(), "Liron")
	var av0 := StandingService.player_avatar()
	var av1 := StandingService.cycle_player_avatar()
	check(av1 != av0, "cycling avatar picks next Mahjong tile")

	var root: Window = (Engine.get_main_loop() as SceneTree).root
	# At level 2, HomeScreen keeps the Continue card serene (no #50 / Top 99% shock).
	var early_home: Control = load(Router.SCREENS["home"]).instantiate()
	root.add_child(early_home)
	check(early_home.find_child("standing_banner_btn", true, false) == null, "HomeScreen hides standing banner before level 8")
	root.remove_child(early_home)
	early_home.free()

	for id in range(3, 9):
		ProgressionService.complete_level(id, {"score": 300, "stars": 3, "moves": 20, "hints": 0})

	for loc in ["en", "he"]:
		LocalizationService.set_locale(loc)
		var dlg := StandingDialog.open(root, true)
		check(dlg.get_child_count() > 0, "StandingDialog built (%s)" % loc)
		dlg.try_dismiss()

		var home_scr: Control = load(Router.SCREENS["home"]).instantiate()
		root.add_child(home_scr)
		check(home_scr.find_child("standing_banner_btn", true, false) != null, "HomeScreen standing banner built at level 8+ (%s)" % loc)
		while Router.has_modal():
			var m: Node = Router._modals.back()
			Router.pop_modal(m)
			if is_instance_valid(m):
				m.get_parent().remove_child(m)
				m.free()
		root.remove_child(home_scr)
		home_scr.free()

	LocalizationService.set_locale("en")
	_reset()

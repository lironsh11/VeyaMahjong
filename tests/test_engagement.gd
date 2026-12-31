extends TestCase
## Engagement layer: score and stars, the win streak (first-try wins of new levels, its free
## extra slot and its fixed gifts), and the Extra Slot booster.

func _reset() -> void:
	FeatureFlags.clear_overrides()
	SaveService.save_dir = "user://test_run"
	SaveService.delete_all()
	GameState.data = GameState.defaults()
	EconomyService.reload_config()
	EconomyService._apply_start_grants()


func _clean() -> Dictionary:
	return {"moves": 10, "hints": 0, "undos": 0, "fails": 0, "retry": 0}


# --- score and stars -------------------------------------------------------------------

func test_points_and_stars() -> void:
	check_eq(Scoring.points_for(1), 10)
	check_eq(Scoring.points_for(4), 40)
	check_eq(Scoring.points_for(50), 100, "multiplier capped")
	check_eq(Scoring.base_score(20), 100, "10 pairs")
	check_eq(Scoring.clean_bonus(20, {"undos": 0, "fails": 0}), 50)
	check_eq(Scoring.clean_bonus(20, {"undos": 1}), 0, "an undo loses the clean bonus")
	check_eq(Scoring.clean_bonus(20, {"fails": 1}), 0, "a full tray loses it too")
	var relaxed := Scoring.final(100, 20, {})
	check_eq(int(relaxed.score), 150, "score + clean bonus")
	check_eq(int(relaxed.stars), 2, "clean board at any pace earns at least 2 stars")
	check_eq(int(Scoring.final(100, 20, {"undos": 1}).stars), 1, "no clean bonus and no flow: 1 star")
	check_eq(int(Scoring.final(190, 20, {}).stars), 3, "steady clean-pair flow: 3 stars")
	check_eq(int(Scoring.final(190, 20, {"undos": 2}).stars), 2, "without the bonus it drops a star")


func test_best_score_and_stars_are_kept() -> void:
	_reset()
	var s := _clean()
	s.score = 300
	s.stars = 2
	var r := ProgressionService.complete_level(1, s)
	check_eq(int(r.stars), 2)
	check(not bool(r.new_best), "a first clear is not a 'new best'")
	s.score = 200
	s.stars = 1
	r = ProgressionService.complete_level(1, s)
	check_eq(ProgressionService.level_stars(1), 2, "stars never go down")
	check_eq(int(r.best_score), 300)
	s.score = 500
	s.stars = 3
	r = ProgressionService.complete_level(1, s)
	check(bool(r.new_best))
	check_eq(ProgressionService.level_stars(1), 3)


# --- win streak ------------------------------------------------------------------------

func test_streak_counts_first_try_first_clears() -> void:
	_reset()
	for id in [1, 2]:
		check(not ProgressionService.start_attempt(id))
		var r := ProgressionService.complete_level(id, _clean())
		check_eq(int(r.streak), id)
	check_eq(ProgressionService.streak_count(), 2)
	var replay := ProgressionService.complete_level(1, _clean())
	check_eq(int(replay.streak), 0, "a replay is not counted")
	check_eq(ProgressionService.streak_count(), 2, "and does not break the streak")
	ProgressionService.start_attempt(3)
	var f := _clean()
	f.fails = 1
	check_eq(int(ProgressionService.complete_level(3, f).streak), 3, "rescuing a full tray and winning keeps the calm streak")
	ProgressionService.start_attempt(4)
	var retried := _clean()
	retried.retry = 1
	check_eq(int(ProgressionService.complete_level(4, retried).streak), 0, "a full restart retry is not counted")


func test_streak_breaks_on_fail_and_retry() -> void:
	_reset()
	for id in [1, 2, 3]:
		ProgressionService.start_attempt(id)
		ProgressionService.complete_level(id, _clean())
	check(ProgressionService.streak_bonus_active(), "3 in a row: extra slot bonus")
	check_eq(ProgressionService.break_streak("fail"), 3)
	check_eq(ProgressionService.streak_count(), 0)
	check_eq(ProgressionService.streak_best(), 3, "best is kept")
	check_eq(ProgressionService.break_streak("fail"), 0, "nothing to break twice")
	# A fresh restart of the level being attempted is a retry.
	ProgressionService.start_attempt(4)
	ProgressionService.complete_level(4, _clean())
	check_eq(ProgressionService.streak_count(), 1)
	check(not ProgressionService.start_attempt(5))
	check(ProgressionService.start_attempt(5), "second fresh start = retry")
	check_eq(ProgressionService.streak_count(), 0)
	check(not ProgressionService.start_attempt(1), "completed levels never count as retries")


func test_streak_gifts_paid_once_per_streak() -> void:
	_reset()
	var hints := EconomyService.count("hint")
	var gifts := 0
	for id in range(1, 8):
		ProgressionService.start_attempt(id)
		var r := ProgressionService.complete_level(id, _clean())
		gifts += Dictionary(r.streak_gift).size()
	check_eq(gifts, 2, "gifts at 5 and 7")
	check_eq(EconomyService.count("hint"), hints + 1)
	# A new streak can earn them again (new run id), the same streak never twice.
	ProgressionService.break_streak("fail")
	GameState.data.streak.count = 4
	ProgressionService.start_attempt(8)
	check(not Dictionary(ProgressionService.complete_level(8, _clean()).streak_gift).is_empty(), "new streak, new gift")


func test_migration_adds_streak() -> void:
	var old := {"schema_version": 2, "settings": {}, "economy": {"coins": 10, "inv": {"hint": 1}}}
	var m := GameState.migrate(old)
	check_eq(int(m.schema_version), GameState.defaults().schema_version)
	check_eq(int(m.streak.count), 0)
	check_eq(int(m.economy.inv.hint), 1, "inventory kept")
	check_eq(int(m.economy.inv.extra_slot), 0, "new booster starts at 0 before the intro gift")


# --- Extra Slot ------------------------------------------------------------------------

func test_extra_slot_economy() -> void:
	_reset()
	check(EconomyService.items().has("extra_slot"))
	check_eq(EconomyService.count("extra_slot"), 2, "intro gift for everyone")
	EconomyService._apply_start_grants()
	check_eq(EconomyService.count("extra_slot"), 2, "intro gift only once")
	check(EconomyService.price("extra_slot", 1) > 0, "sold for coins")


func test_extra_slot_in_session() -> void:
	var faces := ["circle_1", "circle_2", "circle_3", "circle_4", "circle_5", "circle_5", "circle_4", "circle_3", "circle_2", "circle_1"]
	var L := level_from_rows(["XXXXXXXXXX"], [], faces)
	var g := GameSession.start(L)
	for i in 4:
		g.tap(i)
	check(g.failed)
	check(g.add_slot(), "an extra slot rescues a full tray")
	check(not g.failed)
	check_eq(g.capacity, 5)
	check_eq(g.tap(4).r, GameSession.Tap.FAILED, "a 5th unmatched tile still loses")
	g.undo()
	check_eq(g.capacity, 5, "undo never takes the slot away")
	check(g.add_slot())
	check(not g.add_slot(), "at most two extra slots")
	var g2 := GameSession.restore(L, JSON.parse_string(JSON.stringify(g.to_dict())))
	check(g2 != null and g2.capacity == GameSession.MAX_CAPACITY, "capacity saved")
	var st := L.build_state()
	check_eq(TraySolver.new(100000, 0, 5).solve(st).result, BoardSolver.Result.SOLVED, "more room never hurts solvability")


func test_v4_migration_drops_old_level_board() -> void:
	# Levels were rebuilt as screen-filling boards: a level saved mid-game starts fresh, the
	# daily keeps its own key check, and progress is untouched.
	var old := {"schema_version": 3, "settings": {}, "progress": {"completed": {"5": {"t": 0, "stars": 2}}, "light_sources": ["level:5"]},
		"active_session": {"mode": "level", "key": "level:6", "level_id": 6, "session": {}}}
	var m := GameState.migrate(old)
	check(Dictionary(m.active_session).is_empty(), "old level board dropped")
	check(m.progress.completed.has("5"), "progress kept")
	var old2 := {"schema_version": 3, "settings": {}, "active_session": {"mode": "daily", "key": "daily:2026-10-19", "session": {}}}
	check_eq(str(GameState.migrate(old2).active_session.mode), "daily", "daily snapshot left to its own checks")


# --- Smart rating prompt ---------------------------------------------------------------

func test_rating_prompt_state_transitions() -> void:
	_reset()
	check(not ProgressionService.should_prompt_rating(5, true), "not at level 5 anymore")
	check(not ProgressionService.should_prompt_rating(11, true), "not before level 12")
	check(not ProgressionService.should_prompt_rating(12, false), "never on replay")
	check(not ProgressionService.should_prompt_rating(12, true, false), "never on a rough non-clean board")
	check(ProgressionService.should_prompt_rating(12, true, true), "prompts at level 12 clean first clear")
	ProgressionService.record_rating_prompt(12, false)
	check(not ProgressionService.should_prompt_rating(12, true), "does not re-prompt at level 12")
	check(not ProgressionService.should_prompt_rating(27, true), "waits until level 28 after later")
	check(ProgressionService.should_prompt_rating(28, true), "re-prompts once at level 28")
	ProgressionService.record_rating_prompt(28, false)
	check(not ProgressionService.should_prompt_rating(28, true), "stops after 2 prompts")
	# Accepting rate_now at level 12 stops all future prompts.
	_reset()
	check(ProgressionService.should_prompt_rating(12, true))
	ProgressionService.record_rating_prompt(12, true)
	check(not ProgressionService.should_prompt_rating(28, true), "stops permanently once rated")


# --- Phase 2: Harmony Flow Bonus & Special Tiles --------------------------------------

func test_special_tiles_assignment_and_resync() -> void:
	var l7 := ContentService.get_level(7)
	var st7 := l7.build_state()
	var sp7 := SpecialTiles.assign(7, st7)
	check(sp7.golden.is_empty(), "no golden pair before level 8")
	check(sp7.mystery.is_empty(), "no mystery tiles before level 101")

	var l8 := ContentService.get_level(8)
	var st8 := l8.build_state()
	var sp8 := SpecialTiles.assign(8, st8)
	check_eq(sp8.golden.size(), 2, "level 8 gets a golden pair")
	check_eq(st8.keys[sp8.golden[0]], st8.keys[sp8.golden[1]], "golden pair shares match key")
	check(sp8.mystery.is_empty(), "no mystery tiles on level 8")
	var sp8_again := SpecialTiles.assign(8, l8.build_state())
	check_eq(sp8.golden, sp8_again.golden, "golden assignment is deterministic")

	var l105 := ContentService.get_level(105)
	var st105 := l105.build_state()
	var sp105 := SpecialTiles.assign(105, st105)
	check_eq(sp105.golden.size(), 2, "world 2 gets golden pair")
	check(sp105.mystery.size() >= 1 and sp105.mystery.size() <= SpecialTiles.MYSTERY_MAX_COUNT, "world 2 gets up to 4 mystery tiles")
	for idx in sp105.mystery:
		check(not st105.is_free(idx), "mystery tile %d starts blocked" % idx)
		check(not sp105.golden.has(idx), "mystery tile never overlaps golden pair")

	# Resync after shuffle preserves a valid golden pair for golden_key.
	var g := GameSession.start(l8)
	var res := g.shuffle()
	check(res.ok)
	var synced := SpecialTiles.resync_golden(g.state, int(sp8.golden_key), sp8.golden, g.tray)
	check_eq(synced.size(), 2)
	check_eq(g.state.keys[synced[0]], int(sp8.golden_key))
	check_eq(g.state.keys[synced[1]], int(sp8.golden_key))


func test_harmony_and_golden_bonuses_are_idempotent() -> void:
	_reset()
	check_eq(Scoring.harmony_bonus(3), 0)
	check_eq(Scoring.harmony_bonus(4), 5)
	check_eq(Scoring.harmony_bonus(6), 10)
	check_eq(Scoring.harmony_bonus(8), 15)

	var c0 := EconomyService.coins()
	var stats := _clean()
	stats["best_combo"] = 6
	stats["golden_cleared"] = 1
	var r1 := ProgressionService.complete_level(8, stats)
	check_eq(int(r1.harmony_bonus), 10, "combo 6 pays harmony bonus on first clear")
	check_eq(int(r1.golden_bonus), 15, "golden pair pays 15 coins")
	var expect := c0 + EconomyService.level_reward(8) + 10 + 15
	check_eq(EconomyService.coins(), expect)

	# Replaying the same level cannot farm harmony or golden bonus again.
	var r2 := ProgressionService.complete_level(8, stats)
	check_eq(int(r2.harmony_bonus), 0, "replay cannot farm harmony bonus")
	check_eq(int(r2.golden_bonus), 0, "replay cannot farm golden bonus")
	check_eq(EconomyService.coins(), expect)

	# Undoing a golden pair match in GameSession clears golden_cleared flag.
	var row := level_from_rows(["X.X.X.X"], [], ["circle_1", "circle_1", "circle_2", "circle_2"])
	var gs := GameSession.start(row)
	gs.tap(0)
	gs.tap(1)
	gs.mark_golden_cleared()
	check_eq(int(gs.stats.golden_cleared), 1)
	check(gs.undo().t == "p")
	check_eq(int(gs.stats.golden_cleared), 0, "undo reverts golden_cleared")


func test_gameplay_screen_phase2_ui() -> void:
	_reset()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for lvl in [8, 105]:
		Router.params = {"mode": "level", "level": lvl, "restart": true}
		var scr: Control = load(Router.SCREENS["gameplay"]).instantiate()
		root.add_child(scr)
		check(scr.session != null and scr.board != null, "level %d built" % lvl)
		check(scr.find_child("auto_finish", true, false) == null, "auto_finish removed on level %d" % lvl)
		check_eq(scr.controller.golden_tiles.size(), 2, "level %d has golden pair" % lvl)
		if lvl >= 101:
			check(not scr.controller.mystery_tiles.is_empty(), "level %d has mystery tiles" % lvl)
		scr._open_win({"first_time": true, "light_awarded": true, "lights": 1, "next_progress": Vector2i(1, 5),
			"discoveries": [], "themes": [], "backs": [], "coins": 20, "world_bonus": 0, "harmony_bonus": 10, "golden_bonus": 15},
			{"score": 250, "stars": 3, "clean_bonus": 50, "best_combo": 6, "elapsed_ms": 10000})
		root.remove_child(scr)
		scr.free()
	Router.params = {}
	_reset()

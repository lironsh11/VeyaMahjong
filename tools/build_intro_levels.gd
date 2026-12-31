extends SceneTree
## Builds levels 1-3 (Aurora Garden FTUE intro) as real 2-layer 3D LayoutTemplates boards
## that fill the portrait play area with large tiles (>= 84 px, >= 88% fill) and ramp smoothly
## into Level 4 (30 tiles, score 13.6, family "frame"), replacing the legacy flat 1-layer grids.
##   godot --headless --path . -s res://tools/build_intro_levels.gd

const BUILD_ID := "levels-1-3-v1"
const OUT_PATH := "res://data/levels/levels_001_003_generated.json"
const PLAYOUTS := 32
const MIN_FIT_TILE := 84.0
const MIN_FILL := 0.88


func _initialize() -> void:
	await process_frame
	var early: Array = JSON.parse_string(FileAccess.get_file_as_string(LevelCatalog.EARLY_PATH))
	var lvl4_score := float(early[0].metrics.score)
	var lvl4_family := str(early[0].layout_id).get_slice(":", 2)

	var gen := BoardGenerator.new()
	var pool: Array = []
	var caps := {}
	for k in 2400:
		var rng := SeededRng.new(SeededRng.hash_string("%s|cand|%d" % [BUILD_ID, k]))
		var cols := 5
		var target: int = [20, 22, 24, 26, 28][k % 5]
		var t := LayoutTemplates.pick(rng, target, cols, 2, 2, caps)
		if t.is_empty():
			continue
		var positions: Array = t.positions
		if LayoutTemplates.layer_count(positions) < 2:
			continue
		var has_half := false
		for p in positions:
			if p.x % 2 != 0 or p.y % 2 != 0:
				has_half = true
				break
		if not has_half:
			continue
		var geo := BoardGeometry.from_positions(positions)
		if not geo.errors.is_empty():
			continue
		var fr := LayoutGenerator.fill_ratio(positions, BoardFit.PLAY_AREA)
		var fit := BoardFit.fit_tile_width(geo, BoardFit.PLAY_AREA)
		var best_fit := BoardFit.fit_tile_width(BoardGeometry.from_positions(BoardFit.best_orientation(positions)), BoardFit.PLAY_AREA)
		if fit < MIN_FIT_TILE or fit < best_fit - 0.01 or fr.x < MIN_FILL or fr.y < MIN_FILL:
			continue
		gen.spread_bias = [0.2, 0.35, 0.5][k % 3]
		var L := gen.generate_level(positions, "%s|board|%d" % [BUILD_ID, k], {
			"layout_id": "tpl:%s:%s:%d" % [LayoutTemplates.VERSION, t.family, k],
			"key": "intro:%d" % k,
			"world": "aurora_garden",
		})
		if not L.is_valid() or _mirror_rate(L) >= 0.35:
			continue
		var rep := BoardValidator.validate(L, 200000)
		if not rep.ok or not rep.witness_legal:
			continue
		var an := DifficultyAnalyzer.analyze(L, PLAYOUTS, 11)
		if float(an.dead_end_rate) > 0.0 or float(an.score) > lvl4_score:
			continue
		pool.append({"k": k, "family": str(t.family), "L": L, "an": an, "fit": fit, "fr": fr})

	print("Intro candidate pool: %d (level 4 score=%.1f, family=%s)" % [pool.size(), lvl4_score, lvl4_family])
	# Choose 3 boards with non-decreasing tile counts & scores, distinct adjacent families, and level 3 != lvl4_family.
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.an.tiles) != int(b.an.tiles):
			return int(a.an.tiles) < int(b.an.tiles)
		return float(a.an.score) < float(b.an.score))

	var best_triple: Array = []
	var best_cost := INF
	var want_scores := [lvl4_score - 2.4, lvl4_score - 1.3, lvl4_score - 0.4]
	var want_tiles := [22, 24, 28]
	for i in pool.size():
		var a: Dictionary = pool[i]
		for j in range(i + 1, pool.size()):
			var b: Dictionary = pool[j]
			if b.family == a.family or float(b.an.score) < float(a.an.score) or int(b.an.tiles) < int(a.an.tiles):
				continue
			for m in range(j + 1, pool.size()):
				var c: Dictionary = pool[m]
				if c.family == b.family or c.family == lvl4_family or float(c.an.score) < float(b.an.score) or int(c.an.tiles) < int(b.an.tiles):
					continue
				var cost := absf(float(a.an.score) - want_scores[0]) \
					+ absf(float(b.an.score) - want_scores[1]) \
					+ absf(float(c.an.score) - want_scores[2]) \
					+ 0.25 * (absf(int(a.an.tiles) - want_tiles[0]) + absf(int(b.an.tiles) - want_tiles[1]) + absf(int(c.an.tiles) - want_tiles[2]))
				if cost < best_cost:
					best_cost = cost
					best_triple = [a, b, c]

	if best_triple.size() != 3:
		push_error("Could not find suitable 3-board intro sequence from pool of %d" % pool.size())
		quit(1)
		return

	var out: Array = []
	for idx in 3:
		var pick: Dictionary = best_triple[idx]
		var L: LevelDefinition = pick.L
		var an: Dictionary = pick.an
		var id := idx + 1
		var d := L.to_dict()
		d.id = id
		d.world = "aurora_garden"
		d.difficulty_band = str(an.band)
		d["build"] = BUILD_ID
		d["analysis_key"] = L.key
		d["metrics"] = {
			"score": an.score, "dead_end_rate": an.dead_end_rate, "layers": an.layers,
			"opening_pairs": an.opening_pairs, "avg_choices": an.avg_choices,
			"stacked_ratio": an.stacked_ratio, "solver_nodes": an.solver_nodes,
		}
		out.append(d)
		print("Level %d: %s | tiles=%d layers=%d tile_px=%.0f fill=%.2f/%.2f score=%.1f dead=%.2f" % [
			id, L.layout_id, int(an.tiles), int(an.layers), float(pick.fit), float(pick.fr.x), float(pick.fr.y), float(an.score), float(an.dead_end_rate)
		])

	var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " ", false))
	f.close()
	print("Wrote %s" % OUT_PATH)
	quit(0)


static func _mirror_rate(L: LevelDefinition) -> float:
	var at := {}
	var mn := 1 << 30
	var mx := -(1 << 30)
	for t in L.tiles:
		at[Vector3i(t.gx, t.gy, t.z)] = t.face
		mn = mini(mn, t.gx)
		mx = maxi(mx, t.gx)
	var n := 0
	var m := 0
	for t in L.tiles:
		if t.gx * 2 == mn + mx:
			continue
		n += 1
		if at.get(Vector3i(mn + mx - t.gx, t.gy, t.z), "") == t.face:
			m += 1
	return float(m) / float(maxi(1, n))

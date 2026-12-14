class_name SpecialTiles
extends RefCounted
## Pure deterministic overlay for Golden Pair (level >= 8) and Mystery / Fog tiles (level >= 101).
## Zero impact on solver, freedom, or matching rules; purely visual + reward overlay keyed by level id.

const GOLDEN_MIN_LEVEL := 8
const MYSTERY_MIN_LEVEL := 101
const MYSTERY_MAX_COUNT := 4


static func assign(level_id: int, state: BoardState) -> Dictionary:
	var golden := PackedInt32Array()
	var mystery := PackedInt32Array()
	var golden_key := -1
	if state == null:
		return {"golden": golden, "mystery": mystery, "golden_key": golden_key}

	if level_id >= GOLDEN_MIN_LEVEL:
		var groups := {}
		var bonus_key := {}
		for i in state.size():
			if state.is_removed(i):
				continue
			var k := state.keys[i]
			if k < 0:
				continue
			if not groups.has(k):
				groups[k] = PackedInt32Array()
				bonus_key[k] = MahjongRules.is_bonus(state.faces[i])
			groups[k].append(i)
		var tier_exact_non_bonus: Array = []
		var tier_non_bonus: Array = []
		var tier_exact_any: Array = []
		var tier_any: Array = []
		var keys_sorted := groups.keys()
		keys_sorted.sort()
		for k in keys_sorted:
			var g: PackedInt32Array = groups[k]
			if g.size() < 2:
				continue
			var is_b := bool(bonus_key.get(k, false))
			if not is_b and g.size() == 2:
				tier_exact_non_bonus.append(k)
			if not is_b:
				tier_non_bonus.append(k)
			if g.size() == 2:
				tier_exact_any.append(k)
			tier_any.append(k)
		var pool: Array = tier_exact_non_bonus
		if pool.is_empty():
			pool = tier_non_bonus
		if pool.is_empty():
			pool = tier_exact_any
		if pool.is_empty():
			pool = tier_any
		if not pool.is_empty():
			var rng := SeededRng.new(SeededRng.hash_string("golden|" + str(level_id)))
			golden_key = int(rng.pick(pool))
			var g_arr: Array = Array(groups[golden_key])
			rng.shuffle(g_arr)
			var pair := [int(g_arr[0]), int(g_arr[1])]
			pair.sort()
			golden = PackedInt32Array(pair)

	if level_id >= MYSTERY_MIN_LEVEL:
		var blocked: Array = []
		for i in state.size():
			if not state.is_removed(i) and not state.is_free(i) and not golden.has(i):
				blocked.append(i)
		if not blocked.is_empty():
			var mrng := SeededRng.new(SeededRng.hash_string("mystery|" + str(level_id)))
			mrng.shuffle(blocked)
			var picked: Array = []
			for k in mini(MYSTERY_MAX_COUNT, blocked.size()):
				picked.append(int(blocked[k]))
			picked.sort()
			mystery = PackedInt32Array(picked)

	return {"golden": golden, "mystery": mystery, "golden_key": golden_key}


static func resync_golden(state: BoardState, golden_key: int, current_golden: PackedInt32Array, tray: PackedInt32Array) -> PackedInt32Array:
	## Keeps golden pair consistent after a board shuffle (which permutes remaining board faces
	## while keeping tray tiles untouched).
	if state == null or golden_key < 0:
		return PackedInt32Array()
	var kept: Array = []
	for t in current_golden:
		if tray.has(t) and t >= 0 and t < state.size() and state.keys[t] == golden_key:
			kept.append(int(t))
	for i in state.size():
		if kept.size() >= 2:
			break
		if not state.is_removed(i) and state.keys[i] == golden_key and not kept.has(i):
			kept.append(i)
	if kept.size() != 2:
		return PackedInt32Array()
	kept.sort()
	return PackedInt32Array(kept)

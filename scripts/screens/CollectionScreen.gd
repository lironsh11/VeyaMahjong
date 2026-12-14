extends Screen
## Tile theme gallery with real tile previews and Locked / Unlocked / Equipped states, plus
## the tile backs earned by finishing the newer worlds.
## Equipping applies immediately (next board render) and persists across launches.

const PREVIEW_FACES := ["dragon_red", "circle_5", "bamboo_1", "flower_plum"]


func build_background() -> void:
	UIKit.fullscreen_bg(self, ContentService.world_bg("aurora_garden", "gameplay", AccessibilityService.low_profile), 0.1, Color.WHITE)


func build() -> void:
	var root := UIKit.vbox(10)
	safe.add_child(root)
	root.add_child(UIKit.header(t("tile_collections"), func() -> void: Router.back(), true))
	var list := UIKit.vbox(12)
	root.add_child(UIKit.scroll(list))
	# Blossom Postcard Album section
	list.add_child(UIKit.label(t("album_title"), UITheme.FONT_H2, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(UIKit.label(t("album_total_progress", {"owned": RetentionService.owned_cards().size(), "total": RetentionService.total_cards_count()}), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	for s in RetentionService.album_sets():
		list.add_child(_album_set_card(s))
	list.add_child(UIKit.label(t("tile_collections"), UITheme.FONT_H2, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	var equipped := ProgressionService.equipped_theme()
	for th in ContentService.themes():
		list.add_child(_theme_card(str(th.id), equipped))
	# Tile backs (one per newer world, earned by finishing it)
	if not ContentService.tile_backs().is_empty():
		list.add_child(UIKit.label(t("tile_backs"), UITheme.FONT_H2, true, null, HORIZONTAL_ALIGNMENT_CENTER))
		var eq_back := ProgressionService.equipped_back()
		for b in ContentService.tile_backs():
			list.add_child(_back_card(str(b.id), eq_back))
	# Bloom summary (the other collectible)
	var p := UIKit.panel("CardFlat")
	var h := UIKit.hbox(10)
	p.add_child(h)
	h.add_child(UIKit.texrect(ContentService.tex("ui/rewards/flower.png"), Vector2(48, 48)))
	var lbl := UIKit.label(t("discoveries_found", {"found": ProgressionService.discoveries_unlocked_count(), "total": ContentService.all_discoveries().size()}), UITheme.FONT_BODY, true)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(lbl)
	h.add_child(UIKit.button(t("open"), "gold", "small", func() -> void: Router.go("bloom")))
	list.add_child(p)
	root.add_child(UIKit.bottom_nav("collection"))


func _theme_card(theme_id: String, equipped: String) -> Control:
	var unlocked := ProgressionService.is_theme_unlocked(theme_id)
	var is_eq := theme_id == equipped
	var p := UIKit.panel("CollectionCard")
	var v := UIKit.vbox(8)
	p.add_child(v)
	var top := UIKit.hbox(8)
	var name_l := UIKit.label(t("theme_" + theme_id), UITheme.FONT_H2, true)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	if is_eq:
		top.add_child(UIKit.chip(t("equipped"), "ChipEmerald"))
	elif unlocked:
		top.add_child(UIKit.chip(t("unlocked"), "BadgeGreen"))
	else:
		top.add_child(UIKit.chip(t("locked"), "ChipCream"))
	v.add_child(top)
	var tiles_row := UIKit.hbox(6)
	tiles_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tiles_row.layout_direction = Control.LAYOUT_DIRECTION_LTR
	for f in PREVIEW_FACES:
		var tr := UIKit.texrect(ContentService.tile_texture(theme_id, f, false), Vector2(64, 82))
		if not unlocked:
			tr.modulate = Color(1, 1, 1, 0.55)
		tiles_row.add_child(tr)
	v.add_child(tiles_row)
	if is_eq:
		pass
	elif unlocked:
		v.add_child(UIKit.button(t("equip"), "green", "small", func() -> void:
			if ProgressionService.equip_theme(theme_id):
				AudioService.play("reward")
				Router.toast(t("theme_equipped", {"name": t("theme_" + theme_id)}))
				_rebuild()))
	else:
		v.add_child(UIKit.label(ProgressionService.theme_unlock_hint(theme_id), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	return p


func _back_card(back_id: String, equipped: String) -> Control:
	## A tile back shows while a new board flips face-up; it never changes how tiles match.
	var unlocked := ProgressionService.is_back_unlocked(back_id)
	var is_eq := back_id == equipped
	var world_name := t(ContentService.world_name_key(back_id))
	var p := UIKit.panel("CollectionCard")
	var h := UIKit.hbox(12)
	p.add_child(h)
	var img := UIKit.texrect(ContentService.tile_back_texture(back_id), Vector2(64, 80))
	if not unlocked:
		img.modulate = Color(1, 1, 1, 0.55)
	h.add_child(img)
	var v := UIKit.vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	var top := UIKit.hbox(8)
	var name_l := UIKit.label(t("tile_back_name", {"world": world_name}), UITheme.FONT_BODY, true)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	if is_eq:
		top.add_child(UIKit.chip(t("equipped"), "ChipEmerald"))
	elif unlocked:
		top.add_child(UIKit.chip(t("unlocked"), "BadgeGreen"))
	else:
		top.add_child(UIKit.chip(t("locked"), "ChipCream"))
	v.add_child(top)
	if is_eq:
		v.add_child(UIKit.button(t("unequip_back"), "cream", "small", func() -> void:
			if ProgressionService.equip_back(""):
				_rebuild()))
	elif unlocked:
		v.add_child(UIKit.button(t("equip_back"), "green", "small", func() -> void:
			if ProgressionService.equip_back(back_id):
				AudioService.play("reward")
				Router.toast(t("tile_back_equipped", {"world": world_name}))
				_rebuild()))
	else:
		v.add_child(UIKit.label(t("unlock_back_by_world", {"world": world_name}), UITheme.FONT_SMALL, false, UITheme.text_soft()))
	return p


func _album_set_card(set_def: Dictionary) -> Control:
	var wid := str(set_def.get("world", ""))
	var world_name := t(ContentService.world_name_key(wid))
	var cards: Array = set_def.get("cards", [])
	var owned_in_set := 0
	for c in cards:
		if RetentionService.has_card(str(c.get("id", ""))):
			owned_in_set += 1
	var complete := RetentionService.is_set_complete(wid)
	var claimed := RetentionService.is_set_claimed(wid)
	var set_reward := RetentionService.album_set_reward()

	var p := UIKit.panel("CollectionCard")
	var v := UIKit.vbox(8)
	p.add_child(v)
	var top := UIKit.hbox(8)
	var nl := UIKit.label(world_name, UITheme.FONT_BODY, true)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nl)
	if claimed:
		top.add_child(UIKit.chip(t("claimed_short"), "BadgeGreen"))
	elif complete:
		top.add_child(UIKit.chip(t("ready_short"), "BadgeGold"))
	else:
		top.add_child(UIKit.chip(t("album_set_progress", {"owned": owned_in_set, "total": cards.size()}), "ChipCream"))
	v.add_child(top)

	var row := UIKit.hbox(6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.layout_direction = Control.LAYOUT_DIRECTION_LTR
	for c in cards:
		var cid := str(c.get("id", ""))
		var has_c := RetentionService.has_card(cid)
		var d := RetentionService.card_discovery(cid)
		var tex: Texture2D = ContentService.discovery_texture(d, false) if not d.is_empty() else ContentService.icon("flower")
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.IVORY, 0.9), 10, UITheme.GOLD if has_c else Color("E8CFA0"), 2 if has_c else 1, 4))
		var img := UIKit.texrect(tex, Vector2(54, 54))
		if not has_c:
			img.modulate = Color(0.2, 0.25, 0.35, 0.25)
		frame.add_child(img)
		row.add_child(frame)
	v.add_child(row)

	if complete and not claimed:
		v.add_child(UIKit.button(t("album_claim_set", {"coins": int(set_reward.get("coins", 500))}), "green", "small", func() -> void:
			if RetentionService.claim_set_reward(wid):
				AudioService.play("reward")
				AccessibilityService.haptic("win")
				Router.toast(t("album_set_claimed_toast", {"world": world_name, "coins": int(set_reward.get("coins", 500))}))
				_rebuild()))
	return p

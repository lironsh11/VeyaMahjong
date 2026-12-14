class_name StarChestDialog
extends RefCounted
## Celebratory Star Chest modal with optional rewarded ad to double the chest coins.

static func open(parent: Node, on_done: Callable = Callable()) -> ModalDialog:
	var res := RetentionService.open_star_chest()
	if res.is_empty():
		return null
	var t := LocalizationService.t
	AudioService.play("reward")
	AccessibilityService.haptic("win")
	var chest_num := int(res.get("chest_num", 1))
	var coins := int(res.get("coins", 150))
	var booster := str(res.get("booster", "hint"))
	var card := str(res.get("card", ""))

	var m := ModalDialog.open(parent, t.call("star_chest_opened_title"), t.call("star_chest_opened_body", {"chest": chest_num}))
	var box := UIKit.vbox(10)
	var chest_img := UIKit.texrect(ContentService.tex("ui/rewards/chest.png"), Vector2(84, 84))
	chest_img.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(chest_img)

	var coin_row := UIKit.hbox(8)
	coin_row.alignment = BoxContainer.ALIGNMENT_CENTER
	coin_row.add_child(UIKit.texrect(ContentService.icon("coin"), Vector2(30, 30)))
	var coin_lbl := UIKit.label(t.call("coin_reward", {"count": coins}), UITheme.FONT_H2, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_CENTER, false)
	coin_row.add_child(coin_lbl)
	box.add_child(coin_row)

	var boost_row := UIKit.hbox(8)
	boost_row.alignment = BoxContainer.ALIGNMENT_CENTER
	boost_row.add_child(UIKit.texrect(ContentService.icon(booster), Vector2(26, 26)))
	boost_row.add_child(UIKit.label(t.call("spin_prize_booster", {"count": 1, "item": t.call(booster)}), UITheme.FONT_BODY, true, UITheme.GREEN, HORIZONTAL_ALIGNMENT_CENTER, false))
	box.add_child(boost_row)

	if card != "":
		var d := RetentionService.card_discovery(card)
		var cname: String = LocalizationService.t("disc_" + str(d.get("sprite", ""))) if not d.is_empty() else card
		var card_row := UIKit.hbox(8)
		card_row.alignment = BoxContainer.ALIGNMENT_CENTER
		if not d.is_empty():
			card_row.add_child(UIKit.texrect(ContentService.discovery_texture(d, false), Vector2(34, 34)))
		card_row.add_child(UIKit.label(t.call("album_card_name", {"name": cname}), UITheme.FONT_BODY, true, UITheme.VIOLET, HORIZONTAL_ALIGNMENT_CENTER, false))
		box.add_child(card_row)

	if AdsService.is_rewarded_ready("star_chest_double"):
		var ad := UIKit.button(t.call("star_chest_double_coins", {"coins": coins}), "violet", "small")
		var gid := "star_chest_double:%d" % chest_num
		ad.pressed.connect(func() -> void:
			ad.disabled = true
			AdsService.rewarded_result.connect(func(placement: String, status: String) -> void:
				if placement != "star_chest_double":
					return
				if status == "granted":
					AudioService.play("coin")
					if is_instance_valid(coin_lbl):
						coin_lbl.text = t.call("coin_reward", {"count": coins * 2})
					if is_instance_valid(ad):
						ad.visible = false
					Router.toast(t.call("star_chest_doubled_toast"))
				elif status != "not_completed":
					Router.toast(t.call("ad_unavailable"))
					if is_instance_valid(ad):
						ad.visible = false
				elif is_instance_valid(ad):
					ad.disabled = false, CONNECT_ONE_SHOT)
			AdsService.show_rewarded("star_chest_double", gid, RetentionService.double_star_chest_coins.bind(chest_num, gid, coins)))
		box.add_child(ad)
	else:
		AdsService.load_rewarded("star_chest_double")

	m.add_content(box)
	m.add_action(t.call("ok"), "ok", "green")
	if on_done.is_valid():
		m.closed.connect(func(_r: String) -> void: on_done.call())
	return m

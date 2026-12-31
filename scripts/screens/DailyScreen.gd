extends Screen
## Daily Puzzle: today's deterministic board, a month calendar of the playable archive
## (last 30 days; missed days stay playable, no streaks), optional daily tasks with a single
## once-per-day Light, and a privacy-safe share card (date + solved, nothing personal).

var _selected: String = ""
var _month: Vector2i = Vector2i.ZERO   # (year, month)
var _play_btn: Button
var _status: Label
var _ad_cb: Callable


func _ready() -> void:
	_selected = str(Router.params.get("date", DailyService.today()))
	var parts := _selected.split("-")
	_month = Vector2i(int(parts[0]), int(parts[1]))
	super._ready()
	if not DailyService.tasks_changed.is_connected(_on_relayout):
		DailyService.tasks_changed.connect(_on_relayout)
	if not AdsService.availability_changed.is_connected(_on_relayout):
		AdsService.availability_changed.connect(_on_relayout)
	if not CrossPromoService.promo_changed.is_connected(_on_relayout):
		CrossPromoService.promo_changed.connect(_on_relayout)


func _exit_tree() -> void:
	if DailyService.tasks_changed.is_connected(_on_relayout):
		DailyService.tasks_changed.disconnect(_on_relayout)
	if AdsService.availability_changed.is_connected(_on_relayout):
		AdsService.availability_changed.disconnect(_on_relayout)
	if CrossPromoService.promo_changed.is_connected(_on_relayout):
		CrossPromoService.promo_changed.disconnect(_on_relayout)
	if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
		AdsService.rewarded_result.disconnect(_ad_cb)


func build_background() -> void:
	UIKit.fullscreen_bg(self, ContentService.screen_bg("daily", AccessibilityService.low_profile), 0.05, Color.WHITE)


func build() -> void:
	var root := UIKit.vbox(10)
	safe.add_child(root)
	root.add_child(UIKit.header(t("daily_puzzle"), func() -> void: Router.back(), true))
	var content := UIKit.vbox(12)
	root.add_child(UIKit.scroll(content))
	content.add_child(_today_card())
	content.add_child(_streak_and_crown_card())
	content.add_child(_calendar())
	if FeatureFlags.enabled("daily_tasks_enabled"):
		content.add_child(_tasks_card())
	if CrossPromoService.enabled():
		content.add_child(_cross_promo_card())
	content.add_child(UIKit.label(t("daily_archive_note", {"count": DailyService.ARCHIVE_DAYS}), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	root.add_child(UIKit.bottom_nav("daily"))


func _today_card() -> Control:
	var p := UIKit.panel("Card")
	var v := UIKit.vbox(8)
	p.add_child(v)
	var is_today := _selected == DailyService.today()
	v.add_child(UIKit.label(t("daily_today") if is_today else t("daily_from_archive"), UITheme.FONT_SMALL, true, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.label(LocalizationService.format_date(_selected), UITheme.FONT_H2, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	var done := DailyService.is_completed(_selected)
	var locked := DailyService.needs_archive_unlock(_selected)
	var status_text := t("daily_solved_status") if done else (t("daily_archive_locked_status") if locked else t("daily_unsolved_status"))
	var status_color: Color = UITheme.GREEN.darkened(0.2) if done else (UITheme.VIOLET if locked else UITheme.text_soft())
	_status = UIKit.label(status_text, UITheme.FONT_BODY, false, status_color, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_status)
	_play_btn = null
	if locked:
		if AdsService.is_rewarded_ready("rv_daily_archive"):
			var ad_btn := UIKit.button(t("watch_ad_unlock_daily"), "violet", "large")
			ad_btn.pressed.connect(func() -> void:
				ad_btn.disabled = true
				_watch_ad_unlock_archive(_selected))
			v.add_child(ad_btn)
		else:
			AdsService.load_rewarded("rv_daily_archive")
		var cost := EconomyService.reward("daily_archive_unlock_coins")
		if cost <= 0:
			cost = 50
		v.add_child(UIKit.button(t("unlock_daily_coins", {"coins": cost}), "gold", "small", func() -> void:
			if DailyService.unlock_archive_date(_selected, "coins"):
				_play()
			else:
				Router.toast(t("not_enough_coins"))))
	else:
		var active := GameState.active_session()
		var resuming := str(active.get("key", "")) == "daily:" + _selected
		var label := t("continue") if resuming else (t("play_again") if done else t("play"))
		_play_btn = UIKit.button(label, "green", "large", _play)
		v.add_child(_play_btn)
	if done:
		var dpct := StandingService.daily_ahead_percent(_selected)
		if dpct > 0:
			var dr := UIKit.hbox(6)
			dr.alignment = BoxContainer.ALIGNMENT_CENTER
			dr.add_child(UIKit.chip(t("standing_top_pct_badge", {"pct": LocalizationService.format_number(clampi(100 - dpct, 1, 99))}), "BadgeGold"))
			var dl := UIKit.label(t("standing_daily_beat_pct", {"pct": LocalizationService.format_number(dpct)}), UITheme.FONT_SMALL - 1, true, UITheme.GREEN.darkened(0.22), HORIZONTAL_ALIGNMENT_CENTER, false)
			UIKit.fit_label(dl, 260.0, UITheme.FONT_SMALL - 1, 11)
			dr.add_child(dl)
			v.add_child(dr)
		var share_row := UIKit.hbox(8)
		var sh_btn := UIKit.button(t("share"), "cream", "small", _share)
		sh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		share_row.add_child(sh_btn)
		var st_btn := UIKit.button(t("standing_open_table_btn"), "gold", "small", func() -> void:
			StandingDialog.open(self, false))
		st_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		share_row.add_child(st_btn)
		v.add_child(share_row)
	return p


func _watch_ad_unlock_archive(date: String) -> void:
	var gid := AdsService.next_grant_id("rv_daily_archive")
	if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
		AdsService.rewarded_result.disconnect(_ad_cb)
	_ad_cb = func(placement: String, status: String) -> void:
		if placement != "rv_daily_archive":
			return
		if _ad_cb.is_valid() and AdsService.rewarded_result.is_connected(_ad_cb):
			AdsService.rewarded_result.disconnect(_ad_cb)
		if not is_inside_tree():
			return
		if status == "granted":
			if DailyService.unlock_archive_date(date, "ad", gid):
				_selected = date
				_play()
				return
		elif status != "not_completed":
			Router.toast(t("ad_unavailable"))
		_rebuild()
	AdsService.rewarded_result.connect(_ad_cb)
	AdsService.show_rewarded("rv_daily_archive", gid, Callable())


func _streak_and_crown_card() -> Control:
	var p := UIKit.panel("CardFlat")
	var v := UIKit.vbox(8)
	p.add_child(v)

	# Daily Play Streak compact row
	var dstreak := RetentionService.daily_play_streak()
	var can_repair := RetentionService.can_repair_daily_streak()
	var has_claim := RetentionService.has_claimable_daily_streak_milestone()
	var s_row := UIKit.hbox(8)
	s_row.alignment = BoxContainer.ALIGNMENT_CENTER
	s_row.add_child(StreakFlame.make(24.0, dstreak > 0))
	var sl := UIKit.label(t("daily_streak_title", {"count": dstreak}), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s_row.add_child(sl)
	var btn_color := "violet" if can_repair else ("gold" if has_claim else "cream")
	var rewards_btn := UIKit.button(t("daily_streak_rewards_btn"), btn_color, "small", func() -> void:
		var dlg := DailyRewardsDialog.open(self)
		dlg.closed.connect(func(_r: String) -> void:
			if is_inside_tree():
				_rebuild()))
	rewards_btn.custom_minimum_size = Vector2(0, 44)
	s_row.add_child(rewards_btn)
	v.add_child(s_row)

	# Monthly Crown progress for the displayed calendar month
	var done := DailyService.completed_in_month(_month.x, _month.y)
	var next_target := DailyGenerator.days_in_month(_month.x, _month.y)
	var all_claimed := true
	for tier in DailyService.CROWN_TIERS:
		var tid := str(tier.id)
		if not DailyService.is_crown_claimed(_month.x, _month.y, tid):
			next_target = DailyService.crown_target(_month.x, _month.y, tid)
			all_claimed = false
			break
	var crown_hdr := UIKit.hbox(6)
	crown_hdr.add_child(UIKit.texrect(ContentService.icon("star"), Vector2(22, 22)))
	var ctitle := UIKit.label(t("monthly_crown_title", {"month": LocalizationService.month_title(_month.x, _month.y)}), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false)
	ctitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crown_hdr.add_child(ctitle)
	var prog_txt := t("monthly_crown_all_done") if all_claimed else t("monthly_crown_progress", {"done": done, "need": next_target})
	crown_hdr.add_child(UIKit.label(prog_txt, UITheme.FONT_SMALL, true, UITheme.GREEN.darkened(0.2) if all_claimed else UITheme.text_soft(), HORIZONTAL_ALIGNMENT_RIGHT, false))
	v.add_child(crown_hdr)

	var bar := UIKit.progress_bar(mini(done, next_target), maxi(1, next_target), 12)
	bar.theme_type_variation = "ProgressGreen"
	v.add_child(bar)

	var tiers_row := UIKit.hbox(6)
	for tier in DailyService.CROWN_TIERS:
		var tid := str(tier.id)
		var target := DailyService.crown_target(_month.x, _month.y, tid)
		var tier_name := t("crown_tier_" + tid)
		if DailyService.is_crown_claimed(_month.x, _month.y, tid):
			var c := UIKit.chip("%s ✓" % tier_name, "BadgeGreen")
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tiers_row.add_child(c)
		elif DailyService.can_claim_crown(_month.x, _month.y, tid):
			var cb := UIKit.button(t("monthly_crown_claim_tier", {"tier": tier_name}), "green", "small", func() -> void:
				var rw := DailyService.claim_monthly_crown(_month.x, _month.y, tid)
				if not rw.is_empty():
					AudioService.play("reward")
					AccessibilityService.haptic("win")
					Router.toast(t("monthly_crown_claimed_toast", {"tier": tier_name}))
					_rebuild())
			cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cb.custom_minimum_size = Vector2(0, 44)
			tiers_row.add_child(cb)
		else:
			var c := UIKit.chip("%s (%s)" % [tier_name, LocalizationService.format_number(target)], "ChipCream")
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tiers_row.add_child(c)
	v.add_child(tiers_row)
	return p


func _play() -> void:
	if not DailyService.is_playable(_selected):
		Router.toast(t("daily_not_available"))
		return
	if is_instance_valid(_play_btn):
		_play_btn.disabled = true
	if is_instance_valid(_status):
		_status.text = t("daily_preparing")
	var date := _selected
	DailyService.request_board(date, func(L: Variant) -> void:
		if not is_inside_tree():
			return
		if L == null:
			if is_instance_valid(_play_btn):
				_play_btn.disabled = false
			if is_instance_valid(_status):
				_status.text = t("error_generic")
			AnalyticsService.track("error_nonfatal", {"code": "daily_gen"})
			return
		Router.go("gameplay", {"mode": "daily", "date": date}))


func _share() -> void:
	# Native share sheets need a platform plugin; copying a text card works everywhere.
	var text := t("share_text", {"date": LocalizationService.format_date(_selected), "app": t("app_name")})
	var dpct := StandingService.daily_ahead_percent(_selected)
	if dpct > 0:
		text += " · " + t("standing_top_pct_badge", {"pct": LocalizationService.format_number(clampi(100 - dpct, 1, 99))})
	DisplayServer.clipboard_set(text)
	Router.toast(t("share_copied"))


func _calendar() -> Control:
	var p := UIKit.panel("CardFlat")
	var v := UIKit.vbox(8)
	p.add_child(v)
	var nav := UIKit.hbox(8)
	var today := DailyService.today()
	var earliest := DailyService.add_days(today, -DailyService.ARCHIVE_DAYS)
	var e_parts := earliest.split("-")
	var t_parts := today.split("-")
	var can_prev := _month > Vector2i(int(e_parts[0]), int(e_parts[1]))
	var can_next := _month < Vector2i(int(t_parts[0]), int(t_parts[1]))
	var prev := UIKit.icon_button("back", t("a11y_prev_month"), func() -> void: _shift_month(-1), 52, true)
	prev.disabled = not can_prev
	prev.modulate.a = 1.0 if can_prev else 0.35
	nav.add_child(prev)
	var title := UIKit.label(LocalizationService.month_title(_month.x, _month.y), UITheme.FONT_BODY + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER, false)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nav.add_child(title)
	var nxt := UIKit.icon_button("next", t("a11y_next_month"), func() -> void: _shift_month(1), 52, true)
	nxt.disabled = not can_next
	nxt.modulate.a = 1.0 if can_next else 0.35
	nav.add_child(nxt)
	v.add_child(nav)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	var ws := LocalizationService.week_start()
	for k in 7:
		var l := UIKit.label(LocalizationService.weekday_short((ws + k) % 7), UITheme.FONT_SMALL, true, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false)
		l.custom_minimum_size = Vector2(62, 26)
		grid.add_child(l)
	var first := "%04d-%02d-01" % [_month.x, _month.y]
	var first_wd := int(Time.get_datetime_dict_from_datetime_string(first + "T12:00:00", true).weekday)
	var lead := (first_wd - ws + 7) % 7
	for k in lead:
		grid.add_child(UIKit.spacer(0))
	for day in range(1, DailyGenerator.days_in_month(_month.x, _month.y) + 1):
		grid.add_child(_day_cell("%04d-%02d-%02d" % [_month.x, _month.y, day], day, today))
	var cc := CenterContainer.new()
	cc.add_child(grid)
	v.add_child(cc)
	return p


func _day_cell(date: String, day: int, today: String) -> Control:
	var playable := DailyService.is_playable(date)
	var done := DailyService.is_completed(date)
	var b := Button.new()
	b.theme_type_variation = "FlatTool"
	b.custom_minimum_size = Vector2(62, 58)
	b.focus_mode = Control.FOCUS_ALL if playable else Control.FOCUS_NONE
	var bgc := Color(UITheme.GREEN, 0.85) if done else (Color(UITheme.IVORY, 0.95) if playable else Color(1, 1, 1, 0.25))
	var border := UITheme.GOLD if date == _selected else (UITheme.VIOLET if date == today else Color.TRANSPARENT)
	var sb := UITheme.flat(bgc, 14, border, 3 if border != Color.TRANSPARENT else 0, 0)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.add_theme_stylebox_override("disabled", sb)
	b.text = LocalizationService.format_number(day)
	b.add_theme_color_override("font_color", Color.WHITE if done else UITheme.text_color())
	b.add_theme_color_override("font_disabled_color", Color(UITheme.text_color(), 0.35))
	b.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	b.disabled = not playable
	var state := t("daily_state_done") if done else (t("daily_state_open") if playable else t("daily_state_unavailable"))
	AccessibilityService.set_access_name(b, LocalizationService.format_date(date) + ", " + state)
	b.pressed.connect(func() -> void:
		AudioService.play("tap")
		_selected = date
		_rebuild())
	return b


func _shift_month(delta: int) -> void:
	var m := _month.y + delta
	var y := _month.x
	if m < 1:
		m = 12
		y -= 1
	elif m > 12:
		m = 1
		y += 1
	_month = Vector2i(y, m)
	_rebuild()


func _tasks_card() -> Control:
	var p := UIKit.panel("CardFlat")
	var v := UIKit.vbox(8)
	p.add_child(v)
	v.add_child(UIKit.label(t("daily_challenges"), UITheme.FONT_BODY + 2, true, null, HORIZONTAL_ALIGNMENT_CENTER))
	for task in DailyService.tasks_today():
		var prog := DailyService.task_progress(task)
		var target := int(task.target)
		var row := UIKit.hbox(10)
		var ic := UIKit.texrect(ContentService.icon("check" if prog >= target else "sparkle"), Vector2(30, 30))
		row.add_child(ic)
		var col := UIKit.vbox(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.label(t(str(task.label_key), {"count": target}), UITheme.FONT_BODY, false))
		var bar := UIKit.progress_bar(prog, target, 12)
		bar.theme_type_variation = "ProgressGreen"
		col.add_child(bar)
		row.add_child(col)
		row.add_child(UIKit.label("%s/%s" % [LocalizationService.format_number(prog), LocalizationService.format_number(target)], UITheme.FONT_SMALL, true, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER, false))
		v.add_child(row)
	if DailyService.tasks_claimed():
		v.add_child(UIKit.label(t("tasks_claimed"), UITheme.FONT_SMALL, true, UITheme.GREEN.darkened(0.2), HORIZONTAL_ALIGNMENT_CENTER))
	else:
		var claim := UIKit.button(t("tasks_claim"), "gold", "small", func() -> void:
			if DailyService.claim_tasks_reward():
				AudioService.play("reward")
				Router.toast(t("tasks_reward", {"count": EconomyService.reward("daily_tasks_claim")})))
		claim.disabled = not DailyService.all_tasks_done()
		if claim.disabled and not OS.has_feature("mobile") and not DisplayServer.is_touchscreen_available():
			claim.tooltip_text = t("tasks_claim_locked")
		v.add_child(claim)
		if claim.disabled:
			v.add_child(UIKit.label(t("tasks_claim_locked"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.label(t("tasks_no_pressure"), UITheme.FONT_SMALL, false, UITheme.text_soft(), HORIZONTAL_ALIGNMENT_CENTER))
	return p


func _cross_promo_card() -> Control:
	var p := UIKit.panel("CardFlat")
	var v := UIKit.vbox(6)
	p.add_child(v)
	var featured := CrossPromoService.featured_house_app()
	var unvisited := CrossPromoService.unvisited_reward_count()
	if not featured.is_empty() and not has_meta("xpromo_imp"):
		set_meta("xpromo_imp", true)
		CrossPromoService.record_house_impression(str(featured.get("id", "")), "daily")
	var row := UIKit.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	if not featured.is_empty():
		var disc := PanelContainer.new()
		disc.custom_minimum_size = Vector2(44, 44)
		disc.add_theme_stylebox_override("panel", UITheme.flat(Color(str(featured.get("accent", "#2BA882"))), 22, Color.TRANSPARENT, 0, 8))
		disc.add_child(UIKit.texrect(ContentService.icon(str(featured.get("icon", "sparkle")), true), Vector2(24, 24)))
		row.add_child(disc)
		var col := UIKit.vbox(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(UIKit.label(str(featured.get("name", "")), UITheme.FONT_BODY, true, UITheme.NAVY, HORIZONTAL_ALIGNMENT_LEFT, false))
		col.add_child(UIKit.label(t(str(featured.get("desc_key", ""))), UITheme.FONT_SMALL, false, UITheme.text_soft()))
		row.add_child(col)
	var btn := UIKit.button(t("more_games_btn"), "gold" if unvisited > 0 else "cream", "small", func() -> void:
		MoreGamesDialog.open(self, "daily"))
	btn.custom_minimum_size = Vector2(140, UITheme.TOUCH_MIN)
	row.add_child(btn)
	v.add_child(row)
	return p

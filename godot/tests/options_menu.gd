extends SceneTree
## The port's Options (the title's region 3, OPENING's place): the OPTIONS word over
## OPENING, its region, the opening in START's list, the options' list, a value stepped, applied and saved
## (to a test file: the player's settings.cfg is left alone), Back; a long GameWindow list
## scrolled by the wheel. Windowed: godot --path engine/godot -s tests/options_menu.gd

func _init() -> void:
	await process_frame
	var st = root.get_node("Settings")
	st.path = "user://settings_test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(st.path))
	st.pace = 0
	st.music = 10
	st.fix_bugs = false
	st.rules = ""
	st.adv_music = "midi"
	st.strike_event = false
	var ga = root.get_node("GameAudio")
	ga.mode_asked = true
	var boot = load("res://ui/boot.tscn").instantiate()
	root.add_child(boot)
	current_scene = boot
	var ok := true
	var t0 := Time.get_ticks_msec()
	while not boot.title.menu_on and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	# the word: OPTIONS' S (START's, rows 63 above) at its place, OPENING's G gone
	var same := 0
	for y in range(257, 279):
		for x in 13:
			if boot.title.bits[y * 640 + 293 + x] == boot.title.bits[(y - 63) * 640 + 205 + x]:
				same += 1
	var reg: Array = boot.title.regions[3]
	var r3: int = boot.title._region_at(Vector2(300, 266))
	print("OPTIONS' S pixels as START's %d / 286, region 3 %s, (300, 266) in region %d, regions %d" % [same, reg, r3, boot.title.regions.size()])
	ok = ok and same == 286 and r3 == 3 and boot.title.regions.size() == 5
	# START's list: the game's entries, then the opening
	boot.title.pick_region(0)
	var sl = null
	while sl == null:
		await process_frame
		sl = _find(boot.title.holder, "title_list")
	print("start list: %s" % [sl.items])
	ok = ok and sl.items.size() >= 2 and str(sl.items[-1]) == root.get_node("GameData").ui_text("UI_OPENING")
	sl.answer(-2)
	while not boot.title.menu_on:
		await process_frame
	if load("res://ui/adv_opening.gd").available():
		ok = await _advanced_opening(boot) and ok
	# the list: its rows, a step of the pace, saved
	boot.title.pick_region(3)
	var l = null
	while l == null:
		await process_frame
		l = _find(boot.title.holder, "title_list")
	var rows: Array = l.items if l.items.size() > 0 else []
	print("rows %d: %s" % [rows.size(), rows])
	ok = ok and rows.size() == 15
	l.answer(2)
	await process_frame
	await process_frame
	var c := ConfigFile.new()
	var loaded := c.load(st.path) == OK
	print("pace %d, saved %s (pace %s)" % [st.pace, loaded, c.get_value("options", "pace", "-")])
	ok = ok and st.pace == 1 and loaded and int(c.get_value("options", "pace", -1)) == 1
	ok = ok and is_equal_approx(st.step_secs(), 0.012) and st.flight_steps() == 5
	l = null
	while l == null:
		await process_frame
		l = _find(boot.title.holder, "title_list")
	var row2: String = str(l.items[2])
	print("pace row after the step: %s" % row2)
	# "Fix bugs": off at first, on once stepped, and saved
	var fix0: bool = st.fix_bugs
	l.answer(11)
	await process_frame
	await process_frame
	c.load(st.path)
	print("fix bugs %s -> %s, saved %s" % [fix0, st.fix_bugs, c.get_value("options", "fix_bugs", "-")])
	ok = ok and not fix0 and st.fix_bugs and bool(c.get_value("options", "fix_bugs", false))
	l = null
	while l == null:
		await process_frame
		l = _find(boot.title.holder, "title_list")
	# "Rules": each game's own, Plus Dash, Advanced, and round again
	var seen := [st.rules]
	for i in 3:
		l.answer(12)
		await process_frame
		await process_frame
		c.load(st.path)
		seen.append(str(c.get_value("options", "rules", "-")))
		l = null
		while l == null:
			await process_frame
			l = _find(boot.title.holder, "title_list")
	print("rules %s, last row %s" % [seen, str(l.items[12])])
	ok = ok and seen == ["", "dash", "adv", ""]
	# "Advanced's music": MIDI, FM (saved), the CD, the Windows recordings, MIDI again
	l.answer(7)
	await process_frame
	await process_frame
	c.load(st.path)
	print("Advanced's music %s, saved %s, the player's %s" % [st.adv_music, c.get_value("options", "adv_music", "-"), ga.adv_source])
	ok = ok and st.adv_music == "fm" and c.get_value("options", "adv_music", "-") == "fm" and ga.adv_source == "fm"
	l = null
	while l == null:
		await process_frame
		l = _find(boot.title.holder, "title_list")
	var had: Dictionary = ga.adv.get("win", {})
	var turns := []
	for k in 6:                                  # (the last turn round without the Windows recordings)
		if k == 3:
			ga.adv["win"] = {}
		l.answer(7)
		l = null
		while l == null:
			await process_frame
			l = _find(boot.title.holder, "title_list")
		turns.append([st.adv_music, str(l.items[7]).substr(20)])
	ga.adv["win"] = had
	print("the versions in turn %s" % [turns])
	ok = ok and turns.map(func(t): return t[0]) == ["cd", "win", "midi", "fm", "cd", "midi"] and turns[0][1] == "CD (Power DoLLS 2)"
	# "Strike event": off at first, on once stepped, and saved
	var strike0: bool = st.strike_event
	l.answer(13)
	l = null
	while l == null:
		await process_frame
		l = _find(boot.title.holder, "title_list")
	c.load(st.path)
	print("strike event %s -> %s, saved %s: %s" % [strike0, st.strike_event, c.get_value("options", "strike_event", "-"), l.items[13]])
	ok = ok and not strike0 and st.strike_event and bool(c.get_value("options", "strike_event", false))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://options_menu.png")
	l.answer(14)                                 # Back
	var back := false
	for i in 60:
		await process_frame
		if boot.title.menu_on:
			back = true
			break
	print("back to the menu %s" % back)
	ok = ok and back
	# the wheel on a long list
	var labels := []
	for i in 15:
		labels.append("row %d" % i)
	var gw = load("res://ui/game_window.gd").select_window(0x40, 0x40, 20, 0, 1, labels, 20, [], true)
	boot.title.holder.add_child(gw)
	await process_frame
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
	ev.pressed = true
	ev.position = Vector2(20, 30)
	gw._gui_input(ev)
	gw._gui_input(ev)
	var down: int = gw.scroll
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	gw._gui_input(ev)
	print("wheel: down twice %d, up once %d" % [down, gw.scroll])
	ok = ok and down == 2 and gw.scroll == 1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(st.path))
	print("options: %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _advanced_opening(boot) -> bool:
	## START, Advanced, its list's last entry, the question: OPENING.EXE plays over the title,
	## which comes back
	var view = load("res://ui/adv_opening.gd")
	var t = boot.title
	var gd = root.get_node("GameData")
	t.fast = true
	boot.adv_clear = PackedByteArray()           # (no extras: the opening is the last entry)
	t.pick_region(0)
	var l = null
	while l == null:
		await process_frame
		l = _find(t.holder, "title_list")
	var at: int = l.items.find(gd.ui_text("UI_ADVANCED"))
	l.answer(at)
	var l2 = null
	while l2 == null or l2 == l:
		await process_frame
		l2 = _find(t.holder, "title_list")
	var rows: Array = l2.items
	l2.answer(rows.size() - 1)
	var q = null
	while q == null:
		await process_frame
		q = _find(t.holder, "title_question")
	var seen := []                                # (fast, it plays within a frame)
	t.child_entered_tree.connect(func(c): seen.append(c.get_script() == view))
	q.answer(0)
	var t0 := Time.get_ticks_msec()
	while not t.menu_on and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	var shown := seen.has(true)
	t.fast = false
	await process_frame
	var gone := true
	for c in t.get_children():
		gone = gone and c.get_script() != view
	print("Advanced's list %s: played %s, back to the title %s" % [rows, shown, t.menu_on and gone])
	return at >= 0 and str(rows[-1]) == gd.ui_text("UI_OPENING") and shown and gone and t.menu_on


func _find(n: Node, role: String):
	if n.get("role") == role:
		return n
	for c in n.get_children():
		var r = _find(c, role)
		if r != null:
			return r
	return null

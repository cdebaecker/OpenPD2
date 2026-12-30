extends Control
## The title (game_mode_loop 0x487D70, core/title.gd), drawn by ui/title_view.gd: once a run
## the CD-DA / MIDI list and the logos, then pd2title.pac and its regions (DS:0x50D878): 0 the
## list DS:0x50D86C (start the campaign after the question 0x518A08, the scenario select,
## the rescue mission), 1 the continue, 2 the exit, 3 the opening, 4 the version. The starts
## run 0x46D780 (Title.title_start) on a worker thread, its windows answered here, then the
## mission start with savedata.tmp (the battle scene with Battle.carry). F2 shows the engine's
## own list of every mission chunk (each from its campaign's SAVEDATA.ORG as it is).

const BATTLE := "res://ui/battle.tscn"

var box: VBoxContainer
var dialog: PanelContainer = null
var sem := Semaphore.new()
var worker: Thread = null
var busy := false


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	if not GameData.available():
		box = VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 24
		box.offset_top = 16
		add_child(box)
		var msg := Label.new()
		msg.autowrap_mode = TextServer.AUTOWRAP_WORD
		msg.text = ("No game data found in %s.\n\nRun the importer on your own copy of "
			+ "POWER DoLLS 2 plus DASH:\n    python -X utf8 engine/importer/pd2_import.py <CD image or game folder>") % ProjectSettings.globalize_path(GameData.ROOT)
		box.add_child(msg)
		return
	title = TitleView.new()
	title.fast = DisplayServer.get_name() == "headless"
	add_child(title)
	_fit()
	get_viewport().size_changed.connect(_fit)
	_sandbox_panel()
	_sequence()


var title: TitleView = null


func _fit() -> void:
	## the 640 x 400 screen scaled into the window (as the battle's main window)
	if title == null:
		return
	var vs := get_viewport().get_visible_rect().size
	var sc := minf(vs.x / TitleView.W, vs.y / TitleView.H)
	title.scale = Vector2(sc, sc)
	title.position = ((vs - Vector2(TitleView.W, TitleView.H) * sc) / 2).floor()


func _sandbox_panel() -> void:
	## the engine's own list of every mission chunk (each from its campaign's SAVEDATA.ORG as
	## it is), behind F2 (not the game's)
	var panel := ColorRect.new()
	panel.color = Color(0.06, 0.07, 0.09, 0.95)
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	add_child(panel)
	box = VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 24
	box.offset_top = 16
	box.offset_right = -24
	box.offset_bottom = -16
	box.visible = false
	add_child(box)
	box.visibility_changed.connect(func(): panel.visible = box.visible)
	var ver := Label.new()
	ver.text = "Data: %s" % GameData.manifest.get("version", "?")
	box.add_child(ver)
	var note := Label.new()
	note.text = ui("UI_TITLE_SANDBOX")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	scroll.add_child(grid)
	for camp in ["pd2", "dash"]:
		for m in GameData.mission_count(camp):
			var b := Button.new()
			b.text = "%s  mission chunk %d" % [camp.to_upper(), m]
			b.pressed.connect(_start.bind(camp, m))
			grid.add_child(b)


func _unhandled_key_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.keycode == KEY_F2 and box != null and title != null:
		box.visible = not box.visible


func _sequence() -> void:
	## game_mode_loop (0x487D70) up to its title loop: once a run the CD-DA / MIDI list (with
	## the CD there: blk.pac, DS:0x50D6A1's colours, else MIDI) and the logos; then the title.
	## (userdisk.id's check is the import's: GameData.available.)
	busy = true
	if not TitleView.logos_done:
		title.clear()
		if not GameAudio.mode_asked:
			GameAudio.mode_asked = true
			GameAudio.mode = 1
			if GameAudio.cd_present():
				if title.fast:
					GameAudio.mode = 0
				else:
					title.win_palette(0x50D6A1, title.level)
					title.pac("blk", 0, 0, 0)
					await title.fade(100)
					var c: Array = GameAudio.choices()
					var pick: int = await list_window(0x120, 0xD8, 10, c, false)
					GameAudio.mode = 0 if pick == 0 else 1
		await title.logos()
	await _show_title()


func _show_title() -> void:
	## the title loop's redraw: the first time pd2title.pac fades in from the logos' white and
	## title2.wav plays to its end (0x40D440(0, 2)); later it is drawn and shown at once
	## (0x487A20(100)); then music_start(5) and the menu
	busy = true
	title.win_palette(0x50D82C, title.level)
	title.pac("pd2title", 0, 0, 0)
	title.options_word()                     # (the port's OPTIONS over OPENING)
	if not GameAudio.title_shown:
		await title.fade(100)
		GameAudio.title_shown = true
		var secs := GameAudio.wave("title2", true)
		if secs > 0.0 and not title.fast:
			await get_tree().create_timer(secs).timeout
	else:
		title.pal_a20(100)
	GameAudio.music_start(5)
	_menu()


func _menu() -> void:
	## the title's regions (0x438210(5, DS:0x50D878), 0x437AC0) and game_mode_loop's switch
	busy = false
	title.menu_start()
	var i: int = await title.region_picked
	busy = true
	match i:
		0:
			var picks := SaveFiles.choice_texts(0x50D86C)
			var adv_at := -1
			if not GameData.adv_parts().is_empty():   # (the port's: the PC-98 import found)
				adv_at = picks.size()
				picks.append(ui("UI_ADVANCED"))
			var opening_at := picks.size()
			picks.append(ui("UI_OPENING"))        # (the port's: OPENING's word is OPTIONS)
			var pick: int = await list_window(0x120, 0xD8, 20, picks, true)
			if pick == adv_at and adv_at >= 0:
				await _advanced()
			elif pick == opening_at:
				await title.opening()             # 0x4783A0 (its result is not looked at)
				await _show_title()
			elif pick == 0:
				if await question(SaveFiles.exe(0x518A08), 0):
					_run("0")
				else:
					_menu()
			elif pick == 1:
				_run("2")
			elif pick == 2:
				_run("3")
			else:
				_menu()
		1:
			_run("1")
		2:
			if await question(SaveFiles.exe(0x518A20), 1):
				GameAudio.music_stop()            # 0x40AF80, then userinf.dat and WM_CLOSE
				Settings.remember_window()
				await title.fade(0)                # (game_mode_loop's last 0x4875D0(0))
				get_tree().quit()
			else:
				_menu()
		3:                                        # the port's OPTIONS in OPENING's place
			await options()
			_menu()
		_:
			await version_box()
			_menu()


# --- the game's windows over the title ------------------------------------------------------

const BOX_LABELS := [[0x510444, 0x51044C], [0x510454, 0x51045C]]


func _window_hold(gw: GameWindow, on: TitleView = null) -> Control:
	var hold := Control.new()
	hold.size = Vector2(TitleView.W, TitleView.H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	(on if on != null else title).holder.add_child(hold)
	return hold


func list_window(x: int, y: int, cols: int, labels: Array, cancel: bool, most := 0, on: TitleView = null) -> int:
	## 0x452A10(NULL, n, list, x, y, cols, .., right click allowed): the pick; -2 on a right
	## click when allowed. on: another screen than the title's, its colours
	var gw := GameWindow.select_window(x, y, cols, 0, 1, labels, cols, [], cancel, most)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.pal16 = (on if on != null else title).pal16()
	gw.role = "title_list"
	var hold := _window_hold(gw, on)
	hold.add_child(gw)
	var v: int = await gw.chosen
	hold.queue_free()
	return v


func question(text: String, kind: int) -> bool:
	## 0x451E30(text, kind): the text's line at y 0xAA, its two answers (了解 / 中止 or 実行 /
	## 中止) under its right end; true for the first
	var t := text.replace("@", "").strip_edges()
	var n := GameWindow.text_cols(t)
	var x := ((80 - (n + 2)) / 2) * 8
	var mw := GameWindow.text_window(x, 0xAA, n, 1, 1)
	mw.pal16 = title.pal16()
	mw.waits = false
	var l: Array = BOX_LABELS[kind]
	var labels := [GameData.exe_text("pd2", l[0]), GameData.exe_text("pd2", l[1])]
	var ic := 4
	for s in labels:
		ic = maxi(ic, GameWindow.text_cols(str(s)))
	var right := (((80 - (n + 2)) / 2) + n + 2) * 8
	var bw := GameWindow.select_window(right - 16 - ic * 8, 0xAA + 0x20, 0, 0, 0, labels, ic, [], true)
	bw.pal16 = mw.pal16
	bw.role = "title_question"
	var hold := _window_hold(bw)
	hold.add_child(mw)
	hold.add_child(bw)
	mw.print_text(t)
	var v: int = await bw.chosen
	hold.queue_free()
	return v == 0


# --- the port's Options (region 3, OPENING's; not the game's) -----------------------------------------

## [label key, Settings' field, its values, the values' labels (ui keys, or texts)]
const OPTIONS := [
	["UI_OPT_LANGUAGE", "language", ["auto", "en", "fr", "ja"], ["UI_OPT_AUTO", "English", "Français", "日本語"]],
	["UI_OPT_WINDOW", "window", ["x1", "x2", "x3", "full"], ["640 x 480", "1280 x 960", "1920 x 1440", "UI_OPT_FULL"]],
	["UI_OPT_PACE", "pace", [0, 1, 2], ["UI_OPT_PACE_GAME", "UI_OPT_PACE_FAST", "UI_OPT_PACE_FASTEST"]],
	["UI_OPT_AUTO_TEXT", "auto_text", [false, true], ["UI_OPT_OFF", "UI_OPT_ON"]],
	["UI_OPT_MUSIC", "music", [0, 2, 4, 6, 8, 10], ["0", "2", "4", "6", "8", "10"]],
	["UI_OPT_SFX", "sfx", [0, 2, 4, 6, 8, 10], ["0", "2", "4", "6", "8", "10"]],
	["UI_OPT_SOURCE", "music_source", ["ask", "cd", "midi"], ["UI_OPT_ASK", "CD", "MIDI"]],
	["UI_OPT_ADV_MUSIC", "adv_music", ["midi", "fm", "cd", "win"], ["MIDI", "FM", "CD (Power DoLLS 2)", "UI_OPT_ADV_WIN"]],
	["UI_OPT_LOGOS", "skip_logos", [false, true], ["UI_OPT_PLAY", "UI_OPT_SKIP"]],
	["UI_OPT_MAP_WINDOW", "map_window", ["full", "game"], ["UI_OPT_MAP_FULL", "UI_OPT_MAP_GAME"]],
	["UI_OPT_MAP_ZOOM", "map_zoom", [false, true], ["UI_OPT_OFF", "UI_OPT_ON"]],
	["UI_OPT_FIX_BUGS", "fix_bugs", [false, true], ["UI_OPT_OFF", "UI_OPT_ON"]],
	["UI_OPT_RULES", "rules", ["", "dash", "adv"], ["UI_OPT_RULES_OWN", "UI_OPT_RULES_DASH", "UI_OPT_RULES_ADV"]],
	["UI_OPT_STRIKE", "strike_event", [false, true], ["UI_OPT_OFF", "UI_OPT_ON"]],
]
const OPTIONS_COLS := 38


func option_rows() -> Array:
	## each option's line: its label, then its value from column 20; then Back
	var rows := []
	for o in OPTIONS:
		var vals: Array = o[2]
		var i := vals.find(Settings.get(o[1]))
		if i < 0:                                # (a volume between the steps)
			i = 0
			for k in vals.size():
				if int(vals[k]) <= int(Settings.get(o[1])):
					i = k
		var v: String = o[3][i]
		if v.begins_with("UI_"):
			v = ui(v)
		var l := ui(o[0])
		rows.append(l + " ".repeat(maxi(1, 20 - GameWindow.text_cols(l))) + v)
	rows.append(ui("UI_BACK"))
	return rows


func options() -> void:
	## a list window of the options; a click on one steps its value (applied and saved at
	## once), Back or a right click closes it
	var x := ((80 - (OPTIONS_COLS + 2)) / 2) * 8
	while true:
		var pick: int = await list_window(x, 0x50, OPTIONS_COLS, option_rows(), true, OPTIONS.size() + 1)
		if pick < 0 or pick >= OPTIONS.size():
			return
		option_step(pick)


func option_step(i: int) -> void:
	## option i's next value, applied and saved
	var o: Array = OPTIONS[i]
	var vals: Array = o[2]
	var k := vals.find(Settings.get(o[1]))
	k = (k + 1) % vals.size()
	if o[1] == "adv_music":                        # (only the versions imported)
		var there: Array = GameAudio.adv_sources()
		while not there.is_empty() and not vals[k] in there:
			k = (k + 1) % vals.size()
	Settings.set(o[1], vals[k])
	match o[1]:
		"language":
			Settings.apply_language()
		"window":
			Settings.geometry = Rect2i()
			Settings.apply_window()
		"music", "sfx", "adv_music":
			Settings.apply_audio()
			if o[1] == "sfx":
				GameAudio.se(0)                    # (a sample of the new volume)
		"music_source":
			if Settings.music_source != "ask":
				var m := 0 if Settings.music_source == "cd" and GameAudio.cd_present() else 1
				if m != GameAudio.mode:
					GameAudio.mode = m
					GameAudio.music_start(5)       # (the title's tune again, from the new source)
	Settings.save_file()


func version_box() -> void:
	## the title's region 4 (the pixel (639, 0)): 0x452200(DS:0x5188E0, flag 0), a framed line
	## of 54 columns at (96, 0xAA) whose line end waits for a click
	var t := SaveFiles.exe(0x5188E0)
	var n := maxi(54, GameWindow.text_cols(t))
	var tw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, 1, 1)
	tw.pal16 = title.pal16()
	tw.role = "title_version"
	tw.waits = not title.fast
	var hold := _window_hold(tw)
	hold.add_child(tw)
	await tw.print_text(t + "\n")
	hold.queue_free()


func ui(key: String) -> String:
	return GameData.ui_text(key)


# --- the title's windows, asked from the worker thread -----------------------------------

func _show(text: String, opts: Array, done: Callable) -> void:
	if dialog:
		dialog.queue_free()
	dialog = PanelContainer.new()
	dialog.position = Vector2(160, 90)
	add_child(dialog)
	var v := VBoxContainer.new()
	dialog.add_child(v)
	if text != "":
		var l := Label.new()
		l.text = text
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(420, 0)
		v.add_child(l)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(420, mini(28 * opts.size(), 420))
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for o in opts:
		var b := Button.new()
		b.text = o[0]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			dialog.queue_free()
			dialog = null
			done.call(o[1]))
		list.add_child(b)


func note_text(text: Variant) -> String:
	## a title note: an exe address, a MES0.SLD id (below 0x100) or [address, n]
	if text is Array:
		return SaveFiles.exe(text[0], [text[1]])
	if int(text) < 0x100:
		return GameData.title_note(int(text))
	return SaveFiles.exe(int(text))


class BootTitleHooks extends Title.Hooks:
	var boot

	func box(text: Variant) -> int:
		return int(boot.on_main(boot.note_window.bind(boot.note_text(text))))

	func pick(kind: String, items: Array) -> int:
		## 0x46D780's lists: the scenarios (DS:0x523E88) at (0xF0, 0x70), 23 columns; the data
		## (DS:0x5173A0) at (0xD8, 0xB0), 24 columns; a right click cancels both (-2)
		var labels := []
		if kind == "scenario":
			for m in items:
				labels.append(SaveFiles.mission_name(m))
			return int(boot.on_main(boot.list_window.bind(0xF0, 0x70, 0x17, labels, true)))
		labels = SaveFiles.choice_texts(0x5173A0)
		return int(boot.on_main(boot.list_window.bind(0xD8, 0xB0, 0x18, labels, true)))

	func savedata_org(flag: int) -> Variant:
		var img: Array = GameData.save_image("pd2" if flag else "dash")
		if img.size() != 2:
			return null
		var out := Title.magic()
		out.append_array(img[1])
		return out

	func saves() -> int:
		var n := 0
		for s in Title.SLOTS:
			var d: Variant = save_file(s)
			if d != null and (d as PackedByteArray).slice(0, 8) == Title.magic():
				n += 1
		return n

	func slot() -> int:
		return int(boot.on_main(boot.slot_list))

	func confirm(s: int) -> int:
		## 0x498070(slot, 1): its line as 0x451E30's question (kind 1)
		var yes: bool = boot.on_main(boot.question.bind(SaveFiles.slot_line(s, 0x519EE8).substr(4), 1))
		return 1 if yes else 0

	func save_file(s: int) -> Variant:
		return SaveFiles.read("PD2REC%02d.BIN" % s)

	func member_file(s: int) -> Variant:
		return SaveFiles.read("MEMBER%02d.DAT" % s)

	func write_tmp(data: PackedByteArray) -> void:
		SaveFiles.write("savedata.tmp", data)


var _main_answer: Variant = null


func on_main(fn: Callable) -> Variant:
	## on the worker thread: fn (a window's coroutine) on the main thread, then its answer
	call_deferred("_main_call", fn)
	sem.wait()
	return _main_answer


func _main_call(fn: Callable) -> void:
	_main_answer = await fn.call()
	sem.post()


func note_window(text: String) -> int:
	## 0x452170 -> 0x452200(text, flag 1): a framed line as wide as the text (its bytes) at
	## x ((80 - (n + 2)) / 2) x 8, y 0xAA, "%a4F" first, the line end waiting for a click
	var t := text.replace("@", "").strip_edges()
	var n := GameWindow.text_cols(t)
	var rows := 1
	if n > 76:
		t = GameWindow.fit(t, 76)
		rows = t.split("\n").size()
		n = 0
		for l in t.split("\n"):
			n = maxi(n, GameWindow.text_cols(l))
	var tw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, rows, 1)
	tw.pal16 = title.pal16()
	tw.role = "title_note"
	tw.set_meta("said", text)      # (tests)
	tw.waits = not title.fast
	var hold := _window_hold(tw)
	hold.add_child(tw)
	await tw.print_text("\u0001" + char(0x4F) + t + "\n")
	hold.queue_free()
	return 0


func slot_list() -> int:
	## 0x498290: 0x497BC0's rows of the saves (as the sortie's load), 0x452A10 at (0x78, 0x70),
	## 0x35 columns, a right click leaving (0x29); none: MES0 0xD in 0x452170, then 0x29
	var nums := []
	for sl in Title.SLOTS:
		if Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % sl), 0xFF, true) is Array:
			nums.append(sl)
	if nums.is_empty():
		await note_window(GameData.title_note(0xD))
		return 0x29
	var wsp: Callable = load("res://ui/battle.gd").wsp
	var rows := []
	for sl in nums:
		var line: Array = Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % sl), 0xFF, false)
		var when: String = line[2] if line[2] != null else SaveFiles.exe(Title.SLOT_SORTIE_TIME)
		var t := SaveFiles.modified_time("PD2REC%02d.BIN" % sl)
		rows.append(wsp.call(GameData.exe_raw("dash", 0x519E84), [sl, SaveFiles.exe(line[0]), SaveFiles.saved_name(line[1]), when,
			int(t.get("year", 1980)) - 1980 + 0x50, int(t.get("month", 1)), int(t.get("day", 1)), int(t.get("hour", 0)), int(t.get("minute", 0))]))
	var ic := 0x35
	for r in rows:
		ic = maxi(ic, GameWindow.text_cols(str(r)))
	var v: int = await list_window(0x78, 0x70, ic, rows, true)
	return nums[v] if v >= 0 and v < nums.size() else 0x29


func _run(entry: String) -> void:
	## 0x46D780 on the worker thread, over a world of the exe's data
	if worker != null:
		return
	busy = true
	var w := SaveFiles.title_world()
	w.play_safe = true          # in play: RULES.md 5.23's logged safe paths
	var hk := BootTitleHooks.new()
	hk.boot = self
	worker = Thread.new()
	worker.start(func():
		var res := Title.title_start(w, entry, hk)
		call_deferred("_title_done", entry, res, w))


func _title_done(entry: String, res: Array, w: Pd2World) -> void:
	## game_mode_loop after 0x46D780: below 1 the title again; bit 0x80 a battle's save
	## (0x436530 at once: the battle resumes, Title.mission_resume); bit 0x40 a single mission; the new campaign
	## (0x421B90) for button 0's entries returning 1 but the single mission; past 20 the
	## title; else the mission start with savedata.tmp
	worker.wait_to_finish()
	worker = null
	busy = false
	Title.saved_list = w.title_list
	var ret: int = res[0]
	if res[1] or w.fault != "":
		_show(ui("UI_TITLE_FAULT") % (w.fault if w.fault != "" else "0x%X" % res[1]), [[ui("UI_OK"), 0]], func(_a): _menu())
		return
	if ret < 1:
		_menu()                               # the title again, not redrawn (game_mode_loop)
		return
	var resume := ret & 0x80 != 0
	ret &= 0x7F
	var single := ret & 0x40 != 0
	ret &= 0x3F
	var new_campaign := ret == 1 and entry != "1" and not single
	if ret > 20:
		_menu()
		return
	await title.fade(0)                       # (game_mode_loop: the title faded out before 0x416CF0)
	var scene: PackedScene = load(BATTLE)
	var battle := scene.instantiate()
	battle.campaign = "pd2" if w.campaign else "dash"
	battle.mission_index = Debrief.chunk(w) - 1
	battle.title_carry = {"image": Debrief.save_image(w), "script": w.script_no, "stash": w.stash,
		"new_campaign": new_campaign and not resume, "resume": resume}
	get_tree().root.add_child(battle)
	get_tree().current_scene = battle
	queue_free()


func _advanced(tune := true) -> void:
	## The port's entry to Advanced POWER DoLLS 2 (PC-98): PD2SHELL's campaign list (DS:0x13B,
	## the three campaigns, then the scenario select: MAKEINIT "2"), its question "%sキャンペーン：
	## %sを始めます" (kind, name), then the new game (MAKEINIT "0": GameData.adv_brief3_world)
	## and BRIEFn's plan screen in the battle scene. The shell's other menu entries follow:
	## the continue (MAKEINIT "1"), the opening and the extras.
	var sh := GameData.adv_shell()
	var names: Array = sh.get("campaigns", [])
	var kinds: Array = sh.get("kinds", [])
	var parts := GameData.adv_parts()
	var rows := []
	for p in parts:
		rows.append(_adv_name("UI_ADV_CAMPAIGN_%d" % p, str(names[p - 1]).strip_edges() if p - 1 < names.size() else ""))
	var entries := []                           # what the rows past the campaigns do
	if parts.has(3) and not GameData.adv_save().is_empty():
		entries.append("scenario")
		rows.append(_adv_name("UI_ADV_SCENARIOS", str(names[3]).strip_edges() if names.size() > 3 else ""))
	if not GameData.adv_save().is_empty():
		entries.append("continue")
		rows.append(ui("UI_TITLE_CONTINUE"))
	if AdvOpening.available():                  # (the shell's own menu has it)
		entries.append("opening")
		rows.append(ui("UI_OPENING"))
	var clear := _adv_clear()
	if not clear.is_empty():                    # (the shell's sixth region)
		entries.append("extras")
		rows.append(ui("UI_ADV_EXTRAS"))
	if tune:
		GameAudio.adv_music(1)                  # (PD2SHELL's title: this list stands for it)
	var pick: int = await list_window(0x120, 0xB0, 24, rows, true)
	match entries[pick - parts.size()] if pick >= parts.size() and pick < rows.size() else "":
		"scenario":                             # (the shell asks nothing for it)
			_adv_makeinit("2", 3)
			return
		"continue":
			# the shell's button 1: the three campaigns at (0x1C0, 0x60), no question
			var cols := 18
			for r in rows.slice(0, parts.size()):
				cols = maxi(cols, GameWindow.text_cols(str(r)))
			var c: int = await list_window(mini(0x1C0, TitleView.W - 16 - 8 * cols), 0x60, cols, rows.slice(0, parts.size()), true)
			if c < 0 or c >= parts.size():
				_adv_back()
			else:
				_adv_makeinit("1", parts[c])
			return
		"opening":
			await _advanced_opening(_adv_name("UI_ADV_OPENING", str(sh.get("opening", ""))))
			return
		"extras":
			await _adv_extras(sh, clear)
			_advanced(false)
			return
	if pick < 0 or pick >= parts.size():
		_adv_back()
		return
	var part: int = parts[pick]
	var kind := _adv_name("UI_ADV_KIND_%d" % part, str(kinds[part - 1]) if part - 1 < kinds.size() else "")
	var q := _adv_name("UI_ADV_START", str(sh.get("start", "%s %s")).replace("%s", "{}"))
	if not await question(q.format([kind, rows[pick]], "{}"), 0):
		_adv_back()
		return
	var w := GameData.adv_brief3_world(part)
	if w == null:
		_show(ui("UI_TITLE_FAULT") % "adv_brief3_world", [[ui("UI_OK"), 0]], func(_a): _adv_back())
		return
	await _adv_start(part, w, {})


func _adv_start(part: int, w: Pd2World, more: Dictionary) -> void:
	## the shell's exit, then part `part`'s programs: the battle scene on BRIEFn's world
	GameAudio.adv_fade()
	await title.fade(0)
	var battle := (load(BATTLE) as PackedScene).instantiate()
	battle.campaign = "adv%d" % part
	battle.mission_index = w.mem8(0x50663D) - 1          # BRIEFn's DS:0x121
	battle.title_carry = {"adv_world": w}
	battle.title_carry.merge(more)
	get_tree().root.add_child(battle)
	get_tree().current_scene = battle
	queue_free()


# --- MAKEINIT "1" and "2" over the title (Brief3.continue_game / scenario_select) ------------------

class AdvTitleHooks extends Brief3.ScenarioHooks:
	var boot
	var part := 3
	var resumed := false                 # "1": the save's own "Fix bugs" and rules go on

	func pick(kind: String, items: Array) -> int:
		var labels := []
		if kind == "scenario":           # 405:A7D at (0xF0, 0x70), 18 columns
			for m in items:
				labels.append(GameData.adv_mission_name("adv%d" % part, m))
			return int(boot.on_main(boot.list_window.bind(0xF0, 0x70, _cols(0x12, labels), labels, true)))
		for i in items:                  # at (0xD8, 0xB0), 24 columns
			labels.append(boot.adv_mk_text("UI_ADV_DATA_%d" % (i + 1), 0x5FAF + 2 * i, true))
		return int(boot.on_main(boot.list_window.bind(0xD8, 0xB0, _cols(0x18, labels), labels, true)))

	func list(_kind: String, rows: Array) -> int:
		var labels := []                 # at (0x78, 0x70), 53 columns
		for r in rows:
			labels.append(GameData.adv_save_text("adv%d" % part, r))
		return int(boot.on_main(boot.list_window.bind(0x78, 0x70, _cols(0x35, labels), labels, true)))

	func ask(text: PackedByteArray) -> int:
		return 1 if boot.on_main(boot.question.bind(GameData.adv_save_text("adv%d" % part, text), 1)) else 0

	func note(t: Variant) -> void:
		var s := ""
		if t is PackedByteArray:
			s = GameData.adv_save_text("adv%d" % part, t)
		elif str(t[0]) == "mes":
			s = GameData.base_text("adv%d" % part, int(t[1]), [], 0)
		else:
			match str(t[1]):
				"battle":
					s = boot.adv_mk_text("UI_ADV_MK_BATTLE", 0x7FD4)
				"need":
					s = boot.adv_mk_text("UI_ADV_MK_NEED", 0x7FEF).replace("%d", str(t[2]))
				"have":
					s = boot.adv_mk_text("UI_ADV_MK_HAVE", 0x8018).replace("%d", str(t[2]))
				"drop":
					s = boot.adv_mk_text("UI_ADV_REPORT_NOTE", 0x8043)
		boot.on_main(boot.note_window.bind(s))

	func loaded(name: String) -> void:
		if resumed:
			SaveFiles.fix_bugs = SaveFiles.adv_marked(name)
			SaveFiles.rules = SaveFiles.adv_rules_of(name)

	func _cols(n: int, labels: Array) -> int:
		for l in labels:
			n = maxi(n, GameWindow.text_cols(str(l)))
		return n


func adv_mk_text(key: String, at: int, pointer := false) -> String:
	## one of MAKEINIT's own texts (its data segment's address, or a pointer's), translated
	var ds: PackedByteArray = GameData.adv_save().get("makeinit_ds", PackedByteArray())
	if pointer:
		at = ds[at] | ds[at + 1] << 8
	return _adv_name(key, GameData.sjis_text("adv3", ds.slice(at, at + 80)))


func _adv_makeinit(entry: String, part: int) -> void:
	## MAKEINIT.EXE `entry` with part `part`, on the worker thread, over the title
	if worker != null:
		return
	busy = true
	var ds := GameData.adv_makeinit_ds()
	var before := SaveFiles.adv_disk()
	var disk := before.duplicate(true)
	var hk := AdvTitleHooks.new()
	hk.boot = self
	hk.part = part
	hk.resumed = entry == "1"
	SaveFiles.fix_bugs = Settings.fix_bugs          # (applied at the next mission: a new one)
	SaveFiles.rules = Settings.rules
	var fix: bool = Settings.fix_bugs
	worker = Thread.new()
	worker.start(func():
		var r: Variant = Brief3.continue_game(ds, disk, hk, part) if entry == "1" \
				else Brief3.scenario_select(ds, disk, hk, part, fix)
		call_deferred("_adv_makeinit_done", r, part, ds, before, disk))


func _adv_makeinit_done(r: Variant, part: int, ds: PackedByteArray, before: Dictionary, disk: Dictionary) -> void:
	## the shell after MAKEINIT: 0 its title again; else CONTROL runs the part's BRIEFn, or
	## TACTICSn (0x80), on the SAVEDATA.TMP written. "exit" (a save whose CRC is wrong): the
	## original's CONTROL starts TACTICS1 on whatever hand-over is left; here the title (P27)
	worker.wait_to_finish()
	worker = null
	busy = false
	if r == null:
		_show(ui("UI_TITLE_FAULT") % Brief3.save_fault, [[ui("UI_OK"), 0]], func(_a): _adv_back())
		return
	if r is String or int(r) == 0:
		_adv_back()
		return
	Brief3.save_write(ds, disk, Brief3.HANDOVER, SaveFiles.dos_now(), Brief3.MK_BASE)
	SaveFiles.adv_commit(before, disk)
	var got := GameData.adv_brief3_world_from_disk(part, disk)
	if got[0] == null:
		_show(ui("UI_TITLE_FAULT") % ("adv_brief3_world_from_disk " + str(got[1])), [[ui("UI_OK"), 0]], func(_a): _adv_back())
		return
	await _adv_start(part, got[0], {"adv_tactics": int(r) & 0x80 != 0 or got[1] == "tactics",
			"adv_choices": [SaveFiles.fix_bugs, SaveFiles.rules]})


func _adv_back() -> void:
	GameAudio.music_start(5)
	_menu()


func _advanced_opening(q: String) -> void:
	## PD2SHELL 0x4054: the question, then OPENING.EXE over the title, which is shown again
	## (it plays nothing: the title's tune goes on)
	if not await question(q, 0):
		_adv_back()
		return
	await title.fade(0)
	var view := AdvOpening.new()
	view.fast = title.fast
	title.add_child(view)
	await view.play()
	view.queue_free()
	await _show_title()


# --- the shell's extras (PD2SHELL 0x40E6-0x43F8; notes/adv-ending.md) -------------------------------

const ADV_RED := "\u0001" + "\u004F"         # %a4F: closed
const ADV_LIT := "\u0001" + "\u00FF"         # %aFF
var adv_clear: Variant = null            # tests: clearinf.bin's bytes in place of the player's
var adv_view: AdvEnding = null           # the extras' screen while it is up
var adv_shown := Callable()              # tests: called with ViewEnding's operations


func _adv_clear() -> PackedByteArray:
	## clearinf.bin (REPORTn writes it at a mission won) when its CRC is right, else empty: a byte
	## from +0xB for each mission, 7 a campaign
	var d: PackedByteArray = adv_clear if adv_clear != null \
			else SaveFiles.adv_disk().get(Report3.CLEAR, {}).get("data", PackedByteArray())
	d = d.slice(0, 0x22)
	return d if d.size() == 0x22 and Brief3.save_crc(d) == 0 else PackedByteArray()


func _adv_extras(sh: Dictionary, clear: PackedByteArray) -> void:
	## the three extras, a closed one in red: ViewEnding until Deadfall's last mission is won,
	## ListeningRoom without the music
	var ja: Array = sh.get("extras", ["", "", ""])
	var open := [true, clear[0x18] != 0, not GameAudio.adv.is_empty()]
	var rows := []
	for i in 3:
		rows.append((ADV_LIT if open[i] else ADV_RED) + _adv_name("UI_ADV_EXTRA_%d" % (i + 1), str(ja[i])))
	match await _adv_list(0x1F0, 13, rows):
		0:
			rows = []
			for p in 3:
				rows.append(_adv_name("UI_ADV_CAMPAIGN_%d" % (p + 1), str(sh.campaigns[p]).strip_edges()))
			var c: int = await _adv_list(0x1D2, 18, rows)
			if c >= 0:
				await _adv_complete(c, clear, str(sh.get("scenario", "")))
		1:
			if open[1]:
				await _adv_view_ending()
		2:
			# (the tune picked goes on when the list is left)
			rows = []
			var names: Array = sh.get("tunes", [])
			for i in 11:
				rows.append(_adv_name("UI_ADV_TUNE_%d" % (i + 1), str(names[i]) if i < names.size() else ""))
			while true:
				var n: int = await _adv_list(0x1F0, 12, rows)
				if n < 0:
					break
				GameAudio.adv_music(n + 1)


func _adv_list(x: int, cols: int, rows: Array, on: TitleView = null) -> int:
	## a list at the shell's place (y 0x1A), wider for a translation, kept on the screen
	for r in rows:
		cols = maxi(cols, GameWindow.text_cols(str(r)))
	return await list_window(mini(x, TitleView.W - 16 - 8 * cols), 0x1A, cols, rows, true, rows.size(), on)


func _adv_complete(c: int, clear: PackedByteArray, ja: String) -> void:
	## 13a8:9FD(c): a campaign's scenarios on kabe1.gcp, those not won in red; one that is shows
	## its picture until a click. Deadfall's sixth is left out (it has no picture: the seventh
	## follows it at once); P-Works' first two show single.gcp.
	await title.fade(0)
	var view := AdvEnding.new()
	view.part = c + 1
	view.fast = title.fast
	title.add_child(view)
	adv_view = view
	var count: int = [7, 6, 3][c]
	var wall := false
	while true:
		if not wall:
			await view.fade(0)
			view.screen_file("/adv/kabe1.bmp")
			await view.fade(100)
			wall = true
		var rows := []
		for i in count:
			var m := i + (1 if c == 1 and i == 5 else 0)
			rows.append((ADV_LIT if clear[0xB + 7 * c + m] else ADV_RED)
					+ _adv_name("UI_ADV_SCENARIO", ja).replace("%d", str(m + 1)))
		var pick := await _adv_list(0x1D2, 9, rows, view)
		if pick < 0:
			break
		var k := pick + (1 if c == 1 and pick == 5 else 0)
		if clear[0xB + 7 * c + k] == 0:
			continue
		wall = false
		await view.fade(0)
		if c == 2 and pick != 2:
			view.part_picture("single", 0)
		else:
			view.part_picture("m_clr", k)
		await view.fade(100)
		await view.click()
	await view.fade(0)
	view.queue_free()
	adv_view = null
	await title.fade(100)


class EndingHooks extends Report3.MainHooks:
	var ops := []

	func music(n: int) -> void:
		GameAudio.adv_music(n)

	func ending(k: int) -> void:
		ops = Report3.ending(k)


func _adv_view_ending() -> void:
	## REPORT2 "4" (Report3.view_ending), then the title again, from the ending's white
	GameAudio.adv_fade()
	await title.fade(0)
	var hk := EndingHooks.new()
	Report3.main(GameData.adv_report_ds("adv2"), {Report3.CLEAR: {"data": _adv_clear(), "time": 0, "date": 0}},
			0x34, hk, SaveFiles.dos_now(), true, 2)
	if adv_shown.is_valid():
		adv_shown.call(hk.ops)
	if not hk.ops.is_empty():
		var view := AdvEnding.new()
		view.part = 2
		view.fast = title.fast
		title.add_child(view)
		adv_view = view
		await view.play_ops(hk.ops)
		title.pal_now(200)
		view.queue_free()
		adv_view = null
	GameAudio.adv_music(1)
	await title.fade(100)


func _adv_name(key: String, ja: String) -> String:
	## a PC-98 text: Japanese as the program has it, else the port's translation
	if GameData.language == "ja" or ja == "":
		return ja if ja != "" else ui(key)
	var t := ui(key)
	return t if t != key else ja


func _start(camp: String, m: int) -> void:
	if busy:
		return
	var scene: PackedScene = load(BATTLE)
	var battle := scene.instantiate()
	battle.campaign = camp
	battle.mission_index = m
	get_tree().root.add_child(battle)
	get_tree().current_scene = battle
	queue_free()

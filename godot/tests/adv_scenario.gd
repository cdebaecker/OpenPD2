extends SceneTree
## The title's Advanced list: the scenario select (MAKEINIT "2") and the continue (MAKEINIT "1"),
## through their own windows, on a folder of its own (user://adv_scenario):
## 1. Fox Hunt with no save: no data question, BRIEF3's plan screen on mission 15 as a One Shot;
##    a won battle's REPORT3 exits 0x81 without writing, back to the title
## 2. with a save: the data question; the default data; the saved data, a save without pilots
##    (the two notes, the scenarios again), the right clicks back out
## 3. the continue: the campaigns, the save, its plan screen; a save made in a battle (a folder
##    tests/adv_autoplay.gd left, given after --): TACTICS3 at once
## godot --headless --path engine/godot -s tests/adv_scenario.gd [-- folder]

var ok := true
var boot
var sf
var gd


func check(what: String, got: Variant, want: Variant) -> void:
	var same: bool = str(got) == str(want)
	print("%s %s: %s%s" % ["ok " if same else "BAD", what, got, "" if same else ", want %s" % [want]])
	ok = ok and same


func _init() -> void:
	await process_frame
	sf = load("res://ui/save_files.gd")
	gd = root.get_node("GameData")
	gd.language = "en"
	var st = root.get_node("Settings")
	st.path = "user://adv_scenario.cfg"
	st.pace = 2
	st.skip_logos = true
	st.fix_bugs = false
	root.get_node("GameAudio").mode_asked = true
	sf.ADV_DIR = "user://adv_scenario"
	if gd.adv_save().is_empty():
		print("adv_scenario: no import")
		quit(1)
		return
	_clear()
	await _fox_hunt()
	await _saved_data()
	await _continue()
	var a := OS.get_cmdline_user_args()
	if a.size():
		await _battle_save(a[0])
	_clear()
	print("adv_scenario: %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _clear() -> void:
	DirAccess.make_dir_recursive_absolute(sf.ADV_DIR)
	for f in DirAccess.get_files_at(sf.ADV_DIR):
		DirAccess.remove_absolute(sf.ADV_DIR + "/" + f)


func _find(n: Node, role: String):
	for c in n.get_children():
		if not c.is_queued_for_deletion():
			if "role" in c and str(c.role) == role:
				return c
			var r = _find(c, role)
			if r != null:
				return r
	return null


func window(role: String):
	## the next window of that role over the title (null after 10 s)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 10000:
		await process_frame
		var l = _find(boot.title.holder, role)
		if l != null:
			return l
	check("a window " + role, null, role)
	return null


func pick(row: Variant) -> Array:
	## answers the list (a row's text or number); its rows
	var l = await window("title_list")
	if l == null:
		return []
	var items: Array = l.items
	l.answer(items.find(row) if row is String else row)
	await process_frame
	await process_frame
	return items


func title(row: String) -> void:
	## a new title, its START list, Advanced, then the row
	boot = load("res://ui/boot.tscn").instantiate()
	boot.adv_clear = PackedByteArray()
	root.add_child(boot)
	current_scene = boot
	boot.title.fast = true
	while not boot.title.menu_on:
		await process_frame
	boot.title.pick_region(0)
	await pick(gd.ui_text("UI_ADVANCED"))
	await pick(row)


func notes(n: int) -> Array:
	## the next n notes' texts, each clicked away
	var out := []
	for i in n:
		var w = await window("title_note")
		if w == null:
			break
		for k in 20:                     # (its text printed)
			await process_frame
		out.append(w.get_meta("said", ""))
		w.outside(MOUSE_BUTTON_LEFT)
		for k in 3:
			await process_frame
	return out


func battle():
	## the battle scene the title starts (null after 10 s)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 10000:
		await process_frame
		if current_scene != null and is_instance_valid(current_scene) and "adv_battle_end" in current_scene and current_scene.is_node_ready():
			return current_scene
	check("the battle scene", null, "started")
	return null


func state(b) -> Array:
	## [One Shot, campaign mission, mission, ground crews in a group]
	var h: PackedByteArray = b.w.static_mem[0x506638]
	return [h[0], b.w.ds[0x8E], b.w.mem8(0x50663D)]


func _fox_hunt() -> void:
	await title(gd.ui_text("UI_ADV_SCENARIOS"))
	var rows := await pick(0)
	check("the scenarios", rows, ["Fox Hunt", "Stronghold", "Hidden Seek"])
	var b = await battle()
	if b == null:
		return
	check("Fox Hunt: One Shot, mission", state(b), [2, 15, 1])
	check("on the plan screen", b.plan_st.mode, "page")
	check("no save but the hand-over", sf.adv_disk().keys(), ["SAVEDATA.TMP"])
	var lines := []
	b.log_hook = func(t): lines.append(t)
	b.adv_loop = false
	ProbeSortie.landed(b.w)
	b._adv_to_tactics(0)
	check("the battle starts", b.adv_battle_end, -1)
	b._adv_end_save()
	var tmp: PackedByteArray = sf.adv_disk()["SAVEDATA.TMP"].data
	b._adv_report(0x80)
	check("the report's exit", lines, ["adv report 0x80 -> 129"])
	check("the save not written again", sf.adv_disk()["SAVEDATA.TMP"].data == tmp, true)
	check("no clear flag", sf.adv_disk().has("CLEARINF.BIN"), false)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 10000 and (current_scene == null or not "adv_clear" in current_scene):
		await process_frame
	check("the title again", current_scene != null and "adv_clear" in current_scene, true)
	if current_scene != null:
		current_scene.queue_free()
	await process_frame


func _write(slot: String, w: Pd2World, change: Callable) -> void:
	## a save of the briefing's state, changed
	var ds := Brief3.ds_image(w)
	change.call(ds)
	var before: Dictionary = sf.adv_disk()
	var disk := before.duplicate(true)
	Brief3.save_write(ds, disk, "PD2REC3%s.BIN" % slot, sf.dos_now())
	sf.adv_commit(before, disk)


func _saved_data() -> void:
	var w: Pd2World = gd.adv_brief3_world(3)
	_write("A", w, func(ds): ds[0x4871] = 2)
	_write("B", w, func(ds):
		for c in 64:
			ds[0x218 + 16 * c + 3] = 0)
	await title(gd.ui_text("UI_ADV_SCENARIOS"))
	await pick(1)
	var rows := await pick(-2)                       # (a right click: the scenarios again)
	check("the data", rows, [gd.ui_text("UI_ADV_DATA_1"), gd.ui_text("UI_ADV_DATA_2")])
	await pick(1)
	await pick(1)
	rows = await pick(0)                             # (slot 2 is first: the pilotless one)
	check("the saves", [rows.size(), str(rows[0]).substr(0, 11), str(rows[1]).substr(0, 11)], [2, " 2:Campaign", " 1:Campaign"])
	var q = await window("title_question")
	boot.title.fast = false                          # (the notes wait for a click)
	q.answer(0)
	var said := await notes(2)
	boot.title.fast = true
	check("the pilots' notes", said, [gd.ui_text("UI_ADV_MK_NEED").replace("%d", "1"), gd.ui_text("UI_ADV_MK_HAVE").replace("%d", "0")])
	await pick(2)                                    # Hidden Seek needs none
	await pick(1)
	await pick(1)
	q = await window("title_question")
	q.answer(0)
	var b = await battle()
	if b == null:
		return
	check("Hidden Seek with the save", state(b) + [b.w.ds[0x92]], [2, 17, 3, 2])
	b.queue_free()
	await process_frame
	await title(gd.ui_text("UI_ADV_SCENARIOS"))
	await pick(1)
	await pick(0)
	b = await battle()
	if b == null:
		return
	check("Stronghold with the default data", state(b) + [b.w.ds[0x92]], [2, 16, 2, 1])
	b.queue_free()
	await process_frame
	await title(gd.ui_text("UI_ADV_SCENARIOS"))
	await pick(-2)
	for i in 30:
		await process_frame
	check("given up: the menu", boot.title.menu_on, true)
	boot.queue_free()
	await process_frame


func _continue() -> void:
	await title(gd.ui_text("UI_TITLE_CONTINUE"))
	var rows := await pick(2)
	check("the campaigns", rows.size(), 3)
	await pick(1)
	var q = await window("title_question")
	q.answer(0)
	var b = await battle()
	if b == null:
		return
	check("continued: a campaign, its mission", state(b), [1, 15, 1])
	check("continued: the plan screen", b.plan_st.mode, "page")
	b.queue_free()
	await process_frame
	# a part without saves: MES 0xD, the menu
	await title(gd.ui_text("UI_TITLE_CONTINUE"))
	await pick(0)
	for i in 60:
		await process_frame
	check("part 1 has no save: the menu", boot.title.menu_on, true)
	boot.queue_free()
	await process_frame


func _battle_save(dir: String) -> void:
	## the autosave of tests/adv_autoplay.gd's folder as the save of slot 1, as the battle's own menu names it
	_clear()
	var disk := {}
	sf.ADV_DIR = dir
	var auto: Dictionary = sf.adv_disk()
	sf.ADV_DIR = "user://adv_scenario"
	for nm in auto:
		if str(nm).begins_with("PD2REC"):
			disk["PD2REC3A.BIN"] = auto[nm]
		elif str(nm).begins_with("KEMURI"):
			disk[Brief3.kemuri_name_pc98(gd.adv_brief3_world(3), 1)] = auto[nm]
	sf.adv_commit({}, disk)
	await title(gd.ui_text("UI_TITLE_CONTINUE"))
	await pick(2)
	var rows := await pick(0)
	print("    ", rows, " ", disk.keys())
	var q = await window("title_question")
	q.answer(0)
	var b = await battle()
	if b == null:
		return
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000 and not b.adv_loop_on:
		await process_frame
	check("the battle goes on", b.adv_loop_on, true)
	var tw: Pd2World = b.adv_tactics_w
	check("its turn, its mission", [tw.mission_turn > 1, b.adv_tactics_ds[0x143]], [true, 2])
	b.adv_abort = true
	for i in 30:
		await process_frame

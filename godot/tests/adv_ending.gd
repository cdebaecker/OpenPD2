extends SceneTree
## Advanced's ending against REPORT2.EXE's own run (tools/verify_pc98_ending.py writes
## user://adv_ending_ref.json): at every wait and at the click the count, the 640 x 400 screen
## and the 16 colours, for k 0 (parts 1 and 3) and 1 (part 2, the shell's ViewEnding); then the
## shell's extras in the title's Advanced list: when they show, the scenarios' pictures, the
## ending, the listening room. godot --headless --path engine/godot -s tests/adv_ending.gd

var want: Array = []
var at := 0
var bad := 0
var ga


func check(name: String, c: bool, got: Variant = "") -> void:
	bad += 0 if c else 1
	print("  %s %s %s" % ["ok " if c else "BAD", name, "" if c else str(got)])


static func digest(b: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA1)
	h.update(b)
	return h.finish().hex_encode().left(8)


func _init() -> void:
	await process_frame
	ga = root.get_node("GameAudio")
	var gd = root.get_node("GameData")
	gd.language = "en"
	if gd.adv_parts().is_empty() or not FileAccess.file_exists("user://adv_ending_ref.json"):
		print("adv_ending: no import or no reference")
		quit(1)
		return
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://adv_ending_ref.json"))
	var AE = load("res://ui/adv_ending.gd")
	var R3 = load("res://core/report3.gd")
	for e in [[1, 0], [2, 1], [3, 0]]:
		var view = AE.new()
		view.part = e[0]
		view.fast = true
		root.add_child(view)
		want = ref[str(e[1])]
		at = 0
		var was := bad
		view.on_wait = _wait.bind(view)
		R3.part = e[0]
		await view.play_ops(R3.ending(e[1]))
		check("part %d's ending: %d waits of %d" % [e[0], at, want.size()], bad == was and at == want.size() and at > 1000)
		view.queue_free()
	await _pace(AE)
	await _extras(gd)
	print("adv ending: bad %d" % bad)
	quit(1 if bad else 0)


func _wait(n: int, view) -> void:
	var got := [n, digest(view.bits), digest(view.dib.slice(0, 48))]
	var w: Array = want[at] if at < want.size() else [0, "", ""]
	if int(w[0]) != n or w[1] != got[1] or w[2] != got[2]:
		bad += 1
		if bad <= 8:
			print("wait %d: %s, the game's %s" % [at + 1, got, w])
	at += 1


func _pace(AE) -> void:
	## the roll at its speed: two blanks a line
	var view = AE.new()
	root.add_child(view)
	var t0 := Time.get_ticks_usec()
	await view.play_ops([["palette", 0], ["roll", "s_roll.ask", 60]])
	var s := (Time.get_ticks_usec() - t0) / 1000000.0
	check("60 lines of the roll in 2.1 s", absf(s - 120 / 56.42) < 0.15, s)
	view.queue_free()


func _list(boot) -> Variant:
	## the list on the screen (its view's or the title's), a frame after it opens
	for i in 200:
		await process_frame
		for h in [boot.title.holder] + boot.title.get_children().filter(func(c): return c.has_method("play_ops") and not c.is_queued_for_deletion()).map(func(c): return c.holder):
			for c in h.get_children():
				if c.is_queued_for_deletion():
					continue
				for g in c.get_children():
					if g.has_signal("chosen"):
						return g
	return null


func _plain(items: Array) -> Array:
	return items.map(func(t): return ("-" if str(t).begins_with("\u0001" + char(0x4F)) else "") + GameWindow_plain(str(t)))


func GameWindow_plain(t: String) -> String:
	return t.substr(2) if t.begins_with("\u0001") else t


func _extras(gd) -> void:
	load("res://ui/title_view.gd").logos_done = true
	var boot = load("res://ui/boot.tscn").instantiate()
	root.add_child(boot)
	for i in 3:
		await process_frame
	boot.title.fast = true
	var n: int = gd.adv_parts().size() + 3    # (the scenario select, Continue, the opening)
	boot.adv_clear = PackedByteArray()
	boot._advanced()
	var g = await _list(boot)
	check("no clear data: no extras", g.items.size() == n, g.items)
	g.chosen.emit(-2)
	# missions 1-1, 2-5, 2-6 (not listed), 3-1 and 3-3 won, not 2-7
	var c := PackedByteArray()
	c.resize(0x22)
	for f in [0xB, 0xB + 7 + 4, 0xB + 7 + 5, 0xB + 14, 0xB + 16]:
		c[f] = 1
	var crc: int = Brief3.save_crc(c)
	c[0x20] = crc >> 8
	c[0x21] = crc & 0xFF
	boot.adv_clear = c
	ga.log.clear()
	boot._advanced()
	g = await _list(boot)
	check("clear data: the extras", g.items.size() == n + 1, g.items)
	g.chosen.emit(n)
	g = await _list(boot)
	check("ViewEnding red before 2-7", _plain(g.items).map(func(t): return t.begins_with("-")) == [false, true, ga.adv.is_empty()], g.items)
	g.chosen.emit(1)
	g = await _list(boot)
	check("and closed", g.items.size() == n + 1, g.items)
	# the scenarios: which are lit, their pictures
	var shown := {}
	for e in [[0, [1, 2, 3, 4, 5, 6, 7], [0], 0, "/adv1/images/m_clr/00.bmp"], [1, [1, 2, 3, 4, 5, 7], [4], 4, "/adv2/images/m_clr/04.bmp"],
			[2, [1, 2, 3], [0, 2], 0, "/adv3/images/single/00.bmp"], [2, [1, 2, 3], [0, 2], 2, "/adv3/images/m_clr/02.bmp"]]:
		g.chosen.emit(n)
		g = await _list(boot)
		g.chosen.emit(0)
		g = await _list(boot)
		check("the three campaigns", g.items.size() == 3, g.items)
		g.chosen.emit(e[0])
		g = await _list(boot)
		var lit := []
		for i in g.items.size():
			if not _plain(g.items)[i].begins_with("-"):
				lit.append(i)
		check("campaign %d's scenarios" % (e[0] + 1), g.items.size() == e[1].size() and lit == e[2]
				and str(g.items[-1]).ends_with(str(e[1][-1])), g.items)
		var view = boot.adv_view
		var wall := digest(view.bits)
		shown.clear()
		view.on_wait = func(k):
			if k == -2:
				shown.bits = view.bits
				shown.level = view.level
		if lit.size() < e[1].size():
			var dark: int = range(e[1].size()).filter(func(i): return not i in lit)[0]
			g.chosen.emit(dark)
			g = await _list(boot)
			check("a scenario not won shows nothing", shown.is_empty())
		g.chosen.emit(e[3])
		g = await _list(boot)
		var pic: Array = boot.title.read_bmp(gd.ROOT + e[4])
		check("its picture %s" % e[4], not shown.is_empty() and shown.bits == pic[2] and shown.level == 100)
		check("the wall again", digest(view.bits) == wall)
		g.chosen.emit(-2)
		g = await _list(boot)
		check("back to the list", g.items.size() == n + 1 and boot.title.level == 100, g.items)
	# the listening room: the tune goes on after it
	ga.log.clear()
	g.chosen.emit(n)
	g = await _list(boot)
	g.chosen.emit(2)
	g = await _list(boot)
	check("the 11 tunes", g.items.size() == 11 and g.shown == 11, g.items)
	g.chosen.emit(7)
	g = await _list(boot)
	g.chosen.emit(-2)
	g = await _list(boot)
	check("tune 8 played, and left playing", ga.log == [["adv_music", 8]], ga.log)
	g.chosen.emit(-2)
	# 2-7 won: the ending
	c[0x18] = 1
	c[0x20] = 0
	c[0x21] = 0
	crc = Brief3.save_crc(c)
	c[0x20] = crc >> 8
	c[0x21] = crc & 0xFF
	boot.adv_clear = c
	boot._advanced()
	g = await _list(boot)
	ga.log.clear()
	g.chosen.emit(n)
	g = await _list(boot)
	check("ViewEnding lit", not _plain(g.items)[1].begins_with("-"), g.items)
	var ends := []
	boot.adv_shown = func(ops): ends.append(ops)
	g.chosen.emit(1)
	g = await _list(boot)
	check("the ending: 1, tune 9, then the title's", ends.size() == 1 and ends[0] == Report3.ending(1)
			and ga.log == [["adv_fade"], ["adv_music", 9], ["adv_music", 1]], [ends.size(), ga.log])
	check("the title shown again", boot.title.level == 100 and g.items.size() == n + 1)
	boot.queue_free()
	await process_frame

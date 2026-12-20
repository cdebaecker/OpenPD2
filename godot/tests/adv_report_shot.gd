extends SceneTree
## Advanced part 3: REPORT3's screens after a cleared battle, saved as pictures: the
## mission's picture with its RMES lines, then the result cards (356:1B1C) for four crews
## marked sortied (unit +0 bit 2) with their states varied, then (a fourth argument, a path
## prefix) the four unlock lists as <prefix>_<kind>.png: two machines, three launchers and
## three rounds marked for the next mission in the record tables, two crews in the save,
## then the first box after them (a return message) as <prefix>_box.png.
## The files it touches in user://adv are put back.
## (a fifth argument) the first score screen (c74:3) with a combat record for its crew.
## godot --path engine/godot -s tests/adv_report_shot.gd -- lines.png cards.png [ja|en|fr] [list] [score.png]

const KEEP := ["SAVEDATA.TMP", "CLEARINF.BIN", "stamps.json"]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	var gd = root.get_node("GameData")
	if args.size() > 2:
		gd.language = args[2]
	var kept := {}
	for nm in KEEP:
		var p: String = "user://adv/" + nm
		kept[nm] = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else null
	var ok := await _run(gd, args)
	for nm in KEEP:
		var p: String = "user://adv/" + nm
		if kept[nm] == null:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
		else:
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(kept[nm])
	quit(0 if ok else 1)


func _run(gd, args: Array) -> bool:
	var B3 = load("res://core/brief3.gd")
	var R3 = load("res://core/report3.gd")
	var DV = load("res://ui/debrief_view.gd")
	var bw = gd.adv_brief3_world(3)
	if bw == null:
		print("adv_report_shot: no import")
		return false
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	b.adv_loop = false
	b._adv_to_tactics(0)
	if b.adv_tactics_w == null:
		print("adv_report_shot: no start")
		return false
	b._adv_end_save()
	# REPORT3 on the hand-over, four crews made sortied: states 0 / missing / wounded, one
	# machine destroyed
	var ds: PackedByteArray = gd.adv_report_ds("adv3")
	var sf = load("res://ui/save_files.gd")
	var disk: Dictionary = sf.adv_disk()
	var hk = b.AdvReportHooks.new()
	hk.ds = ds
	hk.play_safe = true
	B3.save_read(ds, disk, B3.HANDOVER, R3.BASE)
	var n := 0
	for i in 64:
		var c := 0x186 + 16 * i
		if n < 4 and ds[c + 2] == 0 and ds[c + 4] <= 1:
			ds[0x6E5 + 0x37 * i] |= 4
			ds[0x6E5 + 0x37 * i + 0xB] = i
			ds[c + 6] = [0, 1, 2, 0][n]
			ds[0x6E5 + 0x37 * i + 0xD] = [40, 30, 20, 0][n]
			n += 1
	var km1: int = ((ds[0x47DB] | ds[0x47DC] << 8) ^ 0x8000) - 0x8000 - 1
	var L: int = km1 - int(km1 / 7.0) * 7 + 1 if km1 >= 0 else km1 - int(-km1 / 7.0) * -7 + 1
	L = L % 7 + 1                          # (the pass runs after the advance moved DS:0x47DB on)
	if args.size() > 3:
		var k := 0
		for i in 64:
			var c := 0x186 + 16 * i
			if k < 2 and ds[c + 2] == 0 and ds[c + 4] != L and ds[0x6E5 + 0x37 * i] & 4 == 0:
				ds[c + 4] = L
				k += 1
		for t in [[0x4842, 0x1F, 0x1C, 0x1E, [3, 5]], [0x4C22, 0x11, 0xE, 0x10, [0, 20, 30]],
				[0x5282, 0xB, 8, 0xA, [1, 12, 20]]]:
			for i in t[4]:
				ds[int(t[0]) + int(t[1]) * int(i) + int(t[2])] = 0
				ds[int(t[0]) + int(t[1]) * int(i) + int(t[3])] = L
	if args.size() > 4:                    # a combat record for the first crew shown on the score screens
		for i in 64:
			var c := 0x186 + 16 * i
			var r: int = ds[c + 0xF]
			if ds[c + 2] == 0 and r < 0x80:
				var a := 0x58B + 13 * r
				for j in 8:
					ds[a + j] = [123, 57, 13, 3, 200, 0, 57, 0][j]
				break
	B3.save_write(ds, disk, B3.HANDOVER, sf.dos_now(), R3.BASE)
	var r: int = R3.main(ds, disk, (0x80 + 0xB0) & 0xFF, hk, sf.dos_now(), true)
	print("adv_report_shot: exit 0x%X, L %d, screens %s, log %s" % [r, L, hk.screens.map(func(s): return s[0]), str(hk.log).left(300)])
	var dv = DV.new()
	dv.battle = b
	dv.screens = hk.screens
	b._win_root().add_child(dv)
	dv.play()
	var shots := 0
	var t0 := Time.get_ticks_msec()
	var frame := 0
	while shots < 2 and Time.get_ticks_msec() - t0 < 40000:
		await process_frame
		frame += 1
		var gws: Array = dv.get_children().filter(func(c): return c.has_method("print_text"))
		var faces: Array = dv.get_children().filter(func(c): return c is TextureRect)
		if shots == 0:
			if gws.size() == 1 and Time.get_ticks_msec() - t0 > 3000:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(args[0])
				print("saved %s" % args[0])
				shots = 1
			elif frame % 40 == 0 and gws.is_empty():
				dv._go = true             # (the picture's click)
			continue
		if faces.size() >= n and n > 0:
			for i in 30:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[1])
			print("saved %s (%d cards)" % [args[1], faces.size()])
			shots = 2
		elif frame % 30 == 0:
			dv._go = true                 # (each card's click)
	if shots < 2 or args.size() < 4:
		return shots == 2
	print("adv_report_shot: unlocks %s" % [hk.log.filter(func(e): return e[0] == "unlock").map(func(e): return [e[1], e[2].size()])])
	var kinds: Array = hk.screens.filter(func(e): return e[0] == "adv_list").map(func(e): return e[1][0])
	var shot := 0
	var last = null
	while shot < kinds.size() and Time.get_ticks_msec() - t0 < 120000:
		await process_frame
		frame += 1
		var lists: Array = dv.get_children().filter(func(c): return c.has_method("print_text") and c.role == "debrief_list")
		if not lists.is_empty() and lists[0] != last:
			last = lists[0]
			for i in 30:
				await process_frame
			await RenderingServer.frame_post_draw
			var p := "%s_%s.png" % [args[3], kinds[shot]]
			root.get_texture().get_image().save_png(p)
			print("saved %s" % p)
			shot += 1
			last.chosen.emit(-2)              # (the right click that closes it)
		elif frame % 30 == 0:
			dv._go = true                     # (the cards' and the titles' clicks)
	if shot < kinds.size() or shot == 0:
		return false
	if not hk.screens.any(func(e): return e[0] == "adv_box"):
		return await _score_shot(dv, args, t0, ds, b)
	while Time.get_ticks_msec() - t0 < 150000:        # the first box after the lists (<prefix>_box.png)
		await process_frame
		frame += 1
		var boxes: Array = dv.get_children().filter(func(c): return c.has_method("print_text") and c.position.y == 0xAA and c.role != "debrief_list")
		if not boxes.is_empty():
			for i in 40:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s_box.png" % args[3])
			print("saved %s_box.png" % args[3])
			return await _score_shot(dv, args, t0, ds, b)
		if frame % 30 == 0:
			dv._go = true
	return false


func _score_shot(dv0, args: Array, t0: int, ds: PackedByteArray, b) -> bool:
	## (a fifth argument) the first crew's score screen (c74:3: main shows it only at the
	## part's end, so played here on its own from the data segment) once its texts are out
	if args.size() < 5:
		return true
	dv0.queue_free()
	var dv = load("res://ui/debrief_view.gd").new()
	dv.battle = b
	dv.screens = [["adv_score", load("res://core/report3.gd").score(ds)]]
	b._win_root().add_child(dv)
	dv.play()
	var frame := 0
	while Time.get_ticks_msec() - t0 < 240000:
		await process_frame
		frame += 1
		var gws: Array = dv.get_children().filter(func(c): return c.has_method("print_text"))
		if gws.size() >= 8 and dv._vram.size() > 8 and not dv._vram.is_empty():
			for i in 60:
				await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[4])
			print("saved %s" % args[4])
			return true
		if frame % 30 == 0 and gws.size() < 8:
			dv._go = true
	return false

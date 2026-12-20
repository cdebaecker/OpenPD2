extends SceneTree
## Advanced part 3: REPORT3's screens after a cleared battle, saved as pictures: the
## mission's picture with its RMES lines, then the result cards (356:1B1C) for four crews
## marked sortied (unit +0 bit 2) with their states varied. The files it touches in
## user://adv are put back.
## godot --path engine/godot -s tests/adv_report_shot.gd -- lines.png cards.png [ja|en|fr]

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
	B3.save_write(ds, disk, B3.HANDOVER, sf.dos_now(), R3.BASE)
	var r: int = R3.main(ds, disk, (0x80 + 0xB0) & 0xFF, hk, sf.dos_now(), true)
	print("adv_report_shot: exit 0x%X, screens %s" % [r, hk.screens.map(func(s): return s[0])])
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
	return shots == 2

extends SceneTree
## Advanced's extras and ending in a window, at their speed: <prefix>_extras, _scenarios, _picture,
## _tunes (the title's Advanced list, every mission won but 1-2) and, in a debrief view as REPORTn
## shows it, _staff, _roll (300 lines in), _white (the fade out).
## godot --path engine/godot -s tests/adv_ending_shot.gd -- prefix [language]

var prefix := ""


func shot(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_%s.png" % [prefix, name])


func _list(boot):
	while true:
		await process_frame
		for h in [boot.title.holder] + ([boot.adv_view.holder] if boot.adv_view != null else []):
			for c in h.get_children():
				if not c.is_queued_for_deletion():
					for g in c.get_children():
						if g.has_signal("chosen"):
							return g


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	prefix = args[0]
	await process_frame
	root.get_node("GameData").language = args[1] if args.size() > 1 else "en"
	load("res://ui/title_view.gd").logos_done = true
	root.get_node("GameAudio").title_shown = true
	var boot = load("res://ui/boot.tscn").instantiate()
	root.add_child(boot)
	var c := PackedByteArray()
	c.resize(0x20)
	for i in 17:
		c[0xB + i] = 0 if i == 1 else 1
	c.append_array([0, 0])
	var crc: int = load("res://core/brief3.gd").save_crc(c)
	c[0x20] = crc >> 8
	c[0x21] = crc & 0xFF
	boot.adv_clear = c
	await create_timer(1.0).timeout
	boot._advanced()
	var g = await _list(boot)
	await shot("list")
	g.chosen.emit(g.items.size() - 1)
	g = await _list(boot)
	await shot("extras")
	g.chosen.emit(2)
	g = await _list(boot)
	await shot("tunes")
	g.chosen.emit(-2)
	g = await _list(boot)
	g.chosen.emit(g.items.size() - 1)
	g = await _list(boot)
	g.chosen.emit(0)
	g = await _list(boot)
	g.chosen.emit(0)
	g = await _list(boot)
	await shot("scenarios")
	g.chosen.emit(0)
	await create_timer(3.0).timeout
	await shot("picture")
	boot.queue_free()
	await process_frame
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"                     # (not in the tree: only lent to the view)
	var dv = load("res://ui/debrief_view.gd").new()
	dv.battle = b
	dv.screens = [["adv_ending", [["fade", 0], ["picture", "apd_stf1.gcp", -1], ["fade", 100], ["wait", 60], ["fade", 0], ["clear"],
			["palette", 0], ["fade", 100], ["roll", "s_roll.ask", 300], ["wait", 60], ["fade", 0], ["picture", "ad_end.gcp", 5], ["fade", 150], ["wait", 60]]]]
	root.add_child(dv)
	dv.play()
	var view = null
	while view == null:
		await process_frame
		for k in dv.get_children():
			if k.has_method("play_ops"):
				view = k
	for e in ["staff", "roll", "white"]:
		while view._n != 60:
			await process_frame
		await shot(e)
		while view._n == 60:
			await process_frame
	quit(0)

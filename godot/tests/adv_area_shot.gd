extends SceneTree
## Advanced part 3: the area map (TACTICS3 ovseg 18 0x3127 / 0x3849 / 0x3388, ui/area_screen.gd
## playing Flight.area_screen_pc98's events) over a started battle, every computer group
## spotted on the grid; "height" plays the height map (0x5A2, direction 0) instead.
## godot --path engine/godot -s tests/adv_area_shot.gd -- area.png [ja|en|fr] [height]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	if args.size() > 1:
		root.get_node("GameData").language = args[1]
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_area_shot: no import")
		quit(1)
		return
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	b.adv_loop = false
	b._adv_to_tactics(0)
	var tw: Pd2World = b.adv_tactics_w
	if tw == null:
		print("adv_area_shot: no start")
		quit(1)
		return
	b.w = tw
	b.mission_index = b.adv_tactics_ds[0x143] - 1
	b.names = {"crew": [], "machine": []}
	b._sortie_close()
	if b.plan_view:
		b.plan_view.queue_free()
		b.plan_view = null
	if b.plan_panel:
		b.plan_panel.queue_free()
		b.plan_panel = null
	b._scene_setup(false)
	b._fade_now(100)
	b.panel_refresh()
	b.view_w = tw
	b._adv_redraw()
	for i in 10:
		await process_frame
	var st = load("res://core/flight.gd").AreaDraw.new()
	var ev: Array
	if args.size() > 2 and args[2] == "height":
		ev = load("res://core/flight.gd").height_map_pc98(tw, st, 0)
		ev.pop_back()                  # (its window left open for the picture)
	else:
		tw.radar = 0
		var us := []
		for u in 254:
			if tw.ub(u, 0xD) and not tw.ub(u, 0) & 1:
				tw.units[u * Pd2World.UNIT] = tw.ub(u, 0) | 4
				us.append(u)
		for k in 6:                    # (six groups placed and moving: their rows shown)
			var g := 2 * k + 1
			Flight.setgb(tw, g, 2, (k % 5) << 1 | 0x10)
			Flight.setgb(tw, g, 4, k + 1)
			Flight.setgb(tw, g, 0x16, 2 + 2 * k)
			Flight.setgb(tw, g, 0x17, 3 + k)
			for i in 16:
				Flight.setgb(tw, g, 6 + i, us[k + i] if i < 2 + k % 3 else 0xFF)
			print("g %d alive %d" % [g, Flight.group_alive(tw, g)])
		ev = load("res://core/flight.gd").area_screen_pc98(tw, st, 1, b.adv_tactics_ds[0x143])
	var a = b._area(args.size() > 2 and args[2] == "height")
	a.waits = false
	await a.play(ev)
	var errs := 0
	for e in ev:
		if str(e[0]) == "undefined":
			errs += 1
	print("events %d, undefined %d" % [ev.size(), errs])
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	print("saved %s" % args[0])
	quit(0)

extends SceneTree
## Advanced part 3: the melee window (TACTICS3 ovseg 8 0x0 / 0x24; Melee.melee's ui drawn by
## battle.melee_ui) over a started battle, saved as a picture before it closes: one of the
## player's units fights the spotted computer unit next to it.
## godot --path engine/godot -s tests/adv_melee_shot.gd -- melee.png [ja|en|fr]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	if args.size() > 1:
		root.get_node("GameData").language = args[1]
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_melee_shot: no import")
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
		print("adv_melee_shot: no start")
		quit(1)
		return
	b.w = tw
	b.mission_index = b.adv_tactics_ds[0x143] - 1
	b.names = {"crew": [], "machine": []}
	b._sortie_close()
	if b.plan_view:                  # (as _adv_battle_scene: BRIEFn's screens go)
		b.plan_view.queue_free()
		b.plan_view = null
	if b.plan_panel:
		b.plan_panel.queue_free()
		b.plan_panel = null
	b._scene_setup(false)
	b._fade_now(100)
	b.panel_refresh()
	b.view_w = tw
	var t := -1
	for u in range(40, 254):
		if tw.ub(u, 0xD) and tw.sb(u, 9) > 4 and tw.sb(u, 9) < 66 and tw.sb(u, 10) > 4 and tw.sb(u, 10) < 66:
			t = u
			break
	if t == -1:
		print("adv_melee_shot: no computer unit")
		quit(1)
		return
	tw.units[t * Pd2World.UNIT] = tw.ub(t, 0) | 0x10
	var tp := tw.pos(t)
	var placed := []
	for u in 40:
		if placed.size() == 3:
			break
		if tw.sb(u, 0x36) != 0 or tw.ub(u, 0xC) == 0xFF:
			continue
		var x := tp.x - 2 + placed.size() * 2
		var y := tp.y + 2
		tw.units[u * Pd2World.UNIT + 9] = x
		tw.units[u * Pd2World.UNIT + 10] = y
		tw.units[u * Pd2World.UNIT + 0] = (tw.ub(u, 0) | 0x0C | (0x20 if placed.size() == 1 else 0)) & 0xBE
		tw.units[u * Pd2World.UNIT + 4] = (placed.size() * 2) << 6
		tw.units[u * Pd2World.UNIT + 0xD] = [100, 60, 30][placed.size()]
		tw.units[u * Pd2World.UNIT + 0xE] = 20
		tw.O[x + 72 * y] = u + 1
		placed.append(u)
	b.scroll_to_hex(tp.x, tp.y)
	b._adv_redraw()
	for i in 10:
		await process_frame
	var a: int = placed[0]
	var log := []
	var ui := func(e: Array) -> void:
		log.append(e)
		if str(e[0]) != "close":
			b.melee_ui(e, a, t)
	var res := Melee.melee(tw, b.adv_tactics_rng, a, t, 0, false, func(_u, _k): return 1, ui)
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	print("saved %s (a %d, t %d, result %d, events %d)" % [args[0], a, t, res, log.size()])
	quit(0)

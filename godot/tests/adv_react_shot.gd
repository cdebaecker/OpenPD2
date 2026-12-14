extends SceneTree
## Advanced part 3: the player's reaction windows over a started battle, saved as pictures:
## the reactors' menu (ovseg 0 0x145A) for three DoLLs at a computer unit, then the weapon
## picker (ovseg 6 0x0) of the first in mode 5 at its distance.
## godot --path engine/godot -s tests/adv_react_shot.gd -- menu.png picker.png [ja|en|fr]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	if args.size() > 2:
		root.get_node("GameData").language = args[2]
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_react_shot: no import")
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
		print("adv_react_shot: no start")
		quit(1)
		return
	# the scene as _adv_battle_scene draws it, its loop not started
	b.w = tw
	b.mission_index = b.adv_tactics_ds[0x143] - 1
	b.names = {"crew": [], "machine": []}
	b._sortie_close()
	b._scene_setup(false)
	b._fade_now(100)
	b.panel_refresh()
	b.view_w = tw
	# a computer unit on the map, three of the player's units 0-39 put near it
	var t := -1
	for u in range(40, 254):
		if tw.ub(u, 0xD) and tw.sb(u, 9) > 4 and tw.sb(u, 9) < 66 and tw.sb(u, 10) > 4 and tw.sb(u, 10) < 66:
			t = u
			break
	var placed := []
	if t != -1:
		var tp := tw.pos(t)
		for u in 40:
			if placed.size() == 3:
				break
			if tw.sb(u, 0x36) != 0 or tw.ub(u, 0xC) == 0xFF:
				continue
			var x := tp.x - 2 + placed.size() * 2
			var y := tp.y + 2
			tw.units[u * Pd2World.UNIT + 9] = x
			tw.units[u * Pd2World.UNIT + 10] = y
			tw.units[u * Pd2World.UNIT + 0] = (tw.ub(u, 0) | 0x0C) & 0xBE
			tw.units[u * Pd2World.UNIT + 0xD] = maxi(tw.ub(u, 0xD), 50)
			tw.units[u * Pd2World.UNIT + 0xE] = 20
			tw.O[x + 72 * y] = u + 1
			placed.append(u)
	if placed.is_empty():
		print("adv_react_shot: no units")
		quit(1)
		return
	b.cursor_override = Vector2(260, 220)
	var tp := tw.pos(t)
	b.scroll_to_hex(tp.x, tp.y)
	b._adv_redraw()
	for i in 5:
		await process_frame
	b._adv_open_reaction_menu(placed, t)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	print("saved %s (t %d, units %s)" % [args[0], t, placed])
	b.react_sem.post()          # (the menu's answer goes nowhere: no worker waits)
	for c in b._win_root().find_children("*", "", true, false):
		if c.has_method("answer") and c.get("role") == "reaction":
			b._close_window(c)
	await process_frame
	var bp := tw.pos(placed[0])
	b._open_weapon(placed[0], 10 if tw.unit_class(t) >= 2 else 5, Pd2World.hexdist(bp.x, bp.y, tp.x, tp.y), func(_v): pass)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[1])
	print("saved %s (choices %s)" % [args[1], Action.weapon_choices(tw, placed[0], 5, Pd2World.hexdist(bp.x, bp.y, tp.x, tp.y))])
	quit(0)

extends SceneTree
## Advanced part 3: the fire command's target list (ovseg 6 0x138F; battle.adv_target_labels in
## 5AC:A61's window at (0x1B8, 0x14)) over a started battle, every computer unit spotted.
## godot --path engine/godot -s tests/adv_target_shot.gd -- targets.png [ja|en|fr]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	if args.size() > 1:
		root.get_node("GameData").language = args[1]
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_target_shot: no import")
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
		print("adv_target_shot: no start")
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
	var ents := []
	for u in range(40, 254):
		if tw.ub(u, 0xD) and tw.sb(u, 0x36) >= 3:
			tw.units[u * Pd2World.UNIT] = tw.ub(u, 0) | 0x10
			ents.append([tw.sb(u, 9), tw.sb(u, 10), u])
	b._open_select(0x1B8, 0x14, b.adv_target_labels(ents), 0x12)
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	print("saved %s" % args[0])
	quit(0)

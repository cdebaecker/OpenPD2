extends SceneTree
## Advanced part 3: the unit command session's menu (ovseg 1 0x38B's 5AC:A61, 13 columns at
## (Turn.session_menu_x_pc98(mouse x), 0x60)) with mission 1's entry 11 (variant 0, 8 AP);
## mission 3's entry printed. godot --path engine/godot -s tests/adv_session_shot.gd --
## menu.png [ja|en|fr] [mouse x]

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	if args.size() > 1:
		root.get_node("GameData").language = args[1]
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_session_shot: no import")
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
		print("adv_session_shot: no start")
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
	var mx := int(args[2]) if args.size() > 2 else 0x260
	var x: int = load("res://core/turn.gd").session_menu_x_pc98(mx)
	var labels: Array = b.menu_labels("pd2", 0, true)
	labels.append(b.adv_mission_entry(1, [1, 0, 8]))
	tw.adv_label = "15"
	print("x %d; mission 3: %s; mission 1 disarm: %s" % [x, b.adv_mission_entry(3, 1), b.adv_mission_entry(1, [1, 1, 10])])
	b._open_select(x, 0x60, labels, 13, "command")
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	print("saved %s" % args[0])
	quit(0)

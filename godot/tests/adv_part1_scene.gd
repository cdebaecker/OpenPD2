extends SceneTree
## Advanced part 1's scripts (AdvPart1) in the battle scene, through its windows' hooks
## (battle.AdvMissionHooks; auto_react: nothing waits): 1-1 begun with its opening on mission
## 2's map, the menu's texts, a hangar's machine taken, a hangar blown up (its hexes drawn from
## the tile sheet), the report, the change to the mission's own map, the end's code.
## Prints what was said; fails on a fault or a state that is not the script's.
## godot [--headless] --path engine/godot -s tests/adv_part1_scene.gd [-- folder for pictures]

var ok := true
var b


func want(c: bool, t: String) -> void:
	print("  %s %s" % ["ok " if c else "BAD", t])
	ok = ok and c


func picture(n: String, h: Vector2i) -> void:
	var a := OS.get_cmdline_user_args()
	if a.is_empty():
		return
	b.set_view_origin(maxi(1, h.x - 6), maxi(1, h.y - 5))
	b._adv_redraw()
	await create_timer(1.0).timeout       # (the briefing's fade)
	b._fade_now(100)
	for i in 4:
		await process_frame
	b.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [a[0], n])


func _init() -> void:
	await process_frame
	var gd = root.get_node("GameData")
	gd.language = "en"
	var bw: Pd2World = gd.adv_brief3_world(1, 1)
	if bw == null:
		print("adv_part1_scene: no import")
		quit(1)
		return
	ProbeSortie.landed(bw)
	bw.ds[0x4E] &= 0xFE                   # (the script's own start, not flown yet)
	AdvPart1.setG(bw, 0, 5, 2)            # (group 0 of units 8 and 9 sent out as type 7)
	for i in 16:
		AdvPart1.setG(bw, 0, 6 + i, 8 + i if i < 2 else 0xFF)
	AdvPart1.setG(bw, 0, 0x21, 0x70)
	b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv1"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	var lines := []
	b.log_hook = func(t): lines.append(t)
	b.adv_loop = false
	b._adv_to_tactics(0)
	var tw: Pd2World = b.adv_tactics_w
	b.auto_react = true
	b.w = tw
	b.names = {"crew": gd.tables("adv1").crew_names, "machine": gd.tables("adv1").machine_names}
	b._sortie_close()                     # (as _adv_battle_scene)
	for v in [b.plan_view, b.plan_panel]:
		if v:
			v.queue_free()
	b.plan_view = null
	b.plan_panel = null
	b._scene_setup(false)
	b.view_w = null
	await process_frame
	var m0: Dictionary = gd.mission("adv1", 0)
	var m1: Dictionary = gd.mission("adv1", 1)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_battle_end == -1 and tw.adv_part == 1 and b.adv_tactics_hooks.m == 1, "the battle begun, end %d, script %d, part %d, mission %d" % [b.adv_battle_end, b.adv_tactics_hooks.m, tw.adv_part, b.adv_tactics_ds[0x143]])
	want(AdvPart1.p1m1_opening(tw) and tw.T == m1.M.slice(0, 72 * 72), "the opening on mission 2's map")
	want(tw.records.slice(31 * 31 + 4, 31 * 31 + 7) == PackedByteArray([8, 8, 3]), "machine 31's record")
	want(gd.tables("adv1").machine_names[31] == gd.tables("adv1").machine_names[21] and gd.tables("adv1").machine_names[21] != "",
			"machine 31 named %s" % gd.tables("adv1").machine_names[31])
	var u := 0
	var site: Vector2i = AdvPart1.P1M1_SITES[0]
	AdvPart1.put(tw, u, site.x, site.y)
	Mission.rebuild_occupancy(tw)
	await picture("hangar", site)
	var i := site.x + 72 * site.y
	for t in [0xC9, 0xE6]:
		var was := tw.T[i]
		tw.T[i] = t
		var r: Variant = AdvScripts.run(tw, rng, 1, "menu", hk, u)
		var l: String = b.adv_mission_entry(1, r)
		want(r is Array and l.length() == 13 and l.contains(str(r[2])), "the menu's '%s'" % l)
		tw.T[i] = was
	var site2: Vector2i = AdvPart1.P1M1_SITES[1]
	AdvPart1.put(tw, u, site2.x, site2.y)
	want(AdvScripts.run(tw, rng, 1, "place", hk, u) == 5, "a charge's place at the second hangar")
	tw.bombs[3] = 5
	AdvScripts.run(tw, rng, 1, "blast", hk, 0)
	want(tw.T[site2.x + 72 * site2.y] == 0xE6 and b.map_T[site2.x + 72 * site2.y] != 0xE6 and b.tile_sheet != null, "the hangar's ruin")
	await picture("ruin", site2)
	want(AdvScripts.run(tw, rng, 1, "place", hk, u) == -1, "no second charge there")
	AdvPart1.put(tw, u, 0x14, 0x1E)
	tw.setb(u, 0xE, 40)
	want(b.adv_mission_entry(1, AdvScripts.run(tw, rng, 1, "menu", hk, u)).length() == 13, "the report's entry")
	hk.talk(0xD, 0xA)
	hk.text(0xAB, 0xA, [["sign", 0], ["sign", 2]])
	hk.text(0xE9, 0xA, [["round", 13]])
	hk.text(0xE9, 0xA, [["launcher", 3]])
	hk.radar_hit(6, 5)
	hk.wait()
	tw.ds[0x50] |= 1                          # (the report made: the main map at the next turn)
	AdvScripts.run(tw, rng, 1, "turn", hk, 0)
	await process_frame
	want(tw.fault == "" and tw.T == m0.M.slice(0, 72 * 72) and not AdvPart1.p1m1_opening(tw), "the mission's own map, fault '%s'" % tw.fault)
	await picture("main", Vector2i(0x22, 0x1E))
	for s in [1, 0]:
		AdvScripts.run(tw, rng, 1, "turn", hk, s)
	want(tw.fault == "", "the turn's two stages")
	AdvScripts.run(tw, rng, 1, "over", hk)
	want(tw.ds8(0x50ADF2) in [0x80, 0x82, 0x83], "the end's code 0x%X" % tw.ds8(0x50ADF2))
	print("adv_part1_scene: said %s" % [lines])
	print("adv_part1_scene ", "ok" if ok and tw.fault == "" else "FAILED")
	quit(0 if ok else 1)

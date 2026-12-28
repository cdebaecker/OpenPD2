extends SceneTree
## Advanced part 2's scripts (AdvPart2) in the battle scene, through its windows' hooks
## (battle.AdvMissionHooks; auto_react: nothing waits): 2-1's start (the trailers set down, the
## ship on its way by the turn), a trailer searched, a bridge charged and blown up, the alarm,
## the unit that leaves by the west edge, the ends. Prints what was said; fails on a fault.
## godot [--headless] --path engine/godot -s tests/adv_part2_scene.gd [-- folder for pictures]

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


var lines := []


## the mission begun in the battle scene; its world (null: no import)
func begin(gd, mission: int) -> Pd2World:
	var bw: Pd2World = gd.adv_brief3_world(2, mission)
	if bw == null:
		print("adv_part2_scene: no import")
		return null
	ProbeSortie.landed(bw)
	bw.ds[0x4E] |= 1                      # (the approach flown: start() plays the script's own)
	AdvPart1.setG(bw, 0, 5, 2)            # (group 0 of units 8 and 9 sent out as type 7)
	for i in 16:
		AdvPart1.setG(bw, 0, 6 + i, 8 + i if i < 2 else 0xFF)
	AdvPart1.setG(bw, 0, 0x21, 0x70)
	b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv2"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	lines.clear()
	b.log_hook = func(t): lines.append(t)
	b.adv_loop = false
	b._adv_to_tactics(0)
	var tw: Pd2World = b.adv_tactics_w
	b.auto_react = true
	b.w = tw
	b.mission_index = mission - 1
	b.names = {"crew": gd.tables("adv2").crew_names, "machine": gd.tables("adv2").machine_names}
	b._sortie_close()                     # (as _adv_battle_scene)
	for v in [b.plan_view, b.plan_panel]:
		if v:
			v.queue_free()
	b.plan_view = null
	b.plan_panel = null
	b._scene_setup(false)
	b.view_w = null
	await process_frame
	return tw


func _init() -> void:
	await process_frame
	var gd = root.get_node("GameData")
	gd.language = "en"
	var tw := await begin(gd, 1)
	if tw == null:
		quit(1)
		return
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_tactics_hooks.m == 1 and tw.adv_part == 2, "part %d, mission script %d" % [tw.adv_part, b.adv_tactics_hooks.m])
	await start(tw, hk, rng)
	await search(tw, hk, rng)
	await bridge(tw, hk, rng)
	await leave(tw, hk, rng)
	for t in lines:
		if t.contains("%d") or t.contains("%s"):
			want(false, "a text's argument left out: " + t)
	print("adv_part2_scene: said %s" % ["\n    ".join(lines)])
	print("adv_part2_scene ", "ok" if ok and tw.fault == "" else "FAILED")
	quit(0 if ok else 1)


## the first call, two turns on and five turns on: the trailers' places, the ship's
func start(tw: Pd2World, hk, rng: Pd2Random) -> void:
	var m := tw.duplicate_world()
	for t in [2, 5]:
		var x: Pd2World = tw if t == 2 else m
		var h = hk if t == 2 else load("res://ui/battle.gd").AdvMissionHooks.new(m)
		AdvPart1.setG(x, 0, 0x21, 0x70)      # (group 0 landed: the approach is over at once)
		AdvPart1.setG(x, 0, 2, 0x21)
		for k in [8, 9]:
			x.setb(k, 0, (x.ub(k, 0) | 0xC) & 0xFE)
			x.setb(k, 0xD, 100)
			x.setb(k, 0x36, 0)
		x.ds[0x4E] &= 0xFE
		x.mission_turn = t
		AdvScripts.run(x, rng, 1, "turn", h, 2)
		var p := AdvPart2.xy(x, AdvPart2.P2M1_PLACES + 0x60 * (x.mission_turn - 1), 0)
		want(x.fault == "" and x.ds[0x4E] & 1 == 1 and AdvPart1.pos(x, 40) == p, "turn %d: the first trailer at %s, fault '%s'" % [x.mission_turn, AdvPart1.pos(x, 40), x.fault])
	want(AdvPart1.pos(tw, 0x43) != AdvPart1.pos(m, 0x43), "the ship at %s, later at %s" % [AdvPart1.pos(tw, 0x43), AdvPart1.pos(m, 0x43)])
	Mission.rebuild_occupancy(tw)
	await picture("start", AdvPart1.pos(tw, 40))


func search(tw: Pd2World, hk, rng: Pd2Random) -> void:
	var l: String = b.adv_mission_entry(1, AdvScripts.run(tw, rng, 1, "menu", hk, 0))
	want(l.length() == 13, "the menu's '%s'" % l)
	for k in 40:
		if k != 0:
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	tw.setb(0, 0, 0xC)
	tw.setb(0, 0xD, 100)
	tw.setb(0, 0x36, 0)
	AdvPart1.put(tw, 0, 30, 30)
	Mission.rebuild_occupancy(tw)
	tw.setb(0, 0xE, 19)
	AdvScripts.run(tw, rng, 1, "command", hk, 0)
	want(tw.ub(0, 0xE) == 19, "no 20 AP: nothing")
	tw.setb(0, 0xE, 50)
	AdvPart1.put(tw, 45, 31, 30)
	Mission.rebuild_occupancy(tw)
	b.scripted = [true]
	AdvScripts.run(tw, rng, 1, "command", hk, 0)
	want(tw.ub(0, 0xE) == 30 and AdvPart2.five(tw, 0x80) == 1, "a trailer searched, %d AP left" % tw.ub(0, 0xE))
	AdvScripts.run(tw, rng, 1, "command", hk, 0)
	want(tw.ub(0, 0xE) == 30, "the same one: already searched")
	AdvPart1.put(tw, 46, 29, 30)
	Mission.rebuild_occupancy(tw)
	b.scripted = [Vector2i(29, 30), true]
	AdvScripts.run(tw, rng, 1, "command", hk, 0)
	want(tw.ub(0, 0xE) == 10 and AdvPart2.five(tw, 0x80) == 2, "of two, the one clicked")
	b.scripted = []


func bridge(tw: Pd2World, hk, rng: Pd2Random) -> void:
	var site := AdvPart2.xy(tw, AdvPart2.P2M1_SITES, 1)
	AdvPart1.put(tw, 0, site.x, site.y)
	Mission.rebuild_occupancy(tw)
	b.scripted = [true]
	want(AdvScripts.run(tw, rng, 1, "place", hk, 0) == 2, "a charge's place on the first bridge")
	b.scripted = []
	tw.bombs[0] = site.x
	tw.bombs[3] = 2
	AdvPart1.put(tw, 0, 40, 40)
	Mission.rebuild_occupancy(tw)
	var before := tw.T.duplicate()
	await picture("bridge", site)
	AdvScripts.run(tw, rng, 1, "blast", hk, 0)
	want(tw.T != before and tw.ds8(0x50AD70) & 0x40 != 0 and tw.bombs[0] == 0xFF, "the bridge gone, the alarm given")
	await process_frame
	var differ := range(72 * 72).filter(func(i: int) -> bool: return b.map_T[i] != tw.T[i])
	want(differ.size() == 8 and b.tile_sheet != null, "%d hexes drawn over the map's picture" % differ.size())
	await picture("bridge_gone", site)
	AdvScripts.run(tw, rng, 1, "redo", hk)
	want(tw.fault == "", "the redo, fault '%s'" % tw.fault)


func leave(tw: Pd2World, hk, rng: Pd2Random) -> void:
	for s in [0, 1, 0]:
		AdvScripts.run(tw, rng, 1, "turn", hk, s)
	want(tw.fault == "" and tw.ds[0xF2] == 0, "the turn's two stages, fault '%s'" % tw.fault)
	for k in range(40, 50):
		tw.setb(k, 0, 0xD)
		tw.setb(k, 0xD, 0)
	for k in 254:                           # (nobody else of the player's on the map)
		if tw.sb(k, 0x36) < 3 and k:
			tw.setb(k, 9, 0xFF)
	AdvPart1.put(tw, 0, 1, 30)
	Mission.rebuild_occupancy(tw)
	b.scripted = [true]
	AdvScripts.run(tw, rng, 1, "turn", hk, 1)
	b.scripted = []
	want(tw.ub(0, 9) == 0xFF and tw.ds8(0x50AD8A) & 0x40 != 0, "the unit away by the west edge")
	want(tw.ds[0xF2] == 0x80, "ten destroyed, one away: the end's code 0x%X" % tw.ds[0xF2])
	AdvScripts.run(tw, rng, 1, "over", hk)
	want(tw.ds[0xF2] == 0x82 and tw.fault == "", "the squad lost: 0x%X" % tw.ds[0xF2])

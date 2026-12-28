extends SceneTree
## Advanced part 2's scripts (AdvPart2) in the battle scene, through its windows' hooks
## (battle.AdvMissionHooks; auto_react: nothing waits): 2-1's start (the trailers set down, the
## ship on its way by the turn), a trailer searched, a bridge charged and blown up, the alarm,
## the unit that leaves by the west edge, the ends; 2-2's charges laid by the hour, one defused,
## the flood's step, a dam blown up, the enemy worn down; 2-3's stores searched, charged and blown
## up, a truck's arrival, the machines taken, the ends; 2-4's rooms and valves closed, its sites blown up,
## a machine taken on board, the state troops, the ends; 2-5's launch,
## a trailer inspected, the X4+ let out, both bridges blown up, the ends; 2-6's buildings
## searched and blown up, a sector's mines and smoke, the way down; REPORT2 straight on to 2-7, its
## switches, bulkheads, water, lifts and targets. Prints what was said; fails on a fault.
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
	return await shown(gd, mission)


## the scene b's battle shown without its turn loop (as _adv_battle_scene)
func shown(gd, mission: int) -> Pd2World:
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
	said(tw)
	b.queue_free()
	await process_frame
	tw = await begin(gd, 2)
	await dams(tw, load("res://ui/battle.gd").AdvMissionHooks.new(tw, b), b.adv_tactics_rng)
	said(tw)
	b.queue_free()
	await process_frame
	tw = await begin(gd, 3)
	await stores(tw, load("res://ui/battle.gd").AdvMissionHooks.new(tw, b), b.adv_tactics_rng)
	said(tw)
	b.queue_free()
	await process_frame
	tw = await begin(gd, 4)
	await plant(tw, load("res://ui/battle.gd").AdvMissionHooks.new(tw, b), b.adv_tactics_rng)
	said(tw)
	b.queue_free()
	await process_frame
	tw = await begin(gd, 5)
	await trailers(tw, load("res://ui/battle.gd").AdvMissionHooks.new(tw, b), b.adv_tactics_rng)
	said(tw)
	b.queue_free()
	await process_frame
	tw = await begin(gd, 6)
	await town(tw, load("res://ui/battle.gd").AdvMissionHooks.new(tw, b), b.adv_tactics_rng)
	said(tw)
	tw = await down(gd)
	if tw != null:
		await deep(tw, load("res://ui/battle.gd").AdvMissionHooks.new(tw, b), b.adv_tactics_rng)
		said(tw)
		await played()
	print("adv_part2_scene ", "ok" if ok else "FAILED")
	quit(0 if ok else 1)


func said(tw: Pd2World) -> void:
	for t in lines:
		if t.contains("%d") or t.contains("%s"):
			want(false, "a text's argument left out: " + t)
	print("adv_part2_scene: said %s" % ["\n    ".join(lines)])
	want(tw.fault == "", "no fault '%s'" % tw.fault)


func dams(tw: Pd2World, hk, rng: Pd2Random) -> void:
	want(b.adv_tactics_hooks.m == 2, "mission script %d" % b.adv_tactics_hooks.m)
	for k in 254:                           # (nobody but the player's unit 0 in the way)
		AdvPart1.put(tw, k, 0xFF, 0xFF)
	AdvPart1.setG(tw, 0, 3, 0)              # (landed: its carrier group is empty here)
	AdvPart1.setG(tw, 0, 2, 0x21)
	for k in [0, 8, 9]:
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		tw.setb(k, 0x36, 0)
	for i in 12:
		tw.ds[0x51 + 2 * i] = 0
	tw.ds[0x86] = 0
	tw.ds[0x4E] &= 0xFE
	tw.mission_turn = 1
	tw.start_time = 0x30 + 6                # (0x37: seven o'clock, the flood's first step)
	AdvScripts.run(tw, rng, 2, "turn", hk, 2)
	var laid := range(10).filter(func(i: int) -> bool: return AdvPart2.low(tw, 0x51 + 2 * i) == 1)
	want(tw.ds[0x4E] & 1 == 1 and laid.size() == 10 and AdvPart2.five(tw, 0x86) == 1, "the start: %d charges, step %d" % [laid.size(), AdvPart2.five(tw, 0x86)])
	var l: String = b.adv_mission_entry(2, AdvScripts.run(tw, rng, 2, "menu", hk, 0))
	want(l.contains("10AP"), "the menu's '%s'" % l)
	var site := AdvPart2.xy(tw, AdvPart2.P2M2_SITES, 0)
	AdvPart1.put(tw, 0, site.x, site.y)
	Mission.rebuild_occupancy(tw)
	tw.setb(0, 0xE, 50)
	b.scripted = [0]
	AdvScripts.run(tw, rng, 2, "command", hk, 0)
	b.scripted = []
	want(tw.ub(0, 0xE) == 30 and AdvPart2.low(tw, 0x51) == 0 and tw.bombs[4] == 0xFF, "the first charge defused, %d AP left" % tw.ub(0, 0xE))
	AdvPart1.put(tw, 0, 40, 40)
	AdvPart1.put(tw, 40, site.x, site.y)
	tw.setb(40, 0, 0xC)
	Mission.rebuild_occupancy(tw)
	for i in 4:
		AdvScripts.run(tw, rng, 2, "turn", hk, 0)
	want(AdvPart2.five(tw, 0x86) == 2 and AdvPart2.low(tw, 0x51) == 1 and tw.bombs[3] == 1, "a charge laid again, the flood's step %d" % AdvPart2.five(tw, 0x86))
	await picture("dam", site)
	var before := tw.T.duplicate()
	AdvScripts.run(tw, rng, 2, "blast", hk, 0)
	await picture("dam_gone", site)
	want(tw.T != before and range(5).all(func(i: int) -> bool: return AdvPart2.low(tw, 0x51 + 2 * i) == 2) and AdvPart2.low(tw, 0x87) == 2, "the west dam gone")
	AdvScripts.run(tw, rng, 2, "redo", hk)
	for k in range(40, 98):
		tw.setb(k, 0, 0xD)
		tw.setb(k, 0xD, 0)
	AdvPart1.setG(tw, 0, 0x21, 0x70)
	AdvScripts.run(tw, rng, 2, "turn", hk, 1)
	want(tw.ds[0xF2] == 0x83, "the enemy worn down: the end's code 0x%X" % tw.ds[0xF2])
	AdvScripts.run(tw, rng, 2, "over", hk)
	want(tw.ds[0xF2] == 0x82, "the squad lost: 0x%X" % tw.ds[0xF2])


func stores(tw: Pd2World, hk, rng: Pd2Random) -> void:
	want(b.adv_tactics_hooks.m == 3, "mission script %d" % b.adv_tactics_hooks.m)
	for k in range(0, 254):                 # (the stores' machines and the trucks stay)
		if k < 40:
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	AdvPart1.setG(tw, 0, 3, 0)              # (landed: its carrier group is empty here)
	AdvPart1.setG(tw, 0, 2, 0x21)
	AdvPart1.setG(tw, 0, 0x21, 0x70)
	for k in [0, 8, 9]:
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		tw.setb(k, 0x36, 0)
	tw.ds[0x4E] &= 0xFE
	AdvScripts.run(tw, rng, 3, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1 and tw.ds[0xF2] == 0, "the start")
	var l: String = b.adv_mission_entry(3, AdvScripts.run(tw, rng, 3, "menu", hk, 0))
	want(l.contains("20AP"), "the menu's '%s'" % l)
	var site := AdvPart2.xy(tw, AdvPart2.P2M3_SITES, 1)
	AdvPart1.put(tw, 0, site.x, site.y)
	Mission.rebuild_occupancy(tw)
	tw.setb(0, 0xE, 50)
	AdvScripts.run(tw, rng, 3, "command", hk, 0)
	want(tw.ub(0, 0xE) == 30, "a store searched: %s" % [lines.slice(-2)])
	b.scripted = [0]
	want(AdvScripts.run(tw, rng, 3, "place", hk, 0) == 2, "a charge's place in it")
	b.scripted = []
	AdvPart1.put(tw, 0, 20, 20)
	Mission.rebuild_occupancy(tw)
	await picture("store", site)
	tw.bombs[0] = site.x
	tw.bombs[1] = site.y
	tw.bombs[3] = 2
	var before := tw.T.duplicate()
	AdvScripts.run(tw, rng, 3, "blast", hk, 0)
	await picture("store_gone", site)
	want(tw.T != before and AdvPart2.low(tw, 0x53) == 2, "the store gone")
	AdvScripts.run(tw, rng, 3, "redo", hk)
	site = AdvPart2.xy(tw, AdvPart2.P2M3_SITES, 0)
	var crews := Flight.group_alive(tw, 0x17)
	AdvPart1.put(tw, 0xBD, site.x, site.y)
	AdvPart1.put(tw, 40, 0x45, 5)
	for k in [0xBD, 40]:
		tw.setb(k, 0, 0xC)
	Mission.rebuild_occupancy(tw)
	AdvScripts.run(tw, rng, 3, "turn", hk, 0)
	want(crews > 0 and tw.ub(0xBD, 0) & 1 == 1, "a truck given up at the first store, %d machines there" % crews)
	want(AdvPart2.p2m3_taken(tw) == 1 and tw.ub(40, 9) == 0xFF and tw.ds[0xF2] == 0, "a machine taken away")
	AdvScripts.run(tw, rng, 3, "turn", hk, 1)
	for k in range(40, 219):
		tw.setb(k, 0, 0xD)
		tw.setb(k, 0xD, 0)
	AdvScripts.run(tw, rng, 3, "turn", hk, 0)
	want(tw.ds[0xF2] == 0x83, "nothing of the enemy's left: 0x%X" % tw.ds[0xF2])
	AdvPart1.setG(tw, 60, 0x16, 10)
	AdvPart1.setG(tw, 60, 0x17, 6)
	tw.setb(50, 0, 0xC)
	tw.setb(50, 0xD, 100)
	AdvPart1.put(tw, 50, 30, 30)
	AdvPart1.setG(tw, 0x17, 6, 50)
	Mission.rebuild_occupancy(tw)
	tw.ds[0xF2] = 0
	AdvScripts.run(tw, rng, 3, "turn", hk, 0)
	want(tw.ds[0xF2] == 0x83, "the relief there: 0x%X" % tw.ds[0xF2])
	AdvScripts.run(tw, rng, 3, "over", hk)
	want(tw.ds[0xF2] == 0x82, "the squad lost: 0x%X" % tw.ds[0xF2])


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


## 2-4: the start, a room's and a valve's work, a tank shut, a valve blown up, on board, the troops, the ends
func plant(tw: Pd2World, hk, rng: Pd2Random) -> void:
	want(b.adv_tactics_hooks.m == 4, "2-4 begun, script %d" % b.adv_tactics_hooks.m)
	tw.ds[0x4E] &= 0xFE
	AdvScripts.run(tw, rng, 4, "turn", hk, 2)
	var shut := range(20, 31).filter(func(s: int) -> bool: return AdvPart2.low(tw, 0x4F + 2 * s) != 0)
	want(tw.ds[0x4E] & 1 == 1 and shut.size() < 6 and tw.fault == "", "the start, %d closed already, fault '%s'" % [shut.size(), tw.fault])
	for s in range(20, 31):
		AdvPart2.set_low(tw, 0x4F + 2 * s, 0)
	for k in 254:
		if tw.sb(k, 0x36) < 3:
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	tw.setb(0, 0, 0xC)
	tw.setb(0, 0xD, 100)
	tw.setb(0, 0x36, 0)
	tw.setb(0, 0x34, 0xFF)
	var site := AdvPart2.xy(tw, AdvPart2.P2M4_SITES, 0)
	AdvPart1.put(tw, 0, site.x, site.y)
	Mission.rebuild_occupancy(tw)
	var l: String = b.adv_mission_entry(4, AdvScripts.run(tw, rng, 4, "menu", hk, 0))
	want(l == "Work", "the menu's '%s'" % l)
	tw.setb(0, 0xE, 40)
	b.scripted = [0]
	AdvScripts.run(tw, rng, 4, "command", hk, 0)
	want(tw.ub(0, 0xE) == 10 and AdvPart2.low(tw, 0x79) == 1, "a room's valves closed: %s" % [lines.slice(-2)])
	AdvPart2.set_low(tw, 0x7B, 1)
	AdvPart2.set_low(tw, 0x87, 9)
	site = AdvPart2.xy(tw, AdvPart2.P2M4_SITES, 7)
	AdvPart1.put(tw, 0, site.x, site.y)
	Mission.rebuild_occupancy(tw)
	tw.setb(0, 0xE, 40)
	var before := tw.T.duplicate()
	hk.refresh()
	await picture("valve", site)
	b.scripted = [0]
	AdvScripts.run(tw, rng, 4, "command", hk, 0)
	want(tw.ub(0, 0xE) == 20 and AdvPart2.low(tw, 0x87) == 10 and tw.T != before, "the valve's last tenth, the tank shut: %s" % [lines.slice(-2)])
	b.scripted = [0]
	want(AdvScripts.run(tw, rng, 4, "place", hk, 0) == 8, "a charge's place at the valve")
	b.scripted = []
	AdvPart1.put(tw, 0, 20, 20)
	Mission.rebuild_occupancy(tw)
	tw.bombs[3] = 8
	AdvScripts.run(tw, rng, 4, "blast", hk, 0)
	var smoke := range(72 * 72).filter(func(i: int) -> bool: return tw.F[i] & 1 != 0).size()
	want(AdvPart2.low(tw, 0x5F) == 2 and smoke > 0 and tw.fault == "", "the valve gone, %d hexes in smoke, fault '%s'" % [smoke, tw.fault])
	hk.refresh()
	await picture("valve_gone", site)
	AdvScripts.run(tw, rng, 4, "redo", hk)
	AdvPart1.put(tw, 30, 21, 20)              # (a helicopter beside it)
	tw.setb(30, 0, 0xC)
	tw.setb(30, 0xD, 100)
	tw.setb(30, 0x36, 1)
	tw.setb(30, 0xC, 7)
	Mission.rebuild_occupancy(tw)
	l = b.adv_mission_entry(4, AdvScripts.run(tw, rng, 4, "menu", hk, 0))
	want(l.begins_with("Board"), "the menu's '%s'" % l)
	b.scripted = [true]
	want(AdvScripts.run(tw, rng, 4, "command", hk, 0) == -1 and tw.ub(0, 0x34) == 30 and tw.ub(0, 9) == 0xFF, "on board")
	b.scripted = []
	for s in range(21, 31):
		AdvPart2.set_low(tw, 0x4F + 2 * s, 1 if s < 28 else 10)
	tw.mission_turn = 0x18
	for t in AdvPart2.P2M4_TROOPS:
		AdvPart1.setG(tw, t[0], 0x16, 3)
	AdvPart1.setG(tw, 0x1B, 0x16, tw.ds8(0x50AD95))
	AdvPart1.setG(tw, 0x1B, 0x17, tw.ds8(0x50AD97))
	tw.ds[0xF2] = 0
	AdvPart1.setG(tw, 0, 6, 1)                 # (the squad's one in play)
	tw.setb(1, 0, 0xC)
	tw.setb(1, 0xD, 100)
	tw.setb(1, 0x36, 0)
	AdvPart1.put(tw, 1, 22, 22)
	Mission.rebuild_occupancy(tw)
	var n := lines.size()
	AdvScripts.run(tw, rng, 4, "turn", hk, 0)
	want(tw.ds[0xF2] == 0 and lines.size() - n >= 4 and tw.fault == "", "the enemy's retreat told: %s, fault '%s'" % [lines.slice(n), tw.fault])
	var alone := tw.duplicate_world()
	AdvPart1.put(alone, 1, 0xFF, 0xFF)
	AdvPart1.put(alone, 30, 0xFF, 0xFF)
	AdvScripts.run(alone, rng, 4, "turn", load("res://ui/battle.gd").AdvMissionHooks.new(alone), 1)
	want(alone.ds[0xF2] == 0x83, "everything closed, away on board: 0x%X" % alone.ds[0xF2])
	for t in AdvPart2.P2M4_TROOPS:
		AdvPart1.setG(tw, t[0], 0x16, t[1])
		AdvPart1.setG(tw, t[0], 0x17, t[2])
	AdvPart1.setG(tw, 0, 0x16, 7)
	n = lines.size()
	AdvScripts.run(tw, rng, 4, "turn", hk, 0)
	want(tw.ds[0xF2] == 0x83 and lines[-1].contains("95"), "the state troops there: 0x%X, %s" % [tw.ds[0xF2], lines.slice(n)])
	AdvScripts.run(tw, rng, 4, "over", hk)
	want(tw.ds[0xF2] == 0x82 and tw.fault == "", "the squad lost: 0x%X" % tw.ds[0xF2])


## 2-5: the launch, a trailer inspected, its X4+ out, the bridges, the ends
func trailers(tw: Pd2World, hk, rng: Pd2Random) -> void:
	want(b.adv_tactics_hooks.m == 5, "2-5 begun, script %d" % b.adv_tactics_hooks.m)
	tw.ds[0x4E] &= 0xFE
	AdvPart1.setG(tw, 0, 0x16, 0xFF)
	AdvScripts.run(tw, rng, 5, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1 and AdvPart1.G(tw, 0, 0x16) == tw.ds8(0x50AD95) and tw.fault == "", "launched to the drop point, fault '%s'" % tw.fault)
	hk.radar_open()                           # (the launch's drawings on the area map)
	await process_frame
	b.radar_box(Rect2i(0x11C, 0x162, 8, 8))
	await b.radar_route(Vector2i(0x11C, 0x162), Vector2i(0x8D, 0xD3))
	await picture("launch", Vector2i(30, 30))
	hk.radar_close()
	for k in 254:
		if tw.sb(k, 0x36) < 3 or k >= 0x28 and k < 0x34 or k >= 0xB8 and k < 0xC0:
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	tw.setb(0, 0, 0xC)
	tw.setb(0, 0xD, 100)
	tw.setb(0, 0x36, 0)
	tw.setb(0, 0x34, 0xFF)
	AdvPart1.put(tw, 0, 30, 30)
	AdvPart1.put(tw, 0x30, 31, 30)
	tw.setb(0x30, 0, 0xC)
	Mission.rebuild_occupancy(tw)
	var l: String = b.adv_mission_entry(5, AdvScripts.run(tw, rng, 5, "menu", hk, 0))
	want(l == "Inspect  20AP", "the menu's '%s'" % l)
	tw.setb(0, 0xE, 50)
	b.scripted = [Vector2i(31, 30), 0]
	AdvScripts.run(tw, rng, 5, "command", hk, 0)
	want(tw.ub(0, 0xE) == 30 and AdvPart2.p2m5_seen(tw) == 1 and tw.ds8(0x50AD80) & 0x40 != 0, "a trailer inspected: %s" % [lines.slice(-7)])
	b.scripted = []
	hk.refresh()
	await picture("trailer", Vector2i(30, 30))
	AdvScripts.run(tw, rng, 5, "turn", hk, 1)
	var out := range(0xB8, 0xC0).filter(func(k: int) -> bool: return tw.ub(k, 9) != 0xFF)
	want(out.size() == 2 and AdvPart1.G(tw, 0x26, 2) & 0xF0 == 0xA0, "two X4+ let out, at %s" % [out.map(func(k): return AdvPart1.pos(tw, k))])
	AdvScripts.run(tw, rng, 5, "turn", hk, 0)
	want(tw.ub(0x30, 9) == 0xFF and tw.ds8(0x50AD7C) & 0x40 != 0 and tw.fault == "", "the trailer blown up by its crew, fault '%s'" % tw.fault)
	for b2 in 2:
		var site := AdvPart2.xy(tw, AdvPart2.P2M5_SITES, 3 * b2)
		for i in 2:
			site = AdvPart2.xy(tw, AdvPart2.P2M5_SITES, 3 * b2 + i)
			AdvPart1.put(tw, 0, site.x, site.y)
			Mission.rebuild_occupancy(tw)
			b.scripted = [0]
			want(AdvScripts.run(tw, rng, 5, "place", hk, 0) == 0x15 + 3 * b2 + i, "a charge on bridge %d" % (b2 + 1))
		AdvPart1.put(tw, 0, 30, 30)
		Mission.rebuild_occupancy(tw)
		var before := tw.T.duplicate()
		hk.refresh()
		await picture("span%d" % b2, site)
		b.scripted = [0]
		AdvScripts.run(tw, rng, 5, "turn", hk, 0)
		b.scripted = []
		hk.refresh()
		await picture("span%d_gone" % b2, site)
		want(tw.T != before and AdvPart2.low(tw, 0x51 + 6 * b2) == 2 and tw.fault == "", "bridge %d gone, fault '%s'" % [b2 + 1, tw.fault])
	AdvScripts.run(tw, rng, 5, "redo", hk)
	tw.setb(30, 0, 0xC)
	tw.setb(30, 0xD, 100)
	tw.setb(30, 0x36, 1)
	tw.setb(30, 0xC, 7)
	tw.setb(0, 0x33, 30)
	tw.setb(0, 0x34, 30)
	for k in 254:
		if tw.sb(k, 0x36) < 3:
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	Mission.rebuild_occupancy(tw)
	tw.ds[0xF2] = 0
	AdvScripts.run(tw, rng, 5, "turn", hk, 1)
	want(tw.ds[0xF2] == 0x83 and lines[-1].contains("%/100"), "away on board: 0x%X, %s" % [tw.ds[0xF2], lines.slice(-1)])
	tw.setb(0, 0x34, 0xFF)
	AdvScripts.run(tw, rng, 5, "over", hk)
	want(tw.ds[0xF2] == 0x82 and tw.fault == "", "nobody away: 0x%X" % tw.ds[0xF2])


## 2-6: a building searched, the way down, a sector roused, its mines and smoke, buildings blown up, the ends
func town(tw: Pd2World, hk, rng: Pd2Random) -> void:
	want(b.adv_tactics_hooks.m == 6, "2-6 begun, script %d" % b.adv_tactics_hooks.m)
	tw.ds[0x4E] &= 0xFE
	AdvScripts.run(tw, rng, 6, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1 and tw.fault == "", "begun, fault '%s'" % tw.fault)
	var l: String = b.adv_mission_entry(6, AdvScripts.run(tw, rng, 6, "menu", hk, 0))
	want(l == "Search   20AP", "the menu's '%s'" % l)
	for k in 254:
		if tw.sb(k, 0x36) < 3:
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	for k in 2:
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		tw.setb(k, 0x36, 0)
		tw.setb(k, 0x34, 0xFF)
		tw.setb(k, 0xE, 50)
	for s in [9, 3]:
		var p := AdvPart2.xy(tw, AdvPart2.P2M6_SITES, s)
		AdvPart1.put(tw, 0, p.x, p.y)
		Mission.rebuild_occupancy(tw)
		b.scripted = [1]
		lines.clear()
		AdvScripts.run(tw, rng, 6, "command", hk, 0)
		want(tw.fault == "", "building %d searched: %s" % [s + 1, lines])
	want(tw.ub(0, 0xE) == 10 and tw.ds8(0x50AD74) & 0xC0 == 0x40, "headquarters told, nobody down")
	b.scripted = []
	hk.refresh()
	await picture("lift", AdvPart2.xy(tw, AdvPart2.P2M6_SITES, 3))
	AdvPart1.put(tw, 0, 30, 30)
	Mission.rebuild_occupancy(tw)
	for i in 5:
		AdvPart1._orb(tw, 0x76 + 2 * i, 0x40)
	AdvPart2.set_five(tw, 0x8C, 2)
	for g in range(23, 48, 5):                   # (their mine and smoke layers in play)
		for m in 16:
			if AdvPart1.G(tw, g, 6 + m) != 0xFF:
				tw.setb(AdvPart1.G(tw, g, 6 + m), 0, tw.ub(AdvPart1.G(tw, g, 6 + m), 0) & 0xF2 | 0xC)
	for k in [40, 41, 42]:
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		if tw.ub(k, 9) == 0xFF:
			AdvPart1.put(tw, k, 5 + k - 40, 5)
	AdvScripts.run(tw, rng, 6, "turn", hk, 0)
	var smoke := 0
	var mines := 0
	for f in tw.F:
		smoke += f & 1
		mines += int(f & 0x80 != 0)
	want(smoke > 50 and mines > 0 and tw.fault == "", "%d hexes smoke, %d mined, fault '%s'" % [smoke, mines, tw.fault])
	await picture("smoke", Vector2i(tw.map_chg[0x54][0] + 2, tw.map_chg[0x54][1] + 2))
	for s in [1, 14]:
		var site := AdvPart2.xy(tw, AdvPart2.P2M6_SITES, s - 1)
		AdvPart1.put(tw, 0, site.x, site.y)
		Mission.rebuild_occupancy(tw)
		b.scripted = [0]
		want(AdvScripts.run(tw, rng, 6, "place", hk, 0) == s, "a charge in building %d" % s)
		b.scripted = []
		AdvPart1.put(tw, 0, 30, 30)
		Mission.rebuild_occupancy(tw)
		hk.refresh()
		await picture("block%d" % s, site)
		var before := tw.T.duplicate()
		tw.bombs[3] = s
		AdvScripts.run(tw, rng, 6, "blast", hk, 0)
		hk.refresh()
		await picture("block%d_gone" % s, site)
		want(tw.T != before and AdvPart2.low(tw, 0x4F + 2 * s) == 2 and tw.fault == "", "building %d gone, fault '%s'" % [s, tw.fault])
	AdvScripts.run(tw, rng, 6, "redo", hk)
	tw.start_time = 0
	tw.mission_turn = 0x9B
	AdvPart1.setG(tw, 0, 6, 0)                   # (unit 0 answers for group 0)
	AdvScripts.run(tw, rng, 6, "turn", hk, 0)
	want(tw.ds[0xF2] == 0x82 and tw.fault == "", "the last call, hour 0x9C: 0x%X" % tw.ds[0xF2])
	tw.ds[0xF2] = 0
	var p4 := AdvPart2.xy(tw, AdvPart2.P2M6_SITES, 3)
	AdvPart1.put(tw, 0, p4.x, p4.y)
	Mission.rebuild_occupancy(tw)
	tw.setb(0, 0xE, 50)
	b.scripted = [0]
	want(AdvScripts.run(tw, rng, 6, "command", hk, 0) == 1 and tw.ub(0, 9) == 0xFF and tw.ub(0, 8) == 3, "gone down by the lift 4")
	b.scripted = []
	AdvScripts.run(tw, rng, 6, "turn", hk, 1)
	want(tw.ds[0xF2] == 0x83 and tw.fault == "", "everybody down: 0x%X" % tw.ds[0xF2])
	AdvScripts.run(tw, rng, 6, "over", hk)
	want(tw.ds[0xF2] == 0x82, "called off: 0x%X" % tw.ds[0xF2])


## 2-6 ended in part (somebody down): REPORT2 goes straight on to 2-7's battle, with the units 2-6 left
func down(gd) -> Pd2World:
	var was: Pd2World = b.adv_tactics_w
	was.ds[0xF2] = 0x83
	was.setb(0, 0, 0xC)
	var old = b
	b._adv_loop_done(0x83)
	for i in 20:
		await process_frame
		if current_scene != null and current_scene != old:
			break
	want(lines.has("adv report 0x83 -> 224"), "REPORT2 exits 0xE0")
	if current_scene == null or current_scene == old:
		want(false, "no scene for 2-7")
		return null
	b = current_scene
	return await shown(gd, 7)


## 2-7: down from the lifts, a switch, a bulkhead shut, charged and blown up, the water, a lift blown up, the targets
func deep(tw: Pd2World, hk, rng: Pd2Random) -> void:
	want(b.adv_tactics_hooks.m == 7 and tw.ds[0x4E] & 1 == 1, "2-7 begun, script %d" % b.adv_tactics_hooks.m)
	want(tw.pos(0) == AdvPart2.xy(tw, AdvPart2.P2M7_LIFTS + 64 * 3, 0), "unit 0 came down by lift 4: %s" % tw.pos(0))
	want(tw.pos(252) == Vector2i(0x23, 0x42) and tw.ub(252, 0xD) == 100, "the targets there: %s" % tw.pos(252))
	want(AdvPart2._p2m7_blown(tw, 1) and not AdvPart2._p2m7_blown(tw, 2), "2-6's first building blown up: the lift 1 gone")
	var l: String = b.adv_mission_entry(7, AdvScripts.run(tw, rng, 7, "menu", hk, 0))
	want(l == "Search   20AP", "the menu's '%s'" % l)
	await picture("deep_lift4", tw.pos(0))
	await picture("deep_lift1_gone", AdvPart2.P2M7_ROOMS[0])
	await picture("deep_lift2", AdvPart2.P2M7_ROOMS[1])
	var act := func(at: Vector2i, answers: Array) -> void:
		AdvPart1.put(tw, 0, at.x, at.y)
		Mission.rebuild_occupancy(tw)
		tw.setb(0, 0xE, 50)
		b.scripted = answers
		lines.clear()
		AdvScripts.run(tw, rng, 7, "command", hk, 0)
		b.scripted = []
		hk.refresh()
	var before := tw.T.duplicate()
	act.call(Vector2i(12, 63), [])
	want(tw.T != before and tw.ds[0x68] & 0x3E == 2 and tw.fault == "", "a switch: %s" % [lines])
	var D: Dictionary = AdvPart2.P2M7_DOORS[0]
	want(AdvPart2._p2m7_shut(tw, D), "the bulkheads shut at first")
	await picture("deep_shut", D.at[0])
	act.call(D.at[0], [0])
	want(not AdvPart2._p2m7_shut(tw, D), "opened: %s" % [lines])
	await picture("deep_open", D.at[0])
	AdvPart1.put(tw, 0, D.groove[0].x, D.groove[0].y)
	Mission.rebuild_occupancy(tw)
	var site: int = D.site
	for i in 12:
		if AdvPart2.xy(tw, AdvPart2.P2M7_SITES, i) == tw.pos(0):
			site = i + 1
	print("  the groove's site %d" % site)
	for i in 2:
		tw.bombs[4 * i] = D.groove[i].x
		tw.bombs[4 * i + 1] = D.groove[i].y
		tw.bombs[4 * i + 2] = 9
		tw.bombs[4 * i + 3] = D.site + i
	act.call(D.at[0], [0])
	want(AdvPart2._p2m7_blown(tw, D.site) and tw.bombs[0] == 0xFF and tw.fault == "", "shut on the charge: %s" % [lines])
	await picture("deep_gone", D.at[0])
	tw.bombs[3] = 6
	AdvScripts.run(tw, rng, 7, "blast", hk, 0)
	hk.refresh()
	want(AdvPart2.five(tw, 0x74) == 1 and AdvPart2._p2m7_get(tw, D.wet) == 1 and tw.fault == "", "the water comes")
	await picture("deep_water", Vector2i(0x2D, 0x23))
	await picture("deep_water_door", D.at[0])
	tw.bombs[3] = 2
	AdvScripts.run(tw, rng, 7, "blast", hk, 0)
	hk.refresh()
	await picture("deep_lift2_gone", AdvPart2.P2M7_ROOMS[1])
	AdvScripts.run(tw, rng, 7, "redo", hk)
	tw.start_time = 0
	tw.mission_turn = 0x8F
	lines.clear()
	AdvScripts.run(tw, rng, 7, "turn", hk, 0)
	want(tw.mission_turn == 0x90 and tw.ds[0xF2] == 0 and tw.fault == "", "hour 0x90, fault '%s'" % tw.fault)
	AdvPart1.put(tw, 0, 0x24, 0x42)
	Mission.rebuild_occupancy(tw)
	tw.setb(0, 0xE, 50)
	want(AdvScripts.run(tw, rng, 7, "command", hk, 0) == 1 and tw.ds[0xF2] == 0x80, "the targets caught: 0x%X" % tw.ds[0xF2])
	for k in [252, 253]:
		Action.destroy_pc98(tw, k)
	tw.ds[0xF2] = 0
	AdvScripts.run(tw, rng, 7, "turn", hk, 1)
	want(tw.ds[0xF2] == 0x80 and tw.fault == "", "or killed: 0x%X" % tw.ds[0xF2])
	AdvScripts.run(tw, rng, 7, "over", hk)
	want(tw.ds[0xF2] == 0x82, "called off: 0x%X" % tw.ds[0xF2])


## the same hand-over with the turn loop on: 2-7's first turns go by (auto_react: the player passes)
func played() -> void:
	b.adv_loop = true
	b._adv_to_brief()
	b = current_scene
	var turn: int = b.w.mission_turn
	var t := Time.get_ticks_msec()
	while b.adv_loop_on and b.w.mission_turn == turn and Time.get_ticks_msec() - t < 40000:
		await process_frame
	want(b.adv_loop_on and b.w.mission_turn == turn + 1 and b.mission_index == 6 and b.w.fault == "", "2-7's turns go by: %d" % b.w.mission_turn)
	b.queue_free()
	await process_frame

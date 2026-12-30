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


var lines := []


## the mission begun in the battle scene; its world (null: no import)
func begin(gd, mission: int) -> Pd2World:
	var bw: Pd2World = gd.adv_brief3_world(1, mission)
	if bw == null:
		print("adv_part1_scene: no import")
		return null
	ProbeSortie.landed(bw)
	bw.ds[0x4E] &= 0xFE                   # (the script's own start, not flown yet)
	if mission != 1:
		bw.ds[0x4E] |= 1
	AdvPart1.setG(bw, 0, 5, 2)            # (group 0 of units 8 and 9 sent out as type 7)
	for i in 16:
		AdvPart1.setG(bw, 0, 6 + i, 8 + i if i < 2 else 0xFF)
	AdvPart1.setG(bw, 0, 0x21, 0x70)
	b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv1"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	lines.clear()
	b.log_hook = func(t): lines.append(t)
	b.adv_loop = false
	var st = root.get_node("Settings")
	var strike: bool = st.strike_event
	st.strike_event = mission == 2        # (the Options' "Strike event": the battle's switch, at its start)
	b._adv_to_tactics(0)
	st.strike_event = strike
	var tw: Pd2World = b.adv_tactics_w
	want(tw.adv_debug & 8 == (8 if mission == 2 else 0), "1-%d: the strike event's bit, word %d" % [mission, tw.adv_debug])
	tw.adv_debug &= ~8
	b.auto_react = true
	b.w = tw
	b.mission_index = mission - 1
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
	return tw


func _init() -> void:
	await process_frame
	var gd = root.get_node("GameData")
	gd.language = "en"
	var tw := await begin(gd, 1)
	if tw == null:
		quit(1)
		return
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
	b.queue_free()
	await process_frame
	await second(gd)
	await third(gd)
	await fourth(gd)
	await fifth(gd)
	await sixth(gd)
	await seventh(gd)
	print("adv_part1_scene ", "ok" if ok and tw.fault == "" else "FAILED")
	quit(0 if ok else 1)


## 1-2: the assault's clock, the artillery lent, the units through, the ends
func second(gd) -> void:
	var tw := await begin(gd, 2)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	tw.play_safe = true
	want(b.adv_tactics_hooks.m == 2 and tw.adv_part == 1 and tw.ds8(0x50AD4E) & 1 == 1, "1-2 begun")
	for k in [0, 8]:                      # (8: group 0's first, to answer the calls)
		tw.setb(k, 0x36, 0)
		AdvPart1.put(tw, k, 0x30, 0x16 + k)
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
	var i := 0x30 + 72 * 0x16
	var was := tw.T[i]
	tw.T[i] = 0xCA
	var l: String = b.adv_mission_entry(2, AdvScripts.run(tw, rng, 2, "menu", hk, 0))
	want(l.length() == 13 and l.contains("0"), "the menu's '%s'" % l)
	tw.T[i] = was
	want(AdvScripts.run(tw, rng, 2, "place", hk, 0) == 4, "a charge's place at the first depot")
	AdvPart1.setG(tw, 57, 5, 1)
	AdvPart1.setG(tw, 57, 0x16, 4)
	AdvPart1.setG(tw, 57, 0x17, 4)
	AdvPart1.setG(tw, 57, 0x21, 0)
	AdvPart1.setG(tw, 8, 0x21, 0x50)
	AdvPart1.setG(tw, 8, 2, 0x20)
	AdvPart1.setG(tw, 8, 5, 1)
	AdvScripts.run(tw, rng, 2, "turn", hk, 0)
	want(AdvPart1._p1m2_left(tw) == 30, "the 213th there, %d turns left" % AdvPart1._p1m2_left(tw))
	AdvPart1._p1m2_set_left(tw, 16)
	AdvScripts.run(tw, rng, 2, "turn", hk, 0)
	want(AdvPart1._p1m2_left(tw) == 7, "the artillery lent, %d turns left" % AdvPart1._p1m2_left(tw))
	tw.ds[0x60] = 12 << 1
	AdvScripts.run(tw, rng, 2, "turn", hk, 0)
	tw.ds[0x60] |= 24 << 1
	AdvScripts.run(tw, rng, 2, "turn", hk, 0)
	want(tw.ds[0x60] & 0xC0 == 0xC0, "12 and 24 reported")
	AdvPart1._p1m2_set_left(tw, 1)
	AdvScripts.run(tw, rng, 2, "turn", hk, 0)
	want(tw.ds8(0x50ADF2) == 0x83, "the fortress taken, code 0x%X" % tw.ds8(0x50ADF2))
	for s in [1, 0]:
		AdvScripts.run(tw, rng, 2, "turn", hk, s)
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)
	want(tw.fault == "", "no fault '%s'" % tw.fault)
	await strike_event(gd, tw, hk, rng)
	print("adv_part1_scene: said %s" % ["\n    ".join(lines)])


## the strike event (the debug word's bit 3): silent without the bit, refused, then allowed
func strike_event(gd, tw: Pd2World, hk, rng: Pd2Random) -> void:
	for l in [["en", "Authorise", "Refuse"], ["fr", "Autoriser", "Refuser"]]:
		gd.language = l[0]
		want(gd.adv_area_text("adv1", "strike.allow") == l[1] and gd.adv_area_text("adv1", "strike.deny") == l[2], "the choices in " + l[0])
	gd.language = "en"
	var raw: Dictionary = gd._raw_tables("adv1").area_texts
	want(raw["strike.allow"].length() == 4 and raw["strike.deny"].length() == 5, "the program's own words in the import")
	var fp := tw.fire_point
	for g in 64:
		AdvPart1.setG(tw, g, 5, 0)
		for i in 16:
			AdvPart1.setG(tw, g, 6 + i, 0xFF)
	for v in [[1, 0x30, 0x20, 0], [2, 0x70, 0xA0, 8], [40, 0x50, 0x10, 100]]:
		AdvPart1.setG(tw, v[0], 5, 1)
		AdvPart1.setG(tw, v[0], 6, v[3])
		AdvPart1.setG(tw, v[0], 0x21, v[1])
		AdvPart1.setG(tw, v[0], 2, v[2])
		AdvPart1.setG(tw, v[0], 0x16, fp.x)
		AdvPart1.setG(tw, v[0], 0x17, fp.y)
		tw.setb(v[3], 0, 0xC)
		tw.setb(v[3], 0xD, 100)
		tw.setb(v[3], 0xE, 40)
	tw.setb(0, 6, 0)
	tw.setb(100, 0xC, 0)
	tw.setb(100, 0x36, 3)
	tw.setb(0, 0xF, 1)
	tw.setb(0, 0x10, 0)
	tw.setb(0, 0x1B, 1)
	tw.setb(0, 0x1C, 5)
	want(AdvPart1._strike_slot(tw, 0) == 0, "a slot to strike with")
	var was := tw.adv_debug
	for v in [[0, [], 0, 5], [8, [1], 3, 5], [8, [0], 3, 0]]:
		tw.adv_debug = v[0]
		b.scripted = v[1]
		var n := lines.size()
		AdvPart1.strike_event(tw, rng, hk)
		await process_frame
		want(lines.size() - n >= v[2] and (v[0] != 0 or lines.size() == n) and b.scripted.is_empty() and tw.slot_count(0, 0) == v[3] and tw.fault == "",
				"the strike event, word %d: %d lines, %d rounds left, fault '%s'" % [v[0], lines.size() - n, tw.slot_count(0, 0), tw.fault])
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)
	tw.adv_debug = was


## 1-3: the column's real places at the start, the menu's texts, the charges and a wall blown
## up, a machine searched, the general found, the truce, the end
func third(gd) -> void:
	b.queue_free()
	await process_frame
	var tw := await begin(gd, 3)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_tactics_hooks.m == 3 and tw.map_chg.size() > 8, "1-3 begun")
	tw.ds[0x4E] &= 0xFE                   # (the script's own start, on the mission's data)
	AdvScripts.run(tw, rng, 3, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1 and tw.fault == "", "the column placed, fault '%s'" % tw.fault)
	for k in [0, 8]:
		tw.setb(k, 0x36, 0)
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		tw.setb(k, 0xE, 40)
	for s in range(1, 6):
		var p: Vector2i = AdvPart1.P1M3_SITES[s]
		AdvPart1.put(tw, 0, p.x, p.y)
		b.scripted = [true]
		want(AdvScripts.run(tw, rng, 3, "place", hk, 0) == 20 + s, "a charge's place at site %d" % s)
	b.scripted = []
	want(b.adv_mission_entry(3, AdvScripts.run(tw, rng, 3, "menu", hk, 0)) == "Charge sites", "the menu: charge sites")
	AdvScripts.run(tw, rng, 3, "command", hk, 0)
	MissionScripts.clear_target_marks(tw)
	AdvPart1.put(tw, 0, 0x30, 0x20)
	Mission.rebuild_occupancy(tw)
	var before := tw.T.duplicate()
	AdvScripts.run(tw, rng, 3, "turn", hk, 0)
	want(tw.ds8(0x50AD50) & 1 == 1 and tw.T != before and tw.fault == "", "the wall blown up, fault '%s'" % tw.fault)
	await picture("wall", AdvPart1.P1M3_SITES[3])
	for v in [100, 101]:
		AdvPart1.put(tw, v, 0x31, 0x20)
		tw.setb(v, 0, 0xC)
		tw.setb(v, 0xD, 100)
		if v == 101:
			AdvPart1.put(tw, 100, 0xFF, 0xFF)
		Mission.rebuild_occupancy(tw)
		var i := 0x30 + 72 * 0x20
		for n in [i, i + 1]:
			tw.H[n] = 5
		var l: String = b.adv_mission_entry(3, AdvScripts.run(tw, rng, 3, "menu", hk, 0))
		if v == 100:
			want(l.length() == 13 and l.begins_with("Inspect"), "the menu's '%s'" % l)
			await truce(tw, hk, rng)
			b.scripted = [Vector2i(0x31, 0x20), true, false]
			AdvScripts.run(tw, rng, 3, "command", hk, 0)
			want(AdvPart1._p1m3_general(tw), "the general found, left %s" % [b.scripted])
			b.scripted = []
		else:
			want(l == "Charge sites", "nothing more to search")
	want(b.adv_mission_entry(3, [1, 0, null]).length() == 13, "the menu's boarding")
	for s in [1, 0]:
		AdvScripts.run(tw, rng, 3, "turn", hk, s)
	AdvScripts.run(tw, rng, 3, "redo", hk)
	AdvScripts.run(tw, rng, 3, "over", hk)
	want(tw.ds8(0x50ADF2) in [0x80, 0x82, 0x83], "the end's code 0x%X" % tw.ds8(0x50ADF2))
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)
	want(tw.fault == "", "no fault '%s'" % tw.fault)
	print("adv_part1_scene: said %s" % ["\n    ".join(lines)])


## everyone of the enemy at a halt: the call to surrender agreed to
func truce(tw: Pd2World, hk, rng: Pd2Random) -> void:
	for k in range(0x28, 0x94):
		tw.setb(k, 3, 0x22)
	tw.play_safe = true
	AdvPart1._p1m3_truce(tw, rng, hk)
	want(tw.ds8(0x50AD82) & 0x41 == 0x41 and tw.fault == "", "the truce, fault '%s'" % tw.fault)
	await process_frame


## 1-5: the start, units through the tunnel counted, the calls, the charge at the tunnel answered, the ends
func fifth(gd) -> void:
	b.queue_free()
	await process_frame
	var tw := await begin(gd, 5)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_battle_end == -1 and b.adv_tactics_hooks.m == 5, "1-5 begun, end %d, script %d" % [b.adv_battle_end, b.adv_tactics_hooks.m])
	tw.play_safe = true
	for k in [0, 1]:
		AdvPart1.put(tw, 8 + k, 0x1E + k, 0x1E)
		tw.setb(8 + k, 0, 0xC)
		tw.setb(8 + k, 0xD, 100)
		tw.setb(8 + k, 0x36, 0)
		tw.crew[16 * tw.ub(8 + k, 0xB) + 5] = 0
	tw.ds[0x4E] = 0
	AdvScripts.run(tw, rng, 5, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1 and AdvPart1._p1m5_hours(tw) == 0, "the script's start")
	want(b.adv_mission_entry(5, AdvScripts.run(tw, rng, 5, "menu", hk, 8)) == "", "no entry in the menu")
	for k in [100, 101]:
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		tw.setb(k, 0x36, 3)
		AdvPart1.put(tw, k, 0x23, 0x13 + k - 100)
	Mission.rebuild_occupancy(tw)
	AdvScripts.run(tw, rng, 5, "turn", hk, 0)
	want(AdvPart1._p1m5_through(tw) == 2 and tw.ub(100, 9) == 0xFF, "%d through the tunnel" % AdvPart1._p1m5_through(tw))
	tw.mission_turn += 2
	var n := lines.size()
	AdvScripts.run(tw, rng, 5, "turn", hk, 1)
	want(tw.ds[0x82] & 1 == 1 and lines.size() - n >= 5 and tw.fault == "", "the call at the third turn, %d lines, fault '%s'" % [lines.size() - n, tw.fault])
	AdvPart1.put(tw, 8, 35, 19)
	n = lines.size()
	want(AdvScripts.run(tw, rng, 5, "place", hk, 8) == 8 and lines.size() - n >= 3, "the tunnel's site, headquarters' answer")
	await picture("tunnel", Vector2i(35, 19))
	var before := tw.T.duplicate()
	tw.bombs[3] = 8
	AdvScripts.run(tw, rng, 5, "blast", hk, 0)
	want(tw.ds[0x5E] & 1 == 1 and tw.T != before and tw.T[35 + 72 * 19] == 0xCF, "the tunnel shut")
	await picture("tunnel_shut", Vector2i(35, 19))
	AdvPart1.put(tw, 101, 11, 18)
	tw.bombs[3] = 1
	Mission.rebuild_occupancy(tw)
	AdvScripts.run(tw, rng, 5, "blast", hk, 0)
	want(tw.ub(101, 0) & 1 == 1 and tw.T[11 + 72 * 18] == 0xE0, "the first bridge gone with the unit on it")
	AdvScripts.run(tw, rng, 5, "redo", hk)
	AdvScripts.run(tw, rng, 5, "turn", hk, 1)
	want(tw.ds[0xF2] == 0x83, "the tunnel's end 0x%X" % tw.ds[0xF2])
	tw.ds[0x5E] = 0
	tw.mission_turn += 15
	AdvScripts.run(tw, rng, 5, "turn", hk, 0)
	want(tw.ds[0xF2] == 0x80, "eighteen turns held: 0x%X" % tw.ds[0xF2])
	tw.ds[0x7A] = 20 << 1
	AdvScripts.run(tw, rng, 5, "turn", hk, 0)
	want(tw.ds[0xF2] == 0x82, "twenty through: 0x%X" % tw.ds[0xF2])
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)
	want(tw.fault == "", "no fault '%s'" % tw.fault)
	print("adv_part1_scene: said %s" % ["\n    ".join(lines)])


## 1-4: Sugar's crews and call, the enemy's charge on a bridge, the units through, the end
func fourth(gd) -> void:
	b.queue_free()
	await process_frame
	var tw := await begin(gd, 4)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_battle_end == -1 and b.adv_tactics_hooks.m == 4, "1-4 begun, end %d, script %d" % [b.adv_battle_end, b.adv_tactics_hooks.m])
	tw.play_safe = true
	for g in [6, 7, 8, 9]:
		AdvPart1.setG(tw, g, 5, 0)
	for c in 7:                               # (seven crews lent to the encirclement)
		tw.crew[16 * (16 + c) + 2] = 0
		tw.crew[16 * (16 + c) + 4] = 0xF
	tw.ds[0x4E] = 0
	AdvScripts.run(tw, rng, 4, "turn", hk, 2)
	want(AdvPart1.G(tw, 6, 5) == 7 and AdvPart1.G(tw, 7, 5) == 2 and tw.ub(17, 0xC) == tw.ub(0xFE, 0xC), "Sugar's seven in two shuttles")
	want(b.adv_mission_entry(4, AdvScripts.run(tw, rng, 4, "menu", hk, 8)) == "Status    0AP", "the menu's entry")
	for k in [0, 1]:                          # (someone of groups 0, 2, 4 in play to answer)
		AdvPart1.put(tw, 8 + k, 0x1E + k, 0x1E)
		tw.setb(8 + k, 0, 0xC)
		tw.setb(8 + k, 0xD, 100)
		tw.setb(8 + k, 0x36, 0)
		tw.crew[16 * tw.ub(8 + k, 0xB) + 5] = 0
	Mission.rebuild_occupancy(tw)
	tw.ds[0x52] |= 0x40
	var n := lines.size()
	AdvScripts.run(tw, rng, 4, "turn", hk, 1)
	want(tw.ds[0x52] & 1 == 1 and lines.size() - n > 4 and tw.fault == "", "Sugar's call, %d lines, fault '%s'" % [lines.size() - n, tw.fault])
	var foe: int = AdvPart1.members(tw, 23)[0]
	tw.setb(foe, 0, 0xC)
	tw.setb(foe, 0xD, 100)
	var before := tw.T.duplicate()
	for t in 4:
		AdvPart1.put(tw, foe, 0x38, 0x24)
		Mission.rebuild_occupancy(tw)
		if t == 3:
			want(tw.ds[0x5C] == 0xC2, "the charge's countdown 0x%X" % tw.ds[0x5C])
		AdvScripts.run(tw, rng, 4, "turn", hk, 0)
	want(tw.ds[0x5C] & 1 == 1 and tw.ds[0x64] & 1 == 1 and tw.T != before and tw.fault == "", "the first bridge gone, fault '%s'" % tw.fault)
	await picture("bridge", AdvPart1.P1M4_BRIDGES[0])
	AdvPart1.put(tw, 8, 49, 45)
	want(AdvScripts.run(tw, rng, 4, "place", hk, 8) == 8, "a charge's place on the second bridge")
	AdvPart1.put(tw, 8, 54, 36)
	want(AdvScripts.run(tw, rng, 4, "place", hk, 8) == -1, "none on the ruin")
	AdvPart1.put(tw, 8, 0x1E, 0x1E)
	tw.setb(8, 0xD, 77)                       # (the status window: 23 % of damage, then the machine's defence)
	var st: String = load("res://ui/status_view.gd").machine_text(b, 8)
	want(st.contains(" 23%") and not st.contains(char(0xFFFD)) and st.contains("%3d" % tw.umachine(8, 4)), "the status window's figures: %s" % st.c_escape())
	AdvPart1.put(tw, foe, 0x45, 10)
	Mission.rebuild_occupancy(tw)
	AdvScripts.run(tw, rng, 4, "turn", hk, 1)
	want(AdvPart1._p1m4_through(tw) >= 1 and AdvPart1.G(tw, 41, 5) >= 1 and tw.ub(foe, 9) == 0xFF, "%d through" % AdvPart1._p1m4_through(tw))
	AdvScripts.run(tw, rng, 4, "command", hk, 8)
	await process_frame
	AdvScripts.run(tw, rng, 4, "redo", hk)
	tw.ds[0x76] = 11 << 1
	AdvScripts.run(tw, rng, 4, "turn", hk, 1)
	want(tw.ds[0xF2] == 0x82, "eleven through: the end 0x%X" % tw.ds[0xF2])
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)
	want(tw.fault == "", "no fault '%s'" % tw.fault)
	print("adv_part1_scene: said %s" % ["\n    ".join(lines)])


## 1-6: the search, the block's charge, the general found, the enemy's call, the blast, the end
func sixth(gd) -> void:
	b.queue_free()
	await process_frame
	var tw := await begin(gd, 6)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_battle_end == -1 and b.adv_tactics_hooks.m == 6, "1-6 begun, end %d, script %d" % [b.adv_battle_end, b.adv_tactics_hooks.m])
	tw.play_safe = true
	for k in [0, 1]:
		AdvPart1.put(tw, 8 + k, 0x1E + k, 0x3C)
		tw.setb(8 + k, 0, 0xC)
		tw.setb(8 + k, 0xD, 100)
		tw.setb(8 + k, 0x36, 0)
		tw.crew[16 * tw.ub(8 + k, 0xB) + 5] = 0
	Mission.rebuild_occupancy(tw)
	tw.ds[0x4E] = 0
	AdvScripts.run(tw, rng, 6, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1, "the script's start")
	var entry: String = b.adv_mission_entry(6, AdvScripts.run(tw, rng, 6, "menu", hk, 8))
	want(entry.begins_with("Search") and entry.ends_with("AP") and entry.length() == 13, "the menu's entry '%s'" % entry)
	var n := lines.size()
	for i in 13:                              # the block's seven places first, then the others: found at the last
		AdvPart1.put(tw, 8, AdvPart1.P1M6_SITES[i].x, AdvPart1.P1M6_SITES[i].y)
		tw.setb(8, 0xE, 40)
		AdvScripts.run(tw, rng, 6, "command", hk, 8)
		if i == 0:
			want(tw.ds[0x6C] == 6 << 1 | 1, "the charge's six turns 0x%X" % tw.ds[0x6C])
	want(tw.ds[0x6A] == 8 << 1 | 1 and tw.ds[0x6B] >> 4 == 1 and lines.size() - n > 1, "found by unit 8: 0x%X" % tw.ds[0x6A])
	AdvPart1.put(tw, 8, 23, 31)
	tw.setb(8, 0xE, 40)
	want(AdvScripts.run(tw, rng, 6, "place", hk, 8) == 1, "a charge's place at the block")
	tw.ds[0x6A] = 0
	AdvScripts.run(tw, rng, 6, "command", hk, 8)
	want(tw.ds[0x6C] & 0x40 != 0 and tw.ds[0x50] & 0x40 != 0 and tw.fault == "", "the charge found, fault '%s'" % tw.fault)
	tw.ds[0x6A] = 8 << 1 | 1
	AdvPart1.put(tw, 8, 0x1E, 0x3C)
	Mission.rebuild_occupancy(tw)
	for t in 3:
		AdvScripts.run(tw, rng, 6, "turn", hk, 0)
	n = lines.size()
	AdvScripts.run(tw, rng, 6, "turn", hk, 1)
	want(tw.ds[0x6E] & 1 == 1 and tw.ds[0x70] & 1 == 1 and lines.size() - n > 20 and tw.fault == "", "the report and the enemy's call, %d lines, fault '%s'" % [lines.size() - n, tw.fault])
	want(AdvPart1.G(tw, 18, 5) == 2 and AdvPart1.G(tw, 18, 6) == 0x1D and tw.ub(0x1D, 7) == 0x3D, "the boats set out")
	AdvPart1.put(tw, 100, 30, 33)
	tw.setb(100, 0, 0xC)
	tw.setb(100, 0xD, 100)
	Mission.rebuild_occupancy(tw)
	hk.refresh()                              # (a talk leaves the area map up until the view is drawn again)
	await picture("block", Vector2i(28, 32))
	var before := tw.T.duplicate()
	for t in 3:
		AdvScripts.run(tw, rng, 6, "turn", hk, 0)
	want(tw.ds[0x50] & 1 == 1 and tw.ds[0xF1] == 2 and tw.T != before and tw.ub(100, 0) & 1 == 1 and tw.fault == "", "the block gone, fault '%s'" % tw.fault)
	await picture("block_gone", Vector2i(28, 32))
	AdvPart1.put(tw, 8, 23, 31)
	want(AdvScripts.run(tw, rng, 6, "place", hk, 8) == -1, "no place left at the block")
	AdvScripts.run(tw, rng, 6, "redo", hk)
	for c in 64:
		if tw.crew[16 * c + 4] == 0xF:
			tw.crew[16 * c + 4] = 4
	AdvPart1.put(tw, 8, 0xFF, 0xFF)           # (the finder on board the boat)
	tw.setb(8, 0x33, 0x1D)
	tw.setb(8, 0x34, 0x1D)
	tw.setb(0x1D, 0, 0xC)
	AdvScripts.run(tw, rng, 6, "over", hk)
	want(tw.ds[0xF2] == 0x83, "the general away: the end 0x%X" % tw.ds[0xF2])
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)
	want(tw.fault == "", "no fault '%s'" % tw.fault)
	print("adv_part1_scene: said %s" % ["\n    ".join(lines)])


## 1-7: the barriers, the area cleared, the south edge, the second map, the airborne group, the assault, the end
func seventh(gd) -> void:
	b.queue_free()
	await process_frame
	var tw := await begin(gd, 7)
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var rng: Pd2Random = b.adv_tactics_rng
	want(b.adv_battle_end == -1 and b.adv_tactics_hooks.m == 7, "1-7 begun, end %d, script %d" % [b.adv_battle_end, b.adv_tactics_hooks.m])
	want(b._radar().text_color(0x70).get_luminance() > 0.5, "the area map's colours")
	want(tw.map_chunks.has(8) and tw.map_chunks[8][2].size() == 0x3D0, "the second map's files")
	tw.play_safe = true
	for i in 3:                               # squad 1: units 1-3
		var k := 1 + i
		AdvPart1.put(tw, k, 0x20 + i, 0x40)
		tw.setb(k, 0, 0xC)
		tw.setb(k, 0xD, 100)
		tw.setb(k, 0xE, 40)
		tw.setb(k, 0x36, 0)
		AdvPart1.setG(tw, 0, 6 + i, k)
		tw.crew[16 * tw.ub(k, 0xB) + 5] = 0
		tw.crew[16 * tw.ub(k, 0xB) + 3] = 0
	AdvPart1.setG(tw, 0, 5, 3)
	AdvPart1.setG(tw, 0, 0x21, 0x70)
	Mission.rebuild_occupancy(tw)
	tw.ds[0x4E] = 0
	AdvScripts.run(tw, rng, 7, "turn", hk, 2)
	want(tw.ds[0x4E] & 1 == 1 and AdvPart1.at(tw, 0, 0x16, 7, 10) and tw.fault == "", "the script's start, fault '%s'" % tw.fault)
	tw.ds[0x50] = 0
	tw.ds[0x51] = 0
	for i in 2:
		AdvPart1.put(tw, 1, AdvPart1.P1M7_SITES[i].x, AdvPart1.P1M7_SITES[i].y)
		tw.ds[0x50] |= 0x80 if i == 0 else 0      # (headless: the questions answer no)
		tw.ds[0x51] = i
	want(AdvScripts.run(tw, rng, 7, "place", hk, 1) == -2, "already laid")
	AdvPart1.put(tw, 1, 7, 31)
	want(AdvScripts.run(tw, rng, 7, "place", hk, 1) == 4, "a charge's place")
	tw.bombs[3] = 1
	hk.refresh()
	await picture("barrier", Vector2i(34, 21))
	AdvScripts.run(tw, rng, 7, "blast", hk, 0)
	want(tw.ds[0x50] & 1 == 1 and tw.fault == "", "the first barrier gone, fault '%s'" % tw.fault)
	hk.refresh()
	await picture("barrier_gone", Vector2i(34, 21))
	AdvPart1.put(tw, 1, 0x20, 0x46)
	for k in range(0x4C, 0x64):
		AdvPart1.put(tw, k, 0xFF, 0xFF)
	Mission.rebuild_occupancy(tw)
	tw.mission_turn = 9
	var n := lines.size()
	AdvScripts.run(tw, rng, 7, "turn", hk, 1)
	want(tw.ds[0x5E] & 0x41 == 0x41 and lines.size() - n > 12 and tw.fault == "", "the area cleared, squad 1 ordered on: %d lines, fault '%s'" % [lines.size() - n, tw.fault])
	for k in 252:                             # all of the player's off the map, squad 1 by its south edge
		if tw.sb(k, 0x36) != 3 and AdvScripts.in_play(tw, k):
			tw.setb(k, 8, tw.ub(k, 9))
			AdvPart1.put(tw, k, 0xFF, 0xFF)
	tw.ds[0x5C] = 0
	var own: Texture2D = b.map_sprite.texture
	AdvScripts.run(tw, rng, 7, "turn", hk, 0)
	want(AdvPart1.p1m7_second(tw) and tw.T == gd.mission("adv1", 7).M.slice(0, 72 * 72) and tw.fault == "", "the second map, fault '%s'" % tw.fault)
	await process_frame
	want(b.map_shown == 7 and b.map_sprite.texture != own and b.map_T == gd.mission("adv1", 7).M, "its picture")
	want(tw.terrain.slice(0, 0x3D0) == gd.mission("adv1", 7).S and tw.fire_point == Vector2i(7, 12), "its terrain")
	AdvPart1.put(tw, 1, 0x2D, 0x2E)
	tw.setb(1, 0, 0xC)
	Mission.rebuild_occupancy(tw)
	hk.refresh()
	await picture("hq", Vector2i(0x2F, 0x34))
	if not OS.get_cmdline_user_args().is_empty():       # (its two windows, drawn)
		b.auto_react = false
		hk.radar_open()
		await process_frame
		b.map_picture(7)
		b.radar_map_line(Vector2i(0xB4, 0x11C), Vector2i(0xB4, 0x14C), false)
		await picture("small_map", Vector2i(0x2F, 0x34))
		b.map_picture_close()
		hk.refresh()
		b.talk_open(0, 12, b.msg(0xAF), -1, 0)
		await picture("going_in", Vector2i(0x2F, 0x34))
		b.talk_close(0)
		b.auto_react = true
	tw.ds[0x5C] = 0x40
	var entry: String = b.adv_mission_entry(7, AdvScripts.run(tw, rng, 7, "menu", hk, 1))
	want(entry.begins_with("Signal") and entry.ends_with("AP") and entry.length() == 13, "the menu's entry '%s'" % entry)
	AdvPart1.set_st(tw, 15, 2, 0)
	AdvPart1.setG(tw, 15, 0x16, 7)
	AdvPart1.setG(tw, 15, 0x17, 12)
	AdvPart1._p1m7_enemy_hour2(tw, rng, hk)
	want(tw.ds[0x5C] & 0x80 != 0, "the airborne units on the way in")
	for t in [[33, 0x2D, 0x2F], [34, 0x31, 0x3A]]:
		AdvPart1.put(tw, t[0], t[1], t[2])
		tw.setb(t[0], 0, 0xC)
		tw.setb(t[0], 0xD, 100)
	Mission.rebuild_occupancy(tw)
	n = lines.size()
	tw.ds[0x5E] |= 0x41
	AdvScripts.run(tw, rng, 7, "turn", hk, 1)
	want(tw.ds[0x64] & 0xC0 == 0xC0 and tw.ds[0x65] == 0x11 and lines.size() - n >= 2 and tw.fault == "", "both inside 0x%X, fault '%s'" % [tw.ds[0x65], tw.fault])
	for h in range(2, 7):
		AdvPart1._p1m7_enemy_hour2(tw, rng, hk)
		n = lines.size()
		AdvScripts.run(tw, rng, 7, "turn", hk, 1)
		if h == 2:
			want(tw.ds[0x78] & 0x40 != 0 and tw.fault == "", "the talk at 2")
		if h == 3:
			want(tw.ds[0x76] & 1 == 1 and AdvScripts.in_play(tw, 75) == 1 and lines.size() - n > 5 and tw.fault == "", "the enemy's commander out, %d lines, fault '%s'" % [lines.size() - n, tw.fault])
			hk.refresh()
			await picture("commander", Vector2i(0x30, 0x32))
	want(tw.ds[0xF2] == 0x83 and tw.fault == "", "the HQ taken, the commander not caught: 0x%X, fault '%s'" % [tw.ds[0xF2], tw.fault])
	AdvScripts.run(tw, rng, 7, "redo", hk)
	want(tw.fault == "", "a saved game's map again")
	print("adv_part1_scene: said %s" % ["\n    ".join(lines)])
	for t in lines:
		if t.contains("%"):
			want(false, "a text's argument left out: " + t)

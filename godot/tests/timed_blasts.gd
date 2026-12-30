extends SceneTree
## A charge going off at the turn start runs the mission's blast script in every mission of the three parts
## (TACTICS1 / TACTICS2's table DS:0x16A has seven, TACTICS3's DS:0xFA three): 1-4 to 1-7 and 2-4 to 2-7 had
## none until 2026-12-30. Also what two of them do: 1-5's tunnel shut, 2-4's valve closed.


func _init() -> void:
	await process_frame
	var gd = root.get_node("GameData")
	var bad := []
	var n := 0
	for part in [1, 2, 3]:
		for m in range(1, (3 if part == 3 else 7) + 1):
			for flag in [0xFF, 1, 8]:
				var w: Pd2World = gd.adv_brief3_world(part, m)
				var doc: Dictionary = gd.mission("adv%d" % part, m - 1)
				Turn.map_load_pc98(w, doc.S, doc.M, doc.H)
				w.map_chg = gd.tables("adv%d" % part).get("map_chg", [])
				w.adv_debug = 0
				w.bombs = PackedByteArray()
				w.bombs.resize(60)
				w.bombs.fill(0xFF)
				for i in 4:
					w.bombs[i] = [30, 30, 1, flag][i]
				w.fault = ""
				var hooks := AdvScripts.Hooks.new()
				AdvScripts.timed_explosives_pc98(w, Pd2Random.new(1), m, hooks)
				n += 1
				if "past its entries" in w.fault or w.bombs[0] != 0xFF:     # (another fault: the script ran, on this bare world)
					bad.append("%d-%d charge %d: '%s', x %d" % [part, m, flag, w.fault, w.bombs[0]])
				if part == 1 and m == 5 and flag == 8 and not w.ds8(AdvPart1.A + 0x5E) & 1:
					bad.append("1-5: the tunnel is not shut")
				if part == 2 and m == 4 and flag == 8 and AdvPart2.low(w, 0x87) != 10:
					bad.append("2-4: the valve is not closed")
	if n == 0:
		print("timed blasts: no import")
	for t in bad:
		print("  ", t)
	print("timed blasts: %s (%d)" % ["ok" if bad.is_empty() else "BAD %d" % bad.size(), n])
	quit(0 if bad.is_empty() else 1)

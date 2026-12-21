extends SceneTree
## Advanced part 3, a new campaign: BRIEFn's hand-over into TACTICSn's battle in the battle
## scene (battle._adv_battle_scene): the turn loop on its worker thread, the player's turn
## (ovseg 1 0x913) fed by scripted commands: the unit list (cancelled), a map click on the
## first player unit's hex (its command session, ovseg 1 0x38B: high-speed move, its move
## map (ovseg 0 0x751) marked, a hex picked on it and the step (ovseg 0 0x21FC / 0x1DDD) taken
## there, the map again and a right click, the menu's right click), the briefing, the turn's
## end (yes); next turn quit (yes): 0x81. The briefing goes through 7E4:4D8 (Turn.input_pc98):
## the panel's picture first (region 10: the panel's unit centred, or the next one).
## godot --headless --path engine/godot -s tests/adv_battle_loop.gd

func _init() -> void:
	await process_frame
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_battle_loop: no import")
		quit(1)
		return
	ProbeSortie.landed(bw)                # (a new campaign has no sortie: the approach's speech window
	                                      #  would end the battle at once with 0x82)
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	var lines := []
	b.log_hook = func(t): lines.append(t)
	# (the briefing through 7E4:4D8 itself: the panel's picture first (region 10), then 0x14)
	b.adv_script = [[0xD, 0, 0], [9, 0, 0], ["win", 10, 0x1C0, 0x40], ["win", 0x14, 0, 0], [0x13, 0, 0], [0x11, 0, 0]]
	# the start first (the probe's world plans no sortie: no player unit lands), then three of
	# units 0-39 of side 0 put in play on free hexes, then the scene's loop
	b.adv_loop = false
	b._adv_to_tactics(0)
	var tw: Pd2World = b.adv_tactics_w
	if tw == null or b.adv_battle_end != -1:
		print("adv_battle_loop: no start (end %d)" % b.adv_battle_end)
		quit(1)
		return
	var placed := []
	for u in 40:
		if placed.size() == 3:
			break
		if tw.ub(u, 0x36) != 0:
			continue
		for k in range(36 + 72 * 36, 72 * 72):
			var x := k % 72
			var y := k / 72
			if x > 2 and x < 69 and not tw.O[k]:
				tw.units[u * Pd2World.UNIT + 9] = x
				tw.units[u * Pd2World.UNIT + 10] = y
				tw.units[u * Pd2World.UNIT + 0] = (tw.ub(u, 0) | 0x0C) & 0xFE
				tw.units[u * Pd2World.UNIT + 0xD] = maxi(tw.ub(u, 0xD), 50)
				tw.units[u * Pd2World.UNIT + 0xE] = 60        # (AP left after a reaction's evasion)
				tw.O[k] = u + 1
				if placed.is_empty() and Action.move_destinations(tw, u, Move.move_map(tw, u, 0), true).is_empty():
					tw.O[k] = 0                 # (the first one where it can move)
					continue
				placed.append(u)
				break
	if placed.is_empty():
		print("adv_battle_loop: no side 0 unit to place")
		quit(1)
		return
	b.adv_script[1] = [9, tw.ub(placed[0], 9), tw.ub(placed[0], 10)]
	# the session: high speed, a marked hex (one hex away: the step; farther: its box, yes,
	# the path); the move map again, a right click; the menu's right click
	var u0: int = placed[0]
	var p0 := tw.pos(u0)
	var dests := Action.move_destinations(tw, u0, Move.move_map(tw, u0, 0), true)
	if dests.is_empty():
		print("adv_battle_loop: no move destination")
		quit(1)
		return
	var dest: Vector2i = dests[0]
	for d in dests:
		if Pd2World.hexdist(p0.x, p0.y, d.x, d.y) == 1 and not tw.O[d.x + 72 * d.y]:
			dest = d
			break
	var far := Pd2World.hexdist(p0.x, p0.y, dest.x, dest.y) != 1
	# (the hex through the scene: 7E4:4D8 mode 1 on its marks; first a panel button (0xD,
	# not among mode 1's regions) and an unmarked hex, both ignored)
	b.scripted = [-2, 0, "live"] + ([true] if far else []) + [-2, -2, 0, true, true]
	var live := 0
	# the turn's end writes the autosave (F4E:36B, PD2REC_q.BIN on user://adv)
	var auto := "user://adv/" + Turn.autosave_name_pc98(tw).get_string_from_ascii().to_upper()
	var had := FileAccess.file_exists(auto)
	var kept := FileAccess.get_file_as_bytes(auto) if had else PackedByteArray()
	if had:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(auto))
	var tmp := "user://adv/" + Brief3.HANDOVER       # (the hand-over: written back unless 0x81)
	var tmp0 := FileAccess.get_file_as_bytes(tmp)
	b.adv_trace = []
	b.adv_chain = false                   # (the scene kept after the end: REPORTn is tests/adv_report_chain.gd's)
	b._adv_battle_scene()
	var t0 := Time.get_ticks_msec()
	var waited := 0
	while b.adv_loop_on and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		if live < 3 and b.adv_waiting and not b.adv_marks.is_empty():
			if not dest in b.adv_marks:
				print("adv_battle_loop: the hex (%d, %d) not marked" % [dest.x, dest.y])
				break
			if live == 0:
				b._adv_send(0xD)
			elif live == 1:
				var off := Vector2i(-1, -1)     # (an unmarked hex near it: F bit 1 clear)
				for r in range(2, 12):
					for d in [Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r)]:
						var q: Vector2i = p0 + d
						if off.x < 0 and tw.on_map(q.x, q.y) and not tw.F[q.x + 72 * q.y] & 2:
							off = q
				print("adv_battle_loop: own hex F %d, the unmarked hex %s" % [tw.F[p0.x + 72 * p0.y], off])
				b._adv_send(9, off.x, off.y)
			else:
				b._adv_send(9, dest.x, dest.y)
			live += 1
		# the computer's turn: the player's reaction menu (ovseg 0 0x145A) answered "wait and see"
		if b.waiting_on == "_adv_open_reaction_menu":
			for gw in b._win_root().find_children("*", "", true, false):
				if gw.has_method("answer") and gw.get("role") == "reaction" and not gw.is_queued_for_deletion():
					gw.answer(1)
					waited += 1
					break
	var moved: bool = b.adv_steps.size() == 1 and b.adv_steps[0][0] == u0 and b.adv_steps[0][1] == dest
	var end: int = b.adv_battle_end
	for u in placed:
		print("  unit %d at %s +0 %02X +D %d +E %d +36 %d" % [u, tw.pos(u), tw.ub(u, 0), tw.ub(u, 0xD), tw.sb(u, 0xE), tw.sb(u, 0x36)])
	print("adv_battle_loop: end 0x%X, loop on %s, scripts left %d / %d, fault '%s', log %s" % [
			end, b.adv_loop_on, b.adv_script.size(), b.scripted.size(), tw.fault if tw else "", lines])
	# the scripts run out with quit (0x81); the command session on the clicked unit logged
	print("adv_battle_loop: placed %s, the hex %s (far %s), the steps %s, marks left %s, reaction menus %d" % [
			placed, dest, far, b.adv_steps, tw.F.count(2) + tw.F.count(3), waited])
	# (or the computer's turn destroys the placed units: 0x82, the next turn's quit left)
	var lost := placed.all(func(u): return tw.ub(u, 0xD) == 0)
	var ended: bool = (end == 0x81 and b.adv_script.is_empty() and b.scripted.is_empty()) \
			or (end == 0x82 and lost and b.adv_script == [[0x11, 0, 0]] and (b.scripted == [true]
			or (b.scripted.is_empty() and waited > 0)))     # (or the reaction menu took it: wait and see)
	# the picture after the session on u0 (the panel's unit): u0 centred (CAE:A4A: the view
	# at its x - 3, y - 4), or, already so, the next own unit in play on the panel
	var tr: Array = b.adv_trace
	print("adv_battle_loop: 7E4:4D8's trace %s, the view cell %s" % [tr, b.adv_view_cell])
	var c0 := [maxi(dest.x - 3, 1), maxi(dest.y - 4, 1)]   # (u0 stepped there)
	var pic: bool = tr.has(["view", mini(c0[0], 0x3F), mini(c0[1], 0x3D)]) \
			or tr.any(func(e): return e[0] == "panel" and e[1] != u0)
	var saved := FileAccess.get_file_as_bytes(auto) if FileAccess.file_exists(auto) else PackedByteArray()
	print("adv_battle_loop: the autosave %s, %d bytes" % [auto, saved.size()])
	if had:
		var f := FileAccess.open(auto, FileAccess.WRITE)
		f.store_buffer(kept)
		f.close()
	elif FileAccess.file_exists(auto):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(auto))
	var tmp1 := FileAccess.get_file_as_bytes(tmp)
	var back: bool = (tmp1 == tmp0) if end == 0x81 else (tmp1.size() > 0 and tmp1 != tmp0)
	print("adv_battle_loop: the hand-over %d -> %d bytes, %s" % [tmp0.size(), tmp1.size(),
			"kept" if tmp1 == tmp0 else "written back"])
	print("adv_battle_loop: the scene's clicks on the move map: %d" % live)
	var ok: bool = live == 3 and not b.adv_loop_on and tw.fault == "" and ended and moved and pic and saved.size() > 0 and back
	print("adv_battle_loop ", "ok" if ok else "FAILED")
	quit(0 if ok else 1)

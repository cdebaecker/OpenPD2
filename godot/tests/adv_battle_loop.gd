extends SceneTree
## Advanced part 3, a new campaign: BRIEFn's hand-over into TACTICSn's battle in the battle
## scene (battle._adv_battle_scene): the turn loop on its worker thread, the player's turn
## (ovseg 1 0x913) fed by scripted commands: the unit list (cancelled), a map click on the
## first player unit's hex (its command session, ovseg 1 0x38B: high-speed move, whose move
## map is not read yet, then a right click), the briefing, the turn's end (yes); next turn
## quit (yes): 0x81.
## godot --headless --path engine/godot -s tests/adv_battle_loop.gd

func _init() -> void:
	await process_frame
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_battle_loop: no import")
		quit(1)
		return
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	var lines := []
	b.log_hook = func(t): lines.append(t)
	b.adv_script = [[0xD, 0, 0], [9, 0, 0], [0x14, 0, 0], [0x13, 0, 0], [0x11, 0, 0]]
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
				tw.units[u * Pd2World.UNIT + 0xE] = 20
				tw.O[k] = u + 1
				placed.append(u)
				break
	if placed.is_empty():
		print("adv_battle_loop: no side 0 unit to place")
		quit(1)
		return
	b.adv_script[1] = [9, tw.ub(placed[0], 9), tw.ub(placed[0], 10)]
	b.scripted = [-2, 0, -2, 0, true, true]     # the list cancelled; the session: high speed, a right click; the briefing's OK; both boxes yes
	b._adv_battle_scene()
	var t0 := Time.get_ticks_msec()
	while b.adv_loop_on and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	var end: int = b.adv_battle_end
	print("adv_battle_loop: end 0x%X, loop on %s, scripts left %d / %d, fault '%s', log %s" % [
			end, b.adv_loop_on, b.adv_script.size(), b.scripted.size(), tw.fault if tw else "", lines])
	# the scripts run out with quit (0x81); the command session on the clicked unit logged
	var said := lines.any(func(t): return str(t).contains("not ported"))
	print("adv_battle_loop: placed %s, the move's not-ported line %s" % [placed, said])
	var ok: bool = not b.adv_loop_on and tw.fault == "" and end == 0x81 and b.adv_script.is_empty() \
			and b.scripted.is_empty() and said
	print("adv_battle_loop ", "ok" if ok else "FAILED")
	quit(0 if ok else 1)

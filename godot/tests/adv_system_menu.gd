extends SceneTree
## Advanced part 3: TACTICSn's system menu (ovseg 2 0x165E, Brief3.tactics_menu_pc98) from the
## battle scene's player turn (code 0x15): entry 3 (ローダー, bit 0x100) answered yes flips the
## debug word and writes TAC_SYS.BIN on user://adv; then quit (0x11, yes): 0x81, the hand-over
## (SAVEDATA.TMP) not written back.
## godot --headless --path engine/godot -s tests/adv_system_menu.gd

func _init() -> void:
	await process_frame
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_system_menu: no import")
		quit(1)
		return
	ProbeSortie.landed(bw)                # (a new campaign has no sortie: the approach's speech window
	                                      #  would end the battle at once with 0x82)
	var tac := "user://adv/" + Brief3.TAC_SYS
	var had := FileAccess.file_exists(tac)
	var kept := FileAccess.get_file_as_bytes(tac) if had else PackedByteArray()
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	b.adv_loop = false
	b._adv_to_tactics(0)
	if b.adv_tactics_w == null or b.adv_battle_end != -1:
		print("adv_system_menu: no start (end %d)" % b.adv_battle_end)
		quit(1)
		return
	# (the probe's world plans no sortie: one side 0 unit of 0-39 put in play on a free hex)
	var tw: Pd2World = b.adv_tactics_w
	var placed := -1
	for u in 40:
		if placed != -1 or tw.ub(u, 0x36) != 0:
			continue
		for k in range(36 + 72 * 36, 72 * 72):
			if k % 72 > 2 and k % 72 < 69 and not tw.O[k]:
				tw.units[u * Pd2World.UNIT + 9] = k % 72
				tw.units[u * Pd2World.UNIT + 10] = k / 72
				tw.units[u * Pd2World.UNIT + 0] = (tw.ub(u, 0) | 0x0C) & 0xFE
				tw.units[u * Pd2World.UNIT + 0xD] = maxi(tw.ub(u, 0xD), 50)
				tw.O[k] = u + 1
				placed = u
				break
	var before: int = b.adv_tactics_debug
	b.adv_script = [[0x15, 0, 0], [0x11, 0, 0]]
	b.scripted = [3, true, true]
	var tmp0 := FileAccess.get_file_as_bytes("user://adv/" + Brief3.HANDOVER)
	b._adv_battle_scene()
	var t0 := Time.get_ticks_msec()
	while b.adv_loop_on and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	var after: int = b.adv_tactics_debug
	var file := FileAccess.get_file_as_bytes(tac) if FileAccess.file_exists(tac) else PackedByteArray()
	print("adv_system_menu: end 0x%X, debug %04X -> %04X, TAC_SYS %s, scripts left %d / %d, fault '%s'" % [
			b.adv_battle_end, before, after, file, b.adv_script.size(), b.scripted.size(), b.adv_tactics_w.fault])
	var ok: bool = b.adv_battle_end == 0x81 and after == before ^ 0x100 \
			and file == PackedByteArray([after & 0x11, (after >> 8) & 0xE1]) and b.scripted.is_empty() \
			and FileAccess.get_file_as_bytes("user://adv/" + Brief3.HANDOVER) == tmp0   # (0x81: not written back)
	# (the player's own TAC_SYS.BIN put back)
	if had:
		var f := FileAccess.open(tac, FileAccess.WRITE)
		f.store_buffer(kept)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tac))
	print("adv_system_menu ", "ok" if ok else "FAILED")
	quit(0 if ok else 1)

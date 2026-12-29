extends SceneTree
## Advanced part 3, a new campaign: BRIEFn's hand-over (battle._adv_to_tactics(0)) into
## TACTICSn's battle start (battle._adv_battle_start: the map load, Turn.battle_start_pc98).
## Prints the end code, the units on the map and the random state carried in the block,
## then the turn loop, and a battle save's state file read back by the resume's start.
## godot --headless --path engine/godot -s tests/adv_battle_start.gd

class ProbeHooks extends Turn.LoopHooks:
	## the battle's start hooks (the mission's turn hook, airdrop, strikes, reinforcements,
	## sensors, bombs) with the player's turn passed twice, then 0xC0
	var inner
	var players := 0
	var hooks_run := 0

	func player_turn(_st: Dictionary) -> int:
		players += 1
		return 0 if players < 3 else 0xC0

	func turn(stage: int) -> int:
		hooks_run += 1
		return inner.turn(stage)

	func airdrop() -> void:
		inner.airdrop()

	func strikes(side: int) -> void:
		inner.strikes(side)

	func reinforcements() -> void:
		inner.reinforcements()

	func sensors() -> void:
		inner.sensors()

	func bombs() -> void:
		inner.bombs()


func _init() -> void:
	await process_frame
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_battle_start: no import")
		quit(1)
		return
	ProbeSortie.landed(bw)                # (a new campaign has no sortie: the approach's speech window
	                                      #  would end the battle at once with 0x82)
	var scene = load("res://ui/battle.tscn")
	var b = scene.instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	var seed_before: int = b.w.ds[0x90] | b.w.ds[0x91] << 8
	b.adv_loop = false                   # (the probe runs the loop itself)
	b._adv_to_tactics(0)
	var tw: Pd2World = b.adv_tactics_w
	var tds: PackedByteArray = b.adv_tactics_ds
	print("part word DS:0x488F 0x%04X, DS:0x143 %d, k %d" % [tds[0x488F] | tds[0x4890] << 8, tds[0x143],
			((tds[0x488F] | tds[0x4890] << 8) - 1) / 7 * 7 + tds[0x143]])
	var ok: bool = tw != null and b.adv_battle_end == -1 and tw.fault == ""
	if tw != null:
		var on_map := 0
		var spotted := 0
		for u in 255:
			if tw.active(u):
				on_map += 1
				if tw.ub(u, 0) & 0x10:
					spotted += 1
		var views := 0
		for f in tw.F:
			if f & 0x0C:
				views += 1
		print("adv_battle_start: end %d, mission %d, active %d, spotted %d, hexes in view %d, random 0x%04X -> 0x%04X, fault '%s'" % [
			b.adv_battle_end, b.adv_tactics_ds[0x143], on_map, spotted, views, seed_before,
			tw.ds[0x90] | tw.ds[0x91] << 8, tw.fault])
		ok = ok and on_map > 0 and views > 0
		# the mission's start hour (its record's +0x222) reaches the battle, a save's turn its resume
		var hour: int = Brief3._g16(tw.static_mem[0x506638], 0x19)
		var again: PackedByteArray = b.adv_tactics_ds.duplicate()
		var turn_was := tw.mission_turn
		tw.mission_turn = 0x123
		Brief3.tactics_image_put(tw, again)
		tw.mission_turn = turn_was
		var back: Pd2World = root.get_node("GameData").adv_tactics_world(b.campaign, again)
		print("adv_battle_start: start hour 0x%X (the record's 0x%X), a save's turn 0x%X read back, hour 0x%X" % [tw.start_time,
				hour, back.mission_turn, back.start_time])
		ok = ok and hour != 0 and tw.start_time == hour and back.mission_turn == 0x123 and back.start_time == hour
		var sides := {}
		for u in 255:
			if tw.active(u):
				sides[tw.ub(u, 0x36)] = sides.get(tw.ub(u, 0x36), 0) + 1
		print("adv_battle_start: active units by +0x36 ", sides)
		# the turn loop (Turn.battle_turns_pc98): the player's turn passed twice, then 0xC0
		var hk = b.adv_tactics_hooks
		var ph := ProbeHooks.new()
		ph.inner = hk
		var st := {"flight": 0, "selected": -1, "autosave": 0}
		var code := Turn.battle_turns_pc98(tw, b.adv_tactics_rng, ph, b.adv_tactics_debug, st)
		var left := 0
		for u in 255:
			if tw.active(u):
				left += 1
		print("adv_battle_start: loop code 0x%X after %d player turns, %d turn hooks, active %d, fault '%s'" % [
				code, ph.players, ph.hooks_run, left, tw.fault])
		# with no player unit on the map (no sortie planned here) p3m1's stage 1 ends it (0x82);
		# with some, the scripted turns end with 0xC0
		var none_side0: bool = not sides.has(0)
		ok = ok and tw.fault == "" and (code == 0x82 and none_side0 or code == 0xC0 and ph.players == 3)
		# the battle's save and resume: the state file for slot 0 written on user://adv
		# (KEMURInn.dat, removed after), the F layer changed, DS:0x4895 = 1, the resume's start
		var kn := Brief3.kemuri_name_pc98(tw, 0)
		var kp := "user://adv".path_join(kn)
		var had := FileAccess.file_exists(kp)
		var wr: int = hk.state(0, 0)
		var saved := tw.F.duplicate()
		for i in tw.F.size():
			tw.F[i] ^= 0x40
		tw.ds[0x94] = 1
		tw.ds[0xF2] = 0                  # 1476:8B, as _adv_battle_start
		var rc := Turn.resume_start_pc98(tw, hk)
		var same_f := tw.F == saved
		print("adv_battle_start: %s written %d, resume %d, DS:0x4895 %d, F restored %s, fault '%s'" % [
				kn, wr, rc, tw.ds[0x94], same_f, tw.fault])
		ok = ok and wr == 1 and rc == -1 and tw.ds[0x94] == 0 and same_f and tw.fault == ""
		if not had:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(kp))
	print("adv_battle_start ", "ok" if ok else "FAILED")
	quit(0 if ok else 1)

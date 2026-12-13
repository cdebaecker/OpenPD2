extends SceneTree
## Advanced part 3, a new campaign: BRIEFn's hand-over (battle._adv_to_tactics(0)) into
## TACTICSn's battle start (battle._adv_battle_start: the map load, Turn.battle_start_pc98).
## Prints the end code, the units on the map and the random state carried in the block.
## godot --headless --path engine/godot -s tests/adv_battle_start.gd

func _init() -> void:
	await process_frame
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_battle_start: no import")
		quit(1)
		return
	var scene = load("res://ui/battle.tscn")
	var b = scene.instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	var seed_before: int = b.w.ds[0x90] | b.w.ds[0x91] << 8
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
	print("adv_battle_start ", "ok" if ok else "FAILED")
	quit(0 if ok else 1)

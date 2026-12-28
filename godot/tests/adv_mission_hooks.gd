extends SceneTree
## Advanced part 3: the mission scripts' windows in the battle scene (battle.AdvMissionHooks):
## the radio (a portrait, a line with a call sign, the windows closed), the notes, the
## question, the view's scroll and refresh, and the flight turn through the PC-98 engine,
## then each mission's turn hook (stages 0, 1) on the started battle. auto_react: nothing
## waits. Prints what was said and the radar's state; fails on a fault or a script error.
## godot --headless --path engine/godot -s tests/adv_mission_hooks.gd

func _init() -> void:
	await process_frame
	var bw: Pd2World = root.get_node("GameData").adv_brief3_world(3)
	if bw == null:
		print("adv_mission_hooks: no import")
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
	b.adv_loop = false
	b._adv_to_tactics(0)
	var tw: Pd2World = b.adv_tactics_w
	if tw == null or b.adv_battle_end != -1:
		print("adv_mission_hooks: no start (end %d), block +0x4E 0x%X, said %s" % [b.adv_battle_end, tw.ds[0x4E] if tw else -1, lines])
		quit(1)
		return
	b.auto_react = true
	b.w = tw                              # (as _adv_battle_scene: TACTICS's world in the scene)
	b._scene_setup(false)                 # (the scene's map and view)
	b.view_w = null
	await process_frame
	var rng: Pd2Random = b.adv_tactics_rng
	var hk = load("res://ui/battle.gd").AdvMissionHooks.new(tw, b)
	var radar0: int = tw.radar
	hk.talk(0x15, 0xA)
	var radar1: int = tw.radar
	hk.text(0xA1, 0xA, [["sign", 0]])
	hk.text(0xA7, 0xA, [["name", 1], ["name2", 1], ["rank", 3]])
	hk.wait()
	hk.line2(0x84)
	var q: int = hk.confirm(0x87, 15)
	hk.scroll(30, 30)
	var view: Array = b.adv_tactics_st.get("view", [])
	hk.refresh()
	var radar2: int = tw.radar
	var ft := AdvScripts._flight_turn(tw, rng, hk)
	await process_frame
	print("adv_mission_hooks: radar %d -> %d (talk) -> %d (refresh), question %d, view %s, flight turn %d, fault '%s'" % [
			radar0, radar1, radar2, q, view, ft, tw.fault])
	var ok: bool = radar1 == 1 and radar2 == 0 and q == 0 and tw.fault == ""
	for m in [1, 2, 3]:
		for stage in [0, 1]:
			var res: Variant = AdvScripts.run(tw, rng, m, "turn", hk, stage, Turn.TACTICS_TURN_STACK.get(stage, 0))
			print("  mission %d turn %d: %s, fault '%s'" % [m, stage, str(res), tw.fault])
			ok = ok and tw.fault == ""
			tw.fault = ""
		var o: Variant = AdvScripts.run(tw, rng, m, "over", hk)
		print("  mission %d over: %s" % [m, str(o)])
	# a unit with no machine (-1): its class from the DS block's +0xD6 (verify_pc98_p3 class)
	var mc := tw.ub(253, 0xC)
	var d6 := tw.ds[0xD6]
	tw.setb(253, 0xC, 0xFF)
	for e in [[0x10, 0], [0x36, 1], [0x29, 3], [0x02, 2]]:
		tw.ds[0xD6] = e[0]
		ok = ok and AdvScripts.unit_class(tw, 253) == e[1] and tw.fault == ""
	tw.ds[0xD6] = d6
	tw.setb(253, 0xC, mc)
	tw.bombs[0] = 30                      # (a charge going off at (30, 30), its blast hook run)
	tw.bombs[1] = 30
	tw.bombs[2] = 1
	tw.bombs[3] = 1
	var be := AdvScripts.timed_explosives_pc98(tw, rng, 1, hk)
	var turn0 := tw.mission_turn
	var k0 := -1                          # (group 0 flying, group 1 of one unit on the map ready to land)
	for k in 64:
		if tw.ub(k, 0xD) and tw.ub(k, 0) & 4 and not tw.ub(k, 0) & 1:
			k0 = k
			break
	if k0 == -1:
		k0 = 0
		tw.units[0] = tw.units[0] | 4
		tw.units[0xD] = 100
	AdvScripts.setG(tw, 0, 5, 1)
	AdvScripts.setG(tw, 0, 6, k0)
	for i in range(1, 16):
		AdvScripts.setG(tw, 0, 6 + i, 0xFF)
	AdvScripts.setG(tw, 0, 3, 0)
	AdvScripts.setG(tw, 0, 2, 0)
	AdvScripts.setG(tw, 1, 5, 1)
	AdvScripts.setG(tw, 1, 6, k0)
	for i in range(1, 16):
		AdvScripts.setG(tw, 1, 6 + i, 0xFF)
	AdvScripts.setG(tw, 1, 2, 0x20)
	tw.set_ds8(0x50ADF2, 0)
	var sw := AdvScripts.speech_window_pc98(tw, rng, 1, hk)
	print("adv_mission_hooks: explosives %d (entry 0 now %d), speech window %d, mission turn %d -> %d, end code 0x%X, fault '%s'" % [
			be, tw.bombs[0], sw, turn0, tw.mission_turn, tw.ds8(0x50ADF2), tw.fault])
	ok = ok and tw.fault == "" and tw.bombs[0] == 0xFF and sw == 1
	await process_frame
	b._buzz()                             # (the PC-98 buzzer's sound, built and played once)
	var wav = b._buzzer.stream if b._buzzer else null
	print("adv_mission_hooks: buzzer %s, %d samples" % [wav != null, wav.data.size() if wav else 0])
	ok = ok and wav != null and wav.data.size() == int(22050 * 3 / b.PC98_VSYNC_HZ)
	print("adv_mission_hooks: said %s" % [lines.slice(0, 12)])
	print("adv_mission_hooks " + ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)

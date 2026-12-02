extends SceneTree
## The computer's units of a mission right after its load (no sortie): godot --path
## engine/godot -s tests/enemy_count.gd -- <campaign> <chunk>; by +0x36 and +0 bits 2 / 3,
## on the map (x not 0xFF) or not, and active (0x482FD0)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = args[0]
	b.mission_index = int(args[1])
	b.sortie_window = false
	root.add_child(b)
	for i in 10:
		await process_frame
	var w = b.w
	var by := {}
	var act := 0
	for k in range(40, 254):
		if w.sb(k, 0x36) < 3:
			continue
		var key := "side %d flags %d %s" % [w.sb(k, 0x36), w.ub(k, 0) & 0xD, "map" if w.ub(k, 9) != 0xFF else "off"]
		by[key] = by.get(key, 0) + 1
		if w.active(k):
			act += 1
	print("%s %s: script %d, turn %d, active %d; %s" % [args[0], args[1], b.script_no, w.mission_turn, act, str(by)])
	quit(0)

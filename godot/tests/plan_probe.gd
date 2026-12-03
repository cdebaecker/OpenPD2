extends SceneTree
## A mission's operation plan (Plan, 0x443F60) right after its load: godot --path
## engine/godot -s tests/plan_probe.gd -- <campaign> <chunk>; for each group of button 1's
## list its type (+0x21), time (+0x1D), target (+0x1A / +0x1B) and site (+0x1F), and the
## types button 3 offers with their kind and times (Plan.rows_types / times)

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
	print("%s %s: script %d, turn %d, scenario %d B, sites A %s B %s" % [args[0], args[1], b.script_no, w.mission_turn,
		w.scenario.size(), str(Plan.sites(w, Plan.SITES_A)), str(Plan.sites(w, Plan.SITES_B))])
	for base in [Plan.SITES_A, Plan.SITES_B]:
		var pts := []
		for i in 8:
			pts.append("%d:(%d,%d)" % [i, w.ds16(base + 4 * i), w.ds16(base + 4 * i + 2)])
		print("  sites %s: %s" % ["A" if base == Plan.SITES_A else "B", " ".join(pts)])
	for g in Plan.rows_groups(w):
		var t: int = Flight.gb(w, g, 0x21)
		print("  group %d: +2 0x%02X members %d type 0x%02X kind %d time %d target (%d,%d) site %d at (%d,%d)" % [g,
			Flight.gb(w, g, 2), Flight.gb(w, g, 5), t, Plan.kind(w, g), Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8,
			Flight.gb(w, g, 0x1A), Flight.gb(w, g, 0x1B), Flight.gb(w, g, 0x1F), Flight.gb(w, g, 0x16), Flight.gb(w, g, 0x17)])
		for ty in Plan.rows_types(w, g):
			var e: int = Plan.entry(ty)
			var first: int = Plan._rec16(w, e + 0x16)
			var last: int = Plan._rec16(w, e + 0x18)
			print("    type %d: kind %d, +0x1B %d, times %d..%d" % [ty, Plan._rec(w, e + 0x1A), Plan._rec(w, e + 0x1B), first, last])
	quit(0)

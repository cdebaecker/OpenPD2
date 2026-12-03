extends SceneTree
## A mission's sortie as the scenario select gives it: godot --path engine/godot -s
## tests/sortie_probe.gd -- <campaign> <chunk>. Each formable group (+2 bit 0) with its
## members; each free pilot (Campaign.sortie_open's pool, DS+2) with ground / air (+3) and
## machine (+0xC); the machine stock (Equipment.STOCK_MACH) with each machine's class and
## record bytes +2 (its condition), +9 (carries), +0xA (needs), +0x17 (pockets)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = args[0]
	b.mission_index = int(args[1])
	b.sortie_window = false
	b.auto_react = false
	root.add_child(b)
	for i in 10:
		await process_frame
	var w = b.w.duplicate_world()
	Campaign.sortie_open(w)
	print("%s %s: script %d" % [args[0], args[1], b.script_no])
	for g in 20:
		if Flight.gb(w, g, 2) & 1:
			var mem := []
			for i in Flight.gb(w, g, 5):
				mem.append(Flight.gb(w, g, 6 + i))
			print("  group %d: +2 0x%02X +3 0x%02X type 0x%02X members %s" % [g, Flight.gb(w, g, 2), Flight.gb(w, g, 3),
				Flight.gb(w, g, 0x21), str(mem)])
	var pool := []
	for i in w.crew_pool_n:
		var k: int = w.ds[2 + i]
		var m := Campaign._machine(w, k)
		pool.append("%d %s %s m%d %s" % [k, b.crew_name(k), "air" if w.cb(k, 3) else "gnd", m, b.machine_name(m) if m >= 0 else "-"])
	print("  pool (%d):" % w.crew_pool_n)
	for p in pool:
		print("    " + p)
	print("  machines (stock > 0 or held):")
	for m in 32:
		var rec := Equipment.MACHS + 31 * m
		var n: int = w.mem8(Equipment.STOCK_MACH + m)
		print("    m%d %s: stock %d, class %d, +2 %d, +9 %d, +0xA %d, +0x17 %d, +0x1C %d, +0x1E %d" % [m, b.machine_name(m), n,
			Flight._machine_class(w, m), w.mem8(rec + 2), w.mem8(rec + 9), w.mem8(rec + 0xA), w.mem8(rec + 0x17),
			w.mem8(rec + 0x1C), w.mem8(rec + 0x1E)])
		if n > 0:
			var bs := []
			for f in 31:
				bs.append("%02X" % w.mem8(rec + f))
			print("      record " + " ".join(bs))
	quit(0)

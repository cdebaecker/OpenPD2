extends SceneTree
## The Options' "Fix bugs" (Pd2World.fix_bugs; notes/engine-choices.md lists the fixes by id):
## each case run with the flag off (the original's bug, as the fixtures have it) and on.
## godot --headless --path engine/godot -s tests/fix_bugs.gd

const MAP := 72
const G0 := 255 * 55
var ok := true
var GD
var SF


func check(id: String, off: Variant, off_want: Variant, on: Variant, on_want: Variant) -> void:
	var good: bool = off == off_want and on == on_want
	print("%-4s %s: off %s, on %s%s" % [id, "ok" if good else "BAD", off, on,
			"" if good else " (wanted %s / %s)" % [off_want, on_want]])
	ok = ok and good


## a world of the campaign's tables, flat (height 40), with groups emptied
func world(fix: bool, pc98 := false) -> Pd2World:
	var t = GD.tables("adv3" if pc98 else "dash")
	var tr := PackedByteArray()
	tr.resize(1200)
	var w := Pd2World.new(t.machines, t.launchers, t.ammo, tr, 255)
	w.n_units = 254
	w.pc98 = pc98
	var img: Array = t.get("data_image", [])
	if img.size() == 2:
		w.static_mem[img[0]] = img[1]
	w.fix_bugs = fix
	w.H.fill(40)
	w.O = PackedByteArray()
	w.O.resize(MAP * MAP)
	w.map_chg = t.get("map_chg", [])
	for k in 255:
		w.setb(k, 0x36, 3 if k >= 40 else 0)
		w.setb(k, 0x34, 0xFF)
		w.setb(k, 9, 0xFF)
		w.setb(k, 0xB, k & 63)
		w.setb(k, 0xC, 0xFF)
		for s in 6:
			w.setb(k, 0xF + 2 * s, 0xFF)
		for p in 12:
			w.setb(k, 0x1B + 2 * p, 0xFF)
	for g in 64:
		for i in 16:
			w.groups[35 * g + 6 + i] = 0xFF
	return w


func put(w: Pd2World, k: int, x: int, y: int, machine := 0) -> void:
	w.setb(k, 0, 0x0C)
	w.setb(k, 9, x)
	w.setb(k, 10, y)
	w.setb(k, 0xD, 100)
	w.setb(k, 0xC, machine)
	w.O[x + MAP * y] = k + 1


func join(w: Pd2World, g: int, ks: Array) -> void:
	for i in ks.size():
		w.groups[35 * g + 6 + i] = ks[i]
	w.groups[35 * g + 5] = ks.size()


## B9's landing melee, always the same end
class LostDrop extends Drop.Hooks:
	var res := 2
	var fights := 0

	func melee(_a: int, _b: int) -> int:
		fights += 1
		return res


## run fn(fix) for both settings: [off, on]
func both(fn: Callable) -> Array:
	return [fn.call(false), fn.call(true)]


func _init() -> void:
	await process_frame
	GD = root.get_node("GameData")
	SF = load("res://ui/save_files.gd")
	_combat()
	_missions()
	_advanced()
	_adv_part1()
	_adv_part2()
	_ai()
	_display()
	_saves()
	print("fix bugs: %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


func _combat() -> void:
	# B1: an attacker with two strikes never gets a third
	var b1 := func(fix: bool) -> int:
		var most := 0
		for seed_ in 300:
			var w := world(fix)
			put(w, 0, 10, 10)
			put(w, 50, 11, 10)
			w.setb(0, 1, 0x80)
			w.setb(0, 2, 2)
			w.crew[0xC] = 0
			w.setb(50, 0xD, 200)
			w.setb(0, 0xD, 200)
			Melee.melee(w, Pd2Random.new(seed_), 0, 50)
			var n := 0
			for e in w.events:
				if e[1] == 0 and e[2] == "CC" and e[3] == 1:
					n += 1
			most = maxi(most, n)
		return most
	var r := both(b1)
	check("B1", r[0] > 2, true, r[1], 2)
	# B2: the defender's kill counted under the attacker's machine type
	var b2 := func(fix: bool) -> Array:
		for seed_ in 300:
			var w := world(fix)
			put(w, 40, 10, 10, 1)
			put(w, 0, 11, 10, 2)
			w.records[31 * 1] = (w.records[31 * 1] & 0xF0) | 6      # (column 1)
			w.records[31 * 2] = w.records[31 * 2] & 0xF0             # (column 0)
			w.setb(40, 0xD, 1)
			w.setb(0, 0xD, 200)
			w.crew[15] = 0
			w.crew[16 * 40 + 15] = 0xFF
			if Melee.melee(w, Pd2Random.new(seed_), 40, 0) == 2:
				return [w.combat[0], w.combat[1]]
		return []
	r = both(b2)
	check("B2", r[0], [1, 0], r[1], [0, 1])
	# B4: near sight does not depend on the column: the same ground a column further
	var b4 := func(fix: bool) -> int:
		var differ := 0
		for seed_ in 400:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_
			var hs := []
			for i in 49:
				hs.append(rng.randi_range(30, 33))
			var ty := 20 + seed_ % 2
			var d: Vector2i = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1), Vector2i(-1, 2), Vector2i(0, -2), Vector2i(-2, 0)][rng.randi_range(0, 5)]
			var seen := []
			for tx in [20, 21]:
				var w := world(fix)
				for i in 49:
					w.H[tx - 3 + i % 7 + MAP * (ty - 3 + i / 7)] = hs[i]
				put(w, 0, tx, ty)
				put(w, 50, tx + d.x, ty + d.y)
				seen.append(Sight.near_sight(w, 50, 0))
			if seen[0] != seen[1]:
				differ += 1
		return differ
	r = both(b4)
	check("B4", r[0] > 0, true, r[1], 0)
	# B5: the armament screen's undo with a magazine in pocket 6
	var b5 := func(fix: bool) -> int:
		var w := world(fix)
		put(w, 0, 10, 10, 1)
		w.setb(0, 0xF, 3)
		w.setb(0, 0x10, 6)
		w.setb(0, 0x1B + 12, 5)
		w.crew[5] = 0xFF
		for a in range(Equipment.STOCK_MACH, Equipment.STOCK_AMMO + 96):
			w.mem_write(a, 10)
		Equipment.screen(w, 0, Equipment.Hooks.new(), ["clear", "undo"])
		var d := 0
		for a in range(Equipment.STOCK_MACH, Equipment.STOCK_AMMO + 96):
			d += absi(w.mem8(a) - 10)
		return d if w.pocket_ammo(0, 6) == 5 and w.launcher_id(0, 0) == 3 else -1
	r = both(b5)
	check("B5", r[0], 1, r[1], 0)
	# B5a: the same undo on BRIEFn's armament screen (stripped, then out: "undo?" yes)
	var b5a := func(fix: bool) -> int:
		var w := world(fix, true)
		put(w, 0, 10, 10, 1)
		w.setb(0, 0xF, 3)
		w.setb(0, 0x10, 6)
		w.setb(0, 0x1B + 12, 5)
		w.crew[5] = 0xFF
		w.stock.resize(224)
		w.stock.fill(10)
		Brief3.equipment_screen(w, 0, Yes.new(), [3, 5])
		var d := 0
		for a in range(Equipment.STOCK_MACH, Equipment.STOCK_AMMO + 96):
			d += absi(w.mem8(a) - 10)
		return d if w.pocket_ammo(0, 6) == 5 and w.launcher_id(0, 0) == 3 else -1
	r = both(b5a)
	check("B5a", r[0], 1, r[1], 0)
	# B6: a launcher handed to a unit whose pockets are full
	var b6 := func(fix: bool) -> Array:
		var w := world(fix)
		put(w, 0, 10, 10)
		put(w, 1, 11, 10)
		w.setb(0, 0xF + 4, 3)
		w.setb(0, 0x10 + 4, 2)
		w.setb(0, 0x1B + 4, 9)
		for p in 12:
			w.setb(1, 0x1B + 2 * p, 7)
		return [Pockets.hand_over_transfer(w, 0, 2, 1), w.pocket_ammo(1, 0), w.pocket_ammo(0, 2)]
	r = both(b6)
	check("B6", r[0], [1, 9, -1], r[1], [-1, 7, 9])
	# B7: one sensor thrown fills one entry
	var ammo9 := -1
	var wt := world(false)
	for a in 96:
		if wt.ammo(a, 8) & 15 == 9:
			ammo9 = a
			break
	for pc in [false, true]:
		var b7 := func(fix: bool) -> int:
			var w := world(fix, pc)
			put(w, 0, 20, 20, 1)
			w.setb(0, 0x1B, ammo9)
			w.setb(0, 0x1C, 3)
			w.sensors.fill(0)
			if pc:
				var h := ClickAt.new()
				h.at = Vector2i(21, 20)
				Item.command_pc98(w, Pd2Random.new(1), 0, 0, 1, h)
			else:
				Item.command(w, Pd2Random.new(1), 0, 0, 1, 21, 20)
			var n := 0
			for i in 42:
				if w.sensors[4 * i] == 21:
					n += 1
			return n
		r = both(b7)
		check("B7" + ("a" if pc else ""), r[0], 21, r[1], 1)
	# B8: REPORT's refill of slot 1's magazine in pocket 2
	var b8 := func(fix: bool) -> int:
		var ds := PackedByteArray()
		ds.resize(0x10000)
		ds[0x47DB] = 1
		for i in 64:
			ds[0x186 + 16 * i + 5] = 0xFF
			ds[0x186 + 16 * i + 2] = 9
			for f in 6:
				ds[0x6E5 + 55 * i + 0xF + 2 * f] = 0xFF
			for f in 12:
				ds[0x6E5 + 55 * i + 0x1B + 2 * f] = 0xFF
		ds[0x186 + 16 * 3 + 2] = 0
		var u := 0x6E5 + 55 * 3
		ds[0x5282 + 11 * 5] = 9
		ds[0x5282 + 11 * 7] = 4
		ds[u + 0xF + 2] = 8
		ds[u + 0x10 + 2] = 2
		ds[u + 0x1B + 4] = 5
		ds[u + 0x1C + 4] = 1
		ds[u + 0x1B + 2] = 7
		var h := Report3.Hooks.new()
		h.fix_bugs = fix
		Report3.next_mission(ds, h)
		return ds[u + 0x1C + 2 * 7] if ds[u + 0x1B + 2 * 7] == 5 else -1
	r = both(b8)
	check("B8", r[0], 1, r[1], 9)
	# B9: a passenger lost as it lands: another unit on the called hex keeps its place on the map; with nobody there, or
	# itself, the hex is emptied; the defender lost too, on that hex, leaves it
	for pc in [false, true]:
		var b9 := func(fix: bool) -> Array:
			var out := []
			for c in [[2, 100, 30, 31], [3, 100, 30, 31], [2, -1, 30, 31], [2, 10, 30, 31], [3, 100, 30, 30]]:
				var w := world(fix, pc)
				w.crew[16 * 10 + 5] = 0xFF
				w.T.resize(MAP * MAP)
				for i in range(500, 1200):                # (all ground passable)
					w.terrain[i] = 1
				put(w, 101, 30, c[3])
				if c[1] == 100 and c[3] != 30:
					put(w, 100, 30, 30)
				put(w, 10, 30, 30)
				w.setb(10, 0, 4)
				w.O[30 + MAP * 30] = c[1] + 1 if c[3] != 30 else 102
				var hk := LostDrop.new()
				hk.res = c[0]
				Drop.drop_unit(w, Pd2Random.new(1), 10, 30, c[3], 2, hk)
				out.append([hk.fights, w.ub(10, 0) & 1, w.O[30 + MAP * 30], w.O[30 + MAP * 31]])
			return out
		r = both(b9)
		check("B9" + ("a" if pc else ""), r[0], [[1, 1, 0, 102], [1, 1, 0, 0], [1, 1, 0, 102], [1, 1, 0, 102], [1, 1, 0, 0]],
				r[1], [[1, 1, 101, 102], [1, 1, 101, 0], [1, 1, 0, 102], [1, 1, 0, 102], [1, 1, 0, 0]])


class Yes extends Brief3.ArmHooks:
	func ask(_msg: int, _default: int) -> int:
		return 1


class ClickAt extends Item.CmdHooks:
	var at: Vector2i

	func click() -> Variant:
		return at


class Said extends MissionScripts.Hooks:
	var ids := []

	func message(msg: int, _args := []) -> int:
		ids.append(msg)
		return 0

	func line(msg: int, _args := []) -> int:
		ids.append(msg)
		return 0

	func dialog(_msg: int, _args: Array, _c: int) -> int:
		return 0

	func box(msg: int, _args: Array, _k: int) -> int:
		ids.append(msg)
		return 1


class Radio extends Flight.Hooks:
	var said := {}

	func radio_say(msg: int, args: Array, _k: Variant) -> int:
		said[msg] = args
		return 0


func _missions() -> void:
	# M1: the indoor search beside a building, and away from one (missions 1 and 3)
	for no in [1, 3]:
		var m1 := func(fix: bool) -> Array:
			var out := []
			for near in [true, false]:
				var w := world(fix)
				put(w, 0, 20, 20)
				w.setb(0, 0xE, 50)
				w.terrain[5] = 7
				if near:
					for p in Ai.spiral(20, 20, 1):
						w.T[p.x + MAP * p.y] = 5
				var h := Said.new()
				if no == 1:
					MissionScripts.m01_command(w, 0, h)
				else:
					MissionScripts.m03_command(w, Pd2Random.new(1), 0, h)
				out.append(h.ids[-1])
			return out
		var q := both(m1)
		check("M1." + str(no), q[0], [0xA8, 0xA8], q[1], [0xA7, 0xA8])
	# M2: mission 12, after site 2's blast: group 26's member moves though group 21 is empty
	var m2 := func(fix: bool) -> Array:
		var w := world(fix)
		w.set_ds8(0x50AD52, 2)
		w.set_ds8(0x50AD53, 1)
		put(w, 60, 5, 5)
		join(w, 26, [60])
		w.setb(60, 0x1B, 12)                     # (a round left: no other destination given)
		w.setb(60, 0x1C, 1)
		w.setb(60, 7, 1)
		w.setb(60, 8, 1)
		var h := Said.new()
		h.flight = Radio.new()
		MissionScripts.m12_turn(w, Pd2Random.new(1), 1, h)
		return [w.ub(60, 7) in [0x36, 0x37], w.ub(60, 8)]
	var r := both(m2)
	check("M2", r[0], [false, 1], r[1], [true, 0x2C])
	# M3: mission 13's pursuers head for the hex of unit 0x2F
	var m3 := func(fix: bool) -> Vector2i:
		var w := world(fix)
		put(w, 0x2F, 30, 12)
		put(w, 60, 5, 5)
		join(w, 0x15, [60])
		w.setb(60, 7, 1)
		w.setb(60, 8, 2)
		MissionScripts.m13_chase(w)
		return Vector2i(w.ub(60, 7), w.ub(60, 8))
	r = both(m3)
	check("M3", r[0], Vector2i(12, 2), r[1], Vector2i(30, 12))
	# M4: the third charge on bridge A marks its point; M5: a broken wall refuses a charge
	var m4 := func(fix: bool) -> Array:
		var w := world(fix)
		var x := MissionScripts.static_s16(w, 0x51CA50)
		var y := MissionScripts.static_s16(w, 0x51CA52)
		put(w, 0, x, y)
		w.set_ds8(0x50AD50, 0xC0)
		var h := Said.new()
		var code := MissionScripts.m15_bomb_rule(w, 0, h)
		return [code, w.ds8(0x50AD4E + 2 * 0x19) & 1]
	r = both(m4)
	check("M4", r[0], [0x15, 0], r[1], [0x15, 1])
	for e in [[0x33, 0x1B, 0x50, 3], [0x34, 0x1C, 0x50, 3], [0x33, 0x1D, 0x50, 3], [0x11, 0x23, 0x52, 4],
			[0x12, 0x24, 0x52, 4], [0x11, 0x25, 0x52, 4], [0x34, 0x28, 0x50, 5], [0x13, 0x1C, 0x52, 6]]:
		var m5 := func(fix: bool) -> Array:
			var w := world(fix)
			put(w, 0, e[0], e[1])
			w.set_ds8(0x50AD00 + int(e[2]), 1)
			var h := Said.new()
			var before := MissionScripts.m15_bomb_rule(w, 0, h)
			w.bombs[4] = e[0]
			w.bombs[5] = e[1]
			MissionScripts.m15_bomb(w, Pd2Random.new(1), 1, h)
			return [before, MissionScripts.m15_bomb_rule(w, 0, h)]
		r = both(m5)
		check("M5", r[0], [e[3], e[3]], r[1], [e[3], -1])
	# M6: mission 17's group 23 sent with its own flags
	var m6 := func(fix: bool) -> Array:
		var w := world(fix)
		for grp in [23, 26]:
			w.groups[35 * grp + 2] = 0x20
		var ks := range(100, 106)
		for k in ks:
			put(w, k, 10 + k - 100, 50)
		join(w, 0x15, ks)
		w.set_ds8(0x50AD70, 0)
		var h := Said.new()
		h.flight = Radio.new()
		MissionScripts.m17_turn(w, Pd2Random.new(1), 1, h)
		return [w.groups[35 * 23 + 2], w.groups[35 * 26 + 2]]
	r = both(m6)
	check("M6", r[0], [0x20, 0x10], r[1], [0x10, 0x20])


class AdvLog extends AdvScripts.Hooks:
	var blasts := []

	func explosion(x: int, y: int) -> void:
		blasts.append(Vector2i(x, y))


func _advanced() -> void:
	# M7: the second speaker when group 0 has only the caller, or is dead
	var m7 := func(fix: bool) -> Array:
		var w := world(fix, true)
		for k in [3, 7, 9]:
			put(w, k, 10 + k, 10)
		join(w, 0, [3])
		join(w, 2, [7, 9])
		var a := AdvScripts._p3m1_second_of(w, 3, 0)
		w.setb(3, 0xD, 0)
		return [a, AdvScripts._p3m1_second_of(w, 7, 0)]
	var r := both(m7)
	check("M7", r[0], [0xFF, 0], r[1], [7, 9])
	# M8 / M9: part 3 mission 2's come-back, with group 23 full (machine 99: no template)
	var m8 := func(fix: bool, machine := 15) -> Array:
		var w := world(fix, true)
		var en := PackedByteArray()
		for j in 18:
			for v in [20 + j, 30]:
				en.append_array([v, 0])
		var sites := PackedByteArray([0, 0, 0, 0, 40, 0, 10, 0, 42, 0, 10, 0, 44, 0, 10, 0])
		var tp := PackedByteArray()
		tp.resize(55 * 7)
		for j in 7:
			tp[55 * j + 0xC] = 10 + j
		w.pc98_static = {AdvScripts.P3M2_ENTRIES: en, AdvScripts.P3M2_SITES: sites, AdvScripts.P3M2_TEMPLATES: tp}
		w.groups[35 * 23 + 5] = 16
		for i in 16:
			w.groups[35 * 23 + 6 + i] = 100
		for k in range(40, 58):
			w.setb(k, 0, 1)
			w.setb(k, 0xC, machine)          # (15: template 5, the game goes on from entry 6)
		AdvScripts._p3m2_reinforce(w)
		var at := []
		for k in range(40, 58):
			if not w.ub(k, 0) & 1:
				at.append(w.ub(k, 7) - 20)
		return [at, w.groups[35 * 24 + 5]]
	r = both(m8)
	check("M8", r[0][0], [0, 6, 6], r[1][0], [0, 1, 2])
	check("M9", r[0][1], 0, r[1][1], 3)
	r = both(m8.bind(99))
	check("M8b", r[0][0], [0, 8, 8], r[1][0], [0, 1, 2])
	# M10: the second zone sends group 29, not 28 twice
	var m10 := func(fix: bool) -> Array:
		var w := world(fix, true)
		put(w, 0, 0x28, 0x1E)
		w.set_ds8(0x50AD4E, 1)
		for s in 3:
			w.set_ds8(0x50AD51 + 2 * s, 1)
		AdvScripts.p3m2_turn(w, Pd2Random.new(1), 1, AdvLog.new())
		return [w.groups[35 * 28 + 0x1C], w.groups[35 * 29 + 0x1C]]
	r = both(m10)
	check("M10", r[0], [0x32, 0], r[1], [0x28, 0x32])
	# M11: the water rising over a shore hex; M12: the blast's seven hexes
	var m11 := func(fix: bool) -> int:
		var w := world(fix, true)
		w.map_chg = [PackedByteArray([20, 20, 1, 0x1F])]
		put(w, 0, 20, 20)
		w.H[20 + MAP * 20] = 0x1E
		AdvScripts.p3m3_patch(w, AdvLog.new(), 0, 1)
		return w.ub(0, 0) & 1
	r = both(m11)
	check("M11", r[0], 0, r[1], 1)
	var m12 := func(fix: bool) -> Array:
		var w := world(fix, true)
		var st := PackedByteArray()
		for s in 11:
			st.append_array([20, 0, 20, 0])
		w.pc98_static = {AdvScripts.P3M3_SITES: st}
		var h := AdvLog.new()
		AdvScripts._p3m3_charge(w, Pd2Random.new(1), 1, h)
		var c: Vector2i = h.blasts[0]
		var around := true
		for d in 6:
			around = around and MissionScripts.hex_step(c.x, c.y, d) in h.blasts
		return [h.blasts.size(), around]
	r = both(m12)
	check("M12", r[0], [6, false], r[1], [7, true])
	# M13: the opening's second speaker, from groups 0, 2, 4
	var m13 := func(fix: bool) -> int:
		var w := world(fix, true)
		for k in [5, 8]:
			put(w, k, 10 + k, 10)
		join(w, 0, [5])
		join(w, 2, [8])
		return AdvScripts._p3m3_second(w, 5)
	r = both(m13)
	check("M13", r[0], 0xFF, r[1], 8)
	# M14: every unit sent to a charge that exists
	var m14 := func(fix: bool) -> bool:
		for seed_ in 20:
			var w := world(fix, true)
			var pts := [Vector2i(9, 36), Vector2i(25, 35), Vector2i(41, 31)]
			AdvScripts._p3m3_to_charges(w, Pd2Random.new(seed_), pts)
			for k in range(46, 55):
				if not Vector2i(w.ub(k, 7), w.ub(k, 8)) in pts:
					return false
		return true
	r = both(m14)
	check("M14", r[0], false, r[1], true)
	# M15: the start check goes on past a group with a kind-7 requirement
	var m15 := func(fix: bool) -> Array:
		var w := world(fix, true)
		w.scenario = PackedByteArray()
		w.scenario.resize(548)
		w.scenario.fill(0xFF)
		w.scenario[7 + 0x1C] = 7                 # type 1: ten rounds 12
		w.scenario[7 + 2 * 0x1C] = 4             # type 2: a round 12
		put(w, 0, 10, 10, 0)
		for p in 12:
			w.setb(0, 0x1B + 2 * p, 12)
		w.records[0] = w.records[0] & 0xF0
		w.crew[3] = 9
		w.crew[16 * 20 + 3] = 9
		join(w, 0, [0])
		w.groups[0x21] = 1
		w.groups[35 * 10 + 0x21] = 2
		join(w, 10, [20])
		var b := Brief3.sortie_check(w, [], 1)
		return [b[0], b[1] if b.size() > 1 else -1]
	r = both(m15)
	check("M15", r[0][1] == 10, false, r[1], ["need", 10])
	# M16: the assault's defenders thin out, not the player's group 0
	var assault := func(fix: bool) -> Array:
		var w := world(fix)
		for g in [0, 53, 55]:
			w.groups[35 * g + 5] = 4
		w.groups[35 * 55 + 5] = 0
		var rng := Pd2Random.new(1, true)
		for i in 12:
			AdvPart1._p1m2_assault(w, rng)
		return [w.groups[5] < 4, w.groups[35 * 53 + 5] < 4]
	r = both(assault)
	check("M16", r[0], [true, false], r[1], [false, true])
	# M17: one group lent, two turns less (eight without the fix, P23)
	var loan := func(fix: bool) -> Array:
		var w := world(fix)
		w.play_safe = true
		w.ds[0x62] = 0x40 | 15 << 1
		w.groups[35 * 8 + 0x21] = 0x50
		w.groups[35 * 8 + 2] = 0x20
		AdvPart1._p1m2_loan(w, Pd2Random.new(1, true), AdvScripts.Hooks.new())
		return [w.ds[0x62] >> 1 & 0x1F, "P23" in "".join(w.safe_log)]
	r = both(loan)
	check("M17", r[0], [7, true], r[1], [13, false])


## part 1's and 2's scripts: the state block, a unit in play, a site list
const BLOCK := 0x50AD00


func in_play(w: Pd2World, k: int, x: int, y: int, side := 0) -> void:
	put(w, k, x, y)
	w.setb(k, 0x36, side)
	w.setb(k, 0x33, 0xFF)


func words(ps: Array) -> PackedByteArray:
	var b := PackedByteArray()
	for p in ps:
		b.append_array([p.x, 0, p.y, 0])
	return b


## how many of the units' crews are marked lost
func lost_of(w: Pd2World, ks: Array) -> int:
	return ks.filter(func(k: int) -> bool: return w.ucrew(k, 6) & 1 != 0).size()


class AdvSaid extends AdvScripts.Hooks:
	var said := []

	func text(msg: int, _colour: int, args := []) -> void:
		said.append([msg, args])


class RealTurn extends AdvScripts.Hooks:
	func flight_turn() -> Variant:               # (the engine's own)
		return null


func _adv_part1() -> void:
	# M18: the relief flies in transports of its own, the squads' one shot down or not
	var m18 := func(fix: bool) -> Array:
		var w := world(fix, true)
		w.setb(0x27, 0xC, 10)
		w.setb(0x27, 0, 5)                       # (shot down)
		w.setb(0x27, 0xD, 0)
		for k in [27, 28]:
			w.setb(k, 0xC, 0xFF)
		for g in [19, 21]:
			join(w, g, range(40 + 12 * (g / 21), 52 + 12 * (g / 21)) + [0x27, 0x27])
		AdvPart1._p1m1_hours(w)
		var out := []
		for g in [20, 22]:
			var k := w.groups[35 * g + 6]
			out.append([k, w.groups[35 * g + 7] == k, w.ub(k, 0xC), Flight.group_alive(w, g) > 0])
		return out
	var r := both(m18)
	check("M18", r[0], [[39, true, 10, false], [39, true, 10, false]], r[1], [[27, true, 10, true], [28, true, 10, true]])
	# M18a: 1-1's own data, unit 39 shot down as the main map opens: the relief lands and ends the mission, or never
	var m18a := func(fix: bool) -> bool:
		var w: Pd2World = GD.adv_brief3_world(1, 1)
		w.O.resize(MAP * MAP)
		w.fix_bugs = fix
		w.play_safe = true
		w.set_ds8(BLOCK + 0x4E, 0x41)
		w.set_ds8(BLOCK + 0x50, 0x41)
		w.set_ds8(BLOCK + 0x54, 1)
		w.fire_point = Vector2i(4, 4)
		in_play(w, 0, 20, 20)
		join(w, 0, [0])
		w.setb(0x27, 0, w.ub(0x27, 0) | 1)
		w.setb(0x27, 0xD, 0)
		var rng := Pd2Random.new(1, true)
		var h := RealTurn.new()
		for t in 60:
			AdvPart1.p1m1_turn(w, rng, 0, h)
			Drop.airdrop(w, rng)
			AdvPart1.p1m1_turn(w, rng, 1, h)
			if w.fault != "":
				print("fault ", w.fault)
			if w.ds8(BLOCK + 0xF2):
				return true
		return false
	r = both(m18a)
	check("M18a", r[0], false, r[1], true)
	# M19: 1-4 is not won while group 40 is there, and the player's group 22 is not the enemy's
	var m19 := func(fix: bool) -> Array:
		var out := []
		for g in [40, 22]:
			var w := world(fix, true)
			w.play_safe = true
			w.set_ds8(BLOCK + 0x4E, 1)
			in_play(w, 0, 20, 20)
			join(w, 0, [0])
			join(w, g, [100])
			AdvPart1.p1m4_turn(w, Pd2Random.new(1, true), 2, AdvScripts.Hooks.new())
			out.append(w.ds8(BLOCK + 0xF2))
		return out
	r = both(m19)
	check("M19", r[0], [0x80, 0], r[1], [0, 0x80])
	# M20: the ninth site's ruin is there again in a game taken up
	var m20 := func(fix: bool) -> int:
		var w := world(fix, true)
		w.set_ds8(BLOCK + 0x4E + 18, 1)
		AdvPart1.p1m5_redo(w, AdvScripts.Hooks.new())
		return w.T[46 + MAP * 23]
	r = both(m20)
	check("M20", r[0], 0, r[1], 0xFE)
	# M21: before the blast each unit makes for the nearest edge: west, east, north, south
	var m21 := func(fix: bool) -> Array:
		var w := world(fix, true)
		var at := [Vector2i(3, 30), Vector2i(67, 30), Vector2i(30, 3), Vector2i(30, 67)]
		for i in 4:
			in_play(w, 40 + i, at[i].x, at[i].y, 3)
		AdvPart1._p1m6_edge(w)
		return range(4).map(func(i: int) -> Vector2i: return Vector2i(w.ub(40 + i, 7), w.ub(40 + i, 8)))
	r = both(m21)
	check("M21", r[0], [Vector2i(70, 30), Vector2i(1, 30), Vector2i(30, 70), Vector2i(30, 1)],
			r[1], [Vector2i(1, 30), Vector2i(70, 30), Vector2i(30, 1), Vector2i(30, 70)])
	# M22: group 55 is set on its way, not group 34
	var m22 := func(fix: bool) -> Array:
		var w := world(fix, true)
		join(w, 55, [200])
		AdvPart1._p1m7_place(w, 55, 7, 10)
		AdvPart1._p1m7_cross(w)
		return [AdvPart1.st45(w, 34), AdvPart1.st45(w, 55)]
	r = both(m22)
	check("M22", r[0], [1, 2], r[1], [0, 1])     # (2: arrived)
	# M23: a group goes on once its own members are off the map: whatever units 0-15 do
	var m23 := func(fix: bool) -> Array:
		var out := []
		for on_map in [false, true]:
			var w := world(fix, true)
			w.set_ds8(BLOCK + 0x5E, 1)
			w.set_ds8(BLOCK + 0x66, 0xC0)
			w.set_ds16(BLOCK + 0x95, 7)
			w.set_ds16(BLOCK + 0x97, 10)
			w.fire_point = Vector2i(7, 10)
			join(w, 23, [100, 101])
			w.groups[35 * 23 + 0x21] = 0xF0
			AdvPart1._p1m7_place(w, 23, 7, 10)
			for k in 2:                              # (the player's there, or the group's own)
				in_play(w, 100 + k if on_map else k, 20 + k, 20, 3 if on_map else 0)
			AdvPart1._p1m7_enemy_hour(w, AdvScripts.Hooks.new())
			out.append(AdvPart1._p1m7_at(w, 23, 0x1A) == Vector2i(7, 12))
		return out
	r = both(m23)
	check("M23", r[0], [false, true], r[1], [true, false])
	# M33: a target the strike event destroys counts as one kill
	var m33 := func(fix: bool) -> Array:
		var out := []
		for seed_ in 60:
			var w := world(fix, true)
			in_play(w, 0, 20, 20)
			in_play(w, 100, 20, 22, 3)
			w.setb(100, 0xD, 1)
			w.setb(100, 0xE, 40)
			join(w, 0, [0])
			join(w, 40, [100])
			w.setb(0, 0xF, 1)
			w.setb(0, 0x10, 0)
			w.setb(0, 0x1B, 1)
			w.setb(0, 0x1C, 5)
			AdvPart1._strike_hit(w, Pd2Random.new(seed_, true), 0, 0, 100)
			if w.ub(100, 0) & 1:
				var kills := 0
				for i in 4:
					kills += w.combat[Action.STATS_SIZE * w.ucrew(0, 15) + i]
				if not kills in out:
					out.append(kills)
		return out
	r = both(m33)
	check("M33", r[0], [2], r[1], [1])
	# M34: a group of types 3-5 sent out (+2 = 0x60) is not called home; type 2's, or one not sent (0x20), is
	var m34 := func(fix: bool) -> Array:
		var out := []
		for c in [[0x30, 0x60], [0x50, 0x60], [0x20, 0x60], [0x60, 0x60], [0x40, 0x20], [0x40, 0x50]]:
			var w := world(fix, true)
			AdvPart1.setG(w, 30, 5, 1)
			AdvPart1.setG(w, 30, 6, 100)
			AdvPart1.setG(w, 30, 0x21, c[0])
			AdvPart1.setG(w, 30, 2, c[1])
			AdvPart1._p1m1_leave(w, func(_x: int, _y: int) -> bool: return false, 5, 6)
			out.append(AdvPart1.st45(w, 30) == 3)
		return out
	r = both(m34)
	check("M34", r[0], [true, true, true, true, true, true], r[1], [false, false, true, true, true, true])
	# M35: each bridge has its own bank: [first charged, second charged] by one or two groups at a place
	var m35 := func(fix: bool) -> Array:
		var out := []
		for ps in [[Vector2i(56, 36), Vector2i(57, 36)], [Vector2i(50, 50)], [Vector2i(67, 48)], [Vector2i(68, 50)],
				[Vector2i(47, 50)], [Vector2i(56, 47)], [Vector2i(56, 36), Vector2i(50, 50)]]:
			var w := world(fix, true)
			w.play_safe = true
			w.set_ds8(BLOCK + 0x64, 1)
			for i in ps.size():
				in_play(w, 100 + i, ps[i].x, ps[i].y, 3)
				join(w, 23 + i, [100 + i])
			AdvPart1._p1m4_charges(w, Pd2Random.new(1, true), AdvScripts.Hooks.new())
			out.append([w.ds8(BLOCK + 0x5C) >> 6 & 1, w.ds8(BLOCK + 0x5E) >> 6 & 1])
		return out
	r = both(m35)
	check("M35", r[0], [[1, 1], [0, 0], [0, 0], [0, 0], [0, 0], [0, 0], [1, 0]],
			r[1], [[1, 0], [0, 1], [0, 1], [0, 0], [0, 0], [0, 0], [1, 1]])
	# M36: the way cleared is a success, 13 through or not; without the general 0x83
	var m36 := func(fix: bool) -> Array:
		var out := []
		for c in [[12, 1], [13, 1], [13, 0]]:
			var w := world(fix, true)
			w.play_safe = true
			for i in 4:
				in_play(w, i, 20 + i, 20)
			join(w, 0, [0, 1, 2, 3])
			w.fire_point = Vector2i(5, 5)
			AdvPart1.setG(w, 33, 5, c[0])
			w.set_ds8(BLOCK + 0x8A, c[1])
			AdvPart1._p1m3_cleared(w, Pd2Random.new(1, true), AdvPart1._p1m3_squad(w, Pd2Random.new(1, true)), AdvScripts.Hooks.new())
			out.append(w.ds8(BLOCK + 0xF2))
		return out
	r = both(m36)
	check("M36", r[0], [0x80, 0x82, 0x82], r[1], [0x80, 0x80, 0x83])


func _adv_part2() -> void:
	# M24: a retreat costs the crews of the player's units on the map, not the enemy's
	for m in [1, 4]:
		var m24 := func(fix: bool) -> Array:
			var w := world(fix, true)
			for i in 10:
				in_play(w, i, 10 + i, 10)
				in_play(w, 40 + i, 10 + i, 20, 3)
			var h := AdvScripts.Hooks.new()
			if m == 1:
				AdvPart2.p2m1_over(w, Pd2Random.new(1, true), h)
			else:
				AdvPart2.p2m4_over(w, Pd2Random.new(1, true), h)
			return [lost_of(w, range(10)) > 0, lost_of(w, range(40, 50)) > 0]
		var q := both(m24)
		check("M24." + str(m), q[0], [false, true], q[1], [true, false])
	# M37: 2-1 failed costs crews too: the player's destroyed ones, not those off the map unhurt, nor the enemy's
	var m37 := func(fix: bool) -> Array:
		var w := world(fix, true)
		for i in 10:
			in_play(w, i, 10 + i, 10)
			w.setb(i, 0xD, 0)
			w.setb(i, 0, w.ub(i, 0) | 1)
			in_play(w, 10 + i, 10 + i, 12)
			w.setb(10 + i, 9, 0xFF)
			in_play(w, 80 + i, 10 + i, 20, 3)
		var code := AdvPart2.p2m1_grade(w, Pd2Random.new(1, true), AdvScripts.Hooks.new())
		return [code, lost_of(w, range(10)) > 0, lost_of(w, range(10, 20)), lost_of(w, range(80, 90))]
	var r = both(m37)
	check("M37", r[0], [0x82, false, 0, 0], r[1], [0x82, true, 0, 0])
	# M25: a dam's charges: the entry going off is left to the turn, the others all go (entry 1 blows site 3's,
	# entry 4 holds site 1's)
	var m25 := func(fix: bool) -> Array:
		var w := world(fix, true)
		w.map_chg.resize(0x20)
		for f in [0x13, 0x14]:
			w.map_chg[f] = PackedByteArray()
		w.bombs.fill(0xFF)
		AdvPart2._p2m2_charge(w, 1, Vector2i(20, 14), 1, 3)
		AdvPart2._p2m2_charge(w, 4, Vector2i(24, 14), 3, 1)
		var h := AdvLog.new()
		AdvPart2.p2m2_blast(w, 1, h)
		return h.blasts
	r = both(m25)
	check("M25", r[0], [Vector2i(20, 14)], r[1], [Vector2i(24, 14)])
	# M26: with seven of the ten controls closed the enemy falls back
	var m26 := func(fix: bool) -> bool:
		var w := world(fix, true)
		w.mission_turn = 1
		w.set_ds16(BLOCK + 0x95, 9)
		w.set_ds16(BLOCK + 0x97, 11)
		for s in range(1, 8):
			AdvPart2.set_low(w, 0x77 + 2 * s, 1)
		in_play(w, 0, 20, 20)
		join(w, 0, [0])
		AdvPart2._p2m4_stage0(w, Pd2Random.new(1, true), AdvScripts.Hooks.new())
		return AdvPart2.low(w, 0x8D) == 1
	r = both(m26)
	check("M26", r[0], false, r[1], true)
	# M27: those on board a destroyed carrier are lost (units before it: no second draw), not its crew again
	var m27 := func(fix: bool) -> bool:
		for seed_ in 40:
			var w := world(fix, true)
			w.setb(20, 0xC, 7)
			w.setb(20, 0, 0xD)
			for k in range(1, 7):
				w.setb(k, 0, 0xC)
				w.setb(k, 0xD, 100)
				w.setb(k, 0x33, 20)
				w.setb(k, 0x34, 20)
			AdvPart2._p2m4_crews(w, Pd2Random.new(seed_, true), 0x82)
			if lost_of(w, range(1, 7)):
				return true
		return false
	r = both(m27)
	check("M27", r[0], false, r[1], true)
	# M28: the trailers leave the groups that list them
	var m28 := func(fix: bool) -> Array:
		var w := world(fix, true)
		join(w, 50, [0x30, 100])
		AdvPart2._p2m5_leave_groups(w, true)
		return [w.groups[35 * 50 + 5], w.groups[35 * 50 + 6]]
	r = both(m28)
	check("M28", r[0], [2, 0x30], r[1], [1, 0xFF])
	# M29: a charge about to go off sends groups 31-36 to the drop point
	var m29 := func(fix: bool) -> Array:
		var w := world(fix, true)
		w.set_ds16(BLOCK + 0x95, 9)
		w.set_ds16(BLOCK + 0x97, 11)
		w.set_ds8(BLOCK + 0x76, 0x40)
		w.bombs.fill(0xFF)
		w.bombs[0] = 20
		w.bombs[1] = 20
		w.bombs[2] = 1
		AdvPart2._p2m5_stage0(w, Pd2Random.new(1, true), AdvScripts.Hooks.new())
		return range(30, 43).filter(func(g: int) -> bool:
			return w.groups[35 * g + 0x1A] == 9 and w.groups[35 * g + 0x1B] == 11)
	r = both(m29)
	check("M29", r[0], range(36, 42), r[1], range(31, 37))
	# M30: the squad called off is gone to the last
	var m30 := func(fix: bool) -> int:
		var w := world(fix, true)
		for k in 6:
			in_play(w, k, 20 + k, 20)
		in_play(w, 45, 40, 40, 3)
		w.setb(45, 0xD, 50)                      # (hurt: they know)
		join(w, 0, range(6))
		w.groups[2] = 0x20
		AdvPart2._p2m5_stage1(w, Pd2Random.new(1, true), AdvScripts.Hooks.new())
		return range(6).filter(func(k: int) -> bool: return not w.ub(k, 0) & 1).size()
	r = both(m30)
	check("M30", r[0], 3, r[1], 0)
	# M31: the second bulkhead shut: its own water, not the height of the first room's
	var m31 := func(fix: bool) -> Array:
		var out := []
		for wet in [0x80, 2]:                    # (its bit; the height)
			var w := world(fix, true)
			w.map_chg.resize(0x90)
			for f in 0x90:
				w.map_chg[f] = PackedByteArray([1, 1, f, 40])
			w.set_ds8(BLOCK + 0x74, wet)
			AdvPart2._p2m7_bulkhead(w, AdvScripts.Hooks.new(), 1)
			out.append(w.T[1 + MAP])
		return out
	r = both(m31)
	check("M31", r[0], [0x74, 0x76], r[1], [0x76, 0x74])
	# M32: the fifth lift's blast takes the reserves waiting there
	var m32 := func(fix: bool) -> bool:
		var w := world(fix, true)
		w.map_chg.resize(0x90)
		for f in 0x90:
			w.map_chg[f] = PackedByteArray()
		w.setb(100, 0, 4)
		w.setb(100, 0xD, 100)
		w.setb(100, 9, AdvPart2.P2M7_ROOMS[4].x)
		w.setb(100, 0xA, AdvPart2.P2M7_ROOMS[4].y)
		join(w, 43, [100])
		w.bombs[3] = 5
		AdvPart2.p2m7_blast(w, 0, AdvScripts.Hooks.new())
		return w.ub(100, 0) & 1 != 0
	r = both(m32)
	check("M32", r[0], false, r[1], true)
	# D6: 2-3's last call names the second squad by its own sign
	var d6 := func(fix: bool) -> Array:
		var w := world(fix, true)
		in_play(w, 7, 20, 20)
		join(w, 2, [7])
		var h := AdvSaid.new()
		AdvPart2._p2m3_over(w, Pd2Random.new(1, true), h, false)
		return h.said[0]
	r = both(d6)
	check("D6", r[0], [0xA9, [["sign", 2]]], r[1], [0xA9, [["sign", 1]]])
	# D7: the scenario select's default data is the default after a save was read
	var d7 := func(fix: bool) -> int:
		var ds: PackedByteArray = root.get_node("GameData").adv_makeinit_ds()
		var disk := {}
		var sv := ds.duplicate()
		sv[0x47DF] = 9
		sv[0x8A] = 1
		sv[0x47DB] = 15                            # (part 3)
		for c in 64:
			sv[0x189 + 16 * c] = 0                 # (a save without pilots: refused)
		Brief3.save_write(sv, disk, "PD2REC3A.BIN", [1, 2, 3, 1996, 4, 5], Brief3.MK_BASE)
		var hk := Scenarios.new()
		hk.picks = [0, 1, 2, 0]                   # Fox Hunt, the save; Hidden Seek, the default
		Brief3.scenario_select(ds, disk, hk, 3, fix)
		return ds[0x47DF]
	r = both(d7)
	check("D7", r[0], 9, r[1], 1)


class Scenarios extends Brief3.ScenarioHooks:
	var picks := []

	func pick(_k: String, _i: Array) -> int:
		return picks.pop_front() if not picks.is_empty() else -2

	var lists := 0

	func list(_k: String, _r: Array) -> int:
		lists += 1
		return 0 if lists < 5 else -2

	func ask(_t: PackedByteArray) -> int:
		return 1


func _ai() -> void:
	# A1: anti-air fire asks whether the aircraft is seen
	for pc in [false, true]:
		var set_up := func(fix: bool, lid: int, am: int, us: int, them: int) -> int:
			var w := world(fix, pc)
			w.records[0] = (w.records[0] & 0xF0) | 2        # an aircraft
			put(w, 50, 20, 20, 1)
			put(w, 0, 23, 20, 0)
			w.setb(50, 0, w.ub(50, 0) | us)
			w.setb(0, 0, w.ub(0, 0) | them)
			w.setb(50, 0xE, 100)
			w.setb(50, 0xF, lid)
			w.setb(50, 0x1B, am)
			w.setb(50, 0x1C, 5)
			return int(Ai.ai_pick_aa(w, Pd2Random.new(1), 50)[0])
		var got := [-1, -1]
		var wt := world(false, pc)
		for lid in 96:
			if wt.launcher(lid, 5) == 0 or got[0] >= 0:
				continue
			for am in 96:
				if set_up.call(false, lid, am, 0x10, 0x10) == 0:
					got = [lid, am]
					break
		var a1 := func(fix: bool) -> Array:
			return [set_up.call(fix, got[0], got[1], 0x10, 0), set_up.call(fix, got[0], got[1], 0, 0x10)]
		var q := both(a1) if got[0] >= 0 else [null, null]
		check("A1" + ("a" if pc else ""), q[0], [0, -1], q[1], [-1, 0])
	# A2: area fire support aims at the target's hex
	var wt2 := world(false)
	var found := [-1, -1]
	var aim := func(fix: bool, lid: int, am: int) -> Variant:
		var w := world(fix)
		put(w, 50, 20, 20, 1)
		put(w, 0, 30, 30, 1)
		w.setb(0, 0, 0x1C)
		w.setb(50, 0xF, lid)
		w.setb(50, 0x1B, am)
		w.setb(50, 0x1C, 5)
		return Ai.support_target(w, Pd2Random.new(1), 50, 0)
	for lid in 96:
		if found[0] >= 0 or wt2.launcher(lid, 9) & 7 == 0 or wt2.launcher(lid, 8) >> 5 == 2:
			continue
		for am in 96:
			if aim.call(false, lid, am) != null:
				found = [lid, am]
				break
	var rad := wt2.launcher(maxi(found[0], 0), 9) & 7
	var r := both(func(fix: bool): return aim.call(fix, found[0], found[1]))
	check("A2", r[0], Ai.spiral(30, 30, rad).back(), r[1], Vector2i(30, 30))
	# A3: a member arriving on the fire point: its own class decides, not the group number's unit
	for pc in [false, true]:
		var a3 := func(fix: bool) -> int:
			var w := world(fix, pc)
			w.records[0] = (w.records[0] & 0xF0) | 9        # class 3
			w.records[31] = w.records[31] & 0xF0            # class 0
			w.setb(30, 0xC, 0)
			w.setb(60, 0xC, 1)
			w.setb(60, 0xD, 100)
			w.setb(60, 9, 20)
			w.setb(60, 10, 20)
			w.H[20 + MAP * 20] = 10                         # (class 3 only)
			w.fire_point = Vector2i(20, 20)
			join(w, 30, [60])
			w.groups[35 * 30 + 22] = 20
			w.groups[35 * 30 + 23] = 20
			w.groups[35 * 30 + 33] = 0xF0
			w.groups[35 * 30 + 2] = 0x20
			if pc:
				AiTurn.run_pc98(w, Pd2Random.new(1))
			else:
				AiTurn.run(w, Pd2Random.new(1))
			return w.ub(60, 0) & 0xC
		r = both(a3)
		check("A3" + ("a" if pc else ""), r[0], 0xC, r[1], 0)
	# A4: units 16-24's marks in the PC-98 sight map stay
	var a4 := func(fix: bool) -> int:
		var w := world(fix, true)
		for k in [16, 17]:
			put(w, k, 20 + k - 16, 20)
		return AiTurn.player_sight_map_pc98(w)[3 * (21 + MAP * 20) + 2]
	r = both(a4)
	check("A4", r[0], 2, r[1], 3)


func _display() -> void:
	# D1: the last line's portrait is a crew member's face
	var d1 := func(fix: bool) -> bool:
		var w := world(fix)
		return MissionScripts.m13_last_face(w, [2, 5], [70, 71]) == MissionScripts.m13_face(w, 5)
	var r := both(d1)
	check("D1", r[0], false, r[1], true)
	# D2: DASH mission 4's "area %d-%d" gets both numbers
	var d2 := func(fix: bool) -> Array:
		var w := world(fix)
		w.set_ds16(0x50AD95, 5)
		w.set_ds16(0x50AD97, 6)
		put(w, 0, 10, 10)
		put(w, 28, 12, 10)
		w.setb(28, 0x36, 0)
		join(w, 0, [0])
		w.groups[35 * 23 + 0x16] = 9
		w.groups[35 * 23 + 0x17] = 4
		var h := Said.new()
		var fl := Radio.new()
		h.flight = fl
		w.radar = true
		MissionScripts.m15_turn(w, Pd2Random.new(1), 0, h)
		return fl.said.get(0xCE, [])
	r = both(d2)
	check("D2", r[0], [9], r[1], [9, 4])
	# D3: plan page D's heading
	r = both(func(fix: bool): return [Brief3.page_steps(3, 1, 2, {}, fix)[0].title, Brief3.page_steps(3, 1, 3, {}, fix)[0].title])
	check("D3", r[0], ["敵兵力", "敵兵力"], r[1], ["敵兵力", "味方兵力"])
	# D4: the area map: four own groups of type 0 beside four enemy groups of type 2
	var d4 := func(fix: bool) -> Array:
		var w := world(fix, true)
		w.radar = true
		w.grid = PackedByteArray()
		w.grid.resize(Flight.PC98_GRID)
		w.grid[5 + 15 * 4] = 1
		var k := 0
		for g in [0, 2, 4, 6, 30, 31, 32, 33]:
			put(w, 60 + k, 5 + k, 60)
			join(w, g, [60 + k])
			k += 1
			w.groups[35 * g + 0x16] = 5
			w.groups[35 * g + 0x17] = 4
			w.groups[35 * g + 2] = 0x10 if g < 23 else 4
			w.groups[35 * g + 0x21] = 0 if g < 23 else 0x30
		var st := Flight.AreaDraw.new()
		st.records[0] = [5, 4, 1]
		var out := []
		for e in Flight.area_cells_pc98(w, st):
			if e[0] == "glyph" and e[3] > 0:
				out.append(e[5])
		return out
	r = both(d4)
	check("D4", r[0], [0x1A, 0x1A], r[1], [0x18, 0x1A])
	# D5: REPORT's faces after a hit rate of 1000 %
	var d5 := func(fix: bool) -> Array:
		var ds := PackedByteArray()
		ds.resize(0x10000)
		ds[0x47DB] = 1
		for i in range(2, 64):
			ds[0x186 + 16 * i + 2] = 9
		ds[0x58B + 4] = 1
		ds[0x58B + 6] = 12
		var out := []
		for e in Report3.score(ds, fix):
			if e[0] == "picture" and e.size() == 5 and e[3] == 0x50:
				out.append(e[1])
		return out
	r = both(d5)
	check("D5", r[0], ["chara.ask", ""], r[1], ["chara.ask", "chara.ask"])


func _saves() -> void:
	# a save keeps the setting it was made with; one without a mark is a faithful battle's
	var dir: String = SF.DIR
	var adv: String = SF.ADV_DIR
	SF.DIR = "user://fix_bugs_test"
	SF.ADV_DIR = "user://fix_bugs_test/adv"
	SF.fix_bugs = false
	SF.write("PD2REC01.BIN", PackedByteArray([1]))
	SF.fix_bugs = true
	SF.write("PD2REC02.BIN", PackedByteArray([1]))
	var a := [SF.marked("PD2REC01.BIN"), SF.marked("PD2REC02.BIN"), SF.marked("PD2REC03.BIN")]
	SF.fix_bugs = false
	SF.write("PD2REC02.BIN", PackedByteArray([1]))
	a.append(SF.marked("PD2REC02.BIN"))
	var f := {"data": PackedByteArray([1]), "time": 1, "date": 2}
	SF.adv_commit({}, {"A.BIN": f})
	SF.fix_bugs = true
	var disk: Dictionary = SF.adv_disk()
	var after := disk.duplicate(true)
	after["B.BIN"] = f
	SF.adv_commit(disk, after)
	a += [SF.adv_marked("A.BIN"), SF.adv_marked("B.BIN"), SF.adv_marked("C.BIN")]
	check("save", a, [false, true, false, false, false, true, false], world(true).duplicate_world().fix_bugs, true)
	for n in ["PD2REC01.BIN", "PD2REC02.BIN", "fixbugs.json", "adv/A.BIN", "adv/B.BIN", "adv/stamps.json", "adv", ""]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://fix_bugs_test/" + n))
	SF.DIR = dir
	SF.ADV_DIR = adv
	SF.fix_bugs = false

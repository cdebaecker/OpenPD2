class_name Brief3
## Advanced POWER DoLLS 2 (PC-98), part 3's plan screen: BRIEF3.EXE 615:8, the formation
## part (rules.py sortie_*_pc98, emulated by tools/verify_pc98_brief3.py). Plus Dash's sortie
## screen and plan screen are one screen on PC-98. Its state: the selected group DS:0xA3D0,
## the layout DS:0x8906 (which two of the pool, group and member panels show), the pool
## and member scrolls. The free list is the DS block's +5 (count, a word) / +7 (64 crews).

const UNITS := 0x506C93
const CREWS := 0x506734
const MACHS := 0x50ADF5

const JOIN_MSG := {1: 0x1D8, 2: 0x1D7, 3: 0x1D6, 4: 0x1D5, 5: 0x1D4, 6: 0x1D3, 7: 0x1DB, 8: 0x1DC}
const NOT_PLAYER := [0x89CD, 0x8A0F]       # "プレイヤーキャラクタ以外" (pool, member)
const SAVE_NAME := "kemuri00.dat"


## The screens and boxes the plan screen opens (rules.SortieHooksPc98): answers only,
## sortie_screen writes the log.
class Hooks:
	## FDC:A86, a list of `rows` rows: the row, or -2 closed
	func list(_rows: int) -> int:
		return -2

	## (the port's: which list the next `list` shows, for its window: "system", "kinds",
	## "items" [kind, items, counts], "crews" [kind, crews], "roster" [rows], "bulk_scope",
	## "bulk_action" [scope]; no effect on the rules)
	func showing(_kind: String, _data: Array) -> void:
		pass

	## FDC:4A7, yes / no: non-zero yes
	func ask(_msg: int) -> int:
		return 1

	## 9D4:0, the armament screen for crew c
	func armament(_c: int) -> void:
		pass

	## 14CD:C, the crew's screen
	func profile(_c: int) -> void:
		pass

	## 1677:232, the pointer's y on a scroll bar
	func mouse() -> int:
		return 0xB4

	## 154B:9, the save slot: 0 none, else the slot (1-based)
	func save_pick() -> int:
		return 0

	## FDC:421, fopen(name, 'wb'): 0 failed
	func open(_name: PackedByteArray) -> int:
		return 1

	## 154B:9A, the load: 0 none; it may change DS:0x11E (w.mode_663a)
	func load(_w: Pd2World) -> int:
		return 0


static func _crew(w: Pd2World, c: int, f: int) -> int:
	return w.mem8(CREWS + 16 * c + f)


static func _pool_n(w: Pd2World) -> int:
	return w.ds16(0x50AD05)


static func _rec(w: Pd2World, o: int) -> int:
	return Campaign._record(w, o)


static func _arrival(w: Pd2World, g: int) -> int:
	return Flight.s16(Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8)


static func _members(w: Pd2World, g: int) -> Array:
	var out := []
	for j in 16:
		if Flight.gb(w, g, 6 + j) != 0xFF:
			out.append(Flight.gb(w, g, 6 + j))
	return out


# --- the start button ------------------------------------------------------------

## BRIEFn's per-mission start check (rules.sortie_hook_pc98; the part w.adv_part): 1, or a
## message and 0. Part 3: 3-3 two members or more in group 0. Part 1: 1-1 the groups 0, 2 and
## 4 not all empty or on foot (type 7x), 1-3 a rescue group (6x), 1-7 the three groups with six
## members or more and five rounds 0xC in group 0's first six pockets. Part 2: 2-4 and 2-5 a
## machine 7 or 0xC in the groups 12-14, 2-6 16 ground crews at most.
static func sortie_hook(w: Pd2World, log: Array, mission: int) -> int:
	var part := w.adv_part
	if mission < 1 or mission > int({1: 7, 2: 6, 3: 3}.get(part, 0)):
		w.fault = "sortie_hook_pc98: mission %d-%d" % [part, mission]
		return 0
	var n := func(g: int) -> int: return Flight.gb(w, g, 5)
	var kind := func(g: int) -> int: return Flight.gb(w, g, 0x21) & 0xF0
	var bad := []
	match part * 10 + mission:
		33:
			if n.call(0) < 2:
				bad.append(0x129)
		11:
			if [0, 2, 4].all(func(g): return kind.call(g) == 0x70 or n.call(g) == 0):
				bad.append(0x14C)
		13:
			if not range(23).any(func(g): return kind.call(g) == 0x60 and n.call(g) != 0):
				bad.append(0x138)
		17:
			if [0, 2, 4].any(func(g): return n.call(g) == 0):
				bad.append(0x14C)
			if [0, 2, 4].any(func(g): return n.call(g) > 0 and n.call(g) < 6):
				bad.append(0x14D)
			var tx := 0
			for u in _members(w, 0):
				for p in 6:
					tx += int(w.mem8(UNITS + 55 * u + 0x1B + 2 * p) == 0xC)
			if tx <= 4:
				bad.append(0x14E)
		24, 25:
			var seen := false
			for g in [0xC, 0xD, 0xE]:
				if n.call(g):
					for u in _members(w, g):
						seen = seen or w.mem8(UNITS + 55 * u + 0xC) in [7, 0xC]
			if not seen:
				bad.append(0x139 if mission == 4 else 0x136)
		26:
			var ground := 0
			for g in [0, 2, 4]:
				for u in _members(w, g):
					ground += int(w.mem8(CREWS + 16 * Flight.s8(w.mem8(UNITS + 55 * u + 0xB)) + 3) == 0)
			if ground >= 0x11:
				bad.append(0x12F)
	for msg in bad:
		_dialog(log, msg, [])
	return int(bad.is_empty())


## The start check's dialog as the screen's log records it: the text, the formatter's
## arguments, the box 36D:F7 (rules._SortieDialogPc98).
static func _dialog(log: Array, msg: int, args: Array) -> void:
	log.append(["text", msg])
	log.append(["fmt"] + args)
	log.append(["dlg"])


## 615:F13, the start button's checks (rules.sortie_check_pc98): ["need", g, i, msg],
## ["start"], ["mission"] or ["refused", code, group].
static func sortie_check(w: Pd2World, log: Array, mission: int) -> Array:
	var ok := true
	var fail := 0
	var who := 0
	var last: Variant = null
	for g in range(0, 12, 2):
		if not (Flight.gb(w, g, 2) & 1 and Flight.gb(w, g, 3) & 1 and Flight.gb(w, g, 5)):
			continue
		var ground := 0
		var pilots := 0
		for i in Flight.gb(w, g, 5):
			var b := Flight.gb(w, g, 6 + i)
			var c3 := w.mem8(CREWS + 16 * b + 3)
			if c3 == 0:
				ground += w.mem8(MACHS + 31 * Campaign._machine(w, b) + 0xA)
			elif c3 == 1:
				last = w.mem8(MACHS + 31 * Campaign._machine(w, b) + 9)
				pilots += last
		if pilots < ground:
			fail = 2
			ok = false
			who = g
			break
		if ground != 0 or pilots == 0:
			if last == null:
				if w.safe_hit("P8", "sortie check: no pilot and no load (an unset local)"):
					continue
				w.fault = "sortie_check_pc98: reads an unset local (no pilot seen yet)"
				return ["mission"]
			if pilots - ground < last:
				continue
		fail = 4
		ok = false
		who = g
		break
	var n0 := 0
	for g in [0, 2, 4]:
		for i in Flight.gb(w, g, 5):
			if Flight._machine_class(w, Campaign._machine(w, Flight.gb(w, g, 6 + i))) == 0:
				n0 += 1
	if n0 == 0:
		fail = 3
		ok = false
	if sortie_hook(w, log, mission) == 0:
		ok = false
		fail = -1
	if w.fault != "":
		return ["mission"]
	var first := 10000
	for g in 6:
		if Flight.gb(w, g, 5) and Flight.gb(w, g, 2) & 1:
			first = mini(first, _arrival(w, g))
	for g in range(12, 23):
		if Flight.gb(w, g, 0x21) & 0xF0 == 0x60 and Flight.gb(w, g, 5) and _arrival(w, g) < first:
			_dialog(log, 0x1E2, [["sign", Flight.gb(w, g, 1)]])
			ok = false
			fail = -1
	var c := 0
	var g := 0
	while c < 23:
		var typ := Flight.gb(w, g, 0x21) & 0xF
		for i in (3 if Flight.gb(w, g, 5) else 0):
			var kind := Flight.s8(_rec(w, 7 + typ * 0x1C + 7 * i))
			var members := _members(w, g)
			var bad := false
			match kind:
				0:
					bad = true
					for m in members:
						if Campaign._machine(w, m) == 10:
							bad = false
				1:
					bad = Campaign._ammo12_sum(w, members) <= 2
				2, 8:
					for m in members:
						if not Campaign._machine(w, m) in [7, 12]:
							bad = true
				3:
					for m in members:
						if Campaign._machine(w, m) != 8:
							bad = true
				4:
					bad = Campaign._ammo12_sum(w, members) == 0
				5:
					if Flight.gb(w, g, 0x21) & 0xF:
						var f2 := 10000
						for h in 23:
							if h != g and Flight.gb(w, h, 5) and not Flight.gb(w, h, 0x21) & 0xF and Flight.gb(w, h, 2) & 1:
								f2 = mini(f2, _arrival(w, h))
						bad = f2 <= _arrival(w, g)
				6:
					bad = Flight.gb(w, g, 5) > 5
				7:
					bad = Campaign._ammo12_sum(w, members) < 10
					if not w.fix_bugs:      # (M15)
						c = 16              # its member scan runs on the group counter (kept)
				9:
					bad = not MissionScripts.table_byte(w, 0x3384 + 0x46 * g) & 1
				10:
					bad = not MissionScripts.table_byte(w, 0x3386 + 0x46 * g)
			if bad:
				var msg := (typ * 3 + 0x11 + i) * 3
				var args := [["name", Flight.gb(w, g, 0)], ["sign", Flight.gb(w, g, 1)]]
				if g >= 12 and g <= 17:
					var e := 2 * (g - 12)
					args += [["name", Flight.gb(w, e, 0)], ["sign", Flight.gb(w, e, 1)]]
				_dialog(log, msg, args)
				return ["need", g, i, msg]
		c += 1
		g += 1
	if ok:
		return ["start"]
	if fail == -1:
		return ["mission"]
	return ["refused", fail, who]


## 615:15F7, after "start the operation?" (rules.sortie_start_pc98): with yes the
## transports take their pilots, escorts aim at their transport, groups 0-22 take their
## positions, the mission flags take `fill`, the explosive and sensor lists are emptied;
## then, whatever the answer, groups 0-22's members and the units are refitted.
static func sortie_start(w: Pd2World, yes: bool, fill: int) -> void:
	if yes:
		_split(w, fill)
		if w.fault != "":
			return
	for g in 23:
		_refit_group(w, g)
	_refit_units(w)
	w.ds[0x94] = 0


static func _split(w: Pd2World, fill: int) -> void:
	for g in range(0, 12, 2):
		var o := g + 1
		if not Flight.gb(w, g, 3) & 1:
			continue
		for f in [0x1D, 0x1E, 0x1F, 0x21]:
			Flight.setgb(w, o, f, Flight.gb(w, g, f))
		if g >= 6:
			Flight.setgb(w, o, 0x1A, Flight.gb(w, g, 0x1A))
			Flight.setgb(w, o, 0x1B, Flight.gb(w, g, 0x1B))
		var i := 0
		while i < Flight.gb(w, g, 5):
			var b := Flight.gb(w, g, 6 + i)
			if w.mem8(CREWS + 16 * Flight.s8(Flight.ub(w, b, 0xB)) + 3) == 1:
				if Flight.gb(w, o, 5) >= 29 and w.safe_hit("P9", "sortie start: a transport past 29 members"):
					i += 1
					continue
				if Action.group_drop_player_pc98(w, g, b):
					if w.fault != "":
						return
					if w.safe_hit("P6", "sortie start: a pilot the group drop does not find"):
						i += 1
						continue
					w.fault = "sortie_start_pc98: the pilot stays in the group (endless)"
					return
				if w.fault != "":
					return
				var n := Flight.gb(w, o, 5)
				if n >= 29:
					w.fault = "sortie_start_pc98: a member past the group record"
					return
				Flight.setgb(w, o, 6 + n, b)
				Flight.setgb(w, o, 5, n + 1)
				w.mem_write(CREWS + 16 * b + 5, g + 1)
				i = 0
			else:
				i += 1
	for g in range(12, 18):
		if Flight.gb(w, g, 0x21) & 0xF0 == 0x90 and Flight.gb(w, g, 5):
			var t := 2 * (g - 12) + 1
			Flight.setgb(w, g, 0x1A, Flight.gb(w, t, 0x1A))
			Flight.setgb(w, g, 0x1B, Flight.gb(w, t, 0x1B))
	_positions(w, 23)
	for i in range(0x4E, 0x8E, 2):
		w.ds[i] = fill & 0xFF
		w.ds[i + 1] = (fill >> 8) & 0xFF
	for i in range(0, 0x3C, 4):
		w.bombs[i] = 0xFF
	for i in range(0, 0xA8, 4):
		if i < w.sensors.size():
			w.sensors[i] = 0xFF
		elif w.safe_hit("P5", "sortie start: the sensor clear past its list (block +1)"):
			pass
		else:
			w.ds[i - w.sensors.size()] = 0xFF


## rules._sortie_positions: groups 0..n-1 of a type whose record +0x20 is 2 or 3 take
## positions from the block's +0xB1 or +0xD1 table.
static func _positions(w: Pd2World, n: int) -> void:
	for g in n:
		var sel := _rec(w, 0x20 + (Flight.gb(w, g, 0x21) & 0xF) * 0x1C)
		if sel != 2 and sel != 3:
			continue
		var base := 0x50ADB1 if sel == 2 else 0x50ADD1
		var idx := Flight.s8(Flight.gb(w, g, 0x1F))
		var t := Flight.gb(w, g, 0x21) & 0xF0
		if t == 0x10 or t == 0x80:
			for j in 16:
				var m := Flight.gb(w, g, 6 + j)
				if m != 0xFF and Flight._machine_class(w, Flight.s8(Flight.ub(w, m, 0xC))) < 2:
					w.mem_write(UNITS + 55 * m + 9, w.mem8(base + 4 * idx))
					w.mem_write(UNITS + 55 * m + 10, w.mem8(base + 4 * idx + 2))
		elif t == 0x60:
			Flight.setgb(w, g, 0x1A, w.ds8(0x50AD95))
			Flight.setgb(w, g, 0x1B, w.ds8(0x50AD97))
			for j in 16:
				var m := Flight.gb(w, g, 6 + j)
				if m != 0xFF:
					w.mem_write(UNITS + 55 * m + 7, w.mem8(base + 4 * idx))
					w.mem_write(UNITS + 55 * m + 8, w.mem8(base + 4 * idx + 2))


static func _refit_group(w: Pd2World, g: int) -> void:
	if not Flight.gb(w, g, 5):
		return
	for j in 16:
		var m := Flight.gb(w, g, 6 + j)
		if m == 0xFF:
			continue
		var base := UNITS + 55 * m
		if m < 0x1B:
			w.mem_write(base + 0xB, m)
		w.mem_write(base + 0xD, w.mem8(MACHS + 31 * Flight.s8(w.mem8(base + 0xC)) + 2))
		for s in 6:
			if w.mem8(base + 0xF + 2 * s) != 0xFF:
				w.mem_write(base + 0x10 + 2 * s, w.mem8(base + 0x10 + 2 * s) & 0xCF)
		for p in 12:
			var am := Flight.s8(w.mem8(base + 0x1B + 2 * p))
			if am != -1:
				w.mem_write(base + 0x1C + 2 * p, w.mem8(Flight.AMMOS + 12 * am) & 0x3F)
		w.mem_write(base + 1, 0)
		w.mem_write(base + 2, w.mem8(base + 2) & 0xF0)


static func _refit_units(w: Pd2World) -> void:
	var t92 := w.ds16(0x50AD92)
	for u in 254:
		var base := UNITS + 55 * u
		if Flight.s8(w.mem8(base + 0x36)) < 3:     # a signed byte (jl)
			w.mem_write(base, w.mem8(base) & 0x84)
			w.mem_write(base + 6, 0)
			var c := Flight.s8(w.mem8(base + 0xB))
			if w.mem8(CREWS + 16 * c + 4) <= t92:
				w.mem_write(base + 0x36, 0)
		else:
			w.mem_write(base + 6, 0)
	w.set_ds8(0x50ADF1, 0)


# --- the screen's pieces ------------------------------------------------------------

## 615:108: the free list rebuilt (rules.sortie_pool_pc98).
static func sortie_pool(w: Pd2World) -> void:
	var t92 := w.ds16(0x50AD92)
	var n := 0
	for c in 64:
		if w.crew[16 * c + 4] <= t92 and w.crew[16 * c + 2] <= 2 and w.crew[16 * c + 5] == 0xFF and not w.crew[16 * c + 6] & 3:
			w.ds[7 + n] = c
			n += 1
	w.set_ds16(0x50AD05, n)


## 615:8's opening (rules.sortie_open_pc98): each transport 1, 3, .., 11 with members hands
## them to the group before it when both have +2 bit 0; then the free list.
static func sortie_open(w: Pd2World) -> void:
	for g in range(0, 12, 2):
		var o := g + 1
		if Flight.gb(w, g, 2) & 1 and Flight.gb(w, o, 5) and Flight.gb(w, o, 2) & 1:
			var rest := []
			for i in Flight.gb(w, o, 5):
				var m := Flight.gb(w, o, 6 + i)
				var n := Flight.gb(w, g, 5)
				if 6 + n >= 35:
					if w.safe_hit("P9", "plan screen opening: a group past 29 members"):
						rest.append(m)
						continue
					w.fault = "sortie_open_pc98: a member past the group record"
					return
				Flight.setgb(w, g, 6 + n, m)
				Flight.setgb(w, g, 5, n + 1)
				w.mem_write(CREWS + 16 * m + 5, g)
			for i in rest.size():
				Flight.setgb(w, o, 6 + i, rest[i])
			Flight.setgb(w, o, 5, rest.size())
	sortie_pool(w)


## 615:2E91(air), the bulk menu (rules.sortie_bulk_pc98). Returns 1, 2, 3 or 0.
static func sortie_bulk(w: Pd2World, hooks: Hooks, air: int, sel: int, log: Array) -> int:
	var scope := 0
	var act := 0
	while true:
		log.append(["list", 3])
		hooks.showing("bulk_scope", [])
		scope = hooks.list(3)
		if scope == -2:
			return 0
		var rows := 3 if scope == 0 or scope == 1 else 2
		log.append(["list", rows])
		hooks.showing("bulk_action", [scope])
		act = hooks.list(rows)
		if act != -2:
			break
	log.append(["text", 0x1CF])
	log.append(["ask", 0x11CF])
	if hooks.ask(0x1CF) != 1:
		return 0
	var t92 := w.ds16(0x50AD92)
	var res := 0
	if scope == 0 or scope == 1:
		for k in 64:
			var hit := false
			if scope == 0:
				hit = _crew(w, k, 4) <= t92 and _crew(w, k, 2) == 0 and _crew(w, k, 3) == air
			else:
				hit = _crew(w, k, 3) == air and _crew(w, k, 2) == 0 and _crew(w, k, 5) == sel
			if not hit or not act in [0, 1, 2]:
				continue
			if act == 0:
				res = 1 if scope == 0 else 2
				Campaign._unequip(w, k)
				continue
			res = 1
			if act == 1:
				Campaign._unequip(w, k)
			else:
				for _i in (1 if scope == 0 else 6):
					Equipment.free_all(w, k)
			var g := _crew(w, k, 5)
			if g == 0xFF:
				continue
			if Action.group_drop_player_pc98(w, g, k):
				log.append(["text", 0x1CE])
				log.append(["box", 0x11CE])
			if w.fault != "":
				return 0
			w.setb(k, 0, w.ub(k, 0) & 0xFB)
			log.append(["group", g])
	else:
		res = 3
		for i in _pool_n(w):
			var c: int = w.ds[7 + i]
			if _crew(w, c, 3) == air and _crew(w, c, 2) == 0:
				if act == 0:
					Campaign._unequip(w, c)
				else:
					Equipment.free_all(w, c)
	return res


## 1436:D, the pilot roster (rules.sortie_roster_pc98). Returns [the pick's group (0x40
## free) or -1, the crew picked or -1].
static func sortie_roster(w: Pd2World, hooks: Hooks, log: Array) -> Array:
	var rows := Campaign.sortie_roster_rows(w)
	if rows.is_empty():
		log.append(["text", 0x1CE])
		log.append(["box", 0x11CE])
		return [-1, -1]
	for _c in rows:                     # each row: sprintf of texts 0x1CC and 0x1CB
		log.append(["text", 0x1CC])
		log.append(["text", 0x1CB])
	log.append(["text", 0x1CD])
	var last := -1
	var pick := -1
	while true:
		log.append(["list", rows.size()])
		hooks.showing("roster", rows.duplicate())
		var a := hooks.list(rows.size())
		if a == last:
			continue
		last = a
		if a == -2:
			pick = -1
			break
		if a >= 0 and a < 12:
			ListSort.sort(w, rows, ListSort.ROSTER, a)
			continue
		pick = a - 12
		break
	if pick != -1 and not (pick >= 0 and pick < rows.size()):
		w.fault = "sortie_roster_pc98: a pick outside the rows"
		return [-1, -1]
	var counts := PackedByteArray()
	counts.resize(64)
	var n := 0
	for c in rows:
		var g := w.crew[16 * c + 5]
		if g == 0xFF:
			w.ds[7 + n] = c
			n += 1
		else:
			if g >= 64:
				w.fault = "sortie_roster_pc98: a crew in group %d" % g
				return [-1, -1]
			w.mem_write(Campaign.GROUPS + 35 * g + 6 + counts[g], c)
			counts[g] = (counts[g] + 1) & 0xFF
	if pick == -1:
		return [-1, -1]
	var crew: int = rows[pick]
	var gg := w.crew[16 * crew + 5]
	return [0x40 if gg == 0xFF else gg, crew]


static func _uses(w: Pd2World, k: int, kind: int) -> Array:
	if kind == 0:
		return [Flight.s8(w.ub(k, 0xC))]
	var f := 0xF if kind == 1 else 0x1B
	var out := []
	for s in 6:
		var v := Flight.s8(w.ub(k, f + 2 * s))
		if v != -1:
			out.append(v)
	return out


## 615:33BD / 359F / 37DC, who uses which machine / launcher / round
## (rules.sortie_search_pc98): a crew picked, or a negative answer.
static func sortie_search(w: Pd2World, hooks: Hooks, kind: int, log: Array) -> int:
	var size := 32 if kind == 0 else 96
	var users := []
	for k in Campaign.sortie_roster_rows(w):
		if w.ub(k, 0xC) != 0xFF:
			users.append(k)
	var counts := PackedByteArray()
	counts.resize(size)
	var found := 0
	for k in users:
		for v in _uses(w, k, kind):
			if v < 0 or v >= size:
				w.fault = "sortie_search_pc98: item %d out of the table" % v
				return -1
			if counts[v] == 0:
				found += 1
			counts[v] = (counts[v] + 1) & 0xFF
	if not found:
		log.append(["text", 0x1DF + kind])
		log.append(["box", 0x11DF + kind])
		return -1
	var items := []
	for i in size:
		if counts[i]:
			items.append(i)
	while true:
		log.append(["list", items.size()])
		var shown := []
		for i in items:
			shown.append(counts[i])
		hooks.showing("items", [kind, items, shown])
		var a := hooks.list(items.size())
		if a < 0:
			return a
		if a >= items.size():
			w.fault = "sortie_search_pc98: an answer past the items"
			return -1
		var crews := []
		for k in users:
			if items[a] in _uses(w, k, kind):
				crews.append(k)
		if crews.is_empty():
			continue
		log.append(["list", crews.size()])
		hooks.showing("crews", [kind, crews])
		var b := hooks.list(crews.size())
		if b >= crews.size():
			w.fault = "sortie_search_pc98: an answer past the crews"
			return -1
		if b >= 0:
			return crews[b]
	return -1


## 615:1ECD / 2AB5 (rules._req_ok_pc98): requirement i of the group's type is shown.
static func _req_ok(w: Pd2World, g: int, typ: int, i: int) -> bool:
	var e := 7 + 0x1C * typ + 7 * i
	if _rec(w, e) == 0xFF:
		return false
	var t := Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8
	var a := _rec(w, e + 2) | _rec(w, e + 3) << 8
	var b := _rec(w, e + 4) | _rec(w, e + 5) << 8
	var k := _rec(w, e + 1)
	var ok := true
	if k == 1:
		ok = a <= t and t <= b
	elif k == 2:
		ok = not (a < t and t < b)
	elif k == 3:
		ok = a == t
	if _rec(w, 6 + 0x1C * typ + 0x1A) == 1 and not _rec(w, e + 6) & (0x80 >> (Flight.gb(w, g, 0x1F) & 0x1F)):
		ok = false
	return ok


## Button 0x4E (615:1DAF), the selected group's window (rules.sortie_info_pc98).
static func sortie_info(w: Pd2World, sel: int, log: Array) -> void:
	var typ := Flight.gb(w, sel, 0x21) & 0xF
	log.append(["text", 0xE1 + typ])
	log.append(["fmt", ["typename", _rec(w, 6 + 0x1C * typ)], ["name", Flight.gb(w, sel, 0)],
			["sign", Flight.gb(w, sel, 1)], (Flight.s8(Flight.gb(w, sel, 0x20)) * 5) & 0xFFFF])
	for i in 3:
		if _req_ok(w, sel, typ, i):
			log.append(["text", typ * 9 + i * 3 + 0x32])
			log.append(["fmt"])


## Button 0x4E's window texts (615:1DAF; rules.group_window_pc98): MES 0xE1 + type of the
## type's name, the group's name and sign, the place (kind 0 "%2d-%2d", 1 the direction
## with its spaces, 2-3 the site, else `stale`: the original prints bytes left in its
## frame), +0x20 x 5; then "\n" and MES 9 type + 3 i + 0x32 per requirement held; "@".
## mes: {id: text}; typenames / dirs / sites: the tables (by the record's +0 / +0x1F).
static func group_window(w: Pd2World, sel: int, mes: Dictionary, typenames: Array, name: String,
		sign: String, dirs: Array, sites: Array, stale := "") -> Array:
	var typ := Flight.gb(w, sel, 0x21) & 0xF
	var kind := _rec(w, 6 + 0x1C * typ + 0x1A)
	var buf := stale
	var t := Flight.s8(Flight.gb(w, sel, 0x1F))
	if kind == 0:
		buf = c_sprintf("%2d-%2d", [Flight.s8(Flight.gb(w, sel, 0x1A)), Flight.s8(Flight.gb(w, sel, 0x1B))])
	elif kind == 1:
		buf = c_sprintf(_nm(dirs, t), []) if t >= 0 else ""
	elif kind == 2 or kind == 3:
		buf = _nm(sites, t) if t >= 0 else ""
	var out := [fmt_1161(str(mes.get(0xE1 + typ, "")), [_nm(typenames, _rec(w, 6 + 0x1C * typ)), name, sign, buf,
		Flight.s8(Flight.gb(w, sel, 0x20)) * 5], w)]
	for i in 3:
		if _req_ok(w, sel, typ, i):
			out += ["\n", fmt_1161(str(mes.get(typ * 9 + i * 3 + 0x32, "")), [], w)]
	out.append("@")
	return out


## 615:A23 / AB6, the roster pick's scroll: [scroll, row on the page].
static func _find_scroll(idx: int, n: int, k: int, s0: int) -> Array:
	if idx + k + 4 <= n:
		return [idx, 0]
	var s := n - 4 - k if s0 <= n else 0
	return [s, idx - s]


## 615:1C00 / 1D1B, a scroll bar's click: (y - 0xB4) * n / 0xA8 in 16 bits (toward
## zero), at most n - 4 - k.
static func _bar(y: int, n: int, k: int) -> int:
	var p := Flight.s16(((y - 0xB4) * n) & 0xFFFF)
	var s := p / 0xA8
	return mini(s, n - 4 - k)


# --- the screen ----------------------------------------------------------------------

## The screen's state: the selected group, the layout, the pool and member scrolls.
static func state() -> Dictionary:
	return {"sel": 0, "layout": 1, "scroll": 0, "mscroll": 0}


## BRIEF3's plan screen (615:8) as its buttons drive it (rules.sortie_screen_pc98; the
## buttons are listed there): sortie_open, then each button until one ends the screen.
## Returns [result, log, state]: 0 the operation starts, 1 aborted (or a save file that
## cannot be made), 2 back (or a load of the same part), 3 a load of another part, null
## the buttons ran out (or a fault).
static func sortie_screen(w: Pd2World, hooks: Hooks, buttons: Array, mission: int, fill := 0) -> Array:
	var log := []
	var st := state()
	sortie_open(w)
	if w.fault != "":
		return [null, log, st]
	_pool(w, log, st)
	log.append(["panel", 1])
	for b in buttons:
		var r: Variant = _button(w, hooks, st, int(b), log, mission, fill)
		if w.fault != "":
			return [null, log, st]
		if r != null:
			return [r, log, st]
	return [null, log, st]


static func _pool(w: Pd2World, log: Array, st: Dictionary) -> void:
	log.append(["pool", _pool_n(w), st.scroll, 0])


static func _members_log(log: Array, st: Dictionary) -> void:
	log.append(["members", st.mscroll, 0])


static func _text_box(log: Array, msg: int) -> void:
	log.append(["text", msg])
	log.append(["box", 0x1000 + msg])


static func _crew_screen(w: Pd2World, hooks: Hooks, st: Dictionary, log: Array, c: int, member: int) -> void:
	if w.mem8(CREWS + 16 * c + 2):         # past crew 63: the next tables
		log.append(["box", NOT_PLAYER[member]])
		return
	log.append(["armament", c])
	hooks.armament(c)
	if st.layout == 0 or st.layout == 1:
		_pool(w, log, st)
	if st.layout == 1 or st.layout == 2:
		_members_log(log, st)
	log.append(["panel", 1])
	st.mscroll = 0


## One button of the screen; the screen's result when it ends, else null.
static func _button(w: Pd2World, hooks: Hooks, st: Dictionary, b: int, log: Array, mission: int, fill: int) -> Variant:
	var n := _pool_n(w)
	var sel: int = st.sel
	if b < 0x18:                                           # the free list
		var i: int = st.scroll + (b / 3 + 4) % 8
		if i >= n or n == 0:
			return null
		if 7 + i < 0:
			w.fault = "sortie_screen_pc98: a free-list row before the block"
			return null
		var c: int = w.ds[7 + i]
		if b % 3 == 0:
			var r := Campaign.group_join(w, sel, c)
			if r == 0:
				if st.scroll >= _pool_n(w):
					st.scroll = 0
				_pool(w, log, st)
				_members_log(log, st)
				log.append(["group", sel])
			elif JOIN_MSG.has(r):
				_text_box(log, JOIN_MSG[r])
		elif b % 3 == 1:
			_crew_screen(w, hooks, st, log, c, 0)
		else:
			log.append(["profile", c])
			hooks.profile(c)
	elif b < 0x30:                                         # the members
		var row := (b - 0x18) / 3
		var cnt := Flight.gb(w, sel, 5)
		if not cnt > st.mscroll + row or cnt == 0:
			return null
		var c := Flight.gb(w, sel, 6 + st.mscroll + row)
		if (b - 0x18) % 3 == 0:
			var r := Action.group_drop_player_pc98(w, sel, c)
			if w.fault != "":
				return null
			if r == 0:
				w.setb(c, 0, w.ub(c, 0) & 0xFB)
				_pool(w, log, st)
				if Flight.gb(w, sel, 5) <= st.mscroll:
					st.mscroll = 0
				_members_log(log, st)
				log.append(["group", sel])
			else:
				_text_box(log, 0x1CE)
		elif (b - 0x18) % 3 == 1:
			_crew_screen(w, hooks, st, log, c, 1)
		else:
			log.append(["profile", c])
			hooks.profile(c)
	elif b == 0x30:                                        # who uses what
		log.append(["list", 3])
		hooks.showing("kinds", [])
		var a := hooks.list(3)
		if a in [0, 1, 2]:
			a = sortie_search(w, hooks, a, log)
			if w.fault != "":
				return null
		if a >= 0:
			log.append(["profile", a])
			hooks.profile(a)
	elif b == 0x31:                                        # the roster
		var rr := sortie_roster(w, hooks, log)
		if w.fault != "":
			return null
		var r: int = rr[0]
		var crew: int = rr[1]
		var keep_layout := true
		var rows := []
		if r == 0x40:
			if st.layout == 2:
				keep_layout = false
			for q in _pool_n(w):
				rows.append(w.ds[7 + q])
		elif r >= 0:
			st.sel = r & 0xFF
			if st.layout == 0:
				keep_layout = false
			for q in Flight.gb(w, st.sel, 5):
				rows.append(Flight.gb(w, st.sel, 6 + q))
		var idx := 0
		if r >= 0:
			idx = rows.find(crew)
			if idx < 0:                     # the game then goes on with a stale row
				w.fault = "sortie_screen_pc98: the roster pick is not listed"
				return null
		if not keep_layout:
			st.layout = 1
		st.mscroll = 0
		log.append(["panel", 0])
		var x := 0
		var y := 0
		if r >= 0:
			var si := 0
			if r == 0x40:
				var k := 4 if st.layout == 0 else 0
				var fs := _find_scroll(idx, _pool_n(w), k, 8 if st.layout == 0 else 4)
				st.scroll = fs[0]
				si = fs[1]
				x = (0xDA if st.layout == 0 else 8) - (0xD8 if si >= 4 else 0)
			else:
				var k := 4 if st.layout == 2 else 0
				var fs := _find_scroll(idx, Flight.gb(w, st.sel, 5), k, 8 if st.layout == 2 else 4)
				st.mscroll = fs[0]
				si = fs[1]
				x = (0xD0 if st.layout == 2 else 0x1A8) + (0xD8 if si >= 4 else 0)
			y = (posmod(si, 4)) * 0x62 + 4
		_pool(w, log, st)
		_members_log(log, st)
		if r >= 0:
			for _q in 4:
				log.append(["rect", x, y])
	elif b == 0x32 or b == 0x33:                           # the bulk menu
		var r := sortie_bulk(w, hooks, b - 0x32, sel, log)
		if w.fault != "":
			return null
		if r == 1:
			_pool(w, log, st)
		if r == 1 or r == 2:
			st.mscroll = 0
			_members_log(log, st)
		if r == 3:
			_pool(w, log, st)
	elif b < 0x42:                                         # a group
		var g := (b - 0x34) * 2 if b < 0x37 else ((b - 0x37) * 2 + 6 if b < 0x3A else b - 0x2E)
		if Flight.gb(w, g, 2) & 1:
			st.sel = g
			st.mscroll = 0
			log.append(["panel", 0])
	elif b < 0x45:                                         # the layout
		var nl := b - 0x42
		if nl == st.layout:
			return null
		st.layout = nl
		if nl == 2:
			_members_log(log, st)
			_pool(w, log, st)
		else:
			_pool(w, log, st)
			_members_log(log, st)
	elif b == 0x45:                                        # the system menu
		log.append(["list", 3])
		hooks.showing("system", [])
		var a := hooks.list(3)
		if a == 0:
			log.append(["text", 0x1D9])
			log.append(["ask", 0x11D9])
			if hooks.ask(0x1D9):
				return 1
		elif a == 1:
			log.append(["save_pick"])
			var s := hooks.save_pick()
			if s:
				var name := SAVE_NAME.to_ascii_buffer()
				var q := Flight.s16((w.ds16(0x50AD8E) - 1) & 0xFFFF)
				name[6] = (q / 7 + 0x31) & 0xFF
				name[7] = (s - 1 + 0x40) & 0xFF
				log.append(["open", Marshalls.raw_to_base64(name)])
				if not hooks.open(name):
					return 1
				log.append(["write", 0x11C, 0xD20])
				log.append(["close"])
		elif a == 2:
			log.append(["load"])
			var t := w.mode_663a
			if hooks.load(w):
				return 3 if w.mode_663a != t else 2
	elif b == 0x46:                                        # back
		return 2
	elif b == 0x47:                                        # start
		var r := sortie_check(w, log, mission)
		if w.fault != "":
			return null
		if r[0] == "start":
			log.append(["text", 0x1C])
			log.append(["ask", 0x101C])
			var yes := hooks.ask(0x1C) != 0
			sortie_start(w, yes, fill)
			if yes and w.fault == "":
				return 0
		elif r[0] == "refused":
			var code: int = r[1]
			if code >= 1 and code <= 4:
				log.append(["text", 0x20 + code])
				if code == 2 or code == 4:
					log.append(["fmt", ["sign", Flight.gb(w, r[2], 1)]])
	elif b < 0x4B:                                         # the pool's scroll
		if st.layout == 2:
			return null
		var k := 4 if st.layout == 0 else 0
		if b == 0x48:
			if st.scroll:
				st.scroll -= 1
				log.append(["pool", n, st.scroll, 1])
		elif b == 0x49:
			if st.scroll + 3 + k < n - 1:
				st.scroll += 1
				log.append(["pool", n, st.scroll, 2])
		elif 4 + k <= n:
			var old: int = st.scroll
			st.scroll = _bar(hooks.mouse(), n, k)
			if st.scroll != old:
				_pool(w, log, st)
	elif b < 0x4E:                                         # the members' scroll
		if st.layout == 0:
			return null
		var k := 4 if st.layout == 2 else 0
		var cnt := Flight.gb(w, sel, 5)
		if b == 0x4B:
			if st.mscroll:
				st.mscroll -= 1
				log.append(["members", st.mscroll, 1])
		elif b == 0x4C:
			if cnt - 1 > st.mscroll + 3 + k:
				st.mscroll += 1
				log.append(["members", st.mscroll, 2])
		elif cnt >= 4 + k:
			var old: int = st.mscroll
			st.mscroll = _bar(hooks.mouse(), cnt, k)
			if st.mscroll != old:
				_members_log(log, st)
	elif b == 0x4E:
		sortie_info(w, sel, log)
	return null


# --- the plan screen (474:8): pages, the plans' list, the clock ------------------------

## FDC:1438 (rules.pc98_line_point): the point n Bresenham steps from (x1, y1) to (x2, y2).
static func line_point(x1: int, y1: int, x2: int, y2: int, n: int) -> Array:
	var dx := Flight.s16((x2 - x1) & 0xFFFF)
	var dy := Flight.s16((y2 - y1) & 0xFFFF)
	var sx := -1 if dx < 0 else 1
	var sy := -1 if dy < 0 else 1
	var ax := absi(dx)
	var ay := absi(dy)
	var x := x1
	var y := y1
	if ax > ay:
		var e := -ax
		for i in n:
			x += sx
			e += 2 * ay
			if e >= 0:
				y += sy
				e -= 2 * ax
	else:
		var e := -ay
		for i in n:
			y += sy
			e += 2 * ax
			if e >= 0:
				x += sx
				e -= 2 * ay
	return [x & 0xFFFF, y & 0xFFFF]


## FDC:15FE (rules.pc98_dotted_line): max(|dx|, |dy|) / step dots, the end left out; their
## top-left corners (each a size x size box).
static func dotted_line(x1: int, y1: int, x2: int, y2: int, step: int, size: int) -> Array:
	var dx := absi(Flight.s16((x1 - x2) & 0xFFFF))
	var dy := absi(Flight.s16((y1 - y2) & 0xFFFF))
	var m := dx if dx > dy else dy
	var n := int(m / step) if step else 0
	var out := []
	for i in n:
		out.append(line_point(x1, y1, x2, y2, (i * step) & 0xFFFF))
	return out


## FDC:13CE (rules.pc98_clock): "HH:MM" of (t + d) x 5 minutes, 16-bit signed; the hour mod
## 24 from 24 on; digits as bytes (a negative time gives other bytes; a 0 ends the text).
static func clock(t: int, d: int) -> String:
	var c := Flight.s16(((t + d) * 5) & 0xFFFF)
	var h := int(c / 60.0) if c >= 0 else -int(-c / 60.0)
	var m := c - h * 60
	if h >= 24:
		h %= 24
	var out := ""
	for b in [_digit_hi(h), _digit_lo(h), 0x3A, _digit_hi(m), _digit_lo(m)]:
		if b == 0:
			break
		out += char(b)
	return out


static func _tdiv(a: int, b: int) -> int:
	return int(a / b) if a >= 0 else -int(-a / b)


static func _digit_hi(v: int) -> int:
	return (_tdiv(v, 10) + 0x30) & 0xFF


static func _digit_lo(v: int) -> int:
	return (v - _tdiv(v, 10) * 10 + 0x30) & 0xFF


## 166E:9 (rules.pc98_exchange_sort): each i against every later j, swapped when
## cmp(a[i], a[j]) > 0.
static func exchange_sort(items: Array, cmp: Callable) -> Array:
	var a := items.duplicate()
	for i in a.size() - 1:
		for j in range(i + 1, a.size()):
			if int(cmp.call(a[i], a[j])) > 0:
				var t: Variant = a[i]
				a[i] = a[j]
				a[j] = t
	return a


const LIST_GROUPS := [0, 2, 4, 6, 8, 10, 12, 13, 14, 15, 16, 17, 18, 19]


## 474:133B, the plans' list (rules.plan_list_pc98): [group, text] for the listed groups
## (+2 bit 0) sorted by +0x1D (signed), each MES 0xF1 + (+0x21 & 0xF) of the clock (base:
## DS:0x135), the name and sign (names / signs by +0 / +1), the place (the type's +0x1A: 0
## "%d-%d", 1 the direction, 2-3 the site; above 3 the last listed group's, or `stale`)
## and +0x20 x 5.
static func plan_list(w: Pd2World, mes: Dictionary, names: Array, signs: Array, dirs: Array,
		sites: Array, base: int, stale := "") -> Array:
	var cmp := func(a: int, b: int) -> int:
		var ta := Flight.s16(Flight.gb(w, a, 0x1D) | Flight.gb(w, a, 0x1E) << 8)
		var tb := Flight.s16(Flight.gb(w, b, 0x1D) | Flight.gb(w, b, 0x1E) << 8)
		return 1 if ta > tb else (0 if ta == tb else -1)
	var out := []
	var place := stale
	for g in exchange_sort(LIST_GROUPS, cmp):
		if not Flight.gb(w, g, 2) & 1:
			continue
		var typ := Flight.gb(w, g, 0x21) & 0xF
		var kind := _rec(w, 6 + 0x1C * typ + 0x1A)
		if kind == 0:
			place = c_sprintf("%d-%d", [Flight.s8(Flight.gb(w, g, 0x1A)), Flight.s8(Flight.gb(w, g, 0x1B))])
		elif kind <= 3:
			var i := Flight.s8(Flight.gb(w, g, 0x1F))
			place = (_nm(dirs, i) if kind == 1 else _nm(sites, i)) if i >= 0 else ""
		var t := Flight.s16(Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8)
		out.append([g, fmt_1161(str(mes.get(0xF1 + typ, "")), [clock(t, base), _nm(names, Flight.gb(w, g, 0)),
			_nm(signs, Flight.gb(w, g, 1)), place, Flight.s8(Flight.gb(w, g, 0x20)) * 5], w)])
	return out


## BRIEFn's plan pages (rules.PLAN_PAGES_PC98, emulated in verify_pc98_brief3 and
## verify_pc98_brief12 pages): by part x 10 + mission, pages A-D, the drawing in order.
const _P3M1_LINES := [[0x38, 0x46, 0x02, 0x5C], [0x14, 0x56, 0x24, 0x02], [0x3A, 0x38, 0x30, 0x02],
	[0x4C, 0x38, 0x76, 0x02], [0x4C, 0x42, 0x8C, 0x08], [0x4C, 0x48, 0x8C, 0x1E],
	[0x4C, 0x50, 0x8C, 0x86], [0x42, 0x52, 0x34, 0x8C], [0x38, 0x50, 0x02, 0x74]]
const _P3M2_POINTS := [[0x28, 0x11], [0x3A, 0x12], [0x3A, 0x1C]]
const PAGES := {
	11: [
		[["title", "状況"], ["text", 0x121], ["text", 0x122]],
		[["title", "目的"], ["text", 0x12A], ["frame", 4, 4], ["text", 0x135], ["map"], ["area", 0xD, 0x15, 0x2F, 0x32,
		7, 4], ["text", 0x12C], ["map_close"], ["text", 0x12D], ["frame", 7, 8], ["text", 0x12E], ["grid"], ["lines",
		[[0x70, 0x88, 0xB8, 0xE9]], 4, 4, 0xF, 0], ["text", 0x12F], ["map_close"], ["text", 0x130], ["text", 0x131],
		["map", 1], ["points", [[0x44, 0x44]]], ["text", 0x132], ["text", 0x133], ["points", [[0x13, 0x1E]]], ["text",
		0x134], ["map_close"]],
		[["title", "敵兵力"], ["text", 0x127], ["text", 0x128], ["text", 0x129]],
		[["title", "味方兵力"], ["text", 0x123], ["text", 0x124], ["text", 0x125], ["text", 0x126]],
	],
	12: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x122], ["text", 0x123], ["text", 0x124]],
		[["title", "敵兵力"], ["text", 0x125], ["text", 0x126]],
		[["title", "味方兵力"], ["text", 0x127]],
	],
	13: [
		[["title", "状況"], ["text", 0x121], ["text", 0x122], ["text", 0x123]],
		[["title", "目的"], ["text", 0x124], ["text", 0x125], ["map"], ["points", [[2, 0x30], [6, 0x2E], [0xA, 0x2C],
		[0xE, 0x2A], [0x12, 0x2A], [0x16, 0x2A], [0x1A, 0x28], [0x1E, 0x26], [0x1F, 0x22], [0x21, 0x1E], [0x23, 0x1A],
		[0x27, 0x19], [0x29, 0x15], [0x2B, 0x11], [0x2F, 0x11], [0x31, 0xD], [0x35, 0xD], [0x39, 0xB], [0x3D, 9],
		[0x41, 9], [0x45, 9]]], ["text", 0x126], ["text", 0x127], ["text", 0x128], ["points", [[0x16, 0x2B], [0x29,
		0x19], [0x38, 0xD]]], ["text", 0x129], ["text", 0x12A], ["text", 0x12B], ["text", 0x12C], ["text", 0x12D],
		["map_close"], ["text", 0x12E]],
		[["title", "敵兵力"], ["text", 0x12F]],
		[["title", "味方兵力"], ["text", 0x130], ["text", 0x131], ["text", 0x132]],
	],
	14: [
		[["title", "状況"], ["news"], ["text", 0x127]],
		[["title", "目的"], ["text", 0x128], ["text", 0x129]],
		[["title", "敵兵力"], ["text", 0x12A], ["text", 0x12C]],
		[["title", "味方兵力"], ["text", 0x12B]],
	],
	15: [
		[["title", "状況"], ["text", 0x122], ["text", 0x123], ["grid"], ["lines", [[0x102, 0xFE, 0x8A, 0xFE]], 4, 4, 7,
		0], ["text", 0x12D], ["text", 0x124], ["map_close"]],
		[["title", "目的"], ["text", 0x127], ["text", 0x128], ["map"], ["area", 0x44, 0x13, 0x46, 0x14, 3, 2], ["lines",
		[[0x138, 0x76, 0xFA, 0x76]], 4, 4, 3, 4], ["text", 0x129], ["area", 0x23, 0x13, 0x24, 0x14, 3, 2], ["text",
		0x12A], ["area", 0x23, 0x13, 0x24, 0x14, 3, 2], ["map_close"], ["text", 0x12B]],
		[["title", "敵兵力"], ["text", 0x125]],
		[["title", "味方兵力"], ["text", 0x126]],
	],
	16: [
		[["title", "状況"], ["text", 0x124], ["text", 0x125]],
		[["title", "目的"], ["text", 0x12A]],
		[["title", "敵兵力"], ["text", 0x126], ["text", 0x127], ["text", 0x128]],
		[["title", "味方兵力"], ["text", 0x129]],
	],
	17: [
		[["title", "状況"], ["text", 0x121], ["text", 0x122], ["text", 0x123]],
		[["title", "目的"], ["text", 0x12E], ["cell", 7, 0xA, 4, 2], ["text", 0x132], ["cell", 9, 0xE, 7, 1], ["text",
		0x133], ["cell", 9, 0xC, 7, 1], ["text", 0x134], ["text", 0x135], ["text", 0x12F], ["map"], ["area", 0x21,
		0x16, 0x25, 0x17, 3, 2], ["map_close"], ["text", 0x130], ["text", 0x131]],
		[["title", "敵兵力"], ["text", 0x124], ["text", 0x129], ["text", 0x12A], ["text", 0x12B], ["text", 0x12C]],
		[["title", "味方兵力"], ["text", 0x12D]],
	],
	21: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x125], ["text", 0x126], ["text", 0x127], ["text", 0x128], ["text", 0x129],
		["grid"], ["lines", [[8, 0x9C, 0x28, 0x70], [0x28, 0x70, 0x52, 0x7E], [0x52, 0x7E, 0x56, 0x83]], 4, 4, 0xF,
		0], ["text", 0x12A], ["lines", [[0x54, 0x86, 0xF3, 0xF2], [0x54, 0x86, 0x56, 0xBE], [0x56, 0xBE, 0xD8, 0x133],
		[0xD8, 0x133, 0xF4, 0x110]], 4, 4, 0xF, 0], ["text", 0x12B], ["frame", 0xA, 8], ["map_close"], ["map"],
		["text", 0x12C], ["text", 0x12D], ["text", 0x12E], ["points", [[0x11, 0x12]]], ["text", 0x12F], ["points",
		[[6, 0x1E], [0xD, 0x1E], [6, 0x22], [0xD, 0x22]]], ["text", 0x138], ["lines", [[0xD1, 0x71, 0xD5, 0x7F],
		[0xCE, 0x88, 0xD5, 0x7F], [0xD5, 0x7F, 0xE7, 0x7F], [0xE7, 0x7F, 0xEE, 0x8B], [0xEE, 0x8B, 0x131, 0x8E],
		[0x131, 0x8E, 0x13E, 0xA1]], 4, 4, 0xF, 0], ["text", 0x139], ["map_close"], ["grid"], ["text", 0x130],
		["lines", [[0xD2, 0x20, 0x8F, 0x7E], [0x8F, 0x7E, 0x6D, 0x8B], [0x8F, 0x7E, 0x6C, 0xA1], [0x6C, 0xA1, 0x66,
		0x98], [0x8F, 0x7E, 0x6C, 0xA1], [0x6C, 0xA1, 0x66, 0x98], [0x66, 0x98, 0x49, 0x9A], [0x49, 0x9A, 0x4E,
		0x90]], 4, 4, 0xF, 0], ["text", 0x131], ["map_close"], ["map"], ["text", 0x132], ["points", [[0x45, 0x25],
		[0x31, 0x44], [3, 0x2E]]], ["text", 0x133], ["area", 1, 0x14, 2, 0x46, 0xF, 2], ["text", 0x134], ["points",
		[[0x30, 0x1E], [0x33, 0x1E], [0x36, 0x1E], [0x39, 0x1E]]], ["map_close"], ["text", 0x135], ["text", 0x136],
		["text", 0x137]],
		[["title", "敵兵力"], ["text", 0x122], ["text", 0x123]],
		[["title", "味方兵力"], ["text", 0x124]],
	],
	22: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x124], ["text", 0x125], ["text", 0x126], ["text", 0x127], ["frame", 4, 0xB],
		["frame", 5, 2], ["frame", 0xC, 5], ["text", 0x128], ["frame", 4, 0xB], ["frame", 5, 2], ["frame", 0xC, 5],
		["text", 0x129], ["frame", 4, 0xB], ["text", 0x12A], ["frame", 7, 7], ["text", 0x12B], ["map"], ["area", 0x19,
		0xC, 0x26, 0x10, 0xF, 1], ["text", 0x12C], ["points", [[0xC, 0xE], [0x35, 0xD], [0x3B, 0xE], [0x40, 0xE]]],
		["text", 0x12D], ["area", 0x19, 0xC, 0x26, 0x10, 0xF, 1], ["text", 0x12E], ["text", 0x12F], ["map_close"],
		["text", 0x130]],
		[["title", "敵兵力"], ["text", 0x122]],
		[["title", "味方兵力"], ["text", 0x123]],
	],
	23: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x125], ["text", 0x126], ["text", 0x127], ["text", 0x128], ["map"], ["text",
		0x129], ["text", 0x12A], ["text", 0x12B], ["text", 0x12C], ["text", 0x12D], ["text", 0x12E], ["points",
		[[0x17, 0x19], [0x1D, 0x15], [0x26, 0x17], [0x2D, 0x17], [0x35, 0x17], [0x26, 0x21], [0x35, 0x21], [0x20,
		0x29], [0x15, 0x31], [0x20, 0x2F]]], ["text", 0x12F], ["map_close"]],
		[["title", "敵兵力"], ["text", 0x122], ["text", 0x123]],
		[["title", "味方兵力"], ["text", 0x124]],
	],
	24: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x125], ["target"], ["text", 0x126], ["text", 0x127], ["text", 0x128],
		["text", 0x129], ["text", 0x12A], ["grid"], ["lines", [[0xF1, 0x130, 0xF2, 0x10E], [0xF2, 0x10E, 0xC7, 0xDE],
		[0xF1, 0x130, 0x12E, 0x160], [0x12E, 0x160, 0x169, 0x15A], [0x12E, 0x160, 0x12F, 0x181]], 4, 4, 0xF, 0],
		["text", 0x12B], ["text", 0x12C], ["text", 0x12D], ["map_close"], ["frame", 1, 1], ["text", 0x12E], ["frame",
		5, 5], ["text", 0x12F], ["frame", 4, 2], ["text", 0x130], ["grid"], ["lines", [[0x125, 0x20, 0x117, 0x40],
		[0x117, 0x40, 0x125, 0x93], [0x125, 0x93, 0x122, 0x9C], [0x122, 0x9C, 0xDE, 0xBA], [0xDE, 0xBA, 0x8B, 0x9B],
		[0x16D, 0x104, 0x10F, 0x10F], [0x10F, 0x10F, 0xA2, 0xBA], [0xA2, 0xBA, 0x8B, 0x9B], [0xF7, 0x181, 0xE3,
		0x158], [0xE3, 0x158, 0xE8, 0x12F], [0xE8, 0x12F, 0xDC, 0x115], [0xDC, 0x115, 0xB5, 0x102], [0xB5, 0x102,
		0x9C, 0xBA], [0x9C, 0xBA, 0x8B, 0x9B], [0x8B, 0x9B, 0x73, 0x5A]], 4, 4, 0xF, 0], ["text", 0x131], ["frame", 6,
		6], ["text", 0x132], ["text", 0x133], ["map_close"], ["map"], ["text", 0x134], ["points", [[0x30, 8], [0x35,
		0x24], [0x3A, 0x3C]]], ["text", 0x135], ["points", [[2, 0x17], [5, 0x24], [5, 0x30], [5, 0x3A], [0x22, 0x13],
		[0x16, 0x3F], [0x25, 0x3F]]], ["text", 0x136], ["points", [[0x2C, 0x18], [0x2C, 0x20], [0x32, 0x40]]],
		["text", 0x137], ["text", 0x138], ["map_close"]],
		[["title", "敵兵力"], ["text", 0x122], ["text", 0x123]],
		[["title", "味方兵力"], ["text", 0x124]],
	],
	25: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x128], ["text", 0x129], ["text", 0x12A], ["text", 0x12B], ["text", 0x12C],
		["text", 0x12D], ["map"], ["text", 0x12E], ["points", [[1, 0x41]]], ["text", 0x12F], ["points", [[0x45,
		0xB]]], ["text", 0x130], ["text", 0x131], ["points", [[0x3B, 0x13], [9, 0x3B]]], ["text", 0x132], ["text",
		0x133], ["text", 0x134], ["map_close"], ["frame", 8, 7], ["frame", 0xD, 1], ["text", 0x135]],
		[["title", "敵兵力"], ["text", 0x122], ["text", 0x123], ["text", 0x124]],
		[["title", "味方兵力"], ["text", 0x125], ["text", 0x126], ["text", 0x127]],
	],
	26: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x124], ["text", 0x125], ["text", 0x126], ["text", 0x127], ["text", 0x128],
		["text", 0x129], ["frame", 9, 3], ["frame", 6, 4], ["frame", 0xA, 5], ["frame", 8, 7], ["frame", 8, 8],
		["frame", 5, 0xB], ["text", 0x12A], ["target"], ["text", 0x12B], ["map"], ["text", 0x12C],
		["map_close"]],
		[["title", "敵兵力"], ["text", 0x122]],
		[["title", "味方兵力"], ["text", 0x123], ["text", 0x12D], ["text", 0x12E]],
	],
	31: [
		[["title", "状況"], ["text", 0x121]],
		[["title", "目的"], ["text", 0x128], ["text", 0x129]],
		[["title", "敵兵力"], ["text", 0x122], ["text", 0x123], ["map"], ["area", 0x1C, 0x1C, 0x27, 0x2A, 0xC, 2],
			["text", 0x124], ["lines", _P3M1_LINES], ["text", 0x125], ["map_close"], ["text", 0x126]],
		[["title", "敵兵力"], ["text", 0x127]],
	],
	32: [
		[["title", "状況"], ["text", 0x120], ["text", 0x121]],
		[["title", "目的"], ["text", 0x12A], ["text", 0x12B], ["map"], ["area", 0x1A, 2, 0x25, 0xD, 7, 2],
			["area", 0x24, 0x16, 0x33, 0x25, 7, 2], ["text", 0x12C], ["text", 0x12D], ["text", 0x12E],
			["text", 0x12F], ["points", _P3M2_POINTS], ["text", 0x130], ["points", _P3M2_POINTS], ["map_close"]],
		[["title", "敵兵力"], ["text", 0x122], ["text", 0x123], ["map"], ["points", _P3M2_POINTS],
			["text", 0x124], ["map_close"], ["text", 0x125], ["cell", 5, 9, 7, 1], ["text", 0x126],
			["cell", 6, 9, 7, 1], ["text", 0x127], ["cell", 6, 0xA, 7, 1], ["text", 0x128]],
		[["title", "敵兵力"], ["text", 0x129]],
	],
	33: [
		[["title", "状況"], ["text", 0x121], ["text", 0x122]],
		[["title", "目的"], ["text", 0x125], ["map"], ["points", [[0x43, 0x3C], [0xA, 0x41]]],
			["text", 0x126], ["text", 0x127],
			["points", [[9, 0x24], [0x19, 0x23], [0x29, 0x1F], [7, 0x2F], [0x1E, 0x30], [0x32, 0x29],
				[0x24, 0x3E], [0x3D, 0x32]]], ["map_close"], ["text", 0x128]],
		[["title", "敵兵力"], ["text", 0x124]],
		[["title", "敵兵力"], ["text", 0x123]],
	],
}


## A plan page at each wait (rules.plan_page_steps_pc98): [{"title", "texts" ([MES id, cut]:
## cut -1 the whole text, else up to its cut-th '@'), "views" (["map"]: the small map's window
## and picture; ["dots", [[x, y], ..]]: a line's 2 x 2 dots, colour 7), "blink" (the wait:
## ["wait"] a '@' in a text, ["points", pairs], ["area", x1, y1, x2, y2, colour, fill],
## ["cell", col, row, colour, mode]; null the end)}]. "map_close" puts back what the map's
## window saved (the map and its dots are gone). ats: {MES id: its '@' count}.
## Parts 1 and 2: a "dots" view also has its size, colour and op, ["frame", col, row] is a
## wait; `news`: the text of 1-4's "news" (plan_news), `target`: the cell of "target".
## friends: page D headed 味方兵力 ("friendly forces", D3 of "Fix bugs"): the program has the
## word, never used, and heads both C and D with 敵兵力 ("enemy forces").
static func page_steps(part: int, mission: int, page: int, ats := {}, friends := false,
		news := 0x124, target := [0, 0]) -> Array:
	var steps := []
	var title := ""
	var texts := []
	var views := []
	for it in PAGES.get(part * 10 + mission, [[], [], [], []])[page]:
		if it[0] == "news":
			it = ["text", news]
		elif it[0] == "target":
			it = ["frame"] + target
		match str(it[0]):
			"title":
				title = "味方兵力" if friends and page == 3 else it[1]
			"text":
				for j in int(ats.get(int(it[1]), 0)):
					steps.append({"title": title, "texts": texts + [[it[1], j]], "views": views, "blink": ["wait"]})
				texts = texts + [[it[1], -1]]
			"map":
				views = views + [it]
			"grid":
				pass
			"map_close":
				views = []
			"lines":
				var dots := []
				if it.size() > 2:                  # (parts 1 and 2: screen positions)
					for l in it[1]:
						dots += dotted_line(l[0], l[1], l[2], l[3], it[2], it[3])
					views = views + [["dots", dots, it[3], it[4], it[5]]]
					continue
				for l in it[1]:
					dots += dotted_line(l[0] + 0xB0, l[1] + 0x50, l[2] + 0xB0, l[3] + 0x50, 2, 2)
				views = views + [["dots", dots]]
			_:
				steps.append({"title": title, "texts": texts, "views": views, "blink": it})
	steps.append({"title": title, "texts": texts, "views": views, "blink": null})
	return steps


## 1-4's page A (rules.plan_news_pc98): its first text by how many crews have +2 0 and +4 not
## 0: [MES id, the first of them or -1, their count].
static func plan_news(w: Pd2World) -> Array:
	var who := -1
	var n := 0
	for c in 64:
		if w.mem8(CREWS + 16 * c + 2) == 0 and w.mem8(CREWS + 16 * c + 4) != 0:
			n += 1
			if who < 0:
				who = c
	return [0x124 if n == 0 else 0x125 if n == 1 else 0x126, who, n]


# --- the plan editor (474:163) ---------------------------------------------------------

## The plan editor's windows (rules.plan_orders_pc98's hooks): answers only, the editor
## writes the log.
class EditorHooks:
	## 474:A5E's pointer: [x, y, left, right]
	func mouse() -> Array:
		return [8, 0x20, 0, 1]

	## FDC:A86, a list of n rows: the row, -2 closed
	func pick(_kind: String, _n: int) -> int:
		return -2

	## the site list's question: non-zero yes
	func yesno() -> int:
		return 1

	## the orders hook's box: 0 leaves
	func box(_msg: int) -> int:
		return 0


## 474:CD7's state (rules.PlanViewPc98): the target marker DS:0x8444-0x844A (x0 = -1 none)
## and the group drawn last DS:0x844C.
static func view() -> Dictionary:
	return {"marker": [-1, -1, -1, -1], "last": -1}


static func _cell(x: int, y: int) -> Array:
	return [(x * 24 + 9) & 0xFFFF, (y * 24 + 0x21) & 0xFFFF, (x * 24 + 0x1F) & 0xFFFF, (y * 24 + 0x37) & 0xFFFF]


static func _marker_off(v: Dictionary, log: Array) -> void:
	var m: Array = v.marker
	if Flight.s16(m[0] & 0xFFFF) != -1:
		log.append(["rect", m[0], m[1], m[2], m[3], 4, 0xF, 2])
		log.append(["rect", (m[0] + 2) & 0xFFFF, (m[1] + 2) & 0xFFFF, (m[2] - 2) & 0xFFFF, (m[3] - 2) & 0xFFFF, 4, 0xF, 2])
	m[0] = 0xFFFF


static func _win(log: Array, x: int, y: int, width: int) -> void:
	log.append(["win", x, y, width])


## 474:CD7(g), the editor's panel for group g (rules.plan_show_pc98).
static func plan_show(w: Pd2World, v: Dictionary, g: int, log: Array) -> void:
	var typ := Flight.gb(w, g, 0x21) & 0xF
	var e := 6 + 0x1C * typ
	for row in [[0x188, 0xF6, 0xC, 0x84E8, ["sign", Flight.gb(w, g, 1)]], [0x1F0, 0xF6, 0xF, 0x84F1, ["name", Flight.gb(w, g, 0)]],
			[0x188, 0x106, 0x1C, 0x84FA, ["typename", _rec(w, e)]]]:
		_win(log, row[0], row[1], row[2])
		log.append(["fmt", row[3], row[4]])
		log.append(["put", null])
		log.append(["end"])
	_win(log, 0x188, 0x154, 0x1C)
	log.append(["fmt", 0x8503, 0xC])
	log.append(["put", null])
	for i in 3:
		if _req_ok(w, g, typ, i):
			var m := typ * 9 + i * 3 + 0x31
			log.append(["text", m])
			log.append(["fmt", 0x1000 + m])
			log.append(["put", null])
			if i < 2:
				log.append(["put", 0x8506])
	log.append(["end"])
	_win(log, 0x188, 0x116, 0x13)
	log.append(["text", 0xC1 + typ])
	log.append(["fmt", 0x8508, 0x1000 + 0xC1 + typ])
	log.append(["put", null])
	log.append(["end"])
	_win(log, 0x230, 0x116, 5)
	log.append(["time", Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8])
	log.append(["fmt", 0x8511, 0x3000])
	log.append(["put", null])
	log.append(["end"])
	_win(log, 0x188, 0x136, 0x11)
	log.append(["text", 0xD1 + typ])
	log.append(["fmt", 0x8515, 0x1000 + 0xD1 + typ])
	log.append(["put", null])
	log.append(["end"])
	var kind := _rec(w, e + 0x1A)
	if kind == 0:
		if v.last != g:
			var tx := Flight.s8(Flight.gb(w, g, 0x1A))
			var ty := Flight.s8(Flight.gb(w, g, 0x1B))
			var r := _cell(tx, ty)
			if Flight.s16(v.marker[0] & 0xFFFF) != -1:
				_marker_off(v, log)
			log.append(["cursor", 0x190])
			for _i in 4:
				log.append(["wait", 3, 0])
				log.append(["rect", r[0], r[1], r[2], r[3], 4, 0xF, 2])
			v.marker = r.duplicate()
			log.append(["rect", r[0], r[1], r[2], r[3], 4, 0xF, 2])
			log.append(["rect", r[0] + 2, r[1] + 2, (r[2] - 2) & 0xFFFF, (r[3] - 2) & 0xFFFF, 4, 0xF, 2])
			log.append(["cursor", 0x16C])
			_win(log, 0x218, 0x136, 0xA)
			log.append(["fmt", 0x851E, tx & 0xFFFF, ty & 0xFFFF])
			log.append(["put", null])
			log.append(["end"])
	elif kind >= 1 and kind <= 3:
		_marker_off(v, log)
		_win(log, 0x218, 0x136, 0xA)
		log.append(["put", ["dirname" if kind == 1 else "sitename", Flight.s8(Flight.gb(w, g, 0x1F))]])
		log.append(["end"])
	elif kind == 4:
		_win(log, 0x218, 0x136, 0xA)
		log.append(["fmt", 0x8526, 0x5E31])
		log.append(["put", null])
		log.append(["end"])
	else:
		_marker_off(v, log)
	_win(log, 0x188, 0x38, 0x1C)
	log.append(["text", 0xE1 + typ])
	log.append(["fmt", 0x1000 + 0xE1 + typ])
	log.append(["put", null])
	log.append(["end"])
	v.last = g


## 474:A5E, the target picker (rules.plan_target_pc98): [result, x, y].
static func plan_target(w: Pd2World, hooks: EditorHooks, log: Array) -> Array:
	log.append(["cursor", 0x190])
	var si := -1
	var di := -1
	var cx := -1
	var cy := -1
	var left := 0
	var right := 0
	while true:
		if left or right:
			if not (cx == w.ds16(0x50AD95) and cy == w.ds16(0x50AD97) and not right):
				break
		var p := hooks.mouse()
		var x: int = p[0]
		var y: int = p[1]
		left = p[2]
		right = p[3]
		cx = (x - 8) / 24
		cy = (y - 0x20) / 24
		if cx != si or cy != di:
			if si != -1:
				log.append(["rect"] + _cell(si, di) + [4, 7, 2])
			si = cx
			di = cy
			log.append(["rect"] + _cell(si, di) + [4, 7, 2])
	log.append(["rect"] + _cell(si, di) + [4, 7, 2])
	log.append(["cursor", 0x16C])
	if right:
		return [0, si, di]
	var r := _cell(si, di)
	var k := 0
	var j := -4
	while j < 12:
		if k % 2:
			log.append(["wait", 1, 0])
		if k < 12:
			log.append(["rect", (r[0] + k) & 0xFFFF, (r[1] + k) & 0xFFFF, (r[2] - k) & 0xFFFF, (r[3] - k) & 0xFFFF, 4, 7, 1])
		if j >= 0:
			log.append(["rect", (r[0] + j) & 0xFFFF, (r[1] + j) & 0xFFFF, (r[2] - j) & 0xFFFF, (r[3] - j) & 0xFFFF, 4, 7, 1])
		k += 1
		j += 1
	return [1, si, di]


static func _pick(hooks: EditorHooks, log: Array, kind: String, n: int) -> int:
	log.append(["pick", n & 0xFFFF])
	return hooks.pick(kind, n)


## BRIEFn's orders hook, run when the plan editor is left (rules.plan_orders_hook_pc98): -1.
## 1-1 and 1-3 go over the groups 0, 2 and 4: on foot (type 7x) +3 bit 0 is cleared and the
## pilots go back to the pool, else it is set. Kept: +0 bit 2 is cleared on the member that
## takes the pilot's slot (none: group 0's name, +0) and the scan goes on from slot 1.
static func orders_hook(w: Pd2World, mission: int) -> int:
	if w.adv_part == 1 and mission in [1, 3]:
		for g in [0, 2, 4]:
			var a: int = Flight.GROUPS + 35 * g
			if w.mem8(a + 0x21) & 0xF0 != 0x70:
				w.mem_write(a + 3, w.mem8(a + 3) | 1)
				continue
			w.mem_write(a + 3, w.mem8(a + 3) & 0xFE)
			if w.mem8(a + 5) == 0:
				continue
			var i := 0
			while i < 16:
				var u := w.mem8(a + 6 + i)
				if u != 0xFF and w.mem8(CREWS + 16 * u + 3) == 1:
					var lost := Action.group_drop_player_pc98(w, g, u)
					var v := w.mem8(a + 6 + i)
					var b: int = Flight.GROUPS if v == 0xFF else UNITS + 55 * v
					w.mem_write(b, w.mem8(b) & 0xFB)
					if lost and i:
						if not w.safe_hit("P25", "orders hook: a pilot the group does not have (endless)"):
							w.fault = "plan_orders_hook_pc98: endless"
							return -1
					else:
						i = 0
				i += 1
	return -1


## BRIEF3's plan editor 474:163 (rules.plan_orders_pc98): group 0 shown, then each region
## (0 leave, 1 select, 2 name, 3 type, 4 time, 5 target / direction / site) until a leave.
## `orders` is the mission's orders hook's answer (-1 in every mission; orders_hook runs it).
## Returns the log.
static func plan_orders(w: Pd2World, hooks: EditorHooks, regions: Array, v: Dictionary, orders := -1) -> Array:
	var log := []
	var g := 0
	plan_show(w, v, g, log)
	var q := regions.duplicate()
	while true:
		var r: int = int(q.pop_front()) if not q.is_empty() else 0
		if r == 0:
			if orders < 0:
				_marker_off(v, log)
				v.last = -1
				return log
			log.append(["box", 0x20 + orders])
			if hooks.box(0x20 + orders) == 0:
				_marker_off(v, log)
				v.last = -1
				return log
		elif r == 1:
			var rows := []
			for h in 23:
				if Flight.gb(w, h, 2) & 1 and (h >= 12 or h % 2 == 0):
					rows.append(h)
			var c := _pick(hooks, log, "group", rows.size())
			if c >= 0:
				if c >= rows.size():
					w.fault = "plan_orders_pc98: a group row past the list"
					return log
				if rows[c] != g:
					g = rows[c]
					plan_show(w, v, g, log)
		elif r == 2:
			var c := _pick(hooks, log, "name", 34)
			if c >= 0 and c != Flight.gb(w, g, 0):
				Flight.setgb(w, g, 0, c)
				plan_show(w, v, g, log)
		elif r == 3:
			var rows := Plan.rows_types(w, g)
			if not rows.is_empty():
				var c := _pick(hooks, log, "type", rows.size())
				if c >= 0:
					if c >= rows.size():
						w.fault = "plan_orders_pc98: a type row past the list"
						return log
					if rows[c] != Flight.gb(w, g, 0x21) & 15:
						v.last = -1
						Plan.set_type(w, g, rows[c])
						plan_show(w, v, g, log)
		elif r == 4:
			var e := Plan.entry(Flight.gb(w, g, 0x21))
			var first := Plan._rec16(w, e + 0x16)
			var n := Flight.s16((Plan._rec16(w, e + 0x18) - first + 1) & 0xFFFF)
			if n < 0:
				w.fault = "plan_orders_pc98: a time list of negative length"
				return log
			if n:
				var c := _pick(hooks, log, "time", n)
				if c >= 0:
					var t := (first + c) & 0xFFFF
					Flight.setgb(w, g, 0x1D, t & 0xFF)
					Flight.setgb(w, g, 0x1E, t >> 8)
					plan_show(w, v, g, log)
		elif r == 5:
			var kind := _rec(w, Plan.entry(Flight.gb(w, g, 0x21)) + 0x1A)
			if kind == 0:
				var t := plan_target(w, hooks, log)
				if t[0]:
					v.last = -1
					Flight.setgb(w, g, 0x1A, t[1])
					Flight.setgb(w, g, 0x1B, t[2])
					plan_show(w, v, g, log)
			elif kind == 1:
				var c := _pick(hooks, log, "direction", 8)
				if c >= 0 and c != Flight.s8(Flight.gb(w, g, 0x1F)):
					if c <= 7:
						log.append(["flash"])
					Flight.setgb(w, g, 0x1F, c)
					plan_show(w, v, g, log)
			elif kind == 2 or kind == 3:
				var rows := Plan.sites(w, Plan.SITES_A if kind == 2 else Plan.SITES_B)
				while true:
					var c := _pick(hooks, log, "site", rows.size())
					if c == -2:
						break
					if c < 0 or c >= rows.size():
						w.fault = "plan_orders_pc98: a site row past the list"
						return log
					log.append(["flash"])
					log.append(["yesno"])
					if hooks.yesno():
						Flight.setgb(w, g, 0x1F, rows[c])
						plan_show(w, v, g, log)
						break
	return log


# --- the armament screen (9D4:0) -------------------------------------------------------

## 9D4:0's windows (rules.EquipHooksPc98): answers only.
class ArmHooks:
	## FDC:A86: an answer (column headers first), -2 closed
	func list(_n: int, _headers: int) -> int:
		return -2

	## FDC:4A7 with its default: non-zero yes
	func ask(_msg: int, default: int) -> int:
		return default

	## the template menu 36A4 (a stand-in)
	func template(_c: int, _k: int) -> void:
		pass

	## the BIOS shift keys (0:053A; Ctrl + Alt = 0x18 opens the debug menu)
	func shift_keys() -> int:
		return 0

	## (the port's, for its windows: the list the next `list` shows: "machine" / "slot" /
	## "item" [rows as they stand], "pocket" [has, magazines' launchers], "template"; and
	## "layout" [the screen's layout] when the buttons run out)
	func showing(_kind: String, _data: Array) -> void:
		pass

	## (the port's: the buttons ran out without the screen closing)
	func ran_out() -> void:
		pass


const STOCK_MACH := 0x506654
const STOCK_LAUN := 0x506674
const STOCK_AMMO := 0x5066D4


static func _lb(w: Pd2World, l: int, f: int) -> int:
	return w.mem8(0x50B1D5 + 17 * l + f)


static func _ab(w: Pd2World, a: int, f: int) -> int:
	return w.mem8(0x50B835 + 12 * a + f)


static func _stock_add(w: Pd2World, addr: int, d: int) -> void:
	w.mem_write(addr, w.mem8(addr) + d)


## 9D4:1F4E (rules.equip_slot_list_pc98): [launcher, round] pairs slot s takes.
static func slot_list(w: Pd2World, k: int, s: int) -> Array:
	var t92 := w.ds16(0x50AD92)
	var m := Flight.s8(Flight.ub(w, k, 0xC))
	var mask := w.mem8(MACHS + 31 * m + 0xB + 2 * s) | w.mem8(MACHS + 31 * m + 0xC + 2 * s) << 8
	var out := []
	for lid in 96:
		var lm := _lb(w, lid, 0) | _lb(w, lid, 1) << 8
		if not lm & mask or _lb(w, lid, 0xE) or _lb(w, lid, 0x10) > t92:
			continue
		var takes := []
		for i in 3:
			takes.append(Flight.s8(_lb(w, lid, 0xA + i)))
		for i in 3:
			var a: int = takes[i]
			if a == -1:
				break
			if i == 1 and takes[0] == takes[1]:
				continue
			if _ab(w, a, 0xA) <= t92:
				out.append([lid, a])
	return out


## 9D4:27B0 with 2B25 (rules.equip_item_list_pc98): the pocket items.
static func item_list(w: Pd2World) -> Array:
	var t92 := w.ds16(0x50AD92)
	var out := []
	for a in 96:
		var f := _ab(w, a, 7)
		var kd := (f >> 2) & 0xF
		if _ab(w, a, 8) == 0 and f & 0x40 and _ab(w, a, 0xA) <= t92 and (f & 0x80 or (kd >= 10 and kd <= 14)):
			out.append(a)
	return out


## 9D4:27B0 with 2B8A (rules.equip_magazine_list_pc98): launcher lid's rounds in by now.
static func magazine_list(w: Pd2World, lid: int) -> Array:
	var t92 := w.ds16(0x50AD92)
	var takes := []
	for i in 3:
		takes.append(Flight.s8(_lb(w, lid, 0xA + i)))
	var out := []
	for a in 96:
		if a in takes and _ab(w, a, 0xA) <= t92:
			out.append(a)
	return out


## The pickers' loop 9D4:1762 / 1CC4 / 2904 (rules._equip_pick_pc98): the row picked, or
## null (closed, or a fault).
static func _arm_pick(w: Pd2World, hooks: ArmHooks, log: Array, n: int, offset: int, keep: int, table: String,
		rows: Array, first: int, refuse: Callable) -> Variant:
	var last := -1
	while true:
		log.append(["list", n])
		var a := hooks.list(n, offset)
		if a == last:
			continue
		if a < keep:
			last = a
		if a == -2:
			return null
		if a >= 0 and a < offset:
			var tail := rows.slice(first)
			ListSort.sort(w, tail, table, a)
			for i in tail.size():
				rows[first + i] = tail[i]
			continue
		var j := a - offset
		if j < 0 or j >= rows.size():
			w.fault = "equipment_screen_pc98: a list answer outside the rows"
			return null
		var msg: Variant = refuse.call(rows[j])
		if msg == null:
			return rows[j]
		log.append(["text", msg])
		log.append(["box", 0x1000 + int(msg)])
	return null


static func _slot_drawn(layout: int, s: int) -> bool:
	return layout == 2 and s < 6 or layout == 0 and s < 4 or layout == 1 and s < 3


static func _class_raw(w: Pd2World, m: int) -> int:
	return w.mem8(MACHS + 31 * m) & 0xF


static func _arm_text_box(log: Array, msg: int) -> void:
	log.append(["text", msg])
	log.append(["box", 0x1000 + msg])


static func _arm_ask(hooks: ArmHooks, log: Array, msg: int, default: int) -> bool:
	log.append(["text", msg])
	log.append(["ask", 0x1000 + msg, default])
	return hooks.ask(msg, default) != 0


## BRIEF3's armament screen 9D4:0 for unit k (rules.equipment_screen_pc98; its buttons
## are listed there). Returns the log.
static func equipment_screen(w: Pd2World, k: int, hooks: ArmHooks, buttons: Array) -> Array:
	var log := []
	var base := UNITS + 55 * k
	var copy := PackedByteArray()
	for i in 55:
		copy.append(w.mem8(base + i))
	var changed := false
	var m0 := Flight.s8(w.mem8(base + 0xC))
	var layout := 0
	if m0 == -1:
		layout = 0 if w.crew[16 * k + 3] == 0 else 2
	elif w.crew[16 * k + 3] == 1:
		layout = 2
	else:
		layout = 0 if _class_raw(w, m0) == 0 else 1
	for bv in buttons:
		var b := int(bv)
		var m := Flight.s8(w.mem8(base + 0xC))
		if b == -2:
			log.append(["list", 3])
			hooks.showing("template", [])
			var c := hooks.list(3, 0)
			if c >= 0:
				log.append(["template", c])
				hooks.template(c, k)
		elif b == 2:
			var rows := Equipment.machine_list(w, k)
			if rows.is_empty():
				_arm_text_box(log, 0x1AE)
				continue
			log.append(["text", 0x1AF])
			hooks.showing("machine", [rows])
			var pick: Variant = _arm_pick(w, hooks, log, rows.size(), 6, 6, ListSort.MACHINE, rows, 0,
					func(e): return null if w.mem8(STOCK_MACH + e) else 0x1B0)
			if w.fault != "":
				return log
			if pick == null:
				continue
			changed = true
			layout = Flight._machine_class(w, pick)
			Equipment.free_all(w, k)
			w.mem_write(base + 0xC, pick)
			_stock_add(w, STOCK_MACH + pick, -1)
		elif b == 3:
			if m == -1:
				_arm_text_box(log, 0x1DE)
			elif _arm_ask(hooks, log, 0x1A3, 1):
				Equipment.free_all(w, k)
				changed = true
		elif b == 4:
			var g := w.crew[16 * k + 5]
			if g == 0xFF:
				return log
			var old := Flight.s8(copy[0xC])
			var leave := false
			if Flight._machine_class(w, m) != Flight._machine_class(w, old):
				leave = true
			elif Flight._machine_class(w, old) == 2:
				var pilots := 0
				for i in Flight.gb(w, g, 5):
					if w.mem8(CREWS + 16 * Flight.gb(w, g, 6 + i) + 3) == 1:
						pilots += 1
				if pilots > 1 and old != m and not (old in [7, 12] and m in [7, 12]):
					leave = true
				var c := _class_raw(w, m)
				if c == 2 or c == 3:
					if g >= 11:
						leave = true
				elif (c == 4 or c == 5) and g < 12:
					leave = true
			if m == -1:
				if _arm_ask(hooks, log, 0x1DA, 0):
					_leave_group(w, g, k, base)
					return log
			elif leave:
				if _arm_ask(hooks, log, 0x1A4, 0):
					_leave_group(w, g, k, base)
					return log
			else:
				return log
		elif b == 5:
			if not changed:
				return log
			if _arm_ask(hooks, log, 0x1A5, 1):
				var total := Equipment.stock_total(w, k)
				Equipment.free_all(w, k)
				for i in 55:
					w.mem_write(base + i, copy[i])
				if Flight.s8(w.mem8(base + 0xC)) != -1:
					for s in 6:
						var l := Flight.s8(w.mem8(base + 0xF + 2 * s))
						if l != -1:
							_stock_add(w, STOCK_LAUN + l, -1)
					for p in 6:
						var a := Flight.s8(w.mem8(base + 0x1B + 2 * p))
						if a != -1:
							_stock_add(w, STOCK_AMMO + a, -1)
					_stock_add(w, STOCK_MACH + Flight.s8(w.mem8(base + 0xC)), -1)
				if w.fix_bugs:
					Equipment.stock_settle(w, k, total)     # (B5)
				return log
		elif b >= 6 and b <= 11:
			var s := b - 6
			if m == -1:
				_arm_text_box(log, 0x1DE)
				continue
			var has := Flight.s8(w.mem8(base + 0xF + 2 * s)) != -1
			var ents := slot_list(w, k, s)
			if ents.is_empty() and not has:
				_arm_text_box(log, 0x1B1)
				continue
			for _e in ents:
				log.append(["text", 0x1B5])
			log.append(["text", 0x1B2])
			var rows: Array = (["remove"] if has else []) + ents
			hooks.showing("slot", [rows, s])
			var refuse := func(e):
				if e is String:
					return null
				if not w.mem8(STOCK_LAUN + e[0]):
					return 0x1B3
				if not w.mem8(STOCK_AMMO + e[1]):
					return 0x1B4
				return null
			var pick: Variant = _arm_pick(w, hooks, log, rows.size(), 0xD, 0xC, ListSort.SLOT98, rows, int(has), refuse)
			if w.fault != "":
				return log
			if pick == null:
				continue
			if has:                     # 9D4:1688 redraws what it frees
				var nib := w.mem8(base + 0x10 + 2 * s) & 0xF
				if nib < 6 and Flight.s8(w.mem8(base + 0x1B + 2 * nib)) != -1 or _slot_drawn(Flight._machine_class(w, m), s):
					changed = true
			Equipment.free_slot(w, k, s)
			if not pick is String:
				var lid: int = pick[0]
				var a: int = pick[1]
				w.mem_write(base + 0xF + 2 * s, lid)
				w.mem_write(base + 0x10 + 2 * s, ((w.mem8(base + 0x10 + 2 * s) & 0xF0) | ((s + 6) & 0xF)) & 0xCF)
				_stock_add(w, STOCK_LAUN + lid, -1)
				w.mem_write(base + 0x1B + 2 * (s + 6), a)
				w.mem_write(base + 0x1C + 2 * (s + 6), _ab(w, a, 0) & 0x3F)
				_stock_add(w, STOCK_AMMO + a, -1)
				if _slot_drawn(layout, s):
					changed = true
		elif b >= 12 and b <= 24 and b != 0x12:
			if m == -1:
				_arm_text_box(log, 0x1DE)
				continue
			var p := b - 12 if b < 0x13 else b - 0x13
			if p >= w.mem8(MACHS + 31 * m + 0x17):
				continue
			var mags := []
			for s in 6:
				var l := Flight.s8(w.mem8(base + 0xF + 2 * s))
				if l != -1 and _lb(w, l, 9) & 1:
					mags.append(l)
			var has := Flight.s8(w.mem8(base + 0x1B + 2 * p)) != -1
			if has:
				log.append(["text", 0x1A6])
			log.append(["text", 0x1A7])
			for _x in mags:
				log.append(["text", 0x1A8])
			var n := mags.size() + 1 + int(has)
			log.append(["list", n])
			hooks.showing("pocket", [has, mags])
			var c := hooks.list(n, 0)
			if c == -2:
				continue
			var got: Variant = "garbage"
			if has:
				c -= 1
				if c == -1:
					got = "remove"
			if c >= 0:
				if c > mags.size():
					w.fault = "equipment_screen_pc98: a pocket menu row past the magazines"
					return log
				var ents2 := []
				var empty := 0
				if c == 0:
					ents2 = item_list(w)
					empty = 0x1B6
				else:
					ents2 = magazine_list(w, mags[c - 1])
					empty = 0x1B9
				if ents2.is_empty():
					_arm_text_box(log, empty)
					got = "remove"
				else:
					for _e in ents2:
						log.append(["text", 0x1B7])
					log.append(["text", 0x1B8])
					hooks.showing("item", [ents2])
					got = _arm_pick(w, hooks, log, ents2.size(), 7, 7, ListSort.ITEM98, ents2, 0,
							func(e): return null if w.mem8(STOCK_AMMO + e) else 0x1B0)
					if w.fault != "":
						return log
					if got == null:
						continue
			if got is String and got == "garbage":
				w.fault = "equipment_screen_pc98: a pocket answer the code leaves unset"
				return log
			if has:                     # 9D4:1713 redraws the pocket it empties
				changed = true
			Equipment.free_pocket(w, k, p)
			if not got is String:
				w.mem_write(base + 0x1B + 2 * p, got)
				w.mem_write(base + 0x1C + 2 * p, _ab(w, got, 0) & 0x3F)
				_stock_add(w, STOCK_AMMO + got, -1)
				changed = true
		elif b == 0x12:
			if hooks.shift_keys() == 0x18:
				w.fault = "equipment_screen_pc98: the debug menu"
				return log
	hooks.showing("layout", [layout])
	hooks.ran_out()
	return log


# --- the armament lists' rows (9D4:196F / 1F4E / 27B0; rules.arm_*_rows_pc98) -------------

## A text's length in Shift-JIS bytes: ASCII and half-width katakana 1, the rest 2.
static func sjis_len(t: String) -> int:
	var n := 0
	for i in t.length():
		var c := t.unicode_at(i)
		n += 1 if c < 0x80 or (c >= 0xFF61 and c <= 0xFF9F) else 2
	return n


## Borland's sprintf (0:33F5) as the rows use it (rules.c_sprintf): %[-][width] s / d / c,
## widths in Shift-JIS bytes, %d signed 16 bits, %%; "%a" and the like copied as they are.
## A %c of 0 (the string's end in C) gives U+E000, which slot_rows cuts at.
static func c_sprintf(fmt: String, args: Array) -> String:
	var out := ""
	var ai := 0
	var i := 0
	while i < fmt.length():
		var ch := fmt[i]
		if ch != "%":
			out += ch
			i += 1
			continue
		var j := i + 1
		var left := j < fmt.length() and fmt[j] == "-"
		if left:
			j += 1
		var width := 0
		while j < fmt.length() and fmt[j] >= "0" and fmt[j] <= "9":
			width = width * 10 + int(fmt[j])
			j += 1
		var conv := fmt[j] if j < fmt.length() else ""
		if conv == "%":
			out += "%"
		elif conv == "s" or conv == "d" or conv == "c":
			var v: Variant = args[ai]
			ai += 1
			var t := ""
			if conv == "s":
				t = str(v)
			elif conv == "d":
				t = str(Flight.s16(int(v) & 0xFFFF))
			else:
				t = char(int(v) & 0xFF) if int(v) & 0xFF else "\uE000"
			var pad := " ".repeat(maxi(0, width - sjis_len(t)))
			out += t + pad if left else pad + t
		else:
			out += fmt.substr(i, j + 1 - i)
		i = j + 1
	return out


static func _stock(w: Pd2World, base: int, i: int) -> int:
	return w.mem8(0x506654 - 0x138 + base + i)


static func _nm(names: Array, i: int) -> String:
	return str(names[i]) if i < names.size() else ""


## 9D4:196F, the machine list's rows (rules.arm_machine_rows_pc98); names: the name table
## (TACTICSn's order: 288 + m the machines).
static func machine_rows(w: Pd2World, k: int, names: Array) -> Array:
	var out := []
	for m in Equipment.machine_list(w, k):
		var b: int = MACHS + 31 * m
		var st := _stock(w, 0x138, m)
		var q := Flight.s8(w.crew[16 * k + 9]) * w.mem8(b + 0x18)
		q = int(q / 10.0) if q >= 0 else -int(-q / 10.0)
		var vals := [_nm(names, 288 + m), w.mem8(b + 4), w.mem8(b + 5), w.mem8(b + 6), w.mem8(b + 7),
			w.mem8(b + 8), w.mem8(b + 0x18), q, st]
		if w.crew[16 * k + 3] == 0:
			out.append(c_sprintf("%s%-17s%4d %4d %4d %2d:%1d %2d0%%(%2d) %2d%aFF", [("%a4F" if st == 0 else "%a7F")] + vals))
		else:
			out.append(c_sprintf("%-17s%4d %4d %4d %2d:%1d %2d0%%(%2d) %2d", vals))
	return out


static func _fig(v: int) -> String:
	return c_sprintf("%4s", ["**"]) if v == 0xFF else c_sprintf("%4d", [v])


## 9D4:1F4E, slot s's rows (rules.arm_slot_rows_pc98): the remove row first when the slot
## holds a launcher, then MES 0x1B5 (row_fmt) per slot_list entry; the round columns +4 /
## +5 read the launcher's first round; "DRMS"[4] is the table's NUL, which ends the row.
## texts: [武器をはずす (DS:0x8B76), ○ (0x8FAE), × (0x8FB1)] (a translation's in the port's window).
static func slot_rows(w: Pd2World, k: int, s: int, names: Array, row_fmt: String,
		texts := ["武器をはずす", "○", "×"]) -> Array:
	var out := []
	if Flight.s8(w.mem8(UNITS + 55 * k + 0xF + 2 * s)) != -1:
		out.append(c_sprintf("%30s%-46s", ["%a7F", texts[0]]))
	var drms := [0x44, 0x52, 0x4D, 0x53, 0, 0x2D, 0x20, 0x2B]       # DS:0x5E07
	for e in slot_list(w, k, s):
		var l: int = e[0]
		var a: int = e[1]
		var L := func(f: int) -> int: return _lb(w, l, f)
		var A := func(f: int) -> int: return _ab(w, a, f)
		var a0 := Flight.s8(L.call(0xA))
		var A0 := func(f: int) -> int: return _ab(w, a0, f)
		var ls := _stock(w, 0x158, l)
		var ast := _stock(w, 0x1B8, a)
		var rnd := ""
		if Flight.s8(A.call(0)) < 0:
			rnd = c_sprintf("%-20s", [_nm(names, 352 + a)])
		elif L.call(0xB) == 0xFF:
			rnd = c_sprintf("%-14sx%2d", [_nm(names, 352 + a), Flight.s8(A.call(0))])
		else:
			rnd = c_sprintf("%-14sx%2d %2d", [_nm(names, 352 + a), Flight.s8(A.call(0)), ast])
		var hand: int = (((L.call(7) & 0x1F) ^ 0x10) - 0x10 + (A.call(6) & 0x1F)) & 0xFF
		var word: int = L.call(7) | L.call(8) << 8
		var bits := Flight.s16((word << 6) & 0xFFFF) >> 11
		var row := c_sprintf(row_fmt, ["%a4F" if ls == 0 or ast == 0 else "%a7F", _nm(names, l),
			(L.call(4) + A.call(3)) & 0xFF, _fig(L.call(2)), (L.call(3) + A.call(1)) & 0xFF, _fig(L.call(5)),
			(L.call(6) + A.call(2)) & 0xFF, A0.call(4), A0.call(5), -hand, bits,
			Flight.s8(drms[(L.call(8) >> 2) & 7]), (L.call(8) >> 5) & 7, ls,
			texts[1] if L.call(9) & 1 else texts[2], rnd])
		var nul := row.find("\uE000")
		out.append(row if nul < 0 else row.substr(0, nul))
	return out


## 9D4:27B0, the pocket items' / magazines' rows (rules.arm_item_rows_pc98): MES 0x1B7.
static func item_rows(w: Pd2World, rounds: Array, names: Array, row_fmt: String) -> Array:
	var out := []
	for av in rounds:
		var a: int = av
		var A := func(f: int) -> int: return _ab(w, a, f)
		var st := _stock(w, 0x1B8, a)
		var cnt := "  --" if A.call(0) == 0xFF else c_sprintf("%4d", [Flight.s8(A.call(0))])
		out.append(c_sprintf(row_fmt, ["%a4F" if st == 0 else "%a7F", _nm(names, 352 + a), cnt,
			A.call(1), A.call(2), A.call(4), A.call(5), -(A.call(6) & 0x1F),
			((A.call(6) | A.call(7) << 8) >> 5) & 0x1F, st]))
	return out


# --- the armament screen's windows (9D4:AF9 / DCD / 101D / 122B; rules.arm_*_window_pc98) --

static func _hex_1161(a: int, b: int) -> int:
	var hi := ((a - 0x37 if a >= 0x41 else a - 0x30) << 4) & 0xFF
	return (b + hi - 0x37 if b >= 0x41 else b + hi - 0x30) & 0xFF


## BRIEFn's formatter 1161:8 (rules.fmt_1161) on the port's text: a full-width character
## is a Shift-JIS pair (2 columns), "\u0001" + a character a colour code (01 HH), "\u0004" +
## a character that many full-width spaces. "%s" is left-justified and cut at its width,
## "%d" / "%x" right-justified, "%c" counts no column; a %c of 0 ends the text. Formats the
## program would hang on (an unknown letter, a '-' flag) or stop at (0x800 columns) set
## w.fault when a world is given, else return what was written.
static func fmt_1161(fmt: String, args: Array, w: Pd2World = null) -> String:
	var out := ""
	var n := 0
	var i := 0
	var ai := 0
	var at := func(j: int) -> int: return fmt.unicode_at(j) if j < fmt.length() else 0
	while true:
		if n >= 0x800:
			if w:
				w.fault = "fmt_1161: past 0x800 columns: the program exits"
			break
		var c: int = at.call(i)
		if c == 0:
			break
		if sjis_len(char(c)) == 2:
			out += char(c)
			i += 1
			n += 2
		elif c == 4:
			out += "　".repeat(at.call(i + 1))
			n += 2 * at.call(i + 1)
			i += 2
		elif c == 1:
			out += fmt.substr(i, 2)
			i += 2
			n += 1
		elif c == 0x25:
			var nxt: int = at.call(i + 1)
			if nxt == 0x25:
				out += "%"
				i += 2
				n += 1
				continue
			var width := 0
			if nxt >= 0x30 and nxt <= 0x39:
				var j := i + 1
				while at.call(j) >= 0x30 and at.call(j) <= 0x39:
					width = width * 10 + at.call(j) - 0x30
					j += 1
				width = mini(width, 80)
				i = j - 1
				nxt = at.call(i + 1)
			if nxt == 0x73:
				var t := str(args[ai]) if ai < args.size() and args[ai] != null else ""
				ai += 1
				var used := 0
				var k := 0
				while k < t.length():
					var ch := t.unicode_at(k)
					if ch == 0x25 and k + 3 < t.length() and t.unicode_at(k + 1) == 0x61:
						out += "\u0001" + char(_hex_1161(t.unicode_at(k + 2), t.unicode_at(k + 3)))
						n += 2
						k += 4
						continue
					k += 1
					if sjis_len(char(ch)) == 2:
						if width == 0 or width > used:
							out += char(ch)
							n += 2
						used += 2
					else:
						if width == 0 or width > used:
							out += char(ch)
							n += 1
						if ch == 1:
							if k < t.length():
								out += t[k]
							k += 1
						else:
							used += 1
				while width > used:
					width -= 1
					out += " "
					n += 1
				i += 2
			elif nxt == 0x64 or nxt == 0x6C or nxt == 0x78:
				var v := int(args[ai])
				ai += 1
				var t := ""
				if nxt == 0x6C:
					v &= 0xFFFFFFFF
					t = str(v - (1 << 32) if v & 0x80000000 else v)
				else:
					v = Flight.s16(v & 0xFFFF)
					t = str(v) if nxt == 0x64 or v < 0 else "%X" % v
				while width > t.length():
					width -= 1
					out += " "
					n += 1
				out += t
				n += t.length()
				i += 2
			elif nxt == 0x63:
				var v := int(args[ai]) & 0xFF
				ai += 1
				if v == 0:
					break
				out += char(v)
				i += 2
			elif nxt == 0x61:
				out += "\u0001" + char(_hex_1161(at.call(i + 2), at.call(i + 3)))
				i += 4
				n += 2
			elif nxt == 0x62:
				out += "\u0001" + char(int(args[ai]) & 0xFF)
				ai += 1
				i += 2
				n += 2
			else:
				if w:
					w.fault = "fmt_1161: \"%%%s\": the program loops for ever" % char(nxt)
				break
		elif c == 0x5C:
			var nxt: int = at.call(i + 1)
			if nxt == 0x6E:
				out += "\r"
			elif nxt == 0x72:
				out += "\n"
			i += 2
			n += 1
		else:
			out += char(c)
			i += 1
			n += 1
	return out


## A PC-98 round record's byte (rules._pc98_round_byte): round -1 reads launcher 95's end.
static func _round_byte(w: Pd2World, a: int, f: int) -> int:
	if a >= 0:
		return _ab(w, a, f)
	var off := 96 * 17 + 11 * a + f
	return _lb(w, off / 17, off % 17)


## 132A:164, the slot figure (rules.slot_accuracy_pc98); a round of capacity 0 divides by
## zero (P1: play-safe takes 1); -1 with w.fault otherwise.
static func slot_accuracy(w: Pd2World, k: int, s: int) -> int:
	var base := UNITS + 55 * k
	var lid := Flight.s8(w.mem8(base + 0xF + 2 * s))
	if lid == -1:
		return 0
	var p := w.mem8(base + 0x10 + 2 * s) & 0xF
	var cb := w.mem8(base + 0x1C + 2 * p)
	var c := (cb & 0x3F) - (0x40 if cb & 0x20 else 0)
	var a := Flight.s8(w.mem8(base + 0x1B + 2 * p))
	var cap := Flight.s8(_round_byte(w, a, 0)) & 0xFFFF
	if cap == 0:
		if not w.safe_hit("P1", "armament: a slot whose round has capacity 0"):
			w.fault = "slot_accuracy_pc98: round capacity 0 (132A:164 divides)"
			return -1
		cap = 1
	var q := ((c * 200) & 0xFFFF) / cap
	var r6 := _round_byte(w, a, 6) & 0x1F
	var v := (((Flight.s16(q) * r6) & 0xFFFF) / 100) & 0xFF
	var b := r6 if v > r6 else v
	var l7 := _lb(w, lid, 7) & 0x1F
	return ((l7 ^ 0x10) - 0x10 + b) & 0xFF


## 9D4:AF9 / DCD / 101D: (MES id, {slot: [x, y]}, rows) per layout (rules.ARM_SLOT_WINDOWS_PC98).
const ARM_SLOT_WINDOWS := {
	0: [0x1A9, {0: [0xA8, 0x24], 1: [0x220, 0x24], 2: [0xB0, 0x12C], 3: [0x218, 0x12C]}, 5],
	2: [0x1AA, {0: [0xA8, 0xA8], 1: [0x220, 0xA8], 2: [0xA8, 0x164], 3: [0x220, 0x164],
			4: [0x130, 0x11C], 5: [0x198, 0x11C]}, 4],
	1: [0x1AB, {0: [0xB0, 0xF0], 1: [0xB0, 0x120], 2: [0xB0, 0x150]}, 4],
}


## A slot's window texts (rules.arm_slot_window_pc98): [the data] and in layout 0 the
## round's code; an empty slot [""] after its clear (the window's 0x0C).
static func slot_window(w: Pd2World, k: int, s: int, layout: int, names: Array, fmt: String) -> Array:
	var base := UNITS + 55 * k
	var lid := Flight.s8(w.mem8(base + 0xF + 2 * s))
	if lid == -1:
		return [char(0x0C)]
	var a := Flight.s8(w.mem8(base + 0x1B + 2 * (w.mem8(base + 0x10 + 2 * s) & 0xF)))
	var L := func(f: int) -> int: return _lb(w, lid, f)
	var R := func(f: int) -> int: return _round_byte(w, a, f)
	var acc := func(v: int) -> String: return c_sprintf("%2s", ["**"]) if v == 0xFF else c_sprintf("%2d", [v])
	var rng: int = (L.call(4) + R.call(3)) & 0xFF
	var word: int = L.call(7) | L.call(8) << 8
	var fig := slot_accuracy(w, k, s)
	if w.fault != "":
		return []
	var drms := [0x44, 0x52, 0x4D, 0x53, 0, 0x2D, 0x20, 0x2B]
	var out := [fmt_1161(fmt, [_nm(names, 96 + lid), fig, Flight.s16((word << 6) & 0xFFFF) >> 11,
		Flight.s8(drms[(L.call(8) >> 2) & 7]), (L.call(8) >> 5) & 7, rng, (L.call(3) + R.call(1)) & 0xFF,
		acc.call(L.call(2)), rng, (L.call(6) + R.call(2)) & 0xFF, acc.call(L.call(5))], w)]
	if layout == 0 and L.call(0xB) != 0xFF:
		out.append(_nm(names, 448 + a))
	return out


## 9D4:122B, pocket p's window (rules.arm_pocket_window_pc98) at ((p % 2) x 0x168 + 0xB0,
## (p / 2) x 0x18 + 0xDE).
static func pocket_window(w: Pd2World, k: int, p: int, names: Array) -> Array:
	var base := UNITS + 55 * k
	var m := Flight.s8(w.mem8(base + 0xC))
	if w.mem8(MACHS + 31 * m + 0x17) <= p:
		return [fmt_1161("%a4FCan't use.%aFF", [])]
	var a := Flight.s8(w.mem8(base + 0x1B + 2 * p))
	return [char(0x0C)] if a == -1 else [_nm(names, 448 + a)]


# --- the pilot and machine windows (9D4:12EF / 14D8; rules.arm_*_window_pc98) ------------

## bd: BRIEF3's data [start, bytes] (tables/adv<n>.json "brief_data", DS:0x5DF0-0x5F3F).
static func _bd(bd: Array, addr: int) -> int:
	var b: PackedByteArray = bd[1]
	var o := addr - int(bd[0])
	return b[o] if o >= 0 and o < b.size() else 0


static func _crew8(w: Pd2World, c: int, f: int) -> int:
	return w.mem8(CREWS + 16 * c + f)


## 16AD:237 / 305 / 3D3 / 4A1 (rules.pc98_rank_next)
static func rank_next(w: Pd2World, c: int, i: int, bd: Array) -> int:
	var rec := Flight.s8(_crew8(w, c, 0xF))
	if rec < 0:
		return 1
	var v := Flight.s8(_crew8(w, c, 0xA + i))
	if v == 10:
		return 0
	return (_bd(bd, 0x5EB1 + v) - w.mem8(0x506B34 + 13 * rec + 1 + i)) & 0xFF


## 16AD:173 (rules.pc98_ap_next)
static func ap_next(w: Pd2World, c: int, bd: Array) -> int:
	var rec := Flight.s8(_crew8(w, c, 0xF))
	if rec < 0:
		return 1
	return (_bd(bd, 0x5E76 + Flight.s8(_crew8(w, c, 9))) - w.mem8(0x506B34 + 13 * rec)) & 0xFF


static func _s5(v: int) -> int:
	v &= 0x1F
	return v - 32 if v & 0x10 else v


## 132A:C, unit k's max AP (rules.pc98_max_ap); -1 with w.fault on a capacity 0 (P1 off)
static func max_ap(w: Pd2World, k: int) -> int:
	var base := UNITS + 55 * k
	var c := Flight.s8(w.mem8(base + 0xB))
	var m := Flight.s8(w.mem8(base + 0xC))
	if m == -1:
		return _crew8(w, c, 9)
	var p := Flight.s8(_crew8(w, c, 9)) * w.mem8(MACHS + 31 * m + 0x18)
	var b0 := (p / 10 if p >= 0 else -(-p / 10)) & 0xFF
	var sl := 0
	for s in 6:
		var lid := Flight.s8(w.mem8(base + 0xF + 2 * s))
		if lid != -1:
			sl = (sl + _s5(_lb(w, lid, 7))) & 0xFF
	var po := 0
	for q in 12:
		var a := Flight.s8(w.mem8(base + 0x1B + 2 * q))
		if a == -1:
			continue
		var cb := w.mem8(base + 0x1C + 2 * q) & 0x3F
		var cnt := cb - 0x40 if cb & 0x20 else cb
		var cap := Flight.s8(_ab(w, a, 0)) & 0xFFFF
		if cap == 0:
			if not w.safe_hit("P1", "armament: a pocket whose round has capacity 0 (max AP)"):
				w.fault = "pc98_max_ap: round capacity 0 (132A:C divides)"
				return -1
			cap = 1
		var qq := ((cnt * 200) & 0xFFFF) / cap
		var r6 := _ab(w, a, 6) & 0x1F
		var b := (((Flight.s16(qq) * r6) & 0xFFFF) / 100) & 0xFF
		if b >= 0x80 or b > r6:
			b = r6
		po = (po + b) & 0xFF
	return (b0 - (sl + po)) & 0xFF


## 132A:4A9 (rules.pc98_melee)
static func melee(w: Pd2World, k: int) -> int:
	var base := UNITS + 55 * k
	var m := Flight.s8(w.mem8(base + 0xC))
	if m == -1:
		return 0
	if w.mem8(MACHS + 31 * m + 0x1A) != 6:
		return w.mem8(MACHS + 31 * m + 6)
	var t := 0
	for s in 6:
		var lid := Flight.s8(w.mem8(base + 0xF + 2 * s))
		if lid != -1:
			t += _s5(_lb(w, lid, 7))
	for q in 12:
		var a := Flight.s8(w.mem8(base + 0x1B + 2 * q))
		if a != -1:
			t += _ab(w, a, 6) & 0x1F
	return (w.mem8(MACHS + 31 * m + 6) - t * 3) & 0xFF


## 132A:56B (which 0) / 5AC (1) (rules.pc98_recon)
static func recon(w: Pd2World, k: int, which: int) -> int:
	var base := UNITS + 55 * k
	if w.mem8(base + 1) & 3 == 2:
		return 2
	var m := Flight.s8(w.mem8(base + 0xC))
	var t := w.mem8(MACHS + 31 * m + 7 + which)
	for s in 6:
		var st := w.mem8(base + 0x10 + 2 * s)
		if Flight.s8(w.mem8(base + 0xF + 2 * s)) == -1 or (st >> 4) & 3 == 2:
			continue
		t += _round_byte(w, Flight.s8(w.mem8(base + 0x1B + 2 * (st & 0xF))), 4 + which)
	return t & 0xFF


## 9D4:12EF, the pilot window's text (rules.arm_pilot_window_pc98); crew_names[i] = [given,
## family], yes_no = [有, 無]
static func pilot_window(w: Pd2World, k: int, crew_names: Array, yes_no: Array, fmt: String, bd: Array) -> Array:
	var n := Flight.s8(_crew8(w, k, 0))
	var nm: Array = crew_names[n] if n >= 0 and n < crew_names.size() else ["", ""]
	var args := [str(nm[0]) + " " + str(nm[1])]
	for i in 4:
		var v := Flight.s8(_crew8(w, k, 0xA + i))
		args += [_bd(bd, 0x5E0C if v < 0 else (0x5E0D if v == 0 else 0x5E0E)), v if v > 0 else -v,
			rank_next(w, k, i, bd)]
	for b in 4:
		args.append(yes_no[0] if (_crew8(w, k, 8) >> b) & 1 else yes_no[1])
	var ap := max_ap(w, k)
	if w.fault != "":
		return []
	args += [ap, Flight.s8(_crew8(w, k, 9)), ap_next(w, k, bd)]
	return [fmt_1161(fmt, args, w)]


## 9D4:14D8, the machine window's texts (rules.arm_machine_window_pc98)
static func machine_window(w: Pd2World, k: int, names: Array, fmt: String, pockets: String) -> Array:
	var m := Flight.s8(w.mem8(UNITS + 55 * k + 0xC))
	var M := func(f: int) -> int: return w.mem8(MACHS + 31 * m + f)
	var out := [fmt_1161(fmt, [_nm(names, 288 + m), M.call(4), M.call(5), melee(w, k), M.call(6), recon(w, k, 0),
		M.call(7), recon(w, k, 1), M.call(8)], w)]
	if Flight._machine_class(w, m) == 0:
		out.append(fmt_1161(pockets, [M.call(0x17)], w))
	return out


# --- the crew screen (14CD:C; rules.crew_screen_pc98) ---------------------------------------

## 14CD:C: the crew screen's windows in drawing order, [[x, y, columns, rows (-1: a stale stack word,
## class 3), [texts]], ...], and the face (crew +1); [] with w.fault set when the original
## breaks (P1 / P13 off). mes: {MES id: text}; texts: [有, 無, ○, ×]; ranks: GameData.
## adv_brief_ranks (32), raw_ranks the Japanese (the overflow test counts its bytes).
static func crew_screen(w: Pd2World, k: int, names: Array, crew_names: Array, mes: Dictionary,
		bd: Array, ranks: Array, texts: Array, raw_ranks: Array = []) -> Array:
	var base := UNITS + 55 * k
	var C := func(f: int) -> int: return _crew8(w, k, f)
	var yn := func(b: int) -> String: return texts[0] if (C.call(8) >> b) & 1 else texts[1]
	var wins := []
	var m := Flight.s8(w.mem8(base + 0xC))
	if m != -1:
		var M := func(f: int) -> int: return w.mem8(MACHS + 31 * m + f)
		var cls := Flight._machine_class(w, m)
		if cls == 0:
			var t := [str(mes[0x1BC])]
			for p in 6:
				t.append("\n")
				var a := Flight.s8(w.mem8(base + 0x1B + 2 * p))
				if M.call(0x17) <= p:
					t.append(str(mes[0x1DD]))
				elif a == -1:
					t.append(str(mes[0x1BB]))
				else:
					t.append(fmt_1161(str(mes[0x1BA]), [_nm(names, 352 + a), Flight.s8(_ab(w, a, 0)), _ab(w, a, 1),
						_ab(w, a, 2), _ab(w, a, 4), _ab(w, a, 5), -(_ab(w, a, 6) & 0x1F),
						((_ab(w, a, 6) | _ab(w, a, 7) << 8) >> 5) & 0x1F], w))
			wins.append([0, 0x100, 0x29, 7, t])
		var n: int = [4, 3, 6, 0][cls]
		var st := [str(mes[0x1BE])]
		var drms := [0x44, 0x52, 0x4D, 0x53, 0, 0x2D, 0x20, 0x2B]       # DS:0x5E07
		for sl in n:
			st.append("\n")
			var l := Flight.s8(w.mem8(base + 0xF + 2 * sl))
			if l == -1:
				st.append(str(mes[0x1BB]))
				continue
			var a := Flight.s8(w.mem8(base + 0x1B + 2 * (w.mem8(base + 0x10 + 2 * sl) & 0xF)))
			var L := func(f: int) -> int: return _lb(w, l, f)
			var R := func(f: int) -> int: return _round_byte(w, a, f)
			var r0 := Flight.s8(R.call(0))
			var rnd := c_sprintf("%-17s", [_nm(names, 352 + a)]) if r0 < 0 else c_sprintf("%-14sx%2d", [_nm(names, 352 + a), r0])
			var word: int = L.call(7) | L.call(8) << 8
			st.append(fmt_1161(str(mes[0x1BD]), [_nm(names, l), (L.call(4) + R.call(3)) & 0xFF, _fig(L.call(2)),
				(L.call(3) + R.call(1)) & 0xFF, _fig(L.call(5)), (L.call(6) + R.call(2)) & 0xFF, R.call(4), R.call(5),
				-((_s5(L.call(7)) + (R.call(6) & 0x1F)) & 0xFF), Flight.s16((word << 6) & 0xFFFF) >> 11,
				Flight.s8(drms[(L.call(8) >> 2) & 7]), (L.call(8) >> 5) & 7, texts[2] if L.call(9) & 1 else texts[3], rnd], w))
		wins.append([0, 0xA0, 0x47, n + 1 if cls < 3 else -1, st])
		wins.append([0xF8, 0, 0x12, 6, [fmt_1161(str(mes[0x1BF]), [_nm(names, 288 + m), M.call(4), M.call(5), melee(w, k),
			M.call(6), recon(w, k, 0), M.call(7), recon(w, k, 1), M.call(8)], w)]])
	var nn := Flight.s8(C.call(0))
	var nm: Array = crew_names[nn] if nn >= 0 and nn < crew_names.size() else ["", ""]
	var t := []
	var lv := [0x1C8, 0x1C7, 0x1C6, 0x1C5]
	for i in 4:
		var v := Flight.s8(C.call(0xA + i))
		t += [str(mes[lv[i]]), fmt_1161(str(mes[0x1CA if v < 0 else 0x1C9]), [v, rank_next(w, k, i, bd)], w)]
	t.append(fmt_1161(str(mes[0x1C4]), [yn.call(0)], w))
	t.append(fmt_1161(str(mes[0x1C3]), [yn.call(1)], w))
	t.append(fmt_1161(str(mes[0x1C2]), [str(nm[0]), yn.call(2)], w))
	t.append(fmt_1161(str(mes[0x1C1]), [c_sprintf("%2s%-10s ", ["", str(nm[1])]), yn.call(3)], w))
	var e := C.call(0xE) as int
	var br := _nm(ranks, 16 + ((e >> 5) & 7)) + _nm(ranks, e & 0x1F)
	var rr: Array = ranks if raw_ranks.is_empty() else raw_ranks      # (the original's bytes)
	if sjis_len(_nm(rr, 16 + ((e >> 5) & 7)) + _nm(rr, e & 0x1F)) >= 16:   # a 16-byte local: P13
		if not w.safe_hit("P13", "crew screen: a branch and rank text of 16 bytes or more"):
			w.fault = "crew_screen_pc98: branch + rank of 16 bytes or more overflows 14CD:D4"
			return []
	var ap := max_ap(w, k)
	if w.fault != "":
		return []
	t.append(fmt_1161(str(mes[0x1C0]), [br, ap, Flight.s8(C.call(9)), ap_next(w, k, bd)], w))
	wins.append([0, 0, 0x1D, 9, t])
	return [wins, Flight.s8(C.call(1))]


static func _leave_group(w: Pd2World, g: int, k: int, base: int) -> void:
	Action.group_drop_player_pc98(w, g, k)
	w.mem_write(base, w.mem8(base) & 0xFB)


# --- the new game (MAKEINIT "0") and the mission load (BRIEF3 1950:20A) --------------------
## The save image is BRIEFn's data segment from DS:0x11C, 0x47B8 B, its CRC word last
## (DS:0x48D2); MAKEINIT keeps it 0x92 lower. These work on a whole BRIEFn data segment
## (a PackedByteArray of 0x10000, BRIEFn's offsets; rules.py adv_*_pc98).
const SAVE_BASE := 0x11C
const SAVE_SIZE := 0x47B8
const MAKEINIT_SHIFT := 0x92


static func _g16(b: PackedByteArray, o: int) -> int:
	return b[o] | (b[o + 1] << 8)


static func _p16(b: PackedByteArray, o: int, v: int) -> void:
	b[o] = v & 0xFF
	b[o + 1] = (v >> 8) & 0xFF


## MAKEINIT "0" (34C:140 .. 698), the new campaign for `part` on SAVEDATA.ORG's image: the
## header word 1, the campaign's mission DS:0x486D = (part - 1) * 7 + 1, the counter
## DS:0x4871 = 1; no ADJUSTDT.DAT (only CONVERT.EXE writes one), so each crew with +0xF >= 0
## has its 13-byte record DS:0x618 + 13 * +0xF recomputed from MAKEINIT's tables DS:0x5DE4
## (by +9) and 0x5E1F (by +0xA .. +0xD), signed indices; the mission DS:0x121 = 3 for part
## 1, 1 for parts 2 and 3; DS:0x4873 = 0. mk_ds: MAKEINIT's data segment.
static func new_game(ds: PackedByteArray, mk_ds: PackedByteArray, part: int) -> void:
	_p16(ds, 0x11C, 1)
	_p16(ds, 0x486D, 1)
	_p16(ds, 0x4871, 1)
	_p16(ds, 0x486D, (_g16(ds, 0x486D) + (part - 1) * 7) & 0xFFFF)
	for c in 64:
		var a := 0x218 + 16 * c
		var r := Flight.s8(ds[a + 0xF])
		if r < 0:
			continue
		var p := (0x586 + 13 * r + MAKEINIT_SHIFT) & 0xFFFF
		ds[p] = (mk_ds[0x5DE4 + Flight.s8(ds[a + 9])] - ds[p]) & 0xFF
		for i in range(1, 5):
			ds[p + i] = (mk_ds[0x5E1F + Flight.s8(ds[a + 9 + i])] - ds[p + i]) & 0xFF
	if part == 1:
		ds[0x121] = 3
	elif part == 2 or part == 3:
		ds[0x121] = 1
	ds[0x4873] = 0


## The saves' CRC (BRIEF3 1940:6, MAKEINIT 19B5:E): polynomial 0x1021, the first two bytes
## the initial register; an image ending in its CRC gives 0.
static func save_crc(d: PackedByteArray) -> int:
	var ax := (d[0] << 8) | d[1]
	for j in range(2, d.size()):
		var b := d[j]
		for i in 8:
			var c := ax >> 15
			ax = ((ax << 1) | ((b >> (7 - i)) & 1)) & 0xFFFF
			if c:
				ax ^= 0x1021
	return ax


## The image a save writes (MAKEINIT 700:379, BRIEFn's save): the header word's bit 15 for a
## .TMP file (the hand-over between the programs), its high byte the part ((DS:0x486D - 1)
## / 7 + 1, C division); the CRC over the image with its word 0, stored high byte first.
## Changes ds; returns the image (before the file's XOR key).
## base: where the image lies (BRIEFn DS:0x11C; TACTICSn DS:0x13E, TACTICS_BASE: 0x22 higher).
static func save_image(ds: PackedByteArray, tmp := true, base := SAVE_BASE) -> PackedByteArray:
	var h := _g16(ds, base) & 0x7FFF
	if tmp:
		h |= 0x8000
	var crc := base + SAVE_SIZE - 2
	_p16(ds, crc, 0)
	var k := Flight.s16(_g16(ds, base + 0x486D - SAVE_BASE))
	var q := int((k - 1) / 7) + 1        # GDScript int division truncates toward 0, as C
	_p16(ds, base, (h & 0x80FF) | ((q << 8) & 0xFFFF))
	var r := save_crc(ds.slice(base, base + SAVE_SIZE))
	ds[crc] = r >> 8
	ds[crc + 1] = r & 0xFF
	return ds.slice(base, base + SAVE_SIZE)


## BRIEFn's mission load after the save is read (BRIEF3 1950:20A .. 2EF, INIT / NPC 1950:48A;
## rules.brief3_mission_load_pc98). With DS:0x4873 = 0: chunk DS:0x121 - 1 of INITq.PCK over
## DS:0xD44 (0x39BC B: units 27-254, the 64 groups) and of NPCq.PCK over DS:0x3C8 (0xA0 B:
## crews 27-36), q = '1' + (DS:0x486D - 1) / 7; on a part's first mission groups 0 and 2
## keep +5 .. +0x15, on the others groups 0-22 with +2 bit 0 are emptied and crews with
## +2 = 0 and +4 <= DS:0x4871 (signed) get +5 = 0xFF. Then DS:0x11E = 0, DS:0x11F = 0 (word).
## chunk.call(name: PackedByteArray, index) gives the chunk; a short one (the copy would
## read past it, not modelled) returns false.
static func mission_load(ds: PackedByteArray, chunk: Callable) -> bool:
	if ds[0x4873] == 0:
		var k := Flight.s16(_g16(ds, 0x486D))
		var q := int((k - 1) / 7)
		var first := (k - 1) - 7 * q + 1 == 1
		var digit := (0x31 + q) & 0xFF
		var index := (ds[0x121] - 1) & 0xFFFF
		var tail := PackedByteArray([digit]) + ".PCK".to_ascii_buffer() if digit else PackedByteArray()
		var init: PackedByteArray = chunk.call("INIT".to_ascii_buffer() + tail, index)   # (C strings: a digit
		var npc: PackedByteArray = chunk.call("NPC".to_ascii_buffer() + tail, index)     # byte 0 ends the name)
		if init.size() < 0x39BC or npc.size() < 0xA0:
			return false
		var keep := []
		if first:
			for g in [0, 2]:
				keep.append(ds.slice(0x3E40 + 35 * g + 5, 0x3E40 + 35 * g + 0x16))
		for i in 0x39BC:
			ds[0xD44 + i] = init[i]
		for i in 0xA0:
			ds[0x3C8 + i] = npc[i]
		if first:
			for j in 2:
				var a: int = 0x3E40 + 35 * (0 if j == 0 else 2) + 5
				for i in 0x11:
					ds[a + i] = keep[j][i]
		else:
			for g in 23:
				var a := 0x3E40 + 35 * g
				if ds[a + 2] & 1:
					ds[a + 5] = 0
					for i in 16:
						ds[a + 6 + i] = 0xFF
			var t := Flight.s16(_g16(ds, 0x4871))
			for c in 64:
				var a := 0x218 + 16 * c
				if ds[a + 2] == 0 and ds[a + 4] <= t:
					ds[a + 5] = 0xFF
	ds[0x11E] = 0
	_p16(ds, 0x11F, 0)
	return true


## BRIEF2's gifts at 2-1 (DS:0x82AC / 0x82B8 / 0x833C): [id, how many] machines, launchers, rounds
const GIFTS := [
	[[2, 2], [5, 1], [6, 5]],
	[[4, 4], [5, 2], [6, 2], [7, 1], [8, 2], [9, 5], [10, 3], [11, 1], [12, 1], [13, 3], [15, 4], [32, 2],
		[16, 1], [17, 5], [21, 3], [23, 4], [24, 3], [25, 3], [26, 3], [27, 2], [28, 4], [29, 2], [30, 1],
		[31, 1], [75, 5], [41, 1], [42, 2], [43, 1], [44, 2], [46, 2], [47, 1], [48, 4], [50, 5]],
	[[1, 9], [2, 3], [3, 3], [4, 0], [5, 1], [6, 10], [7, 4], [9, 4], [10, 3], [11, 4], [41, 18]]]
const STOCK_DS := [0x138, 0x158, 0x1B8]        # machines, launchers, rounds


## How many of a machine (kind 0), launcher (1) or round (2) the player has, 255 at most
## (rules.brief_held_pc98): the stock and the units 0-63 whose crew is there (+2 0-2, +4 not
## above the campaign's mission).
static func held(ds: PackedByteArray, kind: int, id: int) -> int:
	var n: int = ds[STOCK_DS[kind] + id]
	var t := Flight.s16(_g16(ds, 0x4871))
	for c in 64:
		var a := 0x218 + 16 * c
		var u := 0x777 + 55 * c
		if ds[a + 4] > t or ds[a + 2] > 2:
			continue
		match kind:
			0:
				n += int(ds[u + 0xC] == id)
			1:
				for p in 6:
					n += int(ds[u + 0xF + 2 * p] == id)
			2:
				for p in 12:
					n += int(ds[u + 0x1B + 2 * p] == id)
	return mini(n, 255)


## BRIEFn's per-mission start hook (rules.brief_start_hook_pc98): the arms stock for the mission,
## each time the entry runs. Returns the record bytes it sets (from which mission a launcher or
## round is to be had): [kind, id, value] for patch_records. Part 3's are empty.
static func start_hook(ds: PackedByteArray, part: int, mission: int) -> Array:
	var ms: int = STOCK_DS[0]
	var ls: int = STOCK_DS[1]
	var rs: int = STOCK_DS[2]
	if part == 1:
		var gun := mission in [4, 5] or (mission == 7 and ds[0x482B] == 0)
		var out := [[1, 0x15, 0 if gun else 0x1F], [2, 0x5E, 0 if gun else 0x1F], [2, 0x4A, 0 if mission == 1 else 0x1F]]
		if not gun:
			ds[ls + 0x15] = 0
			ds[rs + 0x5E] = 0
		ds[rs + 0x4A] = 5 if mission == 1 else 0
		if mission == 3:
			for x in [[0, 6, 0], [0, 4, 0], [1, 0x11, 0], [1, 0x4B, 1]]:
				if held(ds, x[0], x[1]) > 1:
					ds[STOCK_DS[x[0]] + x[1]] = x[2]
			return out
		if mission in [4, 5]:
			var n := held(ds, 1, 0x15)
			if n < 0x14:
				ds[ls + 0x15] = (ds[ls + 0x15] + 0x14 - n) & 0xFF
			if held(ds, 1, 0x11) == 0:
				ds[ls + 0x11] = 1
		# more than one held: one in stock when nobody carries any, else none. Kept: launcher
		# 0x11's count is compared with machine 6's stock, not its own
		for x in [[1, 0x11, ms + 6], [0, 6, ms + 6], [0, 4, ms + 4], [1, 0x4B, ls + 0x4B]]:
			var n := held(ds, x[0], x[1])
			if n > 1:
				ds[STOCK_DS[x[0]] + x[1]] = int(n == ds[x[2]])
		if mission == 7 and ds[ls] >= 2:
			ds[ls] -= 2
		return out
	if part != 2:
		return []
	if mission == 1 and held(ds, 0, 6) == 1:
		for k in 3:
			for x in GIFTS[k]:
				ds[STOCK_DS[k] + x[0]] = (ds[STOCK_DS[k] + x[0]] + x[1]) & 0xFF
	elif mission == 2:
		for k in 64:
			var u := 0x777 + 55 * k
			if ds[u + 0x36] == 0:
				for p in 12:
					if ds[u + 0x1B + 2 * p] == 0xC:
						ds[u + 0x1B + 2 * p] = 0xFF
		ds[rs + 0xC] = 0
	elif mission == 3:
		var n := held(ds, 2, 0xC)
		if n < 0xF:
			ds[rs + 0xC] = (ds[rs + 0xC] + 0xF - n) & 0xFF
	for x in [[1, 0x15, 6], [2, 0x5E, 0x18], [2, 0, 0x18], [2, 0xA, 6]]:
		var a: int = STOCK_DS[x[0]] + x[1]
		var n := held(ds, x[0], x[1])
		ds[a] = (ds[a] + x[2] - n) & 0xFF if n <= x[2] else maxi(ds[a] - (n - x[2]), 0)
	return [[1, 0x15, 0], [2, 0x5E, 0], [2, 0, 0], [2, 0xA, 0]]


## A start hook's record bytes into BRIEFn's own record set (launcher +0x10, round +0xA;
## TACTICSn has its own set)
static func patch_records(w: Pd2World, patches: Array) -> void:
	for x in patches:
		if x[0] == 1:
			w.records[Pd2World.LAUN_BASE + 17 * x[1] + 0x10] = x[2]
			w.pc98_raw[0][17 * x[1] + 0x10] = x[2]
		else:
			w.records[Pd2World.AMMO_BASE + Pd2World.AMMO * x[1] + 0xA] = x[2]
			w.pc98_raw[1][11 * x[1] + 0xA] = x[2]


## BRIEFn's entry (36D:1; rules.brief3_entry_pc98): the mission's SCN_MISn record (0x224
## B) to DS:0x6072, the start hook (start_hook, its record bytes added to `patches`; mission
## 0: "bad story level", the program ends), then the record's tail into the block: +0x1C6 to
## DS:0x4874, 3 dwords +0x1CA / +0x1D6 to 0x4878 / 0x4884, 8 dwords +0x1E2 / +0x202 to 0x4890
## / 0x48B0, the word +0x222 to DS:0x135. Returns 1, 0 for the bad story level, 2 for 2-7
## (BRIEF2 exits 0x80 at once: TACTICS2 without a briefing), -1 for a mission past the
## part's (the next table's pointers: not modelled).
static func entry(ds: PackedByteArray, record: PackedByteArray, part := 3, patches := []) -> int:
	var m := ds[0x121]
	if part == 2 and m == 7:
		return 2
	if m > int({1: 7, 2: 6, 3: 3}[part]):
		return -1
	for i in 0x224:
		ds[0x6072 + i] = record[i] if i < record.size() else 0
	if m == 0:
		return 0
	patches.append_array(start_hook(ds, part, m))
	var r := 0x6072
	var cp := func(dst: int, src: int, n: int) -> void:
		for i in n:
			ds[dst + i] = ds[src + i]
	cp.call(0x4874, r + 0x1C6, 4)
	for i in 3:
		cp.call(0x4878 + 4 * i, r + 0x1CA + 4 * i, 4)
		cp.call(0x4884 + 4 * i, r + 0x1D6 + 4 * i, 4)
	for i in 8:
		cp.call(0x4890 + 4 * i, r + 0x1E2 + 4 * i, 4)
		cp.call(0x48B0 + 4 * i, r + 0x202 + 4 * i, 4)
	cp.call(0x135, r + 0x222, 2)
	return 1


## BRIEFn's main loop going round (BRIEF3 1940:3FA, after the sortie screen's back): the
## entry 36D:1 again on the world's data segment fields (Brief3.entry: the record re-read, the
## stock hook again, the block's +0x95 .. +0xF4 and DS:0x135 from the record). Returns entry's result.
static func reenter(w: Pd2World, record: PackedByteArray) -> int:
	var ds := ds_image(w)
	var patches := []
	var r := entry(ds, record, w.adv_part, patches)
	if r == 1:
		patch_records(w, patches)
		for f in DS_FIELDS:
			w.set(f[0], ds.slice(f[1], f[1] + f[2]))
		w.static_mem[0x506638] = ds.slice(0x11C, 0x138)
		w.start_time = _g16(ds, 0x135)
	return r


## BRIEFn's data segment as the world's fields (rules.ADV_DS_FIELDS): the save image lies as
## Plus Dash's from DS:0x506638 (BRIEFn DS + 0x50651C) but for the sensor list, 0xA3 B on
## PC-98, so the block (DS:0x50AD00) starts at DS:0x47DF; the mission's record at 0x6072
## (0x224 B). The head DS:0x11C .. 0x138 is kept as it is at DS:0x506638 (static_mem; its
## mission byte DS:0x121 = DS:0x50663D); mode_663a is DS:0x11E. The record set: the import's
## PC-98 records (BRIEFn's own; rounds 11 B padded to 12). pc98 set.
const DS_FIELDS := [["crew", 0x218, 0x400], ["units", 0x777, 255 * 55], ["groups", 0x3E40, 64 * 35],
		["bombs", 0x4700, 0x3C], ["sensors", 0x473C, 0xA3], ["ds", 0x47DF, 0xF5],
		["stock", 0x138, 0xE0], ["scenario", 0x6072, 0x224], ["exp0", 0x618, 5], ["combat", 0x61D, 0x15A]]


static func world_from_ds(ds: PackedByteArray, machines: PackedByteArray, launchers_pc98: PackedByteArray,
		ammo_pc98: PackedByteArray, convert := false) -> Pd2World:
	var ammo := PackedByteArray()
	var laun := launchers_pc98
	if convert:
		laun = PackedByteArray()
		for i in 96:
			laun.append_array(pc98_launcher_rec(launchers_pc98.slice(17 * i, 17 * i + 17)))
	for i in 96:
		if convert:
			ammo.append_array(pc98_ammo_rec(ammo_pc98.slice(11 * i, 11 * i + 11)))
		else:
			ammo.append_array(ammo_pc98.slice(11 * i, 11 * i + 11))
			ammo.append(0)
	var w := Pd2World.new(machines, laun, ammo, PackedByteArray(), 255)
	w.n_units = 254
	w.pc98 = true
	w.pc98_raw = [launchers_pc98.slice(0, 96 * 17), ammo_pc98.slice(0, 96 * 11)]
	for f in DS_FIELDS:
		w.set(f[0], ds.slice(f[1], f[1] + f[2]))
	w.mode_663a = ds[0x11E]
	w.static_mem[0x506638] = ds.slice(0x11C, 0x138)
	w.mission_turn = _g16(ds, 0x11F)                 # (TACTICSn DS:0x141: a battle save's turn)
	w.start_time = _g16(ds, 0x135)                   # (DS:0x157: the mission's start hour, from its record)
	return w


## A PC-98 round record (11 B) in the 12-byte layout the battle rules read (rules.pc98_ammo_rec):
## +0..+7 as they are, the warhead (+7 bits 2-5) also at +8 bits 0-3 and the usable / mine flag
## (+7 bit 7) at +8 bit 5, the reload AP (word +6 bits 5-9) at +7 bits 0-4.
static func pc98_ammo_rec(rec: PackedByteArray) -> PackedByteArray:
	var r := rec.slice(0, 8)
	r.resize(12)
	r[8] = ((rec[7] >> 2) & 15) | (0x20 if rec[7] & 0x80 else 0)   # (+7 bit 7: usable / mine)
	r[7] = ((rec[6] | rec[7] << 8) >> 5) & 0x1F
	return r


## A PC-98 launcher record (17 B) in the layout the battle rules read (rules.pc98_launcher_rec):
## AP cost (word +7 bits 5-9) to +8 bits 0-4, kind (+8 bits 2-4) to +8 bits 5-7, blast radius
## (+8 bits 5-7) to +9 bits 0-2, magazine flag (+9 bit 0) to +9 bit 3.
static func pc98_launcher_rec(rec: PackedByteArray) -> PackedByteArray:
	var r := rec.duplicate()
	var ap := ((rec[7] | rec[8] << 8) >> 5) & 0x1F
	r[8] = ap | ((rec[8] >> 2) & 7) << 5
	r[9] = (rec[9] & 0xF0) | (rec[9] & 1) << 3 | ((rec[8] >> 5) & 7)
	return r


## TACTICSn's world from its data segment: BRIEFn's fields 0x22 bytes further on (the image
## at DS:0x13E, units 0x799, groups 0x3E62, bombs 0x4722, sensors 0x475E, the block 0x4801);
## all 255 units (TACTICS' upkeep ovseg 2 0xACC runs them; the passes limited to 0-253 say so).
## The launchers and rounds converted to the layout the battle rules read (pc98_launcher_rec /
## pc98_ammo_rec); w.pc98_raw keeps them as TACTICS holds them.
const TACTICS_SHIFT := 0x22


static func world_from_tactics(ds: PackedByteArray, machines: PackedByteArray, launchers_pc98: PackedByteArray,
		ammo_pc98: PackedByteArray) -> Pd2World:
	var b := ds.slice(TACTICS_SHIFT)
	b.resize(0x10000)
	var w := world_from_ds(b, machines, launchers_pc98, ammo_pc98, true)
	w.n_units = 255
	# the sensor list's 42nd entry runs past its 0xA3 bytes into the block (DS:0x4801 on, read
	# as the scans read it: rules' worlds hold the same 5 bytes; a write there stays in the copy)
	w.sensors.append_array(w.ds.slice(0, 5))
	# TACTICS' own data (its tables and texts; past the rounds unit -1's recon reads it, the
	# part-3 scripts their waypoints, entries, sites): TACTICS3 addresses
	w.pc98_static = {0: ds.duplicate()}
	return w


# --- BRIEFn's save and load (154B:9 / 9A; rules.adv_save_pc98 / adv_load_pc98) ---------
## The saves are PD2RECqs.BIN (q = '1' + (DS:0x486D - 1) / 7, s = '@' + slot): "PD2DTRB\0"
## and the image DS:0x11C .. 0x48D3 XOR-ed with a key from the file's DOS time ((seconds
## field + minutes + hours) & 0xFF); the writer stamps the file with the time it took the key
## from. A disk is {name (upper case, a byte a character): {"data": PackedByteArray, "time":
## DOS time word, "date": DOS date word}} in directory order. Texts are Shift-JIS bytes.
## A case the original leaves to stack bytes sets save_fault and gives null.

static var save_fault := ""
static var SAVE_MAGIC := PackedByteArray([0x50, 0x44, 0x32, 0x44, 0x54, 0x52, 0x42, 0])
static var SAVE_TEXTS := {
	"new": PackedByteArray([0x4E, 0x65, 0x77, 0x20, 0x46, 0x69, 0x6C, 0x65, 0x20, 0x90, 0x56, 0x8B, 0x4B, 0x83, 0x5A, 0x81, 0x5B, 0x83, 0x75, 0x83, 0x66, 0x81, 0x5B, 0x83, 0x5E]),  # New File 新規セーブデータ
	"old": PackedByteArray([0x8C, 0xC3, 0x82, 0xA2, 0x83, 0x66, 0x81, 0x5B, 0x83, 0x5E, 0x82, 0xC5, 0x82, 0xB7]),  # 古いデータです
	"other": PackedByteArray([0x95, 0xCA, 0x82, 0xCC, 0x83, 0x4C, 0x83, 0x83, 0x83, 0x93, 0x83, 0x79, 0x81, 0x5B, 0x83, 0x93]),  # 別のキャンペーン
	"tmp": PackedByteArray([0x94, 0xF1, 0x83, 0x5A, 0x81, 0x5B, 0x83, 0x75, 0x83, 0x66, 0x81, 0x5B, 0x83, 0x5E]),  # 非セーブデータ
	"campaign": PackedByteArray([0x43, 0x61, 0x6D, 0x70, 0x61, 0x69, 0x67, 0x6E]),  # Campaign
	"oneshot": PackedByteArray([0x4F, 0x6E, 0x65, 0x20, 0x53, 0x68, 0x6F, 0x74]),  # One Shot
	"formation": PackedByteArray([0x95, 0xD2, 0x90, 0xAC]),  # 編成
	"row": PackedByteArray([0x25, 0x32, 0x64, 0x3A, 0x25, 0x38, 0x73, 0x20, 0x25, 0x2D, 0x31, 0x38, 0x73, 0x20, 0x25, 0x2D, 0x35, 0x73, 0x20, 0x25, 0x30, 0x32, 0x64, 0x2F, 0x25, 0x30, 0x32, 0x64, 0x2F, 0x25, 0x30, 0x32, 0x64, 0x20, 0x25, 0x30, 0x32, 0x64, 0x3A, 0x25, 0x30, 0x32, 0x64]),  # %2d:%8s %-18s %-5s %02d/%02d/%02d %02d:%02d
	"ask": PackedByteArray([0x25, 0x38, 0x73, 0x20, 0x25, 0x2D, 0x31, 0x38, 0x73, 0x20, 0x25, 0x2D, 0x35, 0x73, 0x82, 0xF0, 0x25, 0x73, 0x82, 0xB5, 0x82, 0xDC, 0x82, 0xB7]),  # %8s %-18s %-5sを%sします
	"verbs": [PackedByteArray([0x8F, 0xE3, 0x8F, 0x91, 0x82, 0xAB]), PackedByteArray([0x83, 0x8D, 0x81, 0x5B, 0x83, 0x68])],
	"n_old": PackedByteArray([0x8C, 0xC3, 0x82, 0xA2, 0x83, 0x66, 0x81, 0x5B, 0x83, 0x5E, 0x82, 0xC5, 0x82, 0xB7]),  # 古いデータです
	"n_other": PackedByteArray([0x88, 0xD9, 0x82, 0xC8, 0x82, 0xE9, 0x83, 0x4C, 0x83, 0x83, 0x83, 0x93, 0x83, 0x79, 0x81, 0x5B, 0x83, 0x93, 0x82, 0xCC, 0x83, 0x66, 0x81, 0x5B, 0x83, 0x5E, 0x82, 0xC5, 0x82, 0xB7]),  # 異なるキャンペーンのデータです
	"n_tmp": PackedByteArray([0x83, 0x5A, 0x81, 0x5B, 0x83, 0x75, 0x82, 0xB3, 0x82, 0xEA, 0x82, 0xBD, 0x83, 0x66, 0x81, 0x5B, 0x83, 0x5E, 0x82, 0xC5, 0x82, 0xCD, 0x82, 0xA0, 0x82, 0xE8, 0x82, 0xDC, 0x82, 0xB9, 0x82, 0xF1]),  # セーブされたデータではありません
	"saved": PackedByteArray([0x83, 0x5A, 0x81, 0x5B, 0x83, 0x75, 0x8A, 0xAE, 0x97, 0xB9]),  # セーブ完了
}


## The save picker's, question's and notes' windows: answers only.
class SaveHooks:
	## FDC:A86 on the rows (kind "save" / "load"): the row, -2 closed
	func list(_kind: String, _rows: Array) -> int:
		return -2

	## FDC:4A7, yes first: 1 yes
	func ask(_text: PackedByteArray) -> int:
		return 0

	## FDC:5E5: a text (bytes) or ["mes", id]
	func note(_t: Variant) -> void:
		pass

	## (the port's: the file a load has read, for its "Fix bugs" mark)
	func loaded(_name: String) -> void:
		pass

	## FDC:60C: a text (bytes), or ["reload"] (1145:7: the mission's texts read again)
	func line(_t: Variant) -> void:
		pass


static func save_key(time: int) -> int:
	return ((time & 0x1F) + ((time >> 5) & 0x3F) + ((time >> 11) & 0x1F)) & 0xFF


static func _save_q(ds: PackedByteArray) -> int:
	return int((Flight.s16(_g16(ds, 0x486D)) - 1) / 7)


static func _bstr(b: PackedByteArray) -> String:
	var s := ""
	for c in b:
		s += char(c) if c else char(0x100)
	return s


static func _sbytes(s: String) -> PackedByteArray:
	var out := PackedByteArray()
	for i in s.length():
		out.append(s.unicode_at(i) & 0xFF)
	return out


## PD2RECqs.BIN for slot s
static func save_name(ds: PackedByteArray, slot: int) -> String:
	return "PD2REC" + char((_save_q(ds) + 0x31) & 0xFF) + char((0x40 + slot) & 0xFF) + ".BIN"


static func _saves(ds: PackedByteArray, disk: Dictionary) -> Array:
	var q := char((_save_q(ds) + 0x31) & 0xFF)
	var out := []
	for name in disk:
		var n: String = name
		if n.length() == 12 and n.begins_with("PD2REC") and n[6] == q and n.substr(8) == ".BIN":
			out.append(n)
	return out


## fread(buf, 1, n): the bytes the file has, the rest of the buffer as it was
static func _fill(stale: Variant, got: PackedByteArray, n: int) -> Variant:
	if got.size() >= n:
		return got
	if stale == null:
		save_fault = "a short save first in the list: its bytes from the stack"
		return null
	return got + (stale as PackedByteArray).slice(got.size())


static func _cstr_b(b: PackedByteArray) -> Variant:
	var z := b.find(0)
	if z < 0:
		save_fault = "a save head name without its NUL"
		return null
	return b.slice(0, z)


static func _clock_b(t: int, d: int) -> PackedByteArray:
	return _sbytes(clock(t, d))


static func _head_texts(h: PackedByteArray) -> Array:
	var mode: PackedByteArray = SAVE_TEXTS.campaign if h[0] == 1 else SAVE_TEXTS.oneshot
	var c: PackedByteArray = SAVE_TEXTS.formation if h[2] == 0 else _clock_b(h[3] | h[4] << 8, h[0x19] | h[0x1A] << 8)
	return [mode, c]


## Borland's sprintf on bytes: %s (bytes), %d (signed 16 bits, a '0' flag pads with zeros
## after the sign), %c (a byte, 0 too), %X (unsigned 16 bits), widths and '-' in bytes
static func c_sprintf_b(fmt: PackedByteArray, args: Array) -> PackedByteArray:
	var out := PackedByteArray()
	var ai := 0
	var i := 0
	while i < fmt.size():
		if fmt[i] != 0x25:
			out.append(fmt[i])
			i += 1
			continue
		var j := i + 1
		var left := j < fmt.size() and fmt[j] == 0x2D
		if left:
			j += 1
		var zero := not left and j < fmt.size() and fmt[j] == 0x30
		var width := 0
		while j < fmt.size() and fmt[j] >= 0x30 and fmt[j] <= 0x39:
			width = width * 10 + fmt[j] - 0x30
			j += 1
		var conv := fmt[j] if j < fmt.size() else 0
		if conv == 0x25:
			out.append(0x25)
		elif conv == 0x73 or conv == 0x64 or conv == 0x63 or conv == 0x58:
			var v: Variant = args[ai]
			ai += 1
			var t := PackedByteArray()
			if conv == 0x73:
				t = v
			elif conv == 0x63:
				t = PackedByteArray([int(v) & 0xFF])
			elif conv == 0x58:
				t = ("%X" % (int(v) & 0xFFFF)).to_ascii_buffer()
			else:
				t = str(Flight.s16(int(v) & 0xFFFF)).to_ascii_buffer()
				if zero:
					var neg := t.size() > 0 and t[0] == 0x2D
					var digits := t.slice(1) if neg else t
					var z := PackedByteArray()
					z.resize(maxi(0, width - t.size()))
					z.fill(0x30)
					t = (PackedByteArray([0x2D]) if neg else PackedByteArray()) + z + digits
			var pad := PackedByteArray()
			pad.resize(maxi(0, width - t.size()))
			pad.fill(0x20)
			out.append_array(t + pad if left else pad + t)
		else:
			out.append_array(fmt.slice(i, j + 1))
		i = j + 1
	return out


## 154B:766: the saves of this part whose 8 first bytes are PD2DTRB\0 (a file shorter
## than 8 keeps the last file's bytes in the buffer)
static func save_count(ds: PackedByteArray, disk: Dictionary) -> int:
	var n := 0
	var hdr: Variant = null
	for name in _saves(ds, disk):
		var d: PackedByteArray = disk[name].data
		hdr = _fill(hdr, d.slice(0, 8), 8)
		if hdr == null:
			return -1
		if hdr == SAVE_MAGIC:
			n += 1
	return n


## 154B:812(n, new): [rows (bytes), slots (null for New File, first when new)]; sorted by
## slot, highest first (166E:9 with 154B:C05); null on a fault
static func save_rows(ds: PackedByteArray, disk: Dictionary, n: int, new: bool) -> Variant:
	var part := _save_q(ds) + 1
	var table := []
	var hdr: Variant = null
	var head: Variant = null
	for name in _saves(ds, disk):
		var f: Dictionary = disk[name]
		var d: PackedByteArray = f.data
		hdr = _fill(hdr, d.slice(0, 8), 8)
		if hdr == null:
			return null
		if hdr != SAVE_MAGIC:
			continue
		head = _fill(head, d.slice(8, 8 + 0x1C) if d.size() > 8 else PackedByteArray(), 0x1C)
		if head == null:
			return null
		var k := save_key(f.time)
		var hb: PackedByteArray = head
		for i in 0x1C:
			hb[i] ^= k
		head = hb
		var slot := Flight.s8(name.unicode_at(7) & 0xFF) - 0x40
		var ht := _head_texts(hb)
		var text: Variant
		if hb[0x1B] < ds[0x137]:
			text = SAVE_TEXTS.old
		elif (hb[1] & 0x7F) != part:
			text = SAVE_TEXTS.other
		elif hb[1] & 0x80:
			text = SAVE_TEXTS.tmp
		else:
			text = _cstr_b(hb.slice(6, 0x1C))
			if text == null:
				return null
		var t: int = f.time
		var dt: int = f.date
		var row := c_sprintf_b(SAVE_TEXTS.row, [slot, ht[0], text, ht[1], ((dt >> 9) & 0x7F) + 0x50,
				(dt >> 5) & 0xF, dt & 0x1F, (t >> 11) & 0x1F, (t >> 5) & 0x3F])
		table.append([slot, row])
	if table.size() != n:
		save_fault = "the save list changed between its count and its rows"
		return null
	table = exchange_sort(table, func(a, b): return 1 if (int(a[0]) & 0xFFFF) < (int(b[0]) & 0xFFFF) else -1)
	var rows := [SAVE_TEXTS.new] if new else []
	var slots := [null] if new else []
	for e in table:
		rows.append(e[1])
		slots.append(e[0])
	return [rows, slots]


static func _save_head(f: Dictionary) -> Variant:
	var d: PackedByteArray = f.data
	if d.size() < 8 + 0x1C:
		save_fault = "a save shorter than its head: fread leaves stack bytes"
		return null
	if d.slice(0, 8) != SAVE_MAGIC:
		return PackedByteArray()
	var h := d.slice(8, 8 + 0x1C)
	var k := save_key(f.time)
	for i in 0x1C:
		h[i] ^= k
	return h


## 154B:C24(name, mode): no file or no PD2DTRB header: 1 without asking; the notes; else the
## question's answer; null on a fault
static func save_confirm(ds: PackedByteArray, disk: Dictionary, name: String, mode: int, hooks: SaveHooks) -> Variant:
	if not disk.has(name):
		return 1
	var hv: Variant = _save_head(disk[name])
	if hv == null:
		return null
	var h: PackedByteArray = hv
	if h.is_empty():
		return 1
	var part := _save_q(ds) + 1
	if h[0x1B] < ds[0x137] and mode == 1:
		hooks.note(SAVE_TEXTS.n_old)
		return 0
	if (h[1] & 0x7F) > 0 and (h[1] & 0x7F) != part:
		hooks.note(SAVE_TEXTS.n_other)
		return 0
	if h[1] & 0x80:
		hooks.note(SAVE_TEXTS.n_tmp)
		return 0
	var ht := _head_texts(h)
	var nm: Variant = _cstr_b(h.slice(6, 0x1C))
	if nm == null:
		return null
	return hooks.ask(c_sprintf_b(SAVE_TEXTS.ask, [ht[0], nm, ht[1], SAVE_TEXTS.verbs[mode]]))


## 154B:37A(name): the image (save_image: bit 15 for a .TMP name) XOR-ed with the key of now
## = [hour, minute, second, year, month, day], after the header; the file stamped with it
static func save_write(ds: PackedByteArray, disk: Dictionary, name: String, now: Array, base := SAVE_BASE) -> void:
	var dot := name.rfind(".")
	var ext := name.substr(dot).to_upper() if dot >= 0 else ""
	var img := save_image(ds, ext == ".TMP", base)
	var time: int = (int(now[2]) & 0x1F) | (int(now[1]) & 0x3F) << 5 | (int(now[0]) & 0x1F) << 11
	var date: int = (int(now[5]) & 0x1F) | (int(now[4]) & 0xF) << 5 | ((int(now[3]) - 1980) & 0x7F) << 9
	var k := save_key(time)
	for i in img.size():
		img[i] ^= k
	disk[name] = {"data": SAVE_MAGIC + img, "time": time, "date": date}


## 154B:566(name): 1 no file, 2 a header short of 8, 3 not PD2DTRB, 4 not 8 + 0x47B8 long;
## else the image read over DS:0x11C and decoded, its CRC register to DS:0x48D2: 5 when not
## 0, else 0
static func save_read(ds: PackedByteArray, disk: Dictionary, name: String, base := SAVE_BASE) -> int:
	if name.to_upper().ends_with(".ORG"):
		save_fault = "a .ORG name: the PD2DT pack"
		return -1
	if not disk.has(name):
		return 1
	var f: Dictionary = disk[name]
	var d: PackedByteArray = f.data
	if d.size() < 8:
		return 2
	if d.slice(0, 8) != SAVE_MAGIC:
		return 3
	if d.size() != 8 + SAVE_SIZE:
		return 4
	var k := save_key(f.time)
	for i in SAVE_SIZE:
		ds[base + i] = d[8 + i] ^ k
	var r := save_crc(ds.slice(base, base + SAVE_SIZE))
	ds[base + SAVE_SIZE - 2] = r >> 8
	ds[base + SAVE_SIZE - 1] = r & 0xFF
	return 5 if r else 0


const TACTICS_BASE := 0x13E          # TACTICSn's image: DS:0x13E .. 0x48F5
const HANDOVER := "SAVEDATA.TMP"     # BRIEF3 DS:0x5E36, TACTICS3 DS:0x7B42


## BRIEFn's main loop (1940:3FA) after 615:8 gave ret (rules.brief3_handover_pc98): 0 the
## start (DS:0x4873 = 0, word DS:0x11F = 0) and 3 a battle's save write the hand-over with
## 154B:37A (its result unchecked) and give 0x80 (TACTICSn next); 1 gives 0x81; 2 null (the
## loop again: the caller sets DS:0x4873 = 1 and runs the entry and the plan screen).
static func handover(ds: PackedByteArray, disk: Dictionary, ret: int, now: Array, name := HANDOVER) -> Variant:
	if ret == 1:
		return 0x81
	if ret == 0:
		ds[0x4873] = 0
		_p16(ds, 0x11F, 0)
	if ret == 0 or ret == 3:
		save_write(ds, disk, name, now)
		return 0x80
	return null


## TACTICSn's start (14A0:171; rules.tactics_load_pc98): F4E:555 reads the hand-over over
## DS:0x13E; main compares the code and goes on whatever it is (a failed read leaves the
## program's own data there; a CRC failure keeps the image read). -1 on a .ORG name.
static func tactics_load(ds_t: PackedByteArray, disk: Dictionary, name := HANDOVER) -> int:
	return save_read(ds_t, disk, name, TACTICS_BASE)


## TACTICSn's end (F4E:36B, unless the battle gave 0x81; rules.tactics_save_pc98)
static func tactics_save(ds_t: PackedByteArray, disk: Dictionary, now: Array, name := HANDOVER) -> void:
	save_write(ds_t, disk, name, now, TACTICS_BASE)


## BRIEFn's save (154B:9): rows with New File when the free clusters (free = [clusters,
## bytes a sector, sectors a cluster]) hold the image and kemuri (0x47B8 and 0xD20 B) and
## fewer than 20 saves; none and no room: MES 0xA, 0. New File takes slot count + 1; slot
## 21 is the picker's cancel code (0). The question (not 1: its answer); then the mission's
## name (names[DS:0x121], bytes) to DS:0x122, the save written, セーブ完了: slot + 1.
## null on a fault (save_fault).
static func save(ds: PackedByteArray, disk: Dictionary, hooks: SaveHooks, names: Array,
		free := [0xFFFF, 1024, 1], now := [0, 0, 0, 1996, 1, 1]) -> Variant:
	save_fault = ""
	var n := save_count(ds, disk)
	if n < 0:
		return null
	var c: int = int(free[1]) * int(free[2])
	var room: bool = (((0x47B8 + c - 1) / c + (0xD20 + c - 1) / c) & 0xFFFF) <= int(free[0]) and n < 0x14
	if n == 0 and not room:
		hooks.note(["mes", 0xA])
		return 0
	var rs: Variant = save_rows(ds, disk, n, room)
	if rs == null:
		return null
	var a := hooks.list("save", rs[0])
	if a == -2:
		return 0
	if a < 0 or a >= rs[0].size():
		save_fault = "a save row past the list"
		return null
	var s: int = n + 1 if rs[1][a] == null else int(rs[1][a])
	if s & 0xFFFF == 0x15:
		return 0
	var name := save_name(ds, s)
	var r: Variant = save_confirm(ds, disk, name, 0, hooks)
	if r == null:
		return null
	if int(r) != 1:
		return r
	var nm: PackedByteArray = names[ds[0x121]] if ds[0x121] < names.size() else PackedByteArray()
	nm = nm + PackedByteArray([0])
	for i in nm.size():
		ds[0x122 + i] = nm[i]
	save_write(ds, disk, name, now)
	hooks.line(SAVE_TEXTS.saved)
	return (s + 1) & 0xFFFF


## BRIEFn's load (154B:9A): no saves MES 0xD, 0; the rows until -2 (0) or a "yes"; the read:
## 1-3 MES 6, 4 MES 0xC (0, nothing loaded), 5 MES 9 and "exit" (the program ends with the
## image overwritten); 0: ["reload"], DS:0x4873 = slot + 1, slot + 1. null on a fault.
static func load(ds: PackedByteArray, disk: Dictionary, hooks: SaveHooks) -> Variant:
	save_fault = ""
	while true:
		var n := save_count(ds, disk)
		if n < 0:
			return null
		if n == 0:
			hooks.note(["mes", 0xD])
			return 0
		var rs: Variant = save_rows(ds, disk, n, false)
		if rs == null:
			return null
		var a := hooks.list("load", rs[0])
		if a == -2:
			return 0
		if a < 0 or a >= rs[0].size():
			save_fault = "a load row past the list"
			return null
		var s: int = rs[1][a]
		if s & 0xFFFF == 0x15:
			return 0
		var name := save_name(ds, s)
		var c: Variant = save_confirm(ds, disk, name, 1, hooks)
		if c == null:
			return null
		if int(c) != 1:
			continue
		var r := save_read(ds, disk, name)
		if r >= 1 and r <= 3:
			hooks.note(["mes", 6])
			return 0
		if r == 4:
			hooks.note(["mes", 0xC])
			return 0
		if r == 5:
			hooks.note(["mes", 9])
			return "exit"
		hooks.loaded(name)
		hooks.line(["reload"])
		ds[0x4873] = (s + 1) & 0xFF
		return (s + 1) & 0xFFFF
	return 0


# --- MAKEINIT "1" and "2": the shell's continue and scenario select ---------------------------

## MAKEINIT's tables by slot (1-7) or scenario, and its notes' texts
const MK_SLOT := 0x5DDF
const MK_OPEN := 0x5FBB
const MK_PILOTS := 0x5FB3
const MK_BASE := 0x8A                 # the image in MAKEINIT's data segment (REPORTn's too)


class ScenarioHooks extends SaveHooks:
	## the lists at (0xF0, 0x70) "scenario" (the scenarios' numbers) and (0xD8, 0xB0) "data" (0
	## default data, 1 saved data): the row, -2 closed. The notes ["mk", "battle" / "need", n /
	## "have", n / "drop"] besides the load's
	func pick(_kind: String, _items: Array) -> int:
		return -2


static func _mk_view(ds: PackedByteArray) -> PackedByteArray:
	## MAKEINIT's image where BRIEFn keeps it
	var b := PackedByteArray()
	b.resize(SAVE_BASE)
	b.append_array(ds.slice(MK_BASE, MK_BASE + SAVE_SIZE))
	b.resize(0x10000)
	return b


static func _mk_load(ds: PackedByteArray, disk: Dictionary, hooks: SaveHooks) -> Variant:
	var b := _mk_view(ds)
	var r: Variant = Brief3.load(b, disk, hooks)
	for i in SAVE_SIZE:
		ds[MK_BASE + i] = b[SAVE_BASE + i]
	return r


## MAKEINIT "1" for part `part` (rules.adv_continue_pc98) on its data segment: 0 nothing chosen,
## "exit" a save whose CRC is wrong, else the part, with 0x80 for a save made in a battle; the
## caller writes SAVEDATA.TMP (save_write at MK_BASE). null on a fault (save_fault).
static func continue_game(ds: PackedByteArray, disk: Dictionary, hooks: SaveHooks, part: int) -> Variant:
	_p16(ds, 0x47DB, (part - 1) * 7 + 1)
	var r: Variant = _mk_load(ds, disk, hooks)
	if r == null or r is String or int(r) == 0:
		return r
	return part | 0x80 if ds[0x8C] else part


## MAKEINIT "2", the scenario select (rules.adv_scenario_pc98) on its data segment (the image
## its own: SAVEDATA.ORG's bytes): 0 given up, "exit" as above, else the part, the image set
## for the One Shot; null on a fault. fix_bugs (D7): "default data" is the default again
## after a save was loaded in the same visit (the original goes on with that save's data).
static func scenario_select(ds: PackedByteArray, disk: Dictionary, hooks: ScenarioHooks, part: int,
		fix_bugs := false) -> Variant:
	_p16(ds, 0x47DB, (part - 1) * 7 + 1)
	var own := ds.slice(MK_BASE, MK_BASE + SAVE_SIZE)
	var lst := []
	for i in range(1, 8):
		if ds[MK_OPEN + ds[MK_SLOT + i]]:
			lst.append(ds[MK_SLOT + i])
	var ready := false
	var a := 0
	while not ready:
		a = hooks.pick("scenario", lst.duplicate())
		if a == -2:
			return 0
		if a < 0 or a >= lst.size():
			save_fault = "a scenario past the list"
			return null
		save_fault = ""
		var data := 0
		var n := save_count(_mk_view(ds), disk)
		if n < 0:
			return null
		if n:
			data = hooks.pick("data", [0, 1])
			if data < 0:
				continue
		ready = true
		if data == 1:
			var r: Variant = _mk_load(ds, disk, hooks)
			if r == null or r is String:
				return r
			ready = int(r) != 0
			if ready and ds[0x8C]:
				ds[0x8C] = 0xFF
				hooks.note(["mk", "battle"])
				ready = false
		elif fix_bugs:
			for i in SAVE_SIZE:
				ds[MK_BASE + i] = own[i]
		if ready:
			ds[0x47E1] = 0
		var need: int = ds[MK_PILOTS + Flight.s8(lst[a])]
		if need:
			var lim := Flight.s16(_g16(ds, 0x47DF))
			var have := 0
			for c in 64:
				if ds[0x188 + 16 * c] == 0 and ds[0x18A + 16 * c] <= lim and ds[0x189 + 16 * c]:
					have += 1
			if have < need:
				ready = false
				hooks.note(["mk", "need", ds[MK_PILOTS + ds[MK_SLOT + a + 1]]])
				hooks.note(["mk", "have", have])
	_p16(ds, 0x8A, 2)
	var slot := 1
	while slot < 8 and ds[MK_SLOT + slot] != lst[a]:
		slot += 1
	_p16(ds, 0x47DB, slot + (part - 1) * 7)
	for i in 64:
		var c := 0x186 + 16 * i
		if ds[c + 4] <= slot and ds[c + 2] <= 2:
			if ds[c + 5] != 0xFF and Report3.drop(ds, (0x3DAE + 0x23 * ds[c + 5]) & 0xFFFF, i):
				hooks.note(["mk", "drop"])
			ds[0x6EE + 0x37 * i] = 0xFF
			ds[0x6E5 + 0x37 * i] &= 0xFB
	ds[0x47E1] = 0
	ds[0x8F] = lst[a]
	return part


## BRIEFn's data segment from the world (DS_FIELDS, the head, DS:0x11E = mode_663a)
static func ds_image(w: Pd2World) -> PackedByteArray:
	var ds := PackedByteArray()
	ds.resize(0x10000)
	for f in DS_FIELDS:
		var b: PackedByteArray = w.get(f[0])
		for i in mini(b.size(), f[2]):
			ds[f[1] + i] = b[i]
	var head: PackedByteArray = w.static_mem[0x506638]
	for i in head.size():
		ds[0x11C + i] = head[i]
	ds[0x11E] = w.mode_663a
	return ds


## The world's fields from a data segment (as world_from_ds, on this world)
static func ds_apply(w: Pd2World, ds: PackedByteArray) -> void:
	for f in DS_FIELDS:
		w.set(f[0], ds.slice(f[1], f[1] + f[2]))
	w.mode_663a = ds[0x11E]
	w.static_mem[0x506638] = ds.slice(0x11C, 0x138)


# --- TACTICSn's battle saves (ovseg 2 0x14F7 / 0x165E; F4E:2 / 91 / 36B) ------------------
## rules.tactics_image_put / get, kemuri_name_pc98, battle_state_pc98, tactics_menu_pc98.
## TACTICSn's image is BRIEFn's 0x22 higher (DS:0x13E): F4E's save and load are 154B's, run
## here on the data segment shifted by TACTICS_SHIFT.

const KEMURI_NAME := "KEMURInn.dat"         # TACTICS3 DS:0x8975
const KEMURI_TEXTS := {"open": "KEMURI open error", "write": "KEMURI write error", "read": "KEMURI read error"}
const TAC_SYS := "TAC_SYS.BIN"               # DS:0x881A
const TACTICS_STATS := 0x63F                 # the combat records from record 0's +4 (Plus Dash's 0x506B39)
const TACTICS_MUSIC := 0x879C                # the battle's music by (DS:0x488F - 1) / 7
## the image's parts the world holds, at TACTICSn's offsets: [field, offset, bytes]
const TACTICS_IMAGE := [["stock", 0x15A, 0xE0], ["crew", 0x23A, 0x400], ["exp0", 0x63A, 5],
		["units", 0x799, 255 * 55], ["groups", 0x3E62, 64 * 35], ["bombs", 0x4722, 0x3C],
		["sensors", 0x475E, 0xA3], ["ds", 0x4801, 0xF5]]


## The world's parts of the image written into TACTICSn's data segment (the rest stays).
static func tactics_image_put(w: Pd2World, ds: PackedByteArray) -> void:
	if w.static_mem.has(0x506638):
		var head: PackedByteArray = w.static_mem[0x506638]
		for i in head.size():
			ds[0x13E + i] = head[i]
	ds[0x140] = w.mode_663a & 0xFF
	_p16(ds, 0x141, w.mission_turn & 0xFFFF)
	_p16(ds, 0x157, w.start_time & 0xFFFF)
	for i in mini(w.combat.size(), 0x15A):
		ds[TACTICS_STATS + i] = w.combat[i]
	for f in TACTICS_IMAGE:
		var b: PackedByteArray = w.get(f[0])
		for i in mini(b.size(), f[2]):
			ds[f[1] + i] = b[i]


## tactics_image_put's inverse (after a load).
static func tactics_image_get(w: Pd2World, ds: PackedByteArray) -> void:
	if w.static_mem.has(0x506638):
		w.static_mem[0x506638] = ds.slice(0x13E, 0x15A)
	w.mode_663a = ds[0x140]
	w.mission_turn = _g16(ds, 0x141)
	w.start_time = _g16(ds, 0x157)
	for i in mini(w.combat.size(), 0x15A):
		w.combat[i] = ds[TACTICS_STATS + i]
	for f in TACTICS_IMAGE:
		var b: PackedByteArray = w.get(f[0])
		if b.is_empty():
			continue
		for i in mini(b.size(), f[2]):
			b[i] = ds[f[1] + i]
		w.set(f[0], b)
	if w.sensors.size() > 0xA3:              # the 42nd entry: the block's +0 .. +4
		for i in w.sensors.size() - 0xA3:
			w.sensors[0xA3 + i] = w.ds[i]


## ovseg 2 0x14F7's name: byte 6 'A' + (DS:0x488F - 1) / 7 and byte 7 '0' for slot -1 (the
## autosave), else '1' + (DS:0x488F - 1) / 7 and '@' + slot; upper case (the disk's keys).
static func kemuri_name_pc98(w: Pd2World, slot: int) -> String:
	var q := int((Flight.s16(w.ds[0x8E] | w.ds[0x8F] << 8) - 1) / 7)
	var n := KEMURI_NAME.to_ascii_buffer()
	if slot == -1:
		n[6] = (0x41 + q) & 0xFF
		n[7] = 0x30
	else:
		n[6] = (0x31 + q) & 0xFF
		n[7] = (0x40 + slot) & 0xFF
	return _bstr(n).to_upper()


## The menu's, state file's and load's windows (rules.TacticsMenuHooks): F4E's SaveHooks and
## menu() (the entry, -2 closed), box(mes) (5AC:492 on a MES id), wrote(name) (the bytes a
## write takes: null all, "open" the file cannot be made), error(text) (puts), the load's
## music_stop / deselect / map_load(k) / redo / mission_window / date_window / music(n) /
## fade / scroll(u).
class MenuHooks extends SaveHooks:
	func menu() -> int:
		return -2

	func box(_mes: int) -> int:
		return 0

	func wrote(_name: String) -> Variant:
		return null

	func error(_t: PackedByteArray) -> void:
		pass

	func music_stop() -> void:
		pass

	func deselect() -> void:
		pass

	func map_load(_k: int) -> bool:
		return true

	func redo() -> int:
		return 0

	func mission_window() -> void:
		pass

	func date_window() -> void:
		pass

	func music(_n: int) -> void:
		pass

	func fade() -> void:
		pass

	func scroll(_u: int) -> void:
		pass


## ovseg 2 0x14F7(slot, mode) (rules.battle_state_pc98): DASH's pack whatever part (0xD20 B).
## mode 0 writes: no file the note "KEMURI open error", short "KEMURI write error" (the bytes
## written stay): 0; else 1. mode 1 reads: no file "KEMURI open error", short "KEMURI read
## error" (puts; nothing unpacked): 0; else 1. Another mode: 1.
static func battle_state_pc98(w: Pd2World, slot: int, mode: int, disk: Dictionary, hooks) -> int:
	var name := kemuri_name_pc98(w, slot)
	if mode == 0:
		var room: Variant = hooks.wrote(name)
		if room is String and room == "open":
			hooks.note(KEMURI_TEXTS.open.to_ascii_buffer())
			return 0
		var data := Title.kemuri_pack(w, 1)
		var old: Dictionary = disk.get(name, {})
		disk[name] = {"data": data if room == null else data.slice(0, int(room)),
				"time": old.get("time", 0), "date": old.get("date", 0)}
		if room != null and int(room) < data.size():
			hooks.note(KEMURI_TEXTS.write.to_ascii_buffer())
			return 0
		return 1
	if mode == 1:
		if not disk.has(name):
			hooks.error(KEMURI_TEXTS.open.to_ascii_buffer())
			return 0
		var d: PackedByteArray = disk[name]["data"]
		if d.size() < 0xD20:
			hooks.error(KEMURI_TEXTS.read.to_ascii_buffer())
			return 0
		Title.kemuri_unpack(w, d.slice(0, 0xD20), 1)
		return 1
	return 1


## The image copied between TACTICSn's data segment and its BRIEFn-layout view
static func _tactics_view(ds: PackedByteArray) -> PackedByteArray:
	var v := ds.slice(TACTICS_SHIFT)
	v.resize(0x10000)
	return v


static func _tactics_unview(ds: PackedByteArray, v: PackedByteArray) -> void:
	for i in range(SAVE_BASE, SAVE_BASE + 0x47B8):
		ds[TACTICS_SHIFT + i] = v[i]


## TACTICSn's battle system menu (ovseg 2 0x165E; rules.tactics_menu_pc98) on the world and
## TACTICSn's data segment ds: [code, debug], code 0, 0xC0 (a load whose DS:0x140 differs:
## the battle ends at once) or "exit" (a load's CRC failure); null on a fault (save_fault).
## 0 SAVE (F4E:2 = save on the shifted segment, then the state file s - 1, unchecked), 1 LOAD
## (F4E:91 = load; then the music stopped, the panel reset, the map loaded again (a failure:
## 0 at once), the state file read (unchecked), the redo hook, the occupancy, the strike
## marks, the mission and date windows, the music, the view on the first unit), 2-7 the
## debug bits (Title.SYSTEM_TOGGLES) after Title.SYSTEM_TEXTS's question; then tac_sys.bin
## when the debug word changed (& 0xE111).
static func tactics_menu_pc98(w: Pd2World, ds: PackedByteArray, disk: Dictionary, hooks: MenuHooks,
		debug: int, names: Array, free := [0xFFFF, 1024, 1], now := [0, 0, 0, 1996, 1, 1]) -> Variant:
	var before := debug
	var m := hooks.menu()
	if m == 0:
		tactics_image_put(w, ds)
		var v := _tactics_view(ds)
		var s: Variant = Brief3.save(v, disk, hooks, names, free, now)
		_tactics_unview(ds, v)
		if s == null:
			return null
		tactics_image_get(w, ds)
		if int(s):
			battle_state_pc98(w, Flight.s16((int(s) - 1) & 0xFFFF), 0, disk, hooks)
	elif m == 1:
		tactics_image_put(w, ds)
		var old := ds[0x140]
		var v := _tactics_view(ds)
		var s: Variant = Brief3.load(v, disk, hooks)
		_tactics_unview(ds, v)
		if s == null:
			return null
		tactics_image_get(w, ds)
		if s is String:
			return ["exit", debug]
		if int(s):
			if ds[0x140] != old:
				w.ds[0xF2] = 0xC0
				ds[0x48F3] = 0xC0
				return [0xC0, debug]
			hooks.music_stop()
			hooks.deselect()
			var q := int((Flight.s16(w.ds[0x8E] | w.ds[0x8F] << 8) - 1) / 7)
			if not hooks.map_load(q * 7 + ds[0x143]):
				return [0, debug]
			battle_state_pc98(w, Flight.s16((int(s) - 1) & 0xFFFF), 1, disk, hooks)
			hooks.redo()
			Mission.rebuild_occupancy(w)
			AiTurn.refresh_strikes(w, 0)
			hooks.mission_window()
			hooks.date_window()
			var k := 3 if ds[0x143] == 7 and q == 1 else q
			hooks.music(_g16(ds, (Action.SHOP_MUSIC_PART.get(w.adv_part, TACTICS_MUSIC) + 2 * k) & 0xFFFF))
			hooks.fade()
			var u := Turn.first_player_unit_pc98(w)
			if u >= 0:
				hooks.scroll(u)
	elif Title.SYSTEM_TOGGLES.has(m):
		var bit: int = Title.SYSTEM_TOGGLES[m]
		var a := hooks.box(Title.SYSTEM_TEXTS[m][0 if debug & bit else 1])
		if (a == 1) if m in [2, 3, 4] else (a != 0):
			debug ^= bit
	if debug != before:
		var r: Variant = hooks.wrote(TAC_SYS)
		if not (r is String and r == "open"):
			disk[TAC_SYS] = {"data": PackedByteArray([debug & 0x11, (debug >> 8) & 0xE1]), "time": 0, "date": 0}
	return [0, debug]

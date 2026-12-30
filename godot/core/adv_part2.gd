class_name AdvPart2
extends RefCounted
## Part 2 (Deadfall) of Advanced POWER DoLLS 2: its mission scripts, from TACTICS2.EXE
## (rules.py "part 2", tools/verify_pc98_p12.py; notes/p2m1-reading.md). AdvScripts.run comes
## here with w.adv_part 2; the windows are AdvScripts.Hooks, the shared helpers AdvPart1's.
## The addresses of the tables are TACTICS2's (w.pc98_static, the part's own data).

const A := 0x50AD00                         # the DS block (TACTICS2 DS:0x4881)
const MAP := 72


# --- shared ------------------------------------------------------------------------

## the i-th (x, y) of a list of words
static func xy(w: Pd2World, a: int, i: int) -> Vector2i:
	return Vector2i(AdvScripts.word(w, a + 4 * i), AdvScripts.word(w, a + 4 * i + 2))


## bits 1-5 of the block's byte +a
static func five(w: Pd2World, a: int) -> int:
	return w.ds8(A + a) >> 1 & 0x1F


static func set_five(w: Pd2World, a: int, v: int) -> void:
	w.set_ds8(A + a, (w.ds8(A + a) & 0xC1) | (v & 0x1F) << 1)


static func low(w: Pd2World, a: int) -> int:
	return w.ds8(A + a) & 0xF


static func set_low(w: Pd2World, a: int, v: int) -> void:
	w.set_ds8(A + a, (w.ds8(A + a) & 0xF0) | v & 0xF)


static func flip(w: Pd2World, a: int) -> void:
	w.set_ds8(A + a, w.ds8(A + a) ^ 0x40)


static func off(w: Pd2World, k: int, hooks: AdvScripts.Hooks) -> void:
	var p := AdvPart1.pos(w, k)
	Action.take_off_map_pc98(w, k)
	hooks.redraw_hex(p.x, p.y)


## res 758:2B on the unit's crew: +6 bit 0
static func lost(w: Pd2World, k: int) -> void:
	w.set_ucrew(k, 6, w.ucrew(k, 6) | 1)


# --- mission 1 (TACTICS2 ovseg 23; rules.p2m1_*) -------------------------------------
## Twenty trailers (units 40-59) cross four bridges to a transport ship (unit 67): search ten,
## blow them or the bridges up, leave by the west edge. The DS block: tools/rules.py.

const P2M1_LANDINGS := 0x92EA
const P2M1_PLACES := 0x940A
const P2M1_SITES := 0x964A
const P2M1_PIER := 0x9688
const P2M1_WAYS_OUT := 0x96A0


## 0x0: the flight turn; groups 0, 2, 4 at their hour set down on their list's hexes, once each
static func p2m1_speech(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	AdvScripts._flight_turn(w, rng, hooks)
	for g in [0, 2, 4]:
		var f: int = 0x88 + g
		if AdvPart1.g16(w, g, 0x1D) & 0xFFFF > w.mission_turn or not AdvPart1.G(w, g, 5) or w.ds8(A + f) & 1:
			continue
		AdvPart1._orb(w, f, 1)
		var left := Flight.group_alive(w, g)
		var j := 0
		for i in 24:
			if left == 0:
				break
			var m := AdvPart1.G(w, g, 6 + j)
			if m == 0xFF:                          # (the hex is passed, the slot not: kept)
				continue
			var p := xy(w, P2M1_LANDINGS + 0x30 * g, i)
			var o := AdvScripts.occ(w, p.x, p.y)
			if o != -1:
				if w.ub(o, 0x36) == 0:
					continue
				Action.destroy_pc98(w, o)
				m = AdvPart1.G(w, g, 6 + j)
				if m == 0xFF:
					w.fault = "0x8C: the member destroyed was the group's own"
					return 0
			AdvPart1.put(w, m, p.x, p.y)
			left -= 1
			j += 1
	return 0


static func p2m1_menu(_w: Pd2World, _u: int) -> Variant:
	return [1, 0, null]


## trailer k's searched bit: [address, mask]
static func _p2m1_seen(k: int) -> Array:
	var n := k - 0x28 if k < 0x32 else k - 0x32
	var a := A + (0x82 if k < 0x32 else 0x84)
	return [a, 2 << n] if n < 5 else [a, 0x80] if n == 5 else [a + 1, 1 << n - 6]


## 0x277: search a trailer beside the unit, 20 AP
static func p2m1_command(w: Pd2World, _rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	if w.sb(u, 0xE) < 0x14:
		hooks.line(0x1E)
		return 0
	var p := AdvPart1.pos(w, u)
	var near := []
	for h in AdvPart1._p1m3_around(p, 1):
		var o := AdvScripts.occ(w, h.x, h.y)
		if o >= 0x28 and o <= 0x3B:
			near.append(o)
	if near.is_empty():
		hooks.line(0xAE)
		return 0
	var k: int = near[0]
	if near.size() > 1:
		for o in near:
			AdvPart1._mark_unit(w, o)
		hooks.scroll(p.x, p.y)
		k = -1
		while k == -1 and w.fault == "":
			hooks.view()
			k = AdvPart1._p1m3_click(w, hooks)[0]
		MissionScripts.clear_target_marks(w)
		if k == -2:
			hooks.view()
			k = -1
		else:
			AdvPart1._mark_unit(w, k)
			hooks.view()
		MissionScripts.clear_target_marks(w)
		hooks.view()
	if k == -1:
		return 0
	var s := _p2m1_seen(k)
	if w.ds8(s[0]) & s[1]:
		hooks.line2(0xAD)
		return 0
	if hooks.ask(0xAA, [], 1) != 1:
		hooks.line2(0xAC)
		return 0
	set_five(w, 0x80, five(w, 0x80) + 1)
	w.setb(u, 0xE, w.ub(u, 0xE) - 0x14 & 0xFF)
	hooks.message(0xAB, [["num", five(w, 0x80)]])
	w.set_ds8(s[0], w.ds8(s[0]) | s[1])
	return 0


## 0x1575: the first of groups 0, 2, 4 in place with members, its first member speaking
static func _p2m1_say(w: Pd2World, rng: Pd2Random, msg: int, hooks: AdvScripts.Hooks) -> void:
	for g in [0, 2, 4]:
		if AdvPart1.st45(w, g) == 2 and AdvPart1.G(w, g, 5):
			var l := AdvPart1.members(w, g)
			if not l.is_empty():
				hooks.talk(AdvScripts.talk_face(w, rng, l[0]), 0xA)
				hooks.text(msg, 0xA)
				hooks.wait()
			return


static func _p2m1_back(w: Pd2World, order: int) -> void:
	for k in range(40, 64):
		if w.sb(k, 9) < 0 or not w.ub(k, 0xD) or w.ub(k, 0) & 1 or w.sb(k, 9) >= 0x3A:
			continue
		w.setb(k, 4, (w.ub(k, 4) & 0xF0) | order)
		w.setb(k, 7, 0)
		w.setb(k, 8, 0)


## 0x1469: the trailers turn back, the alert, groups 27-39's calls
static func p2m1_alarm(w: Pd2World) -> void:
	if low(w, 0x73) == 0:
		_p2m1_back(w, 0)
		set_low(w, 0x73, 2)
	else:
		_p2m1_back(w, 2)
	if not w.ds8(A + 0xF1):
		w.set_ds8(A + 0xF1, 1)
	for g in range(27, 31):
		AdvPart1.setg16(w, g, 0x1D, w.mission_turn)
	for g in range(31, 35):
		Ai.group_retarget(w, g, w.fire_point.x, w.fire_point.y, true)
	for g in range(37, 40):
		Ai.group_retarget(w, g, 4, 4, true)
	AdvPart1._orb(w, 0x70, 0x40)


## 0x13CB: ten trailers destroyed and one of the player's gone by the west edge: 0x80; else 0x82
## (M37: 0x160D has the losses of a 0x82 too, 75 in 100, its call jumped over)
static func p2m1_grade(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	var n := 0
	for k in range(40, 60):
		n += int(not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0)
	if n <= 9 or not w.ds8(A + 0x8A) & 0x40:
		if w.fix_bugs:
			_p2m1_losses(w, rng)
		return 0x82
	hooks.message(0xB2, [["num", 3 * n + 2 * five(w, 0x80)]])
	for k in 254:                                  # 0x160D
		if w.ub(k, 0x36) or w.ub(k, 0) & 0xC != 0xC:
			continue
		if not w.ub(k, 0xD) or w.ub(k, 0) & 1:
			if rng.r16(100) < 0x3C:
				lost(w, k)
		elif w.ub(k, 9) != 0xFF and rng.r16(100) < 0x32:
			lost(w, k)
	return 0x80


static func _p2m1_ship_to(w: Pd2World, x: int, y: int) -> void:
	w.setb(0x43, 7, x)
	w.setb(0x43, 8, y)
	AdvPart1.put(w, 0x43, x, y)


static func _p2m1_patch(w: Pd2World, files: Array, hooks: AdvScripts.Hooks) -> void:
	for f in files:
		if w.fault == "":
			AdvScripts.map_patch(w, hooks, f, 0, 0)


## the ship's step with the trailers gone, or their hour past: two moves, then away
static func _p2m1_ship(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var step := low(w, 0x7B)
	if step >= 3 or not low(w, 0x73) in [1, 3]:
		return
	if step == 2:
		_p2m1_patch(w, [18], hooks)
		off(w, 0x43, hooks)
		set_low(w, 0x73, 1)
		set_low(w, 0x7B, 3)
		return
	_p2m1_patch(w, [[14, 15], [16, 17]][step], hooks)
	var p := AdvPart1.pos(w, 0x43)
	if AdvScripts.occ(w, p.x, p.y) == 0x43:
		Action.clear_hex(w, p.x, p.y)
		hooks.redraw_hex(p.x, p.y)
		_p2m1_ship_to(w, 0xD, [0xA, 2][step])
		p = AdvPart1.pos(w, 0x43)
		w.O[p.x + MAP * p.y] = 0x44
		hooks.redraw_hex(p.x, p.y)
	if not w.ds8(A + 0x6E) & 0x40:
		_p2m1_say(w, rng, 0xA2, hooks)
		flip(w, 0x6E)
	set_low(w, 0x7B, step + 1)


static func _p2m1_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	var way := low(w, 0x73)
	if way == 2:
		for i in 6:
			var p := xy(w, P2M1_PIER, i)
			var k := AdvScripts.occ(w, p.x, p.y)
			if k < 0x28 or k > 0x3B:
				continue
			set_five(w, 0x76, five(w, 0x76) + 1)
			Action.take_off_map_pc98(w, k)
			hooks.redraw_hex(p.x, p.y)
			if not w.ds8(A + 0x72) & 0x40:
				var g := AdvScripts.first_alive(w)
				if g != -1:
					hooks.talk(AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g)), 0xA)
					hooks.text(0xB3, 0xA)
					hooks.wait()
				flip(w, 0x72)
		if range(40, 60).all(func(k: int) -> bool: return w.ub(k, 9) == 0xFF or not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0):
			set_low(w, 0x73, 3)
	elif way != 1 and w.start_time + w.mission_turn & 0xFFFF > 0x87:
		set_low(w, 0x73, 1)
	var outs := range(5).map(func(i: int) -> Vector2i: return xy(w, P2M1_WAYS_OUT, i))
	for k in range(40, 64):
		var p := AdvPart1.pos(w, k)
		if not (p.x >= 5 and p.x <= 9 and p.y == 0x46) and not p in outs:
			continue
		if k <= 0x3B:
			set_five(w, 0x76, five(w, 0x76) + 1)
		off(w, k, hooks)
	_p2m1_ship(w, rng, hooks)
	var n := 0
	for k in range(40, 60):
		n += w.ub(k, 0) & 1
	hooks.message(0xB4, [["num", n], ["num", five(w, 0x80)]])
	p2m1_speech(w, rng, hooks)


## a unit of the player's seen, or another one hit
static func _p2m1_shows(w: Pd2World, k: int) -> bool:
	if w.ub(k, 0x36):
		return (w.ub(k, 0xD) < 0x64 or w.ub(k, 0) & 1 != 0) and w.ub(k, 0) & 0xC == 0xC
	return w.ub(k, 0xD) != 0 and w.ub(k, 9) != 0xFF and w.ub(k, 0) & 0x1D == 0x1C


static func _p2m1_stage1(w: Pd2World, _rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	for k in 254:
		if w.ub(k, 0x36) or w.ub(k, 9) == 0xFF or not w.ub(k, 0xD) or w.ub(k, 0) & 0xD != 0xC or w.sb(k, 9) >= 2:
			continue
		var p := AdvPart1.pos(w, k)
		hooks.scroll(p.x, p.y - 2 if p.y > 3 else p.y)
		var n := Pd2World.s8(w.ucrew(k, 0))
		if hooks.ask(0xB0, [["name", n], ["name2", n]], 1) != 1:
			continue
		if w.ub(k, 0x33) != 0xFF:
			Action.take_off_map_pc98(w, w.ub(k, 0x33))
			w.setb(k, 0x33, 0xFF)
		off(w, k, hooks)
		AdvPart1._orb(w, 0x8A, 0x40)
	if not w.ds8(A + 0x70) & 0x40 and range(254).any(func(k: int) -> bool: return _p2m1_shows(w, k)):
		p2m1_alarm(w)
	if low(w, 0x87) < 4 and w.ds8(A + 0x70) & 0x40:
		for k in range(60, 64) + range(218, 228):  # their mines
			if w.ub(k, 9) != 0xFF and w.ub(k, 0xD) and w.ub(k, 0) & 0xD == 0xC:
				var p := AdvPart1.pos(w, k)
				w.F[p.x + MAP * p.y] |= 0x80
		set_low(w, 0x87, low(w, 0x87) + 1)


## the script's first call: the approach flown; units 40-63's places by the turn, the ship on its way
static func _p2m1_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	AdvScripts.group_scan_pc98(w)
	AdvScripts._speech_window(w, rng, hooks, 1)
	var t := w.mission_turn
	if t >= 1 and t <= 6:
		for i in 24:
			var p := xy(w, P2M1_PLACES + 0x60 * (t - 1), i)
			AdvPart1.put(w, 40 + i, p.x, p.y)
		if t >= 4:
			_p2m1_patch(w, [[14, 15], [14, 17], [14]][t - 4], hooks)
			if t < 6:
				_p2m1_ship_to(w, 0xD, [0xA, 2][t - 4])
				_p2m1_say(w, rng, 0xA2, hooks)
				flip(w, 0x6E)
			else:
				w.setb(0x43, 9, 0xFF)
				_p2m1_say(w, rng, 0xA3, hooks)
			set_low(w, 0x73, 1)
			set_low(w, 0x7B, t - 3)
	flip(w, 0x68)
	AdvPart1._orb(w, 0x4E, 1)


static func p2m1_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if stage == 0:
		_p2m1_stage0(w, rng, hooks)
	elif stage == 1:
		_p2m1_stage1(w, rng, hooks)
	if w.fault != "":
		return 0
	if w.ds8(A + 0x4E) & 1:
		if AdvScripts.players_on_map(w) == 0:
			w.set_ds8(A + 0xF2, p2m1_grade(w, rng, hooks))
		return 0
	_p2m1_start(w, rng, hooks)
	return 0


## the player's on duty destroyed or on the map: lost 75 times in 100
static func _p2m1_losses(w: Pd2World, rng: Pd2Random) -> void:
	for k in 254:
		if not w.ub(k, 0x36) and w.ub(k, 0) & 0xC == 0xC \
				and (not w.ub(k, 0xD) and w.ub(k, 0) & 1 or w.ub(k, 9) != 0xFF) and rng.r16(100) < 0x4B:
			lost(w, k)


## 0x107A: 0x82; the crews of every other unit lost 3 times in 4, the player's on duty kept (M24: the
## test the wrong way round, no other mission's: theirs are the ones lost)
static func p2m1_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	for k in 254:
		if (not w.ub(k, 0x36) and w.ub(k, 0) & 0xC == 0xC) != w.fix_bugs:
			continue
		if (not w.ub(k, 0xD) and w.ub(k, 0) & 1 or w.ub(k, 9) != 0xFF) and rng.r16(100) < 0x4B:
			lost(w, k)
	return 0


## 0x10EA: a bridge's hex, none of its three charges laid: lay one? 1-12
static func p2m1_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks, _rng: Pd2Random = null) -> int:
	var s := range(12).map(func(i: int) -> Vector2i: return xy(w, P2M1_SITES, i)).find(AdvPart1.pos(w, u))
	if s == -1:
		return -1
	var first := 3 * (s / 3) + 1
	if range(first, first + 3).any(func(i: int) -> bool: return AdvScripts.bomb_on(w, i) != 0):
		hooks.line2(0xA5)
		return -2
	hooks.line2(0xA4)
	if hooks.ask(0xA6, [], 1) == 0:
		hooks.line2(0xA7)
		return -2
	hooks.line2(0xA8)
	AdvPart1._orb(w, 0x50 + 2 * (first + 2), 0x40)        # (the byte past the bridge's three: kept)
	return s + 1


static func p2m1_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	_p2m1_patch(w, {1: [14, 15], 2: [14, 17], 3: [14]}.get(low(w, 0x7B), []), hooks)
	for b in 4:
		if w.ds8(A + 0x50 + 6 * b) & 1:
			_p2m1_patch(w, [10 + b], hooks)
	return 0


## 0x12B5: with a player's unit on the map, the bridge goes down with its three charges; the alarm
static func p2m1_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	if AdvScripts.players_on_map(w) == 0:
		return 0
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if s < 1 or s > 12:
		w.fault = "a charge of no bridge"
		return 0
	var b := (s - 1) / 3
	hooks.scroll(0x30 + 3 * b, 0x1E)
	for j in 3:
		AdvPart1._orb(w, 0x50 + 6 * b + 2 * j, 1)
		for e in 15:
			if Pd2World.s8(w.bombs[4 * e + 3]) == 3 * b + 1 + j:
				w.bombs[4 * e] = 0xFF
	AdvScripts.map_patch(w, hooks, 10 + b, 0, 1)
	if not w.ds8(A + 0x70) & 0x40:
		p2m1_alarm(w)
	return 0


# --- mission 2 (TACTICS2 ovseg 24; rules.p2m2_*) --------------------------------------
## Two dams: the enemy (units 40-47, 50-57 .. 90-97) lays charges on their ten sites; defuse them
## until it is worn down; each dam gone quickens the flood. The DS block: tools/rules.py.

const P2M2_SITES := 0x96B4
const P2M2_FUSES := [[0x1E], [0x19], [0x14, 0x1E], [0xF, 0x19], [0xA, 0x14, 0x1E], [0xA, 0xF, 0x19]]


## the site the unit stands on (12: none)
static func _p2m2_site(w: Pd2World, u: int) -> int:
	var at := AdvPart1.pos(w, u)
	for i in 12:
		if xy(w, P2M2_SITES, i) == at:
			return i
	return 12


## 0xE0D: AdvScripts.map_patch without its exception for unit 67
static func p2m2_patch(w: Pd2World, hooks: AdvScripts.Hooks, file: int, destroy: int) -> void:
	if w.fault == "":
		AdvScripts.map_patch(w, hooks, file, 0, destroy, -1)


static func p2m2_menu(_w: Pd2World, _u: int) -> Variant:
	return [1, 0, null]


## 0x18: 10 AP to look; on a site with a charge, 10 more to defuse it
static func p2m2_command(w: Pd2World, _rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	if w.sb(u, 0xE) < 10:
		hooks.line(0x1E)
		return 0
	w.setb(u, 0xE, w.ub(u, 0xE) - 10 & 0xFF)
	var i := _p2m2_site(w, u)
	if i >= 10:
		hooks.message(0xB8)
	elif low(w, 0x51 + 2 * i) != 1:
		hooks.message(0xAC)
	elif hooks.agree(0xA8, [], 3):
		hooks.line2(0xAB)
	elif w.sb(u, 0xE) < 10:
		hooks.line(0xAA)
	else:
		hooks.message(0xA9)
		set_low(w, 0x51 + 2 * i, 0)
		for e in 15:
			if w.bombs[4 * e] != 0xFF and Pd2World.s8(w.bombs[4 * e + 3]) == i + 1:
				w.bombs[4 * e] = 0xFF
				break
		w.setb(u, 0xE, w.ub(u, 0xE) - 10 & 0xFF)
	return 0


## groups 23-28's units: their order, no target
static func _p2m2_onward(w: Pd2World, order: int) -> void:
	for g in range(23, 29):
		for k in AdvPart1.members(w, g):
			w.setb(k, 4, (w.ub(k, 4) & 0xF0) | order)
			w.setb(k, 7, 0)
			w.setb(k, 8, 0)


static func _p2m2_dams(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	if low(w, 0x51) == 2:
		p2m2_patch(w, hooks, 0x13, 0)
	elif low(w, 0x5B) == 2:
		p2m2_patch(w, hooks, 0x14, 0)


static func _p2m2_ladders(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	if low(w, 0x65) == 2:
		p2m2_patch(w, hooks, 0x19, 0)
	if low(w, 0x67) == 2:
		p2m2_patch(w, hooks, 0x1A, 0)


static func _p2m2_charge(w: Pd2World, e: int, p: Vector2i, turns: int, s: int) -> void:
	w.bombs[4 * e] = p.x & 0xFF
	w.bombs[4 * e + 1] = p.y & 0xFF
	w.bombs[4 * e + 2] = turns
	w.bombs[4 * e + 3] = s


## the enemy's units of the ten teams of eight
static func _p2m2_foes() -> Array:
	return range(40, 98).filter(func(k: int) -> bool: return k % 10 < 8)


static func _p2m2_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	var west := low(w, 0x51) == 2
	var east := low(w, 0x5B) == 2
	if west and not w.ds8(A + 0x7E) & 0x40:
		_p2m2_onward(w, 1)
		flip(w, 0x7E)
	if east and not w.ds8(A + 0x82) & 0x40:
		_p2m2_onward(w, 0)
		flip(w, 0x82)
	if not (west and east):
		for k in _p2m2_foes():                 # (a destroyed one still on its hex too: kept)
			var i := _p2m2_site(w, k)
			if i < 10 and low(w, 0x51 + 2 * i) == 0:
				set_low(w, 0x51 + 2 * i, 1)
				_p2m2_charge(w, i, AdvPart1.pos(w, k), 1, i + 1)
	var step := five(w, 0x86)
	if step != 3:
		var f := w.ds8(A + 0x87)
		var left := (f >> 4) - 1 & 0xF
		w.set_ds8(A + 0x87, (f & 0xF) | left << 4)
		if left == 0:
			p2m2_patch(w, hooks, step + 0x15, 0)
			_p2m2_dams(w, hooks)
			if not west and east:              # (drawn twice: kept)
				p2m2_patch(w, hooks, 0x14, 0)
			_p2m2_ladders(w, hooks)
			w.set_ds8(A + 0x87, (f & 0xF) * 0x11)
			set_five(w, 0x86, step + 1)
	if w.fault == "":
		AdvScripts._flight_turn(w, rng, hooks)


## 0xB40: the crews lost: 0x82, of a unit destroyed or on the map 85 in 100, else 75; another
## code, of a unit destroyed 20
static func _p2m2_end(w: Pd2World, rng: Pd2Random, code: int) -> int:
	w.set_ds8(A + 0xF2, code)
	for k in 254:
		if w.ub(k, 0x36) or w.ub(k, 0) & 0xC != 0xC:
			continue
		var dead := not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0
		if code == 0x82:
			if rng.r16(100) < (0x55 if dead or w.ub(k, 9) != 0xFF else 0x4B):
				lost(w, k)
		elif dead and rng.r16(100) < 0x14:
			lost(w, k)
	return 0


## 0xC21: two charges a fuse, on free sites drawn at random, the last fuse first
static func _p2m2_plant(w: Pd2World, rng: Pd2Random, fuses: Array) -> void:
	for d in range(2 * fuses.size(), 0, -1):
		if range(1, 11).all(func(s: int) -> bool: return low(w, 0x4F + 2 * s) != 0):
			w.fault = "0xC21: no free site, the program draws for ever"
			return
		var v := rng.r16(10) + 1
		while low(w, 0x4F + 2 * v) != 0:
			v = rng.r16(10) + 1
		set_low(w, 0x4F + 2 * v, 1)
		_p2m2_charge(w, v, xy(w, P2M2_SITES, v - 1), int(fuses[(d - 1) / 2]) / 5, v)


## 0x779: the approach flown; the charges laid and the flood so far, by the hour less 0x30
static func _p2m2_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	AdvScripts.group_scan_pc98(w)
	AdvScripts._speech_window(w, rng, hooks, 2)
	var t := w.start_time + w.mission_turn - 0x30 & 0xFFFF
	if t < P2M2_FUSES.size():
		_p2m2_plant(w, rng, P2M2_FUSES[t])
	else:
		for v in range(1, 11):                 # 0xD8E
			set_low(w, 0x4F + 2 * v, 1)
			_p2m2_charge(w, v, xy(w, P2M2_SITES, v - 1), 2 if v < 8 else 3, v)
	var step := mini(t / 4, 3)
	if step:
		p2m2_patch(w, hooks, 0x14 + step, 0)
		set_five(w, 0x86, step)
	if step < 3:
		w.set_ds8(A + 0x87, 4 | 4 - (t & 3) << 4)
	AdvPart1._orb(w, 0x4E, 1)


## more than 46 of the teams' units destroyed, or with a part of +1 bits 2-3 or 4-5 broken
static func _p2m2_beaten(w: Pd2World) -> bool:
	return _p2m2_foes().filter(func(k: int) -> bool:
		return w.ub(k, 0) & 0xC == 0xC and (not w.ub(k, 0xD) or w.ub(k, 0) & 1
				or w.ub(k, 1) >> 2 & 3 == 2 or w.ub(k, 1) >> 4 & 3 == 2)).size() > 0x2E


static func p2m2_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if stage == 0:
		_p2m2_stage0(w, rng, hooks)
	elif stage == 1:
		if w.ds8(A + 0x4E) & 1:
			if AdvScripts.players_on_map(w) == 0:
				return _p2m2_end(w, rng, 0x82)
			if _p2m2_beaten(w):
				for g in [0, 2, 4]:
					if not Flight.group_alive(w, g):
						continue
					var sign := [["sign", AdvPart1.G(w, g, 1)]]
					hooks.talk(0x15, 0xA)
					hooks.text(0xAE, 0xA, sign)
					hooks.talk(AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g)), 0x2B, 0)
					hooks.text(0xAF, 0x2B, sign)
					hooks.text(0xB0, 0xA)
					hooks.text(0xB1, 0x2B)
					hooks.wait()
					var blown := range(10).any(func(i: int) -> bool: return low(w, 0x51 + 2 * i) == 2)
					hooks.message(0xB7, [["num", 0x32 if blown else 0x64]])
					return _p2m2_end(w, rng, 0x83)
		if low(w, 0x51) == 2 and low(w, 0x5B) == 2:
			hooks.talk(0x11, 0xA)
			hooks.text(0xB2, 0xA)
			hooks.wait()
			return _p2m2_end(w, rng, 0x82)
	if w.fault == "" and not w.ds8(A + 0x4E) & 1:
		_p2m2_start(w, rng, hooks)
	return 0


static func p2m2_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	return _p2m2_end(w, rng, 0x82)


static func p2m2_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	var step := five(w, 0x86)
	if step:
		p2m2_patch(w, hooks, step + 0x14, 0)
	_p2m2_dams(w, hooks)
	_p2m2_ladders(w, hooks)
	return 0


static func _p2m2_bang(w: Pd2World, hooks: AdvScripts.Hooks, e: int) -> void:
	hooks.refresh()
	AdvScripts.explosion(w, hooks, Pd2World.s8(w.bombs[4 * e]), Pd2World.s8(w.bombs[4 * e + 1]))
	w.bombs[4 * e] = 0xFF


## 0x957: a dam's charge: its others go off, the dam breaks, the flood quickens; a ladder's
static func p2m2_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3]) - 1
	if s >= 0 and s < 10:
		var west := s < 5
		hooks.scroll(0x1C if west else 0x23, 0xE)
		for v in range(1, 6) if west else range(6, 11):
			set_low(w, 0x4F + 2 * v, 2)
			for e in 15:                       # (M25: the entry going off is set against the site, not the entry)
				if Pd2World.s8(w.bombs[4 * e + 3]) == v and i != (e if w.fix_bugs else v) and w.bombs[4 * e] != 0xFF:
					_p2m2_bang(w, hooks, e)
		p2m2_patch(w, hooks, 0x13 if west else 0x14, 1)
		set_low(w, 0x87, 2)
	elif s == 10 or s == 11:
		set_low(w, 0x51 + 2 * s, 2)
		for e in 15:
			if w.bombs[4 * e + 3] == s + 1:
				if w.bombs[4 * e] == 0xFF:
					w.fault = "0xF97: an explosion at (-1, y)"
					return 0
				_p2m2_bang(w, hooks, e)
		p2m2_patch(w, hooks, 0x19 if s == 10 else 0x1A, 1)
	return 0


# --- mission 3 (TACTICS2 ovseg 25; rules.p2m3_*) --------------------------------------
## The enemy's trucks (units 189-202) come to six stores and its crews take the machines there out by
## the map's south-east; blow the stores up or hold until relieved. The DS block: tools/rules.py.

const P2M3_SITES := 0x9700
const P2M3_STORES := [[0x17, 1, [0xBD]], [0x18, 2, [0xBE, 0xC3]], [0x1A, 3, [0xBF, 0xC4, 0xC8]],   # first group,
		[0x1D, 1, [0xC5]], [0x1E, 1, [0xC9]], [0x1F, 1, [0xCA]]]                                      # groups, trucks
const P2M3_SENDS := {42: [[0xBD, 0x17, 0], [0xBE, 0x18, 1], [0xBF, 0x1A, 2]],
		43: [[0xC3, 0x19, 1], [0xC4, 0x1B, 2], [0xC5, 0x1D, 3]],
		44: [[0xC8, 0x1C, 2], [0xC9, 0x1E, 4], [0xCA, 0x1F, 5]]}


## 0x125B: the count of machines taken, n added
static func p2m3_taken(w: Pd2World, n := 0) -> int:
	var lo := w.ds8(A + 0x8C)
	var hi := w.ds8(A + 0x8D)
	var v := (hi >> 4 << 5) + (lo >> 1 & 0x1F) + n
	w.set_ds8(A + 0x8D, (hi & 0xF) | (v >> 5 & 0xF) << 4)
	w.set_ds8(A + 0x8C, (lo & 0xC1) | (v & 0x1F) << 1)
	return v


static func _p2m3_score(w: Pd2World) -> int:
	return 100 - Pd2World.s16(p2m3_taken(w) * 100) / 70


## the site the unit stands on (10: none)
static func _p2m3_site(w: Pd2World, u: int) -> int:
	var at := AdvPart1.pos(w, u)
	for i in 10:
		if xy(w, P2M3_SITES, i) == at:
			return i
	return 10


static func p2m3_menu(_w: Pd2World, _u: int) -> Variant:
	return [1, 0, null]


## 0x18: 20 AP: the machines of the store under the unit
static func p2m3_command(w: Pd2World, _rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	if w.sb(u, 0xE) <= 0x13:
		hooks.line(0x1E)
		return 0
	var i := _p2m3_site(w, u)
	if i == 10:
		hooks.message(0xB1)
	else:
		var n := 0
		if i < 6:
			for j in P2M3_STORES[i][1]:
				n += Flight.group_alive(w, P2M3_STORES[i][0] + j)
		if n:
			hooks.message(0xAF, [["num", n]])
		else:
			hooks.message(0xB0)
	w.setb(u, 0xE, w.ub(u, 0xE) - 20 & 0xFF)
	return 0


## 0x1178: truck k on store i with its group g's crews alive: given up, the group's clock started
static func _p2m3_arrive(w: Pd2World, k: int, i: int, g: int, hooks: AdvScripts.Hooks) -> void:
	var p := xy(w, P2M3_SITES, i)
	if AdvScripts.occ(w, p.x, p.y) != k or not Flight.group_alive(w, g):
		return
	AdvPart1.setG(w, g, 0x1D, w.mission_turn & 0xFF)
	AdvPart1.setG(w, g, 0x1E, w.mission_turn >> 8 & 0xFF)
	hooks.scroll(p.x, p.y)
	hooks.refresh()
	AdvScripts.explosion(w, hooks, p.x, p.y)
	Action.destroy_pc98(w, k)
	hooks.redraw_hex(p.x, p.y)
	hooks.message(0xA6)


static func _p2m3_leaves(w: Pd2World, k: int, x: int, y: int, hooks: AdvScripts.Hooks) -> void:
	if k >= 0x28 and k <= 0x6D:
		p2m3_taken(w, 1)
	Action.take_off_map_pc98(w, k)
	hooks.redraw_hex(x, y)


## the computer's units on the east and south edges leave, the machines (40-109) counted; in the
## retreat all of them but 150-164 and 225-244
static func _p2m3_edge(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	var flee := w.ds8(A + 0x7E) & 0x40 != 0
	for i in 0x47:
		for east in [true, false]:
			var x: int = 0x46 - i % 2 if east else i
			var y: int = i if east else 0x46
			var k := AdvScripts.occ(w, x, y)
			if k == -1:
				continue
			if flee:
				if w.sb(k, 0x36) < 3 or k >= 0x96 and k <= 0xA4 or k >= 0xE1 and k <= 0xF4:
					continue
				if east and not w.ub(k, 0) & 8:   # (the east edge's only: kept)
					continue
			elif k < 0x28 or k > 0x6D:
				continue
			_p2m3_leaves(w, k, x, y, hooks)


## 0x12AB: truck k sent to the store while its group is alive, else away
static func _p2m3_send(w: Pd2World, k: int, g: int, p: Vector2i) -> void:
	if w.ub(k, 0) & 1 or w.ub(k, 9) == 0xFF:
		return
	if not Flight.group_alive(w, g):
		p = Vector2i(0x46, 0x34)
	w.setb(k, 7, p.x & 0xFF)
	w.setb(k, 8, p.y & 0xFF)


## 0xF24: the crews of the units destroyed: lost 85 in 100 at 0x82, else 10
static func _p2m3_end(w: Pd2World, rng: Pd2Random, code: int) -> int:
	w.set_ds8(A + 0xF2, code)
	for k in 254:
		if not w.ub(k, 0x36) and w.ub(k, 0) & 0xC == 0xC and (not w.ub(k, 0xD) or w.ub(k, 0) & 1):
			if rng.r16(100) < (0x55 if code == 0x82 else 10):
				lost(w, k)
	return 0


## 0x138C: nothing of the enemy's left; 0x61E (relief): groups 60-62 at (10, 6). Won with 35
## machines taken or fewer
static func _p2m3_over(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, relief: bool) -> int:
	var won := p2m3_taken(w) <= 0x23
	if won or relief:
		var g := AdvScripts.first_alive(w)
		var a := 0x1B if relief else 0xA          # (the relief's window, the squad's)
		var b := 0xA if relief else 0x2B
		if g == -1:
			hooks.line(0x973A if relief else 0x9753)
		if g != -1 or not relief:
			g = maxi(g, 0)
			# (D6: not halved without the relief: the second squad gets the third's sign)
			var sign := [["sign", g / 2 if relief or w.fix_bugs else g]]
			hooks.talk(0x11, a, 0)
			if relief:
				hooks.talk(0x10, a, 1)
			hooks.text(0xA9, a, sign)
			hooks.talk(AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g)), b, 0)
			hooks.text(0xAA, b, sign)
			if relief:
				hooks.text(0xAB, a, sign)
			else:
				hooks.text(0xAD, a)
			hooks.text(0xAC, b)
		hooks.wait()
	if won:
		hooks.message(0xB3, [["num", _p2m3_score(w)]])
	return _p2m3_end(w, rng, 0x83 if won else 0x82)


## a machine still to come, or in play on the map
static func _p2m3_there(w: Pd2World, k: int) -> bool:
	return w.ub(k, 0) & 0xC != 0xC or not w.ub(k, 0) & 1 and w.ub(k, 0xD) != 0 and w.ub(k, 9) != 0xFF


static func _p2m3_any_left(w: Pd2World) -> bool:
	for y in range(1, 0x46):
		for x in range(1, 0x45):
			var k := AdvScripts.occ(w, x, y)
			if k >= 0x28 and k <= 0x6D or k >= 0xA9 and k <= 0xDA:
				return true
	return false


## (null: the turn goes on)
static func _p2m3_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> Variant:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	for i in 6:
		var s: Array = P2M3_STORES[i]
		for j in s[1]:
			_p2m3_arrive(w, s[2][j], i, s[0] + j, hooks)
	_p2m3_edge(w, hooks)
	for g in P2M3_SENDS:
		if AdvPart1.G(w, g, 2) & 0x30 == 0x20:
			for t in P2M3_SENDS[g]:
				_p2m3_send(w, t[0], t[1], xy(w, P2M3_SITES, t[2]))
	var there := range(0x17, 0x20).any(func(g: int) -> bool:
		return AdvPart1.members(w, g).any(func(k: int) -> bool: return _p2m3_there(w, k)))
	if not there or w.ds8(A + 0x7E) & 0x40 and not _p2m3_any_left(w):
		return _p2m3_over(w, rng, hooks, false)
	if AdvScripts.players_on_map(w) and [60, 61, 62].any(func(g: int) -> bool:
			return AdvPart1.G(w, g, 0x16) == 10 and AdvPart1.G(w, g, 0x17) == 6):
		return _p2m3_over(w, rng, hooks, true)
	hooks.message(0xA1, [["num", p2m3_taken(w)]])
	for k in range(0xBD, 0xCB):
		var p := AdvPart1.pos(w, k)
		if p.x - int(p.y % 2 == 0) == 0x45 and w.ub(k, 0) & 8:
			Action.take_off_map_pc98(w, k)
			hooks.redraw_hex(p.x, p.y)
	if w.fault == "":
		AdvScripts._flight_turn(w, rng, hooks)
	return null


## the trucks and machines sent away (order 0), the retreat's bit turned over
static func _p2m3_retreat(w: Pd2World, last: int) -> void:
	for k in range(0x28, 0x96) + range(0xA9, last):
		w.setb(k, 4, w.ub(k, 4) & 0xF0)
		w.setb(k, 7, 0)
		w.setb(k, 8, 0)
	w.set_ds8(A + 0xF1, 1)
	flip(w, 0x7E)


## the group's members not yet come (+0 bit 3 clear) leave it
static func _p2m3_free(w: Pd2World, g: int) -> void:
	for i in 16:
		var k := AdvPart1.G(w, g, 6 + i)
		if k != 0xFF and not w.ub(k, 0) & 8:
			Action.group_drop_pc98(w, g, k)


static func _p2m3_stage1(w: Pd2World) -> void:
	if not w.ds8(A + 0x7E) & 0x40 and not range(0x17, 0x20).any(func(g: int) -> bool:
			return AdvPart1.G(w, g, 2) & 0x30 == 0 and Flight.group_alive(w, g) > 0):
		_p2m3_retreat(w, 0xDA)
		for g in range(0x27, 0x2D):
			_p2m3_free(w, g)
	var dead := range(0xBD, 0xCB).filter(func(k: int) -> bool: return not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0)
	if dead.size() == 9 and not w.ds8(A + 0x7E) & 0x40:
		_p2m3_retreat(w, 0xDB)


static func p2m3_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if stage == 0:
		var r: Variant = _p2m3_stage0(w, rng, hooks)
		if r != null:
			return r
	elif stage == 1:
		_p2m3_stage1(w)
	if w.fault != "":
		return 0
	if w.ds8(A + 0x4E) & 1:
		if AdvScripts.players_on_map(w) == 0:
			return _p2m3_end(w, rng, 0x82)
	else:
		AdvScripts.group_scan_pc98(w)
		AdvScripts._speech_window(w, rng, hooks, 3)
		AdvPart1._orb(w, 0x4E, 1)
	return 0


## 0xA75: of 100 crews, 85 of a unit destroyed or off the map lost, 65 of the others
static func p2m3_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	for k in 254:
		if w.ub(k, 0x36) or w.ub(k, 0) & 0xC != 0xC:
			continue
		if rng.r16(100) < (0x55 if not w.ub(k, 0xD) or w.ub(k, 0) & 1 or w.ub(k, 9) == 0xFF else 0x41):
			lost(w, k)
	return 0


## 0xAF6: a charge in the store under the unit
static func p2m3_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> int:
	var i := _p2m3_site(w, u)
	if i == 10 or low(w, 0x51 + 2 * i):
		return -1
	if AdvScripts.bomb_on(w, i + 1):
		hooks.line2(0xA5)
		return -2
	if hooks.agree(0xA2, [], 4):
		hooks.line2(0xA3)
		return -2
	return i + 1


static func p2m3_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for i in 10:
		if low(w, 0x51 + 2 * i) == 2:
			p2m2_patch(w, hooks, i + 0x1B, 0)
	return 0


## 0xBDF: a store blown up: its machines leave their groups; each of its trucks on duty loses its
## orders, else is destroyed
static func p2m3_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3]) - 1
	if s < 0 or s > 9:
		return 0
	var p := xy(w, P2M3_SITES, s)
	hooks.scroll(p.x, p.y)
	set_low(w, 0x51 + 2 * s, 2)
	p2m2_patch(w, hooks, s + 0x1B, 1)
	if s < 6:
		var t: Array = P2M3_STORES[s]
		for j in t[1]:
			_p2m3_free(w, t[0] + j)
		for k in t[2]:
			if w.ub(k, 0) & 8:
				w.setb(k, 4, w.ub(k, 4) & 0xF0)
				w.setb(k, 7, 0)
				w.setb(k, 8, 0)
			else:
				Action.destroy_pc98(w, k)
	return 0


# --- mission 4 (TACTICS2 ovseg 26; rules.p2m4_*) --------------------------------------
## A plant: close its valves (seven control rooms, three valves turned a tenth at a time) or blow the
## buildings up, then leave by helicopter or wait for the state troops. The DS block: tools/rules.py.

const P2M4_SITES := 0x9762
const P2M4_TROOPS := [[58, 9, 10], [61, 9, 10], [59, 8, 11], [62, 8, 11], [60, 9, 12], [63, 9, 12]]


## 0xECB: units 198-203, 248 and 249 stay
static func _p2m4_patch(w: Pd2World, hooks: AdvScripts.Hooks, file: int, destroy: int) -> void:
	if w.fault == "":
		AdvScripts.map_patch(w, hooks, file, 0, destroy, -1, [198, 199, 200, 201, 202, 203, 248, 249])


## 0x1233: a tank whose control rooms and valve are closed
static func _p2m4_closed(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	for t in [[0x2F, [0x79, 0x7B], 0x87], [0x30, [0x7D], 0x89], [0x31, [0x7F, 0x81, 0x83, 0x85], 0x8B]]:
		if t[1].all(func(a: int) -> bool: return low(w, a) == 1) and low(w, t[2]) == 10:
			_p2m4_patch(w, hooks, t[0], 0)
	hooks.view()


## 0x13DC (0x20-0x24: sites 8-12): blown up, it smokes: a hex in three of its list, one in two of the
## intakes' second
static func _p2m4_smoke(w: Pd2World, rng: Pd2Random, s: int, hooks: AdvScripts.Hooks) -> void:
	if low(w, 0x1F + 2 * s) != 2:
		return
	for f in [[s + 0x1E, 3]] if s < 0x23 else [[2 * s - 5, 3], [2 * s - 4, 2]]:
		if f[0] >= w.map_chg.size():
			w.fault = "MAP_CHG.PCK entry %X: the program exits" % f[0]
			return
		var d: PackedByteArray = w.map_chg[f[0]]
		hooks.map_file(f[0])
		for j in d.size() >> 1:
			var x := Pd2World.s8(d[2 * j])
			var y := Pd2World.s8(d[2 * j + 1])
			if rng.r16(100) % int(f[1]) == 0 and w.on_map(x, y):
				w.F[x + MAP * y] |= 1
	hooks.view()


static func p2m4_menu(w: Pd2World, u: int) -> Variant:
	return [1, 0 if AdvPart1._p1m3_carrier(w, u, false)[0] >= 0 else 1, null]


## the site (1-12) the unit stands on (13: none)
static func _p2m4_site(w: Pd2World, u: int) -> int:
	var at := AdvPart1.pos(w, u)
	for i in 12:
		if xy(w, P2M4_SITES, i) == at:
			return i + 1
	return 13


## 0x3B: on board, or the control room's valves closed (30 AP), or a valve turned (20 AP a tenth)
static func p2m4_command(w: Pd2World, _rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var got := AdvPart1._p1m3_carrier(w, u, true, hooks, [0xC9, 0xC7])
	if got[0] >= 0:
		return AdvPart1._p1m3_board(w, u, got[1], hooks, [0xC8, 0xCA], false)
	if got[0] == -2:
		return 0
	var s := _p2m4_site(w, u)
	var a := 0x4F + 2 * (s + 20)
	if s >= 11:
		hooks.line2(0xCC)
		return 0
	var room := s < 8
	var cost := 30 if room else 20
	if w.sb(u, 0xE) < cost:
		hooks.line(0xAF if room else 0xB4)
		return 0
	var n := low(w, a)
	if not room and n == 10:
		hooks.line2(0xB3)
		return 0
	if hooks.agree(0xAB if room else 0xB0, [] if room else [["num", 10 * n]], 5):
		hooks.line2(0xAE if room else 0xB2)
		return 0
	w.setb(u, 0xE, w.ub(u, 0xE) - cost & 0xFF)
	if room:
		if n:
			hooks.line2(0xAD)
			return 0
		hooks.line2(0xAC)
	else:
		hooks.message(0xB1, [["num", 10 * n + 10]])
	set_low(w, a, n + 1)
	_p2m4_closed(w, hooks)
	return 0


## the first of groups 0, 2, 4 with someone alive (landed: and on the area map): [group, face], or []
static func _p2m4_face(w: Pd2World, rng: Pd2Random, landed := false) -> Array:
	for g in [0, 2, 4]:
		if not (landed and AdvPart1.G(w, g, 0x16) == 0xFF) and Flight.group_alive(w, g):
			return [g, AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g))]
	return []


## 0x12D9: the enemy falls back this way
static func _p2m4_retreat(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := _p2m4_face(w, rng)
	if s.is_empty():
		return
	var sign := [["sign", s[0] / 2]]
	hooks.talk(0x15, 0x1A, 0)
	hooks.talk(0x10, 0x1A, 1)
	hooks.text(0xB5, 0x1A, sign)
	hooks.talk(s[1], 0xB)
	hooks.text(0xB6, 0xB, sign)
	hooks.text(0xB7, 0x1A)
	hooks.text(0xB8, 0xB)
	hooks.wait()


static func _p2m4_troops_there(w: Pd2World) -> bool:
	return P2M4_TROOPS.all(func(t: Array) -> bool:
		return AdvPart1.G(w, t[0], 0x16) == t[1] and AdvPart1.G(w, t[0], 0x17) == t[2])


static func _p2m4_dies(w: Pd2World, k: int) -> void:
	w.setb(k, 0, w.ub(k, 0) | 1)
	w.setb(k, 0xD, 0)


## 0xC8B: 75 crews in 100 lost at 0x82, else 20: a destroyed carrier's and (M27: its own, once for each)
## those on board; the machines that died on board; at 0x82 (hurt: at both, 2-5's) who is left there, half of them destroyed
static func _p2m4_crews(w: Pd2World, rng: Pd2Random, code: int, hurt := false) -> void:
	var many := 0x4B if code == 0x82 else 0x14
	for i in 254:
		var f := w.ub(i, 0)
		if w.sb(i, 0x36) >= 3 or not f & 4:
			continue
		if w.ub(i, 0xC) in [7, 12]:
			if f & 1 and rng.r16(100) < many:
				lost(w, i)
			for d in 254:
				if w.ub(d, 0x33) != i or w.ub(d, 0x34) != i or w.sb(d, 0x36) >= 3 or not w.ub(d, 0) & 4:
					continue
				if not f & 1:
					if not w.ub(d, 0xD):
						_p2m4_dies(w, d)
					continue
				_p2m4_dies(w, d)
				if rng.r16(100) < many:
					lost(w, d if w.fix_bugs else i)
					w.setb(d, 0x33, 0xFF)
					w.setb(d, 0x34, 0xFF)
		elif w.ub(i, 0x36) or not f & 8:
			continue
		elif not f & 1:
			if w.ub(i, 9) == 0xFF or not hurt and code != 0x82 or rng.r16(100) >= many:
				continue
			lost(w, i)
			if rng.r16(100) % 2 == 1:
				w.setb(i, 0, w.ub(i, 0) | 2)
			else:
				_p2m4_dies(w, i)
		elif (w.ub(i, 0x33) != w.ub(i, 0x34) or w.ub(i, 0x34) == 0xFF) and rng.r16(100) < many:
			lost(w, i)


static func _p2m4_away(w: Pd2World) -> bool:
	for k in 254:
		var c := w.ub(k, 0x34)
		if not w.ub(k, 0x36) and w.ub(k, 0) & 0xC == 0xC and w.ub(k, 9) == 0xFF and c != 0xFF \
				and w.ub(k, 0x33) == c and not w.ub(c, 0) & 1:
			return true
	return false


## 0x106E: every valve closed, and somebody away on board or the state troops there: 0x83, the score
## told (5 points off a site blown up, up to 20 for the time from turn 24 on); else 0x82
static func _p2m4_end(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	var closed := range(21, 31).all(func(s: int) -> bool: return low(w, 0x4F + 2 * s) == (1 if s < 28 else 10))
	var code := 0x82
	if closed and (_p2m4_away(w) or low(w, 0x73) == 1):
		var off_ := 0
		if not _p2m4_troops_there(w) and w.mission_turn >= 0x18:
			off_ = 0x14 if w.mission_turn >= 0x21 else 2 * (w.mission_turn - 0x17)
		for s in range(1, 13):
			if low(w, 0x4F + 2 * s) == 2:
				off_ += 5
		hooks.message(0xCB, [["num", 100 - off_]])
		code = 0x83
	w.set_ds8(A + 0xF2, code)
	_p2m4_crews(w, rng, code)
	return 0


## the state troops at the plant: the talk (the special unit's too with 17 of units 230-247 beaten), the end
static func _p2m4_troops(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	var s := _p2m4_face(w, rng, true)
	if not s.is_empty():
		var sign := [["sign", s[0] / 2]]
		hooks.talk(0x11, 0x1A, 0)
		hooks.talk(0x10, 0x1A, 1)
		hooks.text(0xB9, 0x1A, sign)
		hooks.talk(s[1], 0xB)
		hooks.text(0xBA, 0xB, sign)
		var beaten := range(0xE6, 0xF8).filter(func(k: int) -> bool: return not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0)
		for m in range(0xBB, 0xC7 if beaten.size() >= 17 else 0xBF):
			hooks.text(m, 0x1A if m & 1 else 0xB)
		hooks.wait()
	set_low(w, 0x73, low(w, 0x73) + 1)
	return _p2m4_end(w, rng, hooks)


## (null: the turn goes on)
static func _p2m4_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> Variant:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	var x := Pd2World.s16(w.ds16(A + 0x95))
	var y := Pd2World.s16(w.ds16(A + 0x97))
	if w.start_time + w.mission_turn & 0xFFFF > 0x12 and not w.ds8(A + 0x72) & 0x40:
		for g in range(0x25, 0x2B):
			Ai.group_retarget(w, g, x, y, true)
		flip(w, 0x72)
	if not low(w, 0x8D):
		# (M26: the sites' own nibbles are counted, not the valves': never seven)
		var first := 0x77 if w.fix_bugs else 0x4F
		var told := range(1, 11).filter(func(s: int) -> bool: return low(w, first + 2 * s) == (1 if s < 8 else 10)).size() > 6
		if told or range(0x1B, 0x25).any(func(g: int) -> bool:
				return Pd2World.s8(AdvPart1.G(w, g, 0x16)) == x and Pd2World.s8(AdvPart1.G(w, g, 0x17)) == y):
			_p2m4_retreat(w, rng, hooks)
			if told:
				for g in range(0x1B, 0x25):
					AdvPart1.setG(w, g, 0x1C, 1)
			set_low(w, 0x8D, 1)
	if _p2m4_troops_there(w):
		if AdvScripts.players_on_map(w):
			return _p2m4_troops(w, rng, hooks)
		w.set_ds8(A + 0xF2, 0x82)
		_p2m4_crews(w, rng, 0x82)
		return 0
	for s in range(0x20, 0x25):
		_p2m4_smoke(w, rng, s, hooks)
	if w.fault == "":
		AdvScripts._flight_turn(w, rng, hooks)
	return null


## stage 1: the helicopter groups whose time has come: leave now?
static func _p2m4_flights(w: Pd2World, hooks: AdvScripts.Hooks, mes := [0xD0, 0xCF]) -> void:
	for g in 23:
		var due := AdvPart1.G(w, g, 0x20)
		if AdvPart1.G(w, g, 0x21) & 0xF0 != 0x60 or AdvPart1.G(w, g, 2) & 0xF0 != 0xA0 or not due in [1, 2] \
				or not Flight.group_alive(w, g):
			continue
		if due == 2:
			for i in 16:
				var k := AdvPart1.G(w, g, 6 + i)
				if k != 0xFF and not w.ub(k, 0) & 1:
					hooks.scroll(w.sb(k, 9), w.sb(k, 0xA))
					break
		if hooks.agree(mes[0] if due == 1 else mes[1], [["call", AdvPart1.G(w, g, 1)]], 1):
			AdvPart1.setG(w, g, 0x20, 2)
			continue
		AdvPart1.setG(w, g, 0x20, 0)
		AdvPart1.setG(w, g, 2, AdvPart1.G(w, g, 2) & 0xF | 0x60)


static func p2m4_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if stage == 0:
		var r: Variant = _p2m4_stage0(w, rng, hooks)
		if r != null:
			return r
	elif stage == 1:
		_p2m4_flights(w, hooks)
	if w.fault != "":
		return 0
	if w.ds8(A + 0x4E) & 1:
		if AdvScripts.players_on_map(w) == 0:
			return _p2m4_end(w, rng, hooks)
		return 0
	AdvScripts.group_scan_pc98(w)
	AdvScripts._speech_window(w, rng, hooks, 4)
	var n := rng.r16(6)
	while n:                                      # (slot 20 is no site's: kept)
		var s := rng.r16(11) + 20
		if not low(w, 0x4F + 2 * s):
			set_low(w, 0x4F + 2 * s, 1 if s < 28 else 10)
			n -= 1
	AdvPart1._orb(w, 0x4E, 1)
	return 0


## 0x9E1: 75 crews in 100 lost of everyone else than the player's on duty (M24)
static func p2m4_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	for k in 254:
		if (not w.ub(k, 0x36) and w.ub(k, 0) & 0xC == 0xC) != w.fix_bugs \
				or (w.ub(k, 0xD) or not w.ub(k, 0) & 1) and w.ub(k, 9) == 0xFF:
			continue
		if rng.r16(100) < 0x4B:
			lost(w, k)
	return 0


## 0xA51: a charge on the site under the unit
static func p2m4_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> int:
	var s := _p2m4_site(w, u)
	if s == 13:
		return -1
	var kind := 0 if s < 8 else 2 if s < 11 else 4
	if AdvScripts.bomb_on(w, s):
		hooks.message(0xA3 + kind)
		return -2
	hooks.message(0xA2 + kind)
	if hooks.agree(0xA8, [], 4):
		hooks.line2(0xA9)
		return -2
	hooks.line2(0xAA)
	return s


static func p2m4_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for s in range(1, 13):
		if low(w, 0x4F + 2 * s) == 2:
			_p2m4_patch(w, hooks, s + (0x24 if s < 11 else 0x27), 0)
	_p2m4_closed(w, hooks)
	return 0


## 0xBC6: the site blown up; a valve turned full; valves and intakes smoke
static func p2m4_blast(w: Pd2World, rng: Pd2Random, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if s < 1 or s > 12:                           # (its own charges are 1-12)
		return 0
	set_low(w, 0x4F + 2 * s, 2)
	_p2m4_patch(w, hooks, s + (0x24 if s < 11 else 0x27), 1)
	if s >= 8:
		if s < 11:
			set_low(w, 0x77 + 2 * s, 10)
		_p2m4_smoke(w, rng, s + 0x18, hooks)
	_p2m4_closed(w, hooks)
	return 0


# --- mission 5 (TACTICS2 ovseg 27; rules.p2m5_*) --------------------------------------
## Four trailers (units 48-51) drive between two bridges: inspect them, blow the bridges up, destroy the X4+
## machines (184-191) they let out. The DS block: tools/rules.py.

const P2M5_SITES := 0x97CA
const P2M5_HOURS := {0xB7: 23, 0xB9: 24, 0xBD: 25, 0xBF: 26}     # hour: the group sent to the drop point


static func _p2m5_dead(w: Pd2World, k: int) -> bool:
	return not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0


static func _p2m5_there(w: Pd2World, k: int) -> bool:
	return not _p2m5_dead(w, k) and w.ub(k, 9) != 0xFF


static func _p2m5_bit(w: Pd2World, a: int) -> bool:
	return w.ds8(A + a) & 0x40 != 0


## the trailers inspected
static func p2m5_seen(w: Pd2World) -> int:
	return [0x84, 0x86, 0x88, 0x8A].filter(func(a: int) -> bool: return _p2m5_bit(w, a)).size()


## bridge b (0, 1) blown up
static func _p2m5_gone(w: Pd2World, b: int) -> bool:
	return low(w, 0x57 if b else 0x51) == 2


static func _p2m5_send(w: Pd2World, g: int, now := true) -> void:
	Ai.group_retarget(w, g, Pd2World.s16(w.ds16(A + 0x95)), Pd2World.s16(w.ds16(A + 0x97)), true)
	if now:
		AdvPart1.setG(w, g, 0x1C, 1)


## the enemy knows: groups 31-36 and 42-45 (some: those with members) to the drop point
static func _p2m5_alarm(w: Pd2World, some := false) -> void:
	w.set_ds8(A + 0xF1, 1)
	for g in range(0x1F, 0x25) + range(0x2A, 0x2E):
		if not some or AdvPart1.G(w, g, 5):
			_p2m5_send(w, g)
	flip(w, 0x78)


## the trailers not come yet stay away
static func _p2m5_unborn(w: Pd2World) -> void:
	for k in range(0x30, 0x34):
		if not w.ub(k, 0) & 8:
			Action.take_off_map_pc98(w, k)


## the trailers not come yet leave the groups that list them; all (0x96E): on duty too, but group 0's list is
## searched 64 times and no other (M28)
static func _p2m5_leave_groups(w: Pd2World, all: bool) -> void:
	for k in range(0x30, 0x34):
		for n in 64:
			var g: int = 0 if all and not w.fix_bugs else n
			for m in 16:
				if AdvPart1.G(w, g, 6 + m) == k and (all or not w.ub(k, 0) & 8):
					Action.group_drop_pc98(w, g, k)


static func _p2m5_command(hooks: AdvScripts.Hooks) -> void:
	hooks.talk(0x10, 0x2A, 0)
	hooks.talk(2, 0x2A, 1)


static func _p2m5_face(w: Pd2World, rng: Pd2Random, g := 0) -> int:
	return AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g))


## 0x215F (0xAC: the bridge heard), 0x1287 (0xB1: seen): the trailers turn back, the squad is called off
static func _p2m5_failed(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, mes: int) -> void:
	var sign := [["sign", 0]]
	_p2m5_command(hooks)
	hooks.text(0xAA, 0x2A, sign)
	hooks.talk(_p2m5_face(w, rng), 0xB)
	hooks.text(0xAB, 0xB, sign)
	hooks.text(mes, 0x2A)
	hooks.text(mes + 1, 0xB)
	hooks.talk(7, 0x2A, 0)
	hooks.text(mes + 2, 0x2A)
	hooks.text(0xAF, 0xB)
	hooks.talk(0x10, 0x2A, 0)
	hooks.text(0xB0, 0x2A)
	hooks.wait()


## the X4+ told to headquarters by group g: destroy them all
static func _p2m5_x4(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, g: int, mes: int) -> void:
	var sign := [["sign", g / 2]]
	hooks.talk(_p2m5_face(w, rng, g), 0xB)
	hooks.text(0xBD, 0xB, sign)
	_p2m5_command(hooks)
	hooks.text(0xBE, 0x2A)
	hooks.text(mes, 0xB)
	hooks.text(0xC0, 0x2A, sign)
	hooks.text(0xC1, 0xB)
	hooks.wait()


static func p2m5_menu(w: Pd2World, u: int) -> Variant:
	return [1, 0 if AdvPart1._p1m3_carrier(w, u, false)[0] >= 0 else 1, null]


## 0x38: on board, or the trailers beside the unit inspected, 20 AP each
static func p2m5_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var got := AdvPart1._p1m3_carrier(w, u, true, hooks, [0xC4, 0xC2])
	if got[0] >= 0:
		return AdvPart1._p1m3_board(w, u, got[1], hooks, [0xC3, 0xC5], false)
	if got[0] == -2:
		return 0
	if w.sb(u, 0xE) < 20:
		hooks.line(0xBB)
		return 0
	var p := AdvPart1.pos(w, u)
	var n := 0
	for d in 6:
		var q: Vector2i = p + Move.NEIGHBOURS[p.y & 1][d]
		var k := AdvScripts.occ(w, q.x, q.y)
		if k >= 0x30 and k <= 0x33:
			MissionScripts.set_target_mark(w, q.x, q.y)
			n += 1
	if not n:
		hooks.line(0xBA)
		return 0
	hooks.scroll(p.x, p.y)
	while n and w.sb(u, 0xE) >= 20 and w.fault == "":
		var c := AdvPart1._p1m3_click(w, hooks)
		if c[0] == -2:
			break
		if not MissionScripts.target_mark_at(w, c[1], c[2]):
			continue
		if _p2m5_bit(w, 0x24 + 2 * c[0]):
			hooks.message(0xB9)
		else:
			if hooks.agree(0xB6, [], 1):
				hooks.message(0xB8)
				continue
			if not w.ds8(A + 0x80) & 0xC0:
				hooks.message(0xD8)
				var g := AdvScripts.first_alive(w)
				if g != -1:
					_p2m5_x4(w, rng, hooks, g, 0xD9)
					hooks.refresh()
				flip(w, 0x80)
				_p2m5_unborn(w)
				_p2m5_alarm(w, true)
				AdvPart1._orb(w, 0x78, 0x40)
			w.setb(u, 0xE, w.ub(u, 0xE) - 20 & 0xFF)
			AdvPart1._orb(w, 0x24 + 2 * AdvScripts.occ(w, c[1], c[2]), 0x40)     # (one not come yet has left: -1, kept)
			hooks.message(0xB7, [["num", p2m5_seen(w)]])
		w.F[c[1] + MAP * c[2]] &= 0xFD
		hooks.view()
		n -= 1
	MissionScripts.clear_target_marks(w)
	hooks.view()
	return 0


## 0x26D9: once the enemy knows, each trailer in play lets two X4+ out (on the first free hexes at it or beside
## it), their group (38-41) on its way
static func _p2m5_release(w: Pd2World) -> void:
	if not _p2m5_bit(w, 0x78) or w.ds8(A + 0x80) & 0x80:
		return
	AdvPart1._orb(w, 0x80, 0x80)
	for t in 4:
		if not _p2m5_there(w, 0x30 + t) or not w.ub(0x30 + t, 0) & 8:
			continue
		for k in [0xB8 + 2 * t, 0xB9 + 2 * t]:
			if _p2m5_dead(w, k) or w.ub(k, 0) & 8:
				continue
			for h in AdvPart1._p1m3_around(AdvPart1.pos(w, 0x30 + t), 1):
				if AdvScripts.occ(w, h.x, h.y) == -1:
					AdvPart1.put(w, k, h.x, h.y)
					w.setb(k, 0, w.ub(k, 0) | 8)
					w.O[h.x + MAP * h.y] = k + 1 & 0xFF
					break
		AdvPart1.setG(w, 0x26 + t, 2, AdvPart1.G(w, 0x26 + t, 2) & 0xF | 0xA0)


## a trailer in play: +0x76 bit 6
static func _p2m5_come(w: Pd2World) -> void:
	if range(0x30, 0x34).any(func(k: int) -> bool: return w.ub(k, 0) & 8 != 0 and _p2m5_there(w, k)):
		AdvPart1._orb(w, 0x76, 0x40)


static func _p2m5_turned(w: Pd2World, k: int, order: int) -> void:
	w.setb(k, 4, w.ub(k, 4) & 0xF0 | order)
	w.setb(k, 7, 0)
	w.setb(k, 8, 0)


static func _p2m5_east(w: Pd2World, k: int) -> bool:
	var p := AdvPart1.pos(w, k)
	return w.ub(k, 0) & 8 != 0 and p.x - int(p.y % 2 == 0) == 0x45


## a unit off the map's edge: trailers (0) destroyed, X4+ (1) and others (2) taken off
static func _p2m5_exit(w: Pd2World, hooks: AdvScripts.Hooks, k: int, kind: int) -> void:
	var p := AdvPart1.pos(w, k)
	if kind == 0:
		Action.destroy_pc98(w, k)
	else:
		Action.take_off_map_pc98(w, k)
	hooks.redraw_hex(p.x, p.y)
	if kind == 0:
		hooks.line2(0xBC)
	elif kind == 1 and _p2m5_bit(w, 0x80):
		hooks.line2(0xD7)


## (null: the turn goes on)
static func _p2m5_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> Variant:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	_p2m5_come(w)
	for b in 2:
		var sites := range(3 * b, 3 * b + 3)
		if sites.filter(func(s: int) -> bool: return low(w, 0x51 + 2 * s) == 1).size() < 2:
			continue
		if b:
			hooks.scroll(9, 0x3B)
		else:
			hooks.scroll(0x3B, 0x13)
		if hooks.agree(0xA9, [], 6):
			continue
		for s in sites:
			var p := xy(w, P2M5_SITES, s)
			hooks.refresh()
			AdvScripts.explosion(w, hooks, p.x, p.y)
			set_low(w, 0x51 + 2 * s, 2)
		p2m2_patch(w, hooks, 0x3C + b, 1)
		if not _p2m5_bit(w, 0x76):
			_p2m5_failed(w, rng, hooks, 0xAC)
			w.set_ds8(A + 0xF2, 0x82)
			return 0
		if not _p2m5_bit(w, 0x78):
			_p2m5_leave_groups(w, false)
			_p2m5_alarm(w)
		if not _p2m5_gone(w, 1 - b):
			for k in range(0x30, 0x34):
				if _p2m5_there(w, k):
					_p2m5_turned(w, k, 1 - b)
	if range(15).any(func(i: int) -> bool: return w.bombs[4 * i] != 0xFF and w.bombs[4 * i + 2] == 1):
		if not _p2m5_bit(w, 0x76):
			_p2m5_failed(w, rng, hooks, 0xAC)
			w.set_ds8(A + 0xF2, 0x82)
			return 0
		if not _p2m5_bit(w, 0x78):
			_p2m5_leave_groups(w, true)
			w.set_ds8(A + 0xF1, 1)
			for g in range(0x1F, 0x25) if w.fix_bugs else range(0x24, 0x2A):     # (M29: six from the wrong one on)
				_p2m5_send(w, g, false)
			flip(w, 0x78)
			if not (_p2m5_gone(w, 0) and _p2m5_gone(w, 1)):
				for k in range(0x30, 0x34):
					_p2m5_turned(w, k, int(w.sb(k, 9) <= 0x23))
	if (p2m5_seen(w) or _p2m5_gone(w, 0) and _p2m5_gone(w, 1)) and not _p2m5_bit(w, 0x7C):
		AdvPart1._orb(w, 0x78, 0x40)
		flip(w, 0x7C)
		_p2m5_release(w)
		for k in range(0x30, 0x34):
			if _p2m5_dead(w, k) or not w.ub(k, 0) & 8:
				continue
			var p := AdvPart1.pos(w, k)
			hooks.scroll(p.x, p.y)
			hooks.refresh()
			AdvScripts.explosion(w, hooks, p.x, p.y)
			Action.take_off_map_pc98(w, k)
			hooks.message(0xB4)
	for k in range(0x30, 0x34):
		if _p2m5_east(w, k):
			_p2m5_exit(w, hooks, k, 0)
	for k in range(0xB8, 0xC0):
		if _p2m5_east(w, k):
			_p2m5_exit(w, hooks, k, 1)
	var back := _p2m5_gone(w, 0) or _p2m5_gone(w, 1) or _p2m5_bit(w, 0x78)
	for k in range(0x30, 0x34):
		if back and w.ub(k, 9) == 1 and w.ub(k, 0) & 8:
			_p2m5_exit(w, hooks, k, 0)
	for k in range(0xB8, 0xC0):
		if w.ub(k, 9) == 1:
			_p2m5_exit(w, hooks, k, 1)
	if w.start_time + w.mission_turn & 0xFFFF == 0xD9:
		_p2m5_send(w, 0x25, false)
	for k in range(0x28, 0x30):
		if _p2m5_east(w, k) or w.ub(k, 9) == 1 and w.ub(k, 0) & 8:
			_p2m5_exit(w, hooks, k, 2)
	hooks.message(0xDA, [["num", p2m5_seen(w)]])
	if w.fault == "":
		AdvScripts._flight_turn(w, rng, hooks)
	return null


## the squad seen: an enemy among units 0-63 hurt, or a unit of the player's groups with +0 bits 3 and 4
static func _p2m5_known(w: Pd2World) -> bool:
	for k in 64:
		if w.sb(k, 0x36) >= 3 and w.ub(k, 0) & 0xC == 0xC and (w.ub(k, 0xD) != 100 or w.ub(k, 0) & 1):
			return true
	for g in 23:
		for i in 16:
			var k := AdvPart1.G(w, g, 6 + i)
			if k != 0xFF and w.ub(k, 0) & 0x18 == 0x18:
				return true
	return false


static func _p2m5_stage1(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> Variant:
	_p2m5_come(w)
	_p2m4_flights(w, hooks, [0xD2, 0xD1])
	if not _p2m5_bit(w, 0x78) and _p2m5_known(w):
		if not _p2m5_bit(w, 0x76):
			_p2m5_failed(w, rng, hooks, 0xB1)
			var squad := range(16).map(func(i: int) -> int: return AdvPart1.G(w, 0, 6 + i))
			for i in 16:                              # (M30: the list moves up under it: every other one)
				var k: int = squad[i] if w.fix_bugs else AdvPart1.G(w, 0, 6 + i)
				if k != 0xFF:
					Action.destroy_pc98(w, k)
			w.set_ds8(A + 0xF2, 0x82)
			return 0
		_p2m5_unborn(w)
		_p2m5_alarm(w)
	if not _p2m5_bit(w, 0x80) and range(0xB8, 0xC0).any(func(k: int) -> bool:
			return w.ub(k, 0xD) != 100 or w.ub(k, 0) & 0x11 != 0):
		_p2m5_x4(w, rng, hooks, 0, 0xBF)
		flip(w, 0x80)
	_p2m5_release(w)
	var hour := w.start_time + w.mission_turn & 0xFFFF
	if hour in P2M5_HOURS:
		_p2m5_send(w, P2M5_HOURS[hour])
	return null


## 0x1670: launched from the submarine, group 0 on its way down at the drop point
static func _p2m5_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	AdvScripts.group_scan_pc98(w)
	hooks.map_box(0x11C, 0x162, 0x123, 0x169)
	_p2m5_command(hooks)
	hooks.text(0xC8, 0x2A)
	hooks.talk(7, 0x2A, 0)
	hooks.text(0xC9, 0x2A)
	hooks.talk(0x10, 0x2A, 0)
	hooks.text(0xCA, 0x2A, [["sign", 0]])
	hooks.wait(2)
	hooks.talk(_p2m5_face(w, rng), 0x1B, 0)
	hooks.talk(0xC, 0x1B, 1)
	hooks.text(0xCB, 0x1B)
	hooks.wait()
	_p2m5_command(hooks)
	hooks.text(0xCC, 0x2A)
	hooks.talk(7, 0x2A, 0)
	hooks.text(0xCD, 0x2A)
	hooks.talk(0x10, 0x2A, 0)
	hooks.text(0xCE, 0x2A)
	hooks.text(0xCF, 0x2A)
	hooks.map_route(0x11C, 0x162, 0x8D, 0xD3)
	hooks.wait()
	hooks.talk(_p2m5_face(w, rng), 0x2A, 0)
	hooks.talk(4, 0x2A, 1)
	hooks.text(0xD0, 0x2A)
	hooks.wait()
	AdvPart1.setG(w, 0, 2, AdvPart1.G(w, 0, 2) & 0xF | 0x20)
	for i in 3:
		AdvPart1.setG(w, 0, 0x16 + 2 * i, w.ds8(A + 0x95))
		AdvPart1.setG(w, 0, 0x17 + 2 * i, w.ds8(A + 0x97))
	AdvPart1._orb(w, 0x4E, 1)


## 0x1ED4: a trailer inspected and somebody away on board: 0x83 and the score told: 10 a trailer, 5 an X4+
## destroyed (its trailer gone: not let out too), 20 less half of what is missing to 40 of units 68-161 left (kept)
static func _p2m5_grade(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	var away := range(254).any(func(k: int) -> bool:
		var c := w.ub(k, 0x34)
		return w.sb(k, 0x36) < 3 and w.ub(k, 0) & 0xC == 0xC and w.ub(k, 9) == 0xFF and c != 0xFF \
				and w.ub(k, 0x33) == c and not w.ub(c, 0) & 1)
	var n := p2m5_seen(w)
	var code := 0x82
	if n and away:
		var score := 10 * n + 20
		for i in 8:
			if _p2m5_dead(w, 0xB8 + i) or _p2m5_dead(w, 0x30 + i / 2) and not w.ub(0xB8 + i, 0) & 8:
				score += 5
		var left := 0x5D
		for k in range(0x44, 0xA2):
			if w.ub(k, 0) & 8 and not _p2m5_there(w, k):
				left -= 1
		if left < 0x28:
			score -= (0x28 - left) / 2
		hooks.message(0xC6, [["num", score]])
		code = 0x83
	w.set_ds8(A + 0xF2, code)
	return code


static func p2m5_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	var r: Variant = null
	if stage == 0:
		r = _p2m5_stage0(w, rng, hooks)
	elif stage == 1:
		r = _p2m5_stage1(w, rng, hooks)
	if r != null:
		return r
	if w.fault != "":
		return 0
	if not w.ds8(A + 0x4E) & 1:
		_p2m5_start(w, rng, hooks)
	elif AdvScripts.players_on_map(w) == 0:
		return p2m5_over(w, rng, hooks)
	return 0


static func p2m5_over(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	_p2m4_crews(w, rng, _p2m5_grade(w, hooks), true)
	return 0


## 0x18E7: a charge on the bridge's site under the unit
static func p2m5_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> int:
	var at := AdvPart1.pos(w, u)
	for s in 6:
		if xy(w, P2M5_SITES, s) != at:
			continue
		var b := s / 3
		if low(w, 0x51 + 2 * s) or _p2m5_gone(w, b):
			return -1
		var n := range(3 * b, 3 * b + 3).filter(func(i: int) -> bool: return low(w, 0x51 + 2 * i) == 1).size()
		hooks.message(0xA2 + mini(n, 2))
		if hooks.agree(0xA5, [], 4) == 1:
			hooks.line2(0xA6)
			return -2
		set_low(w, 0x51 + 2 * s, 1)
		return s + 0x15
	return -1


static func p2m5_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for b in 2:
		if _p2m5_gone(w, b):
			p2m2_patch(w, hooks, 0x3C + b, 0)
	return 0


# --- mission 6 (TACTICS2 ovseg 28; rules.p2m6_*) --------------------------------------
## Fifteen buildings: search them for the way down, or wait for the last call. The DS block: tools/rules.py.

const P2M6_SITES := 0x981A
const P2M6_MINES := [[0x6E, "five"], [0x6F, "low"], [0x6F, "high"], [0x70, "five"], [0x71, "low"]]
const P2M6_SMOKE := [[0x71, "high"], [0x72, "five"], [0x73, "low"], [0x73, "high"], [0x75, "low"]]
const P2M6_HOURS := {0x90: [[0xB9, 0x1A], [0xBA, 0xB], [0xBB, 0x1A]], 0x96: [[0xBC, 0x1A], [0xBD, 0xB], [0xBE, 0x1A]],
		0x9C: [[0xBF, 0x1A], [0xC0, 0xB], [0xC1, 0x1A], [0xC2, 0xB]]}


## a counter in five bits (1-5) or in a nibble of the block's byte; add: one more
static func _p2m6_count(w: Pd2World, at: Array, add := false) -> int:
	var f := w.ds8(A + at[0])
	var n := f >> 1 & 0x1F if at[1] == "five" else f & 0xF if at[1] == "low" else f >> 4
	if add:
		n += 1
		w.set_ds8(A + at[0], f & 0xC1 | (n & 0x1F) << 1 if at[1] == "five" else f & 0xF0 | n & 0xF if at[1] == "low"
				else f & 0xF | (n & 0xF) << 4)
	return n


static func _p2m6_there(w: Pd2World, k: int) -> bool:
	return w.ub(k, 0xD) != 0 and w.ub(k, 9) != 0xFF and w.ub(k, 0) & 0xD == 0xC


## 0x17A7 (its explosions switched off at the start: kept): units 240-247 stay
static func _p2m6_patch(w: Pd2World, hooks: AdvScripts.Hooks, s: int, destroy: int) -> void:
	if w.fault == "":
		AdvScripts.map_patch(w, hooks, 0x44 + s, 0, destroy, -1, range(0xF0, 0xF8))


## the building (1-15) under the unit, else 16
static func _p2m6_site(w: Pd2World, u: int) -> int:
	var at := AdvPart1.pos(w, u)
	for i in 15:
		if xy(w, P2M6_SITES, i) == at:
			return i + 1
	return 16


## 0x193E: 0x83 with somebody gone down (0x177B: but at 0x82 group 42's members are destroyed), else 0x82
static func _p2m6_end(w: Pd2World) -> int:
	var code := 0x83 if w.ds8(A + 0x74) & 0x80 else 0x82
	w.set_ds8(A + 0xF2, code)
	if code != 0x82:
		for i in 16:
			var k := AdvPart1.G(w, 42, 6 + i)
			if k != 0xFF:
				Action.destroy_pc98(w, k)
	return 0


## 0x1BC6 before a call from headquarters: nobody of the player's left on the map ends the battle
static func _p2m6_over(w: Pd2World) -> bool:
	if AdvScripts.players_on_map(w) == 0:
		_p2m6_end(w)
	return w.ds8(A + 0xF2) != 0


## 0x19B4: the way down told to headquarters
static func _p2m6_report(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var g := AdvScripts.first_alive(w)
	if g != -1:
		var sign := [["sign", g / 2]]
		hooks.talk(AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g)), 0xA)
		hooks.text(0xB1, 0xA, sign)
		hooks.talk(0x15, 0x1B, 0)
		hooks.talk(0x10, 0x1B, 1)
		hooks.text(0xB2, 0x1B)
		hooks.text(0xB3, 0xA)
		hooks.text(0xB4, 0x1B)
		hooks.talk(0x1B, 0x1B, 0)
		hooks.text(0xB5, 0x1B, sign)
		hooks.text(0xB6, 0xA)
		hooks.wait()
	flip(w, 0x74)


## 0xA: "search, 20 AP" always
static func p2m6_menu(_w: Pd2World, _u: int) -> Variant:
	return [1, 0, null]


## 0x18: the building under the unit searched, 20 AP; from the five with a lift the unit may go down (1)
static func p2m6_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	if w.sb(u, 0xE) <= 0x13:
		hooks.line(0xB0)
		return 0
	var i := _p2m6_site(w, u) - 1
	if i < 15 and low(w, 0x51 + 2 * i) == 2:
		hooks.message(0xC3)
		i += 15                              # (the first building's: "nothing in particular" after it, kept)
	if i < 5:
		hooks.message(0xF6 + i)
		var down := hooks.agree(0xAB, [], 7) == 0
		if down:
			hooks.message(0xAC)
			var p := AdvPart1.pos(w, u)
			Action.take_off_map_pc98(w, u)
			hooks.redraw_hex(p.x, p.y)
			w.setb(u, 8, i)
			AdvPart1._orb(w, 0x74, 0x80)
		else:
			hooks.message(0xAD)
		if not w.ds8(A + 0x74) & 0x40:
			_p2m6_report(w, rng, hooks)
			hooks.refresh()
		if down:
			return 1
	elif i < 13:
		hooks.message([0xFB, 0xF6, 0xFC, 0xF6, 0xFC, 0xF8, 0xF9, 0xFD][i - 5])
		hooks.message(0xAE)
	elif i < 15:
		hooks.message(0xFE)
	elif i == 15:
		hooks.message(0xAF)
	w.setb(u, 0xE, w.ub(u, 0xE) - 20 & 0xFF)
	return 0


## headquarters calls group g
static func _p2m6_call(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, g: int) -> void:
	var sign := [["sign", g / 2]]
	hooks.talk(0x15, 0x1A, 0)
	hooks.talk(0x10, 0x1A, 1)
	hooks.text(0xB7, 0x1A, sign)
	hooks.talk(AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g)), 0xB)
	hooks.text(0xB8, 0xB, sign)


## 0x1AFA: unit k in play: the hexes of the list `file` smoke
static func _p2m6_smoke(w: Pd2World, k: int, file: int, hooks: AdvScripts.Hooks) -> void:
	if not _p2m6_there(w, k) or w.fault != "":
		return
	if file >= w.map_chg.size():
		w.fault = "MAP_CHG.PCK entry %X: the program exits" % file
		return
	var d: PackedByteArray = w.map_chg[file]
	hooks.map_file(file)
	for j in d.size() >> 1:
		var x := Pd2World.s8(d[2 * j])
		var y := Pd2World.s8(d[2 * j + 1])
		if w.on_map(x, y):
			w.F[x + MAP * y] |= 1
	hooks.view()


## (null: the turn goes on)
static func _p2m6_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> Variant:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	var hour := w.start_time + w.mission_turn & 0xFFFF
	if not w.ds8(A + 0x74) & 0x40 and hour == 0x8A:
		if _p2m6_over(w):
			return 0
		var g := AdvScripts.first_alive(w)
		if g != -1:
			var sign := [["sign", g / 2]]
			var face := AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g))
			hooks.talk(0x15, 0x1A, 0)
			hooks.talk(0x10, 0x1A, 1)
			hooks.text(0xA7, 0x1A, sign)
			hooks.talk(face, 0xB)
			hooks.text(0xA8, 0xB, sign)
			hooks.text(0xA9, 0x1A)
			hooks.text(0xAA, 0xB)
			hooks.wait()
		flip(w, 0x74)
	for i in 5:                              # the roused sectors' layers mine the hexes they stand on, four turns
		if not w.ds8(A + 0x76 + 2 * i) & 0x40 or _p2m6_count(w, P2M6_MINES[i]) >= 4:
			continue
		for m in 16:
			var k := AdvPart1.G(w, 23 + 5 * i, 6 + m)
			if k == 0xFF or not _p2m6_there(w, k):
				continue
			var p := AdvPart1.pos(w, k)
			if p.x + MAP * p.y < 0 or p.x + MAP * p.y >= w.F.size():
				w.fault = "a mine outside the layer"
				return 0
			w.F[p.x + MAP * p.y] |= 0x80
		_p2m6_count(w, P2M6_MINES[i], true)
	for i in 5:                              # their smoke layers, every third turn (the nibbles never reach 20: no end)
		if w.ds8(A + 0x76 + 2 * i) & 0x40 and _p2m6_count(w, P2M6_SMOKE[i]) < 0x14 and five(w, 0x8C) in [2, 5, 8, 11, 14]:
			for j in 3:
				_p2m6_smoke(w, 40 + 40 * i + j, 0x54 + 3 * i + j, hooks)
			_p2m6_count(w, P2M6_SMOKE[i], true)
	var h := AdvScripts.first_alive(w)
	if hour in P2M6_HOURS and h != -1:
		if _p2m6_over(w):
			return 0
		_p2m6_call(w, rng, hooks, h)
		for t in P2M6_HOURS[hour]:
			hooks.text(t[0], t[1])
		hooks.wait()
		if hour == 0x9C:
			w.set_ds8(A + 0xF2, 0x82)
			return 0
	if w.fault == "":
		AdvScripts._flight_turn(w, rng, hooks)
	return null


## the sectors roused: a unit of theirs hurt, or one of the player's seen (+0 bit 4); the clock; reserves sent
static func _p2m6_stage1(w: Pd2World) -> void:
	var seen := range(254).any(func(k: int) -> bool:
		return w.ub(k, 0x36) == 0 and w.ub(k, 9) != 0xFF and w.ub(k, 0) & 0x1D == 0x1C)
	for i in 5:
		if not w.ds8(A + 0x76 + 2 * i) & 0x40 and (seen or range(40 + 40 * i, 48 + 40 * i).any(
				func(k: int) -> bool: return w.ub(k, 0xD) != 100 and w.ub(k, 0) & 8 != 0)):
			flip(w, 0x76 + 2 * i)
	var t := five(w, 0x8C)
	t = 0 if t == 15 else t + 1 & 0x1F
	set_five(w, 0x8C, t)
	for i in 5:
		if w.ds8(A + 0x76 + 2 * i) & 0x40 and t % 3 == i % 3 and t <= 12 + i % 3:
			for g in range(24 + 5 * i, 27 + 5 * i):
				if not AdvPart1.G(w, g, 2) & 0x30:
					AdvPart1.setG(w, g, 0x1D, w.mission_turn & 0xFF)
					AdvPart1.setG(w, g, 0x1E, w.mission_turn >> 8 & 0xFF)
					break


static func p2m6_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if stage == 0:
		var r: Variant = _p2m6_stage0(w, rng, hooks)
		if r != null:
			return r
	elif stage == 1:
		_p2m6_stage1(w)
	if w.fault != "":
		return 0
	if not w.ds8(A + 0x4E) & 1:
		AdvScripts.group_scan_pc98(w)
		AdvScripts._speech_window(w, rng, hooks, 6)
		AdvPart1._orb(w, 0x4E, 1)
	elif AdvScripts.players_on_map(w) == 0:
		return _p2m6_end(w)
	return 0


static func p2m6_over(w: Pd2World, _rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	return 0


## 0x151B: a charge in the building under the unit
static func p2m6_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> int:
	var s := _p2m6_site(w, u)
	if s == 16 or low(w, 0x4F + 2 * s):
		return -1
	if AdvScripts.bomb_on(w, s):
		hooks.message(0xA3 if s <= 13 else 0x109)
		return -2
	hooks.message(0xA2 if s <= 13 else 0x108)
	if hooks.agree(0xA4, [], 4):
		hooks.line2(0xA5)
		return -2
	hooks.line2(0xA6)
	return s


static func p2m6_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for s in range(1, 16):
		if low(w, 0x4F + 2 * s) == 2:
			_p2m6_patch(w, hooks, s, 0)
	return 0


## 0x1670: the building blown up; the first five hold their sector's reserves not come yet; every sector roused
static func p2m6_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if s >= 1 and s <= 15:
		set_low(w, 0x4F + 2 * s, 2)
		_p2m6_patch(w, hooks, s, 1)
		for g in range(5 * s + 19, 5 * s + 22) if s < 6 else []:
			for m in 16:
				var k := AdvPart1.G(w, g, 6 + m)
				if k != 0xFF and not w.ub(k, 0) & 8:
					Action.group_drop_pc98(w, g, k)
	for a in range(0x76, 0x80, 2):
		AdvPart1._orb(w, a, 0x40)
	return 0


# --- mission 7 (TACTICS2 ovseg 29; rules.p2m7_*) --------------------------------------
## Underground, from 2-6's lifts: catch or kill two targets (units 252, 253) among eight switches, three bulkheads
## and the water. The DS block: tools/rules.py.

const P2M7_SITES := 0x9880
const P2M7_DEVICES := 0x98B0
const P2M7_LIFTS := 0x98CC
const P2M7_FOES := 0x9A0C
const P2M7_SWITCHES := {Vector2i(12, 63): [0x68, "five", 0x83], Vector2i(20, 25): [0x68, 6, 0x84],
		Vector2i(58, 61): [0x68, 7, 0x85], Vector2i(40, 6): [0x69, "low", 0x86], Vector2i(59, 52): [0x69, "high", 0x87],
		Vector2i(35, 6): [0x6A, "five", 0x88], Vector2i(23, 15): [0x6A, 6, 0x89], Vector2i(5, 13): [0x6A, 7, 0x8A]}
## a bulkhead: its two controls and the two hexes of its groove, its first site, its flag, the charge's and the water's
## bits, its patches (blown up; + 1 open, + 2 shut, + 4 shut with water), the water past it, open, blown up
const P2M7_DOORS := [
	{"at": [Vector2i(54, 49), Vector2i(54, 51)], "groove": [Vector2i(54, 50), Vector2i(55, 50)], "site": 7, "flag": 0x80,
		"charge": [0x72, 6], "wet": [0x74, 6], "patch": 0x6C, "water": 0x80, "water_open": 0x6F, "water_gone": 0x71},
	{"at": [Vector2i(54, 5), Vector2i(54, 7)], "groove": [Vector2i(54, 6), Vector2i(55, 6)], "site": 9, "flag": 0x82,
		"charge": [0x72, 7], "wet": [0x74, 7], "patch": 0x72, "water": 0x81, "water_open": 0x75, "water_gone": 0x77},
	{"at": [Vector2i(32, 16), Vector2i(32, 18)], "groove": [Vector2i(31, 17), Vector2i(32, 17)], "site": 11, "flag": 0x84,
		"charge": [0x73, "low"], "wet": [0x75, "low"], "patch": 0x78, "water": 0x82, "water_open": 0x7B, "water_gone": 0x7D}]
const P2M7_ROOMS := [Vector2i(8, 7), Vector2i(60, 13), Vector2i(8, 35), Vector2i(47, 41), Vector2i(63, 64)]
const P2M7_ROOM_PATCH := [0x63, 0x64, 0x67, 0x68, 0x6B]


## a counter in five bits or a nibble of the block's byte, or one bit; and it made 1
static func _p2m7_get(w: Pd2World, at: Array) -> int:
	return _p2m6_count(w, at) if at[1] is String else w.ds8(A + at[0]) >> at[1] & 1


static func _p2m7_set(w: Pd2World, at: Array) -> void:
	var f := w.ds8(A + at[0])
	if not at[1] is String:
		f |= 1 << int(at[1])
	elif at[1] == "five":
		f = f & 0xC1 | 2
	else:
		f = f & 0xF0 | 1 if at[1] == "low" else f & 0xF | 0x10
	w.set_ds8(A + at[0], f)


static func _p2m7_blown(w: Pd2World, s: int) -> bool:
	return low(w, 0x4F + 2 * s) == 2


static func _p2m7_shut(w: Pd2World, D: Dictionary) -> bool:
	return w.ds8(A + D.flag) & 0x40 != 0


static func _p2m7_open(w: Pd2World, D: Dictionary) -> void:
	w.set_ds8(A + D.flag, w.ds8(A + D.flag) & 0xBF)


## 0x323C (its explosions switched off at the start: kept)
static func _p2m7_patch(w: Pd2World, hooks: AdvScripts.Hooks, file: int, destroy := 0) -> void:
	if w.fault == "":
		AdvScripts.map_patch(w, hooks, file, 0, destroy, -1, [], false)


## 0x33D2
static func _p2m7_boom(w: Pd2World, hooks: AdvScripts.Hooks, at: Vector2i) -> void:
	hooks.refresh()
	AdvScripts.explosion(w, hooks, at.x, at.y)


static func _p2m7_bomb(w: Pd2World, s: int) -> int:
	for i in 15:
		if Pd2World.s8(w.bombs[4 * i + 3]) == s:
			return i
	return -1


## 0x368A: the first charge of site s taken out. With none the original goes on past the table, until some later
## byte is s, and clears the one three before it (P26: nothing)
static func _p2m7_defuse(w: Pd2World, s: int) -> void:
	var i := _p2m7_bomb(w, s)
	if i != -1:
		w.bombs[4 * i] = 0xFF
	elif not w.safe_hit("P26", "Part 2 mission 7: no charge on site %d to take out" % s):
		w.fault = "no charge on site %d: the search goes on past the table" % s


## a bulkhead's both sites blown up, its charges out
static func _p2m7_ruin(w: Pd2World, D: Dictionary) -> void:
	for s in [D.site, D.site + 1]:
		set_low(w, 0x4F + 2 * s, 2)
		_p2m7_defuse(w, s)


## 0x36AF
static func _p2m7_bomb_at(w: Pd2World, at: Vector2i) -> bool:
	for i in 15:
		if Vector2i(Pd2World.s8(w.bombs[4 * i]), Pd2World.s8(w.bombs[4 * i + 1])) == at:
			return true
	return false


## 0x36E7: the grooves with a charge in them (never taken back: kept)
static func _p2m7_grooves(w: Pd2World) -> void:
	for D in P2M7_DOORS:
		if (_p2m7_bomb_at(w, D.groove[0]) or _p2m7_bomb_at(w, D.groove[1])) and not _p2m7_blown(w, D.site):
			_p2m7_set(w, D.charge)


## the two lifts that stand in the water, blown up
static func _p2m7_wet(w: Pd2World, hooks: AdvScripts.Hooks, level: int) -> void:
	for l in [[2, 0x64], [4, 0x68]]:
		if _p2m7_blown(w, l[0]):
			_p2m7_patch(w, hooks, l[1] + level)


## 0x354F: the water at 1, and past every bulkhead open or gone
static func _p2m7_flood(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	set_five(w, 0x74, 1)
	_p2m7_patch(w, hooks, 0x7E)
	_p2m7_wet(w, hooks, 1)
	for D in P2M7_DOORS:
		var gone := _p2m7_blown(w, D.site)
		if gone or not _p2m7_shut(w, D):
			_p2m7_patch(w, hooks, D.water)
			_p2m7_patch(w, hooks, D.water_gone if gone else D.water_open)
			_p2m7_set(w, D.wet)


static func _p2m7_all_shut(w: Pd2World) -> bool:
	return P2M7_DOORS.all(func(D: Dictionary) -> bool: return _p2m7_shut(w, D))


## 0x3424: the water supply room gone: with the three bulkheads shut it rises, at 2 the units in it are lost
static func _p2m7_rise(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	if not _p2m7_all_shut(w):
		_p2m7_flood(w, hooks)
		return
	var n := five(w, 0x74) + 1 & 0x1F
	if n >= 2:
		hooks.message(0xD4)
		n = 2
	set_five(w, 0x74, n)
	if n == 1:
		_p2m7_patch(w, hooks, 0x7E)
		_p2m7_wet(w, hooks, 1)
	elif n == 2:
		_p2m7_patch(w, hooks, 0x7F, 1)
		if AdvScripts.players_on_map(w) == 0:
			w.set_ds8(A + 0xF2, 0x82)
			return
		_p2m7_wet(w, hooks, 2)


static func _p2m7_target(w: Pd2World, k: int) -> bool:
	return w.ub(k, 0xD) != 0 and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF


## the targets caught (0xDC, 0xDE) or killed (0xF2, 0xF3): 0x80 and the score told: 8, 2 a site of 1-6 not
## blown up, 40 a target alive
static func _p2m7_done(w: Pd2World, hooks: AdvScripts.Hooks, face: int, first: int, answer: int) -> void:
	hooks.talk(face, 0xA)
	hooks.text(first, 0xA)
	hooks.talk(0x15, 0x1B, 0)
	hooks.talk(0x10, 0x1B, 1)
	hooks.text(0xDD, 0x1B)
	hooks.talk(0x1B, 0x1B, 0)
	hooks.text(answer, 0x1B)
	hooks.text(0xDF, 0xA)
	hooks.text(0xE0, 0x1B)
	hooks.text(0xE1, 0xA)
	hooks.wait()
	var n := 8
	for s in range(1, 7):
		n += 0 if _p2m7_blown(w, s) else 2
	for k in [252, 253] if first == 0xDC else []:
		n += 40 if _p2m7_target(w, k) else 0
	hooks.message(0xF4, [["num", n]])
	w.set_ds8(A + 0xF2, 0x80)


## 0xA: "search, 20 AP" always
static func p2m7_menu(_w: Pd2World, _u: int) -> Variant:
	return [1, 0, null]


## a bulkhead's control: it is opened, or shut: on a charge it is gone, and whoever stands in the groove is crushed
static func _p2m7_bulkhead(w: Pd2World, hooks: AdvScripts.Hooks, i: int) -> int:
	var D: Dictionary = P2M7_DOORS[i]
	if _p2m7_blown(w, D.site):
		return 0xE8
	if _p2m7_shut(w, D):
		if hooks.agree(0xE5, [], 9):
			return 0xAD
		_p2m7_open(w, D)
		if _p2m7_blown(w, 6):
			_p2m7_flood(w, hooks)
		else:
			_p2m7_patch(w, hooks, D.patch + 1)
		hooks.view()
		return 0xE6
	var there: bool = D.groove.any(func(h: Vector2i) -> bool: return AdvScripts.occ(w, h.x, h.y) != -1)
	if hooks.agree(0x105 if there else 0xE2, [], 8):
		return 0xAD
	if _p2m7_get(w, D.charge) == 1:
		_p2m7_boom(w, hooks, D.groove[0 if _p2m7_bomb_at(w, D.groove[0]) else 1])
		_p2m7_ruin(w, D)
		if _p2m7_blown(w, 6):
			_p2m7_flood(w, hooks)
		else:
			_p2m7_patch(w, hooks, D.patch, 1)
		hooks.view()
		_p2m7_open(w, D)
		return 0xE3
	# (M31: the second reads the water's height)
	var wet := five(w, 0x74) if i == 1 and not w.fix_bugs else _p2m7_get(w, D.wet)
	_p2m7_patch(w, hooks, D.patch + (4 if wet else 2))
	hooks.view()
	var hit := false
	for h in D.groove:
		var k := AdvScripts.occ(w, h.x, h.y)
		if k == -1:
			continue
		if w.ub(k, 0x34) != 0xFF:
			Action.destroy_pc98(w, w.ub(k, 0x34))
			w.setb(k, 0x34, 0xFF)
		Action.destroy_pc98(w, k)
		_p2m7_boom(w, hooks, h)
		hit = true
	if hit:
		hooks.message(0x107)
	AdvPart1._orb(w, D.flag, 0x40)
	return 0xE4


## 0x18: 20 AP: a target beside the unit caught (1), else the hex: a switch, a bulkhead's control, a lift
static func p2m7_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	if w.sb(u, 0xE) < 20:
		hooks.line(0xEF)
		return 0
	_p2m7_grooves(w)
	w.setb(u, 0xE, w.ub(u, 0xE) - 20 & 0xFF)
	var at := AdvPart1.pos(w, u)
	for h in AdvPart1._p1m3_around(at, 1):
		if AdvScripts.occ(w, h.x, h.y) in [252, 253]:
			_p2m7_done(w, hooks, AdvScripts.talk_face(w, rng, w.sb(u, 0xB)), 0xDC, 0xDE)
			return 1
	if at == Vector2i(0x2D, 0x23):
		hooks.message(0x10A if _p2m7_blown(w, 6) else 0xD6)
		return 0
	if at in P2M7_SWITCHES:
		var W: Array = P2M7_SWITCHES[at]
		if _p2m7_get(w, W):
			hooks.message(0xF1)
			return 0
		_p2m7_patch(w, hooks, W[2])
		hooks.view()
		_p2m7_set(w, W)
		hooks.message(0xF0)
		return 0
	for i in 3:
		if at in P2M7_DOORS[i].at:
			hooks.message(_p2m7_bulkhead(w, hooks, i))
			return 0
	for i in 5:
		if xy(w, P2M7_SITES, i) == at:
			hooks.message(0xE9 + i)
			return 0
	var device := range(7).any(func(j: int) -> bool: return xy(w, P2M7_DEVICES, j) == at)
	hooks.message(0xF1 if device else 0xEE)
	return 0


## (null: the turn goes on)
static func _p2m7_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, g: int) -> Variant:
	w.mission_turn = w.mission_turn + 1 & 0xFFFF
	if _p2m7_blown(w, 6):
		_p2m7_rise(w, hooks)
		if w.ds8(A + 0xF2) == 0x82:
			return 0
	var hour := w.start_time + w.mission_turn & 0xFFFF
	if hour in P2M6_HOURS:
		if AdvScripts.players_on_map(w) == 0:    # (0x37BC)
			w.set_ds8(A + 0xF2, 0x82)
		if w.ds8(A + 0xF2):
			return 0
		_p2m6_call(w, rng, hooks, g)             # (nobody of groups 0, 2, 4 left: the first's sign, kept)
		for t in P2M6_HOURS[hour]:
			hooks.text(t[0], t[1])
		hooks.wait()
		if hour == 0x9C:
			w.set_ds8(A + 0xF2, 0x82)
			return 0
	if w.fault == "":
		AdvScripts._flight_turn(w, rng, hooks)
	return null


static func _p2m7_foe(w: Pd2World, h: Vector2i) -> bool:
	var k := AdvScripts.occ(w, h.x, h.y)
	return k != -1 and w.sb(k, 0x36) >= 3


## the charges in the grooves, the reserves sent, the enemy at a shut bulkhead's control opens it, the clock
static func _p2m7_stage1(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	_p2m7_grooves(w)
	var t := five(w, 0x8C)
	for i in 5:
		if t % 3 == i % 3 and t <= 12 + i % 3:
			for g in range(23 + 5 * i, 27 + 5 * i):
				if not AdvPart1.G(w, g, 2) & 0x30:
					AdvPart1.setG(w, g, 0x1D, w.mission_turn & 0xFF)
					AdvPart1.setG(w, g, 0x1E, w.mission_turn >> 8 & 0xFF)
					break
	for D in P2M7_DOORS:
		if (_p2m7_foe(w, D.at[0]) or _p2m7_foe(w, D.at[1])) and not _p2m7_blown(w, D.site) and _p2m7_shut(w, D):
			_p2m7_patch(w, hooks, D.patch + 1)
			_p2m7_open(w, D)
			if _p2m7_blown(w, 6):
				_p2m7_flood(w, hooks)
	set_five(w, 0x8C, t + 1 if t < 15 else 0)


## the player's units on duty beside the lift of their number (byte +f: 8, then +0xA as the lift left it: kept)
static func _p2m7_put(w: Pd2World, f: int) -> void:
	var n := [0, 0, 0, 0, 0]
	for k in 254:
		var i := w.ub(k, f)
		if w.ub(k, 0x36) == 0 and w.ub(k, 0xD) and w.ub(k, 0) & 0xD == 0xC and i <= 4:
			var p := xy(w, P2M7_LIFTS + 64 * i, n[i])
			w.setb(k, 9, p.x & 0xFF)
			w.setb(k, 0xA, p.y & 0xFF)
			n[i] += 1


## 0x172E: down from the lifts
static func _p2m7_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	AdvScripts.group_scan_pc98(w)
	_p2m7_put(w, 8)
	var h := AdvScripts.first_alive(w)
	if h != -1:
		hooks.talk(AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, h)), 0xA)
		hooks.text(0xCA, 0xA)
		hooks.talk(0x15, 0x1B, 0)
		hooks.talk(0x10, 0x1B, 1)
		hooks.text(0xCB, 0x1B, [["sign", h / 2]])
		hooks.text(0xCC, 0xA)
		hooks.wait()
	for a in range(0x5A, 0x8E):
		w.set_ds8(A + a, 0)
	for D in P2M7_DOORS:
		AdvPart1._orb(w, D.flag, 0x40)
	for k in range(0x28, 0xEF):
		if w.ub(k, 1) >> 2 & 3 == 2 or w.ub(k, 1) >> 4 & 3 == 2:
			Action.destroy_pc98(w, k)
		else:
			w.setb(k, 0, w.ub(k, 0) & 0xF7)
			w.setb(k, 9, 0xFF)
	for g in range(6, 16):
		if not AdvPart1.G(w, g, 5) or AdvPart1.G(w, g, 0x16) == 0xFF or not AdvPart1.G(w, g, 2) >> 4 & 3 in [1, 2]:
			continue
		var i := rng.r16(3)
		Ai.group_retarget(w, g, Pd2World.s16(w.ds16(A + 0x99 + 4 * i)), Pd2World.s16(w.ds16(A + 0x9B + 4 * i)), true)
		AdvPart1.setG(w, g, 2, AdvPart1.G(w, g, 2) | 0x30)
		for m in 16:                             # (an empty slot, 255: group 0's order byte, kept)
			var k := AdvPart1.G(w, g, 6 + m)
			if k == 0xFF:
				AdvPart1.setG(w, 0, 0, AdvPart1.G(w, 0, 0) & 0xF7)
			else:
				w.setb(k, 0, w.ub(k, 0) & 0xF7)
	for i in 5:
		for g in range(23 + 5 * i, 27 + 5 * i):
			for m in 16:
				var k := AdvPart1.G(w, g, 6 + m)
				if k != 0xFF:
					w.setb(k, 7, 0)
					w.setb(k, 8, 0)
	w.set_ds8(A + 0xF1, 1)
	for g in range(23, 48):
		var f := AdvPart1.G(w, g, 2)
		if f >> 4 & 3 == 2:
			AdvPart1.setG(w, g, 2, f & 0xF)
			AdvPart1.setG(w, g, 0x1D, 0xFF)
			AdvPart1.setG(w, g, 0x1E, 0xFF)
		else:
			AdvPart1.setG(w, g, 2, f & 0xF | 0x20)
	for i in 5:                                  # each sector's reserves at its lift, else the first not blown up
		var j := -1
		for q in [i, 0, 1, 2, 3, 4]:
			if j == -1 and not _p2m7_blown(w, q + 1):
				j = q
		for g in range(23 + 5 * i, 27 + 5 * i):
			for m in 16:
				var k := AdvPart1.G(w, g, 6 + m)
				if k == 0xFF:
					continue
				if j == -1:
					Action.group_drop_pc98(w, g, k)
				else:
					w.setb(k, 9, P2M7_ROOMS[j].x)
					w.setb(k, 0xA, P2M7_ROOMS[j].y)
	_p2m7_put(w, 0xA)
	for i in 5:
		var n := 0
		for m in 16:
			var k := AdvPart1.G(w, 27 + 5 * i, 6 + m)
			if k != 0xFF:
				var p := xy(w, P2M7_FOES + 32 * i, n)
				w.setb(k, 9, p.x & 0xFF)
				w.setb(k, 0xA, p.y & 0xFF)
				w.setb(k, 0, w.ub(k, 0) | 8)
				n += 1
	for s in range(1, 6):
		if _p2m7_blown(w, s):
			_p2m7_patch(w, hooks, P2M7_ROOM_PATCH[s - 1])
	for s in range(1, 6):
		if _p2m7_blown(w, s) and _p2m7_bomb(w, s) != -1:
			w.bombs[4 * _p2m7_bomb(w, s)] = 0xFF
	for t in [[252, 0x23], [253, 0x25]]:
		w.setb(t[0], 7, t[1])
		w.setb(t[0], 8, 0x42)
		w.setb(t[0], 9, t[1])
		w.setb(t[0], 0xA, 0x42)
		w.setb(t[0], 0, w.ub(t[0], 0) | 8)
	w.setb(39, 0, w.ub(39, 0) & 0xFE)
	AdvPart1._orb(w, 0x4E, 1)


## 0xDD9
static func p2m7_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	var g := AdvScripts.first_alive(w)
	if stage == 0:
		var r: Variant = _p2m7_stage0(w, rng, hooks, g)
		if r != null:
			return r
	elif stage == 1:
		_p2m7_stage1(w, hooks)
	if w.fault != "":
		return 0
	if not w.ds8(A + 0x4E) & 1:
		_p2m7_start(w, rng, hooks)
	elif AdvScripts.players_on_map(w) == 0:
		w.set_ds8(A + 0xF2, 0x82)
	elif not _p2m7_target(w, 253) and not _p2m7_target(w, 252):
		_p2m7_done(w, hooks, AdvScripts.talk_face(w, rng, AdvScripts.min_crew(w, g)), 0xF2, 0xF3)
	return 0


static func p2m7_over(w: Pd2World, _rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	return 0


## 0x275E: a charge on the site under the unit
static func p2m7_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> int:
	var at := AdvPart1.pos(w, u)
	var s := 1
	while s <= 12 and xy(w, P2M7_SITES, s - 1) != at:
		s += 1
	if s > 12 or low(w, 0x4F + 2 * s):
		return -1
	if AdvScripts.bomb_on(w, s):
		hooks.message(0x101 if s < 6 else 0x103 if s == 6 else 0xCE)
		return -2
	hooks.message(0x100 if s < 6 else 0x102 if s == 6 else 0x106)
	if hooks.agree(0xA4, [], 4):
		hooks.line2(0xA5)
		return -2
	hooks.line2(0xA6)
	return s


## 0x28A4: the map as it was left
static func p2m7_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for s in [1, 3, 5]:
		if _p2m7_blown(w, s):
			_p2m7_patch(w, hooks, P2M7_ROOM_PATCH[s - 1])
	var n := five(w, 0x74)
	if n in [1, 2]:
		_p2m7_patch(w, hooks, 0x7D + n)
		var shut := n == 2 or _p2m7_all_shut(w)
		for D in P2M7_DOORS:
			if _p2m7_get(w, D.wet) != 1:
				continue
			_p2m7_patch(w, hooks, D.water)
			if not shut:
				if _p2m7_blown(w, D.site):
					_p2m7_patch(w, hooks, D.water_gone)
				elif not _p2m7_shut(w, D):
					_p2m7_patch(w, hooks, D.water_open)
	else:
		for D in P2M7_DOORS:
			_p2m7_patch(w, hooks, D.patch + (0 if _p2m7_blown(w, D.site) else 2 if _p2m7_shut(w, D) else 1))
	for W in P2M7_SWITCHES.values():
		if _p2m7_get(w, W) == 1:
			_p2m7_patch(w, hooks, W[2])
	_p2m7_wet(w, hooks, mini(n, 2))
	return 0


## 0x2D10: a lift blown up with the enemy's reserves waiting there, the water supply room, a shut bulkhead
static func p2m7_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if s >= 1 and s <= 5:
		# (M32: beside the fifth: nobody waits there)
		var at: Vector2i = P2M7_ROOMS[s - 1] if s < 5 or w.fix_bugs else Vector2i(0x3F, 0x41)
		hooks.scroll(at.x, at.y)
		set_low(w, 0x4F + 2 * s, 2)
		_p2m7_patch(w, hooks, P2M7_ROOM_PATCH[s - 1] + (mini(five(w, 0x74), 2) if s in [2, 4] else 0), 1)
		for g in range(23, 48):
			for m in 16:
				var k := AdvPart1.G(w, g, 6 + m)
				if k != 0xFF and Vector2i(w.ub(k, 9), w.ub(k, 0xA)) == at and not w.ub(k, 0) & 8:
					Action.destroy_pc98(w, k)
	elif s == 6:
		hooks.scroll(0x2D, 0x23)
		set_low(w, 0x5B, 2)
		_p2m7_rise(w, hooks)
		if w.ds8(A + 0xF2) != 0x82:
			hooks.message(0xD0)
	elif s >= 7 and s <= 12:
		var D: Dictionary = P2M7_DOORS[(s - 7) / 2]
		if not _p2m7_blown(w, D.site) and _p2m7_shut(w, D):
			hooks.scroll(D.at[0].x, D.at[0].y)
			_p2m7_ruin(w, D)
			_p2m7_open(w, D)
			if _p2m7_blown(w, 6):
				_p2m7_flood(w, hooks)
			else:
				_p2m7_patch(w, hooks, D.patch, 1)
	return 0


# --- the dispatch (rules.MISSION_SCRIPTS_ADV) ---

static func run(w: Pd2World, rng: Pd2Random, m: int, role: String, hooks: AdvScripts.Hooks, arg := 0) -> Variant:
	match role:
		"speech":
			match m:
				1: return p2m1_speech(w, rng, hooks)
				2: return AdvScripts._flight_turn(w, rng, hooks)
				3: return AdvScripts._flight_turn(w, rng, hooks)
				4: return AdvScripts._flight_turn(w, rng, hooks)
				5: return AdvScripts._flight_turn(w, rng, hooks)
				6: return AdvScripts._flight_turn(w, rng, hooks)
				7: return AdvScripts._flight_turn(w, rng, hooks)
		"menu":
			match m:
				1: return p2m1_menu(w, arg)
				2: return p2m2_menu(w, arg)
				3: return p2m3_menu(w, arg)
				4: return p2m4_menu(w, arg)
				5: return p2m5_menu(w, arg)
				6: return p2m6_menu(w, arg)
				7: return p2m7_menu(w, arg)
		"command":
			match m:
				1: return p2m1_command(w, rng, arg, hooks)
				2: return p2m2_command(w, rng, arg, hooks)
				3: return p2m3_command(w, rng, arg, hooks)
				4: return p2m4_command(w, rng, arg, hooks)
				5: return p2m5_command(w, rng, arg, hooks)
				6: return p2m6_command(w, rng, arg, hooks)
				7: return p2m7_command(w, rng, arg, hooks)
		"turn":
			match m:
				1: return p2m1_turn(w, rng, arg, hooks)
				2: return p2m2_turn(w, rng, arg, hooks)
				3: return p2m3_turn(w, rng, arg, hooks)
				4: return p2m4_turn(w, rng, arg, hooks)
				5: return p2m5_turn(w, rng, arg, hooks)
				6: return p2m6_turn(w, rng, arg, hooks)
				7: return p2m7_turn(w, rng, arg, hooks)
		"over":
			match m:
				1: return p2m1_over(w, rng, hooks)
				2: return p2m2_over(w, rng, hooks)
				3: return p2m3_over(w, rng, hooks)
				4: return p2m4_over(w, rng, hooks)
				5: return p2m5_over(w, rng, hooks)
				6: return p2m6_over(w, rng, hooks)
				7: return p2m7_over(w, rng, hooks)
		"place":
			match m:
				1: return p2m1_place(w, arg, hooks, rng)
				2: return -1
				3: return p2m3_place(w, arg, hooks)
				4: return p2m4_place(w, arg, hooks)
				5: return p2m5_place(w, arg, hooks)
				6: return p2m6_place(w, arg, hooks)
				7: return p2m7_place(w, arg, hooks)
		"redo":
			match m:
				1: return p2m1_redo(w, hooks)
				2: return p2m2_redo(w, hooks)
				3: return p2m3_redo(w, hooks)
				4: return p2m4_redo(w, hooks)
				5: return p2m5_redo(w, hooks)
				6: return p2m6_redo(w, hooks)
				7: return p2m7_redo(w, hooks)
		"blast":
			match m:
				1: return p2m1_blast(w, arg, hooks)
				2: return p2m2_blast(w, arg, hooks)
				3: return p2m3_blast(w, arg, hooks)
				4: return p2m4_blast(w, rng, arg, hooks)
				5: return 0
				6: return p2m6_blast(w, arg, hooks)
				7: return p2m7_blast(w, arg, hooks)
	return 0

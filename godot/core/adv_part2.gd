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
static func p2m1_grade(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	var n := 0
	for k in range(40, 60):
		n += int(not w.ub(k, 0xD) or w.ub(k, 0) & 1 != 0)
	if n <= 9 or not w.ds8(A + 0x8A) & 0x40:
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


## 0x107A: 0x82; the crews of every other unit lost 3 times in 4, the player's on duty kept
static func p2m1_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	for k in 254:
		if not w.ub(k, 0x36) and w.ub(k, 0) & 0xC == 0xC:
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


# --- the dispatch (rules.MISSION_SCRIPTS_ADV) ---

static func run(w: Pd2World, rng: Pd2Random, m: int, role: String, hooks: AdvScripts.Hooks, arg := 0) -> Variant:
	match role:
		"speech":
			match m:
				1: return p2m1_speech(w, rng, hooks)
		"menu":
			match m:
				1: return p2m1_menu(w, arg)
		"command":
			match m:
				1: return p2m1_command(w, rng, arg, hooks)
		"turn":
			match m:
				1: return p2m1_turn(w, rng, arg, hooks)
		"over":
			match m:
				1: return p2m1_over(w, rng, hooks)
		"place":
			match m:
				1: return p2m1_place(w, arg, hooks, rng)
		"redo":
			match m:
				1: return p2m1_redo(w, hooks)
		"blast":
			match m:
				1: return p2m1_blast(w, arg, hooks)
	return 0

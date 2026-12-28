class_name AdvPart1
extends RefCounted
## Part 1 (Grand Cross) of Advanced POWER DoLLS 2: its mission scripts, from TACTICS1.EXE
## (rules.py "part 1", tools/verify_pc98_p12.py; notes/p1m1-reading.md). AdvScripts.run comes
## here with w.adv_part 1; the windows are AdvScripts.Hooks.

const A := 0x50AD00                         # the DS block (TACTICS1 DS:0x4881)
const MAP := 72


# --- shared ------------------------------------------------------------------------

static func G(w: Pd2World, g: int, f: int) -> int:
	return w.groups[35 * g + f]


static func setG(w: Pd2World, g: int, f: int, v: int) -> void:
	w.groups[35 * g + f] = v & 0xFF


static func g16(w: Pd2World, g: int, f: int) -> int:
	return Pd2World.s16(G(w, g, f) | G(w, g, f + 1) << 8)


static func setg16(w: Pd2World, g: int, f: int, v: int) -> void:
	setG(w, g, f, v)
	setG(w, g, f + 1, v >> 8)


static func st45(w: Pd2World, g: int) -> int:
	return (G(w, g, 2) >> 4) & 3


static func st67(w: Pd2World, g: int) -> int:
	return (G(w, g, 2) >> 6) & 3


## +2 bits 4-5 = a, and with b bits 6-7
static func set_st(w: Pd2World, g: int, a: int, b := -1) -> void:
	setG(w, g, 2, (G(w, g, 2) & 0xCF) | a << 4)
	if b >= 0:
		setG(w, g, 2, (G(w, g, 2) & 0x3F) | b << 6)


static func type_of(w: Pd2World, g: int) -> int:
	return G(w, g, 0x21) & 0xF0


static func at(w: Pd2World, g: int, f: int, x: int, y: int) -> bool:
	return G(w, g, f) == x and G(w, g, f + 1) == y


static func members(w: Pd2World, g: int) -> Array:
	var out := []
	for i in 16:
		if G(w, g, 6 + i) != 0xFF:
			out.append(G(w, g, 6 + i))
	return out


static func duty(w: Pd2World, k: int, on: bool) -> void:
	w.setb(k, 0, w.ub(k, 0) | 8 if on else w.ub(k, 0) & 0xF7)


static func put(w: Pd2World, k: int, x: int, y: int) -> void:
	w.setb(k, 9, x)
	w.setb(k, 0xA, y)


static func pos(w: Pd2World, u: int) -> Vector2i:
	return Vector2i(w.sb(u, 9), w.sb(u, 0xA))


static func crew_bit(w: Pd2World, u: int, b: int) -> int:
	return (w.ucrew(u, 8) >> b) & 1


static func call_sign(g: int) -> Array:
	return ["sign", g / 2]


const LEADERS := [[1, 0xA], [7, 0xB], [0x10, 0xC]]
const FACES := [5, 9, 6, 5, 6, 5, 6, 0x14]


## ovseg 2 0x2412: the two who speak for group g: [crew, face, face 2, crew 2], or [] with
## nobody (rules.group_speakers_pc98)
static func group_speakers(w: Pd2World, rng: Pd2Random, g: int) -> Array:
	if not G(w, g, 5):
		return []
	var s := -1
	var d := -1
	var e := 0x40
	var f := 0x40
	if w.cb(0, 5) == g:
		s = rng.r16(2) + 0x16
		e = 0
	for l in LEADERS:
		if w.cb(l[0], 5) == g:
			if s == -1:
				s = l[1]
				e = l[0]
			elif d == -1:
				d = l[1]
				f = l[0]
	for m in members(w, g):
		var c := Pd2World.s8(Flight.ub(w, m, 0xB))
		if c in [0, 1, 7, 0x10]:
			continue
		if s == -1 and e > c:
			if f > e:
				f = e
			e = c
		elif d == -1 and f > c:
			f = c
	if e >= 0x16 and e <= 0x1A and s == -1:
		s = e - 0x16
	if f >= 0x16 and f <= 0x1A and d == -1:
		d = f - 0x16
	if e <= 0x1C and s == -1:
		s = rng.r16(3) + 0xD
	if f <= 0x1C and d == -1:
		d = _other_face(rng, s)
	if e > 0x1C and e < 0x40 and s == -1:
		s = _face_by_name(w, e)
	if f > 0x1C and f < 0x40 and d == -1:
		d = _face_by_name(w, f)
	if f == 0x40:
		d = -1
		f = -1
	return [e, s, d, f]


## a portrait by the name id read at UNIT number c (kept: 7DC:EE5 takes a unit)
static func _face_by_name(w: Pd2World, c: int) -> int:
	var cn := Pd2World.s8(Flight.ub(w, c, 0xB))
	if cn >= 64:
		w.fault = "crew outside the table"
		return -1
	var v := 1 if cn < 0 else Pd2World.s8(w.cb(cn, 0))
	return FACES[v - 0x1D] if v >= 0x1D and v < 0x25 else -1


static func _other_face(rng: Pd2Random, s: int) -> int:
	if s == 0x16 or s == 0xE:
		return rng.r16(2) * 2 + 0xD
	if s == 0xA or s == 0xD:
		return rng.r16(2) + 0xE
	return rng.r16(2 if s == 0xB or s == 0xF else 3) + 0xD


## ovseg 2 0x2766: the two who speak for groups 0, 2 and 4 (rules.squad_speakers_pc98)
static func squad_speakers(w: Pd2World, rng: Pd2Random) -> Array:
	var c := [0x40, 0x40, 0x40, 0x40, 0x40, 0x40]
	var f := [-1, -1, -1, -1, -1, -1]
	var seen := false
	for g in [0, 2, 4]:
		if not Flight.group_alive(w, g):
			continue
		if members(w, g).any(func(m: int) -> bool: return AdvScripts.in_play(w, m)):
			seen = true
			var r := group_speakers(w, rng, g)
			if r.is_empty():
				c[g] = -1
			else:
				c[g] = r[0]
				f[g] = r[1]
				f[g + 1] = r[2]
				c[g + 1] = r[3]
	if not seen:
		return []
	for i in 5:
		for j in range(i + 1, 6):
			if (c[i] > c[j] and c[j] != -1) or c[i] == -1:
				var t: int = c[i]
				c[i] = c[j]
				c[j] = t
				t = f[i]
				f[i] = f[j]
				f[j] = t
	var a := 0
	for i in 6:
		if c[i] in [0, 1, 7, 0x10]:
			a = i
			break
	var b := 1 if c[0] == c[a] else 0
	for i in 6:
		if c[i] in [1, 7, 0x10] and c[i] != c[a]:
			b = i
			break
	var f2: int = f[b]
	if f[a] == f2 and f[a] in [0xD, 0xE, 0xF]:
		f2 = _other_face(rng, f[a])
	return [c[a], f[a], f2, -1 if c[b] == 0x40 else c[b]]


# --- mission 1 (TACTICS1 ovseg 23) ---
# Two maps: with a player group 0 / 2 / 4 of type 7 at the start the mission opens on mission
# 2's map, then goes over to its own. The DS block's bytes: rules.py "part 1, mission 1".

const P1M1_SITES := [Vector2i(0x30, 0x16), Vector2i(0x37, 0x16), Vector2i(0x30, 0x1A), Vector2i(0x37, 0x1A)]
const P1M1_ITEMS := [13, 14, 17, 27, 32, 33, 35, 36, 38, 39, 0, 0, 3, 4, 9, 13, 0, 3, 3, 0, 4, 0]
const P1M1_HANGAR := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0),
		Vector2i(-1, 1), Vector2i(0, 1), Vector2i(-1, 2)]


## the opening's map is in play
static func p1m1_opening(w: Pd2World) -> bool:
	return w.ds8(A + 0x4E) & 0x40 != 0 and not w.ds8(A + 0x50) & 1


static func _orb(w: Pd2World, k: int, m: int) -> void:
	w.set_ds8(A + k, w.ds8(A + k) | m)


static func _p1m1_map(w: Pd2World, hooks: AdvScripts.Hooks, chunk: int) -> void:
	hooks.map_chunk(chunk)
	var l: Array = w.map_chunks.get(chunk, [])
	if l.is_empty():
		w.fault = "the map chunk %d is not there" % chunk
		return
	w.T = (l[0] as PackedByteArray).slice(0, MAP * MAP)
	w.H = (l[1] as PackedByteArray).slice(0, MAP * MAP)


## 0x1C33: every hex's mines cleared, then the computer's on MAP_CHG.PCK's entry 0
static func _p1m1_mines(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	for i in MAP * MAP:
		w.F[i] &= 0x3F
	hooks.map_file(0)
	if w.map_chg.is_empty():
		w.fault = "MAP_CHG.PCK entry 0: the program exits"
		return
	var d: PackedByteArray = w.map_chg[0]
	for j in d.size() / 2:
		w.F[d[2 * j] + MAP * d[2 * j + 1]] |= 0x80


## 0x1CD8: the map of the moment
static func _p1m1_load(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	if not w.ds8(A + 0x4E) & 0x40:
		return
	if not w.ds8(A + 0x50) & 1:
		_p1m1_map(w, hooks, 2)
		w.fire_point = Vector2i(7, 8)
	elif not w.ds8(A + 0x50) & 0x40:
		_p1m1_map(w, hooks, 1)
		_p1m1_mines(w, hooks)
		w.bombs.fill(0)
		w.sensors.fill(0)
		w.pc98_gap.fill(0)
		for i in 5:
			w.ds[i] = 0                          # (the 42nd sensor ends in the block)
		for y in MAP:
			for x in MAP:
				if w.on_map(x, y):
					w.F[x + MAP * y] &= 0xFE
		_orb(w, 0x50, 0x40)


## 0x196D (charge place 4-7): the hangar's eight hexes become its ruin
static func _p1m1_hangar(w: Pd2World, s: int) -> void:
	if s < 4 or s > 7:
		w.fault = "charge place %d (the program's other words)" % s
		return
	for k in 8:
		var p: Vector2i = P1M1_SITES[s - 4] + P1M1_HANGAR[k]
		MissionScripts.set_height_tile(w, p.x, p.y, 0xE3 + k, -1)


## 0x2509: [the computer's off duty, destroyed, on the heights, elsewhere, the player's in play]
static func _p1m1_count(w: Pd2World) -> Array:
	var n := [0, 0, 0, 0, 0]
	for k in 252:
		var r0 := w.ub(k, 0)
		if not r0 & 4:
			continue
		if w.sb(k, 0x36) < 3:
			n[4] += AdvScripts.in_play(w, k)
		elif r0 & 1:
			n[1] += 1
		elif not r0 & 8:
			n[0] += 1
		elif w.sb(k, 9) >= 0xC and w.sb(k, 9) <= 0x32 and w.sb(k, 0xA) >= 0x12 and w.sb(k, 0xA) <= 0x2B:
			n[2] += 1
		else:
			n[3] += 1
	return n


## 0x1B97: the player's units left behind (with the flag) and the crews lost
static func _p1m1_losses(w: Pd2World, rng: Pd2Random, left: bool, n := 252) -> void:
	for k in n:
		if not w.ub(k, 0xD) or w.sb(k, 0x36) >= 3 or not w.ub(k, 0) & 4:
			continue
		if left and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF and rng.r16(100) % 4 != 2:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
		if w.ub(k, 0) & 1 and rng.r16(100) % 4 != 2:
			w.set_ucrew(k, 6, w.ucrew(k, 6) | 2)


## 0x1A28: the end's code (rules.p1m1_grade)
static func p1m1_grade(w: Pd2World, rng: Pd2Random, left: bool) -> int:
	var n := _p1m1_count(w)
	_p1m1_losses(w, rng, left)
	for k in 0x28:
		if not w.ub(k, 0) & 1 and w.ub(k, 0xD):
			for i in 12:
				if w.ub(k, 0x1B + 2 * i) == 0x4A:
					w.setb(k, 0x1B + 2 * i, 0x15)
	var main := not p1m1_opening(w)
	var e: int = n[4]
	var v: int = n[2] if main else n[2] + n[0] + n[3]
	v = Pd2World.s16(v * 10) / e if e else 0x14
	if v < 5:
		return 0x83 if main and n[0] + n[3] >= e else 0x80
	if v < 0xF:
		return 0x83
	if e and w.ds8(A + 0x52) & (0x40 if main else 0x80):
		return 0x83
	return 0x82


## 0x1E5E: the groups and units of stage 0 (the opening), 1 (no opening), 2 (the main map after it)
static func _p1m1_setup(w: Pd2World, rng: Pd2Random, stage: int) -> void:
	if stage == 0:
		for k in range(0x40, 0xAC):
			duty(w, k, false)
		for g in range(0x17, 0x20):
			set_st(w, g, 2, 0)
		for k in range(0xAC, 0xDC):
			duty(w, k, true)
		for g in range(0x20, 0x23):
			set_st(w, g, 2, 2)
		for k in range(0xD0, 0xDC):
			w.setb(k, 0xC, 0x1F)
		for g in range(0x23, 0x29):
			set_st(w, g, 2, 2)
			setG(w, g, 2, (G(w, g, 2) & 0xF1) | 2)
			setG(w, g, 0x21, 0xF0)
		for g in 23:
			var t := g16(w, g, 0x1D)
			if G(w, g, 5) and type_of(w, g) != 0x70 and t >= 0:
				setg16(w, g, 0x1D, -t)
		for g in range(0x29, 0x2C):
			if G(w, g, 5) and type_of(w, g) == 0x50:
				set_st(w, g, 2, 2)
		return
	w.set_ds8(A + 0xF1, 2)
	if stage == 2:
		for g in range(0x17, 0x1A):
			if st45(w, g) != 3:
				set_st(w, g, 2, 2)
				for k in members(w, g):
					duty(w, k, true)
		for g in range(0x1A, 0x20):
			if not G(w, g, 5) or st45(w, g) == 3:
				continue
			var home := at(w, g, 0x16, 4, 4)
			for k in members(w, g):
				duty(w, k, home)
			if home:
				set_st(w, g, 2, 2)
				setG(w, g, 0x1C, 0)
				setG(w, g, 0x22, 0)
				setG(w, g, 0x1A, 4)
				setG(w, g, 0x1B, 4)
	for k in range(0xAC, 0xDC):
		duty(w, k, false)
	for g in range(0x20, 0x23):
		if stage == 1 or st45(w, g) != 3:
			set_st(w, g, 2, 0)
	for k in range(0xD0, 0xDC):
		w.setb(k, 0xC, 0x15)
	for g in range(0x23, 0x29):
		if not G(w, g, 5) or stage == 2 and g < 0x26 and st45(w, g) == 3:
			continue
		Ai.group_retarget(w, g, rng.r16(3) + 3, 5, true)
		set_st(w, g, 2 if stage == 2 and g < 0x26 else 1, 0)
		setG(w, g, 2, (G(w, g, 2) & 0xF1) | 6)
		setG(w, g, 0x21, 0x40 if g < 0x26 else 0x30)
	var best := 0x64
	var base := 0
	if stage == 1:
		for g in 23:
			var t := g16(w, g, 0x1D)
			if G(w, g, 5) and t > 0 and t < best:
				best = t
	else:
		for g in range(0x29, 0x2C):
			if G(w, g, 5) and st45(w, g) != 3 and type_of(w, g) == 0x50:
				set_st(w, g, 2, 0)
		base = w.mission_turn
		for g in 23:
			if not G(w, g, 5):
				continue
			var t := g16(w, g, 0x1D)
			if type_of(w, g) == 0x70:
				for k in members(w, g):
					duty(w, k, false)
					put(w, k, 0xFF, 0xFF)
			elif t < -1:
				best = mini(best, Pd2World.s16(-t))
				setg16(w, g, 0x1D, -t + base)
				if type_of(w, g) in [0, 0x10]:
					setG(w, g, 0x1A, 4)
					setG(w, g, 0x1B, 4)
	if best != 0x64:
		for g in range(0xF, 0x13):
			setg16(w, g, 0x1D, best + base)


static func _p1m1_face(w: Pd2World, rng: Pd2Random, g: int) -> int:
	var s := group_speakers(w, rng, g)
	if not s.is_empty():
		return s[1]
	if not w.safe_hit("P7", "Part 1 talk: group %d has nobody to answer" % g):
		w.fault = "0x179: a group with nobody (the face not set)"
	return 0


## 0x0: the flight turn, then the opening's transports and the arrivals (rules.p1m1_speech)
static func p1m1_speech(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	AdvScripts._flight_turn(w, rng, hooks)
	var there := -1
	for g in 23:
		if G(w, g, 5) and G(w, g, 2) & 0xF0 == 0xA0 and at(w, g, 0x16, 4, 4):
			there = g
			break
	for g in 23:
		if not G(w, g, 5) or type_of(w, g) != 0x70:
			continue
		if at(w, g, 0x16, 7, 5) and st45(w, g) == 2:
			Ai.group_retarget(w, g, 4, 4, true)
			set_st(w, g, 1, 0)
			setG(w, g, 0x1C, 0x32)
			for k in members(w, g):
				put(w, k, 0x44, 0x30)
		if not at(w, g, 0x16, 6, 5):
			continue
		var n := 0
		for v in range(0x29, 0x2C):
			if G(w, v, 5) and at(w, v, 0x16, 6, 5):
				n += members(w, v).size()
		if not n:
			continue
		if there != -1:
			var face := _p1m1_face(w, rng, g)
			var other := _p1m1_face(w, rng, there)
			if w.fault != "":
				return 0
			hooks.talk(face, 0xA)
			hooks.text(0xAB, 0xA, [call_sign(g), call_sign(there)])
			hooks.talk(other, 0x2B, 0)
			hooks.text(0xA9, 0x2B, [call_sign(there)])
			hooks.text(0xAC, 0xA)
			for _i in 10:
				hooks.radar_hit(6, 5)
			hooks.text(0xAE, 0xA)
			hooks.text(0xAD, 0x2B, [call_sign(there)])
			hooks.wait()
			n = 10                               # (the animation's counter is the same one, kept)
		setG(w, g, 0x1C, G(w, g, 0x1C) + 2 * n)
		for v in range(0x29, 0x2C):
			if G(w, v, 5):
				for i in 16:
					if G(w, v, 6 + i) != 0xFF:
						Action.destroy_pc98(w, G(w, v, 6 + i))
	for l in [[20, 4], [22, 5]]:
		var g: int = l[0]
		var t := g16(w, g, 0x1D) & 0xFFFF
		if t != 0xFFFF and t == (w.mission_turn + 3) & 0xFFFF and G(w, g, 0x16) == 0xFF:
			set_st(w, g, 1)
			setG(w, g, 0x18, l[1])
			setG(w, g, 0x16, l[1])
			setG(w, g, 0x19, 0)
			setG(w, g, 0x17, 0)
	for g in 23:
		if G(w, g, 5) and type_of(w, g) >= 0x70 and G(w, g, 0x1C) > 4:
			setG(w, g, 0x1C, G(w, g, 0x1C) - 4)
	return 0


static func _p1m1_tile(w: Pd2World, u: int) -> int:
	var i := w.sb(u, 9) + MAP * w.sb(u, 0xA)
	if i < 0 or i >= MAP * MAP:
		w.fault = "the tile of a unit off the map"
		return 0
	return w.T[i]


## 0x3B8: 0, or [1, label, its AP digits] (rules.p1m1_menu)
static func p1m1_menu(w: Pd2World, u: int) -> Variant:
	var t := _p1m1_tile(w, u)
	var special := t in [0xE6, 0xC9, 0xCA]
	if special and Action._p3_byte(w, Action.P3_MACHINES + 0x1F * w.sb(u, 0xC) + 0x1C):
		return 0
	if t == 0xE6:
		for s in 4:
			if pos(w, u) == P1M1_SITES[s] and not w.ds8(A + 0x56 + 2 * s) & 0x40:
				return [1, 1, "30"]
		return 0
	if special:
		return [1, 2, "10" if crew_bit(w, u, 0) else "20"]
	var n := w.ds8(A + 0x53) & 0xF
	if not p1m1_opening(w) and not (w.ds8(A + 0x52) & 0x40 and not n) and n != 1:
		return 0
	return [1, 0, " 8" if crew_bit(w, u, 2) else "15"]


static func _p1m1_call(hooks: AdvScripts.Hooks, face: int, g: int) -> void:
	hooks.talk(face, 0xA)
	hooks.text(0xB6, 0xA, [call_sign(g)])
	hooks.talk(0x18, 0x2B, 0)
	hooks.text(0xB7, 0x2B)


static func _p1m1_answer(rng: Pd2Random, hooks: AdvScripts.Hooks, a: int, b: int) -> void:
	var first := rng.r16(100) % 2 != 0
	hooks.talk(0x11 if first else 0x19, 0x2B, 0)
	hooks.text(a if first else b, 0x2B)


## the hangar: 30 AP, the unit becomes unit 254's record (its place, crew and AP kept)
static func _p1m1_take(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> void:
	if w.sb(u, 0xE) < 0x1E:
		hooks.line2(0x1E)
		return
	hooks.line2(0xF1)
	if hooks.ask(0xF2) != 1:
		return
	Ai.spend_ap(w, u, 0x1E)
	var keep := {}
	for f in [9, 0xA, 0xB, 0xE]:
		keep[f] = w.ub(u, f)
	for f in 55:
		w.setb(u, f, w.ub(254, f))
	for f in keep:
		w.setb(u, f, keep[f])
	w.setb(u, 0x36, 0)
	w.setb(u, 0, w.ub(u, 0) | 0xC)
	for s in 4:
		if pos(w, u) == P1M1_SITES[s]:
			_orb(w, 0x56 + 2 * s, 0x40)


## a depot (0xC9 rounds, 0xCA launchers): the AP, then one of ten items at random
static func _p1m1_search(w: Pd2World, rng: Pd2Random, u: int, arms: bool, hooks: AdvScripts.Hooks) -> void:
	var cost := 10 if crew_bit(w, u, 0) else 20
	if w.sb(u, 0xE) < cost:
		hooks.line2(0x1E)
		return
	if w.ub(u, 1) >> 6 == 2 and w.ub(u, 2) & 3 == 2:
		hooks.line2(0xEE)
		return
	var item: int = P1M1_ITEMS[(11 if arms else 0) + rng.r16(10)]
	Ai.spend_ap(w, u, cost)
	if arms:
		hooks.line2(0xE8)
		if w.sb(u, 0x13) != -1 and w.sb(u, 0x15) != -1:
			hooks.line2(0xEF)
			return
	else:
		hooks.line2(0xEC)
		if Action.shop_give_item_pc98(w, u, 0, 0):
			hooks.line2(0xF0)
			return
	if hooks.ask(0xE9, [["launcher" if arms else "round", item]]) != 1:
		return
	if not arms:
		if Action.shop_give_item_pc98(w, u, item, 1):
			hooks.line2(0xF0)
		return
	var b := Pd2World.s8(Action._p3_byte(w, Action.P3_LAUNCHERS + 17 * item + 0xA))
	if w.sb(u, 0x13) == -1 and w.ub(u, 1) >> 6 != 2 and _fits(w, u, item, 0xF):
		Action.shop_mount_pc98(w, u, 2, item, b)
	elif w.sb(u, 0x15) == -1 and w.ub(u, 2) & 3 != 2 and _fits(w, u, item, 0x11):
		Action.shop_mount_pc98(w, u, 3, item, b)
	else:
		hooks.line2(0xED)


static func _fits(w: Pd2World, u: int, item: int, f: int) -> bool:
	for i in 2:
		if Action._p3_byte(w, Action.P3_MACHINES + 0x1F * w.sb(u, 0xC) + f + i) \
				& Action._p3_byte(w, Action.P3_LAUNCHERS + 17 * item + i):
			return true
	return false


## 0x4FF (unit): 1 ends the mission, else 0 (rules.p1m1_command)
static func p1m1_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var cost := 8 if crew_bit(w, u, 2) else 0xF
	var opening := p1m1_opening(w)
	if opening:
		var t := _p1m1_tile(w, u)
		if t == 0xE6:
			_p1m1_take(w, u, hooks)
			return 0
		if t == 0xC9 or t == 0xCA:
			_p1m1_search(w, rng, u, t == 0xCA, hooks)
			return 0
	if pos(w, u) != (Vector2i(0x14, 0x1E) if opening else Vector2i(0x22, 0x1E)):
		hooks.line2(0xA2)
		return 0
	if w.sb(u, 0xE) < cost:
		hooks.line2(0x1E)
		return 0
	if opening and w.ds8(A + 0x50) & 0x80:
		hooks.line2(0xA4)
		return 0
	var g := Ai.unit_group(w, u)
	var code := 0x83
	if opening:
		if hooks.ask(0xA3) != 1:
			return 0
		var face := AdvScripts.talk_face(w, rng, w.sb(u, 0xB))
		_p1m1_call(hooks, 0xB if u == 7 else face, g)
		if not w.ds8(A + 0x52) & 0x80:
			hooks.text(0xBA, 0xA)
			hooks.text(0xBB, 0x2B)
			hooks.wait()
			_orb(w, 0x50, 0x80)
			Ai.spend_ap(w, u, cost)
			return 0
		hooks.text(0xB8, 0xA)
		_p1m1_answer(rng, hooks, 0xB9, 0xB4)
	else:
		var face := AdvScripts.talk_face(w, rng, w.sb(u, 0xB))
		if u == 7:
			face = 0xB
		if hooks.ask(0xA3) != 1:
			return 0
		var n := w.ds8(A + 0x53) & 0xF
		if w.ds8(A + 0x52) & 0x40 and not n:
			_p1m1_call(hooks, face, g)
			hooks.text(0xB5, 0xA)
			_p1m1_answer(rng, hooks, 0xB9, 0xB4)
		elif n == 1:
			_p1m1_call(hooks, face, g)
			hooks.text(0xBC, 0xA)
			_p1m1_answer(rng, hooks, 0xBD, 0xB3)
			hooks.text(0xAD, 0xA, [call_sign(g)])
			code = 0x80
		else:
			Ai.spend_ap(w, u, cost)
			return 0
	hooks.wait()
	w.set_ds8(A + 0xF2, code)
	p1m1_grade(w, rng, false)
	return 1


## the opening over: the main map (rules._p1m1_main_map)
static func _p1m1_main_map(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	_orb(w, 0x50, 1)
	for g in [0, 2, 4]:
		if G(w, g, 5) and type_of(w, g) == 0x70:
			Ai.group_retarget(w, g, 7, 5, true)
			setG(w, g, 0x1C, 0xA)
			set_st(w, g, 1, 0)
	w.fire_point = Vector2i(4, 4)
	_p1m1_load(w, hooks)
	_p1m1_setup(w, rng, 2)
	_p1m1_mines(w, hooks)
	for g in range(0x1A, 0x22):
		if not G(w, g, 5) or at(w, g, 0x1A, 4, 4) or st45(w, g) == 3:
			continue
		Ai.group_retarget(w, g, 4, 4, true)
		setG(w, g, 0x1C, 0x5A)
		set_st(w, g, 1, 0)
		for k in members(w, g):
			duty(w, k, false)
			put(w, k, rng.r16(5) + 0x36, 0x46)
	AdvScripts._speech_window(w, rng, hooks, 1)
	_orb(w, 0x54, 1)
	Mission.rebuild_occupancy(w)
	Turn.clear_view(w, 0)
	Turn.clear_view(w, 3)
	hooks.main_map()


## the enemy's way out: its units on the edge leave, a group with nobody in play goes home
static func _p1m1_leave(w: Pd2World, edge: Callable, tx: int, ty: int) -> void:
	for k in range(0x40, 0xFC):
		if AdvScripts.in_play(w, k) and edge.call(w.sb(k, 9), w.sb(k, 0xA)):
			Action.take_off_map_pc98(w, k)
	for g in range(0x17, 0x2C):
		if not G(w, g, 5) or st45(w, g) == 3:
			continue
		if not members(w, g).any(func(m: int) -> bool: return AdvScripts.in_play(w, m)):
			Ai.group_retarget(w, g, tx, ty, true)
			setG(w, g, 0x1C, 0xA)
			set_st(w, g, 3)


static func _p1m1_fall_back(w: Pd2World, spot: Callable) -> void:
	for k in range(0x40, 0xFC):
		if AdvScripts.in_play(w, k) and not w.ub(k, 3) in [0x55, 0xFF]:
			var p: Vector2i = spot.call()
			w.setb(k, 7, p.x)
			w.setb(k, 8, p.y)
			w.setb(k, 3, 0x55)


static func _p1m1_hours(w: Pd2World) -> void:
	for g in range(8, 12):
		setg16(w, g, 0x1D, w.mission_turn + 8)
	for g in range(19, 23):
		setg16(w, g, 0x1D, w.mission_turn + 0x12)
		if g & 1:
			setG(w, g, 0x12, 0xFF)
			setG(w, g, 0x13, 0xFF)
			setG(w, g, 5, G(w, g, 5) - 2)
		else:
			setG(w, g, 5, 2)
			setG(w, g, 6, 0x27)
			setG(w, g, 7, 0x27)
	_orb(w, 0x54, 0x40)


## group 19 or 21 has landed: the end and the words for it
static func _p1m1_relief(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := squad_speakers(w, rng)
	var face := 0
	var who := ["sign", null]
	if s.is_empty() or s[0] < 0 or s[0] >= 64:
		if not w.safe_hit("P7", "Part 1 talk: nobody in play to answer the relief"):
			w.fault = "0x129C: nobody to answer (the face not set, a sign from other memory)"
			return
	else:
		face = s[1]
		who = ["sign", w.cb(s[0], 5) / 2]
	var code := p1m1_grade(w, rng, false)
	w.set_ds8(A + 0xF2, code)
	hooks.talk(0x15, 0xA)
	if code == 0x80 or code == 0x83:
		hooks.text(0xC3 if code == 0x80 else 0xC4, 0xA)
		hooks.talk(face, 0x2B, 0)
		hooks.text(0xAD, 0x2B, [who])
	else:
		hooks.text(0xC5, 0xA)
	hooks.wait()


## the opening's reinforcements by the computer's units lost (rules._p1m1_wave)
static func _p1m1_wave(w: Pd2World, rng: Pd2Random) -> void:
	var n := 0
	for k in 252:
		if w.ub(k, 0) & 9 == 9 and w.sb(k, 0x36) >= 3:
			n += 1
	if not n or not p1m1_opening(w) or w.ds8(A + 0x51) >> 4:
		return
	n = 2 if n < 5 else (4 if n < 0xF else 6)
	if n == 6:
		w.set_ds8(A + 0x51, (w.ds8(A + 0x51) & 0xF) | 0x10)
	for g in range(0x1A, 0x20):
		if not n:
			break
		if not G(w, g, 5):
			continue
		var a := st45(w, g)
		var b := st67(w, g)
		if a == 1 or (a == 2 and b == 2):
			n -= 1
		elif at(w, g, 0x1A, 4, 4) and a == 2 and b == 0:
			Ai.group_retarget(w, g, 7, 8, true)
			setG(w, g, 0x1C, 0xA)
			set_st(w, g, 1)
			n -= 1
			for k in members(w, g):
				duty(w, k, false)
				put(w, k, 1, (0x3B if g & 1 else 0xF) + rng.r16(5))
				w.setb(k, 7, 0)
				w.setb(k, 8, 0)


## 0xC3B (stage) (rules.p1m1_turn)
static func p1m1_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1:
		var any := false
		for k in 252:
			if w.sb(k, 0x36) == 0 and AdvScripts.in_play(w, k):
				any = true
				break
		if w.ds8(A + 0x4E) & 0x40 and not w.ds8(A + 0x50) & 0x40 and (not any or w.ds8(A + 0x50) & 1):
			if stage == 0:
				_p1m1_main_map(w, rng, hooks)
			any = true
		if not any:
			w.set_ds8(A + 0xF2, p1m1_grade(w, rng, true))
			return 0
	if stage == 0:
		_p1m1_stage0(w, rng, hooks)
	elif stage == 1:
		if not p1m1_opening(w) and (G(w, 19, 2) & 0xF0 == 0xA0 or G(w, 21, 2) & 0xF0 == 0xA0):
			_p1m1_relief(w, rng, hooks)
			return 0
		_p1m1_stage1(w, rng)
	if not w.ds8(A + 0x4E) & 1:
		_p1m1_start(w, rng, hooks)
	return 0


static func _p1m1_stage0(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	w.mission_turn = (w.mission_turn + 1) & 0xFFFF
	p1m1_speech(w, rng, hooks)
	var opening := p1m1_opening(w)
	if opening and not w.ds8(A + 0x51) & 0xF:
		for k in 0x28:
			if AdvScripts.in_play(w, k) and w.sb(k, 0x36) <= 0 and (w.ub(k, 0) & 0x10 or w.ub(k, 0xD) < 0x64):
				for v in range(0xC8, 0xCE):
					w.setb(v, 3, (w.ub(v, 3) & 0xF0) | 1)
				w.set_ds8(A + 0x51, (w.ds8(A + 0x51) & 0xF0) | 1)
				break
	if not opening and w.ds8(A + 0x54) & 0x41 == 1:
		_p1m1_hours(w)
	if not opening and w.ds8(A + 0x52) & 0x40:
		_p1m1_leave(w, func(x: int, y: int) -> bool: return y == 0x46 and x >= 0x32 and x <= 0x3F, 0xD, 0xE)
	if opening and w.ds8(A + 0x52) & 0x80:
		_p1m1_leave(w, func(x: int, y: int) -> bool: return x == 0x46 - (y & 1) and y >= 0x10 and y <= 0x26, 0xE, 0xD)


static func _p1m1_stage1(w: Pd2World, rng: Pd2Random) -> void:
	if p1m1_opening(w) and w.ds8(A + 0x50) & 0x80:
		_orb(w, 0x50, 1)
	_p1m1_wave(w, rng)
	if not p1m1_opening(w):
		var c := _p1m1_count(w)
		var n: int = c[0] + c[2] + c[3]
		if n == 0:
			w.set_ds8(A + 0x53, (w.ds8(A + 0x53) & 0xF0) | 1)
		if n < 0x24 and not w.ds8(A + 0x53) & 0xF:
			_orb(w, 0x52, 0x40)
			_p1m1_fall_back(w, func() -> Vector2i: return Vector2i(rng.r16(0xE) + 0x32, 0x46))
	elif not w.ds8(A + 0x50) & 0x80:
		var n := 0
		for g in range(0x1A, 0x28):
			n += G(w, g, 5)
		if n < 0x18:
			_orb(w, 0x52, 0x80)
			_p1m1_fall_back(w, func() -> Vector2i:
				var y := rng.r16(0x17) + 0x10
				return Vector2i(0x46 - (y & 1), y))


static func _p1m1_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	for g in [0, 2, 4]:
		if not G(w, g, 5) or type_of(w, g) != 0x70:
			continue
		if not w.ds8(A + 0x4E) & 0x40:
			_orb(w, 0x4E, 0x40)
			_p1m1_setup(w, rng, 0)
		for k in members(w, g):
			put(w, k, 0x44, 0x44)
		set_st(w, g, 2, 0)
		for f in [0x16, 0x18, 0x1A]:
			setG(w, g, f, 7)
			setG(w, g, f + 1, 8)
	var opening := w.ds8(A + 0x4E) & 0x40 != 0
	if opening:
		w.fire_point = Vector2i(7, 8)
	AdvScripts.group_scan_pc98(w)
	if not opening:
		_p1m1_setup(w, rng, 1)
		_p1m1_mines(w, hooks)
		AdvScripts._speech_window(w, rng, hooks, 1)
		_orb(w, 0x54, 1)
	_orb(w, 0x4E, 1)


static func p1m1_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, p1m1_grade(w, rng, true))
	return 0


## 0x1858 (unit): in the opening, on a hangar not blown up yet: its charge place 4-7
static func p1m1_place(w: Pd2World, u: int, _hooks: AdvScripts.Hooks, _rng: Pd2Random = null) -> int:
	if p1m1_opening(w):
		for s in 4:
			if pos(w, u) == P1M1_SITES[s] and not w.ds8(A + 0x56 + 2 * s) & 1:
				return s + 4
	return -1


## 0x18BB: machine 31 (rules.p1m1_redo), the map, the hangars blown up
static func p1m1_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	w.records = w.records.duplicate()               # (the campaign's table stays)
	for f in 31:
		w.records[31 * 31 + f] = w.records[31 * 21 + f]
	for l in [[0, 0x27], [4, 8], [5, 8], [6, 3]]:
		w.records[31 * 31 + l[0]] = l[1]
	hooks.machine_names(31, 21)
	_p1m1_load(w, hooks)
	if p1m1_opening(w):
		for s in range(4, 8):
			if w.ds8(A + 0x4E + 2 * s) & 1:
				_p1m1_hangar(w, s)
	return 0


static func p1m1_blast(w: Pd2World, i: int, _hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if s < 0 or s >= 0x50:
		w.fault = "site outside the block"
		return 0
	_orb(w, 0x4E + 2 * s, 1)
	_p1m1_hangar(w, s)
	return 0


# --- mission 2, Wood Pecker (TACTICS1 ovseg 24; rules.p1m2_*) ---

const P1M2_WAYS := [Vector2i(12, 12), Vector2i(8, 8), Vector2i(7, 8), Vector2i(6, 8), Vector2i(6, 7),
		Vector2i(5, 5), Vector2i(4, 4)]             # DS:0x93E8; before it (26, 0)
const P1M2_213TH := ["call", 0x21]                 # DS:0x5DB0


static func _p1m2_left(w: Pd2World) -> int:
	return w.ds8(A + 0x62) >> 1 & 0x1F


static func _p1m2_set_left(w: Pd2World, n: int) -> void:
	w.set_ds8(A + 0x62, (w.ds8(A + 0x62) & 0xC1) | (n & 0x1F) << 1)


static func _p1m2_through(w: Pd2World) -> int:
	return (w.ds8(A + 0x61) & 0xF) << 5 | (w.ds8(A + 0x60) >> 1 & 0x1F)


static func _p1m2_alive(w: Pd2World, first: int, past: int) -> int:
	var n := 0
	for g in range(first, past):
		if G(w, g, 5):
			for k in members(w, g):
				if not w.ub(k, 0) & 1 and w.ub(k, 0xD):
					n += 1
	return n


static func _go(w: Pd2World, g: int, x: int, y: int) -> void:
	Ai.group_retarget(w, g, x, y, true)
	set_st(w, g, 1, 0)


## the squad's speaker and its call sign: [face, who], [] a fault (rules._p1_squad)
static func _squad(w: Pd2World, rng: Pd2Random) -> Array:
	var s := squad_speakers(w, rng)
	if s.is_empty() or s[0] < 0 or s[0] >= 64:
		if not w.safe_hit("P7", "Part 1 talk: nobody in play to answer"):
			w.fault = "nobody of groups 0, 2, 4 to answer (locals not set)"
			return []
		return [0, ["call", null]]
	return [s[1], ["call", w.cb(s[0], 5)]]


## 0x1D43: the losses, then the end's code
static func p1m2_grade(w: Pd2World, rng: Pd2Random, left: bool) -> int:
	_p1m1_losses(w, rng, left, 254)
	if w.ds8(A + 0x64) & 0x40:
		return 0x83
	return 0x82 if _p1m2_alive(w, 23, 0x22) >= 0x24 else 0x83


static func p1m2_speech(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	AdvScripts._flight_turn(w, rng, hooks)
	var back := w.ds8(A + 0x64) & 0x40 != 0
	for g in range(23, 64):
		if not G(w, g, 5) or type_of(w, g) != 0xF0 or st45(w, g) != 2 or st67(w, g) == 2:
			continue
		var i := P1M2_WAYS.find(Vector2i(G(w, g, 0x16), G(w, g, 0x17)))
		if i in [-1, 2, 6]:
			continue
		var home := back and i == 0
		var to: Vector2i = Vector2i(26, 0) if home else P1M2_WAYS[i - 1 if back else i + 1]
		_go(w, g, to.x, to.y)
		if home:
			set_st(w, g, 3)
	for g in 64:
		if G(w, g, 5) and type_of(w, g) == 0xF0 and st45(w, g) == 1 and G(w, g, 0x1C) > 6:
			setG(w, g, 0x1C, G(w, g, 0x1C) - 6)
	if not w.ds8(A + 0x62) & 0x40:
		for g in range(57, 64):
			if G(w, g, 5) and at(w, g, 0x16, 4, 4):
				_orb(w, 0x62, 0x7E)
				if w.ds8(A + 0x62) & 0x80:
					_p1m2_set_left(w, 23)
				hooks.talk(0x15, 0x1A, 0)
				hooks.text(0xAC, 0x1A)
				hooks.wait()
				break
	return 0


static func p1m2_menu(w: Pd2World, u: int) -> Variant:
	if not _p1m1_tile(w, u) in [0xC9, 0xCA] or Action._p3_byte(w, Action.P3_MACHINES + 0x1F * w.sb(u, 0xC) + 0x1C):
		return 0
	return [1, 2, "10" if crew_bit(w, u, 0) else "20"]


static func p1m2_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var t := _p1m1_tile(w, u)
	if t in [0xC9, 0xCA]:
		_p1m1_search(w, rng, u, t == 0xCA, hooks)
	return 0


## nobody of the player's left: the 213th alone (0x83), or everyone out (0x82)
static func _p1m2_lost(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var n := 0
	for k in range(55, 208):
		if not w.ub(k, 0) & 1 and w.ub(k, 0xD):
			n += 1
	var who := ["call", w.ds8(A + 0x4E) >> 1 & 0x1F]
	hooks.talk(0x10, 0x1A, 1)
	hooks.talk(0x18, 0x1A, 0)
	hooks.text(0xCC, 0x1A, [who, who])
	hooks.text(0xCD, 0x1A)
	hooks.talk(0x11, 0xB)
	var code := 0x82
	if _p1m2_left(w) + n / 5 >= 0x14:
		for t in [[0xCE, 0xB], [0xCF, 0xB], [0xD0, 0x1A], [0xD1, 0x1A]]:
			hooks.text(t[0], t[1])
	else:
		code = 0x83
		hooks.text(0xD2, 0xB)
		hooks.text(0xD3, 0x1A)
		hooks.text(0xD4, 0xB, [P1M2_213TH])
		hooks.wait(1)
		hooks.talk(0x15, 0x2A, 0)
		hooks.text(0xD5, 0x2A, [P1M2_213TH])
		for t in [[0xD6, 0xB], [0xD7, 0x2A], [0xD8, 0xB], [0xD9, 0xB]]:
			hooks.text(t[0], t[1])
		hooks.text(0xB2, 0x2A, [P1M2_213TH])
	p1m2_grade(w, rng, true)
	w.set_ds8(A + 0xF2, code)
	hooks.wait()


## the assault's last turn: the fortress falls (0x83)
static func _p1m2_taken(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var face := 0
	var who := ["call", null]
	var g := -1
	for i in [0, 2, 4]:
		if G(w, i, 5):
			g = i
			break
	if g == -1:
		if not w.safe_hit("P7", "Part 1 talk: no group to answer"):
			w.fault = "0x879: no player group to answer (locals not set)"
			return
	else:
		face = group_speakers(w, rng, g)[1]
		who = ["call", G(w, g, 1)]
	hooks.talk(0x15, 0xA)
	hooks.text(0xBB, 0xA, [P1M2_213TH])
	hooks.talk(0x18, 0x2B, 0)
	hooks.text(0xBC, 0x2B)
	var t := Pd2World.s16(Pd2World.s16(w.mission_turn + w.start_time) * 5)
	hooks.text(0xBD, 0xA, [["hhmm", (t / 60 if t / 60 < 24 else t / 60 % 24) * 100 + t % 60]])
	hooks.talk(0x19, 0x2B, 0)
	hooks.text(0xBA, 0x2B)
	hooks.wait(0)
	hooks.talk(0x18, 0x2B, 0)
	hooks.text(0xBE, 0x2B, [who])
	hooks.talk(face, 0xA)
	hooks.text(0xBF, 0xA, [who])
	hooks.text(0xC0, 0x2B)
	hooks.text(0xB2, 0xA, [who])
	hooks.wait()
	w.set_ds8(A + 0xF2, 0x83)


## group g's +5 less one, the member there gone (from 0 the byte is 255: another record's, kept)
static func _p1m2_drop(w: Pd2World, g: int) -> void:
	setG(w, g, 5, G(w, g, 5) - 1 & 0xFF)
	var i := 35 * g + 6 + G(w, g, 5)
	setG(w, i / 35, i % 35, 0xFF)


## a turn of the assault: the defenders' groups 53-56 should thin out, the test the wrong way
## round (0xA7E, 0xAC9) thins the player's group 0 once a pair is gone (M16); then 48-52
static func _p1m2_assault(w: Pd2World, rng: Pd2Random) -> void:
	for p in [53, 55]:
		var g: int = p if G(w, p, 5) else p + 1 if G(w, p + 1, 5) else 0
		if (g != 0) == w.fix_bugs and rng.r16(100) & 1:
			_p1m2_drop(w, g)
	for g in range(48, 53):
		if G(w, g, 5):
			_p1m2_drop(w, g)
			if G(w, g, 5) and rng.r16(100) & 1:
				_p1m2_drop(w, g)
			break


## 15 turns left: the squad's artillery asked for (rules._p1m2_loan)
static func _p1m2_loan(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var l := []
	for g in range(8, 12):
		if type_of(w, g) == 0x50 and st45(w, g) == 2 and not st67(w, g):
			l.append(g)
	if l.is_empty():
		return
	var first := ["call", G(w, l[0], 1)]
	var by_213th := rng.r16(100) & 1
	if by_213th:
		hooks.talk(0x15, 0xA)
	var s := _squad(w, rng)
	if s.is_empty():
		return
	if not by_213th:
		hooks.talk(0x14, 0xA)
	hooks.text(0xC2, 0xA, [P1M2_213TH if by_213th else first, s[1]])
	hooks.talk(s[0], 0x2B, 0)
	hooks.text(0xBF, 0x2B, [s[1]])
	var yes := hooks.agree(0xAD if by_213th else 0xB3, [first if by_213th else P1M2_213TH]) == 0
	if by_213th or not yes:
		hooks.talk(s[0], 0x2B, 0)
	if yes:
		hooks.text(0xAE, 0x2B, [s[1]])
		hooks.text(0xAF if by_213th else 0xB4, 0xA)
		if l.size() < 4 and not w.fix_bugs:     # (M17: the list's other entries never cleared)
			if not w.safe_hit("P23", "Part 1 mission 2: the lent groups' list never cleared"):
				w.fault = "0xCE0: entries never set"
				return
			_p1m2_set_left(w, _p1m2_left(w) - 2 * (4 - l.size()))
		for g in l:
			set_st(w, g, 2, 2)
			_p1m2_set_left(w, _p1m2_left(w) - 2)
	elif by_213th:
		hooks.text(0xB0, 0x2B)
		hooks.text(0xB1, 0xA, [P1M2_213TH])
		hooks.text(0xB2, 0x2B, [s[1]])
	else:
		hooks.text(0xB5, 0x2B)
		hooks.text(0xB2, 0xA, [first])
	hooks.wait()


## the enemy withdrawing: off by the east edge; none left: won (0x80), true
static func _p1m2_withdrawn(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> bool:
	var left := 0
	for g in range(23, 36):
		if not G(w, g, 5):
			continue
		var off := 0
		for k in members(w, g):
			if not AdvScripts.in_play(w, k):
				off += 1
			elif w.sb(k, 9) == 0x46 - (w.ub(k, 0xA) & 1):
				Action.take_off_map_pc98(w, k)
				off += 1
			else:
				left += 1
		if G(w, g, 5) == off:
			for f in range(0x16, 0x1C):
				setG(w, g, f, 8)
			set_st(w, g, 2, 0)
	if left:
		return false
	var s := _squad(w, rng)
	if s.is_empty():
		return true
	hooks.talk(0x19, 0xA)
	hooks.text(0xB6, 0xA)
	hooks.talk(s[0], 0x2B, 0)
	hooks.text(0xB7, 0x2B)
	hooks.talk(0x18, 0xA)
	hooks.text(0xB8, 0xA, [P1M2_213TH])
	hooks.talk(0x15, 0x2B, 0)
	hooks.text(0xB9, 0x2B, [P1M2_213TH])
	hooks.text(0xBA, 0xA)
	hooks.wait()
	w.set_ds8(A + 0xF2, 0x80)
	return true


## the computer's units at x = 1 are through, counted
static func _p1m2_west(w: Pd2World) -> void:
	for g in range(23, 35):
		if not G(w, g, 5):
			continue
		var gone := 0
		for k in members(w, g):
			if w.ub(k, 0) & 0xD != 0xC or not w.ub(k, 0xD):
				continue
			if not AdvScripts.in_play(w, k):
				gone += 1
			if w.ub(k, 9) == 1:
				Action.take_off_map_pc98(w, k)
				gone += 1
				var n := (w.ds8(A + 0x60) >> 1) + 1 & 0x1F
				w.set_ds8(A + 0x60, (w.ds8(A + 0x60) & 0xC1) | n << 1)
				if not n:
					w.set_ds8(A + 0x61, (w.ds8(A + 0x61) & 0xF0) | (w.ds8(A + 0x61) + 1 & 0xF))
		if G(w, g, 5) == gone:
			for f in range(0x16, 0x1C):
				setG(w, g, f, 8 if f & 1 else 6)
			_go(w, g, 6, 7)


## the squad's word to the 213th on the units through
static func _p1m2_report(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, msgs: Array) -> void:
	var s := _squad(w, rng)
	if s.is_empty():
		return
	hooks.talk(s[0], 0xA)
	hooks.text(0xC2, 0xA, [s[1], P1M2_213TH])
	hooks.talk(0x15, 0x2B, 0)
	hooks.text(0xBF, 0x2B, [P1M2_213TH])
	hooks.text(msgs[0], 0xA, [["num", _p1m2_through(w)]])
	for m in msgs.slice(1):
		hooks.text(m, 0x2B, [["num", 5 * _p1m2_left(w)]] if m == 0xC8 or m == 0xCA else [])
	hooks.text(0xB2, 0xA, [s[1]])
	hooks.wait()


## the units through: 36 end it (0x82, true); 12 and 24 told once in the assault; the note
static func _p1m2_count(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> bool:
	var n := _p1m2_through(w)
	var under := w.ds8(A + 0x62) & 0x40 != 0
	if n >= 0x24:
		if not under:
			_orb(w, 0x60, 0x40)
		_p1m2_report(w, rng, hooks, [0xC3, 0xC5 if under and _p1m2_left(w) <= 10 else 0xC4, 0xC6])
		if w.fault != "":
			return true
		p1m2_grade(w, rng, true)
		w.set_ds8(A + 0xF2, 0x82)
		return true
	if under and w.ds8(A + 0x60) & 0xC0 == 0x40 and n >= 0x18 and n < 0x1E:
		_orb(w, 0x60, 0x80)
		_p1m2_report(w, rng, hooks, [0xC7, 0xC8])
	if under and not w.ds8(A + 0x60) & 0x40 and n >= 0xC and n < 0x18:
		_orb(w, 0x60, 0x40)
		_p1m2_report(w, rng, hooks, [0xC9, 0xCA])
	if n >= 0x18:
		_orb(w, 0x60, 0x40)
	if w.fault != "":
		return true
	hooks.line2(0xC1, [["num", n]])
	return false


## 24 of the enemy's units left, or fewer: it withdraws
static func _p1m2_withdraw(w: Pd2World, rng: Pd2Random) -> void:
	if w.ds8(A + 0x64) & 0x40 or _p1m2_alive(w, 23, 36) > 0x18:
		return
	_orb(w, 0x64, 0x40)
	for g in range(23, 36):
		if not G(w, g, 5):
			continue
		if Pd2World.s8(G(w, g, 0x16)) != w.fire_point.x or Pd2World.s8(G(w, g, 0x17)) != w.fire_point.y:
			var c := 8 if Pd2World.s8(G(w, g, 0x16)) < 8 else 12
			_go(w, g, c, c)
			continue
		for k in members(w, g):
			if AdvScripts.in_play(w, k):
				w.setb(k, 8, rng.r16(0x18) + 0x10)
				w.setb(k, 7, 0x46 - (w.ub(k, 8) & 1))
				w.setb(k, 3, 0x55)
			elif not w.ub(k, 0) & 8:
				w.setb(k, 0, w.ub(k, 0) | 8)
				put(w, k, 0xFF, 0xFF)


## once: a unit hit or seen, or smoke on the map: the alert (rules._p1m2_alarm)
static func _p1m2_alarm(w: Pd2World) -> void:
	if w.ds8(A + 0x5E) & 1:
		return
	var seen := false
	for k in range(0, 208):
		if k >= 0x1C and k < 55 or w.ub(k, 0) & 0xC != 0xC:
			continue
		if w.ub(k, 0) & 1 or w.ub(k, 0xD) != 0x64 or k < 0x1C and w.ub(k, 0) & 0x10:
			seen = true
			break
	for i in 0 if seen else MAP * MAP:
		if w.F[i] & 1:
			seen = true
			break
	if not seen:
		return
	_orb(w, 0x5E, 1)
	w.set_ds8(A + 0xF1, 2)
	for g in range(44, 48):
		if G(w, g, 5) and st45(w, g) == 2 and not st67(w, g):
			_go(w, g, 6 if g < 46 else 5, 6 if g < 46 else 7)
	for g in range(26, 35):
		if G(w, g, 5):
			for k in members(w, g):
				w.setb(k, 7, 0)
				w.setb(k, 8, 0)


static func p1m2_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1 and not range(254).any(func(k: int) -> bool:
			return w.ub(k, 0x36) == 0 and AdvScripts.in_play(w, k)):
		_p1m2_lost(w, rng, hooks)
		return 0
	if stage == 0:
		w.mission_turn = w.mission_turn + 1 & 0xFFFF
		p1m2_speech(w, rng, hooks)
		if w.ds8(A + 0x62) & 0x41 == 0x40:
			_p1m2_set_left(w, _p1m2_left(w) - 1)
			if not _p1m2_left(w):
				_p1m2_taken(w, rng, hooks)
				return 0
			_p1m2_assault(w, rng)
		if _p1m2_left(w) == 0xF:
			_p1m2_loan(w, rng, hooks)
			if w.fault != "":
				return 0
		if w.ds8(A + 0x64) & 0x40:
			if _p1m2_withdrawn(w, rng, hooks):
				return 0
		else:
			_p1m2_west(w)
		if _p1m2_count(w, rng, hooks):
			return 0
	elif stage == 1:
		if not w.ds8(A + 0x62) & 0xC0:
			var n := 0
			for g in range(23, 26):
				n += members(w, g).filter(func(k: int) -> bool: return AdvScripts.in_play(w, k)).size()
			if n < 10:
				_go(w, 35, w.fire_point.x, w.fire_point.y)
				_orb(w, 0x62, 0x80)
		_p1m2_withdraw(w, rng)
		_p1m2_alarm(w)
	if not w.ds8(A + 0x4E) & 1:
		AdvScripts.group_scan_pc98(w)
		AdvScripts._speech_window(w, rng, hooks, 2)
		var g := 0 if G(w, 0, 5) else 2 if G(w, 2, 5) else 4
		w.set_ds8(A + 0x4E, (w.ds8(A + 0x4E) & 0xC1) | g << 1 | 1)
	return 0


static func p1m2_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, p1m2_grade(w, rng, true))
	return 0


static func p1m2_place(w: Pd2World, u: int, _hooks: AdvScripts.Hooks, _rng: Pd2Random = null) -> int:
	for s in 4:
		if pos(w, u) == P1M1_SITES[s] and not w.ds8(A + 0x56 + 2 * s) & 1:
			return s + 4
	return -1


static func p1m2_redo(w: Pd2World, _hooks: AdvScripts.Hooks) -> int:
	for s in range(4, 8):
		if w.ds8(A + 0x4E + 2 * s) & 1:
			_p1m1_hangar(w, s)
	return 0


# --- the dispatch (rules.MISSION_SCRIPTS_ADV) ---

static func run(w: Pd2World, rng: Pd2Random, m: int, role: String, hooks: AdvScripts.Hooks, arg := 0) -> Variant:
	match role:
		"speech":
			return p1m1_speech(w, rng, hooks) if m == 1 else p1m2_speech(w, rng, hooks)
		"menu":
			return p1m1_menu(w, arg) if m == 1 else p1m2_menu(w, arg)
		"command":
			return p1m1_command(w, rng, arg, hooks) if m == 1 else p1m2_command(w, rng, arg, hooks)
		"turn":
			return p1m1_turn(w, rng, arg, hooks) if m == 1 else p1m2_turn(w, rng, arg, hooks)
		"over":
			return p1m1_over(w, rng, hooks) if m == 1 else p1m2_over(w, rng, hooks)
		"place":
			return p1m1_place(w, arg, hooks, rng) if m == 1 else p1m2_place(w, arg, hooks, rng)
		"redo":
			return p1m1_redo(w, hooks) if m == 1 else p1m2_redo(w, hooks)
		"blast":
			return p1m1_blast(w, arg, hooks)
	return 0

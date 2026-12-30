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


# --- the strike event (TACTICS1 ovseg 2 0x214D) ---

## 0x20A1: the first slot that can strike the ground, or -1 (rules._strike_event_slot)
static func _strike_slot(w: Pd2World, u: int) -> int:
	for s in 6:
		var l := w.launcher_id(u, s)
		if l == -1:
			continue
		if w.warhead(u, s) != Action.SMOKE_WARHEAD and (not w.launcher(l, 2) or not Move.final_attack(w, u, s, false)):
			continue
		if w.slot_count(u, s):
			return s
	return -1


## 0x1BB9: a column of the computer's at g's point, on the move or in contact
static func _strike_enemies(w: Pd2World, g: int) -> bool:
	for e in range(23, 64):
		if not G(w, e, 5) or not at(w, e, 0x16, G(w, g, 0x16), G(w, g, 0x17)) or G(w, e, 0x21) & 0x50 != 0x50:
			continue
		if not (st45(w, e) == 1 or (st45(w, e) == 2 and st67(w, e) == 1)):
			continue
		if members(w, e).any(func(k: int) -> bool: return AdvScripts.unit_class(w, k) <= 1):
			return true
	return false


## 0x1C8B: a member that can strike before any with an order 1 or 2
static func _strike_armed(w: Pd2World, g: int) -> bool:
	for u in members(w, g):
		if w.ub(u, 6) in [1, 2]:
			return false
		if _strike_slot(w, u) != -1:
			return true
	return false


## 0x1EFE: the next member of class 0 or 1 of the groups `foes`, going round, -1 back at the
## group it started from. from: [index, member place]
static func _strike_next(w: Pd2World, foes: Array, from: Array) -> int:
	var start: int = from[0]
	while true:
		var e: int = foes[from[0]]
		for i in range(from[1] + 1, 16):
			var k := G(w, e, 6 + i)
			if k != 0xFF and AdvScripts.unit_class(w, k) <= 1:
				from[1] = i
				return k
		from[0] = (from[0] + 1) % foes.size()
		from[1] = -1
		if from[0] == start:
			break
	return -1


## 0x1FAD: one hit (rules._strike_event_hit)
static func _strike_hit(w: Pd2World, rng: Pd2Random, u: int, slot: int, t: int) -> void:
	w.grow(u, "ATTACK", 1)
	Action.count(w, u, 4, true)
	if not Strike.hit(w, rng, u, t, slot, 1):
		return
	var dmg := Fire.fire_damage_pc98(w, rng, u, slot, t, 1, w.adv_easy)
	if not dmg:
		return
	w.grow(u, "ATTACK", 1)
	if w.ub(t, 0xD) - dmg <= 0:
		Melee.kill_credit(w, u, t)
	if Fire.apply_hit(w, rng, t, dmg, u, slot, w.adv_easy) == "destroyed":
		Action.destroy(w, t)
		if w.fix_bugs:                    # (M33: the game credits and destroys it a second time)
			return
	if not w.ub(t, 0xE) or not w.ub(t, 0xD) or (w.ub(t, 1) >> 2) & 3 == 2 or (w.ub(t, 1) >> 4) & 3 == 2:
		Melee.kill_credit(w, u, t)
		Action.destroy(w, t)


## 0x1CEE: the strike; true with exactly two members left without rounds (rules._strike_event_fire)
static func _strike_fire(w: Pd2World, rng: Pd2Random, g: int) -> bool:
	var foes := range(23, 64).filter(func(e: int) -> bool:
		return G(w, e, 5) and st45(w, e) in [1, 2] and at(w, e, 0x16, G(w, g, 0x16), G(w, g, 0x17)) \
				and type_of(w, e) in [0xF0, 0x50])
	if foes.is_empty():
		return false
	var from := [0, -1]
	var out := 0
	for u in members(w, g):
		var s := _strike_slot(w, u)
		if s != -1:
			var r := w.launcher(w.launcher_id(u, s), 9) & 7
			var n := Pd2World.s16((rng.r16((1 + 3 * r * (r + 1)) / 3 + 1) + 1) * w.slot_count(u, s))
			var fired := false
			for i in n:
				var t := _strike_next(w, foes, from)
				if t == -1:
					break
				_strike_hit(w, rng, u, s, t)
				if w.fault != "":
					return false
				fired = true
			if fired:
				w.set_slot_count(u, s, 0)
		if _strike_slot(w, u) == -1 and not range(6).any(func(i: int) -> bool: return w.slot_count(u, i) != 0):
			out += 1
	return out == 2


## 0x214D: missions 1 and 2, after the flight turn, with the debug word's bit 3 (the file
## battle.ADV_KANA_FILE on user://adv): a strike group waiting over the enemy asks the group
## held at the fire point for leave to attack (rules.strike_event_pc98)
static func strike_event(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	if not w.adv_debug & 8:
		return
	var held := -1
	for g in 23:
		if G(w, g, 5) and st45(w, g) == 2 and st67(w, g) == 2 \
				and Vector2i(Pd2World.s8(G(w, g, 0x16)), Pd2World.s8(G(w, g, 0x17))) == w.fire_point:
			held = g
			break
	if held == -1:
		return
	for g in 23:
		if not G(w, g, 5) or type_of(w, g) != 0x30 or st45(w, g) != 2 or st67(w, g) != 0 \
				or not _strike_enemies(w, g) or not _strike_armed(w, g):
			continue
		var face: int = group_speakers(w, rng, g)[1]
		var other: int = group_speakers(w, rng, held)[1]
		if w.fault != "":
			return
		var call := ["call", g]
		var x := Pd2World.s8(G(w, g, 0x16))
		var y := Pd2World.s8(G(w, g, 0x17))
		hooks.talk(face, 0x2A, 0)
		hooks.talk(0xA, 0x2A, 1)
		hooks.text(0x21B, 0x2A, [call, call_sign(held)])
		hooks.talk(other, 0xB)
		hooks.text(0x21C, 0xB, [call_sign(held)])
		for i in 2:
			hooks.radar_hit(x, y)
		if hooks.agree(0x21D, [], 10) == 0:
			hooks.text(0x21E, 0x2A, [call])
			for i in 5:
				hooks.radar_hit(x, y)
			var home := _strike_fire(w, rng, g)
			if w.fault != "":
				return
			if home:
				hooks.text(0x21F, 0x2A)
				Ai.group_retarget(w, g, rng.r16(3) + 3, 0, true)
				set_st(w, g, 3)
		else:
			hooks.text(0x220, 0x2A, [call])
		hooks.wait()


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
	strike_event(w, rng, hooks)
	if w.fault != "":
		return 0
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
## (M34: types 3-5 on their way were to be spared, the high nibble is compared with 3, 4 and 5)
static func _p1m1_leave(w: Pd2World, edge: Callable, tx: int, ty: int) -> void:
	for k in range(0x40, 0xFC):
		if AdvScripts.in_play(w, k) and edge.call(w.sb(k, 9), w.sb(k, 0xA)):
			Action.take_off_map_pc98(w, k)
	for g in range(0x17, 0x2C):
		if not G(w, g, 5) or st45(w, g) == 3:
			continue
		if w.fix_bugs and G(w, g, 0x21) >> 4 in [3, 4, 5] and st45(w, g) == 2 and st67(w, g):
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


## M18: a transport of its own for a relief group (the game shares unit 39 with the squads': shot down once,
## the relief never comes and the mission never ends): unit 39's type on the unused unit k
static func _p1m1_transport(w: Pd2World, k: int) -> int:
	if w.ub(k, 0xC) != 0xFF:
		return 0x27
	for f in range(0xB, 0x37):
		w.setb(k, f, w.ub(0x27, f))
	for f in 9:
		w.setb(k, f, 4 if f == 0 else 0)
	put(w, k, 0xFF, 0xFF)
	w.setb(k, 0xD, 100)
	return k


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
			var t := _p1m1_transport(w, 27 + (g - 20) / 2) if w.fix_bugs else 0x27     # (M18)
			setG(w, g, 6, t)
			setG(w, g, 7, t)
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
	strike_event(w, rng, hooks)
	if w.fault != "":
		return 0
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


# --- mission 3, Landslip (TACTICS1 ovseg 25; rules.p1m3_*) ---

const P1M3_SITES := [Vector2i(4, 0), Vector2i(21, 41), Vector2i(23, 41), Vector2i(22, 42), Vector2i(20, 43),
		Vector2i(22, 43), Vector2i(39, 25), Vector2i(40, 25), Vector2i(39, 26), Vector2i(40, 26), Vector2i(41, 26),
		Vector2i(57, 11), Vector2i(57, 12), Vector2i(56, 13), Vector2i(57, 13), Vector2i(58, 13),
		Vector2i(29, 56)]                          # DS:0x9418
const P1M3_ROUTE := [Vector2i(4, 0), Vector2i(5, 1), Vector2i(6, 1), Vector2i(7, 2), Vector2i(8, 2), Vector2i(9, 3),
		Vector2i(10, 4), Vector2i(9, 5), Vector2i(8, 5), Vector2i(7, 6), Vector2i(8, 7), Vector2i(7, 8),
		Vector2i(6, 9), Vector2i(5, 9), Vector2i(4, 10), Vector2i(3, 10), Vector2i(2, 11), Vector2i(0, 11),
		Vector2i(139, 148)]                        # DS:0x943A; past it a text's pointer


## +0x42 + 2 g bit 6: column group g turned back or held (past 31 the bytes are other flags)
static func _p1m3_back(w: Pd2World, g: int) -> bool:
	return w.ds8(A + 0x42 + 2 * g) & 0x40 != 0


static func _p1m3_blown(w: Pd2World, s: int) -> bool:
	return w.ds8(A + 0x4E + 2 * s) & 1 != 0


static func _p1m3_through(w: Pd2World) -> int:
	return w.ds8(A + 0x8A) >> 1 & 0x1F


static func _p1m3_general(w: Pd2World) -> bool:
	return w.ds8(A + 0x8A) & 1 != 0


static func _p1m3_at_drop(w: Pd2World, g: int) -> bool:
	return Pd2World.s8(G(w, g, 0x16)) == w.fire_point.x and Pd2World.s8(G(w, g, 0x17)) == w.fire_point.y


static func _p1m3_spot(w: Pd2World, g: int, x: int, y: int) -> void:
	for f in [0x16, 0x18, 0x1A]:
		setG(w, g, f, x)
		setG(w, g, f + 1, y)


## 0x3147: a condition, and neither of +1's bits 2-3 and 4-5 at 2
static func _p1m3_moves(w: Pd2World, k: int) -> bool:
	return w.ub(k, 0xD) != 0 and w.ub(k, 1) >> 2 & 3 != 2 and w.ub(k, 1) >> 4 & 3 != 2


## the squad's speakers: squad_speakers, [] with nobody or no crew
static func _p1m3_squad(w: Pd2World, rng: Pd2Random) -> Array:
	var s := squad_speakers(w, rng)
	if not s.is_empty() and s[0] >= 64:
		if not w.play_safe:
			w.fault = "a speaker outside the crews"
		return []
	return [] if s.is_empty() or s[0] < 0 else s


## [face, call sign] of a speaker; nobody: P7 ([] a fault)
static func _p1m3_voice(w: Pd2World, s: Array) -> Array:
	if w.fault != "":
		return []
	if s.is_empty():
		if not w.safe_hit("P7", "Part 1 talk: nobody in play to answer"):
			w.fault = "nobody of groups 0, 2, 4 to answer (locals not set)"
			return []
		return [0, ["call", null]]
	return [s[1], ["call", w.cb(s[0], 5)]]


## the call sign (+1) of the speaker's group
static func _p1m3_group_call(w: Pd2World, s: Array) -> Array:
	var g := w.cb(s[0], 5)
	if g >= 64:
		w.fault = "a group past the table"
		return ["call", null]
	return ["call", G(w, g, 1)]


## the relief: groups 42 and 43 in 18 turns, 44 and 45 in 23; once
static func _p1m3_hours(w: Pd2World) -> void:
	if w.ds8(A + 0x82) & 0x40:
		return
	for g in range(42, 46):
		setg16(w, g, 0x1D, w.mission_turn + (0x12 if g < 44 else 0x17))
	_orb(w, 0x82, 0x40)


## 0x2421: the losses, the enemies past the canyon (groups 33-40 count twice: kept)
static func p1m3_grade(w: Pd2World, rng: Pd2Random, left: bool) -> int:
	_p1m1_losses(w, rng, left, 254)
	var n := 0
	for g in range(23, 41):
		if not G(w, g, 5) or g <= 31 and _p1m3_back(w, g):
			continue
		if not _p1m3_at_drop(w, g):
			n += G(w, g, 5)
			continue
		for k in members(w, g):
			if not _p1m3_moves(w, k):
				continue
			var x := w.sb(k, 9)
			if AdvScripts.unit_class(w, k) == 0 or x < 0x16:
				n += 1
			elif not _p1m3_blown(w, 1) and (_p1m3_blown(w, 6) and x < 0x2A
					or not _p1m3_blown(w, 6) and _p1m3_blown(w, 11) and x < 0x3B):
				n += 1
	for g in range(33, 42):
		n += G(w, g, 5)
	if n >= 0x19:
		return 0x82
	return 0x80 if _p1m3_general(w) else 0x83


static func p1m3_speech(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	AdvScripts._flight_turn(w, rng, hooks)
	var held := false
	for g in [0, 2, 4]:
		held = held or st45(w, g) + st67(w, g) == 4
	for g in range(23, 41):
		if not G(w, g, 5) or st45(w, g) != 2:
			continue
		var i := P1M3_ROUTE.find(Vector2i(G(w, g, 0x16), G(w, g, 0x17)))
		if i == -1 or i == 18 or i == 7 and held:
			continue
		var step := -1 if _p1m3_back(w, g) else 1
		var to: Vector2i = P1M3_ROUTE[i + step] if i + step >= 0 else P1M3_SITES[16]
		_go(w, g, to.x, to.y)
		if at(w, g, 0x16, 5, 1) or at(w, g, 0x16, 2, 11):
			set_st(w, g, 3)
		elif at(w, g, 0x16, 10, 4) and step == 1:
			setG(w, g, 0x1C, 0x64)
		elif at(w, g, 0x16, 9, 5):
			setG(w, g, 0x1C, 0x96)
	return 0


## res 7E4:1CB4: the hex, then the rings to radius n, x and y from 1 to 70
static func _p1m3_around(p: Vector2i, n: int) -> Array:
	var out := [p]
	for d in range(1, n + 1):
		var c := p
		for _i in d:
			c += Move.NEIGHBOURS[c.y & 1][0]
		for s in [2, 3, 4, 5, 0, 1]:
			for _i in d:
				c += Move.NEIGHBOURS[c.y & 1][s]
				if c.x > 0 and c.x < 71 and c.y > 0 and c.y < 71:
					out.append(c)
	return out


## res 7E4:4D8 (.., 2): a marked hex's [unit or -1, x, y], [-2] cancelled
static func _p1m3_click(w: Pd2World, hooks: AdvScripts.Hooks) -> Array:
	var c: Variant = hooks.click()
	if c == null:
		return [-2, 0, 0]
	return [AdvScripts.occ(w, c.x, c.y), c.x, c.y]


static func _p1m3_aboard(w: Pd2World, k: int) -> int:
	var n := 0
	for v in 254:
		if w.ub(v, 0x33) == k and w.ub(v, 0x34) == k:
			n += 1
	return n


static func _mark_unit(w: Pd2World, k: int) -> void:
	MissionScripts.set_target_mark(w, w.sb(k, 9), w.sb(k, 0xA))


## 0x2BC0: the helicopters (machine 7) and carriers (12) within 2 hexes: [-1] none, [0, unit]
## one, or the one picked (pick false: [0, -1] at once), [-2] cancelled
static func _p1m3_carrier(w: Pd2World, u: int, pick: bool, hooks: AdvScripts.Hooks = null, mes := [0x107, 0x108]) -> Array:
	var p := pos(w, u)
	var l := []
	for h in _p1m3_around(p, 2):
		var k := AdvScripts.occ(w, h.x, h.y)
		if k != -1 and w.sb(k, 0xC) in [7, 12]:
			l.append(k)
	if l.is_empty():
		return [-1, -1]
	if l.size() == 1:
		return [0, l[0]]
	if not pick:
		return [0, -1]
	for k in l:
		_mark_unit(w, k)
	hooks.scroll(p.x, p.y)
	while w.fault == "":
		hooks.view()
		var o: int = _p1m3_click(w, hooks)[0]
		if o == -1:
			continue
		MissionScripts.clear_target_marks(w)
		if o == -2:
			hooks.view()
			return [-2, -1]
		_mark_unit(w, o)
		hooks.view()
		if w.sb(o, 0xC) == 7 and _p1m3_aboard(w, o) >= 4:
			hooks.message(mes[0])
		if hooks.ask(mes[1], [], 1) == 1:
			MissionScripts.clear_target_marks(w)
			hooks.view()
			return [0, o]
		for k in l:
			_mark_unit(w, k)
	return [-2, -1]


## 0x2E45: the enemy's machines beside unit u, a level up or down at most: true at the first, or
## marks them all
static func _p1m3_wrecks(w: Pd2World, u: int, mark: bool) -> bool:
	var p := pos(w, u)
	for d in 6:
		var q: Vector2i = p + Move.NEIGHBOURS[p.y & 1][d]
		var k := AdvScripts.occ(w, q.x, q.y)
		if k == -1 or absi(w.H[q.x + MAP * q.y] - w.H[p.x + MAP * p.y]) >= 2 or w.sb(k, 0x36) < 3:
			continue
		if not mark:
			return true
		MissionScripts.set_target_mark(w, q.x, q.y)
	return false


## 0x2EF7: the free hexes beside unit k that its machine enters for 1-4 AP
static func _p1m3_room(w: Pd2World, k: int, mark: bool) -> bool:
	var kind := Item._pc98_table_byte(w, Item.PC98_MACHINES + 0x1F * w.sb(k, 0xC)) & 0xF
	var p := pos(w, k)
	for d in 6:
		var q: Vector2i = p + Move.NEIGHBOURS[p.y & 1][d]
		if not w.on_map(q.x, q.y) or AdvScripts.occ(w, q.x, q.y) != -1:
			continue
		if absi(w.H[q.x + MAP * q.y] - w.H[p.x + MAP * p.y]) > 1:
			continue
		var cost := Pd2World.s8(w.terrain[Move.S_MOVE_ROWS + 16 * kind + Pd2World.s8(w.terrain[w.T[q.x + MAP * q.y]])])
		if cost == 0 or cost > 4:
			continue
		if not mark:
			return true
		MissionScripts.set_target_mark(w, q.x, q.y)
	return false


## [1, which text, its AP digit]: 0 board, 1 search the machine, 2 the charge places
static func p1m3_menu(w: Pd2World, u: int) -> Variant:
	if _p1m3_carrier(w, u, false)[0] >= 0 and AdvScripts.unit_class(w, u) == 0:
		return [1, 0, null]
	if _p1m3_wrecks(w, u, false) and not _p1m3_general(w):
		return [1, 1, "4" if crew_bit(w, u, 0) else "8"]
	return [1, 2, null]


## on board t: a helicopter with room takes the machine (mes 0), else only its pilot goes, the
## machine blown up (mes 1): -1 done, 0 refused
static func _p1m3_board(w: Pd2World, u: int, t: int, hooks: AdvScripts.Hooks, mes := [0x109, 0x106], named := true) -> int:
	var p := pos(w, u)
	if w.sb(t, 0xC) == 7 and _p1m3_aboard(w, t) < 4:
		if hooks.ask(mes[0]) == 0:
			return 0
		Action.take_off_map_pc98(w, u)
		hooks.redraw_hex(p.x, p.y)
	else:
		var n := Pd2World.s8(w.ucrew(u, 0))
		if hooks.ask(mes[1], [["name", n], ["name2", n]] if named else []) == 0:
			return 0
		hooks.refresh()
		AdvScripts.explosion(w, hooks, p.x, p.y)
		Action.take_off_map_pc98(w, u)
		w.setb(u, 0xD, 0)
	w.setb(u, 0x34, t)
	w.setb(u, 0x33, t)
	return -1


## an enemy's machine at a halt (+3 low nibble 15) pushed to a free hex: 4 AP
static func _p1m3_push(w: Pd2World, u: int, k: int, hooks: AdvScripts.Hooks) -> void:
	if w.ub(k, 3) & 0xF != 0xF or w.sb(u, 0xE) < 4 or not _p1m3_room(w, k, false):
		return
	if hooks.ask(0xA4) != 1:
		return
	MissionScripts.clear_target_marks(w)
	_p1m3_room(w, k, true)
	hooks.view()
	while w.fault == "":
		var c := _p1m3_click(w, hooks)
		if c[0] == -2:
			if hooks.ask(0xA6) == 1:
				break
			continue
		Action.clear_hex(w, w.sb(k, 9), w.sb(k, 0xA))
		w.O[c[1] + MAP * c[2]] = k + 1 & 0xFF
		put(w, k, c[1], c[2])
		Ai.spend_ap(w, u, 4)
		break
	MissionScripts.clear_target_marks(w)
	hooks.view()


## 0x1D7: -1 when the unit went on board, else 0
static func p1m3_command(w: Pd2World, _rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var got := _p1m3_carrier(w, u, true, hooks)
	if got[0] >= 0 and AdvScripts.unit_class(w, u) == 0:
		return _p1m3_board(w, u, got[1], hooks)
	if got[0] == -2:
		return 0
	if not _p1m3_general(w) and _p1m3_wrecks(w, u, false):
		var cost := 4 if crew_bit(w, u, 0) else 8
		if w.sb(u, 0xE) < cost:
			hooks.line2(0x1E)
			return 0
		_p1m3_wrecks(w, u, true)
		var k := -1
		while k == -1 and w.fault == "":
			hooks.view()
			k = _p1m3_click(w, hooks)[0]
		if k >= 0:
			if hooks.ask(0xA3) == 1:
				Ai.spend_ap(w, u, cost)
				hooks.line2(0xAE if k == 0x64 else 0xAF)
				if k == 0x64:
					_orb(w, 0x8A, 1)
					_p1m3_hours(w)
			_p1m3_push(w, u, k, hooks)
		MissionScripts.clear_target_marks(w)
		hooks.view()
		return 0
	MissionScripts.clear_target_marks(w)
	var left := range(1, 16).filter(func(s: int) -> bool: return not w.ds8(A + 0x4E + 2 * s) & 0x40)
	for s in left:
		MissionScripts.set_target_mark(w, P1M3_SITES[s].x, P1M3_SITES[s].y)
	if left.is_empty():
		hooks.line2(0xAC)
	else:
		hooks.scroll(P1M3_SITES[left[0]].x, P1M3_SITES[left[0]].y)
		hooks.line2(0xA1, [["num", left.size()]])
	return 0


## 0x23A5: MAP_CHG.PCK's entry s / 5 + 1 over the map: the ruin of site s's wall
static func _p1m3_patch(w: Pd2World, s: int, hooks: AdvScripts.Hooks) -> void:
	for r in AdvScripts._patch_records(w, s / 5 + 1, hooks):
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])


## 0x309D: the units on the hexes of entry s / 5 + 6 destroyed, with what they carry
static func _p1m3_bury(w: Pd2World, s: int, hooks: AdvScripts.Hooks) -> void:
	var f := s / 5 + 6
	AdvScripts._patch_records(w, f, hooks)
	if w.fault != "":
		return
	var d: PackedByteArray = w.map_chg[f]
	for j in d.size() >> 1:
		var k := AdvScripts.occ(w, d[2 * j], d[2 * j + 1])
		if k == -1:
			continue
		if w.ub(k, 0x34) != 0xFF:
			Action.destroy_pc98(w, w.ub(k, 0x34))
			w.setb(k, 0x34, 0xFF)
		Action.destroy_pc98(w, k)


## a unit hit, or one that has fired (a pocket not full): the alert, for good
static func _p1m3_alarm(w: Pd2World) -> void:
	if w.ds8(A + 0x86) & 1:
		return
	for k in 0x93:
		if w.ds8(A + 0xF1):
			break
		if w.ub(k, 0) & 0xC == 0xC and (w.ub(k, 0xD) != 0x64 or _p1m3_fired(w, k)):
			w.set_ds8(A + 0xF1, 2)
	if w.ds8(A + 0xF1):
		_orb(w, 0x86, 1)


static func _p1m3_fired(w: Pd2World, k: int) -> bool:
	for s in 4:
		if w.ub(k, 0xF + 2 * s) == 0xFF:
			continue
		var p := 2 * (w.ub(k, 0x10 + 2 * s) & 0xF)
		var c := Flight.ub(w, k, 0x1C + p) & 0x3F
		var r := Pd2World.s8(Flight.ub(w, k, 0x1B + p))
		if Pd2World.s8(Item._pc98_table_byte(w, Item.PC98_AMMO + 11 * r)) != (c - 0x40 if c & 0x20 else c):
			return true
	return false


## nothing of the column left, fewer than 25 through: the call, the end
static func _p1m3_cleared(w: Pd2World, rng: Pd2Random, s: Array, hooks: AdvScripts.Hooks) -> void:
	var v := _p1m3_voice(w, s)
	if v.is_empty():
		return
	hooks.talk(v[0], 0xA)
	hooks.text(0xB6, 0xA, [v[1]])
	hooks.talk(0x18, 0x2B, 0)
	hooks.text(0xB7, 0x2B)
	hooks.text(0xBC, 0xA, [["num", _p1m3_through(w)]])
	if _p1m3_general(w):
		hooks.talk(0x19, 0x2B, 0)
	hooks.text(0xBB if _p1m3_general(w) else 0xBA, 0x2B)
	hooks.text(0xAD, 0xA, [v[1]])
	hooks.wait()
	var code := p1m3_grade(w, rng, false)
	if w.fix_bugs:                    # (M36: 0x82 with 13 or so through, its groups counted twice)
		code = 0x80 if _p1m3_general(w) else 0x83
	w.set_ds8(A + 0xF2, code)


## 25 units through: the call, the end
static func _p1m3_overrun(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	w.set_ds8(A + 0xF2, 0x82)
	var v := _p1m3_voice(w, _p1m3_squad(w, rng))
	if v.is_empty():
		return
	hooks.talk(0x19, 0xA)
	hooks.text(0xB8, 0xA)
	hooks.talk(v[0], 0x2B, 0)
	hooks.text(0xB9, 0x2B, [["num", _p1m3_through(w)]])
	hooks.text(0xBA, 0xA)
	hooks.text(0xAD, 0x2B, [v[1]])
	hooks.wait()
	w.set_ds8(A + 0xF2, p1m3_grade(w, rng, false))


## the column at the drop point: off by the west edge (counted, into group g + 10), or turned
## back by the east one (rules._p1m3_pass)
static func _p1m3_pass(w: Pd2World) -> void:
	for g in range(23, 32):
		if not G(w, g, 5) or not _p1m3_at_drop(w, g):
			continue
		var t := g + 10
		var gone := 0
		var off := 0
		var stay := 0
		for i in 16:
			var k := G(w, g, 6 + i)
			if k == 0xFF or not w.ub(k, 0) & 8:
				continue
			if not AdvScripts.in_play(w, k):
				gone += 1
				continue
			var o := w.ub(k, 3)
			var x := w.sb(k, 9)
			if o & 0xF == 2:
				stay += 1
				continue
			if (x > 2 or o & 0xF == 8) and (o != 0x66 or x != 0x46 - (w.sb(k, 0xA) & 1)):
				continue
			Action.take_off_map_pc98(w, k)
			if x > 2:
				off += 1
				continue
			var n := _p1m3_through(w)
			if n < 0x1E:
				w.set_ds8(A + 0x8A, (w.ds8(A + 0x8A) & 0xC1) | n + 1 << 1)
			var at_ := 35 * t + 6 + G(w, t, 5)
			setG(w, at_ / 35, at_ % 35, k)
			setG(w, t, 5, G(w, t, 5) + 1)
			setG(w, g, 6 + i, 0xFF)
			setG(w, g, 5, G(w, g, 5) - 1)
			set_st(w, t, 2, 2)
			_p1m3_spot(w, t, G(w, g, 0x16), G(w, g, 0x17))
			setG(w, t, 0x22, 0)
			setG(w, t, 0x1C, 0)
		if off:
			_orb(w, 0x42 + 2 * g, 0x40)
		if G(w, g, 5) == stay + off + gone and _p1m3_at_drop(w, t):
			set_st(w, t, 2, 0)
			_p1m3_spot(w, t, 8, 5)
		elif G(w, g, 5) == gone + off:
			set_st(w, g, 2, 0)
			_p1m3_spot(w, g, 0xA, 4)


## everyone of the enemy at a halt: call on them to surrender? (rules._p1m3_truce)
static func _p1m3_truce(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	if w.ds8(A + 0x82) & 0x41 or _p1m3_general(w):
		return
	var foes := range(0x28, 0x94).filter(func(k: int) -> bool: return AdvScripts.in_play(w, k))
	if foes.is_empty() or foes.any(func(k: int) -> bool: return w.ub(k, 3) & 0xF != 2):
		return
	var mine := range(0x28).any(func(k: int) -> bool: return AdvScripts.in_play(w, k) and w.ub(k, 0x36) == 0)
	if 0x64 in foes and mine and hooks.agree(0xA2, [], 2) == 0:
		_orb(w, 0x82, 1)
		w.crew[38 * Pd2World.CREW + 4] = 0xFE                      # (DS:0x51E: the general's crew record)
		_p1m3_truce_talk(w, rng, hooks)
		if w.fault != "":
			return
		for k in range(0x28, 0x94):
			if AdvScripts.in_play(w, k):
				w.setb(k, 3, 0xFF)
	_p1m3_hours(w)


static func _texts(hooks: AdvScripts.Hooks, first: int, last: int, ours: Array) -> void:
	for m in range(first, last + 1):
		hooks.text(m, 0xA if m in ours else 0x2B)


static func _p1m3_truce_talk(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := _p1m3_squad(w, rng)
	var v := _p1m3_voice(w, s)
	if v.is_empty():
		return
	var c: int = s[0] if s else 0
	var second: int = s[3] if s else -1
	hooks.talk(v[0], 0xA)
	hooks.text(0xE8, 0xA)
	hooks.text(0xE9, 0xA)
	hooks.talk(0x1C, 0x2B, 0)
	_texts(hooks, 0xEA, 0xFD, [0xEC, 0xEF, 0xF3, 0xF4, 0xF5, 0xFA, 0xFD])
	var call := []
	if second != -1:
		hooks.talk(s[2], 0x2B, 0)
		# ovseg 2 0x2700, the given name for crews 1, 2, 4, 13 and 17, else the family name; 0x2733 the other
		var rank := c == 0 or c < 0x10 and second >= 0x10
		var given := (c in [1, 2, 4, 0xD, 0x11]) == rank
		var name_ := ["name2", c] if not given else ["name", c] if c < 38 else ["name2", c - 38]
		if rank:
			hooks.text(0xFE, 0x2B, [name_, ["rank", w.cb(c, 0xE) & 0x1F]])
		else:
			hooks.text(0xFF, 0x2B, [name_])
		hooks.text(0x100, 0xA)
	else:
		call = _p1m3_group_call(w, s) if s else ["call", null]
		hooks.wait(2)
		hooks.talk(0x18, 0x1B, 0)
		hooks.talk(0x10, 0x1B, 1)
		hooks.text(0x101, 0x1B, [call])
		hooks.text(0x102, 0xA, [call])
		hooks.text(0x103, 0x1B)
		hooks.text(0x104, 0xA)
		hooks.wait(1)
		hooks.text(0x105, 0xA)
	hooks.talk(0x1C, 0x2B, 0)
	_texts(hooks, 0x110, 0x114, [0x111, 0x114])
	hooks.wait(2)
	if second != -1:
		hooks.text(0x115, 0xA)
		hooks.talk(s[2], 0x2B, 0)
		hooks.text(0x116, 0x2B)
	else:
		hooks.talk(0x18, 0x1B, 0)
		hooks.talk(0x10, 0x1B, 1)
		hooks.text(0x117, 0x1B, [call])
		hooks.text(0x118, 0x1B)
		hooks.text(0x116, 0xA)
	hooks.wait()


## a wall with its five charges laid: blow it up?
static func _p1m3_walls(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	for s in [1, 6, 11]:
		if _p1m3_blown(w, s) or range(5).any(func(i: int) -> bool: return not w.ds8(A + 0x4E + 2 * (s + i)) & 0x40):
			continue
		hooks.scroll(P1M3_SITES[s + 3].x, P1M3_SITES[s + 3].y)
		if hooks.agree(0xAA, [], 1) != 0:
			continue
		hooks.refresh()                            # (the explosions' record: 0x2FF0)
		for i in 5:
			var p: Vector2i = P1M3_SITES[s + i]
			AdvScripts.explosion(w, hooks, p.x, p.y)
		_p1m3_patch(w, s, hooks)
		_p1m3_bury(w, s, hooks)
		_orb(w, 0x4E + 2 * s, 1)


## turn 0x6F of the day, the general not found: which machine he is in; the units through
static func _p1m3_news(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := _p1m3_squad(w, rng)
	if w.fault != "":
		return
	if not _p1m3_general(w) and w.start_time + w.mission_turn & 0xFFFF == 0x6F and s:
		var v := _p1m3_voice(w, s)
		hooks.talk(0x18, 0xA)
		hooks.text(0x117, 0xA, [v[1]])
		hooks.talk(v[0], 0x2B, 0)
		hooks.text(0x10A, 0x2B, [v[1]])
		hooks.text(0xBD, 0xA)
		hooks.text(0xAD, 0x2B, [v[1]])
		if range(0x58, 0x70).any(func(k: int) -> bool: return w.ub(k, 0) & 1 != 0):
			hooks.text(0xBE, 0x2B)
			hooks.text(0xBF, 0xA)
			hooks.text(0xAD, 0x2B, [v[1]])
		hooks.wait()
	hooks.line2(0x10F, [["num", _p1m3_through(w)]])


## a wall blown up with a unit of the column before it (rules._p1m3_cut)
static func _p1m3_cut(w: Pd2World) -> void:
	var hit := false
	for g in range(23, 32):
		if G(w, g, 5) and _p1m3_at_drop(w, g):
			for k in members(w, g):
				var x := w.sb(k, 9)
				if AdvScripts.in_play(w, k) and (_p1m3_blown(w, 1) and x < 0x20 or _p1m3_blown(w, 6) and x < 0x32
						or _p1m3_blown(w, 11)):
					hit = true
	if not hit:
		return
	w.set_ds8(A + 0x51, (w.ds8(A + 0x51) & 0xF0) | 1)
	_orb(w, 0x86, 1)
	w.set_ds8(A + 0xF1, 2)
	for g in range(23, 32):
		if not G(w, g, 5) or _p1m3_back(w, g):
			continue
		if Pd2World.s8(G(w, g, 0x16)) < w.fire_point.x and Pd2World.s8(G(w, g, 0x17)) >= w.fire_point.y:
			continue
		var here := _p1m3_at_drop(w, g)
		if members(w, g).any(func(k: int) -> bool:
				return (not here or not w.ub(k, 0) & 8 or AdvScripts.in_play(w, k)) and AdvScripts.unit_class(w, k) == 0):
			continue
		_orb(w, 0x42 + 2 * g, 0x40)
		if not here:                               # (+0x1A stays: kept)
			setG(w, g, 0x18, G(w, g, 0x16))
			setG(w, g, 0x19, G(w, g, 0x17))
			setG(w, g, 0x1B, G(w, g, 0x17))
			set_st(w, g, 2)
			setG(w, g, 0x22, 0)
			setG(w, g, 0x1C, 0)


static func _p1m3_halt(w: Pd2World, k: int) -> void:
	w.setb(k, 3, 0x22)
	w.setb(k, 7, w.ub(k, 9))
	w.setb(k, 8, w.ub(k, 0xA))


static func _p1m3_east(w: Pd2World, rng: Pd2Random, k: int) -> void:
	w.setb(k, 8, rng.r16(3) + 0xC)
	w.setb(k, 7, 0x46 - (w.ub(k, 8) & 1))


## 0x2808, 0x297C, 0x2A9E: what a group's units do with the walls blown up, wall by wall
static func _p1m3_turn_back(w: Pd2World, rng: Pd2Random, g: int) -> void:
	var b1 := _p1m3_blown(w, 1)
	var b6 := _p1m3_blown(w, 6)
	var b11 := _p1m3_blown(w, 11)
	var live := members(w, g)
	if b1:
		for k in live:
			if not AdvScripts.in_play(w, k) or w.ub(k, 3) & 0xF == 0xF:
				continue
			if not _p1m3_moves(w, k):
				_p1m3_halt(w, k)
				continue
			w.setb(k, 3, 0x66)
			if w.sb(k, 9) <= 0x18:
				w.setb(k, 7, 1)
				w.setb(k, 8, 0x34)
			if AdvScripts.unit_class(w, k) and w.sb(k, 9) >= 0x18:
				_p1m3_east(w, rng, k)
	for t in [[b6, 0x2A, b1, 0x18, 0x2A, b11, 0x2A, 0x39], [b11, 0x3A, b1, 0x18, 0x3A, b6, 0x2A, 0x3A]]:
		if not t[0]:
			continue
		for k in live:
			if not AdvScripts.in_play(w, k) or w.ub(k, 3) >> 4 == 2 or w.ub(k, 3) & 0xF == 0xF:
				continue
			if _p1m3_moves(w, k):
				w.setb(k, 3, 0x66)
				if not AdvScripts.unit_class(w, k):
					continue
				var x := w.sb(k, 9)
				if x >= t[1]:
					_p1m3_east(w, rng, k)
				if not (t[2] and x >= t[3] and x <= t[4] or t[5] and x >= t[6] and x <= t[7]):
					continue
			_p1m3_halt(w, k)


## 0x3195: the truce over: the machines at a halt arm themselves, or stand by when their rounds
## reach far enough (res 4F0:3C0 above 4)
static func _p1m3_truce_over(w: Pd2World) -> void:
	_orb(w, 0x86, 0x40)
	for k in range(0x28, 0x94):
		if w.ub(k, 3) & 0xF != 0xF or not AdvScripts.in_play(w, k):
			continue
		var reach := 0
		for s in 6:
			var o := w.ub(k, 0x10 + 2 * s)
			if w.ub(k, 0xF + 2 * s) != 0xFF and o >> 4 & 3 != 2:
				reach += Item._pc98_table_byte(w, Item.PC98_AMMO + 4 + 11 * Pd2World.s8(Flight.ub(w, k, 0x1B + 2 * (o & 0xF))))
		w.setb(k, 3, 0x22 if reach & 0xFF > 4 else 0x11)


static func _p1m3_truce_on(w: Pd2World) -> bool:
	return w.ds8(A + 0x82) & 1 != 0 and not w.ds8(A + 0x86) & 0x40


## the truce's end: the general found, the relief here, or a machine at a halt destroyed
static func _p1m3_truce_ends(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	if _p1m3_truce_on(w) and _p1m3_general(w):
		var v := _p1m3_voice(w, _p1m3_squad(w, rng))
		if v.is_empty():
			return
		hooks.talk(v[0], 0xA)
		hooks.text(0x125, 0xA)
		hooks.text(0x126, 0xA)
		hooks.talk(0x1C, 0x2B, 0)
		_texts(hooks, 0x127, 0x12C, [0x128, 0x12A])
		hooks.wait()
		_p1m3_truce_over(w)
	if _p1m3_truce_on(w) and not _p1m3_general(w) and (st45(w, 42) == 2 or st45(w, 43) == 2):
		var v := _p1m3_voice(w, _p1m3_squad(w, rng))
		if v.is_empty():
			return
		hooks.talk(0x1C, 0xA)
		hooks.text(0x119, 0xA)
		hooks.talk(v[0], 0x2B, 0)
		_texts(hooks, 0x11A, 0x124, [0x11B, 0x11D, 0x11E, 0x11F, 0x121, 0x123, 0x124])
		hooks.wait()
		_p1m3_truce_over(w)
	if _p1m3_truce_on(w) and range(0x28, 0x94).any(func(k: int) -> bool:
			return w.ub(k, 0) & 0xD == 0xD and w.ub(k, 3) & 0xF == 0xF and not w.ub(k, 0xD)):
		squad_speakers(w, rng)
		hooks.talk(0x1C, 0xA)
		hooks.text(0x119, 0xA)
		hooks.text(0x12D, 0xA)
		hooks.wait()
		_p1m3_truce_over(w)


## the player's helicopter groups waiting on the ground, at their hour (+0x20 = 2) or past it (1):
## leave?
static func _p1m3_take_off(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	for g in 23:
		var hour := G(w, g, 0x20)
		if not G(w, g, 5) or type_of(w, g) != 0x60 or st45(w, g) != 2 or st67(w, g) != 2 or not hour in [1, 2]:
			continue
		var l := members(w, g)
		if not l.is_empty():
			hooks.scroll(w.sb(l[0], 9), w.sb(l[0], 0xA))
		if hooks.agree(0xB2 if hour == 2 else 0xB3, [["call", G(w, g, 1)]], 1) == 0:
			setG(w, g, 0x20, 0)
			set_st(w, g, 2, 1)
		elif hour == 1:
			setG(w, g, 0x20, 2)


## nobody to wait for: the end (rules._p1m3_left)
static func _p1m3_left(w: Pd2World) -> bool:
	var h := []
	for g in range(12, 23):
		if G(w, g, 5) and type_of(w, g) == 0x60:
			h.append(st45(w, g))
	if 2 in h or range(254).any(func(k: int) -> bool:
			return w.ub(k, 0x36) == 0 and w.ub(k, 0) & 5 == 4 and w.ub(k, 0xD) and w.ub(k, 9) != 0xFF):
		return false
	if not 3 in h and [0, 2, 4].any(func(g: int) -> bool: return not st45(w, g) and G(w, g, 5)):
		return false
	return true


## ten turns before the relief: headquarters' warning
static func _p1m3_relief_call(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	if not w.ds8(A + 0x82) & 1 or w.mission_turn + 0xA & 0xFFFF != g16(w, 42, 0x1D) & 0xFFFF:
		return
	var s := _p1m3_squad(w, rng)
	if s.is_empty():
		return
	var n := 0
	for g in range(33, 42):
		n += G(w, g, 5)
	var call := _p1m3_group_call(w, s)
	if w.fault != "":
		return
	hooks.talk(0x18, 0xA)
	hooks.text(0x117, 0xA, [call])
	hooks.talk(s[1], 0x2B, 0)
	hooks.text(0x10A, 0x2B, [call])
	hooks.text(0x10B, 0xA)
	hooks.text(0x10C if _p1m3_general(w) else 0x10E, 0x2B, [["num", n]])
	if _p1m3_general(w):
		hooks.talk(0x19, 0xA)
	hooks.text(0x10D, 0xA)
	hooks.text(0xAD, 0x2B, [call])
	hooks.wait()


## 0x2658: the column's groups at (9, 5) take their places on the road (MAP_CHG.PCK's entry 5, 12
## hexes a column) by +0x1C; a column taken, or the 0th: all on (69, 13)
static func _p1m3_places(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	hooks.map_file(5)
	var d: PackedByteArray = w.map_chg[5]
	var used := {}
	for g in range(23, 32):
		if not G(w, g, 5) or st45(w, g) == 3 or not at(w, g, 0x16, 9, 5):
			continue
		var n := 15 - G(w, g, 0x1C) / 10
		if n < 0 or n == 15:                       # past the list of 15: a stack byte, then hexes past the file
			if not w.safe_hit("P24", "Part 1 mission 3: a column past the road"):
				w.fault = "0x2717: a column past the list"
				return
			n = 0
		var free := n != 0 and not used.has(n)
		used[n] = true
		var o := n * 24
		for k in members(w, g):
			if free:
				if o + 2 > d.size():
					w.fault = "0x2796: past the file"
					return
				put(w, k, d[o], d[o + 1])
				duty(w, k, true)
				o += 2
			else:
				put(w, k, 0x45, 0xD)
		set_st(w, g, 2, 0)
		setG(w, g, 0x22, 0)
		_p1m3_spot(w, g, G(w, g, 0x16), G(w, g, 0x17))


## the script's first call (rules._p1m3_start)
static func _p1m3_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	if G(w, 6, 5):
		for i in range(15, -1, -1):
			var k := G(w, 6, 6 + i)
			if k != 0xFF:
				w.set_ucrew(k, 4, 0xF)
				w.setb(k, 0, w.ub(k, 0) & 0xFB)
				Action.group_drop_player_pc98(w, 6, k)
	w.set_ds8(A + 0x4E, (w.ds8(A + 0x4E) & 0xC1) | (w.mission_turn & 0x1F) << 1)
	var first := 5
	var landed := false
	for g in [0, 2, 4]:
		if not G(w, g, 5):
			continue
		if first == 5:
			first = g
		if type_of(w, g) == 0x70:
			landed = true
			for k in members(w, g):
				put(w, k, 0xD, 3)
			set_st(w, g, 2, 0)
			_p1m3_spot(w, g, w.fire_point.x, w.fire_point.y)
	w.set_ds8(A + 0x4F, (w.ds8(A + 0x4F) & 0xF) | first << 4)
	for _i in G(w, 0, 5):
		rng.r16(100)
	var n := rng.r16(3) * 10
	for g in range(24, 32):
		setG(w, g, 0x1C, G(w, g, 0x1C) + n)
	AdvScripts.group_scan_pc98(w)
	if not landed:
		AdvScripts._speech_window(w, rng, hooks, 3)
	_p1m3_places(w, hooks)
	if w.fault == "":
		_orb(w, 0x4E, 1)


static func p1m3_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1:
		var mine := range(254).any(func(k: int) -> bool: return w.sb(k, 0x36) < 2 and AdvScripts.in_play(w, k))
		var foes := false
		for g in range(23, 44):
			if G(w, g, 5):
				for k in members(w, g):
					foes = foes or g < 31 and not _p1m3_back(w, g) and not w.ub(k, 0) & 8 or AdvScripts.in_play(w, k)
		var s := _p1m3_squad(w, rng)
		if w.fault != "":
			return 0
		if not mine:
			w.set_ds8(A + 0xF2, p1m3_grade(w, rng, true))
			return 0
		if not foes and _p1m3_through(w) < 0x19:
			_p1m3_cleared(w, rng, s, hooks)
			return 0
		_p1m3_alarm(w)
		if _p1m3_through(w) >= 0x19:
			_p1m3_overrun(w, rng, hooks)
			return 0
	if stage == 0:
		w.mission_turn = w.mission_turn + 1 & 0xFFFF
		p1m3_speech(w, rng, hooks)
		_p1m3_pass(w)
		_p1m3_truce(w, rng, hooks)
		if w.fault == "":
			_p1m3_walls(w, hooks)
			_p1m3_news(w, rng, hooks)
	elif stage == 1:
		if _p1m3_blown(w, 1) or _p1m3_blown(w, 6) or _p1m3_blown(w, 11):
			if not w.ds8(A + 0x51) & 0xF:
				_p1m3_cut(w)
			if w.ds8(A + 0x51) & 0xF == 1:
				for g in range(23, 32):
					if G(w, g, 5) and _p1m3_at_drop(w, g):
						_p1m3_turn_back(w, rng, g)
		_p1m3_truce_ends(w, rng, hooks)
		if w.fault != "":
			return 0
		_p1m3_take_off(w, hooks)
		if _p1m3_left(w):
			w.set_ds8(A + 0xF2, p1m3_grade(w, rng, false))
			return 0
		_p1m3_relief_call(w, rng, hooks)
	if w.fault == "" and not w.ds8(A + 0x4E) & 1:
		_p1m3_start(w, rng, hooks)
	return 0


static func p1m3_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, p1m3_grade(w, rng, true))
	return 0


## 0x225C: a wall's place, its wall standing: lay the charge? 21-35 (-2: no, or laid already); site
## 16: 16; elsewhere -1
static func p1m3_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks, _rng: Pd2Random = null) -> int:
	var s := P1M3_SITES.rfind(pos(w, u))
	if s == 16:
		return -1 if _p1m3_blown(w, 16) else 16
	if s < 1 or _p1m3_blown(w, 1 if s < 6 else 6 if s < 11 else 11):
		return -1
	if w.ds8(A + 0x4E + 2 * s) & 0x40:
		hooks.line2(0xA8)
		return -2
	if hooks.ask(0xA7) != 1:
		return -2
	_orb(w, 0x4E + 2 * s, 0x40)
	return s + 0x14


static func p1m3_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for s in [1, 6, 11, 16]:
		if _p1m3_blown(w, s):
			_p1m3_patch(w, s, hooks)
	return 0


static func p1m3_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	if Pd2World.s8(w.bombs[4 * i + 3]) == 16:
		_p1m3_patch(w, 16, hooks)
		_orb(w, 0x6E, 1)
	return 0


# --- mission 4 (TACTICS1 ovseg 26; rules.py "part 1, mission 4") ---

const P1M4_BRIDGES := [Vector2i(54, 36), Vector2i(54, 35), Vector2i(53, 37), Vector2i(55, 34), Vector2i(53, 38),
		Vector2i(55, 33), Vector2i(52, 39), Vector2i(49, 45), Vector2i(50, 44), Vector2i(49, 46), Vector2i(50, 43),
		Vector2i(48, 47), Vector2i(51, 42), Vector2i(48, 48)]        # DS:0x94B0, seven a bridge


## a byte past unit u's start, whatever record it falls in
static func _unit_put(w: Pd2World, u: int, o: int, v: int, keep := 0) -> void:
	var i := Pd2World.UNIT * u + o
	if i < 0 or i >= w.units.size():
		w.fault = "a write past the units"
		return
	w.units[i] = w.units[i] & keep | v & 0xFF & ~keep


## res 7E4:D96, 12A6, 1334: slot s's launcher, its pocket's round and count (n -1: the launcher alone);
## the pocket is +0x10's low nibble, 12 to 15 past the pockets (kept)
static func _slot_load(w: Pd2World, u: int, s: int, launcher: int, ammo: int, n: int) -> void:
	if u < 0xFE:
		w.setb(u, 0xF + 2 * s, launcher)
	if n < 0:
		return
	var p := 2 * (w.ub(u, 0x10 + 2 * s) & 0xF)
	_unit_put(w, u, 0x1B + p, ammo)
	if u < 0xFE:
		_unit_put(w, u, 0x1C + p, n, 0xC0)


static func _p1m4_through(w: Pd2World) -> int:
	return (w.ds8(A + 0x76) >> 1) & 0x1F


## ovseg 2 0x2700 / 0x2733 (crew): the name shown, or the other one; the second table lies behind the first
static func _name(w: Pd2World, c: int, other := false) -> Array:
	if c < 0 or c >= 64:
		w.fault = "a name outside the tables"
		return ["name", null]
	if (c in [1, 2, 4, 0xD, 0x11]) == other:
		return ["name2", c]
	return ["name", c] if c < 38 else ["name2", c - 38]


## 0x13AC: who speaks for Sugar (groups 6 and 8): [crew, face], a face of null with nobody there
static func _p1m4_sugar(w: Pd2World, rng: Pd2Random) -> Array:
	var a := group_speakers(w, rng, 6)
	var b := group_speakers(w, rng, 8)
	a = [-1, null] if a.is_empty() else a.slice(0, 2)
	b = [-1, null] if b.is_empty() else b.slice(0, 2)
	for c in [0, 1, 7, 0x10]:
		if c == a[0]:
			return a
		if c == b[0]:
			return b
	return b if b[0] != -1 and a[0] > b[0] else a


static func _face(w: Pd2World, f: Variant) -> int:
	if f == null:
		if not w.safe_hit("P7", "Part 1 talk: nobody in play to answer"):
			w.fault = "nobody of the group to answer (local not set)"
		return 0
	return f


## the members of groups 23-40, in play or all: f(group, slot, unit), read as they lie when reached
static func _p1m4_each(w: Pd2World, playing: bool, f: Callable) -> void:
	for g in range(23, 41):
		if G(w, g, 5):
			for j in 16:
				var k := G(w, g, 6 + j)
				if k != 0xFF and (not playing or AdvScripts.in_play(w, k)):
					f.call(g, j, k)


## 0x11E0: the bridge's patch, not redrawn; with blow what stands on it (classes 0 and 1) destroyed, what
## that carried after it, and its charges gone
static func _p1m4_patch(w: Pd2World, hooks: AdvScripts.Hooks, s: int, blow: bool) -> void:
	for r in AdvScripts._patch_records(w, s + 0x33, hooks):
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])
		if blow:
			var u := AdvScripts.occ(w, r[0], r[1])
			if u != -1 and AdvScripts.unit_class(w, u) < 2:
				Action.destroy_pc98(w, u)
				u = AdvScripts.occ(w, r[0], r[1])
				if u != -1:
					Action.destroy_pc98(w, u)
	if blow:
		for i in 15:
			if Pd2World.s8(w.bombs[4 * i + 3]) == s:
				w.bombs[4 * i] = 0xFF
				w.bombs[4 * i + 2] = 0


## 0x18FB: the enemy's charge on a bridge counts down; at 0 it goes off
static func _p1m4_countdown(w: Pd2World, s: int, hooks: AdvScripts.Hooks) -> void:
	var a := A + 0x4E + 2 * s
	AdvScripts.set5(w, a, (w.ds8(a) >> 1) - 1)
	if w.ds8(a) & 0x3E:
		return
	hooks.refresh()
	var first := 7 * (s - 7)
	hooks.scroll(P1M4_BRIDGES[first].x, P1M4_BRIDGES[first].y)
	for i in 7:
		var p: Vector2i = P1M4_BRIDGES[first + i]
		AdvScripts.explosion(w, hooks, p.x, p.y)
	_p1m4_patch(w, hooks, s, true)
	_orb(w, 0x4E + 2 * s, 1)


## nobody left on the map: Sugar, close by, calls once and turns back
static func _p1m4_no_answer(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var near := [7, 9].any(func(g: int) -> bool: return st45(w, g) == 1 and at(w, g, 0x16, 3, 3) and G(w, g, 0x1C) <= 0x5A)
	if not near or not w.ds8(A + 0x52) & 1:
		return
	var face := _face(w, _p1m4_sugar(w, rng)[1])
	if w.fault != "":
		return
	var who := ["call", w.ds8(A + 0x4F) & 0xF]
	hooks.talk(face, 0x2A, 0)
	hooks.talk(6, 0x2A, 1)
	hooks.text(0xAF, 0x2A, [who, who])
	hooks.text(0xB0, 0x2A)
	hooks.wait()
	for g in [6, 8]:
		if G(w, g, 5):
			set_st(w, g + 1, 3, 0)
	_orb(w, 0x5A, 1)


## headquarters' two at the bottom
static func _p1m4_command(hooks: AdvScripts.Hooks, msg: int, who: Array) -> void:
	hooks.talk(0x18, 0x1B, 0)
	hooks.talk(0x10, 0x1B, 1)
	hooks.text(msg, 0x1B, who)


static func _lines(hooks: AdvScripts.Hooks, l: Array) -> void:
	for i in l.size() / 2:
		hooks.text(l[2 * i], l[2 * i + 1])


## 0x1435 / 0x17AD: the squad lost, the valley held or not
static func _p1m4_beaten(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, won: bool) -> void:
	var speaker: Variant = _p1m4_sugar(w, rng)[1]
	var who := ["call", w.ds8(A + 0x4F) & 0xF]
	_p1m4_command(hooks, 0xB1, [who, who])
	var back := w.ds8(A + 0x5A) & 1 and G(w, 6, 0x16) != 0xFF and (G(w, 6, 0x17) != 0xFF or not won)
	if w.ds8(A + 0x52) & 1 and (st45(w, 6) != 2 or back):
		var face := _face(w, speaker)
		if w.fault != "":
			return
		hooks.talk(face, 0xA)
		_lines(hooks, [0xB2, 0xA, 0xB3, 0x1B, 0xB4, 0x1B, 0xB5, 0xA] if won else [0xBB, 0xA, 0xBC, 0x1B, 0xBD, 0x1B])
	else:
		hooks.text(0xB6 if won else 0xBE, 0x1B)
		hooks.talk(8, 0xA)
		_lines(hooks, [0xB7, 0xA, 0xB8, 0xA, 0xB9, 0xA, 0xBA, 0x1B] if won else [0xBF, 0xA, 0xC0, 0xA, 0xC1, 0xA, 0xC2, 0x1B])
	hooks.wait()
	w.set_ds8(A + 0xF2, 0x83 if won else 0x82)


## 0x159E / 0x1696: the valley empty (0x80), or more than ten through (0x82)
static func _p1m4_end(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, won: bool) -> void:
	var s := _squad(w, rng)
	if s.is_empty():
		return
	var who: Array = s[1]
	_p1m4_command(hooks, 0xCD if won else 0xB1, [who] if won else [who, who])
	hooks.talk(s[0], 0xA)
	hooks.text(0xC3, 0xA, [who])
	if won:
		_lines(hooks, [0xC9, 0x1B, 0xCA, 0x1B])
		hooks.text(0xCB, 0xA, [who])
	else:
		_lines(hooks, [0xC4, 0x1B, 0xC5, 0x1B, 0xC6, 0xA, 0xC7, 0x1B, 0xC8, 0xA])
	hooks.wait()
	w.set_ds8(A + 0xF2, 0x80 if won else 0x82)


## the first enemy of each group on the north bank lays a charge, on the first bridge, then the second:
## four turns; reported once, unless the player's own is on a bridge
## (M35: the second bridge's asks for the first one's bank again; its own is x 48-67, y from 48)
static func _p1m4_charges(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var done := {}
	_p1m4_each(w, true, func(g: int, _j: int, k: int) -> void:
		var p := pos(w, k)
		var first := p.x >= 0x37 and p.y >= 0x22 and p.y <= 0x2E
		var second := p.x >= 0x30 and p.x <= 0x43 and p.y >= 0x30 if w.fix_bugs else first
		if g in done:
			return
		for a in [A + 0x5C, A + 0x5E]:
			if (first if a == A + 0x5C else second) and not w.ds8(a) & 0x40:
				w.set_ds8(a, w.ds8(a) & 1 | 0xC8)
				done[g] = true
				return)
	for s in [7, 8]:
		if w.ds8(A + 0x4E + 2 * s) & 0x41 == 0x40:
			_p1m4_countdown(w, s, hooks)
	if w.ds8(A + 0x64) & 1 or w.ds8(A + 0x5C) & 0x81 != 0x80 and w.ds8(A + 0x5E) & 0x81 != 0x80:
		return
	for i in 15:
		if w.bombs[4 * i + 3] in [7, 8]:
			return
	var s := squad_speakers(w, rng)
	var face: int = _face(w, null) if s.is_empty() else s[1]
	if w.fault != "":
		return
	hooks.talk(face, 0xA)
	hooks.text(0xCF, 0xA)
	hooks.text(0xCE if s.is_empty() or s[3] == -1 else 0xD0, 0xA)
	_orb(w, 0x64, 1)
	hooks.wait()


## a helicopter's arms made up again: with rounds 0 (the computer's turn) or 1 (after the player's)
static func _p1m4_arm(w: Pd2World, k: int, rng: Pd2Random, n: int) -> void:
	_slot_load(w, k, 1, 0x10, 0x1C, 1)
	if w.ub(k, 0xC) == 0x1D:                      # (the launcher, then the pocket's round: kept)
		var big := w.ub(k, 0x1B + 6 if n else 0xF + 6) == 0x20
		_slot_load(w, k, 0, 0x10 if big else 0x16, 0x1C if big else 0x2A, n)
	elif w.ub(k, 0xC) == 0x1E:
		var two := w.ub(k, 0x1B) == 3
		_slot_load(w, k, 0, 0x17 if two else 0x3A, 0x2B if two else 0x48, n)
		_slot_load(w, k, 2, 0x4A if two else 0x16, 0, -1)
		if n == 0 or rng.r16(2):
			_slot_load(w, k, 2, 0x4A if two else 0x16, 0x5A if two else 0x2A, n)


## the enemy's orders along the valley: 0 to 1, 1 to 2, then 3 (groups 26 on) or 4; no target
static func _p1m4_course(w: Pd2World) -> void:
	_p1m4_each(w, true, func(g: int, _j: int, k: int) -> void:
		var p := pos(w, k)
		var o := w.ub(k, 4) & 0xF
		if o == 0 and p.x <= 0x12 and p.y >= 0x1C and p.y <= 0x20:
			o = 1
		elif o == 1 and p.x >= 0x10 and p.x <= 0x19 and p.y >= 0x24 and p.y <= 0x2A:
			o = 2
		elif o == 2 and p.x >= 0x27 and p.x <= 0x2C and p.y >= 0x22 and p.y <= 0x28:
			o = 3 if g >= 26 else 4
			_orb(w, 0x52, 0x40)
		else:
			return
		w.setb(k, 4, w.ub(k, 4) & 0xF0 | o)
		w.setb(k, 7, 0)
		w.setb(k, 8, 0))


## Sugar calls: its shuttles set off for the drop point
static func _p1m4_relief(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	for g in [7, 9]:
		if G(w, g, 5):
			for f in [0x16, 0x18]:
				setG(w, g, f, 1)
				setG(w, g, f + 1, 0)
			setG(w, g, 0x1A, w.ds8(A + 0x95))
			setG(w, g, 0x1B, w.ds8(A + 0x97))
			set_st(w, g, 1, 0)
			setG(w, g, 0x22, 0)
			setG(w, g, 0x1C, 0)
	for g in [6, 8]:
		if G(w, g, 5):
			for k in members(w, g):
				_unit_put(w, k, 0, 4, 0xFB)
	var sugar := _p1m4_sugar(w, rng)
	var c: int = sugar[0]
	var face := _face(w, sugar[1])
	var s := squad_speakers(w, rng)
	var mine := 64
	var mface := 0
	var g := w.ds8(A + 0x4F) & 0xF
	if s.is_empty() or s[0] < 0 or s[0] >= 64:
		if not w.safe_hit("P7", "Part 1 talk: nobody in play to answer"):
			w.fault = "nobody of groups 0, 2, 4 to answer (locals not set)"
	else:
		mine = s[0]
		mface = s[1]
		g = w.cb(mine, 5)
	if w.fault != "":
		return
	w.set_ds8(A + 0x52, w.ds8(A + 0x52) & 0x7F | (g & 1) << 7)
	hooks.talk(face, 0x2A, 0)
	hooks.talk(6, 0x2A, 1)
	hooks.text(0xA0, 0x2A, [["call", g]])
	hooks.talk(mface, 0xB)
	if c == 0:
		hooks.text(0xA1, 0xB)
		if mine < 64:
			hooks.text(0xA2, 0x2A, [_name(w, mine, true)])
		_lines(hooks, [0xA3, 0x2A, 0xA4, 0xB])
	elif mine == 0 or c >= 0x10 and mine < 0x10:
		hooks.text(0xA5, 0xB, [_name(w, c, true)])
		hooks.text(0xA6, 0x2A, [_name(w, mine), ["rank", w.cb(mine, 0xE) & 0x1F]])
		_lines(hooks, [0xA7, 0x2A, 0xA8, 0xB])
	elif c < 0x10 and mine < 0x10:
		hooks.text(0xA5, 0xB, [_name(w, c, true)])
		_lines(hooks, [0xA9, 0xB, 0xAA, 0x2A, 0xAB, 0xB, 0xAC, 0x2A, 0xAD, 0xB, 0xAE, 0x2A])
	hooks.wait()
	_orb(w, 0x52, 1)


## an enemy on the east or south edge is through: into group 41 (42 past 16), counted to 20
static func _p1m4_out(w: Pd2World) -> void:
	_p1m4_each(w, true, func(g: int, j: int, k: int) -> void:
		var p := pos(w, k)
		if p.x < 0x45 - (p.y & 1) and p.y < 0x45:
			return
		Action.take_off_map_pc98(w, k)
		var t := 41 if G(w, 41, 5) < 0x10 else 42
		if not G(w, t, 5):
			for f in [[0x16, 5], [0x17, 4], [0x18, 5], [0x19, 4], [0x1A, 5], [0x1B, 0xE], [0x21, 0xF0]]:
				setG(w, t, f[0], f[1])
			setG(w, t, 2, G(w, t, 2) & 0xC1 | 0x10)
		setG(w, t, 6 + G(w, t, 5), k)
		setG(w, t, 5, G(w, t, 5) + 1)
		setG(w, g, 6 + j, 0xFF)
		setG(w, g, 5, G(w, g, 5) - 1)
		var n := _p1m4_through(w) + 1
		if n <= 0x14:
			AdvScripts.set5(w, A + 0x76, n))


## the crews lent to the encirclement (n of them) are Sugar's; each enemy starts with n x n + 0-9 less
static func _p1m4_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	AdvScripts.group_scan_pc98(w)
	AdvScripts._speech_window(w, rng, hooks, 4)
	_orb(w, 0x4E, 1)
	AdvScripts.set5(w, A + 0x4E, w.mission_turn)
	w.set_ds8(A + 0x4F, w.ds8(A + 0x4F) & 0xF0 | (0 if G(w, 0, 5) else 2))
	var lent := range(64).filter(func(c: int) -> bool: return w.cb(c, 2) == 0 and w.cb(c, 4) == 0xF)
	var n := lent.size()
	if n == 0:
		return
	for g in range(23, 41):
		for k in members(w, g):
			w.setb(k, 0xD, w.ub(k, 0xD) - mini(n * n + rng.r16(10), 0x19))
	for i in n:
		var c: int = lent[i]
		var from := 0xFE if i else 0xFD
		for f in Pd2World.UNIT:
			w.setb(c, f, w.ub(from, f))
		w.setb(c, 0xB, c)
		w.setb(c, 0x36, 0)
		w.setb(c, 0, w.ub(c, 0) | 4)
		w.setb(c, 0xE, Move.max_ap(w, c))
		w.crew[Pd2World.CREW * c + 4] = 4
		var g := 6 if i < 0xC else 8
		setG(w, g, 6 + G(w, g, 5), c)
		setG(w, g, 5, G(w, g, 5) + 1)
		w.crew[Pd2World.CREW * c + 5] = g
	setG(w, 7, 5, 1)
	setG(w, 7, 6, 0x1E)
	if n >= 6:
		setG(w, 7, 5, 2)
		setG(w, 7, 7, 0x1F)
	if n >= 12:
		setG(w, 9, 5, 1)
		setG(w, 9, 6, 0x20)


## 0xA: "the situation" always; 0x18: how many are through
static func p1m4_menu(_w: Pd2World, _u: int) -> Variant:
	return [1, 0, null]


static func p1m4_command(w: Pd2World, _rng: Pd2Random, _u: int, hooks: AdvScripts.Hooks) -> int:
	hooks.line2(0xCC, [["num", _p1m4_through(w)]])
	return 0


static func p1m4_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1:
		var mine := range(254).any(func(k: int) -> bool: return w.sb(k, 0x36) < 2 and AdvScripts.in_play(w, k))
		var left := 0
		for g in range(23, 41) if w.fix_bugs else range(22, 40):     # (M19: the enemy's groups are 23-40)
			left += G(w, g, 5)
		if not mine:
			_p1m4_no_answer(w, rng, hooks)
			if w.fault == "":
				_p1m4_beaten(w, rng, hooks, left + _p1m4_through(w) <= 10)
			return 0
		if _p1m4_through(w) > 10 or left == 0:
			_p1m4_end(w, rng, hooks, _p1m4_through(w) <= 10)
			return 0
	if stage == 0:
		w.mission_turn = w.mission_turn + 1 & 0xFFFF
		AdvScripts._flight_turn(w, rng, hooks)
		_p1m4_each(w, true, func(_g: int, _j: int, k: int) -> void: _p1m4_arm(w, k, rng, 0))
		_p1m4_charges(w, rng, hooks)
	elif stage == 1:
		_p1m4_course(w)
		if G(w, 6, 5) and not w.ds8(A + 0x52) & 1 \
				and range(254).any(func(k: int) -> bool: return w.ub(k, 0x36) == 0 and AdvScripts.in_play(w, k)) \
				and (w.ds8(A + 0x52) & 0x40 or ((w.ds8(A + 0x4E) >> 1) & 0x1F) + 10 <= w.mission_turn):
			_p1m4_relief(w, rng, hooks)
			if w.fault != "":
				return 0
		_p1m4_each(w, false, func(_g: int, _j: int, k: int) -> void: _p1m4_arm(w, k, rng, 1))
		_p1m4_out(w)
	if w.fault == "" and not w.ds8(A + 0x4E) & 1:
		_p1m4_start(w, rng, hooks)
	return 0


## 0x104D: 0x82; Sugar's crews back on duty, the player's units on the map lost, but one time in four
static func p1m4_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	for c in 64:
		if w.cb(c, 4) == 4 and w.ub(c, 0) & 8:
			w.crew[Pd2World.CREW * c + 4] = 0
	for k in 254:
		if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 5 == 4 and w.ub(k, 9) != 0xFF and rng.r16(100) % 4 != 2:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
	w.set_ds8(A + 0xF2, 0x82)
	return 0


## 0x105D: on a bridge not blown up yet: its site, 7 or 8
static func p1m4_place(w: Pd2World, u: int, _hooks: AdvScripts.Hooks, _rng: Pd2Random = null) -> int:
	var i := P1M4_BRIDGES.find(pos(w, u))
	return -1 if i == -1 or w.ds8(A + 0x5C + 2 * (i / 7)) & 1 else i / 7 + 7


static func p1m4_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	for s in [7, 8]:
		if w.ds8(A + 0x4E + 2 * s) & 1:
			_p1m4_patch(w, hooks, s, false)
	return 0


static func p1m4_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	_p1m4_patch(w, hooks, s, true)
	if s < 0 or s >= 0x50:
		w.fault = "site outside the block"
	if w.fault == "":
		_orb(w, 0x4E + 2 * s, 1)
	return 0


# --- mission 5 (TACTICS1 ovseg 27; rules.p1m5_*, the block's flags are listed above P1M5_SITES there) ---

const P1M5_SITES := [Vector2i(11, 18), Vector2i(11, 18), Vector2i(27, 7), Vector2i(27, 7), Vector2i(33, 9), Vector2i(34, 9),
		Vector2i(43, 9), Vector2i(44, 9), Vector2i(40, 44), Vector2i(41, 44), Vector2i(33, 57), Vector2i(34, 57),
		Vector2i(48, 57), Vector2i(49, 57), Vector2i(35, 19), Vector2i(35, 20), Vector2i(46, 23), Vector2i(46, 23)]      # DS:0x94DA
## x, y, tile, height, the units on it destroyed (bridge 3's row 10 spares them: kept)
const P1M5_PATCH := {
	1: [[10, 17, 0xDD, 0x23, 0], [11, 17, 0xF, 0x20, 1], [10, 18, 0xDF, 0x20, 1], [11, 18, 0xE0, 0x20, 1],
		[12, 18, 0xE1, 0x22, 0], [10, 19, 0xE2, 0x22, 0], [11, 19, 0xE3, 0x23, 0]],
	2: [[27, 6, 0xDD, 0x23, 0], [28, 6, 0xF, 0x20, 1], [26, 7, 0xDF, 0x20, 1], [27, 7, 0xE0, 0x20, 1],
		[28, 7, 0xE1, 0x22, 0], [27, 8, 0xE2, 0x22, 0], [28, 8, 0xE3, 0x23, 0]],
	3: [[32, 9, 0xD5, 0x23, 0], [33, 9, 0xD6, 0x20, 1], [34, 9, 0xD7, 0x20, 1], [35, 9, 0xD8, 0x23, 0],
		[32, 10, 0xD9, 0x22, 0], [33, 10, 0xDA, 0x20, 0], [34, 10, 0xDB, 0x20, 0], [35, 10, 0xDC, 0x22, 0]],
	4: [[42, 9, 0xD5, 0x23, 0], [43, 9, 0xD6, 0x20, 1], [44, 9, 0xD7, 0x20, 1], [45, 9, 0xD8, 0x23, 0],
		[42, 10, 0xD9, 0x22, 0], [43, 10, 0xDA, 0x20, 1], [44, 10, 0xDB, 0x20, 1], [45, 10, 0xDC, 0x22, 0]],
	5: [[39, 44, 0xD5, 0x23, 0], [40, 44, 0xD6, 0x20, 1], [41, 44, 0xD7, 0x20, 1], [42, 44, 0xD8, 0x23, 0],
		[38, 45, 0xD9, 0x22, 0], [39, 45, 0xDA, 0x20, 1], [40, 45, 0xDB, 0x20, 1], [41, 45, 0xDC, 0x22, 0]],
	6: [[32, 57, 0xD5, 0x23, 0], [33, 57, 0xD6, 0x20, 1], [34, 57, 0xD7, 0x20, 1], [35, 57, 0xD8, 0x23, 0],
		[32, 58, 0xD9, 0x22, 0], [33, 58, 0xDA, 0x20, 1], [34, 58, 0xDB, 0x20, 1], [35, 58, 0xDC, 0x22, 0]],
	7: [[47, 57, 0xD5, 0x23, 0], [48, 57, 0xD6, 0x20, 1], [49, 57, 0xD7, 0x20, 1], [50, 57, 0xD8, 0x23, 0],
		[47, 58, 0xD9, 0x22, 0], [48, 58, 0xDA, 0x20, 1], [49, 58, 0xDB, 0x20, 1], [50, 58, 0xDC, 0x22, 0]],
	8: [[34, 19, 0xCE, 0x26, 0], [35, 19, 0xCF, 0x1F, 0], [35, 20, 0xD0, 0x1F, 0], [36, 20, 0xD1, 0x20, 0],
		[35, 21, 0xD2, 0x22, 0]],
	9: [[46, 23, 0xFE, -1, 0]],
}


static func _p1m5_through(w: Pd2World) -> int:
	return (w.ds8(A + 0x7A) >> 1) & 0x1F


static func _p1m5_hours(w: Pd2World) -> int:
	return (w.mission_turn - ((w.ds8(A + 0x4E) >> 1) & 0x1F)) & 0xFFFF


## 0x6CF: a site's ruin, not redrawn
static func _p1m5_patch(w: Pd2World, s: int) -> void:
	for r in P1M5_PATCH[s]:
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])
		for i in 2 if r[4] else 0:
			var u := AdvScripts.occ(w, r[0], r[1])
			if u == -1:
				break
			Action.destroy_pc98(w, u)


## 0xBE5: 0x82 with twenty through, 0x80 after eighteen turns, else 0x83 (the tunnel shut)
static func _p1m5_code(w: Pd2World) -> int:
	if _p1m5_through(w) >= 20:
		return 0x82
	return 0x80 if _p1m5_hours(w) >= 18 else 0x83


## the squad calls headquarters: lines of [message, colour, with the call sign]
static func _p1m5_call(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks, lines: Array) -> void:
	var s := _squad(w, rng)
	if s.is_empty():
		return
	hooks.talk(0x15, 0xA)
	hooks.text(0xB6, 0xA, [s[1]])
	hooks.talk(s[0], 0x2B, 0)
	hooks.text(0xB7, 0x2B, [s[1]])
	for l in lines:
		hooks.text(l[0], l[1], [s[1]] if l[2] else [])
	hooks.wait()


## 0xD15: the tunnel blown up
static func _p1m5_shut(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := _squad(w, rng)
	if s.is_empty():
		return
	hooks.talk(s[0], 0x2B, 0)
	hooks.text(0xBC, 0x2B, [s[1]])
	hooks.talk(0x15, 0xA)
	_lines(hooks, [0xBD, 0xA, 0xBE, 0x2B, 0xBF, 0xA])
	hooks.text(0xBB, 0x2B, [s[1]])
	hooks.wait()


## f(unit, its hex) for each unit 40-253 in play
static func _p1m5_each(w: Pd2World, f: Callable) -> void:
	for k in range(40, 254):
		if AdvScripts.in_play(w, k):
			f.call(k, pos(w, k))


static func p1m5_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1 \
			and not range(254).any(func(k: int) -> bool: return w.sb(k, 0x36) < 3 and AdvScripts.in_play(w, k)):
		w.set_ds8(A + 0xF2, 0x82)
		return 0
	if stage == 0:
		w.mission_turn = w.mission_turn + 1 & 0xFFFF
		AdvScripts._flight_turn(w, rng, hooks)
		if not w.ds8(A + 0x5E) & 1:
			_p1m5_each(w, func(k: int, p: Vector2i) -> void:
				if p.x in [0x23, 0x24] and p.y in [0x13, 0x14]:
					Action.take_off_map_pc98(w, k)
					if _p1m5_through(w) < 0x1F:
						AdvScripts.set5(w, A + 0x7A, _p1m5_through(w) + 1))
		elif w.ds8(A + 0xF1) == 0:
			w.set_ds8(A + 0xF1, 2)
			_orb(w, 0x7A, 1)
			_p1m5_each(w, func(k: int, _p: Vector2i) -> void:
				w.setb(k, 7, 0)
				w.setb(k, 8, 0))
		if w.ds8(A + 0x7A) & 1:                   # (shut: they leave by the east edge)
			_p1m5_each(w, func(k: int, p: Vector2i) -> void:
				if p.x == 0x46 - (p.y & 1):
					Action.take_off_map_pc98(w, k))
			if not w.ds8(A + 0x7E) & 1:           # the transports on their way to the drop point turn back
				var drop := [Pd2World.s16(w.ds16(A + 0x95)), Pd2World.s16(w.ds16(A + 0x97))]
				for g in range(23, 64):
					var at := [0x1A, 0x1B, 0x16, 0x17].map(func(o: int) -> int: return Pd2World.s8(G(w, g, o)))
					if G(w, g, 5) and at.slice(0, 2) == drop and at.slice(2) != drop:
						Ai.group_retarget(w, g, -1, 0, true)
						setG(w, g, 2, G(w, g, 2) & 0x0F | 0x30)
		var lost := _p1m5_through(w) >= 20
		if lost or _p1m5_hours(w) >= 18:
			_p1m5_call(w, rng, hooks, [[0xB8, 0xA, 0], [0xB9, 0x2B, 1]] if lost else [[0xBA, 0xA, 0], [0xBB, 0x2B, 1]])
			if w.fault == "":
				w.set_ds8(A + 0xF2, _p1m5_code(w))
			return 0
		hooks.line2(0xA2, [["num", _p1m5_through(w)]])
	elif stage == 1:
		if w.ds8(A + 0x5E) & 1:
			_orb(w, 0x80, 1)
			_p1m5_shut(w, rng, hooks)
			if w.fault == "":
				w.set_ds8(A + 0xF2, _p1m5_code(w))
			return 0
		if G(w, 0, 5) + G(w, 2, 5) + G(w, 4, 5):
			for c in [[0x82, 3, [0xD4, 0xD5]], [0x84, 12, [0xD7, 0xD8, 0xD9]]]:
				if not w.ds8(A + c[0]) & 1 and _p1m5_hours(w) == c[1]:
					_orb(w, c[0], 1)
					_p1m5_call(w, rng, hooks, c[2].map(func(m: int) -> Array: return [m, 0xA, 0]) + [[0xD6, 0x2B, 0]])
	if w.fault == "" and not w.ds8(A + 0x4E) & 1:
		AdvScripts.group_scan_pc98(w)
		AdvScripts._speech_window(w, rng, hooks, 5)
		AdvScripts.set5(w, A + 0x4E, w.mission_turn)
		_orb(w, 0x4E, 1)
	return 0


static func p1m5_over(w: Pd2World, _rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, 0x82)
	return 0


## 0x4CB: the site; at the tunnel, once, headquarters answers. A site blown up is not refused (kept)
static func p1m5_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks, rng: Pd2Random = null) -> int:
	var i := P1M5_SITES.find(pos(w, u))
	if i == -1:
		return -1
	var s := i / 2 + 1
	if s == 8 and not w.ds8(A + 0x8C) & 1:
		_orb(w, 0x8C, 1)
		var c := w.sb(u, 0xB)
		var face := AdvScripts.talk_face(w, rng, c)
		hooks.talk(0xB if c == 7 else face, 0xA)
		hooks.text(0xCA, 0xA, [["call", w.cb(c, 5)]])
		hooks.talk(0x10, 0x1B, 1)
		hooks.talk(0x11, 0x1B, 0)
		_lines(hooks, [0xCB, 0x1B, 0xCC, 0x1B])
		hooks.wait()
		hooks.refresh()
	return s


## 0x669: sites 1 to 8 (M20: 9 too)
static func p1m5_redo(w: Pd2World, _hooks: AdvScripts.Hooks) -> int:
	for s in range(1, 10 if w.fix_bugs else 9):
		if w.ds8(A + 0x4E + 2 * s) & 1:
			_p1m5_patch(w, s)
	return 0


static func p1m5_blast(w: Pd2World, i: int, _hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if s >= 1 and s <= 9 and not w.ds8(A + 0x4E + 2 * s) & 1:
		_orb(w, 0x4E + 2 * s, 1)
		_p1m5_patch(w, s)
	return 0


# --- mission 6 (TACTICS1 ovseg 28) ---
# A general to find among thirteen places: the block's seven and six others. The DS block's bytes:
# rules.py "part 1, mission 6".

const P1M6_SITES := [Vector2i(23, 31), Vector2i(27, 31), Vector2i(31, 31), Vector2i(35, 29), Vector2i(23, 37),
	Vector2i(27, 37), Vector2i(31, 35), Vector2i(44, 28), Vector2i(40, 36), Vector2i(37, 36), Vector2i(37, 47),
	Vector2i(19, 46), Vector2i(20, 46)]            # DS:0x9522


static func _p1m6_left(w: Pd2World) -> int:
	return (w.ds8(A + 0x6C) >> 1) & 0x1F


static func _p1m6_blown(w: Pd2World) -> bool:
	return w.ds8(A + 0x50) & 1 == 1


static func _p1m6_squad(w: Pd2World, rng: Pd2Random) -> Array:
	var s := squad_speakers(w, rng)
	if s.is_empty() or s[0] < 0 or s[0] >= 64:
		if not w.safe_hit("P7", "Part 1 talk: nobody in play to answer"):
			w.fault = "nobody of groups 0, 2, 4 to answer (locals not set)"
		return [-1, 0, 0, -1]
	return s


static func p1m6_speech(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	AdvScripts._flight_turn(w, rng, hooks)
	if G(w, 18, 0x16) != 0xFF and st45(w, 18) == 1 and G(w, 18, 0x1C) > 0x19:
		setG(w, 18, 0x1C, G(w, 18, 0x1C) - 0x19)
	return 0


## [1, which text, its AP digits]: 0 search, 1 pick up
static func p1m6_menu(w: Pd2World, u: int) -> Variant:
	if _p1m3_carrier(w, u, false)[0] >= 0 and AdvScripts.unit_class(w, u) == 0:
		return [1, 1, null]
	return [1, 0, " 8" if crew_bit(w, u, 0) else "16"]


## the searcher and who answers: [crew, face, the answerer's crew, its face]
static func _p1m6_talkers(w: Pd2World, rng: Pd2Random, u: int) -> Array:
	var c := w.sb(u, 0xB)
	var face := AdvScripts.talk_face(w, rng, c)
	var s := _p1m6_squad(w, rng)
	return [c, 0xB if c == 7 else face] + ([s[3], s[2]] if c == s[0] else [s[0], s[1]])


## texts of the caller's (0xA), or negated of the answerer's (0x2B)
static func _said(hooks: AdvScripts.Hooks, l: Array) -> void:
	for m in l:
		hooks.text(absi(m), 0xA if m > 0 else 0x2B)


## the block's charge found
static func _p1m6_charge(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> void:
	var t := _p1m6_talkers(w, rng, u)
	if w.fault != "":
		return
	_orb(w, 0x6C, 0x40)
	var n := G(w, 0, 5) + G(w, 2, 5) + G(w, 4, 5)
	hooks.talk(t[1], 0xA)
	if n == 1:
		_said(hooks, [0xC0, 0xC1, 0xD2])
	elif t[0] == 0:
		_said(hooks, [0xC2, 0xCA, 0xC3, 0xE3])
	elif t[2] == 0:
		_said(hooks, [0xC4])
		hooks.talk(t[3], 0x2B, 0)
		_said(hooks, [-0xC5, 0xC6, -0xC7 if n >= 3 else -0xC8, -0xE3])
	else:
		_said(hooks, [0xC9, 0xCA] + ([0xCB, 0xD2] if t[0] >= 0x10 else [0xC3, 0xE3]))
	hooks.wait()


static func _p1m6_found(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> void:
	AdvScripts.set5(w, A + 0x6A, u)
	_orb(w, 0x6A, 1)
	hooks.line2(0xB8)


## 0x732: found at one of the six
static func _p1m6_found_out(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> void:
	_p1m6_found(w, u, hooks)
	var t := _p1m6_talkers(w, rng, u)
	if w.fault != "":
		return
	var n := G(w, 0, 5) + G(w, 2, 5) + G(w, 4, 5)
	var quiet := not _p1m6_blown(w) and not w.ds8(A + 0x6C) & 0x40
	hooks.talk(t[1], 0xA)
	if n != 1 and t[0] == 0:
		_said(hooks, [0xCD] + ([0xCE] if quiet else []) + [0x112])
	elif n != 1 and t[2] == 0:
		_said(hooks, [0xCF])
		hooks.talk(t[3], 0x2B, 0)
		_said(hooks, ([-0xD0] if quiet else []) + [-0x111, 0xD1])
	else:
		if n != 1 and t[0] >= 0x10:           # the last of the first sixteen in play answers
			for i in 0x10:
				if AdvScripts.in_play(w, i):
					t[2] = i
					t[3] = AdvScripts.talk_face(w, rng, i)
			if t[2] < 0x10:
				_said(hooks, [0xD3])
				hooks.talk(0xB if t[2] == 7 else t[3], 0x2B, 0)
				_said(hooks, ([-0xD4] if quiet else []) + [-0x110, 0xD5])
				hooks.wait()
				return
		_said(hooks, [0xCC] + ([0xDC] if quiet else []))
	hooks.wait()


## 0xA56: found in the block, its charge too if it was not
static func _p1m6_found_block(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> void:
	_p1m6_found(w, u, hooks)
	var t := _p1m6_talkers(w, rng, u)
	if w.fault != "":
		return
	var n := G(w, 0, 5) + G(w, 2, 5) + G(w, 4, 5)
	var first := not w.ds8(A + 0x6C) & 0x40
	_orb(w, 0x6C, 0x40)
	hooks.talk(t[1], 0xA)
	if n == 1:
		_said(hooks, [0xD6] + ([0xD7, 0xD8, 0xD2] if first else []))
	elif t[0] == 0:
		_said(hooks, [0xD9] + ([0xE4, 0xCA, 0xDB, 0xE3] if first else []))
	elif t[2] == 0:
		_said(hooks, [0xCF])
		hooks.talk(t[3], 0x2B, 0)
		_said(hooks, [-0xDD] + ([0xDE, -0xDF, 0xE0, -0xE1 if n >= 3 else -0xE2, -0xE3] if first else []))
	else:
		_said(hooks, [0xD6] + (([0xE4] + ([0xE6, 0xD2] if t[0] >= 0x10 else [0xE5, 0xE3])) if first else []))
	hooks.wait()
	_p1m6_minutes(w, hooks)


static func _p1m6_minutes(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	hooks.line2(0xA4, [["num", _p1m6_left(w) * 5]])


## 0x9D: -1 when the unit went on board, else 0
static func p1m6_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var got := _p1m3_carrier(w, u, true, hooks, [0xB5, 0xB6])
	if got[0] >= 0 and AdvScripts.unit_class(w, u) == 0:
		return _p1m3_board(w, u, got[1], hooks, [0xB7, 0xB4])
	if got[0] == -2:
		return 0
	var cost := 8 if crew_bit(w, u, 0) else 16
	if w.sb(u, 0xE) < cost:
		hooks.line2(0x1E)
		return 0
	if w.ds8(A + 0x6A) & 1:
		hooks.line2(0xA5)
		return 0
	var s := P1M6_SITES.find(pos(w, u))
	if s == -1 or _p1m6_blown(w) and s < 7:
		hooks.line2(0xA2)
		return 0
	Ai.spend_ap(w, u, cost)
	var a := A + 0x50 + 2 * s
	if w.ds8(a) & 0x40:
		if s < 7:
			_p1m6_minutes(w, hooks)
		else:
			hooks.line2(0xA3)
		return 0
	var n := w.ds8(a + 1) + 1 & 0xF
	if n >= 2:
		w.set_ds8(a + 1, w.ds8(a + 1) & 0xF0 | 2)
		if s >= 7:
			hooks.line2(0xA3)
		elif w.ds8(A + 0x6C) & 0x40:
			_p1m6_minutes(w, hooks)
		else:
			hooks.line2(0xA6)
			_p1m6_minutes(w, hooks)
			_p1m6_charge(w, rng, u, hooks)
		_orb(w, 0x50 + 2 * s, 0x40)
		return 0
	w.set_ds8(a + 1, w.ds8(a + 1) & 0xF0 | n)
	var b := w.ds8(A + 0x6B)
	b = b & 0xF0 | (b + 1 & 0xF)
	if b & 0xF == 1:
		AdvScripts.set5(w, A + 0x6C, 6)
		_orb(w, 0x6C, 1)
	if b & 0xF == 3:                              # the third place searched: he is at the other kind
		b = 0x13 if s < 7 else 0x23
	w.set_ds8(A + 0x6B, b)
	var searched := func(l: Array) -> bool:
		return l.all(func(i: int) -> bool: return w.ds8(A + 0x51 + 2 * i) & 0xF)
	if b >> 4 == 1 and s > 6 and searched.call(range(7, 13)):
		_p1m6_found_out(w, rng, u, hooks)
	elif b >> 4 == 2 and s < 7 and searched.call(range(7)):
		_p1m6_found_block(w, rng, u, hooks)
	else:
		hooks.line2(0xA3)
	return 0


## 0x1A97: MAP_CHG.PCK's entry 0x8B; with blow what stands there loses 2-20 of its condition
static func _p1m6_patch(w: Pd2World, rng: Pd2Random, blow: bool, hooks: AdvScripts.Hooks) -> void:
	for r in AdvScripts._patch_records(w, 0x8B, hooks):
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])
		if not blow:
			continue
		w.F[r[0] + MAP * r[1]] &= 0x3F
		var u := AdvScripts.occ(w, r[0], r[1])
		if u != -1:
			var d := rng.r16(10) + rng.r16(10) + 2
			if w.ub(u, 0xD) > d:
				w.setb(u, 0xD, w.ub(u, 0xD) - d)
			else:
				Action.destroy_pc98(w, u)


## 0x193B: the block goes off; everything between (13, 21) and (53, 46) is destroyed
static func p1m6_blast(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	if _p1m6_blown(w):
		return 0
	hooks.refresh()
	for s in P1M6_SITES.slice(0, 7):
		hooks.scroll(s.x, s.y - 2)
		if w.on_map(s.x, s.y - 2):
			AdvScripts.explosion(w, hooks, s.x, s.y - 2)
	for k in 254:
		var p := pos(w, k)
		if AdvScripts.in_play(w, k) and p.x >= 0xD and p.x <= 0x35 and p.y >= 0x15 and p.y <= 0x2E:
			Action.destroy_pc98(w, k)
			var o := AdvScripts.occ(w, p.x, p.y)
			if o != -1:
				Action.destroy_pc98(w, o)
	_p1m6_patch(w, rng, true, hooks)
	hooks.view()
	hooks.map_redraw()
	_orb(w, 0x50, 1)
	return 0


## 0x1B8E: the losses, the crews lent back on duty, the end's code
static func p1m6_grade(w: Pd2World, rng: Pd2Random, left: bool) -> int:
	if left:
		for k in 254:
			if w.ub(k, 0xD) and w.ub(k, 0x36) == 0 and w.ub(k, 0) & 5 == 4 and w.ub(k, 9) != 0xFF \
					and rng.r16(100) % 4 != 2:
				w.setb(k, 0, w.ub(k, 0) | 1)
				w.setb(k, 0xD, 0)
	var lent := 0
	for c in 64:
		if w.crew[16 * c + 4] == 0xF:
			w.crew[16 * c + 4] = 4
			lent += 1
	if w.ds8(A + 0x6A) & 1:
		var k := (w.ds8(A + 0x6A) >> 1) & 0x1F
		var c := w.ub(k, 0x34)
		if not w.ub(k, 0) & 1 and not AdvScripts.in_play(w, k) and c == w.ub(k, 0x33) and c in [0x1D, 0x1E] \
				and not w.ub(c, 0) & 1:
			return 0x80 if lent >= 6 else 0x83
	return 0x82


## two turns before the blast units 40-55 make for an edge: the near and the far one mixed up (M21)
static func _p1m6_edge(w: Pd2World) -> void:
	for k in range(40, 56):
		if not AdvScripts.in_play(w, k):
			continue
		var p := pos(w, k)
		var a := p.x - 70 if p.x >= absi(p.x - 70) else p.x
		var b := p.y - 70 if p.y >= absi(p.y - 70) else p.y
		w.setb(k, 3, w.ub(k, 3) & 0xF0 | 4)
		w.setb(k, 7, w.ub(k, 9))
		w.setb(k, 8, w.ub(k, 0xA))
		if absi(a) < absi(b):
			w.setb(k, 7, 1 if (a < 0) != w.fix_bugs else 0x46 - (p.y & 1))
		else:
			w.setb(k, 8, 1 if (b < 0) != w.fix_bugs else 0x46)


## 0x105D: found: the report, and groups 18-22 (units 29-38) set out for them
static func _p1m6_report(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	_orb(w, 0x6E, 1)
	var s := _squad(w, rng)
	if s.is_empty():
		return
	hooks.talk(s[0], 0xA)
	hooks.text(0xE7, 0xA, [s[1]])
	hooks.text(0xE8, 0xA)
	hooks.talk(0x18, 0x2B, 0)
	var t := Pd2World.s16(Pd2World.s16(w.mission_turn + w.start_time + 9) * 5)
	hooks.text(0xE9, 0x2B, [s[1], ["clock", (t / 60 if t / 60 < 24 else t / 60 % 24) * 100 + t % 60]])
	if not _p1m6_blown(w) and w.ds8(A + 0x6C) & 0x40:
		hooks.text(0xEA, 0xA)
		hooks.text(0xEB, 0x2B)
	hooks.text(0xEC, 0xA, [s[1]])
	hooks.wait()
	for i in 5:
		var g := 18 + i
		setG(w, g, 5, 2)
		setG(w, g, 6, 0x1D + 2 * i)
		setG(w, g, 7, 0x1E + 2 * i)
		var r := rng.r16(3)
		setG(w, g, 0x18, w.ds8(A + 0x99 + 4 * r))
		setG(w, g, 0x19, w.ds8(A + 0x9B + 4 * r))
		setg16(w, g, 0x1D, w.mission_turn)
	for k in [0x1D, 0x1E]:
		w.setb(k, 7, 0x3D)
		w.setb(k, 8, 9)


## 0x1212: three turns before the blast groups 24-31 set out for (5, 8), and the enemy calls; crew 38's
## +4 (0xFE) remembers the first talk
static func _p1m6_relief(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	_orb(w, 0x70, 1)
	for g in range(24, 32):
		for o in [0x16, 0x18]:
			setG(w, g, o, G(w, g, 0x1A))
			setG(w, g, o + 1, G(w, g, 0x1B))
		Ai.group_retarget(w, g, 5, 8, true)
		set_st(w, g, 1)
		setG(w, g, 0x1C, 0xA)
	var s := _p1m6_squad(w, rng)
	if w.fault != "":
		return
	var found := w.ds8(A + 0x6A) & 1
	hooks.talk(0x1C, 0xA)
	if w.crew[16 * 38 + 4] == 0xFE:
		_said(hooks, [0xED])
		hooks.talk(s[1], 0x2B, 0)
		_said(hooks, [-0xEE, 0xEF, -0xF0, 0xF1, 0xF2, -0xF3, 0xF4, 0xF5, -0xF6, 0xF7, 0xF8, 0xF9 if found else 0xFA, 0xFB])
		hooks.wait(0)
		_said(hooks, [-0xFC])
		hooks.wait()
		return
	w.crew[16 * 38 + 4] = 0xFE
	_said(hooks, [0xFD, 0xFE, 0xFF, 0x100])
	hooks.talk(s[1], 0x2B, 0)
	_said(hooks, [-0x101, 0x102, 0x103, -0x104, 0x105, -0x106, 0x107, 0x108 if found else 0x109, 0x10A])
	hooks.wait(0)
	_said(hooks, [-0x10B])
	if found and s[3] == -1:
		_said(hooks, [-0x10C])
	elif found:
		hooks.talk(s[2], 0xA)
		if s[0] != 0 and (s[0] >= 0x10) == (s[3] >= 0x10):
			hooks.text(0x10D, 0xA, [_name(w, s[0])])
		else:
			hooks.text(0x10E, 0xA, [["rank", w.cb(s[0], 0xE) & 0x1F]])
		_said(hooks, [-0x10F])
	hooks.wait()


static func p1m6_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1:
		var there := range(254).any(func(k: int) -> bool: return w.sb(k, 0x36) < 3 and AdvScripts.in_play(w, k))
		if not there or [0x1D, 0x1E].all(func(k: int) -> bool: return w.ub(k, 0) & 8 and not AdvScripts.in_play(w, k)):
			w.set_ds8(A + 0xF2, p1m6_grade(w, rng, true))
			return 0
	if stage == 0:
		w.mission_turn = w.mission_turn + 1 & 0xFFFF
		p1m6_speech(w, rng, hooks)
		if w.ds8(A + 0x6C) & 1 and not _p1m6_blown(w):
			AdvScripts.set5(w, A + 0x6C, _p1m6_left(w) - 1)
			if not _p1m6_left(w):
				p1m6_blast(w, rng, hooks)
		if w.ds8(A + 0x70) & 1 and not w.ds8(A + 0x71) & 0xF and _p1m6_blown(w):
			_orb(w, 0x71, 1)
			w.set_ds8(A + 0xF1, 2)
	elif stage == 1:
		for k in 40:                              # on the north edge, not found yet: leave?
			var p := pos(w, k)
			if w.ub(k, 0x36) or p.y != 1 or w.ds8(A + 0x6A) & 1 or not AdvScripts.in_play(w, k):
				continue
			MissionScripts.set_target_mark(w, p.x, p.y)
			hooks.scroll(p.x, p.y)
			w.F[p.x + MAP * p.y] &= 0xFD
			var c := w.sb(k, 0xB)
			var n := 1 if c < 0 else Pd2World.s8(w.cb(c, 0))
			if hooks.ask(0xA7, [["name", n], ["name2", n]]) == 1:
				Action.take_off_map_pc98(w, k)
		if not _p1m6_blown(w) and _p1m6_left(w) == 2:
			_p1m6_edge(w)
		if w.ds8(A + 0x6A) & 1 and not w.ds8(A + 0x6E) & 1:
			_p1m6_report(w, rng, hooks)
		if w.fault == "" and not w.ds8(A + 0x70) & 0x41 and _p1m6_left(w) == 3:
			_p1m6_relief(w, rng, hooks)
		if w.fault != "":
			return 0
		_p1m3_take_off(w, hooks)
		if _p1m3_left(w):
			w.set_ds8(A + 0xF2, p1m6_grade(w, rng, false))
			return 0
	if w.fault == "" and not w.ds8(A + 0x4E) & 1:
		AdvScripts.group_scan_pc98(w)
		AdvScripts._speech_window(w, rng, hooks, 6)
		var n := 0
		for g in range(0, 12, 2):
			n += G(w, g, 5)
		AdvScripts.set5(w, A + 0x70, n)
		if n > 6:
			_orb(w, 0x70, 0x40)
		_orb(w, 0x4E, 1)
	return 0


static func p1m6_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, p1m6_grade(w, rng, true))
	return 0


## 0x18DF: a place of the block, not blown up: 1
static func p1m6_place(w: Pd2World, u: int) -> int:
	return 1 if not _p1m6_blown(w) and pos(w, u) in P1M6_SITES.slice(0, 7) else -1


static func p1m6_redo(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	if _p1m6_blown(w):
		_p1m6_patch(w, rng, false, hooks)
	return 0


# --- mission 7 (TACTICS1 ovseg 29) ---
# Two maps: two barriers to blow up, the anti-aircraft units to clear, then the enemy's headquarters (the map
# files' chunk 8). The DS block's bytes: rules.py "part 1, mission 7".

const P1M7_SITES := [Vector2i(34, 21), Vector2i(35, 21), Vector2i(34, 22), Vector2i(35, 22), Vector2i(36, 22),
		Vector2i(52, 66), Vector2i(7, 31), Vector2i(35, 31), Vector2i(65, 38)]
const P1M7_ENTRY := [Vector2i(6, 1), Vector2i(36, 1), Vector2i(69, 9), Vector2i(70, 40), Vector2i(56, 70),
		Vector2i(36, 70), Vector2i(1, 60), Vector2i(1, 40)]
const P1M7_ROUTES := [Vector2i(7, 10), Vector2i(9, 14), Vector2i(9, 12), Vector2i(4, 10), Vector2i(3, 12), Vector2i(7, 12)]
const P1M7_CHUNK := 8
const P1M7_BY := [["mes", 0xBC], ["mes", 0xBD]]      # the VTOL, the trailer
const P1M7_FOX := ["sign", 0]


static func _p1m7_low(w: Pd2World, k: int) -> int:
	return w.ds8(A + k) & 0xF


static func _p1m7_set_low(w: Pd2World, k: int, v: int) -> void:
	w.set_ds8(A + k, w.ds8(A + k) & 0xF0 | v & 0xF)


static func _p1m7_set_high(w: Pd2World, k: int, v: int) -> void:
	w.set_ds8(A + k, w.ds8(A + k) & 0xF | (v & 0xF) << 4)


static func p1m7_second(w: Pd2World) -> bool:
	return w.ds8(A + 0x60) & 1 == 1


static func _p1m7_at(w: Pd2World, g: int, f := 0x16) -> Vector2i:
	return Vector2i(Pd2World.s8(G(w, g, f)), Pd2World.s8(G(w, g, f + 1)))


static func _p1m7_send(w: Pd2World, g: int, x: int, y: int, hour := -1) -> void:
	_go(w, g, x, y)
	if hour >= 0:
		setG(w, g, 0x1C, hour)


## 0x367D: landed at (x, y)
static func _p1m7_place(w: Pd2World, g: int, x: int, y: int) -> void:
	set_st(w, g, 2, 2)
	for f in [0x18, 0x1A, 0x16]:
		setG(w, g, f, x)
		setG(w, g, f + 1, y)


## 0x36B7: its members enter by the edge they come from
static func _p1m7_spread(w: Pd2World, g: int, x: int, y: int) -> void:
	var p := _p1m7_at(w, g)
	var e: Vector2i = P1M7_ENTRY[Strike.direction(x, y, p.x, p.y)]
	for k in members(w, g):
		put(w, k, e.x, e.y)
		w.setb(k, 7, 0)
		w.setb(k, 8, 0)


## res 5AC:14C6: the root as it halves its way there (0 for 1)
static func _p1m7_sqrt(n: int) -> int:
	var x := n / 2
	var hi := n
	var prev := n
	while x != hi and x != prev and x * x != n:
		if x * x > n:
			hi = x
			prev = x
			x /= 2
		else:
			prev = x
			x = (x + hi) / 2
	return x


## 0x380A: the members of `count` groups from `first` within 2 of group 15
static func _p1m7_near(w: Pd2World, first: int, count: int) -> int:
	var n := 0
	for g in range(first, first + count):
		var d := _p1m7_at(w, 15) - _p1m7_at(w, g)
		if _p1m7_sqrt(Pd2World.s16(d.x * d.x + d.y * d.y)) <= 2:
			n += members(w, g).size()
	return n


## 0x390A: group g fires n times on unit 33's VTOL
static func _p1m7_fired_on(w: Pd2World, rng: Pd2Random, g: int, n: int, hooks: AdvScripts.Hooks) -> void:
	if not w.ub(33, 0xD):
		return
	var a := _p1m7_at(w, g)
	var b := _p1m7_at(w, 15)
	for _i in n:
		if not w.radar:
			hooks.radar_open()
		hooks.radar_hit(a.x, a.y)
		if a != b:
			hooks.radar_shot(a.x, a.y, b.x, b.y)
			hooks.radar_hit(b.x, b.y)
		var d := rng.r16(10) + 10
		if w.ub(33, 0xD) <= d:
			Action.destroy_pc98(w, 33)
			_p1m7_place(w, 15, 8, 11)
			set_st(w, 15, 2, 0)
			return
		w.setb(33, 0xD, w.ub(33, 0xD) - d)


## 0x39B8: a group over one of the computer's type-15 groups: one member at most is lost
static func _p1m7_fight(w: Pd2World, rng: Pd2Random, g: int) -> void:
	if not G(w, g, 5):
		return
	var p := _p1m7_at(w, g)
	var n := 0
	for h in [38, 39]:
		n += int(_p1m7_at(w, h) == p and st45(w, h) == 2)
	for s in range(23, 64):
		if not G(w, s, 5) or type_of(w, s) != 0xF0 or _p1m7_at(w, s) != p:
			continue
		for i in 16:
			var k := G(w, s, 6 + i)
			if k == 0xFF or rng.r16(100) <= 25 * n:
				continue
			if Flight.gb(w, s, 5 + G(w, s, 5)) == 0xFC:      # (a member without a unit of its own)
				setG(w, s, 5, G(w, s, 5) - 1)
				if G(w, s, 5) >= 29:
					w.fault = "a group count past the record"
					return
				setG(w, s, 6 + G(w, s, 5), 0xFF)
			else:
				Action.destroy_pc98(w, k)
			return


static func _p1m7_landed(w: Pd2World, g: int) -> void:
	if st45(w, g) == 2 and st67(w, g) == 0:
		set_st(w, g, 2, 2)


static func _p1m7_drop(w: Pd2World) -> Vector2i:
	return Vector2i(Pd2World.s16(w.ds16(A + 0x95)), Pd2World.s16(w.ds16(A + 0x97)))


## 0x2F25: groups 38 and 39 on the area map
static func _p1m7_hours(w: Pd2World, rng: Pd2Random) -> void:
	for g in [38, 39]:
		if not G(w, g, 5):
			continue
		var p := _p1m7_at(w, g)
		var drop := _p1m7_drop(w)
		if st45(w, g) == 2 and p.x != drop.x and p.y != drop.y:      # (both: kept)
			if not w.ds8(A + 0x72) & 0x40:
				var r := rng.r16(3)
				AdvScripts.set5(w, A + 0x72, r + rng.r16(3) + 2)
				_orb(w, 0x72, 0x40)
			var n := (w.ds8(A + 0x72) >> 1) & 0x1F
			if n:
				n -= 1
				AdvScripts.set5(w, A + 0x72, n)
			if n:
				continue
			w.set_ds8(A + 0x72, w.ds8(A + 0x72) & 0xBF)
			var to: Vector2i = P1M7_ROUTES[rng.r16(6)]
			_p1m7_send(w, g, to.x, to.y)
			if _p1m7_at(w, g, 0x1A) == drop:
				_p1m7_spread(w, g, drop.x, drop.y)
		elif p == drop and st45(w, g) == 2 and not st67(w, g) \
				and not members(w, g).any(func(k: int) -> bool: return AdvScripts.in_play(w, k)):
			_p1m7_spread(w, g, p.x, p.y)


## 0x0: the flight turn, then the area map's hour (rules.p1m7_speech)
static func p1m7_speech(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	AdvScripts._flight_turn(w, rng, hooks)
	var on := w.ds8(A + 0x5E) & 0x40 != 0
	if not w.ds8(A + 0x68) & 1 and G(w, 2, 5):
		_p1m7_fight(w, rng, 2)
	if not w.ds8(A + 0x6A) & 1 and G(w, 4, 5):
		_p1m7_fight(w, rng, 4)
		if not G(w, 48, 5) and not w.ds8(A + 0x6A) & 0x40:
			_orb(w, 0x6A, 0x40)
			_p1m7_send(w, 4, 9 if on else 7, 14 if on else 12)
		_p1m7_landed(w, 4)
	if not w.ds8(A + 0x6C) & 1 and st45(w, 16) == 2 and G(w, 16, 5):
		_p1m7_fight(w, rng, 16)
		if not G(w, 43, 5) and G(w, 16, 0x17) == 14:
			_p1m7_send(w, 16, 6, 13, 0x14)
		if not G(w, 45, 5) and not w.ds8(A + 0x6C) & 0x40:
			var who := ["call", G(w, 16, 1)]
			hooks.talk(0x15, 0xA)
			hooks.text(0xC0, 0xA, [who])
			hooks.text(0xD0, 0xA)
			if not on:
				hooks.text(0xD1, 0xA)
				hooks.talk(0x18, 0x2B, 0)
				hooks.text(0xBE, 0x2B)
			else:
				hooks.talk(0x18, 0x2B, 0)
				hooks.text(0xD2, 0x2B, [["call", G(w, 2, 1)]])
				hooks.text(0xAD, 0xA, [who])
			_p1m7_send(w, 16, 6 if on else 7, 14 if on else 12, 0x1E)
			hooks.wait()
			_orb(w, 0x6C, 0x40)
		_p1m7_landed(w, 16)
	for t in [[0x6E, 17, 51, 6, 7], [0x70, 18, 54, 6 if on else 7, 14 if on else 12]]:
		if not w.ds8(A + t[0]) & 1 and G(w, t[1], 5):
			_p1m7_fight(w, rng, t[1])
			if not G(w, t[2], 5) and not w.ds8(A + t[0]) & 0x40:
				_orb(w, t[0], 0x40)
				_p1m7_send(w, t[1], t[3], t[4])
			_p1m7_landed(w, t[1])
	if G(w, 15, 6) == 0x21 and not at(w, 15, 0x16, 7, 12):
		for t in [[23, 2], [41, 2], [46, 3]]:
			_p1m7_fired_on(w, rng, t[0], _p1m7_near(w, t[0], t[1]), hooks)
	if w.fault == "":
		_p1m7_hours(w, rng)
	return 0


## 0x39B: the airborne group ready and not called: [1, 0, the AP]
static func p1m7_menu(w: Pd2World, u: int) -> Variant:
	if p1m7_second(w) and w.ds8(A + 0x5C) & 0x41 == 0x40:
		return [1, 0, " 5" if crew_bit(w, u, 2) else "10"]
	return 0


static func _p1m7_face(w: Pd2World, rng: Pd2Random, c: int) -> int:
	var f := AdvScripts.talk_face(w, rng, c)
	return 0xB if c == 7 else 0xD if c == 0x18 else f


## 0x3FD: the airborne group sent for (the AP are not checked: kept)
static func p1m7_command(w: Pd2World, rng: Pd2Random, u: int, hooks: AdvScripts.Hooks) -> int:
	var cost := 5 if crew_bit(w, u, 2) else 10
	if w.ds8(A + 0x5C) & 0x41 != 0x40:
		return 0
	var c := w.sb(u, 0xB)
	if c < 0 or c >= 64:
		w.fault = "crew outside the table"
		return 0
	var ours := ["call", Flight.gb(w, w.cb(c, 5), 1)]
	var theirs := ["call", G(w, 15, 1)]
	if hooks.agree(0xB0, [theirs], 1) != 0:
		return 0
	Ai.spend_ap(w, u, cost)
	hooks.talk(_p1m7_face(w, rng, c), 0xA)
	hooks.text(0xAB, 0xA, [ours, theirs])
	hooks.text(0xB1, 0xA)
	hooks.talk(0x1A, 0x2B, 0)
	hooks.text(0xAD, 0x2B, [theirs])
	_lines(hooks, [0xB2, 0x2B, 0xB3, 0x2B])
	hooks.text(0xAD, 0xA, [ours])
	hooks.wait()
	var drop := _p1m7_drop(w)
	_p1m7_send(w, 15, drop.x, drop.y, 0xA)
	_orb(w, 0x5C, 1)
	return 0


## 0x2AC1 (site or 0x91): MAP_CHG.PCK's entry; past the barriers, with blow, who stands there is destroyed
static func _p1m7_patch(w: Pd2World, n: int, blow: bool, hooks: AdvScripts.Hooks) -> void:
	for r in AdvScripts._patch_records(w, n if n == 0x91 else n + 0x33, hooks):
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])
		if n > 2 and blow:
			for _i in 2:
				var u := AdvScripts.occ(w, r[0], r[1])
				if u == -1:
					break
				Action.destroy_pc98(w, u)


## 0x2BA6: the losses, then the end's code (0x80: the enemy's commander, unit 75, caught)
static func _p1m7_grade(w: Pd2World, rng: Pd2Random, left: bool) -> int:
	if left:
		for k in 252:
			if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 5 == 4 and w.ub(k, 9) != 0xFF \
					and rng.r16(100) % 4 != 2:
				w.setb(k, 0, w.ub(k, 0) | 1)
				w.setb(k, 0xD, 0)
	if _p1m7_low(w, 0x5D) != 6:
		return 0x82
	return 0x80 if w.ub(75, 0) & 1 else 0x83


## 0x2C6E: the second map; with the flag its start: no charges, no sensors, the strikes given up
static func _p1m7_load(w: Pd2World, reset: bool, hooks: AdvScripts.Hooks) -> void:
	if not p1m7_second(w):
		return
	_p1m1_map(w, hooks, P1M7_CHUNK)
	if w.fault != "":
		return
	var s: PackedByteArray = w.map_chunks[P1M7_CHUNK][2]
	w.terrain = s + w.terrain.slice(s.size())
	w.fire_point = Vector2i(7, 12)
	if not reset:
		return
	w.bombs.fill(0)
	w.sensors.fill(0)
	w.pc98_gap.fill(0)
	for i in 5:
		w.ds[i] = 0                              # (the 42nd sensor ends in the block)
	for y in MAP:
		for x in MAP:
			if w.on_map(x, y):
				w.F[x + MAP * y] &= 0xFE
	for g in 64:
		if G(w, g, 5) and type_of(w, g) in [0x50, 0x30, 0x40] and st45(w, g) == 2 and st67(w, g) == 2:
			var l := members(w, g)
			if l.any(func(k: int) -> bool: return Flight.ub(w, k, 6) != 0):
				for k in l:
					w.setb(k, 6, 0)
					w.setb(k, 7, 0xFF)
					w.setb(k, 8, 0xFF)
				set_st(w, g, 2, 0)


## 0x30C8: who is where on the second map
static func _p1m7_cross(w: Pd2World) -> void:
	for k in 64:
		if not w.ub(k, 0x36) and w.ub(k, 0) & 0xD == 0xC and w.ub(k, 0xD):
			duty(w, k, false)
			put(w, k, 0x36, 1)
	for k in range(40, 254):
		if AdvScripts.in_play(w, k):
			duty(w, k, false)
			put(w, k, 0x24, 1)
			w.setb(k, 7, 0)
			w.setb(k, 8, 0)
			if not Action.can_move(w, k):
				Action.destroy_pc98(w, k)
	for k in range(160, 196):
		duty(w, k, true)
	for g in range(23, 34):
		if not G(w, g, 5) or at(w, g, 0x16, 7, 12):
			continue
		if at(w, g, 0x1A, 7, 10) or st45(w, g) == 2:
			_p1m7_send(w, g, 7, 12)
			_p1m7_spread(w, g, 7, 12)
	if G(w, 55, 5):
		Ai.group_retarget(w, 55, 7, 12, true)
		set_st(w, 55 if w.fix_bugs else 34, 1, 0)     # (M22: group 34's, not its own)
		_p1m7_spread(w, 55, 7, 12)


## 0x27A9: a barrier whose charges are ready: blow it up now?
static func _p1m7_barrier(w: Pd2World, n: int, hooks: AdvScripts.Hooks) -> void:
	if p1m7_second(w):
		return
	hooks.refresh()
	if hooks.agree(0xAA, [], 1) != 0:
		return
	hooks.refresh()
	var x := 0x23
	var d := -1
	var y := n + 0x15
	for _i in n + 2:
		if w.on_map(x, y):
			AdvScripts.explosion(w, hooks, x, y)
		x = 0x23 + d
		d = -d
		if d == -1:
			d = -2
	_p1m7_patch(w, n, true, hooks)
	_orb(w, 0x4E + 2 * n, 1)
	if n == 2:
		w.set_ds8(A + 0xF1, 2)


## the group's first speaker [crew, face]; nobody: P7
static func _p1m7_group(w: Pd2World, rng: Pd2Random, g: int) -> Array:
	var s := group_speakers(w, rng, g)
	if s.is_empty():
		_face(w, null)
		return [-1, 0]
	return s.slice(0, 2)


## headquarters' two
static func _p1m7_command(hooks: AdvScripts.Hooks) -> void:
	hooks.talk(0x18, 0x1A, 0)
	hooks.talk(0x10, 0x1A, 1)


## 0x3AF2: headquarters to squad 1: the assault is over
static func _p1m7_over_talk(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := _p1m7_group(w, rng, 0)
	if w.fault != "":
		return
	_p1m7_command(hooks)
	hooks.text(0xC3, 0x1A, [P1M7_FOX])
	hooks.talk(0xD if s[0] == 0x18 else s[1], 0xB)
	hooks.text(0xFE, 0xB, [P1M7_FOX])
	hooks.talk(0x19, 0x1A, 0)
	_lines(hooks, [0xE9, 0x1A, 0xEA, 0x1A, 0xEB, 0x1A])
	hooks.wait()


## 0x332C: area 7-10 cleared by turn 16: squad 1 is to go on to area 7-12
static func _p1m7_orders(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var us := ["call", G(w, 0, 1)]
	var them := ["call", G(w, 16, 1)]
	var s := _squad(w, rng)
	if s.is_empty():
		return
	hooks.talk(s[0], 0xA)
	hooks.text(0xC0, 0xA, [us])
	hooks.talk(0x18, 0x2B, 0)
	_lines(hooks, [0xC1, 0x2B, 0xC2, 0xA, 0xAC, 0x2B])
	hooks.wait(0)
	hooks.text(0xC3, 0x2B, [them])
	hooks.talk(0x15, 0xA)
	hooks.text(0xBF, 0xA, [them])
	hooks.text(0xC4, 0x2B)
	hooks.text(0xC5, 0xA, [["num", 5 * (G(w, 43, 5) + G(w, 44, 5) + G(w, 45, 5))]])
	hooks.text(0xC6, 0x2B, [us])
	hooks.text(0xAD, 0xA, [them])
	hooks.wait(0)
	hooks.text(0xC3, 0x2B, [us])
	hooks.talk(s[0], 0xA)
	hooks.text(0xBF, 0xA, [us])
	hooks.map_line(0xB4, 0x11C, 0xB4, 0x14C)
	hooks.text(0xC7, 0x2B, [us])
	hooks.map_line(0xB4, 0x11C, 0xB4, 0x14C)     # (drawn again: gone)
	hooks.text(0xC8, 0x2B, [["num", 5 * (17 - w.mission_turn)]])
	hooks.picture(7)
	hooks.text(0xC9, 0x2B)
	hooks.picture_wait()
	hooks.text(0xCA, 0x2B)
	hooks.text(0xAD, 0xA, [us])
	hooks.wait()
	hooks.picture_close()


## everyone of the first map gone, squad 1 ordered on: the second map
static func _p1m7_main_map(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	_orb(w, 0x60, 1)
	if type_of(w, 0) == 0x70:
		_p1m7_place(w, 0, 7, 11)
		Ai.group_retarget(w, 0, 7, 12, true)
		setG(w, 0, 0x1C, 0x48)
		set_st(w, 0, 1, 0)
	_p1m7_load(w, true, hooks)
	_p1m7_cross(w)
	AdvScripts._speech_window(w, rng, hooks, 7)
	Mission.rebuild_occupancy(w)
	Turn.clear_view(w, 0)
	Turn.clear_view(w, 3)
	hooks.main_map()
	w.set_ds8(A + 0xF1, 0)


## stage 0 on the first map
static func _p1m7_enemy_hour(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	for n in [1, 2]:
		if w.ds8(A + 0x4E + 2 * n) & 0x41 == 0x40:
			_p1m7_barrier(w, n, hooks)
	if w.mission_turn >= 12 and not w.ds8(A + 0x5E) & 0x40 and not _p1m7_low(w, 0x67):
		_p1m7_set_low(w, 0x67, 1)
		if G(w, 37, 5):
			_p1m7_send(w, 37, 7, 10)
	if w.mission_turn >= 2 and not w.ds8(A + 0x66) & 0x80:
		_orb(w, 0x66, 0x80)
		for g in [31, 32]:
			_p1m7_send(w, g, 7, 10, 30 * (g - 30))
		_p1m7_send(w, 55, 7, 10, 0xA)
	if not w.ds8(A + 0x66) & 0x40:
		_orb(w, 0x66, 0x40)
		_p1m7_send(w, 33, 7, 10, 0xA)
	if w.ds8(A + 0x5E) & 0x41 != 1:
		return
	for k in range(40, 254):                     # (squad 1 stayed: what reaches the south edge goes on)
		if AdvScripts.in_play(w, k) and w.sb(k, 0x36) >= 3 and w.ub(k, 0xA) == 0x46:
			Action.take_off_map_pc98(w, k)
	for g in range(23, 64):
		if not G(w, g, 5) or type_of(w, g) != 0xF0 or _p1m7_at(w, g) != _p1m7_drop(w):
			continue
		var n := 0                               # (M23: units 0-15 are asked for, not the members)
		for i in 16:
			var k := G(w, g, 6 + i)
			n += int(k != 0xFF and not AdvScripts.in_play(w, k if w.fix_bugs else i))
		if G(w, g, 5) == n:
			_p1m7_place(w, g, 7, 11)
			_p1m7_send(w, g, 7, 12)


## the assault's progress: the mean of the two units' hours
static func _p1m7_inside(w: Pd2World) -> void:
	var b := w.ds8(A + 0x65)
	_p1m7_set_low(w, 0x5D, ((b & 0xF) + (b >> 4)) >> 1)


## 0x9CD: group 15 at (8, 11): ready, with unit 33 or without
static func _p1m7_airborne_ready(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var s := _p1m3_squad(w, rng)
	if w.fault != "":
		return
	hooks.talk(0x1A, 0xA)
	var both := G(w, 15, 6) != 0xFF
	hooks.text(0xCB, 0xA, [["call", 0x1E]])
	_lines(hooks, [0xCD if both else 0xCE, 0xA, 0xCC, 0xA])
	if st45(w, 0) == 2 and st67(w, 0) == 2:
		var v := _p1m3_voice(w, s)
		if w.fault != "":
			return
		hooks.talk(v[0], 0x2B, 0)
		hooks.text(0xAD, 0x2B, [["call", 0]])
	set_st(w, 15, 2, 2)
	setG(w, 15, 5, 2 if both else 1)
	setG(w, 15, 7 if both else 6, 0x22)
	_orb(w, 0x5C, 0x40)
	hooks.wait()


## stage 0 on the second map
static func _p1m7_enemy_hour2(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var there := st45(w, 15) == 2 and not st67(w, 15)
	if not w.ds8(A + 0x5C) & 0x40 and at(w, 15, 0x16, 8, 11) and there:
		_p1m7_airborne_ready(w, rng, hooks)
		if w.fault != "":
			return
	if not w.ds8(A + 0x5C) & 0x80 and G(w, 0, 5) + G(w, 6, 5) and at(w, 15, 0x16, 7, 12) \
			and st45(w, 15) == 2 and not st67(w, 15):
		w.setb(33, 0x36, 0)
		w.setb(34, 0x36, 0)
		_orb(w, 0x5C, 0x80)
	var b := w.ds8(A + 0x65)
	if w.ds8(A + 0x64) & 0x40 and b & 0xF < 0xF:
		_p1m7_set_low(w, 0x65, (b & 0xF) + 1)
	if w.ds8(A + 0x64) & 0x80 and b >> 4 < 0xF:
		_p1m7_set_high(w, 0x65, (b >> 4) + 1)
	_p1m7_inside(w)
	if w.ub(75, 9) == 1:                         # (the commander at the west edge: away)
		Action.take_off_map_pc98(w, 75)


## stage 1 on the first map: group 15 waits, then goes in by itself; the end's code, or -1
static func _p1m7_airborne(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	if not w.ds8(A + 0x5C) & 0x40:
		if st45(w, 15) != 2 or st67(w, 15):
			return -1
		var both := not w.ub(33, 0) & 1
		if not both:
			_orb(w, 0x64, 0x80)
			setG(w, 15, 5, 1)
			setG(w, 15, 6, 0x22)
			_p1m7_place(w, 15, 8, 11)
			setG(w, 15, 2, G(w, 15, 2) & 0xF1 | 2)
		hooks.talk(0x1A, 0xA)
		hooks.text(0xCB, 0xA, [["call", 0x1E]])
		_lines(hooks, [0xCD, 0xA, 0xCF, 0xA] if both else [0xCE, 0xA])
		hooks.wait()
		if both:
			setG(w, 15, 5, G(w, 15, 5) + 1)
			setG(w, 15, 7, 0x22)
			_orb(w, 0x64, 0xC0)
		set_st(w, 15, 1)
		setG(w, 15, 2, G(w, 15, 2) & 0xF1 | 2)
		Ai.group_retarget(w, 15, 7, 12, true)
		setG(w, 15, 0x1C, 0xA)
		_orb(w, 0x5C, 0x40)
		return -1
	if st45(w, 15) == 2 and not st67(w, 15):
		set_st(w, 15, 2, 1)
		_p1m7_set_high(w, 0x5D, 1)
	var n := w.ds8(A + 0x5D) >> 4
	if n < 5:
		n += 1
		_p1m7_set_high(w, 0x5D, n)
	if n == 5 and not _p1m7_low(w, 0x5D):
		hooks.talk(0x1A, 0xA)
		hooks.text(0xAF, 0xA)
		hooks.wait()
	var b := w.ds8(A + 0x65)
	if n == 5:
		if w.ds8(A + 0x64) & 0x40:
			_p1m7_set_low(w, 0x65, (b & 0xF) + 1)
		if w.ds8(A + 0x64) & 0x80:
			_p1m7_set_high(w, 0x65, (b >> 4) + 1)
	_p1m7_inside(w)
	if _p1m7_low(w, 0x5D) == 6:
		_p1m7_over_talk(w, rng, hooks)
		return _p1m7_grade(w, rng, false)
	return -1


## in play, for a member's byte: 0xFF reads past unit 254 (group 0's own record)
static func _p1m7_slot_in_play(w: Pd2World, k: int) -> int:
	if k < 255:
		return AdvScripts.in_play(w, k)
	var r0 := Flight.ub(w, k, 0)
	return int(w.on_map(Pd2World.s8(Flight.ub(w, k, 9)), Pd2World.s8(Flight.ub(w, k, 10))) and r0 & 8 \
			and Flight.ub(w, k, 0xD) and not r0 & 1 and r0 & 4)


## squad 1 ordered on: who stands on the south edge leaves? Asked again for all of them until a name number
## above 1 comes last (the names are kept in the loop's counter: kept)
static func _p1m7_south(w: Pd2World, hooks: AdvScripts.Hooks) -> void:
	var n := 0
	while n < 2:
		for k in 40:
			if not AdvScripts.in_play(w, k) or w.sb(k, 0xA) < 0x45:
				continue
			var p := pos(w, k)
			MissionScripts.set_target_mark(w, p.x, p.y)
			hooks.scroll(p.x, p.y)
			w.F[p.x + MAP * p.y] &= 0xFD
			var c := w.sb(k, 0xB)
			n = 1 if c < 0 else Pd2World.s8(w.cb(c, 0))
			if hooks.ask(0xAE, [["name", n], ["name2", n]]) == 1:
				w.setb(k, 8, w.ub(k, 9))
				Action.take_off_map_pc98(w, k)
		n += 1


## after turn 16 with squad 1 still there: it stays; who had left comes back on the south edge
static func _p1m7_stay(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	w.set_ds8(A + 0x5E, w.ds8(A + 0x5E) & 0xBF)
	var s := _p1m7_group(w, rng, 0)
	if w.fault != "":
		return
	_p1m7_command(hooks)
	hooks.text(0xC3, 0x1A, [P1M7_FOX])
	hooks.talk(s[1], 0xB)
	hooks.text(0xFE, 0xB, [P1M7_FOX])
	_lines(hooks, [0xED, 0x1A, 0xEE, 0x1A, 0xDA, 0xB])
	hooks.wait()
	var back := false
	for k in members(w, 0):
		var r0 := w.ub(k, 0)
		if not AdvScripts.in_play(w, k) and not r0 & 1 and w.ub(k, 0xD) and r0 & 8 and not w.ub(k, 7) \
				and w.ub(k, 8) > 0 and w.ub(k, 8) < 0x46:
			put(w, k, w.ub(k, 8), 0x46)
			duty(w, k, false)
			back = true
	if back:
		set_st(w, 0, 2, 0)


## stage 1 on the first map: the end's code, or -1
static func _p1m7_player_hour(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	var end := _p1m7_airborne(w, rng, hooks)
	if end != -1 or w.fault != "":
		return end
	if not w.ds8(A + 0x5E) & 1 and not range(0x4C, 0x64).any(func(k: int) -> bool:
			return w.ub(k, 0x36) == 3 and AdvScripts.in_play(w, k)):
		_orb(w, 0x5E, 1)
		if w.mission_turn <= 16:
			_p1m7_orders(w, rng, hooks)
			_orb(w, 0x5E, 0x40)
		else:
			var s := _p1m7_group(w, rng, 0)
			if w.fault != "":
				return -1
			hooks.talk(s[1], 0xB)
			hooks.text(0xC0, 0xB, [P1M7_FOX])
			hooks.text(0xC2, 0xB)
			_p1m7_command(hooks)
			_lines(hooks, [0xBE, 0x1A, 0xEC, 0x1A, 0xDA, 0xB])
			hooks.wait()
	if w.fault == "" and w.ds8(A + 0x5E) & 0x40:
		_p1m7_south(w, hooks)
		var n := 0
		for i in 16:
			n += _p1m7_slot_in_play(w, G(w, 0, 6 + i))
		if w.mission_turn > 16 and n:
			_p1m7_stay(w, rng, hooks)
	return -1


## 0x13E8: the enemy's commander breaks out: the talk (crew 38's +4 of 0xFE: they know each other), unit 75
static func _p1m7_commander(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	_orb(w, 0x76, 1)
	var s := []
	if G(w, 0, 5):
		s = _p1m7_group(w, rng, 0)
		if w.fault != "":
			return
	elif G(w, 6, 5):
		s = [null, 0xD]
	if not s.is_empty():
		hooks.talk(0x1C, 0xA)
		if w.cb(38, 4) == 0xFE:
			hooks.text(0x101, 0xA)
			hooks.talk(s[1], 0x2B, 0)
			_said(hooks, [-0x102, -0x103, 0x104, 0x105])
			if s[0] == null:
				_face(w, null)
				if w.fault != "":
					return
			_said(hooks, [0x106, -0x107, 0x108] if s[0] == 0 else [0x109])
			_said(hooks, [0x10A, 0x10B, -0x10C, -0x10D, 0x10E, 0x10F, 0x110, 0x111])
			hooks.wait(2)
			_said(hooks, [0x112, 0x113, 0x114])
			hooks.wait(0)
			hooks.talk(s[1], 0x2B, 0)
			hooks.text(0x115, 0x2B)
		else:
			hooks.text(0x116, 0xA)
			hooks.talk(s[1], 0x2B, 0)
			_said(hooks, [-0x117, 0x118, 0x119, 0x111, 0x11A])
			hooks.wait(0)
			hooks.text(0x11B, 0x2B)
		_said(hooks, [-0x11C, -0x11D])
		hooks.wait()
	_p1m7_patch(w, 0x91, true, hooks)
	w.O[0x30 + MAP * 0x32] = 0x4C
	for t in [[0xB, 0x26], [9, 0x30], [0xA, 0x32], [7, 1], [8, 0x32], [0xD, 0x64]]:
		w.setb(75, t[0], t[1])
	w.setb(75, 0, (w.ub(75, 0) | 8) & 0xFE)


## 0x1764: crew 24 and the first of 22, 23, 25, 26 not on duty come in: group 6, its flight group 7 in seven turns
static func _p1m7_late(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	_orb(w, 0x7A, 1)
	var k := -1
	for i in [22, 23, 25, 26]:
		if not w.ub(i, 0) & 4:
			k = i
			break
	if k == -1 or w.ub(24, 0) & 4:
		return
	for t in [[24, 254, 6], [k, 39, 7]]:
		for f in 55:
			w.setb(t[0], f, w.ub(t[1], f))
		w.setb(t[0], 0xB, t[0])
		w.setb(t[0], 0, w.ub(t[0], 0) | 4)
		if t[2] == 6:
			w.setb(t[0], 0x36, 0)
		w.crew[16 * t[0] + 5] = t[2]
	setG(w, 6, 5, 1)
	setG(w, 6, 6, 24)
	setG(w, 6, 0x18, 0xFF)
	setG(w, 7, 5, 1)
	setG(w, 7, 6, k)
	setG(w, 7, 0x18, 14)
	setG(w, 7, 0x19, 6)
	setg16(w, 7, 0x1D, w.mission_turn + 7)
	var s := _p1m3_squad(w, rng)
	if w.fault != "":
		return
	hooks.talk(AdvScripts.talk_face(w, rng, k), 0x2A, 0)
	hooks.talk(rng.r16(2) + 7, 0x2A, 1)
	var v := _p1m3_voice(w, s)
	if w.fault != "":
		return
	var c: int = s[0] if not s.is_empty() else -1
	var l := []                                      # their line, ours, theirs, ours
	if k == 22:
		l = [[0xEF], [0xF0], [0xF1], [0xF2]] if c == 0 else [[0xF3], [0xF4], [0xF1], [0xF5]]
	elif c == 0:
		l = [[0xF6], [0xF7], [0xF8], [0xF9]] if k == 23 else [[0xFA], [0xFB, _name(w, k, true)], [0xFC], [0xF9]]
	elif k == 23:
		l = [[0xF6], [0xFD], [0xF1], [0xFF]]         # (no call sign passed, and the text has none)
	else:
		l = [[0x100, ["call", 7], ["call", 0]], [0xFF, ["call", 0]]]
	hooks.text(l[0][0], 0x2A, l[0].slice(1))
	hooks.talk(v[0], 0xB)
	hooks.text(l[1][0], 0xB, l[1].slice(1))
	for i in range(2, l.size()):
		hooks.text(l[i][0], 0x2A if i == 2 else 0xB)
	hooks.wait()


## 0x1ACD: the squad's talk on the assault, at 2 and at 4; at 6 the end's code (else -1)
static func _p1m7_progress(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	var b := w.ds8(A + 0x65)
	var minutes := ["num", 5 * maxi(b & 0xF, b >> 4)]
	var l := range(27).filter(func(i: int) -> bool: return AdvScripts.in_play(w, i))
	var a: int = l[0] if not l.is_empty() else -1
	var o: int = l[-1] if l.size() > 1 else -1
	var face := _p1m7_face(w, rng, o) if o != -1 else -1
	var face1 := _p1m7_face(w, rng, a)
	var n := _p1m7_low(w, 0x5D)
	if n == 6:
		var end := _p1m7_grade(w, rng, false)
		_p1m7_over_talk(w, rng, hooks)
		return end
	var bit: int = {2: 0x40, 4: 0x80}.get(n, 0)
	if not bit or w.ds8(A + 0x78) & bit:
		return -1
	_orb(w, 0x78, bit)
	var which := 0 if not w.ds8(A + 0x64) & 0x40 else 1 if not w.ds8(A + 0x64) & 0x80 else -1
	var by: Array = P1M7_BY[maxi(which, 0)]
	var there := which != -1 and AdvScripts.in_play(w, 0x21 + which)
	if n == 2:
		hooks.talk(face if o != -1 else face1, 0xA)
		hooks.text(0xD3, 0xA, [minutes])
		if which != -1:
			if o != -1:
				hooks.talk(face1, 0x2B, 0)
				hooks.text(0xD4, 0x2B, [_name(w, o, true)])
				if there and which == 0:
					hooks.text(0xD7, 0x2B)
				else:
					hooks.text(0xDB if there else 0xD5, 0x2B, [by])
			else:
				hooks.text(0xD8 if there else 0xD6, 0xA, [by])
		hooks.wait()
		return -1
	if which == -1:
		return -1
	if o == -1:                                      # (the face is the other one's: not set)
		_face(w, null)
		if w.fault != "":
			return -1
		hooks.talk(face1, 0xA)
		hooks.text(0xE7 if there else 0xE4, 0xA, [minutes, by])
		hooks.text(0xE8 if there else 0xE5, 0xA)
		hooks.wait()
		return -1
	hooks.talk(face, 0xA)
	var older := a == 0 or o >= 0x10 and a < 0x10
	if older:
		hooks.text(0xDD, 0xA, [minutes, _name(w, a), ["rank", w.cb(a, 0xE) & 0x1F]])
	else:
		hooks.text(0xDC, 0xA, [minutes, _name(w, a, true)])
	hooks.talk(face1, 0x2B, 0)
	hooks.text(0xE0 if not older and not there and which == 0 else 0xDE, 0x2B, [_name(w, o, true)])
	if older:
		hooks.text(0xDB if there else 0xDF, 0x2B if there else 0xA, [by])
		_said(hooks, [-0xD9, 0xDA])
	else:
		hooks.text(0xE6 if there else 0xE1, 0xA, [by])
		_said(hooks, [-0xE2, 0xE3])
	hooks.wait()
	return -1


## stage 1 on the second map: the end's code, or -1
static func _p1m7_player_hour2(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x5C) & 0x80:
		if not w.ds8(A + 0x64) & 0x40 and w.ub(33, 9) == 0x2D and w.ub(33, 0xA) == 0x2F:
			w.setb(33, 0x36, 2)
			_orb(w, 0x64, 0x40)
			_p1m7_set_low(w, 0x65, 1)
			var c := w.sb(33, 0xB)
			hooks.unit_window(1 if c < 0 else Pd2World.s8(w.cb(c, 1)), 0xAF)
		if not w.ds8(A + 0x64) & 0x80 and w.ub(34, 9) == 0x31 and w.ub(34, 0xA) == 0x3A:
			Action.take_off_map_pc98(w, 34)
			hooks.redraw_hex(0x31, 0x3A)
			_orb(w, 0x64, 0x80)
			_p1m7_set_high(w, 0x65, 1)
			hooks.talk(0x1A, 0xA)
			hooks.text(0xAF, 0xA)
			hooks.wait()
	if not w.ds8(A + 0xF1) and range(40).any(func(k: int) -> bool:
			return AdvScripts.in_play(w, k) and w.sb(k, 0xA) >= 0x14):
		w.set_ds8(A + 0xF1, 2)
	if not w.ds8(A + 0x76) & 1 and w.ds8(A + 0x78) & 0x40:
		_p1m7_commander(w, rng, hooks)
	if w.fault == "" and not w.ds8(A + 0x7A) & 1:
		_p1m7_late(w, rng, hooks)
	return _p1m7_progress(w, rng, hooks) if w.fault == "" else -1


## 0x24D4: the enemy's losses of the missions before, the groups' places, the squads' answers
static func _p1m7_start(w: Pd2World, rng: Pd2Random, hooks: AdvScripts.Hooks) -> void:
	var n := w.ds8(A + 0x4A) + w.ds8(A + 0x4C)
	if n == 0x80:
		for k in range(40, 75):
			Action.destroy_pc98(w, k)
	elif n == 0x83:
		for k in range(40, 75, 3):
			for d in [[0, 1], [0, 2], [1, 2]][rng.r16(3)]:
				Action.destroy_pc98(w, k + d)
	AdvScripts.group_scan_pc98(w)
	_orb(w, 0x4E, 1)
	set_st(w, 0, 1, 0)
	for k in members(w, 0):
		put(w, k, 0x41, 1)
	set_st(w, 4, 1)
	set_st(w, 2, 1)
	_p1m7_command(hooks)
	hooks.text(0xB6, 0x1A)
	hooks.talk(0x15, 0xB)
	for c in [42, 43, 44]:
		hooks.text(0xAD, 0xB, [["call", c]])
	hooks.wait(0)
	for g in [0, 2, 4]:
		var s := _p1m7_group(w, rng, g)
		if w.fault != "":
			return
		hooks.talk(s[1], 0xB)
		hooks.text(0xAD, 0xB, [["call", g]])
		if s[0] == 0:
			hooks.text(0xB8, 0xB)
		if g:                                        # (a squad past six: as many fewer of the enemy's: kept)
			var t: int = 34 + 3 * g
			for _i in maxi(G(w, g, 5) - 6, 0):
				if G(w, t, 5):
					setG(w, t, 5, G(w, t, 5) - 1)
					if G(w, t, 5) >= 29:
						w.fault = "a group count past the record"
						return
					setG(w, t, 6 + G(w, t, 5), 0xFF)
		hooks.wait(0)
	hooks.wait()
	_p1m7_place(w, 0, 7, 10)
	setG(w, 0, 2, G(w, 0, 2) & 0x3F)
	for t in [[2, 9, 14], [4, 9, 12], [16, 5, 14], [17, 4, 10], [18, 3, 12]]:
		_p1m7_place(w, t[0], t[1], t[2])


## 0x5E2 (rules.p1m7_turn)
static func p1m7_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: AdvScripts.Hooks) -> int:
	if w.ds8(A + 0x4E) & 1:
		var there := false
		var waiting := false
		for k in 252:
			if AdvScripts.in_play(w, k):
				there = there or w.ub(k, 0x36) != 3
			elif not w.ub(k, 0x36) and w.ub(k, 8) and not w.ub(k, 0) & 1:
				var c := w.sb(k, 0xB)
				if c < 0 or c >= 64:
					w.fault = "crew outside the table"
					return 0
				waiting = waiting or not w.cb(c, 3)
		if w.ds8(A + 0x5E) & 0x41 == 0x41 and not there and waiting and not p1m7_second(w):
			if stage == 0:
				_p1m7_main_map(w, rng, hooks)
				if w.fault != "":
					return 0
			there = true
		if not there:
			w.set_ds8(A + 0xF2, _p1m7_grade(w, rng, true))
			return 0
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		p1m7_speech(w, rng, hooks)
		if w.fault != "":
			return 0
		if p1m7_second(w):
			_p1m7_enemy_hour2(w, rng, hooks)
		else:
			_p1m7_enemy_hour(w, hooks)
	elif stage == 1:
		var end := _p1m7_player_hour2(w, rng, hooks) if p1m7_second(w) else _p1m7_player_hour(w, rng, hooks)
		if end != -1 and w.fault == "":
			w.set_ds8(A + 0xF2, end)
			return 0
	if w.fault == "" and not w.ds8(A + 0x4E) & 1:
		_p1m7_start(w, rng, hooks)
	return 0


static func p1m7_over(w: Pd2World, rng: Pd2Random, _hooks: AdvScripts.Hooks) -> int:
	w.set_ds8(A + 0xF2, _p1m7_grade(w, rng, true))
	return 0


## 0x2817: a charge's place: the barriers' own charges laid here (0x14 + the barrier), places 3-6; -2 refused, -1 none
static func p1m7_place(w: Pd2World, u: int, hooks: AdvScripts.Hooks) -> int:
	var i := P1M7_SITES.find(pos(w, u))
	if p1m7_second(w) or i == -1:
		return -1
	if i > 4:
		return -1 if w.ds8(A + 0x4A + 2 * i) & 1 else i - 2
	var s := 1 if i < 2 else 2
	var k := 0x4E + 2 * s
	var laid := w.ds8(A + k) >> 7 if i in [0, 2] else _p1m7_low(w, k + 1) if i in [1, 3] else w.ds8(A + k + 1) >> 4
	if laid == 1:
		if w.ds8(A + k) & 1:
			return -1
		hooks.line2(0xA9)
		return -2
	if hooks.ask(0xA8) != 1:
		return -2
	if i in [0, 2]:
		_orb(w, k, 0x80)
	elif i == 4:
		_p1m7_set_high(w, k + 1, 1)
	else:
		_p1m7_set_low(w, k + 1, 1)
	if w.ds8(A + 0x50) & 0x80 and _p1m7_low(w, 0x51) == 1:
		_orb(w, 0x50, 0x40)
	if w.ds8(A + 0x52) & 0x80 and w.ds8(A + 0x53) == 0x11:
		_orb(w, 0x52, 0x40)
	return s + 0x14


static func p1m7_redo(w: Pd2World, hooks: AdvScripts.Hooks) -> int:
	_p1m7_load(w, false, hooks)
	if not p1m7_second(w):
		for s in range(1, 7):
			if w.ds8(A + 0x4E + 2 * s) & 1:
				_p1m7_patch(w, s, false, hooks)
	elif w.ds8(A + 0x76) & 1:
		_p1m7_patch(w, 0x91, false, hooks)
	return 0


static func p1m7_blast(w: Pd2World, i: int, hooks: AdvScripts.Hooks) -> int:
	var s := Pd2World.s8(w.bombs[4 * i + 3])
	if p1m7_second(w) or w.ds8(A + 0x4E + 2 * s) & 1:
		return 0
	_orb(w, 0x4E + 2 * s, 0x41 if s in [4, 5, 6] else 1)
	_p1m7_patch(w, s, true, hooks)
	return 0


# --- the dispatch (rules.MISSION_SCRIPTS_ADV) ---

static func run(w: Pd2World, rng: Pd2Random, m: int, role: String, hooks: AdvScripts.Hooks, arg := 0) -> Variant:
	match role:
		"speech":
			match m:
				1: return p1m1_speech(w, rng, hooks)
				2: return p1m2_speech(w, rng, hooks)
				3: return p1m3_speech(w, rng, hooks)
				4, 5: return AdvScripts._flight_turn(w, rng, hooks)
				6: return p1m6_speech(w, rng, hooks)
				7: return p1m7_speech(w, rng, hooks)
		"menu":
			match m:
				1: return p1m1_menu(w, arg)
				2: return p1m2_menu(w, arg)
				3: return p1m3_menu(w, arg)
				4: return p1m4_menu(w, arg)
				5: return 0
				6: return p1m6_menu(w, arg)
				7: return p1m7_menu(w, arg)
		"command":
			match m:
				1: return p1m1_command(w, rng, arg, hooks)
				2: return p1m2_command(w, rng, arg, hooks)
				3: return p1m3_command(w, rng, arg, hooks)
				4: return p1m4_command(w, rng, arg, hooks)
				5: return 0
				6: return p1m6_command(w, rng, arg, hooks)
				7: return p1m7_command(w, rng, arg, hooks)
		"turn":
			match m:
				1: return p1m1_turn(w, rng, arg, hooks)
				2: return p1m2_turn(w, rng, arg, hooks)
				3: return p1m3_turn(w, rng, arg, hooks)
				4: return p1m4_turn(w, rng, arg, hooks)
				5: return p1m5_turn(w, rng, arg, hooks)
				6: return p1m6_turn(w, rng, arg, hooks)
				7: return p1m7_turn(w, rng, arg, hooks)
		"over":
			match m:
				1: return p1m1_over(w, rng, hooks)
				2: return p1m2_over(w, rng, hooks)
				3: return p1m3_over(w, rng, hooks)
				4: return p1m4_over(w, rng, hooks)
				5: return p1m5_over(w, rng, hooks)
				6: return p1m6_over(w, rng, hooks)
				7: return p1m7_over(w, rng, hooks)
		"place":
			match m:
				1: return p1m1_place(w, arg, hooks, rng)
				2: return p1m2_place(w, arg, hooks, rng)
				3: return p1m3_place(w, arg, hooks, rng)
				4: return p1m4_place(w, arg, hooks, rng)
				5: return p1m5_place(w, arg, hooks, rng)
				6: return p1m6_place(w, arg)
				7: return p1m7_place(w, arg, hooks)
		"redo":
			match m:
				1: return p1m1_redo(w, hooks)
				2: return p1m2_redo(w, hooks)
				3: return p1m3_redo(w, hooks)
				4: return p1m4_redo(w, hooks)
				5: return p1m5_redo(w, hooks)
				6: return p1m6_redo(w, rng, hooks)
				7: return p1m7_redo(w, hooks)
		"blast":
			match m:
				1: return p1m1_blast(w, arg, hooks)
				2: return p1m1_blast(w, arg, hooks)
				3: return p1m3_blast(w, arg, hooks)
				4: return p1m4_blast(w, arg, hooks)
				5: return p1m5_blast(w, arg, hooks)
				6: return p1m6_blast(w, rng, hooks)
				7: return p1m7_blast(w, arg, hooks)
	return 0

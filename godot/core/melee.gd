class_name Melee
extends RefCounted
## Melee (Pd2.exe 0x424490, one strike 0x425170; rules.melee / melee_strike;
## RULES.md 3).

const W := preload("res://core/world.gd")
const MELEE_WEAPON_WARHEAD := 11
## the window's texts: [TACTICS3 DS, Pd2.exe] (rules.MELEE_TEXTS; the same bytes in both)
const TEXTS := {"name": [0x8DD0, 0x513EEC], "attacker": [0x8DD9, 0x513EF8],
	"defender": [0x8DE0, 0x513F00], "value": [0x8DE7, 0x513F08], "bonus": [0x8DF7, 0x513F18],
	"name_a": [0x8E07, 0x513F28], "machine_a": [0x8E0B, 0x513F2C], "hp_a": [0x8E10, 0x513F34],
	"hp_b": [0x8E16, 0x513F3C], "machine_b": [0x8E1B, 0x513F44], "name_b": [0x8E1F, 0x513F48]}
const UNITS_ADDR := 0x506C93


static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


static func _s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


static func _cdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


## The bar for condition c of unit u (rules.melee_bar_length): c * 100 / max * 200 / 100,
## 0 to 200 (max the machine's +2); TACTICS3 in 16 bits (wraps past 32767), Plus Dash in 32
## (signed for the strike's "before"). A maximum of 0 (none in the games' tables: TACTICS3
## exits, Plus Dash ends the melee) is kept as an empty bar.
static func bar_length(w: Pd2World, u: int, c: int, signed := false) -> int:
	var mx := w.umachine(u, 2)
	if mx == 0:
		return 0
	var v: int
	if w.pc98:
		v = _cdiv(_s16(_cdiv(_s16(c * 100), mx) * 200), 100)
	elif signed:
		v = _cdiv(_s32(_cdiv(_s32(c * 100), mx) * 200), 100)
	else:
		v = ((c * 100 / mx * 200) & 0xFFFFFFFF) / 100
	return clampi(v, 0, 200)


## The window's first drawing (rules.melee_window; TACTICS3 ovseg 8 0x24(a, b, 0), Plus Dash
## 0x424B50): ["text", format, args...] (names as ["given" / "family", n], ["machine", m])
## and ["rect", x0, y0, x1, y1, colour] in the window's pixels.
static func window(w: Pd2World, a: int, b: int) -> Array:
	var ix := 0 if w.pc98 else 1
	var T := func(k: String) -> int: return int(TEXTS[k][ix])
	var name := func(u: int, label: String, alone: String) -> Array:
		if w.sb(u, 0x36) >= 3:
			return ["text", T.call(alone), T.call(label)]
		var n := 1 if w.sb(u, 0xB) < 0 else W.s8(w.ucrew(u, 0))
		return ["text", T.call("name"), T.call(label), ["given", n], ["family", n]]
	var value := func(u: int) -> Array: return ["text", T.call("value"), Ai.machine_melee_of(w, u) & 0xFF]
	var bonus := func(u: int) -> Array: return ["text", T.call("bonus"), W.s8(w.ucrew(u, 0xC))]
	var out := [name.call(a, "attacker", "name_a"), ["text", T.call("machine_a"), ["machine", w.sb(a, 0xC)]],
		value.call(a), bonus.call(a), ["text", T.call("hp_a")], ["text", T.call("hp_b")],
		bonus.call(b), value.call(b), ["text", T.call("machine_b"), ["machine", w.sb(b, 0xC)]],
		name.call(b, "defender", "name_b"),
		["rect", 0x20, 0x48, 0xE8, 0x57, 4], ["rect", 0x20, 0x68, 0xE8, 0x77, 4]]
	for e in [[a, 0x48], [b, 0x68]]:
		out.append(["rect", 0x20, e[1], 0x20 + bar_length(w, e[0], w.ub(e[0], 0xD)), e[1] + 0xF, 0xD])
	return out


## A strike's redraw (rules.melee_redraw; TACTICS3 ovseg 8 0x24(x, 0, before), Plus Dash
## 0x424B50(x, 0, before)): x's bar loses its end a pixel column at a time, then ["wait"].
## TACTICS3's 100 path never sets "before": ["undefined", x, the condition before] (the
## scene: play-safe P19).
static func redraw(w: Pd2World, x: int, before: Variant, a: int, b: int, cond0 := 0) -> Array:
	if before == null:
		return [["undefined", x, cond0]]
	var row := 0x48
	var now := w.ub(x, 0xD)
	var old: int
	if x == a or x == b:
		row = 0x48 if x == a else 0x68
		old = bar_length(w, x, int(before), true)
		now = bar_length(w, x, now)
	else:
		old = clampi(_s16(int(before)) if w.pc98 else _s32(int(before)), 0, 200)
		now = mini(now, 200)
	var out := []
	var p := old
	while p > now:
		out.append(["rect", 0x20 + p, row, 0xE8, row + 0xF, 4])
		p -= 1
	out.append(["wait"])
	return out


static func kill_credit(w: Pd2World, killer: int, victim: int) -> void:   # 0x480B10
	var i := W.s8(w.ucrew(killer, 15))
	if i < 0:
		return
	var col: int = Action.KILL_COLUMN.get(w.umachine(victim, 0) & 15, 3)
	var o := Action.STATS_SIZE * i + col
	if w.combat[o] < 0xFF:
		w.combat[o] += 1


## 0x425170: x strikes y once; returns y's condition.
## ui (with ma, mb: the melee's a, b): the window's redraw between the damage and the experience.
static func strike(w: Pd2World, x: int, y: int, alert := 0, easy := false, ui := Callable(), ma := -1, mb := -1) -> int:
	var y_enemy := w.sb(y, 0x36) >= 3
	var order := (w.ub(y, 3) >> 4) if alert else (w.ub(y, 3) & 15)
	var dmg: int
	var cond0 := w.ub(y, 0xD)
	var before: Variant = cond0
	if y_enemy and order == 0xF:
		dmg = 100
		before = null if w.pc98 else UNITS_ADDR + 55 * x
	else:
		var mx := Ai.machine_melee_of(w, x)
		var my := Ai.machine_melee_of(w, y)
		if my == 0:
			if not w.safe_hit("D6", "melee: the defender's melee value 0 (the game divides by zero): taken as 1"):
				w.fault = "division by zero (melee value 0)"
				return w.ub(y, 0xD)
			my = 1
		var e := mx * mx / my / 2
		var c := W.s8(w.ucrew(x, 12)) + (1 if w.ucrew(x, 0) == 1 else 0)
		var sq := c * c * (1 if c > 0 else (-1 if c < 0 else 0))
		var a := (100 - sq) * e
		var b := (sq + 100) * e
		var d := (a / 4 + b / 2 + b / 4) / 100
		dmg = d >> 2
		if easy and not y_enemy:
			dmg = d >> 4
		if easy and w.sb(x, 0x36) < 3:
			dmg <<= 2
	if w.tough and not y_enemy:
		dmg = 0                     # (tests only: Pd2World.tough)
	if dmg < w.ub(y, 0xD):
		w.setb(y, 0xD, w.ub(y, 0xD) - dmg)
	else:
		w.setb(y, 0xD, 0)
	if ui.is_valid():
		for e in redraw(w, y, before, ma, mb, cond0):
			ui.call(e)
	w.events.append(["grow", x, "CC", 1])
	w.events.append(["grow", y, "DEF", 1])
	return w.ub(y, 0xD)


static func _outcome(w: Pd2World, winner: int, loser: int, credit_victim: int) -> void:
	kill_credit(w, winner, credit_victim)
	w.events.append(["grow", winner, "CC", 4])
	w.events.append(["grow", loser, "DEF", 2])


## 0x424490: a melee between attacker a and defender b. Returns 0 (b destroyed),
## 1 (both stand), 2 (a destroyed), 3 (both). use_weapon(a, pocket) -> bool stands in
## for the player's melee-weapon prompt (invalid Callable: yes).
## w.pc98 (TACTICS3 ovseg 8 0x77A, rules.melee pc98): the warhead from the round's PC-98
## record (+7 bits 2-5); use_weapon gives MES 0x1A7's button (7E4:2672), 0 = yes; a pocket
## left empty stays.
## ui (rules.melee's win): the window's events one by one: ["open"], its first drawing (window)
## before the weapon's question, each strike's redraw, ["close"] and, but after a first
## strike that destroys b, ["idle"].
static func melee(w: Pd2World, rng: Pd2Random, a: int, b: int, alert := 0, easy := false, use_weapon := Callable(), ui := Callable()) -> int:
	var b_n := 4
	var k := -1
	if ui.is_valid():
		ui.call(["open"])
		for e in window(w, a, b):
			ui.call(e)
	for p in 12:
		var am := w.pocket_ammo(a, p)
		var wh: int
		if w.pc98:                          # (7E4:13E5, the round's +7 at DS:0x533D)
			wh = (Item._pc98_table_byte(w, Item.PC98_AMMO + 11 * am + 7) >> 2) & 15
		else:
			wh = w.ammo(am, 8) & 15
		if wh == MELEE_WEAPON_WARHEAD and w.pocket_state(a, p) != 2 and w.pocket_count(a, p) != 0:
			k = p
			break
	if k != -1:
		var use := true
		if w.sb(a, 0x36) < 3 and use_weapon.is_valid():
			if w.pc98:
				use = int(use_weapon.call(a, k)) == 0     # (the button: 0 = yes)
			else:
				use = use_weapon.call(a, k)
		if use:
			b_n = 3
			var n := w.pocket_count(a, k) - 1
			if w.pc98:                  # (7E4:148A: units 0-253 only)
				Action.pocket_count_set_pc98(w, a, k, n)
			else:
				w.setb(a, 0x1C + 2 * k, (w.ub(a, 0x1C + 2 * k) & 0xC0) | (n & 0x3F))
		if not w.pc98 and w.pocket_count(a, k) == 0:
			w.setb(a, 0x1B + 2 * k, 0xFF)
	var a_n := 3 if (w.ub(a, 1) & 0xC0) == 0x80 else 4
	if w.ub(a, 2) & 3 == 2:
		a_n -= 1
	if w.ub(b, 1) & 0xC0 == 0x80:
		b_n -= 1
	if w.ub(b, 2) & 3 == 2:
		b_n -= 1
	if w.ucrew(a, 0) == 1 and b_n != 0 and rng.r16(100) < 40:
		b_n -= 1
	if strike(w, a, b, alert, easy, ui, a, b) == 0:
		if ui.is_valid():
			ui.call(["close"])
		_outcome(w, a, b, b)
		return 0
	a_n -= 1
	# (B1, "Fix bugs": a side with no strike left keeps none; the game counts on below 0 and
	# takes that for strikes again)
	var least := 0 if w.fix_bugs else -1000
	var rounds := 0
	while true:
		if rng.r16(100) < 50:
			if a_n == 0 or strike(w, a, b, alert, easy, ui, a, b) != 0:
				a_n = maxi(a_n - 1, least)
				if b_n != 0:
					strike(w, b, a, alert, easy, ui, a, b)
					b_n -= 1
		else:
			if b_n == 0 or strike(w, b, a, alert, easy, ui, a, b) != 0:
				b_n = maxi(b_n - 1, least)
				if a_n != 0:
					strike(w, a, b, alert, easy, ui, a, b)
					a_n -= 1
		if not (w.ub(a, 0xD) != 0 and w.ub(b, 0xD) != 0):
			break
		rounds += 1
		if rounds >= 3:
			break
	if w.ub(a, 0xD) != 0 and w.ub(b, 0xD) != 0 and b_n != 0:
		strike(w, b, a, alert, easy, ui, a, b)
	if ui.is_valid():
		ui.call(["close"])
		ui.call(["idle"])
	if w.ub(a, 0xD) != 0:
		if w.ub(b, 0xD) == 0:
			_outcome(w, a, b, b)
			return 0
		return 1
	if w.ub(b, 0xD) != 0:
		_outcome(w, b, a, a if w.fix_bugs else b)     # (B2: the victim is a; the game credits b with b)
		return 2
	kill_credit(w, b, a)
	kill_credit(w, a, b)
	for ev in [[a, "CC", 4], [b, "CC", 4], [a, "DEF", 2], [b, "DEF", 2]]:
		w.events.append(["grow", ev[0], ev[1], ev[2]])
	return 3

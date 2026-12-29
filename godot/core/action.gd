class_name Action
extends RefCounted
## The commands' resolution: the fire resolution and AI fire command, the reaction shot,
## the movement steps (rules.py from STATS_ADDR to ai_path; RULES.md 4 and 5.8).

const W := preload("res://core/world.gd")
const MAP := 72
const NB := Move.NEIGHBOURS
const STATS_SIZE := 13
const SMOKE_WARHEAD := 8
const MINE_WARHEAD := 13
const FIRE_GROW := {0: "ATTACK", 1: "ATTACK", 5: "ATTACK", 6: "AA", 10: "AA"}   # 0x415B04 / 0x415B24
const KILL_COLUMN := {0: 0, 1: 2, 2: 3, 3: 3, 4: 3, 5: 3, 6: 1, 7: 2, 8: 2}        # 0x480B10


## 0x471510..0x4716F0: bump a field of u's combat record (crew +15; < 0: none).
static func count(w: Pd2World, u: int, off: int, wide: bool) -> void:
	var i := W.s8(w.ucrew(u, 15))
	if i < 0:
		return
	var a := 0x506B39 + STATS_SIZE * i + off   # past the 26 records the game writes on
	if wide:
		var v := w.mem8(a) | w.mem8(a + 1) << 8
		if v < 0xFFFF:
			v += 1
		w.mem_write(a, v & 0xFF)
		w.mem_write(a + 1, v >> 8)
	elif w.mem8(a) < 0xFF:
		w.mem_write(a, w.mem8(a) + 1)


static func mine_at(w: Pd2World, x: int, y: int) -> int:   # 0x46F650(x, y, -1, 1)
	return w.F[x + MAP * y] >> 6


static func lay_mine(w: Pd2World, x: int, y: int, side: int) -> void:   # 0x46F720
	w.F[x + MAP * y] |= (2 if side == 3 else 1) << 6


## TACTICS3 ovseg 6 0x138F's rows (rules.target_list_pc98; Plus Dash 0x4E9AC0): for each
## entry [x, y, unit] whose unit is at status 3+ (signed) and spotted (+0 bit 4), DS:0x8B88's
## "%b%12s DP:%2d" arguments [0x70, ["code", machine (signed)], 100 - condition]; returns
## [rows, the entries' indexes].
static func target_rows_pc98(w: Pd2World, entries: Array) -> Array:
	var rows := []
	var idx := []
	for i in entries.size():
		var u: int = entries[i][2]
		if w.sb(u, 0x36) >= 3 and w.ub(u, 0) & 0x10:
			rows.append([0x70, ["code", w.sb(u, 0xC)], 100 - w.ub(u, 0xD)])
			idx.append(i)
	return [rows, idx]


## ovseg 6 0x138F(entries, n): no row: [["note", 0x1EF]] (5AC:5F5); else ["rows", rows],
## then the list (5AC:A61 at (0x1B8, 0x14), 0x12 columns, kept open) until -2: pick() a row
## or -2 (["pick", v]), a row scrolls the map to its entry (CAE:A4A: ["view", x, y], view
## called), then ["close"] (5AC:1101).
static func target_list_pc98(w: Pd2World, entries: Array, pick: Callable, view := Callable()) -> Array:
	var ri := target_rows_pc98(w, entries)
	if ri[0].is_empty():
		return [["note", 0x1EF]]
	var out := [["rows", ri[0]]]
	while true:
		var v := W.s16(int(pick.call()))
		out.append(["pick", v])
		if v == -2:
			break
		var e: Array = entries[ri[1][v]]
		out.append(["view", e[0], e[1]])
		if view.is_valid():
			view.call(e[0], e[1])
	out.append(["close"])
	return out


## 0x47DFC0: the hexes a shot at (x, y) with blast radius r hits, in resolution order.
static func fire_area(w: Pd2World, rng: Pd2Random, x: int, y: int, r: int) -> Array:
	var a := Ai.blast_area(w, x, y, r)
	var n := a.size()
	if n <= 2:
		return [Vector2i(x, y)]
	var b := [a[n - 1]] + a.slice(1, n - 1)
	var out := [Vector2i(x, y)]
	var i := n - 2
	while true:
		var k := rng.r16(i)
		var last = b[i]
		out.append(b[k])
		b[k] = last
		i -= 1
		if i == 0:
			break
	out.append(b[0])
	return out


## 0x415150: resolve one shot of s's slot in fire mode `mode` at (x, y) over `targets`.
static func fire_resolution(w: Pd2World, rng: Pd2Random, s: int, slot: int, mode: int, x: int, y: int,
		targets: Array = [], hooks: AiHooks = null, easy := false) -> int:
	Flight.refresh_panels(w)          # (0x40F590's first call: ui_refresh_panels)
	if hooks == null:
		hooks = AiHooks.new()
	var side := 3 if w.is_enemy(s) else 0
	var sp := w.pos(s)
	if Ai.in_view(w, sp.x, sp.y, 0 if side == 3 else 3):
		w.setb(s, 0, w.ub(s, 0) | 0x10)
	var hs := w.H[sp.x + MAP * sp.y]
	var pts: Array = targets if not targets.is_empty() else [Vector2i(x, y)]
	var first_y: int = pts[0].y
	var move := -1
	var flagged := mode > 0x80
	if mode > 0x80:
		mode -= 0x80
		move = 0
		first_y = 0
	var aa := false
	var reaction := false
	if FIRE_GROW.has(mode):
		w.events.append(["grow", s, FIRE_GROW[mode], 1])
		aa = FIRE_GROW[mode] == "AA"
		if mode == 5 or mode == 10:
			reaction = true
			# PC-98 (ovseg 5 0x1781): -1 only with the 0x80 flag
			move = -1 if (flagged if w.pc98 else first_y == 0) else (w.ub(s, 4) >> 4) & 3
	var wh := w.warhead(s, slot)
	# PC-98's crew combat record (TACTICS1 DS:0x6BB: shots +8, hits +10, kills +4 + column) is
	# Plus Dash's one byte on: w.combat starts at its +4, the offsets are Plus Dash's
	var c_hits := 6
	var c_kill := 0
	var campaign := 0 if w.pc98 else w.campaign     # PC-98: no campaign flag, the mine rules apply
	count(w, s, 4, true)
	var kind := w.launcher(w.launcher_id(s, slot), 8) >> 5
	var shooter_dies := false
	var choice := Callable(hooks, "intercept_choice")
	var anims := hooks.anims and not w.pc98
	var akind := w.launcher(w.launcher_id(s, slot), 9) >> 4       # 0x40F590: the record's kind
	if anims:
		hooks.anim_rec = [akind, sp.x if w.active(s) else -1, sp.y, pts[0].x, pts[0].y, s]   # (display: the record)
	var skipped := anims and anim_shooter(w, rng, hooks, s, sp.x if w.active(s) else -1, akind,
			pts[0].x, pts[0].y)                         # the shooter's (0x40F730)
	var win := w.pc98 and pc98_windows(w)              # (PC-98: ovseg 12's windows, no skip)
	var pk := 0
	if win:
		pk = pc98_record_kind(w, s, slot)
		if hooks.has_method("window_frame"):    # (display: Plus Dash's players for the record)
			hooks.anim_rec = [akind, sp.x if w.active(s) else -1, sp.y, pts[0].x, pts[0].y, s]
		window_shooter_pc98(w, hooks, s, W.s8(w.ub(s, 9)) if AdvScripts.in_play(w, s) != 0 else -1, pts[0].x, pts[0].y)
	var rec: Vector2i = pts[0]      # the record's target hex (0x40F710): the first, re-aimed below
	for p in pts:
		var tx: int = p.x
		var ty: int = p.y
		if w.H[tx + MAP * ty] - hs > 30:
			continue
		var blocked := 0
		if wh == SMOKE_WARHEAD:
			rec = Vector2i(tx, ty)
			if anims and not skipped:
				skipped = anim_hit(w, rng, hooks, akind, tx, ty)
			elif win:
				window_hit_pc98(w, rng, hooks, pk, tx, ty)
			if w.on_map(tx, ty):
				w.F[tx + MAP * ty] |= 1
			continue
		var o := w.O[tx + MAP * ty] - 1
		if o != -1:
			var o_side := 3 if w.is_enemy(o) else 0
			var skip := (kind == 0 and (o_side == side or not (w.ub(o, 0) & 0x10))) or \
					(w.unit_class(o) < 2 if aa else w.unit_class(o) >= 2)
			if not skip:
				if kind == 2 and not reaction:
					blocked = Fire.intercept(w, rng, s, slot, o, choice, hooks,
							(W.s8(w.ub(s, 9)) if AdvScripts.in_play(w, s) != 0 else -1) if win else -2,
							rec.x if win else -1, w.pc98)   # (the record still at the last aim)
				else:
					blocked = 1
					if reaction and anims and hooks.has_method("anim_flight"):
						for st in 5:            # 0x410160 stages 0-4 (display: kind 8's flight)
							hooks.anim_flight(st)
				rec = Vector2i(tx, ty)
				var terms := Fire.hit_terms(w, s, o, slot, mode, move)
				if terms.has("error"):
					w.fault = "division by zero (weapon range 0)"
					return 0
				var hit := Fire.roll_hit(rng, terms)
				if anims and (blocked == 0 or (blocked == 1 and not hit)):
					anim_miss(w, rng, hooks, akind, tx, ty)
				elif win and (blocked == 0 or (blocked == 1 and not hit)):
					window_miss_pc98(w, rng, hooks, pk, tx, ty)
				if blocked == 1 and hit:
					if anims and not skipped:
						skipped = anim_hit(w, rng, hooks, akind, tx, ty)
					elif win:
						window_hit_pc98(w, rng, hooks, pk, tx, ty)
					count(w, s, c_hits, true)
					var dmg := Fire.fire_damage(w, rng, s, slot, o, mode, easy)
					if dmg and FIRE_GROW.has(mode):
						w.events.append(["grow", s, FIRE_GROW[mode], 1])
					if w.ub(o, 0xD) - dmg <= 0:
						if anims:
							anim_kill(w, rng, hooks, tx, ty)
						elif win:
							window_kill_pc98(w, rng, hooks, tx, ty)
						var i := W.s8(w.ucrew(s, 15))
						if i >= 0:
							var col: int = KILL_COLUMN.get(w.umachine(o, 0) & 15, 3)
							if w.combat[STATS_SIZE * i + c_kill + col] < 0xFF:
								w.combat[STATS_SIZE * i + c_kill + col] += 1
					var hit_res := Fire.apply_hit(w, rng, o, dmg, s, slot, easy)
					if w.fault != "":
						return 0
					if hit_res == "destroyed":
						if o == s:
							shooter_dies = true
						else:
							hooks.destroy(o)
					blocked = 0
				else:
					w.events.append(["grow", o, "DEF", 1])
		elif kind != 0 and kind != 3 and w.on_map(tx, ty):
			rec = Vector2i(tx, ty)
			if not campaign and wh == MINE_WARHEAD:
				if not mine_at(w, tx, ty):
					lay_mine(w, tx, ty, side)
					blocked = 1
			elif anims and not skipped:
				skipped = anim_hit(w, rng, hooks, akind, tx, ty)
			elif win:
				window_hit_pc98(w, rng, hooks, pk, tx, ty)
		if not campaign and not blocked and (wh < 3 or wh == MINE_WARHEAD) and mine_at(w, tx, ty):
			hooks.mine_blast(tx, ty)
			if w.on_map(tx, ty):
				Flight.refresh_panels(w)      # (0x473330 -> 0x40F590's first call: ui_refresh_panels)
			if anims and w.on_map(tx, ty):
				anim_bomb(w, rng, hooks, tx, ty)        # 0x473330 -> 0x417410
			elif win and w.on_map(tx, ty):
				window_blast_pc98(w, rng, hooks, tx, ty)   # (ovseg 0 0x194B -> 14 0x278)
			w.F[tx + MAP * ty] &= 0x3F
			if o != -1 and w.unit_class(o) < 2:
				var dmg2 := Fire.fire_damage(w, rng, -1, 12, o, 4, easy)
				if anims and w.ub(o, 0xD) - dmg2 < 1:     # (the shot's record: not re-aimed here)
					anim_kill(w, rng, hooks, rec.x, rec.y)
				elif win and w.ub(o, 0xD) - dmg2 < 1:
					window_kill_pc98(w, rng, hooks, rec.x, rec.y)
				var mine_res := Fire.apply_hit(w, rng, o, dmg2, -1, 12, easy)
				if w.fault != "":
					return 0
				if mine_res == "destroyed":
					hooks.destroy(o)
	if (anims or win and hooks.has_method("window_frame")) and hooks.has_method("anim_close"):
		hooks.anim_close()                  # 0x410510 (display: a split window closes; PC-98 0xA80)
	if shooter_dies:
		hooks.destroy(s)
	return 0


# --- the attacks' animations (option 0x10 clear): their effects (rules.anim_*, RULES.md 5.25)

const ANIM_TABLE := 0x512F40       # DS: 4 bytes per record kind (launcher +9 >> 4)
const ANIM_FRAMES := {0x4200D0: 6, 0x4206D0: 12, 0x4203D0: 6, 0x4209D0: 12, 0x419BE0: 6,
		0x419E20: 6, 0x4180C0: 8, 0x420CD0: 8, 0x417410: 14, 0x41CA70: 8,
		0x41EFF0: 12, 0x41FD60: 24, 0x418B20: 4, 0x41DB00: 5, 0x419870: 12, 0x41E850: 15, 0x41A5B0: 4}
## the shooter's players by the record's kind (7: 0x41E850, its skip dropped, then 0x41A5B0)
const SHOOTER_PLAYERS := {0: 0x41EFF0, 1: 0x41FD60, 2: 0x418B20, 3: 0x41DB00, 4: 0x418B20, 5: 0x419870,
		6: 0x419870, 8: 0x41A5B0}
const ANIM_JITTER := [0x4200D0, 0x4206D0, 0x4203D0, 0x4209D0]   # draw random(12) / random(3) a frame


## One player (rules._anim): frame by frame, the jitter drawn first for ANIM_JITTER's, then
## hooks.anim_frame (true: a click skipped there). The frame skipped at, or -1.
static func anim_play(w: Pd2World, rng: Pd2Random, hooks: Object, player: int, x := -1, y := -1) -> int:
	for i in int(ANIM_FRAMES[player]):
		var dy := 0
		var dx := 0
		if player in ANIM_JITTER:
			dy = rng.r16(12)
			dx = rng.r16(3)
		if hooks.call("anim_frame", player, x, y, i, dy, dx):
			return i
	return -1


## 0x47E440(target, shooter) (rules.shot_direction)
static func shot_direction(tx: int, ty: int, sx: int, sy: int) -> int:
	var dv := sy - ty
	var ay := absi(dv)
	var ax := absi(sx - tx)
	if ax < ay and ay > 1:
		if ((ax * 0x14 - (dv & 1)) * 5) / ay < 0x19:      # (toward zero, as C's)
			return 5 if dv >= 0 else 1
	var d := Ai.ai_direction(tx, ty, sx, sy)
	if d != 0:
		d += 1
		if d > 4:
			d += 1
	return d


static func _ub_any(w: Pd2World, k: int, f: int) -> int:
	return w.mem8(0x506C93 + 55 * k + f)


## 0x40FFC0 / 0x410020 (rules._turn_to): unit k (-1 too) turns to face (tx, ty) step by step
## the shorter way; its waits (167 ms, 67 ms a step, 67 ms) go to hooks.anim_frame(0x410020).
static func turn_to(w: Pd2World, rng: Pd2Random, hooks: Object, k: int, tx: int, ty: int) -> void:
	var d := Ai.ai_direction(W.s8(_ub_any(w, k, 9)), W.s8(_ub_any(w, k, 10)), tx, ty)
	if d == -1:
		return
	var f := _ub_any(w, k, 5)
	var u := f & 7
	var delta := d - u
	var step := 1 if (delta + (6 if delta < 0 else 0)) < 4 else -1
	var i := 0
	hooks.call("anim_frame", 0x410020, tx, ty, i, 0, 0)
	while u != d:
		u += step
		if u > 5:
			u = 0
		if u < 0:
			u = 5
		f = (f & ~7 | u) & 0xFF
		w.mem_write(0x506C93 + 55 * k + 5, f)
		i += 1
		hooks.call("anim_frame", 0x410020, tx, ty, i, 0, 0)
	hooks.call("anim_frame", 0x410020, tx, ty, i + 1, 0, 0)


## 0x40F730 (rules.anim_shooter): sx the record's +6 (-1: nothing); k turns; with player the
## kind's player at k's hex, not for an unspotted computer unit (0x41A5B0: nor for an inactive
## one). True when skipped.
static func anim_shooter(w: Pd2World, rng: Pd2Random, hooks: Object, k: int, sx: int, akind: int, tx: int, ty: int,
		player := true, framing := true) -> bool:
	if framing and hooks.has_method("anim_view"):     # 0x40F870 frames the view (display)
		hooks.anim_view(k, sx, tx, ty)
	if sx == -1:
		return false
	turn_to(w, rng, hooks, k, tx, ty)
	if not player or (not SHOOTER_PLAYERS.has(akind) and akind != 7):
		return false
	if W.s8(_ub_any(w, k, 0x36)) > 2 and not _ub_any(w, k, 0) & 0x10:
		return false
	var x := W.s8(_ub_any(w, k, 9))
	var y := W.s8(_ub_any(w, k, 10))
	if akind == 7:
		anim_play(w, rng, hooks, 0x41E850, x, y)
	var player_fn: int = 0x41A5B0 if akind == 7 else SHOOTER_PLAYERS[akind]
	if player_fn == 0x41A5B0 and k >= 0 and not w.active(k):
		return false                    # 0x41A5B0 alone plays nothing for an inactive unit
	return anim_play(w, rng, hooks, player_fn, x, y) >= 0


## 0x4149F0's interceptor target (rules.intercept_aim); rec_sx: the fire record's +6 when
## not s's own (the strike: -1).
## pc98: a striker outside any group reads group -1, the end of unit 254's record
## (TACTICS ovseg 5 0x1425; rules.intercept_aim).
static func intercept_aim(w: Pd2World, s: int, t: int, rec_sx := -2, pc98 := false) -> Vector2i:
	if (w.active(s) if rec_sx == -2 else rec_sx != -1):
		return w.pos(s)
	var g := Ai.unit_group(w, s)
	if g < 0 and not pc98:
		w.fault = "intercept_aim: a striker outside any group"
		return w.pos(t)
	var gx := W.s8(Ai.gb(w, g, 22) if g >= 0 else w.mem8(Flight.GROUPS - 35 + 22))
	var gy := W.s8(Ai.gb(w, g, 23) if g >= 0 else w.mem8(Flight.GROUPS - 35 + 23))
	var fx := Flight.s16(w.ds16(0x50AD95))
	var fy := Flight.s16(w.ds16(0x50AD97))
	var d := shot_direction(fx, fy, gx, gy)
	if fx == gx and fy == gy:
		d = 4
	if d < 0 or d > 7:
		d = 0
	var p := w.pos(t)
	if d == 1:
		return Vector2i(p.x, maxi(0, p.y - 2))
	if d == 5:
		return Vector2i(p.x, mini(0x47, p.y + 2))
	var hd: int = {0: 0, 2: 1, 3: 2, 4: 3, 6: 4, 7: 5}[d]
	var n: Vector2i = Move.NEIGHBOURS[p.y & 1][hd]
	return p + n


static func _anim_ok(w: Pd2World, akind: int) -> bool:
	if akind < 0 or akind > 9:
		w.fault = "an animation kind past the table (launcher +9 >> 4 above 9)"
		return false
	return true


## 0x4101A0: true if skipped.
static func anim_hit(w: Pd2World, rng: Pd2Random, hooks: Object, akind: int, x: int, y: int) -> bool:
	if not _anim_ok(w, akind) or w.mem8(ANIM_TABLE + 4 * akind + 2) == 0xFF:
		return false
	if akind == 0 or akind == 1:
		if Strike._occupant(w, x, y) == -1:
			return false
		return anim_play(w, rng, hooks, 0x4200D0 if akind == 0 else 0x4206D0, x, y) >= 0
	return anim_play(w, rng, hooks, 0x419BE0 if akind < 9 else 0x4180C0, x, y) >= 0


## 0x4102A0 (its skip is not looked at).
static func anim_miss(w: Pd2World, rng: Pd2Random, hooks: Object, akind: int, x: int, y: int) -> void:
	if not _anim_ok(w, akind) or w.mem8(ANIM_TABLE + 4 * akind + 3) == 0xFF:
		return
	if akind in [0, 1, 2, 5]:
		if Strike._occupant(w, x, y) != -1:
			anim_play(w, rng, hooks, 0x4203D0 if akind == 0 else 0x4209D0, x, y)
	else:
		anim_play(w, rng, hooks, 0x419E20 if akind < 9 else 0x4180C0, x, y)


## 0x4103A0 with a unit on (x, y): 0x420CD0's frames, then clear_hex of its hex (skipped or not).
static func anim_kill(w: Pd2World, rng: Pd2Random, hooks: Object, x: int, y: int) -> void:
	var o := Strike._occupant(w, x, y)
	if o == -1:
		return
	anim_play(w, rng, hooks, 0x420CD0, x, y)
	var p := w.pos(o)
	anim_clear_hex(w, p.x, p.y)


## anime_bomb 0x417410 (from the mine blast 0x473330): its frames, then a unit there at
## condition 0 has the hex emptied (skipped or not).
static func anim_bomb(w: Pd2World, rng: Pd2Random, hooks: Object, x: int, y: int) -> void:
	anim_play(w, rng, hooks, 0x417410, x, y)
	var o := Strike._occupant(w, x, y)
	if o != -1 and w.ub(o, 0xD) == 0:
		anim_clear_hex(w, x, y)


# --- the PC-98 records' windows (TACTICS ovseg 12; rules.pc98_windows, window_*_pc98) -----
# The record's kind (0x761) is the raw launcher's +9 bits 1-4; none of the windows runs with
# the debug word's bit 4 (w.adv_debug), and none can be cut short by a click. Their frames
# go to hooks.window_frame when the hooks have it (the scene: Plus Dash's players; display).

## The records' windows run: the debug word's bit 4 clear
static func pc98_windows(w: Pd2World) -> bool:
	return not (w.adv_debug & 0x10)


## ovseg 12 0x761(s, slot): the record's kind
static func pc98_record_kind(w: Pd2World, s: int, slot: int) -> int:
	return (Item._pc98_table_byte(w, Item.PC98_MACHINES + 32 * 31 + 17 * w.launcher_id(s, slot) + 9) >> 1) & 0xF


static func _win_frames(w: Pd2World, rng: Pd2Random, hooks: Object, player: int, x: int, y: int, jitter: bool) -> void:
	for i in int(ANIM_FRAMES[player]):
		var dy := 0
		var dx := 0
		if jitter:
			dy = rng.r16(12)
			dx = rng.r16(3)
		if hooks != null and hooks.has_method("window_frame"):
			hooks.call("window_frame", player, x, y, i, dy, dx)     # (no skip on PC-98)


## ovseg 12 0x893 (rules.window_shooter_pc98): the record's +0xE k and +6 sx; unless sx is
## -1, unit k (any index; -1 is the 55 bytes before the units) turns to face (tx, ty), its
## facing the +4 word's bits 6-8 (12 0x70D / 0x63C)
static func window_shooter_pc98(w: Pd2World, hooks: Object, k: int, sx: int, tx: int, ty: int) -> void:
	var show: bool = hooks != null and hooks.has_method("window_frame")
	if show and hooks.has_method("anim_view"):
		hooks.anim_view(k, sx, tx, ty)          # (display: the view framed, Plus Dash's window)
	if sx == -1:
		return
	var d := Ai.ai_direction(W.s8(_ub_any(w, k, 9)), W.s8(_ub_any(w, k, 10)), tx, ty)
	if d == -1:
		return
	var f := _ub_any(w, k, 4) | _ub_any(w, k, 5) << 8
	var u := f >> 6 & 7
	var delta := d - u
	var step := -1 if delta + (6 if delta < 0 else 0) > 3 else 1
	var i := 0
	if show:
		hooks.call("window_frame", 0x410020, tx, ty, i, 0, 0)
	while u != d:
		u += step
		if u > 5:
			u = 0
		if u < 0:
			u = 5
		f = f & 0xFE3F | (u & 7) << 6
		w.mem_write(0x506C93 + 55 * k + 4, f & 0xFF)
		w.mem_write(0x506C93 + 55 * k + 5, f >> 8)
		i += 1
		if show:
			hooks.call("window_frame", 0x410020, tx, ty, i, 0, 0)


## ovseg 12 0x983 at the record's target: kinds 0 / 1 with a unit on the hex (10B2:49) draw
## random(12) and random(3) a frame for 6 / 12 frames (13 0x72E / 0xAE6)
static func window_hit_pc98(w: Pd2World, rng: Pd2Random, hooks: Object, kind: int, x: int, y: int) -> void:
	if kind > 9:
		return
	if kind <= 1:
		if AdvScripts.occ(w, x, y) != -1:
			_win_frames(w, rng, hooks, 0x4200D0 if kind == 0 else 0x4206D0, x, y, true)
	else:
		_win_frames(w, rng, hooks, 0x419BE0 if kind < 9 else 0x4180C0, x, y, false)


## ovseg 12 0x9E3: kinds 0 (6 frames) and 1, 2, 5 (12) with a unit on the hex, drawing as
## the hit's (13 0x90A / 0xCC2)
static func window_miss_pc98(w: Pd2World, rng: Pd2Random, hooks: Object, kind: int, x: int, y: int) -> void:
	if kind > 9:
		return
	if kind in [0, 1, 2, 5]:
		if AdvScripts.occ(w, x, y) != -1:
			_win_frames(w, rng, hooks, 0x4203D0 if kind == 0 else 0x4209D0, x, y, true)
	else:
		_win_frames(w, rng, hooks, 0x419E20 if kind < 9 else 0x4180C0, x, y, false)


## ovseg 12 0xA43 at the record's target (AdvScripts.explosion_kill's state): the unit on
## (tx, ty) has its own hex emptied
static func window_kill_pc98(w: Pd2World, rng: Pd2Random, hooks: Object, tx: int, ty: int) -> void:
	var o := AdvScripts.occ(w, tx, ty)
	if o == -1:
		return
	_win_frames(w, rng, hooks, 0x420CD0, tx, ty, false)
	var q := w.pos(o)
	clear_hex(w, q.x, q.y)


## ovseg 0 0x194B -> ovseg 14 0x278 (AdvScripts.blast_clear): a unit at condition 0 on the
## hex loses it
static func window_blast_pc98(w: Pd2World, rng: Pd2Random, hooks: Object, x: int, y: int) -> void:
	_win_frames(w, rng, hooks, 0x417410, x, y, false)
	AdvScripts.blast_clear(w, x, y)


## clear_hex (0x46ED80) less its redraw: on the map or its edge rows / columns.
static func anim_clear_hex(w: Pd2World, x: int, y: int) -> void:
	if w.on_map(x, y) or x == 0 or y == 0 or x == 0x47 or y == 0x47 or (y & 1 and x == 0x46):
		if x + MAP * y >= 0 and x + MAP * y < MAP * MAP:
			w.O[x + MAP * y] = 0


## 0x415D50: the AI's fire command at (x, y).
static func ai_fire(w: Pd2World, rng: Pd2Random, s: int, slot: int, x: int, y: int, hooks: AiHooks = null, easy := false) -> int:
	if hooks == null:
		hooks = AiHooks.new()
	var lid := w.launcher_id(s, slot)
	var cost := Move.launcher_ap(w, lid)
	var o := w.O[x + MAP * y] - 1
	var rad: int
	var mode: int
	if o != -1 and w.unit_class(o) >= 2:
		rad = 0
		mode = 6
	else:
		rad = w.launcher(lid, 9) & 7
		mode = 0
	var pts := fire_area(w, rng, x, y, rad)
	fire_resolution(w, rng, s, slot, mode, x, y, pts, hooks, easy)
	if w.fault != "":
		return 0
	Ai.spend_ap(w, s, cost)
	w.set_slot_count(s, slot, w.slot_count(s, slot) - 1)
	if w.ub(s, 0) & 0x10 and not (w.ub(s, 0) & 0x40):
		hooks.react_flag = 1                # (PC-98 ovseg 5 0x1E5A: 0x163D(list, s, 1))
		var res := hooks.react(s)
		hooks.react_flag = 0
		if res in Ai.AI_ABORT and not w.pc98:     # PC-98 (ovseg 5 0x1D6D): not looked at
			return res
	return 0


## 0x4731F0: b's reaction shot with `slot` at t. Returns 6 if t was destroyed, else 2.
static func reaction_shot(w: Pd2World, rng: Pd2Random, b: int, slot: int, t: int, flag: int, hooks: AiHooks = null, easy := false) -> int:
	var mode := 10 if w.unit_class(t) >= 2 else 5
	if flag:
		mode += 0x80
	var keep := (w.ub(t, 4) >> 4) & 3
	var tp := w.pos(t)
	fire_resolution(w, rng, b, slot, mode, tp.x, tp.y, [], hooks, easy)
	if w.fault != "":
		return 0
	w.setb(b, 0, w.ub(b, 0) | 0x40)
	if flag == 0:
		var c := 4 if keep == 0 else (2 if keep == 1 else (1 if keep == 2 else 2))
		Ai.spend_ap(w, t, (2 if w.ub(t, 0x34) != 0xFF else 1) * c)
	w.set_slot_count(b, slot, w.slot_count(b, slot) - 1)
	w.setb(t, 4, (w.ub(t, 4) & 0xCF) | keep << 4)
	return 6 if w.ub(t, 0xD) == 0 else 2


## A move-map cell as rules.py reads it (a Python list: negative offsets wrap).
static func mm_signed(w: Pd2World, mm: Move.MoveMap, x: int, y: int) -> int:
	var lx := x - mm.x0
	var ly := y - mm.y0
	if lx < 0:
		lx += mm.w
	if ly < 0:
		ly += mm.h
	if lx < 0 or ly < 0 or lx >= mm.w or ly >= mm.h:
		w.fault = "move map read outside its window"
		return -1
	return W.s8(mm.cells[ly * mm.w + lx])


## 0x473CD0: the path to (x, y) through mm as [Vector3i(x, y, step AP)], or null.
static func move_path(w: Pd2World, u: int, x: int, y: int, mm: Move.MoveMap) -> Variant:
	var c0 := mm_signed(w, mm, x, y) & 0x7F
	if c0 == 0 or c0 == 0x7F:
		return null
	var cls := w.unit_class(u)
	var path := [Vector3i(x, y, c0)]
	var parity := 0
	while path.back().z != 0:
		var cur: Vector3i = path.back()
		var best := mm_signed(w, mm, cur.x, cur.y) & 0xFF
		var best_dir := -1
		var ties := []
		var hc := w.H[cur.x + MAP * cur.y]
		for d in 6:
			var o: Vector2i = NB[cur.y & 1][d]
			var nx := cur.x + o.x
			var ny := cur.y + o.y
			if not w.on_map(nx, ny):
				continue
			var v := mm_signed(w, mm, nx, ny)
			if v < 0 or (best & 0x7F) < (v & 0x7F):
				continue
			if cls < 2 and absi(w.H[nx + MAP * ny] - hc) >= 2:
				continue
			if (v ^ best) & 0x7F:
				ties = [d]
				best_dir = d
				best = v & 0x7F
			else:
				ties.append(d)
		if best_dir == -1:
			break
		var k := parity + ties.size() + 1
		parity = k & 1
		var d2: int = ties[k / 2 - 1]
		var o2: Vector2i = NB[cur.y & 1][d2]
		path.append(Vector3i(cur.x + o2.x, cur.y + o2.y, W.s8(best & 0xFF)))
	path.reverse()
	var out := [path[0]]
	for i in range(1, path.size()):
		out.append(Vector3i(path[i].x, path[i].y, path[i].z - path[i - 1].z))
	return out


## 0x47ED20: move u to (x, y). Returns the previous occupant of the new hex (-1 if none).
static func move_unit(w: Pd2World, u: int, x: int, y: int) -> int:
	var op := w.pos(u)
	if op.x == x and op.y == y:
		return -1
	if (w.on_map(op.x, op.y) or op.x == 0 or op.x == 71 or op.y == 0 or op.y == 71 or (op.y & 1 and op.x == 70)) 			and op.x + MAP * op.y >= 0 and op.x + MAP * op.y < MAP * MAP:   # (a striker's entry row 72)
		w.O[op.x + MAP * op.y] = 0
	var prev := 0
	if x + MAP * y >= 0 and x + MAP * y < MAP * MAP:
		prev = w.O[x + MAP * y]
		w.O[x + MAP * y] = (u + 1) & 0xFF   # (a hex on row 72: the game writes past the layer)
	var d := Ai.ai_direction(op.x, op.y, x, y)
	if w.pc98:      # TACTICS res 7DC:27C3: the facing is the word at +4, bits 6-8
		var v := w.ub(u, 4) | w.ub(u, 5) << 8
		if d == -1:
			d = (v >> 6) & 7
		v = (v & 0xFE3F) | (d & 7) << 6
		w.setb(u, 4, v & 0xFF)
		w.setb(u, 5, v >> 8)
	else:
		if d == -1:
			d = w.ub(u, 5) & 7
		w.setb(u, 5, (w.ub(u, 5) & 0xF8) | (d & 7))
	w.setb(u, 9, x)
	w.setb(u, 10, y)
	return prev - 1


## 0x474E20
static func step_visibility(w: Pd2World, u: int) -> void:
	var other := 0 if w.is_enemy(u) else 3
	var up := w.pos(u)
	var remember := u >= 0 and u < 40
	if Ai.in_view(w, up.x, up.y, other):
		w.setb(u, 0, w.ub(u, 0) | 0x10)
	else:
		w.setb(u, 0, w.ub(u, 0) & 0xEF)
		if w.unit_class(u) <= 1:
			return
		remember = false
		for k in w.n_units:
			if not w.active(k) or (w.is_enemy(k) != (other == 3)):
				continue
			if Sight.sees_unit(w, k, u):
				w.setb(u, 0, w.ub(u, 0) | 0x10)
				remember = u >= 0 and u < 40
				break
	if remember:
		w.memory[3 * u] = w.ub(u, 9)
		w.memory[3 * u + 1] = w.ub(u, 10)


## 0x47F950 for a movement mode: returns the units spotted.
static func step_search(w: Pd2World, u: int, mmode: int) -> Array:
	var mode := 8 if mmode == 3 else mmode
	var rp := Vector2i(2, 2) if mode == 0 else Sight.recon_range(w, u)
	var up := w.pos(u)
	var smap := Sight.search_map(w, up.x, up.y, rp.x, rp.y)
	if smap == null:
		return []
	var side := 3 if w.is_enemy(u) else 0
	for ly in smap.h:
		for lx in smap.w:
			if smap.at(lx, ly) != 0xFF:
				Ai.set_view(w, smap.x0 + lx, smap.y0 + ly, side)
	return Sight.spot_in_map(w, u, smap, mode)


static func toggle_mine(w: Pd2World, x: int, y: int, u: int) -> void:   # 0x46F7A0
	var bit := 0x40 if w.is_enemy(u) else 0x80
	var i := x + MAP * y
	w.F[i] = (w.F[i] & 0x3F) | ((w.F[i] & 0xC0) ^ bit)


static func mine_trigger(w: Pd2World, x: int, y: int, u: int) -> int:   # 0x46F650(x, y, u, 0)
	if w.unit_class(u) > 1:
		return 0
	return (w.F[x + MAP * y] >> 6) & (2 if u < 40 else 1)


## 0x474230: a mine goes off under u. Returns 1 if the blast destroys u.
static func step_mine_blast(w: Pd2World, rng: Pd2Random, x: int, y: int, u: int, mmode: int, hooks: AiHooks, easy := false) -> int:
	if not w.on_map(x, y):
		return 0
	hooks.mine_blast(x, y)
	if w.on_map(x, y):
		Flight.refresh_panels(w)      # (0x473330 -> 0x40F590's first call: ui_refresh_panels)
	var win := w.pc98 and pc98_windows(w)          # (PC-98: 0x761(-1, 0) aimed at (x, y))
	if hooks.anims and not w.pc98:       # (rules.step_mine_blast: anime_bomb, the kill's; no shooter)
		if hooks.has_method("anim_view"):
			hooks.anim_view(-1, -1, x, y)      # 0x40F730's framing for a record without a shooter
		anim_bomb(w, rng, hooks, x, y)
	elif win:
		if hooks.has_method("window_frame") and hooks.has_method("anim_view"):
			hooks.anim_view(-1, -1, x, y)
		window_blast_pc98(w, rng, hooks, x, y)  # (ovseg 14 0x278)
	var res := 0
	var dmg := Fire.fire_damage(w, rng, -1, 12, u, 4, easy)
	if mmode == 0:
		Ai.spend_ap(w, u, 4)
	elif mmode == 1:
		Ai.spend_ap(w, u, 2)
	if w.ub(u, 0xD) - dmg <= 0:
		res = 1
		if hooks.anims and not w.pc98:
			anim_kill(w, rng, hooks, x, y)
		elif win:
			window_kill_pc98(w, rng, hooks, x, y)
	if dmg and Fire.apply_hit(w, rng, u, dmg, -1, 12, easy) == "destroyed":
		hooks.destroy(u)
	toggle_mine(w, x, y, u)
	return res


## 0x4756A0: a mine found on a single step in careful mode. Outside the player's phase it
## is cleared for 4 AP; in it the player may clear it (4+ AP and the engineering skill)
## or shoot it (the slot's launcher AP and a round). Returns 2 when the mine is gone, else 0.
static func step_mine_found(w: Pd2World, u: int, hooks: AiHooks) -> int:
	var p := w.pos(u)
	if w.phase != 0:
		Ai.spend_ap(w, u, 4)
		toggle_mine(w, p.x, p.y, u)
		return 2
	if w.sb(u, 0xE) > 3 and (w.ucrew(u, 8) >> 1) & 1 and hooks.mine_clear(u, 0x1A3):
		Ai.spend_ap(w, u, 4)
		toggle_mine(w, p.x, p.y, u)
		return 2
	var picks: Variant = hooks.mine_shoot(u)
	if picks == null:
		return 0
	for item in picks:
		if item == -2:
			return 0
		if item < 4:
			Ai.spend_ap(w, u, Move.launcher_ap(w, w.launcher_id(u, item)))
			w.set_slot_count(u, item, w.slot_count(u, item) - 1)
			toggle_mine(w, p.x, p.y, u)
			return 2
	return 0


## TACTICS3 ovseg 0 0x1AF3 (rules.step_mine_found_pc98): outside the player's phase cleared for
## 4 AP (2); in it 0x1A3 (4+ AP and the skill), else 0x1A4 (1 only) and the picker, asked again
## until a slot (its launcher's AP, a round, 0x1A5: 2) or -2 (0); items 4+: 0x1B9 with both
## manipulators broken, else ovseg 7 0xDFE / 0x7E2 / 0x1430 / 0x1469.
static func step_mine_found_pc98(w: Pd2World, u: int, hooks: AiHooks) -> int:
	var p := w.pos(u)
	if w.phase != 0:
		Ai.spend_ap(w, u, 4)
		toggle_mine(w, p.x, p.y, u)
		return 2
	if w.sb(u, 0xE) >= 4 and (w.ucrew(u, 8) >> 1) & 1:
		if hooks.mine_clear(u, 0x1A3):
			Ai.spend_ap(w, u, 4)
			toggle_mine(w, p.x, p.y, u)
			return 2
	if Pd2World.s16(hooks.mine_shoot_ask(u)) != 1:
		return 0
	while true:
		var k := Pd2World.s16(hooks.pick(u))
		if k == -2:
			return 0
		if k >= 4:
			if (w.ub(u, 1) >> 6) & 3 == 2 and w.ub(u, 2) & 3 == 2:
				hooks.note(0x1B9)
				continue
			var chk: Array = hooks.item_check(u, k - 4)
			var kind := Pd2World.s16(chk[0])
			var ap := Pd2World.s16(chk[1])
			if w.sb(u, 0xE) < ap and kind != -2:
				hooks.short_ap(ap)
			elif (kind == 0 or kind == 1) and hooks.item_use(u, k - 4, kind):
				Ai.spend_ap(w, u, ap)
			continue
		Ai.spend_ap(w, u, Move.launcher_ap(w, w.launcher_id(u, k)))
		w.set_slot_count(u, k, w.slot_count(u, k) - 1)
		toggle_mine(w, p.x, p.y, u)
		hooks.note(0x1A5)
		return 2
	return 0


## PC-98 (ovseg 0 0x1D6E): the spotted windows for the units of status 3+ the step found.
static func _spotted_pc98(w: Pd2World, found: Array, hooks: AiHooks) -> void:
	if w.pc98:
		for k in found:
			if w.is_enemy(k):
				hooks.spotted(k)


## 0x475AE0: one step into an adjacent hex. Returns the bits. PC-98 (ovseg 0 0x21FC): a
## player's mover clears the marks first (7E4:1727), the mine found is 0x1AF3's, the spotted
## computer units get their windows.
static func ai_walk(w: Pd2World, rng: Pd2Random, u: int, x: int, y: int, mmode: int, mm: Move.MoveMap, hooks: AiHooks = null, easy := false) -> int:
	if hooks == null:
		hooks = AiHooks.new()
	if w.pc98 and not w.is_enemy(u):
		MissionScripts.clear_target_marks(w)
	var c := mm_signed(w, mm, x, y) & 0x7F
	Ai.spend_ap(w, u, c)
	move_unit(w, u, x, y)
	w.setb(u, 4, (w.ub(u, 4) & 0xCF) | (mmode & 3) << 4)
	w.setb(u, 0, w.ub(u, 0) & 0xDF)
	step_visibility(w, u)
	var res := 0
	if mine_trigger(w, x, y, u):
		if mmode == 2:
			if w.phase == 0:
				hooks.mine_found(u)
			res = step_mine_found_pc98(w, u, hooks) if w.pc98 else step_mine_found(w, u, hooks)
		else:
			res = 4 if step_mine_blast(w, rng, x, y, u, mmode, hooks, easy) else 2
	if res != 4:
		var found: Array = step_search(w, u, mmode)
		_spotted_pc98(w, found, hooks)
		if not found.is_empty():
			res |= 1
		if not w.is_enemy(u) or w.ub(u, 0) & 0x10:
			hooks.shown(u)
		if w.ub(u, 0) & 0x10 and not (w.ub(u, 0) & 0x40):
			res |= hooks.react(u)
	return res


## 0x474510: walk along move_path to (x, y); stops after the first step with a result.
static func ai_path(w: Pd2World, rng: Pd2Random, u: int, x: int, y: int, mmode: int, mm: Move.MoveMap, hooks: AiHooks = null, easy := false) -> int:
	if hooks == null:
		hooks = AiHooks.new()
	var path: Variant = move_path(w, u, x, y, mm)
	if path == null:
		return 1
	var side := w.is_enemy(u)
	if w.pc98 and not side:
		MissionScripts.clear_target_marks(w)
	w.setb(u, 4, (w.ub(u, 4) & 0xCF) | (mmode & 3) << 4)
	var res := 0
	var under := -1
	for p in path:
		if res:
			break
		if Vector2i(p.x, p.y) == w.pos(u):
			continue
		var o := w.O[p.x + MAP * p.y] - 1
		if o != -1 and w.is_enemy(o) != side:
			res = 1
			continue
		Ai.spend_ap(w, u, p.z & 0x7F)
		var op := w.pos(u)
		var new_under := move_unit(w, u, p.x, p.y)
		if under != -1 and under != u:
			w.O[op.x + MAP * op.y] = (under + 1) & 0xFF
		under = new_under
		w.setb(u, 0, w.ub(u, 0) & 0xDF)
		step_visibility(w, u)
		if under == -1 and mine_trigger(w, p.x, p.y, u):
			if mmode == 2:
				if w.phase == 0:
					hooks.mine_found(u)
				if w.sb(u, 0xE) >= 4 and (w.ucrew(u, 8) >> 1) & 1:
					if w.phase != 0:
						Ai.spend_ap(w, u, 4)
						toggle_mine(w, p.x, p.y, u)
						res = 2
					elif hooks.mine_clear(u, 0x1C9):   # the player is asked
						Ai.spend_ap(w, u, 4)
						toggle_mine(w, p.x, p.y, u)
						res = 1
			else:
				res = 4 if step_mine_blast(w, rng, p.x, p.y, u, mmode, hooks, easy) else 2
		if res != 4:
			var found: Array = step_search(w, u, mmode)
			_spotted_pc98(w, found, hooks)
			if not found.is_empty() and under == -1:
				res |= 1
			if not w.is_enemy(u) or w.ub(u, 0) & 0x10:
				hooks.shown(u)
			if under == -1 and w.ub(u, 0) & 0x10 and not (w.ub(u, 0) & 0x40):
				res |= hooks.react(u)
	return res


# --- the player's fire command (cmd_fire 0x425AF0) -----------------------------------

const FIRE_FIRE := "fire"
const FIRE_CONFIRM := "confirm"
const FIRE_REFUSED := "refused"
const AA_FIRE_MODES := [6, 7, 10]


## 0x4118C0: the hexes u can fire at with `slot` in `mode` (1 / 0xFF cells), or null.
## pc98 (TACTICS res DE7:D6E): the climb goes through 10B2:E4, nothing past height 0x80.
static func fire_target_map(w: Pd2World, u: int, slot: int, mode: int, pc98 := false) -> Move.MoveMap:
	var up := w.pos(u)
	var g := up.x + MAP * up.y
	var h0 := w.H[g]
	var side := 3 if w.is_enemy(u) else 0
	var climb := w.unit_class(u) > 1 and not (pc98 and h0 + 6 > 0x80)
	if climb:
		w.H[g] = (h0 + 6) & 0xFF
	var res := _fire_target_map(w, u, slot, mode, up, h0, side)
	if climb:
		w.H[g] = h0
	return res


static func _fire_target_map(w: Pd2World, u: int, slot: int, mode: int, up: Vector2i, h0: int, side: int) -> Move.MoveMap:
	var rng_: int
	var kind: int
	if slot >= 0x80:
		rng_ = w.ammo(w.pocket_ammo(u, slot - 0x80), 3)
		kind = 99
	else:
		rng_ = w.weapon_range(u, slot) & 0xFF
		kind = w.launcher(w.launcher_id(u, slot), 8) >> 5
	var box := Move.move_box(up.x, up.y, rng_)
	var wd: int = box[2]
	var ht: int = box[3]
	if not kind in [0, 1, 2, 99] or wd * ht < 2:
		return null
	if kind == 0:
		return Sight.search_map(w, up.x, up.y, rng_, 1)
	var mm := Move.MoveMap.new()
	mm.x0 = box[0]
	mm.y0 = box[1]
	mm.w = wd
	mm.h = ht
	mm.cells = PackedByteArray()
	mm.cells.resize(wd * ht)
	mm.cells.fill(0xFF)
	for p in Ai.spiral(up.x, up.y, rng_):
		var i: int = (p.y - mm.y0) * wd - mm.x0 + p.x
		if kind == 2:
			if w.H[p.x + MAP * p.y] - h0 >= 30 or W.hexdist(p.x, p.y, up.x, up.y) <= 5:
				continue
			var o := w.O[p.x + MAP * p.y] - 1
			if o == -1 or (3 if w.is_enemy(o) else 0) == side or not (w.ub(o, 0) & 0x10):
				continue
			if (w.armour(o) == 4) != (mode == 6):
				continue
		mm.cells[i] = 1 if Ai.arc_clear(w, up.x, up.y, p.x, p.y, 0) or Ai.arc_clear(w, up.x, up.y, p.x, p.y, 1) else 0xFF
	return mm


## cmd_fire (0x425AF0) after fire_target_map: move_destinations(map, 0) (0x47CED0) marks
## every cell that is not 0xFF and returns whether it marked any; with a map and none the
## command prints WMES 0x1EF and goes back to the weapon picker (no map: back silently).
static func fire_no_target(m: Move.MoveMap) -> bool:
	if m == null:
		return false
	for c in m.cells:
		if c != 0xFF:
			return false
	return true


## cmd_fire's decision for a clicked hex: [FIRE_FIRE / FIRE_CONFIRM / FIRE_REFUSED, message id or -1].
static func fire_check(w: Pd2World, u: int, slot: int, mode: int, x: int, y: int) -> Array:
	if slot >= 2 and Ai.manipulator_state(w, u) == 2:
		return [FIRE_REFUSED, 0x1A8]
	var lid := w.launcher_id(u, slot)
	var kind := w.launcher(lid, 8) >> 5
	var t := w.O[x + MAP * y] - 1
	if t != -1 and w.sb(t, 0x36) >= 3 and not (w.ub(t, 0) & 0x10):
		t = -1
	var enemy := t != -1 and w.sb(t, 0x36) >= 3
	if kind == 0:
		if w.warhead(u, slot) == SMOKE_WARHEAD:
			return [FIRE_FIRE, -1]
		if not enemy:
			return [FIRE_REFUSED, 0x1A9]
		if w.unit_class(t) < 2 or mode == 6:
			if w.armour(t) == 4 or mode != 6:
				return [FIRE_FIRE, -1]
			return [FIRE_REFUSED, 0x1AB]
		return [FIRE_REFUSED, 0x1AA if w.armour(t) == 4 else -1]
	if kind == 1:
		var radius := 0 if mode in AA_FIRE_MODES else w.launcher(lid, 9) & 7
		var up := w.pos(u)
		return [FIRE_CONFIRM, 0x1AC if radius >= W.hexdist(up.x, up.y, x, y) else 0x1AD]
	if kind == 2:
		if enemy and (w.unit_class(t) < 2 or mode == 6):
			return [FIRE_CONFIRM, 0x1AD]
		return [FIRE_REFUSED, 0x1A9]
	return [FIRE_REFUSED, -1]


## cmd_fire's shot: fire area, resolution, AP, round, and the other side's return fire.
static func player_fire(w: Pd2World, rng: Pd2Random, u: int, slot: int, mode: int, x: int, y: int,
		hooks: AiHooks = null, easy := false, alert := 0) -> int:
	if hooks == null:
		hooks = AiHooks.new()
	var lid := w.launcher_id(u, slot)
	var cost := Move.launcher_ap(w, lid) * (2 if mode == 1 else 1)
	var radius := 0 if mode in AA_FIRE_MODES else w.launcher(lid, 9) & 7
	var pts := fire_area(w, rng, x, y, radius)
	fire_resolution(w, rng, u, slot, mode, x, y, pts, hooks, easy)
	if w.fault != "":
		return 0
	Ai.spend_ap(w, u, cost)
	w.set_slot_count(u, slot, w.slot_count(u, slot) - 1)
	if w.ub(u, 0) & 0x10 and not (w.ub(u, 0) & 0x40):
		var cands := Sight.reaction_candidates(w, u, alert, w.units.size() / 55)
		if not cands.is_empty():
			var shot := func(b: int, s: int) -> int: return reaction_shot(w, rng, b, s, u, 1, hooks, easy)
			return Move.ai_reactions(w, rng, cands, u, 1, shot)
	return 0


# --- the weapon picker and the player's reaction menu (0x4E7EE0, 0x472920) ----------

## Launcher record byte as the picker reads it: an empty slot (-1) reads the 17 bytes
## before the launcher table, machine 31's tail.
static func _picker_launcher(w: Pd2World, lid: int, f: int) -> int:
	return w.machine(31, 14 + f) if lid == -1 else w.launcher(lid, f)


## The weapon picker's enabled items for u in `mode` (rules.weapon_choices): 0-3 the
## slots, 4-7 their magazine swaps.
static func weapon_choices(w: Pd2World, u: int, mode: int, dist := 0) -> Array:
	var out := []
	var mag_off := {}
	var hands_off := (w.ub(u, 1) & 0xC0) == 0x80 and (w.ub(u, 2) & 3) == 2
	for s in 4:
		var lid := w.launcher_id(u, s)
		var off := false
		var rng_ := w.weapon_range(u, s) & 0xFF
		if rng_ == 0 or (mode in [5, 10] and rng_ < dist):
			off = true
		if s > 1 and hands_off:
			off = true
		var wh := w.warhead(u, s)
		if mode in [6, 7, 10]:
			if _picker_launcher(w, lid, 5) == 0 or Move.final_attack(w, u, s, true) == 0:
				off = true
		else:
			if _picker_launcher(w, lid, 2) == 0 and wh != SMOKE_WARHEAD:
				off = true
			if Move.final_attack(w, u, s, false) == 0 and wh != SMOKE_WARHEAD:
				off = true
			var rad := _picker_launcher(w, lid, 9) & 7
			if (mode == 1 and rad != 0) or (mode == 5 and rad != 1):
				off = true
		var v := _picker_launcher(w, lid, 8) & 0x1F
		var cost := (v - 32 if v & 0x10 else v) * (2 if mode == 1 else 1)
		if w.sb(u, 0xE) < cost and not mode in [5, 10, 7]:
			off = true
		var kind := _picker_launcher(w, lid, 8) >> 5
		if kind == 3 or (kind != 0 and mode in [1, 5]) or (mode == 7 and kind == 2):
			off = true
		var cnt := w.slot_count(u, s)
		if not (_picker_launcher(w, lid, 9) & 8):
			mag_off[s] = true
		if cnt == 0:
			off = true
		elif _picker_launcher(w, lid, 0xB) == 0xFF:
			mag_off[s] = true
		elif w.ub(u, 0x1C + 2 * (w.ub(u, 0x10 + 2 * s) & 15)) >> 6 == 2:
			off = true
		if cnt == -1:
			mag_off[s] = true
		if w.slot_state(u, s) == 2:
			off = true
		if not off:
			out.append(s)
	for s in 4:
		if not mag_off.has(s):
			out.append(4 + s)
	return out


## The reaction loop's player branch (rules.player_reactions). choose.call(menu, t)
## returns 0 (mark t as reacted and stop), 1 or null (stop), or [unit, picks] with picks
## the picker answers (ending with a slot or -2). Returns the OR of the shot results.
static func player_reactions(w: Pd2World, rng: Pd2Random, reactors: Array, t: int, flag: int,
		choose: Callable, hooks: AiHooks = null, easy := false) -> int:
	if hooks == null:
		hooks = AiHooks.new()
	var result := 0
	while true:
		var menu := []
		for b in reactors:
			if not (w.ub(b, 0) & 0x40):
				menu.append(b)
		if menu.is_empty():
			break
		var pick: Variant = choose.call(menu, t)
		if pick == null or (pick is int and pick == 1):
			break
		if pick is int and pick == 0:
			w.setb(t, 0, w.ub(t, 0) | 0x40)
			break
		var b: int = pick[0]
		for item in pick[1]:
			if item == -2:
				break
			if item < 4:
				result |= reaction_shot(w, rng, b, item, t, flag, hooks, easy)
				break
		if result >= 4:
			break
	return result


## The player's side of TACTICS' reaction loop (rules.ReactionHooks): menu(units, t) the
## reactors' menu (-2 look at the map, 0 end with t marked, 1 end, k >= 2 menu[k - 2]),
## look() (7E4:4D8), pick(b, mode, dist) the weapon picker (ovseg 6 0x0); fire: the fire's.
class ReactionHooks:
	var fire: AiHooks = null

	func menu(_units: Array, _t: int) -> int:
		return 1

	func look() -> void:
		pass

	func pick(_b: int, _mode: int, _dist: int) -> int:
		return -2


## The player's side of TACTICS' fire command (ovseg 7 0x4D, rules.FireCmdHooks): the picker
## (ovseg 6 0x0(u, mode, 0)), the magazine items (ovseg 7 0xDFE / 0x7E2 / 0x1430 / 0x1469), the
## notes (5AC:5F5), the target list's question (MES 0x1EE: 1 yes) and window (ovseg 6 0x138F:
## [x, y, unit] per marked hex holding a unit), the click (7E4:4D8 mode 2: a hex, or null to
## cancel), the debug hit chance (ovseg 7 0x0), the confirmation (7E4:2672: 0 fires) and its
## beep, the view (CAE:678(0, 0)) and the map's end (ovseg 3 0xD3). The reaction fire's calls
## go to fire (ReactionHooks).
class FireCmdHooks extends ReactionHooks:
	func pick_weapon(_u: int, _mode: int) -> int:
		return -2

	func item_check(_u: int, _i: int) -> Array:
		return [-2, 0]

	func short_ap(_ap: int) -> void:
		pass

	func item_use(_u: int, _i: int, _kind: int) -> int:
		return 0

	func note(_mes: int) -> void:
		pass

	func list_ask() -> int:
		return 0

	func target_list(_entries: Array) -> void:
		pass

	func click() -> Variant:
		return null

	func debug_chance(_u: int, _slot: int, _t: int, _mode: int) -> void:
		pass

	func confirm(_mes: int, _args: Array) -> int:
		return 1

	func beep() -> void:
		pass

	func view() -> void:
		pass

	func map_done() -> void:
		pass


## TACTICS3 ovseg 7 0x4D (u, mode) (rules.fire_command_pc98): the player's fire command, modes
## 0 / 1 / 6 (0x7AF / 0x7C0 / 0x7D1). debug: the debug word DS:0x9ABF (0x2000 the target list,
## 0x4000 the hit chance). Returns 1; a launcher kind past 2 reads a stale local (w.fault).
static func fire_command_pc98(w: Pd2World, rng: Pd2Random, u: int, mode: int, hooks: FireCmdHooks = null,
		debug := 0) -> int:
	if hooks == null:
		hooks = FireCmdHooks.new()
	while true:
		var k := Pd2World.s16(hooks.pick_weapon(u, mode) & 0xFFFF)
		if k >= 4:
			if (w.ub(u, 1) >> 6) & 3 == 2 and w.ub(u, 2) & 3 == 2:
				hooks.note(0x1B9)
				continue
			var ic := hooks.item_check(u, k - 4)
			var kind := Pd2World.s16(int(ic[0]) & 0xFFFF)
			var ap := Pd2World.s16(int(ic[1]) & 0xFFFF)
			if w.sb(u, 0xE) < ap and kind != -2:
				hooks.short_ap(ap)
			elif (kind == 0 or kind == 1) and hooks.item_use(u, k - 4, kind) != 0:
				Ai.spend_ap(w, u, ap)
			continue
		if k > 1 and Ai.manipulator_state(w, u) == 2:
			hooks.note(0x1A8)
			continue
		var mm: Move.MoveMap = null
		if k != -2:
			var lid := w.launcher_id(u, k)
			var kind := w.launcher(lid, 8) >> 5
			var aa := mode in AA_FIRE_MODES
			var rad := 0 if aa else w.launcher(lid, 9) & 7
			var cost := Move.launcher_ap(w, lid) * (2 if mode == 1 else 1)
			mm = fire_target_map(w, u, k, mode, true)
			var ask_list := 0
			if debug & 0x2000:
				ask_list = Pd2World.s16(hooks.list_ask() & 0xFFFF)
			if mm != null:
				while true:
					var t := 1
					var x := 0
					var y := 0
					var marked := 0
					for ly in mm.h:
						for lx in mm.w:
							if mm.cells[ly * mm.w + lx] != 0xFF:
								MissionScripts.set_target_mark(w, mm.x0 + lx, mm.y0 + ly)
								marked += 1
					if marked == 0:
						hooks.note(0x1EF)
						t = -2
					hooks.view()
					if t != -2 and ask_list == 1:
						var ents := []
						for yy in MAP:
							for xx in MAP:
								if w.F[xx + MAP * yy] & 2 and w.O[xx + MAP * yy]:
									ents.append([xx, yy, w.O[xx + MAP * yy] - 1])
						if not ents.is_empty():
							hooks.target_list(ents)
					if t != -2:
						var c: Variant = hooks.click()
						if c == null:
							t = -2
						else:
							x = c.x
							y = c.y
							t = w.O[x + MAP * y] - 1
					if t == -2:
						MissionScripts.clear_target_marks(w)
						break
					var up := w.pos(u)
					var dist := Pd2World.hexdist(up.x, up.y, x, y)
					MissionScripts.clear_target_marks(w)
					if rad:
						for p in Ai.blast_area(w, x, y, rad):
							if kind == 0:
								var o := w.O[p.x + MAP * p.y] - 1
								if o == -1 or w.sb(o, 0x36) < 3 or not (w.ub(o, 0) & 0x10):
									continue
								if (w.unit_class(o) >= 2) == (not aa):
									continue
							elif kind != 1 and kind != 2:
								continue
							MissionScripts.set_target_mark(w, p.x, p.y)
					else:
						MissionScripts.set_target_mark(w, x, y)
					if t != -1 and w.sb(t, 0x36) >= 3 and not (w.ub(t, 0) & 0x10):
						t = -1
					hooks.view()
					var enemy := t != -1 and w.sb(t, 0x36) >= 3
					var refused := 0
					if kind == 0:
						if debug & 0x4000:
							hooks.debug_chance(u, k, t, mode)
						if w.warhead(u, k) == SMOKE_WARHEAD:
							refused = 0
						elif enemy and (w.unit_class(t) < 2 or mode == 6):
							if w.armour(t) != 4 and mode == 6:
								hooks.note(0x1AB)
								refused = 1
						else:
							if enemy and w.armour(t) == 4 and mode != 6:
								hooks.note(0x1AA)
							elif not enemy:
								hooks.note(0x1A9)
							refused = 1
					elif kind == 1:
						var mes := 0x1AC
						var args := []
						if rad < dist:
							mes = 0x1AD
							args = [cost, w.sb(u, 0xE), dist]
						hooks.beep()
						refused = Pd2World.s16(hooks.confirm(mes, args) & 0xFFFF)
					elif kind == 2:
						if enemy and (w.unit_class(t) < 2 or mode == 6):
							refused = Pd2World.s16(hooks.confirm(0x1AD, [cost, w.sb(u, 0xE), dist]) & 0xFFFF)
						else:
							hooks.note(0x1A9)
							refused = 1
					else:
						w.fault = "undefined: fire command: launcher kind %d reads a stale local" % kind
						return 1
					if refused == 0:
						var pts := fire_area(w, rng, x, y, rad)
						fire_resolution(w, rng, u, k, mode, x, y, pts, hooks.fire, w.adv_easy)
						if w.fault != "":
							return 1
						Ai.spend_ap(w, u, cost)
						w.set_slot_count(u, k, w.slot_count(u, k) - 1)
						if kind == 2 and not w.O[x + MAP * y]:
							mm.cells[(y - mm.y0) * mm.w + x - mm.x0] = 0xFF
						if w.ub(u, 0) & 0x10 and not (w.ub(u, 0) & 0x40):
							var cands := Sight.reaction_candidates(w, u, w.ds8(0x50ADF1), 254)
							if not cands.is_empty():
								reactions_pc98(w, rng, cands, u, 1, hooks, w.adv_easy)
								if w.fault != "":
									return 1
					MissionScripts.clear_target_marks(w)
					if not (w.sb(u, 0xE) >= cost and not (w.ub(u, 0) & 1) and w.slot_count(u, k) != 0):
						break
		if k == -2:
			hooks.view()
		if mm != null:
			hooks.map_done()
		if k == -2 or w.ub(u, 0) & 1:
			return 1
	return 1


## TACTICS ovseg 0 0x163D(list, t, flag) (rules.reactions_pc98): a computer t draws the
## player's reactions (the menu and picker), a player's t the computer's (ai_reactions, p0
## the uninitialised chance). Returns the OR of the shots' results.
static func reactions_pc98(w: Pd2World, rng: Pd2Random, reactors: Array, t: int, flag: int,
		hooks: ReactionHooks = null, easy := false, p0: Variant = null) -> int:
	if hooks == null:
		hooks = ReactionHooks.new()
	if w.sb(t, 0x36) < 3:
		var shot := func(b: int, s: int) -> int:
			return reaction_shot(w, rng, b, s, t, flag, hooks.fire, easy)
		return Move.ai_reactions(w, rng, reactors, t, flag, shot, p0)
	var mode := 10 if w.unit_class(t) >= 2 else 5
	var result := 0
	while true:
		var menu := []
		for b in reactors:
			if not (w.ub(b, 0) & 0x40):
				menu.append(b)
		if menu.is_empty():
			break
		var k := Pd2World.s16(hooks.menu(menu, t) & 0xFFFF)
		if k == -2:
			hooks.look()
			continue
		if k == 0:
			w.setb(t, 0, w.ub(t, 0) | 0x40)
			break
		if k == 1:
			break
		var b: int = menu[k - 2] if k >= 2 and k < menu.size() + 2 else -1   # (past the list: -1)
		var bp: Vector2i
		if b != -1:
			bp = w.pos(b)
		else:                               # (unit -1: the bytes before the unit table)
			bp = Vector2i(W.s8(w.combat[291 + 9]), W.s8(w.combat[291 + 10]))
		var tp := w.pos(t)
		var end := false
		while true:
			var slot := Pd2World.s16(hooks.pick(b, mode, Pd2World.hexdist(bp.x, bp.y, tp.x, tp.y)) & 0xFFFF)
			if b != -1 and slot != -2 and slot < 4:
				result |= reaction_shot(w, rng, b, slot, t, flag, hooks.fire, easy)
				if w.fault != "":
					return result
				if result >= 4:
					end = true
			if not (slot > 3 and slot < 8):
				break
		if end:
			break
	return result


# --- the player's search, conceal, carry and release (0x426B10 ... 0x427150) --------

static func search_cost(w: Pd2World, u: int) -> int:
	return 4 if w.ucrew(u, 8) & 1 else 8


## cmd_search (0x47F950 in mode 8), once confirmed: the spotted units, or null without AP.
## confirm(u), when valid, answers the 0x1C8 prompt (asked once the search map exists):
## false cancels (nothing searched, []).
static func player_search(w: Pd2World, u: int, confirm := Callable()) -> Variant:
	var cost := search_cost(w, u)
	if w.sb(u, 0xE) < cost:
		return null
	var up := w.pos(u)
	var g := up.x + MAP * up.y
	var h0 := w.H[g]
	var climb := w.unit_class(u) > 1
	if climb:
		w.H[g] = (h0 + 6) & 0xFF
	var spotted := []
	var rp := Sight.recon_range(w, u)
	var smap := Sight.search_map(w, up.x, up.y, rp.x, rp.y)
	if smap != null and confirm.is_valid() and not confirm.call(u):
		smap = null
	if smap != null:
		var side := 3 if w.is_enemy(u) else 0
		for ly in smap.h:
			for lx in smap.w:
				if smap.at(lx, ly) != 0xFF:
					Ai.set_view(w, smap.x0 + lx, smap.y0 + ly, side)
		spotted = Sight.spot_in_map(w, u, smap, 8)
		Ai.spend_ap(w, u, cost)
		w.setb(u, 4, w.ub(u, 4) | 0x30)
	if climb:
		w.H[g] = h0
	return spotted


## 一斉 entry 0 (0x429540 -> 0x4837A0(2)): with the campaign flag F bit 5 cleared on the
## map; every active unit 0-253 whose status (clamped to 3) is the phase's side, with
## search_cost AP, searches as cmd_search (its 0x1C8 prompt answered by confirm). No
## sensors. The units spotted, in order.
static func all_search(w: Pd2World, confirm := Callable(), phase := 0) -> Array:
	if w.campaign:
		for y in MAP:
			for x in MAP:
				if w.on_map(x, y):
					w.F[x + MAP * y] &= 0xDF
	var out := []
	for u in mini(254, w.n_units):
		var st := w.sb(u, 0x36)
		if (3 if st > 2 else st) != phase or not w.active(u):
			continue
		if search_cost(w, u) <= w.sb(u, 0xE):
			out.append_array(player_search(w, u, confirm))
	return out


static func _conceal_asked(w: Pd2World, u: int) -> bool:
	if w.ub(u, 0x36) != 0 or not w.active(u):
		return false
	var cost := 3 if (w.ucrew(u, 8) >> 3) & 1 else 6
	return cost <= w.sb(u, 0xE) and not w.ub(u, 0) & 0x20


## 一斉 entry 1 (0x429540): the units asked WMES 0x1B0, in order (0-39, status 0, active,
## the conceal cost in AP, not concealed).
static func all_conceal_units(w: Pd2World) -> Array:
	var out := []
	for u in 40:
		if _conceal_asked(w, u):
			out.append(u)
	return out


## 一斉 entry 1: each unit as it comes (checked at its turn); answer(u) == 0 conceals it
## (+0 | 0x20, the cost paid). The units concealed.
static func all_conceal(w: Pd2World, answer: Callable) -> Array:
	var out := []
	for u in 40:
		if _conceal_asked(w, u) and int(answer.call(u)) == 0:
			w.setb(u, 0, w.ub(u, 0) | 0x20)
			Ai.spend_ap(w, u, 3 if (w.ucrew(u, 8) >> 3) & 1 else 6)
			out.append(u)
	return out


## cmd_conceal's refusals: 0x1AF (already concealed), "ap", or "" when it may conceal.
static func conceal_check(w: Pd2World, u: int) -> Variant:
	if w.ub(u, 0) & 0x20:
		return 0x1AF
	var cost := 3 if (w.ucrew(u, 8) >> 3) & 1 else 6
	if w.sb(u, 0xE) < cost:
		return "ap"
	return ""


static func carry_cost(w: Pd2World, u: int) -> int:
	return 4 if (w.ucrew(u, 8) >> 1) & 1 else 8


## cmd_carry: [[Vector3i(x, y, unit)...], refusal ("" / "ap" / message id)].
static func carry_candidates(w: Pd2World, u: int) -> Array:
	if Ai.manipulator_state(w, u) == 2:
		return [[], 0x1DD]
	if w.sb(u, 0xE) < carry_cost(w, u):
		return [[], "ap"]
	if w.unit_class(u) >= 2:
		return [[], 0x212]
	var up := w.pos(u)
	var h0 := w.H[up.x + MAP * up.y]
	var out := []
	for d in 6:
		var o2: Vector2i = NB[up.y & 1][d]
		var x := up.x + o2.x
		var y := up.y + o2.y
		var o := w.O[x + MAP * y] - 1
		if o != -1 and w.unit_class(o) == 0 and w.sb(o, 0x36) == 0 and absi(h0 - w.H[x + MAP * y]) < 2:
			out.append(Vector3i(x, y, o))
	return [out, "" if not out.is_empty() else 0x1B3]


## u picks up o: -1 done, 0x1B4 when o carries a unit itself.
static func player_carry(w: Pd2World, u: int, o: int) -> int:
	if w.ub(o, 0x34) != 0xFF:
		return 0x1B4
	w.setb(u, 0x34, o)
	w.O[w.sb(o, 9) + MAP * w.sb(o, 10)] = 0
	w.setb(o, 9, 0xFF)
	w.setb(o, 10, 0xFF)
	Ai.spend_ap(w, u, carry_cost(w, u))
	return -1


## cmd_release: [[Vector2i...], refusal].
static func release_candidates(w: Pd2World, u: int) -> Array:
	if w.sb(u, 0xE) < 2:
		return [[], "ap"]
	var up := w.pos(u)
	var cat := w.umachine(u, 0) & 15
	var h0 := w.H[up.x + MAP * up.y]
	var out := []
	for d in 6:
		var o2: Vector2i = NB[up.y & 1][d]
		var x := up.x + o2.x
		var y := up.y + o2.y
		if (w.terrain[Move.S_MOVE_ROWS + 16 * cat + w.terrain[w.T[x + MAP * y]]] != 0
				and w.O[x + MAP * y] == 0 and absi(h0 - w.H[x + MAP * y]) < 2):
			out.append(Vector2i(x, y))
	return [out, "" if not out.is_empty() else 0x1B1]


static func player_release(w: Pd2World, u: int, x: int, y: int) -> void:
	var o := w.ub(u, 0x34)
	w.setb(o, 9, x)
	w.setb(o, 10, y)
	if Ai.in_view(w, x, y, 3):
		w.setb(o, 0, w.ub(o, 0) | 0x10)
	else:
		w.setb(o, 0, w.ub(o, 0) & 0xEF)
	w.setb(o, 0, w.ub(o, 0) & 0xDF)
	w.setb(u, 0x34, 0xFF)
	w.O[x + MAP * y] = (o + 1) & 0xFF
	Ai.spend_ap(w, u, 2)


# --- TACTICS3's search, conceal, release and carry (ovseg 7 0x807 / 0x8B0 / 0x98F / 0xBC0) --

## What the PC-98 commands ask and show (rules.CmdHooks): note(mes) (5AC:5F5), short_ap(ap)
## (ovseg 7 0x7E2: MES 0x1AE), confirm(mes, args) (7E4:2672: 0 yes, -2 cancel, else look
## again), ask(mes) (5AC:492 default yes: 1 yes), click() a marked hex (7E4:4D8 mode 2) or
## null, look() (4D8 mode 5), scroll(x, y) (CAE:A4A), view() (CAE:678(0, 0)), map_done()
## (ovseg 3 0xD3), spotted(k) (7E4:2589: MES 0x1C7's window at k's hex).
class CmdHooks:
	func note(_mes: int) -> void:
		pass

	func short_ap(_ap: int) -> void:
		pass

	func confirm(_mes: int, _args: Array) -> int:
		return -2

	func ask(_mes: int) -> int:
		return 0

	func click() -> Variant:
		return null

	func look() -> void:
		pass

	func scroll(_x: int, _y: int) -> void:
		pass

	func view() -> void:
		pass

	func map_done() -> void:
		pass

	func spotted(_k: int) -> void:
		pass


## 10B2:E4's height write: refused past 0x80.
static func _climb_pc98(w: Pd2World, g: int, h: int) -> void:
	if h >= 0 and h <= 0x80:
		w.H[g] = h


## 7E4:2BFA(u, 8, 0, &f), the search command's search (rules.search_cmd_pc98): the spotted
## units, or null (no map, cancelled).
static func search_cmd_pc98(w: Pd2World, u: int, hooks: CmdHooks, mode := 8, p := 0, flag: Array = []) -> Variant:
	var up := w.pos(u)
	var g := up.x + MAP * up.y
	var h0 := w.H[g]
	var climb := mode == 8 and w.unit_class(u) >= 2
	if climb:
		_climb_pc98(w, g, h0 + 6)
	var out: Variant = null
	var rp := Sight.recon_range(w, u)
	if mode != 8:                                # (mode 12: the pocket's round, ammo +4 / +5)
		var a := w.pocket_ammo(u, p)
		rp = Vector2i(0, 0) if a == -1 else Vector2i(w.ammo(a, 4), w.ammo(a, 5))
	var smap := Sight.search_map(w, up.x, up.y, rp.x, rp.y)
	if smap != null:
		var hexes := []
		for ly in smap.h:
			for lx in smap.w:
				if smap.at(lx, ly) != 0xFF:
					hexes.append(Vector2i(smap.x0 + lx, smap.y0 + ly))
		for q in hexes:
			MissionScripts.set_target_mark(w, q.x, q.y)
		hooks.view()
		while true:
			var a := Pd2World.s16(hooks.confirm(0x1C8, []))
			if a == 0:
				if not flag.is_empty():
					flag[0] = 1
				MissionScripts.clear_target_marks(w)
				var side := 3 if w.is_enemy(u) else 0
				for q in hexes:
					Ai.set_view(w, q.x, q.y, side)
				out = Sight.spot_in_map(w, u, smap, 8)
				if mode == 8:
					Ai.spend_ap(w, u, search_cost(w, u))
					w.setb(u, 4, (w.ub(u, 4) & 0xCF) | 0x30)
				hooks.map_done()
				break
			if a == -2:
				MissionScripts.clear_target_marks(w)
				break
			hooks.look()
		hooks.view()
	if climb:
		_climb_pc98(w, g, h0)
	return out


## TACTICS3 ovseg 7 0x807 (rules.search_command_pc98).
static func search_command_pc98(w: Pd2World, u: int, hooks: CmdHooks = null) -> void:
	if hooks == null:
		hooks = CmdHooks.new()
	var cost := search_cost(w, u)
	if w.sb(u, 0xE) < cost:
		hooks.short_ap(cost)
		return
	var found: Variant = search_cmd_pc98(w, u, hooks)
	if found == null or (found as Array).is_empty():     # (7E4:2875 gives no list when none)
		return
	for k in found:
		if w.is_enemy(k):
			hooks.spotted(k)
	hooks.view()


## TACTICS3 ovseg 7 0x8B0 (rules.conceal_command_pc98).
static func conceal_command_pc98(w: Pd2World, u: int, quiet := 0, hooks: CmdHooks = null) -> void:
	if hooks == null:
		hooks = CmdHooks.new()
	if w.ub(u, 0) & 0x20:
		if not quiet:
			hooks.note(0x1AF)
		return
	var cost := 3 if (w.ucrew(u, 8) >> 3) & 1 else 6
	if w.sb(u, 0xE) < cost:
		hooks.short_ap(cost)
		return
	var up := w.pos(u)
	var cover := Pd2World.s8(w.cover_at(w.unit_class(u), up.x, up.y))
	if Pd2World.s16(hooks.confirm(0x1B0, [cost, w.sb(u, 0xE), cover])) == 0:
		w.setb(u, 0, w.ub(u, 0) | 0x20)
		Ai.spend_ap(w, u, cost)


## all_command_pc98's hooks: CmdHooks and the window at the mouse (5AC:A61: 0 search all,
## 1 conceal all, else nothing).
class AllHooks extends CmdHooks:
	func menu() -> int:
		return -2


## 10B2:15D, CAE:A4A, 10B2:18C at a unit's hex: marked, centred, the mark cleared.
static func _flash_unit_hex(w: Pd2World, x: int, y: int, hooks: CmdHooks) -> void:
	MissionScripts.set_target_mark(w, x, y)
	hooks.scroll(x, y)
	if w.on_map(x, y):
		w.F[x + MAP * y] &= 0xFD


## TACTICS3 ovseg 2 0xBFE(mode), modes 1 / 2 (rules.search_all_pc98): every unit 0-253 of
## the phase's side, in play, with the search cost, searches (search_cmd_pc98).
static func search_all_pc98(w: Pd2World, mode: int, phase: int, hooks: CmdHooks) -> void:
	for u in mini(254, w.n_units):
		var s := w.sb(u, 0x36)
		if mode == 2:
			s = 3 if s >= 3 else s
		else:
			s = 3 if s >= 3 else 0
		if s != phase or not w.active(u):
			continue
		if w.sb(u, 0xE) < search_cost(w, u):
			continue
		var up := w.pos(u)
		_flash_unit_hex(w, up.x, up.y, hooks)
		var found: Variant = search_cmd_pc98(w, u, hooks)
		if found == null or (found as Array).is_empty():
			continue
		for k in found:
			if w.is_enemy(k):
				hooks.spotted(k)
		hooks.view()


## TACTICS3 ovseg 7 0x2235's second row (rules.conceal_all_pc98): units 0-39 of status 0,
## in play, with the cost and not concealed, each asked MES 0x1B0; then the view.
static func conceal_all_pc98(w: Pd2World, hooks: CmdHooks) -> void:
	for u in mini(40, w.n_units):
		if w.ub(u, 0x36) != 0 or not w.active(u):
			continue
		var cost := 3 if (w.ucrew(u, 8) >> 3) & 1 else 6
		if w.sb(u, 0xE) < cost or w.ub(u, 0) & 0x20:
			continue
		var up := w.pos(u)
		_flash_unit_hex(w, up.x, up.y, hooks)
		var cover := Pd2World.s8(w.cover_at(w.unit_class(u), up.x, up.y))
		if Pd2World.s16(hooks.confirm(0x1B0, [cost, w.sb(u, 0xE), cover])) == 0:
			w.setb(u, 0, w.ub(u, 0) | 0x20)
			Ai.spend_ap(w, u, cost)
	hooks.view()


## TACTICS3 ovseg 7 0x2235, the player turn's code 0x12 (rules.all_command_pc98).
static func all_command_pc98(w: Pd2World, hooks: AllHooks = null, phase := 0) -> void:
	if hooks == null:
		hooks = AllHooks.new()
	var a := Pd2World.s16(hooks.menu())
	if a == 0:
		search_all_pc98(w, 2, phase, hooks)
	elif a == 1:
		conceal_all_pc98(w, hooks)


## shop_pc98's hooks (rules.ShopHooks): CmdHooks' short_ap and ask, the shop's window
## (say(mes, args), clear(), close()), menu(kind, values) -> the row or -2, the music.
class ShopHooks extends CmdHooks:
	func say(_mes: int, _args: Array = []) -> void:
		pass

	func clear() -> void:
		pass

	func close() -> void:
		pass

	func menu(_kind: String, _values: Array) -> int:
		return -2

	func music_stop() -> void:
		pass

	func music(_n: int) -> void:
		pass


const SHOP_MUSIC_IDS := [1, 2, 3, 4, 5, 6, 7, 8, 0xB, 0xA, 9]     # DS:0x8BE8
const P3_MACHINES := 0x48F6
const P3_LAUNCHERS := 0x4CD6
const P3_ROUNDS := 0x5336
const SHOP_MUSIC := 0x879C                                       # (TACTICS3's)
const SHOP_MUSIC_PART := {1: 0x8832, 2: 0x8794}


## TACTICS3 DS:a as the world holds it (rules._p3_byte).
static func _p3_byte(w: Pd2World, a: int) -> int:
	return Item._pc98_table_byte(w, a + Item.PC98_PART3_SHIFT)


## ovseg 7 0x243F (rules.shop_repair_pc98): the damage cleared.
static func shop_repair_pc98(w: Pd2World, u: int) -> void:
	w.setb(u, 1, 0)
	w.setb(u, 2, w.ub(u, 2) & 0xF0)
	for k in 6:
		w.setb(u, 0x10 + 2 * k, w.ub(u, 0x10 + 2 * k) & 0xCF)
	for p in 12:
		w.setb(u, 0x1C + 2 * p, w.ub(u, 0x1C + 2 * p) & 0x3F)


## ovseg 2 0x1A2F (rules.shop_give_item_pc98): 0 when the item went in (or put is 0) and
## the machine has room, else 1. A slot fed from pocket 13-15 writes the stack (P17: the
## write skipped).
static func shop_give_item_pc98(w: Pd2World, u: int, item: int, put := 1) -> int:
	var fed := []
	fed.resize(12)
	fed.fill(0)
	for k in 4:
		if w.sb(u, 0xF + 2 * k) != -1:
			var p := w.ub(u, 0x10 + 2 * k) & 0xF
			if p < 12:
				fed[p] = 1
			elif p > 12:
				push_warning("play safe P17: ovseg 2 0x1A2F, pocket %d writes the stack" % p)
	var n := 0
	for p in 12:
		if not fed[p] and w.sb(u, 0x1B + 2 * p) != -1:
			n += 1
	if _p3_byte(w, P3_MACHINES + 0x1F * w.sb(u, 0xC) + 0x17) <= n:
		return 1
	if put:
		for p in 12:
			if w.sb(u, 0x1B + 2 * p) == -1:
				w.setb(u, 0x1B + 2 * p, item & 0xFF)
				w.setb(u, 0x1C + 2 * p, _p3_byte(w, P3_ROUNDS + 11 * item) & 0x3F)
				break
	return 0


## ovseg 2 0x1B2F (rules.shop_mount_pc98): launcher l into slot k, its pocket the first
## empty one with round b.
static func shop_mount_pc98(w: Pd2World, u: int, k: int, l: int, b: int) -> void:
	w.setb(u, 0xF + 2 * k, l & 0xFF)
	w.setb(u, 0x10 + 2 * k, w.ub(u, 0x10 + 2 * k) & 0xCF)
	for p in 12:
		if w.sb(u, 0x1B + 2 * p) == -1:
			w.setb(u, 0x10 + 2 * k, (w.ub(u, 0x10 + 2 * k) & 0xF0) | p)
			w.setb(u, 0x1B + 2 * p, b & 0xFF)
			w.setb(u, 0x1C + 2 * p, w.ub(u, 0x1C + 2 * p) & 0x3F)
			var c := Pd2World.s8(_p3_byte(w, P3_ROUNDS + 11 * b))
			if c >= 0:
				w.setb(u, 0x1C + 2 * p, (w.ub(u, 0x1C + 2 * p) & 0xC0) | (c & 0x3F))
			break


## The battle's music as the shop reads it (rules._shop_music).
static func _shop_music(w: Pd2World, mission: int, restore: bool) -> int:
	var q := int((Pd2World.s16(w.ds[0x8E] | w.ds[0x8F] << 8) - 1) / 7.0)
	if mission & 0xFF == 7 and q == 1:
		q = 3 if restore else 4
	return AdvScripts.word(w, SHOP_MUSIC_PART.get(w.adv_part, SHOP_MUSIC) + 2 * q) & 0xFFFF


## TACTICS3 ovseg 7 0x249D (u), the secret shop (rules.shop_pc98). Returns the debug word.
static func shop_pc98(w: Pd2World, u: int, debug: int, rng: Pd2Random, mission: int, hooks: ShopHooks = null) -> int:
	if hooks == null:
		hooks = ShopHooks.new()
	hooks.say(0x1BA)
	var rows := []
	for i in (4 if debug & 0x800 else 8):
		rows.append(i)
	var c := Pd2World.s16(hooks.menu("shop", rows))
	var ap := w.sb(u, 0xE)
	var price := {0: 15, 4: 15, 1: 20, 5: 20, 6: 35}
	if price.has(c) and ap < price[c]:
		hooks.short_ap(price[c])
	elif c == 0:
		for p in 12:
			var k := w.sb(u, 0x1B + 2 * p)
			if k != -1:
				w.setb(u, 0x1C + 2 * p, (w.ub(u, 0x1C + 2 * p) & 0xC0) | (_p3_byte(w, P3_ROUNDS + 11 * k) & 0x3F))
		Ai.spend_ap(w, u, 15)
	elif c == 1:
		Ai.spend_ap(w, u, 20)
		w.setb(u, 0xD, 100)
		shop_repair_pc98(w, u)
		hooks.clear()
		hooks.say(0x1BE)
	elif c == 2:
		var cur := _shop_music(w, mission, false)
		hooks.say(0x216)
		var tunes := []
		for i in 11:
			tunes.append(i)
		while true:
			var i := Pd2World.s16(hooks.menu("music", tunes))
			if i == -2:
				break
			if SHOP_MUSIC_IDS[i] != cur:
				hooks.music_stop()
				hooks.music(SHOP_MUSIC_IDS[i])
				cur = SHOP_MUSIC_IDS[i]
		var m := _shop_music(w, mission, true)
		if m != cur:
			hooks.music_stop()
			hooks.music(m)
	elif c == 3:
		if hooks.ask(0x1FB if debug & 1 else 0x1FC) == 1:
			debug ^= 1
	elif c == 4:
		var extra := []
		for k in 4:
			var l := w.sb(u, 0xF + 2 * k)
			if l != -1 and _p3_byte(w, P3_LAUNCHERS + 0x11 * l + 9) & 1:
				for j in 3:
					var b := _p3_byte(w, P3_LAUNCHERS + 0x11 * l + 0xA + j)
					if b != 0xFF:
						extra.append(b)
		var vals := []
		for k in 96:
			var f := _p3_byte(w, P3_ROUNDS + 11 * k + 7)
			if f & 0x80 or (f & 0x40 and (f >> 2) & 15 >= 10 and (f >> 2) & 15 <= 14):
				vals.append(k)
		vals.append_array(extra)
		if not vals.is_empty():
			var i := Pd2World.s16(hooks.menu("items", vals))
			if i != -2 and shop_give_item_pc98(w, u, vals[i], 1) == 0:
				Ai.spend_ap(w, u, 15)
	elif c == 5:
		var k := Pd2World.s16(hooks.menu("mounts", [0, 1, 2, 3]))
		var mo := P3_MACHINES + 0x1F * w.sb(u, 0xC) + 0xB + 2 * k
		var mask := _p3_byte(w, mo) | _p3_byte(w, mo + 1) << 8
		var vals := []
		for l in 96:
			var a := P3_LAUNCHERS + 0x11 * l
			if (_p3_byte(w, a) | _p3_byte(w, a + 1) << 8) & mask:
				for j in 3:
					var b := _p3_byte(w, a + 0xA + j)
					if b != 0xFF and not (j == 1 and b == _p3_byte(w, a + 0xA)):
						vals.append([l, b])
		if k != -2 and not vals.is_empty():
			var i := Pd2World.s16(hooks.menu("weapons", vals))
			if i != -2 and w.sb(u, 0xF + 2 * k) == -1:
				shop_mount_pc98(w, u, k, vals[i][0], vals[i][1])
				Ai.spend_ap(w, u, 20)
	elif c == 6:
		var vals := []
		for m in 31:
			if _p3_byte(w, P3_MACHINES + 0x1F * m) & 0xF in [0, 6, 7, 8, 9]:
				vals.append(m)
		if not vals.is_empty():
			var i := Pd2World.s16(hooks.menu("machines", vals))
			if i != -2:
				shop_repair_pc98(w, u)
				w.setb(u, 0xC, vals[i] & 0xFF)
				w.setb(u, 0xD, 100)
				Ai.spend_ap(w, u, 35)
				for k in 4:
					w.setb(u, 0xF + 2 * k, 0xFF)
					w.setb(u, 0x10 + 2 * k, w.ub(u, 0x10 + 2 * k) & 0xCF)
				for p in 12:
					w.setb(u, 0x1B + 2 * p, 0xFF)
					w.setb(u, 0x1C + 2 * p, 0)
	elif c == 7:
		hooks.say(0x217)
		var k := Pd2World.s16(hooks.menu("skills", [0, 1, 2, 3]))
		if k >= 0 and k <= 3:
			var bit: int = [1, 8, 2, 4][k]
			if w.ucrew(u, 8) & bit:
				k = 10
			else:
				w.set_ucrew(u, 8, w.ucrew(u, 8) | bit)
		if k >= 0 and k <= 3:
			hooks.say(0x218)
			var kind := 1 if w.sb(u, 0xB) < 0 else Pd2World.s8(w.ucrew(u, 0))
			if kind in [0, 4, 6, 7]:
				hooks.say(0x219, [kind])
			else:
				var j: int = rng.roll(4) & 0xFFFF
				if j <= 3:
					w.set_ucrew(u, 0xA + j, int(Pd2World.s8(w.ucrew(u, 0xA + j)) / 2.0) & 0xFF)
		elif k == 10:
			hooks.say(0x21A)
	hooks.clear()
	hooks.say(0x1BF)
	hooks.close()
	return debug


## TACTICS3 ovseg 7 0x98F (rules.release_command_pc98).
static func release_command_pc98(w: Pd2World, u: int, hooks: CmdHooks = null) -> void:
	if hooks == null:
		hooks = CmdHooks.new()
	if w.sb(u, 0xE) < 2:
		hooks.short_ap(2)
		return
	var up := w.pos(u)
	var cat := w.umachine(u, 0) & 15
	var h0 := w.H[up.x + MAP * up.y]
	var n := 0
	for d in 6:
		var o2: Vector2i = NB[up.y & 1][d]
		var x := up.x + o2.x
		var y := up.y + o2.y
		if (w.terrain[Move.S_MOVE_ROWS + 16 * cat + w.terrain[w.T[x + MAP * y]]] != 0
				and w.O[x + MAP * y] == 0 and absi(h0 - w.H[x + MAP * y]) <= 1):
			MissionScripts.set_target_mark(w, x, y)
			n += 1
	if n == 0:
		hooks.note(0x1B1)
		return
	hooks.scroll(up.x, up.y)
	while true:
		var c: Variant = hooks.click()
		if c == null:
			MissionScripts.clear_target_marks(w)
			break
		var p: Vector2i = c
		if w.O[p.x + MAP * p.y] != 0:
			continue
		if Pd2World.s16(hooks.ask(0x1B2)) != 1:
			continue
		var o := w.ub(u, 0x34)
		w.setb(o, 9, p.x & 0xFF)
		w.setb(o, 10, p.y & 0xFF)
		if Ai.in_view(w, p.x, p.y, 3):
			w.setb(o, 0, w.ub(o, 0) | 0x10)
		else:
			w.setb(o, 0, w.ub(o, 0) & 0xEF)
		w.setb(o, 0, w.ub(o, 0) & 0xDF)
		w.setb(u, 0x34, 0xFF)
		w.O[p.x + MAP * p.y] = (o + 1) & 0xFF
		MissionScripts.clear_target_marks(w)
		Ai.spend_ap(w, u, 2)
		break
	hooks.view()


## TACTICS3 ovseg 7 0xBC0 (rules.carry_command_pc98).
static func carry_command_pc98(w: Pd2World, u: int, hooks: CmdHooks = null) -> void:
	if hooks == null:
		hooks = CmdHooks.new()
	var cost := carry_cost(w, u)
	if w.sb(u, 0xE) < cost:
		hooks.short_ap(cost)
		return
	if w.unit_class(u) >= 2:
		hooks.note(0x212)
		return
	var up := w.pos(u)
	var h0 := w.H[up.x + MAP * up.y]
	var n := 0
	for d in 6:
		var o2: Vector2i = NB[up.y & 1][d]
		var x := up.x + o2.x
		var y := up.y + o2.y
		var o := w.O[x + MAP * y] - 1
		if o != -1 and w.unit_class(o) == 0 and w.sb(o, 0x36) == 0 and absi(h0 - w.H[x + MAP * y]) <= 1:
			MissionScripts.set_target_mark(w, x, y)
			n += 1
	if n == 0:
		hooks.note(0x1B3)
		return
	hooks.scroll(up.x, up.y)
	while true:
		var c: Variant = hooks.click()
		if c == null or not w.F[(c as Vector2i).x + MAP * (c as Vector2i).y] & 2:
			MissionScripts.clear_target_marks(w)
			break
		var p: Vector2i = c
		var o := w.O[p.x + MAP * p.y] - 1
		if o == -1:
			continue
		if w.ub(o, 0x34) != 0xFF:
			hooks.note(0x1B4)
			continue
		if Pd2World.s16(hooks.ask(0x1B5)) != 1:
			continue
		w.setb(u, 0x34, o)
		w.O[p.x + MAP * p.y] = 0
		w.setb(o, 9, 0xFF)
		w.setb(o, 10, 0xFF)
		MissionScripts.clear_target_marks(w)
		Ai.spend_ap(w, u, cost)
		break
	hooks.view()


# --- TACTICS3's machine status window (ovseg 7 0x1FF7) ------------------------------------

## rules.StatusHooks: window(u, arg) (ovseg 6 0x924: a slot 0-3, a pocket 10+, -2), menu(rows)
## a select window (5AC:A61; the rows [action, AP] or pockets; a row or -2), note_args /
## ask_args (with the message's format arguments; a name as ["launcher" / "ammo", id]),
## fuse() (ovseg 7 0x1BC1: a row or -2), use(u, p, ap) (ovseg 9 0x91B), place(u) (the
## mission's bomb rule, DS:0xDA).
class StatusHooks extends CmdHooks:
	func window(_u: int, _arg: int) -> int:
		return -2

	func menu(_rows: Array) -> int:
		return -2

	func note_args(mes: int, _args: Array) -> void:
		note(mes)

	func ask_args(mes: int, _args: Array) -> int:
		return ask(mes)

	func fuse() -> int:
		return -2

	func use(_u: int, _p: int, _ap: int) -> void:
		pass

	func place(_u: int) -> int:
		return -1


## TACTICS res 7E4:148A (rules._pocket_count_set_pc98): pocket p's count, units 0-253 only
static func pocket_count_set_pc98(w: Pd2World, u: int, p: int, n: int) -> void:
	if u >= 0 and u < 0xFE:
		w.setb(u, 0x1C + 2 * p, (w.ub(u, 0x1C + 2 * p) & 0xC0) | (n & 0x3F))


static func _pocket_take(w: Pd2World, u: int, p: int) -> void:
	pocket_count_set_pc98(w, u, p, w.pocket_count(u, p) - 1)
	if w.pocket_count(u, p) == 0:
		w.setb(u, 0x1B + 2 * p, 0xFF)


## ovseg 7 0x1430 / 0x1469 (rules.magazine_pick_pc98)
static func magazine_pick_pc98(w: Pd2World, u: int, s: int, kind: int, hooks: StatusHooks) -> int:
	var pk := Ai.reload_pockets(w, u, s)
	if pk.is_empty():
		hooks.note_args(0x1D9, [])
		return 0
	var i := Pd2World.s16(hooks.menu(pk))
	return Pockets.pick_magazine(w, u, s, -2 if i == -2 else int(pk[i]), kind == 1)


## ovseg 7 0x14BB / 0x1575 (rules.drop_item_pc98)
static func drop_item_pc98(w: Pd2World, u: int, item: int, mes: int, hooks: StatusHooks) -> int:
	var nm := ["launcher", w.launcher_id(u, item)] if item < 10 else ["ammo", w.pocket_ammo(u, item - 10)]
	if Pd2World.s16(hooks.ask_args(mes, nm)) != 1:
		return 0
	if item < 10:
		w.setb(u, 0x1B + 2 * (w.ub(u, 0x10 + 2 * item) & 15), 0xFF)
		w.setb(u, 0xF + 2 * item, 0xFF)
	else:
		w.setb(u, 0x1B + 2 * (item - 10), 0xFF)
	return 1


## ovseg 7 0x1715 (rules.hand_over_pc98): the receiver or -1
static func hand_over_pc98(w: Pd2World, u: int, item: int, ap: int, hooks: StatusHooks) -> int:
	if Pockets.hand_over_marks(w, u, item, ap).is_empty():
		hooks.note_args(0x1E7, [])
		return -1
	hooks.view()
	var got := -1
	while true:
		var c: Variant = hooks.click()
		if c == null or not MissionScripts.target_mark_at(w, (c as Vector2i).x, (c as Vector2i).y):
			MissionScripts.clear_target_marks(w)
			break
		var o := MissionScripts.occupant_raw(w, (c as Vector2i).x, (c as Vector2i).y)
		if o == -1:
			continue
		if Pd2World.s16(hooks.ask_args(0x1E8, [ap])) == 1:
			got = Pockets.hand_over_transfer(w, u, item, o)
			MissionScripts.clear_target_marks(w)
			break
	hooks.view()
	return got


## ovseg 7 0x162F (rules.pocket_search_pc98): 1 once searched
static func pocket_search_pc98(w: Pd2World, u: int, p: int, hooks: StatusHooks) -> int:
	var flag := [0]
	var found: Variant = search_cmd_pc98(w, u, hooks, 12, p, flag)
	if found != null and not (found as Array).is_empty():
		for k in found:
			if w.is_enemy(k):
				hooks.spotted(k)
		hooks.view()
	return flag[0]


## ovseg 7 0x16A9 (rules.pocket_use_pc98)
static func pocket_use_pc98(w: Pd2World, u: int, p: int, ap: int, hooks: StatusHooks) -> void:
	if w.pocket_state(u, p) == 2:
		hooks.note_args(0x1B8, [])
		return
	hooks.use(u, p, ap)
	if w.pocket_count(u, p) == 0:
		w.setb(u, 0x1B + 2 * p, 0xFF)


## ovseg 7 0x1CCF (rules.lay_explosive_pc98): 1 when laid
static func lay_explosive_pc98(w: Pd2World, u: int, p: int, ap: int, hooks: StatusHooks) -> int:
	if w.sb(u, 0xE) < ap:
		hooks.note_args(0x1E9, [ap])
		return 0
	var a := w.pocket_ammo(u, p)
	if w.ammo(a, 8) & 0x20:
		if Pd2World.s16(hooks.confirm(0x1BD, [ap])) != 0:
			return 0
		_pocket_take(w, u, p)
		var up := w.pos(u)
		w.F[up.x + MAP * up.y] |= (2 if w.sb(u, 0x36) > 2 else 1) << 6
		return 1
	var v := Pd2World.s16(hooks.place(u))
	var b := w.bombs
	if v == -1:
		if Pd2World.s16(hooks.confirm(0x1EA, [ap])) != 0:
			return 0
		var f := Pd2World.s16(hooks.fuse())
		if f == -2:
			return 0
		_pocket_take(w, u, p)
		for i in 15:
			if not w.on_map(Pd2World.s8(b[4 * i]), Pd2World.s8(b[4 * i + 1])):
				b[4 * i] = w.ub(u, 9)
				b[4 * i + 1] = w.ub(u, 10)
				b[4 * i + 2] = (f + 1) & 0xFF
				b[4 * i + 3] = 0xFF
				break
		w.bombs = b
		return 1
	if v == -2:
		return 0
	var f := -1
	var flag := v - 0x14
	if v <= 0x14:
		f = Pd2World.s16(hooks.fuse())
		flag = v
	if f == -2:
		return 0
	_pocket_take(w, u, p)
	for i in 15:
		var x := Pd2World.s8(b[4 * i])
		var y := Pd2World.s8(b[4 * i + 1])
		if x == -1 or x < 0 or x > 0x47 - (y & 1) or y < 0 or y > 0x47:
			b[4 * i] = w.ub(u, 9)
			b[4 * i + 1] = w.ub(u, 10)
			b[4 * i + 2] = 0xFF if f == -1 else (f + 1) & 0xFF
			b[4 * i + 3] = flag & 0xFF
			break
	w.bombs = b
	return 1


## TACTICS3 ovseg 7 0x1FF7 (u, arg): the machine status window (rules.status_window_pc98)
static func status_window_pc98(w: Pd2World, u: int, arg := 0, hooks: StatusHooks = null) -> void:
	if hooks == null:
		hooks = StatusHooks.new()
	while true:
		var k := Pd2World.s16(hooks.window(u, arg))
		if k == -2:
			return
		var rows: Array
		if k < 4:
			if (w.ub(u, 1) >> 6) & 3 == 2 and w.ub(u, 2) & 3 == 2:
				hooks.note_args(0x1B9, [])
				continue
			rows = Pockets.slot_menu(w, u, k, false)
		else:
			if Ai.manipulator_state(w, u) == 2:
				hooks.note_args(0x1B9, [])
				continue
			rows = Pockets.pocket_menu(w, u, k - 10)
		if w.fault != "" or rows.is_empty():
			if w.fault != "":
				return
			continue
		var i := Pd2World.s16(hooks.menu(rows))
		if i == -2:
			continue
		var act: int = rows[i][0]
		var ap: int = rows[i][1]
		if w.sb(u, 0xE) < ap:
			hooks.short_ap(ap)
			continue
		var paid := 0
		match act:
			0, 1:
				paid = magazine_pick_pc98(w, u, k, act, hooks)
			2:
				var o := hand_over_pc98(w, u, k, ap, hooks)
				if o != -1:
					Ai.spend_ap(w, u, ap)
					Ai.spend_ap(w, o, ap)
			3, 4:
				paid = drop_item_pc98(w, u, k, 0x1B6 if act == 3 else 0x1B7, hooks)
			5:
				pocket_use_pc98(w, u, k - 10, ap, hooks)
			6:
				if pocket_search_pc98(w, u, k - 10, hooks):
					Ai.spend_ap(w, u, ap)
					_pocket_take(w, u, k - 10)
			7:
				paid = lay_explosive_pc98(w, u, k - 10, ap, hooks)
		if paid:
			Ai.spend_ap(w, u, ap)


# --- the player's move command (unit_command_menu 0x4EE8D0, entries 0-2) ---------------

## Why u cannot move: 0x1DA (manipulators broken while carrying), 0x1DB (movement gear
## broken), or -1.
static func move_refusal(w: Pd2World, u: int) -> int:
	if Ai.manipulator_state(w, u) == 2 and w.ub(u, 0x34) != 0xFF:
		return 0x1DA
	if w.ub(u, 1) & 0x0C == 8 or w.ub(u, 1) & 0x30 == 0x20:
		return 0x1DB
	return -1


## 0x47D780: AP left, not destroyed, movement gear not broken.
static func can_move(w: Pd2World, u: int) -> bool:
	var g := w.ub(u, 1)
	return w.ub(u, 0xE) != 0 and w.ub(u, 0xD) != 0 and (g >> 2) & 3 != 2 and (g >> 4) & 3 != 2


## 0x47CED0(map, 1): the hexes that take a click: reachable, and (except for wheeled /
## tracked machines, category 2-5) not held by a unit of u's side.
## pc98 (TACTICS 7E4:1600(mm, 1)): the occupancy read on every hex of the box, off the map too.
static func move_destinations(w: Pd2World, u: int, mm: Move.MoveMap, pc98 := false) -> Array:
	var cat := w.machine(w.ub(u, 0xC), 0) & 15
	var kind := 2 if cat == 9 else (1 if cat >= 2 and cat <= 5 else 0)
	if w.ub(u, 0xC) == 12:
		kind = 2
	var side := w.is_enemy(u)
	var out := []
	for ly in mm.h:
		for lx in mm.w:
			if mm.cells[ly * mm.w + lx] == 0xFF:
				continue
			var x := mm.x0 + lx
			var y := mm.y0 + ly
			if kind != 1:
				var o := w.O[x + MAP * y] - 1 if pc98 or w.on_map(x, y) else -1
				if o != -1 and w.is_enemy(o) == side:
					continue
			out.append(Vector2i(x, y))
	return out


## What a click on (x, y) does: ["walk" | "melee" | "path" | "", the AP shown, the unit there].
static func move_click(w: Pd2World, u: int, x: int, y: int, mm: Move.MoveMap) -> Array:
	var up := w.pos(u)
	var cls := w.unit_class(u)
	var o := w.O[x + MAP * y] - 1
	var cost := mm.cell(x, y) & 0x7F
	var spotted := o != -1 and w.ub(o, 0) & 0x10
	if Pd2World.hexdist(x, y, up.x, up.y) == 1 and (absi(w.H[x + MAP * y] - w.H[up.x + MAP * up.y]) < 2 or cls >= 2):
		return ["walk" if not spotted or cls == 3 else "melee", cost, o]
	return ["" if spotted else "path", cost, o]


## One click of the move command on a hex of move_destinations: [kind, result]; result
## null when the prompt was declined or nothing happens. Melee results: 0 the defender
## is destroyed and u walks in, 1 u pays the hex's AP, 2 u destroyed, 3 both.
static func player_move(w: Pd2World, rng: Pd2Random, u: int, x: int, y: int, mode: int, mm: Move.MoveMap, hooks: AiHooks, easy := false, alert := 0) -> Array:
	var mc := move_click(w, u, x, y, mm)
	var kind: String = mc[0]
	var cost: int = mc[1]
	var o: int = mc[2]
	if kind == "walk":
		return [kind, ai_walk(w, rng, u, x, y, mode, mm, hooks, easy)]
	if kind == "":
		return [null, null]
	var args := [cost] if kind == "melee" else [cost, w.sb(u, 0xE), w.cover_at(w.unit_class(u), x, y)]
	if not hooks.confirm(0x1E4 if kind == "melee" else 0x1DC, args):
		return [kind, null]
	if kind == "path":
		return [kind, ai_path(w, rng, u, x, y, mode, mm, hooks, easy)]
	var res := Melee.melee(w, rng, u, o, alert, easy, hooks.use_weapon, hooks.melee_ui.bind(u, o))
	if w.fault != "":
		return [kind, null]
	if res == 0:
		hooks.destroy(o)
		ai_walk(w, rng, u, x, y, mode, mm, hooks, easy)
		hooks.melee_done()
	elif res == 1:
		Ai.spend_ap(w, u, cost)
	else:
		hooks.destroy(u)
		if res == 3:
			hooks.destroy(o)
		hooks.melee_done()
	return [kind, res]


# --- unit removal (destroy 0x480140; rules.destroy, emulated) ---------------------------

## 0x46ED80: empty a hex's occupancy (on the map, or on its edge rows / columns).
static func clear_hex(w: Pd2World, x: int, y: int) -> void:
	if (w.on_map(x, y) or x == 0 or x == 71 or y == 0 or y == 71 or (y & 1 and x == 70)) 			and x + MAP * y >= 0 and x + MAP * y < MAP * MAP:   # (row 72: the game writes past the layer)
		w.O[x + MAP * y] = 0


## 0x47FEE0: k leaves the map: its hex emptied, a carried unit put down there (not
## concealed), the status reset to its crew's (+2); then x = y = -1.
static func take_off_map(w: Pd2World, k: int) -> void:
	var p := w.pos(k)
	if w.on_map(p.x, p.y):
		clear_hex(w, p.x, p.y)
		var c := w.ub(k, 0x34)
		if c != 0xFF:
			w.setb(c, 9, w.ub(k, 9))
			w.setb(c, 10, w.ub(k, 10))
			w.setb(c, 0, w.ub(c, 0) & 0xDF)
			w.O[p.x + MAP * p.y] = (c + 1) & 0xFF
			w.setb(k, 0x34, 0xFF)
		var st := w.mem8(0x506734 + 16 * w.sb(k, 0xB) + 2)   # (a crew number below 0 reads the stock before the table)
		if st != w.ub(k, 0x36):
			w.setb(k, 0x36, st)
	w.setb(k, 9, 0xFF)
	w.setb(k, 10, 0xFF)


## crew c (signed, as the game indexes: outside 0-63 another table's byte) gets +5 = 0xFF
static func _crew_pool_add(w: Pd2World, c: int) -> void:
	if c < 0 or c * Pd2World.CREW >= w.crew.size():
		w.mem_write(0x506734 + Pd2World.CREW * c + 5, 0xFF)
	else:
		w.crew[c * Pd2World.CREW + 5] = 0xFF
	w.pool_set(w.crew_pool_n, c)
	w.crew_pool_n += 1


## 0x4549B0: take k out of player group g (rules.group_drop_player): 0 removed, 1 not listed.
static func group_drop_player(w: Pd2World, g: int, k: int) -> int:
	var G := g * 35
	var c := w.sb(k, 0xB)
	var camp := w.campaign != 0
	if camp and w.crew_pool_n > 0x40:
		w.crew_pool_n = 0
		for i in 64:
			var q := i * Pd2World.CREW
			if w.crew[q + 4] <= w.time_ad92 and w.crew[q + 2] <= 2 and w.crew[q + 5] == 0xFF and not (w.crew[q + 6] & 3):
				w.pool_set(w.crew_pool_n, i)
				w.crew_pool_n += 1
	var limit := 0x1C if camp else 0x1B
	var n := w.groups[G + 5]
	for i in n:
		var by_crew := c < limit
		if w.groups[G + 6 + i] != (c if by_crew else k):
			continue
		for j in range(i, n - 1):
			w.groups[G + 6 + j] = w.groups[G + 7 + j]
		n = (n - 1) & 0xFF
		w.groups[G + 5] = n
		if n < 16:
			for j in range(n, 16):
				w.groups[G + 6 + j] = 0xFF
		if camp and not by_crew and w.mode_663a:
			return 0
		_crew_pool_add(w, c)
		return 0
	return 1


## 0x441F40: take k out of computer group g (rules.group_drop).
static func group_drop(w: Pd2World, g: int, k: int) -> void:
	if w.pc98:      # TACTICS ovseg 18 0x598D: groups below 23 the player's
		group_drop_pc98(w, g, k)
		return
	if g < 20:
		group_drop_player(w, g, k)
		return
	var G := g * 35
	for i in 16:
		if w.groups[G + 6 + i] == k:
			take_off_map(w, k)
			w.groups[G + 6 + i] = 0xFF
			w.groups[G + 5] = (w.groups[G + 5] - 1) & 0xFF
			return


## 0x480140: k is destroyed (rules.destroy): flag bit 0, condition 0, off the map, a
## player unit's weapons and pockets cleared, and its group drops it.
static func destroy(w: Pd2World, k: int) -> void:
	if w.pc98:
		destroy_pc98(w, k)
		return
	w.setb(k, 0, w.ub(k, 0) | 1)
	w.setb(k, 0xD, 0)
	take_off_map(w, k)
	if w.ub(k, 0x36) == 0:
		for i in 6:
			w.setb(k, 0xF + 2 * i, 0xFF)
		for i in 12:
			w.setb(k, 0x1B + 2 * i, 0xFF)
	var st := w.sb(k, 0x36)
	for g in 64:
		var G := g * 35
		if w.groups[G + 5] and w.groups[G + 2] & 0x30:
			var listed := false
			for i in 16:
				if w.groups[G + 6 + i] == k:
					listed = true
					break
			if listed:
				if st <= 2:
					group_drop_player(w, g, k)
				else:
					group_drop(w, g, k)
				return


# --- PC-98's unit removal (TACTICS resident code; rules.destroy_pc98 and its helpers) ---

## res 7E4:2EE1: +0 bit 0, condition 0, off the map; a unit of status 0 loses its weapons
## and pockets; the first of the 64 groups with members and +2 bits 4-5 set that lists k
## drops it (the player's drop for a status below 3, read after the reset).
static func destroy_pc98(w: Pd2World, k: int) -> void:
	w.setb(k, 0, w.ub(k, 0) | 1)
	w.setb(k, 0xD, 0)
	take_off_map_pc98(w, k)
	if w.fault != "":
		return
	if w.ub(k, 0x36) == 0:
		for i in 6:
			w.setb(k, 0xF + 2 * i, 0xFF)
		for i in 12:
			w.setb(k, 0x1B + 2 * i, 0xFF)
	var side := 3 if w.sb(k, 0x36) >= 3 else 0
	for g in 64:
		var G := g * 35
		if not (w.groups[G + 5] and w.groups[G + 2] & 0x30):
			continue
		for i in 16:
			if w.groups[G + 6 + i] == k:
				if side == 0:
					group_drop_player_pc98(w, g, k)
				else:
					group_drop_pc98(w, g, k)
				return


## res 7E4:2E27: on the map, its hex emptied, a carried unit put down there, the status
## reset to its crew's +2; then x = y = 0xFF.
static func take_off_map_pc98(w: Pd2World, k: int) -> void:
	var p := w.pos(k)
	if w.on_map(p.x, p.y):
		w.O[p.x + MAP * p.y] = 0
		var c := w.ub(k, 0x34)
		if c != 0xFF:
			w.setb(c, 9, w.ub(k, 9))
			w.setb(c, 10, w.ub(k, 10))
			w.setb(c, 0, w.ub(c, 0) & 0xDF)
			w.O[W.s8(w.ub(c, 9)) + MAP * W.s8(w.ub(c, 10))] = (c + 1) & 0xFF
			w.setb(k, 0x34, 0xFF)
		var cn := w.sb(k, 0xB)
		if cn < 0 or cn >= 64:
			w.fault = "take_off_map_pc98: crew outside the table"
			return
		if w.crew[cn * W.CREW + 2] != w.ub(k, 0x36):
			w.setb(k, 0x36, w.crew[cn * W.CREW + 2])
	w.setb(k, 9, 0xFF)
	w.setb(k, 10, 0xFF)


## ovseg 18 0x598D: groups below 23 the player's drop; others: k's slot emptied, the count
## falls, k leaves the map.
static func group_drop_pc98(w: Pd2World, g: int, k: int) -> void:
	if g < 23:
		group_drop_player_pc98(w, g, k)
		return
	var G := g * 35
	for i in 16:
		if w.groups[G + 6 + i] == k:
			take_off_map_pc98(w, k)
			w.groups[G + 6 + i] = 0xFF
			w.groups[G + 5] = (w.groups[G + 5] - 1) & 0xFF
			return


## res 712:2B6: the unit leaves group g and its crew goes back to the free list (block +5,
## +7); a list longer than 64 is rebuilt first. The slot is found by the unit number for
## crews above 27, by the crew number for the others; crews above 27 are given back only
## with DS:0x1C0 (w.mode_663a) 0. 0 when a slot was found, else 1.
static func group_drop_player_pc98(w: Pd2World, g: int, u: int) -> int:
	if W.s16(w.ds16(0x50AD05)) < 0:
		w.fault = "group_drop_player_pc98: a negative count of free crews (never in play)"
		return 1
	if w.ds16(0x50AD05) > 0x40:
		var n := 0
		for c in 64:
			var b := c * W.CREW
			if w.crew[b + 4] <= w.ds16(0x50AD92) and w.crew[b + 2] <= 2 and w.crew[b + 5] == 0xFF and not (w.crew[b + 6] & 3):
				w.ds[7 + n] = c
				n += 1
		w.set_ds16(0x50AD05, n)
	var cn := Flight.s8(Flight.ub(w, u, 0xB))     # (a unit past the table reads 0, as rules' _unit_byte)
	var G := g * 35
	var cnt := w.groups[G + 5]
	if cnt > 29:
		w.fault = "group_drop_player_pc98: members past the group record"
		return 1
	for i in cnt:
		if w.groups[G + 6 + i] != (u if cn > 0x1B else cn):
			continue
		for d in range(i, cnt - 1):
			w.groups[G + 6 + d] = w.groups[G + 7 + d]
		cnt = (cnt - 1) & 0xFF
		w.groups[G + 5] = cnt
		for d in range(cnt, 16):
			w.groups[G + 6 + d] = 0xFF
		if cn <= 0x1B or w.mode_663a == 0:
			if cn < 0 or cn >= 64:
				w.fault = "group_drop_player_pc98: crew outside the table"
				return 0
			w.crew[cn * W.CREW + 5] = 0xFF
			var n2 := w.ds16(0x50AD05)
			w.ds[7 + n2] = cn & 0xFF
			w.set_ds16(0x50AD05, n2 + 1)
		return 0
	return 1

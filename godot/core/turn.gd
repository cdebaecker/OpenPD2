class_name Turn
extends RefCounted
## Turn flow: end-of-phase upkeep and the AP refill (rules.py "turn flow").

const W := preload("res://core/world.gd")
const PHASE_PLAYER := 0
const PHASE_ENEMY := 3
const SUPPLY_TILE := 0xFE
const OPTION_TRAINING := 0x20
const OPTION_EASY := 0x02
const TRAINING_ACES := {0: [0, 4, 6, 7], 1: [4, 6, 7]}


## 0x483250, run when a phase ends. Experience goes to w.events as ["grow", unit, ability, n].
## PC-98 (w.pc98; TACTICS ovseg 2 0xACC, the campaign-0 version): the max AP as a byte.
static func turn_upkeep(w: Pd2World, rng: Pd2Random, phase: int, options := 0, selected := 0) -> void:
	var camp := 1 if w.campaign else 0
	var n := w.n_units if camp else mini(64, w.n_units)
	for u in n:
		var m := Move.max_ap(w, u) & 0xFF if w.pc98 else Move.max_ap(w, u)
		if not w.active(u):
			continue
		if m >> 4 >= w.sb(u, 0xE):
			w.events.append(["grow", u, "AP", 2])
		if camp:
			w.setb(u, 0xE, m)
		var p := w.pos(u)
		if w.layer(w.T, p.x, p.y) != SUPPLY_TILE:
			continue
		if camp:
			if phase == PHASE_ENEMY:
				continue
			if w.ub(u, 0xD) < 100:
				w.setb(u, 0xD, w.ub(u, 0xD) + 1)
		elif w.ub(u, 0xD) < 100:
			w.setb(u, 0xD, mini(100, rng.r16(5) + 1 + w.ub(u, 0xD)))
		# (the panel's unit DS:0x50DE02; at -1 the game reads units[-1]'s crew, outside the
		# table: taken as no pilot, RULES.md 5.23)
		var leader := w.ucrew(selected, 0) if selected >= 0 else 0xFF
		if (not camp and phase == PHASE_ENEMY) or not (options & OPTION_TRAINING):
			continue
		if W.s8(leader) in TRAINING_ACES[camp]:
			for ab in ["AP", "ATTACK", "AA", "CC", "DEF"]:
				w.events.append(["grow", u, ab, 5])


## 0x483090: the side whose phase begins gets its AP refilled to the maximum.
static func refill_ap(w: Pd2World, phase: int, pc98 := false) -> void:
	for u in (mini(254, w.n_units) if pc98 else w.n_units):
		if (3 if w.is_enemy(u) else 0) == phase:
			w.setb(u, 0xE, Move.max_ap(w, u) & 0xFF)


# --- mission_loop's passes (0x436690; rules.py, emulated) --------------------------------

## 0x483490(0): with the campaign flag, F-layer bit 5 cleared on the map; then every active
## unit of the side whose phase it is searches with its movement mode (search_command
## 0x47F500 without its prompt = step_search); then the sensor list (DS:0x50AC58, Item.sensors_scan).
static func recon_pass(w: Pd2World, phase: int, pc98 := false) -> Array:
	if w.campaign:
		for y in W.MAP:
			for x in W.MAP:
				if w.on_map(x, y):
					w.F[x + W.MAP * y] &= 0xDF
	var out := []
	for u in (mini(254, w.n_units) if pc98 else w.n_units):
		if (3 if w.is_enemy(u) else 0) == phase and w.active(u):
			out.append_array(Action.step_search(w, u, (w.ub(u, 4) >> 4) & 3))
	Item.sensors_scan(w)                 # the sensor list (0x50AC58), as the game ends 0x483490
	return out


## 0x437370(side): the whole map in side's view (option DS:0x551D29 bit 7).
static func view_all(w: Pd2World, side: int) -> void:
	for y in range(1, 71):
		for x in range(1, 71 - (y & 1)):
			Ai.set_view(w, x, y, side)


## 0x46F590(0): every strike mark (F-layer bit 4) cleared.
static func clear_strikes(w: Pd2World) -> void:
	for y in W.MAP:
		for x in W.MAP:
			if w.on_map(x, y):
				w.F[x + W.MAP * y] &= 0xEF


## 0x483B50: smoke (F-layer bit 0) clears with random(100) < 25 on each hex that has it.
static func smoke_clears(w: Pd2World, rng: Pd2Random) -> void:
	for y in W.MAP:
		for x in W.MAP:
			if w.F[x + W.MAP * y] & 1 and (rng.roll(100) & 0xFFFF) < 25 and w.on_map(x, y):
				w.F[x + W.MAP * y] &= 0xFE


## 0x480BF0, before the computer's turn: AI memory entry k cleared unless unit k is an
## active player-side unit whose remembered hex is on the map and out of the enemy's view.
static func memory_forget(w: Pd2World) -> void:
	for k in 40:
		var m := Ai.mem(w, k)
		if not (w.active(k) and not w.is_enemy(k) and w.on_map(m.x, m.y) and not Ai.in_view(w, m.x, m.y, 3)):
			w.memory[3 * k] = 0xFF
			w.memory[3 * k + 1] = 0xFF
			w.memory[3 * k + 2] = 0xFF


## 0x480C60, at the start of the player's turn: an active, spotted player-side unit in
## the enemy's view is remembered at its hex.
static func memory_record(w: Pd2World) -> void:
	for k in 40:
		var p := w.pos(k)
		if w.active(k) and not w.is_enemy(k) and Ai.in_view(w, p.x, p.y, 3) and w.ub(k, 0) & 0x10:
			w.memory[3 * k] = w.ub(k, 9)
			w.memory[3 * k + 1] = w.ub(k, 10)


## 0x4E0BF0(side), after each side's turn: support groups (state +0x21 3, 4 or 5, +0x16
## set) take a new +2 state from their first member that changes it (rules.support_fire).
static func support_fire(w: Pd2World, side: int) -> void:
	for g in 64:
		var G := 35 * g
		if not (w.groups[G + 5] and (w.groups[G + 0x21] & 0xF0) in [0x30, 0x40, 0x50] and w.groups[G + 0x16] != 0xFF):
			continue
		for i in 16:
			var k := w.groups[G + 6 + i]
			if k == 0xFF or w.ub(k, 0) & 1:
				continue
			var st := w.sb(k, 0x36)
			if st >= side and st <= side + 2:
				if w.ub(k, 6) == 1:
					w.groups[G + 2] = (w.groups[G + 2] & 0xF) | 0xA0
					break
			elif w.groups[G + 0x21] & 0xF0 == 0x50 and w.groups[G + 2] & 0x30 == 0x20 and w.groups[G + 2] & 0xC0 == 0x40:
				w.groups[G + 2] = (w.groups[G + 2] & 0xF) | 0x20
				break


## 0x47D5C0(side): side's view marks cleared on the map (bit 3 player, bit 2 computer).
static func clear_view(w: Pd2World, side: int) -> void:
	var bit := 0x08 if side < 3 else 0x04
	for y in W.MAP:
		for x in W.MAP:
			if w.on_map(x, y):
				w.F[x + W.MAP * y] &= ~bit & 0xFF


## 0x437440: spotted flags cleared; with option bit 7, computer units are set spotted.
static func clear_spotted_all(w: Pd2World, options := 0, pc98 := false) -> void:
	for u in (mini(254, w.n_units) if pc98 else w.n_units):
		if options & 0x80 and w.is_enemy(u):
			w.setb(u, 0, w.ub(u, 0) | 0x10)
		else:
			w.setb(u, 0, w.ub(u, 0) & 0xEF)


## 0x4361A0: reacted flags (+0 bit 6) cleared.
static func clear_reacted_all(w: Pd2World, pc98 := false) -> void:
	for u in (mini(254, w.n_units) if pc98 else w.n_units):
		w.setb(u, 0, w.ub(u, 0) & 0xBF)


# --- timed explosives (0x480280, the turn start) --------------------------------------

## What the timed explosives leave to the game (rules.BombHooks).
class BombHooks extends RefCounted:
	## A bomb's explosion window opens (0x40F730): true if the animations were turned off.
	func start() -> bool:
		return false

	## One hex's explosion is animated (0x417410): true if the player skipped it.
	func explosion(x: int, y: int) -> bool:
		return false

	## A mine's explosion (0x473330).
	func mine_blast(x: int, y: int) -> void:
		pass

	## The mission's bomb hook (table 0x51F158) for entry i: 0 or an abort code.
	func bomb_hook(i: int) -> int:
		return 0

	## A destroyed unit's animation (0x4103A0 -> 0x420CD0) frame i: true when skipped.
	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		return false


## The end of the explosion animation 0x417410 (unless option bit 0x10): a unit at
## condition 0 on the hex has the hex emptied.
static func explosion_clear(w: Pd2World, x: int, y: int, options := 0) -> void:
	if options & 0x10:
		return
	var o := w.O[x + 72 * y] - 1
	if o != -1 and w.ub(o, 0xD) == 0:
		Action.clear_hex(w, x, y)


## 0x4103A0 -> 0x420CD0 at (x, y) (Action.anim_kill): with a unit there, its frames, then its
## hex emptied (skipped or not).
static func _kill_anim(w: Pd2World, hooks: BombHooks, x: int, y: int) -> void:
	var o := w.O[x + 72 * y] - 1 if x >= 0 and x < 72 and y >= 0 and y < 72 else -1
	if o == -1:
		return
	for i in 8:
		if hooks.anim_frame(0x420CD0, x, y, i, 0, 0):
			break
	var p := w.pos(o)
	Action.anim_clear_hex(w, p.x, p.y)


## 0x480280: the 15 timed explosives count down; one at 0 goes off over its hex and the
## six around it (rules.timed_explosives). options: DS:0x551D29.
static func timed_explosives(w: Pd2World, rng: Pd2Random, hooks: BombHooks = null, options := 0) -> int:
	Flight.refresh_panels(w)          # (0x40F590's first call: ui_refresh_panels)
	if hooks == null:
		hooks = BombHooks.new()
	var easy := options & 2 != 0
	var anims := options & 0x10 == 0     # 0x4103A0 for a unit the blast destroys (rules.timed_explosives)
	var skip := false
	var b := w.bombs
	for i in 15:
		var x := W.s8(b[4 * i])
		var y := W.s8(b[4 * i + 1])
		if x == -1 or not w.on_map(x, y) or W.s8(b[4 * i + 2]) < 1:
			if x == 0 or x > 0x47:
				b[4 * i] = 0xFF
		else:
			b[4 * i + 2] = (b[4 * i + 2] - 1) & 0xFF
		if not (w.on_map(x, y) and b[4 * i + 2] == 0):
			continue
		if not skip:
			skip = hooks.start()
		var tgt := Vector2i(x, y)
		var hx := x
		var hy := y
		for j in 7:
			if w.on_map(hx, hy):
				if not skip:
					skip = hooks.explosion(hx, hy)
					explosion_clear(w, hx, hy, options)
				var o := w.O[hx + 72 * hy] - 1
				if o != -1:
					var dmg := Fire.fire_damage(w, rng, -1, 12, o, 4, easy)
					if anims and w.ub(o, 0xD) - dmg < 1:
						tgt = Vector2i(hx, hy)
						_kill_anim(w, hooks, hx, hy)
					if dmg and Fire.apply_hit(w, rng, o, dmg, -1, 12, easy) == "destroyed":
						Action.destroy(w, o)
				if not w.campaign and Action.mine_at(w, hx, hy):
					if not skip:
						hooks.mine_blast(hx, hy)
						if w.on_map(hx, hy):
							Flight.refresh_panels(w)      # (0x473330 -> 0x40F590's first call: ui_refresh_panels)
						explosion_clear(w, hx, hy, options)
					w.F[hx + 72 * hy] &= 0x3F
					if o != -1 and w.active(o) and w.unit_class(o) < 2:
						var dmg2 := Fire.fire_damage(w, rng, -1, 12, o, 4, easy)
						if anims and w.ub(o, 0xD) - dmg2 < 1:
							_kill_anim(w, hooks, tgt.x, tgt.y)    # (the record's last target)
						if Fire.apply_hit(w, rng, o, dmg2, -1, 12, easy) == "destroyed":
							Action.destroy(w, o)
			if j < 6:
				var d: Vector2i = Move.NEIGHBOURS[y & 1][j]
				hx = x + d.x
				hy = y + d.y
		if b[4 * i + 3] != 0xFF:
			var res := hooks.bomb_hook(i)
			if res in [0x10000, 0x20000, 0x40000]:
				w.bombs = b
				return res
		b[4 * i] = 0xFF
	w.bombs = b
	return 0


# --- TACTICSn's battle (TACTICS3 1476:0; rules.py battle_start_pc98, emulated) -----------
## TACTICSn's main runs the battle 1476:0, Plus Dash's mission_loop in TACTICS's order. The
## steps between the map load and the turn loop's first player's phase; the big passes (the
## mission's hooks, the airdrop, the strikes, the reinforcements, the sensors, the timed
## explosives) and the windows go through StartHooks.

const TACTICS_DEBUG_MASK := 0xE111
const TACTICS_START_STACK := 0xFD   # p3m1's turn: its stale [bp - 0x12] at the start's call (start_units' last unit)


## 1476:0's debug word DS:0x9ABF: tac_sys.bin's first word & 0xE111 (-1: no file), | 8 with
## the half-width kana file, | 0x800 with DS:0x8829's (rules.tactics_debug_pc98).
static func tactics_debug(tac_sys := -1, kana := false, mark := false) -> int:
	var v := tac_sys & TACTICS_DEBUG_MASK if tac_sys >= 0 else 0
	if kana:
		v |= 8
	if mark:
		v |= 0x800
	return v


## TACTICS ovseg 2 0x134: the terrain from S (0x3D0 B), the tiles from M, the heights from H,
## the occupancy zeroed, the flags a new heap block with every bit but bit 5 cleared (heap:
## its bytes; empty: zeros, the engine's choice; rules.tactics_map_load_pc98).
static func map_load_pc98(w: Pd2World, S: PackedByteArray, M: PackedByteArray, H: PackedByteArray,
		heap := PackedByteArray()) -> int:
	var t := S.slice(0, 0x3D0)
	if t.size() < 0x3D0:
		t.append_array(w.terrain.slice(t.size(), 0x3D0))
		t.resize(0x3D0)
	w.terrain = t
	w.T = M.slice(0, W.MAP * W.MAP)
	w.H = H.slice(0, W.MAP * W.MAP)
	w.O = PackedByteArray()
	w.O.resize(W.MAP * W.MAP)
	w.F = PackedByteArray()
	w.F.resize(W.MAP * W.MAP)
	for i in mini(heap.size(), W.MAP * W.MAP):
		w.F[i] = heap[i] & 0x20
	return 1


## What the start leaves to other models and the windows (rules.BattleStartHooks)
class StartHooks:
	func turn(_stage: int) -> int:
		return 0

	func flight_close() -> void:
		pass

	func redo() -> int:
		return 0

	func mission_window() -> void:
		pass

	func turn_window() -> void:
		pass

	func airdrop() -> void:
		pass

	func strikes(_side: int) -> void:
		pass

	func reinforcements() -> void:
		pass

	func sensors() -> void:
		pass

	func bombs() -> void:
		pass


## TACTICS 1476:0 for a new battle, from after the map load to the turn loop: start_units,
## the turn hook's stage 2, the flight window closed (DS:0x8FEE = 1); the end code DS:0x48F3
## (block +0xF2) ends it (returned); else the occupancy rebuilt, the redo hook, the mission
## window, the player's upkeep and AP, the turn start. -1 to go on to the turn loop.
static func battle_start_pc98(w: Pd2World, rng: Pd2Random, hooks: StartHooks, debug := 0,
		flight_open := 0, selected := 0) -> int:
	Mission.start_units(w)
	hooks.turn(2)
	if flight_open == 1:
		hooks.flight_close()
	if w.ds[0xF2]:
		return w.ds[0xF2]
	Mission.rebuild_occupancy(w)
	hooks.redo()
	hooks.mission_window()
	turn_upkeep(w, rng, PHASE_PLAYER, debug, selected)
	refill_ap(w, PHASE_PLAYER, true)
	turn_start_pc98(w, rng, hooks, debug)
	return -1


## TACTICS 1476:172 .. 0x22F, every turn's start (rules.turn_start_pc98): the EMP countdown
## (PC-98 only), smoke, spotted flags, side 3's view and recon (the turn window), the AI's
## record of spotted DoLLS; the player's view (debug bit 7: all) and recon, the airdrop, side
## 0's strikes and the marks again, the reinforcements, sensors, timed explosives, reacted flags.
static func turn_start_pc98(w: Pd2World, rng: Pd2Random, hooks: StartHooks, debug := 0) -> void:
	Fire.emp_countdown(w, range(mini(254, w.n_units)))
	smoke_clears(w, rng)
	clear_spotted_all(w, debug, true)
	clear_view(w, 3)
	recon_pass(w, PHASE_ENEMY, true)
	hooks.turn_window()
	memory_record(w)
	if debug & 0x80:
		view_all(w, 0)
	else:
		clear_view(w, 0)
	recon_pass(w, PHASE_PLAYER, true)
	hooks.airdrop()
	hooks.strikes(0)
	AiTurn.refresh_strikes(w, 0)
	hooks.reinforcements()
	hooks.sensors()
	hooks.bombs()
	clear_reacted_all(w, true)

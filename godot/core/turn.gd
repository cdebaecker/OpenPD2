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
			if not w.pc98:                  # PC-98 (7E4:3775) keeps the third byte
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
## PC-98 (TACTICS ovseg 22 0x1666): every group with +0x16 set, whatever +5 and +0x21.
static func support_fire(w: Pd2World, side: int) -> void:
	for g in 64:
		var G := 35 * g
		if w.groups[G + 0x16] == 0xFF or not w.pc98 and not (w.groups[G + 5] and (w.groups[G + 0x21] & 0xF0) in [0x30, 0x40, 0x50]):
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
const TACTICS_TURN_STACK := {2: TACTICS_START_STACK, 1: 0x94A, 0: 0xE800}   # each stage's call (the loop's: leftovers, read in the emulator)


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


## What the turn loop (1476:233) leaves to other models and the windows
## (rules.BattleLoopHooks): the date window, redraw, the two button words (11E3:1AF), the
## beeps, the player's turn (ovseg 1 0x913: its code; it may change st "flight" / "selected"),
## the over hook, support fire (ovseg 22 0x1666), the autosave (F4E:36B) and the state file
## (ovseg 2 0x14F7),
## the AI turn (ovseg 11 0x6115), the unit panel's deselect, the end's display.
class LoopHooks extends StartHooks:
	func date_window() -> void:
		pass

	func redraw() -> void:
		pass

	func buttons() -> bool:
		return false

	func beep(_n: int) -> void:
		pass

	func player_turn(_st: Dictionary) -> int:
		return 0xC0

	func over() -> void:
		pass

	func support(_side: int) -> void:
		pass

	## F4E:36B on the name: the image written as a save
	func autosave(_name: PackedByteArray) -> void:
		pass

	## ovseg 2 0x14F7(slot, mode), the battle's state file (Brief3.battle_state_pc98)
	func state(_slot: int, _mode: int) -> int:
		return 1

	func ai_turn() -> void:
		pass

	func deselect() -> void:
		pass

	func finish() -> void:
		pass


## What TACTICS' player turn (ovseg 1 0x913) leaves to the screen (rules.PlayerTurnHooks):
## input() res 7E4:4D8: [code, x, y] (the hex for code 9); pick() ovseg 10 0x0: a unit or -1;
## command(u, mode) ovseg 1 0x38B, the unit's command session; unit_list(units, rows) ovseg 1
## 0x0's window (5AC:A61 at (0x30, 0x14), 0x36 columns; rows unit_list_rows_pc98's WMES
## 0x1BC arguments): the line picked or -2; center(x, y) res CAE:A4A; view(x, y) res
## CAE:678; confirm(mes, default) 5AC:492: 1 for yes; briefing() MES 0x1A2 in ovseg 18
## 0xDFC's window; system_menu() ovseg 2 0x165E; info(u) ovseg 10 0x957 (MES 0x1E2);
## ov7_2235() the search / conceal all (Action.all_command_pc98), ov7_1ff7(u, mode) the
## status window; ov6_1544() the 武装 menu (arms_menu_pc98); ov18_186() not read yet; idle()
## res 5AC:7D9.
class PlayerTurnHooks:
	func input() -> Array:
		return [0x13, 0, 0]

	func pick() -> int:
		return -1

	func command(_u: int, _mode: int) -> void:
		pass

	func unit_list(_units: Array, _rows: Array) -> int:
		return -2

	func center(_x: int, _y: int) -> void:
		pass

	func view(_x: int, _y: int) -> void:
		pass

	func confirm(_mes: int, _default: int) -> int:
		return 1

	func briefing() -> void:
		pass

	func system_menu() -> int:
		return 0

	func info(_u: int) -> void:
		pass

	func ov6_1544() -> void:
		pass

	func ov7_2235() -> void:
		pass

	func ov7_1ff7(_u: int, _mode: int) -> void:
		pass

	func ov18_186() -> void:
		pass

	func idle() -> void:
		pass


## The confirmed commands: code -> [WMES message, the box's default, the code on yes]
## (withdraw, quit the game, end the turn; ovseg 1 0x9F4 / 0xA25 / 0xA5E)
const PLAYER_TURN_CONFIRM_PC98 := {0x10: [0x1DE, 0, 0x82], 0x11: [0x1DF, 0, 0x81], 0x13: [0x1E0, 1, 0]}


## TACTICS ovseg 1 0x0 (rules.unit_list_pc98): units 0-39 in play of side 0, sorted by AP
## (+0xE signed, highest first, by swaps), one line each; none: view(0, 0) and -1. Returns
## the unit picked, -1 on a right click; a line past the list's end reads the heap: fault.
## TACTICS3 res CAE:4 (rules.unit_sprite_pc98): the map sprite's [file, entry, frame]: the
## set machine +0x1A ("m" below 8, "t" s - 8 below 0x19, "h" s - 0x19), the frame
## (+4 >> 6) & 7 (frames 6 and 7 read past the set's six: undefined). [] for a unit without
## a machine (machine -1's record: not modelled).
static func unit_sprite_pc98(w: Pd2World, u: int) -> Array:
	var m := w.sb(u, 0xC)
	if m < 0:
		return []
	var s := w.machine(m, 0x1A)
	var f := (w.ub(u, 4) | w.ub(u, 5) << 8) >> 6 & 7
	if s < 8:
		return ["m", s, f]
	return ["t", s - 8, f] if s < 0x19 else ["h", s - 0x19, f]


## TACTICS3 res CAE:33A (rules.unit_cell_pc98): the unit in its map cell: [] for a computer's
## unit (+0x36 >= 3, signed) not spotted (+0 bit 4) unless debug 0x40; else ["sprite"] (at
## (8, 4)), the damage [0x281, 100 - condition, colour 7 / 0xF / 4], and for the player's
## side the AP [0x8C1, AP, Fire.ap_colour] and the marks [0x8C4, 4, 2 concealed | 1
## carrying] when any (the offsets: (8, 8), (8, 28), (32, 28) in the cell). Debug bit 1's
## KUNIT faces need EMS: not drawn (the port has none).
static func unit_cell_pc98(w: Pd2World, u: int, debug: int) -> Array:
	var side := w.sb(u, 0x36)
	if not (debug & 0x40) and not (w.ub(u, 0) & 0x10) and side >= 3:
		return []
	var lost := 100 - w.ub(u, 0xD)
	var out := [["sprite"], [0x281, lost, 7 if lost < 50 else (0xF if lost < 75 else 4)]]
	if side >= 3:
		return out
	out.append([0x8C1, w.sb(u, 0xE), Fire.ap_colour(w, u, debug)])
	var marks := (2 if w.ub(u, 0) & 0x20 else 0) | (1 if w.ub(u, 0x34) != 0xFF else 0)
	if marks:
		out.append([0x8C4, 4, marks])
	return out


## TACTICS ovseg 1 0x0's lines (rules.unit_list_rows_pc98): per unit WMES 0x1BC's arguments
## for 3E0:3 (Brief3.fmt_1161): 0x70, ["code", m] (the name table's 320 + m: machine +0xC,
## signed), ["given", c] (DS:0x5756's entry: the crew's +0, signed, crew -1 the stock's
## last 16 B: given names 0-37, family names 38-75, then the name table), CAE:2D9's colour
## << 4 | 0xF (100 - condition: below 50 7, below 75 0xF, else 4), 100 - condition, 0x7F,
## the AP, then 0x7F / ["state", 0] Cover (+0 bit 5), 0x4F / ["state", 1] Stack (+1 bits
## 2-3 or 4-5 = 2, else 0x7F), 0x7F / ["state", 2] Carry (+0x34 not 0xFF); ["state", 3]
## " --- " in their place.
static func unit_list_rows_pc98(w: Pd2World, units: Array) -> Array:
	var rows := []
	for u in units:
		var dmg := 100 - w.ub(u, 0xD)
		var col := 7 if dmg < 0x32 else (0xF if dmg < 0x4B else 4)
		var p1 := w.ub(u, 1)
		var stack := (p1 >> 2 & 3) == 2 or (p1 >> 4 & 3) == 2
		rows.append([0x70, ["code", w.sb(u, 0xC)], ["given", Pd2World.s8(w.ucrew(u, 0))], col << 4 | 0xF, dmg,
				0x7F, w.sb(u, 0xE), 0x7F, ["state", 0 if w.ub(u, 0) & 0x20 else 3],
				0x4F if stack else 0x7F, ["state", 1 if stack else 3],
				0x7F, ["state", 2 if w.ub(u, 0x34) != 0xFF else 3]])
	return rows


static func unit_list_pc98(w: Pd2World, hooks: PlayerTurnHooks) -> int:
	var units := []
	for k in 40:
		if AdvScripts.in_play(w, k) and w.sb(k, 0x36) == 0:
			units.append(k)
	if units.is_empty():
		hooks.view(0, 0)
		return -1
	var n := units.size()
	for i in n:
		for j in range(i, n):
			if w.sb(units[i], 0xE) < w.sb(units[j], 0xE):
				var t: int = units[i]
				units[i] = units[j]
				units[j] = t
	var r := hooks.unit_list(units.duplicate(), unit_list_rows_pc98(w, units))
	if r == -2 or r == n:
		return -1
	if r < 0 or r > n:
		w.fault = "the unit list read past its entries"
		return -1
	return units[r]


## TACTICS ovseg 1 0x344 (rules.unit_cycle_pc98): the unit list until a cancel; each unit
## picked is centred and gets its command session; the end code (block +0xF2) stops it.
static func unit_cycle_pc98(w: Pd2World, hooks: PlayerTurnHooks) -> void:
	while true:
		var u := unit_list_pc98(w, hooks)
		if w.fault != "":
			return
		if u == -1:
			return
		hooks.center(w.sb(u, 9), w.sb(u, 10))
		hooks.command(u, 0)
		if w.ds8(0x50ADF2):
			return


## TACTICS ovseg 1 0x913 (rules.player_turn_pc98): the player's turn, commands until one ends
## it: -2 pick (in play, side 0: the command session), 9 the unit on the hex (side 0, no
## in-play test), 0xD the unit list, 0xE ovseg 6 0x1544 (these four: 0 once the end code is
## set), 0xF ovseg 18 0x186, 0x10 / 0x11 / 0x13 confirmed (0x82 withdraw, 0x81 quit, 0 the
## turn's end), 0x12 ovseg 7 0x2235, 0x14 the briefing, 0x15 the system menu (its code when
## not 0), 0x1D pick in play: own ovseg 7 0x1FF7 and view(0, 0), else the info window, 0x1E
## pick in play: own the info window. Others do nothing. Returns the turn's code.
static func player_turn_pc98(w: Pd2World, hooks: PlayerTurnHooks) -> int:
	while true:
		var inp: Array = hooks.input()
		var code := W.s16(int(inp[0]))
		var x: int = int(inp[1])
		var y: int = int(inp[2])
		match code:
			-2:
				var u := hooks.pick()
				if u != -1 and AdvScripts.in_play(w, u) and w.sb(u, 0x36) == 0:
					hooks.command(u, 0)
				if w.ds8(0x50ADF2):
					return 0
			9:
				var u := int(w.O[(x + 72 * y) & 0xFFFF]) - 1
				if u != -1 and w.sb(u, 0x36) == 0:
					hooks.command(u, 0)
				if w.ds8(0x50ADF2):
					return 0
			0xD:
				unit_cycle_pc98(w, hooks)
				if w.fault != "":
					return 0
				if w.ds8(0x50ADF2):
					return 0
			0xE:
				hooks.ov6_1544()
				if w.ds8(0x50ADF2):
					return 0
			0xF:
				hooks.ov18_186()
			0x10, 0x11, 0x13:
				var c: Array = PLAYER_TURN_CONFIRM_PC98[code]
				if hooks.confirm(c[0], c[1]) == 1:
					return c[2]
			0x12:
				hooks.ov7_2235()
			0x14:
				hooks.briefing()
			0x15:
				var r := W.s16(hooks.system_menu())
				if r:
					return r
			0x1D, 0x1E:
				var u := hooks.pick()
				if u != -1 and AdvScripts.in_play(w, u):
					var own := w.sb(u, 0x36) == 0
					if code == 0x1D and own:
						hooks.ov7_1ff7(u, 0)
						hooks.view(0, 0)
					elif code == 0x1D or own:
						hooks.info(u)
		hooks.idle()
	return 0


## TACTICS3's 武装 menu (ovseg 6 0x1544, rules.ArmsHooks): mouse() res 11E3:1AF's [x, y];
## menu(x, y) the three-row window (DS:0x8B5A) at (x, y): its pick (-2 closes); rows(kind,
## rows) a list's window, rows [[id, count]]: its pick (below 0 closes); who(kind, id, units)
## the holders' window: its pick (below 0: the list again); center(x, y) res CAE:A4A;
## command(u) the command session (ovseg 1 0x38B(u, 0)).
class ArmsHooks:
	func mouse() -> Array:
		return [0, 0]

	func menu(_x: int, _y: int) -> int:
		return -2

	func rows(_kind: int, _rows: Array) -> int:
		return -2

	func who(_kind: int, _id: int, _units: Array) -> int:
		return -1

	func center(_x: int, _y: int) -> void:
		pass

	func command(_u: int) -> void:
		pass


const ARMS_SIZE_PC98 := [0x20, 0x60, 0x60]


## rules.InputHooks: the battle screen input's display (TACTICS3 res 7E4:4D8)
class InputHooks:
	func window(_n: int) -> Array:
		return [-1, 0, 0]

	func mouse() -> Array:
		return [0, 0]

	func hex(_px: int, _py: int) -> Array:
		return [0, 0]

	func hover(_x: int, _y: int, _u: int) -> void:
		pass

	func idle() -> void:
		pass

	func help() -> void:
		pass

	func minimap_open() -> void:
		pass

	func minimap(_x: int, _y: int) -> void:
		pass

	func weapons(_u: int) -> void:
		pass

	func view(_x: int, _y: int) -> void:
		pass

	func marks() -> void:
		pass

	func radar_close() -> void:
		pass

	func panel_text(_u: int, _box: int) -> void:
		pass

	func panel_draw(_which: int, _face: int, _state: int) -> void:
		pass

	func panel_face(_u: int, _face: int) -> void:
		pass

	func panel_clear() -> void:
		pass


const INPUT_PIC_BOX := [0x1B8, 0x30, 0x207, 0x8F]
const PANEL_SLOT_SET := 1


## rules.input_state_pc98: the screen state's defaults in st
static func input_state_pc98(st: Dictionary) -> Dictionary:
	if not st.has("selected"):
		st["selected"] = -1
	if not st.has("panel"):
		st["panel"] = [0xFF, -1, -1, 0]
	if not st.has("view"):
		st["view"] = [1, 1]
	if not st.has("minimap"):
		st["minimap"] = 0
	if not st.has("debug"):
		st["debug"] = 0
	return st


## rules.panel_clear_pc98: ovseg 10 0x64A(u, -1)
static func panel_clear_pc98(st: Dictionary, hooks) -> void:
	var p: Array = st["panel"]
	p[0] = 0xFF
	p[1] = -1
	p[2] = -1
	st["selected"] = -1
	hooks.panel_clear()


## rules.panel_pc98: ovseg 10 0x64A(u, 0); slot: the unset local [bp-8]'s leftover
static func panel_pc98(w: Pd2World, st: Dictionary, hooks, u: int, slot: int) -> void:
	if u < 0 or u >= 0xFE:
		return
	var status := w.sb(u, 0x36)
	var c := w.sb(u, 0xB)
	var state := 0x24
	if status < 3:
		if c < 0:
			state = 1
		elif c >= 64:
			w.fault = "PC-98: a crew outside the crew table"
			return
		else:
			state = Pd2World.s8(w.cb(c, 1))
	var box := 1 if AdvScripts.unit_class(w, u) == 0 else 2
	hooks.panel_text(u, box)
	var p: Array = st["panel"]
	var p78 := Pd2World.s8(int(p[0]))
	var p79 := int(p[1])
	var p7b := int(p[2])
	var p7f := int(p[3])
	var dbg := int(st["debug"]) & 0x100
	var flip := (p7f == 0 and dbg != 0) or (p7f != 0 and dbg == 0)
	var b8 := 1 if flip else slot & 0xFFFF
	var face := w.umachine(u, 0x19) & 0xFF
	if face == p79 and p7b == state and b8 == 0:
		return
	b8 = -1 if face == p79 else face
	var ba := state
	if p7b == state and p78 == box:
		ba = 0x24 if state == 0x24 else -1
	if box == 1:
		if flip:
			b8 = face
		if status < 3 and dbg and face < 7:
			hooks.panel_draw(0x327, -1, ba)
			hooks.panel_face(u, face)
			p7f = 1
		else:
			hooks.panel_draw(0x327, b8, ba)
			p7f = 0
	else:
		hooks.panel_draw(0x3DF, b8, ba)
		p7f = 0
	st["panel"] = [box, face, state, p7f]
	st["selected"] = u


## rules.view_pc98: res CAE:678
static func view_pc98(w: Pd2World, st: Dictionary, hooks, x: int, y: int) -> void:
	if w.radar == 1:
		return
	var v: Array = st["view"]
	var vx := int(v[0])
	var vy := int(v[1])
	if x < 0 or (x == 0 and vx == 0):
		x = 1
	elif x == 0:
		x = vx
	if y < 0 or (y == 0 and vy == 0):
		y = 1
	elif y == 0:
		y = vy
	if y + 10 >= 0x48:
		y = 0x3D
	if x + 8 >= 0x48:
		x = 0x3F
	hooks.view(x, y)
	st["view"] = [x, y]
	if int(st["minimap"]) == 1:
		hooks.marks()


## rules.refresh_pc98: res 144E:21D
static func refresh_pc98(w: Pd2World, st: Dictionary, hooks) -> void:
	if w.radar == 1:
		hooks.radar_close()
		panel_clear_pc98(st, hooks)
		Flight.refresh_panels(w)


## rules.center_pc98: res CAE:A4A
static func center_pc98(w: Pd2World, st: Dictionary, hooks, x: int, y: int) -> void:
	refresh_pc98(w, st, hooks)
	view_pc98(w, st, hooks, x - 3 if x - 3 > 0 else 1, y - 4 if y - 4 > 0 else 1)


static func _own_in_play(w: Pd2World, u: int) -> bool:
	return AdvScripts.in_play(w, u) == 1 and w.sb(u, 0x36) == 0


## rules.next_own_pc98: res 144E:1CF
static func next_own_pc98(w: Pd2World, st: Dictionary, hooks) -> int:
	for u in 0xFE:
		if _own_in_play(w, u):
			center_pc98(w, st, hooks, w.sb(u, 9), w.sb(u, 0xA))
			return u
	return -1


## rules.session_panel_slot_pc98: CAE:48B's local at the session's end; null when not set
static func session_panel_slot_pc98(w: Pd2World, st: Dictionary, x: int, y: int) -> Variant:
	if w.radar == 1:
		return null
	var v: Array = st["view"]
	var vx := int(v[0])
	var vy := int(v[1])
	if x < vx or y < vy or vx + 7 - (y & 1) < x or vy + 9 < y:
		return null
	if x < 0 or x >= W.MAP or y < 0 or y >= W.MAP:
		return null
	return w.O[x + W.MAP * y] - 1


## rules._input_pic_pc98: the panel's picture (back: a right click; else region 10)
static func _input_pic_pc98(w: Pd2World, st: Dictionary, hooks, mode: int, back: bool) -> void:
	var u := int(st["selected"])
	if u == -1 or AdvScripts.in_play(w, u) != 1:
		var si := next_own_pc98(w, st, hooks)
		if si != -1 or not back:
			panel_pc98(w, st, hooks, si, PANEL_SLOT_SET)
		return
	var ux := w.sb(u, 9)
	var uy := w.sb(u, 0xA)
	var x := ux - 3 if ux - 3 > 0 else 1
	var y := uy - 4 if uy - 4 > 0 else 1
	if y + 10 >= 0x48:
		y = 0x3D
	if x + 8 >= 0x48:
		x = 0x3F
	var v: Array = st["view"]
	if mode != 0 or int(v[0]) != x or int(v[1]) != y:
		center_pc98(w, st, hooks, ux, uy)
		return
	var si := -1
	if back:
		if w.sb(u, 0x36) >= 3:
			u = 0x28
		for _pass in 2:
			for k in range(u - 1, -1, -1):
				if _own_in_play(w, k):
					si = k
					break
			if si != -1:
				break
			u = 0x28
		if si == -1:
			return
		center_pc98(w, st, hooks, w.sb(si, 9), w.sb(si, 0xA))
	else:
		if w.sb(u, 0x36) >= 3:
			u = 0
		si = 0xFE
		for k in range(u + 1, 0xFE):
			if _own_in_play(w, k):
				si = k
				break
		if si == 0xFE:
			si = next_own_pc98(w, st, hooks)
		else:
			center_pc98(w, st, hooks, w.sb(si, 9), w.sb(si, 0xA))
	panel_pc98(w, st, hooks, si, PANEL_SLOT_SET)


## rules.input_pc98: TACTICS3 res 7E4:4D8(&x, &y, mode) -> [code, x, y]; null with w.fault
## where the model stops
static func input_pc98(w: Pd2World, hooks, st: Dictionary, mode := 0) -> Variant:
	while true:
		var r: Array = hooks.window(0x1F if mode == 0 else 0xD)
		var code := Pd2World.s16(int(r[0]) & 0xFFFF)
		var px := int(r[1]) - 0x18
		var py := int(r[2]) - 0x14
		var v: Array = st["view"]
		var vx := int(v[0])
		var vy := int(v[1])
		if code == -2:
			var m: Array = hooks.mouse()
			if not (INPUT_PIC_BOX[0] <= int(m[0]) and int(m[0]) <= INPUT_PIC_BOX[2]
					and INPUT_PIC_BOX[1] <= int(m[1]) and int(m[1]) <= INPUT_PIC_BOX[3]):
				return [-2, 0, 0]
			_input_pic_pc98(w, st, hooks, mode, true)
		elif code == -1 or (code >= 0xD and code <= 0x15) or code > 0x1C:
			return [code, 0, 0]
		elif code == 0:
			if not int(st["minimap"]):
				st["minimap"] = 1
				hooks.minimap_open()
			hooks.minimap(px + 0x18, py + 0x14)
		elif code == 1:
			center_pc98(w, st, hooks, vx, vy)
		elif code == 2:
			view_pc98(w, st, hooks, vx, vy - 5 if vy - 5 > 0 else 1)
		elif code == 3:
			center_pc98(w, st, hooks, vx + 7, vy)
		elif code == 4:
			view_pc98(w, st, hooks, vx - 4 if vx - 4 > 0 else 1, vy)
		elif code == 5:
			view_pc98(w, st, hooks, vx + 4, vy)
		elif code == 6:
			center_pc98(w, st, hooks, vx, vy + 9)
		elif code == 7:
			view_pc98(w, st, hooks, vx, vy + 5)
		elif code == 8:
			center_pc98(w, st, hooks, vx + 7, vy + 9)
		elif code == 9:
			var res: Variant = _input_map_pc98(w, st, hooks, mode, px, py)
			if w.fault != "":
				return null
			if res != null:
				return res
		elif code == 10:
			_input_pic_pc98(w, st, hooks, mode, false)
		elif code == 11 or code == 12 or code == 26:
			if int(st["debug"]) & 0x20:
				st["debug"] = int(st["debug"]) ^ ({11: 0x100, 12: 2, 26: 0x80}[code] as int)
		elif code == 22:
			var u := int(st["selected"])
			if u < 0 or u >= 255:
				w.fault = "input: region 22 with no unit on the panel (unit -1 read)"
				return null
			var c := w.sb(u, 0xB)
			if c < 0 or c >= 64:
				w.fault = "PC-98: a crew outside the crew table"
				return null
			if Pd2World.s8(w.cb(c, 0)) in [0, 4, 6, 7]:
				st["debug"] = int(st["debug"]) ^ 0x20
		elif code == 24:
			hooks.help()
		elif code == 27:
			var u := int(st["selected"])
			if int(st["debug"]) & 0x20 and u != -1:
				w.setb(u, 0xE, Move.max_ap(w, u) & 0xFF)
				w.setb(u, 0xD, 100)
				w.setb(u, 1, 0)
				w.setb(u, 2, w.ub(u, 2) & 0xF0)
		if w.fault != "":
			return null
		if code != 0:
			hooks.idle()
	return null


## rules._input_map_pc98: a map click; null when the window comes again
static func _input_map_pc98(w: Pd2World, st: Dictionary, hooks, mode: int, px: int, py: int) -> Variant:
	var v: Array = st["view"]
	var vx := int(v[0])
	var vy := int(v[1])
	var hx_: Array = hooks.hex(px, py)
	var hx := int(hx_[0])
	var hy := int(hx_[1])
	var row := int(py / 0x24) if py >= 0 else -int(-py / 0x24)
	var col := px - ((row + vy) & 1) * 0x18
	col = -1 if col < 0 else col / 0x30
	if col <= 0:
		if vx - 1 > 0:
			view_pc98(w, st, hooks, vx - 1, vy)
			return null
	elif col >= 7:
		if vx + 1 < 0x40:
			view_pc98(w, st, hooks, vx + 1, vy)
			return null
	elif row <= 0:
		if vy - 1 > 0:
			view_pc98(w, st, hooks, vx, vy - 1)
			return null
	elif row >= 9:
		if vy + 1 < 0x3E:
			view_pc98(w, st, hooks, vx, vy + 1)
			return null
	if hx < 0 or hx >= W.MAP or hy < 0 or hy >= W.MAP:
		w.fault = "input: a hex outside the map"
		return null
	var si := w.O[hx + W.MAP * hy] - 1
	hooks.hover(hx, hy, si)
	var mark := (w.F[hx + W.MAP * hy] >> 1) & 1
	if mode == 6:
		return null
	if mode != 0 and mode != 5 and mark:
		return [si, hx, hy]
	if si == -1:
		return null
	var status := w.sb(si, 0x36)
	if mode == 0 and status == 0:
		return [9, hx, hy]
	if status < 3:
		panel_pc98(w, st, hooks, si, si)
		return null
	if mode != 0 and mode != 5 and status == 3:
		return null
	if w.ub(si, 0) >> 4 & 1 or int(st["debug"]) & 0x40:
		panel_pc98(w, st, hooks, si, si)
		if int(st["debug"]) & 0x40:
			hooks.weapons(si)
	return null


const INFO_AP_RANKS3 := 0x5E5D       # TACTICS3's rank tables (Plus Dash 0x50CC11 / 0x50CC4C)
const INFO_RANKS3 := 0x5E98


## rules._info_rank_pc98: res 758:172 .. 4A0 (crew c's field f, record byte k)
static func _info_rank_pc98(w: Pd2World, c: int, f: int, k: int) -> int:
	var rec := Pd2World.s8(w.cb(c, 0xF))
	if rec < 0:
		return 1
	var lv := Pd2World.s8(w.cb(c, f))
	if f != 9 and lv == 10:
		return 0
	var t := AdvScripts.static_bytes(w, (INFO_AP_RANKS3 if f == 9 else INFO_RANKS3) + lv, 1)
	if t.is_empty():
		return 0
	return (t[0] - w.mem8(0x506B34 + 13 * rec + k)) & 0xFF

## TACTICS3 ovseg 18 0xDFC(text, 0) (rules.message_window_pc98; Plus Dash 0x4DD390): the
## message window without choices: ["open", 0x98, 0x90, 40, 5] (5AC:954, 16 px lines),
## ["text", text], ["text", "@"] (DS:0x913B: a click) unless the text ends with a one-byte
## '@' (in the decoded text: ends with "@"), ["close"]; the game returns -2.
static func message_window_pc98(text: String) -> Array:
	var x := ((0x50 - (0x28 + 2)) / 2) * 8
	var out := [["open", x, 0x90, 0x28, 5], ["text", text]]
	if not text.ends_with("@"):
		out.append(["text", "@"])
	out.append(["close"])
	return out



## rules.info_window_pc98: ovseg 10 0x957's three windows for unit u: [picture entry, WMES
## 0x1E2's arguments, 0x1E3's] (names as ["given" / "family" / "machine", index]); null
## with w.fault where the model stops (no machine, crew out of the table, debug 0x40 on a
## computer unit)
static func info_window_pc98(w: Pd2World, u: int, debug := 0) -> Variant:
	var m := w.sb(u, 0xC)
	if m < 0:
		w.fault = "info: a unit without a machine"
		return null
	var pic := w.umachine(u, 0x19)
	if pic >= 8:
		pic = 0
	var cn := w.sb(u, 0xB)
	if cn < 0 or cn >= 64:
		w.fault = "PC-98: a crew outside the crew table"
		return null
	var pilot := []
	if w.sb(u, 0x36) < 3:
		var ch := Pd2World.s8(w.cb(cn, 0))
		pilot = [["given", ch], ["family", ch]]
	elif debug & 0x40:
		w.fault = "info: the names of a computer unit under debug 0x40 (locals never set)"
		return null
	else:
		pilot = ["", ""]
	pilot += [Move.max_ap(w, u) & 0xFF, Pd2World.s8(w.cb(cn, 9)), _info_rank_pc98(w, cn, 9, 0)]
	for k in 4:
		pilot += [Pd2World.s8(w.cb(cn, 0xA + k)), _info_rank_pc98(w, cn, 0xA + k, k + 1)]
	for b in 4:
		pilot.append("Y" if w.cb(cn, 8) >> b & 1 else "N")
	var dmg := 100 - w.ub(u, 0xD)
	var col := 0x70 if dmg < 0x32 else (0xF0 if dmg < 0x4B else 0x40)
	var rr := Sight.recon_range(w, u)
	var machine := [["machine", m], col, dmg, w.umachine(u, 4), w.umachine(u, 5), Ai.machine_melee_of(w, u),
			w.umachine(u, 6), rr.x, w.umachine(u, 7), rr.y, w.umachine(u, 8)]
	if w.fault != "":
		return null
	return [pic, pilot, machine]


## rules.arms_units_pc98: crew c (= unit c, c below 64) with +4 at most block +0x92, +2 = 0,
## +6 bits 0-1 clear, the unit's +0x36 = 0, a machine and in play
static func arms_units_pc98(w: Pd2World) -> Array:
	var out := []
	for c in 64:
		if w.cb(c, 4) <= w.ds16(0x50AD92) and w.cb(c, 2) == 0 and w.ub(c, 0x36) == 0 \
				and w.cb(c, 6) & 3 == 0 and w.ub(c, 0xC) != 0xFF and AdvScripts.in_play(w, c):
			out.append(c)
	return out


## rules._arms_ids_pc98: the ids unit c counts in list kind (with repeats)
static func _arms_ids_pc98(w: Pd2World, kind: int, c: int) -> Array:
	if kind == 0:
		return [w.sb(c, 0xC)]
	var out := []
	if kind == 1:
		for s in 6:
			if w.sb(c, 0xF + 2 * s) != -1 and (w.ub(c, 0x10 + 2 * s) >> 4) & 3 != 2:
				out.append(w.sb(c, 0xF + 2 * s))
	else:
		for p in 12:
			var st := w.ub(c, 0x1C + 2 * p)
			if w.sb(c, 0x1B + 2 * p) != -1 and st >> 6 != 2 and st & 0x3F:
				out.append(w.sb(c, 0x1B + 2 * p))
	return out


## rules.arms_rows_pc98: [[id, count]] in id order, byte counters (null: an id outside them)
static func arms_rows_pc98(w: Pd2World, kind: int) -> Variant:
	var cnt := []
	cnt.resize(ARMS_SIZE_PC98[kind])
	cnt.fill(0)
	for c in arms_units_pc98(w):
		for i in _arms_ids_pc98(w, kind, c):
			if i < 0 or i >= cnt.size():
				push_error("arms: an id outside the counters")
				return null
			cnt[i] = (cnt[i] + 1) & 0xFF
	var out := []
	for i in cnt.size():
		if cnt[i]:
			out.append([i, cnt[i]])
	return out


## rules.arms_holders_pc98 (ovseg 6 0x1D8B by 0x1863 / 0x1ABD / 0x1D3F)
static func arms_holders_pc98(w: Pd2World, kind: int, id: int) -> Array:
	var out := []
	for c in arms_units_pc98(w):
		var ok := false
		if kind == 0:
			ok = w.sb(c, 0xC) == id
		elif kind == 1:
			for s in 6:
				ok = ok or w.sb(c, 0xF + 2 * s) == id
		else:
			for p in 12:
				ok = ok or (w.sb(c, 0x1B + 2 * p) == id and w.ub(c, 0x1C + 2 * p) & 0x3F != 0)
		if ok:
			out.append(c)
	return out


## rules.arms_menu_pc98: TACTICS3 ovseg 6 0x1544, the player turn's code 0xE
static func arms_menu_pc98(w: Pd2World, hooks: ArmsHooks = null) -> void:
	if hooks == null:
		hooks = ArmsHooks.new()
	while true:
		var m: Array = hooks.mouse()
		var x := maxi((W.s16(int(m[0])) & ~7) - 0x18, 0)
		var y := maxi(W.s16(int(m[1])) - 0x18, 0)
		if x + 0x50 > 0x280:
			x = 0x230
		if y + 0x40 > 0x190:
			y = 0x150
		var p := W.s16(hooks.menu(x, y))
		if p == -2:
			return
		if p >= 0 and p <= 2:
			p = _arms_list_pc98(w, p, hooks)
			if p == -0x10000:
				return
		elif p < 0:
			continue
		if p >= 0:
			if p >= 254:
				push_error("arms: a unit past the table")
				return
			hooks.center(w.sb(p, 9), w.sb(p, 10))
			hooks.command(p)
			if w.ds8(0x50ADF2):
				return


## ovseg 6 0x1682 / 0x187F / 0x1AF8 (-0x10000: a case the game does not survive)
static func _arms_list_pc98(w: Pd2World, kind: int, hooks: ArmsHooks) -> int:
	var rows: Variant = arms_rows_pc98(w, kind)
	if rows == null:
		return -0x10000
	if rows.is_empty():
		return -2
	while true:
		var p := W.s16(hooks.rows(kind, rows))
		if p < 0:
			return p
		if p >= rows.size():
			push_error("arms: a row past the list")
			return -0x10000
		var id: int = rows[p][0]
		var units := arms_holders_pc98(w, kind, id)
		if units.is_empty():
			continue
		var q := W.s16(hooks.who(kind, id, units))
		if q >= units.size():
			push_error("arms: a holder past the list")
			return -0x10000
		if q >= 0:
			return units[q]
	return -2


## What TACTICS' unit command session (ovseg 1 0x38B) leaves to other code
## (rules.SessionHooks): panel(u) ovseg 10 0x64A; idle() res 5AC:7D9; menu(u, n, digits) res
## 5AC:A61 on the entries (3A4:F's AP digits): the entry, -2 a right click; confirm(mes,
## default) res 5AC:492 (1 yes); note(mes) res 5AC:5F5; ask(mes, args) res 7E4:2672 (0: go
## on); move_range(u, c) ovseg 0 0x751 (1: the move map built); cost(x, y) 7E4:1020, its byte
## at a hex; input() res 7E4:4D8(.., 1): [code, x, y]; clear_marks() res 7E4:1727; view(x, y)
## res CAE:678; walk / path(x, y, c) ovseg 0 0x21FC / 0x1DDD; range_free() ovseg 0 0x7B0;
## melee(u, k) ovseg 8 0x77A; destroy(k) res 7E4:2EE1; redraw() ovseg 3 0xD3; hex(x, y) res
## CAE:48B; fire(u, kind) ovseg 7 0x7AF / 0x7C0 / 0x7D1; support(u) ovseg 22 0x12D5; status(u)
## ovseg 7 0x1FF7(u, 1); search(u) 0x807; conceal(u) 0x8B0(u, 0); carry(u) 0xBC0; release(u)
## 0x98F; debug_cmd(u) 0x249D; mission_menu(u) / mission_command(u) the mission's hooks DS:0x9A
## / 0xAA (their AX); after_mission() res 144E:21D.
class SessionHooks:
	func panel(_u: int) -> void:
		pass

	func idle() -> void:
		pass

	func mouse() -> int:                 # res 11E3:1AF's x
		return 0

	func menu_at(_x: int, _y: int) -> void:   # where the menu window opens (display)
		pass

	func menu(_u: int, _n: int, _digits: Dictionary) -> int:
		return -2

	func confirm(_mes: int, _default: int) -> int:
		return 0

	func note(_mes: int) -> void:
		pass

	func ask(_mes: int, _args: Array) -> int:
		return 1

	func move_range(_u: int, _c: int) -> int:
		return 0

	func cost(_x: int, _y: int) -> int:
		return 0

	func input() -> Array:
		return [-2, 0, 0]

	func clear_marks() -> void:
		pass

	func view(_x: int, _y: int) -> void:
		pass

	func draw(_u: int) -> void:              # res CAE:A7F (u, &mm): the map drawn with its marks
		pass

	func walk(_x: int, _y: int, _c: int) -> void:
		pass

	func path(_x: int, _y: int, _c: int) -> void:
		pass

	func range_free() -> void:
		pass

	func melee(_u: int, _k: int) -> int:
		return 4

	func destroy(_k: int) -> void:
		pass

	func redraw() -> void:
		pass

	func hex(_x: int, _y: int) -> void:
		pass

	func fire(_u: int, _kind: int) -> void:
		pass

	func support(_u: int) -> void:
		pass

	func status(_u: int) -> void:
		pass

	func search(_u: int) -> void:
		pass

	func conceal(_u: int) -> void:
		pass

	func carry(_u: int) -> void:
		pass

	func release(_u: int) -> void:
		pass

	func debug_cmd(_u: int) -> void:
		pass

	func mission_menu(_u: int) -> int:
		return 0

	func mission_command(_u: int) -> int:
		return 0

	func after_mission() -> void:
		pass


## res 3A4:F (rules.session_menu_pc98): [the entry count 0xB + the mission's menu hook, the AP
## digits written into the entries' texts {entry: text, 10: null for release}] from the crew
## record at the unit's number (DS:0x23A + 16 u, +8; as Plus Dash's 0x4DDF70)
static func session_menu_pc98(w: Pd2World, u: int, hooks: SessionHooks) -> Array:
	if u < 0 or u >= 64:
		w.fault = "the session menu: unit past the crew table"
		return [0xB, {}]
	var a := hooks.mission_menu(u)
	var sk := w.crew[u * W.CREW + 8]
	var digits := {8: "4" if sk & 1 else "8", 6: " 6" if sk & 4 else "12", 9: "3" if sk & 8 else "6"}
	digits[10] = ("4" if sk & 2 else "8") if w.ub(u, 0x34) == 0xFF else null
	return [(W.s16(a & 0xFFFF) + 0xB) & 0xFFFF, digits]


## TACTICS ovseg 0 0x751 (rules.player_move_map_pc98): the move entry's map. The marks cleared,
## the move map for mode c built, its destinations (7E4:1600, the occupancy read off the map
## too) marked with F bit 1; with one or more the view (0, 0) and the map drawn, 1; else 0.
## [result, MoveMap]. A negative AP (the start outside the block) is a fault; play safe P15: 0.
## The node pool running out (the game exits) too; play safe P16: 0.
static func player_move_map_pc98(w: Pd2World, u: int, c: int, hooks: SessionHooks = null) -> Array:
	MissionScripts.clear_target_marks(w)
	var mm := Move.move_map(w, u, c)
	if w.fault != "":
		var pool := w.fault == Move.POOL_FAULT
		if not (w.safe_hit("P16", "move map: the node pool ran out") if pool
				else w.safe_hit("P15", "move map: the start outside its block (negative AP)")):
			return [0, mm]
		w.fault = ""
		return [0, mm]
	var dests := Action.move_destinations(w, u, mm, true)
	for p in dests:
		MissionScripts.set_target_mark(w, p.x, p.y)
	if dests.is_empty():
		return [0, mm]
	if hooks != null:
		hooks.view(0, 0)
		hooks.draw(u)
	return [1, mm]


## TACTICS ovseg 0 0x7B0 (rules.player_move_free_pc98): a map held: the marks cleared.
static func player_move_free_pc98(w: Pd2World) -> void:
	MissionScripts.clear_target_marks(w)


## rules.session_menu_x_pc98: ovseg 1 0x3EA, the session menu's x from the mouse's (y 0x60).
static func session_menu_x_pc98(mx: int) -> int:
	var x := W.s16(((mx & 0xFFF8) - 0x10) & 0xFFFF)
	x = maxi(x, 0)
	return 0x208 if W.s16((x + 0x78) & 0xFFFF) > 0x280 else x


## TACTICS ovseg 1 0x38B (rules.command_session_pc98): unit u's command session. mode 0 or
## -1: the panel first; the menu (or the mode as the entry, once) and the entry: -2 the debug
## command on tile 0xFE, 0-2 the moves (_session_move_pc98), 3-5 fire, 6 support, 7 the status
## and the view (0, 0), 8 search, 9 conceal, 10 carry (note 0x1DD with the manipulators
## broken) / release, 11 the mission's command (-1 ends, 1 returns at once). After each the
## hex and panel; again unless -2, out (+0 bit 0) or not side 0; then the view (0, 0).
static func command_session_pc98(w: Pd2World, u: int, mode: int, hooks: SessionHooks, debug := 0) -> void:
	var cls := AdvScripts.unit_class(w, u)
	mode = W.s16(mode & 0xFFFF)
	if mode == 0 or mode == -1:
		hooks.panel(u)
	if mode == -1:
		mode = 0
	while true:
		var x := session_menu_x_pc98(hooks.mouse())
		var mn := session_menu_pc98(w, u, hooks)
		if w.fault != "":
			return
		hooks.idle()
		var c: int
		if mode == 0:
			hooks.menu_at(x, 0x60)
			c = W.s16(hooks.menu(u, mn[0], mn[1]) & 0xFFFF)
		else:
			c = mode
			mode = 0
		match c:
			-2:
				if debug & 0x820 and w.layer(w.T, w.sb(u, 9), w.sb(u, 10)) == 0xFE:
					if hooks.confirm(0x1FD, 0) == 1:
						hooks.debug_cmd(u)
			0, 1, 2:
				c = _session_move_pc98(w, u, c, cls, hooks)
				if w.fault != "":
					return
			3, 4, 5:
				hooks.fire(u, c - 3)
			6:
				hooks.support(u)
			7:
				hooks.status(u)
				hooks.view(0, 0)
			8:
				hooks.search(u)
			9:
				hooks.conceal(u)
			10:
				if w.ub(u, 0x34) == 0xFF:
					if Ai.manipulator_state(w, u) == 2:
						hooks.note(0x1DD)
					else:
						hooks.carry(u)
				else:
					hooks.release(u)
			11:
				var a := W.s16(hooks.mission_command(u) & 0xFFFF)
				if a == 1:
					return
				if a == -1:
					c = -2
				hooks.after_mission()
		hooks.hex(w.sb(u, 9), w.sb(u, 10))
		hooks.panel(u)
		if c == -2 or w.ub(u, 0) & 1 or w.sb(u, 0x36) != 0:
			hooks.view(0, 0)
			return


## ovseg 1 0x521 .. 0x7E2 (rules._session_move_pc98): the move entries; the entry, or -2 once
## the unit is destroyed (+0xD 0)
static func _session_move_pc98(w: Pd2World, u: int, c: int, cls: int, hooks: SessionHooks) -> int:
	if Ai.manipulator_state(w, u) == 2 and w.ub(u, 0x34) != 0xFF:
		hooks.note(0x1DA)
		return c
	while true:
		var r1 := w.ub(u, 1)
		if (r1 >> 2) & 3 == 2 or (r1 >> 4) & 3 == 2:
			hooks.note(0x1DB)
			return c
		var a := W.s16(hooks.move_range(u, c) & 0xFFFF)
		var k := 0
		if a == 1:
			var inp: Array = hooks.input()
			k = W.s16(int(inp[0]) & 0xFFFF)
			var x: int = int(inp[1])
			var y: int = int(inp[2])
			if k == -2:
				hooks.clear_marks()
				hooks.view(0, 0)
			else:
				var sx := w.sb(u, 9)
				var sy := w.sb(u, 10)
				var near := W.hexdist(x, y, sx, sy) == 1
				if near and absi(w.layer(w.H, sx, sy) - w.layer(w.H, x, y)) >= 2 and cls < 2:
					near = false
				if k != -1 and (k < 0 or k >= w.n_units):
					w.fault = "the session: a unit past the records"
					return c
				var held := k != -1 and w.ub(k, 0) & 0x10 != 0
				if near:
					if not held or cls == 3:
						hooks.walk(x, y, c)
					else:
						var t := hooks.cost(x, y) & 0x7F
						if hooks.ask(0x1E4, [t]) == 0:
							match hooks.melee(u, k):
								0:
									hooks.destroy(k)
									hooks.walk(x, y, c)
									hooks.redraw()
								1:
									Ai.spend_ap(w, u, t)
								2:
									hooks.destroy(u)
									hooks.redraw()
								3:
									hooks.destroy(u)
									hooks.destroy(k)
									hooks.redraw()
				elif not held:
					var cov := w.cover_at(cls, x, y)
					var t := hooks.cost(x, y) & 0x7F
					if hooks.ask(0x1DC, [t, w.sb(u, 0xE), cov]) == 0:
						hooks.path(x, y, c)
		if a == 1 and k != -2 and Action.can_move(w, u):
			continue
		hooks.range_free()
		return -2 if w.ub(u, 0xD) == 0 else c
	return c


const TACTICS_AUTOSAVE := "PD2REC_0.bin"     # DS:0x8806


## The autosave's name (1476:2D9): byte 6 = 'A' + (part word DS:0x488F - 1) / 7.
static func autosave_name_pc98(w: Pd2World) -> PackedByteArray:
	var n := TACTICS_AUTOSAVE.to_ascii_buffer()
	var part := w.ds[0x8E] | w.ds[0x8F] << 8
	if part >= 0x8000:
		part -= 0x10000
	@warning_ignore("integer_division")
	n[6] = (0x41 + (part - 1) / 7) & 0xFF
	return n


## 1420:4AF: the first unit 0-253 on the map, active and of side 0 (+0x36 = 0 exactly); -1 with none.
static func first_player_unit_pc98(w: Pd2World) -> int:
	for u in mini(254, w.n_units):
		if w.active(u) and w.ub(u, 0x36) == 0:
			return u
	return -1


## 1420:4FD: with DS:0x8FEE = 1 the flight window closed, the unit panel deselected
## (DS:0x8E7D = -1), DS:0x8FEE = 0, the mission and date windows.
static func flight_check_pc98(hooks: LoopHooks, st: Dictionary) -> void:
	if st["flight"] == 1:
		hooks.flight_close()
		hooks.deselect()
		st["selected"] = -1
		st["flight"] = 0
		hooks.mission_window()
		hooks.date_window()


## 1420:339 (rules.battle_end_cleanup_pc98): units 0-253 off the map, the timed explosives
## and the 42 sensor entries zeroed; entries 40-41 run into the block's +0..+4 (play safe P14:
## the clear stops at the list's end).
static func battle_end_cleanup_pc98(w: Pd2World) -> void:
	for u in mini(254, w.n_units):
		w.setb(u, 4, w.ub(u, 4) & 0xCF)
		w.setb(u, 0, w.ub(u, 0) & 0x9F)
		w.setb(u, 0x34, 0xFF)
		w.setb(u, 6, 0)
		w.setb(u, 2, w.ub(u, 2) & 0x0F)
		w.setb(u, 9, 0xFF)
		w.setb(u, 0xA, 0xFF)
	for i in mini(60, w.bombs.size()):
		w.bombs[i] = 0
	for i in mini(0xA3, w.sensors.size()):
		w.sensors[i] = 0
	if not w.safe_hit("P14", "battle end: the sensor clear past its list (block +0..+4)"):
		for i in 5:
			w.ds[i] = 0
		for i in range(0xA3, mini(0xA8, w.sensors.size())):
			w.sensors[i] = 0


## 1420:BFF: units 0-39 whose machine has +0x1C set (TACTICS' table) marked destroyed.
static func battle_lost_pc98(w: Pd2World) -> void:
	for u in 40:
		var m: int = w.ub(u, 0xC)
		if m >= 128:
			m -= 256
		if Item._pc98_table_byte(w, Item.PC98_MACHINES + 31 * m + 0x1C):
			w.setb(u, 0, w.ub(u, 0) | 1)


## 1476:3E8: unless 0xC0 the cleanup and the loss pass; the end's display. Returns the code.
static func battle_end_pc98(w: Pd2World, code: int, hooks: LoopHooks) -> int:
	if code != 0xC0:
		battle_end_cleanup_pc98(w)
		battle_lost_pc98(w)
	hooks.finish()
	return code


## TACTICS 1476:233 on (rules.battle_turns_pc98): the player's turn (none when no player unit
## is active and no button held), its code (0xC0 at once; 0x82 the over hook, then DS:0x48F3;
## 0x99 as 0x82; others as they are; 0 goes on), the autosave (st "autosave", DS:0x5E16),
## side 0's support, the turn hook 1, the player's spotted flags / view / recon, the computer's
## upkeep, AP, view, recon, strikes, memory, reacted flags, AI turn, support; the player's
## upkeep and AP, the turn hook 0; DS:0x48F3 ends; else the next turn start.
static func battle_turns_pc98(w: Pd2World, rng: Pd2Random, hooks: LoopHooks, debug := 0,
		st := {}) -> int:
	if st.is_empty():
		st.merge({"flight": 0, "selected": -1, "autosave": 1})
	while true:
		hooks.date_window()
		hooks.redraw()
		var ret := 0
		if first_player_unit_pc98(w) == -1 and not hooks.buttons():
			hooks.beep(1)
		else:
			hooks.beep(3)
			ret = hooks.player_turn(st)
		if ret == 0xC0:
			return battle_end_pc98(w, 0xC0, hooks)
		if ret == 0x82:
			hooks.over()
			return battle_end_pc98(w, w.ds[0xF2], hooks)
		if ret == 0x99:
			return battle_end_pc98(w, 0x82, hooks)
		if ret:
			return battle_end_pc98(w, ret, hooks)
		if st["autosave"]:
			hooks.autosave(autosave_name_pc98(w))
			hooks.state(-1, 0)
		hooks.support(0)
		hooks.turn(1)
		flight_check_pc98(hooks, st)
		if w.ds[0xF2]:
			return battle_end_pc98(w, w.ds[0xF2], hooks)
		clear_spotted_all(w, debug, true)
		if debug & 0x80:
			view_all(w, 0)
		else:
			clear_view(w, 0)
		recon_pass(w, PHASE_PLAYER, true)
		turn_upkeep(w, rng, PHASE_ENEMY, debug, st["selected"])
		refill_ap(w, PHASE_ENEMY, true)
		clear_view(w, 3)
		recon_pass(w, PHASE_ENEMY, true)
		hooks.redraw()
		hooks.strikes(3)
		memory_forget(w)
		clear_reacted_all(w, true)
		hooks.ai_turn()
		hooks.support(3)
		turn_upkeep(w, rng, PHASE_PLAYER, debug, st["selected"])
		refill_ap(w, PHASE_PLAYER, true)
		hooks.turn(0)
		flight_check_pc98(hooks, st)
		if w.ds[0xF2]:
			return battle_end_pc98(w, w.ds[0xF2], hooks)
		turn_start_pc98(w, rng, hooks, debug)
	return 0


## 1476:0 for a battle save (rules.battle_resume_pc98; DS:0x4895 = slot + 1, the block's +0x94):
## the state file read (unchecked) in place of start_units and the turn hook's stage 2, the
## end code (zeroed at the entry), the occupancy, the redo hook, the mission window, DS:0x4895
## = 0, the strike marks, and the turn loop at once (no upkeep, AP nor turn start).
static func battle_resume_pc98(w: Pd2World, rng: Pd2Random, hooks: LoopHooks, debug := 0, st := {}) -> int:
	if st.is_empty():
		st.merge({"flight": 0, "selected": -1, "autosave": 1})
	var r := resume_start_pc98(w, hooks)
	if r != -1:
		return battle_end_pc98(w, r, hooks)
	return battle_turns_pc98(w, rng, hooks, debug, st)


## 1476:0's resume up to the turn loop (rules.battle_resume_pc98): the state file read
## (unchecked), the end code (DS:0x48F3, zeroed at the entry), the occupancy, the redo hook, the
## mission window, DS:0x4895 = 0, the strike marks. -1: on to the loop, else the end code.
static func resume_start_pc98(w: Pd2World, hooks: LoopHooks) -> int:
	hooks.state(w.ds[0x94] - 1, 1)
	if w.ds[0xF2]:
		return w.ds[0xF2]
	Mission.rebuild_occupancy(w)
	hooks.redo()
	hooks.mission_window()
	w.ds[0x94] = 0
	AiTurn.refresh_strikes(w, 0)
	return -1


## 1476:0 after the map load (rules.battle_pc98): a new battle's start, then the loop, or the
## end with the start's code; a battle save's resume (DS:0x4895 set).
static func battle_pc98(w: Pd2World, rng: Pd2Random, hooks: LoopHooks, debug := 0, st := {}) -> int:
	if st.is_empty():
		st.merge({"flight": 0, "selected": -1, "autosave": 1})
	if w.ds[0x94]:
		return battle_resume_pc98(w, rng, hooks, debug, st)
	var r := battle_start_pc98(w, rng, hooks, debug, st["flight"], st["selected"])
	if st["flight"] == 1:
		st["flight"] = 0
	if r != -1:
		return battle_end_pc98(w, r, hooks)
	return battle_turns_pc98(w, rng, hooks, debug, st)

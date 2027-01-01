class_name MissionScripts
extends RefCounted
## The per-mission event scripts (tables 0x51EAE8..0x51F1B8 indexed by the mission number
## DS:0x50CE72) and their shared helpers, ported from rules.py and checked against the game
## by emulation (verify_m01). Only what is ported is here; see RULES.md 5.8.

const MAP := 72
const AI_ABORT := [0x10000, 0x20000, 0x40000]
const G_FLAGS := 2
const G_UNITS := 5
const G_X := 22
const G_Y := 23
const G_PREV_X := 24
const G_PREV_Y := 25
const G_TARGET_X := 26
const G_TARGET_Y := 27
const G_F28 := 28
const G_ARRIVAL := 29            # s16: the turn the group arrives
const G_STATUS := 33
const G_F34 := 34


## What the scripts leave to the game's windows (rules.MissionHooks).
class Hooks:
	## 0x43BA20 with choices: the index chosen (0 = the first)
	func dialog(msg: int, args: Array, choices: int) -> int:
		return 0

	## 0x43BA20 without choices: its return value is passed on
	func message(msg: int, args := []) -> int:
		return 0

	## 0x4DD390: -100, -101 or -102; sign: the call sign (DS:0x50C7E5) its text is formatted
	## with (a group's +1), or -1
	func end_dialog(msg: int, sign := -1) -> int:
		return -100

	## the mission's speech hook (table 0x51EEB8), run by the turn script
	func speech() -> int:
		return 0

	## 0x4403D0 stubbed whole (a harness's; MissionScripts.speech_window answers through it
	## when stub_speech_window is set)
	var stub_speech_window := false
	func speech_window() -> int:
		return 0

	## 0x43E9D0, the flight window's status list (display)
	func air_report() -> int:
		return flight.air_report() if flight != null else 0

	func scroll(x: int, y: int) -> int:
		return 0

	# the other missions' windows (rules.MissionHooks)
	var options := 0                ## DS:0x551D29 (bit 4: no explosion animations)

	## An animation's frame (display, Action.anim_*): true when a click skipped it.
	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		return false
	var flight: Flight.Hooks = null ## the flight engine's windows, for the speech hooks

	## ui_message_box 0x451FB0, buttons DS:0x50CBC9[kind] (0: 了解 / 中止, 1: 実行 / 中止):
	## 1 for the first, 0 for the second (or cancel), or an abort code
	func box(msg: int, args: Array, kind: int) -> int:
		return 0

	## 0x4521C0 / ui_message_line 0x452300 (-1: failed)
	func line(msg: int, args := []) -> int:
		return 0

	## 0x43BDB0 from a speech hook: null runs Flight.flight_turn with flight
	func flight_turn() -> Variant:
		return null

	## 0x40F590: the explosion window
	func blast_open() -> int:
		return 0

	## 0x40F710 / 0x40F730 at (x, y): 0x80000 if skipped
	func blast_start(x: int, y: int) -> int:
		return 0

	## 0x417410's animation at (x, y): 0x80000 if skipped
	func blast(x: int, y: int) -> int:
		return 0

	## 0x410510
	func blast_close() -> int:
		return 0

	## ui_prompt_at_cursor: 0 = yes
	func prompt(msg: int, args := []) -> int:
		return 0

	## 0x429200: the fuse list's index (from low x 5), -2 cancel
	func fuse(msg: int, low: int) -> int:
		return 0

	## ui_map_click (0x47AC70) in mode: the hex clicked (Vector2i), -2 cancel, or abort
	func click(mode: int) -> Variant:
		return -2

	## 0x43E510(0) from a turn script: null runs Flight.grid_init with flight
	func radar_open() -> Variant:
		return null

	## 0x453CD0, a scene's pause: 1 / 2 the window closed
	func wait() -> int:
		return 0

	## 0x40F710 alone (DASH mission 8's fuse opens its explosion without 0x40F730)
	func blast_at(x: int, y: int) -> int:
		return 0

	## ui_wait 0x452650, a pause of ms: 1 / 2 the window closed
	func ui_wait(ms: int) -> int:
		return 0

	## 0x48F7A0: rand() % n seeded from the clock (0 for n = 0)
	func clock_pick(n: int) -> int:
		return randi() % n if n > 0 else 0

	## 0x4F2150, a hex redrawn (an abort code stops a start script)
	func redraw_hex(x: int, y: int) -> int:
		return 0

	## 0x43F060: the radar map's windows closed (the script then clears DS:0x50DD44)
	func radar_close() -> int:
		return 0

	## 0x466790(0, -1): the unit panel redrawn
	func unit_panel() -> int:
		return 0

	## 0x4830E0: the map window redrawn
	func map_redraw() -> int:
		return 0

	## 0x4361C0, ui_date_window
	func date_window() -> int:
		return 0

	## 0x452170, a note (a negative answer: the window failed)
	func note(msg: int) -> int:
		return 0

	## DASH script 13's windows (rules.MissionHooks): 0x48BF90 a talk window (its slot 0-4 or
	## an abort code), 0x48C260 more text in one, 0x48C2B0 one closed (-2: all), 0x452200 a
	## centred line (-1 / -2 / -3 abort), 0x4875D0 a fade (-1 / -2 / -3), 0x487AE0 its
	## level, 0x48BA40 a point flashed on the radar, the pictures, ui_window_print (-1
	## failed, 1 / 2 closed), 0x4101A0 / 0x4103A0 the shot and hit animations
	func talk(face: int, msg: int, args: Array, x: int, place: int) -> int:
		return 0

	func talk_more(h: int, msg: int, args: Array) -> int:
		return 0

	func talk_close(h: int) -> int:
		return 0

	func notice(msg: int, args := []) -> int:
		return 0

	func fade(level: int) -> int:
		return 0

	func fade_level() -> int:
		return 0

	func ping(x: int, y: int) -> int:
		return 0

	func picture() -> int:
		return 0

	func print_text(msg: int, args := []) -> int:
		return 0

	func shot_anim() -> int:
		return 0

	func hit_anim() -> int:
		return 0


## 0x40F590 from a mission script: ui_refresh_panels first (rules.script_blast_open), then
## its window (hooks.blast_open: 0 or an abort code).
static func script_blast_open(w: Pd2World, hooks: Hooks) -> int:
	Flight.refresh_panels(w)
	return hooks.blast_open()


static func g(w: Pd2World, grp: int, f: int) -> int:
	return w.groups[35 * grp + f]


static func set_g(w: Pd2World, grp: int, f: int, v: int) -> void:
	w.groups[35 * grp + f] = v & 0xFF


## The byte at units[0] + o: the unit table (255 x 55 B) is followed by the group table.
static func table_byte(w: Pd2World, o: int) -> int:
	if o < 255 * 55:
		return w.units[o] if o < w.units.size() else 0
	return w.groups[o - 255 * 55]


## 0x4DE090: drop points for the groups not yet placed, and the aim of groups 1, 3, .., 11.
static func group_scan(w: Pd2World) -> void:
	for grp in 20:
		if g(w, grp, 3) & 1 != 1 and g(w, grp, 2) & 0x30 == 0 and g(w, grp, 0x16) == 0xFF and g(w, grp, 5):
			if g(w, grp, 0x21) & 0xF0 == 0x90:
				var o := 0x33BC + 0x46 * grp
				set_g(w, grp, 0x18, table_byte(w, o))
				set_g(w, grp, 0x19, table_byte(w, o + 1))
			else:
				var k := (grp % 3) * 4
				set_g(w, grp, 0x18, w.ds8(0x50AD99 + k))
				set_g(w, grp, 0x19, w.ds8(0x50AD9B + k))
	for grp in range(20, 64):
		if g(w, grp, 5) and g(w, grp, 2) & 0x30 == 0 and g(w, grp, 0x16) == 0xFF:
			var k := (grp % 3) * 4
			set_g(w, grp, 0x18, w.ds8(0x50ADA5 + k))
			set_g(w, grp, 0x19, w.ds8(0x50ADA7 + k))
	for grp in range(1, 13, 2):
		if g(w, grp, 5) and g(w, grp, 2) & 0x30 == 0:
			var t := g(w, grp, 0x21) & 0xF0
			if t in [0, 0x10, 0x60]:
				set_g(w, grp, 0x1A, w.ds8(0x50AD95))
				set_g(w, grp, 0x1B, w.ds8(0x50AD97))


## 0x4716D0: crew c's combat-record shots (crew +15 = record; < 0: 0).
static func crew_shots(w: Pd2World, c: int) -> int:
	var i := Pd2World.s8(w.crew[c * Pd2World.CREW + 15])
	if i < 0:
		return 0
	var a := 0x506B39 + 13 * i            # past the 26 records the game reads on (into the units)
	return w.mem8(a + 4) | w.mem8(a + 5) << 8


# --- mission 1 (script 1: the PD2 campaign's first mission) ------------------------------

## 0x499480: 1 while group 0 or 2 has units and a clear status, else -1 (dialog 0x12B).
static func m01_state(w: Pd2World) -> int:
	for grp in [0, 2]:
		if g(w, grp, G_STATUS) & 15 == 0 and g(w, grp, G_UNITS) != 0:
			return 1
	return -1


## 0x499480 after dialog 0x12B: -102 -> 0x20000, -101 -> 0x40000, -100 -> 0x10000, else 0.
static func m01_state_result(choice: int) -> int:
	return {-102: 0x20000, -101: 0x40000, -100: 0x10000}.get(choice, 0)


## 0x4995E0: the objective message, -1 once group 0 or 2 has a clear status, else 0x10A.
static func m01_objective(w: Pd2World) -> int:
	if g(w, 0, G_STATUS) & 15 == 0 or g(w, 2, G_STATUS) & 15 == 0:
		return -1
	return 0x10A


## 0x499540: the camera point (5, 13), drop points cleared, DS:0x50ADB1..0x50ADF0 from the
## tables at DS:0x524130 / 0x524150 (not seen written: zero here), DS:0x506651 = 0.
static func m01_init(w: Pd2World, table_524130 := PackedByteArray()) -> void:
	w.set_ds16(0x50AD95, 5)
	w.set_ds16(0x50AD97, 0xD)
	for a in range(0x50AD99, 0x50ADB1, 2):
		w.set_ds16(a, 0)
	for i in 0x40:
		w.ds[0xB1 + i] = table_524130[i] if i < table_524130.size() else 0
	w.ds_506651 = 0


## 0x49A190, the turn script: stage 0 in the computer's turn, 1 after the player's, 2 at a
## new mission (rules.m01_turn). Returns 0.
## 0x4405B0 (rules.landing_group): the first of groups 1, 3, 5 with someone alive (0x441FF0)
## and +2 bits 4-5 = 2, bits 6-7 = 0; else the first of 0, 2, 4 of type 7 or 8 (+0x21's high
## nibble) under the same tests; else 0xFF.
static func landing_group(w: Pd2World) -> int:
	for g in [1, 3, 5]:
		if _landing_ready(w, g):
			return g
	for g in [0, 2, 4]:
		if (Flight.gb(w, g, 0x21) & 0xF0) in [0x70, 0x80] and _landing_ready(w, g):
			return g
	return 0xFF


static func _landing_ready(w: Pd2World, g: int) -> bool:
	var f := Flight.gb(w, g, 2)
	return Flight.group_alive(w, g) != 0 and f & 0x30 == 0x20 and f & 0xC0 == 0


## 0x4403D0 (rules.speech_window), the approach: the flight window (0x43E510(0)), the
## status list (0x43E9D0); then each pass the mission's speech hook, groups 0, 2, 4 with +5
## counted (without +3 bit 0, or with it and the next group's +5); none: 0x43BA20 of MES
## 0x1D, DS:0x50ADF2 = 0x82, the window closed, 0 (the game: a local never set); else a 17
## ms wait, landing_group's group closes the window and is returned, none: the mission turn
## + 1 and the status list again. Emulated (verify_speech_window).
static func speech_window(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if hooks.stub_speech_window:
		return hooks.speech_window()
	var rr: Variant = hooks.radar_open()
	var res: int = int(rr) if rr != null else Flight.grid_init(w, hooks.flight, 0)
	if res in AI_ABORT:
		return res
	res = hooks.air_report()
	if res == 0x10000:
		return res
	while true:
		if res == 0x20000 or res == 0x40000:
			return res
		res = hooks.speech()
		if res in AI_ABORT:
			return res
		var landed := 0
		var flying := 0
		for g in [0, 2, 4]:
			if Flight.gb(w, g, 5):
				if not Flight.gb(w, g, 3) & 1:
					flying += 1
				elif Flight.gb(w, g + 1, 5):
					landed += 1
		if landed == 0 and flying == 0:
			res = hooks.message(0x1D)
			if res in AI_ABORT:
				return res
			w.set_ds8(0x50ADF2, 0x82)
			hooks.radar_close()
			return 0
		var r := hooks.ui_wait(0x11)
		if r == 1:
			return 0x40000
		if r == 2:
			return 0x20000
		var g := landing_group(w)
		if g != 0xFF:
			hooks.radar_close()
			return g
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		res = hooks.air_report()
		if res == 0x10000:
			return res
	return 0


static func m01_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var n_units := mini(w.units.size() / 55, 254)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if not w.ds16(0x50AD6E) & 1:
			if not w.ds16(0x50AD74) & 1:
				var live := []
				for i in 15:
					if Pd2World.s8(w.bombs[4 * i]) != -1 and Pd2World.s8(w.bombs[4 * i + 2]) < 2:
						live.append(i)
				if not live.is_empty():
					w.set_ds16(0x50AD6E, w.ds16(0x50AD6E) | 1)
					w.set_ds16(0x50AD74, w.ds16(0x50AD74) | 1)
					w.set_ds8(0x50ADF1, 1)
					for u in n_units:
						var st := w.sb(u, 0x36)
						if st > 2 and st < 6 and w.ub(u, 0xC) != 0xFF and w.ub(u, 0xD) and w.ub(u, 3) & 0xF0 == 0x10:
							var b: int = live[rng.roll(live.size()) & 0xFFFF]
							w.setb(u, 7, w.bombs[4 * b])
							w.setb(u, 8, w.bombs[4 * b + 1])
			if not w.ds16(0x50AD6E) & 1 and not w.ds16(0x50AD74) & 1:
				var fit := 0
				var hurt := 0
				var enemies := 0
				var seen := false
				for u in n_units:
					var c := w.ub(u, 0xD)
					var f := w.ub(u, 0)
					if w.sb(u, 0x36) < 3:
						if c == 100 and not f & 1 and f & 4:
							fit += 1
						if c and w.ub(u, 9) != 0xFF and f & 0x10 and f & 4:
							seen = true
							if c != 100:
								hurt += 1
					elif c and w.ub(u, 9) != 0xFF:
						enemies += 1
				var smoke := false
				for i in MAP * MAP:
					if w.F[i] & 1:
						smoke = true
						break
				var shots := 0
				for c in 64:
					shots = crew_shots(w, c)
					if shots:
						break
				if fit < 3 or seen or smoke or enemies < 32 or hurt or shots:
					w.set_ds8(0x50ADF1, 1)
					w.set_ds16(0x50AD74, w.ds16(0x50AD74) | 1)
		hooks.speech()
	elif stage == 1 and w.ds16(0x50AD7A) & 1:
		for u in n_units:
			if w.ub(u, 0xD) and w.ub(u, 9) != 0xFF and w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4:
				var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
				if p in w.exits:
					hooks.scroll(p.x, p.y)
					if hooks.dialog(0xAA, [w.ucrew(u, 0)], 2) == 0:
						if w.ub(u, 0x34) == 0xFF:
							Action.take_off_map(w, u)          # 0x47FFA0
						else:
							hooks.message(0xAB)
	if not w.ds16(0x50AD4E) & 1:
		group_scan(w)
		var px := w.ds8(0x50AD95)
		var py := w.ds8(0x50AD97)
		for grp in [0, 2]:
			for f in [G_X, G_PREV_X, G_TARGET_X]:
				set_g(w, grp, f, px)
				set_g(w, grp, f + 1, py)
			set_g(w, grp, G_F28, 0)
			set_g(w, grp, G_F34, 0)
		speech_window(w, rng, hooks)
		w.set_ds16(0x50AD4E, w.ds16(0x50AD4E) | 1)
	for u in n_units:
		if w.ub(u, 0xD) and w.sb(u, 0x36) <= 2 and w.ub(u, 0) & 4 and w.ub(u, 9) != 0xFF:
			return 0
	for grp in [0, 2, 4]:
		if g(w, grp, G_UNITS) and g(w, grp, G_FLAGS) & 0x30 == 0 and not w.ds16(0x50AD7A) & 1:
			return 0
	w.set_ds8(0x50ADF2, 0x80)                       # the mission ends
	return 0


## 0x499F40, the mission's own command (unit menu entry 11; rules.m01_command).
static func m01_command(w: Pd2World, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 20:
		return hooks.message(0xA9)
	var res := hooks.dialog(0xA5, [], 2)
	if res != 0:
		return res
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	if not w.ds16(0x50AD7A) & 1 and (Vector2i(x, y) == Vector2i(47, 24) or Vector2i(x, y) == Vector2i(46, 24)):
		res = hooks.message(0xA6)
		if res in AI_ABORT:
			return res
		w.setb(u, 0xE, (w.ub(u, 0xE) - 20) & 0xFF)
		w.set_ds8(0x50AD7A, (w.ub(u, 0xB) & 0x1F) << 1 | (w.ds8(0x50AD7A) & 0xC1) | 1)
		return 0
	# The game means the ring around u, but walks spiral()'s list (pairs of ints) 4 bytes at
	# a time as (x, y) shorts: it checks the T layer at offsets y0, x1, y1, x2, ...
	var ring := Ai.spiral(x, y, 1)
	var flat := []
	for p in ring:
		flat.append(p.x)
		flat.append(p.y)
	var near := false
	for i in ring.size() - 1:
		if w.terrain[w.T[flat[1 + i] & 0xFFFF]] in [7, 8]:
			near = true
	if w.fix_bugs:
		near = building_near(w, x, y)
	if near:
		res = hooks.message(0xA7)
		if res in AI_ABORT:
			return res
		w.setb(u, 0xE, (w.ub(u, 0xE) - 20) & 0xFF)
		return 0
	res = hooks.message(0xA8)
	return res if res in AI_ABORT else 0


## m01_speech's word table on its stack: the hexes the arriving members take.
const M01_LANDING := {0: [Vector2i(9, 30), Vector2i(8, 29), Vector2i(8, 30), Vector2i(9, 34), Vector2i(8, 33), Vector2i(8, 34)],
		2: [Vector2i(9, 34), Vector2i(8, 33), Vector2i(8, 34)]}


## 0x499830, mission 1's speech hook (rules.m01_speech): the flight turn, then groups 0
## and 2 each play their arrival scene once and are set down. Returns 0 or an abort code.
static func m01_speech(w: Pd2World, rng: Pd2Random, hooks: Flight.Hooks) -> int:
	var r0: Variant = hooks.flight_turn()
	var res: int = Flight.flight_turn(w, rng, hooks) if r0 == null else int(r0)
	if res in AI_ABORT:
		return res
	for p in [[0, 0x50AD76, 2, 0x50AD78], [2, 0x50AD78, 0, 0x50AD76]]:
		var grp: int = p[0]
		var flag: int = p[1]
		var other: int = p[2]
		var other_flag: int = p[3]
		var arr := Flight.s16(g(w, grp, 0x1D) | g(w, grp, 0x1E) << 8)
		if w.ds8(flag) & 1 or arr > w.mission_turn or not g(w, grp, 5):
			continue
		w.set_ds8(flag, w.ds8(flag) | 1)
		var R := func(o: int) -> int: return Flight.gb(w, grp, o)
		var face: Variant = Flight._radio_speaker(w, rng, R)[1]
		var steps := []
		if g(w, grp, 0x21) & 0xF == 0:
			if g(w, other, 5) and g(w, other, 0x21) & 0xF == 1 and w.ds8(other_flag) & 1:
				steps = [["face", 3, 0x3A, null], ["say", 0xA1, 0x3A], ["face", face, 0xB, null], ["say", 0xA2, 0xB]]
			else:
				steps = [["face", face, 0x1A, 0], ["face", 0xC, 0x1A, 1], ["say", 0xA3, 0x1A]]
		else:            # group 0 ignores its second window's result, group 2 checks it
			steps = [["face", face, 0x1A, 0], ["face?" if grp == 0 else "face", 0xC, 0x1A, 1], ["say", 0xA4, 0x1A]]
		for st in steps:
			if st[0] == "say":
				res = hooks.radio_say(st[1], [], st[2])
			else:
				res = Flight._radio_face(w, hooks, st[1], st[2], st[3])
				if st[0] == "face?":
					continue
			if res in AI_ABORT:
				hooks.radio_close(-1)
				return res
		hooks.radio_close(-1)
		var spots: Array = M01_LANDING[grp]
		var n := 0
		for i in 16:
			var k := g(w, grp, 6 + i)
			if k == 0xFF:
				continue
			if n >= spots.size():
				w.fault = "m01_speech: a member past the landing table (the game reads its stack)"
				return 0
			w.mem_write(Flight.UNITS + 55 * k + 9, spots[n].x)
			w.mem_write(Flight.UNITS + 55 * k + 0xA, spots[n].y)
			n += 1
	return 0


# --- the scripts' tables (rules.MISSION_SCRIPTS): what every mission has ------------------
#
# The roles (rules.py's comment above MISSION_SCRIPTS): load 0x51F1B8, init 0x51ECC8,
# objective 0x51ED28, deploy 0x51EC68, turn 0x51EFD8, speech 0x51EEB8, menu 0x51EF18,
# command 0x51EF78, scenario 0x51F038, bomb_rule 0x51F098, start 0x51F0F8, bomb 0x51F158.
# Mission 1's are the m01_ functions above; the dispatchers below pick a mission's by
# w.script_no (DS:0x50CE72). A role a mission does not have is its table's do-nothing.

const DEPLOY_RESULT := {-102: 0x20000, -101: 0x40000, -100: 0x10000}

## the label arrays the scripts pass 0x43BA20 with a choice (two string pointers each; the
## import resolves them: tables script_choices), by mission and message
const CHOICES := {1: {0xAA: 0x50CBC1, 0xA5: 0x517F88}, 2: {0xA3: 0x517F78, 0xA8: 0x517F80},
		3: {0xAA: 0x50CBC1, 0xA5: 0x517F88}, 6: {0xA3: 0x50CBC1, 0xA6: 0x50CBC1},
		7: {0xA6: 0x50CBC1, 0xB2: 0x517F88, 0xB3: 0x517F88}, 8: {0xA2: 0x50CBC1, 0xC2: 0x50CBC1, 0x51AEFC: 0x51AD78}, 16: {0xB2: 0x50CBC1, 0xB3: 0x50CBC1}, 17: {0xB2: 0x50CBC1, 0xB3: 0x50CBC1},
		9: {0xA2: 0x50CBC1}, 11: {0xAA: 0x50CBC1}, 19: {0xAA: 0x50CBB9, 0xC9: [0x51D864, 0x51D87C, 0x51D894, 0x51D8AC]},
		20: {0xA9: [0x51E200, 0x51E210], 0xA3: [0x51E220, 0x51E230]},
		21: {0xA2: 0x51E840, 0x10A: 0x51E840, 0xA3: [0x51E908, 0x51E928], 0x104: [0x51E894, 0x51E8AC],
			0xA4: [0x51E8CC, 0x51E8EC], 0x110: [0x51E948, 0x51E964], 0xB2: 0x50CBC1, 0xB3: 0x50CBC1, 0x106: 0x50CBC1},
		22: {0xB2: 0x50CBC1, 0xB3: 0x50CBC1}}

## the questions that name a pilot (the crew's name id: given and family names), by mission
const NAME_DIALOGS := {1: 0xAA, 11: 0xAA, 3: 0xAA, 6: 0xA6, 8: 0xC2, 19: 0xAA, 20: 0xA9, 21: [0x106, 0xA3]}

## the missions whose scripts are ported (rules.MISSION_SCRIPTS)
const PORTED := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22]


static func has_scripts(script: int) -> bool:
	return script in PORTED


static func run_load(w: Pd2World) -> void:
	match w.script_no:
		2: m02_load(w)
		3: m03_load(w)
		4: m04_load(w)
		7: m07_load(w)
		8: m08_load(w)
		9: m09_load(w)
		10: m10_load(w)
		11: m11_load(w)
		12: m12_load(w)
		13: m13_load(w)
		14: m14_load(w)
		15: m15_load(w)
		16: m16_load(w)
		17: m17_load(w)
		18: m18_load(w)
		19: m19_load(w)
		20: m20_load(w)
		21: m21_load(w)
		22: m22_load(w)


## the init (table 0x51ECC8): its result (mission 10 returns its last store, 0x3C3C3C3C)
static func run_init(w: Pd2World, hooks: Hooks = null) -> int:
	match w.script_no:
		1:
			m01_init(w)
			return 0
		2: return m02_init(w)
		3: return m03_init(w)
		4: return m04_init(w)
		5: return m05_init(w)
		6: return m06_init(w)
		7: return m07_init(w)
		8: return m08_init(w)
		9: return m09_init(w)
		10: return m10_init(w, hooks)
		11: return m11_init(w)
		12: return m12_init(w)
		13: return m13_init(w, hooks if hooks != null else Hooks.new())
		14: return m14_init(w)
		15: return m15_init(w)
		16: return m16_init(w)
		17: return m17_init(w)
		18: return m18_init(w)
		19: return m19_init(w)
		20: return m20_init(w)
		21: return m21_init(w)
		22: return m22_init(w)
	return 0


static func run_objective(w: Pd2World) -> int:
	match w.script_no:
		1: return m01_objective(w)
		2: return m02_objective(w)
		3: return m03_objective(w)
		4: return -1
		5: return -1
		6: return -1
		7: return m07_objective(w)
		8: return -1
		9: return -1
		10: return -1
		11: return -1
		12: return m12_objective(w)
		13: return -1
		14: return -1
		15: return -1
		16: return -1
		17: return -1
		18: return -1
		19: return -1
		20: return -1
		21: return m21_objective(w)
		22: return -1
	return -1


## the sortie's deploy check: 1 passes, else the code the dialog's answer gives
static func run_deploy(w: Pd2World, hooks: Hooks) -> int:
	match w.script_no:
		1:
			if m01_state(w) == 1:
				return 1
			return DEPLOY_RESULT.get(hooks.end_dialog(0x12B), 0)
		2: return m02_deploy(w, hooks)
		3: return m03_deploy(w, hooks)
		4: return 1
		5: return 1
		6: return 1
		7: return m07_deploy(w, hooks)
		8: return 1
		9: return 1
		10: return 1
		11: return 1
		12: return 1
		13: return m13_deploy(w, hooks)
		14: return 1
		15: return 1
		16: return m16_deploy(w, hooks)
		17: return m17_deploy(w, hooks)
		18: return 1
		19: return 1
		20: return m20_deploy(w, hooks)
		21: return m21_deploy(w, hooks)
		22: return m22_deploy(w, hooks)
	return 1


## caller: mission 7's two stack bytes (rules.m07_turn), [] leaves them
static func run_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks, caller := []) -> int:
	match w.script_no:
		1: return m01_turn(w, rng, stage, hooks)
		2: return m02_turn(w, rng, stage, hooks)
		3: return m03_turn(w, rng, stage, hooks)
		4: return m04_turn(w, rng, stage, hooks)
		5: return m05_turn(w, rng, stage, hooks)
		6: return m06_turn(w, rng, stage, hooks)
		7: return m07_turn(w, rng, stage, hooks, caller)
		8: return m08_turn(w, rng, stage, hooks, caller[0] if caller.size() == 1 else null)
		9: return m09_turn(w, rng, stage, hooks)
		10: return m10_turn(w, rng, stage, hooks)
		11: return m11_turn(w, rng, stage, hooks)
		12: return m12_turn(w, rng, stage, hooks)
		13: return m13_turn(w, rng, stage, hooks)
		14: return m14_turn(w, rng, stage, hooks)
		15: return m15_turn(w, rng, stage, hooks)
		16: return m16_turn(w, rng, stage, hooks)
		17: return m17_turn(w, rng, stage, hooks)
		18: return m18_turn(w, rng, stage, hooks)
		19: return m19_turn(w, rng, stage, hooks)
		20: return m20_turn(w, rng, stage, hooks)
		21: return m21_turn(w, rng, stage, hooks)
		22: return m22_turn(w, rng, stage, hooks)
	return 0


static func run_speech(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	match w.script_no:
		1: return m01_speech(w, rng, hooks.flight)
		2: return m02_speech(w, rng, hooks)
		3: return m03_speech(w, rng, hooks)
		4: return flight_turn(w, rng, hooks)
		5: return flight_turn(w, rng, hooks)
		6: return flight_turn(w, rng, hooks)
		7: return flight_turn(w, rng, hooks)
		8: return flight_turn(w, rng, hooks)
		9: return flight_turn(w, rng, hooks)
		10: return flight_turn(w, rng, hooks)
		11: return flight_turn(w, rng, hooks)
		12: return flight_turn(w, rng, hooks)
		13: return flight_turn(w, rng, hooks)
		14: return flight_turn(w, rng, hooks)
		15: return flight_turn(w, rng, hooks)
		16: return flight_turn(w, rng, hooks)
		17: return flight_turn(w, rng, hooks)
		18: return flight_turn(w, rng, hooks)
		19: return flight_turn(w, rng, hooks)
		20: return flight_turn(w, rng, hooks)
		21: return m21_speech(w, rng, hooks)
		22: return flight_turn(w, rng, hooks)
	return 0


## the unit menu's entry 11: [1, label address] when the mission has one, else [0, -1]
static func run_menu(w: Pd2World, u: int) -> Array:
	match w.script_no:
		1: return [1, 0x51A020]
		2: return [1, 0x51A368]
		3: return [1, 0x51A4E8]
		4: return [1, 0x51A6B0]
		5: return [1, 0x51A770]
		6: return [1, 0x51A7B8]
		7: return [1, 0x51AB48 if w.ds8(0x50AD6E) & 1 else 0x51AB38]
		8: return m08_menu(w, u)
		9: return [1, 0x51B0F0]
		10: return [1, 0x51BAC0]
		11: return [0, -1]
		12: return [1, 0x51C4E8]
		13: return m13_menu(w, u)
		15: return m15_menu(w, u)
		16: return m16_menu(w, u)
		17: return [1, 0x51D598]
		19: return m19_menu(w, u)
		20: return [1, 0x51E1E8]
		21: return m21_menu(w, u)
		22: return m22_menu(w, u)
	return [0, -1]


static func run_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	match w.script_no:
		1: return m01_command(w, u, hooks)
		2: return m02_command(w, rng, u, hooks)
		3: return m03_command(w, rng, u, hooks)
		4: return m04_command(w, rng, u, hooks)
		5: return m05_command(w, rng, u, hooks)
		6: return m06_command(w, rng, u, hooks)
		7: return m07_command(w, rng, u, hooks)
		8: return m08_command(w, rng, u, hooks)
		9: return m09_command(w, rng, u, hooks)
		10: return m10_command(w, rng, u, hooks)
		11: return 0
		12: return m12_command(w, rng, u, hooks)
		13: return m13_command(w, rng, u, hooks)
		15: return m15_command(w, rng, u, hooks)
		16: return m16_command(w, rng, u, hooks)
		17: return m17_command(w, rng, u, hooks)
		19: return m19_command(w, rng, u, hooks)
		20: return m20_command(w, rng, u, hooks)
		21: return m21_command(w, rng, u, hooks)
		22: return m22_command(w, rng, u, hooks)
	return 0


## the withdraw (table 0x51F038): sets DS:0x50ADF2; false for a script outside the table (1-22)
static func run_scenario(w: Pd2World, rng: Pd2Random, hooks: Hooks = null) -> bool:
	match w.script_no:
		1: w.set_ds8(0x50ADF2, 0x80)
		2: m02_scenario(w, rng)
		3: w.set_ds8(0x50ADF2, m03_end_code(w))
		4: m04_scenario(w, rng)
		5: m05_scenario(w, rng)
		6: w.set_ds8(0x50ADF2, m06_end(w, rng, true))
		7: w.set_ds8(0x50ADF2, m07_end_code(w, rng) & 0xFF)
		8: m08_scenario(w, rng)
		9: m09_scenario(w, rng)
		10: w.set_ds8(0x50ADF2, 0x82)
		11: m11_scenario(w, rng)
		12: m12_scenario(w, rng)
		13: m13_scenario(w, hooks if hooks != null else Hooks.new())
		14: m14_scenario(w, rng)
		15: w.set_ds8(0x50ADF2, m15_code(w))
		16: m16_end_code(w, rng)
		17: w.set_ds8(0x50ADF2, m17_end_code(w, rng))
		18: m18_scenario(w, rng)
		19: w.set_ds8(0x50ADF2, m19_end_code(w, rng, 1))
		20: m20_scenario(w, rng, hooks)
		21: m21_scenario(w)
		22: m22_scenario(w)
		_: return false
	return true


static func run_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	match w.script_no:
		2: return m02_bomb_rule(w, u, hooks)
		4: return m04_bomb_rule(w, u, hooks)
		7: return m07_bomb_rule(w, u, hooks)
		9: return m09_bomb_rule(w, u, hooks)
		10: return m10_bomb_rule(w, u, hooks)
		11: return m11_bomb_rule(w, u, hooks)
		15: return m15_bomb_rule(w, u, hooks)
		16: return m16_bomb_rule(w, u, hooks)
		17: return m17_bomb_rule(w, u, hooks)
		19: return m19_bomb_rule(w, u, hooks)
		20: return m20_bomb_rule(w, u, hooks)
		21: return m21_bomb_rule(w, u, hooks)
	return -1


static func run_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	match w.script_no:
		2: return m02_start(w, rng, hooks)
		4: return m04_start(w, rng, hooks)
		7: return m07_start(w, rng, hooks)
		8: return m08_start(w, rng, hooks)
		9: return m09_start(w, rng, hooks)
		10: return m10_start(w, rng, hooks)
		11: return m11_start(w, rng, hooks)
		12: return m12_start(w, rng, hooks)
		15: return m15_start(w, rng, hooks)
		16: return m16_start(w, rng, hooks)
		17: return m17_start(w, rng, hooks)
		19: return m19_start(w, rng, hooks)
		20: return m20_start(w, rng, hooks)
		21: return m21_start(w, rng, hooks)
	return 0


static func run_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	match w.script_no:
		4: return m04_bomb(w, rng, i, hooks)
		7: return m07_bomb(w, rng, i, hooks)
		9: return m09_bomb(w, rng, i, hooks)
		10: return m10_bomb(w, rng, i, hooks)
		11: return m11_bomb(w, rng, i, hooks)
		15: return m15_bomb(w, rng, i, hooks)
		16: return m16_bomb(w, rng, i, hooks)
		17: return m17_bomb(w, rng, i, hooks)
		19: return m19_bomb(w, rng, i, hooks)
		20: return m20_bomb(w, rng, i, hooks)
		21: return m21_bomb(w, rng, i, hooks)
	return 0


# --- shared helpers --------------------------------------------------------------------

static func static_s16(w: Pd2World, addr: int) -> int:
	var v := w.mem8(addr) | w.mem8(addr + 1) << 8
	return v - 0x10000 if v >= 0x8000 else v


## a load script's copy of exe data (rep movsd)
static func static_copy(w: Pd2World, dst: int, src: int, n: int) -> void:
	var data := PackedByteArray()
	for i in n:
		data.append(w.mem8(src + i))
	for i in n:
		w.mem_write(dst + i, data[i])


## occupant_at (0x46EC80) as the scripts call it: no bounds check (x = -1 reads the row
## before's last hex); outside the layer the game reads other memory (a fault here)
static func occupant_raw(w: Pd2World, x: int, y: int) -> int:
	var i := x + MAP * y
	if i < 0 or i >= MAP * MAP:
		w.fault = "occupant_at outside the layer (%d, %d)" % [x, y]
		return -1
	return w.O[i] - 1


## 0x46EE30: the hex's T byte (t, -1 unchanged) and H byte (h, -1 or 0-128)
static func set_height_tile(w: Pd2World, x: int, y: int, t: int, h: int) -> void:
	if not ((t == -1 or (t >= 0 and t < 0x100)) and (h == -1 or (h >= 0 and h < 0x81))):
		return
	if t != -1:
		w.T[x + MAP * y] = t & 0xFF
	if h != -1:
		w.H[x + MAP * y] = h & 0xFF


## 0x43BD20: active units whose status is side
static func count_side_active(w: Pd2World, side: int) -> int:
	var n := 0
	for k in mini(w.units.size() / 55, 254):
		if w.active(k) and w.sb(k, 0x36) == side:
			n += 1
	return n


## 0x4DDC80: rounds of ammunition a held by units 0-63 whose crew has +2 < 3 and +4 not
## after DS:0x50AD92, plus the stock; above 0xFF the low byte reads 0xFF
static func owned_ammo(w: Pd2World, a: int) -> int:
	var n := 0
	var t := w.ds16(0x50AD92)
	for c in 64:
		if w.crew[c * 16 + 2] < 3 and Flight.s16(w.crew[c * 16 + 4] | w.crew[c * 16 + 5] << 8) <= t:
			for i in 12:
				if w.ub(c, 0x1B + 2 * i) == a:
					n += 1
	n += w.mem8(0x5066D4 + a)
	return n | 0xFF if n > 0xFF else n


## the inits' word write at DS:0x506651
static func set_506651(w: Pd2World, v: int) -> void:
	w.ds_506651 = v & 0xFF
	if not w.head.is_empty():
		w.head[0x1A] = v >> 8 & 0xFF


## 0x471000 / 0x471020: crew c's +6 |= bit
static func mark_crew(w: Pd2World, c: int, bit: int) -> void:
	var a := 0x506734 + 16 * Pd2World.s8(c) + 6
	w.mem_write(a, w.mem8(a) | bit)


## 0x417410 at (x, y) unless skipped: [code, skip]; its end empties the hex of a unit at
## condition 0 unless the player skipped it
static func blast(w: Pd2World, hooks: Hooks, x: int, y: int, skip: bool) -> Array:
	if skip:
		return [0, true]
	var r := hooks.blast(x, y)
	if r in AI_ABORT:
		return [r, skip]
	if r == 0x80000:
		return [0, true]
	Turn.explosion_clear(w, x, y, hooks.options)
	return [0, false]


static func ds_or(w: Pd2World, addr: int, bit: int) -> void:
	w.set_ds8(addr, w.ds8(addr) | bit)


## 0x428D80, "set explosives" (rules.lay_explosive): u lays its pocket p round on its hex.
## Returns 1 when laid (the caller charges ap), 0, or an abort code.
static func lay_explosive(w: Pd2World, u: int, p: int, ap: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < ap:
		var res := hooks.line(0x1E9, [ap])
		return res if res in AI_ABORT else 0
	var a := w.pocket_ammo(u, p)
	if a >= 96:
		w.fault = "lay_explosive: no round in the pocket"
		return 0
	if w.ammo(a, 8) & 0x20:
		var res := hooks.prompt(0x1BD, [ap])
		if res in AI_ABORT:
			return res
		if res != 0:
			return 0
		var q := w.pos(u)
		if q.x + MAP * q.y < 0 or q.x + MAP * q.y >= MAP * MAP:
			w.fault = "lay_explosive: a mine off the layer"     # (the game writes past the layer)
			return 0
		_take_round(w, u, p)
		w.F[q.x + MAP * q.y] |= (2 if w.sb(u, 0x36) > 2 else 1) << 6
		return 1
	var v := run_bomb_rule(w, u, hooks)
	if v in AI_ABORT:
		return v
	if v == -1:
		var res := hooks.prompt(0x1EA, [ap])
		if res in AI_ABORT:
			return res
		if res != 0:
			return 0
		var f := hooks.fuse(0x1EB, 1)
		if f in AI_ABORT:
			return f
		if f == -2:
			return 0
		_take_round(w, u, p)
		for i in 15:
			if not w.on_map(Pd2World.s8(w.bombs[4 * i]), Pd2World.s8(w.bombs[4 * i + 1])):
				w.bombs[4 * i] = w.ub(u, 9)
				w.bombs[4 * i + 1] = w.ub(u, 10)
				w.bombs[4 * i + 2] = (f + 1) & 0xFF
				w.bombs[4 * i + 3] = 0xFF
				break
		return 1
	if v == -2:
		return 0
	var f := -1
	var flag := v - 0x14
	if v < 0x15:
		f = hooks.fuse(0x1EB, 1)
		if f in AI_ABORT:
			return f
		flag = v
	if f == -2:
		return 0
	_take_round(w, u, p)
	for i in 15:
		var x := Pd2World.s8(w.bombs[4 * i])
		var y := Pd2World.s8(w.bombs[4 * i + 1])
		if x == -1 or x < 0 or x > 0x47 - (y & 1) or y < 0 or y > 0x47:
			w.bombs[4 * i] = w.ub(u, 9)
			w.bombs[4 * i + 1] = w.ub(u, 10)
			w.bombs[4 * i + 2] = 0xFF if f == -1 else (f + 1) & 0xFF
			w.bombs[4 * i + 3] = flag & 0xFF
			break
	return 1


static func _take_round(w: Pd2World, u: int, p: int) -> void:
	var k := 0x1C + 2 * p
	var c := w.pocket_count(u, p)
	w.setb(u, k, (w.ub(u, k) & 0xC0) | ((c - 1) & 0x3F))
	if w.pocket_count(u, p) == 0:
		w.setb(u, 0x1B + 2 * p, 0xFF)


# --- mission 2 (script 2, PD2 chunk 1: the two bridges; rules.m02_*) ----------------------

const M02_POINTS := 0x517F3C


static func m02_load(w: Pd2World) -> void:
	static_copy(w, 0x51A0A8, 0x51A128, 0x80)
	static_copy(w, 0x51A1A8, 0x51A1C8, 0x20)
	static_copy(w, 0x51A1E8, 0x51A268, 0x80)
	static_copy(w, 0x51A2E8, 0x51A328, 0x40)


static func m02_init(w: Pd2World) -> int:
	for p in [[0x50AD99, 14], [0x50AD9D, 14], [0x50ADA1, 14], [0x50AD95, 8], [0x50AD97, 7],
			[0x50AD9B, 7], [0x50AD9F, 8], [0x50ADA3, 9], [0x50ADA5, 0], [0x50ADA7, 3],
			[0x50ADA9, 0], [0x50ADAB, 4], [0x50ADAD, 0], [0x50ADAF, 5]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51A048 + i)
		w.ds[0xD1 + i] = w.mem8(0x51A068 + i)
	var n := owned_ammo(w, 0xC) & 0xFF
	if n < 10:
		w.mem_write(0x5066E0, w.mem8(0x5066E0) + 10 - n)
	set_506651(w, 99)
	return 0


static func m02_objective(w: Pd2World) -> int:
	var landed := false
	for grp in [0, 2, 4]:
		if g(w, grp, 0x21) & 0xF in [2, 3]:
			landed = true
	if not landed:
		return 0x10A
	for grp in range(12, 20):
		if g(w, grp, 0x21) & 0xF == 4:
			return -1
	return 0x10B


static func m02_deploy(w: Pd2World, hooks: Hooks) -> int:
	var formed := false
	for grp in [0, 2, 4]:
		if g(w, grp, 5) and g(w, grp, 0x21) & 0xF in [2, 3]:
			formed = true
	if not formed:
		return DEPLOY_RESULT.get(hooks.end_dialog(0x12C), 0)
	for grp in range(12, 20):
		if g(w, grp, 0x21) & 0xF == 4 and g(w, grp, 5):
			for i in 16:
				var m := g(w, grp, 6 + i)
				if m != 0xFF and Pd2World.s8(table_byte(w, 55 * m + 0xC)) != -1:
					return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x12D), 0)


static func flight_turn(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var r: Variant = hooks.flight_turn()
	if r != null:
		return int(r)
	return Flight.flight_turn(w, rng, hooks.flight)


static func m02_speech(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if not w.ds8(0x50AD70) & 1:
		for grp in 20:
			if g(w, grp, 0x21) & 0xF0 == 0x60 and g(w, grp, 2) & 0x30 == 0x20:
				w.set_ds8(0x50ADF1, 1)
				ds_or(w, 0x50AD70, 1)
				break
	return flight_turn(w, rng, hooks)


static func m02_blow(w: Pd2World, b: int, live: int, hooks: Hooks) -> int:
	var res := script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	ds_or(w, 0x50AD78, 0x40 if b == 0 else 0x80)
	var c := Vector2i(0x16, 0x12) if b == 0 else Vector2i(0xD, 0x37)
	res = hooks.blast_start(c.x, c.y)
	if res in AI_ABORT:
		return res
	var skip := res == 0x80000
	for i in 16:
		var x := static_s16(w, 0x51A1E8 + 0x40 * b + 4 * i)
		var y := static_s16(w, 0x51A1EA + 0x40 * b + 4 * i)
		if live == 1 and i < 8:
			var bl := blast(w, hooks, x, y, skip)
			skip = bl[1]
			if bl[0]:
				return bl[0]
			for _j in 2:
				var o := occupant_raw(w, x, y)
				if o != -1:
					Action.destroy(w, o)
					w.setb(o, 0, w.ub(o, 0) | 1)
					w.setb(o, 0xD, 0)
		set_height_tile(w, x, y, static_s16(w, 0x51A2E8 + 4 * i), static_s16(w, 0x51A2EA + 4 * i))
	res = hooks.blast_close()
	return res if res in [0x10000, 0x20000] else 0


static func _m02_points_set(w: Pd2World, b: int) -> int:
	var n := 0
	for i in 6:
		if w.ds8(0x50AD51 + 12 * b + 2 * i) & 0xF == 1:
			n += 1
	return n


static func _m02_end_code(w: Pd2World) -> int:
	var f := w.ds8(0x50AD78)
	if f & 0x40 and f & 0x80:
		return 0x80
	if not f & 0x40 and not f & 0x80:
		return 0x82
	return 0x83


static func m02_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var n_units := mini(w.units.size() / 55, 254)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if count_side_active(w, 0):
			for b in 2:
				if _m02_points_set(w, b) > 2:
					var res := hooks.scroll(0x16, 0x12) if b == 0 else hooks.scroll(0xD, 0x37)
					if res in AI_ABORT:
						return res
					res = hooks.dialog(0xA8, [], 2)
					if res in AI_ABORT:
						return res
					if res == 0:
						for i in 6:
							var a := 0x50AD51 + 12 * b + 2 * i
							var x := static_s16(w, M02_POINTS + 24 * b + 4 * i)
							var y := static_s16(w, M02_POINTS + 24 * b + 4 * i + 2)
							w.set_ds8(a, w.ds8(a) & 0xF2 | 2)
							for j in 15:
								if Pd2World.s8(w.bombs[4 * j]) == x and Pd2World.s8(w.bombs[4 * j + 1]) == y:
									w.bombs[4 * j] = 0xFF
									break
						res = m02_blow(w, b, 1, hooks)
						if res in AI_ABORT:
							return res
		var res := m02_speech(w, rng, hooks)
		if res in AI_ABORT:
			return res
	elif stage == 1:
		for grp in range(12, 20):
			var f := g(w, grp, 2)
			if not (g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60 and f & 0x30 == 0x20 and f & 0xC0 == 0x80):
				continue
			var cnt := g(w, grp, 0x20)
			if cnt != 1 and cnt != 2:
				continue
			var res := hooks.box(0xAC if cnt == 2 else 0xAD, [["sign", g(w, grp, 1)]], 1)
			if res in AI_ABORT:
				return res
			if res == 0:
				var v := w.ds8(0x50AD75)
				if v & 0xF < 0xF:
					w.set_ds8(0x50AD75, v ^ ((v + 1) ^ v) & 0xF)
				if cnt == 1:
					set_g(w, grp, 0x20, 2)
			else:
				set_g(w, grp, 0x20, 0)
				set_g(w, grp, 2, g(w, grp, 2) & 0x3F | 0x40)
		var nib := w.ds8(0x50AD75) & 0xF
		if nib == 2 or nib == 4:
			var pairs := [[0x19, 8], [0x1A, 7]] if nib == 2 else [[0x1B, 8], [0x1C, 7]]
			for p in pairs:
				var t: int = (w.mission_turn + p[1]) & 0xFFFF
				set_g(w, p[0], 0x1D, t & 0xFF)
				set_g(w, p[0], 0x1E, t >> 8)
		var n20 := 0
		var n30 := 0
		var nle := 0
		for grp in range(12, 20):
			if g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60:
				var s := g(w, grp, 2) & 0x30
				if s == 0x30:
					n30 += 1
				if s <= 0x20:
					nle += 1
					if s == 0x20:
						n20 += 1
		var alive := 0
		for k in n_units:
			var f0 := w.ub(k, 0)
			if w.ub(k, 0x36) == 0 and f0 & 4 and w.ub(k, 0xD) and not f0 & 1 and w.ub(k, 9) != 0xFF:
				alive += 1
		var none_left := n20 == 0 and alive == 0
		if none_left:
			for grp in [0, 2, 4]:
				if not (g(w, grp, 2) & 0x30 or not g(w, grp, 5)):
					none_left = false
		var end := none_left
		if n30 != 0:
			if alive == 0:
				end = true if n20 == 0 else none_left
			else:
				end = true if nle == 0 else none_left
		if end:
			for k in n_units:
				if w.ub(k, 0x36) != 0 and not w.ub(k, 0) & 4:
					continue
				if w.ub(k, 9) == 0xFF or w.ub(k, 0xC) == 0xFF:
					if w.ub(k, 0x33) == w.ub(k, 0x34) and w.ub(k, 0x33) != 0xFF:
						w.setb(k, 0, w.ub(k, 0) | 1)
						w.setb(k, 0xD, 0)
						w.setb(k, 0x33, 0xFF)
						w.setb(k, 0x34, 0xFF)
				else:
					w.setb(k, 0, w.ub(k, 0) | 2)
					mark_crew(w, w.ub(k, 0xB), 1)
			w.set_ds8(0x50ADF2, _m02_end_code(w))
	if not w.ds16(0x50AD4E) & 1:
		group_scan(w)
		var v := rng.roll(3) & 0xFFFF
		if v != 2:
			for i in 16:
				var k := 0x38 + i
				w.mem_write(UNITS_ADDR + 55 * k + 9, w.mem8(0x51A0A8 + 0x40 * v + 4 * i))
				w.mem_write(UNITS_ADDR + 55 * k + 0xA, w.mem8(0x51A0AA + 0x40 * v + 4 * i))
				var f := w.mem8(UNITS_ADDR + 55 * k + 5)
				w.mem_write(UNITS_ADDR + 55 * k + 5, (w.mem8(0x51A1A8 + 0x10 * v + i) ^ f) & 7 ^ f)
		var res := speech_window(w, rng, hooks)
		if res in AI_ABORT:
			return res
		w.set_ds16(0x50AD4E, w.ds16(0x50AD4E) | 1)
	return 0


const UNITS_ADDR := 0x506C93


static func m02_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.ub(u, 0x34) != 0xFF:
		return {-3: 0x20000, -2: 0x40000, -1: 0x10000}.get(hooks.line(0xAE), 0)
	var ok := false
	for grp in range(12, 20):
		var f := g(w, grp, 2)
		if g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60 and f & 0x30 == 0x20 and f & 0xC0 == 0x80:
			ok = true
	if not ok:
		var res := hooks.message(0xA9)
		return res if res in AI_ABORT else 0
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var found := -1
	for h in Ai.spiral(x, y, 2):
		var o := occupant_raw(w, h.x, h.y)
		if w.fault != "":
			return 0
		if o != -1 and w.sb(o, 0xC) == 0xC:
			found = o
			break
	if found == -1:
		var res := hooks.message(0xAA)
		return res if res in AI_ABORT else 0
	var res := hooks.box(0xAB, [], 0)
	if res in AI_ABORT:
		return res
	if res == 0:
		return 0
	res = script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	res = hooks.blast_start(x, y)                 # (its skip is not looked at)
	if res in AI_ABORT:
		return res
	var bl := blast(w, hooks, x, y, false)
	if bl[0]:
		return bl[0]
	Action.take_off_map(w, u)                     # 0x47FFA0
	res = hooks.blast_close()
	if res in [0x10000, 0x20000]:
		return res
	w.setb(u, 0x34, found & 0xFF)
	w.setb(u, 0x33, found & 0xFF)
	return -1


static func m02_scenario(w: Pd2World, rng: Pd2Random) -> int:
	for k in mini(w.units.size() / 55, 254):
		if w.sb(k, 0x36) >= 3 or not w.ub(k, 0) & 4:
			continue
		var c := w.sb(k, 0xB)
		var qa := 0x506734 + 16 * c
		if not w.mem8(qa + 6) & 3:
			if w.ub(k, 0x33) == w.ub(k, 0x34) and w.ub(k, 0x33) != 0xFF:
				if not w.ub(k, 0) & 1:
					w.setb(k, 0, w.ub(k, 0) | 1)
					var b := w.ub(k, 0x34)
					w.setb(k, 0xD, 0)
					if b != 0xFF:
						var gb := 0x50A35C + 35 * b
						if (w.mem8(gb + 2) & 0x30 != 0x30 or w.mem8(gb + 0x16) != 0xFF) and (rng.roll(100) & 0xFFFF) & 1 == 0:
							mark_crew(w, c, 2)
			else:
				mark_crew(w, c, 1)
				if not w.ub(k, 0) & 1:
					if (rng.roll(100) & 0xFFFF) & 1 == 0:
						w.setb(k, 0, w.ub(k, 0) | 1)
						w.setb(k, 0xD, 0)
					else:
						w.setb(k, 0, w.ub(k, 0) | 2)
		var gb2 := 0x50A35C + 35 * w.mem8(qa + 5)
		if w.mem8(gb2 + 0x21) & 0xF0 == 0x60 and w.mem8(gb2 + 2) & 0x30 == 0x30 and w.mem8(gb2 + 0x16) != 0xFF:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
			if (rng.roll(100) & 0xFFFF) & 1 == 0:
				mark_crew(w, c, 2)
	w.set_ds8(0x50ADF2, _m02_end_code(w))
	return 0


static func m02_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var i := -1
	for j in 15:
		if static_s16(w, M02_POINTS + 4 * j) == x and static_s16(w, M02_POINTS + 4 * j + 2) == y:
			i = j
			break
	if i == -1:
		return -1
	var b := 0 if i < 6 else 1
	var n := _m02_points_set(w, b)
	if w.ds8(0x50AD78) & (0x40 if b == 0 else 0x80):
		var res := hooks.message(0xA7)
		return res if res in AI_ABORT else -2
	var res := hooks.message(0xA1, [n, 3 - n]) if n < 3 else hooks.message(0xA2, [n])
	if res in AI_ABORT:
		return res
	var a := 0x50AD51 + 2 * i
	var st := w.mem8(a) & 0xF
	if st == 0:
		res = hooks.dialog(0xA3, [], 2)
		if res in AI_ABORT:
			return res
		if res != 0:
			return -2
		w.mem_write(a, w.mem8(a) & 0xF1 | 1)
		res = hooks.message(0xA4, [2 - n]) if n < 2 else hooks.message(0xA5)
		if res in AI_ABORT:
			return res
		return i + 0x15
	if st != 1:
		return -2
	res = hooks.message(0xA6)
	return res if res in AI_ABORT else -2


static func m02_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if w.ds8(0x50AD51) & 0xF == 2:
		m02_blow(w, 0, 0, hooks)
	if w.ds8(0x50AD5D) & 0xF == 2:
		m02_blow(w, 1, 0, hooks)
	return 0


# --- shared by the capture-and-escape missions (rules.speech_arrival ...) ----------------

## one group's arrival scene in a speech hook: null when nothing happened, else 0 or an
## abort code; lines = [normal, pair first, pair second, other nibble]
static func speech_arrival(w: Pd2World, rng: Pd2Random, hooks: Hooks, grp: int, flag: int,
		other: int, other_flag: int, lines: Array, table: int) -> Variant:
	var arr := Flight.s16(g(w, grp, 0x1D) | g(w, grp, 0x1E) << 8)
	if w.ds8(flag) & 1 or arr > w.mission_turn or not g(w, grp, 5):
		return null
	ds_or(w, flag, 1)
	var R := func(o: int) -> int: return Flight.gb(w, grp, o)
	var face: Variant = Flight._radio_speaker(w, rng, R)[1]
	var steps := []
	if g(w, grp, 0x21) & 0xF == 0:
		if g(w, other, 5) and g(w, other, 0x21) & 0xF == 1 and w.ds8(other_flag) & 1:
			steps = [["face", 3, 0x3A, null], ["say", lines[1], 0x3A], ["face", face, 0xB, null], ["say", lines[2], 0xB]]
		else:
			steps = [["face", face, 0x1A, 0], ["face", 0xC, 0x1A, 1], ["say", lines[0], 0x1A]]
	else:
		steps = [["face", face, 0x1A, 0], ["face", 0xC, 0x1A, 1], ["say", lines[3], 0x1A]]
	for st in steps:
		var res: int
		if st[0] == "say":
			var args: Variant = st[3] if st.size() > 3 else []
			res = hooks.flight.radio_say(st[1], args.call() if args is Callable else args, st[2])
		else:
			res = Flight._radio_face(w, hooks.flight, st[1], st[2], st[3])
		if res in AI_ABORT:
			hooks.flight.radio_close(-1)
			return res
	hooks.flight.radio_close(-1)
	var n := 0
	for i in 16:
		var k := g(w, grp, 6 + i)
		if k != 0xFF:
			w.mem_write(UNITS_ADDR + 55 * k + 9, w.mem8(table + 4 * n))
			w.mem_write(UNITS_ADDR + 55 * k + 0xA, w.mem8(table + 4 * n + 2))
			n += 1
	return 0


static func place_groups_at_camera(w: Pd2World, groups := [0, 2]) -> void:
	var px := w.ds8(0x50AD95)
	var py := w.ds8(0x50AD97)
	for grp in groups:
		for f in [G_X, G_PREV_X, G_TARGET_X]:
			set_g(w, grp, f, px)
			set_g(w, grp, f + 1, py)
		set_g(w, grp, G_F28, 0)
		set_g(w, grp, G_F34, 0)


## 0x4DE1F0: does any unit 0-253 carry k?
static func carried_by_any(w: Pd2World, k: int) -> bool:
	for i in mini(w.units.size() / 55, 254):
		if w.ub(i, 0x34) == k:
			return true
	return false


static func smoke_anywhere(w: Pd2World) -> bool:
	for i in MAP * MAP:
		if w.F[i] & 1:
			return true
	return false


## M1 ("Fix bugs"): a building (terrain type 7 or 8) on the unit's hex or beside it
static func building_near(w: Pd2World, x: int, y: int) -> bool:
	for p in Ai.spiral(x, y, 1):
		if w.on_map(p.x, p.y) and w.terrain[w.T[p.x + MAP * p.y]] in [7, 8]:
			return true
	return false


## the capture missions' building test (rules.spiral_terrain_quirk)
static func spiral_terrain_quirk(w: Pd2World, x: int, y: int) -> bool:
	if w.fix_bugs:
		return building_near(w, x, y)
	var flat := []
	for p in Ai.spiral(x, y, 1):
		flat.append(p.x)
		flat.append(p.y)
	for k in flat.size() / 2 - 1:
		var v: int = flat[k + 1] & 0xFFFFFFFF
		var i := (Flight.s16(v >> 16 & 0xFFFF) * 0x48 + Flight.s16(v & 0xFFFF)) & 0xFFFF
		if i >= MAP * MAP:
			w.fault = "spiral quirk: T past the layer"
			return false
		if w.terrain[w.T[i]] in [7, 8]:
			return true
	return false


# --- mission 3 (script 3, PD2 chunk 2: a capture and an escape; rules.m03_*) -------------

static func m03_load(w: Pd2World) -> void:
	static_copy(w, 0x51A418, 0x51A450, 0x38)
	static_copy(w, 0x51A488, 0x51A4A0, 0x18)
	static_copy(w, 0x51A4B8, 0x51A4D0, 0x18)


static func m03_init(w: Pd2World) -> int:
	w.set_ds16(0x50AD95, 5)
	w.set_ds16(0x50AD97, 0xD)
	for a in range(0x50AD99, 0x50ADB1, 2):
		w.set_ds16(a, 0)
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x524180 + i)
		w.ds[0xD1 + i] = w.mem8(0x5241A0 + i)
	for c in 64:
		var rec := Pd2World.s8(w.crew[c * 16 + 15])
		if rec >= 0:
			for i in 8:
				w.mem_write(0x506B39 + 13 * rec + i, 0)
	set_506651(w, 0xA8)
	return 0


static func m03_objective(w: Pd2World) -> int:
	return -1 if g(w, 0, 0x21) & 0xF == 0 or g(w, 2, 0x21) & 0xF == 0 else 0x10A


static func m03_deploy(w: Pd2World, hooks: Hooks) -> int:
	for grp in [0, 2]:
		if g(w, grp, 0x21) & 0xF == 0 and g(w, grp, 5):
			return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x12B), 0)


static func m03_speech(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var res := flight_turn(w, rng, hooks)
	if res in AI_ABORT:
		return res
	for p in [[0, 0x50AD76, 2, 0x50AD78, [0xA3, 0xA1, 0xA2, 0xA4], 0x51A488],
			[2, 0x50AD78, 0, 0x50AD76, [0xAE, 0xA1, 0xAD, 0xA4], 0x51A4B8]]:
		var r: Variant = speech_arrival(w, rng, hooks, p[0], p[1], p[2], p[3], p[4], p[5])
		if r != null and int(r) in AI_ABORT:
			return int(r)
	return 0


static func m03_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 0x14:
		var res := hooks.message(0xA9)
		return res if res in AI_ABORT else 0
	var res := hooks.dialog(0xA5, [], 2)
	if res in AI_ABORT:
		return res
	if res != 0:
		return 0
	var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
	var f := w.ds8(0x50AD7A)
	if not f & 1 and (p == Vector2i(0x33, 0x35) or p == Vector2i(0x34, 0x35)):
		res = hooks.message(0xA6)
		if res in AI_ABORT:
			return res
		w.setb(u, 0xE, (w.ub(u, 0xE) - 0x14) & 0xFF)
		w.set_ds8(0x50AD7A, (w.ub(u, 0xB) & 0x1F) << 1 | (f & 0xC1) | 1)
		return 0
	var m := 0
	if (not f & 1 and not f & 0x80 and p == Vector2i(0x2F, 0x18)) or p == Vector2i(0x2E, 0x18):
		w.set_ds8(0x50AD7A, f | 0x80)
		m = 0xAC
	elif spiral_terrain_quirk(w, p.x, p.y):
		m = 0xA7
	else:
		res = hooks.message(0xA8)
		return res if res in AI_ABORT else 0
	res = hooks.message(m)
	if res in AI_ABORT:
		return res
	w.setb(u, 0xE, (w.ub(u, 0xE) - 0x14) & 0xFF)
	return 0


static func m03_end_code(w: Pd2World) -> int:
	var f := w.ds8(0x50AD7A)
	if not f & 1:
		return 0x83 if f & 0x80 else 0x82
	return 0x80 if not w.ub(f >> 1 & 0x1F, 0) & 1 else 0x82


static func m03_casualties(w: Pd2World, rng: Pd2Random) -> void:
	for k in mini(w.units.size() / 55, 254):
		if w.sb(k, 0x36) >= 3 or not w.ub(k, 0) & 4:
			continue
		var c := w.ub(k, 0xB)
		if w.ub(k, 9) == 0xFF and not carried_by_any(w, k):
			if w.ub(k, 0) & 1 and (rng.roll(100) & 0xFFFF) & 3 != 2:
				mark_crew(w, c, 2 if (rng.roll(100) & 0xFFFF) & 1 == 0 else 1)
		elif (rng.roll(100) & 0xFFFF) & 3 != 2:
			if (rng.roll(100) & 0xFFFF) & 1 == 0:
				w.setb(k, 0, w.ub(k, 0) | 1)
				w.setb(k, 0xD, 0)
				if (rng.roll(100) & 0xFFFF) & 3 != 2:
					mark_crew(w, c, 2 if (rng.roll(100) & 0xFFFF) & 1 == 0 else 1)
			else:
				w.setb(k, 0, w.ub(k, 0) | 2)
				mark_crew(w, c, 2)


static func m03_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var n_units := mini(w.units.size() / 55, 254)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if not w.ds16(0x50AD6E) & 1:
			if not w.ds16(0x50AD74) & 1:
				var live := []
				for i in 15:
					if Pd2World.s8(w.bombs[4 * i]) != -1 and Pd2World.s8(w.bombs[4 * i + 2]) < 2:
						live.append(i)
				if not live.is_empty():
					w.set_ds16(0x50AD6E, w.ds16(0x50AD6E) | 1)
					w.set_ds16(0x50AD74, w.ds16(0x50AD74) | 1)
					w.set_ds8(0x50ADF1, 1)
					for u in n_units:
						var st := w.sb(u, 0x36)
						if st > 2 and st < 6 and w.ub(u, 0xD) and w.ub(u, 3) & 0xF0 == 0x10:
							var b: int = live[rng.roll(live.size()) & 0xFFFF]
							w.setb(u, 7, w.bombs[4 * b])
							w.setb(u, 8, w.bombs[4 * b + 1])
			if not w.ds16(0x50AD6E) & 1 and not w.ds16(0x50AD74) & 1:
				var fit := 0
				var hurt := 0
				var enemies := 0
				var seen := false
				for u in n_units:
					var c := w.ub(u, 0xD)
					var fl := w.ub(u, 0)
					if w.sb(u, 0x36) < 3:
						if c == 100 and not fl & 1 and fl & 4:
							fit += 1
						if c and w.ub(u, 9) != 0xFF and fl & 0x10 and fl & 4:
							seen = true
							if c != 100:
								hurt += 1
					elif c and w.ub(u, 9) != 0xFF:
						enemies += 1
						if c != 100:
							hurt += 1
				var shots := 0
				for c in 64:
					shots = crew_shots(w, c)
					if shots:
						break
				if fit < 5 or seen or smoke_anywhere(w) or enemies < 0x20 or hurt or shots:
					w.set_ds8(0x50ADF1, 1)
					w.set_ds16(0x50AD74, w.ds16(0x50AD74) | 1)
		var res := m03_speech(w, rng, hooks)
		if res in AI_ABORT:
			return res
	elif stage == 1 and w.ds8(0x50AD7A) & 1:
		var exits := []
		for i in 14:
			exits.append(Vector2i(static_s16(w, 0x51A418 + 4 * i), static_s16(w, 0x51A41A + 4 * i)))
		for u in n_units:
			if w.ub(u, 0xD) and w.ub(u, 9) != 0xFF and w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4:
				var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
				if p in exits:
					var res := hooks.scroll(p.x, p.y)
					if res in AI_ABORT:
						return res
					res = hooks.dialog(0xAA, [w.ucrew(u, 0)], 2)
					if res in AI_ABORT:
						return res
					if res == 0:
						if w.ub(u, 0x34) == 0xFF:
							Action.take_off_map(w, u)
						else:
							res = hooks.message(0xAB)
							if res in AI_ABORT:
								return res
	if not w.ds16(0x50AD4E) & 1:
		group_scan(w)
		place_groups_at_camera(w)
		var res := speech_window(w, rng, hooks)
		if res in AI_ABORT:
			return res
		w.set_ds16(0x50AD4E, w.ds16(0x50AD4E) | 1)
	for u in n_units:
		if w.ub(u, 0xD) and w.sb(u, 0x36) <= 2 and w.ub(u, 0) & 4 and w.ub(u, 9) != 0xFF:
			return 0
	for grp in [0, 2, 4]:
		if g(w, grp, 5) and not g(w, grp, 2) & 0x30 and not w.ds8(0x50AD7A) & 1:
			return 0
	m03_casualties(w, rng)
	w.set_ds8(0x50ADF2, m03_end_code(w))
	return 0


# --- helpers of the later missions (rules.group_of_member ...) ----------------------------

## 0x4DE240: the first group 0-63 with members that lists k, or -1
static func group_of_member(w: Pd2World, k: int) -> int:
	for grp in 64:
		if g(w, grp, 5):
			for i in 16:
				if g(w, grp, 6 + i) == k:
					return grp
	return -1


## a 5-bit counter in bits 1-5 of a DS byte: + 1 while below cap
static func count5(w: Pd2World, addr: int, cap: int) -> void:
	var v := w.ds8(addr)
	if v & 0x3E < cap:
		w.set_ds8(addr, v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)


## the 64 pairs at DS:0x50DC78: (n, 1), n running 0x27-0x3D and round again
static func fill_support_list(w: Pd2World) -> void:
	var n := 0x27
	for i in 64:
		w.mem_write(0x50DC78 + 2 * i, n)
		w.mem_write(0x50DC79 + 2 * i, 1)
		n += 1
		if n == 0x3E:
			n = 0x27


## a run of radio windows: [kind, a, code, slot or args, checked]; the windows close in any
## case. Returns 0 or the first checked abort code.
static func radio_lines(w: Pd2World, hooks: Hooks, steps: Array) -> int:
	for st in steps:
		var res: int
		if st[0] == "face":
			res = Flight._radio_face(w, hooks.flight, st[1], st[2], st[3])
		else:
			res = hooks.flight.radio_say(st[1], st[3], st[2])
		if st[4] and res in AI_ABORT:
			hooks.flight.radio_close(-1)
			return res
	hooks.flight.radio_close(-1)
	return 0


static func line_code(res: int) -> int:
	return {-3: 0x20000, -2: 0x40000, -1: 0x10000}.get(res, 0)


static func on_map_unit(w: Pd2World, k: int) -> bool:
	return w.ub(k, 0xD) != 0 and w.ub(k, 9) != 0xFF


# --- mission 4 (script 4, PD2 chunk 3: the breakout and four demolitions; rules.m04_*) ----

const M04_SITES := [[0x51A560, 8, 0x50AD50], [0x51A5B0, 9, 0x50AD52], [0x51A610, 8, 0x50AD54], [0x51A660, 8, 0x50AD56]]


static func m04_load(w: Pd2World) -> void:
	static_copy(w, 0x51A560, 0x51A588, 40)
	static_copy(w, 0x51A5B0, 0x51A5E0, 45)
	static_copy(w, 0x51A610, 0x51A638, 40)
	static_copy(w, 0x51A660, 0x51A688, 40)


static func m04_init(w: Pd2World) -> int:
	for p in [[0x50AD95, 7], [0x50AD97, 7], [0x50AD9B, 9], [0x50AD99, 14], [0x50AD9D, 14],
			[0x50ADA3, 14], [0x50AD9F, 11], [0x50ADA1, 11], [0x50ADA5, 0], [0x50ADA7, 0],
			[0x50ADA9, 0], [0x50ADAB, 0], [0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51A528 + i)
		w.ds[0xD1 + i] = w.mem8(0x5241D0 + i)
	set_506651(w, 0x84)
	return 0


static func m04_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var n := w.ds8(0x50AD78) >> 1 & 0x1F
	var res := hooks.message(0xA1, [n, 0x15 - n])
	return res if res in AI_ABORT else 0


static func m04_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
	if p in [Vector2i(0x3E, 0x36), Vector2i(0x3D, 0x37), Vector2i(0x3D, 0x38)]:
		return 1
	if p in [Vector2i(0x12, 0x44), Vector2i(0x12, 0x45)]:
		return 2
	if p in [Vector2i(0x11, 0x3A), Vector2i(0x10, 0x3B), Vector2i(0x10, 0x3C)]:
		return 3
	if p in [Vector2i(0x27, 0x12), Vector2i(0x26, 0x13), Vector2i(0x26, 0x14)]:
		return 4
	return -1


static func _m04_break(w: Pd2World, site: int) -> void:
	var t: Array = M04_SITES[site]
	for i in int(t[1]):
		var a: int = t[0] + 5 * i
		set_height_tile(w, static_s16(w, a), static_s16(w, a + 2), w.mem8(a + 4), 0x1E)


static func m04_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var site := w.mem8(0x50AC1F + 4 * i)
	if site >= 1 and site <= 4:
		_m04_break(w, site - 1)
		ds_or(w, M04_SITES[site - 1][2], 1)
	return 0


static func m04_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for s in 4:
		if w.ds8(0x50AD50 + 2 * s) & 1:
			m04_bomb(w, rng, s + 1, hooks)
	if w.ds8(0x50AD70) & 1:
		fill_support_list(w)
	for s in 4:
		if w.ds8(M04_SITES[s][2]) & 1:
			_m04_break(w, s)
	return 0


static func m04_fates(w: Pd2World, rng: Pd2Random, code: int) -> void:
	if not code in [0x80, 0x82, 0x83]:
		return
	for grp in 20:
		if not g(w, grp, 5):
			continue
		for i in 16:
			var m := g(w, grp, 6 + i)
			if m == 0xFF:
				continue
			var base := UNITS_ADDR + 55 * m
			var dead := w.mem8(base) & 1
			var c := w.mem8(base + 0xB)
			if code == 0x82:
				if not dead:
					if (rng.roll(100) & 0xFFFF) & 1 == 0:
						if (rng.roll(100) & 0xFFFF) & 1 == 0:
							w.mem_write(base, w.mem8(base) | 2)
							mark_crew(w, c, 1)
						else:
							w.mem_write(base, w.mem8(base) | 1)
							w.mem_write(base + 0xD, 0)
							mark_crew(w, c, 2 if (rng.roll(100) & 0xFFFF) & 1 else 1)
				elif (rng.roll(100) & 0xFFFF) & 1 == 0:
					mark_crew(w, c, 1 if (rng.roll(100) & 0xFFFF) & 1 == 0 else 2)
			elif dead and (rng.roll(100) & 0xFFFF) % 3 == 1:
				mark_crew(w, c, 2)


static func _drawn_group(w: Pd2World, rng: Pd2Random) -> int:
	var grp := rng.roll(3) & 0xFFFF
	while not g(w, 2 * grp, 5):
		grp = rng.roll(3) & 0xFFFF
	return 2 * grp


static func m04_escaped(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if g(w, 0, 5) + g(w, 2, 5) + g(w, 4, 5):
		var grp := _drawn_group(w, rng)
		var res := radio_lines(w, hooks, [["face", 5, 0x3A, null, true],
				["say", 0xA2, 0x3A, [["sign", g(w, grp, 1)]], false],
				["face", 0x12, 0x1B, 0, true], ["say", 0xA3, 0x1B, [], true]])
		if res:
			return res
		var code := 0x80 if w.ds8(0x50AD78) & 0x3E < 0x14 else 0x83
		m04_fates(w, rng, code)
		return code
	var r := hooks.line(0x51A6C0)
	if r in [-3, -2, -1]:
		return line_code(r)
	m04_fates(w, rng, 0x82)
	return 0x82


static func m04_overrun(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if g(w, 0, 5) + g(w, 2, 5) + g(w, 4, 5):
		var grp := _drawn_group(w, rng)
		var res := radio_lines(w, hooks, [["face", 5, 0x3A, null, true], ["say", 0xA4, 0x3A, [["sign", g(w, grp, 1)]], true]])
		if res:
			return res
		res = radio_lines(w, hooks, [["face", 0x12, 0x1B, 0, true], ["say", 0xA5, 0x1B, [], true]])
		if res:
			return res
		m04_fates(w, rng, 0x82)
		return 0
	return line_code(hooks.line(0x51A6D4))


static func m04_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var n_units := mini(w.units.size() / 55, 254)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var retreat := w.ds8(0x50AD70) & 1
		for k in n_units:
			if not (on_map_unit(w, k) and w.sb(k, 0x36) >= 3 and w.ub(k, 0) & 8):
				continue
			var x := w.sb(k, 9)
			var y := w.sb(k, 10)
			if not retreat and x > 1 and y > 0x45:
				var grp := group_of_member(w, k)
				if grp != -1:
					Action.group_drop(w, grp, k)
				count5(w, 0x50AD78, 0x28)
			elif retreat and x > 0x23 and y < 3:
				var grp := group_of_member(w, k)
				if grp != -1:
					Action.group_drop(w, grp, k)
		if w.ds8(0x50AD70) & 1 and w.ds8(0x50AD70) & 0x3E >= 6:
			for k in n_units:
				if on_map_unit(w, k) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4:
					w.set_ds8(0x50ADF2, m04_escaped(w, rng, hooks) & 0xFF)
					break
		var res := flight_turn(w, rng, hooks)
		if res in AI_ABORT:
			return res
		var n := w.ds8(0x50AD78) >> 1 & 0x1F
		res = hooks.message(0xA1, [n, 0x15 - n])
		if res in AI_ABORT:
			return res
	elif stage == 1:
		if not w.ds8(0x50AD6E) & 1:
			var fit := 0
			for k in n_units:
				if w.sb(k, 0x36) > 2 and w.ub(k, 0xD):
					fit += 1
			if fit < 0x78:
				w.set_ds8(0x50ADF1, 1)
				ds_or(w, 0x50AD6E, 1)
				for k in n_units:
					if w.sb(k, 0x36) > 2:
						w.setb(k, 7, 0)
		if not w.ds8(0x50AD70) & 1:
			var left := 0
			for k in n_units:
				var f := w.ub(k, 0)
				if w.sb(k, 0x36) > 2 and ((on_map_unit(w, k) and f & 8) or not f & 9):
					left += 1
			if left < 0x32:
				ds_or(w, 0x50AD70, 1)
				fill_support_list(w)
				for k in n_units:
					if w.sb(k, 0x36) > 2 and on_map_unit(w, k):
						w.setb(k, 7, 0)
						w.setb(k, 3, w.ub(k, 3) & 0xF | 0x50)
				for grp in range(20, 64):
					if g(w, grp, 5) and g(w, grp, 2) & 0x30 != 0x30:
						set_g(w, grp, 2, g(w, grp, 2) | 0x30)
						var p := rng.roll(3) & 0xFFFF
						Ai.group_retarget(w, grp, w.ds8(0x50ADA5 + 4 * p), w.ds8(0x50ADA7 + 4 * p))
		else:
			count5(w, 0x50AD70, 8)
		var any_on := false
		for k in n_units:
			if on_map_unit(w, k) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4:
				any_on = true
				break
		if not any_on:
			w.set_ds8(0x50ADF2, 0x82)
			m04_fates(w, rng, 0x82)
		elif w.ds8(0x50AD78) & 0x3E > 0x28:
			w.set_ds8(0x50ADF2, 0x82)
			var res := m04_overrun(w, rng, hooks)
			if res in AI_ABORT:
				return res
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var res := speech_window(w, rng, hooks)
		if res in AI_ABORT:
			return res
		ds_or(w, 0x50AD4E, 1)
	return 0


static func m04_scenario(w: Pd2World, rng: Pd2Random) -> void:
	w.set_ds8(0x50ADF2, 0x82)
	m04_fates(w, rng, 0x82)


# --- mission 5 (script 5, PD2 chunk 4: clear rows 15-51; rules.m05_*) ---------------------

static func m05_init(w: Pd2World) -> int:
	for p in [[0x50AD99, 9], [0x50AD95, 7], [0x50AD97, 7], [0x50AD9D, 10], [0x50AD9B, 0],
			[0x50AD9F, 0], [0x50ADA1, 11], [0x50ADA3, 0], [0x50ADA5, 0], [0x50ADA7, 1],
			[0x50ADA9, 0], [0x50ADAB, 3], [0x50ADAD, 0], [0x50ADAF, 5]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51A738 + i)
		w.ds[0xD1 + i] = w.mem8(0x5241F8 + i)
	set_506651(w, 0x73)
	return 0


static func _m05_live(w: Pd2World, k: int) -> bool:
	var f := w.ub(k, 0)
	return f & 4 != 0 and w.ub(k, 0xD) != 0 and not f & 1


static func m05_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var found := false
	for k in mini(w.units.size() / 55, 254):
		if w.sb(k, 0x36) >= 3 and _m05_live(w, k) and w.sb(k, 10) >= 0xF and w.sb(k, 10) <= 0x33:
			found = true
			break
	var res := hooks.line(0x127 if found else 0x126)
	return res if res in AI_ABORT else 0


static func m05_fates(w: Pd2World, rng: Pd2Random) -> void:
	for k in mini(w.units.size() / 55, 254):
		var f := w.ub(k, 0)
		if w.sb(k, 0x36) < 3 and f & 4 and f & 1 and (rng.roll(100) & 0xFFFF) & 1 == 1:
			mark_crew(w, w.ub(k, 0xB), 2)


static func m05_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var res := flight_turn(w, rng, hooks)
		if res in AI_ABORT:
			return res
	elif stage == 1:
		var players := 0
		var enemies := 0
		var zone := 0
		for k in mini(w.units.size() / 55, 254):
			if not (_m05_live(w, k) and w.ub(k, 9) != 0xFF):
				continue
			if w.sb(k, 0x36) < 3:
				players += 1
			else:
				enemies += 1
				if w.sb(k, 10) > 0xE and w.sb(k, 10) < 0x34:
					zone += 1
		var code := 0
		if zone == 0:
			code = 0x80
		elif enemies == 0:
			code = 0x83
		elif players == 0:
			code = 0x82
		if code:
			m05_fates(w, rng)
			w.set_ds8(0x50ADF2, code)
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var res := speech_window(w, rng, hooks)
		if res in AI_ABORT:
			return res
		ds_or(w, 0x50AD4E, 1)
	return 0


static func m05_scenario(w: Pd2World, rng: Pd2Random) -> void:
	var zone := 0
	var left := 0
	for k in mini(w.units.size() / 55, 254):
		var f := w.ub(k, 0)
		if w.sb(k, 0x36) > 2 and not f & 1 and f & 4:
			if w.sb(k, 10) > 0xE and w.sb(k, 10) < 0x34:
				zone += 1
			if w.ub(k, 0xD):
				left += 1
	m05_fates(w, rng)
	w.set_ds8(0x50ADF2, 0x80 if left == 0 else (0x82 if zone else 0x83))


static func hex_step(x: int, y: int, d: int) -> Vector2i:
	if d >= 0 and d < 6:
		var o: Vector2i = Ai.NB[y & 1][d]
		return Vector2i(x + o.x, y + o.y)
	return Vector2i(x, y)


static func set_target_mark(w: Pd2World, x: int, y: int) -> void:
	if w.on_map(x, y):
		w.F[x + MAP * y] |= 2


static func target_mark_at(w: Pd2World, x: int, y: int) -> int:
	var i := x + MAP * y
	if i < 0 or i >= MAP * MAP:
		w.fault = "target_mark_at outside the layer"
		return 0
	return w.F[i] >> 1 & 1


## 0x47D2A0: every hex of the map loses F bit 1
static func clear_target_marks(w: Pd2World) -> void:
	for y in MAP:
		for x in MAP:
			if w.F[x + MAP * y] & 2 and w.on_map(x, y):
				w.F[x + MAP * y] &= 0xFD


static func nibble_inc(w: Pd2World, addr: int) -> void:
	var v := w.ds8(addr)
	w.set_ds8(addr, v ^ ((v + 1) ^ v) & 0xF)


# --- mission 6 (script 6, PD2 chunk 5: inspect trailers 42-49; rules.m06_*) ---------------

static func m06_init(w: Pd2World) -> int:
	for p in [[0x50AD95, 6], [0x50AD97, 6], [0x50AD99, 4], [0x50AD9B, 0], [0x50AD9D, 5],
			[0x50AD9F, 0], [0x50ADA1, 6], [0x50ADA3, 0], [0x50ADA5, 14], [0x50ADA7, 5],
			[0x50ADA9, 14], [0x50ADAB, 6], [0x50ADAD, 14], [0x50ADAF, 7]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51A780 + i)
		w.ds[0xD1 + i] = w.mem8(0x524220 + i)
	set_506651(w, 0xA9)
	return 0


static func m06_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 0x14:
		var r0 := hooks.line(0xA1)
		return r0 if r0 in AI_ABORT else 0
	var x0 := w.sb(u, 9)
	var y0 := w.sb(u, 10)
	var n := 0
	for d in 6:
		var h := hex_step(x0, y0, d)
		var o := occupant_raw(w, h.x, h.y)
		if w.fault != "":
			return 0
		if o > 0x29 and o < 0x32:
			set_target_mark(w, h.x, h.y)
			n += 1
	if not n:
		var r1 := hooks.line(0xA5)
		return r1 if r1 in AI_ABORT else 0
	var res := hooks.scroll(x0, y0)
	if res in AI_ABORT:
		return res
	while true:
		var c: Variant = hooks.click(2)
		if c is int:
			if int(c) in AI_ABORT:
				return int(c)
			clear_target_marks(w)
			return 0
		var p: Vector2i = c
		if not target_mark_at(w, p.x, p.y):
			if w.fault != "":
				return 0
			continue
		var o := occupant_raw(w, p.x, p.y)
		var base := UNITS_ADDR + 55 * o
		if w.mem8(base) & 2:
			res = hooks.message(0xA2)
			if res in AI_ABORT:
				return res
			clear_target_marks(w)
			return 0
		res = hooks.dialog(0xA3, [], 2)
		if res in AI_ABORT:
			return res
		if res != 0:
			continue
		w.mem_write(base, w.mem8(base) | 2)
		res = hooks.message(0xA4)
		if res in AI_ABORT:
			return res
		w.setb(u, 0xE, (w.ub(u, 0xE) - 0x14) & 0xFF)
		nibble_inc(w, 0x50AD6F)
		clear_target_marks(w)
		return 0
	return 0


static func m06_fates(w: Pd2World, rng: Pd2Random, withdraw: bool) -> void:
	for k in mini(w.units.size() / 55, 254):
		if not (w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4):
			continue
		if withdraw and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF and (rng.roll(100) & 0xFFFF) & 3 != 2:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
		if w.ub(k, 0) & 1 and (rng.roll(100) & 0xFFFF) & 3 != 2:
			mark_crew(w, w.ub(k, 0xB), 2)


static func m06_end(w: Pd2World, rng: Pd2Random, withdraw: bool) -> int:
	m06_fates(w, rng, withdraw)
	var v := w.ds8(0x50AD71) & 0xF
	return 0x80 if v == 2 else (0x83 if v == 1 else 0x82)


static func _m06_result(w: Pd2World) -> void:
	var n := w.ds8(0x50AD6F) & 0xF
	if n == 8:
		w.set_ds8(0x50AD71, w.ds8(0x50AD71) & 0xF2 | 2)
	elif n > 3:
		w.set_ds8(0x50AD71, w.ds8(0x50AD71) & 0xF1 | 1)


static func m06_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var n_units := mini(w.units.size() / 55, 254)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		for k in range(0x2A, 0x32):
			var x := w.sb(k, 9)
			if x == 1 or x > 0x44:
				Action.take_off_map(w, k)
		var res := flight_turn(w, rng, hooks)
		if res in AI_ABORT:
			return res
		res = hooks.line(0xA7, [w.ds8(0x50AD6F) & 0xF])
		if res in AI_ABORT:
			return res
	elif stage == 1:
		for k in n_units:
			if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.sb(k, 9) > 0x44:
				var res := hooks.scroll(w.sb(k, 9), w.sb(k, 10))
				if res in AI_ABORT:
					return res
				res = hooks.dialog(0xA6, [w.ucrew(k, 0)], 2)
				if res in AI_ABORT:
					return res
				if res == 0:
					Action.take_off_map(w, k)
					_m06_result(w)
		var players := 0
		var enemies := 0
		for k in n_units:
			var f := w.ub(k, 0)
			if f & 4 and w.ub(k, 0xD) and not f & 1 and w.ub(k, 9) != 0xFF:
				if w.sb(k, 0x36) < 3:
					players += 1
				else:
					enemies += 1
		if not players or not enemies:
			if not enemies:
				_m06_result(w)
			w.set_ds8(0x50ADF2, m06_end(w, rng, false))
		if not w.ds8(0x50AD76) & 1 and w.ds8(0x50AD6F) & 0xF:
			w.set_ds8(0x50ADF1, 1)
			ds_or(w, 0x50AD76, 1)
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var res := speech_window(w, rng, hooks)
		if res in AI_ABORT:
			return res
		ds_or(w, 0x50AD4E, 1)
	return 0


## 0x489430: the radio portrait of member k by its crew's name id (rules.face_of)
static func face_of(w: Pd2World, rng: Pd2Random, k: int) -> int:
	if k == -1:
		return 0
	var v := Pd2World.s8(w.mem8(0x506734 + 16 * k))
	if v == 0 or (v > 1 and v < 0x10):
		return 0xD
	if v == 1:
		return 10
	if v == 0x10:
		return rng.r16(2) + 0xB
	if v > 0x10 and v < 0x16:
		return rng.r16(2) + 0xE
	if v >= 0x16 and v < 0x1D:
		return v - 0x16
	if v in [0x1D, 0x20, 0x22]:
		return 5
	if v in [0x1E, 0x24]:
		return 0x10
	if v in [0x1F, 0x21, 0x23]:
		return 6
	return 0


## a radio scene, every step checked (rules.radio_scene): ["face", a or Callable, code,
## slot], ["say", msg, code(, args or Callable)], ["close"(, n)], ["wait"] (0x453CD0)
static func radio_scene(w: Pd2World, hooks: Hooks, steps: Array) -> int:
	for st in steps:
		if st[0] == "close":
			hooks.flight.radio_close(st[1] if st.size() > 1 else -1)
			continue
		if st[0] == "wait":
			var r := hooks.wait()
			if r == 1 or r == 2:
				hooks.flight.radio_close(-1)
				return 0x40000 if r == 1 else 0x20000
			continue
		var res: int
		if st[0] == "face":
			var a: Variant = st[1].call() if st[1] is Callable else st[1]
			if w.fault != "":
				return 0
			res = Flight._radio_face(w, hooks.flight, a, st[2], st[3])
		else:
			var args: Variant = st[3] if st.size() > 3 else []
			res = hooks.flight.radio_say(st[1], args.call() if args is Callable else args, st[2])
		if res in AI_ABORT:
			hooks.flight.radio_close(-1)
			return res
	return 0


# --- mission 7 (script 7, PD2 chunk 6: the search and the escape by air; rules.m07_*) -----

const M07_SITES := [[0x51A898, 3, 0x50AD50], [0x51A8B8, 6, 0x50AD52], [0x51A8F8, 3, 0x50AD54], [0x51A918, 3, 0x50AD56],
		[0x51A938, 6, 0x50AD58], [0x51A978, 3, 0x50AD5A], [0x51A998, 20, 0x50AD5C], [0x51AA68, 20, 0x50AD5E]]

const M07_LOAD := [[0x51A828, 0x51A850, 40], [0x51A87C, 0x51A88C, 4], [0x51A89C, 0x51A8AC, 4], [0x51A8A6, 0x51A8B6, 1],
		[0x51A8B8, 0x51A8D8, 28], [0x51A878, 0x51A888, 4], [0x51A900, 0x51A910, 4], [0x51A918, 0x51A928, 4],
		[0x51A8D4, 0x51A8F4, 2], [0x51A924, 0x51A934, 2], [0x51A880, 0x51A890, 2], [0x51A898, 0x51A8A8, 4],
		[0x51A8A0, 0x51A8B0, 4], [0x51A938, 0x51A958, 28], [0x51A8A4, 0x51A8B4, 2], [0x51A97C, 0x51A98C, 4],
		[0x51A8F8, 0x51A908, 4], [0x51A8FC, 0x51A90C, 4], [0x51A954, 0x51A974, 2], [0x51A986, 0x51A996, 1],
		[0x51A904, 0x51A914, 2], [0x51A906, 0x51A916, 1], [0x51A998, 0x51AA00, 100], [0x51A91C, 0x51A92C, 4],
		[0x51A920, 0x51A930, 4], [0x51A926, 0x51A936, 1], [0x51A978, 0x51A988, 4], [0x51A980, 0x51A990, 4],
		[0x51AA68, 0x51AAD0, 100], [0x51A984, 0x51A994, 2]]

const M07_ALERT_TIMES := [7, 0xE, 0x15, 0x1C]


static func m07_load(w: Pd2World) -> void:
	for c in M07_LOAD:
		static_copy(w, c[0], c[1], c[2])


static func m07_init(w: Pd2World) -> int:
	for p in [[0x50AD99, 14], [0x50AD9D, 14], [0x50ADA1, 14], [0x50AD95, 7], [0x50AD97, 7],
			[0x50AD9B, 6], [0x50AD9F, 7], [0x50ADA3, 8], [0x50ADA5, 0], [0x50ADA7, 0],
			[0x50ADA9, 0], [0x50ADAB, 0], [0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51A7C8 + i)
		w.ds[0xD1 + i] = w.mem8(0x51A7E8 + i)
	set_506651(w, 0x3B)
	return 0


static func m07_objective(w: Pd2World) -> int:
	var t0 := g(w, 0, 0x21) & 0xF
	return -1 if t0 == g(w, 2, 0x21) & 0xF and t0 == g(w, 4, 0x21) & 0xF else 0x10A


static func m07_deploy(w: Pd2World, hooks: Hooks) -> int:
	var t2: int = g(w, 2, 0x21) if g(w, 2, 5) else g(w, 4, 0x21)
	var bad: bool = g(w, 0, 5) != 0 and (g(w, 2, 5) != 0 or g(w, 4, 5) != 0) and (g(w, 0, 0x21) ^ t2) & 0xF != 0
	if g(w, 2, 5) and g(w, 4, 5) and (g(w, 2, 0x21) ^ g(w, 4, 0x21)) & 0xF:
		bad = true
	if bad:
		return DEPLOY_RESULT.get(hooks.end_dialog(0x12B), 0)
	if g(w, 12, 5):
		return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x12C), 0)


static func _m07_flag(w: Pd2World, j: int) -> int:
	return 0x50AD4E + 2 * w.mem8(0x51A878 + j)


static func m07_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var f := w.ds8(0x50AD6E)
	if not f & 1:
		if w.sb(u, 0xE) < 0xF:
			var r0 := hooks.message(0xA5)
			return r0 if r0 in AI_ABORT else 0
		var res := hooks.dialog(0xA6, [], 2)
		if res in AI_ABORT:
			return res
		if res != 0:
			return 0
		w.setb(u, 0xE, (w.ub(u, 0xE) - 0xF) & 0xFF)
		var x := w.sb(u, 9)
		var y := w.sb(u, 10)
		var i := -1
		for j in 10:
			if static_s16(w, 0x51A828 + 4 * j) == x and static_s16(w, 0x51A82A + 4 * j) == y:
				i = j
				break
		if i == -1:
			res = hooks.line(0xA3)
			return res if res in AI_ABORT else 0
		var a := _m07_flag(w, i)
		if w.mem8(a) & 1:
			res = hooks.line(0xA4)
			return res if res in AI_ABORT else 0
		w.mem_write(a, w.mem8(a) | 1)
		var first := 0x40 if i < 5 else 0x80
		var other := 0x80 if i < 5 else 0x40
		var base := 0 if i < 5 else 5
		if not w.ds8(0x50AD6E) & other:
			ds_or(w, 0x50AD6E, first)
		var n := 0
		for j in 5:
			if w.mem8(_m07_flag(w, base + j)) & 1:
				n += 1
		if w.ds8(0x50AD6E) & other and n == 5:
			res = hooks.line(0xA1)
			if res in AI_ABORT:
				return res
			w.set_ds8(0x50AD6E, (w.ub(u, 0xB) & 0x1F) << 1 | (w.ds8(0x50AD6E) & 0xC1) | 1)
			return 0
		res = hooks.line(0xA2)
		return res if res in AI_ABORT else 0
	if w.ub(u, 0x34) != 0xFF:
		return line_code(hooks.line(0xB4))
	var gf := g(w, 12, 2)
	if not (gf & 0x30 == 0x20 and gf & 0xC0 == 0x80):
		var r1 := hooks.message(0xA7)
		return r1 if r1 in AI_ABORT else 0
	var x2 := w.sb(u, 9)
	var y2 := w.sb(u, 10)
	var found := -1
	for h in Ai.spiral(x2, y2, 2):
		var o := occupant_raw(w, h.x, h.y)
		if w.fault != "":
			return 0
		if o != -1 and w.sb(o, 0xC) == 0xC:
			found = o
			break
	if found == -1:
		var r2 := hooks.message(0xA8)
		return r2 if r2 in AI_ABORT else 0
	var r3 := hooks.box(0xA9, [], 0)
	if r3 in AI_ABORT:
		return r3
	if r3 == 0:
		return 0
	r3 = script_blast_open(w, hooks)
	if r3 in AI_ABORT:
		return r3
	r3 = hooks.blast_start(x2, y2)
	if r3 in AI_ABORT:
		return r3
	var bl := blast(w, hooks, x2, y2, false)
	if bl[0]:
		return bl[0]
	Action.take_off_map(w, u)
	r3 = hooks.blast_close()
	if r3 in [0x10000, 0x20000]:
		return r3
	w.setb(u, 0x34, found & 0xFF)
	w.setb(u, 0x33, found & 0xFF)
	if w.ds8(0x50AD6E) >> 1 & 0x1F == w.ub(u, 0xB):
		w.set_ds8(0x50AD6F, w.ds8(0x50AD6F) & 0xF1 | 1)
	return -1


static func m07_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var sites := [[[0x1E, 0x1F], 0x31], [[0x1E, 0x1F], 0x2F], [[0x1E, 0x1F], 0x2D],
			[[0x32, 0x33], 0x31], [[0x32, 0x33], 0x2F], [[0x32, 0x33], 0x2D]]
	for v in sites.size():
		if x in sites[v][0] and y == sites[v][1]:
			return v + 1
	if x > 0x32 and x < 0x37 and y == 0x10:
		return 7
	if x >= 0xE and x <= 0x11 and y == 0x27:
		return 8
	return -1


static func _m07_height(x: int, y: int) -> int:
	var p := Vector2i(x, y)
	if p in [Vector2i(0x33, 0x10), Vector2i(0x34, 0x10), Vector2i(0x35, 0x11), Vector2i(0xE, 0x27), Vector2i(0xF, 0x27), Vector2i(0x10, 0x27)]:
		return 0x1C
	return 0x1E


static func m07_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := w.mem8(0x50AC1F + 4 * i)
	if v < 1 or v > 8:
		if i > 0 and not w.safe_hit("C1", "mission 7 bomb hook: entry %d has no site (the game reads low memory and crashes): nothing breaks" % i):
			w.fault = "m07 bomb hook: an entry without a site reads low memory"
		return 0
	var t: Array = M07_SITES[v - 1]
	ds_or(w, t[2], 1)
	for j in int(t[1]):
		var a: int = t[0] + 5 * j
		var x := static_s16(w, a)
		var y := static_s16(w, a + 2)
		set_height_tile(w, x, y, w.mem8(a + 4), _m07_height(x, y))
		var o := occupant_raw(w, x, y)
		if o >= 0 and ((y == 0x10 and x > 0x32 and x < 0x37) or (y == 0x27 and x > 0xD and x < 0x12)):
			w.mem_write(UNITS_ADDR + 55 * o + 1, w.mem8(UNITS_ADDR + 55 * o + 1) & 0xEB | 0x28)
	return 0


static func m07_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for s in M07_SITES.size():
		var t: Array = M07_SITES[s]
		if w.ds8(t[2]) & 1:
			for j in int(t[1]):
				var a: int = t[0] + 5 * j
				var x := static_s16(w, a)
				var y := static_s16(w, a + 2)
				set_height_tile(w, x, y, w.mem8(a + 4), 0x1E if s == 0 else _m07_height(x, y))
	return 0


static func m07_fates(w: Pd2World, rng: Pd2Random) -> void:
	var n := mini(w.units.size() / 55, 254)
	for u in n:
		if not (w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4 and w.ub(u, 0xC) == 0xC):
			continue
		var dead := w.ub(u, 0) & 1
		if dead and (rng.roll(100) & 0xFFFF) & 3 != 2:
			mark_crew(w, w.ub(u, 0xB), 1)
		for k in n:
			if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 0x33) == u and w.ub(k, 0x34) == u:
				w.setb(k, 0, w.ub(k, 0) | 1)
				w.setb(k, 0xD, 0)
				if dead and (rng.roll(100) & 0xFFFF) & 3 != 2:
					mark_crew(w, w.ub(k, 0xB), 1)
					w.setb(k, 0x33, 0xFF)
					w.setb(k, 0x34, 0xFF)
	for u in n:
		if not (w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4 and w.ub(u, 0xC) != 0xC):
			continue
		if not w.ub(u, 0) & 1:
			if w.ub(u, 9) != 0xFF and (rng.roll(100) & 0xFFFF) & 3 != 2:
				mark_crew(w, w.ub(u, 0xB), 1)
				if (rng.roll(100) & 0xFFFF) & 1 == 1:
					w.setb(u, 0, w.ub(u, 0) | 2)
				else:
					w.setb(u, 0, w.ub(u, 0) | 1)
					w.setb(u, 0xD, 0)
		elif (w.ub(u, 0x33) != w.ub(u, 0x34) or w.ub(u, 0x34) == 0xFF) and (rng.roll(100) & 0xFFFF) & 3 != 2:
			mark_crew(w, w.ub(u, 0xB), 1)


static func m07_end_code(w: Pd2World, rng: Pd2Random) -> int:
	var f := w.ds8(0x50AD6E)
	if not f & 1:
		m07_fates(w, rng)
		return 0x82
	var k := f >> 1 & 0x1F
	var ok: bool = not w.ub(k, 0) & 1 and (w.mission_turn & 0xFFFF) < 0x14 and w.ub(k, 0x33) == w.ub(k, 0x34) and w.ub(k, 0x34) != 0xFF
	m07_fates(w, rng)
	return 0x80 if ok else 0x83


## caller: the two stack bytes above the call's argument (groups 29 / 30 +0x1C), or []
static func m07_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks, caller := []) -> int:
	var slot := stage
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var res := flight_turn(w, rng, hooks)
		if res in AI_ABORT:
			return res
	elif stage == 1:
		if not w.ds8(0x50AD80) & 1:
			slot = 0x1C150E07
			var spotted := 0
			var enemy_hurt := 0
			var hurt := 0
			var dead := 0
			var k := 0
			var cnt := 0
			while cnt < 0xFE:
				var base := UNITS_ADDR + 55 * k
				var fl := w.mem8(base)
				if fl & 4:
					var st := w.mem8(base + 0x36)
					var c := w.mem8(base + 0xD)
					if st == 0:
						if fl & 0x10:
							spotted += 1
						if c < 100:
							hurt += 1
						if fl & 1:
							dead += 1
					elif Pd2World.s8(st) >= 3 and c < 100 and w.mem8(base + 0xC) != 0xFF and not fl & 1:
						enemy_hurt += 1
					if w.ds8(0x50AD4E) & 0x40 or spotted or enemy_hurt or hurt or dead:
						w.set_ds8(0x50ADF1, 1)
						ds_or(w, 0x50AD80, 1)
						var times := M07_ALERT_TIMES + (caller if caller.size() == 2 else [null, null])
						for j in 6:
							var grp := 25 + j
							Ai.group_retarget(w, grp, w.ds8(0x50AD95), w.ds8(0x50AD97))
							set_g(w, grp, 2, g(w, grp, 2) & 0xDF | 0x10)
							if times[j] != null:
								set_g(w, grp, 0x1C, int(times[j]))
						cnt = 0x1F
				k += 1
				cnt += 1
		var gf := g(w, 12, 2)
		if not w.ds8(0x50AD82) & 1 and gf & 0x30 == 0x20 and gf & 0xC0 == 0x80:
			var c20 := g(w, 12, 0x20)
			if c20 == 1 or c20 == 2:
				if c20 == 2:
					for i in 16:
						var m := g(w, 12, 6 + i)
						if m != 0xFF:
							var r0 := hooks.scroll(Pd2World.s8(table_byte(w, 55 * m + 9)), Pd2World.s8(table_byte(w, 55 * m + 10)))
							if r0 in AI_ABORT:
								return r0
							break
				var res := hooks.dialog(0xB2 if c20 == 2 else 0xB3, [["sign", g(w, 12, 1)]], 2)
				if res in AI_ABORT:
					return res
				if res == 0:
					set_g(w, 12, 0x20, 0)
					set_g(w, 12, 2, g(w, 12, 2) & 0x2F | 0x60)
					ds_or(w, 0x50AD82, 1)
				elif c20 == 1:
					set_g(w, 12, 0x20, 2)
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var rr: Variant = hooks.radar_open()
		var res: int = int(rr) if rr != null else Flight.grid_init(w, hooks.flight, 0)
		if res in AI_ABORT:
			return res
		var sel := slot
		var least := slot
		for grp in [0, 2, 4]:
			if g(w, grp, 5):
				sel = g(w, grp, 0x21) & 0xF
				least = 0xFF
				for i in 16:
					least = mini(least, g(w, grp, 6 + i))
				break
		var portrait := func() -> int:
			if least > 0xFF:
				w.fault = "m07 opening with no group 0 / 2 / 4"
				return 0
			return face_of(w, rng, least)
		if sel == 0:
			res = radio_scene(w, hooks, [["face", portrait, 10, null], ["say", 0xAA, 10], ["close"]])
			if res:
				return res
			for grp in [0, 2, 4]:
				for i in 16:
					var m := g(w, grp, 6 + i)
					if m != 0xFF:
						w.mem_write(UNITS_ADDR + 55 * m + 9, 4)
						w.mem_write(UNITS_ADDR + 55 * m + 0xA, 4)
		else:
			res = radio_scene(w, hooks, [
				["face", 2, 0x3A, null], ["say", 0xAB, 0x3A], ["face", 9, 0xB, null], ["say", 0xAC, 0xB], ["close"],
				["face", 8, 10, null], ["say", 0xAD, 10], ["face", portrait, 0x1B, 0],
				["face", 0xC, 0x1B, 1], ["say", 0xAE, 0x1B], ["say", 0xAF, 10], ["face", 9, 0x1B, 0],
				["say", 0xB0, 0x1B], ["face", 0xD, 0x1B, 1], ["wait"], ["close"],
				["face", 4, 0x3A, null], ["say", 0xB1, 0x3A], ["close"]])
			if res:
				return res
			ds_or(w, 0x50AD4E, 0x40)
		var px := w.ds8(0x50AD95)
		var py := w.ds8(0x50AD97)
		for grp in [0, 2, 4]:
			set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x20)
			for f in [G_TARGET_X, G_PREV_X, G_X]:
				set_g(w, grp, f, px)
				set_g(w, grp, f + 1, py)
		ds_or(w, 0x50AD4E, 1)
	var on := false
	for k in mini(w.units.size() / 55, 254):
		if w.ub(k, 0xD) and w.sb(k, 0x36) <= 2 and w.ub(k, 0) & 4 and w.ub(k, 9) != 0xFF:
			on = true
			break
	if not on or w.ds8(0x50AD82) & 1 or not g(w, 12, 5):
		w.set_ds8(0x50ADF2, m07_end_code(w, rng) & 0xFF)
	return 0


static func break_site(w: Pd2World, table: int, n: int, h: int) -> void:
	for j in n:
		var a := table + 5 * j
		set_height_tile(w, static_s16(w, a), static_s16(w, a + 2), w.mem8(a + 4), h)


static func hit_table(w: Pd2World, x: int, y: int, table: int, n: int) -> bool:
	for j in n:
		if static_s16(w, table + 4 * j) == x and static_s16(w, table + 4 * j + 2) == y:
			return true
	return false


static func alive_on_map(w: Pd2World, k: int) -> bool:
	var f := w.ub(k, 0)
	return f & 4 != 0 and w.ub(k, 0xD) != 0 and not f & 1 and w.ub(k, 9) != 0xFF


# --- mission 9 (script 9, PD2 chunk 8: the test shafts, two bridges; rules.m09_*) ---------

static func m09_load(w: Pd2World) -> void:
	for c in [[0x51AFD0, 0x51AFE0, 16], [0x51AFF0, 0x51B000, 16], [0x51B010, 0x51B020, 16],
			[0x51B030, 0x51B060, 45], [0x51B090, 0x51B0C0, 45]]:
		static_copy(w, c[0], c[1], c[2])


static func m09_init(w: Pd2World) -> int:
	for p in [[0x50AD95, 7], [0x50AD97, 7], [0x50AD99, 4], [0x50AD9B, 0], [0x50AD9D, 5],
			[0x50AD9F, 0], [0x50ADA1, 6], [0x50ADA3, 0], [0x50ADA5, 14], [0x50ADA7, 5],
			[0x50ADA9, 14], [0x50ADAB, 6], [0x50ADAD, 14], [0x50ADAF, 7]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51AF98 + i)
		w.ds[0xD1 + i] = w.mem8(0x524248 + i)
	set_506651(w, 0x7C)
	return 0


static func m09_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 0x19:
		var r0 := hooks.line(0xA1)
		return r0 if r0 in AI_ABORT else 0
	var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
	if p in [Vector2i(0x26, 0x19), Vector2i(0x21, 0x19), Vector2i(0x1C, 0x1E), Vector2i(0x1C, 0x26)]:
		var res := hooks.dialog(0xA2, [], 2)
		if res in AI_ABORT:
			return res
		if res == 0:
			res = hooks.message(0xA3)
			if res in AI_ABORT:
				return res
			w.setb(u, 0xE, (w.ub(u, 0xE) - 0x19) & 0xFF)
		return 0
	var i := -1
	for j in 4:
		if static_s16(w, 0x51AFD0 + 4 * j) == p.x and static_s16(w, 0x51AFD2 + 4 * j) == p.y:
			i = j
			break
	if i == -1:
		var r1 := hooks.line(0xA5)
		return r1 if r1 in AI_ABORT else 0
	var r2 := hooks.dialog(0xA2, [], 2)
	if r2 in AI_ABORT:
		return r2
	if r2 != 0:
		return 0
	w.setb(u, 0xE, (w.ub(u, 0xE) - 0x19) & 0xFF)
	ds_or(w, 0x50AD70 + 2 * i, 1)
	var all_done := true
	for j in 4:
		if not w.ds8(0x50AD70 + 2 * j) & 1:
			all_done = false
	if all_done:
		r2 = hooks.message(0xA4)
		if r2 in AI_ABORT:
			return r2
		ds_or(w, 0x50AD6E, 1)
		return 0
	r2 = hooks.message(0xA3)
	return r2 if r2 in AI_ABORT else 0


static func m09_fates(w: Pd2World, rng: Pd2Random, withdraw: bool) -> void:
	for k in mini(w.units.size() / 55, 254):
		if not (w.ub(k, 0) & 4 and w.sb(k, 0x36) < 3):
			continue
		if withdraw and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF and (rng.roll(100) & 0xFFFF) & 3 == 2:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
		if w.ub(k, 0) & 1 and (rng.roll(100) & 0xFFFF) & 3 == 2:
			mark_crew(w, w.ub(k, 0xB), 2)


static func m09_end(w: Pd2World, rng: Pd2Random, withdraw: bool) -> int:
	m09_fates(w, rng, withdraw)
	if not w.ds8(0x50AD6E) & 1:
		return 0x82 | (w.ds8(0x50AD78) & 1)
	return 0x80 if w.ds8(0x50AD78) & 1 else 0x83


static func m09_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var res := flight_turn(w, rng, hooks)
		if res in AI_ABORT:
			return res
	elif stage == 1:
		var players := 0
		var enemies := 0
		for k in mini(w.units.size() / 55, 254):
			if alive_on_map(w, k):
				if w.sb(k, 0x36) < 3:
					players += 1
				else:
					enemies += 1
		if not players or not enemies:
			if not enemies:
				ds_or(w, 0x50AD78, 1)
			w.set_ds8(0x50ADF2, m09_end(w, rng, false))
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var res := speech_window(w, rng, hooks)
		if res in AI_ABORT:
			return res
		ds_or(w, 0x50AD4E, 1)
	return 0


static func m09_scenario(w: Pd2World, rng: Pd2Random) -> void:
	var any_enemy := false
	for k in mini(w.units.size() / 55, 254):
		if w.sb(k, 0x36) > 2 and alive_on_map(w, k):
			any_enemy = true
			break
	if not any_enemy:
		ds_or(w, 0x50AD78, 1)
	w.set_ds8(0x50ADF2, m09_end(w, rng, true))


static func m09_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	if hit_table(w, x, y, 0x51AFF0, 4):
		return 1
	if hit_table(w, x, y, 0x51B010, 4):
		return 2
	return -1


static func m09_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := w.mem8(0x50AC1F + 4 * i)
	if v == 1 or v == 2:
		ds_or(w, 0x50AD50 if v == 1 else 0x50AD52, 1)
		break_site(w, 0x51B030 if v == 1 else 0x51B090, 9, 0x22)
	elif i > 0 and not w.safe_hit("C1", "mission 9 bomb hook: entry %d has no site (the game reads low memory and crashes): nothing breaks" % i):
		w.fault = "m09 bomb hook: an entry without a site reads low memory"
	return 0


static func m09_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if w.ds8(0x50AD50) & 1:
		break_site(w, 0x51B030, 9, 0x22)
	if w.ds8(0x50AD52) & 1:
		break_site(w, 0x51B090, 9, 0x22)
	return 0


# --- mission 8 (script 8, PD2 chunk 7: units 40-45, the pickup by submarine; rules.m08_*) --

const M08_ALARM_TIMES := [0x1E, 0xA5, 0x3C, 0x78, 0x4B, 0x87, 0x5A, 0x2D, 0x69, 0x96]
const M08_LATE := [5, 8, 0xB, 0xE]
const M08_ZONES := {1: [0, 0xC, 0x1C, 0x23], 2: [0x1A, 0x24, 0x37, 0x3E], 3: [0x3D, 0x46, 0x12, 0x1D]}
const M08_PIERS := {1: [0x51ADE8, 8], 2: [0x51AE38, 8], 3: [0x51AE88, 6]}
const M08_LANDING := {0: 0x51AC58, 1: 0x51ACB8, 2: 0x51AD18}


static func m08_load(w: Pd2World) -> void:
	for c in [[0x51AC58, 0x51AC88, 48], [0x51ACB8, 0x51ACE8, 48], [0x51AD18, 0x51AD48, 48],
			[0x51AD88, 0x51ADB8, 48], [0x51ADE8, 0x51AE10, 40], [0x51AE38, 0x51AE60, 40],
			[0x51AE88, 0x51AEA8, 30]]:
		static_copy(w, c[0], c[1], c[2])


static func m08_init(w: Pd2World) -> int:
	for p in [[0x50ADA7, 6], [0x50AD95, 7], [0x50AD97, 7], [0x50ADA9, 4], [0x50AD99, 0],
			[0x50AD9B, 0], [0x50AD9D, 0], [0x50AD9F, 0], [0x50ADA1, 0], [0x50ADA3, 0],
			[0x50ADA5, 0], [0x50ADAB, 0], [0x50ADAD, 0xB], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51ABF8 + i)
		w.ds[0xD1 + i] = w.mem8(0x51AC18 + i)
	set_506651(w, 0xD3)
	return 0


static func m08_cost(w: Pd2World, u: int) -> int:
	return 4 if w.mem8(0x50673C + 16 * w.sb(u, 0xB)) & 4 else 8


static func m08_menu(w: Pd2World, u: int) -> Array:
	if w.ds8(0x50AD6E) & 1:
		return [0, -1]
	w.mem_write(0x51AED2, 0x30 + m08_cost(w, u))
	return [1, 0x51AEC8]


## DS:0x50DD44, kept in the exe data image too (rules.set_radar_flag)
static func set_radar_flag(w: Pd2World, v: int) -> void:
	w.radar = v
	for base in w.static_mem:
		if 0x50DD44 >= base and 0x50DD44 < base + w.static_mem[base].size():
			w.mem_write(0x50DD44, v)
			return


static func m08_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var cost := m08_cost(w, u)
	if w.sb(u, 0xE) < cost:
		var r0 := hooks.message(0xA1, [cost])
		return r0 if r0 in AI_ABORT else 0
	var res := hooks.dialog(0xA2, [cost], 2)
	if res in AI_ABORT:
		return res
	if res != 0:
		return 0
	ds_or(w, 0x50AD6E, 1)
	w.setb(u, 0xE, (w.ub(u, 0xE) - cost) & 0xFF)
	var crew_face := func() -> int: return face_of(w, rng, w.sb(u, 0xB))
	res = radio_scene(w, hooks, [["face", crew_face, 10, null], ["say", 0xA3, 10]])
	if res:
		return res
	res = hooks.dialog(0x51AEFC, [], 3)
	if res in AI_ABORT:
		hooks.flight.radio_close(-1)
		return res
	if res >= 0 and res <= 2:
		w.set_ds8(0x50AD6F, w.ds8(0x50AD6F) & [0xF1, 0xF2, 0xF3][res] | res + 1)
	res = radio_scene(w, hooks, [["close"], ["face", 0x10, 0xB, null], ["say", 0xC3, 0xB], ["close"]])
	if res:
		return res
	if w.radar:
		hooks.radar_close()
		set_radar_flag(w, 0)
		res = hooks.unit_panel()
		if res in AI_ABORT:
			return res
		res = hooks.map_redraw()
		if res in AI_ABORT:
			return res
		res = hooks.date_window()
		if res in AI_ABORT:
			return res
		set_radar_flag(w, 0)
	return 0


static func m08_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var p: Variant = M08_PIERS.get(w.ds8(0x50AD6F) & 0xF)
	if p == null:
		return 0
	for j in p[1]:
		var a: int = p[0] + 5 * j
		var x := static_s16(w, a)
		var y := static_s16(w, a + 2)
		set_height_tile(w, x, y, w.mem8(a + 4), 0x1E)
		if not w.radar:
			var res := hooks.redraw_hex(x, y)
			if res == 0x10000 or res == 0x20000:
				return res
	return 0


static func m08_fates(w: Pd2World, rng: Pd2Random) -> void:
	for k in mini(w.units.size() / 55, 254):
		if not (w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4):
			continue
		if not w.ub(k, 0) & 1:
			if w.ub(k, 9) == 0xFF or (rng.roll(100) & 0xFFFF) & 3 == 2:
				continue
			mark_crew(w, w.ub(k, 0xB), 1)
			if (rng.roll(100) & 0xFFFF) % 2 == 1:
				w.setb(k, 0, w.ub(k, 0) | 2)
			else:
				w.setb(k, 0, w.ub(k, 0) | 1)
				w.setb(k, 0xD, 0)
		elif (rng.roll(100) & 0xFFFF) & 3 != 2:
			mark_crew(w, w.ub(k, 0xB), 1 if (rng.roll(100) & 0xFFFF) % 2 == 1 else 2)


static func m08_end_code(w: Pd2World, rng: Pd2Random) -> int:
	var n := 0
	for k in range(40, 46):
		if w.ub(k, 0) & 1:
			n += 1
	var code := 0x80 if n == 6 else (0x83 if n == 5 else 0x82)
	m08_fates(w, rng)
	return code


static func m08_on_map(w: Pd2World) -> bool:
	for k in mini(w.units.size() / 55, 254):
		if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 9) != 0xFF:
			return true
	return false


## 0x4DE290 on group 0: the lowest crew (signed) among its members, 0xFF with none
static func m08_lead(w: Pd2World) -> int:
	var least := 0xFF
	for i in 16:
		var m := g(w, 0, 6 + i)
		if m != 0xFF:
			least = mini(least, Pd2World.s8(table_byte(w, 55 * m + 0xB)))
	return least


static func m08_scenario(w: Pd2World, rng: Pd2Random) -> void:
	w.set_ds8(0x50ADF2, m08_end_code(w, rng))


static func m08_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks, stale: Variant = null) -> int:
	var lead := func() -> int: return face_of(w, rng, m08_lead(w))
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if w.ds8(0x50AD6E) & 1:
			if not w.ds8(0x50AD72) & 1:
				ds_or(w, 0x50AD72, 1)
				var res := radio_scene(w, hooks, [["face", 1, 0x2A, 1], ["say", 0xAE, 0x2A], ["face", 0x10, 0x2A, 0],
						["say", 0xAF if w.ds8(0x50AD70) & 1 else 0xC4, 0x2A], ["close"]])
				if res:
					return res
				res = m08_start(w, rng, hooks)
				if res == 0x10000 or res == 0x20000:
					return res
			elif w.ds8(0x50AD72) & 0x3E < 0xC:
				var v := w.ds8(0x50AD72)
				w.set_ds8(0x50AD72, v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)
		if w.ds8(0x50AD72) & 0x3E == 4 and not w.ds8(0x50AD74) & 1:
			ds_or(w, 0x50AD74, 1)
			var res := radio_scene(w, hooks, [
					["face", 1, 0x2A, 1], ["say", 0xB0, 0x2A], ["face", 0x10, 0x2A, 0], ["say", 0xB1, 0x2A],
					["face", lead, 0xB, null], ["say", 0xB2, 0xB], ["say", 0xB3, 0x2A], ["face", 7, 0xB, null],
					["say", 0xB4, 0xB], ["say", 0xB5, 0x2A], ["face", lead, 0xB, null], ["say", 0xB6, 0xB], ["close"]])
			if res:
				return res
		if w.ds8(0x50AD72) & 0x3E == 8 and not w.ds8(0x50AD76) & 1 and w.ds8(0x50AD74) & 1:
			ds_or(w, 0x50AD76, 1)
			var res := radio_scene(w, hooks, [
					["face", 0, 0x2A, 1], ["say", 0xB7, 0x2A], ["face", 0x10, 0x2A, 0], ["say", 0xB8, 0x2A],
					["face", lead, 0xB, null], ["say", 0xB9, 0xB], ["say", 0xBA, 0x2A], ["face", 7, 0xB, null],
					["say", 0xBB, 0xB], ["say", 0xBC, 0x2A], ["say", 0xBD, 0xB], ["say", 0xBE, 0x2A],
					["say", 0xBF, 0xB], ["say", 0xC0, 0x2A], ["face", lead, 0xB, null], ["say", 0xC1, 0xB], ["close"]])
			if res:
				return res
		var r1 := flight_turn(w, rng, hooks)
		if r1 in AI_ABORT:
			return r1
	elif stage == 1:
		if not w.ds8(0x50AD70) & 1:
			var seen := false
			for k in 254:
				var f := w.ub(k, 0)
				if not f & 4:
					continue
				if w.ub(k, 0x36) == 0:
					if f & 0x10 or w.ub(k, 0xD) < 100 or f & 1:
						seen = true
				elif w.ub(k, 0xC) != 0xFF and w.ub(k, 0xD) < 100 and k >= 40 and k <= 45:
					seen = true
			if seen:
				w.set_ds8(0x50ADF1, 1)
				for j in 11:
					var grp := 21 + j
					Ai.group_retarget(w, grp, w.ds8(0x50AD95), w.ds8(0x50AD97))
					var t: Variant = M08_ALARM_TIMES[j] if j < 10 else stale
					if t != null:
						set_g(w, grp, 0x1C, int(t))
					set_g(w, grp, 2, g(w, grp, 2) & 0xDF | 0x10)
					set_g(w, grp, 0x22, 0)
				for j in 4:
					var grp := 32 + j
					Ai.group_retarget(w, grp, w.ds8(0x50AD95), (w.ds8(0x50AD97) - 1) & 0xFF)
					var v: int = (M08_LATE[j] + w.mission_turn) & 0xFFFF
					set_g(w, grp, 0x1D, v & 0xFF)
					set_g(w, grp, 0x1E, v >> 8)
				ds_or(w, 0x50AD70, 1)
		if w.ds8(0x50AD72) & 1:
			for k in 254:
				if not (w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 9) != 0xFF):
					continue
				var z: Variant = M08_ZONES.get(w.ds8(0x50AD6F) & 0xF)
				var x := w.sb(k, 9)
				var y := w.sb(k, 10)
				if z == null or not (x >= z[0] and x <= z[1] and y >= z[2] and y <= z[3]):
					continue
				var res := hooks.scroll(x, y)
				if res in AI_ABORT:
					return res
				res = hooks.dialog(0xC2, [w.ucrew(k, 0)], 2)
				if res in AI_ABORT:
					return res
				if res == 0:
					Action.take_off_map(w, k)
			if not m08_on_map(w):
				w.set_ds8(0x50ADF2, m08_end_code(w, rng))
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var table := -1
		var count := [0, 0, 0]
		for grp in [0, 2, 4]:
			if not g(w, grp, 5):
				continue
			for f in [0x1A, 0x18, 0x16, 0x1B, 0x19, 0x17]:
				set_g(w, grp, f, 0xFF)
			var sel := Pd2World.s8(g(w, grp, 0x1F))
			table = M08_LANDING.get(sel, table)
			for i in 16:
				var m := g(w, grp, 6 + i)
				if m == 0xFF:
					continue
				if table == -1 or not M08_LANDING.has(sel):
					w.fault = "m08 landing: group %d +0x1F = %d reads the stack or low memory" % [grp, sel]
					return 0
				var a: int = table + 4 * count[sel]
				w.mem_write(UNITS_ADDR + 55 * m + 9, w.mem8(a))
				w.mem_write(UNITS_ADDR + 55 * m + 10, w.mem8(a + 2))
				count[sel] += 1
		var rr: Variant = hooks.radar_open()
		var res: int = int(rr) if rr != null else Flight.grid_init(w, hooks.flight, 0)
		if res in AI_ABORT:
			return res
		var first := func() -> int: return face_of(w, rng, 1)
		res = radio_scene(w, hooks, [
				["face", first, 10, null], ["say", 0xA4, 10], ["face", 0x10, 0x2B, 0], ["say", 0xA5, 0x2B],
				["face", 7, 10, null], ["say", 0xA6, 10], ["say", 0xA7, 0x2B], ["say", 0xA8, 10], ["say", 0xA9, 0x2B],
				["face", 0, 0x2B, 1], ["say", 0xAA, 0x2B], ["face", first, 10, null], ["say", 0xAB, 10],
				["face", 7, 0x2B, 0], ["say", 0xAC, 0x2B], ["face", 0x10, 0x2B, 0], ["say", 0xAD, 0x2B], ["close"]])
		if res:
			return res
		var px := w.ds8(0x50AD95)
		var py := w.ds8(0x50AD97)
		for f in [G_TARGET_X, G_PREV_X, G_X]:
			set_g(w, 0, f, px)
			set_g(w, 0, f + 1, py)
		set_g(w, 0, 2, g(w, 0, 2) & 0xF | 0x20)
		for k in range(40, 46):
			var left := false
			for i in 12:
				if static_s16(w, 0x51AD88 + 4 * i):
					left = true
			if not left:
				if w.safe_hit("H8", "mission 8 targets: no unused point left for unit %d (the game loops): units %d-45 stay unplaced" % [k, k]):
					break
				w.fault = "m08 targets: no unused point left (an endless loop)"
				return 0
			var i := rng.r16(12)
			while static_s16(w, 0x51AD88 + 4 * i) == 0:
				i = rng.r16(12)
			var x := w.mem8(0x51AD88 + 4 * i)
			var y := w.mem8(0x51AD8A + 4 * i)
			w.setb(k, 9, x)
			w.setb(k, 10, y)
			w.setb(k, 7, x)
			w.setb(k, 8, y)
			w.mem_write(0x51AD88 + 4 * i, 0)
			w.mem_write(0x51AD89 + 4 * i, 0)
		ds_or(w, 0x50AD4E, 1)
	if not m08_on_map(w):
		w.set_ds8(0x50ADF2, m08_end_code(w, rng))
	return 0


# --- mission 10 (script 10, PD2 chunk 9: the sites and the control room; rules.m10_*) -----

const M10_GUARDS := {2: [0x14, 0x16, 0x19], 3: [0x15, 0x22], 4: [0x21, 0x20], 5: [0x18], 6: [0x17],
		7: [0x1B], 8: [0x1A], 9: [0x1C]}

const M10_STOCK := [[0x50668A, 0, 4], [0x506654, 0x0C0C0C0C, 4], [0x50668E, 0, 4], [0x506658, 0x0C0C, 2],
		[0x506692, 0, 1], [0x506680, 0x18181818, 4], [0x506686, 0x18181818, 4], [0x506693, 0x1818, 2],
		[0x506674, 0x18181818, 4], [0x50665A, 0x0C, 1], [0x506695, 0x18, 1], [0x506678, 0x18181818, 4],
		[0x5066D4, 0, 4], [0x5066E5, 0, 4], [0x5066D8, 0, 2], [0x5066E9, 0, 4], [0x5066FE, 0, 4],
		[0x5066ED, 0, 2], [0x50667C, 0, 4], [0x506684, 0, 1], [0x506685, 0, 1], [0x5066BF, 0x18, 1],
		[0x5066F2, 0, 2], [0x506702, 0, 1], [0x506706, 0, 41], [0x5066DA, 0x3C3C3C3C, 4],
		[0x506730, 0, 4], [0x5066DE, 0x3C3C3C3C, 4], [0x5066E0, 0x0F, 1], [0x5066E2, 0x3C3C, 2],
		[0x50672F, 0x3C, 1], [0x5066F4, 0x3C3C3C3C, 4], [0x5066E4, 0x3C, 1], [0x5066EF, 0x3C3C, 2],
		[0x5066F8, 0x3C3C3C3C, 4], [0x506703, 0x3C3C, 2], [0x5066F1, 0x3C, 1], [0x5066FC, 0x3C3C, 2],
		[0x506705, 0x3C, 1]]


static func m10_load(w: Pd2World) -> void:
	static_copy(w, 0x51B1A0, 0x51B1D0, 48)
	for k in 10:
		static_copy(w, 0x51B200 + 0x30 * k, 0x51B218 + 0x30 * k, 24)
	for k in 10:
		static_copy(w, 0x51B3E0 + 0xB0 * k, 0x51B438 + 0xB0 * k, 84)


static func m10_init(w: Pd2World, hooks: Hooks) -> int:
	for a in [0x50AD99, 0x50AD9B, 0x50AD9D, 0x50AD9F, 0x50ADA1, 0x50ADA3, 0x50ADA5, 0x50ADA7,
			0x50ADA9, 0x50ADAB, 0x50ADAD, 0x50ADAF]:
		w.set_ds16(a, 0)
	w.set_ds16(0x50AD95, 7)
	w.set_ds16(0x50AD97, 7)
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51B140 + i)
		w.ds[0xD1 + i] = w.mem8(0x51B160 + i)
	set_506651(w, 0x101)
	if w.ds8(0x50AD94):
		return w.ds8(0x50AD94)
	var t92 := Flight.s16(w.ds16(0x50AD92))
	for c in 64:
		var q := c * Pd2World.CREW
		if w.crew[q + 4] > t92 or w.crew[q + 2] != 0:
			continue
		Equipment.free_all(w, c)
		var grp := w.crew[q + 5]
		if grp == 0xFF:
			continue
		if grp >= 64:
			w.fault = "m10 init: crew %d in group %d, past the group table" % [c, grp]
			return 0
		if Action.group_drop_player(w, grp, c):
			var res := hooks.note(0x1CE) if hooks != null else 0
			if res < 0:
				return res
		w.setb(c, 0, w.ub(c, 0) & 0xFB)
	for e in M10_STOCK:
		for i in e[2]:
			w.mem_write(e[0] + i, (e[1] >> 8 * i) & 0xFF if i < 4 else 0)
	return 0x3C3C3C3C


## 0x453900: "HH:MM" of turn t from the start d over the digits of DS:0x515170 (rules.time_text)
static func time_text(w: Pd2World, t: int, d: int) -> Array:
	var v := (t + d) * 5
	var h := v / 60
	var m := v % 60
	if h > 23:
		h %= 24
	for p in [[0x515170, h / 10], [0x515171, h % 10], [0x515173, m / 10], [0x515174, m % 10]]:
		for base in w.static_mem:
			if p[0] >= base and p[0] < base + w.static_mem[base].size():
				w.mem_write(p[0], 0x30 + p[1])
	return ["time", t, d]


static func m10_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 0x1E:
		var r0 := hooks.line(0xA1)
		return r0 if r0 in AI_ABORT else 0
	if w.ub(u, 9) != 0x24 or w.ub(u, 10) != 0x29:
		var r1 := hooks.line(0xA4)
		return r1 if r1 in AI_ABORT else 0
	var res := Flight._radio_face(w, hooks.flight, 3, 0x3A, null)
	if not res in AI_ABORT:
		var when := time_text(w, w.mission_turn & 0xFFFF, (w.ds_506651 & 0xFF) | w.mem8(0x506652) << 8)
		res = hooks.flight.radio_say(0xA2, [when], 0x3A)
		if not res in AI_ABORT:
			res = Flight._radio_face(w, hooks.flight, face_of(w, rng, m08_lead(w)), 0xB, null)
			if not res in AI_ABORT:
				res = hooks.flight.radio_say(0xA3, [], 0xB)
				if not res in AI_ABORT:
					hooks.flight.radio_close(-1)
					if w.radar:
						hooks.radar_close()
						set_radar_flag(w, 0)
						res = hooks.unit_panel()
						if res in AI_ABORT:
							return res
						res = hooks.map_redraw()
						if res in AI_ABORT:
							return res
						res = hooks.date_window()
						if res in AI_ABORT:
							return res
						set_radar_flag(w, 0)
					w.set_ds8(0x50ADF2, 0x80)
					return 1
	hooks.flight.radio_close(-1)
	return res


static func m10_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var px := w.ds8(0x50AD95)
		var py := w.ds8(0x50AD97)
		for f in [G_X, G_PREV_X, G_TARGET_X]:
			set_g(w, 0, f, px)
			set_g(w, 0, f + 1, py)
		set_g(w, 0, 2, g(w, 0, 2) & 0xF | 0x20)
		set_g(w, 0, 0x1C, 0)
		set_g(w, 0, 0x22, 0)
		var a := 0x51B1A0
		for i in 16:
			var m := g(w, 0, 6 + i)
			if m != 0xFF:
				w.mem_write(UNITS_ADDR + 55 * m + 9, w.mem8(a))
				w.mem_write(UNITS_ADDR + 55 * m + 10, w.mem8(a + 2))
				a += 4
		var res := radio_scene(w, hooks, [["face", 3, 0x3A, null], ["say", 0x121, 0x3A], ["face", 10, 0xB, null],
				["say", 0x122, 0xB], ["close"]])
		if res:
			return res
		ds_or(w, 0x50AD4E, 1)
	if g(w, 0, 5) + g(w, 2, 5) + g(w, 4, 5) == 0:
		w.set_ds8(0x50ADF2, 0x82)
	return 0


static func m10_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	for n in 10:
		if hit_table(w, x, y, 0x51B200 + 0x30 * n, 6):
			return n + 1
	return -1


static func m10_break(w: Pd2World, hooks: Hooks, n: int) -> int:
	for j in 14:
		var a := 0x51B3E0 + 0xB0 * (n - 1) + 6 * j
		var x := static_s16(w, a)
		var y := static_s16(w, a + 2)
		set_height_tile(w, x, y, w.mem8(a + 4), w.mem8(a + 5))
		var res := hooks.redraw_hex(x, y)
		if res == 0x10000 or res == 0x20000:
			return res
	return 0


static func m10_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := w.mem8(0x50AC1F + 4 * i)
	if v < 1 or v > 10:
		if i > 0 and not w.safe_hit("C1", "mission 10 bomb hook: entry %d has no site (the game reads low memory and crashes): nothing breaks" % i):
			w.fault = "m10 bomb hook: an entry without a site reads low memory"
		return 0
	ds_or(w, 0x50AD50 + 2 * (v - 1), 1)
	for j in 16:
		for grp in M10_GUARDS.get(v, []):
			var a: int = UNITS_ADDR + 55 * g(w, grp, 6 + j) + 3
			var o := w.mem8(a)
			w.mem_write(a, o >> 4 | o & 0xF0)
	if v == 10:
		w.set_ds8(0x50ADF1, 1)
	return m10_break(w, hooks, v)


static func m10_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for n in range(1, 11):
		if w.ds8(0x50AD50 + 2 * (n - 1)) & 1:
			var res := m10_break(w, hooks, n)
			if res:
				return res
	return 0


# --- DASH mission 2 (script 12, DASH chunk 1: the sappers of groups 21 / 26; rules.m12_*) --

const M12_FIX21 := Vector2i(0x41, 0x3C)
const M12_FIX26 := Vector2i(0x46, 0x46)
const M12_PTS := {"a": [[0x26, 0x20], [0x27, 0x20]], "b": [[0x36, 0x28], [0x37, 0x28]],
		"c": [[0x37, 0x20], [0x38, 0x20]], "d": [[0x42, 0x28], [0x43, 0x28]]}
const M12_CHARGES := [[0x50AD50, 0x50AD51, 0x15, 0x50AD8A, [[0x37, 0x24], [0x38, 0x24]]],
		[0x50AD52, 0x50AD53, 0x1A, 0x50AD8C, [[0x26, 0x24], [0x27, 0x24]]],
		[0x50AD52, 0x50AD53, 0x1A, 0x50AD8C, [[0x36, 0x2C], [0x37, 0x2C]]],
		[0x50AD50, 0x50AD51, 0x15, 0x50AD8A, [[0x42, 0x2C], [0x43, 0x2C]]]]


static func m12_rnd(w: Pd2World, rng: Pd2Random, grp: int, pts: Array, check := -1) -> void:
	for j in 16:
		if g(w, check if check != -1 else grp, 6 + j) == 0xFF:
			continue
		var a := UNITS_ADDR + 55 * g(w, grp, 6 + j)
		w.mem_write(a + 7, pts[rng.r16(2)][0])
		w.mem_write(a + 8, pts[rng.r16(2)][1])


static func m12_fix(w: Pd2World, grp: int, p: Vector2i) -> void:
	for j in 16:
		var m := g(w, grp, 6 + j)
		if m != 0xFF:
			w.mem_write(UNITS_ADDR + 55 * m + 7, p.x)
			w.mem_write(UNITS_ADDR + 55 * m + 8, p.y)


static func m12_step(w: Pd2World, a: int) -> void:
	var v := w.ds8(a)
	w.set_ds8(a, v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)


static func m12_fuse(w: Pd2World, a: int) -> bool:
	var v := w.ds8(a)
	v = (v ^ (((v - 1) ^ v) & 0xF)) & 0xFF
	w.set_ds8(a, v)
	return v & 0xF == 0


static func m12_load(w: Pd2World) -> void:
	static_copy(w, 0x51C0A8, 0x51C0E8, 64)
	static_copy(w, 0x51C128, 0x51C218, 240)
	static_copy(w, 0x51C308, 0x51C3F8, 240)


static func m12_init(w: Pd2World) -> int:
	for p in [[0x50AD97, 7], [0x50AD9B, 7], [0x50AD99, 0xE], [0x50AD9D, 0xE], [0x50ADA1, 0xE],
			[0x50AD95, 0xB], [0x50AD9F, 8], [0x50ADA3, 9], [0x50ADA5, 0], [0x50ADA7, 3],
			[0x50ADA9, 0], [0x50ADAB, 4], [0x50ADAD, 0], [0x50ADAF, 5]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51C048 + i)
		w.ds[0xD1 + i] = w.mem8(0x51C068 + i)
	w.mem_write(0x5066E0, 0)
	set_506651(w, 0x36)
	return 0


static func m12_objective(w: Pd2World) -> int:
	var any := false
	for grp in [0, 2, 4]:
		if g(w, grp, 0x21) & 0xF in [2, 3]:
			any = true
	if not any:
		return 0x10A
	for grp in range(12, 20):
		if g(w, grp, 0x21) & 0xF == 4:
			return -1
	return 0x10B


static func m12_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var n := 0
	for k in 254:
		var f := w.ub(k, 0)
		if w.sb(k, 0x36) > 2 and w.ub(k, 0xD) and not f & 1 and f & 8 and f & 4 and w.sb(k, 9) > 0x3D and w.sb(k, 10) > 0x37:
			n += 1
	var res := hooks.message(0xAD, [n])
	return res if res in AI_ABORT else 0


static func m12_end_code(w: Pd2World, rng: Pd2Random) -> int:
	if w.ds8(0x50AD7D) & 0xF == 1 or w.ds8(0x50AD81) & 0xF == 1:
		return 0x80
	for k in 254:
		var f := w.ub(k, 0)
		if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and f & 4 and f & 1 and (rng.roll(100) & 0xFFFF) & 3 != 2:
			mark_crew(w, w.ub(k, 0xB), 2)
	return 0x82


static func m12_scenario(w: Pd2World, rng: Pd2Random) -> void:
	w.set_ds8(0x50ADF2, m12_end_code(w, rng))
	if w.ds8(0x50AD76) & 1:
		w.set_ds8(0x50ADF2, 0x83)


static func m12_blast(w: Pd2World, rng: Pd2Random, n: int, live: int, hooks: Hooks) -> int:
	var base := 0x51C128 + 0x3C * (n - 1)
	var skip := false
	if live:
		var r0 := script_blast_open(w, hooks)
		if r0 in AI_ABORT:
			return r0
		var x0 := static_s16(w, base)
		var y0 := static_s16(w, base + 2)
		r0 = hooks.scroll(x0, y0)
		if r0 in AI_ABORT:
			return r0
		r0 = hooks.blast_start(x0, y0)
		if r0 in AI_ABORT:
			return r0
		skip = r0 == 0x80000
	var easy := hooks.options & 2 != 0
	for j in 15:
		var x := static_s16(w, base + 4 * j)
		var y := static_s16(w, base + 4 * j + 2)
		if live:
			var bl := blast(w, hooks, x, y, skip)
			skip = bl[1]
			if bl[0]:
				return bl[0]
			for _i in 2:
				var o := occupant_raw(w, x, y)
				if o != -1:
					var dmg := Fire.fire_damage(w, rng, -1, 12, o, 4, easy)
					if dmg and Fire.apply_hit(w, rng, o, dmg, -1, 12, easy) == "destroyed":
						Action.destroy(w, o)
		set_height_tile(w, x, y, static_s16(w, 0x51C308 + 0x3C * (n - 1) + 4 * j),
				static_s16(w, 0x51C30A + 0x3C * (n - 1) + 4 * j))
		var r1 := hooks.redraw_hex(x, y)
		if r1 == 0x10000 or r1 == 0x20000:
			return r1
	if live:
		var r2 := hooks.blast_close()
		if r2 == 0x10000 or r2 == 0x20000:
			return r2
	return 0


static func m12_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for e in [[0x50AD8A, 4, 1], [0x50AD8C, 3, 2]]:
		var c := w.ds8(e[0]) >> 1 & 0x1F
		if c >= 2 and c <= 4:
			for n in ([e[1], e[2]] if c == 4 else [e[2]]):
				var res := m12_blast(w, rng, n, 0, hooks)
				if res in AI_ABORT:
					return res
	return 0


static func m12_lost(w: Pd2World, hooks: Hooks) -> int:
	return radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xA1, 10], ["say", 0xA6, 10], ["say", 0xA3, 10],
			["face", 0x11, 0x2B, 0], ["say", 0xA7, 0x2B], ["say", 0xA8, 10], ["close"]])


static func m12_alive(w: Pd2World, k: int) -> bool:
	var f := w.ub(k, 0)
	return w.ub(k, 0xD) != 0 and not f & 1 and f & 8 != 0


static func m12_lead_face(w: Pd2World) -> int:
	return 10 if m12_alive(w, 1) else (0xB if m12_alive(w, 16) else 0xD)


static func m12_charge(w: Pd2World, pts: Array) -> Array:
	for p in pts:
		var o := occupant_raw(w, p[0], p[1])
		if o == -1:
			continue
		var a := UNITS_ADDR + 55 * o
		if w.mem8(a + 0xD) and not w.mem8(a) & 1:
			for q in 6:
				if w.mem8(a + 0x1B + 2 * q) == 0xC:
					return [a, q]
	return []


static func m12_route(w: Pd2World, rng: Pd2Random, grp: int, other_has: int, mine: int, other: int) -> void:
	var fix := M12_FIX21 if grp == 0x15 else M12_FIX26
	var lo := "a" if grp == 0x15 else "c"
	var hi := "b" if grp == 0x15 else "d"
	var table: Dictionary
	if not other_has:
		table = {0: {0: "F", 1: lo, 2: "F", 3: hi, 4: "F"}, 2: {0: "F", 1: "F", 2: "F", 3: hi, 4: "F"}}
	else:
		table = {0: {0: lo, 1: lo, 2: hi, 3: hi, 4: "F"}, 2: {0: hi, 1: hi, 2: hi, 3: hi, 4: "F"}}
	var act: String = table.get(mine, {}).get(other, "")
	if act == "F":
		m12_fix(w, grp, fix)
	elif act != "":
		m12_rnd(w, rng, grp, M12_PTS[act])


static func m12_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var lead := func() -> int: return m12_lead_face(w)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if w.ds8(0x50AD76) & 1:
			for grp in range(20, 64):
				if Flight.group_alive(w, grp):
					for j in 16:
						var m := g(w, grp, 6 + j)
						if m != 0xFF and (Pd2World.s8(table_byte(w, 55 * m + 9)) == 1 or Pd2World.s8(table_byte(w, 55 * m + 10)) == 1):
							Action.take_off_map(w, m)
		var n := 0
		for grp in range(20, 64):
			if Flight.group_alive(w, grp):
				for j in 16:
					var m := g(w, grp, 6 + j)
					if m != 0xFF and Pd2World.s8(table_byte(w, 55 * m + 9)) > 0x3D and Pd2World.s8(table_byte(w, 55 * m + 10)) > 0x37:
						n += 1
		if n > 4:
			var any := false
			for j in 16:
				var m := g(w, 0, 6 + j)
				if m != 0xFF and m12_alive(w, m):
					any = true
			if not any:
				var r0 := m12_lost(w, hooks)
				if r0 in AI_ABORT:
					return r0
			else:
				var r1 := radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xA1, 10], ["say", 0xA9, 10],
						["face", lead, 0x2B, 0], ["say", 0xAA, 0x2B], ["close"]])
				if r1:
					return r1
			w.set_ds8(0x50AD7F, w.ds8(0x50AD7F) & 0xF2 | 2)
			w.set_ds8(0x50ADF2, m12_end_code(w, rng))
			return 0
		var r2 := flight_turn(w, rng, hooks)
		if r2 in AI_ABORT:
			return r2
	elif stage == 1:
		var players := 0
		for k in 254:
			if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4:
				players += 1
		if w.ds8(0x50AD76) & 0x3E > 5 and players:
			var r3 := radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xA1, 10], ["say", 0xA2, 10],
					["face", lead, 0x2B, 0], ["say", 0xAC, 0x2B], ["close"]])
			if r3:
				return r3
			w.set_ds8(0x50AD81, w.ds8(0x50AD81) & 0xF1 | 1)
			w.set_ds8(0x50ADF2, m12_end_code(w, rng))
			return 0
		if w.ds8(0x50AD50) & 0x3E == 2 and m12_fuse(w, 0x50AD51):
			var r4 := m12_blast(w, rng, 1, 1, hooks)
			if r4 in AI_ABORT:
				return r4
			m12_rnd(w, rng, 0x15, [[0x42, 0x2C], [0x43, 0x2C]])
			w.set_ds8(0x50ADF1, 1)
			m12_step(w, 0x50AD50)
			m12_step(w, 0x50AD8A)
		if w.ds8(0x50AD52) & 0x3E == 2 and m12_fuse(w, 0x50AD53):
			var r5 := m12_blast(w, rng, 2, 1, hooks)
			if r5 in AI_ABORT:
				return r5
			m12_rnd(w, rng, 0x1A, [[0x36, 0x2C], [0x37, 0x2C]], -1 if w.fix_bugs else 0x15)     # (M2)
			w.set_ds8(0x50ADF1, 1)
			m12_step(w, 0x50AD52)
			m12_step(w, 0x50AD8C)
		if w.ds8(0x50AD52) & 0x3E == 6 and m12_fuse(w, 0x50AD53):
			var r6 := m12_blast(w, rng, 3, 1, hooks)
			if r6 in AI_ABORT:
				return r6
			m12_fix(w, 0x1A, M12_FIX26)
			m12_step(w, 0x50AD52)
			m12_step(w, 0x50AD8C)
		if w.ds8(0x50AD50) & 0x3E == 6 and m12_fuse(w, 0x50AD51):
			var r7 := m12_blast(w, rng, 4, 1, hooks)
			if r7 in AI_ABORT:
				return r7
			m12_fix(w, 0x15, M12_FIX21)
			m12_step(w, 0x50AD50)
			m12_step(w, 0x50AD8A)
		if w.ds8(0x50AD76) & 1 and w.ds8(0x50AD76) & 0x3E < 0x3C:
			m12_step(w, 0x50AD76)
		var n21 := 0
		var n26 := 0
		for j in 16:
			for grp in [0x15, 0x1A]:
				var m := g(w, grp, 6 + j)
				if m != 0xFF:
					for q in 6:
						if table_byte(w, 55 * m + 0x1B + 2 * q) == 0xC:
							if grp == 0x15:
								n21 += 1
							else:
								n26 += 1
		var sa := w.ds8(0x50AD50) >> 1 & 0x1F
		var sb := w.ds8(0x50AD52) >> 1 & 0x1F
		if n21 == 0:
			m12_route(w, rng, 0x15, n26, sa, sb)
		if n26 == 0:
			m12_route(w, rng, 0x1A, n21, sb, sa)
		for e in M12_CHARGES:
			var want := 0 if e[4][0][1] == 0x24 else 4
			if w.ds8(e[0]) & 0x3E != want:
				continue
			var hit := m12_charge(w, e[4])
			if hit.is_empty():
				continue
			var ua: int = hit[0]
			var q: int = hit[1]
			w.mem_write(ua + 0x1B + 2 * q, 0xFF)
			w.mem_write(ua + 0x1C + 2 * q, w.mem8(ua + 0x1C + 2 * q) & 0xC0)
			w.set_ds8(e[1], w.ds8(e[1]) & 0xF2 | 2)
			for j in 16:
				var m := g(w, e[2], 6 + j)
				if m != 0xFF and table_byte(w, 55 * m + 0xD) and not table_byte(w, 55 * m) & 1:
					w.mem_write(UNITS_ADDR + 55 * m + 8, e[4][0][1] - 4)
			m12_step(w, e[0])
			m12_step(w, e[3])
		if not w.ds8(0x50AD76) & 1:
			var dead := n21
			for k in 254:
				var f := w.ub(k, 0)
				if w.sb(k, 0x36) > 2 and f & 4 and f & 8 and f & 1:
					dead += 1
			if dead > 0x31:
				for grp in range(20, 64):
					if Flight.group_alive(w, grp):
						for j in 16:
							var m := g(w, grp, 6 + j)
							if m != 0xFF:
								var a2 := UNITS_ADDR + 55 * m
								if Pd2World.s8(w.mem8(a2 + 10)) < Pd2World.s8(w.mem8(a2 + 9)):
									w.mem_write(a2 + 8, 1)
								else:
									w.mem_write(a2 + 7, 1)
				ds_or(w, 0x50AD76, 1)
		if not w.ds8(0x50AD64) & 1 and (w.ds8(0x50AD50) & 0x3E < 4 or w.ds8(0x50AD52) & 0x3E < 4):
			var nin := 0
			for k in 254:
				var f := w.ub(k, 0)
				var y := w.sb(k, 10)
				if w.ub(k, 0x36) == 0 and f & 8 and w.ub(k, 0xD) and not f & 1 and w.sb(k, 9) > 0x20 and y > 0x25 and y < 0x30:
					nin += 1
			if nin > 1:
				if w.ds8(0x50AD64) & 0x3E > 5:
					w.set_ds8(0x50AD50, w.ds8(0x50AD50) & 0xC9 | 8)
					w.set_ds8(0x50AD52, w.ds8(0x50AD52) & 0xC9 | 8)
					m12_fix(w, 0x15, M12_FIX21)
					m12_fix(w, 0x1A, M12_FIX26)
					ds_or(w, 0x50AD64, 1)
				m12_step(w, 0x50AD64)
	if w.ds8(0x50AD4E) & 1:
		var ground := 0
		for k in 254:
			if w.ub(k, 0xD) and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.mem8(0x506734 + 16 * w.sb(k, 0xB) + 3) == 0:
				ground += 1
		if not ground:
			if not w.ds8(0x50AD76) & 1:
				var r8 := m12_lost(w, hooks)
				if r8 in AI_ABORT:
					return r8
				w.set_ds8(0x50AD7D, w.ds8(0x50AD7D) & 0xF2 | 2)
			else:
				var r9 := radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xA1, 10], ["say", 0xA2, 10],
						["say", 0xA3, 10], ["face", 0x11, 0x2B, 0], ["say", 0xA4, 0x2B], ["say", 0xA5, 10], ["close"]])
				if r9:
					return r9
				w.set_ds8(0x50AD7D, w.ds8(0x50AD7D) & 0xF1 | 1)
			w.set_ds8(0x50ADF2, m12_end_code(w, rng))
		return 0
	group_scan(w)
	var px := w.ds8(0x50AD95)
	var py := w.ds8(0x50AD97)
	for f in [G_X, G_PREV_X, G_TARGET_X]:
		set_g(w, 0, f, px)
		set_g(w, 0, f + 1, py)
	set_g(w, 0, 2, g(w, 0, 2) & 0xF | 0x20)
	set_g(w, 0, 0x1C, 0)
	set_g(w, 0, 0x22, 0)
	var a := 0x51C0A8
	for i in 16:
		var m := g(w, 0, 6 + i)
		if m != 0xFF:
			w.mem_write(UNITS_ADDR + 55 * m + 9, w.mem8(a))
			w.mem_write(UNITS_ADDR + 55 * m + 10, w.mem8(a + 2))
			a += 4
	ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH mission 3 (script 14, DASH chunk 3: hold until the reserve arrives; rules.m14_*) -

const M14_FALLBACK := [[8, 0xE], [8, 0xE], [8, 0xE], [0xE, 8], [0xE, 8], [8, 0xE], [8, 0xE], [0xE, 8], [0xE, 8], [0xE, 8]]


static func m14_load(w: Pd2World) -> void:
	static_copy(w, 0x51C840, 0x51C878, 52)


static func m14_init(w: Pd2World) -> int:
	for p in [[0x50AD99, 0xE], [0x50ADA7, 0xE], [0x50ADA9, 0xE], [0x50ADAD, 0xE], [0x50AD95, 0xC],
			[0x50AD97, 8], [0x50AD9B, 5], [0x50AD9D, 0xC], [0x50AD9F, 5], [0x50ADA1, 10],
			[0x50ADA3, 5], [0x50ADA5, 8], [0x50ADAB, 8], [0x50ADAF, 10]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51C808 + i)
		w.ds[0xD1 + i] = w.mem8(0x5242A0 + i)
	set_506651(w, 0x5A)
	return 0


static func m14_fates(w: Pd2World, rng: Pd2Random, code: int) -> void:
	if not code in [0x80, 0x82, 0x83]:
		return
	for grp in 20:
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m == 0xFF:
				continue
			var a := UNITS_ADDR + 55 * m
			var dead := w.mem8(a) & 1
			if code == 0x82:
				if not dead:
					if rng.r16(100) & 1 == 0 and rng.r16(100) & 1 == 0:
						w.mem_write(a, w.mem8(a) | 1)
						w.mem_write(a + 0xD, 0)
						if rng.r16(100) & 1 == 0:
							mark_crew(w, w.mem8(a + 0xB), 2)
				elif rng.r16(100) & 1 == 0 and rng.r16(100) & 1 == 0:
					mark_crew(w, w.mem8(a + 0xB), 2)
			elif dead and rng.r16(100) % 3 == 1:
				mark_crew(w, w.mem8(a + 0xB), 2)


static func m14_scenario(w: Pd2World, rng: Pd2Random) -> void:
	w.set_ds8(0x50ADF2, 0x82)
	m14_fates(w, rng, 0x82)
	for c in 64:
		var q := c * Pd2World.CREW
		if w.crew[q + 2] == 0 and w.crew[q + 4] == 2 and not w.ub(c, 0) & 8:
			w.crew[q + 6] &= 0xFC
			w.crew[q + 4] = 3
			w.crew[q + 7] = 0


static func m14_lost(w: Pd2World) -> int:
	var n := 0
	for k in 254:
		var f := w.ub(k, 0)
		if (w.sb(k, 0x36) > 2 or f & 8) and (w.ub(k, 0xD) == 0 or f & 1):
			n += 1
	return n


static func m14_call_up(w: Pd2World, grp: int, air: int, most: int) -> int:
	var n := 0
	for c in 64:
		if n >= most:
			break
		var q := c * Pd2World.CREW
		if w.crew[q + 4] != 3 or w.crew[q + 2] != 0 or w.crew[q + 3] != air:
			continue
		set_g(w, grp, 6 + n, c)
		w.crew[q + 4] = 2
		w.crew[q + 6] &= 0xFC
		w.crew[q + 7] = 0
		n += 1
		w.setb(c, 0xD, w.mem8(0x50ADF7 + 31 * w.sb(c, 0xC)))
		for i in 6:
			if w.ub(c, 0xF + 2 * i) != 0xFF:
				w.setb(c, 0x10 + 2 * i, w.ub(c, 0x10 + 2 * i) & 0xCF)
		for i in 12:
			if w.ub(c, 0x1B + 2 * i) != 0xFF:
				w.setb(c, 0x1C + 2 * i, w.mem8(0x50B835 + 12 * w.sb(c, 0x1B + 2 * i)) & 0x3F)
		w.setb(c, 1, 0)
		w.setb(c, 2, w.ub(c, 2) & 0xF0)
	set_g(w, grp, 5, n)
	return n


static func m14_form(w: Pd2World, grp: int, sticky: bool) -> void:
	if sticky:
		set_g(w, grp, 3, g(w, grp, 3) | 1)
	else:
		set_g(w, grp, 0x16, g(w, grp, 0x18))
		set_g(w, grp, 0x17, g(w, grp, 0x19))
	set_g(w, grp, 2, g(w, grp, 2) & 0xDF | 0x11)
	set_g(w, grp, 0x1C, 0)
	set_g(w, grp, 0x22, 0)


static func m14_send(w: Pd2World) -> void:
	for grp in [0x14, 0x15]:
		set_g(w, grp, 2, g(w, grp, 2) & 0xEF | 0x20)
	ds_or(w, 0x50AD50, 1)
	w.set_ds8(0x50ADF1, 2)


static func m14_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
		if w.ds8(0x50AD76) & 1:
			for k in 254:
				var f := w.ub(k, 0)
				var x := w.sb(k, 9)
				var y := w.sb(k, 10)
				if w.sb(k, 0x36) > 2 and (f & 8 or w.ub(k, 0xD)) and not f & 1 and (x == 0x45 or x == 0x46 or y == 0x45 or y == 0x46):
					Action.take_off_map(w, k)
			if w.ds8(0x50AD76) & 0x3E < 0x3C:
				m12_step(w, 0x50AD76)
		if not w.ds8(0x50AD8C) & 1:
			var lost := 0
			var alive := 0
			for k in 254:
				if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 8:
					if w.ub(k, 0xD) == 0 or w.ub(k, 0) & 1:
						lost += 1
					else:
						alive += 1
			var t := w.mission_turn & 0xFFFF
			if alive and ((not lost and t >= 0xF) or (lost and t >= 0xA)):
				m14_call_up(w, 2, 0, 3)
				m14_form(w, 2, true)
				var n3 := m14_call_up(w, 3, 1, 2)
				if n3 < (g(w, 2, 5) + 1) / 2:
					var r1 := hooks.line(0x51C8AC)
					return 0x20000 if r1 == -3 else (0x40000 if r1 == -2 else 0x10000)
				m14_form(w, 3, false)
				m14_call_up(w, 4, 0, 3)
				m14_form(w, 4, true)
				var n5 := m14_call_up(w, 5, 1, 2)
				if n5 < (g(w, 4, 5) + 1) / 2:
					var r2 := hooks.line(0x51C8BC)
					return 0x20000 if r2 == -3 else (0x40000 if r2 == -2 else 0x10000)
				m14_form(w, 5, false)
				if g(w, 3, 5) + n5:
					var rr: Variant = hooks.radar_open()
					var r3: int = int(rr) if rr != null else Flight.grid_init(w, hooks.flight, 0)
					if r3 in AI_ABORT:
						return r3
					for c in 64:
						var q := c * Pd2World.CREW
						if w.ub(c, 0x36) == 0 and w.crew[q + 4] == 2 and w.crew[q + 2] == 0:
							w.crew[q + 4] = w.ds8(0x50AD8E)
							w.setb(c, 0, w.ub(c, 0) | 4)
					var sel := func() -> int:
						if w.crew[16 + 5] == 0 and w.ub(1, 0xD) and not w.ub(1, 0) & 1:
							return 10
						return 0xB if w.crew[16 * 16 + 5] == 0 and w.ub(16, 0xD) and not w.ub(16, 0) & 1 else 0xD
					var when := func() -> Array:
						return [time_text(w, (w.mission_turn + 4) & 0xFFFF, (w.ds_506651 & 0xFF) | w.mem8(0x506652) << 8)]
					r3 = radio_scene(w, hooks, [
							["face", 8, 0x3A, null], ["say", 0xA6, 0x3A], ["face", sel, 0xB, null], ["say", 0xA7, 0xB],
							["close", 3], ["face", 8, 0x2A, 1], ["face", 1, 0x2A, 0], ["say", 0xA8, 0x2A],
							["say", 0xA9, 0xB], ["say", 0xAA, 0x2A, when], ["close"]])
					if r3:
						return r3
				ds_or(w, 0x50AD8C, 1)
	elif stage == 1:
		var go_on := 1
		if not w.ds8(0x50AD50) & 1:
			if not w.ds8(0x50AD76) & 1 and (g(w, 8, 2) & 0xC0 or g(w, 10, 2) & 0xC0) \
					and not g(w, 0x14, 2) & 0x30 and not g(w, 0x15, 2) & 0x30:
				m14_send(w)
			if not w.ds8(0x50AD50) & 1 and not w.ds8(0x50AD76) & 1:
				if w.ds8(0x50AD8C) & 1 and m14_lost(w) > 0x31:
					m14_send(w)
			elif not w.ds8(0x50AD50) & 1:
				go_on = 2
		if go_on == 1 and not w.ds8(0x50AD76) & 1:
			var n := 0
			for k in 254:
				var f := w.ub(k, 0)
				if w.sb(k, 0x36) > 2 and ((w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and f & 8) or (not f & 9 and f & 4)):
					n += 1
			if n < 0x19:
				for k in 254:
					var f := w.ub(k, 0)
					if w.sb(k, 0x36) > 2 and f & 8 and w.ub(k, 0xD) and not f & 1:
						w.setb(k, 3, w.ub(k, 3) & 0xF | 0x50)
						var x := w.sb(k, 9)
						var y := w.sb(k, 10)
						if 0x45 - x < 0x46 - y:
							w.setb(k, 7, 0x45)
							w.setb(k, 8, w.ub(k, 10))
						else:
							w.setb(k, 8, 0x46)
							var bx := w.ub(k, 9)
							w.setb(k, 7, (bx - 1) & 0xFF if bx == 0x2A or bx == 0x2D else bx)
				ds_or(w, 0x50AD76, 1)
			go_on = 1 if w.ds8(0x50AD76) & 1 else 0
		if go_on != 0:
			for i in 10:
				var grp := 0x16 + i
				if g(w, grp, 2) & 0x30 != 0x30 and Flight.group_alive(w, grp):
					var any := false
					for j in 16:
						var m := g(w, grp, 6 + j)
						if m != 0xFF:
							var f := table_byte(w, 55 * m)
							if f & 8 and table_byte(w, 55 * m + 0xD) and not f & 1 and Pd2World.s8(table_byte(w, 55 * m + 9)) >= 0 \
									and Pd2World.s8(table_byte(w, 55 * m + 10)) >= 0:
								any = true
					if not any:
						set_g(w, grp, 2, g(w, grp, 2) | 0x30)
						Ai.group_retarget(w, grp, M14_FALLBACK[i][0], M14_FALLBACK[i][1])
	if w.ds8(0x50AD4E) & 1:
		var counts := []
		for grp in [0, 2]:
			var n := 0
			for j in 16:
				var m := g(w, grp, 6 + j)
				if m != 0xFF:
					var f := table_byte(w, 55 * m)
					if table_byte(w, 55 * m + 0x36) == 0 and f & 8 and (table_byte(w, 55 * m + 0xD) or not f & 1):
						n += 1
			counts.append(n)
		if counts[0] + counts[1] == 0:
			if not w.ds8(0x50AD76) & 1:
				if w.ds8(0x50AD8C) & 1 and g(w, 3, 2) & 0x30 != 0x30 and g(w, 5, 2) & 0x30 != 0x30:
					var r4 := radio_scene(w, hooks, [["face", 1, 10, null], ["say", 0xAB, 10], ["face", 0xD, 0x2B, 0],
							["face", 3, 0x2B, 1], ["say", 0xAC, 0x2B], ["say", 0xAD, 10], ["close"]])
					if r4:
						return r4
				w.set_ds8(0x50ADF2, 0x82)
				m14_fates(w, rng, 0x82)
				return 0
			var sign0 := [["sign", g(w, 0, 1)]]
			var r5 := radio_scene(w, hooks, [["face", 0x12, 10, null], ["say", 0xB5, 10, sign0], ["say", 0xB6, 10],
					["say", 0xB7, 10], ["close"]])
			if r5:
				return r5
			w.set_ds8(0x50ADF2, 0x80)
			m14_fates(w, rng, 0x80)
			return 0
		if w.ds8(0x50AD76) & 0x3E > 5:
			var grp := 0 if counts[0] else 2
			var sign := [["sign", g(w, grp, 1)]]
			var face := 0xD
			if w.crew[16 + 5] == grp and m12_alive(w, 1):
				face = 10
			elif w.crew[16 * 16 + 5] == grp and m12_alive(w, 16):
				face = 0xB
			var r6 := radio_scene(w, hooks, [["face", 0x12, 10, null], ["say", 0xB5, 10, sign], ["face", face, 0x2B, 0],
					["say", 0xB8, 0x2B, sign], ["say", 0xB6, 10, sign], ["close"]])
			if r6:
				return r6
			w.set_ds8(0x50ADF2, 0x80)
			m14_fates(w, rng, 0x80)
			return 0
	else:
		group_scan(w)
		set_g(w, 0, G_X, w.ds8(0x50AD95))
		set_g(w, 0, G_X + 1, w.ds8(0x50AD97))
		set_g(w, 0, 0x1C, 0)
		set_g(w, 0, 0x22, 0)
		var a := 0x51C840
		for i in 16:
			var m := g(w, 0, 6 + i)
			if m != 0xFF:
				var base := UNITS_ADDR + 55 * m
				w.mem_write(base + 9, w.mem8(a))
				w.mem_write(base + 10, w.mem8(a + 2))
				w.mem_write(base, w.mem8(base) | 8)
				a += 4
		ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH mission 4 (script 15, DASH chunk 4: the two bridges and their gates; rules.m15_*) -

## gate b: [its hex, its four hexes, its DS:0x50AD68 bit, its bridge's flag, its blown flag, its shut flag]
const M15_GATE := {0: [Vector2i(0x34, 0x28), [Vector2i(0x33, 0x1C), Vector2i(0x34, 0x1C), Vector2i(0x32, 0x1D), Vector2i(0x33, 0x1D)], 0x40, 0x50AD50, 0x50AD64, 0x50AD6E],
		1: [Vector2i(0x13, 0x1C), [Vector2i(0x11, 0x24), Vector2i(0x12, 0x24), Vector2i(0x10, 0x25), Vector2i(0x11, 0x25)], 0x80, 0x50AD52, 0x50AD66, 0x50AD70]}
const M15_CLOSED := [[199, 0x1E], [200, 0x1E], [0xC9, 0x1E], [0xCA, 0x20]]
const M15_OPEN := [[0xBF, 0x1E], [0xC0, 0x20], [0xB8, 0x1E], [0xC3, 0x20]]
const M15_WALLS := [[0x50AD60, 0x40, [[0x33, 0x1B, 0xDD, 0x1E], [0x34, 0x1B, 0xDE, 0x1E]]],
		[0x50AD60, 0x80, [[0x33, 0x1C, 0xDF, 0x1E], [0x34, 0x1C, 0xE0, 0x1E]]],
		[0x50AD61, 0xF, [[0x33, 0x1D, 0xE1, 0x1E], [0x34, 0x1D, 0xE2, 0x1E]]],
		[0x50AD62, 0x40, [[0x11, 0x23, 0xDD, 0x1E], [0x12, 0x23, 0xDE, 0x1E]]],
		[0x50AD62, 0x80, [[0x11, 0x24, 0xDF, 0x1E], [0x12, 0x24, 0xE0, 0x1E]]],
		[0x50AD63, 0xF, [[0x11, 0x25, 0xE1, 0x1E], [0x12, 0x25, 0xE2, 0x1E]]],
		[0x50AD64, 1, [[0x33, 0x27, 0xE4, 0x26], [0x34, 0x27, 0xE5, 0x24], [0x33, 0x28, 0xE6, 0x26], [0x34, 0x28, 0xE7, 0x24],
				[0x35, 0x28, 0xE8, 0x24], [0x33, 0x29, 0xE9, 0x26], [0x34, 0x29, 0xEA, 0x24]]],
		[0x50AD66, 1, [[0x12, 0x1B, 0xE4, 0x26], [0x13, 0x1B, 0xE5, 0x24], [0x12, 0x1C, 0xE6, 0x26], [0x13, 0x1C, 0xE7, 0x24],
				[0x14, 0x1C, 0xE8, 0x24], [0x12, 0x1D, 0xE9, 0x26], [0x13, 0x1D, 0xEA, 0x24]]]]


static func m15_load(w: Pd2World) -> void:
	for c in [[0x51C920, 0x51C930, 16], [0x51C940, 0x51C968, 40], [0x51C990, 0x51C9F0, 96],
			[0x51CA50, 0x51CA70, 28], [0x51CA90, 0x51CAB0, 28], [0x51CAD0, 0x51CAE0, 12]]:
		static_copy(w, c[0], c[1], c[2])


static func m15_init(w: Pd2World) -> int:
	for p in [[0x50AD97, 7], [0x50AD9B, 7], [0x50ADAB, 7], [0x50AD95, 9], [0x50AD99, 0], [0x50AD9D, 0],
			[0x50AD9F, 10], [0x50ADA1, 0], [0x50ADA3, 0xD], [0x50ADA5, 0xE], [0x50ADA7, 5],
			[0x50ADA9, 0xE], [0x50ADAD, 0xE], [0x50ADAF, 9]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51C8E8 + i)
		w.ds[0xD1 + i] = w.mem8(0x5242C8 + i)
	set_506651(w, 0x54)
	var t92 := Flight.s16(w.ds16(0x50AD92))
	var n := 0
	for k in 254:
		if w.ub(k, 0x36) == 0 and w.mem8(0x506734 + 16 * w.sb(k, 0xB) + 4) <= t92:
			for p in 6:
				if w.ub(k, 0x1B + 2 * p) == 0xC and w.ub(k, 0x1C + 2 * p) & 0x3F:
					n += 1
	var old := w.mem8(0x5066E0)
	w.mem_write(0x5066E0, old + (0xE - ((n + old) & 0xFF)))
	return 0


static func m15_menu(w: Pd2World, u: int) -> Array:
	var p := Vector2i(w.ub(u, 9), w.ub(u, 10))
	if p == Vector2i(0x13, 0x1C) or p == Vector2i(0x34, 0x28):
		return [1, 0x51CB00]
	if not w.ds8(0x50AD68) & 1:
		return [1, 0x51CAF0]
	return [0, -1]


static func m15_tiles(w: Pd2World, hooks: Hooks, hexes: Array, tiles: Array) -> int:
	for i in hexes.size():
		set_height_tile(w, hexes[i].x, hexes[i].y, tiles[i][0], tiles[i][1])
	for h in hexes:
		var res := hooks.redraw_hex(h.x, h.y)
		if res == 0x10000 or res == 0x20000:
			return res
	return 0


static func m15_line_code(res: int) -> int:
	return {-3: 0x20000, -2: 0x40000, -1: 0x10000}.get(res, 0)


static func m15_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var pos := Vector2i(w.ub(u, 9), w.ub(u, 10))
	var gate := -1
	for gk in M15_GATE:
		if M15_GATE[gk][0] == pos:
			gate = gk
	if gate == -1:
		if w.ds8(0x50AD68) & 1:
			return 0
		if w.sb(u, 0xE) > 9:
			w.setb(u, 0xE, (w.ub(u, 0xE) - 10) & 0xFF)
			var r0 := hooks.box(0xBC, [], 0)
			if r0 in AI_ABORT:
				return r0
			if r0 != 1:
				w.setb(u, 0xE, (w.ub(u, 0xE) + 10) & 0xFF)
				return 0
			ds_or(w, 0x50AD68, 1)
			for k in range(27, 31):
				w.setb(k, 0x36, 0)
			return 0
		return m15_line_code(hooks.line(0x1E))
	var gd: Array = M15_GATE[gate]
	var hexes: Array = gd[1]
	var bit: int = gd[2]
	if w.sb(u, 0xE) < 0x14:
		return m15_line_code(hooks.line(0x1E))
	var msg := 0xB8
	if w.ds8(gd[3]) & 1:
		msg = 0xBA
	elif w.ds8(gd[4]) & 1:
		msg = 0xBB
	elif not w.ds8(0x50AD68) & bit:
		var r1 := hooks.box(0xB6, [], 0)
		if r1 in AI_ABORT:
			return r1
		if r1 != 1:
			return 0
		w.setb(u, 0xE, (w.ub(u, 0xE) - 0x14) & 0xFF)
		r1 = m15_tiles(w, hooks, hexes, M15_CLOSED)
		if r1:
			return r1
		ds_or(w, 0x50AD68, bit)
		ds_or(w, gd[5], 0x40)
	else:
		var o := occupant_raw(w, hexes[1].x, hexes[1].y)
		if o != -1:
			var r2 := hooks.line(0xB9, [["machine", table_byte(w, 55 * o + 0xC)]])
			return r2 if r2 in AI_ABORT else 0
		var r3 := hooks.box(0xB7, [], 0)
		if r3 in AI_ABORT:
			return r3
		if r3 != 1:
			return 0
		w.setb(u, 0xE, (w.ub(u, 0xE) - 0x14) & 0xFF)
		r3 = m15_tiles(w, hooks, hexes, M15_OPEN)
		if r3:
			return r3
		w.set_ds8(0x50AD68, w.ds8(0x50AD68) & ~bit & 0xFF)
	var r4 := hooks.line(msg)
	return r4 if r4 in AI_ABORT else 0


static func m15_find(w: Pd2World, x: int, y: int, table: int, base: int) -> int:
	for i in 7:
		if static_s16(w, table + 4 * i) == x and static_s16(w, table + 4 * i + 2) == y:
			return base + i
	return -1


static func m15_ask(hooks: Hooks, msg: int) -> Variant:
	var res := hooks.box(msg, [], 0)
	if res in AI_ABORT:
		return res
	return null if res == 1 else -2


static func m15_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var p := Vector2i(x, y)
	# (M5: the walls' and gates' broken flags are 0xC bytes on: the bomb hook sets DS:0x50AD60-67)
	var off := 0xC if w.fix_bugs else 0
	var idx := m15_find(w, x, y, 0x51CA50, 0x19)
	var site := 0
	if idx == -1 or w.ds8(0x50AD50) & 1:
		idx = m15_find(w, x, y, 0x51CA90, 0x12)
		site = 1
		if idx == -1 or w.ds8(0x50AD52) & 1:
			if w.ds8(0x50AD50) & 1:
				if p == Vector2i(0x33, 0x1B):
					return -1 if w.ds8(0x50AD54 + off) & 0x40 else 3
				if p == Vector2i(0x34, 0x1C):
					return -1 if w.ds8(0x50AD54 + off) & 0x80 else 3
				if p == Vector2i(0x33, 0x1D):
					return -1 if w.ds8(0x50AD55 + off) & 0xF else 3
			if w.ds8(0x50AD52) & 1:
				if p == Vector2i(0x11, 0x23):
					return -1 if w.ds8(0x50AD56 + off) & 0x40 else 4
				if p == Vector2i(0x12, 0x24):
					return -1 if w.ds8(0x50AD56 + off) & 0x80 else 4
				if p == Vector2i(0x11, 0x25):
					return -1 if w.ds8(0x50AD57 + off) & 0xF else 4
			if p == Vector2i(0x34, 0x28):
				if not w.ds8(0x50AD58 + off) & 0x41:
					return 5
			elif p == Vector2i(0x13, 0x1C) and not w.ds8(0x50AD5A + off) & 0x41:
				return 6
			return -1
	var flag_a := 0x50AD4E + 2 * idx
	var state := 0x50AD50 + 2 * site
	var code := 0x15 + site
	var msg := 0xC3
	if not w.ds8(state) & 0x40:
		var r0: Variant = m15_ask(hooks, 0xC0)
		if r0 != null:
			return r0
		ds_or(w, state, 0x40)
		ds_or(w, flag_a, 1)
		return code
	if not w.ds8(state) & 0x80:
		if not w.ds8(flag_a) & 1:
			var r1: Variant = m15_ask(hooks, 0xC1)
			if r1 != null:
				return r1
			ds_or(w, state, 0x80)
			ds_or(w, flag_a, 1)
			return code
	elif w.ds8(state + 1) & 0xF:
		msg = 0xC4
	elif not w.ds8(flag_a) & 1:
		var r2: Variant = m15_ask(hooks, 0xC2)
		if r2 != null:
			return r2
		var r3 := hooks.line(0xC5)
		if r3 in AI_ABORT:
			return r3
		w.set_ds8(state + 1, w.ds8(state + 1) & 0xF1 | 1)
		if site == 1 or w.fix_bugs:              # (M4: bridge A's third charge marks its point too)
			ds_or(w, flag_a, 1)
		return code
	var r4 := hooks.line(msg)
	return r4 if r4 in AI_ABORT else -2


static func m15_walls(w: Pd2World, hooks: Hooks) -> int:
	for i in M15_WALLS.size():
		var e: Array = M15_WALLS[i]
		if not w.ds8(e[0]) & e[1]:
			continue
		for h in e[2]:
			set_height_tile(w, h[0], h[1], h[2], h[3])
		if i == 5:
			w.set_ds8(0x50AD63, w.ds8(0x50AD63) & 0xF1 | 1)
		for h in e[2]:
			var res := hooks.redraw_hex(h[0], h[1])
			if res == 0x10000 or res == 0x20000:
				return res
	return 0


static func m15_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var p := Vector2i(Pd2World.s8(w.mem8(0x50AC1C + 4 * i)), Pd2World.s8(w.mem8(0x50AC1D + 4 * i)))
	if p == Vector2i(0x33, 0x1B):
		ds_or(w, 0x50AD60, 0x40)
	elif p == Vector2i(0x34, 0x1C):
		ds_or(w, 0x50AD60, 0x80)
	elif p == Vector2i(0x33, 0x1D) and not w.ds8(0x50AD61) & 0xF:
		w.set_ds8(0x50AD61, w.ds8(0x50AD61) & 0xF1 | 1)
	if p == Vector2i(0x11, 0x23):
		ds_or(w, 0x50AD62, 0x40)
	elif p == Vector2i(0x12, 0x24):
		ds_or(w, 0x50AD62, 0x80)
	elif p == Vector2i(0x11, 0x25) and not w.ds8(0x50AD63) & 0xF:
		w.set_ds8(0x50AD63, w.ds8(0x50AD63) & 0xF1 | 1)
	if p == Vector2i(0x34, 0x28):
		ds_or(w, 0x50AD64, 1)
	if p == Vector2i(0x13, 0x1C):
		ds_or(w, 0x50AD66, 1)
	m15_walls(w, hooks)
	return 0


static func m15_blast(w: Pd2World, rng: Pd2Random, b: int, live: int, hooks: Hooks) -> int:
	if live:
		var r0 := script_blast_open(w, hooks)
		if r0 in AI_ABORT:
			return r0
		var a := 0x51C940 + 20 * b
		var x0 := static_s16(w, a)
		var y0 := static_s16(w, a + 2)
		r0 = hooks.scroll(x0, y0)
		if r0 in AI_ABORT:
			return r0
		r0 = hooks.blast_start(x0, y0)
		if r0 in AI_ABORT:
			return r0
		var skip := r0 == 0x80000
		var easy := hooks.options & 2 != 0
		for j in 5:
			var x := static_s16(w, a + 4 * j)
			var y := static_s16(w, a + 4 * j + 2)
			var bl := blast(w, hooks, x, y, skip)
			skip = bl[1]
			if bl[0]:
				return bl[0]
			for _i in 2:
				var o := occupant_raw(w, x, y)
				if o != -1:
					var dmg := Fire.fire_damage(w, rng, -1, 12, o, 4, easy)
					if dmg and Fire.apply_hit(w, rng, o, dmg, -1, 12, easy) == "destroyed":
						Action.destroy(w, o)
		var r1 := hooks.blast_close()
		if r1 == 0x10000 or r1 == 0x20000:
			return r1
	for j in 12:
		var a2 := 0x51C990 + 0x30 * b + 4 * j
		var x2 := static_s16(w, a2)
		var y2 := static_s16(w, a2 + 2)
		set_height_tile(w, x2, y2, 0xCB + j, w.mem8(0x51CAD0 + j))
		var r2 := hooks.redraw_hex(x2, y2)
		if r2 == 0x10000 or r2 == 0x20000:
			return r2
	return 0


static func m15_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for b in [0, 1]:
		var gd: Array = M15_GATE[b]
		if not w.ds8(gd[3]) & 1:
			if w.ds8(0x50AD68) & gd[2]:
				var r0 := m15_tiles(w, hooks, gd[1], M15_CLOSED)
				if r0:
					return r0
		else:
			var r1 := m15_blast(w, rng, b, 0, hooks)
			if r1 in AI_ABORT:
				return r1
	var res := m15_walls(w, hooks)
	return res if res == 0x10000 or res == 0x20000 else 0


static func m15_fates(w: Pd2World, rng: Pd2Random, code: int) -> void:
	for k in 40:
		if not (w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4):
			continue
		if w.ub(k, 0) & 1:
			if rng.r16(100) & 1 == 1:
				mark_crew(w, w.ub(k, 0xB), 2)
			elif rng.r16(100) < 0x23:
				mark_crew(w, w.ub(k, 0xB), 1)
		elif code == 0x82 and Flight._machine_class(w, w.sb(k, 0xC)) == 0 and w.ub(k, 0xD) != 100:
			if rng.r16(100) < 0x28:
				mark_crew(w, w.ub(k, 0xB), 1)
				if rng.r16(100) < 0x3C:
					w.setb(k, 0, w.ub(k, 0) | 1)
					w.setb(k, 0xD, 0)


static func m15_code(w: Pd2World) -> int:
	var c := w.ds8(0x50AD68) & 0x3E
	return 0x80 if c == 8 else (0x83 if c else 0x82)


static func m15_end_code(w: Pd2World, rng: Pd2Random) -> int:
	var code := m15_code(w)
	m15_fates(w, rng, code)
	return code


static func m15_lead(w: Pd2World) -> int:
	if not g(w, 0, 5):
		return 0
	var least := 0xFF
	for i in 16:
		least = mini(least, g(w, 0, 6 + i))
	return least


static func m15_call_out(w: Pd2World, b: int, nib: int) -> void:
	if w.ds8(nib) & 0xF:
		return
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	if b == 0:
		w.set_ds8(0x50ADF1, 2)
		for k in 254:
			if w.sb(k, 0x36) > 2 or w.ub(k, 0) & 8:
				w.setb(k, 7, 0)
				w.setb(k, 8, 0)
		Ai.group_retarget(w, 0x15, cx, cy)
		set_g(w, 0x15, 0x1C, 10)
		Ai.group_retarget(w, 0x16, cx, cy)
		set_g(w, 0x16, 0x1C, 10)
	else:
		for grp in range(20, 64):
			if Flight.group_alive(w, grp) and g(w, grp, 0x21) & 0xF0 == 0xF0:
				for j in 16:
					var m := g(w, grp, 6 + j)
					if m != 0xFF:
						var a := UNITS_ADDR + 55 * m
						w.mem_write(a + 8, 0)
						w.mem_write(a + 7, 0)
						var v := w.mem8(a + 4)
						w.mem_write(a + 4, ((v + 4) ^ v) & 0xF ^ v)
	w.set_ds8(nib, w.ds8(nib) & 0xF1 | 1)


static func m15_pos2(w: Pd2World, grp: int, x: int, y: int) -> void:
	for f in [G_X, G_PREV_X]:
		set_g(w, grp, f, x)
		set_g(w, grp, f + 1, y)


static func m15_word(w: Pd2World, grp: int, v: int) -> void:
	set_g(w, grp, 0x1D, v & 0xFF)
	set_g(w, grp, 0x1E, v >> 8)


static func m15_copy23(w: Pd2World) -> void:
	for grp in [0x18, 0x19, 0x1A]:
		set_g(w, grp, 0x1D, g(w, 0x17, 0x1D))
		set_g(w, grp, 0x1E, g(w, 0x17, 0x1E))


static func m15_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	var sign := [["sign", g(w, 0, 1)]]
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if not w.ds8(0x50AD5C) & 1:
			var found := -1
			for grp in range(23, 27):
				if Pd2World.s8(g(w, grp, 0x16)) == Flight.s16(w.ds16(0x50AD95)) + 4:
					found = grp
					break
			if found != -1:
				var lead := m15_lead(w)
				ds_or(w, 0x50AD5C, 1)
				var rr: Variant = hooks.radar_open()
				var r0: int = int(rr) if rr != null else Flight.grid_init(w, hooks.flight, 0)
				if r0 in AI_ABORT:
					return r0
				var gx := Pd2World.s8(g(w, found, 0x16))
				var area := [gx, Pd2World.s8(g(w, found, 0x17))] if w.fix_bugs else [gx]     # (D2: "area %d-%d")
				var lf := func() -> int: return face_of(w, rng, lead)
				r0 = radio_scene(w, hooks, [["face", 9, 10, null], ["say", 0xCC, 10, sign], ["face", lf, 0x1B, 0],
						["say", 0xCD, 0x1B, sign], ["say", 0xCE, 10, area], ["say", 0xCF, 0x1B, sign], ["close"]])
				if r0:
					return r0
		if w.ds8(0x50AD5C) & 1 and not w.ds8(0x50AD5E) & 1:
			var all_done := true
			for grp in range(23, 27):
				if g(w, grp, 2) & 0x30 != 0x30:
					all_done = false
			if all_done:
				var lead2 := m15_lead(w)
				ds_or(w, 0x50AD5E, 1)
				var rr2: Variant = hooks.radar_open()
				var r1: int = int(rr2) if rr2 != null else Flight.grid_init(w, hooks.flight, 0)
				if r1 in AI_ABORT:
					return r1
				var lf2 := func() -> int: return face_of(w, rng, lead2)
				r1 = radio_scene(w, hooks, [["face", 9, 10, null], ["say", 0xCC, 10, sign], ["face", lf2, 0x1B, 0],
						["say", 0xD0, 0x1B, sign], ["say", 0xD1, 10, [9]]])
				if r1:
					return r1
				var least := 0x48
				for k in range(27, 31):
					if w.active(k):
						least = mini(least, w.sb(k, 9))
				r1 = radio_scene(w, hooks, [["say", 0xD3 if least < 0x15 else 0xD2, 0x1B, sign], ["close"]])
				if r1:
					return r1
		for gate in [0, 1]:
			var gd: Array = M15_GATE[gate]
			var pos: Vector2i = gd[0]
			if w.ds8(gd[5]) & 0x40 and not w.ds8(0x50AD68) & gd[2] and not w.ds8(gd[3]) & 1:
				var o := occupant_raw(w, pos.x, pos.y)
				if not w.ds8(gd[4]) & 1 and o != -1 and Pd2World.s8(table_byte(w, 55 * o + 0x36)) > 2:
					var r2 := m15_tiles(w, hooks, gd[1], M15_CLOSED)
					if r2:
						return r2
					r2 = hooks.scroll(gd[1][1].x, gd[1][1].y)
					if r2 in AI_ABORT:
						return r2
					ds_or(w, 0x50AD68, gd[2])
				if w.ds8(gd[4]) & 1 or w.ds8(0x50AD68) & gd[2]:
					var table := 0x51CA50 if gate == 0 else 0x51CA90
					for k in 254:
						if w.ub(k, 7) == pos.x and w.ub(k, 8) == pos.y and w.ub(k, 0) & 8:
							var i := rng.r16(7)
							w.setb(k, 7, w.mem8(table + 4 * i))
							w.setb(k, 8, w.mem8(table + 4 * i + 2))
		for b in [0, 1]:
			var bit6 := 0x40 if b == 0 else 0x80
			var limit := 0x27 if b == 0 else 9
			var other: Vector2i = M15_GATE[1 - b][0]
			var gd2: Array = M15_GATE[b]
			if not w.ds8(0x50AD6A) & bit6 and not w.ds8(gd2[3]) & 1 and not w.ds8(0x50AD68) & gd2[2]:
				var near := false
				for k in range(27, 31):
					if w.sb(k, 9) < limit and w.ub(k, 0xD) and not w.ub(k, 0) & 1:
						near = true
				if near:
					var table2 := 0x51CA50 if b == 0 else 0x51CA90
					var n := 0
					for k in 254:
						if w.sb(k, 0x36) > 2 and w.ub(k, 0xD) and not w.ub(k, 0) & 1:
							for i in 7:
								if static_s16(w, table2 + 4 * i) == w.sb(k, 9) and static_s16(w, table2 + 4 * i + 2) == w.sb(k, 10):
									n += 1
					if n > 1:
						var r3 := m15_blast(w, rng, b, 1, hooks)
						if r3 in AI_ABORT:
							return r3
						ds_or(w, gd2[3], 1)
						ds_or(w, 0x50AD6A, bit6)
						for k in range(40, 254):
							if w.ub(k, 7) == other.x and w.ub(k, 8) == other.y and w.ub(k, 0) & 8:
								w.setb(k, 7, 0)
								w.setb(k, 8, 0)
		var r4 := flight_turn(w, rng, hooks)
		if r4 in AI_ABORT:
			return r4
		for b in [0, 1]:
			var bridge: int = 0x50AD50 + 2 * b
			if not w.ds8(bridge) & 1 and w.ds8(bridge + 1) & 0xF == 1:
				var r5 := hooks.scroll(0x34, 0x1C) if b == 0 else hooks.scroll(0x12, 0x24)
				if r5 in AI_ABORT:
					return r5
				r5 = hooks.box(0xBD, [], 0)
				if r5 in AI_ABORT:
					return r5
				if r5 == 1:
					if b == 1:
						ds_or(w, bridge, 1)
					r5 = m15_blast(w, rng, b, 1, hooks)
					if r5 in AI_ABORT:
						return r5
					if b == 0:
						ds_or(w, bridge, 1)
	elif stage == 1:
		for e in [[0x40, 0x17, 0x18, [0x27, 0x26, 0x1F], -1], [0x80, 0x19, 0x1A, [0x29, 0x28, 0x20], 1]]:
			var ga: int = e[1]
			var gb: int = e[2]
			if not w.ds8(0x50AD6C) & e[0] and g(w, ga, G_X) == g(w, ga, G_TARGET_X) and g(w, ga, G_Y) == g(w, ga, G_TARGET_Y) \
					and g(w, gb, G_X) == g(w, gb, G_TARGET_X) and g(w, gb, G_Y) == g(w, gb, G_TARGET_Y):
				for grp in e[3]:
					for f in [G_PREV_X, G_X, G_TARGET_X]:
						set_g(w, grp, f, cx)
					set_g(w, grp, G_TARGET_Y, cy)
				var y: int = (cy + e[4]) & 0xFF
				set_g(w, ga, 2, g(w, ga, 2) | 0x30)
				set_g(w, e[3][2], 0x1C, 0x18)
				set_g(w, e[3][1], 0x1C, 0xC)
				set_g(w, e[3][0], 0x1C, 0x18)
				for grp in e[3]:
					set_g(w, grp, G_PREV_Y, y)
					set_g(w, grp, G_Y, y)
				Ai.group_retarget(w, ga, -1, 0)
				set_g(w, gb, 2, g(w, gb, 2) | 0x30)
				Ai.group_retarget(w, gb, -1, 0)
				ds_or(w, 0x50AD6C, e[0])
		for b in [0, 1]:
			var gd: Array = M15_GATE[b]
			var flag := 0x50AD6E if b == 0 else 0x50AD70
			var nib := flag + 1
			if not w.ds8(flag) & 1:
				if w.ds8(0x50AD68) & gd[2] or w.ds8(gd[3]) & 1:
					m15_call_out(w, b, nib)
					ds_or(w, flag, 1)
				elif w.ds8(flag) & 0x40 and not w.ds8(0x50AD68) & gd[2]:
					m15_call_out(w, b, nib)
					if not w.ds8(gd[4]) & 1:
						for grp in range(20, 64):
							if g(w, grp, 0x21) & 0xF0 != 0xF0:
								continue
							for j in 16:
								var m := g(w, grp, 6 + j)
								if m == 0xFF:
									continue
								var a := UNITS_ADDR + 55 * m
								var f := w.mem8(a)
								var mx := Pd2World.s8(w.mem8(a + 9))
								var my := Pd2World.s8(w.mem8(a + 10))
								if w.mem8(a + 0xD) and not f & 1 and f & 8 and f & 4 and \
										((b == 0 and mx > 0x36 and my > 0x1B) or (b == 1 and my < 0x19)):
									w.mem_write(a + 7, gd[0].x)
									w.mem_write(a + 8, gd[0].y)
			elif not w.ds8(0x50AD68) & gd[2] and not w.ds8(gd[3]) & 1:
				w.set_ds8(flag, w.ds8(flag) & 0xFE)
		for k in range(27, 31):
			if w.sb(k, 9) == 1:
				var r6 := hooks.scroll(1, w.sb(k, 10))
				if r6 in AI_ABORT:
					return r6
				r6 = hooks.line(0xCA)
				if r6 in AI_ABORT:
					return r6
				Action.take_off_map(w, k)
				m12_step(w, 0x50AD68)
	if w.ds8(0x50AD4E) & 1:
		var any := false
		for k in range(27, 31):
			if w.sb(k, 9) >= 0:
				any = true
		if not any:
			w.set_ds8(0x50ADF2, m15_end_code(w, rng))
		var n2 := 0
		for k in 254:
			if k >= 27 and k <= 30:
				if w.ub(k, 0x34) != 0xFF:
					n2 += 1
			elif w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4:
				n2 += 1
		if not n2:
			w.set_ds8(0x50ADF2, m15_end_code(w, rng))
		return 0
	var t := g(w, 0, 0x1F)
	if t == 0 or t == 5:
		m15_pos2(w, 0x24, 10, 7)
		m15_pos2(w, 0x23, 10, 7)
		set_g(w, 0x23, 0x1C, 0x3C)
		set_g(w, 0x24, 0x1C, 0x46)
		if t == 5:
			m15_word(w, 0x17, 10)
			m15_copy23(w)
		else:
			m15_word(w, 0x18, 9)
			m15_word(w, 0x17, 9)
			m15_word(w, 0x1A, 10)
			m15_word(w, 0x19, 10)
	elif t == 1 or t == 6 or t == 4:
		set_g(w, 0x21, 0x1C, 0x28 if t == 4 else 0x32)
		m15_pos2(w, 0x24, 10, 7)
		m15_pos2(w, 0x23, 10, 7)
		set_g(w, 0x23, 0x1C, 0x3C)
		set_g(w, 0x24, 0x1C, 0x50)
	elif t == 2:
		m15_pos2(w, 0x22, 0xE, 7)
		m15_pos2(w, 0x24, 0xC, 7)
		m15_pos2(w, 0x23, 0xC, 7)
		m15_word(w, 0x17, 0x10)
		m15_copy23(w)
	elif t == 3:
		m15_pos2(w, 0x22, 0xE, 7)
		m15_word(w, 0x17, 10)
		m15_copy23(w)
	elif t == 7:
		set_g(w, 0x21, 0x1C, 0x1E)
		m15_pos2(w, 0x24, 10, 7)
		m15_pos2(w, 0x23, 10, 7)
		set_g(w, 0x23, 0x1C, 0x3C)
		set_g(w, 0x24, 0x1C, 0x46)
	set_g(w, 4, 2, g(w, 4, 2) & 0x2F | 0xA0)
	for f in [G_TARGET_X, G_PREV_X, G_X]:
		set_g(w, 4, f, cx)
		set_g(w, 4, f + 1, cy)
	group_scan(w)
	var lead3 := stage
	if g(w, 0, 5):
		lead3 = 0xFF
		for i in 16:
			lead3 = mini(lead3, g(w, 0, 6 + i))
	var rr3: Variant = hooks.radar_open()
	if rr3 == null:
		Flight.grid_init(w, hooks.flight, 0)
	var lf3 := func() -> int: return face_of(w, rng, lead3)
	var r7 := radio_scene(w, hooks, [
			["face", 2, 0x3A, null], ["say", 0xAB, 0x3A], ["face", 9, 0xB, null], ["say", 0xAC, 0xB], ["close"],
			["face", 8, 10, null], ["say", 0xAD, 10], ["face", lf3, 0x1B, 0],
			["face", 0xC, 0x1B, 1], ["say", 0xAE, 0x1B], ["say", 0xAF, 10], ["face", 9, 0x1B, 0],
			["say", 0xB0, 0x1B], ["face", 0xD, 0x1B, 1], ["wait"], ["close"],
			["face", 4, 0x3A, null], ["say", 0xB1, 0x3A], ["close"]])
	if r7:
		return r7
	for j in 4:
		var k := 27 + j
		w.setb(k, 9, w.mem8(0x51C920 + 4 * j))
		w.setb(k, 10, w.mem8(0x51C922 + 4 * j))
		w.setb(k, 0, w.ub(k, 0) | 0xC)
	set_g(w, 0, 2, g(w, 0, 2) & 0xF | 0x20)
	for f in [G_TARGET_X, G_PREV_X, G_X]:
		set_g(w, 0, f, cx)
		set_g(w, 0, f + 1, cy)
	ds_or(w, 0x50AD4E, 0x41)
	return 0


# --- DASH mission 5 (script 16, DASH chunk 5: the evacuation by air; rules.m16_*) --------

const M16_SITES := {1: [0x51CCA0, 2], 2: [0x51CCE0, 4], 3: [0x51CD60, 4], 4: [0x51CDE0, 2], 5: [0x51CE20, 4],
		6: [0x51CEA0, 4], 7: [0x51CF20, 2], 8: [0x51CF60, 4], 9: [0x51CFE0, 4], 10: [0x51D060, 7], 11: [0x51D140, 7]}
const M16_SITE_X := [6, 8, 10, 0x25, 0x27, 0x29, 0x3A, 0x3C, 0x3E]


static func static_s32(w: Pd2World, addr: int) -> int:
	var v := w.mem8(addr) | w.mem8(addr + 1) << 8 | w.mem8(addr + 2) << 16 | w.mem8(addr + 3) << 24
	return v - (1 << 32) if v & 0x80000000 else v


static func m16_load(w: Pd2World) -> void:
	static_copy(w, 0x51D220, 0x51D230, 16)
	for n in range(1, 12):
		var t: int = M16_SITES[n][0]
		var k: int = M16_SITES[n][1]
		static_copy(w, t, t + 16 * k, 16 * k)


static func m16_init(w: Pd2World) -> int:
	for p in [[0x50AD9B, 0xE], [0x50AD9F, 0xE], [0x50ADA3, 0xE], [0x50ADA5, 1], [0x50ADA7, 1],
			[0x50ADA9, 1], [0x50ADAD, 1], [0x50AD95, 3], [0x50AD97, 4], [0x50AD99, 2],
			[0x50AD9D, 4], [0x50ADA1, 4], [0x50ADAB, 4], [0x50ADAF, 5]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51CB70 + i)
		w.ds[0xD1 + i] = w.mem8(0x51CB90 + i)
	set_506651(w, 0x66)
	return 0


static func m16_deploy(w: Pd2World, hooks: Hooks) -> int:
	var bad := false
	var n := 0
	for grp in range(12, 20):
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m == 0xFF:
				continue
			var mach := table_byte(w, 55 * m + 0xC)
			var t := g(w, grp, 0x21) & 0xF0
			if mach == 0xC or mach == 7:
				if t == 0x30 or t == 0x40:
					bad = true
					var r0 := hooks.end_dialog(0x128, g(w, grp, 1))
					if r0 in [-100, -101, -102]:
						return DEPLOY_RESULT[r0]
				n += 1
			elif t == 0x60:
				bad = true
				var r1 := hooks.end_dialog(0x128, g(w, grp, 1))
				if r1 in [-100, -101, -102]:
					return DEPLOY_RESULT[r1]
	if bad:
		return 0
	if n:
		return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x127), 0)


static func m16_blast(w: Pd2World, rng: Pd2Random, n: int, live: int, hooks: Hooks) -> int:
	if not M16_SITES.has(n):
		return 0
	var t: int = M16_SITES[n][0]
	var k: int = M16_SITES[n][1]
	var skip := false
	if live:
		var r0 := script_blast_open(w, hooks)
		if r0 in AI_ABORT:
			return r0
		var x0 := static_s32(w, t)
		var y0 := static_s32(w, t + 4)
		r0 = hooks.scroll(x0, y0)
		if r0 in AI_ABORT:
			return r0
		r0 = hooks.blast_start(x0, y0)
		if r0 in AI_ABORT:
			return r0
		skip = r0 == 0x80000
	for j in k:
		var a := t + 16 * j
		var x := static_s32(w, a)
		var y := static_s32(w, a + 4)
		if live:
			var bl := blast(w, hooks, x, y, skip)
			skip = bl[1]
			if bl[0]:
				return bl[0]
			for _i in 2:
				var o := occupant_raw(w, x, y)
				if o != -1:
					Action.destroy(w, o)
					w.setb(o, 0, w.ub(o, 0) | 1)
					w.setb(o, 0xD, 0)
		set_height_tile(w, x, y, static_s32(w, a + 8), static_s32(w, a + 12))
		var r1 := hooks.redraw_hex(x, y)
		if r1 == 0x10000 or r1 == 0x20000:
			return r1
	if live:
		var r2 := hooks.blast_close()
		if r2 == 0x10000 or r2 == 0x20000:
			return r2
	return 0


static func m16_carried(w: Pd2World, t: int) -> int:
	var n := 0
	for k in 254:
		if w.ub(k, 0x33) == t and w.ub(k, 0x34) == t:
			n += 1
	return n


## 0x4C2230 (rules.m16_pick): [code, unit]
static func m16_pick(w: Pd2World, u: int, live: int, hooks: Hooks) -> Array:
	var found := []
	for p in Ai.spiral(w.sb(u, 9), w.sb(u, 10), 2):
		var o := occupant_raw(w, p.x, p.y)
		if w.fault != "":
			return [0, -1]
		if o != -1 and table_byte(w, 55 * o + 0xC) in [7, 0xC]:
			found.append(o)
	if found.is_empty():
		return [-1, -1]
	var t: int = found[0]
	if found.size() > 1:
		if not live:
			return [0, -1]
		for o in found:
			set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o + 9)), Pd2World.s8(table_byte(w, 55 * o + 10)))
		var r0 := hooks.scroll(w.sb(u, 9), w.sb(u, 10))
		if r0 in AI_ABORT:
			return [r0, -1]
		while true:
			var c: Variant = hooks.click(2)
			if c is int and c in AI_ABORT:
				return [c, -1]
			if c is int and c == -2:
				clear_target_marks(w)
				return [-2, -1]
			var o := occupant_raw(w, c.x, c.y)
			if o == -1:
				continue
			clear_target_marks(w)
			set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o + 9)), Pd2World.s8(table_byte(w, 55 * o + 10)))
			if table_byte(w, 55 * o + 0xC) == 7 and m16_carried(w, o) > 3:
				var r1 := hooks.message(0xAB)
				if r1 in AI_ABORT:
					return [r1, -1]
			var r2 := hooks.box(0xAC, [], 1)
			if r2 in AI_ABORT:
				return [r2, -1]
			if r2 == 1:
				t = o
				break
			for o2 in found:
				set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o2 + 9)), Pd2World.s8(table_byte(w, 55 * o2 + 10)))
		clear_target_marks(w)
	var tx := Pd2World.s8(table_byte(w, 55 * t + 9))
	var ty := Pd2World.s8(table_byte(w, 55 * t + 10))
	var i := 4
	for j in 4:
		if static_s16(w, 0x51D220 + 4 * j) == tx and static_s16(w, 0x51D222 + 4 * j) == ty:
			i = j
			break
	return [i, t]


static func m16_menu(w: Pd2World, u: int) -> Array:
	var r := m16_pick(w, u, 0, null)
	return [1, 0x51D240 if r[0] >= 0 else 0x51D250]


static func m16_say(hooks: Hooks, msg: int, args := []) -> int:
	var res := hooks.message(msg, args)
	return res if res in AI_ABORT else 0


static func m16_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var pk := m16_pick(w, u, 1, hooks)
	var res: int = pk[0]
	var t: int = pk[1]
	if res in AI_ABORT:
		return res
	if res >= 0:
		var n := m16_carried(w, t) if table_byte(w, 55 * t + 0xC) == 7 else 4
		if n < 4:
			res = hooks.box(0xAD, [], 0)
			if res in AI_ABORT:
				return res
			if res == 0:
				return 0
			Action.take_off_map(w, u)
			w.setb(u, 0x34, t)
			w.setb(u, 0x33, t)
			return -1
		res = hooks.box(0xA1, [], 0)
		if res in AI_ABORT:
			return res
		if res == 0:
			return 0
		res = script_blast_open(w, hooks)
		if res in AI_ABORT:
			return res
		var x := w.sb(u, 9)
		var y := w.sb(u, 10)
		res = hooks.blast_start(x, y)
		if res in AI_ABORT:
			return res
		res = hooks.blast(x, y)
		if res in AI_ABORT:
			return res
		if res != 0x80000:
			Turn.explosion_clear(w, x, y, hooks.options)
		Action.take_off_map(w, u)
		res = hooks.blast_close()
		if res == 0x10000 or res == 0x20000:
			return res
		w.setb(u, 0xD, 0)
		w.setb(u, 0x34, t)
		w.setb(u, 0x33, t)
		return -1
	if res == -2:
		return 0
	if w.sb(u, 0xE) < 0x14:
		return {-3: 0x20000, -2: 0x40000, -1: 0x10000}.get(hooks.line(0x1E), 0)
	var pos := Vector2i(w.ub(u, 9), w.ub(u, 10))
	var idx := 0
	if pos == Vector2i(0xE, 7):
		if w.ds8(0x50AD62) & 1:
			return m16_say(hooks, 0xA2)
		idx = 0x10
	elif pos == Vector2i(0x1C, 0x24):
		if w.ds8(0x50AD64) & 1:
			return m16_say(hooks, 0xA2)
		idx = 0x11
	else:
		return m16_say(hooks, 0xAF)
	if w.ds8(0x50AD52 + 2 * idx) & 1:
		return m16_say(hooks, 0xA2)
	var a := 0x50AD4E + 2 * idx
	var b := w.ds8(a)
	if b & 1:
		return m16_say(hooks, 0xA3)
	var prev := 0
	if b & 0x3E == 0:
		prev = hooks.message(0xAA, [])
	else:
		var c := (b >> 1 & 0x1F) * 0x14
		prev = hooks.message(0xA4, [c, c])
	if prev in AI_ABORT:
		return prev
	res = hooks.box(0xA6 if w.ds8(a) & 0x3E == 0 else 0xA5, [], 0)
	if res in AI_ABORT:
		return prev
	if res == 0:
		return 0
	w.setb(u, 0xE, (w.ub(u, 0xE) - 0x14) & 0xFF)
	var v := w.ds8(a)
	v = (((v & 0xFE) + 2) ^ v) & 0x3E ^ v
	w.set_ds8(a, v | 1 if v & 0x3E == 10 else v)
	var c2 := (w.ds8(a) >> 1 & 0x1F) * 0x14
	return m16_say(hooks, 0xA7, [c2, c2])


static func m16_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var n := 0
	if y == 0x40:
		for i in M16_SITE_X.size():
			if x == M16_SITE_X[i] or x == M16_SITE_X[i] + 1:
				n = i + 1
				break
	elif x == 0xE and y == 7:
		n = 10
	elif x == 0x1C and y == 0x24:
		n = 11
	if not n:
		return -1
	var res := 0
	if not w.ds8(0x50AD4E + 2 * n) & 1:
		var live := false
		for i in 15:
			if w.bombs[4 * i + 3] == n and w.bombs[4 * i] != 0xFF:
				live = true
		if not live:
			return n
		res = hooks.line(0xA9)
	else:
		res = hooks.line(0xA2)
	return {-3: 0x20000, -2: 0x40000, -1: 0x10000}.get(res, -2)


static func m16_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var n := Pd2World.s8(w.mem8(0x50AC1F + 4 * i))
	w.mem_write(0x50AD4E + 2 * n, w.mem8(0x50AD4E + 2 * n) | 1)
	var res := m16_blast(w, rng, n, 1, hooks)
	return res if res in AI_ABORT or res == 0x80000 else 0


static func m16_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var res := 0
	for n in range(1, 12):
		var a := 0x50AD4E + 2 * n if n < 10 else (0x50AD72 if n == 10 else 0x50AD74)
		if w.ds8(a) & 1:
			res = m16_blast(w, rng, n, 0, hooks)
	return res if res in AI_ABORT else 0


static func m16_fates(w: Pd2World, rng: Pd2Random) -> void:
	for u in 254:
		if not (w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4) or not w.ub(u, 0xC) in [0xC, 7]:
			continue
		if w.ub(u, 0) & 1:
			if rng.r16(100) & 3 != 2:
				mark_crew(w, w.ub(u, 0xB), 1)
			for k in 254:
				if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 0x33) == u and w.ub(k, 0x34) == u:
					w.setb(k, 0, w.ub(k, 0) | 1)
					w.setb(k, 0xD, 0)
					if rng.r16(100) & 3 != 2:
						mark_crew(w, w.ub(k, 0xB), 1)
						w.setb(k, 0x33, 0xFF)
						w.setb(k, 0x34, 0xFF)
		else:
			for k in 254:
				if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 0x33) == u and w.ub(k, 0x34) == u and w.ub(k, 0xD) == 0:
					w.setb(k, 0, w.ub(k, 0) | 1)
					w.setb(k, 0xD, 0)
	for u in 254:
		if not (w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4 and w.ub(u, 0xC) != 0xC):
			continue
		if not w.ub(u, 0) & 1:
			if w.ub(u, 9) != 0xFF and rng.r16(100) & 3 != 2:
				mark_crew(w, w.ub(u, 0xB), 1)
				if rng.r16(100) & 1 == 1:
					w.setb(u, 0, w.ub(u, 0) | 2)
				else:
					w.setb(u, 0, w.ub(u, 0) | 1)
					w.setb(u, 0xD, 0)
		elif (w.ub(u, 0x33) != w.ub(u, 0x34) or w.ub(u, 0x34) == 0xFF) and rng.r16(100) & 3 != 2:
			mark_crew(w, w.ub(u, 0xB), 1)


static func m16_end_code(w: Pd2World, rng: Pd2Random) -> int:
	var a := w.ds8(0x50AD6E)
	var b := w.ds8(0x50AD70)
	var code := 0x82
	if a & 1:
		code = 0x80 if b & 1 else 0x82
	elif b & 1 and a & 0x3E > 5:
		code = 0x83
	w.set_ds8(0x50ADF2, code)
	m16_fates(w, rng)
	return code


static func m16_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		for e in [[0x50AD72, 10, Vector2i(0xE, 7)], [0x50AD74, 11, Vector2i(0x1C, 0x24)]]:
			var v := w.ds8(e[0])
			if not v & 1 and v & 0x3E:
				if v & 0x3E == 0xC:
					var r0 := m16_blast(w, rng, e[1], 1, hooks)
					if r0 in AI_ABORT:
						return r0
					ds_or(w, e[0], 1)
				else:
					var r1 := hooks.scroll(e[2].x, e[2].y)
					if r1 in AI_ABORT:
						return r1
					r1 = hooks.message(0xAE, [6 - (v >> 1 & 0x1F)])
					if r1 in AI_ABORT:
						return r1
		var r2 := flight_turn(w, rng, hooks)
		if r2 in AI_ABORT:
			return r2
	elif stage == 1:
		for e in [[0x50AD72, 0x50AD6E, Vector2i(0xE, 7)], [0x50AD74, 0x50AD70, Vector2i(0x1C, 0x24)]]:
			var v := w.ds8(e[0])
			if not v & 1 and w.ds8(e[1]) & 0x3E > 3:
				w.set_ds8(e[0], v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)
				if v & 0x3E == 0:
					var r3 := hooks.scroll(e[2].x, e[2].y)
					if r3 in AI_ABORT:
						return r3
					r3 = hooks.message(0xA8, [])
					if r3 in AI_ABORT:
						return r3
		var conds := [w.ds8(0x50AD6E) & 1, w.ds8(0x50AD70) & 1, w.ds8(0x50AD56) & 1 or w.ds8(0x50AD58) & 1 or w.ds8(0x50AD5A) & 1]
		for i in 3:
			var done: int = [0x50AD76, 0x50AD78, 0x50AD7A][i]
			var grp: int = 0x1B + i
			if not w.ds8(done) & 1 and conds[i]:
				set_g(w, grp, G_TARGET_X, w.ds8(0x50AD95))
				set_g(w, grp, G_TARGET_Y, w.ds8(0x50AD97))
				set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
				set_g(w, grp, 0x1C, 1)
				set_g(w, grp, G_PREV_X, g(w, grp, G_X))
				set_g(w, grp, G_PREV_Y, g(w, grp, G_Y))
				ds_or(w, done, 1)
				set_g(w, grp, 0x22, 0)
			if i == 1:
				conds[2] = w.ds8(0x50AD56) & 1 or w.ds8(0x50AD58) & 1 or w.ds8(0x50AD5A) & 1
		for grp in 20:
			var f := g(w, grp, 2)
			if g(w, grp, 0x21) & 0xF0 == 0x60 and f & 0x30 == 0x20 and f & 0xC0 == 0x80:
				var c20 := g(w, grp, 0x20)
				if c20 == 2:
					for j in 16:
						var m := g(w, grp, 6 + j)
						if m != 0xFF:
							var r4 := hooks.scroll(Pd2World.s8(table_byte(w, 55 * m + 9)), Pd2World.s8(table_byte(w, 55 * m + 10)))
							if r4 in AI_ABORT:
								return r4
							break
					var r5 := hooks.dialog(0xB2, [["sign", g(w, grp, 1)]], 2)
					if r5 in AI_ABORT:
						return r5
					if r5 == 0:
						set_g(w, grp, 0x20, 0)
						set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
				elif c20 == 1:
					var r6 := hooks.dialog(0xB3, [["sign", g(w, grp, 1)]], 2)
					if r6 in AI_ABORT:
						return r6
					if r6 == 0:
						set_g(w, grp, 0x20, 0)
						set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
					else:
						set_g(w, grp, 0x20, 2)
		var waiting := 0
		var gone := 0
		var landed := 0
		for grp in range(12, 20):
			if g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60:
				var s := g(w, grp, 2) & 0x30
				if s == 0x30:
					gone += 1
				if s <= 0x20:
					waiting += 1
					if s == 0x20:
						landed += 1
		var players := 0
		for k in 254:
			if w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4 and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF:
				players += 1
		var end := false
		if gone == 0:
			end = landed == 0 and players == 0
			for grp in [0, 2, 4]:
				if not (g(w, grp, 2) & 0x30 or not g(w, grp, 5)):
					end = false
		elif players == 0:
			end = landed == 0
		else:
			end = waiting == 0
		if end:
			m16_end_code(w, rng)
			return 0
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var r7 := speech_window(w, rng, hooks)
		if r7 in AI_ABORT:
			return r7
		for grp in range(12, 20):
			if g(w, grp, 0x21) & 0xF0 == 0x60:
				set_g(w, grp, 0x20, 4)
		ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH mission 6 (script 17, DASH chunk 6: the tidal flats; rules.m17_*) ---------------

const M17_SITES := {1: 0x51D3E8, 2: 0x51D478, 3: 0x51D508}


## u boards t (rules.m16_board, shared with mission 5's command)
static func m16_board(w: Pd2World, u: int, t: int, hooks: Hooks) -> int:
	var n := m16_carried(w, t) if table_byte(w, 55 * t + 0xC) == 7 else 4
	if n < 4:
		var r0 := hooks.box(0xAD, [], 0)
		if r0 in AI_ABORT:
			return r0
		if r0 == 0:
			return 0
		Action.take_off_map(w, u)
		w.setb(u, 0x34, t)
		w.setb(u, 0x33, t)
		return -1
	var res := hooks.box(0xA1, [], 0)
	if res in AI_ABORT:
		return res
	if res == 0:
		return 0
	res = script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	res = hooks.blast_start(x, y)
	if res in AI_ABORT:
		return res
	res = hooks.blast(x, y)
	if res in AI_ABORT:
		return res
	if res != 0x80000:
		Turn.explosion_clear(w, x, y, hooks.options)
	Action.take_off_map(w, u)
	res = hooks.blast_close()
	if res == 0x10000 or res == 0x20000:
		return res
	w.setb(u, 0xD, 0)
	w.setb(u, 0x34, t)
	w.setb(u, 0x33, t)
	return -1


## the rescue groups' take-off questions (rules.m16_rescue)
static func m16_rescue(w: Pd2World, hooks: Hooks) -> int:
	for grp in 20:
		var f := g(w, grp, 2)
		if g(w, grp, 0x21) & 0xF0 == 0x60 and f & 0x30 == 0x20 and f & 0xC0 == 0x80:
			var c20 := g(w, grp, 0x20)
			if c20 == 2:
				for j in 16:
					var m := g(w, grp, 6 + j)
					if m != 0xFF:
						var r0 := hooks.scroll(Pd2World.s8(table_byte(w, 55 * m + 9)), Pd2World.s8(table_byte(w, 55 * m + 10)))
						if r0 in AI_ABORT:
							return r0
						break
				var r1 := hooks.dialog(0xB2, [["sign", g(w, grp, 1)]], 2)
				if r1 in AI_ABORT:
					return r1
				if r1 == 0:
					set_g(w, grp, 0x20, 0)
					set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
			elif c20 == 1:
				var r2 := hooks.dialog(0xB3, [["sign", g(w, grp, 1)]], 2)
				if r2 in AI_ABORT:
					return r2
				if r2 == 0:
					set_g(w, grp, 0x20, 0)
					set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
				else:
					set_g(w, grp, 0x20, 2)
	return 0


## the end test of DASH missions 5 and 6 (rules.m16_over)
static func m16_over(w: Pd2World) -> bool:
	var waiting := 0
	var gone := 0
	var landed := 0
	for grp in range(12, 20):
		if g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60:
			var s := g(w, grp, 2) & 0x30
			if s == 0x30:
				gone += 1
			if s <= 0x20:
				waiting += 1
				if s == 0x20:
					landed += 1
	var players := 0
	for k in 254:
		if w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4 and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF:
			players += 1
	if gone == 0:
		if landed != 0 or players != 0:
			return false
		for grp in [0, 2, 4]:
			if not (g(w, grp, 2) & 0x30 or not g(w, grp, 5)):
				return false
		return true
	if players == 0:
		return landed == 0
	return waiting == 0


static func m17_level(w: Pd2World) -> int:
	var v := (w.mission_turn & 0xFFFF) / 6 % 10
	return v + 3 if v < 6 else 0xD - v


static func m17_load(w: Pd2World) -> void:
	for t in M17_SITES.values():
		static_copy(w, t, t + 0x48, 72)


static func m17_init(w: Pd2World) -> int:
	for p in [[0x50AD9B, 0xE], [0x50AD9F, 0xE], [0x50ADA3, 0xE], [0x50AD95, 7], [0x50AD97, 0xB],
			[0x50AD99, 8], [0x50AD9D, 10], [0x50ADA1, 8], [0x50ADA5, 0], [0x50ADA7, 0], [0x50ADA9, 0],
			[0x50ADAB, 0], [0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51D388 + i)
		w.ds[0xD1 + i] = w.mem8(0x51D3A8 + i)
	set_506651(w, 0x30)
	return 0


static func m17_deploy(w: Pd2World, hooks: Hooks) -> int:
	var n := 0
	for grp in [0, 2, 4]:
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				for p in 6:
					if table_byte(w, 55 * m + 0x1B + 2 * p) == 0xC:
						n += 1
	if n < 3:
		return DEPLOY_RESULT.get(hooks.end_dialog(0x12E), 0)
	var bad := false
	var k := 0
	for grp in range(12, 20):
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m == 0xFF:
				continue
			var t := g(w, grp, 0x21) & 0xF0
			if table_byte(w, 55 * m + 0xC) in [0xC, 7]:
				if t == 0x30 or t == 0x40:
					bad = true
					var r0 := hooks.end_dialog(0x130, g(w, grp, 1))
					if r0 in [-100, -101, -102]:
						return DEPLOY_RESULT[r0]
				k += 1
			elif t == 0x60:
				bad = true
				var r1 := hooks.end_dialog(0x130, g(w, grp, 1))
				if r1 in [-100, -101, -102]:
					return DEPLOY_RESULT[r1]
	if bad:
		return 0
	if k:
		return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x12F), 0)


static func m17_site(w: Pd2World, n: int, hooks: Hooks) -> int:
	var t: int = M17_SITES[n]
	for j in 12:
		var a := t + 6 * j
		var x := static_s16(w, a)
		var y := static_s16(w, a + 2)
		set_height_tile(w, x, y, w.mem8(a + 4), w.mem8(a + 5))
		var res := hooks.redraw_hex(x, y)
		if res == 0x10000 or res == 0x20000:
			return res
	return 0


static func m17_tide(w: Pd2World, level: int, hooks: Hooks) -> int:
	if level < 0 or level >= w.map_chg.size():
		return 0x10000
	var data: PackedByteArray = w.map_chg[level]
	var i := 0
	for y in range(0x24, 0x47):
		for x in 0x48:
			if i >= data.size():
				return 0x10000
			set_height_tile(w, x, y, data[i], -1)
			i += 1
			var res := hooks.redraw_hex(x, y)
			if res == 0x10000 or res == 0x20000:
				return res
	if w.ds8(0x50AD54) & 1 and m17_site(w, 3, hooks) == 0x10000:
		return 0x10000
	return 0


static func m17_retide(w: Pd2World, hooks: Hooks) -> int:
	var level := m17_level(w)
	if w.ds8(0x50AD7C) >> 1 & 0x1F != level:
		if m17_tide(w, level, hooks) == 0x10000:
			return 0x10000
		w.set_ds8(0x50AD7C, (level & 0x1F) << 1 | w.ds8(0x50AD7C) & 0xC1)
	return 0


static func m17_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var pk := m16_pick(w, u, 1, hooks)
	if pk[0] in AI_ABORT:
		return pk[0]
	if pk[0] < 0:
		return 0
	return m16_board(w, u, pk[1], hooks)


static func m17_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
	return {Vector2i(0x22, 0xD): 1, Vector2i(0x41, 0xB): 2, Vector2i(0x27, 0x41): 3}.get(p, -1)


static func m17_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := w.mem8(0x50AC1F + 4 * i)
	if v >= 1 and v <= 3:
		if m17_site(w, v, hooks) == 0x10000:
			return 0x10000
		ds_or(w, 0x50AD4E + 2 * v, 1)
	return 0


static func m17_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if m17_tide(w, w.ds8(0x50AD7C) >> 1 & 0x1F, hooks) == 0x10000:
		return 0x10000
	for n in [1, 2, 3]:
		if w.ds8(0x50AD4E + 2 * n) & 1 and m17_site(w, n, hooks) == 0x10000:
			return 0x10000
	return 0


static func m17_fates(w: Pd2World, rng: Pd2Random) -> void:
	for u in 254:
		if not (w.sb(u, 0x36) < 3 and w.ub(u, 0) & 4):
			continue
		var m := w.ub(u, 0xC)
		if (m == 7 or m == 0xC) and w.ub(u, 0) & 1:
			if rng.r16(100) & 3 != 2:
				mark_crew(w, w.ub(u, 0xB), 1)
			for k in 254:
				if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 0x33) == u and w.ub(k, 0x34) == u:
					w.setb(k, 0, w.ub(k, 0) | 1)
					w.setb(k, 0xD, 0)
					if rng.r16(100) & 3 != 2:
						mark_crew(w, w.ub(k, 0xB), 1)
						w.setb(k, 0x33, 0xFF)
						w.setb(k, 0x34, 0xFF)
		elif m == 7 or m == 0xC:
			for k in 254:
				if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 0x33) == u and w.ub(k, 0x34) == u and w.ub(k, 0xD) == 0:
					w.setb(k, 0, w.ub(k, 0) | 1)
		elif not w.ub(u, 0) & 1:
			if w.ub(u, 9) != 0xFF and rng.r16(100) & 3 != 2:
				mark_crew(w, w.ub(u, 0xB), 1)
				if rng.r16(100) & 1 == 1:
					w.setb(u, 0, w.ub(u, 0) | 2)
				else:
					w.setb(u, 0, w.ub(u, 0) | 1)
					w.setb(u, 0xD, 0)
		elif (w.ub(u, 0x33) != w.ub(u, 0x34) or w.ub(u, 0x34) == 0xFF) and rng.r16(100) & 3 != 2:
			mark_crew(w, w.ub(u, 0xB), 1)


static func m17_end_code(w: Pd2World, rng: Pd2Random) -> int:
	var code := 0x80 if w.ds8(0x50AD50) & 1 and w.ds8(0x50AD52) & 1 and w.ds8(0x50AD54) & 1 else 0x82
	m17_fates(w, rng)
	return code


static func m17_send(w: Pd2World, grp: int, flag_g: int) -> void:
	set_g(w, grp, G_TARGET_X, w.ds8(0x50AD95))
	set_g(w, grp, G_TARGET_Y, w.ds8(0x50AD97))
	set_g(w, grp, 0x1C, 1)
	set_g(w, flag_g, 2, g(w, flag_g, 2) & 0xDF | 0x10)


static func m17_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if m17_retide(w, hooks) == 0x10000:
			return 0x10000
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
	elif stage == 1:
		if not w.ds8(0x50AD6E) & 1 and Flight.group_alive(w, 0x15) < 5:
			m17_send(w, 0x19, 0x19)
			ds_or(w, 0x50AD6E, 1)
		if not w.ds8(0x50AD70) & 1 and Flight.group_alive(w, 0x16) < 5:
			m17_send(w, 0x17, 0x17 if w.fix_bugs else 0x1A)       # (M6)
			ds_or(w, 0x50AD70, 1)
		if not w.ds8(0x50AD72) & 1 and w.ds8(0x50AD7C) & 0x3E in [10, 0xC]:
			m17_send(w, 0x1A, 0x1A)
			ds_or(w, 0x50AD72, 1)
		if not w.ds8(0x50AD74) & 1 and w.ds8(0x50AD50) & 1:
			m17_send(w, 0x1B, 0x1B)
			ds_or(w, 0x50AD74, 1)
		var r1 := m16_rescue(w, hooks)
		if r1:
			return r1
		if m16_over(w):
			w.set_ds8(0x50ADF2, m17_end_code(w, rng))
			return 0
	if w.ds8(0x50AD4E) & 1:
		var any := false
		for k in 254:
			if w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4:
				any = true
				break
		if not any:
			w.set_ds8(0x50ADF2, m17_end_code(w, rng))
		return 0
	group_scan(w)
	var r2 := speech_window(w, rng, hooks)
	if r2 in AI_ABORT:
		return r2
	for grp in range(12, 20):
		if g(w, grp, 0x21) & 0xF0 == 0x60:
			set_g(w, grp, 0x20, 4)
	if m17_retide(w, hooks) == 0x10000:
		return 0x10000
	if m17_tide(w, w.ds8(0x50AD7C) >> 1 & 0x1F, hooks) == 0x10000:
		return 0x10000
	ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH mission 7 (script 18, DASH chunk 7: stop the crossing; rules.m18_*) ------------

static var M18_ZONES := []


static func m18_zone_hexes() -> Array:
	if M18_ZONES.is_empty():
		var z0 := [Vector2i(0x25, 9), Vector2i(0x25, 0xB)]
		for x in range(0x26, 0x29):
			for y in range(8, 0xC):
				z0.append(Vector2i(x, y))
		for y in range(7, 0xC):
			if y != 9:
				z0.append(Vector2i(0x29, y))
		var z1 := [Vector2i(0x3B, 0xB), Vector2i(0x3B, 0xD)]
		for x in range(0x3C, 0x3F):
			for y in range(0xB, 0x10):
				z1.append(Vector2i(x, y))
		for y in range(0xC, 0xF):
			z1.append(Vector2i(0x3F, y))
		var z2 := [Vector2i(0x33, 0x18), Vector2i(0x33, 0x19), Vector2i(0x33, 0x1B)]
		for x in range(0x34, 0x37):
			for y in range(0x18, 0x1C):
				z2.append(Vector2i(x, y))
		var z3 := [Vector2i(0x14, 0x2D), Vector2i(0x14, 0x2F), Vector2i(0x14, 0x31)]
		for x in range(0x15, 0x19):
			for y in range(0x2D, 0x32):
				z3.append(Vector2i(x, y))
		var z4 := []
		for y in range(0x33, 0x36):
			z4.append(Vector2i(0x34, y))
		for x in range(0x35, 0x38):
			for y in range(0x33, 0x38):
				z4.append(Vector2i(x, y))
		var z5 := [Vector2i(7, 0x3F)]
		for x in range(8, 0xB):
			for y in range(0x3E, 0x41):
				z5.append(Vector2i(x, y))
		M18_ZONES = [z0, z1, z2, z3, z4, z5]
	return M18_ZONES


static func m18_load(w: Pd2World) -> void:
	static_copy(w, 0x5242F0, 0x524308, 24)


static func m18_init(w: Pd2World) -> int:
	for p in [[0x50AD9B, 0xF], [0x50AD9F, 0xF], [0x50ADA3, 0xF], [0x50AD95, 7], [0x50AD97, 7],
			[0x50AD99, 6], [0x50AD9D, 7], [0x50ADA1, 8], [0x50ADA5, 6], [0x50ADA7, 0], [0x50ADA9, 7],
			[0x50ADAB, 0], [0x50ADAD, 8], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51D640 + i)
		w.ds[0xD1 + i] = w.mem8(0x51D660 + i)
	set_506651(w, 0x54)
	return 0


static func m18_zones(w: Pd2World) -> int:
	var held := 0
	var zones := m18_zone_hexes()
	for z in zones.size():
		var n := 0
		for h in zones[z]:
			var o := occupant_raw(w, h.x, h.y)
			if o != -1 and Pd2World.s8(table_byte(w, 55 * o + 0x36)) == 3:
				n += 1
		for i in 4:
			w.mem_write(0x5242F0 + 4 * z + i, (n >> (8 * i)) & 0xFF)
		if n:
			held += 1
	return held


static func m18_least(w: Pd2World, grp: int) -> int:
	var v := 0xFF
	for j in 16:
		var m := g(w, grp, 6 + j)
		if m != 0xFF:
			v = mini(v, Pd2World.s8(table_byte(w, 55 * m + 0xB)))
	return v


static func m18_speaker(w: Pd2World, hooks: Hooks) -> int:
	for k in [1, 0x10]:
		var f := w.ub(k, 0)
		if f & 4 and w.ub(k, 0xD) and not f & 1 and w.ub(k, 9) != 0xFF:
			return k
	var lead := 0xFF
	if w.ds8(0x50AD7C) & 1:
		lead = m18_least(w, 4)
	for grp in [0, 2, 4]:
		if lead == 0xFF:
			lead = m18_least(w, grp)
	if lead == 0xFF:
		var res := hooks.line(0x51D6B0)
		if res == -3:
			return 0x20000
		if res == -2:
			return 0x40000
		if res == -1:
			return 0x10000
	return lead


static func m18_fates(w: Pd2World, rng: Pd2Random) -> void:
	for k in 254:
		var f := w.ub(k, 0)
		if not (w.sb(k, 0x36) < 3 and f & 4) or not (f & 1 or w.ub(k, 0xD) == 0):
			continue
		var go := false
		if w.ds8(0x50ADF2) == 0x82:
			go = rng.r16(100) & 3 != 2
		else:
			go = rng.r16(100) & 1 != 0
		if go:
			mark_crew(w, w.ub(k, 0xB), 1)
			if rng.r16(100) & 1 == 1:
				w.setb(k, 0, w.ub(k, 0) | 2)
			else:
				w.setb(k, 0, w.ub(k, 0) | 1)
				w.setb(k, 0xD, 0)


static func m18_scene(w: Pd2World, rng: Pd2Random, kind: int, n: int, hooks: Hooks) -> int:
	if kind:
		var r0 := Flight._radio_face(w, hooks.flight, 0x11, 10, null)
		if r0 in AI_ABORT:
			hooks.flight.radio_close(-1)
			return r0
		var sel := 0
		if kind != 3:
			var s := m18_speaker(w, hooks)
			if s in AI_ABORT:
				return s
			if s == 1:
				sel = 10
			elif s == 0x10:
				sel = 0xB
			elif s == 0xFF:
				sel = -1
			else:
				sel = (rng.r16(100) & 1) + 0xD
		var code := w.ds8(0x50ADF2)
		var steps := []
		if code == 0x80 or code == 0x83:
			steps = [["say", 0xA2, 10], ["face", sel, 0x2B, 0], ["say", 0xA3, 0x2B], ["say", 0xA4, 10],
					["say", 0xA5, 0x2B, [n]], ["say", 0xA6, 10], ["close"]]
		elif code != 0x82:
			steps = [["close"]]
		elif kind == 1:
			steps = [["say", 0xB0, 10], ["face", sel, 0x2B, 0], ["say", 0xB1, 0x2B], ["say", 0xB2, 10], ["say", 0xB3, 10],
					["say", 0xB4, 0x2B], ["say", 0xB5, 10], ["say", 0xB6, 10], ["say", 0xB7, 10], ["say", 0xB8, 0x2B], ["close"]]
		elif kind == 3:
			steps = [["say", 0xBA, 10], ["say", 0xBB, 10], ["say", 0xBC, 10], ["close"]]
		else:
			steps = [["say", 0xA7, 10], ["face", sel, 0x2B, 0], ["say", 0xA8, 0x2B], ["say", 0xA9, 10],
					["say", 0xAA, 0x2B, [n]] if n else ["say", 0xAB, 0x2B], ["say", 0xAC, 10], ["say", 0xAD, 10],
					["say", 0xAE, 10], ["say", 0xAF, 0x2B], ["close"]]
		var r1 := radio_scene(w, hooks, steps)
		if r1:
			return r1
	m18_fates(w, rng)
	return 0


static func m18_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
		for k in 254:
			if w.sb(k, 0x36) > 2 and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.sb(k, 10) > 0x45:
				Action.take_off_map(w, k)
				var v := w.ds8(0x50AD5A)
				if v & 0x3E < 0x3C:
					w.set_ds8(0x50AD5A, v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)
		var v2 := w.ds8(0x50AD5A)
		if v2 & 0x3E < 0x29:
			var r1 := hooks.message(0xB9, [v2 >> 1 & 0x1F])
			if r1 in AI_ABORT:
				return r1
	if w.ds8(0x50AD4E) & 1:
		var through := w.ds8(0x50AD5A) & 0x3E
		var players := 0
		for k in 254:
			if w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4:
				players += 1
		var res := 0
		if through < 0x29 or not players:
			if g(w, 0x13, 2) & 0x30 == 0x20 and players:
				if m18_zones(w) < 3:
					w.set_ds8(0x50ADF2, 0x83 if m18_zones(w) else 0x80)
				else:
					w.set_ds8(0x50ADF2, 0x82)
				res = m18_scene(w, rng, 2, 6 - m18_zones(w), hooks)
			elif not players:
				w.set_ds8(0x50ADF2, 0x82)
				res = m18_scene(w, rng, 3, 6 - m18_zones(w), hooks)
		else:
			w.set_ds8(0x50ADF2, 0x82)
			res = m18_scene(w, rng, 1, 0, hooks)
		if res in AI_ABORT:
			return res
		return 0
	group_scan(w)
	var r2 := speech_window(w, rng, hooks)
	if r2 in AI_ABORT:
		return r2
	ds_or(w, 0x50AD4E, 1)
	return 0


static func m18_scenario(w: Pd2World, rng: Pd2Random) -> void:
	w.set_ds8(0x50ADF2, 0x82)
	m18_fates(w, rng)


# --- DASH mission 9 (script 20, DASH chunk 9: the dome's bulkheads and pillars; rules.m20_*) --

const M20_DOORS := [Vector2i(0x3A, 0x21), Vector2i(0x20, 0x3D), Vector2i(0x0A, 0x21), Vector2i(0x20, 0x0B)]
const M20_DOOR_HEXES := [[0x51DD28, 5], [0x51DD58, 4], [0x51DD78, 5], [0x51DDA8, 4]]
const M20_ESCAPES := [Vector2i(0x26, 0x27), Vector2i(0x1F, 0x27), Vector2i(0x1F, 0x1F), Vector2i(0x26, 0x1F)]
const M20_PCK := [0xC, 0xE, 0xD, 0xB]
const M20_TILES := {4: [0x51DDC8, 6], 5: [0x51DE18, 7], 6: [0x51DE78, 6], 7: [0x51DEC8, 7],
		8: [0x51DF28, 6], 9: [0x51DF78, 8], 0xA: [0x51DFD8, 6], 0xB: [0x51E028, 8],
		0xC: [0x51E088, 6], 0xD: [0x51E0D8, 8], 0xE: [0x51E138, 6], 0xF: [0x51E188, 8]}
const M20_COPIES := [[0x51DAA8, 0x51DAE8, 64], [0x51DB28, 0x51DB68, 64], [0x51DD58, 0x51DD68, 4],
		[0x51DBA8, 0x51DBE8, 64], [0x51DC28, 0x51DC48, 32], [0x51DD60, 0x51DD70, 4],
		[0x51DC68, 0x51DC80, 24], [0x51DC98, 0x51DCB0, 24], [0x51DD64, 0x51DD74, 4],
		[0x51DCC8, 0x51DCE0, 24], [0x51DCF8, 0x51DD10, 24], [0x51DDAC, 0x51DDBC, 4],
		[0x51DD28, 0x51DD40, 20], [0x51DD5C, 0x51DD6C, 4], [0x51DDB0, 0x51DDC0, 4],
		[0x51DD78, 0x51DD90, 20], [0x51DDA8, 0x51DDB8, 4], [0x51DDB4, 0x51DDC4, 4],
		[0x51DDC8, 0x51DDF0, 36], [0x51DE18, 0x51DE48, 40], [0x51DE40, 0x51DE70, 2],
		[0x51DE78, 0x51DEA0, 36], [0x51DEC8, 0x51DEF8, 40], [0x51DEF0, 0x51DF20, 2],
		[0x51DF28, 0x51DF50, 36], [0x51DF78, 0x51DFA8, 48], [0x51DFD8, 0x51E000, 36],
		[0x51E028, 0x51E058, 48], [0x51E088, 0x51E0B0, 36], [0x51E0D8, 0x51E108, 48],
		[0x51E138, 0x51E160, 36], [0x51E188, 0x51E1B8, 48]]
const M20_GUARDS := [[0x50AD72, [0x3E, 0x22, 0x46, 0x24], 0x14, Vector2i(0x3E, 0x23), 0xF0, 0],
		[0x50AD74, [0x21, 0x42, 0x24, 0x46], 0x16, Vector2i(0x23, 0x42), 0xF1, 1],
		[0x50AD76, [1, 0x22, 6, 0x24], 0x18, Vector2i(6, 0x23), 0xF2, 2],
		[0x50AD78, [0x21, 1, 0x24, 6], 0x1A, Vector2i(0x23, 6), 0xF3, 3]]
const M20_WATCH := [[0x50AD72, [Vector2i(0x3F, 0x22), Vector2i(0x3E, 0x23), Vector2i(0x3F, 0x24)], Vector2i(0x3D, 0x23)],
		[0x50AD74, [Vector2i(0x22, 0x42), Vector2i(0x23, 0x42), Vector2i(0x24, 0x42)], Vector2i(0x23, 0x41)],
		[0x50AD76, [Vector2i(6, 0x22), Vector2i(6, 0x23), Vector2i(6, 0x24)], Vector2i(7, 0x23)],
		[0x50AD78, [Vector2i(0x22, 6), Vector2i(0x23, 6), Vector2i(0x24, 6)], Vector2i(0x23, 7)]]


static func ds_count_up(w: Pd2World, a: int) -> void:
	var v := w.ds8(a)
	w.set_ds8(a, v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)


static func m20_load(w: Pd2World) -> void:
	for c in M20_COPIES:
		static_copy(w, c[0], c[1], c[2])


static func m20_init(w: Pd2World) -> int:
	for p in [[0x50AD95, 5], [0x50AD97, 5], [0x50ADA5, 5], [0x50ADA7, 5], [0x50ADA9, 5],
			[0x50ADAB, 5], [0x50ADAD, 5], [0x50ADAF, 5], [0x50AD99, 6], [0x50AD9B, 0xF],
			[0x50AD9D, 7], [0x50AD9F, 0xF], [0x50ADA1, 8], [0x50ADA3, 0xF]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51DA48 + i)
		w.ds[0xD1 + i] = w.mem8(0x51DA68 + i)
	set_506651(w, 0x101)
	return 0


static func m20_deploy(w: Pd2World, hooks: Hooks) -> int:
	var n := 0
	for grp in [0, 2, 4]:
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF and w.mem8(0x506734 + 16 * m + 3) == 0:
				for p in 6:
					if table_byte(w, 55 * m + 0x1B + 2 * p) == 0xC:
						n += 1
	if n > 3:
		return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x132), 0)


static func m20_destroy(w: Pd2World, u: int) -> void:
	var c := w.ub(u, 0x34)
	if c != 0xFF:
		Action.destroy(w, c)
		w.setb(u, 0x34, 0xFF)
	Action.destroy(w, u)


static func m20_put(w: Pd2World, x: int, y: int, t: int, h: int, kill: bool, hooks: Hooks) -> int:
	var o := occupant_raw(w, x, y)
	if o != -1 and kill:
		m20_destroy(w, o)
	set_height_tile(w, x, y, t, h)
	var res := hooks.redraw_hex(x, y)
	return res if res == 0x10000 or res == 0x20000 else 0


static func m20_tiles(w: Pd2World, n: int, hooks: Hooks) -> int:
	if n >= 0 and n <= 3:
		var k: int = M20_PCK[n]
		if k >= w.map_chg.size():
			return 0x10000
		var data: PackedByteArray = w.map_chg[k]
		for i in data.size() >> 2:
			var r0 := m20_put(w, data[4 * i], data[4 * i + 1], data[4 * i + 2], data[4 * i + 3], true, hooks)
			if r0:
				return r0
		var box: Array = [[0x27, 0x46, 1, 0x1F], [0x28, 0x46, 0x28, 0x46], [1, 0x1E, 0x28, 0x46], [1, 0x1E, 1, 0x1F]][n]
		for y in range(box[2], box[3]):
			for x in range(box[0], box[1]):
				var r1 := m20_put(w, x, y, 0, 0x3E, true, hooks)
				if r1:
					return r1
		if n == 0:
			for p in [[0x46, 0x1C, 0], [0x26, 0x1F, 0x8C], [0x27, 0x1F, 0xA7]]:
				var r2 := m20_put(w, p[0], p[1], p[2], 0x3E, true, hooks)
				if r2:
					return r2
		return 0
	if M20_TILES.has(n):
		var t: int = M20_TILES[n][0]
		var cnt: int = M20_TILES[n][1]
		for j in cnt:
			var a := t + 6 * j
			var r3 := m20_put(w, static_s16(w, a), static_s16(w, a + 2), w.mem8(a + 4), w.mem8(a + 5), n < 8, hooks)
			if r3:
				return r3
	return 0


static func m20_blast(w: Pd2World, x: int, y: int, hooks: Hooks) -> int:
	var res := script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	res = hooks.blast_start(x, y)
	if res in AI_ABORT:
		return res
	var skip := res == 0x80000
	if not skip:
		res = hooks.blast(x, y)
		if res in AI_ABORT:
			return res
		if res == 0x80000:
			skip = true
		else:
			Turn.explosion_clear(w, x, y, hooks.options)
	res = hooks.blast_close()
	if res == 0x10000 or res == 0x20000:
		return res
	return 0x80000 if skip else 0


static func m20_charge(w: Pd2World, v: int) -> bool:
	for i in 15:
		if w.mem8(0x50AC1F + 4 * i) == v and w.mem8(0x50AC1C + 4 * i) != 0xFF:
			return true
	return false


static func m20_charges(w: Pd2World, v: int) -> int:
	var n := 0
	for i in 15:
		if w.mem8(0x50AC1F + 4 * i) == v and w.mem8(0x50AC1C + 4 * i) != 0xFF:
			n += 1
	return n


static func m20_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 10:
		return m15_line_code(hooks.line(0x1E))
	var s := M20_DOORS.find(Vector2i(w.sb(u, 9), w.sb(u, 10)))
	if s == -1:
		var r0 := hooks.message(0xA7)
		return r0 if r0 in AI_ABORT else 0
	var a := 0x50AD72 + 2 * s
	var st := w.ds8(a) & 0x3E
	if st != 0 and st != 2:
		var r1 := hooks.message(0xA8)
		return r1 if r1 in AI_ABORT else 0
	var msg := 0
	if st == 2:
		w.setb(u, 0xE, w.ub(u, 0xE) - 10)
		var r2 := m20_tiles(w, 0xC + s, hooks)
		if r2:
			return r2
		w.set_ds8(a, w.ds8(a) & 0xC1)
		msg = 0xAC
	else:
		var t: int = M20_DOOR_HEXES[s][0]
		var busy := false
		var cnt: int = M20_DOOR_HEXES[s][1]
		for j in cnt:
			if occupant_raw(w, static_s16(w, t + 4 * j), static_s16(w, t + 4 * j + 2)) != -1:
				busy = true
		if busy:
			msg = 0xA6
		else:
			w.setb(u, 0xE, w.ub(u, 0xE) - 10)
			var charges := 0
			if w.ds8(0x50AD68 + 2 * s) & 0x40:
				charges = m20_charges(w, 0xD + s)
			var r3 := m20_tiles(w, 8 + s, hooks)
			if r3:
				return r3
			w.set_ds8(a, w.ds8(a) & 0xC3 | 2)
			if not charges:
				msg = 0xAB
			else:
				var skip := false
				for i in 15:
					if w.mem8(0x50AC1F + 4 * i) == 0xD + s and w.mem8(0x50AC1C + 4 * i) != 0xFF:
						if not skip:
							var r4 := m20_blast(w, Pd2World.s8(w.mem8(0x50AC1C + 4 * i)), Pd2World.s8(w.mem8(0x50AC1D + 4 * i)), hooks)
							if r4 in AI_ABORT:
								return r4
							skip = r4 == 0x80000
						w.mem_write(0x50AC1C + 4 * i, 0xFF)
				var r5 := m20_tiles(w, 4 + s, hooks)
				if r5:
					return r5
				w.set_ds8(a, w.ds8(a) & 0xC5 | 4)
				ds_or(w, 0x50AD60 + 2 * s, 1)
				msg = 0xAA
	var r6 := hooks.message(msg)
	return r6 if r6 in AI_ABORT else 0


static func m20_on(w: Pd2World, t: int, k: int, x: int, y: int) -> bool:
	for j in k:
		if static_s16(w, t + 4 * j) == x and static_s16(w, t + 4 * j + 2) == y:
			return true
	return false


static func m20_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var i := -1
	for j in 8:
		if static_s16(w, 0x51DC28 + 4 * j) == x and static_s16(w, 0x51DC2A + 4 * j) == y:
			i = j
			break
	if i == -1:
		var v := 9
		for t in [0x51DC68, 0x51DC98, 0x51DCC8, 0x51DCF8]:
			if m20_on(w, t, 6, x, y):
				return v
			v += 1
		for s in 4:
			if m20_on(w, M20_DOOR_HEXES[s][0], M20_DOOR_HEXES[s][1], x, y):
				ds_or(w, 0x50AD68 + 2 * s, 0x40)
				return 0xD + s
		return -1
	var n := i + 1
	var p := 2 * (i / 2)
	var either := m20_charge(w, p + 1) or m20_charge(w, p + 2)
	var res := hooks.message(0xA2 if either else 0xA1)
	if res in AI_ABORT:
		return res
	if m20_charge(w, n):
		res = hooks.message(0xA5)
		return res if res in AI_ABORT else -2
	res = hooks.dialog(0xA3, [], 2)
	if res in AI_ABORT:
		return res
	if res != 0:
		return -2
	var a := 0x50AD4E + 2 * n
	w.set_ds8(a, w.ds8(a) & 0xC3 | 2)
	res = hooks.message(0xA4)
	if res in AI_ABORT:
		return res
	return n


static func m20_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := Pd2World.s8(w.mem8(0x50AC1F + 4 * i))
	if v >= 9 and v <= 12 and w.ds8(0x50AD72 + 2 * (v - 9)) & 0x3E == 2:
		var s := v - 9
		var r0 := m20_tiles(w, 4 + s, hooks)
		if r0:
			return r0
		ds_or(w, 0x50AD60 + 2 * s, 1)
		w.set_ds8(0x50AD72 + 2 * s, w.ds8(0x50AD72 + 2 * s) & 0xC5 | 4)
		return 0
	if v >= 1 and v <= 8:
		var s := (v - 1) / 2
		if w.ds8(0x50AD7C + 2 * s) & 0x3E == 0:
			var a := 0x50AD72 + 2 * s
			var st := w.ds8(a) & 0x3E
			if st == 0:
				w.set_ds8(a, w.ds8(a) & 0xC7 | 6)
			elif st == 2:
				var r1 := m20_tiles(w, 4 + s, hooks)
				if r1:
					return r1
				w.set_ds8(a, w.ds8(a) & 0xC5 | 4)
				ds_or(w, 0x50AD60 + 2 * s, 1)
			ds_or(w, 0x50AD50 + 4 * s, 1)
			ds_or(w, 0x50AD52 + 4 * s, 1)
			var r2 := m20_tiles(w, s, hooks)
			if r2:
				return r2
			ds_count_up(w, 0x50AD7C + 2 * s)
	return 0


static func m20_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for s in 4:
		var st := w.ds8(0x50AD72 + 2 * s) & 0x3E
		var n := 8 + s if st == 2 else 4 + s if st == 4 else -1
		if n != -1:
			var r0 := m20_tiles(w, n, hooks)
			if r0:
				return r0
	for s in 4:
		if w.ds8(0x50AD50 + 4 * s) & 1:
			var r1 := m20_tiles(w, s, hooks)
			if r1:
				return r1
	return 0


static func m20_fates(w: Pd2World) -> void:
	for k in 254:
		if not w.ub(k, 0) & 4 or w.sb(k, 0x36) >= 3:
			continue
		if w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) == 0xFF:
			continue
		mark_crew(w, w.ub(k, 0xB), 1)


static func m20_end_code(w: Pd2World, hooks: Hooks) -> int:
	for s in 4:
		if w.ds8(0x50AD7C + 2 * s) & 0x3E:
			continue
		for i in 15:
			var v := w.mem8(0x50AC1F + 4 * i)
			if (v == 2 * s + 1 or v == 2 * s + 2) and w.mem8(0x50AC1C + 4 * i) != 0xFF:
				var x := Pd2World.s8(w.mem8(0x50AC1C + 4 * i))
				var y := Pd2World.s8(w.mem8(0x50AC1D + 4 * i))
				var res := hooks.scroll(x, y)
				if res in AI_ABORT:
					return res
				res = m20_blast(w, x, y, hooks)
				if res in AI_ABORT:
					return res
				res = m20_tiles(w, s, hooks)
				if res:
					return res
				ds_count_up(w, 0x50AD7C + 2 * s)
				break
	var n := 0
	for s in 4:
		if w.ds8(0x50AD7C + 2 * s) & 0x3E:
			n += 1
	var code := 0x82 if n < 3 else 0x80 if n == 4 else 0x83
	m20_fates(w)
	return code


static func m20_scenario(w: Pd2World, rng: Pd2Random, hooks: Hooks = null) -> void:
	w.set_ds8(0x50ADF2, m20_end_code(w, hooks if hooks else Hooks.new()) & 0xFF)


static func m20_count(w: Pd2World, box: Array, g1: int, g2: int) -> int:
	var n := 0
	for y in range(box[1], box[3] + 1):
		for x in range(box[0], box[2] + 1):
			var o := occupant_raw(w, x, y)
			if o != -1 and Pd2World.s8(table_byte(w, 55 * o + 0x36)) > 2:
				for grp in [g1, g2]:
					for j in 16:
						if g(w, grp, 6 + j) == o:
							n += 1
	return n


static func m20_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
		var v := w.ds8(0x50AD7A)
		if v & 1:
			if v & 0x3E < 0x3E:
				ds_count_up(w, 0x50AD7A)
			if w.ds8(0x50AD7A) & 0x3E == 10:
				var t := (w.mission_turn + 1) & 0xFFFF
				for grp in range(0x14, 0x20):
					set_g(w, grp, 0x1D, t & 0xFF)
					set_g(w, grp, 0x1E, t >> 8)
		if not w.ds8(0x50AD7A) & 1:
			var hit := 0
			for k in 254:
				var f := w.ub(k, 0)
				if f & 4 and f & 8:
					if w.sb(k, 0x36) >= 3:
						if w.ub(k, 0xD) != 100 or f & 1:
							hit += 1
					elif w.ub(k, 0x36) == 0 and w.ub(k, 0xD) and not f & 1 and f & 0x10:
						hit += 1
			if hit:
				var v2 := w.ds8(0x50AD7A)
				w.set_ds8(0x50AD7A, (v2 ^ ((v2 & 0xFE) + 2 ^ v2) & 0x3E) | 1)
		for s in 4:
			var a: int = M20_WATCH[s][0]
			if w.ds8(a) & 0x3E != 2:
				continue
			var n := 0
			for h in M20_WATCH[s][1]:
				var o := occupant_raw(w, h.x, h.y)
				if o != -1 and Pd2World.s8(table_byte(w, 55 * o + 0x36)) > 2:
					n += 1
			if not n:
				continue
			var c := w.ds8(a + 1)
			c = c ^ (c + 1 ^ c) & 0xF
			w.set_ds8(a + 1, c)
			if c & 0xF <= 6:
				continue
			var b: Vector2i = M20_WATCH[s][2]
			var r1 := hooks.scroll(b.x, b.y)
			if r1 in AI_ABORT:
				return r1
			r1 = m20_blast(w, b.x, b.y, hooks)
			if r1 in AI_ABORT:
				return r1
			r1 = m20_tiles(w, 4 + s, hooks)
			if r1:
				return r1
			w.set_ds8(a, w.ds8(a) & 0xC5 | 4)
			ds_or(w, 0x50AD60 + 2 * s, 1)
	elif stage == 1:
		for k in 254:
			var f := w.ub(k, 0)
			if w.ub(k, 0x36) or not f & 4 or not f & 8 or not w.ub(k, 0xD) or f & 1:
				continue
			var p := Vector2i(w.sb(k, 9), w.sb(k, 10))
			if not p in M20_ESCAPES:
				continue
			var r2 := hooks.scroll(p.x, p.y)
			if r2 in AI_ABORT:
				return r2
			r2 = hooks.dialog(0xA9, [w.ucrew(k, 0)], 2)
			if r2 in AI_ABORT:
				return r2
			if r2 == 0:
				var c := w.ub(k, 0x34)
				if c != 0xFF:
					Action.take_off_map(w, c)         # 0x47FFA0
					w.setb(k, 0x34, 0xFF)
				Action.take_off_map(w, k)
		var done := true
		for s in 4:
			if not w.ds8(0x50AD7C + 2 * s) & 0x3E:
				done = false
		if done:
			w.set_ds8(0x50ADF2, 0x80)
			m20_fates(w)
			return 0
		for gd in M20_GUARDS:
			var grp: int = gd[2]
			var on: bool = w.ds8(gd[0]) & 0x3E == 2 and m20_count(w, gd[1], grp, grp + 1) != 0
			for j in 16:
				for gg in [grp, grp + 1]:
					var m := g(w, gg, 6 + j)
					if m == 0xFF:
						continue
					if on:
						w.setb(m, 7, gd[3].x)
						w.setb(m, 8, gd[3].y)
					else:
						w.setb(m, 4, w.ub(m, 4) & gd[4] | gd[5])
						w.setb(m, 7, 0)
						w.setb(m, 8, 0)
	if w.ds8(0x50AD4E) & 1:
		var players := 0
		for k in 254:
			var f := w.ub(k, 0)
			if w.ub(k, 0x36) == 0 and f & 4 and f & 8 and w.ub(k, 9) != 0xFF and w.ub(k, 0xD) and not f & 1:
				players += 1
		if not players:
			w.set_ds8(0x50ADF2, m20_end_code(w, hooks) & 0xFF)
		return 0
	group_scan(w)
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	for grp in [0, 2, 4]:
		for f in [0x1A, 0x16, 0x18]:
			set_g(w, grp, f, cx)
		for f in [0x1B, 0x17, 0x19]:
			set_g(w, grp, f, cy)
		set_g(w, grp, 0x1C, 0)
		set_g(w, grp, 0x22, 0)
		set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x20)
	for gt in [[0, 0x51DAA8], [2, 0x51DB28], [4, 0x51DBA8]]:
		var grp: int = gt[0]
		var t: int = gt[1]
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				w.setb(m, 9, w.mem8(t))
				w.setb(m, 10, w.mem8(t + 2))
				w.setb(m, 0, w.ub(m, 0) | 8)
				t += 4
	ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH mission 8 (script 19, DASH chunk 8: the town survey and the captured helicopter; rules.m19_*)

const M19_TILES := {
	2: [[0x2E, 0x1, 0xE9], [0x2F, 0x1, 0xE5], [0x30, 0x1, 0xE9], [0x2F, 0x2, 0x16], [0x30, 0x2, 0xB3], [0x2F, 0x3, 0x17], [0x2F, 0x4, 0xFC]],
	3: [[0x39, 0x12, 0x5E], [0x3A, 0x12, 0x5F], [0x3B, 0x12, 0x36], [0x39, 0x13, 0x44], [0x3A, 0x13, 0x45]],
	4: [[0x13, 0x21, 0xE7], [0x14, 0x21, 0xB0], [0x13, 0x22, 0x16], [0x14, 0x22, 0x17], [0x15, 0x22, 0xB3], [0x13, 0x23, 0xB5], [0x14, 0x23, 0xA2], [0x12, 0x23, 0x2E]],
	5: [[0x2E, 0x34, 0x5E], [0x2F, 0x34, 0x5F], [0x30, 0x34, 0x36], [0x2E, 0x35, 0x44], [0x2F, 0x35, 0x45]],
	6: [[0x12, 0x2F, 0xE7], [0x13, 0x2F, 0xB0], [0x12, 0x30, 0x16], [0x13, 0x30, 0x17], [0x14, 0x30, 0xB3], [0x12, 0x31, 0x89], [0x13, 0x31, 0xB5], [0x11, 0x31, 0xA2]],
	7: [[0xA, 0x3, 0xE7], [0xB, 0x3, 0xB0], [0xA, 0x4, 0x16], [0xB, 0x4, 0x17], [0xC, 0x4, 0xB3], [0xA, 0x5, 0xB5], [0xB, 0x5, 0xA2], [0x9, 0x5, 0x2E]],
	8: [[0xA, 0xA, 0x5E], [0xB, 0xA, 0x5F], [0xC, 0xA, 0x36], [0xA, 0xB, 0x44], [0xB, 0xB, 0x45]],
	9: [[0x2F, 0x1C, 0xE7], [0x30, 0x1C, 0xB0], [0x2E, 0x1D, 0x16], [0x2F, 0x1D, 0x17], [0x30, 0x1D, 0xB3], [0x2F, 0x1E, 0xB5], [0x30, 0x1E, 0xA2], [0x2E, 0x1E, 0x2E]],
	10: [[0x39, 0x21, 0xE7], [0x3A, 0x21, 0xB0], [0x39, 0x22, 0x16], [0x3A, 0x22, 0x17], [0x3B, 0x22, 0xB3], [0x39, 0x23, 0xB5], [0x3A, 0x23, 0xA2], [0x38, 0x23, 0x2E]],
	11: [[0x2C, 0x29, 0xE7], [0x2D, 0x29, 0xB0], [0x2C, 0x2A, 0x16], [0x2D, 0x2A, 0x17], [0x2E, 0x2A, 0xB3], [0x2C, 0x2B, 0xB5], [0x2D, 0x2B, 0xA2], [0x2B, 0x2B, 0x2E]],
	12: [[0x2C, 0x2C, 0x5E], [0x2D, 0x2C, 0x5F], [0x2E, 0x2C, 0x36], [0x2C, 0x2D, 0x44], [0x2D, 0x2D, 0x45]],
	13: [[0x1E, 0x2B, 0x5E], [0x1F, 0x2B, 0x5F], [0x20, 0x2B, 0x36], [0x1F, 0x2C, 0x44], [0x20, 0x2C, 0x45]],
	14: [[0x21, 0x34, 0x5E], [0x22, 0x34, 0x5F], [0x23, 0x34, 0x36], [0x21, 0x35, 0x44], [0x22, 0x35, 0x45]],
	15: [[0x21, 0x1C, 0xE9], [0x22, 0x1C, 0xE5], [0x23, 0x1C, 0xE9], [0x21, 0x1D, 0x16], [0x22, 0x1D, 0xB3], [0x22, 0x1E, 0x17], [0x21, 0x1F, 0xFC]],
}
const M19_BLAST := [Vector2i(0xE, 0x37), Vector2i(0xB, 0x35), Vector2i(0x10, 0x37), Vector2i(0xB, 0x38), Vector2i(0xC, 0x37)]
const M19_SURVEY_AP := [0, 5, 10, 15]


static func m19_load(w: Pd2World) -> void:
	static_copy(w, 0x51D6D8, 0x51D710, 52)
	static_copy(w, 0x51D748, 0x51D780, 52)
	static_copy(w, 0x51D7B8, 0x51D7F8, 64)


static func m19_init(w: Pd2World) -> int:
	for p in [[0x50AD97, 0xB], [0x50AD9F, 0xB], [0x50AD95, 4], [0x50AD99, 0], [0x50AD9B, 10],
			[0x50AD9D, 0], [0x50ADA1, 0], [0x50ADA3, 0xC], [0x50ADA5, 0xE], [0x50ADA7, 5],
			[0x50ADA9, 0xE], [0x50ADAB, 6], [0x50ADAD, 0xE], [0x50ADAF, 7]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x524330 + i)
		w.ds[0xD1 + i] = w.mem8(0x524350 + i)
	set_506651(w, 0xF0)
	return 0


static func m19_menu(w: Pd2World, u: int) -> Array:
	if not w.ds8(0x50AD6E) & 0x40:
		return [1, 0x51D838]
	if w.ub(u, 0xC) == 0x1D:
		return [0, -1]
	return [1, 0x51D848]


static func m19_found(w: Pd2World) -> void:
	var v := w.ds8(0x50AD6E)
	w.set_ds8(0x50AD6E, (v ^ ((v & 0xFE) + 2 ^ v) & 0x3E) & 0x7F)
	w.set_ds8(0x50AD6F, w.ds8(0x50AD6F) & 0xF0)


static func m19_capture(w: Pd2World, u: int, hooks: Hooks) -> int:
	if w.sb(u, 0xE) < 10:
		return m15_line_code(hooks.line(0x1E))
	if w.ub(u, 0xC) == 0x1D:
		return 0
	var h := -1
	for p in Ai.spiral(w.sb(u, 9), w.sb(u, 10), 1):
		var o := occupant_raw(w, p.x, p.y)
		if w.fault != "":
			return 0
		if o != -1 and table_byte(w, 55 * o + 0xC) == 0x1F and Pd2World.s8(table_byte(w, 55 * o + 0x36)) >= 3:
			h = o
			break
	if h == -1:
		return m15_line_code(hooks.line(0xC8))
	if w.ub(u, 0x34) != 0xFF:
		return m15_line_code(hooks.line(0xCA))
	var res := hooks.box(0xCB, [], 1)
	if res in AI_ABORT:
		return res
	if res != 1:
		return 0
	var tmp := w.units.slice(55 * u, 55 * u + 55)
	for i in 55:
		w.units[55 * u + i] = w.units[55 * h + i]
		w.units[55 * h + i] = tmp[i]
	var cu := w.ub(u, 0xB)
	w.setb(u, 0xB, w.ub(h, 0xB))
	w.setb(h, 0xB, cu)
	w.setb(u, 0x36, 0)
	w.setb(h, 0x36, 3)
	w.setb(u, 0xC, 0x1D)
	w.setb(u, 0xE, w.ub(h, 0xE))
	for k in [h, u]:
		var i: int = w.sb(k, 9) + 72 * w.sb(k, 10)
		if i < 0 or i >= 72 * 72:
			w.fault = "0x46ECB0 outside the layer"
			return 0
		w.O[i] = (k + 1) & 0xFF
	var hx := w.sb(h, 9)
	var hy := w.sb(h, 10)
	res = script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	res = hooks.blast_start(hx, hy)
	if res in AI_ABORT:
		return res
	var bl := blast(w, hooks, hx, hy, false)
	if bl[0]:
		return bl[0]
	Action.destroy(w, h)
	res = hooks.blast_close()
	if res == 0x10000 or res == 0x20000:
		return res
	w.setb(u, 0xE, w.ub(u, 0xE) - 10)
	return 0


static func m19_survey(w: Pd2World, u: int, hooks: Hooks) -> int:
	var res := hooks.dialog(0xC9, [w.sb(u, 0xE)], 4)
	if res in AI_ABORT:
		return res
	if res == 0:
		return 0
	if res < 0 or res > 3:
		w.fault = "survey choice past the table"
		return 0
	var ap: int = M19_SURVEY_AP[res]
	if w.sb(u, 0xE) < ap:
		return m15_line_code(hooks.line(0x1E))
	w.setb(u, 0xE, w.ub(u, 0xE) - ap)
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var i := -1
	for j in 16:
		if static_s16(w, 0x51D7B8 + 4 * j) == x and static_s16(w, 0x51D7BA + 4 * j) == y:
			i = j
			break
	if i == -1:
		w.setb(u, 0xE, w.ub(u, 0xE) + ap)
		return m15_line_code(hooks.line(0xE7))
	if i == 0:
		i = 1
	var a := 0x50AD4E + 2 * i
	if w.ds8(a) & 0x3E == 0x14:
		w.setb(u, 0xE, w.ub(u, 0xE) + ap)
	var v := w.ds8(a)
	var add := ((2 if w.ucrew(u, 8) & 1 else 1) * res * 2) & 0xFF
	var nv := ((((add + (v & 0xFE)) & 0xFF) ^ v) & 0x3E) ^ v
	w.set_ds8(a, nv)
	if nv & 0x3E > 0x14:
		w.set_ds8(a, nv & 0xD5 | 0x14)
	if i in [1, 4, 6] and w.ds8(0x50AD50) & 1:
		w.setb(u, 0xE, w.ub(u, 0xE) + ap)
		return m15_line_code(hooks.line(0xE7))
	var st := w.ds8(a) & 0x3E
	var msg := 0
	if i == 15:
		msg = 0xE5 if st < 10 else 0xE6 if st < 0x14 else 0xD0
	elif st < 10:
		msg = {1: 0xCD, 2: 0xD1, 4: 0xDB}.get(i, 0xD8)
	elif st < 0x14:
		var n := st >> 1
		if i == 1:
			msg = 0xCE
		elif i == 2:
			msg = {5: 0xD2, 6: 0xD3, 7: 0xD4, 8: 0xD5, 9: 0xD6}.get(n, 0)
		elif i == 4:
			msg = {5: 0xDC, 6: 0xDC, 7: 0xDC, 8: 0xDD, 9: 0xDE}.get(n, 0)
		elif i in [3, 5, 6]:
			msg = 0xD9
		else:
			msg = 0xE3
	elif st == 0x14:
		if w.ds8(a) & 0x40:
			msg = 0xD0
		elif i >= 7:
			ds_or(w, a, 0x40)
			msg = 0xE4
		else:
			if i == 4:
				var r0 := hooks.line(0xDF)
				if r0 in AI_ABORT:
					return r0
			ds_or(w, a, 0x40)
			msg = {1: 0xCF, 2: 0xD7, 3: 0xDA, 4: 0xE0, 5: 0xE1, 6: 0xE2}[i]
			m19_found(w)
	if msg:
		var r1 := hooks.message(msg)
		if r1 in AI_ABORT:
			return r1
	var r2 := hooks.line(0xCC, [(w.ds8(a) >> 1 & 0x1F) * 10])
	return r2 if r2 in AI_ABORT else 0


static func m19_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.ds8(0x50AD6E) & 0x40:
		return m19_capture(w, u, hooks)
	return m19_survey(w, u, hooks)


static func m19_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	if x == 0xE and (y == 0x35 or y == 0x39) and not w.ds8(0x50AD50) & 1:
		if w.ds8(0x50AD50) & 0x3E < 10:
			return 1
		var res := hooks.box(0xA1, [], 0)
		if res in AI_ABORT:
			return res
		if res == 1:
			return 1
	for i in range(2, 16):
		if static_s16(w, 0x51D7B8 + 4 * i) == x and static_s16(w, 0x51D7BA + 4 * i) == y:
			if w.ds8(0x50AD4E + 2 * i) & 1 or (i in [4, 6] and w.ds8(0x50AD50) & 1):
				return -1
			return i
	return -1


static func m19_tiles(w: Pd2World, rng: Pd2Random, n: int, hooks: Hooks) -> int:
	if n == 1:
		if w.map_chg.size() <= 9:
			return 0x10000
		var data: PackedByteArray = w.map_chg[9]
		for j in data.size() >> 2:
			var x: int = data[4 * j]
			var y: int = data[4 * j + 1]
			set_height_tile(w, x, y, data[4 * j + 2], data[4 * j + 3])
			w.F[x + 72 * y] &= 0x3F
			var o := occupant_raw(w, x, y)
			if o != -1:
				var d := (rng.r16(0x14) & 0xFFFF) + 1
				if w.ub(o, 0xD) > d:
					w.setb(o, 0xD, w.ub(o, 0xD) - d)
				else:
					Action.destroy(w, o)
			var res := hooks.redraw_hex(x, y)
			if res == 0x10000 or res == 0x20000:
				return res
		return 0
	if (n == 4 or n == 6) and w.ds8(0x50AD50) & 1:
		return 0
	var tiles: Array = M19_TILES.get(n, [])
	for t in tiles:
		set_height_tile(w, t[0], t[1], t[2], -1)
	for t in tiles:
		var r1 := hooks.redraw_hex(t[0], t[1])
		if r1 == 0x10000 or r1 == 0x20000:
			return r1
	return 0


static func m19_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := Pd2World.s8(w.mem8(0x50AC1F + 4 * i))
	if v == 1 and not w.ds8(0x50AD50) & 1:
		var res := script_blast_open(w, hooks)
		if res in AI_ABORT:
			return res
		hooks.blast_at(0xE, 0x37)
		var skip := false
		for p in M19_BLAST:
			var bl := blast(w, hooks, p.x, p.y, skip)
			skip = bl[1]
			if bl[0]:
				return bl[0]
		res = hooks.blast_close()
		if res == 0x10000 or res == 0x20000:
			return res
		var r := hooks.ui_wait(1000)
		if r == 1:
			return 0x40000
		if r == 2:
			return 0x20000
	var a := 0x50AD4E + 2 * v
	w.mem_write(a, w.mem8(a) | 1)
	if m19_tiles(w, rng, v, hooks) == 0x10000:
		return 0x10000
	if v == 1:
		for k in 254:
			if w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 0) & 4 and w.sb(k, 9) <= 0x1F and w.sb(k, 10) >= 0x23:
				Action.destroy(w, k)
	return 0


static func m19_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	for i in 31:
		w.records[0x1F * 31 + i] = w.records[0x1D * 31 + i]
	for p in [[0, 0x27], [4, 8], [5, 8], [6, 3], [0x1A, 0x18]]:
		w.records[0x1F * 31 + p[0]] = p[1]
	for k in 4:
		w.mem_write(0x50C2E1 + k, w.mem8(0x50C2D9 + k))
		w.mem_write(0x50C361 + k, w.mem8(0x50C359 + k))
	for n in range(1, 16):
		if w.ds8(0x50AD4E + 2 * n) & 1 and m19_tiles(w, rng, n, hooks) == 0x10000:
			return 0x10000
	return 0


static func m19_fates(w: Pd2World, rng: Pd2Random, p: int) -> void:
	for k in 254:
		if not w.ub(k, 0) & 4 or w.sb(k, 0x36) >= 3:
			continue
		if p and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF and rng.r16(100) & 3 == 2:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
		if w.ub(k, 0) & 1 and rng.r16(100) & 3 == 2:
			mark_crew(w, w.ub(k, 0xB), 2)


static func m19_end_code(w: Pd2World, rng: Pd2Random, p: int) -> int:
	m19_fates(w, rng, p)
	var st := w.ds8(0x50AD6E) & 0x3E
	if st == 0xC:
		return 0x80
	if st > 6 or w.ds8(0x50AD54) & 0x3E == 0x14 or w.ds8(0x50AD58) & 0x3E == 0x14:
		return 0x83
	return 0x82


static func m19_sign(w: Pd2World, grp: int) -> Array:
	return ["exe", static_s32(w, 0x51F218 + 4 * (grp / 2)) & 0xFFFFFFFF]


static func m19_skirmish(w: Pd2World, rng: Pd2Random, side: int, foe: int) -> void:
	for j in 16:
		if g(w, side, 6 + j) == 0xFF:
			continue
		var v := g(w, foe, 6 + (rng.r16(0x10) & 0xFFFF))
		if v == 0xFF:
			continue
		if not w.ub(v, 0xD) or w.ub(v, 0) & 1:
			continue
		var d := mini((rng.r16(10) & 0xFFFF) + 1, w.ub(v, 0xD))
		w.setb(v, 0xD, w.ub(v, 0xD) - d)
		if not w.ub(v, 0xD):
			Action.destroy(w, v)


static func m19_scene(sign: Array, spk: int, n: int) -> Array:
	var s := [["face", 9, 0x1A, 0], ["face", 0x10, 0x1A, 1], ["say", 0xA2, 0x1A, [sign]]]
	if n > 0:
		s.append(["face", spk, 0xB, null])
	if n > 1:
		s.append(["say", 0xB8, 0xB, [sign]])
	return s


static func m19_send(w: Pd2World) -> void:
	for grp in [6, 8]:
		if g(w, grp, 2) & 0x30 != 0x30:
			set_g(w, grp, 2, g(w, grp, 2) | 0x30)
			Ai.group_retarget(w, grp, -1, 0)


static func m19_story(w: Pd2World, hooks: Hooks, sign: Array, spk: int) -> int:
	var v := w.ds8(0x50AD6E)
	var c := v >> 1 & 0x1F
	var ok := [["say", 0xA5, 0xB, [sign]]]
	if c == 0:
		var n := 0
		for a in range(0x50AD5C, 0x50AD6C, 2):
			n += w.ds8(a) >> 6 & 1
		if n >= 3 and not v & 0x80:
			var r0 := radio_scene(w, hooks, m19_scene(sign, spk, 1) + [["say", 0xA3, 0xB, [sign]], ["say", 0xA4, 0x1A]] + ok + [["close"]])
			if r0:
				return r0
			ds_or(w, 0x50AD6E, 0x80)
			return 0
		var seen := 0
		for k in 254:
			var f := w.ub(k, 0)
			var m := w.sb(k, 0xC)
			if w.sb(k, 0x36) < 3 or not f & 4 or not f & 8 or m < 0 or m > 2:
				continue
			if (w.ub(k, 0xD) != 100 and w.ub(k, 9) != 0xFF) or (w.ub(k, 9) == 0xFF and f & 1):
				seen += 1
		if seen and not w.ds8(0x50AD6F) & 0xF:
			var r1 := radio_scene(w, hooks, m19_scene(sign, spk, 1) + [["say", 0xA6, 0xB, [sign]], ["say", 0xA7, 0x1A],
					["say", 0xA8, 0xB], ["say", 0xA9, 0x1A], ["say", 0xAB, 0xB], ["close"]])
			if r1:
				return r1
			w.set_ds8(0x50AD6F, w.ds8(0x50AD6F) & 0xF1 | 1)
		return 0
	if c == 1:
		if v & 0x80:
			return 0
		w.set_ds8(0x50AD6E, v | 0x80)
		var r2 := radio_scene(w, hooks, m19_scene(sign, spk, 0))
		if r2:
			return r2
		if w.ds8(0x50AD54) & 0x40:
			r2 = radio_scene(w, hooks, [["face", spk, 0xB, null], ["say", 0xAC, 0xB, [sign]], ["face", 8, 0x1A, 0], ["say", 0xAD, 0x1A]] + ok)
			if r2:
				return r2
			ds_or(w, 0x50AD54, 0x80)
			hooks.flight.radio_close(-1)
		elif w.ds8(0x50AD58) & 0x40:
			r2 = radio_scene(w, hooks, [["face", spk, 0xB, null], ["say", 0xAE, 0xB, [sign]], ["say", 0xAF, 0x1A]] + ok)
			if r2:
				return r2
			ds_or(w, 0x50AD58, 0x80)
			hooks.flight.radio_close(-1)
		elif not w.ds8(0x50AD56) & 0x40 and not w.ds8(0x50AD5A) & 0x40:
			var steps := [["face", spk, 0xB, null], ["say", 0xB4, 0xB, [sign]], ["say", 0xB5, 0x1A]]
			if w.ds8(0x50AD70) & 0x40:
				steps.append(["say", 0xB6, 0x1A])
			r2 = radio_scene(w, hooks, steps + [["say", 0xB7, 0xB], ["close"]])
			if r2:
				return r2
		else:
			r2 = radio_scene(w, hooks, [["face", spk, 0xB, null], ["say", 0xB0, 0xB, [sign]], ["say", 0xB1, 0x1A]])
			if r2:
				return r2
			if w.ds8(0x50AD5A) & 0x40:
				r2 = radio_scene(w, hooks, [["say", 0xB2, 0xB]])
				if r2:
					return r2
				ds_or(w, 0x50AD5A, 0x80)
			else:
				ds_or(w, 0x50AD56, 0x80)
			r2 = radio_scene(w, hooks, [["say", 0xB3, 0xB, [sign]], ["close"]])
			if r2:
				return r2
		return 0
	if c == 2 or c == 3:
		for pr in [[0x50AD58, [["say", 0xAE, 0xB, [sign]], ["say", 0xAF, 0x1A]]],
				[0x50AD54, [["say", 0xAC, 0xB, [sign]], ["face", 8, 0x1A, 0], ["say", 0xAD, 0x1A]]]]:
			var a: int = pr[0]
			if w.ds8(a) & 0x40 and not w.ds8(a) & 0x80:
				var r3 := radio_scene(w, hooks, m19_scene(sign, spk, 1) + pr[1] + ok + [["close"]])
				if r3:
					return r3
				ds_or(w, a, 0x80)
				ds_or(w, 0x50AD6E, 0x80)
				return 0
		return 0
	if c == 4:
		if v & 0x80 or w.ds8(0x50AD54) & 0x40:
			return 0
		var r4 := radio_scene(w, hooks, m19_scene(sign, spk, 2) + [["say", 0xB9, 0x1A], ["say", 0xBA, 0xB, [sign]], ["close"]])
		if r4:
			return r4
		ds_or(w, 0x50AD6E, 0x80)
		return 0
	if c == 5:
		if w.ds8(0x50AD58) & 0x40 or v & 0x80:
			return 0
		w.set_ds8(0x50AD6E, v | 0x80)
		var r5 := radio_scene(w, hooks, m19_scene(sign, spk, 2) + [["say", 0xBB, 0x1A]])
		if r5:
			return r5
		hooks.flight.radio_say(0xBC, [], 0xB)               # (its result unchecked)
		hooks.flight.radio_close(-1)
		return 0
	if c == 6:
		var r6 := radio_scene(w, hooks, m19_scene(sign, spk, 2))
		if r6:
			return r6
		var n6 := 0
		for j in 16:
			var m := g(w, 0x14, 6 + j)
			if m == 0xFF:
				continue
			var f := w.ub(m, 0)
			if w.ub(m, 0xD) and not f & 1 and f & 4 and f & 8 and f & 0x10:
				n6 += 1
		if n6 >= 2:
			hooks.flight.radio_say(0xBD, [], 0x1A)
			ds_or(w, 0x50AD6E, 0x40)
		else:
			hooks.flight.radio_say(0xBE, [], 0x1A)
		hooks.flight.radio_close(-1)
		ds_or(w, 0x50AD6E, 1)
		if not w.ds8(0x50AD6F) & 0xF0:
			m19_send(w)
			w.set_ds8(0x50AD6F, w.ds8(0x50AD6F) & 0xF | 0x10)
	return 0


static func m19_speaker(w: Pd2World, grp: int) -> int:
	if w.crew[16 + 5] == grp:
		return 10
	if w.crew[16 * 16 + 5] == grp:
		return 0xC
	return 0xD


static func m19_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
		if not w.ds8(0x50AD6E) & 1:
			var grp := 0 if g(w, 0, 5) else 2
			var spk := m19_speaker(w, grp)
			var sign := m19_sign(w, grp)
			var r1 := m19_story(w, hooks, sign, spk)
			if r1:
				return r1
			if w.ds8(0x50AD6E) & 0x3E in [8, 10]:
				var v := w.ds8(0x50AD8D)
				if v & 0xF < 0xF:
					v = v ^ (v + 1 ^ v) & 0xF
					w.set_ds8(0x50AD8D, v)
				if v & 0xF >= 3 and not w.ds8(0x50AD8C) & 0x80:
					var r2 := radio_scene(w, hooks, m19_scene(sign, spk, 2) + [["say", 0xBF, 0x1A],
							["say", 0xC0 + (w.ds8(0x50AD54) >> 6 & 1), 0xB], ["say", 0xC2, 0x1A], ["say", 0xC3, 0xB],
							["face", 8, 0x1A, 0], ["say", 0xC4, 0x1A], ["say", 0xC5, 0xB, [sign]], ["close"]])
					if r2:
						return r2
					ds_or(w, 0x50AD8C, 0x80)
					if not w.ds8(0x50AD8D) & 0xF0:
						m19_send(w)
						w.set_ds8(0x50AD8D, w.ds8(0x50AD8D) & 0xF | 0x10)
			if not w.ds8(0x50AD6E) & 0x80:
				var a := w.ds8(0x50AD74)
				var b := w.ds8(0x50AD75)
				var msg := 0
				if a & 0x40 and not b & 0xF:
					w.set_ds8(0x50AD75, b & 0xF1 | 1)
					msg = 0xC6
				elif a & 0x80 and not b & 0xF0:
					w.set_ds8(0x50AD75, b & 0xF | 0x10)
					msg = 0xC7
				if msg:
					var r3 := radio_scene(w, hooks, m19_scene(sign, spk, 2) + [["say", msg, 0x1A], ["say", 0xC5, 0xB, [sign]], ["close"]])
					if r3:
						return r3
		for pr in [[6, 0x15], [8, 0x16]]:
			if Flight.group_alive(w, pr[1]):
				m19_skirmish(w, rng, pr[0], pr[1])
		if not Flight.group_alive(w, 0x15) and not w.ds8(0x50AD72) & 0x40:
			ds_or(w, 0x50AD72, 0x40)
		if not Flight.group_alive(w, 0x16) and not w.ds8(0x50AD72) & 0x80:
			ds_or(w, 0x50AD72, 0x80)
	elif stage == 1:
		for k in 254:
			if w.ub(k, 0x36) or not w.ub(k, 0xD) or w.ub(k, 0) & 1:
				continue
			var x := w.sb(k, 9)
			var y := w.sb(k, 10)
			if x != 1 and y != 0x46:
				continue
			var r4 := hooks.scroll(x, y)
			if r4 in AI_ABORT:
				return r4
			r4 = hooks.dialog(0xAA, [w.ucrew(k, 0)], 2)
			if r4 in AI_ABORT:
				return r4
			if r4 == 0:
				var c := w.ub(k, 0x34)
				if c != 0xFF:
					w.setb(c, 0x33, 0xFF)
					Action.take_off_map(w, c)
					w.setb(k, 0x34, 0xFF)
				Action.take_off_map(w, k)
				if w.ub(k, 0xC) == 0x1D:
					w.mem_write(0x506734 + 16 * w.sb(k, 0xB) + 4, w.ds8(0x50AD92) + 2)
		var players := 0
		for k in 254:
			var f := w.ub(k, 0)
			if w.ub(k, 0x36) == 0 and f & 4 and f & 8 and w.ub(k, 9) != 0xFF and w.ub(k, 0xD) and not f & 1:
				players += 1
		if not players:
			w.set_ds8(0x50ADF2, m19_end_code(w, rng, 1))
			return 0
		if not w.ds8(0x50AD70) & 1:
			var t := w.mission_turn & 0xFFFF
			var grp: int = {10: 0x1E, 7: 0x1F, 4: 0x20}.get(t, -1)
			if grp != -1:
				set_g(w, grp, 2, g(w, grp, 2) & 0xDF | 0x10)
				for f in [0x16, 0x18]:
					set_g(w, grp, f, 5)
				for f in [0x17, 0x19]:
					set_g(w, grp, f, 0xB)
				set_g(w, grp, 0x1A, 4)
				set_g(w, grp, 0x1B, 0xB)
				set_g(w, grp, 0x1C, 10 if t == 4 else 0x28)
				set_g(w, grp, 0x22, 0)
				if t == 10:
					ds_or(w, 0x50AD70, 1)
				elif t == 4:
					ds_or(w, 0x50AD70, 0x40)
		for pr in [[0x15, 6], [0x16, 8]]:
			if Flight.group_alive(w, pr[1]):
				m19_skirmish(w, rng, pr[0], pr[1])
		for pr in [[6, 0x15, 0x40], [8, 0x16, 0x80]]:
			if not Flight.group_alive(w, pr[0]) and not w.ds8(0x50AD74) & pr[2]:
				set_g(w, pr[1], 2, g(w, pr[1], 2) & 0xDF | 0x10)
				Ai.group_retarget(w, pr[1], cx, cy)
				ds_or(w, 0x50AD74, pr[2])
	if w.ds8(0x50AD4E) & 1:
		return 0
	if w.map_chg.size() <= 10:
		return 0x10000
	var side := 3 if w.sb(0x28, 0x36) >= 3 else 0
	var data: PackedByteArray = w.map_chg[10]
	for j in data.size() >> 1:
		Action.lay_mine(w, data[2 * j], data[2 * j + 1], side)
	group_scan(w)
	for grp in [0, 2]:
		for f in [0x1A, 0x16, 0x18]:
			set_g(w, grp, f, cx)
		for f in [0x1B, 0x17, 0x19]:
			set_g(w, grp, f, cy)
		set_g(w, grp, 0x1C, 0)
		set_g(w, grp, 0x22, 0)
		set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x20)
	for gt in [[0, 0x51D6D8], [2, 0x51D748]]:
		var grp: int = gt[0]
		var t: int = gt[1]
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				w.setb(m, 9, w.mem8(t))
				w.setb(m, 10, w.mem8(t + 2))
				w.setb(m, 0, w.ub(m, 0) | 8)
				t += 4
	var g0 := 0 if g(w, 0, 5) else 2
	var spk0 := m19_speaker(w, g0)
	var sign0 := m19_sign(w, g0)
	var r5 := radio_scene(w, hooks, [["face", spk0, 10, null], ["say", 0xF2, 10, [sign0]], ["face", 9, 0x1B, 0],
			["face", 0x10, 0x1B, 1], ["say", 0xF3, 0x1B], ["say", 0xA5, 10, [sign0]], ["close", 1],
			["say", 0xF4, 10], ["close"]])
	if r5:
		return r5
	ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH mission 10 (script 21, DASH chunk 10: the enemy base, its gates, the exchange, the talks; rules.m21_*)

const M21_GATES := 0x51E700
const M21_TILES := [[0x3C, 0x10, 0xDC], [0x3D, 0x10, 0xDD], [0x3E, 0x10, 0xDE], [0x3C, 0x11, 0xDF], [0x3D, 0x11, 0xE0],
		[0x3E, 0x11, 0xE1], [0x3C, 0x12, 0xE2], [0x3D, 0x12, 0xE7], [0x3E, 0x12, 0xE3], [0x3C, 0x13, 0xDF],
		[0x3D, 0x13, 0xE0], [0x3E, 0x13, 0xE1], [0x3C, 0x14, 0xE4], [0x3D, 0x14, 0xE5], [0x3E, 0x14, 0xE6]]


static func m21_gate_total(w: Pd2World) -> int:
	var t := 0x210
	for i in 16:
		t += (w.ds8(0x50AD50 + 2 * i) >> 1 & 0x1F) - 0x1E
	return t


static func m21_enemies(w: Pd2World) -> int:
	var n := 0
	for k in range(40, 216):
		var f := w.ub(k, 0)
		if not f & 1 and f & 4 and f & 8:
			n += 1
	return n


static func m21_speaker(w: Pd2World, grp: int) -> int:
	if w.crew[16 + 5] == grp:
		return 10
	if w.crew[16 * 16 + 5] == grp:
		return 0xC
	var c := 0x10
	for j in 16:
		var m := g(w, grp, 6 + j)
		if m != 0xFF:
			c = mini(c, Pd2World.s8(table_byte(w, 55 * m + 0xB)))
	return 0xD if c < 0x10 else 0xF


static func m21_spk_of(c: int) -> int:
	return 10 if c == 1 else 0xC if c == 0x10 else 0xD if c <= 0xF else 0xF


static func m21_gate(w: Pd2World, i: int) -> Vector2i:
	return Vector2i(static_s16(w, M21_GATES + 4 * i), static_s16(w, M21_GATES + 4 * i + 2))


static func m21_put(w: Pd2World, u: int, x: int, y: int) -> bool:
	var j := Pd2World.s8(x & 0xFF) + 72 * Pd2World.s8(y & 0xFF)
	if j < 0 or j >= 72 * 72:
		w.fault = "0x46ECB0 outside the layer"
		return false
	w.O[j] = (u + 1) & 0xFF
	return true


static func m21_copy_unit(w: Pd2World, dst: int, src: int) -> void:
	var rec := w.units.slice(55 * src, 55 * src + 55)
	for i in 55:
		w.units[55 * dst + i] = rec[i]


static func m21_respawn(w: Pd2World, rng: Pd2Random) -> void:
	for k in range(40, 200):
		var f := w.ub(k, 0)
		if f & 0xC and not f & 1:
			continue
		var held := 0
		var spent := 0
		for i in 16:
			if w.ds8(0x50AD50 + 2 * i) & 0x3E == 0x3C:
				spent += 1
			else:
				var p := m21_gate(w, i)
				var o := occupant_raw(w, p.x, p.y)
				if o != -1 and table_byte(w, 55 * o + 0x36) == 0:
					held += 1
		var gi := 1
		var step := 1
		if held + spent <= 5:
			gi = (w.mission_turn & 1) + 1
			step = 2
		var p := Vector2i()
		while gi < 0x11:
			p = m21_gate(w, gi - 1)
			if w.ds8(0x50AD4E + 2 * gi) & 0x3E < 0x3C and occupant_raw(w, p.x, p.y) == -1:
				break
			gi += step
		if gi >= 0x11:
			return
		var c := w.ds8(0x50AD4E + 2 * gi) & 0x3E
		if occupant_raw(w, p.x - 2, p.y) == -1:
			var t := (0xF2 if c >= 0x32 else 0xE9 if c >= 0x1E else 0xE0) + (rng.r16(3) & 0xFFFF)
			m21_copy_unit(w, k, t)
			w.setb(k, 3, 0x22)
			w.setb(k, 7, p.x - 2)
			w.setb(k, 8, p.y)
		else:
			var t2 := (0xEF if c >= 0x32 else 0xE6 if c >= 0x1E else 0xDD) + (rng.r16(9) & 0xFFFF)
			m21_copy_unit(w, k, t2)
			w.setb(k, 3, 0x88 if w.ub(k, 0xC) in [0xE, 0x13] else 0x11)
			var n := rng.r16(8) & 0xFF
			w.setb(k, 7, 0)
			w.setb(k, 8, 0)
			var v := w.ub(k, 4)
			w.setb(k, 4, (v ^ n) & 0xF ^ v)
		w.setb(k, 0, w.ub(k, 0) | 0xC)
		w.setb(k, 10, p.y)
		w.setb(k, 9, p.x)
		if not m21_put(w, k, p.x, p.y):
			return
		ds_count_up(w, 0x50AD4E + 2 * gi)


static func m21_stage0_head(w: Pd2World, hooks: Hooks, sign3: Array) -> int:
	w.mission_turn = (w.mission_turn + 1) & 0xFFFF
	if not w.ds8(0x50AD7E) & 0x80:
		for s in 5:
			if w.ds8(0x50AD72 + 2 * s) & 0x40:
				ds_or(w, 0x50AD7E, 0x40)
		ds_or(w, 0x50AD7E, 0x80)
	if w.ds8(0x50AD7E) & 1 or not Flight.group_alive(w, 4):
		return 0
	var c := 0x40
	for j in 16:
		var m := g(w, 4, 6 + j)
		if m != 0xFF:
			c = mini(c, Pd2World.s8(table_byte(w, 55 * m + 0xB)))
	var spk := m21_spk_of(c)
	var t := w.mission_turn & 0xFFFF
	var steps := []
	if t == 4:
		steps = [["face", 0x10, 0x2A, 0], ["say", 0xB9, 0x2A, [sign3]], ["face", spk, 0xB, null], ["say", 0xBA, 0xB, [sign3]],
				["face", 2, 0x2A, 1], ["say", 0xBB, 0x2A], ["say", 0xBC, 0x2A], ["face", 7, 0xB, null], ["say", 0xBD, 0xB],
				["say", 0xBE, 0x2A, [sign3]], ["face", spk, 0xB, null], ["say", 0xB7, 0xB, [sign3]], ["close"]]
	elif t == 0xC:
		ds_or(w, 0x50AD7E, 1)
		steps = [["face", 0x10, 0x2A, 0], ["say", 0xBF, 0x2A], ["face", 7, 0xB, null], ["say", 0xC0, 0xB], ["say", 0xC1, 0x2A],
				["say", 0xC2, 0xB], ["say", 0xC3, 0x2A], ["face", 1, 0x2A, 1], ["say", 0xB9, 0x2A, [sign3]],
				["face", spk, 0xB, null], ["say", 0xBA, 0xB, [sign3]], ["face", 2, 0x2A, 1], ["say", 0xC4, 0x2A],
				["say", 0xC5, 0x2A], ["say", 0xC6, 0xB], ["say", 0xC7, 0x2A], ["say", 0xC8, 0x2A], ["say", 0xB7, 0xB, [sign3]], ["close"]]
	else:
		return 0
	return radio_scene(w, hooks, steps)


static func m21_exchange(w: Pd2World, hooks: Hooks) -> int:
	w.set_ds8(0x50AD88, w.ds8(0x50AD88) & 0xBF)
	var first := -999
	for s in 5:
		var a := 0x50AD72 + 2 * s
		var b := a + 1
		var A := w.ds8(a)
		if not A & 0x40:
			continue
		var u := A >> 1 & 0x1F
		if not A & 0x80:
			if w.ub(u, 10) != 0x46:
				continue
			var r0 := hooks.dialog(0x106, [w.ucrew(u, 0)], 2)
			if r0 in AI_ABORT:
				return r0
			if r0:
				continue
			Action.take_off_map(w, u)
			var c := w.ub(u, 0xB)
			var t := hooks.clock_pick(5)
			m21_copy_unit(w, u, 0xF8 + t)
			w.setb(u, 0xB, c)
			w.setb(u, 0x36, 0)
			w.setb(u, 0, w.ub(u, 0) & 0xF7 | 4)
			w.mem_write(0x506734 + 16 * Pd2World.s8(c) + 4, 0)
			ds_or(w, a, 0x80)
			w.set_ds8(b, w.ds8(b) & 0xF5 | 5)
			continue
		var B := w.ds8(b)
		if B & 0xF and not w.ds8(0x50AD89) & 0xF0 and B & 0xF0 == 0x10:
			w.set_ds8(b, B ^ ((B - 1) ^ B) & 0xF)
		if w.ds8(b) & 0xF:
			continue
		for i in 5:
			var x := static_s16(w, 0x51E7A0 + 4 * i)
			var y := static_s16(w, 0x51E7A2 + 4 * i)
			if occupant_raw(w, x, y) == -1:
				w.setb(u, 0, w.ub(u, 0) | 8)
				w.setb(u, 9, x)
				w.setb(u, 10, y)
				if not m21_put(w, u, x, y):
					return 0
				w.set_ds8(a, w.ds8(a) & 0xBF)
				if first == -999:
					first = w.sb(u, 0xB)
				break
	if first == -999:
		return 0
	var spk := m21_spk_of(first)
	var res := radio_scene(w, hooks, [["face", 0x10, 0x2A, 0], ["say", 0xC9, 0x2A], ["close", 2], ["face", spk, 0x1B, 0],
			["face", 0xC, 0x1B, 1], ["say", 0xCA if not w.ds8(0x50AD88) & 0x3E else 0xC0, 0x1B],
			["close", 1], ["face", 2, 0x2A, 1], ["say", 0xCB, 0x2A]])
	if res:
		return res
	var n := 0
	var v := w.ds8(0x50AD89) & 0xF
	w.set_ds8(0x50AD89, v)
	for s in 5:
		var A2 := w.ds8(0x50AD72 + 2 * s)
		var B2 := w.ds8(0x50AD73 + 2 * s)
		if not B2 & 0xF and A2 & 0x40 and A2 & 0x80:
			v = v & 0xF | 0x10
			n += 1
			w.set_ds8(0x50AD89, v)
	if v & 0xF0 == 0x10:
		res = radio_scene(w, hooks, [["say", 0xCC, 0x2A, [n]], ["close", 2], ["face", 7, 0x1B, 0], ["say", 0xCD, 0x1B],
				["close", 1], ["face", 2, 0x2A, 1], ["say", 0xCE, 0x2A]])
		if res:
			return res
	hooks.flight.radio_close(1)
	res = radio_scene(w, hooks, [["say", 0xCF, 0x2A]])
	if res:
		return res
	if not w.ds8(0x50AD88) & 0x3E:
		res = radio_scene(w, hooks, [["face", 7, 0xB, null], ["say", 0xD0, 0xB], ["face", spk, 0x2A, 0], ["say", 0xD1, 0x2A],
				["close", 2], ["face", 0x10, 0x1A, 0], ["say", 0xD2, 0x1A], ["face", 0xD, 0x1A, 1],
				["face", spk, 0xB, null], ["say", 0xD3, 0xB], ["close", 0]])
		if res:
			return res
		w.set_ds8(0x50AD88, w.ds8(0x50AD88) & 0xC3 | 2)
	else:
		res = radio_scene(w, hooks, [["say", 0xD2, 0x2A], ["close", 2], ["face", spk, 0x1A, 0], ["face", 0xD, 0x1A, 1],
				["say", 0xD3, 0x1A], ["close", 1]])
		if res:
			return res
	res = radio_scene(w, hooks, [["face", 4, 0x3A, null], ["say", 0xD4, 0x3A], ["close"]])
	if res:
		return res
	ds_or(w, 0x50AD88, 0x40)
	return 0


static func m21_return(w: Pd2World, hooks: Hooks, sign3: Array) -> int:
	w.set_ds8(0x50AD89, w.ds8(0x50AD89) & 0xF0)
	var fresh := 0
	var counting := 0
	var first := -1
	var dl := 0
	for s in 5:
		var a := 0x50AD72 + 2 * s
		var A := w.ds8(a)
		var B := w.ds8(a + 1)
		if A & 0x80 and B & 0xF == 5 and not B & 0xF0:
			fresh += 1
		if A & 0x40 and not A & 0x80:
			var v := w.ds8(0x50AD89)
			w.set_ds8(0x50AD89, v ^ (v + 1 ^ v) & 0xF)
			dl = w.ds8(0x50AD89)
			if first == -1:
				first = Pd2World.s8(table_byte(w, 55 * (A >> 1 & 0x1F) + 0xB))
		else:
			dl = w.ds8(0x50AD89)
		if A & 0x40 and A & 0x80 and B & 0xF0 == 0x10:
			counting += 1
	if fresh <= 0 or counting:
		return 0
	var res := 0
	if not dl & 0xF:
		res = radio_scene(w, hooks, [["face", 0x10, 0x2A, 0], ["face", 1, 0x2A, 1], ["say", 0xD5, 0x2A], ["face", 7, 0xB, null],
				["say", 0xD6, 0xB], ["say", 0xD7, 0x2A], ["say", 0xD8, 0x2A], ["face", 2, 0x2A, 1], ["say", 0xD8, 0x2A]])
		if res:
			return res
		ds_or(w, 0x50AD88, 1)
	else:
		var spk := m21_spk_of(first)
		res = radio_scene(w, hooks, [["face", 0x10, 0x2A, 0], ["face", 1, 0x2A, 1], ["say", 0xDA, 0x2A, [fresh]],
				["face", 7, 0xB, null], ["say", 0xDB, 0xB], ["say", 0xD7, 0x2A], ["say", 0xB9, 0x2A, [sign3]],
				["face", spk, 0xB, null], ["say", 0xBA, 0xB, [sign3]], ["say", 0xDC, 0x2A],
				["say", 0xDD, 0x2A], ["say", 0xDE, 0x2A], ["say", 0xB7, 0xB, [sign3]], ["close", 0],
				["say", 0xDF, 0x2A], ["face", 2, 0x2A, 1], ["say", 0xD9, 0x2A]])
		if res:
			return res
	for s in 5:
		var a2 := 0x50AD72 + 2 * s
		var B3 := w.ds8(a2 + 1)
		if w.ds8(a2) & 0x80 and B3 & 0xF == 5 and not B3 & 0xF0:
			w.set_ds8(a2 + 1, B3 & 0xF | 0x10)
	hooks.flight.radio_close(-1)
	return 0


## returns 0, an abort code or 1 (the deal: the mission is over)
static func m21_talks(w: Pd2World, hooks: Hooks) -> int:
	var v := w.ds8(0x50AD82)
	if v & 1 or not v & 0x40 or v & 0x3E == 0x3E:
		return 0
	var u := v >> 1 & 0x1F
	var c := w.sb(u, 0xB)
	var spk := m21_spk_of(c)
	var res := hooks.dialog(0xA3, [w.mem8(0x506734 + 16 * c)], 2)
	if res in AI_ABORT:
		return res
	if res:
		w.setb(u, 0x36, 0)
		w.set_ds8(0x50AD82, w.ds8(0x50AD82) & 0xBF | 0x3E)
		return 0
	var b := w.ds8(0x50AD83)
	b = b ^ (b + 1 ^ b) & 0xF
	w.set_ds8(0x50AD83, b)
	var n := b & 0xF
	var sg := ["exe", static_s32(w, 0x51F218 + 4 * (b >> 5)) & 0xFFFFFFFF]
	var head := [["face", spk, 0xB, null], ["say", 0xF3, 0xB, [sg, c]]]
	if n >= 1 and n <= 4:
		return radio_scene(w, hooks, head + [["say", 0xE3, 0xB], ["face", 6, 0x3A, null], ["say", 0xE4, 0x3A], ["say", 0xE5, 0x3A],
				["say", 0xE6, 0xB, [sg, c]], ["close"]])
	if n == 5:
		res = radio_scene(w, hooks, head + [["say", 0xE7, 0xB], ["close", 0], ["face", 6, 0x3A, null], ["say", 0xE4, 0x3A],
				["say", 0xEA, 0x3A, [sg, c, sg, c]]])
		if res:
			return res
		if Pd2World.s8(w.mem8(0x506734 + 16 * c + 0xA)) >= 8:
			return radio_scene(w, hooks, [["face", spk, 0xB, null], ["say", 0xEB, 0xB], ["say", 0xEC, 0x3A, [sg, c]], ["close"]])
		res = radio_scene(w, hooks, [["face", spk, 0xB, null], ["say", 0xED, 0xB], ["say", 0xEE, 0x3A]])
		if res:
			return res
		w.set_ds8(0x50AD83, w.ds8(0x50AD83) & 0xF4 | 4)
		w.setb(u, 0x36, 0)
		ds_or(w, 0x50AD82, 0x3E)
		hooks.flight.radio_close(-1)
		return 0
	if n >= 6 and n <= 8:
		return radio_scene(w, hooks, head + [["say", 0xEF, 0xB], ["face", 6, 0x3A, null], ["say", 0xE4, 0x3A],
				["say", 0xF0, 0x3A], ["say", 0xE6, 0xB, [sg, c]], ["close"]])
	if n == 9:
		return radio_scene(w, hooks, head + [["say", 0xF1, 0xB], ["face", 6, 0x3A, null], ["say", 0xF2, 0x3A], ["close"]])
	if n == 10:
		res = radio_scene(w, hooks, head + [["say", 0xF4, 0xB], ["face", 6, 0x2A, 1], ["say", 0xE4, 0x2A], ["say", 0xF5, 0x2A, [sg, c]]])
		if res:
			return res
		res = hooks.dialog(0x10A, [], 2)
		if res in AI_ABORT:
			return res
		if res == 0:
			res = radio_scene(w, hooks, [["say", 0xF6, 0xB], ["say", 0xE0, 0x2A], ["say", 0xE1, 0x2A], ["close", 0], ["say", 0xE2, 0x3B]])
			if res:
				return res
			w.set_ds8(0x50ADF2, 0x80)
			hooks.flight.radio_close(-1)
			m21_fates(w)
			return 1
		res = radio_scene(w, hooks, [["say", 0xF7, 0xB, [sg, c]], ["say", 0xF8, 0x2A], ["close"]])
		if res:
			return res
		ds_or(w, 0x50AD82, 1)
		w.setb(u, 0x36, 0)
	return 0


static func m21_tiles(w: Pd2World, hooks: Hooks) -> int:
	for t in M21_TILES:
		set_height_tile(w, t[0], t[1], t[2], -1)
	for t in M21_TILES:
		var res := hooks.redraw_hex(t[0], t[1])
		if res == 0x10000 or res == 0x20000:
			return res
	return 0


static func m21_fates(w: Pd2World) -> void:
	var t := Flight.s16(w.ds16(0x50AD8E))
	for c in 64:
		if w.crew[16 * c + 4] == ((t + 1) & 0xFFFFFFFF):
			w.crew[16 * c + 4] = 0
	for k in 254:
		if w.sb(k, 0x36) >= 3 or not w.ub(k, 0) & 4 or not w.ub(k, 0xC) in [7, 0xC]:
			continue
		for q in 254:
			if w.sb(q, 0x36) < 3 and w.ub(q, 0) & 4 and w.ub(q, 0x33) == k and w.ub(q, 0x34) == k:
				if w.ub(k, 0) & 1:
					w.setb(q, 0, w.ub(q, 0) | 1)
					w.setb(q, 0xD, 0)
				elif w.ub(q, 0xD) == 0:
					w.setb(q, 0, w.ub(q, 0) | 1)
	for k in 40:
		if w.sb(k, 0x36) < 2 and w.ub(k, 0xC) == 0x1D:
			w.mem_write(0x506734 + 16 * w.sb(k, 0xB) + 4, w.ds8(0x50AD8E) - 2)
			w.setb(k, 0, w.ub(k, 0) | 1)


static func m21_scenario(w: Pd2World) -> void:
	for k in 254:
		if w.sb(k, 0x36) < 2 and w.ub(k, 0xC) == 0x1D:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
	m21_fates(w)
	w.set_ds8(0x50ADF2, 0x82)


static func m21_load(w: Pd2World) -> void:
	static_copy(w, 0x51E6D0, 0x51E6E8, 20)
	static_copy(w, 0x51E700, 0x51E750, 76)
	static_copy(w, 0x51E7A0, 0x51E7B8, 20)
	static_copy(w, 0x51E7D0, 0x51E808, 52)


static func m21_init(w: Pd2World) -> int:
	for p in [[0x50AD9B, 8], [0x50AD95, 5], [0x50AD97, 5], [0x50AD9F, 9], [0x50AD99, 0], [0x50AD9D, 0],
			[0x50ADA1, 0], [0x50ADA3, 10], [0x50ADA5, 0], [0x50ADA7, 0], [0x50ADA9, 0], [0x50ADAB, 0],
			[0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x524380 + i)
		w.ds[0xD1 + i] = w.mem8(0x51E6A8 + i)
	set_506651(w, 0x71)
	var n := owned_ammo(w, 0xC)
	if n & 0xFF < 0xF:
		w.mem_write(0x5066E0, w.mem8(0x5066E0) + 0xF - n)
	return 0


static func m21_drop(w: Pd2World, grp: int) -> void:
	for j in 16:
		var m := g(w, grp, 6 + j)
		if m != 0xFF and w.mem8(0x506734 + 16 * Pd2World.s8(table_byte(w, 55 * m + 0xB)) + 3):
			Action.group_drop_player(w, grp, m)


static func m21_objective(w: Pd2World) -> int:
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	for grp: int in [0, 2]:
		if g(w, grp, 0x21) & 0xF == 3:
			set_g(w, grp, 3, g(w, grp, 3) | 1)
		else:
			set_g(w, grp, 3, g(w, grp, 3) & 0xFE)
			m21_drop(w, grp)
	var a := g(w, 0, 0x21) & 0xF
	var b := g(w, 2, 0x21) & 0xF
	if a == 0 and b == 0:
		return 0x112
	if a == 4 and b == 4:
		return 0x113
	if a == 3:
		set_g(w, 0, 0x16, 0xFF)
		set_g(w, 0, 0x17, 0xFF)
		set_g(w, 0, 3, g(w, 0, 3) | 1)
	else:
		set_g(w, 0, 3, g(w, 0, 3) & 0xFE)
		m21_drop(w, 0)
		set_g(w, 0, 0x16, cx)
		set_g(w, 0, 0x19, cy)
		set_g(w, 0, 0x17, cy)
	if g(w, 2, 0x21) & 0xF == 3:
		for f in [0x18, 0x16, 0x19, 0x17]:
			set_g(w, 2, f, 0xFF)
		set_g(w, 2, 3, g(w, 2, 3) | 1)
		return -1
	set_g(w, 2, 3, g(w, 2, 3) & 0xFE)
	m21_drop(w, 2)
	set_g(w, 2, 0x18, cx)
	set_g(w, 2, 0x16, cx)
	set_g(w, 2, 0x19, cy)
	set_g(w, 2, 0x17, cy)
	return -1


static func m21_deploy(w: Pd2World, hooks: Hooks) -> int:
	var ok := 1
	var k := 0
	var bad := false
	for grp in range(12, 20):
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m == 0xFF:
				continue
			var t := g(w, grp, 0x21) & 0xF0
			if table_byte(w, 55 * m + 0xC) in [0xC, 7]:
				if t == 0x30 or t == 0x40:
					bad = true
					var r0 := hooks.end_dialog(0x128, g(w, grp, 1))
					if r0 in [-100, -101, -102]:
						return DEPLOY_RESULT[r0]
					ok = 0
				k += 1
			elif t == 0x60:
				bad = true
				var r1 := hooks.end_dialog(0x128, g(w, grp, 1))
				if r1 in [-100, -101, -102]:
					return DEPLOY_RESULT[r1]
				ok = 0
	if bad:
		ok = 0
	if not k:
		var r2 := hooks.end_dialog(0x127)
		if r2 in [-100, -101, -102]:
			return DEPLOY_RESULT[r2]
		ok = 0
	var a := g(w, 0, 0x21) & 0xF
	var b := g(w, 2, 0x21) & 0xF
	if a == 0 and b == 0:
		var r3 := hooks.end_dialog(0x134)
		if r3 in [-100, -101, -102]:
			return DEPLOY_RESULT[r3]
		ok = 0
	if a == 4 and b == 4:
		return DEPLOY_RESULT.get(hooks.end_dialog(0x135), 0)
	return ok


static func m21_pick(w: Pd2World, u: int, live: int, hooks: Hooks) -> Array:
	var found := []
	for p in Ai.spiral(w.sb(u, 9), w.sb(u, 10), 2):
		var o := occupant_raw(w, p.x, p.y)
		if w.fault != "":
			return [0, -1]
		if o != -1 and table_byte(w, 55 * o + 0xC) in [7, 0xC]:
			found.append(o)
	if found.is_empty():
		return [-1, -1]
	if found.size() == 1:
		return [0, found[0]]
	if not live:
		return [0, -1]
	for o in found:
		set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o + 9)), Pd2World.s8(table_byte(w, 55 * o + 10)))
	var r0 := hooks.scroll(w.sb(u, 9), w.sb(u, 10))
	if r0 in AI_ABORT:
		return [r0, -1]
	var t := -1
	while true:
		var c: Variant = hooks.click(2)
		if c is int and c in AI_ABORT:
			return [c, -1]
		if c is int and c == -2:
			clear_target_marks(w)
			return [-2, -1]
		var o := occupant_raw(w, c.x, c.y)
		if o == -1:
			continue
		clear_target_marks(w)
		set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o + 9)), Pd2World.s8(table_byte(w, 55 * o + 10)))
		if table_byte(w, 55 * o + 0xC) == 7 and m16_carried(w, o) > 3:
			var r1 := hooks.message(0x107)
			if r1 in AI_ABORT:
				return [r1, -1]
		var r2 := hooks.box(0x108, [], 1)
		if r2 in AI_ABORT:
			return [r2, -1]
		if r2 == 1:
			t = o
			break
		for o2 in found:
			set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o2 + 9)), Pd2World.s8(table_byte(w, 55 * o2 + 10)))
	clear_target_marks(w)
	return [0, t]


static func m21_menu(w: Pd2World, u: int) -> Array:
	var pk := m21_pick(w, u, 0, Hooks.new())
	if pk[0] in AI_ABORT:
		return [pk[0], -1]
	if pk[0] >= 0 and Flight._machine_class(w, w.sb(u, 0xC)) == 0:
		return [1, 0x51E848]
	return [1, 0x51E858]


static func m21_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var pk := m21_pick(w, u, 1, hooks)
	var res: int = pk[0]
	if res in AI_ABORT:
		return res
	var t: int = pk[1]
	if res < 0 or Flight._machine_class(w, w.sb(u, 0xC)) != 0:
		if res == -2:
			return 0
		var ap := w.ub(u, 0xE)
		if Pd2World.s8(ap) < 10:
			return m15_line_code(hooks.line(0x1E))
		w.setb(u, 0xE, ap - 10)
		var x := w.sb(u, 9)
		var y := w.sb(u, 10)
		var i := -1
		for j in 19:
			if m21_gate(w, j) == Vector2i(x, y):
				i = j
				break
		var msg := 0
		if i >= 0 and i < 16:
			var v := w.ds8(0x50AD50 + 2 * i)
			if v & 0x3E != 0x3C:
				var r0 := hooks.message(0x102, [0x1E - (v >> 1 & 0x1F)])
				return r0 if r0 in AI_ABORT else 0
			msg = 0x103
		elif i < 0:
			if (w.ds8(0x50AD70) & 0x80 and x == 0x3D and y == 0x12 and w.ds8(0x50AD82) & 0x3E == 0x3E
					and not w.ds8(0x50AD82) & 1):
				var r1 := hooks.dialog(0x104, [], 2)
				if r1 in AI_ABORT:
					return r1
				if r1 == 0:
					w.setb(u, 0x36, 1)
					w.set_ds8(0x50AD82, (u & 0x1F) << 1 | w.ds8(0x50AD82) & 0xC1 | 0x40)
					w.set_ds8(0x50AD83, (w.ucrew(u, 5) << 4 | w.ds8(0x50AD83) & 0xF) & 0xFF)
				w.setb(u, 0xE, w.ub(u, 0xE) + 10)
				return 0
			w.setb(u, 0xE, ap)
			var r2 := hooks.message(0x105)
			return r2 if r2 in AI_ABORT else 0
		elif w.ds8(0x50AD70) & 0x40:
			var b := w.ds8(0x50AD71)
			if b & 0xF < 0xF:
				w.set_ds8(0x50AD71, b ^ (b + 1 ^ b) & 0xF)
			if w.ds8(0x50AD71) & 0xF == 0xF and not w.ds8(0x50AD70) & 0x80:
				var r3 := hooks.dialog(0xA4, [], 2)
				if r3 in AI_ABORT:
					return r3
				if r3:
					return 0
				ds_or(w, 0x50AD70, 0x80)
				var r4 := m21_tiles(w, hooks)
				if r4:
					return r4
				ds_or(w, 0x50AD82, 0x3E)
				msg = 0xA5
			else:
				msg = 0xA6
		else:
			var b2 := w.ds8(0x50AD71)
			if b2 & 0xF > 3:
				if b2 & 0xF != 4:
					return 0
				ds_or(w, 0x50AD70, 0x40)
				w.set_ds8(0x50AD71, b2 ^ (b2 + 1 ^ b2) & 0xF)
				var r5 := hooks.message(0xA8)
				if r5 in AI_ABORT:
					return r5
				var c := Pd2World.s8(table_byte(w, 55 * (w.ds8(0x50AD82) >> 1 & 0x1F) + 0xB))
				var spk := 10 if c == 1 else 0xC if c == 0x10 else 0xD if c < 0x10 else 0xF
				var sign := ["sign", g(w, w.ucrew(u, 5), 1)]
				var cu := w.sb(u, 0xB)
				return radio_scene(w, hooks, [["face", spk, 10, null], ["say", 0xA9, 10, [sign, cu]], ["face", 6, 0x3B, null],
						["say", 0xE4, 0x3B], ["say", 0xAA, 0x3B, [sign, cu]], ["say", 0xE6, 10, [sign, cu]], ["close"]])
			msg = 0xA7
			w.set_ds8(0x50AD71, b2 ^ (b2 + 1 ^ b2) & 0xF)
		var r6 := hooks.message(msg)
		return r6 if r6 in AI_ABORT else 0
	var n := m16_carried(w, t) if table_byte(w, 55 * t + 0xC) == 7 else 4
	if n < 4:
		var r7 := hooks.box(0x109, [], 0)
		if r7 in AI_ABORT:
			return r7
		if r7 == 0:
			return 0
		Action.take_off_map(w, u)
		w.setb(u, 0x34, t)
		w.setb(u, 0x33, t)
		return -1
	var who := Pd2World.s8(w.ucrew(u, 0))           # (both names: 0x4D3C65)
	var r8 := hooks.box(0x106, [["crew", who], ["family", who]], 0)
	if r8 in AI_ABORT:
		return r8
	if r8 == 0:
		return 0
	var ux := w.sb(u, 9)
	var uy := w.sb(u, 10)
	r8 = script_blast_open(w, hooks)
	if r8 in AI_ABORT:
		return r8
	r8 = hooks.blast_start(ux, uy)
	if r8 in AI_ABORT:
		return r8
	var bl := blast(w, hooks, ux, uy, false)
	if bl[0]:
		return bl[0]
	Action.take_off_map(w, u)
	r8 = hooks.blast_close()
	if r8 == 0x10000 or r8 == 0x20000:
		return r8
	w.setb(u, 0xD, 0)
	w.setb(u, 0x34, t)
	w.setb(u, 0x33, t)
	return -1


static func m21_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var p := Vector2i(w.sb(u, 9), w.sb(u, 10))
	for i in 16:
		if m21_gate(w, i) == p:
			return -1 if w.ds8(0x50AD50 + 2 * i) & 1 else i + 1
	return -1


static func m21_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var v := Pd2World.s8(w.mem8(0x50AC1F + 4 * i))
	if v > 0 and v < 0x11:
		var p := m21_gate(w, v - 1)
		set_height_tile(w, p.x, p.y, 2, -1)
		var res := hooks.redraw_hex(p.x, p.y)
		if res == 0x10000 or res == 0x20000:
			return res
		var a := 0x50AD4E + 2 * v
		w.set_ds8(a, w.ds8(a) & 0xFD | 0x3D)
	return 0


static func m21_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if w.ds8(0x50AD70) & 0x80:
		var r0 := m21_tiles(w, hooks)
		if r0:
			return r0
	for i in 16:
		if w.ds8(0x50AD50 + 2 * i) & 1:
			var p := m21_gate(w, i)
			set_height_tile(w, p.x, p.y, 2, -1)
			var res := hooks.redraw_hex(p.x, p.y)
			if res == 0x10000 or res == 0x20000:
				return res
	return 0


static func m21_speech(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var r0 := flight_turn(w, rng, hooks)
	if r0 in AI_ABORT:
		return r0
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	for grp: int in [0, 2, 4]:
		var bit := 1 << (grp / 2)
		if (Flight.s16(g(w, grp, 0x1D) | g(w, grp, 0x1E) << 8) > (w.mission_turn & 0xFFFF) or not g(w, grp, 5)
				or bit & (w.ds8(0x50AD8C) >> 1 & 0x1F) or not g(w, grp, 0x21) & 0xF0):
			continue
		var spk := m21_speaker(w, grp)
		var sign := ["sign", g(w, grp, 1)]
		var res := radio_scene(w, hooks, [["face", 6, 0x3B, null], ["say", 0xB6, 0x3B, [sign]], ["face", spk, 10, null],
				["say", 0xB7, 10, [sign]], ["say", 0xB8, 10], ["close"]])
		if res:
			return res
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				w.setb(m, 9, w.mem8(0x51E7D0 + 4 * j))
				w.setb(m, 10, w.mem8(0x51E7D2 + 4 * j))
		set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x20)
		for f in [0x1A, 0x18, 0x16]:
			set_g(w, grp, f, cx)
		for f in [0x1B, 0x19, 0x17]:
			set_g(w, grp, f, cy)
		ds_or(w, 0x50AD8C, (bit & 0x1F) << 1)
	return 0


static func m21_holding(w: Pd2World) -> int:
	for grp: int in [0, 2]:
		if Flight.group_alive(w, grp) and g(w, grp, 2) & 0x30 == 0x20:
			return grp
	return -1


static func m21_calls(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var grp := m21_holding(w)
	var res := 0
	if grp != -1:
		var spk := m21_speaker(w, grp)
		var sg := ["exe", static_s32(w, 0x51F218 + 4 * (grp / 2)) & 0xFFFFFFFF]
		var d := (w.mission_turn & 0xFFFF) - (w.ds8(0x50AD4E) >> 1 & 0x1F)
		var hq := [["face", 0x15, 10, null], ["say", 0xF9, 10, [sg]], ["face", spk, 0x2B, 0]]
		if d == 5:
			var blown := false
			for i in 16:
				if w.ds8(0x50AD50 + 2 * i) & 1:
					blown = true
			var steps := hq + [["say", 0xFA, 0x2B], ["say", 0xFB, 10]]
			steps.append(["say", 0xFC, 0x2B] if blown else ["say", 0xB7, 0x2B, [sg]])
			res = radio_scene(w, hooks, steps + [["close"]])
			if res:
				return res
		elif d == 10:
			res = radio_scene(w, hooks, hq + [["say", 0xBA, 0x2B, [sg]], ["say", 0xFD, 10], ["say", 0xB7, 0x2B, [sg]], ["close"]])
			if res:
				return res
		elif d == 15 or d == 20:
			if d == 15 and w.ds8(0x50AD70) & 0x40:
				hooks.flight.radio_close(-1)
			else:
				res = radio_scene(w, hooks, [["face", 6, 0x3A, null], ["say", 0xFE, 0x3A, [sg]], ["face", spk, 0xB, null],
						["say", 0xBA, 0xB, [sg]], ["say", 0xFF if d == 15 else 0x100, 0x3A], ["say", 0xB7, 0xB, [sg]], ["close"]])
				if res:
					return res
		elif d == 25:
			res = radio_scene(w, hooks, hq + [["say", 0xBA, 0x2B, [sg]], ["say", 0x101, 10], ["say", 0xB7, 0x2B, [sg]], ["close"]])
			if res:
				return res
			set_g(w, 6, 2, g(w, 6, 2) | 0x30)
			Ai.group_retarget(w, 6, -1, 0)
	if not w.ds8(0x50AD7C) & 1:
		var cxw := Flight.s16(w.ds16(0x50AD95))
		var cyw := Flight.s16(w.ds16(0x50AD97))
		for gg: int in [0, 2]:
			if not g(w, gg, 0x21) & 0xF0 and g(w, gg, 5) and Pd2World.s8(g(w, gg, 0x16)) == cxw and Pd2World.s8(g(w, gg, 0x17)) == cyw:
				ds_or(w, 0x50AD7C, 1)
				break
	var v := w.ds8(0x50AD84)
	if v & 0x3E < 0x10 and w.ds8(0x50AD7C) & 1 and (w.mission_turn & 0xFFFF) > (w.ds8(0x50AD4E) >> 1 & 0x1F):
		ds_count_up(w, 0x50AD84)
	v = w.ds8(0x50AD84)
	if (v & 0x3E == 0x10 and not v & 1 and not w.ds8(0x50AD82) & 1 and not w.ds8(0x50AD83) & 0xF
			and g(w, 6, 2) & 0x30 != 0x30 and not w.ds8(0x50AD80) & 0x40 and not w.ds8(0x50AD8A) & 1):
		w.set_ds8(0x50AD84, v | 1)
		var g2 := m21_holding(w)
		if g2 != -1:
			var spk2 := m21_speaker(w, g2)
			var sg2 := ["exe", static_s32(w, 0x51F218 + 4 * (g2 / 2)) & 0xFFFFFFFF]
			res = radio_scene(w, hooks, [["face", 0x15, 10, null], ["say", 0xF9, 10, [sg2]], ["face", spk2, 0x2B, 0],
					["say", 0xBA, 0x2B, [sg2]]])
			if res:
				return res
			res = hooks.dialog(0x110, [], 2)
			if res in AI_ABORT:
				return res
			if res == 0:
				ds_or(w, 0x50AD86, 0x40)
				res = radio_scene(w, hooks, [["say", 0x111, 10], ["say", 0x112, 0x2B], ["close"]])
			else:
				res = radio_scene(w, hooks, [["say", 0x113, 10], ["say", 0x112, 0x2B], ["close"]])
			if res:
				return res
	v = w.ds8(0x50AD86)
	if not v & 1 and v & 0x40:
		var g3 := m21_holding(w)
		if g3 != -1:
			var spk3 := m21_speaker(w, g3)
			var sg3 := ["exe", static_s32(w, 0x51F218 + 4 * (g3 / 2)) & 0xFFFFFFFF]
			ds_count_up(w, 0x50AD86)
			var n := w.ds8(0x50AD86) >> 1 & 0x1F
			var hq3 := [["face", 0x15, 10, null], ["say", 0xF9, 10, [sg3]], ["face", spk3, 0x2B, 0], ["say", 0xBA, 0x2B, [sg3]]]
			if n == 5:
				res = radio_scene(w, hooks, hq3 + [["say", 0x114, 10], ["say", 0xB7, 0x2B, [sg3]], ["close"]])
				if res:
					return res
			elif n == 7:
				var free := 0
				for i in 15:
					if not w.on_map(Pd2World.s8(w.mem8(0x50AC1C + 4 * i)), Pd2World.s8(w.mem8(0x50AC1D + 4 * i))):
						free += 1
				var spent := 0
				for i in 16:
					if w.ds8(0x50AD50 + 2 * i) & 0x3E == 0x3C:
						spent += 1
				var k := mini((0x10 - spent) / 2 + 1, free) if spent < 9 else 0
				if not free or not k:
					res = radio_scene(w, hooks, hq3 + [["say", 0x115, 10], ["say", 0x116, 0x2B, [sg3]], ["say", 0x113, 10], ["close"]])
					if res:
						return res
				else:
					while k:
						var any_gate := false
						for q in 16:
							if w.ds8(0x50AD50 + 2 * q) & 0x3E == 0x3C:
								continue
							var pq := m21_gate(w, q)
							var used := false
							for j in 15:
								if Pd2World.s8(w.mem8(0x50AC1C + 4 * j)) == pq.x and Pd2World.s8(w.mem8(0x50AC1D + 4 * j)) == pq.y:
									used = true
							if not used:
								any_gate = true
						if not any_gate:
							if w.safe_hit("H9", "mission 21 bombing: no gate left to charge (the game loops): %d charges not laid" % k):
								break
							w.fault = "m21 bombing: no gate left to charge"
							return 0
						var gi := rng.r16(0x10) & 0xFFFF
						if w.ds8(0x50AD50 + 2 * gi) & 0x3E == 0x3C:
							continue
						var p := m21_gate(w, gi)
						var there := false
						var e := -1
						for j in 15:
							var bx := Pd2World.s8(w.mem8(0x50AC1C + 4 * j))
							var by := Pd2World.s8(w.mem8(0x50AC1D + 4 * j))
							if bx == p.x and by == p.y:
								there = true
							if e == -1 and not w.on_map(bx, by):
								e = j
						if there:
							continue
						if e == -1:
							w.fault = "m21 bombing: no free explosive entry"
							return 0
						k -= 1
						w.mem_write(0x50AC1C + 4 * e, p.x)
						w.mem_write(0x50AC1D + 4 * e, p.y)
						w.mem_write(0x50AC1E + 4 * e, 1)
						w.mem_write(0x50AC1F + 4 * e, gi + 1)
				ds_or(w, 0x50AD86, 1)
	res = m21_speech(w, rng, hooks)
	return res if res in AI_ABORT else 0


static func m21_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if w.ds8(0x50AD4E) & 1:
		var hold := 0
		for grp in range(12, 20):
			if g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60 and g(w, grp, 2) & 0x30 == 0x20:
				hold += 1
		var play := 0
		for k in 254:
			var f := w.ub(k, 0)
			if w.sb(k, 0x36) < 2 and f & 4 and w.ub(k, 0xD) and not f & 1 and w.ub(k, 9) != 0xFF:
				play += 1
		var t := m21_gate_total(w) - m21_enemies(w)
		var slots := 0
		for s in 5:
			if w.ds8(0x50AD72 + 2 * s) & 0xC0 == 0xC0:
				slots += 1
		if t == 0x210 or (not play and not hold and not slots):
			if w.ds8(0x50AD82) & 1:
				w.set_ds8(0x50ADF2, 0x80)
			elif w.ds8(0x50AD70) & 0x40 or w.ds8(0x50AD80) & 1 or t == 0x210:
				w.set_ds8(0x50ADF2, 0x83)
			else:
				w.set_ds8(0x50ADF2, 0x82)
			m21_fates(w)
			return 0
	else:
		var t16 := Flight.s16(w.ds16(0x50AD8E))
		var slot := 0
		var tab := 0x51E6D0
		for c in 64:
			if w.crew[16 * c + 4] != ((t16 + 1) & 0xFFFFFFFF):
				continue
			m21_copy_unit(w, c, 253 if w.ub(c, 0xF) == 0x17 else 254)
			w.setb(c, 0, w.ub(c, 0) | 0xC)
			w.setb(c, 9, w.mem8(tab))
			w.setb(c, 0xB, c)
			w.setb(c, 10, w.mem8(tab + 2))
			var a := 0x50AD72 + 2 * slot
			w.mem_write(a, w.mem8(a) & 0xC1 | ((c & 0x1F | 0x20) << 1) & 0xFF)
			slot += 1
			tab += 4
		for k in 64:
			var f := w.ub(k, 0)
			if w.ub(k, 0x36) == 0 and f & 4 and f & 8 and w.ub(k, 0xC) == 0x1D:
				Campaign.group_join(w, 4, w.sb(k, 0xB))
		var cx := w.ds8(0x50AD95)
		var cy := w.ds8(0x50AD97)
		set_g(w, 4, 0x21, 0)
		for f in [0x16, 0x1A, 0x18]:
			set_g(w, 4, f, cx)
		for f in [0x17, 0x1B, 0x19]:
			set_g(w, 4, f, cy)
		set_g(w, 4, 2, g(w, 4, 2) & 0xF | 0xA0)
		for grp in range(12, 20):
			if g(w, grp, 0x21) & 0xF0 == 0x60:
				set_g(w, grp, 0x20, 4)
		var arr := 0
		if g(w, 0, 5) and (not g(w, 2, 5) or Flight.s16(g(w, 0, 0x1D) | g(w, 0, 0x1E) << 8) <= Flight.s16(g(w, 2, 0x1D) | g(w, 2, 0x1E) << 8)):
			arr = g(w, 0, 0x1D)
		else:
			arr = g(w, 2, 0x1D)
		w.set_ds8(0x50AD4E, (arr & 0x1F) << 1 | w.ds8(0x50AD4E) & 0xC1)
		group_scan(w)
		if not Flight.group_alive(w, 4):
			var r0 := speech_window(w, rng, hooks)
			if r0 in AI_ABORT:
				return r0
		ds_or(w, 0x50AD4E, 1)
	for s in 5:
		var a2 := 0x50AD72 + 2 * s
		var v := w.ds8(a2)
		if v & 0x40 and not v & 0x80 and not w.active(v >> 1 & 0x1F):
			w.set_ds8(a2, v & 0xBF)
	if stage == 1:
		if not w.ds8(0x50AD80) & 1:
			var t2 := m21_gate_total(w) - m21_enemies(w)
			if t2 == 0x210:
				ds_or(w, 0x50AD80, 1)
			elif t2 >= 0x140:
				ds_or(w, 0x50AD80, 0x40)
		if not w.ds8(0x50AD7C) & 1:
			var n := 0
			for k in range(0x28, 0xFE):
				if w.active(k):
					n += 1
			if n < 0x30:
				ds_or(w, 0x50AD7C, 1)
		if w.ds8(0x50AD7C) & 1:
			m21_respawn(w, rng)
			if w.fault != "":
				return 0
		if not w.ds8(0x50AD8A) & 1 and w.ds8(0x50AD70) & 0x40 and w.ds8(0x50AD80) & 0x40:
			ds_or(w, 0x50AD8A, 1)
			var gg := 0 if Flight.group_alive(w, 0) and g(w, 0, 2) & 0x30 == 0x20 else 2
			var spk := m21_speaker(w, gg)
			var r1 := hooks.dialog(0xA2, [], 2)
			if r1 in AI_ABORT:
				return r1
			if r1 == 0:
				r1 = radio_scene(w, hooks, [["face", spk, 10, null], ["say", 0xE0, 10], ["say", 0xE1, 10], ["say", 0xE2, 0x3B]])
				if r1:
					return r1
				w.set_ds8(0x50ADF2, 0x80 if w.ds8(0x50AD82) & 1 else 0x83)
				m21_fates(w)
				hooks.flight.radio_close(-1)
				return 0
		for grp in 20:
			if g(w, grp, 0x21) & 0xF0 != 0x60 or g(w, grp, 2) & 0x30 != 0x20 or g(w, grp, 2) & 0xC0 != 0x80:
				continue
			if g(w, grp, 0x20) == 2:
				for j in 16:
					var m := g(w, grp, 6 + j)
					if m != 0xFF:
						var r2 := hooks.scroll(Pd2World.s8(table_byte(w, 55 * m + 9)), Pd2World.s8(table_byte(w, 55 * m + 10)))
						if r2 in AI_ABORT:
							return r2
						break
				var r3 := hooks.dialog(0xB2, [["sign", g(w, grp, 1)]], 2)
				if r3 in AI_ABORT:
					return r3
				if r3 == 0:
					set_g(w, grp, 0x20, 0)
					set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
			elif g(w, grp, 0x20) == 1:
				var r4 := hooks.dialog(0xB3, [["sign", g(w, grp, 1)]], 2)
				if r4 in AI_ABORT:
					return r4
				if r4 == 0:
					set_g(w, grp, 0x20, 0)
					set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
				else:
					set_g(w, grp, 0x20, 2)
		return 0
	if stage != 0:
		return 0
	var sign3 := ["exe", static_s32(w, 0x51F220) & 0xFFFFFFFF]
	var r5 := m21_stage0_head(w, hooks, sign3)
	if r5:
		return r5
	if w.ds8(0x50AD7E) & 1:
		r5 = m21_exchange(w, hooks)
		if r5 or w.fault != "":
			return r5
	if not w.ds8(0x50AD88) & 0x41:
		r5 = m21_return(w, hooks, sign3)
		if r5:
			return r5
	r5 = m21_talks(w, hooks)
	if r5 == 1:
		return 0
	if r5:
		return r5
	return m21_calls(w, rng, hooks)


# --- DASH mission 11 (script 11, DASH chunk 0: the bridges and the dam; rules.m11_*) ------

static func m11_load(w: Pd2World) -> void:
	static_copy(w, 0x51BCF8, 0x51BD30, 56)
	static_copy(w, 0x51BD68, 0x51BD90, 36)


static func m11_init(w: Pd2World) -> int:
	for p in [[0x50AD95, 7], [0x50AD97, 7], [0x50AD99, 0], [0x50AD9B, 6], [0x50AD9D, 0], [0x50AD9F, 7],
			[0x50ADA1, 0], [0x50ADA3, 8], [0x50ADA5, 0], [0x50ADA7, 0], [0x50ADA9, 0], [0x50ADAB, 0],
			[0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51BCA8 + i)
		w.ds[0xD1 + i] = w.mem8(0x524270 + i)
	set_506651(w, 0x47)
	return 0


static func m11_kill(w: Pd2World, o: int) -> void:
	var c := w.ub(o, 0x34)
	Action.destroy(w, o)
	w.setb(o, 0xD, 0)
	if c != 0xFF:
		Action.destroy(w, c)
		w.setb(c, 0xD, 0)


static func m11_bridge(w: Pd2World, side: int, a: int, b: int, c: int, hooks: Hooks) -> int:
	var s := -1
	if a == 0 and b == 1:
		s = 0
	elif not (c == 1 and a != 1):
		if c == 1 and b == 1:
			s = 0
		elif a == 1:
			if c == 0 and b == 0:
				s = 1
			elif c == 0 and b == 1:
				s = 2
			elif c == 1 and b == 0:
				s = 3
	if s == -1:
		return 0
	var x0 := 0x1A if side == 0 else 0x1D
	var y := 0x24 if side == 0 else 0x3A
	var n := 3
	var off := 0
	while off < 0xC:
		for j in n:
			var x := x0 + j
			var t := 0x51BCF8 + s * 0xE + off + 2 * j
			set_height_tile(w, x, y, w.mem8(t), w.mem8(t + 1))
			if s == 0 or s == 2:
				var o := occupant_raw(w, x, y)
				if o != -1:
					m11_kill(w, o)
			var res := hooks.redraw_hex(x, y)
			if res == 0x10000 or res == 0x20000:
				return res
		x0 -= 1
		n += 1
		off += 6
		y += 1
	return 0


static func m11_flood(w: Pd2World, c: int, hooks: Hooks) -> int:
	for k in ([0] if c == 0 else [1, 2]):
		if k >= w.map_chg.size():
			return 0x10000
		var data: PackedByteArray = w.map_chg[k]
		for j in data.size() >> 2:
			var x: int = data[4 * j]
			var y: int = data[4 * j + 1]
			set_height_tile(w, x, y, data[4 * j + 2], data[4 * j + 3])
			var res := hooks.redraw_hex(x, y)
			if res == 0x10000 or res == 0x20000:
				return res
	return 0


static func m11_breach(w: Pd2World, i: int, live: int, hooks: Hooks) -> int:
	var res := script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	hooks.blast_at(0x16, 0x15)
	var skip := false
	for r in 2:
		for x in range(0x14, 0x18):
			var t := 0x51BD68 + i * 0x12 + r * 8 + 2 * (x - 0x14)
			if live == 0 and r == 0 and not skip:
				var bl := blast(w, hooks, x, 0x15, skip)
				skip = bl[1]
				if bl[0]:
					return bl[0]
			var y := 0x15 + r
			var o := occupant_raw(w, x, y)
			if o != -1:
				m11_kill(w, o)
			set_height_tile(w, x, y, w.mem8(t), w.mem8(t + 1))
			res = hooks.redraw_hex(x, y)
			if res == 0x10000 or res == 0x20000:
				return res
	var t2 := 0x51BD78 + i * 0x12
	set_height_tile(w, 0x18, 0x16, w.mem8(t2), w.mem8(t2 + 1))
	res = hooks.redraw_hex(0x18, 0x16)
	if res == 0x10000 or res == 0x20000:
		return res
	res = hooks.blast_close()
	return res if res == 0x10000 or res == 0x20000 else 0


static func m11_start(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if w.ds8(0x50AD56) & 0x40:
		if m11_flood(w, w.ds8(0x50AD58) & 1, hooks) == 0x10000:
			return 0x10000
		var r0 := m11_breach(w, w.ds8(0x50AD58) & 1, 1, hooks)
		if r0 in AI_ABORT:
			return r0
	var v := w.ds8(0x50AD56)
	if m11_bridge(w, 0, v >> 6 & 1, v >> 7, w.ds8(0x50AD58) & 1, hooks) == 0x10000:
		return 0x10000
	v = w.ds8(0x50AD56)
	if m11_bridge(w, 1, v >> 6 & 1, w.ds8(0x50AD57) & 0xF, w.ds8(0x50AD58) & 1, hooks) == 0x10000:
		return 0x10000
	for k in 4:
		w.mem_write(0x50C361 + k, w.mem8(0x50C35D + k))
		w.mem_write(0x50C2E1 + k, w.mem8(0x50C2DD + k))
	for i in 31:
		w.records[0x1F * 31 + i] = w.records[0x1E * 31 + i]
	for p in [[0x1A, 0x18], [6, 5], [4, 10], [5, 10], [0, 0x27]]:
		w.records[0x1F * 31 + p[0]] = p[1]
	return 0


static func m11_bomb_rule(w: Pd2World, u: int, hooks: Hooks) -> int:
	var x := w.sb(u, 9)
	var y := w.sb(u, 10)
	var side := -1
	var done := 0
	if x >= 0x1A and x <= 0x1C and y == 0x24 and not w.ds8(0x50AD56) & 0x80:
		side = 0
		done = w.ds8(0x50AD50) & 1
	elif x >= 0x1D and x <= 0x1F and y == 0x3A and not w.ds8(0x50AD57) & 0xF:
		side = 1
		done = w.ds8(0x50AD52) & 1
	if side != -1:
		if done == 1:
			var r0 := hooks.line(0xAD)
			return r0 if r0 in AI_ABORT else -2
		var r1 := hooks.box(0xAE, [], 0)
		if r1 in AI_ABORT:
			return r1
		return (1 if y == 0x24 else 2) if r1 == 1 else -2
	if w.ds8(0x50AD56) & 0x40 or x <= 0x13 or x >= 0x18 or y != 0x15:
		return -1
	var v := w.ds8(0x50AD54)
	var n := (v >> 7) + (v >> 6 & 1)
	var msg := 0
	if n == 0:
		var r2 := hooks.box(0xAF, [], 0)
		if r2 in AI_ABORT:
			return r2
		if r2 != 1:
			return -2
		w.set_ds8(0x50AD54, v & 0xC1 | 0x40 | (x & 0x1F) << 1)
		return 0x17
	if n == 1:
		if (x & 0xFF) != (v >> 1 & 0x1F):
			var r3 := hooks.box(0xB1, [], 0)
			if r3 in AI_ABORT:
				return r3
			if r3 != 1:
				return -2
			ds_or(w, 0x50AD54, 0x80)
			var r4 := hooks.line(0xB2)
			if r4 in AI_ABORT:
				return r4
			return 0x17
		msg = 0xB0
	elif n == 2:
		msg = 0xB3
	else:
		return -2
	var r5 := hooks.line(msg)
	return r5 if r5 in AI_ABORT else -2


static func m11_release(w: Pd2World, rng: Pd2Random, n: int) -> void:
	while n:
		for j in 16:
			if not n:
				return
			var m := g(w, 0x14, 6 + j)
			if m == 0xFF:
				continue
			if rng.r16(100) & 1 and w.ub(m, 3) & 0xF == 0xF:
				if j <= 3:
					w.setb(m, 3, 0x11)
				elif j <= 6:
					w.setb(m, 3, 0x88)
				n -= 1
				w.setb(m, 0xC, w.ub(m, 0xC) - 1)


static func m11_bomb(w: Pd2World, rng: Pd2Random, i: int, hooks: Hooks) -> int:
	var y := w.mem8(0x50AC1D + 4 * i)
	var side := -1
	var a := 0
	var b := 0
	if y == 0x24:
		ds_or(w, 0x50AD56, 0x80)
		var r0 := hooks.scroll(0x1B, 0x24)
		if r0 in AI_ABORT:
			return r0
		var v := w.ds8(0x50AD56)
		side = 0
		a = v >> 6 & 1
		b = v >> 7
	elif y == 0x3A:
		w.set_ds8(0x50AD57, w.ds8(0x50AD57) & 0xF1 | 1)
		var r1 := hooks.scroll(0x1E, 0x3A)
		if r1 in AI_ABORT:
			return r1
		side = 1
		a = (w.ds8(0x50AD56) & 0x40) >> 6
		b = w.ds8(0x50AD57) & 0xF
	if side != -1 and m11_bridge(w, side, a, b, w.ds8(0x50AD58) & 1, hooks) == 0x10000:
		return 0x10000
	if w.ds8(0x50AD56) & 0x80 and w.ds8(0x50AD57) & 0xF and not w.ds8(0x50AD5C) & 1:
		ds_or(w, 0x50AD5C, 1)
		for j in 16:
			var m := g(w, 0x14, 6 + j)
			if m == 0xFF:
				continue
			if w.ub(m, 0xD) and not w.ub(m, 0) & 1 and w.ub(m, 3) & 0xF == 0xF:
				if j < 4:
					w.setb(m, 3, 0x11)
				elif j < 8:
					w.setb(m, 3, 0x88)
				w.setb(m, 0xC, w.ub(m, 0xC) - 1)
		for k in range(0x9E, 0x9E + 0x30):
			var v2 := ((rng.r16(7) & 0xFF) + 1) & 0xFF
			var q := w.ub(k, 4)
			w.setb(k, 4, (v2 ^ q) & 0xF ^ q)
	return 0


static func m11_fates(w: Pd2World, rng: Pd2Random, p: int) -> void:
	for k in 254:
		if not w.ub(k, 0xD) or w.sb(k, 0x36) >= 3 or not w.ub(k, 0) & 4:
			continue
		if p and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF and rng.r16(100) & 3 != 2:
			w.setb(k, 0, w.ub(k, 0) | 1)
			w.setb(k, 0xD, 0)
		if w.ub(k, 0) & 1 and rng.r16(100) & 3 != 2:
			mark_crew(w, w.ub(k, 0xB), 2)


static func m11_end_code(w: Pd2World, rng: Pd2Random, p: int) -> int:
	var n := 0
	for grp in range(0x14, 0x40):
		if Flight.group_alive(w, grp):
			for j in 16:
				var m := g(w, grp, 6 + j)
				if m != 0xFF:
					var f := w.ub(m, 0)
					if not f & 1 and w.ub(m, 0xD) and f & 8 and f & 4:
						n += 1
	m11_fates(w, rng, p)
	if not w.ds8(0x50AD64) & 1 and w.ds8(0x50AD60) & 1:
		return 0x83 if n > 0x28 else 0x80
	return 0x82


static func m11_scenario(w: Pd2World, rng: Pd2Random) -> void:
	ds_or(w, 0x50AD64, 1)
	w.set_ds8(0x50ADF2, m11_end_code(w, rng, 1) & 0xFF)


static func m11_group(w: Pd2World) -> Array:
	var grp := 0 if Flight.group_alive(w, 0) else 2 if Flight.group_alive(w, 2) else 4
	var spk := 0xD
	for cs in [[1, 10], [16, 0xC]]:
		var c: int = cs[0]
		var f := w.ub(c, 0)
		if w.crew[16 * c + 5] == grp and w.ub(c, 0xD) and f & 4 and f & 8 and not f & 1:
			spk = cs[1]
			break
	return [grp, spk, ["exe", static_s32(w, 0x51F218 + 4 * (grp / 2)) & 0xFFFFFFFF]]


static func m11_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var cx := w.ds8(0x50AD95)
	var cy := w.ds8(0x50AD97)
	if w.ds8(0x50AD4E) & 1:
		var n0 := 0
		for k in 254:
			if (k < 0x1B or k > 0x1E) and w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4:
				n0 += 1
		if not n0:
			w.set_ds8(0x50ADF2, m11_end_code(w, rng, 1) & 0xFF)
			return 0
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var v := w.ds8(0x50AD58)
		if w.ds8(0x50AD56) & 0x40 and not v & 1:
			if v & 0x3E == 0x1C:
				w.set_ds8(0x50AD58, v | 1)
				if m11_start(w, rng, hooks) == 0x10000:
					return 0x10000
			else:
				ds_count_up(w, 0x50AD58)
		if not w.ds8(0x50AD60) & 1:
			var gx := g(w, 0x13, 0x16)
			if not w.ds8(0x50AD64) & 1 and Pd2World.s8(gx) < 2 and gx != 0xFF:
				w.set_ds8(0x50ADF1, 2)
				for k in 254:
					if w.sb(k, 0x36) >= 3 and w.ub(k, 0) & 8:
						w.setb(k, 7, 0)
						w.setb(k, 8, 0)
				var gs := m11_group(w)
				var res := radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xB6, 10, [gs[2]]], ["face", gs[1], 0x2B, 0],
						["say", 0xB7, 0x2B, [gs[2]]], ["say", 0xB8, 10]])
				if res:
					return res
				var n := 0
				for gg in range(0x14, 0x40):
					if Flight.group_alive(w, gg) and g(w, gg, 2) & 0xE < 6 and g(w, gg, 0x16) in [5, 6]:
						n += 1
						set_g(w, gg, 2, g(w, gg, 2) & 0xF)
				res = radio_scene(w, hooks, ([["say", 0xB9, 10]] if n else []) + [["say", 0xBA, 10], ["say", 0xBB, 0x2B, [gs[2]]], ["close"]])
				if res:
					return res
				ds_or(w, 0x50AD60, 1)
			if not w.ds8(0x50AD60) & 1:
				for k in 254:
					var f := w.ub(k, 0)
					if w.sb(k, 0x36) >= 3 and not f & 1 and f & 8 and f & 4 and w.ub(k, 9) == 1:
						Action.take_off_map(w, k)
						if w.ds8(0x50AD62) & 0x3E < 0x3E:
							ds_count_up(w, 0x50AD62)
				var cxw := Flight.s16(w.ds16(0x50AD95))
				var cyw := Flight.s16(w.ds16(0x50AD97))
				for gg in range(0x14, 0x40):
					if not Flight.group_alive(w, gg):
						continue
					var n2 := 0
					for j in 16:
						var m := g(w, gg, 6 + j)
						if m == 0xFF:
							continue
						if Pd2World.s8(g(w, gg, 0x16)) == cxw and Pd2World.s8(g(w, gg, 0x17)) == cyw:
							var f2 := w.ub(m, 0)
							if not f2 & 1 and w.ub(m, 0xD) and f2 & 8 and f2 & 4 and w.ub(m, 9) != 0xFF:
								n2 += 1
						else:
							for j2 in 16:
								var m2 := g(w, gg, 6 + j2)
								if m2 != 0xFF and table_byte(w, 55 * m2 + 9) and table_byte(w, 55 * m2 + 10):
									n2 += 1
					if not n2 and g(w, gg, 2) & 0x30 == 0x20:
						Ai.group_retarget(w, gg, 0, 7)
						set_g(w, gg, 0x1C, 10)
						set_g(w, gg, 2, g(w, gg, 2) | 0x30)
		if w.ds8(0x50AD62) & 0x3E >= 0x28 and not w.ds8(0x50AD60) & 1:
			var any4 := false
			for gg in range(0x14, 0x40):
				if Flight.group_alive(w, gg) and Pd2World.s8(g(w, gg, 0x16)) <= 4:
					any4 = true
			if any4:
				ds_or(w, 0x50AD64, 1)
				var gs2 := m11_group(w)
				var r2 := radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xB6, 10, [gs2[2]]], ["face", gs2[1], 0x2B, 0],
						["say", 0xB7, 0x2B, [gs2[2]]], ["say", 0xBC, 10], ["say", 0xBD, 10], ["close"]])
				if r2:
					return r2
				w.set_ds8(0x50ADF2, m11_end_code(w, rng, 1) & 0xFF)
		if not w.ds8(0x50AD76) & 0x40 and not w.ds8(0x50AD60) & 1:
			var anyf := false
			for gg in range(0x14, 0x40):
				if Flight.group_alive(w, gg) and g(w, gg, 0x16) in [5, 6] and g(w, gg, 0x21) & 0xF0 == 0xF0:
					anyf = true
			if anyf and w.ds8(0x50AD62) & 0x3E < 0x28:
				ds_or(w, 0x50AD76, 0x40)
				var gs3 := m11_group(w)
				var r3 := radio_scene(w, hooks, [["face", 0x14, 10, null], ["say", 0xB6, 10, [gs3[2]]], ["face", gs3[1], 0x2B, 0],
						["say", 0xB7, 0x2B, [gs3[2]]], ["say", 0xBE, 10], ["say", 0xBF, 10],
						["say", 0xC0, 0x2B, [gs3[2]]], ["say", 0xC1, 10, [gs3[2]]], ["close", 0],
						["say", 0xC2, 0x2B], ["close"]])
				if r3:
					return r3
		var r4 := flight_turn(w, rng, hooks)
		if r4 in AI_ABORT:
			return r4
	elif stage == 1:
		if w.ds8(0x50AD54) & 0x80 and not w.ds8(0x50AD56) & 0x40:
			var r5 := hooks.scroll(0x16, 0x16)
			if r5 in AI_ABORT:
				return r5
			r5 = hooks.box(0xAC, [], 0)
			if r5 in AI_ABORT:
				return r5
			if r5 == 1:
				ds_or(w, 0x50AD56, 0x40)
				r5 = m11_breach(w, w.ds8(0x50AD58) & 1, 0, hooks)
				if r5 in AI_ABORT:
					return r5
				if m11_start(w, rng, hooks) == 0x10000:
					return 0x10000
				for k in 254:
					if w.ub(k, 9) == 0xFF or w.ub(k, 0) & 1:
						continue
					var j := w.sb(k, 9) + 72 * w.sb(k, 10)
					if j < 0 or j >= 72 * 72:
						w.fault = "height_at outside the layer"
						return 0
					if w.H[j] == 0x1E:
						m11_kill(w, k)
		if not w.ds8(0x50AD5C) & 1:
			var held := 0
			var other := 0
			for j in 16:
				var m := g(w, 0x14, 6 + j)
				if m != 0xFF and w.ub(m, 0xD) and not w.ub(m, 0) & 1:
					if w.ub(m, 3) & 0xF == 0xF:
						held += 1
					else:
						other += 1
			if not other:
				var n3 := (rng.r16(100) & 1) + 1 if held >= 2 else held
				m11_release(w, rng, n3)
		for k in 254:
			var f := w.ub(k, 0)
			if w.ub(k, 0x36) or not f & 4 or not w.ub(k, 0xD) or f & 1 or w.ub(k, 9) != 1:
				continue
			var r6 := hooks.dialog(0xAA, [w.ucrew(k, 0)], 2)
			if r6 in AI_ABORT:
				return r6
			if r6 == 0:
				var c := w.ub(k, 0x34)
				Action.take_off_map(w, k)
				if c != 0xFF:
					Action.take_off_map(w, c)
		if not w.ds8(0x50AD5E) & 1:
			var n4 := 0
			for k in 254:
				var f3 := w.ub(k, 0)
				if w.sb(k, 0x36) >= 3 and f3 & 4 and f3 & 8 and w.ub(k, 0xD) and not f3 & 1:
					n4 += 1
			if n4 <= 0x14 or (w.mission_turn & 0xFFFF) >= 0xC:
				for gt in [[0x18, 7], [0x19, 0xE]]:
					var gg2: int = gt[0]
					Ai.group_retarget(w, gg2, cx, cy)
					set_g(w, gg2, 0x1C, gt[1])
					set_g(w, gg2, 2, g(w, gg2, 2) & 0xDF | 0x10)
					set_g(w, gg2, 0x22, 0)
				ds_or(w, 0x50AD5E, 1)
	if not w.ds8(0x50AD4E) & 1:
		group_scan(w)
		var r7 := speech_window(w, rng, hooks)
		if r7 in AI_ABORT:
			return r7
		ds_or(w, 0x50AD4E, 1)
	return 0




# --- DASH script 22 (DASH chunk 11: the prisoners' rescue; rules.m22_*) -------------------

static func m22_load(w: Pd2World) -> void:
	static_copy(w, 0x51EA48, 0x51EA78, 48)


static func m22_init(w: Pd2World) -> int:
	for p in [[0x50AD99, 0xE], [0x50AD9D, 0xE], [0x50ADA1, 0xE], [0x50AD95, 4], [0x50AD97, 4], [0x50AD9B, 7],
			[0x50AD9F, 8], [0x50ADA3, 9], [0x50ADA5, 0], [0x50ADA7, 0], [0x50ADA9, 0], [0x50ADAB, 0],
			[0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51E9F8 + i)
		w.ds[0xD1 + i] = w.mem8(0x51EA18 + i)
	set_506651(w, 0x60)
	return 0


static func m22_deploy(w: Pd2World, hooks: Hooks) -> int:
	var bad := false
	var k := 0
	for grp in range(12, 20):
		if not g(w, grp, 5):
			continue
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m == 0xFF:
				continue
			var t := g(w, grp, 0x21) & 0xF0
			if table_byte(w, 55 * m + 0xC) in [0xC, 7]:
				if t == 0x30 or t == 0x40:
					bad = true
					var r0 := hooks.end_dialog(0x128, g(w, grp, 1))
					if r0 in [-100, -101, -102]:
						return DEPLOY_RESULT[r0]
				k += 1
			elif t == 0x60:
				bad = true
				var r1 := hooks.end_dialog(0x128, g(w, grp, 1))
				if r1 in [-100, -101, -102]:
					return DEPLOY_RESULT[r1]
	if bad:
		return 0
	if k:
		return 1
	return DEPLOY_RESULT.get(hooks.end_dialog(0x127), 0)


static func m22_pick(w: Pd2World, u: int, live: int, hooks: Hooks) -> Array:
	var found := []
	for p in Ai.spiral(w.sb(u, 9), w.sb(u, 10), 2):
		var o := occupant_raw(w, p.x, p.y)
		if w.fault != "":
			return [0, -1]
		if o != -1 and table_byte(w, 55 * o + 0xC) in [7, 0xC]:
			found.append(o)
	if found.is_empty():
		return [-1, -1]
	if found.size() == 1:
		return [0, found[0]]
	if not live:
		return [0, -1]
	for o in found:
		set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o + 9)), Pd2World.s8(table_byte(w, 55 * o + 10)))
	var r0 := hooks.scroll(w.sb(u, 9), w.sb(u, 10))
	if r0 in AI_ABORT:
		return [r0, -1]
	var t := -1
	while true:
		var c: Variant = hooks.click(2)
		if c is int and c in AI_ABORT:
			return [c, -1]
		if c is int and c == -2:
			clear_target_marks(w)
			return [-2, -1]
		var o := occupant_raw(w, c.x, c.y)
		if o == -1:
			continue
		clear_target_marks(w)
		set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o + 9)), Pd2World.s8(table_byte(w, 55 * o + 10)))
		if table_byte(w, 55 * o + 0xC) == 7 and m16_carried(w, o) > 3:
			var r1 := hooks.message(0xAB)
			if r1 in AI_ABORT:
				return [r1, -1]
		var r2 := hooks.box(0xAC, [], 1)
		if r2 in AI_ABORT:
			return [r2, -1]
		if r2 == 1:
			t = o
			break
		for o2 in found:
			set_target_mark(w, Pd2World.s8(table_byte(w, 55 * o2 + 9)), Pd2World.s8(table_byte(w, 55 * o2 + 10)))
	clear_target_marks(w)
	return [0, t]


static func m22_menu(w: Pd2World, u: int) -> Array:
	var pk := m22_pick(w, u, 0, Hooks.new())
	if pk[0] in AI_ABORT:
		return [pk[0], -1]
	return [1, 0x51EAB8 if pk[0] < 0 else 0x51EAA8]


static func m22_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var pk := m22_pick(w, u, 1, hooks)
	var res: int = pk[0]
	if res in AI_ABORT:
		return res
	var t: int = pk[1]
	if res < 0:
		if res == -2:
			return 0
		if w.sb(u, 0xE) < 0x19:
			return m15_line_code(hooks.line(0x1E))
		var x := w.sb(u, 9)
		var y := w.sb(u, 10)
		var i := 12
		for j in 12:
			if static_s16(w, 0x51EA48 + 4 * j) == x and static_s16(w, 0x51EA4A + 4 * j) == y:
				i = j
				break
		if i == 12:
			var r0 := hooks.line(0xA3)
			return r0 if r0 in AI_ABORT else 0
		w.setb(u, 0xE, w.ub(u, 0xE) - 0x19)
		var b := w.ds8(0x50AD50 + 2 * i)
		if b & 0x3E != 0x3E and not b & 1:
			# (two strings, 0x4DC03A: DS:0x50BCB5 and DS:0x50BD4D by the crew's name id)
			var who := Pd2World.s8(w.mem8(0x506734 + 16 * (b >> 1 & 0x1F)))
			var r1 := hooks.message(0xA4, [["crew", who], ["family", who]])
			if r1 in AI_ABORT:
				return r1
			ds_or(w, 0x50AD50 + 2 * i, 1)
			return 0
		var r2 := hooks.message(0xA5)
		return r2 if r2 in AI_ABORT else 0
	var n := m16_carried(w, t) if table_byte(w, 55 * t + 0xC) == 7 else 4
	if n < 4:
		var r3 := hooks.box(0xAD, [], 0)
		if r3 in AI_ABORT:
			return r3
		if r3 == 0:
			return 0
		Action.take_off_map(w, u)
		w.setb(u, 0x34, t)
		w.setb(u, 0x33, t)
		return -1
	var r4 := hooks.box(0xA1, [], 0)
	if r4 in AI_ABORT:
		return r4
	if r4 == 0:
		return 0
	var ux := w.sb(u, 9)
	var uy := w.sb(u, 10)
	r4 = script_blast_open(w, hooks)
	if r4 in AI_ABORT:
		return r4
	r4 = hooks.blast_start(ux, uy)
	if r4 in AI_ABORT:
		return r4
	var bl := blast(w, hooks, ux, uy, false)
	if bl[0]:
		return bl[0]
	Action.take_off_map(w, u)
	r4 = hooks.blast_close()
	if r4 == 0x10000 or r4 == 0x20000:
		return r4
	w.setb(u, 0xD, 0)
	w.setb(u, 0x34, t)
	w.setb(u, 0x33, t)
	return -1


static func m22_fates(w: Pd2World) -> void:
	var lost := 0
	for i in 12:
		var b := w.ds8(0x50AD50 + 2 * i)
		if b & 0x3E == 0x3E:
			continue
		var c := b >> 1 & 0x1F
		if not b & 1 or w.ds8(0x50ADF2) == 0x82:
			lost += 1
			w.crew[16 * c + 4] = 0xF
		else:
			w.crew[16 * c + 7] = 1
	for k in 254:
		if w.sb(k, 0x36) >= 3 or not w.ub(k, 0) & 4 or not w.ub(k, 0xC) in [7, 0xC]:
			continue
		for q in 254:
			if w.sb(q, 0x36) < 3 and w.ub(q, 0) & 4 and w.ub(q, 0x33) == k and w.ub(q, 0x34) == k and (w.ub(k, 0) & 1 or w.ub(q, 0xD) == 0):
				w.setb(q, 0, w.ub(q, 0) | 1)
				w.setb(q, 0xD, 0)
	for c in 64:
		if not lost:
			return
		var o := 16 * c
		if w.crew[o + 2] == 0 and w.crew[o + 3] == 0 and w.crew[o + 4] == 0xFF:
			w.crew[o + 7] = 0
			w.crew[o + 5] = 0xFF
			w.crew[o + 4] = (w.ds8(0x50AD92) + 1) & 0xFF
			lost -= 1
			w.crew[o + 6] = w.crew[o + 6] & 0xFC
			w.setb(c, 0xB, c)


static func m22_scenario(w: Pd2World) -> void:
	w.set_ds8(0x50ADF2, 0x82)
	m22_fates(w)


static func m22_send(w: Pd2World, grp: int) -> void:
	set_g(w, grp, 0x1C, 0x1E)
	set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x10)
	set_g(w, grp, 0x1A, 4)
	set_g(w, grp, 0x1B, 4)


static func m22_nobody(w: Pd2World, holding: int, play: int) -> bool:
	if holding or play:
		return false
	for grp: int in [0, 2, 4]:
		if not (g(w, grp, 2) & 0x30 or not g(w, grp, 5)):
			return false
	return true


static func m22_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		var r0 := flight_turn(w, rng, hooks)
		if r0 in AI_ABORT:
			return r0
	elif stage == 1:
		if not w.ds8(0x50AD68) & 1:
			var seen := 0
			var hit := 0
			for k in 254:
				var f := w.ub(k, 0)
				if w.ub(k, 0x36) == 0 and f & 4 and f & 8 and f & 0x10:
					seen += 1
				if w.sb(k, 0x36) > 2 and f & 4 and f & 8 and (w.ub(k, 0xD) != 100 or f & 1):
					hit += 1
			if seen or hit:
				var v := w.ds8(0x50AD68) >> 1 & 0x1F
				if v <= 2:
					for grp in [[0x16, 0x17], [0x18, 0x19, 0x16, 0x17], [0x1A, 0x1B, 0x18, 0x19, 0x16, 0x17]][v]:
						m22_send(w, grp)
				ds_or(w, 0x50AD68, 1)
		if w.ds8(0x50AD6A) & 1:
			for k in 254:
				var f2 := w.ub(k, 0)
				if w.sb(k, 0x36) > 2 and f2 & 4 and f2 & 8 and (w.ub(k, 0xD) != 100 or f2 & 1):
					w.set_ds8(0x50ADF1, 1)
					ds_or(w, 0x50AD6A, 1)
					break
		for grp in 20:
			if g(w, grp, 0x21) & 0xF0 != 0x60 or g(w, grp, 2) & 0x30 != 0x20 or g(w, grp, 2) & 0xC0 != 0x80:
				continue
			if g(w, grp, 0x20) == 2:
				for j in 16:
					var m := g(w, grp, 6 + j)
					if m != 0xFF:
						var r1 := hooks.scroll(Pd2World.s8(table_byte(w, 55 * m + 9)), Pd2World.s8(table_byte(w, 55 * m + 10)))
						if r1 in AI_ABORT:
							return r1
						break
				var r2 := hooks.dialog(0xB2, [["sign", g(w, grp, 1)]], 2)
				if r2 in AI_ABORT:
					return r2
				if r2 == 0:
					set_g(w, grp, 0x20, 0)
					set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
			elif g(w, grp, 0x20) == 1:
				var r3 := hooks.dialog(0xB3, [["sign", g(w, grp, 1)]], 2)
				if r3 in AI_ABORT:
					return r3
				if r3 == 0:
					set_g(w, grp, 0x20, 0)
					set_g(w, grp, 2, g(w, grp, 2) & 0xF | 0x60)
				else:
					set_g(w, grp, 0x20, 2)
		var leaving := 0
		var staying := 0
		var holding := 0
		for grp in range(12, 20):
			if g(w, grp, 5) and g(w, grp, 0x21) & 0xF0 == 0x60:
				var s := g(w, grp, 2) & 0x30
				if s == 0x30:
					leaving += 1
				if s <= 0x20:
					staying += 1
					if s == 0x20:
						holding += 1
		var play := 0
		for k in 254:
			var f3 := w.ub(k, 0)
			if w.ub(k, 0x36) == 0 and f3 & 4 and w.ub(k, 0xD) and not f3 & 1 and w.ub(k, 9) != 0xFF:
				play += 1
		var end := false
		if leaving:
			if not play:
				end = true if not holding else m22_nobody(w, holding, play)
			elif staying:
				end = m22_nobody(w, holding, play)
			else:
				end = not holding
		else:
			end = m22_nobody(w, holding, play)
		if end:
			var n := 0
			for grp in range(12, 20):
				if not g(w, grp, 5) or g(w, grp, 0x21) & 0xF0 != 0x60:
					continue
				for j in 16:
					var t := g(w, grp, 6 + j)
					if t == 0xFF:
						continue
					for gg: int in [0, 2, 4]:
						for j2 in 16:
							var m2 := g(w, gg, 6 + j2)
							if m2 != 0xFF and table_byte(w, 55 * m2 + 0x34) == table_byte(w, 55 * m2 + 0x33) and table_byte(w, 55 * m2 + 0x34) == t:
								n += 1
			w.set_ds8(0x50ADF2, 0x80 if n else 0x82)
			m22_fates(w)
			for k in 254:
				if (w.ub(k, 0x36) == 0 or w.ub(k, 0) & 4) and w.ub(k, 0x33) == w.ub(k, 0x34) and w.ub(k, 0x33) != 0xFF:
					if w.ub(k, 0xD) == 0:
						w.setb(k, 0, w.ub(k, 0) | 1)
					w.setb(k, 0x33, 0xFF)
					w.setb(k, 0x34, 0xFF)
			return 0
	if w.ds8(0x50AD4E) & 1:
		return 0
	group_scan(w)
	var r4 := speech_window(w, rng, hooks)
	if r4 in AI_ABORT:
		return r4
	for i in 12:
		ds_or(w, 0x50AD50 + 2 * i, 0x3E)
	for c in 64:
		var o := 16 * c
		if w.crew[o + 2] == 0 and w.crew[o + 6] & 1 and w.crew[o + 3] == 0 and not w.crew[o + 4] in [0xFF, 0xF]:
			var free := false
			for j in 12:
				if w.ds8(0x50AD50 + 2 * j) & 0x3E == 0x3E:
					free = true
			if not free:
				if w.safe_hit("H10", "mission 22: no empty cell left for crew %d (the game loops): not placed" % c):
					continue
				w.fault = "m22 first call: no empty cell left"
				return 0
			var i2 := 0
			while true:
				i2 = (rng.r16(0xC) & 0xFFFF) + 1
				if w.ds8(0x50AD4E + 2 * i2) & 0x3E == 0x3E:
					break
			var a := 0x50AD4E + 2 * i2
			w.set_ds8(a, (c & 0x1F) << 1 | w.ds8(a) & 0xC1)
	var n2 := 0
	for k in 254:
		if w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4 and w.mem8(0x506734 + 16 * w.sb(k, 0xB) + 3) == 0:
			n2 += 1
	var v2 := w.ds8(0x50AD68)
	w.set_ds8(0x50AD68, v2 & 0xC1 if n2 < 3 else v2 & 0xC3 | 2 if n2 < 6 else v2 & 0xC5 | 4)
	ds_or(w, 0x50AD4E, 1)
	return 0


# --- DASH script 13 (DASH chunk 2: the infiltrator 0x2F, its carrier 0x2E, the escape; rules.m13_*) ---

const M13_AMMO := 0x50ADF5 + 32 * 31 + 96 * 17
const M13_LINE := {-3: 0x20000, -2: 0x40000, -1: 0x10000}
const M13_END := {-102: 0x20000, -101: 0x40000, -100: 0x10000}


static func m13_load(w: Pd2World) -> void:
	for t in [[0x51C638, 0x51C648, 16], [0x51C658, 0x51C668, 16], [0x51C678, 0x51C67C, 4], [0x51C680, 0x51C6B8, 55]]:
		static_copy(w, t[0], t[1], t[2])


static func m13_deploy(w: Pd2World, hooks: Hooks) -> int:
	var ok := 1
	for grp: int in [0, 2]:
		if g(w, grp, 5) == 0:
			var c0: int = M13_END.get(hooks.end_dialog(0x12A, g(w, grp, 1)), 0)
			if c0:
				return c0
			ok = 0
		var n := 0
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF and w.mem8(0x506734 + 16 * m + 3) == 0:
				n += 1
		if n > 3:
			var c1: int = M13_END.get(hooks.end_dialog(0x12B, g(w, grp, 1)), 0)
			if c1:
				return c1
			ok = 0
		if n < 2:
			var c2: int = M13_END.get(hooks.end_dialog(0x12C, g(w, grp, 1)), 0)
			if c2:
				return c2
			ok = 0
	if not w.ub(0, 0) & 4:
		return ok
	return M13_LINE.get(hooks.notice(0x12D), 0)


static func m13_init(w: Pd2World, hooks: Hooks) -> int:
	for p in [[0x50AD95, 7], [0x50AD97, 7], [0x50AD99, 0xE], [0x50AD9B, 0xD], [0x50AD9F, 0xD], [0x50ADA3, 0xD],
			[0x50AD9D, 0xE], [0x50ADA1, 0xE], [0x50ADA5, 0], [0x50ADA7, 0], [0x50ADA9, 0], [0x50ADAB, 0],
			[0x50ADAD, 0], [0x50ADAF, 0]]:
		w.set_ds16(p[0], p[1])
	for i in 0x20:
		w.ds[0xB1 + i] = w.mem8(0x51C5D8 + i)
		w.ds[0xD1 + i] = w.mem8(0x51C5F8 + i)
	set_506651(w, 0xA8)
	w.mem_write(0x524298, 0)
	var level := hooks.fade_level()
	var r := hooks.fade(100)
	if r == -3 or r == -2:
		return 0x20000 if r == -3 else 0x40000
	if r == -1:
		return 0x10000
	r = hooks.end_dialog(0x12E)
	if r == -102 or r == -101:
		return 0x20000 if r == -102 else 0x40000
	if r == -100:
		return 0x10000
	if w.crew[4] <= Flight.s16(w.ds16(0x50AD92)):
		var c: int = M13_LINE.get(hooks.notice(0x12D), 0)
		if c:
			return c
		w.crew[4] = (w.ds16(0x50AD92) + 1) & 0xFF
	r = hooks.fade(level)
	if r == -3 or r == -2:
		return 0x20000 if r == -3 else 0x40000
	if r == -1:
		return 0x10000
	w.mem_write(0x524298, 1)
	for k in 254:
		var m := w.sb(k, 0xC)
		if w.sb(k, 0x36) < 3 and (m == -1 or Flight._machine_class(w, m) == 0):
			if m == 6:
				Equipment.free_all(w, k)
			else:
				for s in 6:
					var l := w.sb(k, 15 + 2 * s)
					if 5 < l and (l < 8 or l == 0x15):
						Equipment.free_slot(w, k, s)
				for p in 12:
					var a := w.sb(k, 27 + 2 * p)
					if 0xE < a and (a < 0x11 or a == 0x29):
						Equipment.free_pocket(w, k, p)
	for a: int in [0x50665A, 0x50667A, 0x50667B, 0x5066E3, 0x5066E4, 0x5066FD]:
		w.mem_write(a, 0)
	return 0


static func m13_menu(w: Pd2World, u: int) -> Array:
	if w.ds8(0x50AD6E) & 1:
		return [0, -1]
	return [1, 0x51C6F0]


static func m13_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	if w.ds8(0x50AD6E) & 1:
		return 0
	var n := (0xC - (w.ds8(0x50AD4E) >> 1 & 0x1F)) * 5
	var h := hooks.talk(Pd2World.s8(w.crew[16 * w.sb(u, 0xB) + 1]), 0x12A, [n], -1, 0)
	if h in AI_ABORT:
		hooks.talk_close(-2)
		return h
	hooks.talk_close(h)
	return 0


static func m13_alive47(w: Pd2World) -> bool:
	return w.ub(0x2F, 0xD) != 0 and not w.ub(0x2F, 0) & 1


static func m13_end_code(w: Pd2World) -> int:
	if not w.ds8(0x50AD6E) & 1:
		return 0x83
	if w.ub(0x2F, 0xD) == 0 or w.ub(0x2F, 0) & 1 or w.ds8(0x50AD70) & 1:
		return 0x80
	return 0x82


static func m13_scenario(w: Pd2World, hooks: Hooks) -> int:
	var msg := 0x128
	if not w.ds8(0x50AD6E) & 1:
		msg = 0x127
	elif w.ub(0x2F, 0xD) == 0 or w.ub(0x2F, 0) & 1:
		msg = 0x129
	var h := hooks.talk(m13_face(w, 0), msg, [], -1, 0)
	if h in AI_ABORT:
		hooks.talk_close(-2)
		return h
	hooks.talk_close(h)
	var c := m13_end_code(w)
	w.set_ds8(0x50ADF2, 0x82 if c == 0x83 else c)
	return 0


## a crew's portrait (crew +1, signed)
static func m13_face(w: Pd2World, c: int) -> int:
	return Pd2World.s8(w.crew[16 * c + 1])


static func m13_lowest_crew(w: Pd2World, grp: int) -> int:
	var v := 0xFF
	for j in 16:
		var m := g(w, grp, 6 + j)
		if m != 0xFF and w.sb(m, 0xB) < v:
			v = w.sb(m, 0xB)
	return v


static func m13_speaker(w: Pd2World, hooks: Hooks) -> int:
	for k: int in [1, 0x10]:
		if w.ub(k, 0) & 4 and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF:
			return k
	var v := 0xFF
	if w.ds8(0x50AD7C) & 1:
		v = m13_lowest_crew(w, 4)
	if v == 0xFF:
		v = m13_lowest_crew(w, 0)
		if v == 0xFF:
			v = m13_lowest_crew(w, 2)
			if v == 0xFF:
				var c: int = M13_LINE.get(hooks.line(0x51C7A4), 0)
				if c:
					return c
	return v


static func m13_portrait(rng: Pd2Random, k: int, zero := -1) -> int:
	if k == 0 and zero != -1:
		return zero
	if k == 1:
		return 0xA
	if k == 0x10:
		return 0xB
	return (rng.r16(100) & 0xFFFF & 1) + 0xD


static func m13_hurt(w: Pd2World, rng: Pd2Random) -> void:
	for k in 254:
		if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 4 and w.ub(k, 0) & 1:
			if (rng.r16(100) & 0xFFFF) & 3 != 2:
				mark_crew(w, w.ub(k, 0xB), 2)


static func m13_set_occ(w: Pd2World, x: int, y: int, k: int) -> void:
	var i := x + MAP * y
	if i < 0 or i >= MAP * MAP:
		w.fault = "0x46ECB0 outside the layer"
		return
	w.O[i] = (k + 1) & 0xFF


static func m13_end(w: Pd2World, hooks: Hooks) -> int:
	for k in 254:
		if w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4:
			return w.ds8(0x50ADF2)
	if not w.ds8(0x50AD6E) & 1:
		var msg := 0x132
		var code := 0x82
		if Flight.group_alive(w, 0x15) + Flight.group_alive(w, 0x16) == 0:
			msg = 0x16F
			code = 0x83
		w.set_ds8(0x50ADF2, code)
		var h := hooks.talk(m13_face(w, 0), msg, [], -1, 0)
		if not h in AI_ABORT:
			hooks.talk_close(h)
			return code
		hooks.talk_close(-2)
		return h
	var msg2 := 0x12F
	var code2 := 0x82
	if w.ub(0x2F, 0xD) == 0 and w.ub(0x2F, 0) & 1:
		msg2 = 0x131
		code2 = 0x80
	if w.ds8(0x50AD7A) & 1:
		var res := radio_scene(w, hooks, [["face", 0x11, 0x2A, 0], ["say", 0x131 if code2 == 0x80 else 0x130, 0x2A]])
		if res:
			return res
		hooks.flight.radio_close(-1)
		w.set_ds8(0x50ADF2, code2)
		return code2
	var h2 := hooks.talk(m13_face(w, 0), msg2, [], -1, 0)
	if h2 in AI_ABORT:
		hooks.talk_close(-2)
		return h2
	hooks.talk_close(h2)
	w.set_ds8(0x50ADF2, code2)
	return code2


## 0x4B7250(dst, src) on arrays of 35 (a stack buffer holds null where never written)
static func m13_group_copy(dst: Array, src: Array) -> String:
	dst[0] = src[0]
	dst[2] = src[2]
	dst[3] = src[3] & 1 if dst[3] == null else (src[3] ^ dst[3]) & 1 ^ dst[3]
	var n := 0
	for i in 16:
		var v: Variant = src[6 + i]
		if v == null:
			return "m13 group copy: an unset member slot (stack garbage)"
		if v == 0xFF:
			dst[6 + i] = 0xFF
		else:
			dst[6 + n] = v
			n += 1
			src[6 + i] = 0xFF
	dst[5] = n
	for o in range(0x16, 0x23):
		dst[o] = src[o]
	return ""


static func m13_group_get(w: Pd2World, grp: int) -> Array:
	var a := []
	for f in 35:
		a.append(g(w, grp, f))
	return a


static func m13_group_put(w: Pd2World, grp: int, a: Array) -> void:
	for f in 35:
		if a[f] != null:
			set_g(w, grp, f, a[f])


## a group copied into another (both group tables)
static func m13_copy_groups(w: Pd2World, dst: int, src: int) -> void:
	var d := m13_group_get(w, dst)
	var s := m13_group_get(w, src)
	m13_group_copy(d, s)
	m13_group_put(w, dst, d)
	m13_group_put(w, src, s)


static func m13_pick2(w: Pd2World, st: Dictionary) -> int:
	var rows := []
	var step := Flight.s16(w.ds16(0x50AD92))
	for c in 64:
		if w.crew[16 * c + 2] == 0 and w.crew[16 * c + 4] <= step:
			var k := -1
			for j in 254:
				if w.sb(j, 0xB) == c:
					k = j
					break
			if k != -1 and not w.ub(k, 0) & 0xC and w.ub(k, 0x36) == 0:
				rows.append(c)
	if rows.size() > 1:
		for i in rows.size() - 1:
			for j in range(i + 1, rows.size()):
				if Pd2World.s8(w.crew[16 * rows[i] + 9]) < Pd2World.s8(w.crew[16 * rows[j] + 9]):
					var t: int = rows[i]
					rows[i] = rows[j]
					rows[j] = t
		st["a"] = rows[0]
		if w.crew[16 * rows[0] + 8] & 1:
			st["b"] = rows[1]
			return 2
		var i2 := 1
		while i2 < rows.size() and not w.crew[16 * rows[i2] + 8] & 1:
			i2 += 1
		if i2 != rows.size():
			st["b"] = rows[i2]
			return 2
	return 0


static func m13_place4(w: Pd2World, rng: Pd2Random, P: int) -> int:
	var L0 := Ai.spiral(w.sb(P, 9), w.sb(P, 10), 4)
	var i0 := rng.r16(L0.size() - 1) & 0xFFFF
	var p0: Vector2i = L0[i0]
	var L := []
	for q: Vector2i in Ai.spiral(p0.x, p0.y, 3):
		L.append([q.x, q.y])
	var free := 0
	for q: Array in L:
		if occupant_raw(w, q[0], q[1]) == -1:
			free += 1
	if w.fault != "":
		return 0
	var cnt := mini(free, g(w, 4, 5))
	var rc0 := w.ds8(0x50AD7A) >> 1 & 0x1F
	var rc1 := w.ds8(0x50AD7C) >> 1 & 0x1F
	var spins := 0
	while cnt:
		var j := 0
		while true:
			spins += 1
			if spins > 100000:
				if w.safe_hit("H11", "mission 13 group 4: no empty hex left (the game loops): the rest stay off the map"):
					cnt = 0
					break
				w.fault = "m13 group 4: no empty hex left (the game loops forever)"
				return 0
			j = rng.r16(L.size()) & 0xFFFF
			if occupant_raw(w, L[j][0], L[j][1]) == -1 and L[j][0] != 0:
				break
		if cnt == 0:
			break
		var m := -1
		for q in 16:
			var mm := g(w, 4, 6 + q)
			if mm != 0xFF and not w.ub(mm, 0) & 8:
				m = mm
				break
		if m == -1:
			if w.safe_hit("H11", "mission 13 group 4: every member already on the map (the game loops): placing ends"):
				break
			w.fault = "m13 group 4: every member on the map (the game loops forever)"
			return 0
		var crew := w.ub(m, 0xB)
		for o in 55:
			w.setb(m, o, w.mem8(0x51C680 + o))
		w.setb(m, 0xB, crew)
		var c := Pd2World.s8(crew)
		if not w.ds8(0x50AD7A) & 0x40 or (c != rc0 and c != rc1):
			w.setb(m, 9, L[j][0])
			w.setb(m, 10, L[j][1])
			L[j][0] = 0
		else:
			var placed := false
			for base: int in [0x51C638, 0x51C658]:
				for q in 4:
					var px := static_s16(w, base + 4 * q)
					var py := static_s16(w, base + 4 * q + 2)
					if occupant_raw(w, px, py) == -1:
						w.setb(m, 9, px)
						w.setb(m, 10, py)
						placed = true
						break
				if placed:
					break
			if not placed:
				w.setb(m, 9, 0xFF)
		w.setb(m, 0x36, 0)
		w.setb(m, 5, (w.ub(P, 5) ^ w.ub(m, 5)) & 7 ^ w.ub(m, 5))
		if w.ub(m, 9) != 0xFF:
			w.setb(m, 0, w.ub(m, 0) | 0xC)
			m13_set_occ(w, w.sb(m, 9), w.sb(m, 10), m)
		w.setb(m, 0, w.ub(m, 0) & 0x8C)
		w.setb(m, 1, 0)
		w.setb(m, 2, w.ub(m, 2) & 0xF0)
		w.setb(m, 4, w.ub(m, 4) & 0xCF)
		if c != 0:
			var hurt := not ((c == rc0 or c == rc1) and w.crew[16 * c + 8] & 1 == 1)
			if hurt:
				var o2 := 55 * m + 27 + 2 * (w.ub(m, 18) & 0xF)
				w.units[o2] = 0xFF
				w.units[o2 + 1] = w.units[o2 + 1] & 0xC0
				w.setb(m, 17, 0xFF)
		if (rng.r16(100) & 0xFFFF) & 1 == 0:
			w.setb(m, 2, w.ub(m, 2) & 0xF9 | 9)
			w.setb(m, 0xD, (rng.r16(0x14) & 0xFFFF) + 0x50)
		else:
			w.setb(m, 1, w.ub(m, 1) & 3 | 0x94)
			w.setb(m, 0xD, (rng.r16(0x19) & 0xFFFF) + 0x4B)
		cnt -= 1
	return 0


static func m13_ds95(w: Pd2World) -> Vector2i:
	return Vector2i(Flight.s16(w.ds16(0x50AD95)), Flight.s16(w.ds16(0x50AD97)))


static func m13_name(w: Pd2World, c: int) -> Array:
	return ["crew", Pd2World.s8(w.crew[16 * c])]


static func m13_near47(w: Pd2World) -> int:
	var x47 := w.sb(0x2F, 9)
	var y47 := w.sb(0x2F, 10)
	var n := 0
	for k in 254:
		var f := w.ub(k, 0)
		if w.ub(k, 0x36) == 0 and f & 4 and f & 8 and w.ub(k, 0xD) and not f & 1 \
				and absi(w.sb(k, 9) - x47) < 8 and absi(w.sb(k, 10) - y47) < 8:
			n += 1
	return n


static func m13_counter(w: Pd2World, a: int) -> void:
	var v := w.ds8(a)
	w.set_ds8(a, v ^ ((v & 0xFE) + 2 ^ v) & 0x3E)


static func m13_last_blast(w: Pd2World, rng: Pd2Random, hooks: Hooks, st: Dictionary) -> int:
	var res := script_blast_open(w, hooks)
	if res in AI_ABORT:
		return res
	var skip := false
	var cnt := 0
	for k in 254:
		var f := w.ub(k, 0)
		if w.sb(k, 0x36) > 2 and w.ub(k, 0xD) and not f & 1 and f & 4 and f & 8:
			var x := w.sb(k, 9)
			var y := w.sb(k, 10)
			res = hooks.scroll(x, y)
			if res in AI_ABORT:
				return res
			if skip:
				hooks.blast_at(x, y)
			else:
				res = hooks.blast_start(x, y)
				if res in AI_ABORT:
					return res
				if res == 0x80000:
					skip = true
				if not skip:
					var bl := blast(w, hooks, x, y, skip)
					if bl[0]:
						return bl[0]
					skip = bl[1]
			Action.take_off_map(w, k)
			cnt += 1
	res = hooks.blast_close()
	if res == 0x10000 or res == 0x20000:
		return res
	var spk := m13_speaker(w, hooks)
	if spk in AI_ABORT:
		return spk
	st["spk"] = spk
	if spk != 0xFF and cnt:
		var h := hooks.talk(m13_face(w, spk), 0x167, [], -1, 0)
		if h in AI_ABORT:
			hooks.talk_close(-2)
			return h
		hooks.talk_close(-2)
	res = radio_scene(w, hooks, [["face", 5, 0x3A, null], ["say", 0x14D, 0x3A], ["say", 0x166, 0x3A],
			["face", func() -> int: return m13_portrait(rng, spk, 0x16), 0xB, null], ["say", 0x128, 0xB]])
	if res:
		return res
	hooks.flight.radio_close(-1)
	w.set_ds8(0x50ADF2, 0x82)
	w.set_ds8(0x50AD7E, w.ds8(0x50AD7E) | 1)
	return 0


static func m13_board(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if w.ub(0x2E, 0xD) and not w.ub(0x2E, 0) & 1:
		w.setb(0x2F, 15, w.mem8(0x51C68F))
		w.setb(0x2F, 16, w.mem8(0x51C690))
		var o := 55 * 0x2F + 28 + 2 * (w.ub(0x2F, 16) & 0xF)
		w.units[o] = w.units[o] & 0xC1 | 1
		var x := w.sb(0x2E, 9)
		var y := w.sb(0x2E, 10)
		w.setb(0x2E, 0, w.ub(0x2E, 0) | 0x10)
		var res := script_blast_open(w, hooks)
		if res in AI_ABORT:
			return res
		w.setb(0x2F, 0, w.ub(0x2F, 0) | 0x10)
		m13_set_occ(w, x, y, 0x2E)
		if w.on_map(x, y):                                  # 0x46EED0: the hex's F bit 1
			w.F[x + MAP * y] |= 2
		res = hooks.redraw_hex(x, y)
		if res == 0x10000 or res == 0x20000:
			return res
		res = hooks.scroll(w.sb(0x2F, 9), w.sb(0x2F, 10))
		if res in AI_ABORT:
			return res
		res = hooks.ui_wait(1000)
		if res == 1 or res == 2:
			return 0x40000 if res == 1 else 0x20000
		if not hooks.options & 0x10:      # 0x40F730 for 0x40F590(0x2F, 0): 0x2F turns to 0x2E's hex
			var lid := w.launcher_id(0x2F, 0)
			Action.anim_shooter(w, rng, hooks, 0x2F, w.sb(0x2F, 9) if w.active(0x2F) else -1,
					w.launcher(lid, 9) >> 4 if lid != -1 else 9, x, y)
		res = hooks.blast_start(x, y)
		if res in AI_ABORT:
			return res
		res = hooks.shot_anim()
		if res in AI_ABORT:
			return res
		res = hooks.hit_anim()
		if res in AI_ABORT:
			return res
		Action.destroy(w, 0x2E)
		if w.on_map(x, y):                                  # 0x46EF70
			w.F[x + MAP * y] &= 0xFD
		res = hooks.redraw_hex(x, y)
		if res == 0x10000 or res == 0x20000:
			return res
		res = hooks.blast_close()
		if res == 0x10000 or res == 0x20000:
			return res
		res = hooks.scroll(w.sb(0x2F, 9), w.sb(0x2F, 10))
		if res in AI_ABORT:
			return res
		var lst := []
		for i in 16:
			if lst.size() > 3:
				break
			var m := g(w, 0, 6 + i)
			if m != 0xFF and m != 1:
				lst.append(m)
			if lst.size() != 4:
				m = g(w, 2, 6 + i)
				if m != 0xFF and m != 1:
					lst.append(m)
		var n := lst.size()
		if n > 1:
			var hs := []
			for idx in n:
				var h := hooks.talk(m13_face(w, lst[idx]), 0x11F + idx, [], -1, ((3 + idx) & 3) + 1)
				hs.append(h & 0xFF)                          # (the game keeps a byte: no abort is caught)
			var prev := n - 1
			for j in 3:
				var i := 0
				while true:
					i = rng.r16(n) & 0xFFFF
					if i != prev:
						break
				res = hooks.talk_more(hs[i], 0x123 + j, [])
				if res in AI_ABORT:
					hooks.talk_close(-2)
					return res
				prev = i
			var h0 := hooks.talk(m13_face(w, 0), 0x51C728, [m13_name(w, lst[0])], -1, 0)
			if h0 in AI_ABORT:
				hooks.talk_close(-2)
				return h0
			for i in range(1, n):
				res = hooks.talk_more(h0, 0x51C730, [m13_name(w, lst[i])])
				if res in AI_ABORT:
					hooks.talk_close(-2)
					return res
			res = hooks.talk_more(h0, 0x126, [])
			if res in AI_ABORT:
				hooks.talk_close(-2)
				return res
			hooks.talk_close(h0)
			hooks.talk_close(-2)
			var h2 := hooks.talk(m13_last_face(w, lst, hs), 0x15F, [], -1, 0)
			if h2 in AI_ABORT:
				hooks.talk_close(-2)
				return h2
			hooks.talk_close(h2)
	w.set_ds8(0x50AD6C, w.ds8(0x50AD6C) | 1)
	return 0


## 0x15F's portrait: the game takes the second window's slot as the face (D1: its speaker's)
static func m13_last_face(w: Pd2World, lst: Array, hs: Array) -> int:
	return m13_face(w, lst[1]) if w.fix_bugs else int(hs[1])


## groups 21 / 22 sent to unit 0x2F's hex. The game writes group 21's x twice, y over x (M3).
static func m13_chase(w: Pd2World) -> void:
	var bl := w.ub(0x2F, 9)
	for i in 16:
		var m := g(w, 0x15, 6 + i)
		if m != 0xFF:
			w.setb(m, 7, bl)
			w.setb(m, 8 if w.fix_bugs else 7, w.ub(0x2F, 10))
			bl = w.ub(0x2F, 9)
		m = g(w, 0x16, 6 + i)
		if m != 0xFF:
			w.setb(m, 7, bl)
			w.setb(m, 8, w.ub(0x2F, 10))
			bl = w.ub(0x2F, 9)


static func m13_place_at(w: Pd2World, k: int, x: int, y: int) -> void:
	w.setb(k, 0xD, 100)
	w.setb(k, 10, y)
	w.setb(k, 0, w.ub(k, 0) & 0xFE)
	w.setb(k, 9, x)
	m13_set_occ(w, x, y, k)


static func m13_pt(w: Pd2World, a: int) -> Vector2i:
	return Vector2i(static_s16(w, a), static_s16(w, a + 2))


static func m13_escape(w: Pd2World, rng: Pd2Random, hooks: Hooks, st: Dictionary) -> int:
	if not w.ds8(0x50AD6C) & 1 and not w.ub(0x2E, 0) & 0x10:
		Action.take_off_map(w, 0x2E)
	set_g(w, 0x14, 5, 0)
	var n20 := 0
	for i in 16:
		var m := g(w, 0x13, 6 + i)
		if m != 0xFF:
			if w.sb(m, 0xC) == 6:
				set_g(w, 0x14, 6 + n20, m)
				n20 += 1
				set_g(w, 0x13, 5, g(w, 0x13, 5) - 1)
				set_g(w, 0x13, 6 + i, 0xFF)
				set_g(w, 0x14, 5, g(w, 0x14, 5) + 1)
			else:
				w.setb(m, 0x36, 1)
				var rr := hooks.redraw_hex(w.sb(m, 9), w.sb(m, 10))
				if rr == 0x10000 or rr == 0x20000:
					return rr
	var a29 := w.mem8(M13_AMMO + 12 * 0x29)
	var a10 := w.mem8(M13_AMMO + 12 * 0x10)
	var K := 0x2F
	w.setb(K, 19, 6)
	w.setb(K, 16, w.ub(K, 16) & 0xC6 | 6)
	w.setb(K, 15, 0x15)
	w.setb(K, 21, 6)
	w.setb(K, 39, 0x29)
	w.setb(K, 20, w.ub(K, 20) & 0xC8 | 8)
	w.setb(K, 43, 0x10)
	w.setb(K, 45, 0x10)
	w.setb(K, 22, w.ub(K, 22) & 0xC9 | 9)
	w.setb(K, 40, (a29 - 1) & 0x3F)
	w.setb(K, 44, a10 & 0x3F)
	w.setb(K, 46, a10 & 0x3F)
	for p: int in [2, 3, 4]:
		w.setb(K, 27 + 2 * p, 0x29)
		w.setb(K, 28 + 2 * p, a29 & 0x3F)
	w.setb(K, 37, 0x10)
	w.setb(K, 38, a10 & 0x3F)
	var f0 := m13_face(w, 0)
	var h := hooks.talk(f0, 0x134, [], -1, 0)
	if h in AI_ABORT:
		hooks.talk_close(-2)
		return h
	for msg: int in [0x135 if w.ds8(0x50AD6C) & 1 else 0x136, 0x137, 0x138, 0x139]:
		var r0 := hooks.talk_more(h, msg, [])
		if r0 in AI_ABORT:
			hooks.talk_close(-2)
			return r0
	hooks.talk_close(h)
	var hA := hooks.talk(f0, 0x13A, [], -1, 3)
	if hA in AI_ABORT:
		hooks.talk_close(-2)
		return hA
	hooks.print_text(0x51C788)                              # (its result unchecked)
	hooks.picture()
	var res := hooks.print_text(0x13B, [["machine", w.sb(K, 0xC)]])
	if res == -1 or res == 1 or res == 2:
		return {-1: 0x10000, 1: 0x40000, 2: 0x20000}[res]
	res = hooks.talk_more(hA, 0x13C, [["machine", w.sb(K, 0xC)]])
	if res in AI_ABORT:
		hooks.talk_close(-2)
		return res
	var spk := m13_speaker(w, hooks)
	if spk in AI_ABORT:
		return spk
	st["spk"] = spk
	var hB := hooks.talk(m13_face(w, spk), 0x13D, [], -1, 4)
	if hB in AI_ABORT:
		hooks.talk_close(-2)
		return hB
	hooks.picture()
	for t in [[hA, 0x13E], [hB, 0x13F], [hA, 0x140], [hB, 0x141], [hA, 0x142]]:
		res = hooks.talk_more(t[0], t[1], [])
		if res in AI_ABORT:
			hooks.talk_close(-2)
			return res
	hooks.talk_close(-2)
	# the restore: the game's loop counter is also the copy search's index ([esp + 0x38])
	var ctr := 0
	var k := 0
	var placed := 0
	var d0 := 0
	var bc := 0
	var d8 := 0
	while true:
		if k >= 255:
			w.fault = "m13 restore: the loop walks past the unit table"
			return 0
		var c := w.sb(k, 0xB)
		if w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4 and w.mem8(0x506734 + 16 * c + 3) == 0:
			if w.ub(k, 0xD) == 0 or w.ub(k, 0) & 1:
				ctr = 0x1B
				while ctr <= 0x20 and c != w.sb(ctr, 0xB):
					ctr += 1
				if ctr <= 0x20:
					if c == 1:
						bc = 1
					for o in range(15, 51):
						w.setb(k, o, w.ub(ctr, o))
					w.setb(k, 0x36, 0)
					w.setb(k, 0, w.ub(k, 0) | 0xC)
				var dc := 0x51C638 + d8
				if dc < 0x51C648:
					var p := m13_pt(w, 0x51C638 + d8)
					if occupant_raw(w, p.x, p.y) == -1:
						m13_place_at(w, k, p.x, p.y)
						placed += 1
						d8 += 4
						d0 += 1
					else:
						var cp := m13_pt(w, 0x51C62C + d8)
						var pts := Ai.spiral(cp.x, cp.y, 2)
						if dc > 0x51C638:
							for i in placed:
								var q: Vector2i = pts[i]
								if occupant_raw(w, q.x, q.y) == -1:
									m13_place_at(w, k, q.x, q.y)
									break
				else:
					var p2 := m13_pt(w, 0x51C648 + d8)
					if occupant_raw(w, p2.x, p2.y) == -1:
						var q2 := m13_pt(w, 0x51C64C + d8)
						m13_place_at(w, k, Pd2World.s8(q2.x), Pd2World.s8(q2.y))
						placed += 1
						d8 += 4
						d0 += 1
					else:
						var pts2 := Ai.spiral(p2.x, p2.y, 2)
						for i in placed:
							var q3: Vector2i = pts2[i]
							if occupant_raw(w, q3.x, q3.y) == -1:
								m13_place_at(w, k, q3.x, q3.y)
								break
				if w.fault != "":
					return 0
			else:
				w.setb(k, 0xD, 100)
			if w.ub(k, 0xD) == 100:
				if w.crew[16 * c + 5] == 0xFF:
					Campaign.group_join(w, 0, k)
				w.setb(k, 1, 0)
				w.setb(k, 2, w.ub(k, 2) & 0xF0)
				for s in 6:
					if w.ub(k, 15 + 2 * s) != 0xFF:
						w.setb(k, 16 + 2 * s, w.ub(k, 16 + 2 * s) & 0xCF)
				for p in 12:
					if w.ub(k, 27 + 2 * p) != 0xFF:
						w.setb(k, 28 + 2 * p, w.ub(k, 28 + 2 * p) & 0x3F)
				if ctr != spk:
					var r1 := hooks.redraw_hex(w.sb(k, 9), w.sb(k, 10))
					if r1 == 0x10000 or r1 == 0x20000:
						return r1
					r1 = hooks.scroll(w.sb(k, 9), w.sb(k, 10))
					if r1 in AI_ABORT:
						return r1
					var h3: int
					if bc == 1 and c == 1:
						h3 = hooks.talk(m13_face(w, c), 0x179, [], -1, 4)
					else:
						h3 = hooks.talk(m13_face(w, c), 0x148, [m13_name(w, c)], -1, 4)
					if h3 in AI_ABORT:
						hooks.talk_close(-2)
						return h3
					hooks.talk_close(h3)
		k += 1
		ctr += 1
		if ctr >= 0x40:
			break
	if d0 and not bc:
		var h4 := hooks.talk(m13_face(w, spk), 0x176, [], -1, 4)
		if h4 in AI_ABORT:
			hooks.talk_close(-2)
			return h4
		hooks.talk_close(h4)
	var ro: Variant = hooks.radar_open()
	res = int(ro) if ro != null else Flight.grid_init(w, hooks.flight, 0)
	if res in AI_ABORT:
		return res
	res = radio_scene(w, hooks, [["face", 0x11, 10, null], ["say", 0x143, 10], ["face", 0x12, 0x2B, 0], ["say", 0x144, 0x2B]])
	if res:
		return res
	var p95 := m13_ds95(w)
	res = hooks.ping(p95.x, p95.y)
	if res in AI_ABORT:
		return res
	var tA := []
	var tB := []
	tA.resize(35)
	tB.resize(35)
	var s21 := m13_group_get(w, 0x15)
	var s22 := m13_group_get(w, 0x16)
	m13_group_copy(tA, s21)
	m13_group_copy(tB, s22)
	for t in [[tA, 0x15], [tB, 0x16]]:                # (a member lost leaves a hole: the copy packs
		if null in t[0].slice(6, 22):                  # the rest and never writes the slots past them)
			if w.safe_hit("D7", "mission 13 escape: group %d has holes, the copy's last slots are never written (the game reads its stack): empty" % t[1]):
				for i in range(6, 22):
					if t[0][i] == null:
						t[0][i] = 0xFF
	m13_group_put(w, 0x15, s21)
	m13_group_put(w, 0x16, s22)
	for it in 10:
		Flight.grid_mark(w, p95.x, p95.y, 0x80)
		set_g(w, 0x15, 5, 0)
		set_g(w, 0x16, 5, 0)
		for i in 16:
			set_g(w, 0x15, 6 + i, 0xFF)
			set_g(w, 0x16, 6 + i, 0xFF)
		res = Flight.radar_redraw(w, hooks.flight)
		if res in AI_ABORT:
			return res
		res = hooks.ui_wait(((rng.r16(8) & 0xFFFF) + 1) * 100 / 6)
		if res == 1 or res == 2:
			return 0x40000 if res == 1 else 0x20000
		Flight.grid_mark(w, p95.x, p95.y, 1)
		set_g(w, 0x15, 5, tA[5])
		set_g(w, 0x16, 5, tB[5])
		for i in 16:
			if tA[6 + i] == null or tB[6 + i] == null:
				w.fault = "m13 escape: a member slot of the stack copy never written"
				return 0
			set_g(w, 0x15, 6 + i, tA[6 + i])
			set_g(w, 0x16, 6 + i, tB[6 + i])
		res = Flight.radar_redraw(w, hooks.flight)
		if res in AI_ABORT:
			return res
		res = hooks.ui_wait(((rng.r16(8) & 0xFFFF) + 1) * 100 / 6)
		if res == 1 or res == 2:
			return 0x40000 if res == 1 else 0x20000
	res = radio_scene(w, hooks, [["say", 0x145, 0x2B], ["say", 0x140, 10], ["say", 0x146, 0x2B]])
	if res:
		return res
	for i in 16:
		set_g(w, 0x15, 6 + i, 0xFF)
		set_g(w, 0x16, 6 + i, 0xFF)
	set_g(w, 0x15, 5, 0)
	set_g(w, 0x16, 5, 0)
	for t in [[0x11, tA], [0x12, tB]]:
		var grp: int = t[0]
		var d := m13_group_get(w, grp)
		var e: String = m13_group_copy(d, t[1])
		if e != "":
			w.fault = e
			return 0
		m13_group_put(w, grp, d)
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				w.setb(m, 0x36, 1)
		set_g(w, grp, 2, g(w, grp, 2) & 0xF3 | 2)
	Flight.grid_mark(w, p95.x, p95.y, 0x80)
	Flight.grid_mark(w, p95.x, p95.y, 1)
	res = Flight.radar_redraw(w, hooks.flight)
	if res in AI_ABORT:
		return res
	res = radio_scene(w, hooks, [["say", 0x147, 0x2B]])
	if res:
		return res
	hooks.flight.radio_close(-1)
	w.set_ds8(0x50AD6E, w.ds8(0x50AD6E) & 0xC1 | 1)
	w.setb(0x2F, 3, w.ub(0x2F, 3) & 0xF7 | 7)
	return 0


static func m13_escorts_back(w: Pd2World, hooks: Hooks) -> int:
	for t in [[0x15, 0x11], [0x16, 0x12]]:
		m13_copy_groups(w, t[0], t[1])
		for j in 16:
			var m := g(w, t[0], 6 + j)
			if m != 0xFF:
				w.setb(m, 0x36, 3)
		set_g(w, t[1], 5, 0)
	var ro: Variant = hooks.radar_open()
	var res: int = int(ro) if ro != null else Flight.grid_init(w, hooks.flight, 0)
	if res in AI_ABORT:
		return res
	res = radio_scene(w, hooks, [["face", 0x12, 10, null], ["say", 0x149, 10], ["face", 0x11, 0x2B, 0],
			["say", 0x14A, 0x2B], ["say", 0x14B, 10], ["say", 0x14C, 0x2B]])
	if res:
		return res
	hooks.flight.radio_close(-1)
	w.set_ds8(0x50AD76, w.ds8(0x50AD76) | 1)
	return 0


static func m13_pursuit(w: Pd2World, rng: Pd2Random, hooks: Hooks, st: Dictionary) -> int:
	var res := radio_scene(w, hooks, [["face", 5, 0x3A, null], ["say", 0x14D, 0x3A], ["say", 0x165, 0x3A]])
	if res:
		return res
	var spk := m13_speaker(w, hooks)
	if spk in AI_ABORT:
		return spk
	st["spk"] = spk
	var msg := 0x11C if g(w, 0, 5) + g(w, 2, 5) == 1 else 0x14E
	res = radio_scene(w, hooks, [["face", func() -> int: return m13_portrait(rng, spk), 0xB, null], ["say", msg, 0xB]])
	if res:
		return res
	var x95 := w.ds8(0x50AD95)
	var y97 := w.ds8(0x50AD97)
	for grp in range(0x1E, 0x22):
		set_g(w, grp, 2, g(w, grp, 2) & 0xDF | 0x10)
		set_g(w, grp, 0x1D, 0)
		set_g(w, grp, 0x1E, 0)
		if grp < 0x20:
			set_g(w, grp, 0x18, x95)
			set_g(w, grp, 0x16, x95)
			set_g(w, grp, 0x19, y97 - 1)
			set_g(w, grp, 0x17, y97 - 1)
			set_g(w, 0x1F, 0x1C, 0x32)
		else:
			set_g(w, grp, 0x18, x95 - 1)
			set_g(w, grp, 0x16, x95 - 1)
			set_g(w, grp, 0x19, y97)
			set_g(w, grp, 0x17, y97)
			set_g(w, 0x21, 0x1C, 0x32)
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				w.setb(m, 3, w.ub(m, 3) & 0xF1 | 1)
		Flight.grid_mark(w, Pd2World.s8(g(w, grp, 0x16)), Pd2World.s8(g(w, grp, 0x17)), 1)
	res = Flight.radar_redraw(w, hooks.flight)
	if res in AI_ABORT:
		return res
	res = radio_scene(w, hooks, [["say", 0x14F, 0xB], ["close", 3], ["face", 0x16, 0x2A, 0], ["say", 0x164, 0x2A]])
	if res:
		return res
	hooks.flight.radio_close(-1)
	w.set_ds8(0x50AD78, w.ds8(0x50AD78) | 1)
	return 0


static func m13_rescue(w: Pd2World, rng: Pd2Random, hooks: Hooks, st: Dictionary) -> int:
	var n := 0
	var mm := 0
	for k in 254:
		var f := w.ub(k, 0)
		if w.ub(k, 0x36) == 0 and f & 4 and f & 8 and w.ub(k, 0xD) and not f & 1 and w.ub(k, 9) != 0xFF:
			n += 1
			if w.ub(k, 0xC) == 1 or w.ub(k, 0xC) == 4:
				mm += 1
	if n >= 4 and mm:
		return 0
	var res := radio_scene(w, hooks, [["face", 0x16, 10, null], ["say", 0x150, 10], ["face", 0x11, 0x2B, 0],
			["say", 0x151, 0x2B], ["say", 0x152, 10], ["say", 0x153, 0x2B], ["close", 2]])
	if res:
		return res
	set_g(w, 4, 2, g(w, 4, 2) | 1)
	for f: int in [0x1A, 0x16, 0x18]:
		set_g(w, 4, f, w.ds8(0x50AD95))
	for f: int in [0x1B, 0x17, 0x19]:
		set_g(w, 4, f, w.ds8(0x50AD97))
	set_g(w, 4, 3, g(w, 4, 3) & 0xFE)
	set_g(w, 4, 0x1C, 0)
	set_g(w, 4, 0x22, 0)
	if m13_pick2(w, st) and w.ds8(0x50AD72) & 1:
		var a: int = st["a"]
		var b: int = st["b"]
		w.set_ds8(0x50AD7A, (a & 0x1F) << 1 | w.ds8(0x50AD7A) & 0xC1 | 0x40)
		w.set_ds8(0x50AD7C, (b & 0x1F) << 1 | w.ds8(0x50AD7C) & 0xC1)
		res = radio_scene(w, hooks, [["say", 0x155, 10, [m13_name(w, a)]], ["face", 0x12, 0x2B, 0],
				["say", 0x156, 0x2B], ["say", 0x157, 10]])
		if res:
			return res
		for c: int in [a, b]:
			Campaign.group_join(w, 4, c)
			w.crew[16 * c + 6] &= 0xFC
		hooks.flight.radio_close(2)
	m13_pick2(w, st)
	if not st.has("a") or not st.has("b"):
		w.fault = "m13 rescue: the crews read from the stack never set"
		return 0
	var a2: int = st["a"]
	var b2: int = st["b"]
	w.setb(a2, 0xC, 0)
	w.setb(b2, 0xC, 0)
	Campaign.group_join(w, 4, 0)
	w.crew[6] &= 0xFC
	Campaign.group_join(w, 4, a2)
	w.crew[4] = 0
	w.crew[16 * a2 + 6] &= 0xFC
	Campaign.group_join(w, 4, b2)
	w.crew[16 * b2 + 6] &= 0xFC
	res = radio_scene(w, hooks, [["say", 0x154, 10, [m13_name(w, a2)]]])
	if res:
		return res
	hooks.flight.radio_close(-1)
	w.set_ds8(0x50AD7A, w.ds8(0x50AD7A) | 1)
	return 0


static func m13_dest47(w: Pd2World) -> void:
	if not w.ds8(0x50AD6E) & 1 or w.ub(0x2F, 0xD) > 0x1D or w.ub(0x2F, 7) == 1:
		if w.ds8(0x50AD6E) & 1:
			var a := Flight.group_alive(w, 0x15)
			var b := Flight.group_alive(w, 0x16)
			var grp := 0x16 if b > a else 0x15
			var t := w.ds8(0x50AD6E) & 0x3E
			if Flight.group_alive(w, grp) < 4 or t > 0xB:
				w.setb(0x2F, 7, 1)
				w.setb(0x2F, 8, 1)
			elif t < 6:
				w.setb(0x2F, 7, 0x10)
				w.setb(0x2F, 8, 0x12)
			else:
				for j in 16:
					var m := g(w, grp, 6 + j)
					if m != 0xFF:
						w.setb(0x2F, 7, w.ub(m, 9))
						w.setb(0x2F, 8, w.ub(m, 10))
						break
	else:
		w.setb(0x2F, 7, 0x10)
		w.setb(0x2F, 8, 0x12)


## stage 1 of the turn: [true, code] ends the turn, [false] goes on to the first call
static func m13_stage1(w: Pd2World, rng: Pd2Random, hooks: Hooks, st: Dictionary) -> Array:
	if not w.ds8(0x50AD6E) & 1:
		for k in 254:
			var x := w.sb(k, 9)
			var y := w.sb(k, 10)
			if w.ub(k, 0xD) and x != -1 and w.ub(k, 0x36) == 0 and w.ub(k, 0) & 4 and x + y < 6:
				var r0 := hooks.scroll(x, y)
				if r0 in AI_ABORT:
					return [true, r0]
				if Flight.group_alive(w, 0x15) + Flight.group_alive(w, 0x16):
					r0 = hooks.line(0x170)
					if r0 in AI_ABORT:
						return [true, r0]
				# (the family name first here, 0x4B2411-0x4B241E, unlike the other missions)
				var who := Pd2World.s8(w.crew[16 * w.sb(k, 0xB)])
				r0 = hooks.box(0x133, [["family", who], ["crew", who]], 1)
				if r0 in AI_ABORT:
					return [true, r0]
				if r0 == 1:
					if w.ub(k, 0x34) != 0xFF:
						Action.take_off_map(w, w.ub(k, 0x34))
						w.setb(k, 0x34, 0xFF)
					Action.take_off_map(w, k)
	var res := m13_end(w, hooks)
	if res in AI_ABORT:
		return [true, res]
	if res:
		return [true, 0]
	var left := 0xC - (w.ds8(0x50AD4E) >> 1 & 0x1F)
	if left < 1:
		if not w.ds8(0x50AD6E) & 1:
			var h := hooks.talk(m13_face(w, 0), 0x12E, [], -1, 0)
			if h in AI_ABORT:
				hooks.talk_close(-2)
				return [true, h]
			hooks.talk_close(h)
			w.set_ds8(0x50ADF2, 0x82)
			return [true, 0]
	elif not w.ds8(0x50AD6E) & 1 and not w.ds8(0x50AD74) & 1 and (w.ub(0x2F, 0xD) != 100 or w.ub(0x2F, 0) & 1):
		var r1 := hooks.scroll(w.sb(0x2F, 9), w.sb(0x2F, 10))
		if r1 == -1 or r1 == 0x20000 or r1 == 0x40000:
			return [true, r1]
		var h1 := hooks.talk(m13_face(w, 0), 0x12D, [], -1, 0)
		if h1 in AI_ABORT:
			hooks.talk_close(-2)
			return [true, h1]
		hooks.talk_close(h1)
		w.set_ds8(0x50AD74, w.ds8(0x50AD74) | 1)
	if not m13_alive47(w):
		return [false]
	if w.ds8(0x50AD6E) & 1 and not w.ds8(0x50AD7E) & 1:
		if w.ds8(0x50AD7E) & 0x40:
			return [true, m13_last_blast(w, rng, hooks, st)]
		if w.sb(0x2F, 10) + w.sb(0x2F, 9) < 6:
			Action.take_off_map(w, 0x2F)
			w.set_ds8(0x50AD7E, w.ds8(0x50AD7E) | 0x40)
	if w.ds8(0x50AD76) & 1:
		for i in 16:
			for grp: int in [0x15, 0x16]:
				var m := g(w, grp, 6 + i)
				if m != 0xFF:
					w.setb(m, 7, w.ub(0x2F, 9))
					w.setb(m, 8, w.ub(0x2F, 10))
		for grp in range(0x1E, 0x22):
			for j in 16:
				var m2 := g(w, grp, 6 + j)
				if m2 != 0xFF and w.ub(m2, 0) & 8:
					w.setb(m2, 7, w.ub(0x2F, 9))
					w.setb(m2, 8, w.ub(0x2F, 10))
	var six := ""
	if w.ds8(0x50AD6C) & 1 or w.ds8(0x50AD74) & 1:
		six = "df3"
	elif w.ds8(0x50AD6E) & 1:
		six = "4503"
	else:
		if w.ub(0x2F, 0) & 0x10 and m13_near47(w) < 3:
			var r2 := m13_board(w, rng, hooks)
			if r2 or w.fault != "":
				return [true, r2]
		six = "df3"
	if six == "df3":
		if w.ds8(0x50AD6E) & 1 or w.ds8(0x50AD74) & 1 or not m13_alive47(w):
			six = "4503"
		else:
			var b25 := Flight.group_alive(w, 0x15) < 7 or Flight.group_alive(w, 0x16) < 7
			if b25:
				w.set_ds8(0x50AD6E, w.ds8(0x50AD6E) | 0x40)
			var n := m13_near47(w)
			var dests := false
			if w.ds8(0x50AD72) & 1 or w.ds8(0x50AD6C) & 1 or b25:
				if n > 2:
					dests = true
				else:
					var go := true
					if w.ds8(0x50AD6C) & 1 and not w.ds8(0x50AD72) & 1 and not b25:
						m13_counter(w, 0x50AD6E)
						go = w.ds8(0x50AD6E) & 0x3E == 4
					if go:
						var r3 := m13_escape(w, rng, hooks, st)
						if r3 or w.fault != "":
							return [true, r3]
			elif n > 2:
				dests = true
			if dests:
				m13_chase(w)
	if six == "4503":
		var v := w.ds8(0x50AD6E)
		if v & 1 and v & 0x3E < 0x3C:
			m13_counter(w, 0x50AD6E)
	if not w.ds8(0x50AD76) & 1 and w.ds8(0x50AD6E) & 1:
		if w.ds8(0x50AD76) & 0x3E == 2:
			var r4 := m13_escorts_back(w, hooks)
			if r4:
				return [true, r4]
		else:
			m13_counter(w, 0x50AD76)
	if not w.ds8(0x50AD78) & 1 and w.ds8(0x50AD6E) & 1:
		if w.ds8(0x50AD78) & 0x3E == 4:
			var r5 := m13_pursuit(w, rng, hooks, st)
			if r5:
				return [true, r5]
		else:
			m13_counter(w, 0x50AD78)
	if w.ds8(0x50AD78) & 1 and not w.ds8(0x50AD7A) & 1:
		var r6 := m13_rescue(w, rng, hooks, st)
		if r6 or w.fault != "":
			return [true, r6]
	m13_dest47(w)
	return [false]


static func m13_stage0(w: Pd2World, rng: Pd2Random, hooks: Hooks, st: Dictionary) -> Array:
	w.mission_turn = (w.mission_turn + 1) & 0xFFFF
	var res := flight_turn(w, rng, hooks)
	if res in AI_ABORT:
		return [true, res]
	if not w.ds8(0x50AD7A) & 1 or w.ds8(0x50AD7C) & 1:
		res = m13_end(w, hooks)
		if res in AI_ABORT:
			return [true, res]
		if res:
			return [true, 0]
	var f0 := m13_face(w, 0)
	if w.ds8(0x50AD4E) & 1 and not w.ds8(0x50AD6E) & 1 and not w.ds8(0x50AD72) & 1:
		m13_counter(w, 0x50AD4E)
		var left := 0xC - (w.ds8(0x50AD4E) >> 1 & 0x1F)
		if left == 0:
			var h := hooks.talk(f0, 0x12E, [], -1, 0)
			if h in AI_ABORT:
				hooks.talk_close(-2)
				return [true, h]
			hooks.talk_close(h)
			w.set_ds8(0x50ADF2, 0x82)
			m13_hurt(w, rng)
			return [true, 0]
		var h1 := hooks.talk(f0, 0x11D, [left * 5], -1, 0)
		if h1 in AI_ABORT:
			hooks.talk_close(-2)
			return [true, h1]
		if left < 3:
			var r1 := hooks.talk_more(h1, 0x11E, [])
			if r1 in AI_ABORT:
				hooks.talk_close(-2)
				return [true, r1]
			if w.ds8(0x50AD4E) >> 1 & 0x1F == 0xB and not w.ds8(0x50AD74) & 1:
				w.set_ds8(0x50AD72, w.ds8(0x50AD72) | 1)
		hooks.talk_close(h1)
	if w.ds8(0x50AD7A) & 1 and not w.ds8(0x50AD7C) & 1:
		res = radio_scene(w, hooks, [["face", 0x11, 0x2A, 0], ["say", 0x158, 0x2A], ["face", 0x16, 0xB, null],
				["say", 0x159, 0xB], ["say", 0x15A, 0x2A], ["say", 0x15B, 0xB], ["say", 0x15C, 0x2A],
				["say", 0x15D, 0xB], ["close", -1]])
		if res:
			return [true, res]
		res = hooks.wait()
		if res == 1 or res == 2:
			return [true, 0x40000 if res == 1 else 0x20000]
		var p95 := m13_ds95(w)
		res = hooks.ping(p95.x, p95.y)
		if res in AI_ABORT:
			return [true, res]
		res = radio_scene(w, hooks, [["face", 0x16, 0x2A, 0], ["face", 4, 0x2A, 1]])
		if res:
			return [true, res]
		var spk := m13_speaker(w, hooks)
		if spk in AI_ABORT:
			return [true, spk]
		st["spk"] = spk
		var p := -1 if spk == 0xFF else m13_portrait(rng, spk)
		if p == -1:
			res = radio_scene(w, hooks, [["say", 0x175, 0x2A]])
		else:
			var spk2 := m13_speaker(w, hooks)
			if spk2 in AI_ABORT:
				return [true, spk2]
			res = radio_scene(w, hooks, [["say", 0x15E, 0x2A, [m13_name(w, spk2)]], ["face", p, 0xB, 0],
					["say", 0x160, 0xB], ["say", 0x161, 0x2A], ["say", 0x162, 0xB], ["say", 0x163, 0x2A]])
		if res:
			return [true, res]
		hooks.flight.radio_close(-1)
		var P := 0x2F
		if not w.ub(0x2F, 0) & 0x10 and p != -1:
			P = m13_speaker(w, hooks)
			if P in AI_ABORT:
				return [true, P]
		m13_place4(w, rng, P)
		if w.fault != "":
			return [true, 0]
		set_g(w, 4, 0x1D, 0)
		set_g(w, 4, 0x1E, 0)
		set_g(w, 4, 2, g(w, 4, 2) & 0xF | 0xA0)
		if w.ds8(0x50AD7A) & 0x3E:
			res = radio_scene(w, hooks, [["face", 0xE, 0x2A, 0], ["say", 0x168, 0x2A], ["face", 0xD, 0xB, 0],
					["say", 0x169, 0xB], ["say", 0x16A, 0x2A], ["say", 0x16B, 0xB], ["close", 2],
					["face", 0x16, 0x2A, 0], ["say", 0x16C, 0x2A, [m13_name(w, w.ds8(0x50AD7A) >> 1 & 0x1F)]],
					["say", 0x16D, 0xB], ["say", 0x16E, 0x2A], ["say", 0x11C, 0xB]])
			if res:
				return [true, res]
			hooks.flight.radio_close(-1)
		w.set_ds8(0x50AD7C, w.ds8(0x50AD7C) | 1)
	return [false]


static func m13_first_call(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	group_scan(w)
	var x95 := w.ds8(0x50AD95)
	var y97 := w.ds8(0x50AD97)
	for grp: int in [0, 2]:
		for f: int in [0x16, 0x18, 0x1A]:
			set_g(w, grp, f, x95)
		for f: int in [0x17, 0x19, 0x1B]:
			set_g(w, grp, f, y97)
		set_g(w, grp, 0x1C, 0)
		set_g(w, grp, 0x22, 0)
	set_g(w, 0x13, 2, g(w, 0x13, 2) & 0xF1)
	set_g(w, 0x13, 5, 2)
	set_g(w, 0x13, 6, 0x2E)
	set_g(w, 0x13, 7, 0x2F)
	w.crew[16 * w.sb(0x2E, 0xB) + 5] = 0x13
	w.crew[16 * w.sb(0x2F, 0xB) + 5] = 0x13
	w.setb(0x2E, 0, w.ub(0x2E, 0) | 0xC)
	w.setb(0x2F, 0, w.ub(0x2F, 0) | 0xC)
	for s: int in [0, 2, 3]:
		var o := 55 * 0x2F + 28 + 2 * (w.ub(0x2F, 16 + 2 * s) & 0xF)
		w.units[o] = w.units[o] & 0xC0
	for p: int in [2, 3, 4, 5]:
		w.setb(0x2F, 27 + 2 * p, 0xFF)
	var res := speech_window(w, rng, hooks)
	if res in AI_ABORT:
		return res
	var R := func(o: int) -> int: return g(w, 0, o)
	var face: Variant = Flight._radio_speaker(w, rng, R)[1]
	if face == null:
		w.fault = "m13 first call: group 0 empty (the face read from the stack)"
		return 0
	res = radio_scene(w, hooks, [["face", 0x11, 0x3A, null], ["say", 0x11A, 0x3A], ["face", face, 0xB, null],
			["say", 0x11B, 0xB], ["say", 0x11C, 0x3A], ["say", 0x12C, 0xB, [0x3C]]])
	if res:
		return res
	hooks.flight.radio_close(-1)
	set_506651(w, (w.ds_506651 + w.mission_turn) & 0xFF)
	w.mission_turn = 0
	hooks.radar_close()
	set_radar_flag(w, 0)
	var pa := 0x51C638
	var pb := 0x51C658
	for i in 16:
		var m := g(w, 0, 6 + i)
		if m != 0xFF:
			w.setb(m, 9, w.mem8(pa))
			w.setb(m, 10, w.mem8(pa + 2))
			w.setb(m, 0, w.ub(m, 0) | 8)
			pa += 4
		m = g(w, 2, 6 + i)
		if m != 0xFF:
			w.setb(m, 9, w.mem8(pb))
			w.setb(m, 10, w.mem8(pb + 2))
			w.setb(m, 0, w.ub(m, 0) | 8)
			pb += 4
	set_g(w, 0, 0x21, g(w, 0, 0x21) & 0xF | 0x70)
	set_g(w, 2, 2, g(w, 2, 2) & 0xEF | 0x20)
	set_g(w, 0, 2, g(w, 0, 2) & 0xEF | 0x20)
	set_g(w, 2, 0x21, g(w, 2, 0x21) & 0xF | 0x70)
	for grp: int in [1, 3]:
		set_g(w, grp, 2, g(w, grp, 2) | 0x30)
		Ai.group_retarget(w, grp, -1, 0)
	var b := 0x1B
	for grp: int in [0, 2, 4, 6]:
		for j in 16:
			var m := g(w, grp, 6 + j)
			if m != 0xFF:
				w.setb(b, 0xB, w.ub(m, 0xB))
				for o in range(15, 51):
					w.setb(b, o, w.ub(m, o))
				w.setb(b, 0x36, 1)
				w.setb(b, 9, 0xFF)
				w.setb(b, 0, w.ub(b, 0) & 0xF3)
				b += 1
	for k: int in [0x2F, 0x2E]:
		var c := w.sb(k, 0xB)
		if w.crew[16 * c + 1] == 0xFF:
			w.crew[16 * c + 1] = 0x24
	for i in 16:
		for grp: int in [0x15, 0x16]:
			var m := g(w, grp, 6 + i)
			if m != 0xFF:
				var c := w.sb(m, 0xB)
				if w.crew[16 * c + 1] == 0xFF:
					w.crew[16 * c + 1] = 0x24
	w.set_ds8(0x50AD4E, w.ds8(0x50AD4E) | 1)
	return 0


static func m13_final(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if not w.ds8(0x50AD6E) & 1:
		return 0
	if m13_alive47(w) and not w.ds8(0x50AD70) & 1:
		return 0
	var msg := 0x172
	var spk := 0
	if w.ds8(0x50AD7C) & 1 and w.ub(0, 0) & 8 and not w.ub(0, 0) & 1 and w.ub(0, 0xD):
		msg = 0x171
	else:
		spk = m13_speaker(w, hooks)
		if spk in AI_ABORT:
			return spk
	var res := 0
	if spk == 0xFF:
		res = radio_scene(w, hooks, [["face", 0x11, 10, null], ["say", 0x17A, 10]])
		if res:
			return res
	else:
		var h := hooks.talk(m13_face(w, spk), msg, [], -1, 0)
		if h in AI_ABORT:
			hooks.talk_close(-2)
			return h
		hooks.talk_close(h)
		var steps := [["face", 0x11, 10, null], ["say", 0x173, 10]]
		if w.ds8(0x50AD78) & 1:
			steps.append(["say", 0x177, 10])
		steps.append(["say", 0x178, 10])
		if spk == 0:
			steps.append(["face", 0x16, 0x2B, 0])
		else:
			steps.append(["face", func() -> int: return m13_portrait(rng, spk), 0x2B, 0])
		steps.append(["say", 0x174, 0x2B])
		res = radio_scene(w, hooks, steps)
		if res:
			return res
	hooks.flight.radio_close(-1)
	w.set_ds8(0x50ADF2, 0x80)
	return 0


static func m13_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var st := {}
	if stage == 0 or stage == 1:
		var r: Array = m13_stage0(w, rng, hooks, st) if stage == 0 else m13_stage1(w, rng, hooks, st)
		if r[0]:
			return r[1]
	if not w.ds8(0x50AD4E) & 1:
		var res := m13_first_call(w, rng, hooks)
		if res or w.fault != "":
			return res
	return m13_final(w, rng, hooks)

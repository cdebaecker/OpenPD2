class_name AdvScripts
extends RefCounted
## Advanced POWER DoLLS 2 (PC-98): part 3's (P-Works) mission scripts, TACTICS3 ovsegs
## 23-25, ported from rules.py (MISSION_SCRIPTS_ADV, RULES §6.1) and compared through the
## fixtures `adv_missions` (rules.py's model is emulated in verify_pc98_p3.py).
## The eight hooks per mission: speech (the flight turn), menu (unit), command (unit),
## turn (stage: 0 the computer's turn, 1 after the player's, 2 at the start), over, place
## (unit), redo, blast (bomb entry). The DS block uses Plus Dash's addresses (0x50AD00 + k).
## w.pc98_static holds TACTICS3's own data the scripts read ({address: bytes}); w.map_chg
## the PC-98 MAP_CHG.PCK entries. Where rules.py raises, w.fault is set.

const MAP := 72
const A := 0x50AD00


## What the PC-98 scripts leave to the windows (rules.AdvHooks).
class Hooks:
	func talk(who: Variant, colour: int, extra: Variant = null) -> void:   # ovseg 21 0x400, 0x0
		pass

	func text(msg: int, colour: int, args := []) -> void:                   # 0x20D
		pass

	func wait(win := -1) -> void:                                           # 0x34E: the windows closed (-1 all)
		pass

	func line(msg: int) -> void:                                            # res 5AC:5CE
		pass

	func line2(msg: int, args := []) -> void:                               # res 5AC:5F5
		pass

	## a yes / no box (ovseg 18 0xDFC) on msg formatted with n: 1 = cancelled
	func confirm(msg: int, n: int) -> int:
		return 0

	# part 1's own (AdvPart1; rules.AdvHooks)
	## ovseg 18 0xDFC(text, 2, 4): 0 = the first, agreed; labels 0 DS:0x5EB8 (understood / stop),
	## 1 DS:0x5EBC (do it / stop), 2 1-3's DS:0x945E (call on them to surrender / fight on),
	## 3 2-2's DS:0x96F2 (defuse / stop), 4 2-3's DS:0x9736 (set it / stop),
	## 5 2-4's, 6 2-5's, 7 2-6's, 8 and 9 2-7's DS:0x9ABA (shut / stop), DS:0x9ABE (open / stop)
	func agree(msg: int, args := [], labels := 0) -> int:
		return 0

	func click() -> Variant:                       # res 7E4:4D8 (.., 2): a marked hex, null cancelled
		return null

	func view() -> void:                           # res CAE:678: the view redrawn
		pass

	func patch_hex(x: int, y: int) -> void:        # a map patch's hex redrawn (the view's redraw follows)
		redraw_hex(x, y)

	func ask(msg: int, args := [], labels := 0) -> int:   # res 5AC:492: 1 = the first of agree's labels 0, 1
		return 0

	func radar_hit(x: int, y: int) -> void:        # ovseg 21 0x1CAD: a hit on the area map
		pass

	func radar_shot(x1: int, y1: int, x2: int, y2: int) -> void:   # 1-7's 0x388E: a shot's line on it, hex to hex
		pass

	func map_line(x1: int, y1: int, x2: int, y2: int) -> void:     # res 5AC:15CF: a line on it (XOR: twice, gone)
		pass

	func map_box(x1: int, y1: int, x2: int, y2: int) -> void:      # res 11A1:8: a white box on it
		pass

	func map_route(x1: int, y1: int, x2: int, y2: int) -> void:    # res 5AC:15CF(.., 4, 4, 15, 0): a white route on it
		pass

	func picture(n: int) -> void:                  # 1-7's 0x32E4: MMAP1.ASK's picture n in a window
		pass

	func picture_wait() -> void:                   # a box blinking on it until a mouse button
		pass

	func picture_close() -> void:
		pass

	func unit_window(face: int, msg: int) -> void: # ovseg 21 0x1D70 / 0x1EC8: a portrait and a text
		pass

	func map_chunk(n: int) -> void:                # the map files' chunk n over the tiles and heights
		pass

	func machine_names(to: int, by: int) -> void:  # machine `to` takes machine `by`'s names
		pass

	func main_map() -> void:                       # the battle screen on the new map
		pass

	func explosion(x: int, y: int) -> void:        # ovseg 14 0x278
		pass

	func explosion_kill(x: int, y: int) -> void:   # ovseg 12 0xA43 (the record's target)
		pass

	func explosion_ground(x: int, y: int) -> void: # ovseg 0 0x194B
		pass

	## ovseg 18 0xFF5, the flight engine's turn: an int as its result, or null to run the
	## PC-98 engine (Flight.flight_turn on w.pc98) with `flight`'s windows
	func flight_turn() -> Variant:                 # ovseg 18 0xFF5
		return 0

	var flight = null                              # Flight.Hooks for flight_turn's null

	func radar_open() -> void:                     # ovseg 18 0x3127
		pass

	## ovseg 18 0x4856: null runs it (speech_window_pc98), else its answer stands
	func speech_window() -> Variant:
		return 0

	# speech_window_pc98's and timed_explosives_pc98's own calls
	func air_report() -> void:                     # ovseg 18 0x3388
		pass

	## the mission's speech hook (DS:0x8A): null runs the script (the flight turn)
	func speech() -> Variant:
		return null

	func message(msg: int, args := []) -> void:    # ovseg 18 0xDFC(msg, 0)
		pass

	func radar_close() -> void:                    # ovseg 18 0x37A1
		pass

	func ui_wait(n: int) -> void:                  # res 11E3:349 / 358 (n ticks)
		pass

	## the mission's blast hook (DS:0xFA) for entry i: null runs the script
	func blast(i: int) -> Variant:
		return null

	func scroll(x: int, y: int) -> void:           # res CAE:A4A
		pass

	func refresh() -> void:                        # res 144E:21D
		pass

	func map_file(file: int) -> void:              # res 54D:535
		pass

	func redraw_hex(x: int, y: int) -> void:       # res CAE:48B
		pass

	func map_redraw() -> void:                     # ovseg 3 0xD3
		pass


# --- shared ------------------------------------------------------------------------

## TACTICS ovseg 21 0x400(who), the portrait a radio call passes on when the speaker is not
## a constant (the constants 0x15, 8, 0x12, 0x16 and 1-3 are pushed as they are): -1 gives
## 0, else unit who's crew's (Flight._radio_face_pc98, random(100) for some); 255 (no caller) reads past the
## unit table: group 0's sixth member as the crew number. rules.adv_talk_face
static func talk_face(w: Pd2World, rng: Pd2Random, who: int) -> int:
	who = Pd2World.s16(who & 0xFFFF) if who >= 0 else who
	if who == -1:
		return 0
	if who < 0 or who >= 256:
		w.fault = "the radio portrait of unit %d (past the units)" % who
		return 0
	return Flight._radio_face_pc98(w, rng, who)


static func s8(v: int) -> int:
	return Pd2World.s8(v)


static func s16(v: int) -> int:
	return Pd2World.s16(v)


static func G(w: Pd2World, g: int, f: int) -> int:
	return w.groups[35 * g + f]


static func setG(w: Pd2World, g: int, f: int, v: int) -> void:
	w.groups[35 * g + f] = v & 0xFF


static func bits(w: Pd2World, a: int, shift: int, mask: int) -> int:
	return (w.ds8(a) >> shift) & mask


## the 5-bit counter in bits 1-5 of a DS block byte
static func set5(w: Pd2World, a: int, v: int) -> void:
	w.set_ds8(a, (w.ds8(a) & 0xC1) | ((v & 0x1F) << 1))


static func orb(w: Pd2World, a: int, m: int) -> void:
	w.set_ds8(a, w.ds8(a) | m)


## res 3A4:342: units 0-253 with condition, on the map, status below 3, both duty bits
static func players_on_map(w: Pd2World) -> int:
	var n := 0
	for k in 254:
		if w.ub(k, 0xD) and w.ub(k, 9) != 0xFF and w.sb(k, 0x36) < 3 and w.ub(k, 0) & 0xC == 0xC:
			n += 1
	return n


## res 3A4:2C2: the lowest crew index (signed) of the group's members, 0xFF with none
static func min_crew(w: Pd2World, g: int) -> int:
	var best := 0xFF
	for i in 16:
		var m := Flight.gb(w, g, 6 + i)
		if m != 0xFF and s8(Flight.ub(w, m, 0xB)) < best:
			best = s8(Flight.ub(w, m, 0xB))
	return best


## res 3A4:389: the first of groups 0, 2, 4 with someone alive, else -1
static func first_alive(w: Pd2World) -> int:
	for g in [0, 2, 4]:
		if Flight.group_alive(w, g):
			return g
	return -1


## res 3A4:EC (group_scan with the PC-98 split at 23; an escort takes the drop point of
## the group it escorts, 2 (g - 12) + 1)
static func group_scan_pc98(w: Pd2World) -> void:
	for g in 23:
		if G(w, g, 3) & 1 != 1 and G(w, g, 2) & 0x30 == 0 and G(w, g, 0x16) == 0xFF and G(w, g, 5):
			if G(w, g, 0x21) & 0xF0 == 0x90:
				var s := 2 * (g - 12) + 1
				var x := Flight.gb(w, s, 0x18)
				var y := Flight.gb(w, s, 0x19)
				setG(w, g, 0x18, x)
				setG(w, g, 0x19, y)
			else:
				var k := (g % 3) * 4
				setG(w, g, 0x18, w.ds8(0x50AD99 + k))
				setG(w, g, 0x19, w.ds8(0x50AD9B + k))
	for g in range(23, 64):
		if G(w, g, 5) and G(w, g, 2) & 0x30 == 0 and G(w, g, 0x16) == 0xFF:
			var k := (g % 3) * 4
			setG(w, g, 0x18, w.ds8(0x50ADA5 + k))
			setG(w, g, 0x19, w.ds8(0x50ADA7 + k))
	for g in range(1, 13, 2):
		if G(w, g, 5) and G(w, g, 2) & 0x30 == 0 and G(w, g, 0x21) & 0xF0 in [0, 0x10, 0x60]:
			setG(w, g, 0x1A, w.ds8(0x50AD95))
			setG(w, g, 0x1B, w.ds8(0x50AD97))


## the lowest crew number among groups 0, 2 and 4 (each if alive), 0xFF with none
static func caller(w: Pd2World) -> int:
	var c := 0xFF
	for g in [0, 2, 4]:
		if Flight.group_alive(w, g) and min_crew(w, g) < c:
			c = min_crew(w, g)
	return c


## crew c's record for a talk; c outside the table: the original reads other memory
## (P7 in play-safe mode: null, the talk without it; else a fault)
static func crew_row(w: Pd2World, c: int) -> Variant:
	if c >= 0 and c < 64:
		return w.crew.slice(16 * c, 16 * c + 16)
	if w.safe_hit("P7", "Part 3 talk: crew %d outside the table (no caller)" % c):
		return null
	w.fault = "Part 3 talk: crew %d outside the table (the original reads other memory)" % c
	return null


static func sign_of(w: Pd2World, c: int) -> Array:
	var cr: Variant = crew_row(w, c)
	return ["sign", null if cr == null else cr[5] / 2]


## a signed word of the PC-98 program's own data (w.pc98_static)
static func word(w: Pd2World, addr: int) -> int:
	for a in w.pc98_static:
		var b: PackedByteArray = w.pc98_static[a]
		if addr >= a and addr < a + b.size() - 1:
			return s16(b[addr - a] | b[addr - a + 1] << 8)
	w.fault = "PC-98 static word %X" % addr
	return 0


static func static_bytes(w: Pd2World, addr: int, n: int) -> PackedByteArray:
	for a in w.pc98_static:
		var b: PackedByteArray = w.pc98_static[a]
		if addr >= a and addr + n <= a + b.size():
			return b.slice(addr - a, addr - a + n)
	w.fault = "PC-98 static bytes %X" % addr
	return PackedByteArray()


static func occ(w: Pd2World, x: int, y: int) -> int:
	return MissionScripts.occupant_raw(w, x, y)


## res 3A4:311: index + 1 of the live timed explosive on that site (+3)
static func bomb_on(w: Pd2World, site: int) -> int:
	for i in 15:
		if s8(w.bombs[4 * i + 3]) == site and w.bombs[4 * i] != 0xFF:
			return i + 1
	return 0


# --- the map patches (MAP_CHG.PCK, w.map_chg) ---

static func _patch_records(w: Pd2World, file: int, hooks: Hooks) -> Array:
	if file < 0 or file >= w.map_chg.size():
		w.fault = "MAP_CHG.PCK entry %X: the program exits" % file
		return []
	var d: PackedByteArray = w.map_chg[file]
	hooks.map_file(file)
	var out := []
	for j in d.size() >> 2:
		out.append([d[4 * j], d[4 * j + 1], d[4 * j + 2], d[4 * j + 3]])
	return out


## parts 1-3's patch (part 3: ovseg 23 0xC4B, ovseg 24 0x12AD); show is cleared on entry
## (no explosion window, kept); with destroy, the unit on the hex (but unit 67) and the
## unit it carried are destroyed; the tile and height set, the hex redrawn (2-7: not); the view redrawn.
static func map_patch(w: Pd2World, hooks: Hooks, file: int, show: int, destroy: int, spared := 0x43, but := [],
		redraw := true) -> int:
	for r in _patch_records(w, file, hooks):
		if destroy:
			var u := occ(w, r[0], r[1])
			if u != -1 and u != spared and not u in but:
				var c := w.ub(u, 0x34)
				Action.destroy_pc98(w, u)
				w.setb(u, 0xD, 0)
				if c != 0xFF:
					Action.destroy_pc98(w, c)
					w.setb(c, 0xD, 0)
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])
		if redraw:
			hooks.patch_hex(r[0], r[1])
	if w.fault == "":
		hooks.map_redraw()
	return 0


## mission 3's own patch (ovseg 25 0x19B4): the records set, no redraw; the flag's
## destruction never happens (the height is read after it was written; kept)
static func p3m3_patch(w: Pd2World, hooks: Hooks, file: int, flag: int) -> int:
	for r in _patch_records(w, file, hooks):
		var was: int = w.H[r[0] + MAP * r[1]]
		MissionScripts.set_height_tile(w, r[0], r[1], r[2], r[3])
		# (M11: the height before the water rose; the game reads it back after)
		if flag and (was if w.fix_bugs else w.H[r[0] + MAP * r[1]]) == 0x1E and r[3] == 0x1F:
			for _i in 2:
				var u := occ(w, r[0], r[1])
				if u != -1:
					Action.destroy_pc98(w, u)
	return 0


# --- mission 1 (TACTICS3 ovseg 23) ---

const P3M1_WAYPOINTS := 0x92F2
const P3M1_DEVICE := Vector2i(0x22, 0x20)
const P3M1_CHARGE := [Vector2i(0xC, 0x2B), Vector2i(0xD, 0x2B)]


## the alive members of groups 23-63 of type 0xF
static func p3m1_targets(w: Pd2World) -> int:
	var n := 0
	for g in range(23, 64):
		if G(w, g, 0x21) & 0xF0 == 0xF0:
			n += Flight.group_alive(w, g)
	return n


static func _p3m1_caller(w: Pd2World) -> int:
	var c := 0xFF
	for g in [0, 2, 4]:
		if Flight.group_alive(w, g) and (g == 0 or min_crew(w, g) < c):
			c = min_crew(w, g)
	return c


static func _p3m1_end(w: Pd2World, hooks: Hooks, msg: int, code: int, rng: Pd2Random = null) -> void:
	var g := first_alive(w)
	hooks.talk(talk_face(w, rng, min_crew(w, g)), 0xA)
	hooks.text(msg, 0xA)
	hooks.wait()
	w.set_ds8(0x50ADF2, code)


# --- the explosion windows' state (rules.adv_blast_clear and its callers) -------------

## ovseg 14 0x278's state: with the debug word's bit 4 clear (w.adv_debug, DS:0x9ABF), a
## unit on (x, y) (res 10B2:49) at condition 0 has the hex emptied (res 10B2:7F)
static func blast_clear(w: Pd2World, x: int, y: int) -> void:
	if w.adv_debug & 0x10:
		return
	var o := occ(w, x, y)
	if o != -1 and w.ub(o, 0xD) == 0:
		Action.clear_hex(w, x, y)


## ovseg 14 0x278, the explosion window
static func explosion(w: Pd2World, hooks: Hooks, x: int, y: int) -> void:
	hooks.explosion(x, y)
	blast_clear(w, x, y)


## ovseg 0 0x194B, a mine's blast: on the map its record's init refreshes (res 144E:21D),
## then the explosion window again
static func explosion_ground(w: Pd2World, hooks: Hooks, x: int, y: int) -> void:
	hooks.explosion_ground(x, y)
	if w.on_map(x, y):
		hooks.refresh()
		blast_clear(w, x, y)


## ovseg 12 0xA43, a kill's animation on the record's target: with the debug word's bit 4
## clear, the unit on (tx, ty) has its own hex (+9, +10) emptied (ovseg 13 0xE9E, 10B2:7F)
static func explosion_kill(w: Pd2World, hooks: Hooks, tx: int, ty: int) -> void:
	hooks.explosion_kill(tx, ty)
	if w.adv_debug & 0x10:
		return
	var o := occ(w, tx, ty)
	if o != -1:
		var q := w.pos(o)
		Action.clear_hex(w, q.x, q.y)


## TACTICS3 res 7E4:2FD4, the 15 timed explosives at the turn start (rules.timed_explosives_pc98)
static func timed_explosives_pc98(w: Pd2World, rng: Pd2Random, m: int, hooks: Hooks) -> int:
	hooks.refresh()
	var b := w.bombs
	for i in 15:
		var x := s8(b[4 * i])
		var y := s8(b[4 * i + 1])
		if x != -1 and w.on_map(x, y) and s8(b[4 * i + 2]) > 0:
			b[4 * i + 2] = (b[4 * i + 2] - 1) & 0xFF
		elif x == 0 or x >= 0x48:
			b[4 * i] = 0xFF
		if not (w.on_map(x, y) and b[4 * i + 2] == 0):
			continue
		var tgt := Vector2i(x, y)
		for j in 7:
			var hp := Vector2i(x, y) if j == 0 else MissionScripts.hex_step(x, y, j - 1)
			if not w.on_map(hp.x, hp.y):
				continue
			explosion(w, hooks, hp.x, hp.y)
			var o := occ(w, hp.x, hp.y)
			if o != -1:
				var d := s16(_p3m3_damage(w, rng, o))
				if w.ub(o, 0xD) - d <= 0:
					tgt = hp
					explosion_kill(w, hooks, tgt.x, tgt.y)
				if d:
					_p3m3_apply(w, rng, o, d)
			if w.F[hp.x + MAP * hp.y] >> 6:
				explosion_ground(w, hooks, hp.x, hp.y)
				w.F[hp.x + MAP * hp.y] &= 0x3F
				if o != -1 and in_play(w, o) and unit_class(w, o) < 2:
					var d := s16(_p3m3_damage(w, rng, o))
					if w.ub(o, 0xD) - d <= 0:
						explosion_kill(w, hooks, tgt.x, tgt.y)
					_p3m3_apply(w, rng, o, d)
			if w.fault != "":
				return 0
		if b[4 * i + 3] != 0xFF and hooks.blast(i) == null:
			if m < 1 or m > (7 if w.adv_part in [1, 2] else 3):
				w.fault = "mission %d: the blast table read past its entries" % m
				return 0
			run(w, rng, m, "blast", hooks, i)
		b[4 * i] = 0xFF
	return 0


## TACTICS3 ovseg 18 0x4856, the scripts' speech window (rules.speech_window_pc98)
static func speech_window_pc98(w: Pd2World, rng: Pd2Random, m: int, hooks: Hooks) -> int:
	hooks.radar_open()
	while true:
		hooks.air_report()
		if hooks.speech() == null:
			run(w, rng, m, "speech", hooks)            # (part 3's three: the flight turn)
		var landed := 0
		var flying := 0
		for g in [0, 2, 4]:
			if G(w, g, 5):
				if not G(w, g, 3) & 1:
					flying += 1
				elif G(w, g + 1, 5):
					landed += 1
		if not landed and not flying:
			hooks.message(0x1D)
			w.set_ds8(0x50ADF2, 0x82)
			hooks.radar_close()
			return 0
		hooks.ui_wait(20)
		var found := 0xFF
		for g in [1, 3, 5]:
			if _landing_ready(w, g):
				found = g
				break
		if found == 0xFF:
			for g in [0, 2, 4]:
				if G(w, g, 0x21) & 0xF0 in [0x70, 0x80] and _landing_ready(w, g):
					found = g
					break
		if found != 0xFF:
			hooks.radar_close()
			return found
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if w.fault != "":
			return 0
	return 0


static func _landing_ready(w: Pd2World, g: int) -> bool:
	return Flight.group_alive(w, g) > 0 and G(w, g, 2) & 0x30 == 0x20 and not G(w, g, 2) & 0xC0


## missions 1 and 2's call of ovseg 18 0x4856 (its answer unused)
static func _speech_window(w: Pd2World, rng: Pd2Random, hooks: Hooks, m: int) -> void:
	if hooks.speech_window() == null:
		speech_window_pc98(w, rng, m, hooks)


static func p3m1_speech(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	return _flight_turn(w, rng, hooks)


static func _flight_turn(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var r: Variant = hooks.flight_turn()
	if r != null:
		return int(r)
	return Flight.flight_turn(w, rng, hooks.flight if hooks.flight != null else Flight.Hooks.new())


## 0xA: 0, or [1, variant, AP] (rules.p3m1_menu)
static func p3m1_menu(w: Pd2World, u: int) -> Variant:
	var f := w.ds8(0x50AD56)
	if not f & 0x40:
		return 0
	var c8 := w.ucrew(u, 8)
	if not f & 0x80 and not f & 1:
		return [1, 0, 4 if c8 & 1 else 8]
	return [1, 1, 5 if c8 & 2 else 10]


static func p3m1_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	var f := w.ds8(0x50AD56)
	if not f & 0x40 or f & 1:
		return 0
	var c8 := w.ucrew(u, 8)
	var found := (f & 0x80) != 0
	var cost := ((5 if c8 & 2 else 10) if found else (4 if c8 & 1 else 8))
	if w.sb(u, 0xE) < cost:
		hooks.line(0x1E)
		return 0
	w.setb(u, 0xE, w.ub(u, 0xE) - cost)
	if found:
		hooks.talk(talk_face(w, rng, w.sb(u, 0xB)), 0xA)
		hooks.text(0xA1, 0xA)
		hooks.wait()
		orb(w, 0x50AD56, 1)
		hooks.refresh()
	elif Vector2i(w.ub(u, 9), w.ub(u, 10)) == P3M1_DEVICE:
		hooks.talk(talk_face(w, rng, w.sb(u, 0xB)), 0xA)
		hooks.text(0xA2, 0xA)
		hooks.wait()
		orb(w, 0x50AD56, 0x80)
		hooks.refresh()
	else:
		hooks.line2(0xA3)
	return 0


static func _p3m1_second(w: Pd2World, g: int, c: int, e: int) -> int:
	for i in 16:
		var m := G(w, g, 6 + i)
		if m != 0xFF and s8(Flight.ub(w, m, 0xB)) != c and s8(Flight.ub(w, m, 0xB)) < e:
			return s8(Flight.ub(w, m, 0xB))
	return e


## the second speaker. M7 ("Fix bugs"): the next groups while nobody is found; the game has
## the test the wrong way round, and with group 0 dead starts from a stack word
static func _p3m1_second_of(w: Pd2World, c: int, stack: int) -> int:
	var e := 0xFF if w.fix_bugs else s16(stack)
	if Flight.group_alive(w, 0):
		e = _p3m1_second(w, 0, c, 0xFF)
	for g in [2, 4]:
		if Flight.group_alive(w, g) and (e == 0xFF if w.fix_bugs else e != 0xFF):
			e = _p3m1_second(w, g, c, e)
	return e


## 0x200 (stage); stack: the word at [bp - 0x12] on entry (rules.p3m1_turn)
static func p3m1_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks, stack := 0) -> int:
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if w.ds8(0x50AD52) & 1 and not w.ds8(0x50AD54) & 1:
			var n := players_on_map(w)
			if n and p3m1_targets(w):
				hooks.talk(talk_face(w, rng, _p3m1_caller(w)), 0xA)
				hooks.text(0xA4 if n == 1 else 0xA5, 0xA)
				hooks.wait()
				orb(w, 0x50AD54, 1)
		if bits(w, 0x50AD4E, 1, 0x1F) >= 9 and not w.ds8(0x50AD56) & 0x40:
			var n := players_on_map(w)
			if n and p3m1_targets(w):
				var c := _p3m1_caller(w)
				var d := 0xFF
				if n > 1:
					d = _p3m1_second_of(w, c, stack)
				hooks.radar_open()
				hooks.text(0xA6, 0x3B)
				hooks.talk(talk_face(w, rng, c), 0xA)
				var cr: Variant = crew_row(w, c)
				if w.fault != "":
					return 0
				var nm: Variant = null if cr == null else s8(cr[0])
				hooks.text(0xA7, 0xA, [["name", nm], ["name2", nm], ["rank", null if cr == null else cr[0xE] & 0x1F]])
				for mc in [[0xA8, 0x3B], [0xA9, 0xA], [0xAA, 0x3B], [0xAB, 0xA]]:
					hooks.text(mc[0], mc[1])
				if n == 1:
					hooks.text(0xAC, 0xA)
				else:
					if n == 2:
						cr = crew_row(w, d)
						if w.fault != "":
							return 0
						hooks.text(0xAD, 0xA, [["name", null if cr == null else s8(cr[0])]])
					else:
						hooks.text(0xAE, 0xA)
					hooks.talk(talk_face(w, rng, d), 0x2B, 0)
					hooks.text(0xAF, 0x2B)
				hooks.wait()
				w.set_ds8(0x50AD56, (w.ds8(0x50AD56) & 0xC1) | 8 | 0x40)
		p3m1_speech(w, rng, hooks)
	elif stage == 1:
		if not w.ds8(0x50AD50) & 1 and not w.ds8(0x50AD52) & 1:
			for k in range(40, 72):
				var r0 := w.ub(k, 0)
				if not w.ub(k, 0xD) or r0 & 1 or r0 & 0xC != 0xC or w.ub(k, 9) == 0xFF:
					continue
				var o := w.ub(k, 4) & 0xF
				var at := false
				for j in range(4 * o, 4 * o + 4):
					if w.sb(k, 9) == word(w, P3M1_WAYPOINTS + 4 * j) and w.sb(k, 10) == word(w, P3M1_WAYPOINTS + 4 * j + 2):
						at = true
						break
				if (w.ub(k, 9) == w.ub(k, 7) and w.ub(k, 10) == w.ub(k, 8)) or at:
					w.set_ds8(0x50ADF1, 1)
					orb(w, 0x50AD50, 1)
					break
		if bits(w, 0x50AD4E, 1, 0x1F) >= 4 and not w.ds8(0x50AD50) & 1 and not w.ds8(0x50AD52) & 1:
			for k in range(40, 72):
				w.setb(k, 3, (w.ub(k, 3) & 0xF0) | 2)
				w.setb(k, 4, (w.ub(k, 4) & 0xF0) | ((k % 3 + 5) & 0xF))
				w.setb(k, 7, 0)
				w.setb(k, 8, 0)
			orb(w, 0x50AD52, 1)
		var f := w.ds8(0x50AD56)
		if not f & 1 and f & 0x40:
			var n := (bits(w, 0x50AD56, 1, 0x1F) - 1) & 0x1F
			set5(w, 0x50AD56, n)
			if n == 0:
				hooks.scroll(0x1D, 0x1C)
				map_patch(w, hooks, 0x8C, 0, 1)
				if w.fault != "":
					return 0
				w.set_ds8(0x50ADF2, 0x82)
				return 0
	if w.ds8(0x50AD4E) & 1 and players_on_map(w) == 0:
		w.set_ds8(0x50ADF2, 0x82)
		return 0
	var gone := 0
	for s in 72:
		for p in [Vector2i(s, 1), Vector2i(1, s), Vector2i(s, 0x46), Vector2i(0x46 - (1 if s % 2 == 0 else 0), s)]:
			var o := occ(w, p.x, p.y)
			if o != -1 and w.sb(o, 0x36) >= 3:
				gone += 1
		if gone:
			break
	if gone:
		_p3m1_end(w, hooks, 0xB0, 0x82, rng)
		return 0
	if p3m1_targets(w) == 0:
		var f := w.ds8(0x50AD56)
		if not f & 0x40:
			_p3m1_end(w, hooks, 0xB1, 0x83, rng)
			return 0
		if f & 1:
			_p3m1_end(w, hooks, 0xB2, 0x80, rng)
			return 0
	if not w.ds8(0x50AD4E) & 1:
		group_scan_pc98(w)
		_speech_window(w, rng, hooks, 1)
		var t := (w.start_time + w.mission_turn) & 0xFFFF
		var off := 0x28 if t == 0x10A else (0x50 if t >= 0x10B else 0)
		if off:
			for k in range(40, 72):
				w.setb(k, 9, w.ub(k + off, 9))
				w.setb(k, 10, w.ub(k + off, 10))
		orb(w, 0x50AD4E, 1)
	elif stage == 0 and bits(w, 0x50AD4E, 1, 0x1F) < 10:
		set5(w, 0x50AD4E, bits(w, 0x50AD4E, 1, 0x1F) + 1)
	return 0


static func p3m1_over(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	if p3m1_targets(w):
		_p3m1_end(w, hooks, 0xB0, 0x82, rng)
	elif not w.ds8(0x50AD56) & 0x40:
		_p3m1_end(w, hooks, 0xB1, 0x83, rng)
	elif w.ds8(0x50AD56) & 1:
		_p3m1_end(w, hooks, 0xB2, 0x80, rng)
	return 0


static func p3m1_place(w: Pd2World, u: int, hooks: Hooks, _rng: Pd2Random = null) -> int:
	if not Vector2i(w.ub(u, 9), w.ub(u, 10)) in P3M1_CHARGE:
		return -1
	if w.ds8(0x50AD5B) & 0xF == 1:
		hooks.line2(0xA0)
		return -2
	w.set_ds8(0x50AD5B, (w.ds8(0x50AD5B) & 0xF0) | 1)
	return 6


static func p3m1_redo(w: Pd2World, hooks: Hooks) -> int:
	if w.ds8(0x50AD5B) & 0xF == 2:
		map_patch(w, hooks, 0x8D, 0, 0)
	return 0


static func p3m1_blast(w: Pd2World, i: int, hooks: Hooks) -> int:
	w.set_ds8(0x50AD5B, (w.ds8(0x50AD5B) & 0xF0) | 2)
	map_patch(w, hooks, 0x8D, 0, 1)
	return 0


# --- mission 2 (TACTICS3 ovseg 24) ---

const P3M2_ENTRIES := 0x936E
const P3M2_SITES := 0x93B2
const P3M2_TEMPLATES := 0x93C2


static func _p3m2_hq(w: Pd2World, hooks: Hooks, c: int, lines: Array, rng: Pd2Random = null) -> void:
	hooks.talk(0x15, 0xA)
	hooks.text(0xA1, 0xA, [sign_of(w, c)])
	hooks.talk(talk_face(w, rng, c), 0x2B, 0)
	hooks.text(0xA2, 0x2B, [sign_of(w, c)])
	for m in lines:
		hooks.text(m, 0xA)
	hooks.text(0xA4, 0x2B, [sign_of(w, c)])
	hooks.wait()


static func _p3m2_hq_alone(w: Pd2World, hooks: Hooks, lines: Array) -> void:
	var sg := ["sign", bits(w, 0x50AD8C, 1, 0x1F)]
	hooks.talk(0x15, 0xA)
	hooks.text(0xA8, 0xA, [sg, sg])
	for m in lines:
		hooks.text(m, 0xA)
	hooks.wait()


static func _p3m2_win(w: Pd2World, hooks: Hooks, rng: Pd2Random = null) -> void:
	var c := caller(w)
	hooks.talk(talk_face(w, rng, c), 0xA)
	hooks.text(0xAA, 0xA, [sign_of(w, c)])
	hooks.talk(0x15, 0x2B, 0)
	for mc in [[0xAB, 0x2B], [0xAC, 0xA], [0xAD, 0x2B], [0xAE, 0xA], [0xAF, 0x2B], [0xB0, 0xA],
			[0xBA if w.ds8(0x50AD7A) & 0x80 else 0xB1, 0x2B], [0xB2, 0xA]]:
		hooks.text(mc[0], mc[1])
	hooks.wait()
	w.set_ds8(0x50ADF2, 0x80)


static func _p3m2_site(w: Pd2World, s: int) -> int:
	return w.ds8(0x50AD4F + 2 * s) & 0xF


static func _p3m2_send(w: Pd2World, g: int, t: int) -> void:
	Ai.group_retarget(w, g, w.ds16(0x50AD95), w.ds16(0x50AD97), true)
	setG(w, g, 2, (G(w, g, 2) & 0xCF) | 0x10)
	setG(w, g, 0x1C, t)


static func _p3m2_wipe(w: Pd2World, g: int) -> void:
	for i in 16:
		var m := G(w, g, 6 + i)
		if m != 0xFF:
			w.setb(m, 0, w.ub(m, 0) | 1)
			setG(w, g, 6 + i, 0xFF)
			if G(w, g, 5) > 0:
				setG(w, g, 5, G(w, g, 5) - 1)


## kind 0: x >= 0x1A and y <= 0x1A; kind 1: 0x24 <= x <= 0x3A and 0x1B <= y <= 0x27
static func _p3m2_player_in(w: Pd2World, kind: int) -> bool:
	for k in 254:
		if w.sb(k, 0x36) < 3 and w.ub(k, 0) & 0xC == 0xC:
			var x := w.sb(k, 9)
			var y := w.sb(k, 10)
			if (kind == 0 and x >= 0x1A and y <= 0x1A) or (kind == 1 and x >= 0x24 and x <= 0x3A and y >= 0x1B and y <= 0x27):
				return true
	return false


## one pass over the 18 entry points (rules._p3m2_reinforce)
static func _p3m2_reinforce(w: Pd2World) -> void:
	var j := 0
	while j < 0x12:
		var ex := word(w, P3M2_ENTRIES + 4 * j)
		var ey := word(w, P3M2_ENTRIES + 4 * j + 2)
		var bound := false
		for k in range(40, 58):
			var r0 := w.ub(k, 0)
			if w.ub(k, 0xD) and not r0 & 1 and r0 & 0xC == 0xC and w.ub(k, 9) != 0xFF and w.ub(k, 7) == ex and w.ub(k, 8) == ey:
				bound = true
				break
		var o := occ(w, ex, ey)
		if w.fault != "":
			return
		if not (o != -1 and w.sb(o, 0x36) >= 3) and not bound:
			var pick := -1
			for s in [1, 2, 3]:
				if _p3m2_site(w, s) != 2 and occ(w, word(w, P3M2_SITES + 4 * s), word(w, P3M2_SITES + 4 * s + 2)) == -1:
					pick = s
					break
			if w.fault != "":
				return
			if pick < 0:
				return
			for k in range(40, 58):
				if not w.ub(k, 0) & 1:
					continue
				w.setb(k, 0, w.ub(k, 0) & 0xFE)
				w.setb(k, 1, 0)
				w.setb(k, 2, w.ub(k, 2) & 0xF0)
				var v := ((w.ub(k, 4) | w.ub(k, 5) << 8) & 0xFE3F) | 0x140
				w.setb(k, 4, v & 0xFF)
				w.setb(k, 5, v >> 8)
				w.setb(k, 7, ex)
				w.setb(k, 8, ey)
				w.setb(k, 9, word(w, P3M2_SITES + 4 * pick))
				w.setb(k, 10, word(w, P3M2_SITES + 4 * pick + 2))
				w.setb(k, 0xD, 100)
				var tp := PackedByteArray()
				var found := false
				for jj in 7:
					var t := static_bytes(w, P3M2_TEMPLATES + 55 * jj, 55)
					if t.size() == 55 and t[0xC] == w.ub(k, 0xC):
						tp = t
						if not w.fix_bugs:           # (M8: the template search on the entries' counter)
							j = jj
						found = true
						break
				if not found:
					if not w.fix_bugs:
						j = 7
					tp = static_bytes(w, P3M2_TEMPLATES, 55)
					if tp.size() != 55:
						return
					w.setb(k, 0xC, tp[0xC])
				for f in range(0xF, 0x33):
					w.setb(k, f, tp[f])
				var c23 := G(w, 23, 5)
				for g in [23, 24]:
					var slot := -1
					for i in 16:
						# (M9: each group's own count; the game reads group 23's for both)
						if G(w, g, 6 + i) == 0xFF and (G(w, g, 5) if w.fix_bugs else c23) < 0x10:
							slot = i
							break
					if slot != -1:
						setG(w, g, 6 + slot, k)
						setG(w, g, 5, G(w, g, 5) + 1)
						break
				var x := w.sb(k, 9)
				var y := w.sb(k, 10)
				if x + MAP * y < 0 or x + MAP * y >= MAP * MAP:
					w.fault = "occupancy outside the layer"
					return
				w.O[x + MAP * y] = (k + 1) & 0xFF
				break
		j += 1


static func p3m2_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var f76 := 0x50AD76
	var f7a := 0x50AD7A
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		if not w.ds8(f7a) & 0x40:
			var n := 0
			for g in range(25, 30):
				if (G(w, g, 0x16) == 5 and G(w, g, 0x17) == 10 and G(w, g, 2) & 0x30 == 0x20) or G(w, g, 0x16) == 0xFF:
					n += 1
			if n >= 3:
				w.set_ds8(f7a, (w.ds8(f7a) & 0x81) | 0x40 | 0x18)
		if not w.ds8(0x50AD7E) & 1 and bits(w, 0x50AD4E, 1, 0x1F) >= 8 and not w.ds8(f76) & 0xC0:
			var c := caller(w)
			if c != 0xFF:
				_p3m2_hq(w, hooks, c, [0xB3, 0xB4], rng)
			orb(w, 0x50AD7E, 1)
		if not w.ds8(0x50AD80) & 1 and w.ds8(f76) & 0xC0 and players_on_map(w):
			_p3m2_hq(w, hooks, caller(w), [0xB5, 0xB6, 0xB7], rng)
			orb(w, 0x50AD80, 1)
		_flight_turn(w, rng, hooks)
	elif stage == 1:
		var c := caller(w)
		if w.ds8(f7a) & 0x40 and bits(w, f7a, 1, 0x1F) == 0 and c != 0xFF:
			w.set_ds8(0x50ADF2, 0x83)
			if players_on_map(w):
				_p3m2_hq(w, hooks, c, [0xA5], rng)
			else:
				_p3m2_hq_alone(w, hooks, [0xA7, 0xA9])
		elif _p3m2_site(w, 1) == 2 and _p3m2_site(w, 2) == 2 and _p3m2_site(w, 3) == 2:
			var n := 0
			for g in range(25, 30):
				if s8(G(w, g, 0x16)) == w.ds16(0x50AD95) and s8(G(w, g, 0x17)) == w.ds16(0x50AD97) and Flight.group_alive(w, g):
					n += 1
			var foe := false
			for k in 254:
				if w.sb(k, 0x36) >= 3 and w.ub(k, 0) & 0xC == 0xC and w.ub(k, 0xD) and not w.ub(k, 0) & 1 and w.ub(k, 9) != 0xFF:
					foe = true
					break
			if bits(w, f76, 1, 0x1F) == 0 and n == 0 and not foe:
				if players_on_map(w):
					_p3m2_win(w, hooks, rng)
				else:
					_p3m2_hq_alone(w, hooks, [0xB8, 0xB9])
					w.set_ds8(0x50ADF2, 0x83)
		if w.ds8(0x50ADF2) or w.fault != "":
			return 0
		if w.ds8(f76) & 0xC0 and bits(w, f76, 1, 0x1F) > 0:
			set5(w, f76, bits(w, f76, 1, 0x1F) - 1)
		if not w.ds8(f76) & 1:
			if _p3m2_player_in(w, 0):
				if not w.ds8(f76) & 0xC0:
					for g in range(25, 29):
						Ai.group_retarget(w, g, w.ds16(0x50AD95), w.ds16(0x50AD97), true)
					for gt in [[25, 0x14], [26, 0x1E], [27, 0x28], [28, 0x28]]:
						setG(w, gt[0], 2, (G(w, gt[0], 2) & 0xCF) | 0x10)
						setG(w, gt[0], 0x1C, gt[1])
					w.set_ds8(f76, (w.ds8(f76) & 0xC1) | 0x40 | 8)
				elif w.ds8(f76) & 0x80:
					_p3m2_send(w, 29, (bits(w, f76, 1, 0x1F) + 1) * 10)
					orb(w, f76, 1)
			if _p3m2_player_in(w, 1):
				if not w.ds8(f76) & 0xC0:
					# (M10: group 29 last; the game sends group 28 twice, and 29 stays)
					for gt in [[25, 0x1E], [26, 0x28], [28, 0x28], [29 if w.fix_bugs else 28, 0x32]]:
						_p3m2_send(w, gt[0], gt[1])
					w.set_ds8(f76, (w.ds8(f76) & 0xC1) | 0x80 | 0xA)
				elif w.ds8(f76) & 0x40:
					_p3m2_send(w, 27, (bits(w, f76, 1, 0x1F) + 1) * 10)
					orb(w, f76, 1)
		if not (_p3m2_site(w, 1) and _p3m2_site(w, 2) and _p3m2_site(w, 3)):
			_p3m2_reinforce(w)
			if w.fault != "":
				return 0
		if w.ds8(f7a) & 0x40 and bits(w, f7a, 1, 0x1F) > 0:
			set5(w, f7a, bits(w, f7a, 1, 0x1F) - 1)
		if w.ds8(f7a) & 0x40 and not w.ds8(f7a) & 0x80:
			if bits(w, f7a, 1, 0x1F) == 3:
				for g in range(25, 39):
					var p := Vector2i(G(w, g, 0x16), G(w, g, 0x17))
					if p in [Vector2i(5, 9), Vector2i(6, 9), Vector2i(6, 10)]:
						_p3m2_wipe(w, g)
				orb(w, f7a, 0x80)
			elif s16(rng.r16(100)) % 5:
				var g := 30 + s16(rng.r16(0xA0)) % 8
				if G(w, g, 5):
					_p3m2_wipe(w, g)
		else:
			for g in range(14, 23):
				if G(w, g, 5) >= 9 and s16(rng.r16(100)) % 5:
					for _i in 10:
						var i := s16(rng.r16(G(w, g, 5)))
						var m := Flight.gb(w, g, 6 + i)
						if m != 0xFF:
							Action.group_drop_player_pc98(w, g, m)
							break
		if not w.ds8(0x50AD7C) & 1 and w.ds8(f7a) & 0x80:
			var c2 := caller(w)
			if c2 != 0xFF:
				_p3m2_hq(w, hooks, c2, [0xA3], rng)
			orb(w, 0x50AD7C, 1)
	if w.ds8(0x50AD4E) & 1 and players_on_map(w) == 0:
		if bits(w, f7a, 1, 0x1F) == 0 and w.ds8(f7a) & 0x40:
			_p3m2_hq_alone(w, hooks, [0xA7, 0xA9])
			w.set_ds8(0x50ADF2, 0x83)
		else:
			w.set_ds8(0x50ADF2, 0x82)
	elif not w.ds8(0x50AD4E) & 1:
		group_scan_pc98(w)
		_speech_window(w, rng, hooks, 2)
		set5(w, 0x50AD8C, first_alive(w) / 2)
		orb(w, 0x50AD4E, 1)
	elif stage == 0 and bits(w, 0x50AD4E, 1, 0x1F) < 10:
		set5(w, 0x50AD4E, bits(w, 0x50AD4E, 1, 0x1F) + 1)
	return 0


static func p3m2_over(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	var t := p3m1_targets(w)
	if not (_p3m2_site(w, 1) == 2 and _p3m2_site(w, 2) == 2 and _p3m2_site(w, 3) == 2):
		w.set_ds8(0x50ADF2, 0x82)
		return 0
	var n := 0
	for g in range(25, 30):
		if (G(w, g, 0x16) == 5 and G(w, g, 0x17) == 10) or G(w, g, 0x16) == 0xFF:
			n += 1
	if bits(w, 0x50AD76, 1, 0x1F) == 0 and n == 0 and t == 0:
		_p3m2_win(w, hooks, rng)
	return 0


static func p3m2_place(w: Pd2World, u: int, hooks: Hooks, _rng: Pd2Random = null) -> int:
	for s in [1, 2, 3]:
		if w.sb(u, 9) == word(w, P3M2_SITES + 4 * s) and w.sb(u, 10) == word(w, P3M2_SITES + 4 * s + 2):
			if bomb_on(w, s):
				hooks.line2(0xA0)
				return -2
			return s
	return -1


static func p3m2_redo(w: Pd2World, hooks: Hooks) -> int:
	for s in [1, 2, 3]:
		if _p3m2_site(w, s) == 2:
			map_patch(w, hooks, 0x8D + s, 0, 0)
	return 0


static func p3m2_blast(w: Pd2World, i: int, hooks: Hooks) -> int:
	var s := s8(w.bombs[4 * i + 3])
	w.set_ds8(0x50AD4F + 2 * s, (w.ds8(0x50AD4F + 2 * s) & 0xF0) | 2)
	hooks.scroll(word(w, P3M2_SITES + 4 * s), word(w, P3M2_SITES + 4 * s + 2))
	map_patch(w, hooks, 0x8D + s, 0, 1)
	return 0


# --- mission 3 (TACTICS3 ovseg 25) ---

const P3M3_SITES := 0x9540
const ADV_CLASS := {0: 0, 1: 1, 6: 1, 7: 1, 8: 1, 9: 3}


## ovseg 2 0x928: on the map, +0 bits 3 and 2, a condition, not destroyed
static func in_play(w: Pd2World, u: int) -> int:
	var r0 := w.ub(u, 0)
	return int(w.on_map(w.sb(u, 9), w.sb(u, 10)) and r0 & 8 and w.ub(u, 0xD) and not r0 & 1 and r0 & 4)


## res 7E4:FC4: bit 1 of its crew's +8
static func crew_bit(w: Pd2World, u: int) -> int:
	var cn := w.sb(u, 0xB)
	if cn < 0 or cn >= 64:
		w.fault = "crew outside the table"
		return 0
	return (w.cb(cn, 8) >> 1) & 1


## res 7E4:1538: the class of the unit's machine (+0 low nibble); a machine from -7 to -1 (none:
## -1) reads the DS block before the table (rules.adv_class)
static func unit_class(w: Pd2World, u: int) -> int:
	var t := w.sb(u, 0xC)
	if t >= -7 and t < 0:
		return ADV_CLASS.get(w.ds[0xF5 + 31 * t] & 0xF, 2)
	if t < 0 or t >= 32:
		w.fault = "machine outside the table"
		return 2
	return ADV_CLASS.get(w.machine(t, 0) & 0xF, 2)


static func _p3m3_xy(w: Pd2World, s: int) -> Vector2i:
	return Vector2i(word(w, P3M3_SITES + 4 * s), word(w, P3M3_SITES + 4 * s + 2))


## 0xA: 0 while the alert is on; else 1 with w.adv_label "15" / "20"
static func p3m3_menu(w: Pd2World, u: int) -> Variant:
	if w.ds8(0x50ADF1):
		return 0
	w.adv_label = "15" if crew_bit(w, u) else "20"
	return 1


static func _p3m3_work(w: Pd2World, s: int, u: int, hooks: Hooks) -> void:
	var a := 0x50AD4E + 2 * s
	if w.ds8(a) & 1:
		hooks.line2(0x85)
	elif w.ds8(a) & 0x80:
		hooks.line2(0x86)
	else:
		var n := 3 if crew_bit(w, u) else 4
		if w.fault != "":
			return
		if hooks.confirm(0x87, n * 5) == 1:
			return
		set5(w, a, u)
		orb(w, a, 0x40)
		w.set_ds8(a + 1, (w.ds8(a + 1) & 0xF0) | n)
		w.setb(u, 0x36, 2)


static func p3m3_command(w: Pd2World, rng: Pd2Random, u: int, hooks: Hooks) -> int:
	for s in [9, 10]:
		if Vector2i(w.sb(u, 9), w.sb(u, 10)) == _p3m3_xy(w, s):
			_p3m3_work(w, s, u, hooks)
			return 0
	hooks.line2(0x84)
	return 0


## 0x18E4: the water (rules._p3m3_water)
static func _p3m3_water(w: Pd2World, hooks: Hooks) -> void:
	var h0 := w.H[1 + MAP]
	var lv := bits(w, 0x50AD64, 1, 0x1F)
	if h0 == lv:
		return
	for y in range(1, 0x1D):
		for x in range(1, 0x47):
			if w.T[x + MAP * y] in [0xF3, 0xC0]:
				MissionScripts.set_height_tile(w, x, y, -1, lv)
	if lv >= 0x1D:
		if h0 == 0x1F and lv == 0x1E:
			p3m3_patch(w, hooks, 0x9C, 0)
		p3m3_patch(w, hooks, 0x7F + lv, int(h0 == 0x1E and lv == 0x1F))


static func _p3m3_damage(w: Pd2World, rng: Pd2Random, u: int) -> int:
	return Fire.fire_damage(w, rng, -1, 0xC, u, 4, w.adv_easy)


static func _p3m3_apply(w: Pd2World, rng: Pd2Random, u: int, d: int) -> void:
	if Fire.apply_hit(w, rng, u, d, -1, 0xC, w.adv_easy, true) == "destroyed":
		Action.destroy_pc98(w, u)


## 0x1A99: the computer's charge at site s (rules._p3m3_charge): its record's init
## refreshes (res 144E:21D); a first damage reaching a unit's condition moves the record's
## target there before the kill (the second damage's kill on the last target)
static func _p3m3_charge(w: Pd2World, rng: Pd2Random, s: int, hooks: Hooks) -> void:
	var sp := _p3m3_xy(w, s)
	hooks.refresh()
	var tgt := sp
	hooks.scroll(sp.x, sp.y)
	var p := sp
	for k in 7 if w.fix_bugs else 6:         # (M12: the hex and its six neighbours)
		if w.on_map(p.x, p.y):
			explosion(w, hooks, p.x, p.y)
			var u := occ(w, p.x, p.y)
			if u != -1:
				var d := s16(_p3m3_damage(w, rng, u))
				if w.ub(u, 0xD) - d <= 0:
					tgt = p
					explosion_kill(w, hooks, tgt.x, tgt.y)
				if d:
					_p3m3_apply(w, rng, u, d)
			if w.F[p.x + MAP * p.y] >> 6:
				explosion_ground(w, hooks, p.x, p.y)
				w.F[p.x + MAP * p.y] &= 0x3F
				if u != -1 and in_play(w, u) and unit_class(w, u) < 2:
					var d := s16(_p3m3_damage(w, rng, u))
					if w.ub(u, 0xD) - d <= 0:
						explosion_kill(w, hooks, tgt.x, tgt.y)
					_p3m3_apply(w, rng, u, d)
		if w.fault != "":
			return
		if k < 6:
			p = MissionScripts.hex_step(sp.x, sp.y, k)


static func _p3m3_work_turn(w: Pd2World, s: int, hooks: Hooks) -> void:
	var a := 0x50AD4E + 2 * s
	if not w.ds8(a) & 0x40 or w.ds8(a) & 0x80:
		return
	var u := bits(w, a, 1, 0x1F)
	if not in_play(w, u) or w.ds8(0x50ADF1):
		w.set_ds8(a, w.ds8(a) & 0xBF)
	else:
		var n := (w.ds8(a + 1) - 1) & 0xF
		w.set_ds8(a + 1, (w.ds8(a + 1) & 0xF0) | n)
		if n:
			return
		orb(w, a, 0x80)
		var cn := w.sb(u, 0xB)
		if cn < 0 or cn >= 64:
			w.fault = "crew outside the table"
			return
		var i := s8(w.cb(cn, 0))
		hooks.line2(0xDD, [["name", i], ["name2", i]])
	w.setb(u, 0x36, 0)


static func _pair(hooks: Hooks, a: int, b: int, col: int) -> void:
	hooks.talk(a, col, 1)
	hooks.talk(b, col, 0)


static func _both(w: Pd2World) -> bool:
	return (w.ds8(A + 0x60) & 0x80) != 0 and (w.ds8(A + 0x62) & 0x80) != 0


## the units sent to the player's charges. M14 ("Fix bugs"): each to one charge; the game picks
## the x of one and the y of another
static func _p3m3_to_charges(w: Pd2World, rng: Pd2Random, pts: Array) -> void:
	for k in range(46, 55):
		var a: Vector2i = pts[rng.r16(pts.size())]
		var b: Vector2i = a if w.fix_bugs else pts[rng.r16(pts.size())]
		w.setb(k, 7, a.x)
		w.setb(k, 8, b.y)


## the opening talk's second speaker: the game reads groups 0, 1, 2's members for groups 0, 2,
## 4 (M13: the groups' own)
static func _p3m3_second(w: Pd2World, c: int) -> int:
	var second := 0xFF
	for j in 3:
		if Flight.group_alive(w, 2 * j):
			for i in 16:
				var m := G(w, 2 * j if w.fix_bugs else j, 6 + i)
				if m != 0xFF and m < second and m != c:
					second = m
	return second


## 0xBD (stage); see notes/p3m3-reading.md (rules.p3m3_turn)
static func p3m3_turn(w: Pd2World, rng: Pd2Random, stage: int, hooks: Hooks) -> int:
	var s9 := A + 0x60
	var s10 := A + 0x62
	var f66 := A + 0x66
	var f67 := A + 0x67
	var c := caller(w)
	if stage == 0:
		w.mission_turn = (w.mission_turn + 1) & 0xFFFF
		_p3m3_work_turn(w, 9, hooks)
		_p3m3_work_turn(w, 10, hooks)
		if w.fault != "":
			return 0
		if not w.ds8(A + 0x6A) & 0x40 and not w.ds8(A + 0xF1) and _both(w):
			var c2 := caller(w)
			if c2 != 0xFF:
				hooks.talk(talk_face(w, rng, c2), 0xA)
				hooks.text(0xDA, 0xA)
				_pair(hooks, 1, 0x12, 0x2B)
				hooks.text(0xDB, 0x2B)
				hooks.talk(8, 0x2B, 0)
				hooks.text(0xDC, 0x2B)
				hooks.text(0xCE, 0xA)
				hooks.wait()
			orb(w, A + 0x6A, 0x40)
		if not w.ds8(A + 0xF1):
			var pts := []
			for i in 15:
				var p := Vector2i(s8(w.bombs[4 * i]), s8(w.bombs[4 * i + 1]))
				if w.on_map(p.x, p.y) and w.bombs[4 * i + 2] == 1:
					pts.append(p)
			if not pts.is_empty():
				_p3m3_to_charges(w, rng, pts)
		for s in range(1, 9):
			var a := A + 0x4E + 2 * s
			if w.ds8(a) & 1 or not w.ds8(a) & 0x40:
				continue
			set5(w, a, bits(w, a, 1, 0x1F) - 1)
			if bits(w, a, 1, 0x1F) == 0:
				_p3m3_charge(w, rng, s, hooks)
				if w.fault != "":
					return 0
				p3m3_patch(w, hooks, 0x91 + s, 0)
				orb(w, a, 1)
				var v := w.ds8(f67)
				w.set_ds8(f67, ((v + 1) & 0xF) | ((v + 0x10) & 0xF0))
		if w.fault != "":
			return 0
		if w.mission_turn % 6 == 0:
			var lv := bits(w, A + 0x64, 1, 0x1F)
			if w.ds8(A + 0x64) & 0x40:
				set5(w, A + 0x64, lv + 1)
				if (lv + 1) & 0x1F == 0x1F:
					w.set_ds8(A + 0x64, w.ds8(A + 0x64) & 0xBF)
			else:
				set5(w, A + 0x64, lv - 1)
				if (lv - 1) & 0x1F == 0x19:
					orb(w, A + 0x64, 0x40)
			_p3m3_water(w, hooks)
		if _both(w) and not w.ds8(A + 0xF1):
			var n := 0
			for i in 16:
				var m := G(w, 0, 6 + i)
				if m != 0xFF and in_play(w, m) and w.sb(m, 9) <= 10 and w.sb(m, 10) <= 15:
					n += 1 if w.ub(m, 0x34) == 0xFF else 2
			if G(w, 0, 5) == n:
				if c != 0xFF:
					var other := 0x16 if w.ds8(A + 0x4E) & 0x40 else 8
					var first := (w.ds8(A + 0x4E) & 0x40) != 0
					hooks.talk(talk_face(w, rng, c), 0xA)
					hooks.text(0xB8, 0xA)
					_pair(hooks, 2, other, 0x2B)
					if w.mission_turn <= 0x12:
						hooks.text(0xB9 if first else 0xBA, 0x2B)
					elif w.mission_turn <= 0x18:
						var ms := [[0xBB, 0x2B], [0xBC, 0xA], [0xBD, 0x2B], [0xBE, 0xA]] if first else [[0xBF, 0x2B], [0xC0, 0x2B]]
						for mc in ms:
							hooks.text(mc[0], mc[1])
					else:
						hooks.text(0xC1 if first else 0xC2, 0x2B)
					hooks.talk(0x12, 0x2B, 0)
					hooks.text(0xC3, 0x2B)
					hooks.wait()
				w.set_ds8(A + 0xF2, 0x80)
				return 0
		if w.mission_turn == 0x18 and not w.ds8(A + 0xF1):
			_pair(hooks, 2, 0x12, 0x2A)
			hooks.text(0xC4, 0x2A)
			if _both(w):
				hooks.talk(talk_face(w, rng, c), 0xB)
				hooks.text(0xE0, 0xB)
				hooks.text(0xC6, 0x2A)
			else:
				hooks.text(0xDF, 0x2A)
				hooks.talk(talk_face(w, rng, c), 0xB)
				hooks.text(0xC7 if (w.ds8(s9) | w.ds8(s10)) & 0x80 else 0xC9, 0xB)
				hooks.text(0xC8, 0x2A)
			hooks.wait()
		if w.ds8(A + 0xF1) and not w.ds8(f66) & 0x40:
			orb(w, f66, 0x40)
			_pair(hooks, 1, 8, 0x2A)
			hooks.text(0xCA, 0x2A)
			hooks.talk(talk_face(w, rng, c), 0xB)
			for mc in [[0xCB, 0xB], [0xCC, 0x2A], [0xCD, 0x2A], [0xCE, 0xB]]:
				hooks.text(mc[0], mc[1])
			hooks.wait()
		if w.ds8(f66) & 0x40:
			var b := w.ds8(f67) >> 4
			if bits(w, f66, 1, 0x1F) != b:
				set5(w, f66, b)
				_pair(hooks, 1, 8, 0x2A)
				if not w.ds8(f66) & 0x80:
					orb(w, f66, 0x80)
					hooks.text(0xCF, 0x2A)
					hooks.text(0xD0, 0x2A)
				else:
					hooks.text(0xD1, 0x2A)
					if b != 8:
						hooks.text(0xD2, 0x2A, [["num", 8 - (w.ds8(f67) & 0xF)]])
			hooks.wait()
		if w.ds8(f66) & 0x40 and w.ds8(f67) & 0xF == 8:
			_pair(hooks, 1, 8, 0x2A)
			for m in [0xD3, 0xD4, 0xAE]:
				hooks.text(m, 0x2A)
			hooks.wait()
			w.set_ds8(A + 0xF2, 0x82)
			return 0
		_flight_turn(w, rng, hooks)
	elif stage == 1:
		if w.ds8(f66) & 0x40:
			for s in range(1, 9):
				var a := A + 0x4E + 2 * s
				if w.ds8(a) & 1 or w.ds8(a) & 0x40:
					continue
				var p := _p3m3_xy(w, s)
				var o := occ(w, p.x, p.y)
				if w.fault != "":
					return 0
				if o != -1 and w.sb(o, 0x36) >= 3:
					w.set_ds8(a, (w.ds8(a) & 0xC1) | 0x40 | 4)
					continue
				for k in range(46, 103):
					if in_play(w, k) and w.ub(k, 3) >> 4 != 2:
						w.setb(k, 3, (w.ub(k, 3) & 0xF) | 0x20)
						w.setb(k, 7, p.x)
						w.setb(k, 8, p.y)
						break
		if w.mission_turn >= 0x1E and w.ds8(A + 0xF1) and not w.ds8(A + 0x68) & 1 and w.ds8(f66) & 0x40:
			orb(w, A + 0x68, 1)
			for g in [24, 25, 26]:
				setG(w, g, 0x18, G(w, g, 0x1A))
				setG(w, g, 0x16, G(w, g, 0x1A))
				setG(w, g, 0x19, G(w, g, 0x1B))
				setG(w, g, 0x17, G(w, g, 0x1B))
				Ai.group_retarget(w, g, w.ds16(A + 0x95), w.ds16(A + 0x97), true)
				setG(w, g, 2, (G(w, g, 2) & 0x0F) | 0x10)
				setG(w, g, 0x1C, 10)
			hooks.talk(talk_face(w, rng, c), 0xA)
			hooks.text(0xD5, 0xA)
			_pair(hooks, 1, 8, 0x2B)
			for mc in [[0xD6, 0x2B], [0xD7, 0xA], [0xD8, 0x2B]]:
				hooks.text(mc[0], mc[1])
			hooks.wait(2)
			hooks.text(0xD9, 0xA)
			hooks.wait()
	if w.ds8(A + 0x4E) & 1:
		if players_on_map(w) == 0:
			_pair(hooks, 1, 0x12, 0x2A)
			hooks.text(0xAC, 0x2A)
			hooks.talk(8, 0xB)
			for mc in [[0xAF if w.ds8(A + 0x68) & 1 else 0xAD, 0xB], [0xAE, 0xB], [0xB0, 0x2A], [0xDE, 0x2A]]:
				hooks.text(mc[0], mc[1])
			hooks.wait()
			w.set_ds8(A + 0xF2, 0x82)
			return 0
		if w.ds8(A + 0xF1):
			var any_in := false
			for k in range(40, 104):
				if in_play(w, k):
					any_in = true
					break
			if not any_in:
				_pair(hooks, 2, 8, 0x2A)
				for m in ([0xB1, 0xB3, 0xB4, 0xAE] if w.ds8(f67) & 0xF else [0xB1, 0xB2, 0xAE]):
					hooks.text(m, 0x2A)
				w.set_ds8(A + 0xF2, 0x82 if w.ds8(f67) & 0xF else 0x83)
				hooks.wait()
				return 0
		else:
			if w.ds8(s9) & 0x81 == 1 or w.ds8(s10) & 0x81 == 1:
				_pair(hooks, 2, 8, 0x2A)
				for m in [0xB5, 0xB6, 0xB7, 0xAE]:
					hooks.text(m, 0x2A)
				w.set_ds8(A + 0xF2, 0x82)
				return 0
			var alarm := false
			for f in w.F:
				if f & 5 == 5:
					alarm = true
					break
			if not alarm and G(w, 0, 5) != bits(w, A + 0x4E, 1, 0x1F):
				alarm = true
			if not alarm:
				for i in 16:
					var m := G(w, 0, 6 + i)
					if m != 0xFF and (w.ub(m, 0) & 0x10 or w.ub(m, 0xD) != 100):
						alarm = true
						break
			if not alarm:
				for k in range(40, 56):
					if w.ub(k, 0xD) != 100:
						alarm = true
						break
			if alarm:
				w.set_ds8(A + 0xF1, 2)
		return 0
	group_scan_pc98(w)
	set5(w, A + 0x4E, G(w, 0, 5))
	var sum := 0
	for i in 5:
		sum += G(w, 0, 6 + i)
	var lv := (sum % 4 + 0x1C) & 0x1F
	set5(w, A + 0x64, lv)
	if lv < 0x1F:
		orb(w, A + 0x64, 0x40)
	setG(w, 0, 2, (G(w, 0, 2) & 0x0F) | 0x20)
	for f in [0x16, 0x18, 0x1A]:
		setG(w, 0, f, w.ds8(A + 0x95))
	for f in [0x17, 0x19, 0x1B]:
		setG(w, 0, f, w.ds8(A + 0x97))
	for i in 5:
		var m := G(w, 0, 6 + i)
		if m != 0xFF:
			w.setb(m, 9, 2)
			w.setb(m, 10, 0xD)
	c = caller(w)
	var second := _p3m3_second(w, c)
	_pair(hooks, 2, 0x12, 0x2A)
	hooks.text(0xA1, 0x2A)
	hooks.talk(8, 0xB)
	for mc in [[0xA2, 0xB], [0xA3, 0x2A], [0xA4, 0xB]]:
		hooks.text(mc[0], mc[1])
	hooks.talk(3, 0x2A, 1)
	hooks.talk(talk_face(w, rng, second), 0x2A, 0)
	hooks.text(0xA5, 0x2A)
	hooks.talk(0x12, 0xB)
	hooks.text(0xA6, 0xB)
	hooks.text(0xA7, 0xB)
	if c == 0:
		hooks.talk(8, 0xB)
	else:
		hooks.talk(0x16, 0xB)
		orb(w, A + 0x4E, 0x40)
	for mc in [[0xA8, 0xB], [0xA9, 0xB], [0xAA, 0x2A]]:
		hooks.text(mc[0], mc[1])
	w.mission_turn = (w.mission_turn + 1) & 0xFFFF
	hooks.wait()
	orb(w, A + 0x4E, 1)
	return 0


static func p3m3_over(w: Pd2World, rng: Pd2Random, hooks: Hooks) -> int:
	w.set_ds8(0x50ADF2, 0x82)
	return 0


static func p3m3_place(w: Pd2World, u: int, hooks: Hooks, rng: Pd2Random = null) -> int:
	var s := 0
	for t in range(1, 11):
		if Vector2i(w.sb(u, 9), w.sb(u, 10)) == _p3m3_xy(w, t):
			s = t
			break
	if not s or w.ds8(0x50AD4E + 2 * s) & 1:
		return -1
	if not w.ds8(0x50AD66) & 0x80:
		orb(w, 0x50AD66, 0x80)
		var c := caller(w)
		if c != 0xFF:
			_pair(hooks, 2, 8, 0x2A)
			hooks.text(0xAB, 0x2A)
			hooks.text(0xE1, 0x2A)
			hooks.talk(talk_face(w, rng, c), 0xB)
			hooks.text(0xE2, 0xB)
			hooks.wait()
			hooks.refresh()
	return s


static func p3m3_redo(w: Pd2World, hooks: Hooks) -> int:
	_p3m3_water(w, hooks)
	for s in range(1, 11):
		if w.ds8(0x50AD4E + 2 * s) & 1:
			p3m3_patch(w, hooks, 0x91 + s, 0)
	return 0


static func p3m3_blast(w: Pd2World, i: int, hooks: Hooks) -> int:
	var s := s8(w.bombs[4 * i + 3])
	if s < 0 or s > 0x50:
		w.fault = "site outside the block"
		return 0
	var a := 0x50AD4E + 2 * s
	if not w.ds8(a) & 1:
		p3m3_patch(w, hooks, 0x91 + s, 0)
		orb(w, a, 1)
		if s <= 8:
			w.set_ds8(0x50AD67, (w.ds8(0x50AD67) & 0xF0) | ((w.ds8(0x50AD67) + 1) & 0xF))
	return 0


# --- the dispatch (rules.MISSION_SCRIPTS_ADV) ---

## run one of the eight hooks of the part's (w.adv_part) mission m: speech / over / redo (no argument),
## menu / command / place (unit), turn (stage; mission 1 also the stack word), blast (bomb)
static func run(w: Pd2World, rng: Pd2Random, m: int, role: String, hooks: Hooks, arg := 0, stack := 0) -> Variant:
	if w.adv_part == 1:
		return AdvPart1.run(w, rng, m, role, hooks, arg)
	if w.adv_part == 2:
		return AdvPart2.run(w, rng, m, role, hooks, arg)
	match role:
		"speech":
			return p3m1_speech(w, rng, hooks)
		"menu":
			return p3m1_menu(w, arg) if m == 1 else (p3m3_menu(w, arg) if m == 3 else 0)
		"command":
			return p3m1_command(w, rng, arg, hooks) if m == 1 else (p3m3_command(w, rng, arg, hooks) if m == 3 else 0)
		"turn":
			if m == 1:
				return p3m1_turn(w, rng, arg, hooks, stack)
			return p3m2_turn(w, rng, arg, hooks) if m == 2 else p3m3_turn(w, rng, arg, hooks)
		"over":
			return [p3m1_over, p3m2_over, p3m3_over][m - 1].call(w, rng, hooks)
		"place":
			return [p3m1_place, p3m2_place, p3m3_place][m - 1].call(w, arg, hooks, rng)
		"redo":
			return [p3m1_redo, p3m2_redo, p3m3_redo][m - 1].call(w, hooks)
		"blast":
			return [p3m1_blast, p3m2_blast, p3m3_blast][m - 1].call(w, arg, hooks)
	return 0

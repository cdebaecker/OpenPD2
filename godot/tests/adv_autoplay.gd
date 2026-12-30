extends SceneTree
## Autoplay for Advanced POWER DoLLS 2: one mission's battle played in the battle scene
## (battle._adv_battle_scene) through its own windows: the turn loop on its worker thread, the
## map clicks, the session's menu, the weapon picker, the target clicks, the boxes and the
## reaction menu answered as a player would, turn after turn, to the end code or MAX_TURNS.
## A mission without its script in the port (battle.AdvStartHooks.m is 0) ends on the losses
## or the turns only.
##
## Harness, not input: no briefing nor sortie (the player's first DoLLS stand landed on free
## hexes 9-13 from the enemy, as tests/probe_sortie.gd does; the approach marked flown).
##   godot [--headless] --path engine/godot -s tests/adv_autoplay.gd -- part mission [turns [seed]]
## Environment: AUTOPLAY_FIX=1 ("Fix bugs" on), AUTOPLAY_RULES=dash / adv, AUTOPLAY_TOUGH=1
## (tests/autoplay.gd), AUTOPLAY_OPEN=1 (1-1, 1-3, 2-1 from the script's own start, 1-1's on mission 2's map: group 0 sent
## out as type 7, the others landed there), AUTOPLAY_OUT (the saves' folder). Each turn is checked: units on the
## map where the occupancy says, condition 0-100, AP not below 0 for the squad. Then the
## autosave is resumed with the options turned back: they must be the battle's.
## AUTOPLAY_ONESHOT=1 (part 3): the mission from the scenario select, REPORT3 after it.
## AUTOPLAY_SORTIE=1: a real start instead: crews and their transports put in the groups by the
## sortie's own code (Brief3, Campaign.group_join), its start check, its start; the flights and the
## script's opening are then the battle's. The squad plays the mission's goals (goals()): the places
## to search or to charge, the trailers, the way out; without one it goes for the nearest enemy.
## AUTOPLAY_CAMPAIGN=n (with AUTOPLAY_SORTIE): on from there, n battles at most, as the game goes: REPORTn, BRIEFn's next
## mission, a sortie, the battle; until the campaign ends. Between two: the pilots' records are the battle's, the
## battle's its gains (campaign()), a save made at the briefing is continued from the title the same.
## AUTOPLAY_CLEAR=1: a failed battle, or one left at the turn limit, is reported as cleared (0x80): the campaign goes on.
## Prints "adv autoplay: ok" or the failures; exit code 1 with any.

var b
var tw: Pd2World
var rng := RandomNumberGenerator.new()
var bad := []
var intent := {}
var acted := {}                  # unit -> orders given this turn
var turns := 0
var seen := {}                   # unit -> hexes stood on
var stats := {}
var held := false
var landing := {}
var fresh := true                # (the next order opens a turn; parts 1-2 have no script to count them)


func note(t: String) -> void:
	print("  ", t)


func tell(t: String) -> void:
	## AUTOPLAY_TRACE=1: every order and answer
	if OS.get_environment("AUTOPLAY_TRACE") != "":
		print("[%6.1f]      > " % (Time.get_ticks_msec() / 1000.0), t)


func count(k: String) -> void:
	stats[k] = stats.get(k, 0) + 1


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var part := int(a[0])
	var mission := int(a[1])
	var max_turns := int(a[2]) if a.size() > 2 else 30
	rng.seed = int(a[3]) if a.size() > 3 else 1
	await process_frame
	var out := OS.get_environment("AUTOPLAY_OUT") if OS.get_environment("AUTOPLAY_OUT") != "" else "user://adv_autoplay"
	var sf = load("res://ui/save_files.gd")
	sf.DIR = out + "/saves"
	sf.ADV_DIR = out + "/adv"
	for d in [sf.DIR, sf.ADV_DIR]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(d + "/" + f))
	var st = root.get_node("Settings")
	st.path = out + "/settings.cfg"
	st.pace = 2
	st.music = 0
	st.sfx = 0
	st.language = "en"
	st.fix_bugs = OS.get_environment("AUTOPLAY_FIX") != ""
	st.rules = OS.get_environment("AUTOPLAY_RULES")
	var gd = root.get_node("GameData")
	gd.language = "en"
	oneshot = OS.get_environment("AUTOPLAY_ONESHOT") != "" and part == 3
	var bw: Pd2World = scenario(gd, sf, mission) if oneshot else gd.adv_brief3_world(part, mission)
	if bw == null:
		print("adv autoplay: no import, or no mission %d-%d" % [part, mission])
		quit(1)
		return
	pm = part * 10 + mission
	var real := OS.get_environment("AUTOPLAY_SORTIE") != "" and pm != 27
	if real:
		for c in PILOTS:   # (pilots with some missions behind them)
			bw.crew[16 * c + 9] += int(OS.get_environment("AUTOPLAY_LEVEL"))
		if not sortie(bw, mission):
			for t in bad:
				print("BAD ", t)
			print("adv autoplay: FAILED (no sortie)")
			quit(1)
			return
	plays = real or OS.get_environment("AUTOPLAY_SORTIE") != ""
	var opens := not real and (OS.get_environment("AUTOPLAY_OPEN") != "" or pm == 27) and (part == 1 and mission in [1, 3] or part == 2 and mission in [1, 2, 3, 7])
	if opens:
		AdvPart1.setG(bw, 0, 0x21, 0x70)
		AdvPart1.setG(bw, 0, 5, 2)
		if part == 2 and mission > 1:         # (its squad rides with group 1, empty here: landed)
			AdvPart1.setG(bw, 0, 3, 0)
			AdvPart1.setG(bw, 0, 2, 0x21)
		for i in 16:
			AdvPart1.setG(bw, 0, 6 + i, 8 + i if i < 2 else 0xFF)
		for k in [8, 9]:                      # (sent out, as the sortie marks them)
			bw.setb(k, 0, (bw.ub(k, 0) | 4) & 0xFE)
			bw.setb(k, 0xD, 100)
			bw.setb(k, 0x36, 0)
	if not real:
		land(bw, gd.mission("adv%d" % part, 1 if opens and part == 1 and mission == 1 else mission - 1), 0 if opens else -1)
	if opens:
		bw.ds[0x4E] &= 0xFE                 # (the script's own start)
	if part == 2 and mission == 7:         # (come down from 2-6 by its lifts, two by each)
		for k in 40:
			if bw.ub(k, 0) & 0xD == 0xC:
				bw.setb(k, 8, k % 4)
				bw.setb(k, 9, 0xFF)
	b = await scene(part, bw)
	b._adv_to_tactics(0)
	var left := int(OS.get_environment("AUTOPLAY_CAMPAIGN"))
	if left > 0:
		await campaign(part, mission, max_turns, left, gd, sf)
		for t in bad.slice(0, 40):
			print("BAD ", t)
		print("adv autoplay: %s" % ("ok" if bad.is_empty() else "FAILED (%d)" % bad.size()))
		quit(0 if bad.is_empty() else 1)
		return
	await play(max_turns)
	var end: int = b.adv_battle_end
	print("adv autoplay %d-%d: fix %s, rules '%s' (adv %s): end 0x%X after %d turns, orders %s" % [part, mission,
			tw.fix_bugs if tw else null, tw.rules if tw else null, tw.adv if tw else null, end & 0xFFFF, turns, stats])
	if tw != null:                    # (the experience won: the counters and levels of the records)
		var gains := {}
		for e in tw.events:
			if str(e[0]) == "grow" and Pd2World.s8(tw.ucrew(e[1], 15)) >= 0:
				gains[e[2]] = gains.get(e[2], 0) + int(e[3])
		print("  experience won by pilots with a record: %s" % gains)
	if tw != null and tw.fix_bugs != st.fix_bugs or tw != null and tw.rules != st.rules:
		bad.append("the options are not the battle's")
	if oneshot:                       # (CONTROL: REPORT3 on the hand-over; a One Shot ends at the title)
		if tw.ds[0xF2] != 0xC0 and end & 0x80 and end != 0xC0:
			var lines := []
			b.log_hook = func(t): lines.append(str(t))
			b._adv_report(end)
			print("  the report: ", lines)
			if not lines.has("adv report 0x%X -> 129" % end):
				bad.append("the One Shot's report did not end at the title")
		if b.w.static_mem[0x506638][0] != 2:
			bad.append("not a One Shot at the end")
	if tw != null and turns > 1:
		await resume(part, sf, st)
	for t in bad.slice(0, 12):
		print("BAD ", t)
	print("adv autoplay: %s" % ("ok" if bad.is_empty() else "FAILED (%d)" % bad.size()))
	quit(0 if bad.is_empty() else 1)


## the pilots' records: crew number -> its 16 bytes and its five counters. Crews 0-26: 27-36 are the mission's guests,
## another NPC chunk each time (part 1's 27 and 28 have records past the table, unit 0's bytes)
const PILOTS := 27


func records(w: Pd2World) -> Dictionary:
	var out := {}
	for c in PILOTS:
		var rec := Pd2World.s8(w.cb(c, 15))
		out[c] = [Array(w.crew.slice(16 * c, 16 * c + 16)),
				range(5).map(func(k): return w.mem8(Debrief.EXP_ADDR + 13 * rec + k)) if rec >= 0 else []]
	return out


## what differs between two sets of records, as "crew c byte f: a > b"; keep: the bytes not looked at
func differ(a: Dictionary, z: Dictionary, keep: Array) -> Array:
	var out := []
	for c in PILOTS:
		for f in 16:
			if a[c][0][f] != z[c][0][f] and not f in keep:
				out.append("crew %d byte %d: %d > %d" % [c, f, a[c][0][f], z[c][0][f]])
		if a[c][1] != z[c][1]:
			out.append("crew %d counters: %s > %s" % [c, a[c][1], z[c][1]])
	return out


class ContinueHooks extends Brief3.SaveHooks:
	func list(_kind: String, _rows: Array) -> int:
		return 0

	func ask(_text: PackedByteArray) -> int:
		return 1


## the briefing's state saved in slot 0 and continued from the title: BRIEFn's world is the same
func continued(gd, sf, part: int, w: Pd2World) -> void:
	var ds := Brief3.ds_image(w)
	var disk := {}
	var nm := Brief3.save_name(ds, 0)
	Brief3.save_write(ds, disk, nm, sf.dos_now())
	var mk: PackedByteArray = gd.adv_makeinit_ds()
	var got: Variant = Brief3.continue_game(mk, disk, ContinueHooks.new(), part)
	if not got is int or got != part:
		bad.append("the save %s is not continued: %s, %s" % [nm, got, Brief3.save_fault])
		return
	Brief3.save_write(mk, disk, Brief3.HANDOVER, sf.dos_now(), Brief3.MK_BASE)
	var bw: Variant = gd.adv_brief3_world_from_disk(part, disk)[0]
	if bw == null:
		bad.append("the save %s: no world" % nm)
		return
	var there := Brief3.ds_image(bw)
	var n := []
	ds[0x11D] |= 0x80                       # (the hand-over's mark; DS:0x48D2 the check sum)
	for i in there.size():
		if there[i] != ds[i] and not i in [0x48D2, 0x48D3]:
			n.append("%X: %d > %d" % [i, ds[i], there[i]])
	print("  saved as %s and continued: %d bytes differ %s" % [nm, n.size(), n.slice(0, 12)])


## AUTOPLAY_CAMPAIGN: battle after battle, through REPORTn and BRIEFn
func campaign(part: int, mission: int, max_turns: int, left: int, gd, sf) -> void:
	while true:
		while b.adv_tactics_w == null:
			await process_frame
		var from := records(b.adv_tactics_w)
		var twin: Pd2World = b.adv_tactics_w.duplicate_world()
		var was: int = b.adv_tactics_w.events.size()
		await play(max_turns)
		var end: int = b.adv_battle_end & 0xFFFF
		if tw == null or not bad.is_empty() and str(bad[-1]).begins_with("fault"):
			return
		var after := records(tw)
		# the battle's own gains, given again to the pilots it began with, make its last records
		var n := 0
		var pilots := {}
		for e in tw.events.slice(was):
			if str(e[0]) == "grow":
				Debrief.grow_exp(twin, tw.sb(e[1], 0xB), ["AP", "ATTACK", "AA", "CC", "DEF"].find(e[2]), e[3])
				if Pd2World.s8(tw.ucrew(e[1], 15)) >= 0:
					n += int(e[3])
					pilots[tw.sb(e[1], 0xB)] = true
		for t in differ(records(twin), after, [5, 6, 7]):
			bad.append("%d-%d, the gains do not make the record: %s" % [part, mission, t])
		var levels := differ(from, after, [0, 1, 2, 3, 4, 5, 6, 7, 8, 14, 15]).filter(func(t): return t.contains("byte"))
		print("campaign %d-%d: end 0x%X after %d turns, orders %s" % [part, mission, end, turns, stats])
		print("  %d experience to %d pilots; levels %s; lost or wounded %s" % [n, pilots.size(), levels,
				range(PILOTS).filter(func(c): return after[c][0][6] & 3).map(func(c): return [c, after[c][0][6] & 3])])
		left -= 1
		if left <= 0:
			return
		var code := end
		if OS.get_environment("AUTOPLAY_CLEAR") != "" and not end in [0x80, 0x83]:
			code = 0x80
		elif not end in [0x80, 0x82, 0x83]:
			print("  left at the turn limit: the campaign stops here")
			return
		var stock: PackedByteArray = tw.stock.duplicate()
		var old = b
		var lines := []
		b.log_hook = func(t): lines.append(str(t))
		b._adv_report(code)
		for i in 600:
			await process_frame
			if current_scene != null and current_scene != old and current_scene.get("campaign") != null or lines.is_empty():
				break
			if is_instance_valid(old):
				for g in windows():
					if g._waiting:
						g._go.emit()
			if not lines[0].ends_with("128") and not lines[0].ends_with("224"):
				break
		print("  the report on 0x%X: %s" % [code, lines])
		if lines.is_empty() or lines[0].ends_with("129"):
			print("  the campaign is over")
			return
		if current_scene == null or current_scene == old:
			bad.append("%d-%d: no next mission after the report" % [part, mission])
			return
		b = current_scene
		b.adv_chain = false
		b.auto_react = false
		b.log_hook = func(t): print("[%6.1f]    | " % (Time.get_ticks_msec() / 1000.0), t)
		mission = b.mission_index + 1
		pm = part * 10 + mission
		turns = 0
		stats = {}
		tries = {}
		reloads = {}
		found = false
		fields = {}
		seen = {}
		acted = {}
		intent = {}
		fresh = true
		# +5 the group, +6 / +7 lost or wounded and its count: the report's own
		for t in differ(after, records(b.w), [5, 6, 7]):
			bad.append("before %d-%d, a record changed: %s" % [part, mission, t])
		print("  next %d-%d; lost or wounded %s; stock %d items, then %d" % [part, mission,
				range(PILOTS).filter(func(c): return b.w.cb(c, 6) & 3).map(func(c): return [c, b.w.cb(c, 6) & 3, b.w.cb(c, 7)]),
				Array(stock).reduce(func(x, y): return x + y), Array(b.w.stock).reduce(func(x, y): return x + y)])
		print("  no machine %s, not free %s" % [range(PILOTS).filter(func(c): return b.w.ub(c, 0xC) == 0xFF),
				range(PILOTS).filter(func(c): return b.w.cb(c, 2) or b.w.cb(c, 5) != 0xFF).map(func(c): return [c, b.w.cb(c, 2), b.w.cb(c, 4), b.w.cb(c, 5)])])
		if pm == 27:                          # (REPORT2's 0xE0: the battle at once)
			continue
		continued(gd, sf, part, b.w)
		rearm(b.w)
		if not sortie(b.w, mission):
			print("  the sortie of %d-%d: %s" % [part, mission, bad[-1]])
			return
		for t in differ(after, records(b.w), [5, 6, 7]):
			bad.append("the sortie of %d-%d changed a record: %s" % [part, mission, t])
		b._adv_to_tactics(0)


class PickHooks extends Brief3.ScenarioHooks:
	var row := 0

	func pick(kind: String, _items: Array) -> int:
		return row if kind == "scenario" else 0


func scenario(gd, sf, mission: int) -> Pd2World:
	## the title's scenario select on the default data (Brief3.scenario_select), its hand-over read
	var ds: PackedByteArray = gd.adv_makeinit_ds()
	var hk := PickHooks.new()
	hk.row = mission - 1
	if ds.is_empty() or Brief3.scenario_select(ds, {}, hk, 3) != 3:
		return null
	var disk := {}
	Brief3.save_write(ds, disk, Brief3.HANDOVER, sf.dos_now(), Brief3.MK_BASE)
	sf.adv_commit({}, disk)
	return gd.adv_brief3_world_from_disk(3, disk)[0]


var oneshot := false             # AUTOPLAY_ONESHOT=1: part 3's mission from the scenario select
var pm := 0                      # part x 10 + mission
var plays := false               # (the goals are played)
var tries := {}                  # a goal's place -> times done
var fields := {}                 # [place, category, turn] -> the way's length from each hex


const CHARGES := [13, 15, 17, 24]    # (the missions whose goals lay explosives: two a DoLL)


## the armament screen (Brief3.equipment_screen) for a pilot whose machine was lost: a machine and weapons the
## stock has
class Rearm extends Brief3.ArmHooks:
	var w: Pd2World
	var rows := []
	var kind := ""

	func showing(k: String, data: Array) -> void:
		kind = k
		rows = data[0] if k in ["machine", "slot"] else []

	func ask(_msg: int, _default: int) -> int:
		return 1

	func list(_n: int, headers: int) -> int:
		var best := -2
		var most := 0
		for i in rows.size():
			var e: Variant = rows[i]
			if e is String:
				continue
			var n: int = w.mem8(Brief3.STOCK_MACH + e) if kind == "machine" else mini(w.mem8(Brief3.STOCK_LAUN + e[0]), w.mem8(Brief3.STOCK_AMMO + e[1]))
			if kind == "machine" and (int(e) == 10 or Flight._machine_class(w, e) == 0):   # (carriers, DoLLS first)
				n *= 100
			if n > most:
				most = n
				best = headers + i
		return best


class AntiAir extends Rearm:
	## (1-4: the launcher with the best air attack in stock for each slot asked, magazines for it in the pockets)
	var has := false

	func showing(k: String, data: Array) -> void:
		kind = k
		has = k == "pocket" and data[0]
		rows = data[1] if k == "pocket" else data[0] if k in ["slot", "item"] else []

	func air(a: int) -> int:
		return Pd2World.s8(w.ammo(a, 2)) if a >= 0 and w.mem8(Brief3.STOCK_AMMO + a) else 0

	func list(_n: int, headers: int) -> int:
		var best := -2
		var most := 20 if kind == "slot" else 0
		for i in rows.size():
			var e: Variant = rows[i]
			if kind == "pocket":                   # (the weapons' magazines: the one with the best in stock)
				var v: int = range(3).map(func(j): return air(Pd2World.s8(w.launcher(e, 0xA + j)))).max()
				if v > most:
					most = v
					best = 1 + int(has) + i
				continue
			if kind == "item":
				if air(e) > most:
					most = air(e)
					best = headers + i
				continue
			if kind != "slot" or e is String or not mini(w.mem8(Brief3.STOCK_LAUN + e[0]), w.mem8(Brief3.STOCK_AMMO + e[1])):
				continue
			if Pd2World.s8(w.ammo(e[1], 2)) > most:
				most = Pd2World.s8(w.ammo(e[1], 2))
				best = headers + i
		return best


func anti_air(w: Pd2World) -> void:
	for c in range(22).filter(func(q): return w.ub(q, 0xC) in [0, 3]).slice(0, 10):     # (those with shoulder mounts)
		var hk := AntiAir.new()
		hk.w = w
		Brief3.equipment_screen(w, c, hk, [6, 7, 8, 9, 12, 13, 14, 15, 16, 17, 4])
		print("  magazines ", range(12).map(func(p): return w.pocket_ammo(c, p)), ", load ", Equipment.stock_total(w, c))
		print("  against helicopters: pilot %d, machine %d, weapons %s" % [c, w.sb(c, 0xC), range(4).map(func(i): return "%d (air %d)" % [w.sb(c, 0xF + 2 * i), w.ammo(w.ammo_id(c, i), 2) if w.launcher_id(c, i) != -1 and w.ammo_id(c, i) != -1 else 0])])
		if w.fault != "":
			bad.append("the armament screen of crew %d: %s" % [c, w.fault])
			return


func rearm(w: Pd2World) -> void:
	var done := []
	for c in PILOTS:
		if w.ub(c, 0xC) != 0xFF or w.cb(c, 2) or w.cb(c, 4) > w.ds16(0x50AD92) or w.cb(c, 6) & 3:
			continue
		var hk := Rearm.new()
		hk.w = w
		Brief3.equipment_screen(w, c, hk, [2, 6, 7, 8, 9, 4])
		done.append([c, w.sb(c, 0xC), range(4).map(func(i): return w.sb(c, 0xF + 2 * i))])
		if w.fault != "":
			bad.append("the armament screen of crew %d: %s" % [c, w.fault])
			return
	print("  armed again [pilot, machine, weapons]: ", done)


func sortie(w: Pd2World, mission: int) -> bool:
	## the plan as the briefing gives it, the squad's groups filled: a group on foot with eight
	## DoLLS, a flown one with a transport and as many as it lifts; a helicopter in each rescue group
	Brief3.sortie_open(w)
	if pm == 14:
		anti_air(w)
	var pool := func(kind: int) -> Array:
		return range(w.ds16(0x50AD05)).map(func(i: int) -> int: return w.ds[7 + i]).filter(func(c: int) -> bool: return w.crew[16 * c + 3] == kind)
	var stat := func(c: int, f: int) -> int: return w.umachine(c, f)
	for g in range(12, 20):                        # (the rescue groups first: few can fly them)
		if Flight.gb(w, g, 2) & 1 and Flight.gb(w, g, 0x21) & 0xF0 == 0x60:
			for c in pool.call(1):
				if w.ub(c, 0xC) in [7, 12] and Campaign.group_join(w, g, c) == 0:
					break
	for g in [0, 2, 4]:                            # (1-5's tunnel is on the plateau of the landing at (59, 20); 2-2's
		if pm in [15, 22] and Flight.gb(w, g, 2) & 1:     # dams are to be reached before the enemy's engineers)
			var t: int = {15: 5, 22: 0}[pm]
			if t in Plan.rows_types(w, g):
				Plan.set_type(w, g, t)
				if pm == 15:                           # (the landing at (30, 36): the way to the tunnel is open from there)
					Flight.setgb(w, g, 0x1F, 2)
	var hour := OS.get_environment("AUTOPLAY_HOUR")
	if hour == "" and pm == 21:                    # (the trailers on the road, their ship gone: earlier they board it)
		hour = "4"
	if hour != "":
		for g in [0, 2, 4]:
			if Flight.gb(w, g, 2) & 1:
				Plan.set_time(w, g, int(hour))
	for g in [0, 2, 4]:
		if not Flight.gb(w, g, 2) & 1 or not pool.call(0).any(func(c: int) -> bool: return w.ub(c, 0xC) != 0xFF):
			continue
		# (what the plan's type asks for, as sortie_check reads it)
		var needs := range(3).map(func(i: int) -> int: return Flight.s8(Brief3._rec(w, 7 + (Flight.gb(w, g, 0x21) & 15) * 0x1C + 7 * i)))
		var tx: bool = pm in CHARGES or needs.any(func(q: int) -> bool: return q in [1, 4, 7])
		var each := 5 if 6 in needs else 6 if pm == 17 else 8
		var room := 99
		if Flight.gb(w, g, 0x21) & 0xF0 < 0x70 and Flight.gb(w, g, 3) & 1:
			room = 0
			var flyers: Array = pool.call(1)
			flyers.sort_custom(func(a: int, z: int) -> bool: return (w.ub(a, 0xC) == 10) != (w.ub(z, 0xC) == 10) and (w.ub(a, 0xC) == 10) == (0 in needs) or w.ub(a, 0xC) == w.ub(z, 0xC) and a < z)
			for c in flyers:
				if 0 in needs and w.ub(c, 0xC) != 10:
					continue
				if Campaign.group_join(w, g, c) == 0:
					room = stat.call(c, 9)
					break
			if room == 0:
				note("group %d: no transport left" % g)
				continue
		var k := Plan.kind(w, g)
		if k in [2, 3]:
			var rows := Plan.sites(w, Plan.SITES_A if k == 2 else Plan.SITES_B)
			var aim: Vector2i = {12: Vector2i(8, 8), 15: Vector2i(50, 19), 16: Vector2i(27, 31), 22: Vector2i(46, 13)}.get(pm, Vector2i(36, 36))
			var base := 0xB1 if k == 2 else 0xD1
			rows.sort_custom(func(a, z): return Pd2World.hexdist(w.ds[base + 4 * a], w.ds[base + 4 * a + 2], aim.x, aim.y) < Pd2World.hexdist(w.ds[base + 4 * z], w.ds[base + 4 * z + 2], aim.x, aim.y))
			if not rows.is_empty():
				Flight.setgb(w, g, 0x1F, rows[0])
		var n := 0
		var men: Array = pool.call(0)
		if pm == 14:
			men.sort_custom(func(a, z): return a < z if (w.launcher_id(a, 0) == 21) == (w.launcher_id(z, 0) == 21) else w.launcher_id(a, 0) == 21)
		for c in men:
			if n < each and stat.call(c, 0xA) <= room and w.ub(c, 0xC) != 0xFF and Campaign.group_join(w, g, c) == 0:
				room -= stat.call(c, 0xA)
				n += 1
				if tx:
					for p in [4, 5]:
						w.setb(c, 0x1B + 2 * p, 0xC)
		note("group %d: needs %s, type %02X, %s, site %d, hour %d" % [g, needs, Flight.gb(w, g, 0x21), Brief3._members(w, g), Flight.gb(w, g, 0x1F), Brief3._arrival(w, g)])
	Brief3.orders_hook(w, mission)
	var log := []
	var r := Brief3.sortie_check(w, log, mission)
	if r[0] != "start" or w.fault != "":
		bad.append("the sortie refused: %s %s %s" % [r, w.fault, log])
		return false
	Brief3.sortie_start(w, true, 0)
	if w.fault != "":
		bad.append("the sortie's start: " + w.fault)
	return w.fault == ""


func tw_of() -> Pd2World:
	return b.adv_tactics_w


func scene(part: int, bw: Pd2World):
	var s = load("res://ui/battle.tscn").instantiate()
	s.campaign = "adv%d" % part
	s.carry = {"adv_world": bw}
	root.add_child(s)
	await process_frame
	s.adv_chain = false
	s.log_hook = func(t): print("[%6.1f]    | " % (Time.get_ticks_msec() / 1000.0), t)
	return s


func resume(part: int, sf, st) -> void:
	## the turn's autosave read as the hand-over, the options turned back: the battle keeps its own
	var was := [tw.fix_bugs, tw.rules]
	var nm := Turn.autosave_name_pc98(tw).get_string_from_ascii().to_upper()
	b.queue_free()
	await process_frame
	st.fix_bugs = not was[0]
	st.rules = "" if was[1] != "" else "dash"
	var marks := [sf.adv_marked(nm), sf.adv_rules_of(nm)]
	print("  the autosave %s: options %s, the battle's %s" % [nm, marks, was])
	if marks != was:
		bad.append("the autosave's options %s, the battle's %s" % [marks, was])


func land(w: Pd2World, doc: Dictionary, but := -1) -> void:
	## (but: a group whose units stay out)
	w.ds[0x4E] |= 1
	var m := w.duplicate_world()
	Turn.map_load_pc98(m, doc.S, doc.M, doc.H)
	var taken := {}
	var foes := []
	for k in w.n_units:
		if w.sb(k, 0x36) >= 3 and w.ub(k, 0) & 4 and w.on_map(w.sb(k, 9), w.sb(k, 10)):
			foes.append(w.pos(k))
			taken[w.pos(k)] = true
	var free := func(h: Vector2i) -> bool:
		var g := h.x + 72 * h.y
		return w.on_map(h.x, h.y) and not taken.has(h) and m.H[g] != 0 and m.terrain[Move.S_MOVE_ROWS + m.terrain[m.T[g]]] in range(1, 5)
	var best := []
	var score := -1
	for y in range(6, 66):
		for x in range(6, 66):
			var h := Vector2i(x, y)
			if not free.call(h):
				continue
			var near := 999
			var n := 0
			for f in foes:
				var d := Pd2World.hexdist(x, y, f.x, f.y)
				near = mini(near, d)
				n += int(d <= 20)
			if not foes.is_empty() and (near < 9 or near > 13):
				continue
			var spots: Array = Ai.spiral(x, y, 2).filter(free)
			if spots.size() >= 8 and n > score:
				score = n
				best = spots
	var i := 0
	for k in 40:
		if i == mini(8, best.size()):
			break
		if w.ub(k, 0xB) == 0xFF or w.ub(k, 0xC) == 0xFF or but != -1 and Ai.unit_group(w, k) == but:
			continue
		w.units[Pd2World.UNIT * k] = (w.ub(k, 0) | 0xC) & 0xFE
		w.units[Pd2World.UNIT * k + 0xD] = 100
		w.units[Pd2World.UNIT * k + 9] = best[i].x
		w.units[Pd2World.UNIT * k + 10] = best[i].y
		w.units[Pd2World.UNIT * k + 0x36] = 0
		for p in 12:                             # (its rounds filled, as Brief3._refit_group at the sortie)
			if w.pocket_ammo(k, p) != -1:
				w.setb(k, 0x1C + 2 * p, w.ammo(w.pocket_ammo(k, p), 0) & 0x3F)
		i += 1
	note("landed %d DoLLS at %s, %d computer units on the map" % [i, best.slice(0, i), foes.size()])


func play(max_turns: int) -> void:
	tw = b.adv_tactics_w
	if tw != null and OS.get_environment("AUTOPLAY_TOUGH") != "":
		tw.tough = true
	var t0 := Time.get_ticks_msec()
	var last := t0
	var beat := t0
	var shown := 0
	while b.adv_loop_on:
		await process_frame
		var act := step(max_turns)
		if act:
			last = Time.get_ticks_msec()
			beat = last
		elif Time.get_ticks_msec() - beat > 10000:
			beat = Time.get_ticks_msec()
			note("%.0f s without a question: waiting on '%s', busy %s, thread alive %s, windows %s" % [(beat - last) / 1000.0,
					b.waiting_on, b.busy, b.adv_thread != null and b.adv_thread.is_alive(), windows().size()])
			if windows().size() > 8:
				note("  windows: %s" % [windows().map(func(g): return [g.role, g._waiting, g.get("text") if g.get("text") != null else "", g.get_parent().get_child_count(), g.size])])
		while shown < tw.safe_log.size():
			note(tw.safe_log[shown])
			shown += 1
		var asked: bool = b.waiting_on != "" or b.adv_waiting
		if Time.get_ticks_msec() - last > (20000 if asked else 240000):
			bad.append("stuck in turn %d: waiting on '%s', the player's turn %s, windows %s" % [turns, b.waiting_on,
					b.adv_waiting, windows().map(func(g): return [g.role, g.items.slice(0, 3)])])
			b.adv_chain = false
			for t in bad:
				print("BAD ", t)
			print("adv autoplay: FAILED")
			OS.kill(OS.get_process_id())
	if tw != null and tw.fault != "":
		bad.append("fault at the end: " + tw.fault)


func windows() -> Array:
	return b._win_root().find_children("*", "", true, false).filter(func(g): return g.has_method("answer") and g.get("role") != null and not g.is_queued_for_deletion() and g.is_visible_in_tree())


func hold(on: bool) -> void:
	## the left button held (the original's way to a turn with no unit left)
	if on == held:
		return
	held = on
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = on
	e.position = Vector2(-50, -50)
	Input.parse_input_event(e)


func step(max_turns: int) -> bool:
	if tw != null:
		hold(turns > 0 and not b.adv_waiting and mine(b.shown_w()).is_empty())    # (the screen's copy: the thread changes tw)
	var ws := windows()
	for i in range(ws.size() - 1, -1, -1):
		var g = ws[i]
		if g._waiting:
			g._go.emit()
			return true
	if b.waiting_on != "":
		if not b.hex_pick.is_empty():
			var hs: Array = b.hex_pick
			var h: Variant = intent.get("hex", null)
			intent.erase("hex")
			if not h in hs:
				h = hs[rng.randi() % hs.size()] if hs[0] is Vector2i and rng.randf() < 0.7 else -2
			tell("hex %s of %d" % [h, hs.size()])
			b._answer_hex(h)
			return true
		if b.adv_look_wait:
			b.adv_look_wait = false
			b.react_sem.post()
			return true
		for i in range(ws.size() - 1, -1, -1):
			var g = ws[i]
			if not g.chosen.get_connections().is_empty():
				var v := pick(g)
				tell("window %s %s: %d" % [g.role, str(g.items.slice(0, 4)).left(120), v])
				g.answer(v)
				return true
		if b.waiting_on == "_open_adv_info":
			for c in b._win_root().get_children():
				if c is Control and not c.gui_input.get_connections().is_empty():
					var e := InputEventMouseButton.new()
					e.button_index = MOUSE_BUTTON_LEFT
					e.pressed = true
					c.gui_input.emit(e)
					return true
		return false
	if not b.adv_waiting:
		return false
	if not b.adv_click_for.is_empty():
		var at: Variant = land_hex(b.adv_click_for[0], b.adv_click_for[1])
		if not at is Vector2i:
			return false                           # (the marks not shown yet)
		tell("%s of unit %d at %s" % ["flight" if b.adv_click_for[0] else "drop", b.adv_click_for[1], at])
		count("flight" if b.adv_click_for[0] else "drop")
		b._adv_send(9, at.x, at.y)
		return true
	if not b.adv_marks.is_empty():
		var to: Variant = move_hex()
		if to == null:
			tell("no move of %d marks" % b.adv_marks.size())
			b._adv_send(-2)
		else:
			tell("move to %s" % to)
			count("move")
			b._adv_send(9, to.x, to.y)
		return true
	order(max_turns)
	return true


func land_hex(fly: bool, u: int) -> Variant:
	## the transport's next hex: near the squad's first goal (the nearest enemy without one), its
	## own there or with its AP low (the menu); a DoLL's drop: any marked hex
	var hs: Array = b.adv_marks
	if hs.is_empty():
		return null
	if not fly:
		if pm == 22:                               # (onto the west dam's free sites, else near them)
			var free := range(5).map(func(i): return AdvPart2.xy(tw, AdvPart2.P2M2_SITES, i)).filter(func(h): return tw.O[h.x + 72 * h.y] == 0)
			if not free.is_empty():
				hs = hs.duplicate()
				hs.sort_custom(func(a, z): return free.map(func(h): return dist(h, a)).min() < free.map(func(h): return dist(h, z)).min())
				return hs[0]
		return hs[rng.randi() % hs.size()]
	var p := tw.pos(u)
	var todo := goals().map(func(g): return g[0])
	if todo.is_empty():
		todo = foes().map(func(k): return tw.pos(k))
	if todo.is_empty():
		return p
	var near := func(h: Vector2i) -> int: return todo.map(func(t): return Pd2World.hexdist(h.x, h.y, t.x, t.y)).min()
	var drops := func(at: Vector2i) -> bool: return Ai.spiral(at.x, at.y, 2).any(func(q): return tw.on_map(q.x, q.y) and tw.H[q.x + 72 * q.y] >= 30 and Drop._cost(tw, 0, q.x, q.y) != 0)
	if tw.sb(u, 0xE) < 4 or near.call(p) <= 5 and drops.call(p):
		return p
	var best: Vector2i = p
	for h in hs:
		if near.call(h) < near.call(best) and Pd2World.hexdist(h.x, h.y, p.x, p.y) < tw.sb(u, 0xE):
			best = h
	return best


func pick(g) -> int:
	## the row a window is answered with
	var role: String = g.role
	var place: String = g.get_meta("place", "")
	if place == "drop_menu":
		return 0 if rng.randf() < 0.5 else 1
	if place == "drop_who":                        # (back to the menu now and then: nowhere to drop here)
		return -2 if rng.randf() < 0.15 else rng.randi() % g.items.size()
	if g.has_meta("choices"):                     # the weapon picker
		var ok: Array = g.get_meta("choices")
		var s: Variant = intent.get("slot", null)
		intent.erase("slot")
		if s != null and s in ok:
			return s
		var guns := ok.filter(func(v): return int(v) < 4)
		if b.react_target != -1 or b.waiting_on != "_open_weapon":
			return -2 if guns.is_empty() else guns[0]
		if intent.get("react", false):
			intent.erase("react")
			return -2 if guns.is_empty() else guns[0]
		return -2
	if intent.get("reload", 0) > 0 and not intent.has("charge") and role != "command":
		intent.reload -= 1                         # (the slot's menu, "reload" alone for an empty one; the first magazine)
		return 0
	if intent.get("set", 0) > 0 and role != "command" and b.waiting_on != "_open_status" and g.items.size() < 24:
		intent.set -= 1
		return 0
	if role == "command":
		var c: int = intent.get("menu", -2)
		intent.erase("menu")
		if c == 11 and c >= g.items.size() and intent.has("try"):   # (not offered now: no try)
			tries[intent.try] -= 1
			count("cmd not offered")
		intent.erase("try")
		return c if c < g.items.size() else -2
	if role == "reaction":
		count("reaction menu")
		if g.items.size() > 2 and rng.randf() < 0.75:
			intent["react"] = true
			count("reaction")
			return 2 + rng.randi() % (g.items.size() - 2)
		return 1 if rng.randf() < 0.8 else 0
	if g.has_meta("refused"):
		var r: int = (g.get_meta("refused") as Array).find(false)
		return -2 if r < 0 else r
	if role == "status" or b.waiting_on == "_open_status":
		if intent.has("charge"):
			var n: int = intent.charge
			intent.erase("charge")
			if not intent.has("reload"):
				intent["set"] = 2                  # (the pocket's menu, the mission's question: placed)
			for i in status_rows.size():           # (the window's rows leave the empty pockets out)
				if int(status_rows[i][1]) == n:
					return i
			return -2
		if intent.has("row"):
			var r: int = intent.row
			intent.erase("row")
			return r if r < g.items.size() else -2
		return -2
	if ending and b.waiting_on == "_open_choice":  # ("end the turn?")
		ending = false
		return 0
	if plays and b.waiting_on == "_open_choice" and g.items.size() >= 24:
		return 0                                   # (a charge's fuse: the shortest)
	if pm == 13 and not cmd_on and [1, 6, 11].any(func(s): return not AdvPart1._p1m3_blown(tw, s) and range(5).all(func(i): return tw.ds8(AdvPart1.A + 0x4E + 2 * (s + i)) & 0x40 != 0)):
		return 0                                   # (a wall's five charges: blown up)
	if not cmd_on and b.waiting_on == "_open_choice" and pm in [13, 16, 24, 25] and g.items.size() == 2 and rescue_waits():
		return 1
	if role in ["box", "prompt"] or role == "" and g.items.size() <= 2:
		return 0
	if g.items.size() > 0 and intent.get("rows", 0) < 6:
		intent["rows"] = intent.get("rows", 0) + 1
		return rng.randi() % g.items.size()
	return -2


var cmd_on := false              # (a unit's own command runs)
var status_rows := []
var ending := false              # (the turn's end asked for, its question to come)


func rescue_waits() -> bool:
	## a rescue helicopter asks to leave: not before those it came for are on board
	for g in 23:
		if Flight.gb(tw, g, 5) and Flight.gb(tw, g, 0x21) & 0xF0 == 0x60 and Flight.gb(tw, g, 2) & 0xF0 == 0xA0 and Flight.gb(tw, g, 0x20) in [1, 2]:
			if pm == 16:
				var who: int = tw.ds8(AdvPart1.A + 0x6A) >> 1 & 0x1F
				return tw.ds8(AdvPart1.A + 0x6A) & 1 != 0 and AdvScripts.in_play(tw, who)
			if pm == 25 and AdvPart2.p2m5_seen(tw):
				return not mine().is_empty()       # (all five: nobody left on the map ends the mission)
			if pm == 24 and Flight.gb(tw, g, 0x20) == 1 and mine().any(func(u): return dist(tw.pos(u), tw.pos(Flight.gb(tw, g, 6))) <= 12):
				return true                        # (room for the others still on their way)
			return not range(40).any(func(k): return tw.ub(k, 0x36) == 0 and tw.ub(k, 0) & 0xC == 0xC and tw.ub(k, 9) == 0xFF and tw.ub(k, 0x34) in range(64) and tw.ub(k, 0x33) == tw.ub(k, 0x34))
	return false


func mine(c: Pd2World = tw) -> Array:
	return range(c.n_units).filter(func(u): return c.sb(u, 0x36) == 0 and AdvScripts.in_play(c, u))


func foes() -> Array:
	return range(tw.n_units).filter(func(u): return tw.sb(u, 0x36) >= 3 and AdvScripts.in_play(tw, u))


func order(max_turns: int) -> void:
	intent = {}
	cmd_on = true
	if fresh:
		fresh = false
		turns += 1
		acted = {}
		check()
		if turns == 1 and OS.get_environment("AUTOPLAY_MAP") != "":
			for y in 72:                    # (the ground for DoLLS: . 1 a hex, 2-9 slower, # none; o ours, x theirs)
				var row := ""
				for x in 72:
					var i: int = x + 72 * y
					var cost := tw.terrain[Move.S_MOVE_ROWS + tw.terrain[tw.T[i]]]
					var o := tw.O[i] - 1
					row += ("x" if tw.sb(o, 0x36) >= 3 else "o") if o >= 0 else "#" if cost == 0 or tw.H[i] == 0 else "." if cost == 1 else str(mini(cost, 9))
				print("MAP %2d %s" % [y, row])
		if turns == 1 and plays:
			for g in 23:
				if Flight.gb(tw, g, 5):
					note("  group %d after the start: +2 %02X +3 %02X type %02X at (%d,%d) in area, members %s" % [g, Flight.gb(tw, g, 2), Flight.gb(tw, g, 3), Flight.gb(tw, g, 0x21),
							Flight.gb(tw, g, 0x16), Flight.gb(tw, g, 0x17), Brief3._members(tw, g).map(func(u): return "%d(%d,%d)%s%d" % [u, tw.sb(u, 9), tw.sb(u, 10), "x" if tw.ub(u, 0) & 1 else " ", tw.ub(u, 0xD)])])
			note("  the hour %d" % tw.mission_turn)
		if OS.get_environment("AUTOPLAY_GROUPS") != "":
			var own := OS.get_environment("AUTOPLAY_GROUPS") == "own"
			for g in range(0 if own else 23, 23 if own else 64):
				if Flight.gb(tw, g, 5) and (own or Flight.gb(tw, g, 2) >> 4 & 3 != 0):
					note("  g%d +2 %02X +3 %02X hour %d fuel %d at (%d,%d) to (%d,%d) %s" % [g, Flight.gb(tw, g, 2), Flight.gb(tw, g, 3), Pd2World.s16(Flight.gb(tw, g, 0x1D) | Flight.gb(tw, g, 0x1E) << 8), Flight.gb(tw, g, 0x20), Flight.gb(tw, g, 0x16), Flight.gb(tw, g, 0x17), Flight.gb(tw, g, 0x18), Flight.gb(tw, g, 0x19),
							Brief3._members(tw, g).slice(0, 4).map(func(u): return "%d(%d,%d)f%02X" % [u, tw.sb(u, 9), tw.sb(u, 10), tw.ub(u, 0)])])
		note("turn %d (%d): squad %s, %d computer units" % [turns, tw.mission_turn,
				mine().map(func(u): return "%d(%d,%d) %d%% %dAP" % [u, tw.sb(u, 9), tw.sb(u, 10), tw.ub(u, 0xD), tw.sb(u, 0xE)]), foes().size()])
		if plays:
			note("  " + progress())
	if mine().is_empty() and not plays:
		note("the squad is lost: the turn given back by the held button, the battle left")
	if turns > max_turns or mine().is_empty() and not plays:
		b.adv_abort = true                      # (the scene's own way out: 0xC0)
		b._adv_send(0x15)
		return
	if plays:
		if not play_goals():
			tell("end the turn")
			fresh = true
			cmd_on = false
			ending = true
			b._adv_send(0x13)
		return
	for u in mine():
		var n: int = acted.get(u, 0)
		if n >= 5 or tw.sb(u, 0xE) < 4 or tw.ub(u, 0) & 1:
			continue
		acted[u] = n + 1
		var s := shot(u)
		if not s.is_empty():
			intent = {"menu": s[0], "slot": s[1], "hex": tw.pos(s[2])}
			count("fire")
		elif n < 2:
			intent = {"menu": rng.randi() % 3 if rng.randf() < 0.3 else 0, "unit": u}
		else:
			var c: int = [6, 7, 8, 8, 9, 9, 10, 11][rng.randi() % 8]
			intent = {"menu": c, "row": rng.randi() % 14}
			count(["support", "status", "search", "conceal", "carry", "mission"][c - 6])
		tell("unit %d: %s" % [u, intent])
		b._adv_send(9, tw.sb(u, 9), tw.sb(u, 10))
		return
	tell("end the turn")
	fresh = true
	b._adv_send(0x13)


func goals() -> Array:
	## [hex, how near, what ("cmd" the mission's command, "charge" an explosive, "" stand there), how often]
	var out := []
	var add := func(h: Vector2i, near: int, what: String, times: int) -> void:
		if tw.on_map(h.x, h.y) and tries.get([h, what], 0) < times:
			out.append([h, near, what, times])
	var sites := func(base: int, n: int) -> Array:
		return range(n).map(func(i: int) -> Vector2i: return AdvPart2.xy(tw, base, i))
	var ours := range(tw.n_units).filter(func(u): return AdvScripts.in_play(tw, u) and tw.sb(u, 0x36) < 3 and tw.ub(u, 0xC) in [7, 12])
	var board := func() -> void:
		for u in ours:
			add.call(tw.pos(u), 2, "cmd", 40)
	var bit := func(a: int, m: int) -> bool: return tw.ds8(AdvPart1.A + a) & m != 0
	match pm:
		11:                                        # (the opening's report brings the main map; there, once the enemy withdraws)
			if AdvPart1.p1m1_opening(tw):
				add.call(Vector2i(20, 30), 0, "cmd", 40)
			elif bit.call(0x52, 0x40) or tw.ds8(AdvPart1.A + 0x53) & 0xF:
				add.call(Vector2i(34, 30), 0, "cmd", 40)
			else:
				for o in foes():
					if on_heights(tw.pos(o)):
						add.call(tw.pos(o), 1, "", 99)
		13:
			for i in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]:
				add.call(AdvPart1.P1M3_SITES[i], 0, "charge", 1)
			board.call()
		14:                                        # (the way of all their helicopters)
			var k := 0
			for u in mine():                       # (spread along it, for a shot at each more than once)
				out.append([[Vector2i(36, 40), Vector2i(41, 38), Vector2i(47, 38), Vector2i(42, 35)][k % 4], 3, "", 99, 0, u])
				k += 1
		15:
			for h in [Vector2i(35, 19), Vector2i(35, 20)]:
				add.call(h, 0, "charge", 1)
		16:
			out.append_array(goals_16())
		17:
			if not AdvPart1.p1m7_second(tw):
				for i in 9:
					add.call(AdvPart1.P1M7_SITES[i], 0, "charge", 1)
				if out.size() < 7:
					for x in range(8, 64, 8):
						add.call(Vector2i(x, 70), 0, "", 99)
			else:
				for u in mine():
					add.call(tw.pos(u), 0, "cmd", 3)
		21:                                        # (ten trailers shot, then away by the west edge)
			var dead := range(40, 60).filter(func(u): return tw.ub(u, 0) & 1 or not tw.ub(u, 0xD))
			if dead.size() >= 10:
				for y in range(4, 68, 4):
					add.call(Vector2i(1, y), 0, "", 99)
			else:
				for u in range(40, 60):
					if AdvScripts.in_play(tw, u):
						add.call(tw.pos(u), 3, "", 99)
		22:                                        # (one dam's five sites taken: a charge out, a free one held)
			var d := 0 if AdvPart2.low(tw, 0x51) != 2 else 5
			var dam := AdvPart2.xy(tw, AdvPart2.P2M2_SITES, d + 2)
			if range(d, d + 5).all(func(i): return AdvPart2.low(tw, 0x51 + 2 * i) == 0) and turns > 18 and not foes().any(func(o): return dist(tw.pos(o), dam) <= 14):
				for o in AdvPart2._p2m2_foes():        # (nobody comes any more: after them)
					if AdvScripts.in_play(tw, o):
						add.call(tw.pos(o), 1, "", 99)
				return out
			for i in range(d, d + 5):
				add.call(AdvPart2.xy(tw, AdvPart2.P2M2_SITES, i), 0, "cmd" if AdvPart2.low(tw, 0x51 + 2 * i) == 1 else "", 40)
		24:                                        # (the control rooms' valves shut, 30 AP; the big ones blown up)
			for i in 10:
				var h := AdvPart2.xy(tw, AdvPart2.P2M4_SITES, i)
				var n := AdvPart2.low(tw, 0x4F + 2 * (i + 21))
				if i < 7 and n == 0:
					add.call(h, 0, "cmd", 40)
					if not out.is_empty() and out[-1][0] == h:
						out[-1].append(30)
				elif i >= 7 and n < 10:
					add.call(h, 0, "charge", 12)
			if out.is_empty():
				board.call()
		25:                                        # (hidden by the convoy's road until a trailer passes)
			if AdvPart2.p2m5_seen(tw):             # (one inspected: to the landing of the rescue, away with it)
				var there := ours.filter(func(u): return dist(tw.pos(u), Vector2i(63, 14)) <= 2)
				for u in mine():                   # (every one of them, not after it while it flies in)
					if there.is_empty():
						out.append([Vector2i(63, 14), 3, "", 99, 0, u])
					else:
						out.append([tw.pos(there[0]), 2, "cmd", 40, 0, u])
			elif quiet():
				for h in [Vector2i(24, 46), Vector2i(24, 48)]:
					add.call(h, 1, "", 99)
			else:
				for u in near_trailers(99):
					if tw.sb(u, 10) > 54:             # (they come up the road past here: 13 hexes a turn)
						add.call(Vector2i(9, 48), 2, "", 99)
						break
					add.call(tw.pos(u), 1, "cmd", 6)
		26:
			for h in sites.call(AdvPart2.P2M6_SITES, 5):
				add.call(h, 0, "cmd", 12)
		27:                                        # (the switches and bulkheads on the way to the two targets)
			for u in [252, 253]:
				if AdvScripts.in_play(tw, u):
					add.call(tw.pos(u), 1, "cmd", 40)
			for h in AdvPart2.P2M7_SWITCHES:
				if not AdvPart2._p2m7_get(tw, AdvPart2.P2M7_SWITCHES[h]):
					add.call(h, 0, "cmd", 6)
			for D in AdvPart2.P2M7_DOORS:
				if AdvPart2._p2m7_shut(tw, D):
					for h in D.at:
						add.call(h, 0, "cmd", 6)
		33:                                        # (unseen: the two places' work, then back to the way in)
			if quiet():
				var over := true
				for s in [9, 10]:
					var f := tw.ds8(AdvPart1.A + 0x4E + 2 * s)
					over = over and f & 0x80 != 0
					if not f & 0xC0:
						add.call(AdvScripts._p3m3_xy(tw, s), 0, "cmd", 40)
				if over:
					for h in [Vector2i(6, 11), Vector2i(7, 12), Vector2i(6, 13), Vector2i(5, 12), Vector2i(4, 13), Vector2i(3, 12), Vector2i(7, 10), Vector2i(5, 10)]:
						add.call(h, 3, "", 99)
	return out


func quiet() -> bool:
	## a mission not to be seen in, so far: no shot, nobody moved but to a goal
	match pm:
		25: return not tw.ds8(AdvPart1.A + 0x78) & 0x40 and not tw.ds8(AdvPart1.A + 0x76) & 0x40
		33: return tw.ds8(AdvPart1.A + 0xF1) == 0
	return false


func on_heights(p: Vector2i) -> bool:          # (1-1: the ground its end is judged on)
	return p.x >= 12 and p.x <= 50 and p.y >= 18 and p.y <= 43


func near_trailers(d: int) -> Array:
	## 2-5: the trailers in play with one of the squad within d hexes
	return range(48, 52).filter(func(k): return AdvScripts.in_play(tw, k) and mine().any(func(u): return dist(tw.pos(u), tw.pos(k)) <= d))


var found := false               # 1-6: every place taken once, the search on


func goals_16() -> Array:
	## 1-6: he is behind the last place of the kind not searched third: two places outside the block, one in
	## it, then the four others outside, all taken first (the first search starts the block's six turns); then
	## the finder to the shuttle, the others out of the block
	var out := []
	if tw.ds8(AdvPart1.A + 0x6A) & 1:
		var who: int = tw.ds8(AdvPart1.A + 0x6A) >> 1 & 0x1F
		var ships := [0x1D, 0x1E].filter(func(k): return AdvScripts.in_play(tw, k))
		for u in mine():
			if u == who and not ships.is_empty():
				out.append([tw.pos(ships[0]), 2, "cmd", 40, 0, u])
			else:
				out.append([Vector2i(60, 11), 4, "", 99, 0, u])
		return out
	var left := []
	for s in [10, 7, 6, 11, 12, 8, 9]:
		if not tw.ds8(AdvPart1.A + 0x51 + 2 * s) & 0xF:
			left.append(AdvPart1.P1M6_SITES[s])
	var ready := left.all(func(h: Vector2i) -> bool:
		var o := tw.O[h.x + 72 * h.y] - 1
		return o >= 0 and tw.sb(o, 0x36) == 0 and tw.sb(o, 0xE) >= 16)
	if ready and not found:
		found = true
		note("the seven places are taken")
	for i in left.size():
		out.append([left[i], 0, "cmd" if found and i == 0 else "", 99])
	return out


func boost(o: int) -> int:
	## the target to take before others, by the mission
	match pm:
		11: return 60 if on_heights(tw.pos(o)) else 0
		21: return 300 if o >= 40 and o < 60 else 0
		22: return (60 if o < 98 and o % 10 < 8 else 0) - 8 * range(10).map(func(i): return dist(tw.pos(o), AdvPart2.xy(tw, AdvPart2.P2M2_SITES, i))).min()
		33: return 100 - 8 * range(1, 9).map(func(s): return dist(tw.pos(o), AdvScripts._p3m3_xy(tw, s))).min()
	return 0


func watched() -> Dictionary:
	## 3-3 unseen: the hexes the enemy's sensors reach (every unit's: a test may know where they all are)
	if pm != 33 or not quiet():
		return {}
	if fields.has("watched"):
		return fields.watched
	var out := {}
	for o in foes():
		var rp := Sight.recon_range(tw, o)
		var p := tw.pos(o)
		var mm := Sight.search_map(tw, p.x, p.y, rp.x, rp.y)
		if mm == null:
			continue
		for ly in mm.h:
			for lx in mm.w:
				if mm.at(lx, ly) == 1:
					out[Vector2i(mm.x0 + lx, mm.y0 + ly)] = true
		for q in Ai.spiral(p.x, p.y, 2):
			out[q] = true
	fields.watched = out
	return out


func dist(a: Vector2i, z: Vector2i) -> int:
	return Pd2World.hexdist(a.x, a.y, z.x, z.y)


func where() -> String:
	## the enemy's units by blocks of 12 x 12 hexes, and how many are spotted
	var n := {}
	for o in foes():
		var k := tw.pos(o) / 12
		n[k] = n.get(k, 0) + 1
	return "%s, %d rounds of ours, %d spotted" % [n, mine().map(func(u): return range(4).map(func(s): return maxi(tw.slot_count(u, s), 0) if tw.launcher_id(u, s) != -1 else 0).reduce(func(a, z): return a + z, 0)).reduce(func(a, z): return a + z, 0), foes().filter(func(o): return tw.ub(o, 0) & 0x10 != 0).size()]


func progress() -> String:
	match pm:
		11: return "foes %s, opening %s, flags %02X %02X" % [where(), AdvPart1.p1m1_opening(tw), tw.ds8(AdvPart1.A + 0x50), tw.ds8(AdvPart1.A + 0x52)]
		13: return "%d through, walls %s" % [AdvPart1._p1m3_through(tw), [1, 6, 11].map(func(s): return AdvPart1._p1m3_blown(tw, s))]
		15: return "%d through" % AdvPart1._p1m5_through(tw)
		16: return "found %d, block %02X" % [tw.ds8(AdvPart1.A + 0x6A), tw.ds8(AdvPart1.A + 0x6C)]
		21: return "way %d, trailers %s, %d trailers shot" % [AdvPart2.low(tw, 0x73), range(40, 60).filter(func(u): return AdvScripts.in_play(tw, u)).map(func(u): return tw.pos(u)), range(40, 60).filter(func(u): return tw.ub(u, 0) & 1).size()]
		22: return "foes %s, at %s, beaten %d, sites %s" % [where(), range(10).map(func(i): return AdvPart2.xy(tw, AdvPart2.P2M2_SITES, i)), AdvPart2._p2m2_foes().filter(func(k): return tw.ub(k, 0) & 0xC == 0xC and (not tw.ub(k, 0xD) or tw.ub(k, 0) & 1)).size(), range(10).map(func(i): return AdvPart2.low(tw, 0x51 + 2 * i))]
		14: return "%d through, %s, targets %s" % [AdvPart1._p1m4_through(tw), where(), foes().map(func(k): return tw.pos(k))]
		24: return "charges %s, valves %s" % [mine().map(func(u): return "%d:%s" % [u, range(12).filter(func(p): return tw.pocket_ammo(u, p) != -1 and tw.ammo(tw.pocket_ammo(u, p), 8) & 15 == 13).map(func(p): return tw.pocket_count(u, p))]), range(21, 31).map(func(s): return AdvPart2.low(tw, 0x4F + 2 * s))]
		25: return "others %s, trailers %s, seen %d, flags %02X %02X" % [foes().map(func(k): return "%d%s r%d" % [k, tw.pos(k), Sight.recon_range(tw, k).x]).slice(0, 8), range(48, 52).map(func(k): return tw.pos(k)), AdvPart2.p2m5_seen(tw), tw.ds8(AdvPart1.A + 0x76), tw.ds8(AdvPart1.A + 0x78)]
		27: return "targets %s, switches %s, bulkheads shut %s" % [[252, 253].map(func(k): return tw.pos(k)), AdvPart2.P2M7_SWITCHES.values().map(func(v): return AdvPart2._p2m7_get(tw, v)), AdvPart2.P2M7_DOORS.map(func(D): return AdvPart2._p2m7_shut(tw, D))]
		33: return "places %s, alert %d, work %02X %02X" % [range(9, 11).map(func(k): return AdvScripts._p3m3_xy(tw, k)), tw.ds8(AdvPart1.A + 0xF1), tw.ds8(AdvPart1.A + 0x60), tw.ds8(AdvPart1.A + 0x62)]
	return ""


func way(to: Vector2i, cat: int) -> PackedInt32Array:
	## how many move points from each hex to `to` on open ground (0x7FFFFFFF: no way)
	var key := [to, cat]
	if fields.has(key):
		return fields[key]
	var shy := watched()
	var f := PackedInt32Array()
	f.resize(72 * 72)
	f.fill(0x7FFFFFFF)
	f[to.x + 72 * to.y] = 0
	var rows := [[to]]
	var d := 0
	while d < rows.size():
		for h in rows[d]:
			if f[h.x + 72 * h.y] != d:
				continue
			var cost := tw.terrain[Move.S_MOVE_ROWS + 16 * cat + tw.terrain[tw.T[h.x + 72 * h.y]]]
			var next := d + (cost if cost else 1)
			while rows.size() <= next:
				rows.append([])
			for q in Ai.spiral(h.x, h.y, 1).slice(1):
				var i: int = q.x + 72 * q.y
				if pm == 33 and to == Vector2i(10, 65) and q.x > 14 and q.y < 45 and quiet():
					continue                       # (3-3's near place: by the west shore)
				if next < f[i] and not shy.has(q) and tw.terrain[Move.S_MOVE_ROWS + 16 * cat + tw.terrain[tw.T[i]]] != 0 and tw.H[i] != 0:
					f[i] = next
					rows[next].append(q)
		d += 1
	fields[key] = f
	return f


func play_goals() -> bool:
	## one order of the squad: at its goal's place the goal's act, else a shot, else the way there
	if acted.is_empty():
		fields = {}
		var todo := goals()
		aims = {}
		if pm == 22 and not (todo.size() > 0 and todo[0][1] == 1):                     # (a place's nearest, those with work first; the others fight)
			todo.sort_custom(func(a, z): return a[0].x < z[0].x if (a[2] == "cmd") == (z[2] == "cmd") else a[2] == "cmd")
			for g in todo:
				var free := mine().filter(func(u): return not aims.has(u) and way(g[0], Ai.cat_of(tw, u))[tw.sb(u, 9) + 72 * tw.sb(u, 10)] != 0x7FFFFFFF)
				if not free.is_empty():
					free.sort_custom(func(a, z): return way(g[0], Ai.cat_of(tw, a))[tw.sb(a, 9) + 72 * tw.sb(a, 10)] < way(g[0], Ai.cat_of(tw, z))[tw.sb(z, 9) + 72 * tw.sb(z, 10)])
					aims[free[0]] = g
			todo = []
		for u in mine():                       # (each to the nearest goal nobody nearer has taken)
			var best: Variant = null
			var top := 0x7FFFFFFF
			for g in todo:
				if g.size() > 5 and g[5] != u:
					continue
				if g[3] <= 40 and aims.values().count(g) >= (1 if pm in [22, 33] else 2):     # (two for a place, the others fight)
					continue
				if g.size() > 4 and Move.max_ap(tw, u) < g[4]:
					continue
				var d := way(g[0], Ai.cat_of(tw, u))[tw.sb(u, 9) + 72 * tw.sb(u, 10)]
				if d == 0x7FFFFFFF:
					continue
				d += 60 if aims.values().has(g) else 0
				if d < top:
					top = d
					best = g
			if best != null:
				aims[u] = best
	for u in mine():
		var n: int = acted.get(u, 0)
		if n >= (20 if quiet() else 14 if pm in [14, 22] else 7) or tw.sb(u, 0xE) < 3 or tw.ub(u, 0) & 1:
			continue
		acted[u] = n + 1
		var g: Variant = aims.get(u, null)
		var there: bool = g != null and Pd2World.hexdist(tw.sb(u, 9), tw.sb(u, 10), g[0].x, g[0].y) <= g[1]
		if there and g[2] != "" and tries.get([g[0], g[2]], 0) < g[3] and not done.has([turns, u]):
			tries[[g[0], g[2]]] = tries.get([g[0], g[2]], 0) + 1
			done[[turns, u]] = true
			if g[2] == "cmd":
				intent = {"menu": 11, "try": [g[0], g[2]]}
			else:
				var ps := range(12).filter(func(p): return tw.pocket_ammo(u, p) == 0xC)
				if ps.is_empty():
					continue
				intent = {"menu": 7, "charge": 10 + int(ps[0])}
				status_rows = load("res://ui/status_view.gd").rows(b, u)
			count(g[2])
			note("unit %d: %s at %s" % [u, g[2], tw.pos(u)])
		else:
			var s := [] if quiet() else shot(u) if there or g == null or n > (3 if pm == 22 else 0) or not pm in [15, 16, 22] else []
			var dry := -1 if quiet() or not s.is_empty() else dry_slot(u)
			if not s.is_empty():
				intent = {"menu": s[0], "slot": s[1], "hex": tw.pos(s[2])}
				count("fire")
			elif dry >= 0 and not reloads.has([turns, u, dry]):
				reloads[[turns, u, dry]] = true
				intent = {"menu": 7, "charge": dry, "reload": 2}
				status_rows = load("res://ui/status_view.gd").rows(b, u)
				count("reload")
			elif not there and n < (16 if quiet() else 5 if pm == 22 else 4) and not (g == null and quiet()):
				intent = {"menu": 0, "unit": u}
				if g != null:
					intent["goal"] = g[0]
			else:
				continue
		tell("unit %d: %s" % [u, intent])
		b._adv_send(9, tw.sb(u, 9), tw.sb(u, 10))
		return true
	return false


var aims := {}                   # unit -> its goal this turn
var done := {}                   # [turn, unit]: the goal's act once a turn


var reloads := {}                # [turn, unit, slot]: asked for


func dry_slot(u: int) -> int:
	## an empty weapon with a magazine for it in a pocket, or -1
	if Ai.manipulator_state(tw, u) == 2:
		return -1
	for s in 4:
		if tw.launcher_id(u, s) != -1 and tw.slot_count(u, s) == 0 and not Ai.reload_pockets(tw, u, s).is_empty():
			return s
	return -1


func shot(u: int) -> Array:
	## [menu entry, slot, target] of the likeliest shot at a spotted enemy, or []
	var best := []
	var top := -1000
	for e in [3, 5]:
		var mode: int = 0 if e == 3 else 6
		for s in Action.weapon_choices(tw, u, mode, 0):
			if int(s) >= 4 or Move.launcher_ap(tw, tw.launcher_id(u, s)) > tw.sb(u, 0xE):
				continue
			var mm: Move.MoveMap = Action.fire_target_map(tw, u, s, mode, true)
			if mm == null:
				continue
			for o in foes():
				if pm == 25 and o >= 48 and o < 52 or not tw.ub(o, 0) & 0x10 or (tw.unit_class(o) >= 2) != (mode == 6):
					continue
				var h := tw.pos(o)
				if h.x < mm.x0 or h.y < mm.y0 or h.x >= mm.x0 + mm.w or h.y >= mm.y0 + mm.h or mm.cell(h.x, h.y) & 0xFF == 0xFF:
					continue
				var v := mini(100, Ai.ai_hit_estimate(tw, u, o, s, mode, -1))
				tw.fault = ""
				if v <= (25 if pm == 14 and turns < 30 else 9):
					continue
				if pm == 14:                       # (the missiles first)
					v += tw.ammo(tw.ammo_id(u, s), 2) / 2
				v += boost(o)
				if v > top:
					top = v
					best = [e, int(s), o]
	return best


func move_hex() -> Variant:
	var u: int = intent.get("unit", -1)
	if u < 0 or not AdvScripts.in_play(tw, u):
		return null
	intent.erase("unit")
	var goal := Vector2i(-1, -1)
	var near := 999
	var p := tw.pos(u)
	for o in foes():
		var d := Pd2World.hexdist(p.x, p.y, tw.sb(o, 9), tw.sb(o, 10))
		if d < near:
			near = d
			goal = tw.pos(o)
	seen.get_or_add(u, {})[p] = true
	if plays and (goal.x >= 0 or intent.has("goal")):
		var f := way(intent.get("goal", goal), Ai.cat_of(tw, u))
		var stop := 0 if intent.has("goal") else 4
		intent.erase("goal")
		var here := f[p.x + 72 * p.y]
		var way_best: Variant = null
		var least := 0x7FFFFFFF
		for h in b.adv_marks:
			var d := f[h.x + 72 * h.y]
			if d == 0x7FFFFFFF:
				continue
			if quiet() and pm == 33 and (dist(p, h) > 4 or not Ai.spiral(p.x, p.y, 4).all(func(q): return dist(p, q) + dist(q, h) != dist(p, h) or not watched().has(q))):
				continue
			var edge := quiet() and pm == 33 and Ai.spiral(h.x, h.y, 3).any(func(q): return watched().has(q))
			d = absi(d - stop) * 8 + (64 if edge else 0) + (24 if seen[u].has(Vector2i(h.x, h.y)) else 0) + rng.randi() % 4
			if d < least:
				least = d
				way_best = h
		if way_best != null and (here == 0x7FFFFFFF or least < absi(here - stop) * 8 + 24):
			return way_best
	if quiet():
		return null
	var best: Variant = null
	var top := 1 << 30
	for h in b.adv_marks:
		var d: int = Pd2World.hexdist(h.x, h.y, goal.x, goal.y) if goal.x >= 0 else rng.randi() % 50
		d = (absi(d - 5) + (6 if seen[u].has(h) else 0)) * 4 + rng.randi() % 4
		if d < top:
			top = d
			best = h
	return best


func check() -> void:
	## the world's own consistency at the player's turn
	for u in tw.n_units:                          # (a passenger to jump holds its landing hex)
		if not tw.ub(u, 0) & 9 and tw.on_map(tw.sb(u, 9), tw.sb(u, 10)) and tw.sb(u, 0x36) == 0:
			landing[tw.pos(u)] = true
	for u in tw.n_units:
		if not AdvScripts.in_play(tw, u):
			continue
		var g := tw.sb(u, 9) + 72 * tw.sb(u, 10)
		if tw.O[g] != u + 1 and tw.ub(u, 0x34) == 0xFF and AdvScripts.unit_class(tw, u) < 2:
			var o := tw.O[g] - 1
			if o < 0 and landing.has(tw.pos(u)) and not tw.fix_bugs:  # a passenger lost as it lands empties it (the original's: RULES 5.17; fix B9)
				print("  turn %d: unit %d at %s, its hex emptied by a passenger lost" % [turns, u, tw.pos(u)])
				continue
			if o < 0 or tw.pos(o) != tw.pos(u):
				bad.append("turn %d: unit %d at %s, the map says %d there" % [turns, u, tw.pos(u), o])
		if tw.ub(u, 0xD) > 100:
			bad.append("turn %d: unit %d condition %d" % [turns, u, tw.ub(u, 0xD)])
	if tw.fault != "":
		bad.append("turn %d: fault %s" % [turns, tw.fault])
		tw.fault = ""

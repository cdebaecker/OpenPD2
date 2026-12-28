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
	var bw: Pd2World = gd.adv_brief3_world(part, mission)
	if bw == null:
		print("adv autoplay: no import, or no mission %d-%d" % [part, mission])
		quit(1)
		return
	var opens := OS.get_environment("AUTOPLAY_OPEN") != "" and (part == 1 and mission in [1, 3] or part == 2 and mission in [1, 2, 3, 7])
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
	await play(max_turns)
	var end: int = b.adv_battle_end
	print("adv autoplay %d-%d: fix %s, rules '%s' (adv %s): end 0x%X after %d turns, orders %s" % [part, mission,
			tw.fix_bugs if tw else null, tw.rules if tw else null, tw.adv if tw else null, end & 0xFFFF, turns, stats])
	if tw != null and tw.fix_bugs != st.fix_bugs or tw != null and tw.rules != st.rules:
		bad.append("the options are not the battle's")
	if tw != null and turns > 1:
		await resume(part, sf, st)
	for t in bad.slice(0, 12):
		print("BAD ", t)
	print("adv autoplay: %s" % ("ok" if bad.is_empty() else "FAILED (%d)" % bad.size()))
	quit(0 if bad.is_empty() else 1)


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
		hold(not b.adv_waiting and mine(b.shown_w()).is_empty())    # (the screen's copy: the thread changes tw)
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


func pick(g) -> int:
	## the row a window is answered with
	var role: String = g.role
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
	if role == "command":
		var c: int = intent.get("menu", -2)
		intent.erase("menu")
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
		if intent.has("row"):
			var r: int = intent.row
			intent.erase("row")
			return r if r < g.items.size() else -2
		return -2
	if role in ["box", "prompt"] or role == "" and g.items.size() <= 2:
		return 0
	if g.items.size() > 0 and intent.get("rows", 0) < 6:
		intent["rows"] = intent.get("rows", 0) + 1
		return rng.randi() % g.items.size()
	return -2


func mine(c: Pd2World = tw) -> Array:
	return range(c.n_units).filter(func(u): return c.sb(u, 0x36) == 0 and AdvScripts.in_play(c, u))


func foes() -> Array:
	return range(tw.n_units).filter(func(u): return tw.sb(u, 0x36) >= 3 and AdvScripts.in_play(tw, u))


func order(max_turns: int) -> void:
	intent = {}
	if fresh:
		fresh = false
		turns += 1
		acted = {}
		check()
		note("turn %d (%d): squad %s, %d computer units" % [turns, tw.mission_turn,
				mine().map(func(u): return "%d(%d,%d) %d%% %dAP" % [u, tw.sb(u, 9), tw.sb(u, 10), tw.ub(u, 0xD), tw.sb(u, 0xE)]), foes().size()])
	if mine().is_empty():
		note("the squad is lost: the turn given back by the held button, the battle left")
	if turns > max_turns or mine().is_empty():
		b.adv_abort = true                      # (the scene's own way out: 0xC0)
		b._adv_send(0x15)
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


func shot(u: int) -> Array:
	## [menu entry, slot, target] of the likeliest shot at a spotted enemy, or []
	var best := []
	var top := 9
	for e in [3, 5]:
		var mode: int = 0 if e == 3 else 6
		for s in Action.weapon_choices(tw, u, mode, 0):
			if int(s) >= 4 or Move.launcher_ap(tw, tw.launcher_id(u, s)) > tw.sb(u, 0xE):
				continue
			var mm: Move.MoveMap = Action.fire_target_map(tw, u, s, mode, true)
			if mm == null:
				continue
			for o in foes():
				if not tw.ub(o, 0) & 0x10 or (tw.unit_class(o) >= 2) != (mode == 6):
					continue
				var h := tw.pos(o)
				if h.x < mm.x0 or h.y < mm.y0 or h.x >= mm.x0 + mm.w or h.y >= mm.y0 + mm.h or mm.cell(h.x, h.y) & 0xFF == 0xFF:
					continue
				var v := mini(100, Ai.ai_hit_estimate(tw, u, o, s, mode, -1))
				tw.fault = ""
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
	for u in tw.n_units:
		if not AdvScripts.in_play(tw, u):
			continue
		var g := tw.sb(u, 9) + 72 * tw.sb(u, 10)
		if tw.O[g] != u + 1 and tw.ub(u, 0x34) == 0xFF and AdvScripts.unit_class(tw, u) < 2:
			var o := tw.O[g] - 1
			if o < 0 or tw.pos(o) != tw.pos(u):
				bad.append("turn %d: unit %d at %s, the map says %d there" % [turns, u, tw.pos(u), o])
		if tw.ub(u, 0xD) > 100:
			bad.append("turn %d: unit %d condition %d" % [turns, u, tw.ub(u, 0xD)])
	if tw.fault != "":
		bad.append("turn %d: fault %s" % [turns, tw.fault])
		tw.fault = ""

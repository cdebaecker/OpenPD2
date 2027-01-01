extends SceneTree
## Autoplay: a whole campaign played through the game's own screens by mouse events only
## (motion, press, release, pushed into the root viewport at the screen's points). The
## driver reads the live windows to decide where to click: the waiting windows are
## clicked on, the lists answered by their role (a logged default otherwise), the title's,
## the plan's, the sortie's and the panel's regions clicked at their centres, and in the
## battle each doll takes its best shot (hit chance x mean damage against the target's
## condition left: damaged targets first), else moves to the best hex of its move map (a
## shot from there, few spotted enemies in reach, cover, the squad close) or, hurt, pulls
## back and conceals; with no enemy in sight it heads for the nearest one; then the turn
## is ended (終了). It starts a new PD2 campaign, plays on
## through the hand-over into DASH, and stops at the title again (the ending or a game over).
##
## Harness shortcuts (logged, not input): the view is scrolled onto a hex before clicking
## it (scroll_to_hex, as the minimap would); a mission still running after MAX_TURNS, or
## once a doll is lost, gets the cleared end code 0x80 (as tests/campaign_run.gd sets it:
## "FORCED WIN" in the log); a refused sortie is formed by the battle's planner, whose
## machines and pockets are set directly at their place in its steps.
##
## Output: user://autoplay/log.txt (AUTOPLAY_OUT another folder; also stdout) and a screenshot per new screen.
##   godot --path engine/godot -s tests/autoplay.gd [-- max_turns [max_missions [campaign:chunk]]]
## Environment: AUTOPLAY_FORCE_ONLY (missions given the forced win, e.g. "pd2,dash 11");
## AUTOPLAY_FLIGHT_IDLE (frames before the flight window is clicked, 300);
## AUTOPLAY_KEEP_LOSSES=1 (a lost doll does not end the mission: its script may fail it,
## and the campaign goes on with the failure: PD2 to its next step, DASH as its table says);
## AUTOPLAY_PLAN "g:type:time:site;..." (the plan's groups set directly when the plan
## screen shows: harness, logged; PLAN_DEFAULT otherwise); AUTOPLAY_D15_GATES "1,0" (DASH
## 15's gates opened before the call); AUTOPLAY_FAST=1 (the system menu's アニメ off: no shot
## animations); AUTOPLAY_SEED=n (the RNG's seed at each battle's start).
## It also runs without a screen (--headless --fixed-fps 60: no screenshots, much faster).

var OUT := OS.get_environment("AUTOPLAY_OUT") if OS.get_environment("AUTOPLAY_OUT") != "" else "user://autoplay"
var MAX_TURNS := 12
# AUTOPLAY_FORCE=1: the old harness (a mission past MAX_TURNS or with a doll lost given the
# cleared end code); otherwise the objectives are played and the mission withdrawn
var FORCE := OS.get_environment("AUTOPLAY_FORCE") != ""
# AUTOPLAY_FORCE_ONLY="dash 11,pd2 3": the old harness for those missions only (campaign and
# script number, as the log's "turn n (dash 11)", or a whole campaign: "pd2"); the others
# played
var FORCE_ONLY := OS.get_environment("AUTOPLAY_FORCE_ONLY").split(",", false)
var MAX_MISSIONS := 40
# AUTOPLAY_TOUGH=1: the player's side takes no damage from shots, items or melee
# (Pd2World.tough, tests only, never a game rule), so the driver reaches each mission's
# objectives and its scripts' end codes; winning fairly is a separate question
# (notes/playtest.md, "The tough squad")
var TOUGH := OS.get_environment("AUTOPLAY_TOUGH") != ""
# AUTOPLAY_HURT=n (with AUTOPLAY_TOUGH): n% of the hits on the player's side count after all
# (their number from AUTOPLAY_SEED): losses and wounds, yet a campaign that goes on
var HURT := int(OS.get_environment("AUTOPLAY_HURT"))
# AUTOPLAY_TRIES=n, AUTOPLAY_BEAM=k: each turn played in n ways from its save, the k best
# outcomes gone on from (see "playing with saves")
# AUTOPLAY_ROUTE: "scenario:<mission>" (the title's scenario select, that mission), "rescue"
# (a campaign played until a DASH sortie has a badly hurt ground crew: saved from the sortie,
# the operation aborted, then the title's rescue mission on that save) or ""
var ROUTE := OS.get_environment("AUTOPLAY_ROUTE")
var route_stage := 0
var PLAN := OS.get_environment("AUTOPLAY_PLAN")
var plan_set := 0
# the driver's own plans (tests/plan_probe.gd lists a mission's choices; notes/playtest.md
# has the trials): DASH 15 drops at site 4 (50, 44), beside gate A (52, 40), not site 0
# (19, 64), 10+ turns from either gate
const PLAN_DEFAULT := {"dash 15": "0:::4"}
# (DASH 15: the gates opened before the call, by M15_GATE key: 1 B, 0 A; an experiment's
# AUTOPLAY_D15_GATES "0" calls after A alone)
var D15_GATES: Array = Array(OS.get_environment("AUTOPLAY_D15_GATES").split(",", false)).map(func(x): return int(x)) if OS.get_environment("AUTOPLAY_D15_GATES") != "" else [1, 0]
var FLIGHT_IDLE := int(OS.get_environment("AUTOPLAY_FLIGHT_IDLE")) if OS.get_environment("AUTOPLAY_FLIGHT_IDLE") != "" else 300

var log_f: FileAccess
var boot
var started := false             # a campaign was started (the title again: the end)
var shots := 0
var last_screen := ""
var turns := 0                   # the player phases of the current mission
var missions := 0
var mission_key := ""
var mission_battle := 0          # the battle node of the current mission (a new one each mission)
var forced := 0
var idle_frames := 0
var idle_ms := 0                 # (since the last action: --fixed-fps runs the frames faster than time)
var choices_battle := 0
var stuck_tries := 0
var battle_log_ms := 0           # (the battle's last log line: a long enemy phase is not a stall)
var refusals := 0
var done := false
var results: Array = []          # [mission, turns, how it ended]
var rng := RandomNumberGenerator.new()
var last_note := ""
var drop_who_last := ""         # (the drop's passenger rows last answered: the same again, no room)
var drop_back := false          # (then the drop menu is backed out of too: the transport flies on)
var drop_backs := 0             # (DASH 16: each back-out moves the aim 4 hexes to the map's centre)
var drop_pick := Vector2i(-1, -1) # the last hex picked for a drop
var drop_bad := []                # hexes a drop was backed out of (no room): not picked again
var sortie_notes: Array = []
var forced_sorties := 0
var same_id := 0
var same_clicks := 0
var chose_id := 0
var chose_same := 0
var weapon_last := ""
var weapon_same := 0
var chose_seen := {}             # a window's rows -> times answered this phase
var react_tries := {}             # a reaction menu's labels -> the dolls tried on it
var harness_arms := 0
var enemy_goal := false
var adv_goal := {}                  # unit -> its "near" task's hex: its combat moves head there
var forced_now := false
var dolls_at_start := 0


func note_click(gw) -> void:
	## a waiting window: its text logged (once), then clicked
	var id: int = gw.get_instance_id()
	same_clicks = same_clicks + 1 if id == same_id else 0
	same_id = id
	if same_clicks == 30:
		say("STUCK: a waiting window takes no click (%s): %s" % [wtext(gw), describe()])
		await shot("stuck_note")
	if same_clicks > 60:
		say("ABORT: stuck on a waiting window")
		done = true
		return
	var t := wtext(gw)
	if t != last_note:
		last_note = t
		say("  note: %s" % t)
		if find_one("sortie_view.gd") != null:
			sortie_notes.append(t)
	await click_centre(gw)


func wtext(gw) -> String:
	## a window's printed text (its cells), rows joined by " / "
	var rows := {}
	for c in gw._cells:
		var y: int = int(c[1])
		rows[y] = str(rows.get(y, "")) + str(c[2])
	var ks := rows.keys()
	ks.sort()
	return " / ".join(ks.map(func(k): return str(rows[k]).strip_edges()))


# --- logging -----------------------------------------------------------------------

func say(t: String) -> void:
	var line := "[%7.1f] %s" % [Time.get_ticks_msec() / 1000.0, t]
	print(line)
	if log_f:
		log_f.store_line(line)
		log_f.flush()


func shot(tag: String) -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		return                                  # (no picture without a screen)
	var img := root.get_texture().get_image()
	shots += 1
	var p := "%s/%04d_%s.png" % [OUT, shots, tag]
	img.save_png(p)
	say("shot %s" % p.get_file())


# --- input -------------------------------------------------------------------------

func frames(n: int) -> void:
	for i in n:
		await process_frame


func _ev_button(p: Vector2, button: int, pressed: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = p
	e.global_position = p
	e.button_mask = (1 << (button - 1)) if pressed else 0
	return e


func click(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	## a motion to p, a press, a release (the viewport's own coordinates)
	var mv := InputEventMouseMotion.new()
	mv.position = p
	mv.global_position = p
	root.push_input(mv, true)
	await frames(2)
	root.push_input(_ev_button(p, button, true), true)
	await frames(2)
	root.push_input(_ev_button(p, button, false), true)
	await frames(3)


func vp_point(ci: CanvasItem, local: Vector2) -> Vector2:
	return ci.get_global_transform_with_canvas() * local


func click_region(ci: CanvasItem, r: Array, button := MOUSE_BUTTON_LEFT) -> void:
	var c := Vector2((float(r[0]) + float(r[2])) / 2.0, (float(r[1]) + float(r[3])) / 2.0)
	await click(vp_point(ci, c), button)


func click_centre(c: Control, button := MOUSE_BUTTON_LEFT) -> void:
	await click(vp_point(c, c.size / 2.0), button)


# --- the scene ---------------------------------------------------------------------

func _script_is(n: Node, file: String) -> bool:
	var s = n.get_script()
	return s != null and str(s.resource_path).ends_with(file)


func find_all(file: String) -> Array:
	var out := []
	_find(root, file, out)
	return out


func _find(n: Node, file: String, out: Array) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if _script_is(n, file):
		out.append(n)
	for c in n.get_children():
		_find(c, file, out)


func find_one(file: String):
	var a := find_all(file)
	return a[-1] if not a.is_empty() else null


const VIEWS := ["info_panel.gd", "sortie_view.gd", "equip_view.gd"]


func windows() -> Array:
	## the game's windows on screen (GameWindow and its kind), the views excepted, in tree order
	var out := []
	_win(root, out)
	return out


func _win(n: Node, out: Array) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is Control and n.get("_all_regions") != null and n.is_inside_tree():
		var view := false
		for v in VIEWS:
			view = view or _script_is(n, v)
		if not view:
			out.append(n)
	for c in n.get_children():
		_win(c, out)


func battle():
	for n in root.get_children():
		if _script_is(n, "battle.gd"):
			return n
	return null


func labels(gw) -> Array:
	var out := []
	for t in gw.items:
		out.append(str(t).strip_edges())
	return out


# --- choosing ----------------------------------------------------------------------

var want := {}                   # role -> the index the battle's intent wants next


var cancel_next := false         # a picker backed out: its question's next asking answered no

func choose(gw) -> void:
	var role: String = gw.role
	if role == "" and gw.has_meta("place"):
		role = str(gw.get_meta("place"))          # (the drop's lists: drop_menu / drop_who)
	var its := labels(gw)
	var id: int = gw.get_instance_id()
	chose_same = chose_same + 1 if id == chose_id else 0
	chose_id = id
	# (a window of the same rows answered again and again, through others between: a loop,
	# e.g. the status list and its slot menu; a right click backs out)
	var lk := role + str(its)
	if its.size() >= 3 and not role in ["reaction", "fuse", "title_list"]:
		chose_seen[lk] = chose_seen.get(lk, 0) + 1
		if chose_seen[lk] >= 4:
			chose_seen.erase(lk)
			say("  [%s] the same rows answered 4 times: right click" % role)
			await click_centre(gw, MOUSE_BUTTON_RIGHT)
			return
	if chose_same >= 3:
		say("  [%s] answered %d times without effect: right click" % [role, chose_same])
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		if chose_same >= 8:
			say("STUCK: [%s] takes no answer: %s" % [role, describe()])
			await shot("stuck_list")
			done = true
		return
	var n: int = its.size() if not its.is_empty() else gw.regions.size()
	if role != "drop_who" and role != "drop_menu" and role != "":
		drop_who_last = ""
	var pick := 0
	var why := "default"
	if want.has(role):
		pick = want[role]
		want.erase(role)
		why = "intent"
	elif gw.has_meta("refused"):
		# (a picker of the game's (battle._open_table): its first row the game takes; none,
		# a right click (cancel), as the strike executor's 0x203 picker with only
		# air-to-air slots against a ground group)
		var ref: Array = gw.get_meta("refused")
		pick = ref.find(false)
		if pick < 0:
			say("  [%s] every row refused: right click" % role)
			await click_centre(gw, MOUSE_BUTTON_RIGHT)
			cancel_next = true
			return
		why = "the first row taken"
	elif cancel_next and its.size() == 2:
		# (the question again after a picker backed out (the strike executor's 0x204): no)
		cancel_next = false
		pick = 1
		why = "after a refused picker: no"
	elif its.size() == 4 and battle() != null and int(battle().script_no) == 19 and battle().dialog_msg == 0xC9:
		# (DASH 19's survey: 中断する / 軽く 5 AP / 普通に 10 AP / 詳しく 15 AP; the first is no survey)
		pick = 3
		why = "DASH 19: survey thoroughly"
	elif its.size() == 2 and role == "order" and battle() != null and int(battle().script_no) == 2 and m02_doll_on_blast(battle()):
		# (PD2 2: the turn's question 0xA8 (爆破 / 待機) blows a charged bridge and destroys
		# what stands on its blast hexes: wait while a doll of ours is there)
		pick = 1
		why = "PD2 2: a doll is on the bridge"
	elif its.size() == 2 and battle() != null and int(battle().script_no) == 2 and battle().dialog_msg in [0xAC, 0xAD] 			and battle().w.ds8(0x50AD78) & 0xC0 != 0xC0 and own_units(battle()).any(func(u): return battle().w.unit_class(u) <= 1):
		# (PD2 2: a rescue group asks to take off (実行 / 中止); gone with nobody left to wait
		# for, the mission ends: 中止 while a bridge stands and a ground doll lives)
		pick = 1
		why = "PD2 2: the rescue waits for the bridges"
	elif its.size() == 2 and battle() != null and int(battle().script_no) in [7, 22] and battle().dialog_msg in [0xB2, 0xB3] 			and battle().waiting_on == "_open_order" and not (battle().w.ds8(0x50AD6F) & 1 if int(battle().script_no) == 7 else aboard(battle())) 			and own_units(battle()).any(func(u): return battle().w.unit_class(u) <= 1):
		# (PD2 7 / DASH 22: a rescue group asks to take off; gone, it ends the mission: no
		# while nobody is aboard (PD2 7: the finder, DS:0x50AD6F bit 0) and a ground doll lives)
		pick = 1
		why = "the rescue waits for a doll aboard"
	elif its.size() == 2 and battle() != null and int(battle().script_no) in [16, 17] 			and battle().dialog_msg in [0xB2, 0xB3] and battle().waiting_on == "_open_order" 			and not ((battle().w.ds8(0x50AD6E) & 1 and battle().w.ds8(0x50AD70) & 1) if int(battle().script_no) == 16 else [0x50AD50, 0x50AD52, 0x50AD54].all(func(a): return battle().w.ds8(a) & 1)) 			and own_units(battle()).any(func(u): return battle().w.unit_class(u) <= 1):
		# (DASH 16: a rescue group asks to take off (0xB2 / 0xB3); gone, the mission ends
		# (m16_turn: no group waiting) with 0x82 while a building's survey is undone: no,
		# while a ground doll lives (a waiting group with nobody left never ends it))
		pick = 1
		why = "DASH 16: the rescue group waits for the surveys"
	elif role == "reaction" and its.size() > 2:
		# (a doll answers the sighting: reaction fire; the menu back again (no weapon in
		# range: the picker's right click), the next doll, then ignore)
		var k := str(its)
		var n_try: int = react_tries.get(k, 0)
		react_tries[k] = n_try + 1
		pick = 2 + n_try if 2 + n_try < its.size() else 0
		why = "react" if pick else "react: none can"
		weapon_last = ""                # (a new reaction: its picker starts afresh)
	elif role == "title_list" and ROUTE == "rescue" and route_stage in [1, 2] and not "MIDI" in its:
		pick = 2 if route_stage == 1 else 0           # START's list: the rescue mission; then the save
		why = "route: the rescue mission" if route_stage == 1 else "route: the saved campaign"
		route_stage += 1
	elif role == "drop_who" and str(its) == drop_who_last:
		# (the same passengers again after a pick: none dropped, the game's "no terrain to
		# drop on" (0x1F0); picking again loops for ever: back out, and out of the drop
		# menu, so the transport flies on)
		drop_who_last = ""
		drop_back = true
		drop_backs += 1
		if drop_pick.x >= 0:
			drop_bad.append(drop_pick)
		say("  [drop_who] no room to drop: back out, the transport flies on")
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		return
	elif role == "drop_menu" and drop_back:
		drop_back = false
		say("  [drop_menu] backed out: the transport flies on")
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		return
	elif role == "title_list" and ROUTE.begins_with("scenario:") and route_stage >= 2 and not "MIDI" in its 			and not "Start the campaign" in its and its.size() > 4:
		# (the scenario list still shown while it closes after the pick: a second click
		# chose another mission (cw161 played PD2 3))
		await frames(10)
		return
	elif role == "title_list" and ROUTE.begins_with("scenario:") and route_stage < 2 and not "MIDI" in its:
		if route_stage == 0:
			pick = 1                                  # START's list: the scenario select
			why = "route: the scenario select"
		else:
			# the scenario list (0x46D780 "2": the steps' missions whose flag is set)
			var m := int(ROUTE.get_slice(":", 1))
			var lst := []
			var tw = load("res://ui/save_files.gd").title_world()
			var title_gd = load("res://core/title.gd")
			var steps: int = load("res://core/debrief.gd").PD2_STEPS
			for step in range(1, 0x17):
				var mm: int = tw.mem8(steps + step)
				if tw.mem8(title_gd.SCENARIO_OK + mm):
					lst.append(mm)
			pick = lst.find(m)
			why = "route: mission %d in %s" % [m, str(lst)]
		route_stage += 1
	elif role == "weapon" and gw.has_meta("choices"):
		# the weapon picker (a reaction's, a command's): the first answer it takes, else cancel
		var ok: Array = gw.get_meta("choices")
		pick = int(ok[0]) if not ok.is_empty() else -1
		why = "allowed %s" % str(ok)
		# (the picker back with the same choices: the weapon reached nothing ("no enemy
		# seen in range"); a third time it is backed out of)
		weapon_same = weapon_same + 1 if str(ok) == weapon_last else 0
		weapon_last = str(ok)
		if weapon_same >= 2:
			weapon_same = 0
			weapon_last = ""
			pick = -1
			why = "the same choices again: none reaches"
	elif role == "command" or role == "units" or role == "arms" or role == "all":
		# (a menu the driver did not ask for: closed)
		say("  %s menu not asked for: right click" % role)
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		return
	elif role == "debrief_list":
		# the debrief's results: a right click goes on (a row shows its details)
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		return
	elif role == "pick":
		# the new campaign's / the hand-over's pilots: the rest chosen automatically
		say("  pick list: right click (the rest chosen automatically)")
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		return
	else:
		for i in its.size():
			if its[i].findn("MIDI") != -1:
				pick = i
				why = "MIDI"
	if pick < 0:
		say("  %s: right click (%s)" % [role, why])
		await click_centre(gw, MOUSE_BUTTON_RIGHT)
		return
	if role == "drop_who":
		drop_who_last = str(its)
	say("  choose [%s] %d of %s (%s)" % [role, pick, str(its.slice(0, 12)), why])
	await click_item(gw, pick)
	await settle(gw)


func settle(gw) -> void:
	## until the answered window has blinked and gone (or 40 frames)
	for i in 40:
		if not is_instance_valid(gw) or not gw.is_visible_in_tree() or not gw.is_inside_tree():
			return
		if not gw._acting and i > 4:
			return
		await process_frame


func click_item(gw, i: int) -> void:
	## item i (or region i of a window without items), scrolled into view by the arrows
	var nreg: int = gw.regions.size()
	if gw.items.is_empty():
		await click_region(gw, gw._all_regions[i])
		return
	var shown := mini(gw.items.size(), 10)
	var guard := 0
	while (i < gw.scroll or i >= gw.scroll + shown) and guard < 60:
		guard += 1
		var arrow: int = nreg + shown + (0 if i < gw.scroll else 2)
		await click_region(gw, gw._all_regions[arrow])
		await frames(8)
		if not is_instance_valid(gw):
			return
	await click_region(gw, gw._all_regions[nreg + i - gw.scroll])


# --- the screens -------------------------------------------------------------------

func screen(tag: String) -> void:
	if tag != last_screen:
		last_screen = tag
		say("screen: %s" % tag)
		await shot(tag)


var air_shots := 0
var ended_battle := 0            # the battle whose end was logged


func step() -> bool:
	## one action if something asks for one; false when nothing did
	var b0 = battle()
	if b0 != null and not b0.end_code_hook.is_valid():
		b0.end_code_hook = forced_end.bind(b0)
	if s_end and b0 != null and b0.debrief_done:
		await frames(10)
		await s_ended()
		return true
	if TOUGH and b0 != null and b0.w != null and not b0.w.tough:
		b0.w.tough = true
		b0.w.tough_hits = HURT
		say("  TOUGH: %s (Pd2World.tough, tests only)" % ("%d%% of the hits on the player's side count" % HURT if HURT else "the player's side takes no damage"))
	if b0 != null and b0.w != null and b0.get_instance_id() != choices_battle and int(b0.script_no) > 0:
		choices_battle = b0.get_instance_id()
		if OS.get_environment("AUTOPLAY_FAST") != "":
			b0.options = b0.options | 0x10
		say("  options: fix bugs %s, rules '%s' (Advanced's %s)" % [b0.w.fix_bugs, b0.w.rules, b0.w.adv])
	if b0 != null and b0.mission_over and b0.get_instance_id() != ended_battle:
		ended_battle = b0.get_instance_id()
		say("battle over: end code 0x%X, debrief result %d, mode word %d" % [b0.end_code, b0.debrief_result,
			load("res://core/debrief.gd").campaign_mode(b0.w) if b0.w != null else -1])
	if b0 != null and b0._fade_blocker != null and is_instance_valid(b0._fade_blocker) and b0._fade_blocker.visible:
		return false                                   # (a fade: no input reaches anything)
	if await skip_melee():
		return true
	var rvp = radar_view()
	if rvp != null and str(rvp.pick) != "":
		# the flight window asks for orders (ask_radar): the area map's close button (region
		# 20: no orders), a cell pick cancelled (right click)
		say("  flight window: a %s pick answered (%s)" % [rvp.pick, "close" if rvp.pick == "region" else "right click"])
		if rvp.pick == "region":
			await click_region(rvp, [0x24A, 0x181, 0x277, 0x18D, 2])
		else:
			await click_centre(rvp, MOUSE_BUTTON_RIGHT)
		await frames(10)
		return true
	var ws := windows()
	for i in range(ws.size() - 1, -1, -1):
		var gw = ws[i]
		if gw._waiting:
			await note_click(gw)
			await frames(4)
			return true
	for i in range(ws.size() - 1, -1, -1):
		var gw = ws[i]
		if not gw._all_regions.is_empty() and gw.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			await choose(gw)
			await frames(10)
			return true
	var bh = battle()
	if bh != null and bh.w != null and not bh.hex_pick.is_empty():
		# a question on the map (the drop zone, a target, a site): the allowed hex nearest the
		# map's centre
		var best := Vector2i(35, 35)
		# (every drop: a hex 8 or more from every enemy seen, the nearest to the goal (DASH 11:
		# bridge A, west of the pursuit; a mission with objectives: its first task's hex);
		# else the farthest from them. The map's centre alone dropped PD2 2's two dolls on
		# its enemies: "Attacking the enemy at the drop point", both lost in turn 1)
		var hold := true
		var goal := Vector2i(0x1B, 0x24) if int(bh.script_no) == 11 else Vector2i(35, 35)
		if int(bh.script_no) != 11:
			var op: Dictionary = obj_plan(bh)
			for t in op.get("tasks", []):
				if t.size() > 1 and t[1] is Vector2i:
					goal = t[1]
					break
		if int(bh.script_no) == 16:
			# (DASH 16: the flight and the drop at the north-west building (0xE, 7), its
			# survey first, then the south one; from the map's centre the doll sent ahead
			# was lost short of either, and the two surveys done came from drops there;
			# each drop with no room moves the aim 4 hexes toward the centre)
			goal = Vector2i(0xE, 7) if not bh.w.ds8(0x50AD6E) & 1 else Vector2i(0x1C, 0x24)
			var to_c := Vector2(Vector2i(35, 35) - goal)
			if drop_backs > 0 and to_c.length() > 0:
				goal += Vector2i((to_c.normalized() * minf(4.0 * drop_backs, to_c.length())).round())
		if not (bh.hex_pick.size() == 1 and str(bh.hex_pick[0]) == "any"):
			var bd := 1 << 30
			# (a hex with a ground way to the goal: PD2 9's test shafts lie on a ledge the
			# squad could not reach from its drop, 40 turns pacing above it)
			var walker := -1
			for k in 40:
				if bh.w.sb(k, 0x36) < 3 and bh.w.ub(k, 0xD) != 0 and bh.w.ub(k, 0xC) != 0xFF and bh.w.unit_class(k) == 0:
					walker = k
					break
			var field: PackedInt32Array = path_field(bh, walker, goal) if walker != -1 and goal != Vector2i(35, 35) else PackedInt32Array()
			for h in bh.hex_pick:
				if h is Vector2i:
					# (not near a hex already refused: PD2 6 and DASH 17 picked (30, 24) again
					# and again for an hour, "No terrain to drop on")
					if drop_bad.any(func(q): return bh.w.hexdist(h.x, h.y, q.x, q.y) <= 2):
						continue
					var d: int = bh.w.hexdist(h.x, h.y, goal.x, goal.y)
					if not field.is_empty() and field[h.x + 72 * h.y] >= (1 << 29):
						d += 5000
					if hold:
						# (the driver reads every computer unit on the map here, seen or not: a
						# test's shortcut, so the runs reach the missions' scripts. A player knows
						# the layout from the briefing's enemy page; the seen ones alone left PD2
						# 2's drop among a hidden guard post, eight TS3C, both dolls lost in turn 1)
						var ed := 99
						for o in 254:
							if bh.w.active(o) and bh.w.sb(o, 0x36) >= 3:
								var op: Vector2i = bh.w.pos(o)
								ed = mini(ed, bh.w.hexdist(h.x, h.y, op.x, op.y))
						var clear: int = style.get("drop", 10)
						d += 0 if ed >= clear else 1000 - 10 * ed
						if style.has("drop"):
							d += rng.randi() % (1 + int(style.scatter))
					if d < bd:
						bd = d
						best = h
			if bd == 1 << 30:
				# (every hex in reach is near a refused one (PD2 6 with 8 left, clicked at the
				# map's centre for half an hour): on to the one farthest from the last refused,
				# until the transport's AP are spent and it leaves)
				var far := -1
				for h in bh.hex_pick:
					if h is Vector2i and not drop_bad.is_empty():
						var q: Vector2i = drop_bad[-1]
						if bh.w.hexdist(h.x, h.y, q.x, q.y) > far:
							far = bh.w.hexdist(h.x, h.y, q.x, q.y)
							best = h
		drop_pick = best
		say("  hex pick (%d allowed): (%d, %d)" % [bh.hex_pick.size(), best.x, best.y])
		await click(await map_point(bh, best))
		await frames(10)
		return true
	var tv = find_one("title_view.gd")
	if tv != null:
		if started and tv.menu_on and not (ROUTE == "rescue" and route_stage == 1):
			say("the title again: the campaign is over")
			done = true
			return true
		await screen("title")
		if tv.menu_on:
			started = true
			await click_region(tv, tv.regions[0])          # START
			await frames(10)
			return true
		if started:
			await frames(10)                               # (between its lists: a click would
			return true                                    # land on a row of the next one)
		await click_centre(tv)                             # (the logos, the opening)
		await frames(10)
		return true
	var dv = find_one("debrief_view.gd")
	if dv != null:
		if last_screen != "debrief":
			var bb = battle()
			if bb != null and bb.w != null:
				begin_mission(bb)
				# (the battle's end code: the debrief may have changed the world by now, as
				# PD2's last debrief starts DASH's campaign)
				var ec: int = bb.end_code
				var how := "cleared" if ec == 0x80 else ("failed" if ec == 0x82 else "end code 0x%X" % ec)
				if mission_key != "" and not results.any(func(r): return r[0] == mission_key):
					results.append([mission_key, turns, how + (" (forced)" if forced_now else "")])
				say("mission %s over: %s after %d turn(s)%s" % [mission_key, how, turns, " (forced)" if forced_now else ""])
				forced_now = false
		await screen("debrief")
		await click_centre(dv)
		await frames(10)
		return true
	var pv = find_one("plan_view.gd")
	if pv != null:
		await screen("briefing")
		var pb = battle()
		var plan: String = PLAN if PLAN != "" else (PLAN_DEFAULT.get("%s %d" % [pb.campaign, pb.script_no], "") if pb != null and pb.w != null else "")
		if plan != "" and pb != null and pb.w != null and pb.get_instance_id() != plan_set:
			# (an experiment: AUTOPLAY_PLAN "g:type:time:site;..." set on the groups directly,
			# as the orders' buttons 3, 4 and 5 would: harness, logged)
			plan_set = pb.get_instance_id()
			for part in plan.split(";", false):
				var f := part.split(":")
				var g := int(f[0])
				if f.size() > 1 and f[1] != "":
					Plan.set_type(pb.w, g, int(f[1]))
				if f.size() > 2 and f[2] != "":
					Plan.set_time(pb.w, g, int(f[2]))
				if f.size() > 3 and f[3] != "":
					Flight.setgb(pb.w, g, 0x1F, int(f[3]))
				say("  plan (set directly: harness): group %d type 0x%02X time %d site/direction %d target (%d,%d)" % [g,
					Flight.gb(pb.w, g, 0x21), Flight.gb(pb.w, g, 0x1D), Flight.gb(pb.w, g, 0x1F), Flight.gb(pb.w, g, 0x1A), Flight.gb(pb.w, g, 0x1B)])
		if pv.blink != null or pv.note != "" or pv.maps_i >= 0 or pv.orders == "open":
			await click_centre(pv)
		else:
			var r: Rect2i = pv.REGIONS[6]                  # 出撃 (done: the sortie)
			await click_region(pv, [r.position.x, r.position.y, r.end.x, r.end.y])
		await frames(10)
		return true
	var sv = find_one("sortie_view.gd")
	if sv != null:
		await screen("sortie")
		if ROUTE == "rescue" and route_stage == 0 and rescue_ready(battle()):
			await rescue_save()
			return true
		refusals += 1
		if refusals > 12:
			say("ABORT: the sortie is refused again and again")
			done = true
			return true
		if refusals > 3:
			# (the mission's own requirements: a plan type, a machine, a load the driver does
			# not work out) the start's question asked without the check
			forced_sorties += 1
			say("FORCED SORTIE (refused %d times; the last notes: %s)" % [refusals - 1, str(sortie_notes.slice(-3))])
			sortie_notes = []
			refusals = 0
			battle()._sortie_question(true)
			await frames(10)
			return true
		if refusals == 2:
			# (the first start was refused: its notes clicked away) the battle's own planner
			# (_auto_sortie_actions: ways tried on copies against the game's check) gives the
			# screen's buttons; they are clicked in
			await sortie_planned(battle())
			return true
		if refusals > 2:
			await sortie_form(battle(), sv, mini(refusals, 5))
		say("  sortie: start (try %d)" % refusals)
		await sortie_click(0x47)                           # 開始
		await frames(10)
		return true
	var ev = find_one("equip_view.gd")
	if ev != null:
		await screen("equip")
		await click_centre(ev, MOUSE_BUTTON_RIGHT)
		await frames(10)
		return true
	var b = battle()
	if b != null and b.w != null and not b.busy and not b.mission_over:
		var rv = find_one("radar_view.gd")
		if rv != null:
			await click_centre(rv)
			await frames(10)
			return true
		if b.hex_pick.is_empty() and b.react_panel == null and battle_ready(b):
			await player_phase(b)
			return true
	return false


# --- the sortie --------------------------------------------------------------------

func sortie_click(r: int) -> void:
	## (the sortie's view is made anew at each redraw: found again for each click)
	var sv = find_one("sortie_view.gd")
	if sv != null:
		await click_region(sv, sv._all_regions[r])
		# (its blink, then the screen drawn anew: the next press waits for it)
		for i in 45:
			if not is_instance_valid(sv) or not sv.is_inside_tree() or (not sv._acting and i > 20):
				break
			await process_frame


func rescue_ready(b) -> bool:
	## a DASH campaign whose save the title's rescue mission takes (0x46D780 "3"): a crew with
	## +4 up to the step it will have (step - 1), +2 below 3, +7 not 0xFF, +6 bit 0, +3 = 0
	if b == null or b.w == null or b.campaign != "dash":
		return false
	var t: int = b.w.ds16(0x50AD8E) - 1
	for c in 64:
		if b.w.cb(c, 4) <= t and b.w.cb(c, 2) < 3 and b.w.cb(c, 7) != 0xFF and b.w.cb(c, 6) & 1 and b.w.cb(c, 3) == 0:
			say("  rescue: crew %d is badly hurt (+6 %d, +7 %d): the campaign is saved for the rescue mission" % [
				c, b.w.cb(c, 6), b.w.cb(c, 7)])
			return true
	return false


func rescue_save() -> void:
	## the sortie's system list: ＳＡＶＥ into a new slot, then 作戦中止 (the title)
	want["sortie_system"] = 1
	want["sortie_slots"] = 0
	route_stage = -1                               # (saving: the sortie not played meanwhile)
	await sortie_click(0x45)
	await answer_windows(240)                      # the list, the slots, the question
	say("  rescue: saves %s" % str(DirAccess.get_files_at(OUT + "/saves")))
	route_stage = 1
	for tries in 4:                                # 作戦中止 (once the screen is drawn again)
		await until(func(): return windows().is_empty() and find_one("sortie_view.gd") != null, 300)
		await frames(20)
		want["sortie_system"] = 0
		await sortie_click(0x45)
		if await until(func(): return windows().any(func(x): return x.role == "sortie_system"), 60):
			break
		say("  rescue: the system list did not open (try %d)" % (tries + 1))
	await answer_windows(120)                      # the list, the abort's question


func answer_windows(n: int) -> void:
	## the windows only (no screen's buttons) for n frames
	for i in n:
		var ws := windows()
		var acted := false
		for j in range(ws.size() - 1, -1, -1):
			var gw = ws[j]
			if gw._waiting:
				await note_click(gw)
				acted = true
				break
			if not gw._all_regions.is_empty() and gw.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				await choose(gw)
				acted = true
				break
		await frames(4 if acted else 1)


func sortie_planned(b) -> void:
	var acts: Array = b._auto_sortie_actions()
	var way = b.auto_sortie_plan[-1] if not b.auto_sortie_plan.is_empty() else []
	say("  sortie: the planner's way %s -> %s; %d buttons (its pockets / machines set directly: harness)" % [
		str(way[0]) if way else "?", str(way[1][0]) if way else "?", acts.size()])
	harness_arms += 1
	for tried in b.auto_sortie_plan.slice(0, -1):
		say("    (way %s refused by the check: %s)" % [str(tried[0]), str(tried[1])])
	for a in acts:
		var r := -1
		match str(a[0]):
			"select":
				var g: int = int(a[1]) & ~1 if int(a[1]) < 12 else int(a[1])
				r = (g + 0x68) / 2 if g <= 10 else g + 0x2E
			"pool_up":
				r = 0x48
			"pool_down":
				r = 0x49
			"join":
				r = 0x0C + 3 * int(a[1])
				var i: int = b.sortie_pool_first + int(a[1])
				var k: int = b.w.ds[2 + i] if i < b.w.crew_pool_n else -1
				if k != int(a[2]):
					say("    DRIFT: join row %d shows crew %d, the planner's copy had crew %d" % [int(a[1]), k, int(a[2])])
			"drop":
				r = 0x18 + 3 * int(a[1])
			"start":
				r = 0x47
			"equip":
				b._auto_equip(a)
				b._sortie_draw()                       # (as on the armament screen's return)
				await frames(4)
				say("    %s (set directly: harness)" % str(a))
				continue
		if r < 0:
			say("  sortie: no button for %s" % str(a))
			continue
		await until(func(): return not windows().any(func(x): return x._waiting), 120)
		await sortie_click(r)
		await frames(8)
		var counts := []
		for g in [0, 2, 4, 6, 8, 10]:
			counts.append(Flight.gb(b.w, g, 5))
		say("    %s -> region 0x%X: sel %d, pool first %d, free %d, members %s" % [str(a), r, b.sortie_sel,
			b.sortie_pool_first, b.w.crew_pool_n, str(counts)])
	await frames(10)


func sortie_form(b, sv, target: int) -> void:
	## each formable group (+2 bit 0) given pilots from the free list's first card (region
	## 0x0C: join) until it has target members, the free list is empty or a join is refused
	var w = b.w
	for g in 11:
		if not (Flight.gb(w, g, 2) & 1):
			continue
		var r := (g + 0x68) / 2 if g <= 10 else g + 0x2E
		if g <= 10 and g % 2 == 1:
			continue
		await sortie_click(r)
		await frames(6)
		var tries := 0
		var misses := 0
		while Flight.gb(w, g, 5) < target and w.crew_pool_n > 0 and tries < target + 4:
			tries += 1
			await until(func(): return not windows().any(func(x): return x._waiting), 120)
			var before: int = Flight.gb(w, g, 5)
			await sortie_click(0x0C)
			await frames(10)
			await until(func(): return not windows().any(func(x): return x._waiting), 120)
			if Flight.gb(w, g, 5) == before:
				misses += 1
				if misses >= 2:
					break                              # (refused twice: its note)
		say("  sortie: group %d has %d member(s) (target %d, %d free)" % [g, Flight.gb(w, g, 5), target, w.crew_pool_n])


# --- the battle --------------------------------------------------------------------

func battle_ready(b) -> bool:
	## the player's phase on screen: no fade over it, an own doll on the map
	var fr = b._fade_rect
	if fr != null and is_instance_valid(fr) and fr.color.a > 0.01:
		return false
	for u in 40:
		if b.w.active(u) and not b.w.is_enemy(u):
			return true
	return false


func skip_melee() -> bool:
	## the melee window's timed waits, ended by a click on it as a player would (they count
	## the clock's time, this driver frames: --fixed-fps runs them much faster)
	var b = battle()
	if b == null or b.melee_win == null or not is_instance_valid(b.melee_win) or not b.melee_win.is_visible_in_tree() or b.melee_skip:
		return false
	await click_centre(b.melee_win)
	return true


func until(cond: Callable, max_frames := 600) -> bool:
	# (and at least a quarter of those frames' time at 60 a second: the workers' own waits
	# count the clock, and --fixed-fps runs the frames faster)
	var t0 := Time.get_ticks_msec()
	var i := 0
	while i < max_frames or Time.get_ticks_msec() - t0 < max_frames * 4:
		i += 1
		if cond.call():
			return true
		await skip_melee()
		# (a line or a note waiting for its click meanwhile)
		for gw in windows():
			if gw._waiting:
				await note_click(gw)
				break
		await process_frame
	return false


func map_point(b, h: Vector2i) -> Vector2:
	## the hex's centre on the screen, the view scrolled onto it when near the window's edge
	var p: Vector2 = (b.hex_center(h) - b.view_tl()) * b.cam.zoom
	var ms: Vector2 = b._map_size()
	var inner := Rect2(Vector2(64, 56), ms - Vector2(128, 112))
	if not inner.has_point(p):
		b.scroll_to_hex(h.x, h.y)
		await frames(3)
		p = (b.hex_center(h) - b.view_tl()) * b.cam.zoom
	return p


func command_window():
	for gw in windows():
		if gw.role == "command":
			return gw
	return null


func to_idle(b) -> void:
	for k in 8:
		if b.busy:
			await until(func(): return not b.busy, 1200)
		var cw = command_window()
		if cw != null:
			await click_centre(cw, MOUSE_BUTTON_RIGHT)
			await frames(6)
			continue
		# (a fire's picker back after "no enemy seen in range" (0x1AB): cancelled, or the
		# turn's end would answer it)
		var pk = null
		for gw in windows():
			if gw.role == "weapon":
				pk = gw
		if pk != null:
			await click_centre(pk, MOUSE_BUTTON_RIGHT)
			await frames(6)
			continue
		if b.mode != "":
			var ms: Vector2 = b._map_size()
			await click(ms / 2.0, MOUSE_BUTTON_RIGHT)
			await frames(6)
			continue
		return


func spotted_enemies(b) -> Array:
	var w = b.w
	var out := []
	for o in 254:
		if w.active(o) and w.sb(o, 0x36) >= 3 and w.ub(o, 0) & 0x10:
			out.append(o)
	return out


func hunted(b, o: int) -> bool:
	## a computer unit whose loss the mission counts (RULES.md 5.8): the others are fired at
	## when seen, never walked to
	var p: Vector2i = b.w.pos(o)
	match int(b.script_no):
		5:
			return p.y >= 15 and p.y <= 51     # (rows 15-51 cleared: 0x80)
		8:
			return o >= 40 and o < 46
		13:
			# (the theft comes with an escort group (21 / 22) under seven, and not at all once the
			# X4S, 0x2F, is hurt (m13_stage1); after it, the X4S)
			if b.w.ds8(0x50AD6E) & 1:
				return o == 0x2F
			return Ai.unit_group(b.w, o) in [21, 22]
	return true


var prey_turn := -1
var prey_of := {}                      # computer unit: the doll that went for it this turn

func nearest_enemy(b, u: int, skip: Array = []) -> Vector2i:
	## the nearest the mission counts: on the ground by the way's cost (one no way leads to
	## last); when few are left, one no other doll went for this turn
	var w = b.w
	var p: Vector2i = w.pos(u)
	var way: PackedInt32Array = path_field(b, u, p) if w.unit_class(u) == 0 else PackedInt32Array()
	var best := Vector2i(-1, -1)
	var pick := -1
	var bd := 1 << 40
	if prey_turn != turns:
		prey_turn = turns
		prey_of = {}
	for o in 254:
		if w.active(o) and w.sb(o, 0x36) >= 3 and not o in skip and w.sb(o, 9) > 0 and hunted(b, o):
			var q: Vector2i = w.pos(o)
			var d: int = 5 * w.hexdist(p.x, p.y, q.x, q.y)
			if not way.is_empty():
				d = way[q.x + 72 * q.y] if way[q.x + 72 * q.y] < (1 << 29) else (1 << 29) + d
			if prey_of.has(o) and prey_of[o] != u:
				d += 60
			if int(b.script_no) in [4, 18]:
				d -= 2 * q.y                    # (past the south edge they count against us)
			elif int(b.script_no) == 12:
				d -= 2 * (q.x + q.y)            # (five past (0x3D, 0x37) lose it)
			if d < bd:
				bd = d
				best = q
				pick = o
	if pick != -1:
		prey_of[pick] = u
	return best


func open_menu(b, u: int) -> bool:
	var h: Vector2i = b.w.pos(u)
	var p := await map_point(b, h)
	# (the last command still running, or its question come late (a mission command's
	# script asks after its animation): settled first, the map takes no click till then)
	if b.busy or question(b) != null:
		say("  (unit %d waits: the last command still running%s)" % [u, ", its question open" if question(b) != null else ""])
		await settle_action(b, u)
	await click(p)
	if await until(func(): return command_window() != null, 120):
		return true
	# (why: the hex the click found, its occupant, and the control under the cursor: a window
	# left open takes the map's clicks)
	var at: Vector2i = b.hex_at(b.view_tl() + p / b.cam.zoom)
	var c = b.get_viewport().gui_get_hovered_control()
	say("  (menu miss: unit %d at %s, click %s on hex %s holding %d, busy %s, mode '%s', under the cursor %s, windows %s)" % [u, h, p, at,
		b.w.O[at.x + 72 * at.y] - 1, b.busy, b.mode, c.get_path() if c else "the map",
		str(windows().map(func(g): return "%s%s" % [g.role, g.get_global_rect()]))])
	return false


func forced_mission(b) -> bool:
	var key := "%s %d" % [b.campaign, b.script_no]
	return FORCE or Array(FORCE_ONLY).any(func(k): return k.strip_edges() in [key, str(b.campaign)])


func forced_end(code: int, b) -> int:
	## (the battle's end_code_hook) a forced mission's failure (0x82), also one before any
	## player phase (its transports shot down, a sortie with no rescue unit), cleared: 0x80
	if TRIES > 0 and not s_cur.is_empty() and not s_take and code != 0x80:
		# (a try that ends the mission short of a full success: left, as by the quit to the title)
		s_end = code
		b.auto_react = true
		return 0x81
	say("END %s %d: 0x%X at turn %d" % [b.campaign, b.script_no, code, b.w.mission_turn])
	if TRIES > 0:
		say("  search: %d saves, %d loads, %d times back" % [s_count, s_loads, s_back])
	if code != 0x82 or not forced_mission(b) or OS.get_environment("AUTOPLAY_KEEP_LOSSES") != "":
		return code
	forced += 1
	forced_now = true
	say("FORCED WIN at the mission's end (%s %d: 0x82 given as 0x80)" % [b.campaign, b.script_no])
	return 0x80


func begin_mission(b) -> bool:
	## a new mission's battle (also one that ends before its first player phase, as a
	## transport shot down in the approach): false when it is the current one
	if b.get_instance_id() == mission_battle:
		return false
	mission_battle = b.get_instance_id()
	obj_assign = {}
	obj_done = {}
	# (PD2 2's "goto" clear of its bridges sent two dolls the same way in the campaign's PD2 6)
	obj_extra = []
	m06_last = {}
	m06_step = {}
	m06_still = false
	m06_seen_turn = -1
	stranded = {}
	way_shut = {}
	adv_goal = {}
	prey_of = {}
	prey_turn = -1
	reload_tried = {}
	charge_wait = {}
	ap_top = {}
	_ranges = {}
	s_reset()
	mission_key = "%s %d" % [b.campaign, b.script_no]
	turns = 0
	dolls_at_start = 0
	missions += 1
	refusals = 0
	say("=== mission %d: %s chunk %d, script %d" % [missions, b.campaign, b.mission_index + 1, b.script_no])
	return true


# --- playing with saves (AUTOPLAY_TRIES) ---------------------------------------------
# As a careful player would: the battle saved at the start of each turn (the system menu's
# SAVE), the turn played in several ways (styles), each from that save (the title's
# continue), and the game gone on from the best outcome. AUTOPLAY_TRIES: the ways a turn is
# played; AUTOPLAY_BEAM: how many outcomes are kept. Every shot and blow counts as it falls.

const SLOT := 37
var TRIES := int(OS.get_environment("AUTOPLAY_TRIES"))
var BEAM := maxi(1, int(OS.get_environment("AUTOPLAY_BEAM")))
var style := {}                  # how this turn is played ({}: as without saves)
var s_nodes: Array = []          # this turn's saves to go on from
var s_next: Array = []           # the outcomes so far: {id, turn, score, drv, how, parent}
var s_old: Array = []            # outcomes left behind (gone back to when all is lost)
var s_cur: Dictionary = {}       # the save being played on
var s_i := 0
var s_v := 0
var s_go := false                # the save is loaded: the turn is played now
var s_end := 0                   # the mission's end reached in a try
var s_take := false              # the end is taken as it comes
var s_part: Dictionary = {}      # the best end in part: {cur, v, score}
var s_count := 0
var s_loads := 0
var s_back := 0

const S_VARS := ["obj_assign", "obj_done", "obj_extra", "m06_last", "m06_step", "m06_still", "m06_seen_turn",
	"stranded", "way_shut", "adv_goal", "prey_of", "prey_turn", "reload_tried", "charge_wait", "ap_top", "turns",
	"dolls_at_start", "drop_back", "drop_backs", "drop_bad", "drop_pick", "drop_who_last"]


func s_reset() -> void:
	s_nodes = []
	s_next = []
	s_old = []
	s_cur = {}
	s_go = false
	s_end = 0
	s_take = false
	s_part = {}
	s_back = 0
	style = {}


func s_style(v: int) -> Dictionary:
	## the v-th way to play a turn: six set ones, then mixed ones
	var s := s_way(v)
	# (the drop's distance from the enemy and how far it may be off the nearest hex)
	s["drop"] = 10 if v == 0 else rng.randi_range(2, 11)
	s["scatter"] = 0 if v == 0 else rng.randi() % 14
	return s


func s_way(v: int) -> Dictionary:
	match v % 10:
		4:
			return {"n": "hide", "hide": 1, "pace": 1, "aggr": 0.0, "thr": 3.0, "goal": 0.0, "group": true, "wait": false}
		5:
			return {"n": "fall back", "hide": 2, "pace": 1, "aggr": 0.0, "thr": 3.0, "goal": 0.0, "group": true, "wait": false}
		0:
			return {"n": "group", "pace": 0, "aggr": 1.0, "thr": 1.0, "goal": 1.0, "group": true, "wait": false}
		1:
			return {"n": "rush", "pace": 0, "aggr": 0.5, "thr": 0.3, "goal": 2.5, "group": false, "wait": false}
		2:
			return {"n": "ambush", "pace": 1, "aggr": 1.0, "thr": 2.0, "goal": 0.0, "group": true, "wait": true}
		3:
			return {"n": "careful", "pace": 1, "aggr": 1.0, "thr": 2.0, "goal": 1.0, "group": true, "wait": false}
	return {"n": "mixed", "hide": [0, 0, 0, 0, 1, 2][rng.randi() % 6], "pace": rng.randi() % 3, "aggr": rng.randf_range(0.4, 2.0), "thr": rng.randf_range(0.0, 3.0),
		"goal": rng.randf_range(0.0, 2.5), "group": rng.randf() < 0.6, "wait": rng.randf() < 0.25, "jit": rng.randf_range(0.0, 20.0)}


func s_squad(w) -> Array:
	## the player's ground machines still whole enough to count (also those not landed yet)
	var out := []
	for u in 27:
		if w.sb(u, 0x36) < 3 and w.ub(u, 0xC) != 0xFF and w.ub(u, 0xD) > 0 and w.unit_class(u) <= 1 and not w.ub(u, 0) & 1:
			out.append(u)
	return out


func s_foes(w) -> Array:
	var out := []
	for o in 254:
		if w.active(o) and w.sb(o, 0x36) >= 3 and w.sb(o, 9) > 0:
			out.append(o)
	return out


func s_kill(b) -> bool:
	## a mission won by the enemy's losses or by lasting
	return int(b.script_no) in [4, 5, 8, 9, 12, 13, 14, 18, 11]


func last_prey(b, u: int) -> bool:
	## (playing with saves) few set targets decide the mission, this doll has no round left
	## and one is near: into melee, whatever it costs. PD2 8 is a full success with all six
	## destroyed, the squad lost or not; its last doll stood by the sixth and walked off
	if style.is_empty() or style.get("hide", 0) > 0 or not s_kill(b) or not out_of_rounds(b.w, u):
		return false
	var prey := s_foes(b.w).filter(func(o): return hunted(b, o) and b.w.unit_class(o) < 2)
	var p: Vector2i = b.w.pos(u)
	return prey.size() <= 8 and prey.any(func(o): return b.w.hexdist(p.x, p.y, b.w.pos(o).x, b.w.pos(o).y) <= 16)


func s_score(b) -> Array:
	## [score, its parts]: the dolls and their condition, the tasks left and the way to the
	## nearest, the enemy's losses, how many enemies can reach the dolls
	var w = b.w
	var dolls := s_squad(w)
	var own := 0.0
	for u in dolls:
		own += 250.0 + 1.5 * mini(100, w.ub(u, 0xD))
	var foes := s_foes(w)
	var foe := 0.0
	for o in foes:
		foe += (25.0 if s_kill(b) and hunted(b, o) else 6.0) * (0.5 + 0.005 * mini(100, w.ub(o, 0xD)))
	var on := own_units(b).filter(func(u): return w.unit_class(u) <= 1)
	var plan := obj_plan(b)
	var way := 0.0
	var near := 1 << 30
	var at := Vector2i(-1, -1)
	# (the "near" tasks, one a doll that only stays by: not counted. They went with each doll
	# lost, so DASH 16's line that lost 13 dolls, no survey done, passed for the furthest)
	var todo: Array = plan.tasks.filter(func(t): return t[0] != "near")
	way += 120.0 * todo.size()
	if int(b.script_no) == 16:
		for a in [0x50AD6E, 0x50AD70]:
			var s: int = w.ds8(a) & 0xFF
			way -= 700.0 if s & 1 else 100.0 * (s >> 1)     # (a building's survey: five steps)
	elif int(b.script_no) == 15:
		var s: int = w.ds8(0x50AD68) & 0xFF
		if s & 1:
			way -= 1000.0                   # (the trailers called; then each one away)
		way -= 300.0 * ((s >> 1) & 0x1F)
		way -= (400.0 if s & 0x40 else 0.0) + (400.0 if s & 0x80 else 0.0)      # (the gates open)
	elif int(b.script_no) == 19:
		way -= 400.0 * ((w.ds8(0x50AD6E) >> 1) & 0x1F)      # (the finds; each building's survey)
		for i in range(1, 16):
			way -= 5.0 * mini(0x14, (w.ds8(0x50AD4E + 2 * i) >> 1) & 0x1F)
	# (each task's nearest doll: the nearest of all in full, a part of the others, so several
	# tasks go on at once. DASH 19's squad, whole, paced 60 turns round its first surveys)
	var rest := 0.0
	for t in todo:
		var td := 1 << 30
		for u in on:
			if t.size() > 2 and t[2] is int and t[2] != u:
				continue
			var p: Vector2i = w.pos(u)
			var f := path_field(b, u, t[1])
			var d: int = f[p.x + 72 * p.y]
			if d >= (1 << 29):
				d = 400 + 6 * w.hexdist(p.x, p.y, t[1].x, t[1].y)
			td = mini(td, d)
			if d < near:
				near = d
				at = t[1]
		if td < (1 << 30):
			rest += td
	if near < (1 << 30):
		way += 0.3 * (rest - near)
	if int(b.script_no) == 18:
		# (when group 19 lands the trench zones the enemy still holds decide; over 20 through
		# the south edge lose it)
		for z in MissionScripts.m18_zone_hexes():
			var n: int = z.filter(func(h): return w.O[h.x + 72 * h.y] != 0 and w.sb(w.O[h.x + 72 * h.y] - 1, 0x36) == 3).size()
			way += (200.0 if n > 0 else 0.0) + 40.0 * n
		way += 80.0 * ((w.ds8(0x50AD5A) >> 1) & 0x1F)
	if todo.is_empty() and not plan.withdraw and s_kill(b):
		# (won by the enemy's losses: the way to the nearest that counts; where a few set
		# targets decide it (PD2 8's six), each left and the whole way, else a part of it, as
		# a squad may wait for many)
		var prey := foes.filter(func(o): return hunted(b, o))
		var few := prey.size() <= 8
		for u in on:
			var p: Vector2i = w.pos(u)
			var f: PackedInt32Array = path_field(b, u, p) if w.unit_class(u) == 0 else PackedInt32Array()
			for o in prey:
				var q: Vector2i = w.pos(o)
				var d: int = 5 * w.hexdist(p.x, p.y, q.x, q.y)
				if not f.is_empty() and f[q.x + 72 * q.y] < (1 << 29):
					d = f[q.x + 72 * q.y]
				if d < near:
					near = d
					at = q
		if few:
			way += 250.0 * prey.size()
		elif near < (1 << 30):
			near = near / 3
			at = Vector2i(-1, -1)
	elif not todo.is_empty() and near == (1 << 30):
		way += 1000.0                       # (nobody left for what is left)
	if near < (1 << 30):
		way += 1.2 * near * (1.0 + 0.08 * turns)      # (the longer it lasts, the more the way counts)
	if plan.withdraw:
		way -= 400.0
	var far := 0.0
	var thr := 0.0
	for u in on:
		var p: Vector2i = w.pos(u)
		if at.x >= 0:
			var fd: int = w.hexdist(p.x, p.y, at.x, at.y)
			for t in todo:
				fd = mini(fd, w.hexdist(p.x, p.y, t[1].x, t[1].y))
			far += fd
		if not clear_way(b, u):
			far += 2.0 * doll_spread(b, u, p)
		thr += 6.0 * danger_at(b, p, foes)
	return [own - foe - way - far - thr, [own, foe, way, far, thr], "dolls %d (%.0f) foes %d (%.0f) way %.0f apart %.0f threat %.0f" % [dolls.size(), own, foes.size(), foe, way, far, thr]]


func s_file(kind: String, id: int) -> String:
	return OUT + "/saves/" + (kind % SLOT if id < 0 else "node%d_%s" % [id, kind % SLOT])


const S_KINDS := ["PD2REC%02d.BIN", "MEMBER%02d.DAT", "KEMURI%02d.DAT"]

func s_save(b) -> Dictionary:
	## the system menu's SAVE (its answers given), the files kept under the node's number
	s_count += 1
	b.menu_answers_scripted = [0, SLOT, 1]
	b._cmd_system()
	for k in S_KINDS:
		if not FileAccess.file_exists(s_file(k, -1)):
			say("  search: the battle was not saved (%s)" % k)
		DirAccess.copy_absolute(s_file(k, -1), s_file(k, s_count))
	var drv := {}
	for v in S_VARS:
		var x = get(v)
		drv[v] = x.duplicate(true) if x is Dictionary or x is Array else x
	return {"id": s_count, "turn": turns, "drv": drv}


func s_load(node: Dictionary) -> void:
	s_loads += 1
	for k in S_KINDS:
		DirAccess.copy_absolute(s_file(k, node.id), s_file(k, -1))
	var c: Dictionary = load("res://tests/autoplay_load.gd").new().carry(SLOT)
	if c.is_empty():
		say("STUCK: search: node %d does not load" % node.id)
		done = true
		return
	var old = battle()
	var nb = load("res://ui/battle.tscn").instantiate()
	nb.campaign = c.campaign
	nb.mission_index = c.index
	nb.title_carry = c.carry
	if old != null:
		root.remove_child(old)
		old.queue_free()
	root.add_child(nb)
	current_scene = nb
	_fields = {}
	_ranges = {}
	mission_battle = nb.get_instance_id()
	for v in S_VARS:
		var x = node.drv[v]
		set(v, x.duplicate(true) if x is Dictionary or x is Array else x)
	s_go = true
	s_end = 0
	await frames(4)


func s_phase(b) -> bool:
	## at the player's phase: true when the turn is to be played now (s_go)
	if s_go:
		s_go = false
		return true
	var n := s_save(b)
	var sc := s_score(b)
	n["score"] = sc[0]
	n["lanes"] = [sc[0], 0.4 * sc[1][0] - 1.5 * sc[1][1] - 2.0 * sc[1][2] - 0.5 * sc[1][3] - 0.5 * sc[1][4],
		0.1 * sc[1][0] - 2.0 * sc[1][1] - 3.0 * sc[1][2]]
	# (nobody near: the styles hardly differ, two are enough)
	n["ways"] = TRIES if own_units(b).any(func(u): return s_foes(b.w).any(func(o): return b.w.hexdist(b.w.pos(u).x, b.w.pos(u).y, b.w.pos(o).x, b.w.pos(o).y) <= 22)) \
			or s_squad(b.w).size() > own_units(b).size() else mini(TRIES, 2)
	if s_cur.is_empty():
		say("  search: turn %d, %s" % [turns, sc[2]])
		s_nodes = [n]
		s_i = 0
		s_v = -1
	else:
		n["how"] = style.get("n", "?")
		n["parent"] = s_cur.id
		say("  search: turn %d way %d (%s) of save %d -> %.0f: %s" % [s_cur.turn + 1, s_v, n.how, s_cur.id, sc[0], sc[2]])
		s_next.append(n)
	await s_advance()
	return false


func s_drop(n: Dictionary) -> void:
	for k in S_KINDS:
		DirAccess.remove_absolute(s_file(k, n.id))


func s_advance() -> void:
	## the next way of this turn's saves; all played: on from the best outcomes
	s_v += 1
	if s_i < s_nodes.size() and s_v >= s_nodes[s_i].ways:
		s_v = 0
		s_i += 1
	if s_i >= s_nodes.size():
		s_next.sort_custom(func(a, c): return a.score > c.score)
		# (the same outcome twice: one of them)
		var some := []
		for n in s_next:
			if not some.is_empty() and absf(some[-1].score - n.score) < 0.01:
				s_drop(n)
			else:
				some.append(n)
		# (three lines side by side: the safest, a balanced one, the furthest ahead whatever it
		# cost. With the first alone PD2 7's squad hid for 18 turns, whole, no nearer)
		var keep := []
		for i in BEAM:
			if some.is_empty():
				break
			var l := i % 3
			var top: Dictionary = some[0]
			for n in some:
				if n.lanes[l] > top.lanes[l]:
					top = n
			some.erase(top)
			top["lane"] = l
			keep.append(top)
		s_old.append_array(some)
		# (every way ended lost: back to an outcome left behind, a few times a mission)
		if keep.is_empty() and s_back < 40 and not s_old.is_empty():
			s_back += 1
			s_old.append_array(keep)
			s_old.sort_custom(func(a, c): return a.score + 8.0 * a.turn > c.score + 8.0 * c.turn)
			keep = [s_old.pop_front()]
			say("  search: back to save %d of turn %d (%.0f)" % [keep[0].id, keep[0].turn + 1, keep[0].score])
		elif keep.is_empty() and not s_old.is_empty():
			s_old.sort_custom(func(a, c): return a.score > c.score)
			keep = [s_old.pop_front()]
		if s_old.size() > 80:
			s_old.sort_custom(func(a, c): return a.score + 8.0 * a.turn > c.score + 8.0 * c.turn)
			while s_old.size() > 60:
				s_drop(s_old.pop_back())
		s_next = []
		if keep.is_empty() or keep[0].turn >= MAX_TURNS:
			# (no way on: the best end in part, else the last turn as it comes)
			s_take = true
			if not s_part.is_empty():
				s_cur = s_part.cur
				rng.seed = 1000 * s_cur.id + s_part.v
				style = s_style(s_part.v)
				say("  search: the best end is taken: 0x%X" % s_part.code)
			else:
				style = s_style(0)
				say("  search: nothing left to try: the mission goes on as it comes")
				if not keep.is_empty():
					s_cur = keep[0]
			await s_load(s_cur)
			return
		for n in s_nodes:
			if not s_part.get("cur", {}) == n:
				s_drop(n)
		s_nodes = keep
		s_i = 0
		say("  search: on from %s" % ", ".join(keep.map(func(x): return "save %d (%s, %.0f, line %d)" % [x.id, x.get("how", "-"), x.score, x.get("lane", 0)])))
	s_cur = s_nodes[s_i]
	rng.seed = 1000 * s_cur.id + s_v
	style = s_style(s_v)
	await s_load(s_cur)


func s_ended() -> void:
	## a try reached the mission's end: taken when it is a full success, else noted
	var code := s_end
	s_end = 0
	say("  search: turn %d way %d (%s) of save %d -> the mission's end 0x%X" % [s_cur.turn + 1, s_v, style.get("n", "?"), s_cur.id, code])
	if code == 0x83 and (s_part.is_empty() or s_cur.score > s_part.score):
		s_part = {"cur": s_cur, "v": s_v, "score": s_cur.score, "code": code}
	await s_advance()


func goal_of(b, u: int) -> Vector2i:
	## where a doll without a task goes: with the squad to its task where the mission has one
	if not style.is_empty() and not s_kill(b):
		var p: Vector2i = b.w.pos(u)
		var best := Vector2i(-1, -1)
		var bd := 1 << 30
		for x in obj_assign:
			if x != u and obj_assign[x][0] in ["cmd", "cmd_near", "charge", "exit", "goto"]:
				var h: Vector2i = obj_assign[x][1]
				var d: int = b.w.hexdist(p.x, p.y, h.x, h.y)
				if d < bd:
					bd = d
					best = h
		if best.x >= 0:
			return best
	return nearest_enemy(b, u)


func on_task(b, u: int) -> bool:
	## it stands on its command's or charge's hex: done first, whatever the style
	return obj_assign.has(u) and obj_assign[u][0] in ["cmd", "charge"] and b.w.pos(u) == obj_assign[u][1]


func clear_way(b, u: int) -> bool:
	## no enemy within 14 hexes: it walks straight to its task, the squad close or not
	var w = b.w
	var p: Vector2i = w.pos(u)
	return not s_foes(w).any(func(o): return w.hexdist(p.x, p.y, w.pos(o).x, w.pos(o).y) <= 14)


func s_wait(b, u: int) -> bool:
	## this style's doll stays where it is (fires, conceals itself): an ambush, or it is far
	## ahead of the squad
	if style.is_empty():
		return false
	if on_task(b, u):
		return false
	if style.wait:
		return true
	if not style.group or not obj_assign.has(u) or clear_way(b, u):
		return false
	var w = b.w
	var p: Vector2i = w.pos(u)
	return doll_spread(b, u, p) > 4 and w.hexdist(p.x, p.y, obj_assign[u][1].x, obj_assign[u][1].y) > 6


func danger_at(b, h: Vector2i, all: Array) -> float:
	## the enemies that reach h from where they stand, and those that need a turn's move first
	var w = b.w
	var t := 0.0
	for o in all:
		if not _ranges.has(o):
			_ranges[o] = Ai.ai_longest_range(w, o)
		var r: int = _ranges[o]
		if r > 0:
			var q: Vector2i = w.pos(o)
			var d: int = w.hexdist(h.x, h.y, q.x, q.y)
			t += 1.0 if d <= r else (0.5 if d <= r + 3 else (0.25 if d <= r + 7 else 0.0))
	return t


func pick_style(b, u: int, foes: Array, retreat: bool, goal: Vector2i) -> Vector2i:
	## the hex of this style: the real shot from it, every enemy's reach, cover, the squad,
	## the way to the goal
	var w = b.w
	var at: Vector2i = w.pos(u)
	if b.mm == null:
		return at
	var ap: int = w.sb(u, 0xE)
	var all := s_foes(w)
	var way: PackedInt32Array = path_field(b, u, goal) if goal.x >= 0 and w.unit_class(u) == 0 else PackedInt32Array()
	var jit: float = style.get("jit", 0.0)
	var base := func(h: Vector2i, cost: int) -> float:
		var s: float = -15.0 * style.thr * (2.0 if retreat else 1.0) * danger_at(b, h, all) + 1.5 * cover_at(w, u, h) - 2.0 * doll_spread(b, u, h)
		if ap - cost >= 6:
			s += 100.0 if style.get("hide", 0) > 0 else 6.0
		if h == goal and not retreat:
			s += 25.0
		if goal.x >= 0 and not retreat:
			s -= style.goal * (0.7 * way[h.x + 72 * h.y] if not way.is_empty() and way[h.x + 72 * h.y] < (1 << 29) else 4.0 * w.hexdist(h.x, h.y, goal.x, goal.y))
		return s + (rng.randf() * jit if jit > 0.0 else 0.0)
	var best := at
	var bs: float = base.call(at, 0)
	var near := []
	for d in [at] + Array(b.move_dests):
		var h: Vector2i = d
		var c: int = 0 if h == at else b.mm.cell(h.x, h.y)
		if c < 0 or c >= 0x80 or spared(b, w.O[h.x + 72 * h.y] - 1):
			continue
		var g: float = base.call(h, c)
		if g > bs + 0.01:
			bs = g
			best = h
		if not retreat:
			var r := reach_value(b, u, h, ap - c, foes)
			if r > 0.0:
				near.append([60.0 * style.aggr * r + g, h, c, g])
	near.sort_custom(func(a, z): return a[0] > z[0])
	for e in near.slice(0, 10):
		var v: float = e[3] + 60.0 * style.aggr * shot_from(b, u, e[1], ap - e[2], foes)
		if v > bs + 0.01:
			bs = v
			best = e[1]
	return best


func player_phase(b) -> void:
	var key := "%s %d" % [b.campaign, b.script_no]
	if begin_mission(b):
		await shot("battle_%s_%02d" % [b.campaign, b.script_no])
	if TRIES > 0 and not s_take and not await s_phase(b):
		return
	turns += 1
	chose_seen = {}
	react_tries = {}
	last_screen = "battle"
	say("turn %d (%s)" % [turns, key])
	var dolls := 0
	for u in 40:
		if b.w.active(u) and not b.w.is_enemy(u):
			dolls += 1
	dolls_at_start = maxi(dolls_at_start, dolls)
	var force := forced_mission(b)
	var lost := dolls < dolls_at_start and force and OS.get_environment("AUTOPLAY_KEEP_LOSSES") == ""
	if lost:
		say("a doll was lost (%d of %d left)" % [dolls, dolls_at_start])
	if not b.log_hook.is_valid():
		b.log_hook = func(t): battle_log_ms = Time.get_ticks_msec(); say("    | " + t)
	if int(b.script_no) == 11:
		d11_status(b)
	elif b.campaign == "dash":
		dash_status(b)
	else:
		var prey := range(40, 254).filter(func(o): return b.w.active(o) and b.w.is_enemy(o) and b.w.sb(o, 9) > 0 and hunted(b, o))
		say("  status: dolls %s; %d enemies to hunt: %s" % [" ".join(own_units(b).map(func(u): return "%d(%d,%d)" % [u, b.w.pos(u).x, b.w.pos(u).y])),
			prey.size(), " ".join(prey.slice(0, 12).map(func(o): return "%d(%d,%d)c%d" % [o, b.w.pos(o).x, b.w.pos(o).y, b.w.unit_class(o)]))])
	var plan := obj_plan(b)
	if not force and (plan.withdraw or turns > MAX_TURNS):
		say("  %s: 撤退 (the withdraw)" % ("the objective is done" if plan.withdraw else "%d turns played" % (turns - 1)))
		await do_withdraw(b)
		return
	if turns > MAX_TURNS or lost:
		forced += 1
		forced_now = true
		say("FORCED WIN after %d turns%s (end code 0x80 set, as campaign_run)" % [turns - 1, ", a doll lost" if lost else ""])
		b.w.set_ds8(0x50ADF2, 0x80)
		b._after_command()
		await frames(10)
		return
	var w = b.w
	var units: Array = []
	for u in 40:
		# (only the squad's units open a command menu (0x4EF600): DASH 15's trailers do not)
		if w.active(u) and not w.is_enemy(u) and u in b.squad:
			units.append(u)
	obj_assign_units(b, plan)
	searched = {}
	supported = false
	# (the long-sighted first (machine +7, the recon range): their search spots for the rest)
	units.sort_custom(func(a, c): return w.umachine(a, 7) > w.umachine(c, 7))
	for u in units:
		if b.mission_over or not w.active(u):
			break
		if style.get("n", "") == "mixed":
			style = s_style(6)              # (each doll its own way)
		if style.get("hide", 0) > 0 and on_task(b, u):
			await obj_act(b, u)
			await to_idle(b)
		if style.get("hide", 0) > 0:
			# (no shot, nothing that shows it: concealed where it stands, or first out of reach)
			if style.hide == 2 and w.sb(u, 0xE) >= 10 and not on_task(b, u):
				await try_move(b, u, Vector2i(-1, -1))
				await to_idle(b)
			if w.active(u) and not b.mission_over:
				await conceal(b, u, "hides")
				await to_idle(b)
			continue
		# (again while it has AP and its last action changed something: a move halted by a
		# sighting goes on)
		for again in 12:
			if b.mission_over or not w.active(u) or w.sb(u, 0xE) < 4:
				break
			if TOUGH and int(b.script_no) == 6:
				# (planned again after each inspection: on to the next trailer's stop)
				obj_assign = {}
				obj_done = {}                       # (the same hexes again: another trailer there)
				obj_assign_units(b, obj_plan(b))
			var before := [w.pos(u), w.sb(u, 0xE)]
			if s_wait(b, u):
				await act(b, u, true)
				await to_idle(b)
			elif await obj_act(b, u):
				await to_idle(b)
			elif b.campaign == "dash" and int(b.script_no) == 15 and u in TRAILERS:
				break                           # (a trailer: no fight; it waits for its way)
			else:
				await act(b, u, plan.hold or (int(b.script_no) == 6 and m06_still))
				await to_idle(b)
			if not w.active(u) or [w.pos(u), w.sb(u, 0xE)] == before:
				break
	if b.mission_over:
		return
	# (a script's question still open or on its way (DASH 19's survey asks a few seconds
	# after the command): answered first. Else 終了's "execute" below took the question's
	# first answer, 中断する, every turn, the game kept at turn 11 for 30 driver turns)
	for i in 20:
		var q = null
		for gw in windows():
			if not gw._all_regions.is_empty() and gw.mouse_filter != Control.MOUSE_FILTER_IGNORE and gw.role != "command":
				q = gw
		if q != null:
			await choose(q)
			await frames(10)
			continue
		if not b.busy and b.waiting_on == "":
			break
		await frames(30)
	if b.mission_over:
		return
	# 終了 (the panel's region 14), then its question: execute
	var ip = b.info_panel
	await click_region(ip, ip.REGIONS[14])
	await frames(10)
	await until(func(): return b.busy or b.mission_over or windows().any(func(g): return not g._all_regions.is_empty()), 120)
	for gw in windows():
		if not gw._all_regions.is_empty() and not gw._waiting:
			say("  end the turn: execute")
			await click_item(gw, 0)
			break
	# the computer's phase: until the player's next phase or the mission's end
	await until(func(): return b.mission_over or not is_instance_valid(b) or (not b.busy and b.hex_pick.is_empty()), 20000)


func d11_status(b) -> void:
	## (DASH 11) the escaped count (DS:0x50AD62; 20 lose), the computer's units by column
	## band, the division's call, the bridges' and dam's state, the dolls' hexes
	var w = b.w
	if not b.log_hook.is_valid():
		b.log_hook = func(t): battle_log_ms = Time.get_ticks_msec(); say("    | " + t)
	var bands := [0, 0, 0, 0, 0, 0, 0, 0]
	var n := 0
	var allies := []
	for o in range(40, 254):
		if w.active(o) and w.sb(o, 9) > 0:
			if not w.is_enemy(o):
				allies.append("%d:%d(%d,%d)" % [o, w.sb(o, 0x36), w.sb(o, 9), w.sb(o, 10)])
				continue
			n += 1
			bands[mini(7, w.sb(o, 9) / 9)] += 1
	var dolls := []
	for u in own_units(b):
		dolls.append("%d(%d,%d)" % [u, w.pos(u).x, w.pos(u).y])
	say("  d11: escaped %d, computer %d by 9-col band %s, call %d, A %s B %s dam 0x%02X; dolls %s" % [
		w.ds8(0x50AD62), n, str(bands), w.ds8(0x50AD60) & 1,
		"down" if w.ds8(0x50AD56) & 0x80 else ("set" if w.ds8(0x50AD50) & 1 else "-"),
		"down" if w.ds8(0x50AD57) & 0xF else ("set" if w.ds8(0x50AD52) & 1 else "-"),
		w.ds8(0x50AD54), " ".join(dolls)])
	var groups := []
	for gg in range(0x13, 0x40):
		if Flight.group_alive(w, gg):
			groups.append("%d:(%d,%d)" % [gg, MissionScripts.g(w, gg, 0x16), MissionScripts.g(w, gg, 0x17)])
	say("  d11: the division (group 19) at (%d, %d), its step counter +0x1D %d (turn %d)" % [
		MissionScripts.g(w, 0x13, 0x16), MissionScripts.g(w, 0x13, 0x17), MissionScripts.g(w, 0x13, 0x1D), w.mission_turn])
	say("  d11: camera (%d, %d); groups %s" % [w.ds8(0x50AD95), w.ds8(0x50AD97), " ".join(groups)])
	if not allies.is_empty():
		say("  d11: computer's own side (unit:side(x,y)): %s" % " ".join(allies))


func dash_status(b) -> void:
	## (DASH 12, 15, 16, 18) what the mission's end checks read, each player phase
	var w = b.w
	var sup := []
	for r in Strike.support_units(w):
		var tag: String = ["shift", "busy", "support", "stand by"][Strike.SUPPORT_STATE_TEXTS.find(r[2])]
		var g := Ai.unit_group(w, r[0])
		sup.append("%d:%d %s (group %d +2 %02X, order %d)" % [r[0], r[1], tag, g, Flight.gb(w, g, 2), w.ub(r[0], 6)])
	if not sup.is_empty():
		say("  support rows (unit:state, 0 on call, 1 refused, 2 asks): %s" % ", ".join(sup))
	var MS = MissionScripts
	var dolls := []
	for u in own_units(b):
		dolls.append("%d(%d,%d)%dAP" % [u, w.pos(u).x, w.pos(u).y, w.sb(u, 0xE)])
	var comp := 0
	for o in range(40, 254):
		if w.active(o) and w.sb(o, 9) > 0 and w.is_enemy(o):
			comp += 1
	var near := 0
	for o in range(40, 254):
		if w.active(o) and w.is_enemy(o):
			for u in own_units(b):
				if w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(o).x, w.pos(o).y) <= 10:
					near += 1
					break
	say("  status: turn %d, dolls %s, computer units on the map %d (%d within 10 hexes of a doll)" % [w.mission_turn, " ".join(dolls), comp, near])
	match int(b.script_no):
		12:
			var past := 0
			for o in range(40, 254):
				if w.active(o) and w.is_enemy(o) and w.sb(o, 9) > 0x3D and w.sb(o, 10) > 0x37:
					past += 1
			say("  d12: past (0x3D, 0x37) %d (5 lose), retreat %d, sappers 21 0x%02X/%02X 26 0x%02X/%02X, blasts %d/%d, 0x7D %d 0x7F %d 0x81 %d" % [
				past, w.ds8(0x50AD76) & 1, w.ds8(0x50AD50), w.ds8(0x50AD51), w.ds8(0x50AD52), w.ds8(0x50AD53),
				w.ds8(0x50AD8A), w.ds8(0x50AD8C), w.ds8(0x50AD7D), w.ds8(0x50AD7F), w.ds8(0x50AD81)])
		15:
			var tr := []
			for k in range(27, 31):
				tr.append("%d(%d,%d)->(%d,%d) side %d +0 0x%02X cond %d" % [k, w.sb(k, 9), w.sb(k, 10), w.ub(k, 7), w.ub(k, 8),
					w.sb(k, 0x36), w.ub(k, 0), w.ub(k, 0xD)])
			say("  d15: 0x68 0x%02X (bit 0 called, 6 A open, 7 B open, 1-5 away), bridges A 0x%02X/%02X B 0x%02X/%02X, gates blown 0x%02X 0x%02X" % [
				w.ds8(0x50AD68), w.ds8(0x50AD50), w.ds8(0x50AD51), w.ds8(0x50AD52), w.ds8(0x50AD53), w.ds8(0x50AD64), w.ds8(0x50AD66)])
			say("  d15: trailers %s" % "; ".join(tr))
		16:
			var rg := []
			for grp in range(12, 20):
				if MS.g(w, grp, 5):
					rg.append("%d: +2 0x%02X +0x20 %d +0x21 0x%02X at (%d,%d)" % [grp, MS.g(w, grp, 2), MS.g(w, grp, 0x20), MS.g(w, grp, 0x21),
						MS.g(w, grp, 0x16), MS.g(w, grp, 0x17)])
			say("  d16: surveys 0x%02X 0x%02X, self-destruct 0x%02X 0x%02X, blown 0x%02X 0x%02X; rescue groups %s" % [
				w.ds8(0x50AD6E), w.ds8(0x50AD70), w.ds8(0x50AD72), w.ds8(0x50AD74), w.ds8(0x50AD62), w.ds8(0x50AD64), " | ".join(rg)])
		18:
			var held := []
			for z in MS.m18_zone_hexes():
				var n := 0
				for h in z:
					var o: int = w.O[h.x + 72 * h.y] - 1
					if o != -1 and w.sb(o, 0x36) == 3:
						n += 1
				held.append(n)
			say("  d18: through %d (21 lose), group 19 +2 0x%02X at (%d,%d) to (%d,%d), step price left %d, members %d; enemy in the six zones %s" % [
				(w.ds8(0x50AD5A) >> 1) & 0x1F, MS.g(w, 19, 2), MS.g(w, 19, 0x16), MS.g(w, 19, 0x17), MS.g(w, 19, 0x1A), MS.g(w, 19, 0x1B),
				MS.g(w, 19, 0x1C), MS.g(w, 19, 5), str(held)])


# --- tactics (the driver's own choices: no rule of the game; read-only, no random draw) ---

const RETREAT_COND := 35         # a doll at this condition or less pulls back
const MIN_HIT := 25              # a shot below this chance is not worth its AP


func dmg_mean(w, s: int, slot: int, t: int, mode: int) -> float:
	## Fire.fire_damage's mean (0x413A90), without its draws
	var wh: int = w.warhead(s, slot)
	var dclass: int = Fire.DAMAGE_CLASS[w.armour(t)][wh]
	var a: int = Fire.attack_power(w, s, slot, t, mode)
	if a == 0:
		return 0.0
	var div: int = Fire.cover_divisor(w, t, dclass)
	var arm: int = w.umachine(t, 5 if w.unit_class(s) > 1 else 4)
	var cd: int = Pd2World.s8(w.ucrew(t, 13))
	var d: float
	if dclass == 200:
		var n: int = (((a - cd) / div) * (100 - arm)) / 100
		d = 0.75 * maxi(0, n - 1)
	else:
		d = ((a - cd) * (100 - arm) * dclass) / 10000.0 + 0.5
	if w.sb(t, 0x36) >= 3:
		var c: int = w.ub(t, 0xD)
		d *= 2.0 if c < 11 else (1.5 if c < 21 else 1.0)
	return maxf(d, 1.0)


func hit_pct(w, s: int, t: int, slot: int, mode: int) -> int:
	if w.weapon_range(s, slot) == 0:
		return 0
	var terms: Dictionary = Fire.hit_terms(w, s, t, slot, mode, -1)
	if terms.has("error"):
		return 0
	return maxi(0, Fire.hit_chance(terms))


func shot_value(w, u: int, slot: int, t: int, mode: int) -> float:
	## the share of the target's condition one shot takes, on average (a kill counts
	## double): damaged targets come first, so the dolls finish what they hit
	var h := hit_pct(w, u, t, slot, mode)
	if h < (40 if TOUGH and int(w.unit_class(t)) >= 2 else MIN_HIT):      # (rounds against aircraft are few)
		return 0.0
	var cond: int = maxi(1, w.ub(t, 0xD))
	var dm := dmg_mean(w, u, slot, t, mode)
	var frac := minf(1.0, dm / cond)
	var v := (h / 100.0) * frac * (2.0 if dm >= cond else 1.0)
	# (a target that shoots back weighs more than one that cannot)
	if Ai.ai_longest_range(w, t) > 0:
		v *= 1.3
	return v


var shot_why := {}               # best_shot's refusals (logged)

func best_shot(b, u: int, targets: Array) -> Array:
	## [slot, target, value] of the best shot from where the doll stands, or [-1, -1, 0]
	var air := targets.filter(func(o): return b.w.unit_class(o) >= 2)
	shot_why = {}
	var best := _best_shot(b, u, targets, "fire")
	if not air.is_empty():
		var up := _best_shot(b, u, air, "aa")
		if up[2] > best[2]:
			best = up
	return best


func _best_shot(b, u: int, targets: Array, how: String) -> Array:
	var w = b.w
	var mode: int = b.FIRE_MODES[how]
	var ok: Array = Action.weapon_choices(w, u, mode, 0)
	var best := [-1, -1, 0.0, how]
	var back := 0.0 if TOUGH else return_fire(b, u)
	# (PD2 5: a helicopter in the rows can only be shot down, never attacked in melee: the
	# weapons that reach aircraft keep their rounds while one is left)
	var kept := []
	if TOUGH and how != "aa" and int(b.script_no) == 5 and str(b.campaign) == "pd2":
		for o in 254:
			if w.active(o) and w.is_enemy(o) and w.unit_class(o) >= 2:
				kept = Array(Action.weapon_choices(w, u, b.FIRE_MODES["aa"], 0)).map(func(x): return int(x))
				break
	for k in ok:
		var slot := int(k)
		var who: Array = targets.filter(func(o): return w.unit_class(o) >= 2) if slot in kept else targets
		if slot >= 4 or Move.fire_ap(w, u, slot, mode) > w.sb(u, 0xE):
			shot_why["ap/slot"] = shot_why.get("ap/slot", 0) + 1
			shot_why["s%d" % slot] = "n%d ap%d/%d" % [w.slot_count(u, slot) if slot < 4 else -9, Move.fire_ap(w, u, slot, mode), w.sb(u, 0xE)]
			continue
		var fm = Action.fire_target_map(w, u, slot, mode)
		var ap: int = maxi(1, Move.fire_ap(w, u, slot, mode))
		for o in who:
			var h: Vector2i = w.pos(o)
			if fm.cell(h.x, h.y) != 1 or Action.fire_check(w, u, slot, mode, h.x, h.y)[0] == Action.FIRE_REFUSED:
				shot_why["map"] = shot_why.get("map", 0) + 1
				continue
			# (an area weapon (launcher +9 & 7, Action.player_fire) hits every unit in its
			# blast, the shooter too: none of the squad in it; each other enemy in it adds)
			var r: int = 0 if how == "aa" else w.launcher(w.launcher_id(u, slot), 9) & 7
			var v := shot_value(w, u, slot, o, mode)
			var own_hit := false
			if r > 0:
				for q in Ai.blast_area(w, h.x, h.y, r):
					var occ: int = w.O[q.x + 72 * q.y] - 1
					if occ == -1 or occ == o:
						continue
					if not w.is_enemy(occ):
						own_hit = true
					if int(b.script_no) == 13 and occ in [0x2E, 0x2F] and not w.ds8(0x50AD6E) & 1 \
							or spared(b, occ):
						v = -INF                # (not to be hurt: the theft called off, a trailer lost)
					elif occ in targets:
						v += 0.5 * shot_value(w, u, slot, occ, mode)
			if own_hit and not TOUGH:
				# (AUTOPLAY_TOUGH: the squad takes no damage from its own blasts either; PD2 5's
				# dolls stood 20 turns by the one enemy they saw, their area weapons not fired)
				shot_why["own in blast"] = shot_why.get("own in blast", 0) + 1
				continue
			if v <= 0.0:
				shot_why["hit %d%%" % hit_pct(w, u, o, slot, mode)] = 1
				continue
			# (the return fire it draws (Action.player_fire -> Move.ai_reactions): a shot
			# that costs the doll more of its condition than it takes off the target is
			# left, unless it likely kills)
			var kill: bool = dmg_mean(w, u, slot, o, mode) >= w.ub(o, 0xD) and hit_pct(w, u, o, slot, mode) >= 50
			if v < 0.7 * back and not kill:
				shot_why["return fire %.2f > %.2f" % [back, v]] = 1
				continue
			# (per AP: the shots the doll can afford)
			v *= mini(4, w.sb(u, 0xE) / ap)
			if v > best[2]:
				best = [slot, o, v, how]
	return best


func return_fire(b, u: int) -> float:
	## the share of u's condition the reactions to its shot take, on average: each
	## reaction candidate (Sight.reaction_candidates) fires with 0x80's chance (80% for
	## a shot, Move.ai_reactions) its reaction weapon (Move.reaction_weapon)
	var w = b.w
	var loss := 0.0
	for r in Sight.reaction_candidates(w, u, b.alert, w.units.size() / 55):
		var slot: int = Move.reaction_weapon(w, r, u)
		if slot == -1:
			continue
		var p := 1.0 if w.ub(r, 0xD) < 40 else 0.8
		loss += p * hit_pct(w, r, u, slot, 5) / 100.0 * dmg_mean(w, r, slot, u, 5)
	return loss / maxi(1, w.ub(u, 0xD))


func cover_at(w, u: int, h: Vector2i) -> int:
	## the hit chance's cover term for this unit at h (Fire.hit_terms, not concealed)
	return w.terrain[608 + 16 * (5 + w.unit_class(u)) + w.terrain[w.layer(w.T, h.x, h.y)]]


var _ranges := {}

func threat_at(b, h: Vector2i, foes: Array) -> float:
	## the spotted enemies that reach h: in range now (1.0), a step or two short (0.5)
	var w = b.w
	var t := 0.0
	for o in foes:
		if not _ranges.has(o):
			_ranges[o] = Ai.ai_longest_range(w, o)
		var r: int = _ranges[o]
		if r <= 0:
			continue
		var q: Vector2i = w.pos(o)
		var d: int = w.hexdist(h.x, h.y, q.x, q.y)
		if d <= r:
			t += 1.0
		elif d <= r + 2:
			t += 0.5
	return t


func reach_value(b, u: int, h: Vector2i, ap_left: int, foes: Array) -> float:
	## from h with ap_left: the best shot's rough value (range only, no sight line)
	var w = b.w
	var mode: int = b.FIRE_MODES["fire"]
	var best := 0.0
	for slot in 4:
		if w.launcher_id(u, slot) == -1:
			continue
		var ap: int = Move.fire_ap(w, u, slot, mode)
		var r: int = w.weapon_range(u, slot)
		if ap <= 0 or ap > ap_left or r <= 0 or Move.final_attack(w, u, slot, false) == 0:
			continue
		for o in foes:
			if w.unit_class(o) >= 2:
				continue
			var q: Vector2i = w.pos(o)
			if w.hexdist(h.x, h.y, q.x, q.y) <= r:
				best = maxf(best, shot_value(w, u, slot, o, mode) * mini(4, ap_left / ap))
	return best


func doll_spread(b, u: int, h: Vector2i) -> int:
	## hexes from h to the nearest other doll beyond 4 (the squad keeps together)
	var w = b.w
	var nd := 99
	for k in own_units(b):
		if k != u:
			var q: Vector2i = w.pos(k)
			nd = mini(nd, w.hexdist(h.x, h.y, q.x, q.y))
	return 0 if nd == 99 else maxi(0, nd - 4)


func shot_from(b, u: int, h: Vector2i, ap: int, foes: Array) -> float:
	## best_shot's value with the doll on h and ap left: the real sight lines and ranges
	## (its place and AP set for the look, then put back; the player's phase, nothing else runs)
	var w = b.w
	var keep := [w.ub(u, 9), w.ub(u, 10), w.ub(u, 0xE)]
	w.setb(u, 9, h.x)
	w.setb(u, 10, h.y)
	w.setb(u, 0xE, ap)
	var v: float = best_shot(b, u, foes)[2]
	w.setb(u, 9, keep[0])
	w.setb(u, 10, keep[1])
	w.setb(u, 0xE, keep[2])
	return v


func pick_tough(b, u: int, foes: Array, goal: Vector2i) -> Vector2i:
	## AUTOPLAY_TOUGH's hex: nothing hurts the doll, so the one with the best real shot, the
	## way to the goal as the second thought; no shot anywhere: the way alone
	var w = b.w
	var at: Vector2i = w.pos(u)
	if b.mm == null:
		return at
	var ap: int = w.sb(u, 0xE)
	var way: PackedInt32Array = path_field(b, u, goal) if goal.x >= 0 and w.unit_class(u) == 0 else PackedInt32Array()
	var go := func(h: Vector2i, cost: int) -> float:
		var v := -0.05 * cost
		if goal.x < 0:
			return v
		if not way.is_empty() and way[h.x + 72 * h.y] < (1 << 29):
			return v - 0.7 * way[h.x + 72 * h.y]
		return v - 2.0 * w.hexdist(h.x, h.y, goal.x, goal.y)
	var near := []                          # [rough score, hex, cost]
	var best := at
	var bs: float = go.call(at, 0)
	for d in [at] + Array(b.move_dests):
		var h: Vector2i = d
		var c: int = 0 if h == at else b.mm.cell(h.x, h.y)
		if c < 0 or c == 0xFF:
			continue
		var g: float = go.call(h, c)
		if g > bs + 0.01:
			bs = g
			best = h
		var r := reach_value(b, u, h, ap - c, foes)
		if r > 0.0 or foes.any(func(o): return w.unit_class(o) >= 2):
			near.append([60.0 * r + g, h, c])
	near.sort_custom(func(a, z): return a[0] > z[0])
	# (the hexes the nearest ground foes see, tried first: a sight line mostly goes both ways)
	var ground := foes.filter(func(o): return w.unit_class(o) < 2)
	ground.sort_custom(func(a, z): return w.hexdist(at.x, at.y, w.pos(a).x, w.pos(a).y) < w.hexdist(at.x, at.y, w.pos(z).x, w.pos(z).y))
	var maps := ground.slice(0, 5).map(func(o): return Sight.search_map(w, w.pos(o).x, w.pos(o).y, 16, 1))
	var seen := near.filter(func(e): return maps.any(func(m): return m != null and m.cell(e[1].x, e[1].y) == 1))
	var fs := -INF
	for e in (seen.slice(0, 8) + near.slice(0, 4)):
		var v := shot_from(b, u, e[1], ap - e[2], foes)
		if v > 0.0 and 60.0 * v + go.call(e[1], e[2]) > fs:
			fs = 60.0 * v + go.call(e[1], e[2])
			best = e[1]
	return best


func pick_hex(b, u: int, foes: Array, retreat: bool, goal: Vector2i) -> Vector2i:
	## the destination with the best score among the move map's (the doll's own hex
	## included): a shot to take from there, little threat, good cover, the squad close,
	## the goal nearer; pulling back: threat and cover only
	var w = b.w
	var at: Vector2i = w.pos(u)
	var ap: int = w.sb(u, 0xE)
	if TOUGH:
		return pick_tough(b, u, foes, goal)
	if not style.is_empty():
		return pick_style(b, u, foes, retreat, goal)
	var score := func(h: Vector2i, cost: int) -> float:
		var thr := threat_at(b, h, foes)
		var cov := cover_at(w, u, h)
		if retreat:
			return -40.0 * thr + 2.0 * cov - 0.2 * cost
		var s := 60.0 * reach_value(b, u, h, ap - cost, foes) - 15.0 * thr + 1.5 * cov - 3.0 * doll_spread(b, u, h)
		if goal.x >= 0:
			s -= 2.0 * w.hexdist(h.x, h.y, goal.x, goal.y)
		return s
	var best := at
	var bs: float = score.call(at, 0)
	if b.mm == null:
		return at
	for d in b.move_dests:
		var h: Vector2i = d
		var c: int = b.mm.cell(h.x, h.y)
		if c < 0 or c == 0xFF:
			continue
		var s: float = score.call(h, c)
		if s > bs + 0.01:
			bs = s
			best = h
	return best


func conceal(b, u: int, why: String) -> bool:
	var w = b.w
	if w.ub(u, 0) & 0x20 or w.sb(u, 0xE) < 6 or TOUGH:
		return false
	if not await open_menu(b, u):
		return false
	say("  unit %d conceals itself (%s, AP %d)" % [u, why, w.sb(u, 0xE)])
	await click_item(command_window(), 9)
	# (its question, 0x1B0 at the cursor, comes after the menu closes: answered here, or it
	# stays over the map and takes the next unit's click)
	await answer_question(b, "conceal")
	await settle_action(b, u)
	return true


var searched := {}               # the dolls that searched this turn (cleared each player phase)

func search(b, u: int) -> bool:
	## 索敵 (entry 8, 8 AP, 4 with the recon skill): everything the doll sees within its recon
	## range is spotted, and its movement mode set to search (+4 |= 0x30), so the turn's
	## recon pass spots in full too (RULES 5.6 / 5.7); once a turn a doll
	var w = b.w
	# (the mode stays till the doll's next move: once careful (2) or search (3), the recon
	# pass already spots in full (Action.step_search), and a search in the turn rarely adds)
	if searched.has(u) or w.sb(u, 0xE) < Action.search_cost(w, u) or (w.ub(u, 4) >> 4) & 3 >= 2:
		return false
	searched[u] = true
	if not await open_menu(b, u):
		return false
	var before := spotted_enemies(b).size()
	await click_item(command_window(), 8)
	await answer_question(b, "search")
	await settle_action(b, u)
	say("  unit %d searches (recon %d): spotted %d -> %d" % [u, w.umachine(u, 7),
		before, spotted_enemies(b).size()])
	return true


var supported := false           # the support called this turn (cleared each player phase)

func strike_hex(b, only_units: bool) -> Vector2i:
	## the spotted enemy (a ground unit) with the most other spotted enemies within 2 hexes,
	## none of the squad within 3 (a strike's blast)
	var w = b.w
	var foes := spotted_enemies(b).filter(func(o): return w.unit_class(o) < 2)
	var best := Vector2i(-1, -1)
	var bn := 0
	for o in foes:
		var h: Vector2i = w.pos(o)
		var near_own := false
		for k in own_units(b):
			var q: Vector2i = w.pos(k)
			if w.hexdist(h.x, h.y, q.x, q.y) <= 3:
				near_own = true
		if near_own:
			continue
		var n := 0
		for o2 in foes:
			var q2: Vector2i = w.pos(o2)
			if w.hexdist(h.x, h.y, q2.x, q2.y) <= 2:
				n += 1
		if n > bn:
			bn = n
			best = h
	return best


func gone(gw) -> bool:
	## the window answered (closed): its choice blinks first
	if not is_instance_valid(gw):
		return true
	var id: int = gw.get_instance_id()          # (the window may be freed while this waits)
	return await until(func():
		var g = instance_from_id(id)
		return g == null or not g.is_inside_tree() or not g.is_visible_in_tree(), 120)


func call_support(b, u: int) -> bool:
	## 支援要請 (entry 6, 12 AP a order; Strike.support_request): each support member on
	## call (its row's state 0, or 2 after the 0x1C2 prompt) sent with its first slot the game
	## takes (cb_slot_rows) onto strike_hex, until the doll's AP or the members run out
	var w = b.w
	var cost := Strike.support_cost(w, u)
	if supported or w.sb(u, 0xE) < cost:
		return false
	var rows: Array = Strike.support_units(w)
	if not rows.any(func(r): return r[1] != 1):
		return false
	var target := strike_hex(b, false)
	if target.x < 0:
		return false
	supported = true
	if not await open_menu(b, u):
		return false
	await click_item(command_window(), 6)
	# (the request runs on a worker thread: busy once it starts)
	await until(func(): return b.busy or b.waiting_on != "", 120)
	var used := {}
	var stage := "unit"
	var k := -1
	var orders := 0
	for step in 40:
		if not await until(func(): return b.waiting_on != "" or not b.busy, 600):
			break
		if not b.busy:
			break
		await frames(4)
		var gw = null
		for x in windows():
			if not x._all_regions.is_empty() and x.role != "command":
				gw = x
		match b.waiting_on:
			"_open_table":
				if gw == null:
					continue
				if stage == "unit":
					rows = Strike.support_units(w)
					var i := -1
					for j in rows.size():
						if rows[j][1] != 1 and not used.has(rows[j][0]):
							i = j
							break
					if i < 0 or w.sb(u, 0xE) < cost:
						await click_centre(gw, MOUSE_BUTTON_RIGHT)      # (no one more: done)
						continue
					k = rows[i][0]
					used[k] = true
					await click_item(gw, i)
					if not await gone(gw):
						say("  unit %d: support row %d not taken: cancelled" % [u, i])
						await click_centre(gw, MOUSE_BUTTON_RIGHT)
						break
					stage = "slot"
				else:
					var srows: Array = b.cb_slot_rows(k, Ai.unit_group(w, k), -1)
					var s := -1
					for j in srows.size():
						if not srows[j].refused:
							s = j
							break
					if s < 0:
						await click_centre(gw, MOUSE_BUTTON_RIGHT)
						stage = "unit"
						continue
					await click_item(gw, s)
					if not await gone(gw):
						say("  unit %d: slot %d of unit %d not taken: cancelled" % [u, s, k])
						await click_centre(gw, MOUSE_BUTTON_RIGHT)
						stage = "unit"
						continue
					stage = "hex"
			"_open_choice":
				if gw != null:
					await click_item(gw, 0)                            # (yes: 0x1C2, 0x201 / 0x202)
					await gone(gw)
			"_open_map_click":
				var h := target
				if not b.hex_pick.is_empty() and not (b.hex_pick[0] is String) and not h in b.hex_pick:
					h = b.hex_pick[0]
				say("  unit %d calls support: unit %d strikes (%d, %d)" % [u, k, h.x, h.y])
				await click(await map_point(b, h))
				await until(func(): return b.waiting_on != "_open_map_click", 90)
				orders += 1
				stage = "unit"
	await until(func(): return not b.busy, 600)
	say("  unit %d: %d support order(s), AP %d left" % [u, orders, w.sb(u, 0xE)])
	return orders > 0


func spared(b, o: int) -> bool:
	## PD2 6: a trailer not inspected yet, neither shot, run over nor caught in a blast
	return int(b.script_no) == 6 and str(b.campaign) == "pd2" and o >= 0x2A and o < 0x32 and not b.w.ub(o, 0) & 2


func out_of_rounds(w, u: int) -> bool:
	for slot in 4:
		if w.launcher_id(u, slot) != -1 and w.slot_count(u, slot) > 0:
			return false
	return true


func act(b, u: int, hold := false) -> void:
	## the best shot from where it stands (focus on damaged targets); hurt: pull back to
	## cover; else to the best hex (a shot from there, low threat, cover, the squad close),
	## and concealed when it stays
	var w = b.w
	var targets := spotted_enemies(b)
	if int(b.script_no) == 8:
		# (mission 8: units 40-45 first)
		targets.sort_custom(func(a, c): return (a >= 40 and a < 46) and not (c >= 40 and c < 46))
	var by := []
	if int(b.script_no) == 6:
		# (mission 6: the trailers (units 42-49) are to be inspected, not shot)
		targets = targets.filter(func(o): return not spared(b, o))
		by = targets.filter(func(o): return o >= 0x2A and o < 0x32 and w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(o).x, w.pos(o).y) <= 2)
		if m06_still and by.is_empty() and out_of_rounds(w, u):
			# (the campaign's three dolls ran out of rounds and stood 110 turns before an escort
			# on the bridge: what is next to it is cleared in melee)
			by = targets.filter(func(o): return w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(o).x, w.pos(o).y) == 1)
		if m06_still and not by.is_empty():
			targets = by                        # (an inspected one next to it: out of the way)
	if int(b.script_no) == 13 and not w.ds8(0x50AD6E) & 1:
		targets = targets.filter(func(o): return not o in [0x2E, 0x2F])
	var hurt: bool = w.ub(u, 0xD) <= RETREAT_COND
	if await reload(b, u):
		return                                          # (again: the outer loop, with AP left)
	if targets.is_empty() and await search(b, u):
		return                                          # (again: the outer loop, with AP left)
	if not targets.is_empty() and await call_support(b, u):
		return
	var no_shot := false
	if not targets.is_empty() and not (hurt and threat_at(b, w.pos(u), targets) > 0):
		var bs := [-1, -1, 0.0]
		if int(b.script_no) == 8:
			# (mission 8: units 40-45 first)
			bs = best_shot(b, u, targets.filter(func(o): return o >= 40 and o < 46))
		if int(b.script_no) == 13 and 0x2F in targets:
			# (DASH chunk 2: the stolen X4S first)
			bs = best_shot(b, u, [0x2F])
		if bs[0] < 0:
			bs = best_shot(b, u, targets)
		if bs[0] < 0:
			say("  unit %d: no shot worth taking at %d spotted (%s)" % [u, targets.size(), str(shot_why)])
			no_shot = true
		if bs[0] >= 0:
			if await try_fire(b, u, [bs[1]], bs[0], bs[3]):
				return
			await to_idle(b)
	if not targets.is_empty() and (not hold or (no_shot and TOUGH and not by.is_empty())):
		# (enemies in sight: the best hex)
		if not await open_menu(b, u):
			return
		# (慎重, careful: slower, but each step and the turn's recon pass spot everything the
		# doll sees (RULES 5.6 / 5.7): an enemy in sight is near)
		await click_item(command_window(), 0 if TOUGH else style.get("pace", 2))
		await until(func(): return b.mode == "move", 120)
		var goal: Vector2i = adv_goal[u] if adv_goal.has(u) else goal_of(b, u)
		var last := not TOUGH and last_prey(b, u)
		if (TOUGH or last) and no_shot and b.mode == "move":
			# (no shot from here, its magazines spent or no sight line: a step onto a unit next
			# to it is the melee (0x424490), which wants no round; else on towards one)
			var foe := Vector2i(-1, -1)
			for d in b.move_dests:
				var o: int = w.O[d.x + 72 * d.y] - 1
				if o != -1 and w.is_enemy(o) and w.hexdist(d.x, d.y, w.pos(u).x, w.pos(u).y) == 1 and not spared(b, o) and (not last or hunted(b, o)) and (not hold or (o in by and w.sb(u, 0xE) >= 14)):
					# (holding: the winner steps into the hex, so with the AP to step back)
					foe = d
					if hunted(b, o):
						break
			if foe.x >= 0:
				say("  unit %d (AP %d) attacks (%d, %d) in melee" % [u, w.sb(u, 0xE), foe.x, foe.y])
				await click(await map_point(b, foe))
				await frames(6)
				await answer_question(b, "move")
				await settle_action(b, u)
				return
			if hold:
				await to_idle(b)
				await conceal(b, u, "holding its ground")
				return
			if last or out_of_rounds(w, u):
				var prey := nearest_enemy(b, u)
				if prey.x >= 0:
					await to_idle(b)
					say("  unit %d (AP %d) has no round left: into melee, towards (%d, %d)" % [u, w.sb(u, 0xE), prey.x, prey.y])
					enemy_goal = false
					await try_move(b, u, prey)
					return
		var h: Vector2i = pick_hex(b, u, targets, hurt, goal) if b.mode == "move" else w.pos(u)
		if h == w.pos(u) and no_shot and not hurt and w.sb(u, 0xE) >= 10:
			# (no shot at anything in sight and nothing better near: on toward the enemy.
			# PD2 5's squad stayed 36 turns concealed before one target it could not hit)
			# (not toward the ones in sight it cannot hit: PD2 5's helicopter drew the squad)
			var on := nearest_enemy(b, u, targets)
			if on.x >= 0:
				await to_idle(b)
				say("  unit %d (AP %d) heads on for the nearest enemy %s: no shot from here" % [u, w.sb(u, 0xE), on])
				await try_move(b, u, on)
				return
		if h == w.pos(u):
			await to_idle(b)
			await conceal(b, u, "pulled back" if hurt else "its hex is the best")
			return
		say("  unit %d %s (%d, %d) -> (%d, %d): threat %.1f -> %.1f, cover %d -> %d" % [u, "pulls back" if hurt else "moves",
			w.pos(u).x, w.pos(u).y, h.x, h.y, threat_at(b, w.pos(u), targets), threat_at(b, h, targets), cover_at(w, u, w.pos(u)), cover_at(w, u, h)])
		await click(await map_point(b, h))
		await frames(6)
		await answer_question(b, "move")
		await settle_action(b, u)
		return
	if hold:
		# (holding: concealed (entry 9, 6 AP, 3 with the skill), which doubles its cover and
		# its hiding; firing again gives it away)
		if await search(b, u):
			return
		if await conceal(b, u, "holding its ground"):
			return
		say("  unit %d holds its ground" % u)
		return
	var goal := goal_of(b, u)
	enemy_goal = goal.x >= 0
	var why := "the nearest enemy"
	if not style.is_empty() and not s_kill(b) and goal.x >= 0 and goal != nearest_enemy(b, u):
		enemy_goal = false
		if w.hexdist(w.pos(u).x, w.pos(u).y, goal.x, goal.y) <= 2:
			await conceal(b, u, "by the squad's task")
			return
		say("  unit %d (AP %d) goes along to %s" % [u, w.sb(u, 0xE), goal])
		await try_move(b, u, goal, 2)
		return
	if goal.x < 0:
		goal = marked_hex(b, u)
		why = "a target mark"
	if goal.x < 0:
		goal = Vector2i(35, 35)
		why = "the map's centre"
	say("  unit %d (AP %d) heads for %s %s" % [u, w.sb(u, 0xE), why, goal])
	await try_move(b, u, goal)


func marked_hex(b, u: int) -> Vector2i:
	var w = b.w
	var p: Vector2i = w.pos(u)
	var best := Vector2i(-1, -1)
	var bd := 1 << 30
	for y in range(1, 71):
		for x in range(1, 71):
			if w.on_map(x, y) and MissionScripts.target_mark_at(w, x, y):
				var d: int = w.hexdist(p.x, p.y, x, y)
				if d < bd and d > 0:
					bd = d
					best = Vector2i(x, y)
	return best


func try_fire(b, u: int, targets: Array, want_slot := -1, how := "fire") -> bool:
	if not await open_menu(b, u):
		return false
	await click_item(command_window(), 5 if how == "aa" else 3)     # 射撃 (normal fire), 対空 (at aircraft)
	await until(func(): return command_window() == null, 60)
	# the weapon picker: its first row
	var got := await until(func(): return b.mode == how or windows().any(func(g): return g.role == "weapon"), 120)
	if not got:
		return false
	var ok: Array = Action.weapon_choices(b.w, u, b.FIRE_MODES[how], 0)
	var slot := -1
	# (a slot the game would not refuse on a target: an aircraft takes no direct fire in
	# this mode, Action.fire_check's 0x1AA)
	for k in ok:
		if int(k) >= 4:
			continue
		if slot < 0:
			slot = int(k)
		var fits := false
		for o in targets:
			var h0: Vector2i = b.w.pos(o)
			if Action.fire_check(b.w, u, int(k), b.FIRE_MODES[how], h0.x, h0.y)[0] != Action.FIRE_REFUSED:
				fits = true
				break
		if fits:
			slot = int(k)
			break
	if want_slot >= 0 and want_slot in ok.map(func(x): return int(x)):
		slot = want_slot
	for gw in windows():
		if gw.role == "weapon":
			if slot < 0:
				say("  unit %d: no slot to fire (%s): the picker cancelled" % [u, str(ok)])
				await click_centre(gw, MOUSE_BUTTON_RIGHT)
				return false
			say("  unit %d: weapon slot %d" % [u, slot])
			await click_region(gw, gw._all_regions[slot])
			break
	await until(func(): return b.mode == how and b.fire_map != null, 120)
	if b.fire_map == null:
		return false
	for o in targets:
		var h: Vector2i = b.w.pos(o)
		if b.fire_map.cell(h.x, h.y) == 1 and Action.fire_check(b.w, u, slot, b.FIRE_MODES[how], h.x, h.y)[0] != Action.FIRE_REFUSED:
			say("  unit %d fires at %d (%d, %d)" % [u, o, h.x, h.y])
			await click(await map_point(b, h))
			await frames(6)
			# its question (0x1AD / 0x1AC): execute
			await answer_question(b, "fire")
			await settle_action(b, u)
			return true
	say("  unit %d: no spotted enemy in its target map" % u)
	return false


func question(b):
	## the confirmation up (a window of two or more regions, not the command menu)
	for gw in windows():
		if gw.role != "command" and gw._all_regions.size() >= 2 and not gw._waiting:
			return gw
	return null


func answer_question(b, what: String) -> void:
	## its first answer (移動 / 射撃 ...)
	await until(func(): return question(b) != null or b.busy, 120)
	var q = question(b)
	if q != null:
		say("  %s: %s" % [what, str(labels(q)) if not q.items.is_empty() else "%d regions" % q._all_regions.size()])
		await click_item(q, 0)
		await settle(q)
	else:
		say("  %s: no question came (busy %s, mode '%s')" % [what, b.busy, b.mode])


func try_move(b, u: int, goal: Vector2i, keep_at := -1) -> void:
	if not await open_menu(b, u):
		say("  unit %d: no command menu" % u)
		return
	await click_item(command_window(), 0 if TOUGH else style.get("pace", 1))     # 高速 (fast: half the AP; its poorer cover costs a tough squad nothing), 通常 (normal)
	await until(func(): return b.mode == "move", 120)
	if b.mode != "move" or b.move_dests.is_empty():
		say("  unit %d: no move (mode '%s', %d destinations)" % [u, b.mode, b.move_dests.size()])
		if b.mode == "move":
			stranded[u] = turns                 # (DASH 17: the tide round it)
		return
	var w = b.w
	if not style.is_empty() and style.n != "rush" and not last_prey(b, u) and not (goal.x >= 0 and clear_way(b, u)):
		# (the way there, the danger on it weighed)
		var h: Vector2i = pick_style(b, u, spotted_enemies(b), false, goal)
		if h == w.pos(u):
			await to_idle(b)
			await conceal(b, u, "no better hex on its way")
			return
		say("  unit %d moves %s -> %s, towards %s (danger %.1f)" % [u, w.pos(u), h, goal, danger_at(b, h, s_foes(w))])
		await click(await map_point(b, h))
		await frames(6)
		await answer_question(b, "move")
		await settle_action(b, u)
		return
	if keep_at >= 0:
		# (an objective: the reachable hex with the cheapest way left to the goal, or one at
		# keep_at hexes from it)
		var field := path_field(b, u, goal)
		var at: Vector2i = w.pos(u)
		var pick: Vector2i = at
		var pd: int = field[at.x + 72 * at.y]
		for dd in b.move_dests:
			var hh: Vector2i = dd
			if spared(b, w.O[hh.x + 72 * hh.y] - 1):
				continue
			# (next to it: the one with the least AP spent)
			var v: int = b.mm.cell(hh.x, hh.y) - 1000 if keep_at > 0 and w.hexdist(hh.x, hh.y, goal.x, goal.y) == keep_at else field[hh.x + 72 * hh.y]
			if v < pd:
				pd = v
				pick = hh
		if pick != at:
			say("  unit %d moves (%d, %d) -> (%d, %d) on its way to (%d, %d) (%d AP left on the way)" % [u, at.x, at.y,
				pick.x, pick.y, goal.x, goal.y, pd])
			await click(await map_point(b, pick))
			await frames(6)
			await answer_question(b, "move")
			await settle_action(b, u)
			say("  unit %d now at (%d, %d), AP %d" % [u, w.pos(u).x, w.pos(u).y, w.sb(u, 0xE)])
			return
		if field[at.x + 72 * at.y] >= (1 << 29):
			var gi: int = goal.x + 72 * goal.y
			var cat: int = w.umachine(u, 0) & 15
			var near := []
			for d in 6:
				var a: Vector2i = MissionScripts.hex_step(goal.x, goal.y, d)
				var ai: int = a.x + 72 * a.y
				near.append([a.x, a.y, w.terrain[Move.S_MOVE_ROWS + 16 * cat + w.terrain[w.T[ai]]], Pd2World.s8(w.H[ai])])
			say("  unit %d: no way to (%d, %d) on the map's terrain (cat %d, type %d; the goal: cost %d, H %d, T %d; around %s): as an enemy goal" % [
				u, goal.x, goal.y, cat, Move.move_type(w, u), w.terrain[Move.S_MOVE_ROWS + 16 * cat + w.terrain[w.T[gi]]],
				Pd2World.s8(w.H[gi]), w.T[gi], str(near)])
		else:
			say("  unit %d: no reachable hex nearer (%d, %d) this turn" % [u, goal.x, goal.y])
			way_shut[u] = turns
			# (the way's next hexes: terrain cost, height, flag, who stands there, the move map)
			var line := []
			var on: Vector2i = at
			for n in 6:
				var nx := on
				for d in 6:
					var a: Vector2i = MissionScripts.hex_step(on.x, on.y, d)
					if w.on_map(a.x, a.y) and field[a.x + 72 * a.y] < field[nx.x + 72 * nx.y] and absi(Pd2World.s8(w.H[a.x + 72 * a.y]) - Pd2World.s8(w.H[on.x + 72 * on.y])) <= 1:
						nx = a
				if nx == on:
					break
				on = nx
				var g: int = on.x + 72 * on.y
				line.append("(%d,%d) c%d H%d F%x O%d m%d" % [on.x, on.y, w.terrain[Move.S_MOVE_ROWS + 16 * (w.umachine(u, 0) & 15) + w.terrain[w.T[g]]],
					Pd2World.s8(w.H[g]), w.F[g], w.O[g] - 1, b.mm.cell(on.x, on.y)])
			say("    shut: H%d, then %s" % [Pd2World.s8(w.H[at.x + 72 * at.y]), "; ".join(line)])
			await to_idle(b)
			return
	# (towards an enemy: to about three hexes from it, not into it; one not spotted, to the
	# next hex: a doll in normal mode sees 2 hexes, and three off it never saw PD2 5's or
	# 8's, holding 40 turns with no shot)
	var keep := keep_at if keep_at >= 0 else (0 if not enemy_goal else
			(3 if spotted_enemies(b).any(func(o): return w.pos(o) == goal) else 1))
	var best: Vector2i = w.pos(u)
	# (by the way's cost where the ground has one: the straight line stops at cliffs and water)
	var way: PackedInt32Array = path_field(b, u, goal) if w.unit_class(u) == 0 else PackedInt32Array()
	if not way.is_empty() and way[best.x + 72 * best.y] >= (1 << 29):
		way = PackedInt32Array()
	var left := func(h: Vector2i) -> int:
		var hd: int = w.hexdist(h.x, h.y, goal.x, goal.y)
		if way.is_empty() or hd <= keep:
			return absi(hd - keep)
		return way[h.x + 72 * h.y]
	var bd: int = left.call(best)
	for d in b.move_dests:
		var h: Vector2i = d
		if spared(b, w.O[h.x + 72 * h.y] - 1):
			continue
		var dd: int = left.call(h)
		if dd < bd:
			bd = dd
			best = h
	if best == w.pos(u) and enemy_goal and bd == 0:
		say("  unit %d holds at %d hexes from (%d, %d)" % [u, keep, goal.x, goal.y])
		return
	if best == w.pos(u):
		if int(b.script_no) == 6:
			await to_idle(b)
			return
		best = b.move_dests[rng.randi() % b.move_dests.size()]
		say("  unit %d: no destination nearer (%d, %d): a random one" % [u, goal.x, goal.y])
	say("  unit %d moves (%d, %d) -> (%d, %d), towards (%d, %d)" % [u, w.pos(u).x, w.pos(u).y, best.x, best.y, goal.x, goal.y])
	await click(await map_point(b, best))
	await frames(6)
	await answer_question(b, "move")                  # 移動 (move)
	await settle_action(b, u)
	say("  unit %d now at (%d, %d), AP %d" % [u, w.pos(u).x, w.pos(u).y, w.sb(u, 0xE)])


# --- the run -----------------------------------------------------------------------

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		MAX_TURNS = int(args[0])
	if args.size() > 1:
		MAX_MISSIONS = int(args[1])
	var start_at := args[2] if args.size() > 2 else ""      # "dash:0": that chunk's battle, no title
	rng.seed = 1
	await process_frame
	load("res://ui/battle.gd").windows_headless = true
	if OS.get_environment("AUTOPLAY_SEED") != "":
		load("res://ui/battle.gd").test_seed = int(OS.get_environment("AUTOPLAY_SEED"))
		load("res://core/world.gd").tough_rng.seed = int(OS.get_environment("AUTOPLAY_SEED"))
	DirAccess.make_dir_recursive_absolute(OUT)
	for f in DirAccess.get_files_at(OUT):
		if f.ends_with(".png"):
			DirAccess.remove_absolute(OUT + "/" + f)
	log_f = FileAccess.open(OUT + "/log.txt", FileAccess.WRITE)
	# (the game's saves in the driver's own folder, emptied: the player's are not touched)
	var save_files = load("res://ui/save_files.gd")
	save_files.DIR = OUT + "/saves"
	save_files.ADV_DIR = OUT + "/adv"
	save_files.all_scenarios = ROUTE.begins_with("scenario:")
	DirAccess.make_dir_recursive_absolute(OUT + "/saves")
	load("res://ui/battle.gd").clear_path = OUT + "/clearinf.bin"
	load("res://ui/battle.gd").debrief_trace_path = OS.get_environment("AUTOPLAY_DEBRIEFS")
	for f in DirAccess.get_files_at(OUT + "/saves"):
		DirAccess.remove_absolute(OUT + "/saves/" + f)
	var from := OS.get_environment("AUTOPLAY_SAVES")      # (saves to start with, e.g. a rescue's)
	if from != "":
		for f in DirAccess.get_files_at(from):
			DirAccess.copy_absolute(from.path_join(f), OUT + "/saves/" + f)
		if ROUTE == "rescue" and FileAccess.file_exists(OUT + "/saves/PD2REC01.BIN"):
			route_stage = 1
			started = true
			say("rescue: the saves of %s, the title's rescue mission" % from)
	var st = root.get_node_or_null("/root/Settings")
	if st:
		st.path = OUT + "/settings.cfg"
		st.pace = 2
		st.skip_logos = true
		st.music = 0
		st.sfx = 0
		st.auto_text = false
		st.language = "en"
		# AUTOPLAY_FIX=1: "Fix bugs" on; AUTOPLAY_RULES=dash / adv: the "Rules" option
		st.fix_bugs = OS.get_environment("AUTOPLAY_FIX") != ""
		st.rules = OS.get_environment("AUTOPLAY_RULES")
	say("autoplay: max %d turns a mission" % MAX_TURNS)
	var hb := Timer.new()
	hb.wait_time = 30.0
	hb.autostart = true
	hb.timeout.connect(func(): say("heartbeat: %s" % describe()))
	root.add_child(hb)
	if start_at != "":
		var b = load("res://ui/battle.tscn").instantiate()
		b.campaign = start_at.get_slice(":", 0)
		b.mission_index = int(start_at.get_slice(":", 1))
		root.add_child(b)
		current_scene = b
		started = true
		say("started at %s" % start_at)
	else:
		boot = load("res://ui/boot.tscn").instantiate()
		root.add_child(boot)
		current_scene = boot
	await frames(10)
	var t0 := Time.get_ticks_msec()
	while not done:
		var acted := await step()
		if acted:
			idle_frames = 0
			idle_ms = Time.get_ticks_msec()
			stuck_tries = 0
		else:
			idle_frames += 1
			await process_frame
			var ba = battle()
			if OS.get_environment("AUTOPLAY_AIR_SHOTS") != "" and ba != null and str(ba.waiting_on).contains("radar_air_anim") and air_shots < 24 and idle_frames % 4 == 0:
				air_shots += 1
				await shot("air_%02d" % air_shots)
			if idle_frames == FLIGHT_IDLE:
				# (the flight window waits for its click while the battle is busy: no window
				# shows it)
				var rv = find_one("radar_view.gd")
				if rv != null:
					say("  flight window: a click (%s)" % describe())
					await shot("flight_wait")
					await click_centre(rv)
		var anim: bool = battle() != null and str(battle().waiting_on).contains("radar_air_anim")
		if idle_frames > 1800 and anim:
			idle_frames = 0          # (the approach's air fights: about 70 s, not stuck)
		if idle_frames > 1800 and Time.get_ticks_msec() - battle_log_ms < 5000:
			# (the battle still logging: a long enemy phase (AUTOPLAY_TOUGH: every enemy firing
			# at dolls it cannot hurt, phases of minutes), not a stall)
			idle_frames = 0
		if idle_frames > 1800 and Time.get_ticks_msec() - idle_ms < 30000:
			idle_frames = FLIGHT_IDLE + 1
		if idle_frames > 1800:
			stuck_tries += 1
			idle_frames = 0
			idle_ms = Time.get_ticks_msec()
			say("STUCK (%d): %s" % [stuck_tries, describe()])
			await shot("stuck")
			if stuck_tries > int(OS.get_environment("AUTOPLAY_STUCK_MAX") if OS.get_environment("AUTOPLAY_STUCK_MAX") != "" else "3"):
				say("ABORT: stuck")
				break
			await click(Vector2(216, 200))
		if missions > MAX_MISSIONS:
			say("ABORT: more than %d missions" % MAX_MISSIONS)
			break
	for r in results:
		say("  %-10s %2d turn(s)  %s" % [r[0], r[1], r[2]])
	say("=== done in %.0f s: %d missions, %d forced wins, %d forced sorties, %d planned sorties" % [
		(Time.get_ticks_msec() - t0) / 1000.0, missions, forced, forced_sorties, harness_arms])
	quit(0)


func radar_view():
	var rv = find_one("radar_view.gd")
	if rv == null:
		for n in root.find_children("*", "Control", true, false):
			if _script_is(n, "radar_view.gd"):
				return n
	return rv


func describe() -> String:
	var b = battle()
	var t := "windows %s" % str(windows().filter(func(g): return not g._all_regions.is_empty() or g._waiting).map(
		func(g): return [g.role, g.items.size(), g._all_regions.size(), g._waiting, g.mouse_filter, g.global_position]))
	if b != null and b._fade_blocker != null and is_instance_valid(b._fade_blocker):
		t += "; fade cover %s (level %d)" % [b._fade_blocker.visible, b.fade_lvl]
	var rv = radar_view()
	if rv != null:
		var rw = rv.waiting()
		t += "; flight window visible %s, pick '%s', radio waiting %s" % [rv.is_visible_in_tree(), rv.pick,
			("'%s' visible %s at %s" % [wtext(rw), rw.is_visible_in_tree(), rw.global_position]) if rw != null else "no"]
	if b != null and b.w != null:
		t += "; battle %s script %d busy %s mode '%s' over %s hex_pick %d react %s" % [b.campaign, b.script_no,
			b.busy, b.mode, b.mission_over, b.hex_pick.size(), b.react_panel != null]
		t += " waiting on '%s'" % b.waiting_on
	return t


# --- the objectives ----------------------------------------------------------------
# Per mission (RULES.md 5.8's sections): which doll goes where and what it does there
# (the mission's command, entry 11; a charge, entry 7's pocket menu), when the dolls hold
# instead of advancing, and when the objective is done and the mission is withdrawn
# (撤退: the scripts' withdraw table 0x51F038 gives the end code from what was done).

const TRAILERS := [27, 28, 29, 30]   # (DASH 15: the trailers, the player's once called)
var obj_assign := {}             # unit -> [kind, hex] (kept from turn to turn)
var obj_done := {}               # "kind x y" -> true: an action done there (not again)
var obj_extra := []              # [["goto", hex, unit]]: a doll sent clear (off a charged bridge)
var m06_last := {}               # PD2 6: trailer -> its hex at the last turn's start
var m06_still := false                 # PD2 6: the convoy stands
var m06_step := {}               # PD2 6: trailer -> its move over the last turn
var m06_seen_turn := -1


func own_units(b) -> Array:
	var out := []
	for u in 40:
		if b.w.active(u) and not b.w.is_enemy(u) and b.w.sb(u, 9) > 0 and u in b.squad:
			out.append(u)
	return out


func static_pt(w, addr: int) -> Vector2i:
	return Vector2i(MissionScripts.static_s16(w, addr), MissionScripts.static_s16(w, addr + 2))


func charge_pocket(w, u: int) -> int:
	## the first pocket the pocket menu offers "set explosives" for, else -1
	for p in 12:
		if w.pocket_ammo(u, p) == -1:
			continue
		for e in Pockets.pocket_menu(w, u, p):
			if int(e[0]) == Pockets.SET:
				return p
	return -1


func charge_ap(w, u: int) -> int:
	## the AP of setting the charge pocket's explosives (its menu entry)
	var p := charge_pocket(w, u)
	if p == -1:
		return 0
	for e in Pockets.pocket_menu(w, u, p):
		if int(e[0]) == Pockets.SET:
			return int(e[1])
	return 0


func is_standable(w, h: Vector2i) -> bool:
	## a ground machine (category 0) can stand there (its move cost is not 0)
	var g: int = h.x + 72 * h.y
	return w.on_map(h.x, h.y) and w.H[g] != 0 and w.terrain[Move.S_MOVE_ROWS + w.terrain[w.T[g]]] != 0


func standable(w, hexes: Array) -> Vector2i:
	## the first of the hexes a ground machine can stand on
	for h in hexes:
		if is_standable(w, h):
			return h
	return hexes[0]


func edge_hex(b, u: int, col: int) -> Vector2i:
	## the hex of column col with the cheapest way from u (a ground machine standing there);
	## one its terrain keeps u's machine off is no exit (DASH 15's last trailer stood 40 turns
	## before (1, 40), which its wheels cannot enter, (1, 41) beside it open)
	var w = b.w
	var at: Vector2i = w.pos(u)
	var best := Vector2i(col, clampi(at.y, 1, 70))
	var bd := 1 << 30
	var air: bool = w.unit_class(u) != 0
	var way := PackedInt32Array() if air else path_field(b, u, at)
	var row: int = Move.S_MOVE_ROWS + 16 * (w.umachine(u, 0) & 15)
	for y in range(1, 71):
		var h := Vector2i(col, y)
		if not is_standable(w, h):
			continue
		var d: int = w.hexdist(at.x, at.y, col, y)
		if not air:
			d = (1 << 29) + d if w.terrain[row + w.terrain[w.T[col + 72 * y]]] == 0 else mini(way[col + 72 * y], (1 << 29) + d)
		if d < bd:
			bd = d
			best = h
	return best


func task_key(t: Array) -> String:
	if t[0] in ["near", "intercept"]:
		return "%s %d %d %d" % [t[0], t[1].x, t[1].y, t[2]]
	return "%s %d %d" % [t[0], t[1].x, t[1].y]


func aboard(b) -> bool:
	## a player's ground crew carried by a rescue carrier (+0x34 set: PD2 7's finder, DASH 22)
	var w = b.w
	for k in 40:
		if w.sb(k, 0x36) < 3 and w.ub(k, 0xD) != 0 and w.ub(k, 0x34) != 0xFF and w.unit_class(k) <= 1:
			return true
	return false


func m06_pairs(b, dolls: Array, left: Array) -> Dictionary:
	## doll -> trailer, as many as can be inspected with this turn's AP
	var w = b.w
	var can := []                           # per doll: its trailers
	for u in dolls:
		var up: Vector2i = w.pos(u)
		var way := path_field(b, u, up)
		var l := []
		for o in left:
			var q: Vector2i = w.pos(o)
			for d in 6:
				var a: Vector2i = MissionScripts.hex_step(q.x, q.y, d)
				if w.on_map(a.x, a.y) and (a == up or (w.O[a.x + 72 * a.y] == 0 and way[a.x + 72 * a.y] + 20 <= w.sb(u, 0xE))):
					l.append(o)
					break
		l.sort_custom(func(x, z): return w.hexdist(up.x, up.y, w.pos(x).x, w.pos(x).y) < w.hexdist(up.x, up.y, w.pos(z).x, w.pos(z).y))
		can.append(l)
	var best := [{}]
	var go := func(self_: Callable, i: int, cur: Dictionary) -> void:
		if cur.size() > best[0].size():
			best[0] = cur.duplicate()
		if i >= dolls.size() or cur.size() + dolls.size() - i <= best[0].size():
			return
		for o in can[i]:
			if not o in cur.values():
				cur[dolls[i]] = o
				self_.call(self_, i + 1, cur)
				cur.erase(dolls[i])
		self_.call(self_, i + 1, cur)
	go.call(go, 0, {})
	return best[0]


func obj_plan(b) -> Dictionary:
	## {"tasks": [[kind, hex], ..] still to do, "withdraw": the objective done, "hold": the
	## dolls hold their ground (they fire, they do not advance)}
	var w = b.w
	var tasks := []
	var withdraw := false
	var hold := false
	match int(b.script_no):
		1:   # indoor search on (47, 24) / (46, 24); the withdraw is 0x80
			if w.ds8(0x50AD7A) & 1:
				withdraw = true
			else:
				tasks.append(["cmd", standable(w, [Vector2i(47, 24), Vector2i(46, 24)])])
		3:   # the target on (0x33, 0x35); found, the withdraw's code is 0x80 (its finder alive)
			if w.ds8(0x50AD7A) & 1:
				withdraw = true
			else:
				tasks.append(["cmd", standable(w, [Vector2i(0x33, 0x35), Vector2i(0x34, 0x35)])])
		2:   # three charges on each bridge's six points (0x517F3C), blown at the turn's
			# question (0xA8: 爆破); both down (DS:0x50AD78 bits 6 / 7), the withdraw is 0x80
			if w.ds8(0x50AD78) & 0xC0 == 0xC0:
				withdraw = true
			# (the bridge nearer the squad first: the drop lands away from the enemy, which
			# put PD2 2's dolls by the south bridge (13, 53-58) while the north one (22, 16)
			# was their task, 13 turns through the enemy's line)
			var cen := Vector2.ZERO
			var own: Array = own_units(b)
			for u in own:
				cen += Vector2(w.pos(u))
			cen /= maxf(1.0, own.size())
			var order := [0, 1]
			if cen.distance_to(Vector2(static_pt(w, 0x517F3C + 24))) < cen.distance_to(Vector2(static_pt(w, 0x517F3C))):
				order = [1, 0]
			for br in order:
				if w.ds8(0x50AD78) & (0x40 << br):
					continue
				var nset := 0
				var free := []
				for i in 6:
					var st: int = w.ds8(0x50AD51 + 12 * br + 2 * i) & 15
					if st == 1:
						nset += 1
					elif st == 0:
						free.append(static_pt(w, 0x517F3C + 4 * (6 * br + i)))
				for i in maxi(0, 3 - nset):
					if i < free.size():
						tasks.append(["charge", free[i]])
		6:   # the trailers (units 42-49, +0 bit 1 inspected) from a hex next to each; all
			# eight (or none left), the withdraw (m06_end: 0x80 with all inspected)
			# (the trailers drive about 6 hexes a turn along their road: a doll chasing one
			# never ends its move next to it with the 20 AP; each doll waits on the road
			# ahead of its trailer, where the trailer's turns are seen to take it, and
			# inspects it when it stops next to the doll)
			var left := []
			for o in range(0x2A, 0x32):
				if w.active(o) and w.sb(o, 9) > 1 and w.sb(o, 9) < 0x45 and not w.ub(o, 0) & 2:
					left.append(o)
			if left.is_empty() or (w.ds8(0x50AD6F) & 15) >= 8:
				# (the result is set by a unit that leaves past column 0x44, or once the computer's
				# side is gone (m06_turn): the withdraw alone gives 0x82. Four inspected: 0x83)
				withdraw = not TOUGH or (w.ds8(0x50AD6F) & 15) < 4
				if not withdraw:
					m06_still = false       # (they fight their way out: two stood shut in for 80 turns)
					for u in own_units(b):
						tasks.append(["exit", Vector2i(70, 35), u])
					return {"tasks": tasks, "withdraw": false, "hold": false}
			if b.turn != m06_seen_turn:
				m06_seen_turn = b.turn
				# (the convoy held: most of its trailers where they were last turn)
				var same := left.filter(func(o): return m06_last.get(o, Vector2i.ZERO) == w.pos(o)).size()
				m06_still = same * 2 > left.size() and left.any(func(o): return w.pos(o).x > 4)
				for o in left:
					var q: Vector2i = w.pos(o)
					if m06_last.has(o) and q != m06_last[o]:
						m06_step[o] = q - m06_last[o]
					m06_last[o] = q
			var dolls: Array = own_units(b).filter(func(u): return w.unit_class(u) <= 1)
			# (this turn's inspections: the pairing of dolls and trailers within their AP (the
			# way next to it, then the 20) that inspects the most; the other dolls wait ahead)
			# (the first inspection raises the alert (DS:0x50AD76): the convoy goes from 6 hexes a
			# turn to 18, and queues at column 2 to leave. So the squad goes along with the four
			# leading ones, inspects them in one turn near column 26, and meets the others there)
			var quiet: bool = w.ds8(0x50AD76) & 1 == 0 and (w.ds8(0x50AD6F) & 15) == 0
			left.sort_custom(func(a, c): return w.pos(a).x < w.pos(c).x)
			var lead: Array = left.slice(0, dolls.size()) if TOUGH and quiet else left
			var pairs := m06_pairs(b, dolls, lead)
			if TOUGH and quiet and not lead.is_empty():
				var head: int = w.pos(lead[0]).x
				if head > 28 or (pairs.size() < dolls.size() and head > 13):
					pairs = {}
			var east: Array = left.filter(func(o): return w.pos(o).x > 36)
			if TOUGH and not east.is_empty():
				# (the road crosses a bridge (columns 33-38) three lanes wide: the squad stands
				# across it at column 36, inspects what stops against it, and shoots an inspected
				# trailer (act) so that the next moves up)
				var post := {}
				var lanes := [Vector2i(36, 35), Vector2i(36, 34), Vector2i(36, 36)]
				for h in lanes:
					var near := -1
					for u in dolls:
						if not post.has(u) and (near == -1 or w.hexdist(w.pos(u).x, w.pos(u).y, h.x, h.y) < w.hexdist(w.pos(near).x, w.pos(near).y, h.x, h.y)):
							near = u
					if near != -1:
						post[near] = h
				for u in post:
					var by := -1
					for o in left:
						if w.pos(u) == post[u] and w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(o).x, w.pos(o).y) == 1 and w.sb(u, 0xE) >= 20 \
								and not tasks.any(func(t): return t[0] == "cmd_near" and t[1] == w.pos(o)):
							by = o
					if by != -1:
						tasks.append(["cmd_near", w.pos(by), u])
					elif w.pos(u) != post[u]:
						tasks.append(["goto", post[u], u])
				# (the others go along the queue, to a trailer none of those stands next to)
				for u in dolls:
					if post.has(u):
						continue
					var by := -1
					for o in left:
						if tasks.any(func(t): return t[0] in ["cmd_near", "intercept"] and t[1] == w.pos(o)) \
								or post.keys().any(func(x): return w.hexdist(w.pos(x).x, w.pos(x).y, w.pos(o).x, w.pos(o).y) == 1):
							continue
						if by == -1 or w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(o).x, w.pos(o).y) < w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(by).x, w.pos(by).y):
							by = o
					if by != -1:
						tasks.append(["cmd_near" if w.sb(u, 0xE) >= 20 and w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(by).x, w.pos(by).y) == 1 else "intercept", w.pos(by), u])
				m06_still = true
				pairs = {}
				dolls = []
			elif TOUGH and m06_still:
				# (two dolls on the road hold the whole convoy: those next to a trailer stay and
				# inspect it; one inspected is shot (act), and the next moves up)
				pairs = {}
				for u in dolls:
					for o in left:
						if not pairs.has(u) and not o in pairs.values() and w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(o).x, w.pos(o).y) == 1:
							pairs[u] = o
				for u in pairs.keys():
					if w.sb(u, 0xE) < 20:
						tasks.append(["goto", w.pos(u), u])
						left.erase(pairs[u])
						dolls.erase(u)
						pairs.erase(u)
			for u in pairs:
				tasks.append(["cmd_near", w.pos(pairs[u]), u])
			left = left.filter(func(o): return not o in pairs.values())
			dolls = dolls.filter(func(u): return not pairs.has(u))
			left.sort_custom(func(a, c): return w.pos(a).x > w.pos(c).x)   # (the last ones first: the way ahead is longer)
			if TOUGH:
				# (the convoy keeps its step, six hexes a turn: each doll to the trailer whose
				# stop, n turns on, it reaches first, one a trailer; there with a turn's AP whole)
				var ways := []
				for u in dolls:
					var up: Vector2i = w.pos(u)
					var way := path_field(b, u, up)
					for o in (lead if quiet else left):
						for n in range(1, 10):
							var at: Vector2i = w.pos(o) + (Vector2i.ZERO if m06_still else m06_step.get(o, Vector2i(-6, 0)) if quiet else Vector2i(-18, 0)) * n
							if not quiet and not m06_still:
								at = Vector2i(maxi(at.x, 2), 35 if at.x < 6 else at.y)
							if at.x < 1:
								break
							var c := 1 << 29
							for d in 6:
								var a: Vector2i = MissionScripts.hex_step(at.x, at.y, d)
								if w.on_map(a.x, a.y):
									c = mini(c, way[a.x + 72 * a.y])
							if c <= w.sb(u, 0xE) + 24 * (n - 1):
								ways.append([n * 1000 + c, u, at, o])
								break
				ways.sort_custom(func(a, c): return a[0] < c[0])
				var used := {}
				for e in ways:
					if not used.has("u%d" % e[1]) and not used.has("o%d" % e[3]):
						used["u%d" % e[1]] = true
						used["o%d" % e[3]] = true
						tasks.append(["intercept", e[2], e[1]])
				dolls = []
			for i in dolls.size():
				if left.is_empty():
					break
				var u: int = dolls[i]
				var o: int = left[i % left.size()]
				var q: Vector2i = w.pos(o)
				var up: Vector2i = w.pos(u)
				var v: Vector2i = m06_step.get(o, Vector2i(-6, 0))
				var at := q + v
				for n in range(1, 8):
					at = q + v * n
					if at.x < 1 or w.hexdist(up.x, up.y, at.x, at.y) <= 5 * n:
						break
				at.x = clampi(at.x, 1, 70)
				tasks.append(["intercept", at, u])
		7:   # (RULES, Mission 7) ten search points (0x51A828) in two sets of five, the command
			# 人質捜索 15 AP (flags DS:0x50AD4E + 2 x byte 0x51A878 + j); the hostage is found on
			# the fifth point of the set not noted first (DS:0x50AD6E bits 6 / 7: the other's);
			# then the finder (DS:0x50AD6E bits 1-5, its crew) boards the rescue aircraft
			# (machine 0xC, group 12 landed) from within 2 hexes (機体放棄: DS:0x50AD6F bit 0);
			# the rescue's take-off then ends it (0x80 before turn 20)
			var f: int = w.ds8(0x50AD6E)
			if not f & 1:
				var sets := [0, 1] if not f & 0xC0 else ([1] if f & 0x40 else [0])
				for st in sets:
					for j in 5:
						var i: int = 5 * st + j
						if not w.mem8(0x50AD4E + 2 * w.mem8(0x51A878 + i)) & 1:
							tasks.append(["cmd", static_pt(w, 0x51A828 + 4 * i)])
			elif not w.ds8(0x50AD6F) & 1:
				var finder := -1
				for u in own_units(b):
					if w.ub(u, 0xB) & 0x1F == (f >> 1) & 0x1F:
						finder = u
				var vtol := -1
				for o in 254:
					if w.active(o) and w.sb(o, 0xC) == 0xC:
						vtol = o
				if finder != -1 and vtol != -1:
					tasks.append(["cmd_near", w.pos(vtol), finder])
		9:   # (RULES, Mission 9) the four test shafts (DS:0x51AFD0) checked by the command
			# (坑内確認 25 AP; DS:0x50AD70 + 2 i bit 0); then the enemy cleared: it ends when
			# either side has none on the map (0x80 with both)
			for i in 4:
				if not w.ds8(0x50AD70 + 2 * i) & 1:
					tasks.append(["cmd", static_pt(w, 0x51AFD0 + 4 * i)])
		10:  # (RULES, Mission 10) the control room (0x24, 0x29): the command (状態確認 30 AP)
			# ends it with 0x80. The room's ground pocket opens to the squad's area only with
			# sites 2-5 and 7-10 blown (their 14 hexes' T / H, 0x51B3E0; the smallest set
			# found by a reachability search over the sites' hexes): a charge on one of each
			# site's six points (0x51B200 + 0x30 (n - 1)) first, a site at a time (flags
			# DS:0x50AD50 + 2 (n - 1))
			var open := true
			for n in [2, 3, 4, 5, 7, 8, 9, 10]:
				if w.ds8(0x50AD50 + 2 * (n - 1)) & 1:
					continue
				open = false
				var pts := []
				for k in 6:
					pts.append(static_pt(w, 0x51B200 + 0x30 * (n - 1) + 4 * k))
				tasks.append(["charge", nearest_point(b, pts)])
			if open:
				tasks.append(["cmd", Vector2i(0x24, 0x29)])
		19:  # (RULES, DASH mission 8) the survey (調査: 0xC9, 詳しく 15 AP) on the sixteen points
			# (0x51D7B8; point 0 is building 1's too): a building's find at full progress (DS:
			# 0x50AD4E + 2 i bit 6) moves the story step (DS:0x50AD6E bits 1-5) on; buildings
			# 1-6 first (the finds), then the rest; a blown one (bit 0) left. At step 6 every
			# doll leaves by column 1 (0xAA, yes): the end is 0x80 at step 6
			if (w.ds8(0x50AD6E) >> 1) & 0x1F >= 6:
				for u in own_units(b):
					if w.unit_class(u) <= 1:
						tasks.append(["exit", Vector2i(1, clampi(w.pos(u).y, 2, 0x44)), u])
			else:
				for pass_n in 2:
					for i in 16:
						var bi: int = maxi(i, 1)
						if (bi <= 6) != (pass_n == 0):
							continue
						var v: int = w.ds8(0x50AD4E + 2 * bi)
						if v & 0x41 or (bi in [4, 6] and w.ds8(0x50AD50) & 1):
							continue
						tasks.append(["cmd", static_pt(w, 0x51D7B8 + 4 * i)])
		22:  # (RULES, DASH chunk 11) the twelve cells (0x51EA48): the command 救出 (25 AP) on a
			# cell with a prisoner not found (DS:0x50AD50 + 2 i: bits 1-5 not 31, bit 0
			# clear); then a doll of groups 0 / 2 / 4 aboard a rescue carrier (搭乗 within 2
			# hexes: +0x33 / +0x34), which ends it with 0x80 once the carriers have left
			for i in 12:
				var v: int = w.ds8(0x50AD50 + 2 * i)
				if (v >> 1) & 0x1F != 31 and not v & 1:
					tasks.append(["cmd", static_pt(w, 0x51EA48 + 4 * i)])
			if tasks.is_empty() and not aboard(b):
				var carrier := -1
				for o in 254:
					if w.active(o) and w.sb(o, 0x36) < 3 and w.unit_class(o) > 1:
						carrier = o
				var doll := -1
				var dd := 1 << 30
				for u in own_units(b):
					if w.unit_class(u) <= 1 and carrier != -1:
						var d: int = w.hexdist(w.pos(u).x, w.pos(u).y, w.pos(carrier).x, w.pos(carrier).y)
						if d < dd:
							dd = d
							doll = u
				if doll != -1:
					tasks.append(["cmd_near", w.pos(carrier), doll])
		21:  # (RULES, DASH mission 10) the search (調査 10 AP) on the three passage points
			# (m21_gate 16-18): the fifth catches the enemy's chief engineer (DS:0x50AD70 bit
			# 6), the count to 15 finds the hidden switch (0xA4, yes: the door, bit 7); then the
			# search at the door (0x3D, 0x12) sends the pilot in (0x104, yes: the envoy,
			# DS:0x50AD82 bit 6); the talks then go on by the turn's 0xA3 (yes) to the leader's
			# 0x10A (the surrender: 0x80)
			var e82: int = w.ds8(0x50AD82)
			if e82 & 0x40:
				hold = true
			elif w.ds8(0x50AD70) & 0x80 and e82 & 0x3E == 0x3E and not e82 & 1:
				tasks.append(["cmd", Vector2i(0x3D, 0x12)])
			elif not w.ds8(0x50AD70) & 0x80:
				for j in range(16, 19):
					tasks.append(["cmd", MissionScripts.m21_gate(w, j)])
		13:  # (RULES, DASH chunk 2) the exercise until the theft; after the escape (DS:0x50AD6E
			# bit 0) the stolen X4S, unit 0x2F, gone ends it with 0x80: the squad after it
			# (it runs for the north-west corner, where it leaves (x + y < 6) and the mission
			# is lost: the squad, off at the exercise 50 hexes east, chased it and never
			# caught it (tm13a: 0x82). The escape needs the exercise fought (an escort group
			# under seven; a squad waiting by the corner saw time run out, tp13a), so after
			# it the squad heads for the corner, out of the evacuation's corner, and meets it
			# on its way there; 0x2F is fired at first (act))
			if w.ds8(0x50AD6E) & 1 and w.active(0x2F):
				var at := Vector2i(8, 8)
				if true:
					var q: Vector2i = w.pos(0x2F)
					if w.hexdist(q.x, q.y, 3, 3) < w.hexdist(8, 8, 3, 3) + 6:
						at = q                  # (near the corner: at it)
				# (it makes for (0x10, 0x12) first (m13_dest47), then the corner)
				var q47: Vector2i = w.pos(0x2F)
				if TOUGH:
					at = Vector2i(0x10, 0x12) if q47.x > 22 else q47
				for u in own_units(b):
					if w.unit_class(u) <= 1 and w.hexdist(w.pos(u).x, w.pos(u).y, q47.x, q47.y) > 4:
						tasks.append(["near", at, u, 3])
			elif TOUGH:
				# (two wait on its way from the start, those nearest; the others at the escorts)
				var by: Array = own_units(b).filter(func(u): return w.unit_class(u) <= 1)
				by.sort_custom(func(a, c): return w.hexdist(w.pos(a).x, w.pos(a).y, 0x10, 0x12) < w.hexdist(w.pos(c).x, w.pos(c).y, 0x10, 0x12))
				for u in by.slice(0, 2):
					tasks.append(["goto", standable(w, [Vector2i(0x10, 0x12), Vector2i(0x11, 0x12), Vector2i(0x10, 0x13)]) if u == by[0] else standable(w, [Vector2i(0x0F, 0x11), Vector2i(0x0E, 0x10), Vector2i(0x0F, 0x12)]), u])
		8:   # units 40-45 destroyed (fired at first); all six, the withdraw is 0x80
			var left := 0
			for o in range(40, 46):
				if w.active(o) and w.sb(o, 9) > 0:
					left += 1
			withdraw = left == 0
		16:  # the two buildings' surveys, five steps each (DS:0x50AD6E / 0x50AD70 bit 0);
			# both done, the withdraw is 0x80
			# One building at a time, the north-west one first (the drop's aim), the squad
			# with it (the others within 3: a doll sent alone was lost on the way, bt16); a
			# done or blown one is left. (A split drop, a transport to each, lost the south
			# half in its first enemy phase, 30+ enemies there: cy16)
			var done := 0
			var bld := [Vector2i(0xE, 7), Vector2i(0x1C, 0x24)]
			var first := Vector2i(-1, -1)
			for k in 2:
				if w.ds8(0x50AD6E + 2 * k) & 1:
					done += 1
				elif not w.ds8(0x50AD62 + 2 * k) & 1 and first.x == -1:
					first = bld[k]
			if first.x != -1:
				tasks.append(["cmd", first])
				for u in own_units(b):
					if w.unit_class(u) <= 1:
						tasks.append(["near", first, u, 3])
			withdraw = done == 2
		17:  # three sites charged (fused); all three blown (DS:0x50AD50 / 52 / 54 bit 0),
			# the withdraw is 0x80
			var blown := 0
			var sites := [Vector2i(0x22, 0xD), Vector2i(0x41, 0xB), Vector2i(0x27, 0x41)]
			for k in 3:
				if w.ds8(0x50AD50 + 2 * k) & 1:
					blown += 1
				elif not MissionScripts.m20_charge(w, k + 1):
					tasks.append(["charge", sites[k]])
			withdraw = blown == 3
		20:  # a charge on one pillar point of each section (0x51DC28, two per section); the
			# withdraw sets off each standing section's first charge (four down: 0x80)
			var sections := 0
			for s in 4:
				var down: bool = w.ds8(0x50AD50 + 4 * s) & 1 != 0
				if down or MissionScripts.m20_charge(w, 2 * s + 1) or MissionScripts.m20_charge(w, 2 * s + 2):
					sections += 1
				else:
					tasks.append(["charge", static_pt(w, 0x51DC28 + 8 * s)])
			withdraw = sections == 4
		11:  # hold the bridges and the dam until the division's withdrawal is called
			# (DS:0x50AD60 bit 0); then every doll leaves by column 1 (stage 1's 0xAA), and
			# with nobody left the end check gives 0x80 / 0x83 (the withdraw sets the failed
			# bit DS:0x50AD64 first: always 0x82)
			# The pursuit is cut first (RULES.md, DASH mission 11): a charge on each bridge
			# (A on (0x1A-0x1C, 0x24), B on (0x1D-0x1F, 0x3A); set: DS:0x50AD50 / 52 bit 0;
			# down: DS:0x50AD56 bit 7 / DS:0x50AD57's low nibble) and two on the dam (two
			# hexes of (0x14-0x17, 0x15); DS:0x50AD54 bits 6 / 7, the first's column in bits
			# 1-5), blown at stage 1's question 0xAC (the first answer, yes): the flood
			# destroys every unit on a hex of height 0x1E, so the dolls on one move off first.
			hold = true
			if w.ds8(0x50AD60) & 1:
				hold = not TOUGH        # (out of rounds, the last ones cut their way out in melee)
				for u in own_units(b):
					tasks.append(["exit", edge_hex(b, u, 1)])
			else:
				if not w.ds8(0x50AD56) & 0x80 and not w.ds8(0x50AD50) & 1:
					tasks.append(["charge", standable(w, [Vector2i(0x1B, 0x24), Vector2i(0x1A, 0x24), Vector2i(0x1C, 0x24)])])
				if not w.ds8(0x50AD57) & 0xF and not w.ds8(0x50AD52) & 1:
					tasks.append(["charge", standable(w, [Vector2i(0x1E, 0x3A), Vector2i(0x1D, 0x3A), Vector2i(0x1F, 0x3A)])])
				var dam: int = w.ds8(0x50AD54)
				if not w.ds8(0x50AD56) & 0x40:
					var free := []
					for x in range(0x14, 0x18):
						if not (dam & 0x40 and x == (dam >> 1) & 0x1F) and is_standable(w, Vector2i(x, 0x15)):
							free.append(Vector2i(x, 0x15))
					if not dam & 0x40 and free.size() >= 2:
						tasks.append(["charge", free[0]])
						tasks.append(["charge", free[1]])
					elif dam & 0x40 and not dam & 0x80 and not free.is_empty():
						tasks.append(["charge", free[0]])
					if dam & 0x80:
						for u in own_units(b):
							var p: Vector2i = w.pos(u)
							if w.H[p.x + 72 * p.y] == 0x1E:
								tasks.append(["goto", safe_hex(b, u, p), u])
		15:  # the trailers (units 27-30) wait off the map's play until called by the unit
			# command "通信 10AP" off the gate hexes (DS:0x50AD68 bit 0); called, they are the
			# player's (side 0, in the squad) and leave by column 1 (stage 1; bits 1-5 count
			# them). The gates first: the unit command on a gate's hex (A (0x34, 0x28) bit 6, B
			# (0x13, 0x1C) bit 7; 20 AP) opens it while its bridge and gate stand; then the
			# call; then each trailer drives for column 1 (the dolls fight; the trailers never)
			# (the nearest shut gate first, the squad together: the others walk within 2 of
			# it; a doll sent alone across the map was lost on the way, bt15)
			var gates_left := 0
			var first: Vector2i = Vector2i(-1, -1)
			var fd := 1 << 30
			for gk in D15_GATES:
				var gd: Array = MissionScripts.M15_GATE[gk]
				if not w.ds8(0x50AD68) & gd[2] and not w.ds8(gd[3]) & 1 and not w.ds8(gd[4]) & 1:
					gates_left += 1
					var gh: Vector2i = gd[0]
					for u in own_units(b):
						if not u in TRAILERS:
							var d: int = w.hexdist(w.pos(u).x, w.pos(u).y, gh.x, gh.y)
							if d < fd:
								fd = d
								first = gh
			if first.x != -1:
				tasks.append(["cmd", first])
				for u in own_units(b):
					if not u in TRAILERS:
						tasks.append(["near", first, u])
			if not w.ds8(0x50AD68) & 1:
				if gates_left == 0:
					var caller := -1
					for u in own_units(b):
						if not u in TRAILERS and w.sb(u, 0xE) >= 10 and not w.pos(u) in [Vector2i(0x34, 0x28), Vector2i(0x13, 0x1C)]:
							caller = u
							break
					if caller != -1:
						tasks.append(["cmd", w.pos(caller), caller])
			else:
				for k in TRAILERS:
					if w.active(k) and w.sb(k, 9) > 0:
						tasks.append(["exit", edge_hex(b, k, 1), k])
		12, 14:   # hold until the script ends the mission
			# (DASH 14: the enemy retreats once under 25 of its units are left, and six turns
			# into the retreat it is won (RULES.md, DASH mission 3): a tough squad goes at them;
			# holding, 31 stayed off to the 90th turn)
			# (DASH 12: over 49 lost, the same retreat; the thirteen of the scenario select do it
			# from the gate, the campaign's six let five past the last line)
			hold = not (TOUGH and (int(b.script_no) == 14 or own_units(b).size() < 10))
		4:   # (RULES.md, mission 4) the enemy retreats once under 50 of its units are left,
			# and six turns into the retreat the operation succeeds: holding waits for ever
			# (41 turns, 0x82); the dolls go at the enemy (act's moves; no hold)
			pass
		18:  # (RULES.md, DASH mission 7) when group 19 lands, the trench zones the enemy
			# still holds decide (none 0x80, one or two 0x83, more 0x82): holding cannot win
			# it, the dolls go at the enemy (act's moves; no hold)
			pass
	var out := []
	for t in tasks + obj_extra:
		if not obj_done.has(task_key(t)):
			out.append(t)
	return {"tasks": out, "withdraw": withdraw, "hold": hold}


func m02_doll_on_blast(b) -> bool:
	## PD2 2: a unit of ours on a blast hex of a bridge with three charges set, not yet blown
	var w = b.w
	for br in 2:
		if w.ds8(0x50AD78) & (0x40 << br) or MissionScripts._m02_points_set(w, br) <= 2:
			continue
		for h in m02_blast_hexes(w, br):
			for u in own_units(b):
				if w.pos(u) == h:
					return true
	return false


func m02_blast_hexes(w, br: int) -> Array:
	## PD2 2: the eight hexes bridge `br`'s blow destroys (m02_blow, 0x51A1E8 + 0x40 br)
	var out := []
	for i in 8:
		out.append(static_pt(w, 0x51A1E8 + 0x40 * br + 4 * i))
	return out


func safe_hex(b, u: int, from: Vector2i, avoid: Array = []) -> Vector2i:
	## (DASH 11) the nearest hex to the unit, 2 or more from `from`, where a ground machine
	## stands clear of the flood (height not 0x1E) and of the bridges' rows; (PD2 2) 2 or
	## more from every hex of `avoid` too
	var w = b.w
	if avoid.is_empty():
		avoid = [from]
	# (only a hex the unit has a ground way to: PD2 2's nearest clear hex lay over the river,
	# the doll three turns on its way)
	var reach: PackedInt32Array = path_field(b, u, w.pos(u)) if w.unit_class(u) == 0 else PackedInt32Array()
	var at: Vector2i = w.pos(u)
	var best := at
	var bd := 1 << 30
	for dy in range(-8, 9):
		for dx in range(-8, 9):
			var h := at + Vector2i(dx, dy)
			if not is_standable(w, h) or w.H[h.x + 72 * h.y] == 0x1E 					or (int(b.script_no) == 11 and h.y in [0x24, 0x3A]):
				continue
			if avoid.any(func(a): return w.hexdist(h.x, h.y, a.x, a.y) < 2):
				continue
			if not reach.is_empty() and reach[h.x + 72 * h.y] >= (1 << 29):
				continue
			var d: int = w.hexdist(at.x, at.y, h.x, h.y)
			if d < bd:
				bd = d
				best = h
	return best


func obj_assign_units(b, plan: Dictionary) -> void:
	## each task to the nearest free doll that can do it (a charge: a doll with one);
	## assignments kept while their task stands
	var w = b.w
	var live := {}
	for u in own_units(b):
		ap_top[u] = maxi(ap_top.get(u, 0), w.sb(u, 0xE))
	for t in plan.tasks:
		live[task_key(t)] = t
	for u in obj_assign.keys():
		if stranded.has(u) and turns - stranded[u] < 8:
			obj_assign.erase(u)
			continue
		if not w.active(u) or not live.has(task_key(obj_assign[u])):
			obj_assign.erase(u)
	# (a doll on a command's hex has that command, whoever was on its way there: with saves
	# DASH 16's squad stood round the building six turns, one that had only to stay near on
	# the survey's hex, the one sent for it shut out)
	if not style.is_empty():
		for t in plan.tasks:
			if t[0] != "cmd" or t.size() > 2:
				continue
			for u in own_units(b):
				if w.pos(u) == t[1] and w.unit_class(u) <= 1 and not (int(b.script_no) == 15 and u in TRAILERS) \
						and not (obj_assign.has(u) and obj_assign[u][0] != "near"):
					for x in obj_assign.keys():
						if task_key(obj_assign[x]) == task_key(t):
							obj_assign.erase(x)
					obj_assign[u] = t
					say("  objective: unit %d stands on it -> %s at (%d, %d)" % [u, t[0], t[1].x, t[1].y])
	var taken := {}
	for u in obj_assign:
		taken[task_key(obj_assign[u])] = true
	for t in plan.tasks:
		var key := task_key(t)
		if taken.has(key):
			continue
		if t.size() > 2:
			# (a task for one doll: it drops what it had; a "near" one only for a doll
			# without a task)
			if t[0] == "near" and obj_assign.has(t[2]):
				continue
			if w.active(t[2]):
				obj_assign[t[2]] = t
				taken[key] = true
				say("  objective: unit %d -> %s at (%d, %d)" % [t[2], t[0], t[1].x, t[1].y])
			continue
		var best := -1
		var bd := 1 << 30
		for u in own_units(b):
			if stranded.has(u) and turns - stranded[u] < 8:
				continue                # (stranded: another goes)
			# (one only to stay near something is free for more: DASH 16's second survey stood at
			# 20% for 50 turns, every doll having its "near")
			if (obj_assign.has(u) and obj_assign[u][0] != "near") or (t[0] == "charge" and charge_pocket(w, u) == -1):
				continue
			if int(b.script_no) == 15 and u in TRAILERS:
				continue
			if int(b.script_no) == 22 and t[0] == "cmd" and ap_top.get(u, 0) < 25:
				continue                # (the cells' search takes 25 AP: a doll of 24 stood on
				                        # the missing pilot's cell for 110 turns)
			if w.unit_class(u) > 1:
				continue                # (an aircraft: no ground command; DASH 16's unit 23)
			var p: Vector2i = w.pos(u)
			if w.unit_class(u) == 0 and t[0] != "cmd_near" and is_standable(w, t[1]) \
					and path_field(b, u, t[1])[p.x + 72 * p.y] >= (1 << 29):
				continue                # (no ground way there: PD2 9's shafts lie in a pocket
				                        # the bridges' blasts open; a doll dropped outside it
				                        # paced 40 turns toward the fourth)
			var d: int = w.hexdist(p.x, p.y, t[1].x, t[1].y)
			if d < bd:
				bd = d
				best = u
		if best != -1:
			obj_assign[best] = t
			taken[key] = true
			say("  objective: unit %d -> %s at (%d, %d)" % [best, t[0], t[1].x, t[1].y])


var ap_top := {}                       # unit: the most AP it was seen with this mission
var charge_wait := {}                  # unit: [turn, AP] it last waited with on a bridge's charge
var stranded := {}                     # unit: the turn it had no hex to go to
var way_shut := {}                     # unit: the turn its way was found shut
func obj_act(b, u: int) -> bool:
	## the unit's task: done when on its hex (next to it for cmd_near), else a move to it;
	## false without a task
	if not obj_assign.has(u):
		return false
	var w = b.w
	var t: Array = obj_assign[u]
	var h: Vector2i = t[1]
	var p: Vector2i = w.pos(u)
	var d: int = w.hexdist(p.x, p.y, h.x, h.y)
	var near_r: int = t[3] if t.size() > 3 else 2
	if t[0] == "intercept":
		near_r = 1
	var there: bool = (d == 1 if t[0] == "cmd_near" else (d <= near_r if t[0] in ["near", "intercept"] else d == 0))
	adv_goal.erase(u)
	if not there and way_shut.get(u, -1) == turns and not spotted_enemies(b).is_empty():
		# (its way is shut by a unit on it: it fires at what it sees with the AP left)
		adv_goal[u] = h
		return false
	if not there and not style.is_empty() and style.n != "rush" and t[0] in ["cmd", "cmd_near", "charge"] \
			and spotted_enemies(b).any(func(o): return w.hexdist(p.x, p.y, w.pos(o).x, w.pos(o).y) <= 10):
		adv_goal[u] = h
		return false
	if not there and t[0] == "near" and not spotted_enemies(b).is_empty():
		# (enemies in sight: it fights its way, its combat moves scored toward the hex)
		adv_goal[u] = h
		return false
	if not there:
		enemy_goal = false
		say("  unit %d (AP %d) heads for its %s at (%d, %d)" % [u, w.sb(u, 0xE), t[0], h.x, h.y])
		var from := p
		await try_move(b, u, h, 1 if t[0] == "cmd_near" else (near_r if t[0] in ["near", "intercept"] else 0))
		await to_idle(b)
		p = w.pos(u)
		d = w.hexdist(p.x, p.y, h.x, h.y)
		there = (d == 1 if t[0] == "cmd_near" else (d <= near_r if t[0] in ["near", "intercept"] else d == 0))
		if not there:
			return p != from or way_shut.get(u, -1) != turns
	match t[0]:
		"cmd", "cmd_near":
			if int(b.script_no) in [1, 3, 6, 7, 9, 10, 15, 16, 19, 21, 22]:
				# (the plan reads the game's flags, so a command is not marked done: its task
				# goes when the flag is set (DASH 16's survey: five steps). The AP each wants:
				# DASH 15's gate or 16's survey step 20, 15's call 10; PD2 7's search 15 (the
				# boarding 0), 9's shaft 25, 10's control room 30)
				var need: int = {1: 20, 3: 20, 6: 20, 7: 15 if t[0] == "cmd" else 0, 9: 25, 10: 30, 16: 20, 19: 15, 21: 10, 22: 25 if t[0] == "cmd" else 0}.get(int(b.script_no), 10 if t.size() > 2 else 20)
				if w.sb(u, 0xE) < need:
					say("  unit %d waits on its %s at (%d, %d): %d AP, %d needed" % [u, t[0], h.x, h.y, w.sb(u, 0xE), need])
					return true                 # (it stays on its hex)
				await do_command(b, u)
				if int(b.script_no) != 16:      # (DASH 16: five steps, it stays for the next)
					obj_assign.erase(u)
				return true
			await do_command(b, u)
		"charge":
			var need := charge_ap(w, u)
			if int(b.script_no) == 11 and h.y in [0x24, 0x3A]:
				# (DASH 11: the bridge's charge blows at the fuse with the doll still on it
				# when it had no AP left to step off (tm11a: Hardy lost on bridge A, the
				# other charges with him): the AP to move 2 hexes clear on top)
				need += 12
				var was: Array = charge_wait.get(u, [-1, -1])
				if was[0] < turns and was[1] == w.sb(u, 0xE):
					need -= 12              # (its AP are full: a doll of 25 never had the 32)
				elif was[0] != turns:
					charge_wait[u] = [turns, w.sb(u, 0xE)]
			if w.sb(u, 0xE) < need:
				say("  unit %d waits on its charge at (%d, %d): %d AP, %d needed" % [u, h.x, h.y, w.sb(u, 0xE), need])
				return TOUGH                    # (a tough one stays on it; else it fights)
			var ap0: int = w.sb(u, 0xE)
			await do_charge(b, u)
			if w.sb(u, 0xE) == ap0:
				say("  unit %d: the charge was not set" % u)
				return false
			if int(b.script_no) == 11 and h.y in [0x24, 0x3A]:
				# (DASH 11: a bridge's charge destroys what stands on it: the doll moves clear)
				obj_extra.append(["goto", safe_hex(b, u, h), u])
			if int(b.script_no) == 2:
				# (PD2 2: the blow (m02_blow) destroys what stands on the bridge's eight blast
				# hexes (0x51A1E8 + 0x40 b): the doll moves 2 or more clear of them all)
				var br := 0 if h.distance_squared_to(static_pt(w, 0x517F3C)) < h.distance_squared_to(static_pt(w, 0x517F3C + 24)) else 1
				obj_extra.append(["goto", safe_hex(b, u, h, m02_blast_hexes(w, br)), u])
		"goto":
			pass
		"intercept":
			return true             # (there: it waits, its AP kept, for its trailer to stop by)
		"near":
			return false            # (there: it fights from where it stands; kept while its gate is shut)
		"exit":
			say("  unit %d waits on its exit (%d, %d)" % [u, h.x, h.y])
			# (DASH 11: a doll on column 1 stepped off it into a melee until the turns were up)
			return int(b.script_no) == 11 and TOUGH
	obj_done[task_key(t)] = true
	obj_assign.erase(u)
	return true


func do_command(b, u: int) -> void:
	## the command menu's entry 11 (the mission's own), its windows answered
	if not await open_menu(b, u):
		return
	var cw = command_window()
	if cw.items.size() < 12:
		say("  unit %d: no mission command in its menu (%s)" % [u, str(labels(cw))])
		await click_centre(cw, MOUSE_BUTTON_RIGHT)
		return
	say("  unit %d: the mission's command (%s) at (%d, %d)" % [u, labels(cw)[11], b.w.pos(u).x, b.w.pos(u).y])
	await click_item(cw, 11)
	await settle_action(b, u)


var reload_tried := {}             # "turn unit slot" -> true: a reload tried this turn


func reload(b, u: int) -> bool:
	## an empty magazine slot (0-3) with a pocket to feed it (Ai.reload_pockets) and the AP:
	## the command menu's entry 7 (機体状況), the slot's row, the slot menu's reload (the
	## pocket picker: its first row); true when a slot was reloaded
	var w = b.w
	if Ai.manipulator_state(w, u) == 2 or b.both_arms_broken(u):
		return false
	for s in 4:
		var lid: int = w.launcher_id(u, s)
		if lid == -1 or w.slot_count(u, s) != 0 or not Pockets.launcher_rec(w, lid, 9) & 8:
			continue
		var key := "%d %d %d" % [b.turn, u, s]
		if reload_tried.has(key) or Ai.reload_pockets(w, u, s).is_empty():
			continue
		var ap: int = Pockets.ammo_rec(w, Pd2World.s8(Pockets.launcher_rec(w, lid, 0xA)), 7) & 0x1F
		if w.sb(u, 0xE) < ap:
			continue
		reload_tried[key] = true
		var c0: int = w.slot_count(u, s)
		if not await open_menu(b, u):
			return false
		await click_item(command_window(), 7)
		var rows: Array = load("res://ui/status_view.gd").rows(b, u)
		var ri := -1
		for i in rows.size():
			if int(rows[i][1]) == s:
				ri = i
		var found := [null]
		await until(func():
			for gw in windows():
				if gw.items.size() == rows.size() and gw.role != "command":
					found[0] = gw
					return true
			return false, 120)
		var lst = found[0]
		if lst == null or ri == -1:
			say("  unit %d: no status row for slot %d" % [u, s])
			return false
		await click_item(lst, ri)
		var text: String = b.pocket_action_text(Pockets.RELOAD, ap)
		found[0] = null
		await until(func():
			for gw in windows():
				if gw != lst and gw.role != "command" and not gw.items.is_empty():
					found[0] = gw
					return true
			return false, 120)
		var mw = found[0]
		var mi: int = -1 if mw == null else labels(mw).find(text)
		if mi == -1:
			say("  unit %d: no reload entry for slot %d: %s" % [u, s, str(labels(mw)) if mw != null else "no menu"])
			for i in 4:
				var ws := windows().filter(func(g): return g.role != "command" and not g.items.is_empty())
				if ws.is_empty():
					break
				await click_centre(ws[-1], MOUSE_BUTTON_RIGHT)
				await frames(6)
			return false
		say("  unit %d: reloads slot %d (%d AP)" % [u, s, ap])
		await click_item(mw, mi)
		await settle_action(b, u, rows.size())
		## the pocket picker's first row, then the status window closed (left open, the
		## default answers wander through its swap / unequip menus)
		for i in 6:
			var ws := windows().filter(func(g): return g.role != "command" and not g.items.is_empty())
			if ws.is_empty():
				break
			await click_centre(ws[-1], MOUSE_BUTTON_RIGHT)
			await frames(6)
		return w.slot_count(u, s) != c0
	return false


func nearest_point(b, hexes: Array) -> Vector2i:
	## the hex a doll with a charge has the cheapest way to (else the first it can stand on)
	var w = b.w
	var best := standable(w, hexes)
	var bd := 1 << 29
	for u in own_units(b):
		if w.unit_class(u) != 0 or charge_pocket(w, u) == -1:
			continue
		var p: Vector2i = w.pos(u)
		if obj_assign.has(u) and obj_assign[u][0] == "charge" and obj_assign[u][1] in hexes:
			return obj_assign[u][1]             # (the one it is on its way to)
		var way := path_field(b, u, p)
		for h in hexes:
			if is_standable(w, h) and way[h.x + 72 * h.y] < bd and path_field(b, u, h)[p.x + 72 * p.y] < (1 << 29):
				bd = way[h.x + 72 * h.y]
				best = h
	return best


func do_charge(b, u: int) -> void:
	## the command menu's entry 7 (機体状況), the pocket's row, the pocket menu's set
	## explosives; its questions answered; the status window closed after
	var w = b.w
	var p := charge_pocket(w, u)
	if p == -1 or not await open_menu(b, u):
		return
	await click_item(command_window(), 7)
	var rows: Array = load("res://ui/status_view.gd").rows(b, u)
	var ri := -1
	for i in rows.size():
		if int(rows[i][1]) == 10 + p:
			ri = i
	var found := [null]
	await until(func():
		for gw in windows():
			if gw.items.size() == rows.size() and gw.role != "command":
				found[0] = gw
				return true
		return false, 120)
	var lst = found[0]
	if lst == null or ri == -1:
		say("  unit %d: no status row for pocket %d" % [u, p])
		return
	await click_item(lst, ri)
	var menu: Array = Pockets.pocket_menu(w, u, p)
	var set_text := ""
	for m in menu:
		if int(m[0]) == Pockets.SET:
			set_text = b.pocket_action_text(Pockets.SET, int(m[1]))
	found[0] = null
	await until(func():
		for gw in windows():
			if gw != lst and gw.role != "command" and not gw.items.is_empty():
				found[0] = gw
				return true
		return false, 120)
	var mw = found[0]
	var mi: int = -1 if mw == null else labels(mw).find(set_text)
	if mi == -1:
		# (not the menu expected: closed, the status window too)
		say("  unit %d: no set-explosives entry for pocket %d (row %d): %s" % [u, p, ri, str(labels(mw)) if mw != null else "no menu"])
		for i in 4:
			var ws := windows().filter(func(g): return g.role != "command" and not g.items.is_empty())
			if ws.is_empty():
				break
			await click_centre(ws[-1], MOUSE_BUTTON_RIGHT)
			await frames(6)
		return
	say("  unit %d: sets explosives at (%d, %d) (pocket %d)" % [u, w.pos(u).x, w.pos(u).y, p])
	await click_item(mw, mi)
	await settle_action(b, u, rows.size())


func settle_action(b, u: int, status_rows := -1) -> void:
	## the action's windows answered (their first answer; a map click: the marked hex nearest
	## the unit) until the battle is idle again; the status window (it loops) closed
	var quiet := 0
	for i in 900:
		await frames(2)
		if b.mission_over:
			return
		await skip_melee()
		var ws := windows()
		var acted := false
		for j in range(ws.size() - 1, -1, -1):
			var gw = ws[j]
			if gw._waiting:
				await note_click(gw)
				acted = true
				break
			if gw.role == "command":
				continue
			if not gw._all_regions.is_empty() and gw.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				if gw.role == "status" or status_rows >= 0 and gw.items.size() == status_rows:
					await click_centre(gw, MOUSE_BUTTON_RIGHT)      # (the status window again: closed)
					status_rows = -1
				else:
					await choose(gw)
				acted = true
				break
		if acted:
			quiet = 0
			continue
		if not b.hex_pick.is_empty():
			var at: Vector2i = b.w.pos(u)
			var best := at
			var bd := 1 << 30
			for h in b.hex_pick:
				if h is Vector2i and int(b.script_no) == 6 and b.w.O[h.x + 72 * h.y] > 0 and b.w.ub(b.w.O[h.x + 72 * h.y] - 1, 0) & 2:
					continue                    # (a trailer inspected before)
				if h is Vector2i:
					var d: int = b.w.hexdist(h.x, h.y, at.x, at.y)
					if d < bd:
						bd = d
						best = h
			say("  hex pick near unit %d: (%d, %d)" % [u, best.x, best.y])
			await click(await map_point(b, best))
			quiet = 0
			continue
		quiet += 1
		# (a script's box comes a moment later: the battle waits on it (waiting_on))
		if not b.busy and b.waiting_on == "" and quiet > 15:
			return


func do_withdraw(b) -> void:
	## 撤退 (the panel's region 11), its question (0x1DE) answered yes
	var ip = b.info_panel
	await click_region(ip, ip.REGIONS[11])
	await frames(10)
	await until(func(): return b.mission_over or windows().any(func(g): return not g._all_regions.is_empty()), 120)
	for gw in windows():
		if not gw._all_regions.is_empty() and not gw._waiting:
			await click_item(gw, 0)
			break
	await until(func(): return b.mission_over, 3000)


# --- paths (the driver's own judgement: a distance field from the goal) -------------

var _fields := {}                # [battle, goal, cat, mtype] -> PackedInt32Array


func path_field(b, u: int, goal: Vector2i) -> PackedInt32Array:
	## the AP cost of the cheapest way from each hex to goal for u's kind of machine, by the
	## move map's step rule (Move._expand: the terrain's cost by machine category, F bit 0
	## doubles it, a ground machine climbs at most 1 and pays double for it); units ignored
	var w = b.w
	var cat: int = w.umachine(u, 0) & 15
	var mtype: int = Move.move_type(w, u)
	# (a hex a computer unit stands on costs 40 more: a way round it where there is one; kept
	# for the turn. Without it PD2 7's squad stood 30 turns behind six tanks on a causeway)
	var key := "%d %d %d %d %d %d" % [b.get_instance_id(), goal.x, goal.y, cat, mtype, turns]
	if _fields.has(key):
		return _fields[key]
	var inf := 1 << 29
	var held := {}
	for o in 254:
		if o != u and w.active(o) and w.is_enemy(o) and w.unit_class(o) <= 1:
			var hp: Vector2i = w.pos(o)
			held[hp.x + 72 * hp.y] = 40
	var dist := PackedInt32Array()
	dist.resize(72 * 72)
	dist.fill(inf)
	var buckets := {}
	dist[goal.x + 72 * goal.y] = 0
	buckets[0] = [goal]
	var level := 0
	var left := 1
	while left > 0 and level < 20000:
		var bl: Array = buckets.get(level, [])
		buckets.erase(level)
		for n in bl:
			left -= 1
			if dist[n.x + 72 * n.y] != level:
				continue
			var hb: int = Pd2World.s8(w.H[n.x + 72 * n.y])
			var g: int = n.x + 72 * n.y
			var cost: int = w.terrain[Move.S_MOVE_ROWS + 16 * cat + w.terrain[w.T[g]]] if w.H[g] else 0
			if cost == 0:
				continue
			if mtype == 0 and w.F[g] & 1:
				cost *= 2
			cost += held.get(g, 0)
			for d in 6:
				var a: Vector2i = MissionScripts.hex_step(n.x, n.y, d)
				if not w.on_map(a.x, a.y):
					continue
				var c: int = cost
				if mtype == 0:
					var dh: int = hb - Pd2World.s8(w.H[a.x + 72 * a.y])
					if dh < -1 or dh > 1:
						continue
					if dh == 1:
						c *= 2
				var nd: int = level + c
				if nd < dist[a.x + 72 * a.y]:
					dist[a.x + 72 * a.y] = nd
					if not buckets.has(nd):
						buckets[nd] = []
					buckets[nd].append(a)
					left += 1
		level += 1
	_fields[key] = dist
	return dist

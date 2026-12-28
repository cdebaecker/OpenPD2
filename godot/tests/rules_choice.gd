extends SceneTree
## The Options' "Rules" (Pd2World.rules; notes/rules-choice.md): the swapped rules checked
## against the emulated references. Each fixture case of one game is replayed on a world
## marked as the other game's (w.pc98 turned over), first with that game's own rules, where
## some must differ, then with the option set to the fixture's game, where none may.
## Then the save marks. godot --headless --path engine/godot -s tests/rules_choice.gd

## suite: {function: 0 (no case may differ with the option), 1 (fewer than without: whole
## turns, which also meet what is not swapped: Advanced's firing windows turn the shooter,
## the EMP round, the 23 / 20 group split)}
const SUITES := {
	"pc98_rules": {"hit": 0, "damage": 0, "damage_pc98": 0, "spend_ap": 0}, "fire": {"hit": 0, "damage": 0},
	"pc98_ai_fields": {"ai_tactical_field": 0, "ai_distance_field": 0},
	"ai_fields": {"ai_tactical_field": 0, "ai_distance_field": 0},
	"pc98_ai_engage": {"ai_engage": 0}, "ai_engage": {"ai_engage": 0},
	"pc98_ai_move": {"ai_move": 0}, "ai_move": {"ai_move": 0},
	"pc98_ai_blocks": {"ai_player_within": 0}, "ai_blocks": {"ai_player_within": 0},
	"pc98_ai_destination": {"ai_destination": 0}, "ai_destination": {"ai_destination": 0},
	"pc98_ai_behaviours": {"ai_behaviour": 1}, "ai_behaviours": {"ai_behaviour": 1, "ai_behaviour:7": 0, "ai_behaviour:9": 0},
}
## (the same in both games' cases as drawn: nothing to differ with the own rules)
const ALIKE := ["fire.damage", "pc98_ai_fields.ai_distance_field", "ai_fields.ai_distance_field",
	"pc98_ai_destination.ai_destination", "ai_destination.ai_destination"]

## What each game's program keeps its own way whatever the rules: the facing (+4 bits 6-8 /
## +5), the AI memory's third byte (R19), a retargeted group's state (+2 bits 4-5, R10).
const MASK := """

static func _mask(k: String, b: PackedByteArray) -> void:
	if k == "units":
		for i in range(4, b.size(), 55):
			b[i] &= 0x3F
			b[i + 1] = 0
	elif k == "groups":
		for i in range(2, b.size(), 35):
			b[i] &= 0xCF
	elif k == "memory":
		for i in range(2, b.size(), 3):
			b[i] = 0
"""

var ok := true


func _init() -> void:
	await process_frame
	var rt := GDScript.new()                     # run_tests.gd's world builder, without its run
	rt.source_code = load("res://tests/run_tests.gd").source_code.replace("extends SceneTree", "extends RefCounted") \
			.replace("func _init()", "func run()").replace("quit(", "print(")
	rt.reload()
	var mk = rt.new()
	var t: Dictionary = root.get_node("GameData").tables("dash")
	mk.tables = {"machines": t.machines, "launchers": t.launchers, "ammo": t.ammo, "data_image": t.data_image}
	for L in JSON.parse_string(FileAccess.get_file_as_string("user://fixtures/layers.json")).layers:
		var d := {}
		for k in ["terrain", "H", "T", "F"]:
			d[k] = Marshalls.base64_to_raw(L[k])
		mk.layers.append(d)
	var src: String = load("res://tests/suites.gd").source_code.replace("\r\n", "\n")
	# (the generator is each program's own: the fixture's, not the turned world's)
	src = src.replace("Pd2Random.new(int(c.rng), w.pc98)", "Pd2Random.new(int(c.rng), rng98)")
	src = src.replace("\nvar doc := {}", "\nvar rng98 := false\nvar doc := {}")
	src = src.replace("			if have != want:\n", "			_mask(k, have)\n			_mask(k, want)\n			if have != want:\n")
	src += MASK
	var gs := GDScript.new()
	gs.source_code = src
	if gs.reload() != OK:
		print("rules choice: the suites do not load")
		quit(1)
		return
	_marks()
	_scores(t)
	var only := OS.get_cmdline_user_args()          # (some suites only)
	for name in SUITES:
		if not only.is_empty() and not name in only:
			continue
		var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://fixtures/%s.json" % name))
		var s = gs.new()
		s.doc = doc
		var res := {}
		for c in doc.cases:
			if not SUITES[name].has(c.fn):
				continue
			var fn: String = c.fn
			if fn == "ai_behaviour" and SUITES[name].has("%s:%d" % [fn, int(c.args[0])]):
				fn = "%s:%d" % [fn, int(c.args[0])]
			var bad := []
			for cross in [false, true]:
				var w: Pd2World = mk.make_world(doc.worlds[int(c.world)] if c.world is float or c.world is int else c.world)
				var p: bool = w.pc98
				s.rng98 = p
				if skip(w, c):
					continue
				w.pc98 = not p
				if p and c.fn == "ai_behaviour":
					w.campaign = 0           # (Advanced has no campaign flag: DASH's mines and upkeep)
				if cross:
					w.rules = "adv" if p else "dash"
				bad.append(s.run(c, w))
			if bad.is_empty():
				continue
			var r: Array = res.get_or_add(fn, [0, 0, 0, ""])
			r[0] += 1
			r[1] += int(bad[0] != "")
			r[2] += int(bad[1] != "")
			if bad[1] != "" and r[3] == "":
				r[3] = str(bad[1]).left(400)
		for f in res:
			var r: Array = res[f]
			var good: bool = r[2] == 0 if SUITES[name][f] == 0 else r[2] < r[1]
			good = good and r[0] > 0 and (r[1] > 0 or (name + "." + f) in ALIKE)
			ok = ok and good
			print("%-4s%s.%s cases %d, own rules differ %d, swapped differ %d %s" % (["ok" if good else "BAD", name, f] + r))
	print("rules choice: %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)


## The switch itself, and the rules a save was made with
func _marks() -> void:
	var w := Pd2World.new(PackedByteArray(), PackedByteArray(), PackedByteArray(), PackedByteArray(), 1)
	var got := [w.adv]
	w.pc98 = true
	got.append(w.adv)
	w.rules = "dash"
	got.append(w.adv)
	got.append(w.duplicate_world().adv)
	w.pc98 = false
	w.rules = "adv"
	got.append(w.duplicate_world().adv)
	w.rules = ""
	got.append(w.adv)
	w.rules = "dash"
	w.pc98 = true
	got.append(w.adv)
	var good := got == [false, true, false, false, true, false, false]
	print("%-4sswitch %s" % ["ok" if good else "BAD", got])
	ok = ok and good
	var SF = load("res://ui/save_files.gd")
	var dirs := [SF.DIR, SF.ADV_DIR]
	SF.DIR = "user://rules_choice_test"
	SF.ADV_DIR = "user://rules_choice_test/adv"
	SF.fix_bugs = false
	SF.rules = "adv"
	SF.write("PD2REC01.BIN", PackedByteArray([1]))
	SF.rules = ""
	SF.write("PD2REC02.BIN", PackedByteArray([1]))
	var a := [SF.rules_of("PD2REC01.BIN"), SF.rules_of("PD2REC02.BIN"), SF.marked("PD2REC01.BIN")]
	SF.write("PD2REC01.BIN", PackedByteArray([1]))
	a.append(SF.rules_of("PD2REC01.BIN"))
	var f := {"data": PackedByteArray([1]), "time": 1, "date": 2}
	SF.rules = "dash"
	SF.adv_commit({}, {"A.BIN": f})
	SF.rules = ""
	SF.fix_bugs = true
	var disk: Dictionary = SF.adv_disk()
	var after := disk.duplicate(true)
	after["B.BIN"] = f
	SF.adv_commit(disk, after)
	a += [SF.adv_rules_of("A.BIN"), SF.adv_rules_of("B.BIN"), SF.adv_rules_of("C.BIN"), SF.adv_marked("A.BIN"), SF.adv_marked("B.BIN")]
	good = a == ["adv", "", false, "", "dash", "", "", false, true]
	print("%-4ssaves %s" % ["ok" if good else "BAD", a])
	ok = ok and good
	for n in ["PD2REC01.BIN", "PD2REC02.BIN", "fixbugs.json", "rules.json", "adv/A.BIN", "adv/B.BIN", "adv/stamps.json", "adv", ""]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://rules_choice_test/" + n))
	SF.DIR = dirs[0]
	SF.ADV_DIR = dirs[1]
	SF.fix_bugs = false


## The cases on what is not swapped: rounds of warhead 14 / 15 (R2, R3: Advanced's data),
## order 10 (each program's stack)
func skip(w: Pd2World, c: Dictionary) -> bool:
	if c.fn in ["damage", "damage_pc98"]:
		return int(c.args[0]) >= 0 and w.warhead(int(c.args[0]), int(c.args[1])) >= 14
	if c.fn == "ai_behaviour":
		return int(c.args[0]) == 10 or not w.pc98 and w.campaign != 0     # (PD2's mines: the flag)
	return false


## R12 / R14: the computer's fire scores past 32767 wrap with Advanced's rules only. The
## fixtures' never get there: an attacker with 100 AP beside a cluster of spotted targets.
func _scores(t: Dictionary) -> void:
	var top := {"dash": [0, 0, 0], "adv": [0, 0, 0]}
	for rules in top:
		var tr := PackedByteArray()
		tr.resize(1200)
		var w := Pd2World.new(t.machines, t.launchers, t.ammo, tr, 255)
		w.H.fill(40)
		w.O = PackedByteArray()
		w.O.resize(72 * 72)
		w.rules = rules
		for k in 255:
			for s in 6:
				w.setb(k, 0xF + 2 * s, 0xFF)
			for p in 12:
				w.setb(k, 0x1B + 2 * p, 0xFF)
		var at := [Vector2i(22, 20)]
		for h in Ai.spiral(30, 30, 3):
			at.append(h)
		for i in at.size():
			var k: int = 50 if i == 0 else i
			w.setb(k, 0, 0x1C)
			w.setb(k, 0xD, 100)
			w.setb(k, 0x36, 3 if i == 0 else 0)
			w.setb(k, 9, at[i].x)
			w.setb(k, 10, at[i].y)
			w.O[at[i].x + 72 * at[i].y] = k + 1
		for i in 1:                                  # (an aircraft 2 hexes off, for the anti-air pick)
			w.setb(200 + i, 0, 0x1C)
			w.setb(200 + i, 0xD, 100)
			w.setb(200 + i, 9, 24)
			w.setb(200 + i, 10, 20)
			w.setb(200 + i, 0x36, 0)
			for m in 32:
				if Pd2World.CLASS_BY_CATEGORY[w.machine(m, 0) & 15] >= 2:
					w.setb(200 + i, 0xC, m)
					break
		w.setb(50, 0xE, 100)
		w.setb(50, 0x1C, 5)
		for lid in 96:
			for am in 96:
				if w.launcher(lid, 8) >> 5 == 0 and w.launcher(lid, 2) == 0 or w.ammo(am, 0) == 0xFF or w.ammo(am, 1) < 60:
					continue
				w.setb(50, 0xF, lid)
				w.setb(50, 0x1B, am)
				if Move.launcher_ap(w, lid) == 0 or Move.launcher_ap(w, lid) > 20:
					continue
				top[rules][0] = maxi(top[rules][0], Ai.ai_fire_score(w, Pd2Random.new(1), 50, 1, 0))
				if w.launcher(lid, 5) and top[rules][2] <= 0x7FFF:
					top[rules][2] = maxi(top[rules][2], Ai.ai_pick_aa(w, Pd2Random.new(1), 50)[2])
				if lid % 4 == 0 and am % 8 == 0 or w.launcher(lid, 9) & 7:
					if w.launcher(lid, 8) >> 5 in [1, 2] and am % 24 == 0:
						top[rules][1] = maxi(top[rules][1], Ai.ai_pick_indirect(w, Pd2Random.new(1), 50)[1])
	var good: bool = top.dash.min() > 0x7FFF and top.adv.max() <= 0x7FFF
	print("%-4sscores past 32767 %s" % ["ok" if good else "BAD", top])
	ok = ok and good

extends SceneTree
const GD := preload("res://data/game_data.gd")
## The game's battle messages: Japanese from the import, English and French from the
## translation tables, formatted as format_text (0x435B10) does.

func _init() -> void:
	await process_frame
	var ok := true
	var gd = root.get_node("/root/GameData")
	for lang in ["ja", "en", "fr"]:
		gd.language = lang
		gd._translations.clear()
		var t: String = gd.battle_text("dash", 0x1DC, [5, 12, 3])
		var parts: Array = GD.prompt_parts(t)
		print("%s: %s | %s" % [lang, parts[0], parts[1]])
		ok = ok and parts[1].size() == 2 and t.contains("  5") and t.contains(" 12")
		print("   ", gd.battle_text("dash", 0x1AE, [8]), " / ", gd.battle_text("dash", 0x1A6))
	# the radio lines: DASH reuses PD2's but adds a click to 0x45 (not in entry 7), and the
	# lines an entry leaves empty stay empty
	gd.language = "en"
	gd._translations.clear()
	var r1: String = gd.battle_text("dash", 0x21, ["SilverFox", "EagleClaw"], 0)
	var r2: String = gd.battle_text("dash", 0x45, [], 0)
	var r3: String = gd.battle_text("dash", 0x45, [], 7)
	var r4: String = gd.battle_text("dash", 0x21, ["SilverFox", "EagleClaw"], 9)
	var r5: String = gd.battle_text("pd2", 0x45, [], 3)
	print("   radio: ", r1, " | ", r2, " | ", r3, " | '", r4, "' | ", r5)
	ok = ok and r4 == "" and r2.ends_with("@") and not r3.ends_with("@")
	if gd._translated("wmes", "dash.21") != "":        # the translations are installed
		ok = ok and r1 == "SilverFox to EagleClaw: approaching the target area.@" \
			and r5 == "Awaiting ground-attack orders."
	ok = ok and GD.format_text("%3d|%5s|%x|%%|%a70x%b|%x", [7, "ab", -3, 9, 26]) == "  7|ab   |-3|%|x|1A"
	print(GD.format_text("%3d|%5s|%x|%%|%a70x%b", [7, "ab", -3, 9]))
	gd.language = "ja"
	gd._translations.clear()
	var c := script_messages(gd)
	print("script messages: ok %d bad %d" % c)
	quit(0 if ok and c[0] > 150 and c[1] == 0 else 1)


func script_messages(gd) -> Array:
	## the mission scripts' windows (hooks.message / box / dialog / line): each message's
	## blanks against the arguments its call gives (mission 22's "found and rescued" had the
	## crew's number for the two names, mission 13's evacuation one name of two)
	var ms = load("res://core/mission_scripts.gd")
	var src: String = FileAccess.get_file_as_string("res://core/mission_scripts.gd")
	var fn := RegEx.create_from_string("^static func (?:m(\\d\\d)_)?")
	var call_re := RegEx.create_from_string("hooks\\.(message|box|dialog|line)\\((0x[0-9A-F]+)(?: if [^,]*? else (0x[0-9A-F]+))?(, \\[)?")
	var blank := RegEx.create_from_string("%[0-9]*[sdx]")
	var n := [0, 0]
	var m := 0
	for l: String in src.split("\n"):
		var f := fn.search(l)
		if f != null:
			m = int(f.get_string(1))
		if m == 0 or l.strip_edges().begins_with("#"):
			continue
		for k in call_re.search_all(l):
			var args := 0
			if k.get_string(4) != "":
				var depth := 1
				var i := k.get_end()
				args = 0 if l[i] == "]" else 1
				while depth > 0 and i < l.length():
					depth += 1 if l[i] in "[(" else (-1 if l[i] in "])" else 0)
					if l[i] == "," and depth == 1:
						args += 1
					i += 1
			for id_s in [k.get_string(2), k.get_string(3)]:
				if id_s == "":
					continue
				var id: int = id_s.hex_to_int()
				var raw: String = gd.battle_raw("pd2" if m < 11 else "dash", id, m - 1 if m < 11 else m - 11)
				var nd: Variant = ms.NAME_DIALOGS.get(m, -1)
				var given := args
				if k.get_string(1) == "dialog" and ((nd is Array and id in nd) or (nd is int and nd == id)):
					given = 2                       # (the dialog itself names the pilot: both names)
				var want := blank.search_all(raw.replace("%%", "")).size()
				if given >= want:                   # (mission 16's 0xA4 gives one more than it prints)
					n[0] += 1
				else:
					n[1] += 1
					print("   mission %d, message 0x%X: %d blanks, %d arguments: %s" % [m, id, want, given, raw])
	return n

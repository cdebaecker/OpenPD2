class_name SaveFiles
extends RefCounted
## The game's save files in user://saves (the game folder's PD2RECnn.BIN, MEMBERnn.DAT,
## KEMURInn.DAT and savedata.tmp) and the lines its slot lists show (0x498070).

static var DIR := "user://saves"     # (tests/autoplay.gd: its own folder, the player's saves untouched)


static func read(name: String) -> Variant:
	var p := DIR.path_join(name)
	return FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else null


static func write(name: String, data: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(DIR.path_join(name), FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	if name.begins_with("PD2REC"):
		_mark(name)
	return true


# --- "Fix bugs", "Rules" and the saves ----------------------------------------------------
## The running battle's Pd2World.fix_bugs. The save files keep the game's own layout, so the
## setting they were made with is kept beside them: fixbugs.json here, a fourth value in
## stamps.json for Advanced's. A save without a mark (an older one) is a faithful battle's.
static var fix_bugs := false
## The running battle's Pd2World.rules, kept the same way: rules.json, a fifth value in
## stamps.json; no mark: each game's own.
static var rules := ""


static func _marks(file: String) -> Dictionary:
	var p := DIR.path_join(file)
	if not FileAccess.file_exists(p):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v if v is Dictionary else {}


static func _mark(name: String) -> void:
	var m := _marks("fixbugs.json")
	if bool(m.get(name, false)) != fix_bugs:
		m[name] = fix_bugs
		_store_marks("fixbugs.json", m)
	m = _marks("rules.json")
	if str(m.get(name, "")) != rules:
		m[name] = rules
		_store_marks("rules.json", m)


static func _store_marks(file: String, m: Dictionary) -> void:
	var f := FileAccess.open(DIR.path_join(file), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(m))


## Was this save's battle played with the fixes?
static func marked(name: String) -> bool:
	return bool(_marks("fixbugs.json").get(name, false))


## The rules this save's battle was played with.
static func rules_of(name: String) -> String:
	return str(_marks("rules.json").get(name, ""))


static func adv_marked(name: String) -> bool:
	for e in _adv_stamps():
		if str(e[0]) == name:
			return e.size() > 3 and bool(e[3])
	return false


static func adv_rules_of(name: String) -> String:
	for e in _adv_stamps():
		if str(e[0]) == name:
			return str(e[4]) if e.size() > 4 else ""
	return ""


## The world the title runs on (0x46D780): the exe's data and the memory as DASH's
## SAVEDATA.ORG leaves it (what the title does not load stays as it is).
static var all_scenarios := false   # (tests/autoplay.gd: the scenario select lists every mission)


static func title_world() -> Pd2World:
	var tables := GameData.tables("dash")
	var w := Pd2World.new(tables.machines, tables.launchers, tables.ammo, PackedByteArray(), 255)
	w.n_units = 254
	var img: Array = tables.get("data_image", [])
	if img.size() == 2:
		w.static_mem[img[0]] = img[1]
	var sv: Array = GameData.save_image("dash")
	if sv.size() == 2:
		Debrief.load_image(w, sv[1])
	w.title_list = Title.saved_list
	if all_scenarios and img.size() == 2:
		var bytes: PackedByteArray = img[1].duplicate()
		for m in range(1, 0x17):
			bytes[Title.SCENARIO_OK + m - int(img[0])] = 1
		w.static_mem = w.static_mem.duplicate()
		w.static_mem[img[0]] = bytes
	return w


static func exe(va: int, args := []) -> String:
	return GameData.exe_text("dash", va, args)


## An exe pointer array's strings (the import's script_choices).
static func choice_texts(arr: int) -> Array:
	var out := []
	for p in GameData.tables("dash").get("script_choices", {}).get("%X" % arr, []):
		out.append(GameData.exe_text("dash", ("0x" + str(p)).hex_to_int()))
	return out


static func mission_name(m: int) -> String:
	var names := choice_texts(Title.MISSION_NAMES)
	return names[m] if m >= 0 and m < names.size() else "#%d" % m


## 0x498070's line for slot s (Title.slot_line): the save's mode (Campaign / One Shot /
## Rescue), its name (DS:0x50663E), the time (0x453900: the mission turn from DS:0x506651,
## for a save made in a battle; else 0x50CBD1's 編成) and the verb (0x519ED8 overwrite,
## 0x519EE8 load), format 0x519EF0.
static func slot_line(s: int, verb: int) -> String:
	var line: Variant = Title.slot_line(read("PD2REC%02d.BIN" % s), 0xFF, false)
	if not line is Array:
		return "%02d  %s" % [s + 1, GameData.ui_text("UI_SLOT_EMPTY")]
	var when: String = line[2] if line[2] != null else exe(Title.SLOT_SORTIE_TIME)
	# wsprintfA's format (%8s right-aligned, %-18s left-aligned, %-5s)
	return "%02d  %s" % [s + 1, GameData.exe_raw("dash", 0x519EF0) % [exe(line[0]), saved_name(line[1]), when, exe(verb)]]


## The save's name (Shift-JIS): the mission name it was copied from, found in the exe's
## data (the import's text for that address), else the bytes as ASCII.
static func saved_name(b: PackedByteArray) -> String:
	var img: Array = GameData.tables("dash").get("data_image", [])
	for p in GameData.tables("dash").get("script_choices", {}).get("%X" % Title.MISSION_NAMES, []):
		var addr := ("0x" + str(p)).hex_to_int()
		if img.size() == 2 and not b.is_empty():
			var data: PackedByteArray = img[1]
			var o := addr - int(img[0])
			if o >= 0 and o + b.size() < data.size() and data.slice(o, o + b.size()) == b and data[o + b.size()] == 0:
				return GameData.exe_text("dash", addr)
	return b.get_string_from_ascii()


## The sortie's save with its slot and answer chosen (rules.SaveHooks): files to user://saves.
class Writer extends Title.SaveHooks:
	var pick := 0x29
	var answer := 1
	var notes := []

	func slot() -> int:
		return pick

	func confirm(s: int) -> int:
		return answer

	func note(text: int) -> int:
		notes.append(text)
		return 0

	func write(name: String, data: PackedByteArray) -> bool:
		return SaveFiles.write(name, data)


## A save file's modified time as the local date (FindFirstFile's ftLastWriteTime through
## FileTimeToLocalFileTime): {} without the file.
static func modified_time(name: String) -> Dictionary:
	var p := DIR.path_join(name)
	if not FileAccess.file_exists(p):
		return {}
	var t := FileAccess.get_modified_time(p)
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return Time.get_datetime_dict_from_unix_time(t + bias)


# --- Advanced POWER DoLLS 2's saves (BRIEFn 154B:9 / 9A; Brief3.save / load) -----------
## PD2RECqs.BIN and kemuriqs.dat as the PC-98 programs write them, in user://adv, with
## their DOS time and date words (the file's key) and the directory's order kept in
## stamps.json (a port device: a file's own time cannot be set from Godot). A file not in
## it takes its modified time (local, seconds halved as DOS stamps them).
static var ADV_DIR := "user://adv"


static func _adv_stamps() -> Array:
	var p := ADV_DIR.path_join("stamps.json")
	if not FileAccess.file_exists(p):
		return []
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v if v is Array else []


## The disk as Brief3's save and load read it: {NAME: {data, time, date}} in directory order
static func adv_disk() -> Dictionary:
	var disk := {}
	var stamps := {}
	for e in _adv_stamps():
		stamps[str(e[0])] = e
	var names := []
	for e in _adv_stamps():
		names.append(str(e[0]))
	var d := DirAccess.open(ADV_DIR)
	var others := []
	if d != null:
		for f in d.get_files():
			if f != "stamps.json" and not names.has(f.to_upper()):
				others.append(f)
	others.sort()
	for f in others:
		names.append(f.to_upper())
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	for nm in names:
		var p := ADV_DIR.path_join(nm)
		if not FileAccess.file_exists(p):
			continue
		var time := 0
		var date := 0
		if stamps.has(nm):
			time = int(stamps[nm][1])
			date = int(stamps[nm][2])
		else:
			var t := Time.get_datetime_dict_from_unix_time(FileAccess.get_modified_time(p) + bias)
			time = (int(t.second) / 2) | int(t.minute) << 5 | int(t.hour) << 11
			date = int(t.day) | int(t.month) << 5 | ((int(t.year) - 1980) & 0x7F) << 9
		disk[nm] = {"data": FileAccess.get_file_as_bytes(p), "time": time, "date": date}
	return disk


## Write what a run changed (files new or different; none is deleted by BRIEFn's save)
static func adv_commit(before: Dictionary, after: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ADV_DIR)
	var marks := {}
	for e in _adv_stamps():
		marks[str(e[0])] = [e.size() > 3 and bool(e[3]), str(e[4]) if e.size() > 4 else ""]
	for nm in after:
		var f: Dictionary = after[nm]
		if before.has(nm) and before[nm].data == f.data and before[nm].time == f.time and before[nm].date == f.date:
			continue
		marks[nm] = [fix_bugs, rules]
		var fa := FileAccess.open(ADV_DIR.path_join(nm), FileAccess.WRITE)
		if fa != null:
			fa.store_buffer(f.data)
	var st := []
	for nm in after:
		st.append([nm, after[nm].time, after[nm].date] + marks.get(nm, [false, ""]))
	var fs := FileAccess.open(ADV_DIR.path_join("stamps.json"), FileAccess.WRITE)
	if fs != null:
		fs.store_string(JSON.stringify(st))


## DOS's clock now: [hour, minute, second, year, month, day] (local)
static func dos_now() -> Array:
	var t := Time.get_datetime_dict_from_system()
	return [int(t.hour), int(t.minute), int(t.second), int(t.year), int(t.month), int(t.day)]

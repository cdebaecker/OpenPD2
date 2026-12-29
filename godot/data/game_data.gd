extends Node
## Reads what engine/importer/pd2_import.py wrote to user://import from the player's own
## copy of the game. Nothing of the game is in the project itself.

const ROOT := "user://import"

var manifest: Dictionary = {}
var palette: Array = []
var _tables := {}
var _messages := {}
var _translations := {}
## "ja" shows the game's own text; "en" / "fr" use the translation tables when they have
## the message (translations/*.csv: res://translations, user://translations, the folder
## named by the PD2_TRANSLATIONS environment variable, or a PowerDolls2-content checkout
## next to this one), else the Japanese text.
var language := OS.get_locale_language()


func _ready() -> void:
	reload()


func available() -> bool:
	return not manifest.is_empty()


func reload() -> void:
	manifest = _json(ROOT + "/manifest.json")
	var pal: Dictionary = _json(ROOT + "/palette.json")
	palette = pal.get("tactical", [])
	_tables.clear()
	_messages.clear()
	_translations.clear()


func mission_count(campaign: String) -> int:
	return int(manifest.get("missions", {}).get(campaign, 0))


## Record tables of a campaign: machines (32 x 31 B), launchers (96 x 17 B), ammo (72 x 12 B),
## and the names (in English or French from translations/names.csv: _named).
func tables(campaign: String) -> Dictionary:
	var key := campaign + ":" + language
	if not _tables.has(key):
		var raw := _raw_tables(campaign)
		_tables[key] = raw if language == "ja" else _named(campaign, raw)
	return _tables[key]


## The name tables translated: machine_names (DS:0x50C265, "machine.<i>"), launcher_names
## (DS:0x50BDE5, "launcher.<id>"), ammo_names (DS:0x50C365, "ammo.<id>"), crew_names
## (DS:0x50BCB5 / 0x50BD4D, "crew.<i>.given" / ".family"), branches and ranks ("branch.<i>",
## "rank.<i>"); "<campaign>.<key>" first where the campaigns' texts differ. A name without a
## translation (or without Japanese) stays as Pd2.exe has it.
func _named(campaign: String, raw: Dictionary) -> Dictionary:
	var t := raw.duplicate()
	var adv := campaign.begins_with("adv")
	var nm := func(k: String, ja: Variant) -> Variant:
		if not (ja is String) or ja == "":
			return ja
		if adv:
			return _adv_name(k, ja)
		var tr := _translated("names", campaign + "." + k)
		if tr == "":
			tr = _translated("names", k)
		return tr if tr != "" else ja
	var mn := []
	for i in raw.machine_names.size():
		mn.append(nm.call("machine.%d" % i, raw.machine_names[i]))
	t.machine_names = mn
	for pair in [["launcher_names", "launcher"], ["ammo_names", "ammo"]]:
		var d := {}
		for k in raw[pair[0]]:
			d[k] = nm.call("%s.%s" % [pair[1], k], raw[pair[0]][k])
		t[pair[0]] = d
	for pair in [["branches", "branch"], ["ranks", "rank"]]:
		var a := []
		for i in raw[pair[0]].size():
			a.append(nm.call("%s.%d" % [pair[1], i], raw[pair[0]][i]))
		t[pair[0]] = a
	var cn := []
	for i in raw.crew_names.size():
		var e: Array = raw.crew_names[i]
		cn.append([nm.call("crew.%d.given" % i, e[0] if e.size() > 0 else ""), nm.call("crew.%d.family" % i, e[1] if e.size() > 1 else "")])
	t.crew_names = cn
	return t


## Advanced's names (adv1-3): the PC-98 tables are not Pd2.exe's index for index (BRIEF3 /
## TACTICSn add and reorder launchers and rounds, rename two machines, and have their own
## call signs past 29), so a name takes "adv.<key>" first, else the translation of the
## Pd2.exe entry with the same Japanese (the Plus Dash import's tables), else stays as the
## PC-98 program has it.
## BRIEF3's name table (tables/adv<n>.json "brief_names", TACTICSn's order), its launchers
## (0-95), machines (288-319) and rounds (352-447) translated as _adv_name does.
func adv_brief_names(campaign: String) -> Array:
	var key := campaign + ":brief:" + language
	if _tables.has(key):
		return _tables[key]
	var raw: Array = _raw_tables(campaign).get("brief_names", [])
	var out := []
	for i in raw.size():
		var ja: String = raw[i]
		var k := ""
		if i < 96:
			k = "launcher.%d" % i
		elif i >= 288 and i < 320:
			k = "machine.%d" % (i - 288)
		elif i >= 352 and i < 448:
			k = "ammo.%d" % (i - 352)
		out.append(_adv_name(k, ja) if k != "" and ja != "" and language != "ja" else ja)
	_tables[key] = out
	return out


## BRIEF3's crew-screen ranks (tables/adv<n>.json "brief_ranks", the 32 pointers DS:0x5D86):
## 0-15 Pd2.exe's ranks, 16-23 its branches (translated as _adv_name), the rest as they are.
func adv_brief_ranks(campaign: String) -> Array:
	var key := campaign + ":ranks:" + language
	if _tables.has(key):
		return _tables[key]
	var raw: Array = _raw_tables(campaign).get("brief_ranks", [])
	var out := []
	for i in raw.size():
		var ja: String = raw[i]
		var k := "rank.%d" % i if i < 16 else ("branch.%d" % (i - 16) if i < 24 else "")
		out.append(_adv_name(k, ja) if k != "" and ja != "" and language != "ja" else ja)
	_tables[key] = out
	return out


## BRIEF3's plan-screen strings (tables/adv<n>.json "brief_plan"): the mission's name
## (DS:0x5E79 by the mission, translated as names "adv.mission.<part>.<m>") and the version
## line (DS:0x8350, as it is).
func adv_mission_name(campaign: String, mission: int) -> String:
	var names: Array = _raw_tables(campaign).get("brief_plan", {}).get("missions", [])
	var ja: String = str(names[mission]) if mission >= 0 and mission < names.size() else ""
	if ja == "" or language == "ja":
		return ja
	return _adv_name("mission.%s.%d" % [campaign.trim_prefix("adv"), mission], ja)


## TACTICSn's area map texts (tables "area_texts": "enemy" = TACTICS3 DS:0x9084), translated
## as exe "adv.area.<key>", formatted by format_text when given arguments.
func adv_area_text(campaign: String, key: String, args := []) -> String:
	var t := _translated("exe", "adv.area." + key)
	if t == "":
		t = str(_raw_tables(campaign).get("area_texts", {}).get(key, ""))
	return format_text(t, args) if not args.is_empty() else t


## TACTICSn's data segment as the program starts (tables "data_image"), 64 KiB: [] without
## the import
func adv_tactics_ds(campaign: String) -> PackedByteArray:
	var img: Array = tables(campaign).get("data_image", [])
	if img.size() != 2:
		return PackedByteArray()
	var ds := PackedByteArray()
	ds.resize(0x10000)
	var b: PackedByteArray = img[1]
	for i in mini(b.size(), 0x10000 - int(img[0])):
		ds[int(img[0]) + i] = b[i]
	return ds


## REPORTn's data segment as the program starts (tables "report_image"), 64 KiB: [] without
## the import or without the part's REPORTn.EXE (part 1's is not found under that name)
func adv_report_ds(campaign: String) -> PackedByteArray:
	var img: Array = tables(campaign).get("report_image", [])
	if img.size() != 2:
		return PackedByteArray()
	var ds := PackedByteArray()
	ds.resize(0x10000)
	var b: PackedByteArray = img[1]
	for i in mini(b.size(), 0x10000 - int(img[0])):
		ds[int(img[0]) + i] = b[i]
	return ds


## REPORT3's strings that are Pd2.exe's, byte for byte (the unlock lists' titles, headers and
## words, the return messages and the note: their translations are Plus Dash's)
const REPORT_PD2 := {0x7FB8: 0x519728, 0x8002: 0x519780, 0x802F: 0x5197B8, 0x80B6: 0x519850,
	0x80FD: 0x5198A0, 0x814D: 0x5198FC, 0x8177: 0x519930, 0x81FB: 0x5199E0, 0x81B5: 0x519978,
	0x81B8: 0x51997C, 0x81BB: 0x519968, 0x81BE: 0x51996C, 0x81C1: 0x519970, 0x81C4: 0x519974,
	0x80B0: 0x519810, 0x80B3: 0x519814, 0x8274: 0x519A5C, 0x8299: 0x519A84, 0x825B: 0x517560}


## A REPORTn string by its address in REPORTn's data segment: its translation (exe.csv
## "report<part>.<ADDR>", else REPORT3's at its place there: Report3.addr3) or the Shift-JIS bytes as they are (sjis_text); a crew's given /
## family name, a machine's, launcher's or round's name (REPORT3's pointer tables DS:0x56A2
## / 0x56EE / 0x597A / 0x573A / 0x59FA) by its index in the part's name tables (translated
## as tables() does); REPORT_PD2's by Plus Dash's translations; 有 / 無 as yes_no_cell.
func report_text(campaign: String, addr: int) -> String:
	var ds := _report_cached(campaign)
	if ds.is_empty():
		return ""
	if language != "ja":
		var a3 := Report3.addr3(addr, int(campaign.trim_prefix("adv")))   # (REPORT3's address)
		if a3 == 0x5D6C or a3 == 0x5D6F:          # 有 / 無 in the crews' 2-column cells
			return yes_no_cell(campaign, a3 == 0x5D6C)
		if REPORT_PD2.has(a3):
			return exe_raw(campaign, int(REPORT_PD2[a3]))
		for t in [[0x56A2, 38, "crew", 0], [0x56EE, 38, "crew", 1], [0x597A, 32, "machine", -1],
				[0x573A, 96, "launcher", -1], [0x59FA, 96, "ammo", -1]]:
			for i in int(t[1]):
				if (ds[t[0] + 2 * i] | ds[t[0] + 2 * i + 1] << 8) == addr:
					var tb := tables(campaign)
					match str(t[2]):
						"crew":
							return str(tb.crew_names[i][t[3]])
						"machine":
							return str(tb.machine_names[i])
						"launcher":
							return str(tb.get("launcher_names", {}).get(str(i), ""))
						_:
							return str(tb.get("ammo_names", {}).get(str(i), ""))
		var tr := _translated("exe", "report%s.%X" % [campaign.trim_prefix("adv"), addr])
		if tr == "" and a3 >= 0:              # (REPORT / REPORT2 hold REPORT3's strings, moved)
			tr = _translated("exe", "report3.%X" % a3)
		if tr != "":
			return tr
	var b := PackedByteArray()
	var a := addr
	while a < 0x10000 and ds[a] != 0:
		b.append(ds[a])
		a += 1
	return sjis_text(campaign, b)


var _report_ds_cache := {}


func _report_cached(campaign: String) -> PackedByteArray:
	if not _report_ds_cache.has(campaign):
		_report_ds_cache[campaign] = adv_report_ds(campaign)
	return _report_ds_cache[campaign]


## TACTICSn's world (Brief3.world_from_tactics) on data segment ds, with the part's PC-98
## records; null without the import
func adv_tactics_world(campaign: String, ds: PackedByteArray) -> Pd2World:
	var t := _raw_tables(campaign)
	if ds.is_empty() or t.get("machines", PackedByteArray()).is_empty():
		return null
	var w := Brief3.world_from_tactics(ds, t.machines, t.launchers_pc98, t.ammo_pc98)
	if w != null:
		w.map_chg = tables(campaign).get("map_chg", [])     # (the PC-98 MAP_CHG.PCK: the scripts' map patches)
	return w


## The mission names' bytes as BRIEF3 has them (DS:0x5E79; its save copies them to DS:0x122)
func adv_mission_raw(campaign: String) -> Array:
	var out := []
	for e in _raw_tables(campaign).get("brief_plan", {}).get("missions_raw", []):
		out.append(Marshalls.base64_to_raw(e))
	return out


## Shift-JIS bytes a PC-98 program built (tables "sjis", adv_import.sjis_table) as text: a
## byte below 0x80 as it is, 0xA1-0xDF the half-width kana, a lead byte with its trail; ・
## where cp932 has none. NUL ends it.
func sjis_text(campaign: String, b: PackedByteArray) -> String:
	var t: Dictionary = _raw_tables(campaign).get("sjis", {})
	var kana: String = t.get("kana", "")
	var pairs: Dictionary = t.get("pairs", {})
	var out := ""
	var i := 0
	while i < b.size() and b[i] != 0:
		var c := b[i]
		if c < 0x80:
			out += char(c)
		elif c >= 0xA1 and c <= 0xDF:
			out += kana[c - 0xA1] if kana.length() == 63 else "・"
		elif pairs.has("%02X" % c) and i + 1 < b.size() and b[i + 1] >= 0x40 and b[i + 1] <= 0xFC:
			out += str(pairs["%02X" % c])[b[i + 1] - 0x40]
			i += 1
		else:
			out += "・"
		i += 1
	return out


func adv_version_line(campaign: String) -> String:
	return str(_raw_tables(campaign).get("brief_plan", {}).get("version", ""))


## The plan screen's 16 colours (DS:0x854C, PLAN_G.GCP's): [] with an older import.
func adv_plan_palette(campaign: String) -> Array:
	var out := []
	for c in _raw_tables(campaign).get("brief_plan", {}).get("palette", []):
		out.append(Color8(int(c[0]), int(c[1]), int(c[2])))
	return out


func _adv_name(k: String, ja: String) -> String:
	var tr := _translated("names", "adv." + k)
	if tr != "":
		return tr
	var parts := k.split(".")
	var list: String = {"machine": "machine_names", "launcher": "launcher_names", "ammo": "ammo_names",
		"branch": "branches", "rank": "ranks", "crew": "crew_names"}.get(parts[0], "")
	if list == "":
		return ja
	var dash := _raw_tables("dash")
	var src: Variant = dash.get(list, [])
	var keys: Array = src.keys() if src is Dictionary else range(src.size())
	for j in keys:
		var d: Variant = src[j]
		if parts[0] == "crew":
			d = d[0 if parts[2] == "given" else 1] if d is Array and d.size() > 1 else ""
		if d is String and d == ja:
			var key := "%s.%s" % [parts[0], str(j)] + ("." + parts[2] if parts[0] == "crew" else "")
			# as _named looks Plus Dash's names up: its own row first, then the shared one
			var t2 := _translated("names", "dash." + key)
			if t2 == "":
				t2 = _translated("names", key)
			return t2 if t2 != "" else ja
	return ja


func _raw_tables(campaign: String) -> Dictionary:
	if not _tables.has(campaign):
		var doc: Dictionary = _json("%s/tables/%s.json" % [ROOT, campaign])
		var t := {
			"machines": _join(doc.get("machines", [])),
			"launchers": _join(doc.get("launchers", [])),
			"ammo": _join(doc.get("ammo", [])),
			"machine_names": doc.get("machine_names", []),
			"machine_codes": doc.get("machine_codes", []),
			"area_texts": doc.get("area_texts", {}),
			"launcher_codes": doc.get("launcher_codes", {}),
			"launcher_short": doc.get("launcher_short", []),
			"ammo_codes": doc.get("ammo_codes", []),
			"ammo_long": doc.get("ammo_long", []),
			"branches": doc.get("branches", []),
			"ranks": doc.get("ranks", []),
			"launcher_names": doc.get("launcher_names", {}),
			"ammo_names": doc.get("ammo_names", {}),
			"crew_names": doc.get("crew_names", []),
			"crew": Marshalls.base64_to_raw(doc.get("crew", "")),
			"call_signs": doc.get("call_signs", []),
			# Advanced: TACTICSn's whole name table (DS:0x586E, TACTICS1's address; untranslated)
			"names": doc.get("names", []),
			"exe_text": doc.get("exe_text", {}),
			"script_choices": doc.get("script_choices", {}),
			"map_chg": doc.get("map_chg", []).map(func(e): return Marshalls.base64_to_raw(e)),
			"data_image": [int(doc.data_image[0]), Marshalls.base64_to_raw(doc.data_image[1])] if doc.has("data_image") else [],
			"report_image": [int(doc.report_image[0]), Marshalls.base64_to_raw(doc.report_image[1])] if doc.get("report_image", []).size() == 2 else [],
			"report_palette": doc.get("report_palette", []).map(func(c): return Color8(int(c[0]), int(c[1]), int(c[2]))),
			"score_palette": doc.get("score_palette", []).map(func(c): return Color8(int(c[0]), int(c[1]), int(c[2]))),
			# Advanced (adv1-3): the records as the PC-98 programs keep them (BRIEFn's armament)
			"launchers_pc98": _join(doc.get("launchers_pc98", [])),
			"ammo_pc98": _join(doc.get("ammo_pc98", [])),
			"brief_names": doc.get("brief_names", []),
			"brief_data": doc.get("brief_data", []),
			"brief_ranks": doc.get("brief_ranks", []),
			"brief_plan": doc.get("brief_plan", {}),
			"sjis": doc.get("sjis", {}),
		}
		_tables[campaign] = t
	return _tables[campaign]


## Advanced POWER DoLLS 2 (PC-98, adv_import.py): the parts the import found (1-3), each
## read as the campaign "adv<part>" by tables(), mission(), map_texture(), battle_text().
func adv_parts() -> Array:
	var m: Dictionary = _json(ROOT + "/adv/manifest.json")
	var out := []
	for k in m.get("parts", {}):
		out.append(int(k))
	out.sort()
	return out


## PD2SHELL's campaign list (adv/shell.json): {"campaigns": the three campaigns and the
## scenario select, "kinds": サブ / メイン / ビギナー, "start": the start question's format}.
func adv_shell() -> Dictionary:
	return _json(ROOT + "/adv/shell.json")


## The PC-98 new game's sources (adv/save.json): {"base", "image": SAVEDATA.ORG decoded,
## "makeinit_ds": MAKEINIT's data segment}, or {} without the import.
func adv_save() -> Dictionary:
	var doc: Dictionary = _json(ROOT + "/adv/save.json")
	if not doc.has("image"):
		return {}
	return {"base": int(doc.base), "image": Marshalls.base64_to_raw(doc.image),
			"makeinit_ds": Marshalls.base64_to_raw(doc.makeinit_ds)}


## MAKEINIT's data segment as its main leaves it before "1" / "2": its own image (SAVEDATA.ORG's
## bytes), DS:0x8C = 0xFF, DS:0x8F = 0; empty without the import.
func adv_makeinit_ds() -> PackedByteArray:
	var sv := adv_save()
	if sv.is_empty():
		return PackedByteArray()
	var ds: PackedByteArray = sv.makeinit_ds
	ds.resize(0x10000)
	ds[0x8C] = 0xFF
	ds[0x8F] = 0
	return ds


## A new campaign for part `part` as the PC-98 programs build it: MAKEINIT "0" on
## SAVEDATA.ORG (Brief3.new_game), the SAVEDATA.TMP it writes (Brief3.save_image) read back
## by BRIEFn, then BRIEFn's mission load (Brief3.mission_load: INITq / NPCq, chunk DS:0x121 -
## 1, from the import's missions). BRIEFn's data segment (0x10000 B), or empty without the
## import or with a chunk missing. mission_no: that mission instead (tests/adv_autoplay.gd).
func adv_new_campaign(part: int, mission_no := 0) -> PackedByteArray:
	var sv := adv_save()
	if sv.is_empty():
		return PackedByteArray()
	var ds := PackedByteArray()
	ds.resize(0x10000)
	var img: PackedByteArray = sv.image
	for i in img.size():
		ds[int(sv.base) + i] = img[i]
	Brief3.new_game(ds, sv.makeinit_ds, part)
	if mission_no > 0:
		ds[0x121] = mission_no
	var tmp := Brief3.save_image(ds)
	ds.fill(0)
	for i in tmp.size():
		ds[Brief3.SAVE_BASE + i] = tmp[i]
	var chunk := func(name: PackedByteArray, index: int) -> PackedByteArray:
		var s := name.get_string_from_ascii()
		var key := "init" if s.begins_with("INIT") else "npc"
		var q := s.substr(key.length(), 1)
		if not q.is_valid_int() or s.substr(key.length() + 1) != ".PCK":
			return PackedByteArray()
		var doc := mission("adv" + q, index)
		return doc.get(key, PackedByteArray())
	if not Brief3.mission_load(ds, chunk):
		return PackedByteArray()
	return ds


## The plan screen's world for a new campaign of part `part`: adv_new_campaign's data segment,
## BRIEFn's entry (Brief3.entry: the mission's SCN_MIS record from the import), then
## Brief3.world_from_ds on the part's PC-98 records. null without the import, with a chunk
## missing or a mission outside the part's. 2-7 (probes) is fought with what 2-6 left: 2-6's world, its number 7.
func adv_brief3_world(part: int, mission_no := 0) -> Pd2World:
	var last := part == 2 and mission_no == 7
	var ds := adv_new_campaign(part, 6 if last else mission_no)
	if ds.is_empty():
		return null
	var doc := mission("adv%d" % part, ds[0x121] - 1)
	var patches := []
	if Brief3.entry(ds, doc.get("record", PackedByteArray()), part, patches) != 1:
		return null
	if last:
		ds[0x121] = 7
	return _brief_world(part, ds, patches)


func _brief_world(part: int, ds: PackedByteArray, patches: Array) -> Pd2World:
	var t := _raw_tables("adv%d" % part)
	var w := Brief3.world_from_ds(ds, t.machines, t.launchers_pc98, t.ammo_pc98)
	w.adv_part = part
	Brief3.patch_records(w, patches)
	return w


## BRIEFn started again by CONTROL (after REPORTn or a battle's 0xC0): BRIEF3 main 1950:0
## reads the hand-over SAVEDATA.TMP (154B:566 at DS:0x11C; disk: SaveFiles.adv_disk()), then
## the mission load (Brief3.mission_load) and the entry, as adv_brief3_world does for a new
## campaign ("tactics" in place of "": 2-7, no briefing, the battle reads the same disk). reg_unit.dat and userdisk.id are read before it (not modelled here: the port's
## registers are the armament screen's; no install disk). [world, ""] or [null, fault]:
## "read" for the save's failure (BRIEF3 shows its message and exits 1), else what failed.
func adv_brief3_world_from_disk(part: int, disk: Dictionary) -> Array:
	var ds := PackedByteArray()
	ds.resize(0x10000)
	if Brief3.save_read(ds, disk, Brief3.HANDOVER) != 0:
		return [null, "read"]
	var chunk := func(name: PackedByteArray, index: int) -> PackedByteArray:
		var s := name.get_string_from_ascii()
		var key := "init" if s.begins_with("INIT") else "npc"
		var q := s.substr(key.length(), 1)
		if not q.is_valid_int() or s.substr(key.length() + 1) != ".PCK":
			return PackedByteArray()
		return mission("adv" + q, index).get(key, PackedByteArray())
	if not Brief3.mission_load(ds, chunk):
		return [null, "mission_load"]
	var doc := mission("adv%d" % part, ds[0x121] - 1)
	var patches := []
	match Brief3.entry(ds, doc.get("record", PackedByteArray()), part, patches):
		1: return [_brief_world(part, ds, patches), ""]
		2: return [_brief_world(part, ds, []), "tactics"]
	return [null, "entry"]


## A campaign's new-game state (SAVEDATA.ORG's memory image, from <campaign>/save.json):
## [base address, bytes], or [] with an older import.
func save_image(campaign: String) -> Array:
	var doc: Dictionary = _json("%s/%s/save.json" % [ROOT, campaign])
	if not doc.has("image"):
		return []
	return [int(doc.base), Marshalls.base64_to_raw(doc.image)]


## The campaign's REG_UNIT.DAT as shipped (the armament screen's ten registers), or [].
func reg_unit_shipped(campaign: String) -> PackedByteArray:
	var doc: Dictionary = _json("%s/%s/save.json" % [ROOT, campaign])
	return Marshalls.base64_to_raw(doc.get("reg_unit", ""))


## A text of Pd2.exe's own (the import's exe_text, by address), translated (exe.csv: the
## address in hex) and formatted.
func yes_no_cell(campaign: String, on: bool) -> String:
	## 有 / 無 (DS:0x50CBB3 / 0x50CBB6) in a list's 2-column cell (the recruits' list, the
	## roster, the pilot choice: their headers give each 2 columns); engine-side: a wider
	## translation keeps its first letter, padded to 2
	var t := exe_text(campaign, 0x50CBB3 if on else 0x50CBB6)
	var wide := _cols(exe_text(campaign, 0x50CBB3)) > 2 or _cols(exe_text(campaign, 0x50CBB6)) > 2
	return t.substr(0, 1) + " " if wide else t


static func _cols(t: String) -> int:
	## the text's columns (a full-width character 2, as GameWindow.text_cols counts them)
	var n := 0
	for i in t.length():
		var c := t.unicode_at(i)
		n += 2 if (c >= 0x2E80 and not (c >= 0xFF61 and c <= 0xFF9F)) else 1
	return n


func exe_text(campaign: String, va: int, args := []) -> String:
	return format_text(exe_raw(campaign, va), args)


## The same text unformatted (for the texts the game formats with wsprintfA).
func exe_raw(campaign: String, va: int) -> String:
	var t := _translated("exe", "%X" % va)
	if t == "":
		t = str(tables(campaign).get("exe_text", {}).get("%X" % va, ""))
	return t


## A mission's data, with the base64 blobs decoded to PackedByteArrays.
func mission(campaign: String, index: int) -> Dictionary:
	var doc: Dictionary = _json("%s/%s/missions/m%02d.json" % [ROOT, campaign, index])
	for k in ["record", "init", "roster", "npc", "S", "M", "H"]:
		doc[k] = Marshalls.base64_to_raw(doc.get(k, ""))
	return doc


func map_texture(campaign: String, index: int) -> Texture2D:
	var path := "%s/%s/maps/m%02d.png" % [ROOT, campaign, index]
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	return ImageTexture.create_from_image(img) if img else null


## The mission's 256 tiles, 16 a row (null with an import made before they were exported).
func tile_sheet(campaign: String, index: int) -> Texture2D:
	var path := "%s/%s/maps/t%02d.png" % [ROOT, campaign, index]
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	return ImageTexture.create_from_image(img) if img else null


## Machine `to` shown under machine `by`'s names (TACTICS1's mission 1: its two pointers).
func machine_named(campaign: String, to: int, by: int) -> void:
	for t in [_raw_tables(campaign), tables(campaign)]:
		for k in ["machine_names", "machine_codes"]:
			var a: Array = t.get(k, [])
			if maxi(to, by) < a.size():
				a[to] = a[by]


## A battle message (WMES.PCK, as message_text 0x471A00 reads it), translated, with its
## arguments filled in by format_text (0x435B10). `entry` is the WMES entry (DS:0x50663D - 1,
## the mission's chunk); ids 0x1A3 and up hold the same text in every entry of both campaigns.
func battle_text(campaign: String, id: int, args := [], entry := 0) -> String:
	return format_text(battle_raw(campaign, id, entry), args)


## A battle message's text before format_text (its format codes kept), translated.
func battle_raw(campaign: String, id: int, entry := 0) -> String:
	if not _messages.has(campaign):
		_messages[campaign] = _json("%s/%s/messages.json" % [ROOT, campaign])
	var tables: Array = _messages[campaign].get("wmes", [])
	var ja := ""
	if entry < tables.size() and id < tables[entry].size():
		ja = tables[entry][id]
	if ja == "" and not tables.is_empty():
		return ""                           # a line the entry leaves empty stays empty
	# a mission's own messages differ between entries: "<campaign>.<entry>.<id>" first,
	# then "<campaign>.<id>" (the radio lines differ between campaigns), then "<id>"
	var t := _translated("wmes", "%s.%d.%X" % [campaign, entry, id])
	if t == "":
		t = _translated("wmes", "%s.%X" % [campaign, id])
	if t == "":
		t = _translated("wmes", "%X" % id)
	if t == "":
		t = ja
	return t


## The radio's call sign n (DS:0x50C7E5, the campaign's set), translated (callsigns.csv,
## key "<campaign>.<n>", else "<n>"; the English names are the game's own and need none).
## A unit's name (a group's +0): the call-sign table's entry 39 + i in Pd2.exe (DS:0x50C881),
## 54 + i in Advanced (BRIEF3's DS:0x5D38, TACTICSn's name table 640 + 54).
func unit_name(campaign: String, i: int) -> String:
	return call_sign(campaign, (54 if campaign.begins_with("adv") else 39) + i)


func call_sign(campaign: String, n: int) -> String:
	var signs: Array = tables(campaign).call_signs
	if campaign.begins_with("adv"):
		# (the PC-98 call signs, translated as Pd2.exe's entry with the same text: _adv_name)
		var raw: String = signs[n] if n >= 0 and n < signs.size() else ""
		var a := _translated("callsigns", "adv.%d" % n)
		if a != "":
			return a
		var ds: Array = _raw_tables("dash").call_signs
		var j := ds.find(raw)
		var t2 := _translated("callsigns", "%d" % j) if raw != "" and j >= 0 else ""
		return t2 if t2 != "" else raw
	var t := _translated("callsigns", "%s.%d" % [campaign, n])
	if t == "":
		t = _translated("callsigns", "%d" % n)
	if t != "":
		return t
	return signs[n] if n >= 0 and n < signs.size() else ""


## A call sign's short form (callsigns.csv "<n>.short", engine-side, for the boxes a
## translation is too long for); "" when none (and in Japanese).
func call_sign_short(n: int) -> String:
	return _translated("callsigns", "%d.short" % n)


## A debrief text (RMES.SLD, which 0x4719D0 loads for the debrief 0x48FA40), translated
## (rmes.csv: "<campaign>.<id>") or the game's own; an empty line stays empty.
## An RMES text as written (translated), its codes, 0x0C, CR and '@' kept for the window
## printer.
func debrief_raw(campaign: String, id: int) -> String:
	if not _messages.has(campaign):
		_messages[campaign] = _json("%s/%s/messages.json" % [ROOT, campaign])
	var lines: Array = _messages[campaign].get("rmes", [])
	var ja: String = lines[id] if id >= 0 and id < lines.size() else ""
	if ja.strip_edges() == "":
		return ""
	var t := _translated("rmes", "%s.%X" % [campaign, id])
	return t if t != "" else ja


func debrief_text(campaign: String, id: int) -> String:
	if not _messages.has(campaign):
		_messages[campaign] = _json("%s/%s/messages.json" % [ROOT, campaign])
	var lines: Array = _messages[campaign].get("rmes", [])
	var ja: String = lines[id] if id >= 0 and id < lines.size() else ""
	if ja.strip_edges() == "":
		return ""
	var t := _translated("rmes", "%s.%X" % [campaign, id])
	# the game's page breaks (0x0C), line breaks (CR) and waits for a click (@)
	var out := format_text(t if t != "" else ja, [])
	return out.replace(char(12), "").replace(char(13), char(10)).replace("@", char(10)).strip_edges()


## A title note (MES0.SLD, which 0x471990 loads for the title; message_text there reads
## it), translated (mes.csv: "mes0.<id>") or the game's own.
func title_note(id: int) -> String:
	if not _messages.has("dash"):
		_messages["dash"] = _json("%s/%s/messages.json" % [ROOT, "dash"])
	var lines: Array = _messages["dash"].get("mes0", [])
	var t := _translated("mes", "mes0.%X" % id)
	if t == "":
		t = lines[id] if id >= 0 and id < lines.size() else ""
	return format_text(t, [])


## A base-screen message (MES.PCK, which message_text reads while DS:0x50663A = 0: the
## sortie screen, the briefing), translated (mes.csv: "<campaign>.<entry>.<id>", then
## "<campaign>.<id>", then "<id>") and formatted; a line the entry leaves empty stays empty.
func base_text(campaign: String, id: int, args := [], entry := 0) -> String:
	return format_text(base_raw(campaign, id, entry), args)


## A mission's MES text as the program has it (its form feeds and '@' in place), "" when none.
func message_ja(campaign: String, id: int, entry := 0) -> String:
	if not _messages.has(campaign):
		_messages[campaign] = _json("%s/%s/messages.json" % [ROOT, campaign])
	var tables: Array = _messages[campaign].get("mes", [])
	return tables[entry][id] if entry < tables.size() and id < tables[entry].size() else ""


## A base-screen message as written (translated), its format codes unexpanded.
func base_raw(campaign: String, id: int, entry := 0) -> String:
	var ja := message_ja(campaign, id, entry)
	if ja == "":
		return ""
	var t := _translated("mes", "%s.%d.%X" % [campaign, entry, id])
	if t == "":
		t = _translated("mes", "%s.%X" % [campaign, id])
	if t == "":
		t = _translated("mes", "%X" % id)
	if t == "":
		t = ja
	return t


func adv_save_text(campaign: String, b: PackedByteArray) -> String:
	## BRIEF3's save texts (Shift-JIS bytes, sjis_text); in English and French the
	## program's Japanese words and mission names put in the translations, padded to the
	## same width so the columns stay (Brief3.sjis_len)
	var t := sjis_text(campaign, b)
	if language == "ja":
		return t
	var pairs := []
	for k in ["NEW", "OLD", "OTHER", "TMP", "FORMATION", "N_OLD", "N_OTHER", "N_TMP", "DONE", "OVERWRITE", "LOAD"]:
		pairs.append([ADV_SAVE_JA[k], ui_text("UI_ADV_SAVE_" + k), k in ["NEW", "OLD", "OTHER", "TMP", "FORMATION"]])
	var raw := adv_mission_raw(campaign)
	for m in range(1, raw.size()):
		pairs.append([sjis_text(campaign, raw[m]), adv_mission_name(campaign, m), true])
	for pr in pairs:
		var ja: String = pr[0]
		if ja == "" or t.find(ja) < 0:
			continue
		var tr: String = pr[1]
		if pr[2]:
			var wd := Brief3.sjis_len(ja)
			if Brief3.sjis_len(tr) < wd:
				tr += " ".repeat(wd - Brief3.sjis_len(tr))
		t = t.replace(ja, tr)
	return t


## BRIEF3's save texts as text (rules.ADV_SAVE_TEXTS), for adv_save_text's translations
const ADV_SAVE_JA := {"NEW": "新規セーブデータ", "OLD": "古いデータです", "OTHER": "別のキャンペーン",
		"TMP": "非セーブデータ", "FORMATION": "編成", "N_OLD": "古いデータです",
		"N_OTHER": "異なるキャンペーンのデータです", "N_TMP": "セーブされたデータではありません",
		"DONE": "セーブ完了", "OVERWRITE": "を上書きします", "LOAD": "をロードします"}


## An engine UI string (translations/ui.csv): the language's column, else English, else the key.
func ui_text(key: String) -> String:
	if not _translations.has("ui"):
		_translations["ui"] = _load_csv("ui")
	var row: Dictionary = _translations["ui"].get(key, {})
	return row.get(language, row.get("en", key))


func _translated(table: String, key: String) -> String:
	if language == "ja":
		return ""
	if not _translations.has(table):
		_translations[table] = _load_csv(table)
	var row: Dictionary = _translations[table].get(key, {})
	return row.get(language, "")


static func _load_csv(table: String) -> Dictionary:
	var dirs := ["res://translations", "user://translations"]
	if OS.has_environment("PD2_TRANSLATIONS"):
		dirs.append(OS.get_environment("PD2_TRANSLATIONS"))
	# a development checkout next to the content repository (D:/Dev/PowerDolls2-content)
	dirs.append(ProjectSettings.globalize_path("res://").path_join("../../../PowerDolls2-content/translations").simplify_path())
	var out := {}
	for d in dirs:
		var f := FileAccess.open("%s/%s.csv" % [d, table], FileAccess.READ)
		if f == null:
			continue
		var head := f.get_csv_line()
		while not f.eof_reached():
			var row := f.get_csv_line()
			if row.size() < 2 or row[0] == "":
				continue
			var cells := {}
			for i in range(1, mini(row.size(), head.size())):
				if row[i] != "":
					# (a checkout with CRLF line ends gives a quoted multi-line cell CR LF: one break)
					cells[head[i]] = row[i].replace("\r\n", "\n")
			out[row[0]] = cells
	return out


## format_text (0x435B10): %% is a percent sign; %[width] then d / l (decimal, padded with
## spaces on the left to the width), x (upper-case hex; decimal when negative), s (padded
## on the right and cut to the width), c (one character). %aHH and %b (which takes an
## argument) set the colour and print nothing here. A backslash then n or r is a line break.
## '@' is left in: the game's window printer (0x438FE0) waits for a click there.
static func format_text(t: String, args: Array) -> String:
	var out := ""
	var ai := 0
	var i := 0
	while i < t.length():
		var c := t[i]
		if c == "\\" and i + 1 < t.length() and (t[i + 1] == "n" or t[i + 1] == "r"):
			out += "
"
			i += 2
			continue
		if c != "%":
			out += c
			i += 1
			continue
		i += 1
		if i >= t.length():
			break
		if t[i] == "%":
			out += "%"
			i += 1
			continue
		var wd := ""
		while i < t.length() and t[i] >= "0" and t[i] <= "9":
			wd += t[i]
			i += 1
		var width := mini(int(wd), 80) if wd != "" else 0
		if i >= t.length():
			break
		var k := t[i]
		i += 1
		var a: Variant = args[ai] if ai < args.size() else 0
		match k:
			"d", "l", "x":
				ai += 1
				var n := int(a)
				if k == "d":
					n = ((n & 0xFFFF) ^ 0x8000) - 0x8000      # a short
				var v := ("%X" % n) if k == "x" and n >= 0 else str(n)
				out += " ".repeat(maxi(0, width - v.length())) + v
			"s":
				# the width counts Shift-JIS bytes (0x435B10): a double-byte character counts
				# 2 and is copied while the count is below the width
				ai += 1
				var v := str(a)
				var n := 0
				for ch in v:
					var u := ch.unicode_at(0)
					if width == 0 or n < width:
						out += ch
					n += 1 if _single_byte(u) else 2
				if n < width:
					out += " ".repeat(width - n)
			"c":
				ai += 1
				out += char(int(a)) if a is int else str(a)
			"a":
				i += 2
			"b":
				ai += 1
	return out


## A character's width in the game's Shift-JIS text: ASCII and the half-width kana are one
## byte; the translations' Latin letters with accents (no Shift-JIS form) count one too.
static func _single_byte(u: int) -> bool:
	return u < 0x80 or (u >= 0xFF61 and u <= 0xFF9F) or (u >= 0xC0 and u <= 0x24F and u != 0xD7 and u != 0xF7)


## A prompt's text and its choices: the choices start after the full-width space before the
## first choice and are split by
## '・' ("移動　・　中止"), as the texts are written (the popup builder 0x40C090 is not
## read yet); answer 0 is the first choice (the prompt's 0, checked in the emulated
## commands). Returns [text, [choices]].
static func prompt_parts(t: String) -> Array:
	var f := t.find("・")
	if f == -1:
		return [t, []]
	var cut := f
	while cut > 0 and t[cut - 1] == "　":
		cut -= 1
	while cut > 0 and t[cut - 1] != "　":
		cut -= 1
	var parts := []
	for p in t.substr(cut).split("・"):
		parts.append(p.replace("　", "").strip_edges())
	var head := t.substr(0, cut)
	while head.ends_with("　") or head.ends_with(" "):
		head = head.left(head.length() - 1)
	return [head, parts]


static func _join(parts: Array) -> PackedByteArray:
	var out := PackedByteArray()
	for p in parts:
		out.append_array(Marshalls.base64_to_raw(p))
	return out


static func _json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return {}
	var v = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v != null else {}

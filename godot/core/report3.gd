class_name Report3
## Advanced POWER DoLLS 2 (PC-98), part 3's debrief: REPORT3.EXE (rules.py report_*_pc98,
## emulated by tools/verify_pc98_report3.py; its map: notes/report3-map.md). CONTROL runs it
## after TACTICS3 ends with a code that has 0x80 (but 0xC0 / 0x81), with that code less 0x50
## as its one argument. Its save image lies at DS:0x8A (BRIEFn's DS:0x11C less 0x92): an
## image offset here is BRIEFn's less Brief3.SAVE_BASE.

const BASE := 0x8A                  # REPORT3's image: DS:0x8A .. 0x4841
const MISSION := 5                  # +5 (REPORT3 DS:0x8F, BRIEFn DS:0x121): the part's mission, 1-3
const CAMPAIGN := 0x4751            # +0x4751 (DS:0x47DB / BRIEFn 0x486D): the campaign mission word

## REPORT.EXE (part 1) and REPORT2.EXE (part 2) are REPORT3's build with their own main and
## data (rules.REPORT_DS_SHIFTS): REPORT3's DS address from [start, shift] on (shift null:
## their own data, not mapped). The functions here take REPORT3's addresses through addr().
const SHIFTS := {1: [[0, 0], [0x5D50, 18], [0x5FF0, null], [0x7F09, 438], [0x7F73, 427], [0x7FAE, 439],
		[0x8370, 440]], 2: [[0, 0], [0x7F15, 6], [0x7F73, -5], [0x8370, -4]], 3: [[0, 0]]}
static var part := 3                # the REPORTn modelled (main sets it)


static func addr(a: int, p := -1) -> int:
	## REPORT3's DS address a in REPORTn's (n = p, default part); -1 where n has its own data
	var sh: Variant = null
	for e in SHIFTS[part if p < 0 else p]:
		if a >= int(e[0]):
			sh = e[1]
	return -1 if sh == null else (a + int(sh)) & 0xFFFF


static func addr3(a: int, p := -1) -> int:
	## REPORTn's DS address a as REPORT3's (addr's inverse; -1 if none)
	var t: Array = SHIFTS[part if p < 0 else p]
	for i in t.size():
		if t[i][1] == null:
			continue
		var b: int = a - int(t[i][1])
		if b >= int(t[i][0]) and (i + 1 == t.size() or b < int(t[i + 1][0])):
			return b
	return -1


static func save_read(ds: PackedByteArray, disk: Dictionary, name := Brief3.HANDOVER) -> int:
	## a09:561: as Brief3.save_read, the image at BASE.
	return Brief3.save_read(ds, disk, name, BASE)


static func save_write(ds: PackedByteArray, disk: Dictionary, now: Array, name := Brief3.HANDOVER) -> void:
	## a09:375: as Brief3.save_write, the image at BASE.
	Brief3.save_write(ds, disk, name, now, BASE)


static func advance(ds: PackedByteArray, code: int, adv: bool, base := BASE) -> int:
	## REPORTn's advance (rules.report_advance_pc98), by part. REPORT3 356:1AC5: the part's
	## mission number at 2 or more (unsigned byte) with code 0x82 (failed): 0x81, game over.
	## Else without adv: 0. With adv: the number goes up by one (a byte); from 3: 0x80, the
	## part's end (the campaign word stays); else the campaign word = the new number + 0xE,
	## and 0. A failed mission 1 goes on to mission 2. REPORT2 356:1BBA: without adv 0; with
	## it mission 6 and 0x82: 0x81; mission 7: 0x80 for 0x80 / 0x83, else 0x81; mission 2 and
	## 0x82: + 2, else + 1; the word = the mission + 7, 0. REPORT 356:1B14, the part's
	## branches (from mission 3): without adv 0x81 for 0x82 at missions 2, 5, 7, else 0; with
	## it 1: 0x82 5, else 4 if mission 3's result byte is 0x80, else 6; 2: 0x82 0x81, else 5;
	## 3: 0x82 2, else 1; 4 and 6: 7; 5 and 7: 0x82 0x81, else 0x80; others no change; then
	## the word = the mission.
	var m := base + MISSION
	code &= 0xFFFF
	if part == 2:
		if not adv:
			return 0
		if ds[m] == 6 and code == 0x82:
			return 0x81
		if ds[m] == 7:
			return 0x80 if code == 0x80 or code == 0x83 else 0x81
		ds[m] = (ds[m] + (2 if ds[m] == 2 and code == 0x82 else 1)) & 0xFF
		_p16(ds, base + CAMPAIGN, ds[m] + 7)
		return 0
	if part == 1:
		var mis: int = ds[m]
		if not adv:
			return 0x81 if (mis == 2 or mis == 5 or mis == 7) and code == 0x82 else 0
		var r := 0
		match mis:
			1:
				ds[m] = 5 if code == 0x82 else (4 if ds[base + 0x470C] == 0x80 else 6)
			2:
				if code == 0x82:
					r = 0x81
				else:
					ds[m] = 5
			3:
				ds[m] = 2 if code == 0x82 else 1
			4, 6:
				ds[m] = 7
			5, 7:
				r = 0x81 if code == 0x82 else 0x80
		_p16(ds, base + CAMPAIGN, ds[m])
		return r
	if ds[m] >= 2 and code == 0x82:
		return 0x81
	if not adv:
		return 0
	var old: int = ds[m]
	ds[m] = (old + 1) & 0xFF
	if old == 3:
		return 0x80
	_p16(ds, base + CAMPAIGN, ds[m] + 0xE)
	return 0


static func counters(ds: PackedByteArray, base := BASE) -> Array:
	## 356:185A (rules.report_counters_pc98): the result screen's list and the missing /
	## wounded counters. Crew i < 64 (+0xFC + 16 i) is listed when its +4 is at most the
	## signed word +0x4755 (the mission within the part), +2 is 0 and bit 2 of record i's
	## first byte at +0x65B (the unit table, by the crew's number) is set. A listed crew
	## missing (+6 bit 0) gets the counter +7 = 1 if crew 1 or 0x16, wounded (bit 1) = 1 if
	## crew 0 or 0x16, else random(2) + 1 from the PC-98 generator on the word +0x4753.
	var rng := Pd2Random.new(ds[base + 0x4753] | ds[base + 0x4754] << 8, true)
	var lim: int = ds[base + 0x4755] | ds[base + 0x4756] << 8
	if lim >= 0x8000:
		lim -= 0x10000
	var out := []
	for i in 64:
		var c := base + 0xFC + 16 * i
		if ds[c + 4] > lim or ds[c + 2] != 0 or ds[base + 0x65B + 0x37 * i] & 4 == 0:
			continue
		out.append(i)
		var f: int = ds[c + 6]
		if f & 1:
			ds[c + 7] = 1 if i == 1 or i == 0x16 else (rng.roll(2) + 1) & 0xFF
		elif f & 2:
			ds[c + 7] = 1 if i == 0 or i == 0x16 else (rng.roll(2) + 1) & 0xFF
	ds[base + 0x4753] = rng.state & 0xFF
	ds[base + 0x4754] = rng.state >> 8
	return out


## The next-mission pass's screens (rules.ReportHooksPc98): the unlock lists ("machines",
## "launchers", "rounds", "crews" and the entries), the message box, the return messages
## ("wounded" / "missing" and the crew). play_safe takes the P18 path instead of the hang.
class Hooks:
	var play_safe := false
	var fix_bugs := false
	var safe_log := []

	func unlock(_kind: String, _idx: Array) -> void:
		pass

	func note(_text: PackedByteArray) -> void:
		pass

	func returned(_kind: String, _crew: int) -> void:
		pass


const NOTE := [0x89, 0xF0, 0x8F, 0x9C, 0x82, 0xC5, 0x82, 0xAB, 0x82, 0xDC, 0x82, 0xB5, 0x82, 0xA5,
		0x81, 0x5B, 0x82, 0xF1]                # 解除できましぇーん (REPORT3 DS:0x825B)
static var fault := ""                          # why next_mission stopped ("" none)


static func _g16(ds: PackedByteArray, a: int) -> int:
	return ds[a] | ds[a + 1] << 8


static func _p16(ds: PackedByteArray, a: int, v: int) -> void:
	ds[a] = v & 0xFF
	ds[a + 1] = (v >> 8) & 0xFF


static func _s16(v: int) -> int:
	return v - 0x10000 if v & 0x8000 else v


static func _s8(v: int) -> int:
	return v - 0x100 if v & 0x80 else v


static func _cdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return q if (a < 0) == (b < 0) else -q


static func _cmod(a: int, b: int) -> int:
	var r := absi(a) % absi(b)
	return -r if a < 0 else r


static func rand(ds: PackedByteArray, at := -1) -> int:
	## Borland C++'s rand (0:94F) on the dword DS:0x90F8 (1 at the start).
	at = addr(0x90F8) if at < 0 else at
	var v := ds[at] | ds[at + 1] << 8 | ds[at + 2] << 16 | ds[at + 3] << 24
	v = (v * 0x15A4E35 + 1) & 0xFFFFFFFF
	for i in 4:
		ds[at + i] = (v >> (8 * i)) & 0xFF
	return (v >> 16) & 0x7FFF


static func drop(ds: PackedByteArray, g: int, u: int) -> int:
	## b71:2C1(group record g, unit u) (rules.report_drop_pc98): the free list (DS:0x4752 /
	## 0x4754) rebuilt past 64; the slot found by the unit for crews above 27 (unit +0xB),
	## else by the crew; found: shifted out, the count down, the crew's +5 = 0xFF and back on
	## the free list (above 27 only while DS:0x8C is 0), 0; else 1.
	var lim := _s16(_g16(ds, 0x47DF))
	if _s16(_g16(ds, 0x4752)) > 0x40:
		_p16(ds, 0x4752, 0)
		for c in 64:
			var cr := 0x186 + 16 * c
			if ds[cr + 4] <= lim and ds[cr + 2] <= 2 and ds[cr + 5] == 0xFF and ds[cr + 6] & 3 == 0:
				var n := _g16(ds, 0x4752)
				ds[(0x4754 + n) & 0xFFFF] = c
				_p16(ds, 0x4752, n + 1)
	var cn := _s8(ds[(0x6F0 + 0x37 * u) & 0xFFFF])
	var want := u if cn > 0x1B else cn
	var i := 0
	while i < ds[g + 5]:
		if ds[(g + 6 + i) & 0xFFFF] == want:
			for d in range(i, ds[g + 5] - 1):
				ds[(g + 6 + d) & 0xFFFF] = ds[(g + 7 + d) & 0xFFFF]
			ds[g + 5] = (ds[g + 5] - 1) & 0xFF
			for d in range(ds[g + 5], 16):
				ds[(g + 6 + d) & 0xFFFF] = 0xFF
			if cn <= 0x1B or ds[0x8C] == 0:
				ds[(0x18B + 16 * cn) & 0xFFFF] = 0xFF
				var n := _g16(ds, 0x4752)
				ds[(0x4754 + n) & 0xFFFF] = cn & 0xFF
				_p16(ds, 0x4752, n + 1)
			return 0
		i += 1
	return 1


static func _lnow(ds: PackedByteArray) -> int:
	return _cmod(_s16((_g16(ds, 0x47DB) - 1) & 0xFFFF), 7) + 1


static func _count(ds: PackedByteArray, i: int, slot: int, k: int, stock: int) -> int:
	## 356:192D / 1981 / 19F8(i): stock + the eligible crews' units holding i, 255 at most.
	var lim := _s16(_g16(ds, 0x47DF))
	var n := 0
	for c in 64:
		var cr := 0x186 + 16 * c
		if ds[cr + 4] <= lim and ds[cr + 2] <= 2:
			var u := 0x6E5 + 0x37 * c
			for j in k:
				if _s8(ds[u + slot + 2 * j]) == i:
					n += 1
	return mini(n + ds[stock + i], 0xFF)


static func _clear_ids(ds: PackedByteArray, u: int) -> void:
	for k in 6:
		ds[u + 0xF + 2 * k] = 0xFF
	for j in 12:
		ds[u + 0x1B + 2 * j] = 0xFF


static func next_mission(ds: PackedByteArray, hooks: Hooks) -> bool:
	## main 0x46B-0x173E (rules.report_next_pc98) on REPORT3's whole data segment: the
	## unlocks, groups 0-11 emptied, the crews out of their groups, the missing / wounded
	## returns, the units reset and reloaded (with the original's slot slip), the stock
	## top-up with Borland's rand, the machines of the destroyed units given up; DS:0x47E1 =
	## 0, the header word DS:0x8A = 1. false (fault set) where the original hangs (P18 off).
	fault = ""
	var km1 := _s16((_g16(ds, 0x47DB) - 1) & 0xFFFF)
	var L := _cmod(km1, 7) + 1
	_p16(ds, 0x47DF, L & 0xFFFF)
	for t in [["machines", 0x4842, 0x1F, 32, 0x1D, 0x1C, 0x1E, 0xA6],
			["launchers", 0x4C22, 0x11, 96, 0xF, 0xE, 0x10, 0xC6],
			["rounds", 0x5282, 0xB, 96, 9, 8, 0xA, 0x126]]:
		var idx := []
		for i in int(t[3]):
			var r: int = t[1] + t[2] * i
			var st: int = t[7] + i
			if ds[st] < ds[r + t[4]]:
				ds[st] = ds[r + t[4]]
			if ds[r + t[5]] == 0 and ds[r + t[6]] == L:
				idx.append(i)
		if not idx.is_empty():
			hooks.unlock(t[0], idx)
	var cidx := []
	for i in 64:
		var c := 0x186 + 16 * i
		if ds[c + 4] == L and ds[c + 2] == 0:
			cidx.append(i)
			ds[0x6F0 + 0x37 * i] = i
			ds[0x71B + 0x37 * i] = 0
	if not cidx.is_empty():
		hooks.unlock("crews", cidx)
	for g in 12:
		var G := 0x3DAE + 0x23 * g
		while ds[G + 5] != 0:
			var before := ds.duplicate()
			for m in 16:
				var v: int = ds[G + 6 + m]
				if v != 0xFF:
					drop(ds, G, v)
					ds[(0x6E5 + 0x37 * v) & 0xFFFF] &= 0xFB
			if ds == before:
				if not hooks.play_safe:
					fault = "debrief: group %d keeps members it cannot drop (the original hangs)" % g
					return false
				hooks.safe_log.append(["P18", "debrief: group %d keeps members it cannot drop" % g])
				break
	# the crews out and the returns test L again from DS:0x47DB for each crew (a give-back
	# past the free list may change it); the reset and the top-up read DS:0x47DF
	for i in 64:
		var c := 0x186 + 16 * i
		if ds[c + 4] <= _lnow(ds) and ds[c + 2] <= 2:
			if ds[c + 5] != 0xFF:
				if drop(ds, (0x3DAE + 0x23 * ds[c + 5]) & 0xFFFF, i) != 0 and ds[c + 2] == 0:
					hooks.note(PackedByteArray(NOTE))
			ds[0x6E5 + 0x37 * i] &= 0xFB
	for i in 64:
		var c := 0x186 + 16 * i
		if ds[c + 4] > _lnow(ds) or ds[c + 2] > 2 or ds[c + 7] == 0xFF or ds[c + 6] & 3 == 0:
			continue
		ds[c + 7] = (ds[c + 7] - 1) & 0xFF
		if ds[c + 7] == 0 or i == 0 or i == 1 or i == 0x12:
			hooks.returned("wounded" if ds[c + 6] & 2 else "missing", i)
			ds[c + 6] &= 0xFC
			_clear_ids(ds, 0x6E5 + 0x37 * i)
	for i in 64:
		var c := 0x186 + 16 * i
		if ds[c + 4] > _s16(_g16(ds, 0x47DF)) or ds[c + 2] != 0:
			continue
		var u := 0x6E5 + 0x37 * i
		ds[u] &= 0x87
		ds[u + 1] = 0
		ds[u + 2] &= 0xF0
		if ds[u] & 3:
			_clear_ids(ds, u)
			ds[u] &= 0xFC
			ds[u + 0xC] = 0xFF
			continue
		for k in 6:
			if ds[u + 0xF + 2 * k] != 0xFF:
				ds[u + 0x10 + 2 * k] &= 0xCF
		for j in 12:
			if ds[u + 0x1B + 2 * j] == 0xFF:
				continue
			for k in 6:
				if ds[u + 0x10 + 2 * k] & 0xF == j:
					# (the original's slip: slot k, the weapon's number, is refilled, not j)
					var q: int = j if hooks.fix_bugs else k           # (B8)
					ds[u + 0x1C + 2 * q] = ds[(0x5282 + 0xB * _s8(ds[u + 0x1B + 2 * q])) & 0xFFFF] & 0x3F
					break
		var T := addr(0x92CA)
		for k in 6:
			var t := T + 2 * k
			if ds[u + 0xF + 2 * k] != 0xFF:
				var nib: int = ds[u + 0x10 + 2 * k] & 0xF
				ds[t] = ds[u + 0x1B + 2 * nib]
				ds[t + 1] = (ds[t + 1] & 0xC0) | (ds[u + 0x1C + 2 * nib] & 0x3F)
				ds[u + 0x10 + 2 * k] = (ds[u + 0x10 + 2 * k] & 0xF0) | ((k + 6) & 0xF)
			else:
				ds[t] = 0xFF
				ds[t + 1] &= 0xC0
		for k in 6:
			ds[u + 0x1B + 2 * (6 + k)] = ds[T + 2 * k]
			ds[u + 0x1C + 2 * (6 + k)] = ds[T + 1 + 2 * k] & 0x3F
			ds[u + 0x1B + 2 * k] = 0xFF
			ds[u + 0x1C + 2 * k] = 0
	for t in [[0x4842, 0x1F, 32, 0x1D, 0x1C, 0x1E, 0xA6, 0xC, 1, false],
			[0x4C22, 0x11, 96, 0xF, 0xE, 0x10, 0xC6, 0xF, 6, false],
			[0x5282, 0xB, 96, 9, 8, 0xA, 0x126, 0x1B, 12, true]]:
		var stock: int = t[6]
		for i in int(t[2]):
			var r: int = t[0] + t[1] * i
			if ds[r + t[4]] != 0 or ds[r + t[5]] > _s16(_g16(ds, 0x47DF)):
				continue
			var have := _count(ds, i, t[7], t[8], stock)
			var m: int = _s8(ds[r + t[3]]) if t[9] else ds[r + t[3]]
			var room: int = 0xFF - ds[stock + i]
			var add: int
			if m > have:
				add = m if room >= m else room
			else:
				add = _cdiv(rand(ds) * m, 0x8000) + 1
				if room < add:
					add = room
			ds[stock + i] = (ds[stock + i] + add) & 0xFF
			have = _count(ds, i, t[7], t[8], stock)
			if 3 * m < have:
				var ex := have - 3 * m
				ds[stock + i] = (ds[stock + i] - ex) & 0xFF if ds[stock + i] >= ex else 0
	for i in 0xFE:
		var u := 0x6E5 + 0x37 * i
		if ds[u + 0xC] != 0xFF and ds[u] & 1:
			_clear_ids(ds, u)
			ds[u + 0xC] = 0xFF
	ds[0x47E1] = 0
	_p16(ds, 0x8A, 1)
	return true


## main's screens on top of the pass's (rules.ReportMainHooksPc98): pictures, music, the
## RMES lines (two; REPORT's game over one, b -1) and their click, a click, the result
## list, the score screens, the ending, the fatal boxes; grph(): REPORT2's look at the PC-98
## key status byte 0:0538 (8: GRPH held alone).
class MainHooks extends Hooks:
	func picture(_name: String, _mode: int) -> void:
		pass

	func music(_n: int) -> void:
		pass

	func lines(_a: int, _b := -1) -> void:
		pass

	func result(_crews: Array) -> void:
		pass

	func score() -> void:
		pass

	func ending(_k: int) -> void:
		pass

	func box(_text: String) -> void:
		pass

	func wait() -> void:
		pass

	func grph() -> bool:
		return false


const CLEAR := "CLEARINF.BIN"       # DS:0x5F9D "clearinf.bin"


static func _crc_put(ds: PackedByteArray) -> void:
	var f := addr(0x5FAA)
	ds[f + 0x20] = 0
	ds[f + 0x21] = 0
	var r := Brief3.save_crc(ds.slice(f, f + 0x22))
	ds[f + 0x20] = r >> 8
	ds[f + 0x21] = r & 0xFF


static func _clear_read(ds: PackedByteArray, disk: Dictionary) -> int:
	## clearinf.bin to DS:0x5FAA (0x22 B; the blank written first when missing), the CRC put:
	## the CRC (0 sound), -1 (fault) on a file not 0x22 bytes long (fread's part read)
	var f := addr(0x5FAA)
	if not disk.has(CLEAR):
		_clear_blank(ds, disk)
	var d: PackedByteArray = disk[CLEAR].data
	if d.size() != 0x22:
		fault = "clearinf.bin not 0x22 bytes long"
		return -1
	for i in 0x22:
		ds[f + i] = d[i]
	var r := Brief3.save_crc(ds.slice(f, f + 0x22))
	ds[f + 0x20] = r >> 8
	ds[f + 0x21] = r & 0xFF
	return r


static func clear_flag(ds: PackedByteArray, disk: Dictionary) -> bool:
	## main 0x1B3-0x273 (rules.report_clear_flag_pc98): clearinf.bin read to DS:0x5FAA (0x22
	## B); missing or its CRC not 0: the blank (DS:0x5FCC's template, its CRC); the byte
	## DS:0x5FB4 + the index = 1 (REPORT3 / REPORT2: the word DS:0x47DB; REPORT: the mission
	## byte DS:0x8F); written back with a new CRC. false (fault) on a file not 0x22 bytes long.
	var r := _clear_read(ds, disk)
	if r < 0:
		return false
	if r != 0:
		_clear_blank(ds, disk)
	var f := addr(0x5FAA)
	ds[(f + 0xA + (ds[0x8F] if part == 1 else _g16(ds, 0x47DB))) & 0xFFFF] = 1
	_crc_put(ds)
	disk[CLEAR] = {"data": ds.slice(f, f + 0x22), "time": null, "date": null}
	return true


static func _clear_blank(ds: PackedByteArray, disk: Dictionary) -> void:
	var f := addr(0x5FAA)
	var t := addr(0x5FCC)
	for i in 0x20:
		ds[f + i] = ds[t + i]
	_crc_put(ds)
	disk[CLEAR] = {"data": ds.slice(f, f + 0x22), "time": null, "date": null}


static func view_ending(ds: PackedByteArray, disk: Dictionary, hooks: MainHooks) -> int:
	## REPORT2 main 0xBF-0x13A, the code 0x84 (the title's ViewEnding; rules.
	## report_view_ending_pc98): clearinf.bin read (the blank written when missing); its CRC
	## not 0: 0x81; else music 9, the ending (1), 0x81. -2 (fault) on a file of another size.
	var r := _clear_read(ds, disk)
	if r < 0:
		return -2
	if r != 0:
		return 0x81
	hooks.music(9)
	hooks.ending(1)
	return 0x81


## the C string at DS a (the save's name DS:0x5D92, "SAVEDATA.TMP": read at the read and the
## write, as the game does; rules.report_main_pc98)
static func ds_cstr(ds: PackedByteArray, a: int) -> String:
	var b := PackedByteArray()
	a &= 0xFFFF
	while a < ds.size() and ds[a] != 0:
		b.append(ds[a])
		a += 1
	return b.get_string_from_ascii()


static func main(ds: PackedByteArray, disk: Dictionary, arg: int, hooks: MainHooks, now: Array,
		hdd := true, p := 3) -> int:
	## REPORTn main 356:C (rules.report_main_pc98; n = p, set as part) on its data segment:
	## the exit code (0x80 to BRIEFn, 0x81 to the shell, 0xE0 REPORT2's to TACTICS2), -1 for
	## exit(1) (the fatal box shown), -2 where the original hangs or a case is not modelled
	## (fault set). REPORT2: the code 0x84 shows the ending (view_ending); mission 6 cleared
	## goes straight on to mission 7's battle (0xE0, no screens); M_CLR2.GCP's entry by the
	## byte DS:0x5DCD + mission; the list below mission 7, the failed screens below 6; the
	## end, or GRPH held, the ending (1) (the score screens for the end only). REPORT: the
	## clear flag by the mission byte; M_CLR1.GCP as REPORT2's; the game over below mission
	## 7 adds the RMES line 0x24 + msg.
	part = p
	fault = ""
	var code := (_s8(arg & 0xFF) + 0x50) & 0xFFFF
	ds[0x8F] = 0
	if part == 2 and code == 0x84:
		return view_ending(ds, disk, hooks)
	var name := ds_cstr(ds, addr(0x5D92))
	if Brief3.save_read(ds, disk, name, BASE) != 0:
		hooks.box("temp file data error.")
		return -1
	ds[addr(0x8370)] = 0
	ds[0x8C] = 2
	if ds[0x8A] != 1:
		if ds[0x8A] != 2:
			Brief3.save_write(ds, disk, ds_cstr(ds, addr(0x5D92)), now, BASE)
			return 0x80
		var won := code == 0x80 or code == 0x83
		hooks.music(0xA if won else 0xB)
		hooks.picture("single.gcp" if won else "gameover.gcp", -1)
		hooks.wait()
		hooks.result(counters(ds))
		return 0x81
	var r := advance(ds, code, false)
	var m: int = ds[0x8F]
	var msg := m * 6
	var shown := -1
	var listed := true
	if code == 0x80 or code == 0x83:
		if hdd and not clear_flag(ds, disk):
			return -2
		ds[0x4793 + m] = code & 0xFF
		if r == 0:
			if part == 2 and m == 6:
				ds[0x479B] &= 0xFE
				advance(ds, code, true)
				_p16(ds, 0x47DF, _cmod(_s16((_g16(ds, 0x47DB) - 1) & 0xFFFF), 7) + 1)
				ds[0x47E1] = 0
				Brief3.save_write(ds, disk, ds_cstr(ds, addr(0x5D92)), now, BASE)
				return 0xE0
			msg += 0 if code == 0x80 else 2
			hooks.music(0xA)
			if part != 3:
				hooks.picture("M_CLR%d.GCP" % part, _s16((ds[(addr(0x5DCD) + m) & 0xFFFF] - 1) & 0xFFFF))
			elif m > 2:
				hooks.picture("M_CLR3.GCP", 2)
			else:
				hooks.picture("single.gcp", -1)
			shown = msg
			listed = part != 2 or m < 7
	elif code == 0x82 and r == 0:
		ds[0x4793 + m] = 0x82
		if part != 2 or m < 6:
			msg += 4
			hooks.music(0xB)
			hooks.picture("m_fail.gcp", -1)
			shown = msg
	if shown >= 0:
		hooks.wait()
		hooks.lines(0x20 + shown, 0x21 + shown)
		if listed:
			hooks.result(counters(ds))
	r = advance(ds, code, true)
	if part == 2 and (r == 0x80 or hooks.grph()):
		if r == 0x80:
			hooks.music(9)
			hooks.score()
		hooks.ending(1)
		return 0x81
	if r == 0x80:
		ds[0x8C] = 3
		hooks.music(9)
		hooks.score()
		hooks.ending(0)
		return 0x81
	if r == 0x81:
		hooks.music(0xB)
		hooks.picture("gameover.gcp", -1)
		hooks.wait()
		if part == 1 and ds[0x8F] != 7:
			hooks.lines(0x24 + msg)
		return 0x81
	hooks.picture("kabe0.gcp", -1)
	if not next_mission(ds, hooks):
		return -2
	Brief3.save_write(ds, disk, ds_cstr(ds, addr(0x5D92)), now, BASE)
	return 0x80


## the unlock lists (rules.REPORT_LISTS): kind -> [the title (60F:60F), the header, its
## window x, y, columns, rows (the list at (x, 0x80), the same columns), a row's bytes]
const LISTS := {
	"machines": [0x7FB8, 0x8002, 0x98, 0x60, 0x2C, 1, 0x2D],
	"launchers": [0x802F, 0x80B6, 0x20, 0x60, 0x47, 1, 0x48],
	"rounds": [0x80FD, 0x814D, 0xB0, 0x60, 0x2C, 1, 0x2B],
	"crews": [0x8177, 0x81FB, 0x78, 0x50, 0x2F, 2, 0x38],
}


static func _cstr_at(b: PackedByteArray, a: int) -> PackedByteArray:
	var e := a
	while e < b.size() and b[e] != 0:
		e += 1
	return b.slice(a, e)


## main's unlock lists' rows (356:51C / 6E9 / A31 / C34; rules.report_rows_pc98) for the
## entries the pass listed, as bytes; text(addr) -> PackedByteArray gives a %s argument
## (default: the DS bytes there). The rows share one block of LISTS' size each: a longer
## row runs into the next, which overwrites its end (it reads as its first bytes and the
## next row; the list cuts it at its columns).
static func rows(ds: PackedByteArray, kind: String, idx: Array, text := Callable()) -> Array:
	var tx := text if text.is_valid() else func(a: int) -> PackedByteArray: return _cstr_at(ds, a & 0xFFFF)
	var b := func(a: int) -> int: return ds[a & 0xFFFF]
	var w16 := func(a: int) -> int: return ds[a & 0xFFFF] | ds[(a + 1) & 0xFFFF] << 8
	var sp := func(f: String, args: Array) -> PackedByteArray: return Brief3.c_sprintf_b(f.to_ascii_buffer(), args)
	var out := []
	for i in idx:
		var r := PackedByteArray()
		match kind:
			"machines":
				var M: int = 0x4842 + 0x1F * i
				r = sp.call("%-17s%4d %4d %4d %2d:%1d  %4d0%%", [tx.call(w16.call(0x597A + 2 * i)), b.call(M + 4),
					b.call(M + 5), b.call(M + 6), b.call(M + 7), b.call(M + 8), b.call(M + 0x18)])
			"launchers":
				var L: int = 0x4C22 + 0x11 * i
				var a := _s8(b.call(L + 0xA))
				var A: int = 0x5282 + 0xB * a
				var fig := func(v: int) -> PackedByteArray:
					return sp.call("%4s", [tx.call(addr(0x5D8E))]) if v == 0xFF else sp.call("%4d", [v])
				var nm: PackedByteArray = tx.call(w16.call(0x59FA + 2 * a))
				var a0 := _s8(b.call(A))
				var rnd: PackedByteArray = sp.call("%-20s", [nm]) if a0 < 0 else sp.call("%-14sx%2d", [nm, a0])
				var hand: int = (((b.call(L + 7) & 0x1F) ^ 0x10) - 0x10 + (b.call(A + 6) & 0x1F)) & 0xFF
				var bits := _s16(((b.call(L + 7) | b.call(L + 8) << 8) << 6) & 0xFFFF) >> 11
				r = sp.call("%-14s%3d%4s%%%3d%4s%%%3d %2d:%1d %3d:%2d %c%1d %s %-20s", [
					tx.call(w16.call(0x573A + 2 * i)), (b.call(L + 4) + b.call(A + 3)) & 0xFF, fig.call(b.call(L + 2)),
					(b.call(L + 3) + b.call(A + 1)) & 0xFF, fig.call(b.call(L + 5)), (b.call(L + 6) + b.call(A + 2)) & 0xFF,
					b.call(A + 4), b.call(A + 5), -hand, bits, _s8(b.call(addr(0x5D63) + ((b.call(L + 8) >> 2) & 7))),
					(b.call(L + 8) >> 5) & 7, tx.call(addr(0x80B0) if b.call(L + 9) & 1 else addr(0x80B3)), rnd])
			"rounds":
				var A: int = 0x5282 + 0xB * i
				var a0 := _s8(b.call(A))
				var cnt: PackedByteArray = sp.call("%2d", [a0]) if a0 >= 0 else sp.call("--", [])
				r = sp.call("%-14s  %2s%5d%5d%4d:%1d %3d:%2d", [tx.call(w16.call(0x59FA + 2 * i)), cnt,
					b.call(A + 1), b.call(A + 2), b.call(A + 4), b.call(A + 5), -(b.call(A + 6) & 0x1F),
					(w16.call(A + 6) >> 5) & 0x1F])
			_:
				var C: int = 0x186 + 16 * i
				var n := _s8(b.call(C))
				var name: PackedByteArray = tx.call(w16.call(0x56A2 + 2 * n)) + tx.call(addr(0x81A0)) + tx.call(w16.call(0x56EE + 2 * n))
				var s6: int = b.call(C + 6)
				var st := addr(0x81BB) if s6 & 1 else (addr(0x81BE) if s6 & 2 else (addr(0x81C1) if b.call(C + 5) != 0xFF else addr(0x81C4)))
				r = _cstr_at(sp.call("%-14s %s %s%s %2d ", [name, tx.call(addr(0x81B8) if b.call(C + 3) else addr(0x81B5)),
					tx.call(addr(0x5D83) if s6 & 3 else addr(0x5D88)), tx.call(st), _s8(b.call(C + 9))]), 0)
				for f in [0xA, 0xB, 0xC, 0xD]:
					var v := _s8(b.call(C + f))
					r.append_array(sp.call("%2X " if v >= 0 else "%2d ", [v]))
				var sk: int = b.call(C + 8)
				r.append_array(sp.call("%s %s %s %s", [1, 2, 4, 8].map(func(bit: int) -> PackedByteArray:
					return tx.call(addr(0x5D6C) if sk & bit else addr(0x5D6F)))))
		out.append(r)
	var size: int = LISTS[kind][6]
	var blk := PackedByteArray()
	for k in out.size():
		var at: int = k * size
		var r: PackedByteArray = out[k]
		if blk.size() < at + r.size() + 1:
			blk.resize(at + r.size() + 1)
		for j in r.size():
			blk[at + j] = r[j]
		blk[at + r.size()] = 0
	var res := []
	for k in out.size():
		res.append(_cstr_at(blk, k * size))
	return res


static func cards(ds: PackedByteArray, n: int, units: Array) -> Array:
	## 356:1B1C(n, list) (rules.report_cards_pc98): the result cards as the operations it
	## does in order: ["fade", v], ["picture", name address, index, x, y] (kabe0.gcp -1;
	## face.ask the crew's face byte), ["frame", x, y] (a 0x1D x 6 window cleared),
	## ["window", x, y] (0x10 x 5, its texts:) ["text", col, row, format address, [its %s
	## strings' addresses]], ["click"]. Only n == 0 shows nothing. units: the list's bytes.
	var ops := []
	if n & 0xFFFF == 0:
		return ops
	n = _s16(n & 0xFFFF)
	ops.append(["fade", 0])
	ops.append(["picture", addr(0x8307), -1, 0, 0])
	ops.append(["fade", 100])
	var k := n - 1 if n - 1 != 0 else 1
	var a := _cdiv(_cdiv(0xB8, n), 8) * 8
	var x := a + 8
	var y := _cdiv(0x88, n) + 8
	var dx := _cdiv(_cdiv(0x270 - 2 * a - 0x100, k), 8) * 8
	var dy := _cdiv(0x180 - 2 * y - 0x70, k)
	for i in range(n):
		var u: int = int(units[i]) & 0xFF if i < units.size() else 0
		var U := (0x6E5 + 0x37 * u) & 0xFFFF
		var C := (0x186 + 16 * _s8(ds[(U + 0xB) & 0xFFFF])) & 0xFFFF
		var st: int = ds[(C + 6) & 0xFFFF]
		var hp: int = ds[(U + 0xD) & 0xFFFF]
		ops.append(["frame", x & 0xFFFF, y & 0xFFFF])
		ops.append(["picture", addr(0x8313), _s8(ds[(C + 1) & 0xFFFF]), (x + 8) & 0xFFFF, (y + 8) & 0xFFFF])
		ops.append(["window", (x + 0x70) & 0xFFFF, (y + 0x10) & 0xFFFF])
		var c0 := _s8(ds[C])
		ops.append(["text", 0, 0, addr(0x831C), [_g16(ds, (0x56A2 + 2 * c0) & 0xFFFF), _g16(ds, (0x56EE + 2 * c0) & 0xFFFF)]])
		if st & 1:
			ops.append(["text", 8, 2, addr(0x8339), [addr(0x5FEC)]])
		elif st & 2:
			ops.append(["text", 8, 2, addr(0x8344), [addr(0x5D83)]])
		else:
			ops.append(["text", 8, 2, addr(0x8325) if hp else addr(0x832F), []])
		ops.append(["text", 0, 3, addr(0x834F), [addr(0x5D88), _g16(ds, (0x597A + 2 * _s8(ds[(U + 0xC) & 0xFFFF])) & 0xFFFF)]])
		if hp and ds[U] & 1 == 0:
			ops.append(["text", 8, 4, addr(0x8355), []] if st & 3 == 0 else ["text", 8, 4, addr(0x835C), [addr(0x5FEC)]])
		else:
			ops.append(["text", 8, 4, addr(0x8367), [addr(0x5D83)]])
		ops.append(["click"])
		x += dx
		y += dy
	return ops


# --- the score screens (c74:3) ------------------------------------------------------------

## c74:3's five fields (e17:E(x1, y1, x2, y2, 0, 0xB, 2): filled in colour 0xB, corners in)
const SCORE_RECTS := [[0xF8, 0x68, 0x24F, 0x80], [0x100, 0xCE, 0x207, 0xFF], [0xF8, 0x10C, 0x23F, 0x126],
	[0xF8, 0x134, 0x23F, 0x14C], [0xF8, 0x159, 0x23F, 0x17A]]
## the kill rows after the first: [score_p entry of the 100s, y, the 5s' y, the ones' upper /
## lower y from 3 on] (the offsets differ by row, as Pd2.exe 0x468490's)
const SCORE_ROWS := [[5, 0x110, 0x113, 0x10C, 0x119], [0xD, 0x137, 0x13B, 0x134, 0x141],
	[0x15, 0x160, 0x163, 0x159, 0x16A]]


static func score_marks(n: int, row: int) -> Array:
	## rules.score_marks_pc98: a kill count's marks on row 0-3 as [score_p entry, x, y]
	## (100s / 50s / 10s / 5s / ones; Plus Dash's score cards use them too)
	var out := []
	var h := n / 100
	var f := (n % 100) / 50
	var t := (n % 50) / 10
	var v := (n % 10) / 5
	var o := n % 5
	if row == 0:
		var x := 0x100
		for k in [[h, 0], [f, 1], [t, 2]]:
			for _i in k[0]:
				out.append([k[1], x, 0xD6])
				x += 0x20
		for _i in v:
			out.append([3, x, 0xD9])
			x += 0x18
		if o > 2:
			for i in o:
				if i % 2 == 0:
					out.append([4, x, 0xCE])
				else:
					out.append([4, x, 0xE8])
					x += 0x18
		else:
			for _i in o:
				out.append([4, x, 0xD9])
				x += 0x18
		return out
	var r: Array = SCORE_ROWS[row - 1]
	var e: int = r[0]
	var x := 0xF8
	for k in [[h, e], [f, e + 1]]:
		for _i in k[0]:
			out.append([k[1], x, r[1]])
			x += 0x40
	if t:
		out.append([e + 6 - t, x, r[1]])
		x += 0x40
	for _i in v:
		out.append([e + 6, x, r[2]])
		x += 0x28
	if o > 2:
		for i in o:
			if i % 2 == 0:
				out.append([e + 7, x, r[3]])
			else:
				out.append([e + 7, x, r[4]])
				x += 0x28
	else:
		x += 8
		for _i in o:
			out.append([e + 7, x, r[2]])
			x += 0x30
	return out


static func score_record(ds: PackedByteArray, c: int) -> Array:
	## bc1:5CB-62E / 68D / 6EC (rules.score_record_pc98): [kills[4], shots, hits] from the
	## crew's combat record (signed) c + 0xF (13 B at DS:0x58B); a negative one gives zeros
	var r := _s8(ds[(c + 0xF) & 0xFFFF])
	if r < 0:
		return [[0, 0, 0, 0], 0, 0]
	var a := 0x58B + 13 * r
	return [[ds[a], ds[a + 1], ds[a + 2], ds[a + 3]], _g16(ds, a + 4), _g16(ds, a + 6)]


static func score(ds: PackedByteArray, fix_bugs := false) -> Array:
	## c74:3 (rules.report_score_pc98): the crews' score screens as the operations it does:
	## ["fade", v], ["picture", name, index, x, y], ["rect", x1, y1, x2, y2, 0, 0xB, 2],
	## ["window", 0, x, y, cols, rows, line px, 1] (filled with DS:0x8986: solid colour
	## 0xB) then its ["text", t], ["click"]. Per crew (C+4 <= the signed word DS:0x47DB,
	## C+2 == 0): fields, face (chara.ask) and name (score_n.ask), the ratings, shots,
	## hits, kills, hit rate, the kill marks (score_p.ask), a click. Original bug kept: the
	## rate's "%3ld" (4 bytes at bp-0xE) runs into the chara.ask copy from 1000 % on, so
	## the later faces' name is "" / "5" / "56" / "567" and nothing is drawn.
	var ops := [["fade", 0], ["picture", "score_g.gcp", -1, 0, 0]]
	var chara := "chara.ask".to_ascii_buffer()     # (its copy at bp-0xA, after the rate's at bp-0xE)
	chara.append(0)
	var step := _s16(_g16(ds, 0x47DB))
	for i in 64:
		var c := 0x186 + 16 * i
		if ds[c + 4] > step or ds[c + 2] != 0:
			continue
		ops.append(["fade", 0])
		for r in SCORE_RECTS:
			ops.append(["rect"] + r + [0, 0xB, 2])
		var face := _s8(ds[c + 1])
		var nm := chara.slice(0, maxi(chara.find(0), 0)).get_string_from_ascii()
		ops.append(["picture", nm, face, 0x50, 0x76])
		ops.append(["picture", "score_n.ask", face, 0xF8, 0x68])
		ops.append(["fade", 100])
		for st in [[0x190, 0x80, 0xA], [0x190, 0x90, 0xB], [0x238, 0x80, 0xD], [0x238, 0x90, 0xC]]:
			var v := _s8(ds[c + int(st[2])])
			ops.append(["window", 0, st[0], st[1], 2, 1, 0x10, 1])
			ops.append(["text", Brief3.fmt_1161("%2x" if v else "%2d", [v])])
		var rec := score_record(ds, c)
		var kills: Array = rec[0]
		var shots: int = rec[1]
		var hits: int = rec[2]
		for k in [[0x118, shots], [0x160, hits], [0x1B0, kills[0] + kills[1] + kills[2] + kills[3]]]:
			ops.append(["window", 0, k[0], 0xB0, 5, 1, 0xC, 1])
			ops.append(["text", Brief3.fmt_1161("%5l", [k[1]])])
		var rate := hits * 10000 / shots if shots else 0
		var s1 := str(rate / 100)
		s1 = " ".repeat(maxi(0, 3 - s1.length())) + s1
		if s1.length() > 3 and not fix_bugs:       # (D5)
			var raw := s1.to_ascii_buffer()
			raw.append(0)
			for j in raw.size() - 4:
				chara[j] = raw[4 + j]
		ops.append(["window", 0, 0x210, 0xB0, 7, 1, 0xC, 1])
		ops.append(["text", Brief3.fmt_1161("%3s.%2s%%", [s1, "%02d" % (rate % 100)])])
		for row in 4:
			for m in score_marks(kills[row], row):
				ops.append(["picture", "score_p.ask"] + m)
		ops.append(["click"])
	return ops


static func ending(k: int) -> Array:
	## c3d:3(k) (rules.report_ending_pc98): the ending as its operations: ["fade", v] (above
	## 100 towards white), ["clear"], ["picture", name, index] (at (0, 0)), ["wait", vsyncs],
	## ["palette", DS:0x88A4], ["roll", "s_roll.ask", lines] (a line up a vsync), ["click"].
	## main passes k = 0 only: ad_end entries 0-4 are never shown.
	var ops := [["fade", 0], ["clear"]]
	var show := func(name: String, i: int, lead: bool) -> Array:
		return ([["fade", 0]] if lead else []) + [["picture", name, i], ["fade", 100], ["wait", 0xF0], ["fade", 0], ["clear"]]
	ops += show.call("apd_stf0.gcp", -1, false) + show.call("apd_stf1.gcp", -1, false)
	if k:
		ops += show.call("ad_end.gcp", 0, true)
	ops += show.call("apd_stf2.gcp", -1, false)
	if k:
		ops += show.call("ad_end.gcp", 1, true)
	ops += show.call("apd_stf3.gcp", -1, false)
	if k:
		ops += show.call("ad_end.gcp", 2, true)
	ops += [["palette", addr(0x88A4)], ["fade", 100], ["roll", "s_roll.ask", 0x608]]
	if k:
		ops += show.call("ad_end.gcp", 3, true)
	ops += [["fade", 0], ["picture", "ad_end.gcp", 4 if k else 5], ["fade", 100], ["wait", 0xF0], ["click"],
		["fade", 200], ["clear"]]
	return ops

class_name Report3
## Advanced POWER DoLLS 2 (PC-98), part 3's debrief: REPORT3.EXE (rules.py report_*_pc98,
## emulated by tools/verify_pc98_report3.py; its map: notes/report3-map.md). CONTROL runs it
## after TACTICS3 ends with a code that has 0x80 (but 0xC0 / 0x81), with that code less 0x50
## as its one argument. Its save image lies at DS:0x8A (BRIEFn's DS:0x11C less 0x92): an
## image offset here is BRIEFn's less Brief3.SAVE_BASE.

const BASE := 0x8A                  # REPORT3's image: DS:0x8A .. 0x4841
const MISSION := 5                  # +5 (REPORT3 DS:0x8F, BRIEFn DS:0x121): the part's mission, 1-3
const CAMPAIGN := 0x4751            # +0x4751 (DS:0x47DB / BRIEFn 0x486D): the campaign mission word


static func save_read(ds: PackedByteArray, disk: Dictionary, name := Brief3.HANDOVER) -> int:
	## a09:561: as Brief3.save_read, the image at BASE.
	return Brief3.save_read(ds, disk, name, BASE)


static func save_write(ds: PackedByteArray, disk: Dictionary, now: Array, name := Brief3.HANDOVER) -> void:
	## a09:375: as Brief3.save_write, the image at BASE.
	Brief3.save_write(ds, disk, name, now, BASE)


static func advance(ds: PackedByteArray, code: int, adv: bool, base := BASE) -> int:
	## 356:1AC5(code, advance) (rules.report_advance_pc98): the part's mission number at 2 or
	## more (unsigned byte) with code 0x82 (failed): 0x81, game over. Else without adv: 0.
	## With adv: the number goes up by one (a byte); from 3: 0x80, the part's end (the
	## campaign word stays); else the campaign word = the new number + 0xE, and 0. A failed
	## mission 1 goes on to mission 2.
	var m := base + MISSION
	if ds[m] >= 2 and code & 0xFFFF == 0x82:
		return 0x81
	if not adv:
		return 0
	var old: int = ds[m]
	ds[m] = (old + 1) & 0xFF
	if old == 3:
		return 0x80
	var v: int = ds[m] + 0xE
	ds[base + CAMPAIGN] = v & 0xFF
	ds[base + CAMPAIGN + 1] = v >> 8
	return 0

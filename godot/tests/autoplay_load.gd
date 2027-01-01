extends Title.Hooks
## tests/autoplay.gd: the title's continue (0x46D780 "1") of a save made in a battle, as
## tests/battle_save.gd does it: the carry of the battle scene that goes on from it.

const SF = preload("res://ui/save_files.gd")
var s := 0


func slot() -> int:
	return s


func save_file(n: int) -> Variant:
	return SF.read("PD2REC%02d.BIN" % n)


func member_file(n: int) -> Variant:
	return SF.read("MEMBER%02d.DAT" % n)


func carry(n: int) -> Dictionary:
	s = n
	var tw: Pd2World = SF.title_world()
	var res: Array = Title.title_start(tw, "1", self)
	if res[1] != 0 or not res[0] & 0x80:
		return {}
	return {"campaign": "pd2" if tw.campaign else "dash", "index": Debrief.chunk(tw) - 1,
		"carry": {"image": Debrief.save_image(tw), "script": tw.script_no, "stash": tw.stash,
			"new_campaign": false, "resume": true}}

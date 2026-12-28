extends SceneTree
## Advanced part 3, a new campaign: BRIEFn's hand-over, TACTICSn's start and its end save
## (battle._adv_end_save), then CONTROL's chain for a cleared battle (code 0x80): REPORTn
## (battle._adv_report: Report3.main on SAVEDATA.TMP, exit 0x80) and BRIEFn again
## (battle._adv_to_brief: GameData.adv_brief3_world_from_disk, a new scene on the next
## mission's plan screen). The files it touches in user://adv are put back.
## godot --headless --path engine/godot -s tests/adv_report_chain.gd

const KEEP := ["SAVEDATA.TMP", "CLEARINF.BIN", "stamps.json"]


func _init() -> void:
	await process_frame
	var kept := {}
	for nm in KEEP:
		var p: String = "user://adv/" + nm
		kept[nm] = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else null
	var ok := await _run()
	for nm in KEEP:
		var p: String = "user://adv/" + nm
		if kept[nm] == null:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
		else:
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(kept[nm])
	quit(0 if ok else 1)


func _run() -> bool:
	var gd = root.get_node("GameData")
	var bw: Pd2World = gd.adv_brief3_world(3)
	if bw == null:
		print("adv_report_chain: no import")
		return false
	ProbeSortie.landed(bw)          # (else the approach ends the battle at once with 0x82)
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"
	b.carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	var lines := []
	b.log_hook = func(t): lines.append(t)
	b.adv_loop = false
	b._adv_to_tactics(0)
	if b.adv_tactics_w == null or b.adv_battle_end != -1:
		print("adv_report_chain: no start (end %d)" % b.adv_battle_end)
		return false
	var m0: int = b.adv_tactics_ds[0x143]
	b._adv_end_save()
	b._adv_report(0x80)
	print("adv_report_chain: ", lines)
	if not lines.has("adv report 0x80 -> 128"):
		print("adv_report_chain: REPORT3 did not exit 0x80")
		return false
	var got: Array = gd.adv_brief3_world_from_disk(3, load("res://ui/save_files.gd").adv_disk())
	if got[0] == null:
		print("adv_report_chain: BRIEF3 restart failed: ", got[1])
		return false
	var m1: int = (got[0] as Pd2World).mem8(0x50663D)
	print("adv_report_chain: mission %d -> %d" % [m0, m1])
	if m1 != m0 + 1:
		return false
	b._adv_to_brief()
	await process_frame
	await process_frame
	var cur = current_scene
	if cur == null or cur == b or cur.get("campaign") != "adv3" or cur.mission_index != m1 - 1:
		print("adv_report_chain: no plan scene for the next mission")
		return false
	print("adv_report_chain: ok")
	return true

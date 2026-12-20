extends SceneTree
## Advanced part 3: REPORT3's ending (c3d:3 with k 0, as main calls it) played in a debrief
## view and saved at three moments: <prefix>_stf0.png (the first staff picture), _roll.png
## (the roll 600 lines in), _end.png (ad_end's last picture before the click).
## godot --path engine/godot -s tests/adv_ending_shot.gd -- prefix


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	await process_frame
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv3"                     # (not in the tree: only lent to the view)
	var dv = load("res://ui/debrief_view.gd").new()
	dv.battle = b
	dv.screens = [["adv_ending", load("res://core/report3.gd").ending(0)]]
	root.add_child(dv)
	dv.play()
	var t0 := Time.get_ticks_msec()
	var saved := {}
	while Time.get_ticks_msec() - t0 < 120000 and saved.size() < 3:
		await process_frame
		var key := ""
		if not saved.has("stf0") and dv._pic != null and dv._bright >= 1.0 and dv._adv_roll == null:
			key = "stf0"
		elif not saved.has("roll") and dv._adv_roll != null and int(dv._adv_roll[1]) >= 600:
			key = "roll"
		elif saved.has("roll") and not saved.has("end") and dv._adv_roll == null and dv._pic != null and dv._bright >= 1.0:
			key = "end"
		if key != "":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s_%s.png" % [args[0], key])
			print("saved %s_%s.png" % [args[0], key])
			saved[key] = true
	dv._go = true
	quit(0 if saved.size() == 3 else 1)

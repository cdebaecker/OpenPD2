extends SceneTree
## The briefing of every Advanced mission on the plan screen (BRIEFING.EXE, BRIEF2, BRIEF3): the
## mission begun (Brief3.entry with its start hook), the pages A-D stepped through click by
## click, the plan editor left (the orders hook), the start check run. Fails on a fault or an
## empty page. With a folder, a picture of each page's waits ("part-mission-page-step" names
## given after it: only those).
## godot [--headless] --path engine/godot -s tests/adv_plan_pages.gd [-- folder [1-1-B-2 ...]]

var ok := true


func bad(t: String) -> void:
	print("  BAD ", t)
	ok = false


func _init() -> void:
	await process_frame
	var gd = root.get_node("GameData")
	gd.language = "en"
	var a := OS.get_cmdline_user_args()
	var n := 0
	for part in {1: 7, 2: 6, 3: 3}:
		for m in range(1, {1: 7, 2: 6, 3: 3}[part] + 1):
			if a.size() > 1 and not Array(a.slice(1)).any(func(x): return x.begins_with("%d-%d-" % [part, m])):
				continue
			var bw: Pd2World = gd.adv_brief3_world(part, m)
			if bw == null:
				bad("%d-%d: no world" % [part, m])
				continue
			var b = load("res://ui/battle.tscn").instantiate()
			b.campaign = "adv%d" % part
			b.mission_index = m - 1
			b.carry = {"adv_world": bw}
			root.add_child(b)
			await process_frame
			for k in 4:
				b._adv_plan_region(k)
				b._plan_draw()
				for j in 60:
					b.plan_st.j = j
					b._plan_draw()
					n += 1
					if b.plan_view.lines.is_empty() or b.plan_view.page_title == "":
						bad("%d-%d page %s: nothing said at %d" % [part, m, "ABCD"[k], j])
					var tag := "%d-%d-%s-%d" % [part, m, "ABCD"[k], j]
					if a.size() == 1 or (a.size() > 1 and tag in a):
						for i in 3:
							await process_frame
						b.plan_view._on = true
						b.plan_view.queue_redraw()
						await process_frame
						await process_frame
						b.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [a[0], tag])
					if b.plan_view.blink == null:
						break
			b._adv_plan_region(4)
			b._adv_plan_leave()
			var log := []
			var r := Brief3.sortie_check(b.w, log, m)
			print("  %d-%d: start check %s %s" % [part, m, r, log.filter(func(x): return x[0] == "text")])
			if b.w.fault != "":
				bad("%d-%d: fault %s" % [part, m, b.w.fault])
			b.queue_free()
			await process_frame
	print("adv_plan_pages %s: %d waits" % ["ok" if ok else "FAILED", n])
	quit(0 if ok else 1)

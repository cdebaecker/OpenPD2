extends SceneTree
## The scripts' talk windows (battle.gd talk_slot / talk_open / talk_close): a script on its
## worker thread closes one speaker's window and opens the next; every window is gone after
## the last close, however the main thread's frames fall. (The close's late half once freed the
## slot again, taken by the next speaker by then: the one after took it too, and the second's
## window stayed on the map for the rest of the mission, no click getting through: DASH 13.)
## Run: Godot --headless --path engine/godot -s tests/talk_windows.gd


func _init() -> void:
	await process_frame
	var B = load("res://ui/battle.gd")
	B.windows_headless = true
	var b = B.new()                          # (not in the tree: no mission starts)
	var ok := 0
	var bad := 0
	for n in 50:
		var state := {"open": 0, "holds": []}
		var th := Thread.new()
		th.start(func():
			for i in 4:
				var h: int = b.talk_slot()
				b.call_deferred("set_meta", "x", i)      # (the window's own deferred opening)
				_open.call_deferred(b, h, state)
				# (the script waits for its click: the main thread runs)
				while state.open <= i:
					OS.delay_usec(50)
				b.talk_close(h if i % 2 else -2)
				var next: int = b.talk_slot()
				OS.delay_usec(100 * (n % 5))
				if not b.talk_used[next]:
					state["lost"] = true                 # (its slot freed under it)
				b.talk_used[next] = false)
		while th.is_alive():
			await process_frame
		th.wait_to_finish()
		await process_frame
		var left: int = state.holds.filter(func(c): return is_instance_valid(c) and not c.is_queued_for_deletion()).size()
		if left or state.has("lost"):
			bad += 1
		else:
			ok += 1
	print("talk windows: ok %d bad %d" % [ok, bad])
	b.free()
	quit(1 if bad else 0)


func _open(b, h: int, state: Dictionary) -> void:
	var c := Control.new()
	root.add_child(c)
	b._talk_holds[h] = c
	state.holds.append(c)
	state.open += 1

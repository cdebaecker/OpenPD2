extends SceneTree
## While the rules run on a worker thread (the mission's start, a move, the computer's phase,
## the withdraw and the debrief), the map is drawn from a copy (battle.drawn_w), never from
## the world the worker changes: a layer replaced under a draw failed in DASH 12's start
## ("Out of bounds get index '513'"). Then the withdraw itself, its worker watched each frame.
##   godot --headless --fixed-fps 60 --path engine/godot -s tests/drawn_world.gd

var ok := 0
var bad := 0


func check(what: String, good: bool) -> void:
	if good:
		ok += 1
	else:
		bad += 1
		print("BAD %s" % what)


func _init() -> void:
	await process_frame
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "pd2"
	b.auto_react = true
	b.start_seed = 1
	b.sortie_window = false
	root.add_child(b)
	current_scene = b
	for i in 600:
		await process_frame
		if b.w != null and not b.busy and b.info_panel != null:
			break
	check("no worker: the live world", b.drawn_w() == b.w)
	for f in ["ai_thread", "move_thread", "end_thread"]:
		b.set(f, Thread.new())
		b.view_w = null
		check("%s, no copy yet: nothing drawn" % f, b.drawn_w() == null)
		b._park_view()
		check("%s: a copy drawn" % f, b.drawn_w() != null and b.drawn_w() != b.w)
		b.set(f, null)
		b.view_w = null
	load("res://ui/battle.gd").windows_headless = true
	b.auto_react = false
	b._withdraw()
	var seen := 0
	for i in 600:
		if b.end_thread != null:
			seen += 1
			check("the withdraw's worker: a copy drawn", b.drawn_w() != b.w)
		await process_frame
		if b.debrief_result != -1:
			break
	check("the withdraw's worker was seen", seen > 0)
	check("the workers done: the live world", b.end_thread == null and b.drawn_w() == b.w)
	print("drawn world: ok %d bad %d" % [ok, bad])
	quit(1 if bad else 0)

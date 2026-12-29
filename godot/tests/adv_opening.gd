extends SceneTree
## Advanced's opening against OPENING.EXE's own run (tools/verify_pc98_opening.py writes
## user://adv_opening_ref.json): at every wait the count, the 640 x 400 screen and the 16
## colours. Headless: godot --headless --path engine/godot -s tests/adv_opening.gd
## Shown at its speed instead, a picture saved now and then: windowed, -- shots DIR

var want: Array = []
var at := 0
var bad := 0
var view = null


func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	view = load("res://ui/adv_opening.gd").new()
	if not view.available():
		print("adv opening: not imported")
		quit(1)
		return
	root.add_child(view)
	if args.size() > 1 and args[0] == "shots":
		await _shots(args[1])
		return
	want = JSON.parse_string(FileAccess.get_file_as_string("user://adv_opening_ref.json"))
	view.fast = true
	view.on_wait = _wait
	await view.play()
	print("adv opening: %d waits of %d, bad %d" % [at, want.size(), bad])
	quit(0 if bad == 0 and at == want.size() and at > 0 else 1)


static func digest(b: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA1)
	h.update(b)
	return h.finish().hex_encode().left(8)


func _wait(n: int) -> void:
	var got := [n, digest(view.bits), digest(view.dib.slice(0, 48))]
	var w: Array = want[at] if at < want.size() else [0, "", ""]
	if int(w[0]) != n or w[1] != got[1] or w[2] != got[2]:
		bad += 1
		if bad <= 8:
			print("wait %d: %s, the game's %s" % [at + 1, got, w])
	at += 1


func _shots(dir: String) -> void:
	var t0 := Time.get_ticks_msec()
	view.play()
	for i in 21:
		while Time.get_ticks_msec() - t0 < 10000 * i + 3000:
			await process_frame
		root.get_texture().get_image().save_png("%s/%02d.png" % [dir, i])
	print("shots done, level %d" % view.level)
	quit(0)

extends SceneTree
## GameWindow.blit's rows (_blit_rows) against the pixel-by-pixel copy, on the import's own
## pictures at places in, across and out of the window. Prints "window blit: ok".


func _init() -> void:
	await process_frame
	var GW = load("res://ui/game_window.gd")
	var root_: String = root.get_node("GameData").ROOT
	var pics := []
	for d in ["face", "hex_g", "hidan"]:
		for f in DirAccess.get_files_at("%s/images/%s" % [root_, d]):
			if f.ends_with(".bmp") and pics.size() < 12:
				pics.append("%s/images/%s/%s" % [root_, d, f])
	pics.append(root_ + "/images/hex_g/00.bmp")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var bad := 0
	var n := 0
	for path in pics:
		var b: Array = GW.bmp(path)
		if b.is_empty():
			continue
		for at in [Vector2i(0, 0), Vector2i(8, 8), Vector2i(-5, -7), Vector2i(150, 90), Vector2i(400, 0), Vector2i(0, -900), Vector2i(-900, 3)]:
			var gw = GW.new()
			gw._w = 200
			gw._h = 120
			gw._buf.resize(200 * 120)
			gw._raw.resize(200 * 120)
			for i in 200 * 120:
				gw._buf[i] = rng.randi() & 15
				gw._raw[i] = rng.randi() & 255
			var want := [gw._buf.duplicate(), gw._raw.duplicate()]
			for y in int(b[1]):
				for x in int(b[0]):
					var p: Vector2i = Vector2i(x, y) + at
					if p.x < 0 or p.y < 0 or p.x >= 200 or p.y >= 120:
						continue
					var v: int = b[2][y * int(b[0]) + x]
					want[0][p.y * 200 + p.x] = v - 10 if v >= 10 and v <= 25 else 0
					want[1][p.y * 200 + p.x] = 0 if v >= 10 and v <= 25 else v
			gw.blit(path, at.x, at.y)
			n += 1
			bad += int(gw._buf != want[0] or gw._raw != want[1])
			gw.free()
	if n == 0:
		print("window blit: no import")
	print("window blit: %s (%d)" % ["ok" if bad == 0 else "BAD %d" % bad, n])
	quit(1 if bad else 0)

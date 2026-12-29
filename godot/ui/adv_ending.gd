extends AdvOpening
class_name AdvEnding
## Advanced's ending (REPORTn c3d:3, notes/adv-ending.md) and the shell's ViewComplete screens
## (PD2SHELL 13a8:9FD), on AdvOpening's library: the three programs share its waits and fades.
## play_ops plays Report3.ending's operations; tests/adv_ending.gd holds every wait's screen and
## colours to the emulated REPORT2.EXE's.

var part := 1                            # whose pictures (the three have the same ending)
var _clicked := false


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed:
		_clicked = true
	accept_event()


func pal16() -> Array:
	var out := []
	for i in 16:
		out.append(Color8(dib[3 * i], dib[3 * i + 1], dib[3 * i + 2]))
	return out


func _colours(pic: Array) -> void:
	for i in mini(48, pic[3].size()):
		pal[i] = pic[3][i] / 17
	shade(level)


func screen_file(path: String) -> void:
	## 8FC:9 at (0, 0), its colours at the level now
	var pic := read_bmp(GameData.ROOT + path)
	if pic.is_empty():
		return
	_colours(pic)
	if pic[0] == W and pic[1] == H:
		bits = pic[2]
		repaint()


func part_picture(name: String, i: int) -> void:
	screen_file("/adv%d/images/%s/%02d.bmp" % [part, name, i])


func click() -> void:
	## 60F:15CD
	repaint()
	_clicked = false
	if on_wait.is_valid():
		on_wait.call(-2)
	while not fast and not _clicked and is_inside_tree():
		await get_tree().process_frame


func play_ops(ops: Array) -> void:
	var roll := []
	for op in ops:
		match str(op[0]):
			"fade":
				await fade(int(op[1]))
			"clear":
				clear()
			"picture":
				part_picture(str(op[1]).get_basename(), maxi(int(op[2]), 0))
			"wait":
				await hold(int(op[1]))
			"palette":
				# (532:F(table, 0): the roll's colours, black)
				roll = read_bmp(GameData.ROOT + "/adv%d/images/roll/00.bmp" % part)
				level = 0
				if not roll.is_empty():
					_colours(roll)
			"roll":
				if not roll.is_empty():
					await _roll(roll, int(op[2]))
			"click":
				await click()


func _roll(pic: Array, lines: int) -> void:
	## planes B and R up a line and the stream's next one at the bottom, x 0xB8, a wait of 1 (two
	## blanks) a line. The copy starts one column late (c3d:34D), so the first line's leftmost 8
	## pixels never change (black).
	var w: int = pic[0]
	var side := PackedByteArray()
	side.resize(0xB8)
	var right := PackedByteArray()
	right.resize(W - 0xB8 - w)
	for i in mini(lines, pic[1]):
		start(1)
		bits = bits.slice(W)
		bits.append_array(side)
		bits.append_array(pic[2].slice(i * w, (i + 1) * w))
		bits.append_array(right)
		for x in 8:
			bits[0xB8 + x] = 0
		await poll()

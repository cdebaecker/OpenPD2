extends TitleView
class_name AdvOpening
## Advanced's opening (OPENING.EXE, notes/adv-opening.md): two names, the three DoLLS drawn as
## plans with their arms typed beside them and a colour wipe between, the montage, the collage
## and the last two pictures. The screen is TitleView's, its pixels the PC-98's 16 colours
## (DIB entries 0-15). Waits count vertical blanks (56.4 a second): a wait of n ends at the
## n + 1th. Only a fade can be cut short (the right button held), as in the game.

const BLANK := 1000000.0 / 56.42         # usec (24.83 kHz, 440 lines)
const DIR := "/adv/opening/"
## the mosaic has no wait: it ran as fast as the machine drew. Blocks a blank here
## (notes/engine-choices.md)
const MOSAIC_PACE := 600
## 0x32E: where a pass puts its block in each 4 x 4 cell
const MOSAIC := [[1, 2], [1, 1], [2, 1], [2, 2], [2, 3], [1, 3], [0, 3], [0, 2], [0, 1], [0, 0], [1, 0],
		[2, 0], [3, 0], [3, 1], [3, 2], [3, 3]]
## the characters' widths of the lines typed whole (0x2E2, 0x2F2, 0x304, 0x310, 0x321)
const HEAD := [10, 8, 6, 9, 9, 5, 9, 9, 6, 9, 9, 9, 9, 5, 9, 8]
const ARMS := [10, 11, 9, 9, 9, 9, 9, 6, 9, 9, 8, 10, 9, 5, 8, 5, 9, 8]
const SIDE := [8, 6, 9, 9, 11, 10, 10, 9, 9, 9, 4, 7]
const SHOULDER := [10, 9, 9, 9, 9, 8, 9, 9, 9, 7, 7, 8, 9, 9, 9, 4, 7]
const HAND := [10, 9, 5, 9, 9, 7, 7, 8, 9, 9, 9, 4, 7]
## the small lines' lengths, 7 px a character (0: a 3 px gap): 0x36E .. 0x497
const DATA_C := [17, 22, 7, 5, 7, 15, 9]
const SIDE_C := [12, 12, 0, 12, 0, 11, 0, 13, 0, 12, 0, 13, 0, 11, 11, 11, 11, 0, 11, 11, 0, 14, 13]
const HAND_C := [12, 0, 10, 0, 11, 0, 13, 13, 0, 13, 13, 0, 11, 0, 14, 0, 12, 0, 22]
const DATA_RR := [21, 17, 22, 6, 7, 5, 7, 15, 9, 19]
const SIDE_RR := [12, 12, 0, 12, 0, 11, 0, 13, 0, 12, 0, 13, 0, 11, 11, 11, 0, 11, 0, 14, 13]
const SIDE_S := [12, 12, 0, 12, 0, 11, 0, 13, 0, 12, 12, 0, 13, 0, 11, 11, 11, 11, 0, 11, 11]
const SHOULDER_S := [11, 11, 0, 12, 0, 12, 12, 0, 12, 0, 12, 0, 12, 12, 12, 0, 12, 12, 0, 11, 11, 12, 12, 0,
		10, 0, 12]

var on_wait := Callable()                # tests: called with n at each wait
var pal := PackedByteArray()             # the 16 colours (R, G, B, 0-15) at level 100
var _seed := 1                           # DS:0xB5
var _n := 0                              # DS:0x65A, and when it was set
var _from := 0.0
var _end := 0.0
var _strip := PackedByteArray()          # the text strip, and the row being read
var _row := 0


static func available() -> bool:
	return FileAccess.file_exists(GameData.ROOT + DIR + "moji_2.bmp")


func _init() -> void:
	super()
	pal.resize(48)


# --- the program's library ---------------------------------------------------------------------

func start(n: int) -> void:
	## BB1:385
	_n = n
	var now := float(Time.get_ticks_usec())
	_from = _end if now - _end < 1.5 * BLANK else now


func poll() -> void:
	## BB1:394 until the count is done
	if _n == 0:
		return
	if on_wait.is_valid():
		on_wait.call(_n)
	repaint()
	if not fast:
		_end = _from + (_n + 1) * BLANK
		while Time.get_ticks_usec() < _end:
			await get_tree().process_frame
	_n = 0


func hold(n: int) -> void:
	## 659:7E3
	start(n)
	await poll()


func shade(lvl: int) -> void:
	## 732:27A for the 16 colours: to black under 100, to white above
	for i in 48:
		var v: int = pal[i] * mini(lvl, 100) / 100
		if lvl > 100:
			v = mini(15, v + (15 - pal[i]) * (lvl - 100) / 100)
		dib[i] = 17 * v
	_pal_dirty = true


func fade(target: int) -> int:
	## 732:91: steps of 5, a blank's wait each
	var step := 5 if level < target else -5
	if level != target:
		var l := level + step
		while l != target:
			shade(l)
			if fast or not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
				await hold(1)
			l += step
	level = target
	shade(level)
	return 0


func clear() -> void:
	bits.fill(0)
	repaint()


func load_picture(name: String) -> Array:
	var pic := read_bmp(GameData.ROOT + DIR + name + ".bmp")
	return pic if not pic.is_empty() else [0, 0, PackedByteArray(), PackedByteArray()]


func screen(name: String) -> void:
	## 51A:F(.gcp, -1): its colours at the level now, its picture (none in a palette's file)
	var pic := load_picture(name + "_gcp")
	for i in mini(48, pic[3].size()):
		pal[i] = pic[3][i] / 17
	shade(level)
	if pic[0] == W:
		put(pic, 0, 0, W, H)


func put(pic: Array, x: int, y: int, w: int, h: int, sx := 0, sy := 0) -> void:
	## CE3:66 mode 2: a box of the picture prepared by CE3:21, over what is there
	var pw: int = pic[0]
	var px: PackedByteArray = pic[2]
	for r in h:
		var o := (y + r) * W + x
		var s := (sy + r) * pw + sx
		for c in w:
			bits[o + c] = px[s + c]


func box(x0: int, y0: int, x1: int, y1: int, mode: int, col: int) -> void:
	## D36:2 filled (nothing with a corner off the screen): mode 0 the colour, 2 or it, 3 and it
	if x0 < 0 or x1 >= W or y0 < 0 or y1 >= H:
		return
	for y in range(y0, y1 + 1):
		var o := y * W
		for i in range(o + x0, o + x1 + 1):
			bits[i] = col if mode == 0 else bits[i] | col if mode == 2 else bits[i] & col


func rnd(n: int) -> int:
	## D32:8
	var ax := (_seed >> 8 | _seed << 8) & 0xFFFF
	var dx := ax
	ax = (ax >> 4 | ax << 12) & 0xFFFF
	ax = (ax ^ ax >> 8) & 1
	_seed = ax ^ ((dx << 1 | dx >> 15) & 0xFFFF)
	return _seed % n


func shutter(pic: Array, x: int, y: int) -> void:
	## 778:1F2: from the middle, two white lines leaving the picture behind them
	var w: int = pic[0]
	var h: int = pic[1]
	var mid := h / 2 - 1
	for i in h / 2:
		for r in [mid - i, mid + i + 1]:
			box(x, y + r, x + w - 1, y + r, 0, 15)
		await hold(1)
		for r in [mid - i, mid + i + 1]:
			put(pic, x, y + r, w, 1, 0, r)


func sweep(pic: Array, x: int, y: int) -> void:
	## 778:2D6: each line from the left at 4, 6 or 8 px a step, a wait every four steps
	var w: int = pic[0]
	var h: int = pic[1]
	var speed := []
	var at := []
	for r in h:
		speed.append(2 * rnd(3) + 4)
		at.append(0)
	for i in w / int(speed.min()):
		if i % 4 == 0:
			start(1)
		for r in h:
			if at[r] < w:
				put(pic, x + at[r], y + r, mini(speed[r], w - at[r]), 1, at[r], r)
				at[r] += speed[r]
		await poll()


func mosaic(pic: Array, x: int, y: int, w: int, h: int, s: int) -> void:
	## 824:B: 16 passes over cells of 4 x 4 blocks of s px, walked slantwise
	var a := w / (4 * s)
	var b := h / (4 * s)
	var p := 0
	var q := 0
	var r := 1
	var done := 0
	for pass_ in 16:
		for k in a * b:
			if done > 0 and done % MOSAIC_PACE == 0:
				await _mosaic_blank()
			var t: Array = MOSAIC[(k + pass_) % 16]
			var ox: int = (4 * p + t[0]) * s
			var oy: int = (4 * q + t[1]) * s
			put(pic, x + ox, y + oy, s, s, ox, oy)
			p += 1
			if p == a:
				p = 0
			q += 1
			if q == b:
				q = 0
				p = r
				r = (r + 1) % a
			done += 1
	await hold(0x78)


func _mosaic_blank() -> void:
	## the port's pace, not a wait of the game's (on_wait gets -1)
	if on_wait.is_valid():
		on_wait.call(-1)
	repaint()
	if not fast:
		start(0)
		_end = _from + BLANK
		while Time.get_ticks_usec() < _end:
			await get_tree().process_frame


# --- the DoLLS' plans (839:7, 907:2, 9D4:C) --------------------------------------------------------

func _rows(h: int) -> int:
	## 7BD:7: the strip's next h lines
	_row += h
	return _row - h


func _glyph(row: int, sx: int, x: int, y: int, w: int, h: int) -> void:
	for r in h:
		for c in w:
			bits[(y + r) * W + x + c] = _strip[(row + r) * 160 + sx + c]


func _cursor(x: int, y: int, w: int, h: int, off: int) -> void:
	box(x, y, x + w - 1, y + h - 1, 0, 4)
	await hold(10)
	box(x, y, x + w - 1, y + h - 1, 0, 0)
	await hold(off)


func _typed(x: int, y: int, widths: Array, h: int) -> void:
	## 7BD:40, 17F, 2BE, 3FD, 53C: the cursor three times, the characters, the cursor again
	var row := _rows(h)
	var cw := 10 if h == 16 else 9
	var at := x
	for i in 3:
		await _cursor(at, y, cw, h, 4)
	for w in widths:
		await hold(1)
		_glyph(row, at - x, at, y, w, h)
		at += w
	for i in 3:
		await _cursor(at, y, cw, h, 5)


func _lines(x: int, y: int, counts: Array) -> int:
	## the small lines, the cursor's box running ahead and blinking six times at the end; the y after
	for i in counts.size():
		if counts[i] == 0:
			y += 3
			continue
		var row := _rows(8)
		var at := x
		for j in counts[i]:
			box(at, y, at + 6, y + 7, 0, 4)
			if j % 3 == 1:
				await hold(1)
			_glyph(row, at - x, at, y, 7, 8)
			at += 7
		if i == counts.size() - 1:
			for j in 6:
				await _cursor(at, y, 7, 8, 5)
		y += 10
	return y


func _plan(names: Array, x: int, strip: int, tx: int, data: Array, arms: Array) -> void:
	var pic := load_picture(names[0])                      # the frame, 8 lines at a time
	for i in range(0, 0x148, 8):
		start(2)
		put(pic, x, i + 0x28, 0x1A8, 8, 0, i)
		await poll()
	pic = load_picture(names[1])                           # the plan, from the bottom
	for i in range(0x147, -1, -1):
		start(2)
		put(pic, x, i + 0x28, 0x1A8, 1, 0, i)
		if i % 16 == 15:
			await poll()
	_strip = load_picture("moji_%d" % strip)[2]
	_row = 0
	var row := _rows(15)
	for i in 0xA0:
		start(1)
		_glyph(row, i, tx + i, 0x48, 1, 15)
		if i % 4 == 3:
			await poll()
	await _typed(tx, 0x59, HEAD, 16)
	var y := await _lines(tx, 0x6B, data)
	box(tx, 0x59, tx + 0x9F, y, 0, 0)
	await _typed(tx, 0x59, ARMS, 16)
	for a in arms:
		await _typed(tx, 0x6B, a[0], 14)
		y = await _lines(tx, 0x7B, a[1])
		box(tx, 0x6B, tx + 0x9F, y, 0, 0)
	box(tx, 0x48, tx + 0x9F, 0x6A, 0, 0)
	pic = load_picture(names[2])                           # the machine
	for i in 0x148:
		start(2)
		put(pic, x, i + 0x28, 0x1A8, 1, 0, i)
		if i % 16 == 15:
			await poll()
	await hold(0x3C)


# --- the wipes (8C6:1, 993:7) ------------------------------------------------------------------

static func slope(x0: int, y0: int, x1: int, y1: int, n: int) -> int:
	## 659:CDD: the x of a line's nth step
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	var sx := 1 if x1 >= x0 else -1
	if dx > dy:
		return x0 + sx * n
	var e := -dy
	for i in n:
		e += 2 * dx
		if e >= 0:
			x0 += sx
			e -= 2 * dy
	return x0


func _wipe_to(name: String, down: bool) -> void:
	## a band of colour 3 across the picture, first hidden (colours 2 and 3 black): what it
	## leaves is colour 1, brought up from black at the end. The green of the band's second
	## half falls to 0, not to its half as the others (the game's: two arguments swapped)
	screen(name)
	await fade(100)
	var c := [pal[6], pal[7], pal[8]]
	for i in range(6, 12):
		pal[i] = 0
	shade(100)
	var n := 30 if down else 60
	var lead := 0xA0 if down else 0x1E0                # (the or's first line or column)
	var tail := 0 if down else 0x27C                       # (the and's)
	if down:
		box(0, 0, 0x27F, 0x9F, 2, 2)
	else:
		box(0x1E0, 0, 0x27F, 0x18F, 2, 2)
	for half in 2:
		for i in n:
			if down:
				box(0, lead, 0x27F, lead + 3, 2, 2)
				box(0, tail, 0x27F, tail + 3, 3, 1)
			else:
				box(lead, 0, lead + 3, 0x18F, 2, 2)
				box(tail, 0, tail + 3, 0x18F, 3, 1)
			for k in 3:
				if half == 0:
					pal[9 + k] = slope(c[k] / 2, 0, c[k], n, i)
				elif k == 1:
					pal[10] = slope(c[1], c[1] / 2, 0, n, i)
				else:
					pal[9 + k] = slope(c[k], 0, c[k] / 2, n, i)
			shade(100)
			if i % 3 == 2:
				await hold(1)
			lead += 4 if down else -4
			tail += 4 if down else -4
	box(0, 0, 0x27F, 0x18F, 3, 1)
	await hold(0x1E)
	for i in range(1, 16):
		for k in 3:
			pal[3 + k] = slope(0, 0, c[k], 15, i)
		shade(100)
		if i % 2 == 1:
			await hold(1)
	await hold(10)


# --- the montage, the collage and the last pictures (A7A:0, AFB:A, B61:4) -------------------------

func _blank(w: int, h: int) -> Array:
	var px := PackedByteArray()
	px.resize(w * h)
	return [w, h, px, PackedByteArray()]


func _montage() -> void:
	screen("op3_mai")
	await fade(100)
	for e in [["op3mai_1", 0x80, 0x90, 1], ["op3mai_2", 0x200, 0x80, 2], ["op3mai_3", 0, 0x80, 1]]:
		await _tile(e)
		start(0x3C)
	await poll()
	await mosaic(load_picture("apd_op_02"), 0x100, 0x100, 0x100, 0x50, 1)
	await hold(0xF0)
	await sweep(load_picture("apd_op_03"), 0x100, 0x100)
	start(0xF0)
	for e in [["op3mai_4", 0, 0x280, 2], ["op3mai_5", 0, 0x200, 2], ["op3mai_6", 0x170, 0x90, 1]]:
		await _tile(e)
		start(0x3C)
	for i in range(4, 8):
		await poll()
		await sweep(load_picture("apd_op_%02d" % i), 0x88, 0x48 if i == 4 else 0x68)
		start(0xF0)
	await poll()
	await mosaic(_blank(0xE8, 0x4C), 0x88, 0x48, 0xE8, 0x48, 1)
	await hold(0x3C)


func _tile(e: Array) -> void:
	await poll()
	await mosaic(load_picture(e[0]), e[1], 0, e[2], 400, e[3])


func _collage() -> void:
	await hold(0x3C)
	screen("op_pl")
	await fade(100)
	var i := 0
	for e in [[0x1B8, 0], [0, 0xE0], [0, 0], [0x200, 0], [0, 0x4A], [0x1C0, 0x90], [0x68, 0x3C], [0xD8, 0]]:
		i += 1
		var pic := load_picture("op_pl%d" % i)
		await mosaic(pic, e[0], e[1], pic[0], pic[1], 2 if i == 8 else 1)


func _last(name: String, x: int, y: int, names: Array) -> void:
	screen(name)
	await fade(100)
	await hold(0x3C)
	var w := 0
	for i in names.size():
		var pic := load_picture("apd_op_%02d" % names[i])
		w = pic[0]
		await sweep(pic, x, y if i == 0 else y + 0x20)
		await hold(0x3C if i == 0 else 0xF0)
	await mosaic(_blank(w, 0x4C), x, y, w, 0x48, 1)
	await hold(0x3C)


func play() -> void:
	## 2FD:4
	level = 0
	shade(0)
	clear()
	screen("apd_op")
	await fade(100)
	await shutter(load_picture("apd_op_00"), 0xF8, 0x98)
	await hold(0x3C)
	await sweep(load_picture("apd_op_01"), 0xF8, 0xC8)
	await hold(0x3C)
	for scene in 8:
		await fade(0)
		clear()
		match scene:
			0:
				screen("x4_pal")
				await fade(100)
				await _plan(["adopwi_0", "adopwi_1", "adopwi_a"], 0, 0, 0x1C0, DATA_C, [[SIDE, SIDE_C], [HAND, HAND_C]])
			1:
				await _wipe_to("kokupi3", false)
			2:
				screen("x4_pal")
				await fade(100)
				await _plan(["adopwi_0", "adopwi_2", "adopwi_b"], 0xD8, 1, 0x30, DATA_RR, [[SIDE, SIDE_RR], [HAND, HAND_C]])
			3:
				await _wipe_to("kokupi4", true)
			4:
				screen("x4_pal")
				await fade(100)
				await _plan(["adopwi_0", "adopwi_3", "adopwi_c"], 0, 2, 0x1C0, DATA_C,
						[[SIDE, SIDE_S], [SHOULDER, SHOULDER_S], [HAND, HAND_C]])
			5:
				await _montage()
			6:
				await _collage()
			7:
				await _last("ophuan3", 0x48, 0x60, [8, 9, 10])
				await fade(0)
				await _last("0opha3", 0x188, 0xA0, [11, 12])
	await fade(200)
	clear()

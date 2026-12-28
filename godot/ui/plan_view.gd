class_name PlanView
extends Control
## The operation plan's window (0x443F60, Pd2.exe window DS:0x554FA8) drawn from the
## import in the game's 640 x 400 coordinates --
## - its background plan_g.pac at (0, 0), the mission's map SMAP.pac (entry chunk - 1) at
##   (8, 0x20), the mission's name (DS:0x50CB4E by DS:0x50CE72) in the window at (0x38, 10);
## - the nine button regions (0x438210(9), DS:0x514968: pages A-D, the orders, the plans'
##   list, done, the area maps, and the XMS spot at the bottom right), which `pressed`
##   reports;
## - the orders (0x444730): plan_gb.pac at (0x178, 0xF0) while they are open, plan_gc.pac
##   put back after them;
## - a page (the mission's hooks, Plan.view_step): its title (0x188, 0x18) and lines
##   (0x188, 0x38, 28 columns, 16 px a line), its windows and pictures (the mini-map
##   mmap.pac at (0xB0, 0x50) in the frame at (0xA8, 0x48)), and the blink it waits on:
##   points (0x4DD5C0: 7 x 7 at (0xAE + 2x, 0x4E + 2y), the colour by turns with 0 every
##   0x85 ms), a frame (0x4DD7E0 at (0xB0 + 2x, 0x50 + 2y)), a SMAP cell (0x4DD9D0) or two
##   frames (0x4C7DD0); a click goes on (`advanced`);
## - the XMS box (button 8: "XMS : USE" / "XMS : unUSE", DS:0x50CBE4) until a click.
## Colours: the window's palette (0x487120, DS:0x50D6A1).

signal pressed(region: int)
signal advanced
signal maps_nav(k: int)          # the area maps' regions: 0 next, 1 the one before, 2 close
signal order_pressed(i: int)     # the orders' regions (DS:0x514A10): leave, group, name, type, time, target
signal cell_pressed(c: Vector2i) # a cell of the mission's map (8, 0x20) while one is asked

const W := 640
const H := 400
const REGIONS := [Rect2i(0x180, 0x158, 0x46, 0x12), Rect2i(0x1C8, 0x158, 0x47, 0x12),
	Rect2i(0x180, 0x16C, 0x46, 0x12), Rect2i(0x1C8, 0x16C, 0x47, 0x12),
	Rect2i(0x1BC, 0x10C, 0x47, 0x13), Rect2i(0x1C8, 0x144, 0x47, 0x12),
	Rect2i(0x230, 0x164, 0x3F, 0x13), Rect2i(0x228, 0x118, 0x4F, 0x13),
	Rect2i(0x278, 0x18F, 8, 1)]       # DS:0x514968: left, top, right, bottom (inclusive)
## BRIEFn 474:8's (DS:0x83A4): the same, then the version line's (8) and XMS's (9) corners
const REGIONS_PC98 := [Rect2i(0x180, 0x158, 0x46, 0x12), Rect2i(0x1C8, 0x158, 0x47, 0x12),
	Rect2i(0x180, 0x16C, 0x46, 0x12), Rect2i(0x1C8, 0x16C, 0x47, 0x12),
	Rect2i(0x1BC, 0x10C, 0x47, 0x13), Rect2i(0x1C8, 0x144, 0x47, 0x12),
	Rect2i(0x230, 0x164, 0x3F, 0x13), Rect2i(0x228, 0x118, 0x4F, 0x13),
	Rect2i(0x278, 0, 7, 0), Rect2i(0x278, 0x18F, 7, 0)]

var battle
var pc98: Array = []            # a PC-98 world's plan screen: its 16 colours (DS:0x854C)
var chunk := 1
var title := ""                 # the mission's name
var page_title := ""
var lines: Array = []           # the page's lines (text)
var views: Array = []           # Plan.view_step's windows and pictures
var blink: Variant = null:      # the blink waiting for a click
	set(v):
		blink = v
		_t_started = false
var _t_started := false         # (the blink's first draw made: its off phase is drawn too)
var orders := ""                # "" none, "open" (plan_gb), "closed" (plan_gc put back)
var note := ""                  # the XMS box's text, until a click
var maps_i := -1                # the area map shown (0x444500), -1 none
var list_win: Variant = null    # the plans' list's text window (0x4442C0) while it prints
var order_fills: Array = []     # the orders' windows filled with the picture table's 0x9A (0x446320)
var fill_col := Color.BLACK
var asking_cell := false
var cell_frame: Variant = null  # the target cell's frame (0x446320's XOR frame), [x, y]
## 0x444730's regions (type 2): leave, the group, its name, its type, its time, its target
const ORDER_REGIONS := [Rect2i(576, 324, 39, 14), Rect2i(388, 244, 103, 15), Rect2i(492, 244, 131, 15),
	Rect2i(388, 260, 235, 15), Rect2i(388, 276, 159, 15), Rect2i(388, 308, 141, 15)]
## 0x444500's regions (type 2): next, the one before, close
const MAPS_REGIONS := [Rect2i(0x188, 0x120, 0x2F, 0xF), Rect2i(0x1B8, 0x120, 0x2F, 0xF), Rect2i(0x188, 0x130, 0x5F, 0xF)]
var _on := false
var _t := 0.0
var _tex := {}
var _pal: Array = []


func _init() -> void:
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _xor(ops: Array, c: int) -> void:
	## XOR over the plan's pictures (plan_g at 0, the mission's smap at (8, 0x20)) as the
	## game's DIB has them (GameWindow.xor_patch)
	var root: String = GameData.ROOT
	var camp: String = battle.campaign if battle else "dash"
	var layers := [[root + "/images/plan_g/00.bmp", 0, 0], ["%s/%s/images/smap/%02d.bmp" % [root, camp, chunk - 1], 8, 0x20]]
	if not pc98.is_empty():
		for v in views:                    # (the pages' small map under its blinks)
			if v[0] == "pic":
				layers.append(["%s/%s/images/%s/%02d.bmp" % [root, camp, str(v[1]), int(v[2])], int(v[3]), int(v[4])])
	var pal16 := []
	for i in 16:
		pal16.append(pal(i))
	var r: Array = load("res://ui/game_window.gd").xor_patch(layers, ops, c, pal16)   # (not static: -s tools compile this before the GameData autoload)
	if not r.is_empty():
		_kept.append(r[0])                 # (kept until the next draw: freed, it draws white)
		draw_texture(r[0], r[1])


func tex(path: String) -> Texture2D:
	## (a picture with words, GameWindow.PICTURE_WORDS by its folder, comes with them erased
	## outside Japanese: the translations are drawn over it)
	if not _tex.has(path):
		var pic := path.get_base_dir().get_file()
		var img: Image = null
		var gw_script = load("res://ui/game_window.gd")     # (run time: -s tools compile this first)
		if gw_script.PICTURE_WORDS.has(pic):
			img = gw_script.picture_image(path, pic)
		elif FileAccess.file_exists(path):
			img = Image.load_from_file(path)
		_tex[path] = ImageTexture.create_from_image(img) if img else null
	return _tex[path]


func pal(i: int) -> Color:
	## the window's 16 colours (0x487120 from DS:0x50D6A1: B, G, R and a pad each; the
	## drawing codes 0-15 are its palette entries 10-25)
	if not pc98.is_empty():
		return pc98[i] if i >= 0 and i < pc98.size() else Color.WHITE
	if _pal.is_empty() and battle and battle.w:
		for k in 16:
			var a := 0x50D6A1 + 4 * k
			_pal.append(Color8(battle.w.mem8(a + 2), battle.w.mem8(a + 1), battle.w.mem8(a)))
	if i >= 0 and i < _pal.size():
		return _pal[i]
	return Color.WHITE


func _process(delta: float) -> void:
	if blink == null:
		return
	_t += delta
	if _t >= 0.133:                      # 0x85 ms
		_t = 0.0
		_on = not _on
		_t_started = true
		queue_redraw()


var _hover: Variant = null      # BRIEFn 474:A5E: the cell under the pointer, framed (XOR 7)
var _closing: Variant = null    # its closing frames after a pick: [x, y, step]


func _pick_cell(p: Vector2) -> Vector2i:
	## 474:A5E: the pointer kept on the map (181C:296: x 8-0x16F, y 0x20-0x187), its cell
	return Vector2i((clampi(int(p.x), 8, 0x16F) - 8) / 24, (clampi(int(p.y), 0x20, 0x187) - 0x20) / 24)


func _close_frames(c: Vector2i) -> void:
	## 474:A5E's pick: sixteen steps k, a tick's wait before each odd one, an outline (XOR 7)
	## shrunk by k drawn (k < 12) and the one shrunk by k - 4 drawn again (gone)
	for k in range(0, 16, 2):
		_closing = [c.x, c.y, k]
		queue_redraw()
		if not is_inside_tree():
			return
		await get_tree().create_timer(1.0 / 56.4).timeout
	_closing = null
	queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	if not pc98.is_empty() and asking_cell and orders == "open":
		# 474:A5E holds the pointer on the map: the cell under it framed, the right button
		# cancels, the left picks (not the block's own cell)
		if ev is InputEventMouseMotion:
			var c := _pick_cell(ev.position)
			if _hover != c:
				_hover = c
				queue_redraw()
			return
		if ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			accept_event()
			var c := _pick_cell(ev.position)
			_hover = null
			if ev.button_index == MOUSE_BUTTON_RIGHT:
				cell_pressed.emit(Vector2i(-1, -1))
			elif c != Vector2i(battle.w.ds16(0x50AD95), battle.w.ds16(0x50AD97)):
				_close_frames(c)
				cell_pressed.emit(c)
			else:
				_hover = c
			return
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		return
	accept_event()
	if note != "":
		note = ""
		queue_redraw()
		return
	if _win < _wins - 1 and page_title != "":
		_win += 1                        # the full window's wait: the next window
		queue_redraw()
		return
	if blink != null:
		advanced.emit()
		return
	var p := Vector2i(ev.position)
	if list_win != null and is_instance_valid(list_win) and list_win._waiting:
		list_win.outside(ev.button_index)
		return
	if orders == "open":
		if asking_cell and ev.button_index == MOUSE_BUTTON_LEFT and p.x >= 8 and p.x < 8 + 360 and p.y >= 0x20 and p.y < 0x20 + 360:
			cell_pressed.emit(Vector2i((p.x - 8) / 24, (p.y - 0x20) / 24))
			return
		for i in ORDER_REGIONS.size():
			var r: Rect2i = ORDER_REGIONS[i]
			if p.x >= r.position.x and p.x <= r.end.x and p.y >= r.position.y and p.y <= r.end.y:
				order_pressed.emit(i)
				return
		return
	if maps_i >= 0:
		for i in MAPS_REGIONS.size():
			var r: Rect2i = MAPS_REGIONS[i]
			if p.x >= r.position.x and p.x <= r.end.x and p.y >= r.position.y and p.y <= r.end.y:
				maps_nav.emit(i)
				return
		return
	var regs: Array = REGIONS if pc98.is_empty() else REGIONS_PC98
	for i in regs.size():
		var r: Rect2i = regs[i]
		if p.x >= r.position.x and p.x <= r.end.x and p.y >= r.position.y and p.y <= r.end.y:
			pressed.emit(i)
			return


func _font() -> Font:
	return battle.list_font() if battle else ThemeDB.fallback_font


func _text(t: String, x: float, y: float, fs := 12, c := Color.WHITE) -> void:
	draw_string(_font(), Vector2(x, y + fs), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func _line(t: String, x: float, y: float, fs := 12) -> void:
	## a window's 12 px line at y: the font's line box centred in it
	var f := _font()
	var asc := f.get_ascent(fs)
	draw_string(f, Vector2(x, y + (12.0 - asc - f.get_descent(fs)) / 2.0 + asc), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _frame(x: int, y: int, cols: int, rows: int, lh: int) -> void:
	## a ui_window_create window: its frame around cols x 8 by rows x line-height pixels
	var r := Rect2(x, y, cols * 8 + 16, rows * maxi(lh, 8) + 16)
	draw_rect(r, Color(0, 0, 0, 0.9))
	draw_rect(r, pal(15), false, 1.0)


var _kept: Array = []             # the XOR patches drawn by the last _draw


func _draw() -> void:
	_kept = []
	draw_rect(Rect2(0, 0, W, H), Color.BLACK)
	var root: String = GameData.ROOT
	var bg := tex(root + "/images/plan_g/00.bmp")
	if bg:
		draw_texture(bg, Vector2.ZERO)
		load("res://ui/game_window.gd").draw_picture_words(self, "plan_g", Vector2.ZERO)
	var camp: String = battle.campaign if battle else "dash"
	var sm := tex("%s/%s/images/smap/%02d.bmp" % [root, camp, chunk - 1])
	if sm:
		draw_texture(sm, Vector2(8, 0x20))
	_line(title, 0x38 + 8, 10)            # (0x43E510: an unframed window at (0x38, 10), 12 px lines)
	if orders != "":
		var o := tex(root + ("/images/plan_gb/00.bmp" if orders == "open" else "/images/plan_gc/00.bmp"))
		if o:
			draw_texture(o, Vector2(0x178, 0xF0))
			load("res://ui/game_window.gd").draw_picture_words(self, "plan_gb" if orders == "open" else "plan_gc", Vector2(0x178, 0xF0))
	for v in views:
		match v[0]:
			"win":
				if v[1] != 0x188:               # the title and text windows are drawn below
					_frame(v[1], v[2], v[3], v[4], v[5])
			"pic":
				var dir: String = str(v[1]).get_basename()
				var t := tex("%s/%s/images/%s/%02d.bmp" % [root, camp, dir, int(v[2])])
				if t == null:
					t = tex("%s/images/%s/%02d.bmp" % [root, dir, int(v[2])])
				if t:
					draw_texture(t, Vector2(v[3], v[4]))
			"dots":
				# FDC:15FE's dots: 2 x 2 boxes, colour 7; parts 1 and 2's: size, colour, op (4: XOR)
				var n: int = v[2] if v.size() > 2 else 2
				var c: int = v[3] if v.size() > 2 else 7
				if v.size() > 4 and v[4] == 4:
					_xor(v[1].map(func(d): return [int(d[0]), int(d[1]), int(d[0]) + n - 1, int(d[1]) + n - 1, 2]), c)
				else:
					for d in v[1]:
						draw_rect(Rect2(int(d[0]), int(d[1]), n, n), pal(c))
	if page_title != "" or not lines.is_empty():
		# (the title's and the text's windows are plan_g.pac's own frames)
		_line(page_title, 0x188 + 8, 0x18)
		# 28 columns of 8 px, 11 lines (0x188, 0x38): a translated text wraps at the window's
		# width in a smaller size; ui_window_print waits and clears a full window, so a page
		# longer than the window shows a window at a time, a click for the next (_gui_input)
		var f := _font()
		var lay := _text_rows(f)
		var fs: int = lay[0]
		var rows: Array = lay[1]
		var per: int = lay[2]
		var y := 0x38 + 8.0
		for r in range(_win * per, mini(rows.size(), (_win + 1) * per)):
			draw_string(f, Vector2(0x188 + 8, y + fs), rows[r], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
			y += fs + 4
		if _win < _wins - 1:
			draw_string(f, Vector2(0x188 + 8 + 28 * 8 - 8, 0x38 + 8 + TEXT_H), "▼", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if maps_i >= 0:
		# 0x444500: AMAP.pac entry DS:0x50663D x 4 - 4 + i at (0x30, 0x48)
		var am := tex("%s/%s/images/amap/%02d.bmp" % [root, camp, (chunk - 1) * 4 + maps_i])
		if am:
			draw_texture(am, Vector2(0x30, 0x48))
			load("res://ui/game_window.gd").draw_picture_words(self, "amap", Vector2(0x30, 0x48))
	for f in order_fills:
		draw_rect(f, fill_col)
	if cell_frame != null:
		# 0x446320: the target cell's frame, XOR 15 (an outer and an inner fill: a 2 px ring)
		var fx: int = cell_frame[0] * 24 + 9
		var fy: int = cell_frame[1] * 24 + 0x21
		_xor([[fx, fy, fx + 0x16, fy + 0x16, 2], [fx + 2, fy + 2, fx + 0x14, fy + 0x14, 2]], 15)
	if _hover != null and asking_cell:
		var hx: int = _hover.x * 24 + 9
		var hy: int = _hover.y * 24 + 0x21
		_xor([[hx, hy, hx + 0x16, hy + 0x16, 2]], 7)
	if _closing != null:
		var cx: int = _closing[0] * 24 + 9
		var cy: int = _closing[1] * 24 + 0x21
		var k: int = _closing[2]
		var rs := []
		for d in range(maxi(k - 4 + 1, 0), mini(k, 11) + 1):
			rs.append([cx + d, cy + d, cx + 0x16 - d, cy + 0x16 - d, 1])
		_xor(rs, 7)
	if _flash != null and _flash_on:
		var fx: int = _flash[0] * 0x18 + 9
		var fy: int = _flash[1] * 0x18 + 0x21
		_xor([[fx, fy, fx + 0x16, fy + 0x16, 2]], 15)
	if blink != null and not pc98.is_empty():
		_draw_blink_pc98(blink)
	elif blink != null and _on:
		_draw_blink(blink)
	elif blink != null and blink[0] == "cell" and _t_started:
		# 0x4DD9D0's off phase draws the outline in colour 0 (not the background back)
		draw_rect(Rect2(8 + 24 * blink[1] + 0.5, 0x20 + 24 * blink[2] + 0.5, 23, 23), pal(0), false, 1.0)
	if note != "":
		_frame(0xC0, 0xB0, 0x18, 2, 16)
		_text(note, 0xC0 + 8, 0xB0 + 10)


const TEXT_H := 160              # the text rows' height: inside plan_g.pac's frame (to y 235)
var _win := 0                   # the text window's page shown (a page longer than 11 lines)
var _wins := 1
var _shown := ""                # the text laid out last, its rows' count
var _shown_rows := 0


func page_text() -> String:
	## the page's lines as one stream, as ui_window_print gets them: '@' is a click wait, not
	## a line; in a translation a line break inside a sentence (the Japanese line's end, the
	## next line going on in lower case) is a space
	var t := ""
	for l in lines:
		# (each item on a line of its own)
		t += ("" if t == "" or t.ends_with("\n") else "\n") + str(l).replace("\r\n", "\n")
	t = t.replace("@", "")
	if GameData.language != "ja":
		var re := RegEx.new()
		re.compile("[ \\t]*\\n[ \\t]*(?=\\p{Ll})")
		t = re.sub(t, " ", true)
	return t.strip_edges(false, true)


func _wrap(f: Font, t: String, fs: int, wd: float) -> Array:
	## t's rows at width wd: each line broken at its spaces
	var rows := []
	for line in t.split("\n"):
		var cur := ""
		for word in line.split(" "):
			var cand := word if cur == "" else cur + " " + word
			if cur != "" and f.get_string_size(cand, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > wd:
				rows.append(cur)
				cur = word
			else:
				cur = cand
			# (a word wider than the window, as a Japanese line with no break: BRIEFn's
			# window goes on to the next row at its edge, a character at a time)
			while f.get_string_size(cur, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > wd and cur.length() > 1:
				var k := cur.length() - 1
				while k > 1 and f.get_string_size(cur.substr(0, k), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > wd:
					k -= 1
				rows.append(cur.substr(0, k))
				cur = cur.substr(k)
		rows.append(cur)
	return rows


func _text_rows(f: Font) -> Array:
	## [size, rows, rows a window]: the largest size from 11 down to 9 whose rows fit the
	## window's TEXT_H px, else 9 in windows of that many rows; the window shown follows the
	## text (a new step's first row, or the first window for a new page)
	var t := page_text()
	var fs := 11
	var rows := []
	var per := 0
	while true:
		rows = _wrap(f, t, fs, 28 * 8)
		per = TEXT_H / (fs + 4)
		if rows.size() <= per or fs == 9:
			break
		fs -= 1
	if t != _shown:
		_win = 0
		if _shown != "" and t.begins_with(_shown) and rows.size() > per:
			_win = mini(_shown_rows / per, (rows.size() - 1) / per)
		_shown = t
		_shown_rows = rows.size()
	_wins = maxi(1, ceili(rows.size() / float(per)))
	return [fs, rows, per]


var flashed := false            # the camera cell's flash done for this picker
var _flash: Variant = null      # [x, y] of the cell while it flashes
var _flash_on := false


func flash_cell(x: int, y: int) -> void:
	## BRIEFn 474:CD7 / 1522: a cell XORed in colour 15 four times, 3 ticks apart
	var f := flashed
	await flash_camera(x, y)
	flashed = f


func flash_camera(x: int, y: int) -> void:
	## 0x446E80: the camera's cell (x 0x18 + 9, y 0x18 + 0x21, 0x17 x 0x17) XORed in colour
	## 15 four times, 50 ms apart
	flashed = true
	_flash = [x, y]
	for i in 4:
		_flash_on = not _flash_on
		queue_redraw()
		if not is_inside_tree():
			return
		await get_tree().create_timer(0.05).timeout
	_flash = null
	_flash_on = false
	queue_redraw()


func _draw_blink_pc98(b: Array) -> void:
	## BRIEFn's blinks, 8 ticks a phase until a click: 36D:290 the hexes' 7 x 7 boxes at
	## (0xAE + 2x, 0x4E + 2y) in colour 0 then DS:0x8A (15) by turns (the window saved under
	## them put back after); 36D:3AC a box at (0xB0 + 2x, 0x50 + 2y) and 401:3D9 a cell's
	## outline (8 + 24 col, 0x20 + 24 row, 0x17 more) drawn with op 4, an XOR, every other
	## phase (an odd count drawn once more at the end)
	match str(b[0]):
		"points":
			var c := pal(15 if _on else 0)
			for q in b[1]:
				draw_rect(Rect2(0xAE + 2 * int(q[0]), 0x4E + 2 * int(q[1]), 7, 7), c)
		"area":
			if _on and int(b[6]) < 3:       # (1-1's mode 4: 19E8:C draws nothing past 2, kept)
				_xor([[0xB0 + 2 * int(b[1]), 0x50 + 2 * int(b[2]), 0xB0 + 2 * int(b[3]), 0x50 + 2 * int(b[4]), int(b[6])]], int(b[5]))
		"frame":
			# part 1 36D:473: a cell's outline in colour 15 and 0 by turns
			draw_rect(Rect2(8 + 24 * int(b[1]) + 0.5, 0x20 + 24 * int(b[2]) + 0.5, 23, 23), pal(15 if _on else 0), false, 1.0)
		"cell":
			if _on:
				var x := 8 + 24 * int(b[1])
				var y := 0x20 + 24 * int(b[2])
				_xor([[x, y, x + 0x17, y + 0x17, int(b[4])]], int(b[3]))


func _draw_blink(b: Array) -> void:
	match b[0]:
		"points":
			var c := pal(int(b[1]))
			var pts: Array = b[2]
			for i in range(0, pts.size() - 1, 2):
				draw_rect(Rect2(0xAE + 2 * int(pts[i]), 0x4E + 2 * int(pts[i + 1]), 7, 7), c)
		"rect":
			draw_rect(Rect2(0xB0 + 2 * b[1], 0x50 + 2 * b[2], 2 * (b[3] - b[1]) + 1, 2 * (b[4] - b[2]) + 1), pal(int(b[5])), false, 1.0)
		"cell":
			# 0x4DD9D0: a 1 px outline (x 24 + 8, y 24 + 0x20)-(+0x17, +0x17), mode 0, colour 15
			draw_rect(Rect2(8 + 24 * b[1] + 0.5, 0x20 + 24 * b[2] + 0.5, 23, 23), pal(15), false, 1.0)
		"rects":
			for q in [[b[1], b[2], b[3], b[4]], [b[5], b[6], b[7], b[8]]]:
				draw_rect(Rect2(0xB0 + 2 * q[0], 0x50 + 2 * q[1], 2 * (q[2] - q[0]) + 1, 2 * (q[3] - q[1]) + 1), pal(int(b[9])), false, 1.0)

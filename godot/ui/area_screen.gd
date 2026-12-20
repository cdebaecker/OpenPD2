class_name AreaScreen
extends Control
## TACTICS3 ovseg 18's screens (notes/areamap-draw.md) drawn from Flight's events
## (Flight.area_open_pc98, area_cells_pc98, area_status_pc98, area_cell_window_pc98,
## height_map_pc98), in the game's 640 x 400 coordinates:
## - the screen: a plane of colour indices standing for the PC-98's VRAM (255: nothing drawn,
##   what is under shows) -- the pictures (54D:E: ido_g.gcp, ido_gb.gcp, the mission's
##   SMAP picture), 11A1:8's draws (op 0 set, op 4 XOR; nothing when a coordinate leaves the
##   screen, op >= 5, colour >= 16 or kind >= 3) and 0x4047's 8 x 8 glyphs (KOMA.DAT);
## - the windows (5AC:954): drawn by their first print (45D:D: framed, its frame; unframed,
##   its pattern only), a pattern set by the caller (DS:0x5E17's checkerboard, 0x3388's solid
##   colour 0xA, else colour 0), closed by 45D:62D: a framed window or one whose background
##   was saved (45D:3A1) puts it back, an unframed one stays on the screen;
## - the regions (5AC:9D6 / 1126:39): hovering a region of style 1 XORs its box outline in
##   colour 0xF; a left click returns its index (a right click is ignored by 0x1EC).
## Colours: the screen's palette (B84:F DS:0x8F70, the plan's colours) once set, else the
## battle's. Texts: translated where the game's text has a translation (exe.csv).
## Gaps (notes/shortcuts-audit.md): the fades are instant, a picked region does not flash.

signal region_picked(r: int, at: Vector2i)

const W := 640
const H := 400
const PAT_5E17 := [[0, 6, 0, 6, 0, 6, 0, 6], [6, 0, 6, 0, 6, 0, 6, 0]]
const PAT_SOLID := [[0xA, 0xA, 0xA, 0xA, 0xA, 0xA, 0xA, 0xA], [0xA, 0xA, 0xA, 0xA, 0xA, 0xA, 0xA, 0xA]]
const PAT_ZERO := [[0, 0, 0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0]]

var battle
var campaign := ""
var mission := 1
var vram := PackedByteArray()
var pal: Array = []                 # 16 Colors once B84:F set them
var dark := false                   # B84:98(0) until B84:98(100)
var recs := {}                      # window id -> {"a": 5AC:954's args, "pat", "node", "saved", "pos"}
var regions: Array = []             # [x0, y0, x1, y1, style] (inclusive)
var picking := false
var waits := true                   # false: the '@' do not wait (tests)
var _hover := -1
var _koma := PackedByteArray()
var _tex: ImageTexture
var _dirty := true
var _kept: Array = []               # closed unframed windows: their pixels stay


func _init() -> void:
	size = Vector2(W, H)
	vram.resize(W * H)
	vram.fill(255)
	mouse_filter = Control.MOUSE_FILTER_STOP


func colour(i: int) -> Color:
	if pal.size() == 16:
		return pal[i & 15]
	return GameWindow.color(i & 15)


# --- the screen --------------------------------------------------------------------

func _put(x: int, y: int, c: int) -> void:
	if x >= 0 and y >= 0 and x < W and y < H:
		vram[y * W + x] = c & 15
		_dirty = true


func picture(path: String, x: int, y: int) -> void:
	## 54D:E: the picture's pixels as they are (colours 0-15), over everything at that place
	var b := GameWindow.bmp(path)
	if b.is_empty():
		return
	var pw := int(b[0])
	var ph := int(b[1])
	var px: PackedByteArray = b[2]
	for yy in ph:
		for xx in pw:
			_put(x + xx, y + yy, px[yy * pw + xx])
	_bury(Rect2i(x, y, pw, ph))


func draw_rect_op(x0: int, y0: int, x1: int, y1: int, op: int, c: int, kind: int) -> void:
	## 11A1:8 on the screen and on the windows over it (what the game's VRAM holds)
	for v in [x0, x1]:
		if v < 0 or v > 639:
			return
	for v in [y0, y1]:
		if v < 0 or v > 399:
			return
	if op >= 5 or c < 0 or c >= 16 or kind < 0 or kind >= 3:
		return
	var set := func(x: int, y: int) -> void:
		if op == 4:
			var v := vram[y * W + x]
			_put(x, y, (0 if v == 255 else v) ^ c)
		else:
			_put(x, y, c)
	var ax := mini(x0, x1)
	var bx := maxi(x0, x1)
	var ay := mini(y0, y1)
	var by := maxi(y0, y1)
	match kind:
		2:
			for y in range(ay, by + 1):
				for x in range(ax, bx + 1):
					set.call(x, y)
		1:
			for x in range(ax, bx + 1):
				set.call(x, ay)
				set.call(x, by)
			for y in range(ay + 1, by):
				set.call(ax, y)
				set.call(bx, y)
		0:
			var n := maxi(absi(x1 - x0), absi(y1 - y0))
			for i in n + 1:
				var t := 0.0 if n == 0 else float(i) / n
				set.call(roundi(lerpf(x0, x1, t)), roundi(lerpf(y0, y1, t)))
	for gw in _windows():
		var o := Vector2i(gw.position)
		gw._rect(x0 - o.x, y0 - o.y, x1 - o.x, y1 - o.y, 4 if op == 4 else 0, c, kind)
		gw._dirty = true
		gw.queue_redraw()
	queue_redraw()


func glyph(x: int, y: int, row: int, col: int, g: int) -> void:
	## 0x4047: KOMA.DAT glyph g, opaque, at (8 + 24x + 8col, 0x20 + 24y + 8row); x or y out
	## of 0-15 draws nothing
	if x < 0 or x > 15 or y < 0 or y > 15:
		return
	if _koma.is_empty():
		var path := "%s/%s/koma.dat" % [GameData.ROOT, campaign]
		_koma = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	if _koma.size() < 32 * (g + 1):
		return
	var px := 8 + 24 * x + 8 * col
	var py := 0x20 + 24 * y + 8 * row
	for yy in 8:
		for xx in 8:
			var b := 7 - xx
			var v := 0
			for p in 4:
				v |= ((_koma[32 * g + 8 * p + yy] >> b) & 1) << p
			_put(px + xx, py + yy, v)
			for gw in _windows():
				var o := Vector2i(gw.position)
				gw._px(px + xx - o.x, py + yy - o.y, v)
				gw._dirty = true
	for gw in _windows():
		gw.queue_redraw()
	queue_redraw()


func _windows() -> Array:
	var out := []
	for c in get_children():
		if c is GameWindow and not c.is_queued_for_deletion():
			out.append(c)
	return out


func _bury(r: Rect2i) -> void:
	## kept windows a later draw covers whole are gone from the screen
	for gw in _kept.duplicate():
		if not is_instance_valid(gw) or r.encloses(Rect2i(Vector2i(gw.position), Vector2i(gw.size))):
			_kept.erase(gw)
			if is_instance_valid(gw):
				gw.queue_free()


# --- the windows -------------------------------------------------------------------

func _node(k: int) -> GameWindow:
	var r: Dictionary = recs.get(k, {})
	if r.is_empty():
		return null
	if r.node == null:
		var a: Array = r.a                 # [frame, x, y, cols, rows, line, font]
		var gw := GameWindow.new()
		gw.framed = int(a[0]) == 1
		gw.cols = int(a[3])
		gw.rows = int(a[4])
		gw.lh = int(a[5])
		gw.code = ((int(a[6]) & 3) << 2) | 0x71
		gw.pattern = r.pat if not r.pat.is_empty() else PAT_ZERO
		gw.pal16 = pal if pal.size() == 16 else []
		gw.position = Vector2(int(a[1]), int(a[2]))
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gw.waits = waits
		gw._layout()
		var box := Rect2i(Vector2i(gw.position), Vector2i(gw.size))
		if gw.framed or r.saved:
			# (45D:3A1: the screen under it, put back by the close)
			var under := PackedByteArray()
			for y in range(box.position.y, box.end.y):
				for x in range(box.position.x, box.end.x):
					under.append(vram[y * W + x] if x < W and y < H else 255)
			r.under = [box, under]
		_bury(box)
		add_child(gw)
		r.node = gw
		if r.pos != null:
			gw._col = r.pos[0]
			gw._row = r.pos[1]
	return r.node


func _text(spec: Variant) -> String:
	## a print's text from Flight's spec (TACTICS3's strings; the translated ones by the
	## Pd2.exe address holding the same text)
	if spec is String:
		return spec
	var s: Array = spec
	match str(s[0]):
		"raw":
			var t: String = s[1]
			var va: int = {"  MOVE": 0x514888, "  BUSY": 0x514890, "STAND BY": 0x514898,
					"  SHIFT": 0x5148A4, " RETURN": 0x5148AC}.get(t, 0)
			return GameData.exe_text("dash", va) if va else t
		"addr":
			var a := int(s[1])
			if a >= 0x91F0 and a <= 0x91FC:
				# (歩 陸 砲 空 輸: one kanji in the 2 columns; translated, exe "adv.area.type<n>"'s
				# two letters, the Plus Dash abbreviations being three)
				var n := (a - 0x91F0) / 3
				var t2 := GameData.adv_area_text(campaign, "type%d" % n)
				if GameData.language != "ja" and t2 != "":
					return t2
				return GameData.exe_text("dash", [0x514864, 0x51486C, 0x514874, 0x51487C, 0x514884][n])
			if a == 0x912A:
				return "@\u000c"
			return "\u000c"                 # 0x90E8 / 0x9207
		"str":
			if int(s[1]) == 0x5E60:
				return GameData.adv_mission_name(campaign, int(s[2]))
			return GameData.call_sign(campaign, int(s[2]))
		"time":
			var m := (int(s[1]) + int(s[2])) * 5
			var hh := m / 60
			if hh >= 24:
				hh %= 24
			return "%02d:%02d" % [hh, m % 60]
		"fmt":
			var args := []
			for v in s.slice(2):
				args.append(_text(v) if v is Array else v)
			match int(s[1]):
				0x91FF, 0x9203:
					return "%2d" % args[0]
				0x9209, 0x920E:
					return "%02d" % args[0]
				0x906E, 0x9078:
					return battle.wsp("%12s %2d ", args) if battle else "%12s %2d " % args
				0x9082:
					return "\n"
				0x9084:
					return GameData.adv_area_text(campaign, "enemy", args)
				0x90EA, 0x90FA, 0x910A, 0x911A:
					return GameData.exe_text("dash", 0x514740, args)
				0x912D:
					return GameData.exe_text("dash", 0x514784, args)
	return ""


func play(ev: Array) -> void:
	## a coroutine: the events in order, the prints waiting at their '@'
	for e in ev:
		match str(e[0]):
			"fade":
				dark = int(e[1]) == 0
				queue_redraw()
			"palette":
				pal = GameData.adv_plan_palette(campaign)
				_dirty = true
			"picture":
				var nm: Variant = e[1]
				var root := "%s/%s/images/" % [GameData.ROOT, campaign]
				if nm is Array:
					picture(root + "smap/%02d.bmp" % int(e[2]), int(e[3]), int(e[4]))
				elif int(nm) == 0x91CF:
					picture(root + "ido_g/00.bmp", int(e[3]), int(e[4]))
				else:
					picture(root + "ido_gb/00.bmp", int(e[3]), int(e[4]))
			"win":
				recs[int(e[1])] = {"a": e.slice(2), "pat": [], "node": null, "saved": false, "pos": null, "under": null}
			"pattern":
				var r: Dictionary = recs.get(int(e[1]), {})
				if not r.is_empty():
					r.pat = PAT_SOLID if str(e[2]) == "solid" else PAT_5E17
			"pos":
				var r: Dictionary = recs.get(int(e[1]), {})
				if not r.is_empty():
					r.pos = [int(e[2]), int(e[3])]
					if r.node:
						r.node._col = int(e[2])
						r.node._row = int(e[3])
			"save":
				var r: Dictionary = recs.get(int(e[1]), {})
				if not r.is_empty():
					r.saved = true
			"print":
				var gw := _node(int(e[1]))
				if gw:
					await gw.print_text(_text(e[2]))
			"close":
				var r: Dictionary = recs.get(int(e[1]), {})
				recs.erase(int(e[1]))
				if not r.is_empty() and r.node:
					if r.node.framed or r.saved:
						r.node.queue_free()
						if r.get("under") != null:
							var box: Rect2i = r.under[0]
							var under: PackedByteArray = r.under[1]
							var i := 0
							for y in range(box.position.y, box.end.y):
								for x in range(box.position.x, box.end.x):
									if x < W and y < H:
										vram[y * W + x] = under[i]
									i += 1
							_dirty = true
							queue_redraw()
					else:
						_kept.append(r.node)
			"glyph":
				glyph(int(e[1]), int(e[2]), int(e[3]), int(e[4]), int(e[5]))
			"rect":
				draw_rect_op(int(e[1]), int(e[2]), int(e[3]), int(e[4]), int(e[5]), int(e[6]), int(e[7]))
			"note":
				if battle:
					var t := _text(e[2])
					battle.say(t)
					if not battle.auto_react:
						battle.show_line(t, str(e[1]) == "5CE")
			"undefined":
				if battle and battle.w:
					battle.w.safe_hit(str(e[1]), "area map: a type 5-7 group's status row (TACTICS3 0x3388)")


func close_all() -> void:
	## 0x37A1: the windows closed, the screen gone
	queue_free()


# --- the regions -------------------------------------------------------------------

func area_regions() -> void:
	## 0x1EC's 25 regions: rows 0-22 (0x190, i * 16 + 0x10)-(0x1EF, + 0xB), the close button
	## (0x24A, 0x181)-(0x277, 0x18D) style 1, the grid (8, 0x20)-(0x16F, 0x187) style 0
	regions = []
	for i in 23:
		regions.append([0x190, i * 16 + 0x10, 0x1EF, i * 16 + 0x10 + 0xB, 1])
	regions.append([0x24A, 0x181, 0x277, 0x18D, 1])
	regions.append([8, 0x20, 0x16F, 0x187, 0])


func _region_at(p: Vector2) -> int:
	for i in regions.size():
		var r: Array = regions[i]
		if p.x >= r[0] and p.x <= r[2] and p.y >= r[1] and p.y <= r[3]:
			return i
	return -1


func _xor_box(i: int) -> void:
	if i < 0 or i >= regions.size() or int(regions[i][4]) == 0:
		return
	var r: Array = regions[i]
	draw_rect_op(r[0], r[1], r[2] - 1, r[3] - 1, 4, 0xF, int(r[4]))


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed:
		for gw in _windows():
			if gw._waiting:
				gw.outside(ev.button_index)
				accept_event()
				return
	if not picking:
		return
	if ev is InputEventMouseMotion:
		var h := _region_at(ev.position)
		if h != _hover:
			_xor_box(_hover)
			_hover = h
			_xor_box(_hover)
	elif ev is InputEventMouseButton and not ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		var h := _region_at(ev.position)
		if h >= 0:
			_xor_box(_hover)
			_hover = -1
			picking = false
			region_picked.emit(h, Vector2i(ev.position))
	accept_event()


func _draw() -> void:
	if _dirty or _tex == null:
		var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
		var cols := []
		for i in 16:
			cols.append(colour(i))
		for y in H:
			for x in W:
				var v := vram[y * W + x]
				if v != 255:
					img.set_pixel(x, y, cols[v])
		_tex = ImageTexture.create_from_image(img)
		_dirty = false
	if mouse_filter == Control.MOUSE_FILTER_STOP:
		# (the whole screen is the area map's: past its 640 x 400, black as the plan's)
		draw_rect(Rect2(-W, -H, 3 * W, 3 * H), Color.BLACK)
	draw_texture(_tex, Vector2.ZERO)
	if dark:
		draw_rect(Rect2(0, 0, W, H), Color.BLACK)

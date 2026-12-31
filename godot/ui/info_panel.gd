class_name InfoPanel
extends GameWindow
## The battle's info panel (Pd2.exe window "Info", DS:0x554FB8: 0xD0 x 400 at x 0x1B2 of the
## main window), drawn from the import as 0x4830E0 / ui_date_window / 0x466790 draw it --
## - hex_g.pac at (0, 0); the mission's name (DS:0x50CB4E by DS:0x50CE72) "%a7F%s" in an
##   unframed window at (0x30, 3), 18 columns of 12 px lines (flags 1);
## - the time (0x453900 of DS:0x506651 and the turn) and the time passed (0x453900(0,
##   turn)) "%a74%s" at (0x30, 0x18) and (0x98, 0x18), 5 columns;
## - the unit panel (0x466790): none: (8, 0x30)-(199, 0xD3) cleared; a ground unit (class
##   0): the weapons' box (8, 0x90)-(0x57, 0xD3) (black outline, filled colour 7) with
##   0x466DF0's window at (0x10, 0x92) (8 x 8, 8 px font: WMES 0x1C1, the four slots'
##   launcher codes DS:0x50C0E5, then COVER UP / STACK / CARRY or "--------", inverse when
##   concealed / its gear's damage adds to 3 or more (red) / carrying), the face dface.pac
##   (crew +1; 0x24 for the computer's) at (8, 0x30) and the machine datau.pac (machine
##   +0x19) at (0x58, 0x30), or with DS:0x551D29 bit 0x100 and a picture below 7 the
##   damage diagram hidan.pac at (0x58, 0x2C) with its parts XORed (0x467520); any other
##   unit: the box (0x58, 0x30)-(199, 0x8F), its window at (0x60, 0x34) (12 x 11: WMES
##   0x1C0), the face at (8, 0x30), the machine at (8, 0x90).
## The click regions of the screen (0x47BBB0, in this window's pixels): 4 the face (the
## next DoLL), 8-14 the COMMAND buttons (部隊 武装 マップ 撤退 作戦中止 一斉 終了),
## 15 指令書, 16 システム, 22 the weapons' box (the machine status), 23 the picture.

signal region(i: int)
signal right(on_picture: bool)          # a right click (on the picture: region 4's box or not)

const X := 0x1B2
const REGIONS := {4: [8, 0x30, 0x57, 0x8F, 1], 8: [0x98, 0xE8, 199, 0xFB, 2], 9: [0x98, 0xFC, 199, 0x10F, 2],
	10: [0x98, 0x110, 199, 0x123, 2], 11: [0x98, 0x124, 199, 0x137, 2], 12: [0x98, 0x138, 199, 0x14B, 2],
	13: [0x98, 0x14C, 199, 0x15F, 2], 14: [0x98, 0x160, 199, 0x173, 2], 15: [0x88, 0x178, 199, 0x18B, 2],
	16: [0x49, 0x178, 0x87, 0x18B, 2], 22: [8, 0x90, 0x57, 0xD3, 1], 23: [0x58, 0x30, 199, 0xD3, 0],
	# the hidden ones (0x47BBB0): the refill, three option bits, the debug switch, the version
	# line, a fourth option bit
	2: [0, 399, 7, 399, 0], 5: [0x9E, 0xE1, 0xA1, 0xE5, 0], 6: [0xB4, 0xE1, 0xB7, 0xE5, 0],
	7: [0xA8, 0xE1, 0xAC, 0xE5, 0], 0x11: [0xB9, 0xE1, 0xBC, 0xE5, 0], 0x13: [200, 0, 0xCF, 0, 0],
	0x14: [0xA3, 0xE1, 0xA6, 0xE5, 0]}

var battle
var unit := -1
var _subs: Array = []


static func make(b) -> InfoPanel:
	var p := InfoPanel.new()
	p.battle = b
	p.cols = 26
	p.rows = 25
	p.lh = 16
	p.framed = false
	p.black = true
	p.position = Vector2(X, 0)
	var ids := []
	for k in REGIONS:
		var r: Array = REGIONS[k]
		p.regions.append([r[0], r[1], r[2] + 1, r[3] + 1, r[4]])
		ids.append(k)
	p._layout()
	p.right_cancel = true
	p.chosen.connect(func(v: int):
		if v >= 0 and v < ids.size():
			p.region.emit(ids[v])
		elif v == -2:
			var f: Array = REGIONS[4]
			p.right.emit(Rect2(f[0], f[1], f[2] + 1 - f[0], f[3] + 1 - f[1]).has_point(p.right_at)))
	return p


var think_x := 0x58             # DS:0x523410: ENEMY THINK's bar's right end


func think_reset() -> void:
	## 0x42B2A0: (0x58, 0xD8)-(0xBF, 0xDD) cleared (mode 1: colour 0), the bar from 0x58
	think_x = 0x58
	_rect(0x58, 0xD8, 0xBF, 0xDD, 0, 0, 2)
	queue_redraw()


func think_tick() -> void:
	## ai_progress (0x42B360): past 0xBE the bar starts again; then one pixel longer,
	## (0x58, 0xD8)-(x, 0xDD) in colour 4
	if think_x > 0xBE:
		think_reset()
	think_x += 1
	_rect(0x58, 0xD8, think_x, 0xDD, 0, 4, 2)
	queue_redraw()


func refresh() -> void:
	## the whole panel again: the picture, the name, the time and the unit
	_buf.fill(0)
	_raw.fill(0)
	blit(GameData.ROOT + "/images/hex_g/00.bmp", 0, 0)
	_translate_buttons()
	for s in _subs:
		s.queue_free()
	_subs = []
	if battle == null:
		return
	_sub(0x30, 3, 18, 1, 12, "\u0001" + char(0x7F) + battle.mission_title())
	var w: Pd2World = battle.shown_w()
	_sub(0x30, 0x18, 5, 1, 12, "\u0001" + char(0x74) + _time(w.mission_turn, w.clock_start()))
	_sub(0x98, 0x18, 5, 1, 12, "\u0001" + char(0x74) + _time(w.mission_turn, 0))
	_unit()
	minimap()
	_dirty = true
	queue_redraw()


## hex_g.pac's button words (in its pixels: the black text's box on the face, index 139)
## and their translations (ui.csv), drawn over them outside Japanese (engine-side)
const BUTTON_WORDS := [[0x98 + 2, 0xE8 + 2, 199 - 2, 0xFB - 2, "UI_PANEL_UNITS"],
	[0x98 + 2, 0xFC + 2, 199 - 2, 0x10F - 2, "UI_PANEL_ARMS"],
	[0x98 + 2, 0x110 + 2, 199 - 2, 0x123 - 2, "UI_PANEL_MAP"],
	[0x98 + 2, 0x124 + 2, 199 - 2, 0x137 - 2, "UI_PANEL_WITHDRAW"],
	[0x98 + 2, 0x138 + 2, 199 - 2, 0x14B - 2, "UI_PANEL_ABORT"],
	[0x98 + 2, 0x14C + 2, 199 - 2, 0x15F - 2, "UI_PANEL_ALL"],
	[0x98 + 2, 0x160 + 2, 199 - 2, 0x173 - 2, "UI_PANEL_END"],
	[0x88 + 2, 0x178 + 2, 199 - 2, 0x18B - 2, "UI_PANEL_ORDERS"],
	[0x49 + 2, 0x178 + 2, 0x87 - 2, 0x18B - 2, "UI_PANEL_SYSTEM"]]


func _translate_buttons() -> void:
	overlays = []
	if GameData.language == "ja":
		return
	for b in BUTTON_WORDS:
		var t := GameData.ui_text(b[4])
		if t != b[4]:
			overlay_label(b[0], b[1], b[2], b[3], t, 139, 12)
	# the hover read-outs' labels 高度 / 地形 (8 px, white on black), left of their values
	for b in [[8, 0x184, 0x17, 0x18B, "UI_PANEL_HEIGHT"], [0x28, 0x184, 0x37, 0x18B, "UI_PANEL_COVER"]]:
		var t := GameData.ui_text(b[4])
		if t != b[4]:
			overlay_label(b[0], b[1], b[2], b[3], t, 0, 8, Color.WHITE)


static func _time(t: int, d: int) -> String:
	## 0x453900: "HH:MM" of (t + d) x 5 minutes
	var m := (t + d) * 5
	return "%02d:%02d" % [(m / 60) % 24, m % 60]


func _sub(x: int, y: int, c: int, r: int, h: int, t: String) -> GameWindow:
	## an unframed window printed into the panel (black inside: no pattern given), flags 1
	var gw := GameWindow.new()
	gw.cols = c
	gw.rows = r
	gw.lh = h
	gw.framed = false
	gw.black = true
	gw.code = 0x75
	gw.waits = false
	gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gw.position = Vector2(x, y)
	gw._layout()
	add_child(gw)
	_subs.append(gw)
	gw.print_text(t)
	return gw


var _view_rect := []            # the minimap's view frame drawn (XOR), [x0, y0, x1, y1]


func minimap() -> void:
	## 0x40EB70 (the panel's minimap, DS:0x551D28 set when the panel starts): each of the
	## 72 x 72 cells a 2 x 2 block at (8 + 2 x + (y & 1), 0xE4 + 2 y) (0x46CFD0) in the colour
	## the S layer's bytes 256-511 give its tile (0x46EC20, DS:0x50DA28 = the copy at
	## DS:0x50D928 + 0x100), 7 for an own unit (status below 3), 4 for an enemy spotted (+0
	## bit 0x10); out of view (in_view 0x47CF40 false) through the mask 0x55 / 0xAA (rows
	## alternating, the pixels it leaves black); then the view's frame (0x40E920)
	if battle == null:
		return
	var w: Pd2World = battle.shown_w()
	if w.terrain.size() < 512 or w.T.is_empty():
		return
	_view_rect = []
	var sees := w.F
	var occ := w.O
	for y in 72:
		var y0 := 0xE4 + 2 * y
		for x in 72:
			var c := w.terrain[256 + w.layer(w.T, x, y)] & 15
			var o := occ[x + 72 * y] - 1 if occ.size() > x + 72 * y else -1
			if o != -1:
				if not w.is_enemy(o):
					c = 7
				elif w.ub(o, 0) & 0x10:
					c = 4
			var i := y0 * _w + 8 + 2 * x + (y & 1)
			var hid := c if x + 72 * y < sees.size() and sees[x + 72 * y] & 8 else 0   # (Ai.in_view; the masked pixels: 0x55 on the
			_buf[i] = hid if (y & 1) == 0 else c                  # even rows, 0xAA on the odd ones)
			_buf[i + 1] = c if (y & 1) == 0 else hid
			_buf[i + _w] = c if (y & 1) == 0 else hid
			_buf[i + _w + 1] = hid if (y & 1) == 0 else c
			_raw[i] = 0
			_raw[i + 1] = 0
			_raw[i + _w] = 0
			_raw[i + _w + 1] = 0
	view_frame()


func view_frame() -> void:
	## 0x40E920: the map window's area (its cells x 2 px) outlined in XOR colour 15 at
	## (8 + 2 x0, 0xE4 + 2 y0); the old frame XORed away first
	if not _view_rect.is_empty():
		var r: Array = _view_rect
		_rect(r[0], r[1], r[2], r[3], 4, 0xF, 1)
		_view_rect = []
	if battle == null or not battle.has_method("map_view_cells"):
		return
	var v: Rect2i = battle.map_view_cells()
	# (engine-side: zoomed out, the engine's map window holds more cells than the map has
	# past its origin; the frame stops at the map's edge, inside the minimap)
	var cw := mini(v.size.x, 72 - v.position.x)
	var ch := mini(v.size.y, 72 - v.position.y)
	if cw <= 0 or ch <= 0:
		queue_redraw()
		return
	var x0 := 8 + 2 * v.position.x
	var y0 := 0xE4 + 2 * v.position.y
	_view_rect = [x0, y0, x0 + 2 * cw - 1, y0 + 2 * ch - 1]
	_rect(x0, y0, x0 + 2 * cw - 1, y0 + 2 * ch - 1, 4, 0xF, 1)
	queue_redraw()


var _ro: Array = []


func readouts(x: int, y: int, occ: int) -> void:
	## 0x47BF10 (ui_map_click on a hovered hex): WMES 0x1F8 ("%aF8%2d") in 2 x 1 windows of
	## 8 px (flags 2, no pattern): X at (0x18, 0x17C), Y at (0x38, 0x17C), height_at
	## (0x46EE00) at (0x18, 0x185), the cover (0x47CD20) of the tile for the occupant's class
	## (0 with no occupant, or an enemy not spotted: +0 bit 0x10) at (0x38, 0x185)
	for s in _ro:
		if is_instance_valid(s):
			s.queue_free()
	_ro = []
	if battle == null:
		return
	var w: Pd2World = battle.shown_w()
	var cls := 0
	if occ != -1 and not (w.is_enemy(occ) and not (w.ub(occ, 0) & 0x10)):
		cls = w.unit_class(occ)
	var h := w.layer(w.H, x, y) if not w.H.is_empty() else 0
	var f: String = battle.msg_raw(0x1F8)
	for e in [[0x18, 0x17C, x], [0x38, 0x17C, y], [0x18, 0x185, h], [0x38, 0x185, w.cover_at(cls, x, y)]]:
		var gw := GameWindow.new()
		gw.cols = 2
		gw.rows = 1
		gw.lh = 8
		gw.framed = false
		gw.black = true
		gw.code = 0x79
		gw.waits = false
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gw.position = Vector2(e[0], e[1])
		gw._layout()
		add_child(gw)
		_ro.append(gw)
		gw.print_text(SortieView.fmt(f, [e[2]]))


func _unit() -> void:
	var w: Pd2World = battle.shown_w()
	var u := unit
	if u < 0 or u > 0xFD:
		_rect(8, 0x30, 199, 0xD3, 1, 0xF, 2)
		return
	var root: String = GameData.ROOT
	var camp: String = battle.campaign
	var face := 0x24
	if not w.is_enemy(u):
		face = 1 if Pd2World.s8(w.ub(u, 0xB)) < 0 else Pd2World.s8(w.ucrew(u, 1))
	var pic := w.umachine(u, 0x19)
	if w.unit_class(u) == 0:
		_rect(8, 0x90, 0x57, 0xD3, 1, 0xF, 1)
		_rect(9, 0x91, 0x56, 0xD2, 0, 7, 2)
		_weapons(0x10, 0x92, 8, 8, 0x1C1)
		if not w.is_enemy(u) and (battle.options & 0x100) and pic < 7:
			blit("%s/images/dface/%02d.bmp" % [root, face], 8, 0x30)
			blit("%s/images/hidan/%02d.bmp" % [root, pic], 0x58, 0x2C)
			MachineStatus.damage(self, w, u, 0x58, 0x2C)
		else:
			blit("%s/%s/images/datau/%02d.bmp" % [root, camp, pic], 0x58, 0x30)
			blit("%s/images/dface/%02d.bmp" % [root, face], 8, 0x30)
	else:
		_rect(0x58, 0x30, 199, 0x8F, 1, 0xF, 1)
		_rect(0x59, 0x31, 0xC6, 0x8E, 0, 7, 2)
		_weapons(0x60, 0x34, 12, 11, 0x1C0)
		blit("%s/%s/images/datau/%02d.bmp" % [root, camp, pic], 8, 0x90)
		blit("%s/images/dface/%02d.bmp" % [root, face], 8, 0x30)


func _weapons(x: int, y: int, c: int, r: int, id: int) -> void:
	## 0x466DF0: the slots' launcher codes, COVER UP (concealed, +0 bit 0x20), STACK (the
	## gear's damage +1 bits 2-3 + bits 4-5 at 3 or more: red) and CARRY (+0x34), each
	## inverse when it holds (8 px font)
	var w: Pd2World = battle.shown_w()
	var u := unit
	var lc: Dictionary = GameData.tables(battle.campaign).get("launcher_codes", {})
	var blank := GameData.exe_text(battle.campaign, 0x516F48)
	var dash := GameData.exe_text(battle.campaign, 0x516F30)
	var args := []
	for s in 4:
		var lid := w.launcher_id(u, s)
		args.append(str(lc.get(str(lid), "")) if lid != -1 else blank)
	var cov := (w.ub(u, 0) & 0x20) != 0
	args.append(0xB if cov else 9)
	args.append(GameData.exe_text(battle.campaign, 0x516F54) if cov else dash)
	var gear := ((w.ub(u, 1) >> 2) & 3) + ((w.ub(u, 1) >> 4) & 3)
	args.append(0x4B if gear >= 3 else 9)
	args.append(GameData.exe_text(battle.campaign, 0x516F60) if gear >= 3 else dash)
	var car := w.ub(u, 0x34) != 0xFF
	args.append(0xB if car else 9)
	args.append(GameData.exe_text(battle.campaign, 0x516F6C) if car else dash)
	var gw := _sub(x, y, c, r, 8, "")
	gw.black = false
	gw.code = 0x79
	gw._layout()
	gw._buf.fill(7)
	gw.print_text(GameWindow.coded(battle.text_cells(battle.msg_codes(id), args)))




var _drag := false


func _gui_input(ev: InputEvent) -> void:
	## region 3 (0x47BBB0: (8, 0xE4)-(0x97, 0x177), type 3): pressed and dragged, the map
	## follows (0x40ECA0)
	var inside := func(p: Vector2) -> bool: return p.x >= 8 and p.x <= 0x97 and p.y >= 0xE4 and p.y <= 0x177
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed and inside.call(ev.position):
			_drag = true
			battle.minimap_scroll(int(ev.position.x), int(ev.position.y))
			accept_event()
			return
		if not ev.pressed and _drag:
			_drag = false
			accept_event()
			return
	if ev is InputEventMouseMotion and _drag:
		var p: Vector2 = ev.position.clamp(Vector2(8, 0xE4), Vector2(0x97, 0x177))
		battle.minimap_scroll(int(p.x), int(p.y))
		accept_event()
		return
	# ui_map_click's -2 inside the face (8, 0x30)-(0x57, 0x8F): the previous own unit
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed and not _waiting \
			and ev.position.x >= 8 and ev.position.x <= 0x57 and ev.position.y >= 0x30 and ev.position.y <= 0x8F:
		accept_event()
		battle.face_click(true)
		return
	# 0x46FF20: a left press on a region (type not 3) arms it; the release over it answers,
	# a region of type other than 0 first blinking twice (0x470900 off / on, 50 ms each)
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not _waiting:
		accept_event()
		var r := _region_at(ev.position)
		if ev.pressed:
			_armed = r if r >= 0 and r < regions.size() and int(regions[r][4]) != 3 else -1
			return
		if _armed == -1 or r != _armed:
			_armed = -1
			return
		var k := _armed
		_armed = -1
		if int(regions[k][4]) != 0:
			for i in 2:
				_hover = -1
				queue_redraw()
				await get_tree().create_timer(0.05).timeout
				_hover = k
				queue_redraw()
				await get_tree().create_timer(0.05).timeout
			_hover = -1
			queue_redraw()
		chosen.emit(k)
		return
	super(ev)



var _last_cam := Vector2(-1, -1)
var _last_zoom := Vector2(-1, -1)


func _process(delta: float) -> void:
	## the minimap's frame follows the engine's camera (0x40E920 after each scroll_to)
	super(delta)
	if battle and battle.cam and (battle.cam.position != _last_cam or battle.cam.zoom != _last_zoom):
		_last_cam = battle.cam.position
		_last_zoom = battle.cam.zoom
		view_frame()

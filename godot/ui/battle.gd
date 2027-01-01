extends Node2D
## The tactical battle: one mission's map and forces (INIT, the campaign's squad; the
## sandbox's stand-in squad Mission.sandbox_squad), its approach, the player's commands,
## the computer's turn, the scripts' windows and the debrief, all through the ported rules
## in core/. The port's own choices are listed in notes/engine-choices.md.

const TILE_W := 48
const TILE_H := 36
const MAP := 72

var campaign := "dash"
var mission_index := 0
## The campaign's state a debrief hands to the next mission (game_mode_loop 0x487D70: the
## save, savedata.tmp, read back by the next mission start 0x416CF0): the save image, the
## mission number DS:0x50CE72 and PD2's kept crews and units (DS:0x50CE73, not saved).
static var carry := {}
## The title's start (0x46D780, ui/boot.gd) hands its savedata.tmp the same way, with
## new_campaign: game_mode_loop runs 0x421B90 first (button 0's entries returning 1).
var title_carry := {}
var debrief_lines: Array = []      # the debrief's lines (the tests read them)
var debrief_next: Array = []       # the next mission [campaign flag, chunk], or none
var debrief_done := false          # the debrief shown (the tests' runs stop there)
var debrief_result := -1        # the debrief's code (0x80 next mission, 0x81 the title), -1 none yet
var end_code := 0               # (tests) the mission's end code as mission_loop left it

var w: Pd2World
var rng: Pd2Random
var hooks: SandboxHooks
var squad: Array = []
var sandbox := false            # the stand-in squad (no player group formed)
var names := {}
var selected := -1
var mode := ""              # the command in progress: "" none (command_loop), move / fire / aimed / aa / carry / item
var move_mode := 1          # 0 high speed, 1 normal, 2 careful
var slot := 0
var item_pocket := 0     # the pocket the item command uses (mode "item")
var mm: Move.MoveMap = null
var fire_map: Move.MoveMap = null
var carry_hexes: Array = []
var move_dests: Array = []
var move_thread: Thread = null
var turn := 1
var alert: int:            # DS:0x50ADF1, the alert (in the DS block)
	get: return w.ds8(0x50ADF1) if w else 0
	set(v): w.set_ds8(0x50ADF1, v)
var script_no := 0          # DS:0x50CE72
var mission_hooks: BattleMissionHooks
var flight_hooks: BattleFlightHooks
var mission_over := false
## DS:0x551D29 (bit 1 easy, bit 5 training, bit 7 see all; the system menu's bits 4, 8, 12-15):
## the world's (Pd2World.options, saved with nothing: the game keeps it across battles)
var options: int:
	get: return w.options if w else 0
	set(v):
		if w:
			w.options = v
var busy := false
## The computer's turn runs on a worker thread so that the player's reaction menu can
## pause it; auto_react answers the menu without asking (tests, headless runs).
var auto_form := false          # tests: the automatic sortie fills the formable groups first
var auto_sortie_log: Array = []   # tests: the automatic sortie's log (its joins and checks)
var auto_sortie_plan: Array = []  # tests: auto_form's ways tried and the check's answer to each
var auto_react := false
var react_policy := Callable()     # auto_react's answers (tests); default: strongest weapon
var ai_thread: Thread = null
var end_thread: Thread = null    # the withdraw's hook, the debrief

var ai_running := false
var react_sem := Semaphore.new()
var react_answer: Variant = 1
var scripted: Array = []      # tests: the answers ask_choice / ask_table / ask_hex give, in turn
var hex_pick: Array = []         # the hexes a question on the worker thread waits a click on
var hex_pick_rc := false         # (ui_map_click: a right click answers -2)
var react_panel: Control = null
var react_target := -1
var react_menu: Array = []
var hover := Vector2i(-1, -1)
var last_ai_result := 0

var cam: Camera2D
var overlay: Node2D
var anime_view: AnimeView
var info: Label
var log_box: RichTextLabel
var hud_layer: CanvasLayer
var slot_buttons: Array = []


class SandboxHooks extends AiTurnHooks:
	## The game's hooks for a live battle: reaction fire (the computer's rule for its
	## units, the player's reaction menu for the player's: Action.player_reactions), melee,
	## unit removal, mine blasts.
	var battle
	var flag := 0

	func anim_flight(stage: int) -> void:
		battle.anim_flight(stage, anim_rec)

	func anim_view(k: int, sx: int, tx: int, ty: int) -> void:
		battle.anim_view(k, sx, tx, ty)

	func anim_close() -> void:
		battle.anim_close()

	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		return battle.anim_frame(player, x, y, i, dy, dx, anim_rec)

	func window_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> void:
		if anims:                       # a PC-98 record's window (no skip): Plus Dash's frames
			battle.anim_frame(player, x, y, i, dy, dx, anim_rec)

	func shown(u: int) -> void:
		battle.step_shown(u)

	func view_to(x: int, y: int) -> void:
		battle.view_to(x, y)

	func progress_reset() -> void:
		battle.call_deferred("_think", false)

	func progress() -> void:
		battle.call_deferred("_think", true)

	func react(u: int) -> int:
		var reactors := Sight.reaction_candidates(w, u, battle.alert, w.n_units)
		if reactors.is_empty():
			return 0
		var t := u
		var f := flag
		if w.is_enemy(u):
			# the player's units react: the game's menu loop (Action.player_reactions), with
			# an automatic answer until the battle can pause the computer's turn for a menu
			var mode := 10 if w.unit_class(t) >= 2 else 5
			if not battle.auto_react:
				var ask := func(menu: Array, tt: int) -> Variant: return battle.ask_reaction(menu, tt, mode)
				return Action.player_reactions(w, rng, reactors, t, f, ask, self, easy)
			if battle.react_policy.is_valid():
				return Action.player_reactions(w, rng, reactors, t, f, battle.react_policy, self, easy)
			var choose := func(menu: Array, tt: int) -> Variant:
				var tp := w.pos(tt)
				for b in menu:
					var bp := w.pos(b)
					var best := -1
					var best_atk := 0
					for s in Action.weapon_choices(w, b, mode, Pd2World.hexdist(bp.x, bp.y, tp.x, tp.y)):
						if s < 4:
							var atk := Move.final_attack(w, b, s, mode == 10)
							if atk > best_atk:
								best = s
								best_atk = atk
					if best != -1:
						battle.say("%s reacts at %s" % [battle.unit_name(b), battle.unit_name(tt)])
						return [b, [best]]
				return 1
			return Action.player_reactions(w, rng, reactors, t, f, choose, self, easy)
		var shot := func(b: int, s: int) -> int:
			battle.say("%s reacts at %s" % [battle.unit_name(b), battle.unit_name(t)])
			return Action.reaction_shot(w, rng, b, s, t, f, self, easy)
		return Move.ai_reactions(w, rng, reactors, u, flag, shot)

	func fire(u: int, slot: int, x: int, y: int) -> int:
		# (engine-side: the shot logged, for the battle log and the tests)
		var o := w.O[x + 72 * y] - 1 if w.on_map(x, y) else -1
		var hp0 := w.ub(o, 0xD) if o >= 0 else 0
		var res := super(u, slot, x, y)
		battle.say("%s fires (slot %d) at %s (%d, %d): %s" % [battle.unit_name(u), slot,
				battle.unit_name(o) if o >= 0 else "-", x, y,
				"%d damage" % (hp0 - w.ub(o, 0xD)) if o >= 0 else "no unit"])
		return res

	func melee(u: int, o: int) -> int:
		return Melee.melee(w, rng, u, o, battle.alert, easy, Callable(), battle.melee_ui.bind(u, o))

	func melee_ui(ev: Array, a: int, b: int) -> void:
		battle.melee_ui(ev, a, b)

	func destroy(k: int) -> void:
		Action.destroy(w, k)                       # 0x480140, emulated
		battle.say("[color=orange]%s destroyed[/color]" % battle.unit_name(k))

	func mine_blast(x: int, y: int) -> void:
		battle.say("mine explodes at %d, %d" % [x, y])

	func intercept_choice(t: int, best: int) -> int:
		## intercept (0x4149F0) for a player unit: "intercept the missile?" (0x1E5: the
		## pilot's given and family names, the machine's name), then the weapon picker in
		## mode 7 until a slot or a cancel. auto_react (tests): the best slot.
		if battle.auto_react:
			return best
		if not battle.ask_prompt(battle.msg(0x1E5, battle.intercept_names(t)), false):
			return -1
		while true:
			var pick: int = battle.ask_weapon(t, 7, 0)       # the picker in mode 7
			if pick == -2:
				return -1
			if pick < 4:
				return pick
		return -1

	# the player's move command and its mine dialogs; they run on the move's worker
	# thread and wait for the answer (auto_react: the defaults, without asking)
	func confirm(msg: int, args: Array) -> bool:
		return battle.ask_prompt(battle.msg(msg, args), true)

	func use_weapon(a: int, p: int) -> bool:
		return battle.ask_prompt(battle.msg(0x1A7), true)       # melee's own prompt (0x424490)

	func mine_found(u: int) -> void:
		battle.say_msg(0x1A6)

	func mine_clear(u: int, msg := 0x1A3) -> bool:
		return battle.ask_box(battle.msg(msg), false, 0)     # 0x475730 / 0x4737D2: kind 0

	func mine_shoot(u: int) -> Variant:
		if not battle.ask_box(battle.msg(0x1A4), false, 0):
			return null
		while true:
			# the weapon picker (mode 3): a slot shoots the mine; a magazine item (4 + slot)
			# runs the slot menu (0x427530) and asks again (step_mine_found 0x4756A0)
			var pick: int = battle.ask_weapon(u, 3, 0)       # the picker in mode 3
			if pick >= 4:
				battle.slot_menu_flow(u, pick - 4, true)
				continue
			if pick != -2:
				battle.say_msg(0x1A5)
			return [pick]
		return null


func _ready() -> void:
	var tables := GameData.tables(campaign)
	var doc := GameData.mission(campaign, mission_index)
	mission_record = doc.get("record", PackedByteArray())
	# a campaign's first mission starts a new campaign (0x421B90): the pilot choice answered
	# with its "fill at random" (rand() seeded from the clock, as 0x48F7A0 does)
	var save := GameData.save_image(campaign)
	var pick: Campaign.Hooks = Campaign.Hooks.new() if mission_index == 0 else null
	var crt := Campaign.CrtRand.new(int(Time.get_unix_time_from_system()))
	var carried := carry if title_carry.is_empty() else title_carry
	carry = {}
	if carried.has("world"):
		_ready_loaded(carried)
		return
	if carried.has("adv_world"):
		_ready_adv(carried)
		return
	if not carried.is_empty():
		save = [Debrief.SAVE_BASE, carried.image]     # the debrief's (or the title's) save
		pick = Campaign.Hooks.new() if carried.get("new_campaign", false) else null
	# the sandbox's PD2 chunk 0 starts as the title's new game does (0x46D780 "0"); its
	# other chunks from their SAVEDATA.ORG as it is (the title, ui/boot.gd, starts the rest)
	if pick != null and _pick_interactive():
		# the pilot choice's windows (0x422050) wait for the player: the build runs on a
		# worker thread meanwhile
		var ph := BattlePickHooks.new()
		ph.battle = self
		var th := Thread.new()
		var fresh := carried.is_empty() and campaign == "pd2"
		th.start(func(): return Mission.build(tables, doc, campaign, save, ph, crt, fresh))
		while th.is_alive():
			await get_tree().process_frame
		w = th.wait_to_finish()
		_pick_close()
	else:
		w = Mission.build(tables, doc, campaign, save, pick, crt, carried.is_empty() and pick != null and campaign == "pd2")
	w.play_safe = true          # in play: the game's crashes / hangs take RULES.md 5.23's logged safe path
	# "Fix bugs" and "Rules": the options as the mission starts, or what a battle's save was made with
	if carried.get("resume", false):
		var rec := Title.rec_name((w.ds8(0x50AD94) & 0xFF) - 1)
		set_choices(SaveFiles.marked(rec), SaveFiles.rules_of(rec))
	else:
		set_choices(Settings.fix_bugs, Settings.rules)
	# DS:0x50CE72, the mission number (0x46D780): PD2 chunks are 1-10, DASH chunks 11-22;
	# after a debrief, the number it set
	script_no = mission_index + (1 if campaign == "pd2" else 11)
	if not carried.is_empty():
		script_no = int(carried.script)
		w.stash = carried.stash
	w.script_no = script_no
	mission_hooks = BattleMissionHooks.new()
	mission_hooks.battle = self
	flight_hooks = BattleFlightHooks.new()
	flight_hooks.battle = self
	flight_hooks.easy = options & 2 != 0
	mission_hooks.flight = flight_hooks
	mission_hooks.options = options
	w.map_chg = GameData.tables(campaign).get("map_chg", []) if campaign == "dash" else []   # (DASH mission 6's tide)
	var resume: bool = carried.get("resume", false)
	if not resume and not carried.get("loop", false):
		# the mission start's loop (0x416CF0, Plan): DS:0x50663A and the mission turn 0, the
		# briefing (0x4DD2F0: the SCN_MIS record, the mission's init), the plan, the sortie
		Plan.pre_battle_begin(w)
		GameAudio.music_start(9)         # 0x416CF0's first call: music_start(9) (RULES.md 5.26)
	if script_no == 1:
		for p in doc.get("exits", []):       # its load script's exit table (0x519FE8)
			w.exits.append(Vector2i(int(p[0]), int(p[1])))
	w.phase = 0
	# (random()'s word DS:0x50AD90 is part of the save and nothing else seeds it: the sequence
	# goes on from the debrief, or from a battle's save; a new campaign's word is 1)
	rng = Pd2Random.new(start_seed if start_seed >= 0 and not resume else w.ds16(0x50AD90))
	hooks = SandboxHooks.new(w, false, rng)
	hooks.battle = self
	hooks.anims = options & 0x10 == 0         # set here too, not only per frame (_process): a turn
	hooks.follow = options & 8 != 0           # started before the next frame would play without them
	names = {"crew": tables.crew_names, "machine": tables.machine_names}
	var tex := GameData.map_texture(campaign, mission_index)
	_map_tiles()
	if tex:
		var s := Sprite2D.new()
		s.texture = tex
		map_sprite = s
		s.centered = false
		add_child(s)
	overlay = Node2D.new()
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	anime_view = AnimeView.new()                 # the attacks' animations (option 0x10)
	anime_view.battle = self
	anime_view.load_pack(campaign)
	add_child(anime_view)
	cam = Camera2D.new()
	cam.zoom = Vector2.ONE                # (the map window at the game's 1:1: 48 x 36 px hexes)
	_cam_limits()
	add_child(cam)
	_build_hud()
	if resume:
		_resume_battle()
	else:
		brief_code = await _briefing(doc.get("record", PackedByteArray()))
		pre_battle_rounds += 1
		_plan()


func _briefing(record: PackedByteArray) -> int:
	## 0x4DD2F0 (Plan.briefing): the mission's record and its init. An init with windows
	## (DASH mission 13's 0x12E / 0x12D, mission 10's note) runs on a worker thread as the
	## scripts do, its windows waiting for their clicks over a black screen (0x416CF0 draws
	## nothing before it: the title faded out)
	if auto_react or _headless():
		return Plan.briefing(w, record, mission_hooks)
	briefing_now = true
	var under := _screen_under()
	var th := Thread.new()
	th.start(func(): return Plan.briefing(w, record, mission_hooks))
	while th.is_alive():
		await get_tree().process_frame
	var code: int = th.wait_to_finish()
	under.queue_free()
	briefing_now = false
	return code


func dialog_wait(t: String) -> void:
	## 0x4DD390 with no choices outside the sortie (an init's message): the framed window at
	## (0x98, 0x90), 40 x 5 of 12 px (flags 1), the text and a '@' unless it ends with one,
	## then a click
	var tw := GameWindow.text_window(0x98, 0x90, 0x28, 5, 1)
	tw.lh = 12
	tw._layout()
	tw.role = "sortie_dialog"
	tw.waits = true
	_hold([tw])
	var x := t
	if GameWindow.translated(x):
		x = GameWindow.fit(x, 0x28)
	if not x.ends_with("@"):
		x += "@"
	await tw.print_text(x)
	_close_window(tw)


func mission_title() -> String:
	## the panel's and the radar's mission name (Advanced: the part's own table)
	if campaign.begins_with("adv"):
		return GameData.adv_mission_name(campaign, mission_index + 1)
	return SaveFiles.mission_name(script_no)


var map_T := PackedByteArray()       # the tiles the map's picture shows
var tile_sheet: Texture2D = null     # the mission's 256 tiles, 16 a row (the import's maps/tNN.png)


var map_sprite: Sprite2D = null
var map_shown := -1                  # the map file shown (the mission's own, or 1-7's second)


func _map_index(dw: Pd2World) -> int:
	## 1-7's second map (TACTICS1 ovseg 29 0x2C6E, the files' chunk 8) has its own tiles and pictures
	return 7 if campaign == "adv1" and mission_index == 6 and dw != null and AdvPart1.p1m7_second(dw) else mission_index


func _map_tiles(i := -1) -> void:
	map_shown = i if i >= 0 else mission_index
	map_T = GameData.mission(campaign, map_shown).M
	tile_sheet = GameData.tile_sheet(campaign, map_shown)


func _map_changed() -> void:
	var i := _map_index(shown_w())
	if i == map_shown or map_sprite == null:
		return
	var tex := GameData.map_texture(campaign, i)
	if tex == null:
		return
	_map_tiles(i)
	map_sprite.texture = tex


func _draw_tile(dw: Pd2World, x: int, y: int, o: Vector2) -> void:
	## a hex whose tile a script changed (a ruin, the tide, another map), over the picture
	var i := x + MAP * y
	if tile_sheet == null or i >= map_T.size() or i >= dw.T.size() or dw.T[i] == map_T[i]:
		return
	var t := dw.T[i]
	overlay.draw_texture_rect_region(tile_sheet, Rect2(o, Vector2(TILE_W, TILE_H)),
			Rect2((t & 15) * TILE_W, (t >> 4) * TILE_H, TILE_W, TILE_H))


func _scene_setup(hud := true) -> void:
	## the map, the overlay, the camera and the command bar (a battle carried from a load)
	var tex := GameData.map_texture(campaign, mission_index)
	_map_tiles()
	if tex:
		var s := Sprite2D.new()
		s.texture = tex
		map_sprite = s
		s.centered = false
		add_child(s)
	overlay = Node2D.new()
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	anime_view = AnimeView.new()                 # the attacks' animations (option 0x10)
	anime_view.battle = self
	anime_view.load_pack(campaign)
	add_child(anime_view)
	cam = Camera2D.new()
	cam.zoom = Vector2.ONE                # (the map window at the game's 1:1: 48 x 36 px hexes)
	_cam_limits()
	add_child(cam)
	if hud:
		_build_hud()


func set_choices(fix: bool, rules: String) -> void:
	## the Options' "Fix bugs" and "Rules" for this battle, and for the saves it writes
	w.fix_bugs = fix
	SaveFiles.fix_bugs = fix
	w.rules = rules
	SaveFiles.rules = rules


func _ready_loaded(carried: Dictionary) -> void:
	## The system menu's load (Title.battle_menu entry 1) has set the mission up again from
	## the save (possibly another mission: the scene is the loaded chunk's); the player's
	## phase goes on with that world, as 0x4847C0 returns to the command loop.
	w = carried.world
	rng = carried.rng
	script_no = w.script_no
	_battle_hooks()
	_scene_setup()
	GameAudio.mission_music(Debrief.chunk(w))     # 0x4847C0's load: the mission's tune (5.26)
	_resumed_phase()


func _ready_adv(carried: Dictionary) -> void:
	## Advanced POWER DoLLS 2 (PC-98): BRIEFn's world (GameData.adv_brief3_world: the new
	## game, the mission load, the entry) on BRIEFn's plan screen, drawn in the sortie screen's
	## frames (the decision of 2026-12-11) with BRIEFn's buttons (Brief3._button), after
	## BRIEFn's plan screen (474:8, in Plus Dash's plan window: _adv_plan_begin). The plan
	## editor, the save and load and the template menu are not wired yet; TACTICSn's battle
	## is not ported: the start ends at the title.
	w = carried.adv_world
	w.play_safe = true
	var ch: Array = carried.get("adv_choices", [Settings.fix_bugs, Settings.rules])   # (the title's continue: the save's)
	set_choices(ch[0], ch[1])
	rng = Pd2Random.new(int(Time.get_ticks_usec()) & 0xFFFF, true)
	script_no = 0
	_battle_hooks()
	_build_hud()                    # (the windows' root; no map: BRIEFn's world has no terrain)
	if carried.get("adv_tactics", false):
		_adv_tactics_run(SaveFiles.adv_disk())     # (REPORTn's 0xE0: TACTICSn with no briefing)
		return
	# BRIEFn's main: tune 2 / 3 / 4 by the campaign (the mission - 1) / 7
	GameAudio.adv_music(2 + (Pd2World.s16(w.ds[0x8E] | w.ds[0x8F] << 8) - 1) / 7)
	_adv_plan_begin()


func _adv_plan_begin() -> void:
	## BRIEFn's main loop (BRIEF3 1940:3FA): the entry 36D:1 (done by the boot the first time;
	## again after the sortie screen's back), DS:0x4873 = 1, the plan screen 474:8
	w.ds[0x94] = 1                          # (DS:0x4873, the block's +0x94)
	plan_st = {"mode": "page", "k": 0, "g": 0, "ask": null, "i": 0, "j": 0,
		"adv": {"marker": null, "last": -1, "tgt": ""}}
	_fade_now(0)
	_plan_view_open()
	_plan_draw()
	screen_fade(100)


func _adv_sortie_begin() -> void:
	## 474:8 done: the sortie screen 615:8
	adv_state = Brief3.state()
	Brief3.sortie_open(w)
	sortie_act = null
	sortie_answers = []
	sortie_request = null
	sortie_hooks = BattleSortieHooks.new()
	sortie_hooks.battle = self
	sortie_page = adv_state.layout
	sortie_pool_first = 0
	sortie_member_first = 0
	sortie_sel = adv_state.sel
	_fade_now(0)
	_sortie_draw()
	screen_fade(100)


var adv_state := {}            # BRIEFn's screen state (Brief3.state: sel, layout, scroll, mscroll)


func _sortie_close() -> void:
	if sortie_panel:
		sortie_panel.queue_free()
		sortie_panel = null
	sortie_view = null


func _adv_plan_region(i: int) -> void:
	## BRIEFn 474:8's buttons (regions DS:0x83A4, jump table cs:0x14F): 0-3 the pages A-D
	## (the mission's hooks DS:0x8C / 0x9C / 0xAC / 0xBC), 4 the plan editor (474:163) then
	## page A again, 5 the plans' list (474:133B), 6 done, 7 the area maps (474:1955), 8 the
	## version line (FDC:60C of DS:0x8350), 9 XMS : USE / unUSE (DS:0x5E35: set by the start's
	## XMS check; the port has none: 0 as the data has it, "unUSE")
	match i:
		0, 1, 2, 3:
			plan_st.mode = "page"
			plan_st.k = i
			plan_st.j = 0
		4:
			# 474:163: plan_gb.gcp at (0x178, 0xF0), group 0's panel (474:CD7), the title
			# DS:0x62C6 at (0x188, 0x18); its six regions DS:0x8408 (Plus Dash's) until a leave
			plan_st.mode = "orders"
			plan_st.g = 0
			plan_st.ask = null
			_adv_show(0)
		5:
			plan_st.mode = "list"
			if plan_view:
				_plan_view_update()
				_plan_list_show()
				return
		6:
			_plan_done()
			return
		7:
			plan_st.mode = "maps"
			plan_st.i = 0
			if plan_view:
				plan_view.maps_i = 0
		8, 9:
			var t := GameData.adv_version_line(campaign) if i == 8 else plan_exe(0x514AA4)
			plan_xms_shown = t
			var n := mini(GameWindow.text_cols(t), 76)
			var gw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, 1, 1)
			gw.waits = not _headless()
			var hold := Control.new()
			hold.size = Vector2(PlanView.W, PlanView.H)
			hold.mouse_filter = Control.MOUSE_FILTER_STOP
			hold.add_child(gw)
			hold.gui_input.connect(func(ev: InputEvent):
				if ev is InputEventMouseButton and ev.pressed:
					gw.outside(ev.button_index))
			plan_view.add_child(hold)
			await gw.print_text(t + "\n")
			if is_instance_valid(hold):
				hold.queue_free()
	_plan_draw()


func _adv_page_view() -> void:
	## a page of BRIEFn's (Brief3.page_steps at plan_st.j clicks): its heading (Pd2.exe's text
	## of the same words), the mission's MES texts, the small map (window (0xA8, 0x48) and
	## mmapq picture DS:0x121 - 1 at (0xB0, 0x50)) with its dots, the blink waiting
	var m := w.mem8(0x50663D)
	var ats := {}
	var part := w.adv_part
	var news := Brief3.plan_news(w)
	for it in Brief3.PAGES.get(part * 10 + m, [[], [], [], []])[plan_st.k]:
		if it[0] == "text" or it[0] == "news":
			var id := int(it[1]) if it[0] == "text" else int(news[0])
			ats[id] = GameData.base_raw(campaign, id, mission_index).count("@")
	var steps := Brief3.page_steps(part, m, plan_st.k, ats, w.fix_bugs, news[0],
			[w.ds16(0x50AD95), w.ds16(0x50AD97)])
	var st: Dictionary = steps[mini(plan_st.j, steps.size() - 1)]
	plan_view.page_title = _adv_heading(str(st.title))
	# (a form feed in the program's text clears the window: what came before it is gone)
	var from := 0
	for i in st.texts.size():
		if _adv_page_clears(int(st.texts[i][0]), int(st.texts[i][1])):
			from = i
	plan_view.lines = st.texts.slice(from).map(func(t): return _adv_page_text(int(t[0]), int(t[1]), news))
	var views := []
	for v in st.views:
		if v[0] == "map":
			views += [["win", 0xA8, 0x48, 0x12, 9, 16], ["pic", "mmap", v[1] if v.size() > 1 else m - 1, 0xB0, 0x50]]
		else:
			views.append(v)
	plan_view.views = views
	plan_view.blink = st.blink


func _adv_page_clears(id: int, cut: int) -> bool:
	## the program's own text, up to where it is printed, has a form feed: 1245:3 clears the window
	var raw := GameData.message_ja(campaign, id, mission_index)
	if cut >= 0:
		raw = "@".join(raw.split("@").slice(0, cut + 1))
	return raw.contains(char(12))


func _adv_page_text(id: int, cut: int, news := []) -> String:
	## a page's MES text, whole (cut -1) or up to its cut-th '@' (where 1245:3 waits); news:
	## 1-4's (Brief3.plan_news): its text's names and count
	var raw := GameData.base_raw(campaign, id, mission_index)
	if cut >= 0:
		raw = "@".join(raw.split("@").slice(0, cut + 1))
	var args := []
	if news.size() > 1 and news[1] >= 0 and id == news[0]:
		var names: Array = GameData.tables(campaign).get("crew_names", [])
		var i := Flight.s8(w.mem8(Brief3.CREWS + 16 * news[1]))
		args = (names[i] if i >= 0 and i < names.size() else ["", ""]) + [news[2]]
	return GameData.format_text(raw, args).replace(char(12), "").replace("@", "").strip_edges()


func _adv_show(g: int) -> void:
	## 474:CD7's state (Brief3.plan_show) when the editor shows group g: by the type's kind,
	## 0 the target cell (+0x1A, +0x1B) flashed four times (XOR 15, 3 ticks apart) then kept
	## framed and "%2d-%2d" printed, unless g was the group drawn last (DS:0x844C; the frame
	## DS:0x8444); 1-3 the direction's (DS:0x6298) or site's (DS:0x62DE) name, the frame taken
	## away; 4 "%10s" of nothing; above 4 the frame taken away and the target's window not
	## printed (what it showed stays)
	var v: Dictionary = plan_st.adv
	var k := Plan.kind(w, g)
	if k == 0:
		if v.last != g:
			var x := Flight.s8(Flight.gb(w, g, 0x1A))
			var y := Flight.s8(Flight.gb(w, g, 0x1B))
			v.marker = null
			v.tgt = "%2d-%2d" % [x, y]
			v.last = g
			if plan_view and not _headless():
				plan_view.cell_frame = null
				await plan_view.flash_cell(x, y)
			v.marker = [x, y]
			if plan_view and plan_st.mode == "orders":
				plan_view.cell_frame = v.marker
				plan_view.queue_redraw()
			return
	elif k >= 1 and k <= 3:
		v.marker = null
		var names := SaveFiles.choice_texts(Plan.DIRECTIONS if k == 1 else Plan.SITE_NAMES)
		var i := Flight.s8(Flight.gb(w, g, 0x1F))
		v.tgt = names[i] if i >= 0 and i < names.size() else ""
	elif k == 4:
		v.tgt = ""
	else:
		v.marker = null
	v.last = g


func _adv_clock(t: int) -> String:
	## FDC:13CE(t, DS:0x135): the clock of a time
	var head: PackedByteArray = w.static_mem[0x506638]
	return Brief3.clock(t, head[0x135 - 0x11C] | head[0x136 - 0x11C] << 8)


func _adv_plan_leave() -> void:
	## 474:163's leave: the mission's orders hook (Brief3.orders_hook: it asks nothing), the
	## frame taken away, the group drawn last forgotten, plan_gc.gcp put back; 474:8 shows page A
	Brief3.orders_hook(w, w.mem8(0x50663D))
	plan_st.adv.marker = null
	plan_st.adv.last = -1
	plan_st.mode = "page"
	plan_st.k = 0
	plan_st.j = 0


func _adv_heading(ja: String) -> String:
	## a page's heading: Pd2.exe's of the same words (the import keys BRIEF3's by them)
	for va in Plan.PAGE_TITLES:
		if GameData.tables(campaign).get("exe_text", {}).get("%X" % va, "").replace(char(12), "") == ja:
			return plan_exe(va)
	return ja


func _adv_plan_list() -> Array:
	## 474:133B (Brief3.plan_list): the texts, MES 0xF1 + type of the mission's; the clock from
	## DS:0x135; a first place left unset (a type past kind 3 listed first) shows nothing
	var gm := {}
	for t in 16:
		gm[0xF1 + t] = GameData.base_raw(campaign, 0xF1 + t, mission_index)
	var names := []
	var signs := []
	for i in 64:
		names.append(GameData.unit_name(campaign, i))
		signs.append(GameData.call_sign(campaign, i))
	var head: PackedByteArray = w.static_mem[0x506638]
	var base := head[0x135 - 0x11C] | head[0x136 - 0x11C] << 8
	var out := []
	for r in Brief3.plan_list(w, gm, names, signs, SaveFiles.choice_texts(Plan.DIRECTIONS),
			SaveFiles.choice_texts(Plan.SITE_NAMES), base):
		out.append(str(r[1]))
	return out


class AdvDriveHooks extends Brief3.Hooks:
	## BRIEFn's lists and questions answered from a queue (as SortieDriveHooks); past its end
	## the request is recorded and cancelled (lists -2, questions 0). The crew and armament
	## screens are kept to open once the button is done. The save and load (Brief3.save /
	## load) run on disk, a copy of user://adv the caller writes back after the real run;
	## their notes and lines are kept to show then.
	var answers: Array
	var request: Variant = null
	var shown: Array = ["", []]
	var screens: Array = []
	var y := 0xB4
	var not_yet := false
	var world: Pd2World
	var disk := {}
	var names := []                     # BRIEF3's mission names (DS:0x5E79), bytes
	var now := [0, 0, 0, 1996, 1, 1]
	var said := []                      # ["note" / "line", text bytes or ["mes", id] / ["reload"]]
	var exit := false

	func _init(a: Array) -> void:
		answers = a.duplicate()

	func _next(req: Array, d: int) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = req
		return d

	func showing(kind: String, data: Array) -> void:
		shown = [kind, data]

	func list(rows: int) -> int:
		return _next(["adv_list", shown[0], shown[1], rows], -2)

	func ask(msg: int) -> int:
		return _next(["ask", msg], 0)

	func armament(c: int) -> void:
		screens.append(["armament", c])

	func profile(c: int) -> void:
		screens.append(["profile", c])

	func mouse() -> int:
		return y

	func save_pick() -> int:
		var ds := Brief3.ds_image(world)
		var r: Variant = Brief3.save(ds, disk, AdvSaveHooks.new(self), names, [0xFFFF, 1024, 1], now)
		if r == null:
			world.fault = "save: " + Brief3.save_fault
			return 0
		Brief3.ds_apply(world, ds)
		return int(r)

	## FDC:421: kemuriqs.dat, DS:0x11C's 0xD20 bytes as they are (the sortie writes them)
	func open(name: PackedByteArray) -> int:
		var nm := ""
		for c in name:
			nm += char(c)
		var ds := Brief3.ds_image(world)
		disk[nm.to_upper()] = {"data": ds.slice(0x11C, 0x11C + 0xD20),
				"time": (int(now[2]) / 2) | int(now[1]) << 5 | int(now[0]) << 11,
				"date": int(now[5]) | int(now[4]) << 5 | ((int(now[3]) - 1980) & 0x7F) << 9}
		return 1

	func load(w: Pd2World) -> int:
		var ds := Brief3.ds_image(w)
		var r: Variant = Brief3.load(ds, disk, AdvSaveHooks.new(self))
		if r == null:
			w.fault = "load: " + Brief3.save_fault
			return 0
		if r is String:                 # MES 9 and exit(0x81): the image read over, to the shell
			Brief3.ds_apply(w, ds)
			exit = true
			return 0
		if int(r):
			Brief3.ds_apply(w, ds)
		return int(r)


class AdvSaveHooks extends Brief3.SaveHooks:
	## the save's and load's lists and questions through AdvDriveHooks' queue
	var d: AdvDriveHooks

	func _init(dh: AdvDriveHooks) -> void:
		d = dh

	func list(kind: String, rows: Array) -> int:
		return d._next(["adv_list", "save_rows", [kind, rows], rows.size()], -2)

	func ask(text: PackedByteArray) -> int:
		return d._next(["save_ask", text], 0)

	func loaded(name: String) -> void:
		SaveFiles.fix_bugs = SaveFiles.adv_marked(name)
		SaveFiles.rules = SaveFiles.adv_rules_of(name)

	func note(t: Variant) -> void:
		d.said.append(["note", t])

	func line(t: Variant) -> void:
		d.said.append(["line", t])


func _adv_region(r: int, at: Vector2) -> void:
	## BRIEFn 615:8's answer to button r (Brief3._button): its lists and questions in the
	## sortie screen's windows (the same texts, places and kinds as Pd2.exe's), replayed
	## from the start with the answers so far (as _sortie_advance)
	if r == 0x4E:                       # 615:1DAF: the group's window (no state)
		_sortie_brief()
		return
	if r == 0x47:                       # the start: the check, then "start?" (MES 0x1C)
		var log := []
		var res := Brief3.sortie_check(w, log, w.mem8(0x50663D))
		_adv_log(log)
		if res[0] == "start":
			_sortie_box(mes(0x1C), 0, func(yes: bool):
				Brief3.sortie_start(w, yes, 0)
				if yes:
					_adv_to_tactics(0)
				else:
					_sortie_draw())
		elif res[0] == "refused":
			var code: int = res[1]
			if code >= 1 and code <= 4:
				var args := [GameData.call_sign(campaign, Flight.gb(w, res[2], 1))] if code == 2 or code == 4 else []
				note_box(mes(0x20 + code, args))
		return
	sortie_act = ["adv", r, int(at.y)]
	adv_now = SaveFiles.dos_now()
	sortie_answers = []
	sortie_text = ""
	_adv_advance()


var adv_tactics_ds := PackedByteArray()   # TACTICSn's data segment after its load (the battle's start)
var adv_chain := true                     # CONTROL's chain after the battle (probes: off, the scene kept)


func _adv_to_tactics(ret: int) -> void:
	## 1940:3FA after 615:8 gave 0 (the start) or 3 (a battle's save loaded): the hand-over
	## SAVEDATA.TMP written to user://adv (Brief3.handover), exit 0x80; TACTICSn's main reads
	## it over its own data segment (Brief3.tactics_load; the code is not checked, and the
	## port has no userdisk.id to check). The battle (14A0:B0 on) is not ported: the title.
	var ds := Brief3.ds_image(w)
	var before := SaveFiles.adv_disk()
	var disk := before.duplicate(true)
	Brief3.handover(ds, disk, ret, SaveFiles.dos_now())
	Brief3.ds_apply(w, ds)
	SaveFiles.adv_commit(before, disk)
	_adv_tactics_run(disk)


func _adv_tactics_run(disk: Dictionary) -> void:
	## TACTICSn's main on the disk's SAVEDATA.TMP: its load, the battle's start, the turn loop
	adv_tactics_ds = GameData.adv_tactics_ds(campaign)
	if not adv_tactics_ds.is_empty():
		Brief3.tactics_load(adv_tactics_ds, disk)
		if not adv_loop:
			adv_battle_end = _adv_battle_start()
			return                        # (probes: they go on from the start themselves)
		if _adv_battle_ready():
			_adv_battle_scene(true)           # the start and the turn loop, in the scene
			return
	show_line(ui("UI_ADV_NO_BATTLE"), true)
	after_lines(_to_title)


var adv_tactics_w: Pd2World = null       # TACTICSn's world after the battle's start
var adv_battle_end := -2                  # the start's end code (-1: on to the turn loop; -2: not run)
var adv_tactics_hooks = null                # the start's hooks, random and debug word (the turn loop goes on with them)
var adv_tactics_rng: Pd2Random
var adv_steps := []                     # the session's steps: [unit, its hex after, result] (probes)
var adv_tactics_debug := 0


func _adv_battle_start() -> int:
	## (the probes: the start alone, without the scene)
	return _adv_battle_begin() if _adv_battle_ready() else -2


func _adv_battle_ready() -> bool:
	## TACTICSn 1476:0 for a new battle, before its start: the debug word (its files read on
	## user://adv, _adv_debug_files), DS:0x48F3 = 0, the map load (the mission's S / M / H: TACTICS' tables pick
	## the import's chunks, RULES 6.4), the hooks and the screen's state.
	adv_tactics_w = GameData.adv_tactics_world(campaign, adv_tactics_ds)
	if adv_tactics_w == null:
		return false
	var tw := adv_tactics_w
	# (a battle's save goes on with its own settings: its load marked the hand-over)
	tw.fix_bugs = SaveFiles.adv_marked(Brief3.HANDOVER) if tw.ds[0x94] else Settings.fix_bugs
	tw.rules = SaveFiles.adv_rules_of(Brief3.HANDOVER) if tw.ds[0x94] else Settings.rules
	SaveFiles.fix_bugs = tw.fix_bugs
	SaveFiles.rules = tw.rules
	var m := adv_tactics_ds[0x143]
	var doc := GameData.mission(campaign, m - 1)
	tw.ds[0xF2] = 0
	Turn.map_load_pc98(tw, doc.S, doc.M, doc.H)
	tw.mode_663a = 1                              # DS:0x140 (the map load, 14A0:B0's main): in a battle,
	adv_tactics_ds[0x140] = 1                     # so its saves are a battle's and the guests are not freed
	# TACTICS3's random state is DS:0x4891, the block's +0x90: the save's, carried on
	var trng := Pd2Random.new(tw.ds[0x90] | tw.ds[0x91] << 8, true)
	var df := _adv_debug_files()
	var debug: int = df[0]
	tw.adv_easy = debug & 2 != 0                  # (the easy option: DS:0x9ABF bit 1)
	tw.adv_debug = debug
	var hk := AdvStartHooks.new()
	hk.w = tw
	hk.rng = trng
	tw.adv_part = int(campaign.trim_prefix("adv"))
	hk.m = m if m <= {"adv1": 7, "adv2": 7, "adv3": 3}[campaign] else 0
	if hk.m == 1 and tw.adv_part == 1:
		for n in 2:                               # (1-1's script loads mission 2's map and its own)
			var md := GameData.mission(campaign, n)
			tw.map_chunks[n + 1] = [md.M, md.H]
	if hk.m == 7 and tw.adv_part == 1:            # (1-7's: its second map, the files' chunk 8)
		var md := GameData.mission(campaign, 7)
		if (md.M as PackedByteArray).is_empty():
			push_warning("1-7's second map is not in the import: import Advanced POWER DoLLS 2 again")
		else:
			tw.map_chunks[8] = [md.M, md.H, md.S]
	hk.debug = debug
	hk.si = df[1]
	var flight := adv_tactics_ds[0x8FEE]          # a byte (1476:F2: cmp byte [0x8FEE], 1)
	var sel := adv_tactics_ds[0x8E7D] | adv_tactics_ds[0x8E7E] << 8
	# 7E4:4D8's screen state (Turn.input_state_pc98), as the image has it before the start (whose
	# refresh clears the panel, the radar open): the panel (DS:0x8E78 box, 0x8E79 face, 0x8E7B
	# state, 0x8E7F), the view (0x9ABA / 0x9ABC), the minimap flag (0x9ABE), the debug word; the
	# autosave as on a hard disk (DS:0x5E16: the port's user://adv is one)
	var ds := adv_tactics_ds
	var s16 := func(a: int) -> int: return Pd2World.s16(ds[a] | ds[a + 1] << 8)
	adv_tactics_st = {"flight": flight, "selected": sel - 0x10000 if sel & 0x8000 else sel, "autosave": 1,
			"panel": [ds[0x8E78], s16.call(0x8E79), s16.call(0x8E7B), ds[0x8E7F]],
			"view": [s16.call(0x9ABA), s16.call(0x9ABC)], "minimap": ds[0x9ABE], "debug": debug}
	hk.st = adv_tactics_st
	adv_tactics_hooks = hk
	adv_tactics_rng = trng
	adv_tactics_debug = debug
	return true


func _adv_battle_begin() -> int:
	## 1476:0 on: Turn.battle_start_pc98 (the script's start with its windows, the approach, the
	## first turn's passes and the landing) or a battle save's resume; in the scene on its
	## worker thread, as the windows and the landing's transport ask the player. The end code, -1 on
	## to the turn loop.
	var tw := adv_tactics_w
	var trng := adv_tactics_rng
	var hk = adv_tactics_hooks
	var debug := adv_tactics_debug
	var flight := int(adv_tactics_st["flight"])
	var sel := int(adv_tactics_st["selected"])
	var ec: int
	if tw.ds[0x94]:                               # a battle's save: the resume (KEMURI read)
		ec = Turn.resume_start_pc98(tw, hk)
	else:
		ec = Turn.battle_start_pc98(tw, trng, hk, debug, flight, sel)
	tw.ds[0x90] = trng.state & 0xFF
	tw.ds[0x91] = trng.state >> 8
	# battle_pc98: the flight window's 1 is cleared after the start
	adv_tactics_st["flight"] = 0 if flight == 1 else flight
	return ec


var adv_loop := true                      # the hand-over goes on into the turn loop (probes: false)
var adv_tactics_st := {}
var adv_loop_on := false                  # the PC-98 turn loop runs (the player's commands go to it)
var adv_thread: Thread
var adv_sem := Semaphore.new()
var adv_cmd := [0x13, 0, 0]
var adv_waiting := false                  # the player's turn waits for a command (7E4:4D8)
var adv_script := []                      # (probes: the commands given without waiting)
var adv_abort := false                    # the scene leaves with the loop running


func _exit_tree() -> void:
	## the scene closed while the player's turn waits: the loop ends (0xC0) and its thread joins
	if adv_thread != null:
		adv_abort = true
		auto_react = true                 # (a question open on the thread: its default, then no more)
		adv_sem.post()
		react_sem.post()
		adv_thread.wait_to_finish()
		adv_thread = null


func _adv_battle_scene(start := false) -> void:
	## TACTICSn's battle start (start: _adv_battle_begin; the probes ran it themselves) and turn
	## loop (1476:233; Turn.battle_turns_pc98) in the battle scene, drawn in
	## Plus Dash's frames (the decision of 2026-12-11): the mission's map, the units, the info
	## panel. The loop runs on a worker thread; the player's turn (ovseg 1 0x913) waits there
	## for the screen's commands (7E4:4D8, here the panel's regions, the map and the keys).
	w = adv_tactics_w
	w.play_safe = true
	mission_index = adv_tactics_ds[0x143] - 1
	names = {"crew": GameData.tables(campaign).crew_names, "machine": GameData.tables(campaign).machine_names}
	_sortie_close()                       # (BRIEFn's screens: the sortie, or the plan when a save
	if plan_view:                         # was loaded from it)
		plan_view.queue_free()
		plan_view = null
	if plan_panel:
		plan_panel.queue_free()
		plan_panel = null
	_scene_setup(false)
	GameAudio.adv_music(Action._shop_music(w, adv_tactics_ds[0x143], true))   # (14A0:57)
	_fade_now(100)
	panel_refresh()
	adv_tactics_hooks.battle = self
	adv_loop_on = true
	busy = true
	view_w = w.duplicate_world()
	var v0: Array = adv_tactics_st.get("view", [0, 0])   # (BRIEFn's DS:0x9ABA / 0x9ABC: the view TACTICS starts on)
	if int(v0[0]) > 0 or int(v0[1]) > 0:
		set_view_origin(maxi(int(v0[0]), 1), maxi(int(v0[1]), 1))
	adv_view_cell = map_view_cells().position
	adv_thread = Thread.new()
	adv_thread.start(_adv_loop_run.bind(start))


func _adv_loop_run(start := false) -> void:
	## worker thread: the start (its end code ends the battle at once), the loop to the battle's
	## end code
	if start:
		adv_battle_end = _adv_battle_begin()
		if adv_battle_end != -1:
			call_deferred("_adv_loop_done", Turn.battle_end_pc98(w, adv_battle_end, adv_tactics_hooks))
			return
		if adv_abort:
			call_deferred("_adv_loop_done", 0xC0)
			return
		adv_show()
	var code := Turn.battle_turns_pc98(w, adv_tactics_rng, adv_tactics_hooks, adv_tactics_debug, adv_tactics_st)
	call_deferred("_adv_loop_done", code)


func _adv_end_save() -> void:
	## TACTICSn's main after the battle (14A0:353): unless 0x81, F4E:36B writes the image
	## (TACTICSn's DS with the world's parts put in) back over the hand-over it was read from
	## (SAVEDATA.TMP on user://adv), for BRIEFn's after-battle
	Brief3.tactics_image_put(adv_tactics_w, adv_tactics_ds)
	var before := SaveFiles.adv_disk()
	var disk := before.duplicate(true)
	Brief3.tactics_save(adv_tactics_ds, disk, SaveFiles.dos_now())
	SaveFiles.adv_commit(before, disk)


func _adv_loop_done(code: int) -> void:
	## the battle's end code (TACTICSn's exit): the end save, then CONTROL's chain (_adv_control)
	if adv_thread != null:
		adv_thread.wait_to_finish()
		adv_thread = null
	adv_loop_on = false
	adv_waiting = false
	GameAudio.adv_fade()                 # (TACTICSn's end, 14A0:B6)
	view_w = null
	busy = false
	adv_battle_end = code
	if adv_tactics_w != null:
		adv_tactics_w.ds[0x90] = adv_tactics_rng.state & 0xFF
		adv_tactics_w.ds[0x91] = adv_tactics_rng.state >> 8
		if code != 0x81:
			_adv_end_save()
	if log_hook.is_valid():
		log_hook.call("adv battle end 0x%X" % code)
	if adv_chain:
		_adv_control(code)


func _adv_control(code: int) -> void:
	## CONTROL's loop after TACTICSn (CONTROL image 0x20FF-0x22CD, notes/advanced-plan.md):
	## 0x81 the shell (here the title); 0xC0, or a code without 0x80, BRIEFn again; another
	## code with 0x80 REPORTn with one argument, the byte code + 0xB0.
	if code == 0x81:
		_to_title()
	elif code == 0xC0 or code & 0x80 == 0:
		_adv_to_brief()
	else:
		_adv_report(code)


## REPORTn's screens as main runs them (Report3.MainHooks), kept in order for DebriefView:
## ["music", n], ["adv_picture", dir, index, RMES ids] (a picture, its click and the two
## lines main prints after it), ["adv_cards", Report3.cards' operations] (made when main
## calls result: the data segment as 356:1B1C reads it), ["adv_list", [kind, entries, the
## data segment then]] (the unlock lists), ["adv_box", [text address, %s addresses, red]]
## (the note and the return messages), ["adv_score", Report3.score's operations] (the crews'
## score screens), ["adv_ending", Report3.ending's operations]; the boxes are kept as lines.
class AdvReportHooks extends Report3.MainHooks:
	var ds: PackedByteArray
	var screens := []
	var texts := []                   # the notes and boxes, shown as lines
	var log := []

	func unlock(kind: String, idx: Array) -> void:
		log.append(["unlock", kind, idx])
		screens.append(["adv_list", [kind, idx, ds.duplicate()]])   # (the rows read the segment then)

	func note(text: PackedByteArray) -> void:
		log.append(["note", text])
		texts.append(["note", text])
		screens.append(["adv_box", [Report3.addr(0x825B), [], true]])

	func returned(kind: String, crew: int) -> void:
		## (the name's pointers as the data segment holds them then: crew +0's entries)
		log.append(["return", kind, crew])
		var n := ds[0x186 + 16 * crew]
		n = n - 256 if n >= 128 else n
		var p := func(a: int) -> int: return ds[a & 0xFFFF] | ds[(a + 1) & 0xFFFF] << 8
		screens.append(["adv_box", [Report3.addr(0x8274 if kind == "wounded" else 0x8299),
			[p.call(0x56A2 + 2 * n), p.call(0x56EE + 2 * n)], false]])

	func picture(name: String, mode: int) -> void:
		var dir := name.get_basename().to_lower()
		if dir == "kabe0":
			return                        # (the pass's background: drawn with its first list)
		if dir.begins_with("m_clr"):
			dir = "m_clr"
		screens.append(["adv_picture", [dir, maxi(mode, 0), []]])

	func music(n: int) -> void:
		screens.append(["music", n])

	func lines(a: int, b := -1) -> void:
		for i in range(screens.size() - 1, -1, -1):
			if screens[i][0] == "adv_picture":
				screens[i][1][2] = [a] if b < 0 else [a, b]
				break

	func grph() -> bool:
		## REPORT2's look at the PC-98 key status byte 0:0538 (8: GRPH held, not SHIFT / CAPS /
		## KANA / CTRL): Alt alone, as the report starts (the original looks after the result
		## screens' click; the port's main runs before its screens are shown)
		return Input.is_key_pressed(KEY_ALT) and not Input.is_key_pressed(KEY_SHIFT) \
				and not Input.is_key_pressed(KEY_CTRL)

	func result(crews: Array) -> void:
		screens.append(["adv_cards", Report3.cards(ds, crews.size(), crews)])

	func score() -> void:
		log.append(["score"])
		screens.append(["adv_score", Report3.score(ds, SaveFiles.fix_bugs)])

	func ending(k: int) -> void:
		log.append(["ending", k])
		screens.append(["adv_ending", Report3.ending(k)])

	func box(text: String) -> void:
		texts.append(["box", text])


func _adv_report(code: int) -> void:
	## REPORTn (Report3.main, the part's) on SAVEDATA.TMP in user://adv, as an HDD install
	## (clearinf.bin kept there too); its exit: 0x80 BRIEFn again, 0x81 (game over, the part's
	## end, One Shot) and exit(1) the shell, 0xE0 (REPORT2's mission 6 cleared) TACTICSn again.
	var part := int(campaign.trim_prefix("adv"))
	var ds := GameData.adv_report_ds(campaign)
	if ds.is_empty():
		show_line(ui("UI_ADV_NO_REPORT"), true)
		after_lines(_to_title)
		return
	var before := SaveFiles.adv_disk()
	var disk := before.duplicate(true)
	var hk := AdvReportHooks.new()
	hk.ds = ds
	hk.play_safe = true
	hk.fix_bugs = SaveFiles.fix_bugs
	var now := SaveFiles.dos_now()
	var r := Report3.main(ds, disk, (code + 0xB0) & 0xFF, hk, now, true, part)
	for nm in disk:                       # (files closed without setftime: DOS's clock)
		if disk[nm].time == null:
			disk[nm].time = (int(now[2]) / 2) | int(now[1]) << 5 | int(now[0]) << 11
			disk[nm].date = int(now[5]) | int(now[4]) << 5 | ((int(now[3]) - 1980) & 0x7F) << 9
	SaveFiles.adv_commit(before, disk)
	if log_hook.is_valid():
		log_hook.call("adv report 0x%X -> %d" % [code, r])
		for e in hk.screens:
			if str(e[0]) == "adv_ending":
				log_hook.call("the ending, %d steps" % e[1].size())
		for e in hk.safe_log:
			log_hook.call("play safe %s" % str(e))
	if not hk.screens.is_empty() and not auto_react and not _headless():
		var dv := DebriefView.new()
		dv.battle = self
		dv.screens = hk.screens
		var under := _screen_under()
		_win_root().add_child(dv)
		await dv.play()
		dv.queue_free()
		under.queue_free()
	for e in hk.texts:
		match str(e[0]):
			"box":                        # ("temp file data error.": the save's read failed)
				show_line(str(e[1]) if GameData.language == "ja" else ui("UI_ADV_REPORT_READ"), true)
			"note":                       # (DS:0x825B: a crew the pass could not release; drawn
				if hk.screens.is_empty() or auto_react or _headless():   # in the debrief as its box)
					show_line(GameData.sjis_text(campaign, e[1]) if GameData.language == "ja"
							else ui("UI_ADV_REPORT_NOTE"), true)
	if r == -2:
		show_line(Report3.fault, true)
	after_lines(_adv_to_brief if r == 0x80 else (_adv_to_battle if r == 0xE0 else _to_title))


func _adv_to_battle() -> void:
	## CONTROL's 0xE0 from REPORTn: TACTICSn again, no briefing; its main reads SAVEDATA.TMP
	## (Brief3.tactics_load) as after BRIEFn's hand-over: a new scene that starts there.
	_adv_to_brief(true)


func _adv_to_brief(tactics := false) -> void:
	## CONTROL runs BRIEFn again: its main reads SAVEDATA.TMP, loads the mission and runs
	## the entry (GameData.adv_brief3_world_from_disk), then the plan screen: a new scene
	## as the title starts one. tactics, or 2-7 (BRIEF2 exits 0x80 at once): the battle.
	var part := int(campaign.trim_prefix("adv"))
	var got := GameData.adv_brief3_world_from_disk(part, SaveFiles.adv_disk())
	if got[0] == null:
		show_line(ui("UI_TITLE_FAULT") % ("adv_brief3_world_from_disk " + str(got[1])), true)
		after_lines(_to_title)
		return
	var bw: Pd2World = got[0]
	var scene := (load("res://ui/battle.tscn") as PackedScene).instantiate()
	scene.campaign = campaign
	scene.mission_index = bw.mem8(0x50663D) - 1          # BRIEFn's DS:0x121
	scene.title_carry = {"adv_world": bw, "adv_tactics": tactics or got[1] == "tactics"}
	scene.auto_react = auto_react                        # (probes: their settings go on)
	scene.adv_loop = adv_loop
	scene.log_hook = log_hook
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	queue_free()


var adv_mouse := Vector2.ZERO


func adv_input(mode := 0) -> Array:
	## 7E4:4D8 (worker thread) in mode 0 for the player's turn (the next command [code, x,
	## y]), 1 for the session's move (a marked hex's [unit, x, y], -2)
	if adv_abort:
		return [0x15, 0, 0] if mode == 0 else [-2, 0, 0]   # (the scene closes: the system menu's 0xC0 ends the loop)
	_adv_view_sync()
	if mode == 0 and not adv_script.is_empty() and str(adv_script[0][0]) != "win":
		return adv_script.pop_front()
	if mode != 0 and not scripted.is_empty() and str(scripted[0]) == "live":
		scripted.pop_front()                     # (the tests: the scene's own clicks this time)
	elif mode != 0 and not scripted.is_empty():
		var v: Variant = scripted.pop_front()    # (the tests: a hex, or -2)
		return [w.O[v.x + MAP * v.y] - 1, v.x, v.y] if v is Vector2i else [-2, 0, 0]
	elif auto_react and adv_script.is_empty():
		return [0x13, 0, 0] if mode == 0 else [-2, 0, 0]
	var st := Turn.input_state_pc98(adv_tactics_st)
	st["debug"] = adv_tactics_debug
	var r: Variant = Turn.input_pc98(adv_tactics_w, adv_input_hooks(), st, mode)
	adv_tactics_debug = int(st["debug"])
	if adv_abort:
		return [0x15, 0, 0] if mode == 0 else [-2, 0, 0]
	if r == null:                         # (the model's stop: said, then the turn's end)
		call_deferred("say", adv_tactics_w.fault)
		adv_tactics_w.fault = ""
		return [0x13, 0, 0] if mode == 0 else [-2, 0, 0]
	return r


var _adv_input_hooks: AdvInputHooks = null


func adv_input_hooks() -> AdvInputHooks:
	if _adv_input_hooks == null:
		_adv_input_hooks = AdvInputHooks.new()
		_adv_input_hooks.battle = self
	return _adv_input_hooks


func adv_window(n := 0x1F) -> Array:
	## 5AC:A61 for 7E4:4D8 (worker thread): the next click on its first n regions (7E4:35:
	## 0x1F in mode 0, 0xD else; a click elsewhere is no region) as [code, x, y]
	if adv_abort:
		return [0x15, 0, 0]
	if n == 0x1F and not adv_script.is_empty() and str(adv_script[0][0]) == "win":
		var e: Array = adv_script.pop_front()      # (the probes: ["win", code, x, y], mode 0's)
		_adv_view_sync()
		return [e[1], e[2], e[3]]
	while true:
		call_deferred("_adv_wait")
		adv_sem.wait()
		if adv_abort:
			return [0x15, 0, 0]
		if int(adv_cmd[0]) < n:
			break
	_adv_view_sync()
	return adv_cmd


func _adv_view_sync() -> void:
	## DS:0x9ABA / 0x9ABC as the scene's view: its origin cell (Plus Dash's map window
	## scrolls on its own, where PC-98's goes through CAE:678; the start leaves BRIEFn's)
	adv_tactics_st["view"] = [maxi(adv_view_cell.x, 1), maxi(adv_view_cell.y, 1)]


class AdvInputHooks extends Turn.InputHooks:
	## 7E4:4D8's screen in the battle scene (worker thread). The window's codes come from the
	## scene's clicks (_adv_send): a map click is region 9 at a pixel inside the PC-98 view's
	## edges, with the scene's hex for 7E4:1AB2 (the scene scrolls on its own: the edge
	## regions 1-8 and the edge columns are not sent; A3); the panel's picture region 10, its
	## lower box 0x1D, its right box 0x1E (Plus Dash's 4 / 22 / 23 sit where PC-98's do, 0x1B0
	## to the left); a right click -2, over the picture or not; the hidden spots 11 / 12 / 22
	## / 24 / 26 / 27 at Plus Dash's 5 / 6 / 0x11 / 0x13 / 0x14 / 2. The minimap (region 0)
	## is not on Plus Dash's screen.
	var battle

	func window(n: int) -> Array:
		return battle.adv_window(n)

	func mouse() -> Array:
		return [0x1C0, 0x40] if battle.adv_rclick_pic else [0x100, 0x100]

	func hex(_px: int, _py: int) -> Array:
		return [battle.adv_hex.x, battle.adv_hex.y]

	func hover(_x: int, _y: int, _u: int) -> void:
		pass

	func help() -> void:
		## 5AC:5F5 on the version line (part 3 DS:0x8878: "POWER DoLLS 2' Turbo TACTICS for
		## Canpaign1 Version 1.0 96/03/27 00:44:00"), a note as the session's
		battle.call_deferred("note_box", GameData.adv_area_text(battle.campaign, "version"))

	func weapons(u: int) -> void:
		battle.call_deferred("info_windows", u)

	func view(x: int, y: int) -> void:
		if battle.adv_trace is Array:
			battle.adv_trace.append(["view", x, y])
		battle.call_deferred("_adv_view", x, y)

	func radar_close() -> void:
		battle.call_deferred("radar_hide")

	func panel_text(u: int, _box: int) -> void:
		if battle.adv_trace is Array:
			battle.adv_trace.append(["panel", u])
		battle.call_deferred("_select", u)

	func panel_clear() -> void:
		battle.call_deferred("_adv_panel_clear")


func _adv_wait() -> void:
	view_w = null
	busy = false
	adv_waiting = true
	if overlay:
		overlay.queue_redraw()
	panel_refresh()


var adv_marks: Array = []                # (the move map's marked hexes while 7E4:4D8 mode 1 waits)


func _adv_marks(hexes: Array) -> void:
	adv_marks = hexes
	_adv_redraw()


var adv_view_cell := Vector2i(1, 1)     # (the scene's view origin, kept on the main thread)
var adv_trace = null                     # (the probes: 7E4:4D8's views and panels, when an Array)
var adv_hex := Vector2i.ZERO             # (the map click's hex, for 7E4:1AB2)
var adv_rclick_pic := false              # (the right click was on the panel's picture)


func _adv_panel_clear() -> void:
	## ovseg 10 0x64A(-1, -1): the panel cleared
	selected = -1
	_adv_redraw()


func _adv_send(code: int, x := 0, y := 0) -> void:
	## a click for the waiting player's turn (main thread), as 5AC:A61's [code, x, y]; a map
	## hex (code 9) as a pixel inside the view's edge columns and rows (0x78, 0x5C) with the
	## hex kept for 7E4:1AB2
	if not adv_waiting:
		return
	adv_waiting = false
	busy = true
	view_w = w.duplicate_world()
	adv_view_cell = map_view_cells().position
	if code == 9:
		adv_hex = Vector2i(x, y)
		x = 0x78
		y = 0x5C
	adv_cmd = [code, x, y]
	adv_mouse = _mouse_main()             # (11E3:1AF's cursor for the handler)
	adv_sem.post()


## The info panel's regions as the PC-98 screen's commands, matched by what they do (the
## messages they show): 部隊 the unit list (0xD), 撤退 0x10 (WMES 0x1DE), 作戦中止 0x11
## (0x1DF), 終了 0x13 (0x1E0), 指令書 the briefing 0x14 (0x1A2), システム the system menu 0x15,
## 武装 0xE (ovseg 6 0x1544's three lists), マップ 0xF (ovseg 18 0x186)
const ADV_PANEL_CODES := {8: 0xD, 9: 0xE, 10: 0xF, 11: 0x10, 12: 0x11, 14: 0x13, 15: 0x14, 16: 0x15,
	4: 10, 22: 0x1D, 23: 0x1E, 5: 11, 6: 12, 0x11: 22, 0x13: 24, 0x14: 26, 2: 27}


func _adv_panel(k: int) -> void:
	## (the picture, the boxes and the hidden spots: 7E4:4D8's regions 10, 0x1D, 0x1E, 11, 12,
	## 22, 24, 26, 27 at Plus Dash's 4, 22, 23, 5, 6, 0x11, 0x13, 0x14, 2)
	if ADV_PANEL_CODES.has(k):
		_adv_send(ADV_PANEL_CODES[k], 0x1C0 if k == 4 else 0, 0x40 if k == 4 else 0)
	else:
		say(ui("UI_ADV_NOT_READ"))


class AdvSessionHooks extends Turn.SessionHooks:
	## ovseg 1 0x38B's calls in the battle scene (worker thread): the menu in Plus Dash's
	## command-menu window, the boxes, the notes, the mission's menu and command hooks
	## (AdvScripts); the move map (ovseg 0 0x751) with its marks and the hex picked on them; the
	## steps (ovseg 0 0x21FC / 0x1DDD) with their dialogs; the melee and the handlers not read
	## yet say so.
	var battle
	var w: Pd2World
	var mmap: Move.MoveMap = null
	var dests: Array = []
	var mover := -1                         # the map's unit (the struct's +0x14)

	func _not_read() -> void:
		battle.call_deferred("say", battle.ui("UI_ADV_NOT_READ"))

	var end_hex = null                      # (the session's last hex redraw: CAE:48B)

	func panel(u: int) -> void:
		## ovseg 10 0x64A(u, 0); its unset local: the start's leftover is never 0, the end's
		## CAE:48B's (Turn.session_panel_slot_pc98; outside the view not set: taken as not 0)
		var slot: Variant = Turn.PANEL_SLOT_SET
		if end_hex != null:
			slot = Turn.session_panel_slot_pc98(w, battle.adv_tactics_st, end_hex.x, end_hex.y)
			if slot == null:
				slot = Turn.PANEL_SLOT_SET
			end_hex = null
		Turn.panel_pc98(w, Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks(), u, slot)
		if w.fault != "":
			battle.call_deferred("say", w.fault)
			w.fault = ""

	func mouse() -> int:
		return int(battle.adv_mouse.x)

	func menu_at(x: int, y: int) -> void:
		battle.adv_menu_at = Vector2i(x, y)

	func menu(u: int, n: int, digits: Dictionary) -> int:
		return battle.adv_session_menu(u, n, digits)

	func confirm(mes: int, default: int) -> int:
		return 1 if battle.ask_box(battle.msg(mes), default == 1) else 0

	func note(mes: int) -> void:
		battle.call_deferred("note_box", battle.msg(mes))

	func ask(mes: int, args: Array) -> int:
		return 0 if battle.ask_box(battle.msg(mes, args), true, 1) else 1

	func move_range(u: int, c: int) -> int:
		mover = u
		var r := Turn.player_move_map_pc98(w, u, c, self)
		mmap = r[1]
		dests = []
		if mmap != null:
			for p in Action.move_destinations(w, u, mmap, true):
				if w.F[p.x + Pd2World.MAP * p.y] & 2:
					dests.append(p)
		return r[0]

	func draw(_u: int) -> void:
		battle.adv_show()

	func input() -> Array:
		## 7E4:4D8 mode 1 (Turn.input_pc98): its first 0xD regions (the minimap, the scrolls,
		## the map, the picture, two debug spots); a click on a hex marked by the move map (F
		## bit 1) gives its unit (-1 none) and the hex, -2 a right click off the picture
		battle.call_deferred("_adv_marks", dests)
		var r: Array = battle.adv_input(1)
		battle.call_deferred("_adv_marks", [])
		return r

	func cost(x: int, y: int) -> int:
		return mmap.cell(x, y) & 0xFF if mmap != null else 0

	func clear_marks() -> void:
		MissionScripts.clear_target_marks(w)
		battle.adv_show()

	func range_free() -> void:
		Turn.player_move_free_pc98(w)
		mmap = null
		dests = []
		battle.adv_show()

	func walk(x: int, y: int, c: int) -> void:
		_step(true, x, y, c)                # ovseg 0 0x21FC: the step

	func path(x: int, y: int, c: int) -> void:
		_step(false, x, y, c)               # ovseg 0 0x1DDD: the path

	func _step(adjacent: bool, x: int, y: int, c: int) -> void:
		## the steps (Action.ai_walk / ai_path on the PC-98 world) for the map's unit, with
		## their dialogs (AdvStepHooks); the result is not looked at (the session goes on)
		if mmap == null or mover < 0:
			return
		var sh := AdvStepHooks.new()
		sh.battle = battle
		sh.w = w
		var rng: Pd2Random = battle.adv_tactics_rng
		var res: int
		if adjacent:
			res = Action.ai_walk(w, rng, mover, x, y, c, mmap, sh, w.adv_easy)
		else:
			res = Action.ai_path(w, rng, mover, x, y, c, mmap, sh, w.adv_easy)
		battle.adv_steps.append([mover, w.pos(mover), res])     # (for the probes)
		battle.adv_show()

	func melee(u: int, k: int) -> int:
		## ovseg 8 0x77A: MES 0x1A7's buttons (7E4:2672, default no) for a weapon pocket
		var ask := func(_a: int, _p: int) -> int:
			return 0 if battle.ask_box(battle.msg(0x1A7), false) else 1
		return battle.adv_melee(u, k, ask)

	func view(x: int, y: int) -> void:
		Turn.view_pc98(w, Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks(), x, y)

	func hex(x: int, y: int) -> void:
		end_hex = Vector2i(x, y)
		battle.adv_show()

	func redraw() -> void:
		battle.adv_show()

	func destroy(k: int) -> void:
		Action.destroy_pc98(w, k)

	func fire(u: int, kind: int) -> void:
		battle.adv_fire(u, [0, 1, 6][kind] if kind >= 0 and kind < 3 else 0)    # ovseg 7 0x7AF / 0x7C0 / 0x7D1

	func support(u: int) -> void:
		## ovseg 22 0x12D5 (Strike.support_request_pc98): the lists, the marks, the click
		## and the boxes on this thread; the orders are said in the log
		var sh := AdvSupportHooks.new()
		sh.battle = battle
		sh.w = w
		sh.cmd = battle.adv_cmd_hooks()
		var res: Variant = Strike.support_request_pc98(w, u, sh)
		if res is Array:
			for o in res:
				battle.call_deferred("say", "%s calls support: %s, slot %d at (%d, %d)." % [
						battle.unit_name(u), battle.unit_name(o[0]), o[1] + 1, o[2], o[3]])

	func status(u: int) -> void:
		Action.status_window_pc98(w, u, 1, battle.adv_status_hooks())

	func search(u: int) -> void:
		Action.search_command_pc98(w, u, battle.adv_cmd_hooks())

	func conceal(u: int) -> void:
		Action.conceal_command_pc98(w, u, 0, battle.adv_cmd_hooks())

	func carry(u: int) -> void:
		Action.carry_command_pc98(w, u, battle.adv_cmd_hooks())

	func release(u: int) -> void:
		Action.release_command_pc98(w, u, battle.adv_cmd_hooks())

	func debug_cmd(u: int) -> void:
		## ovseg 7 0x249D, the secret shop (Action.shop_pc98): the debug word it returns kept
		var hk := AdvShopHooks.new()
		hk.battle = battle
		var d := Action.shop_pc98(w, u, battle.adv_tactics_debug, battle.adv_tactics_rng,
				battle.adv_tactics_ds[0x143], hk)
		battle.adv_tactics_debug = d
		battle.adv_tactics_hooks.debug = d
		battle.adv_show()

	func mission_menu(u: int) -> int:
		var m: int = battle.adv_tactics_hooks.m
		if m == 0:
			return 0
		var r: Variant = AdvScripts.run(w, battle.adv_tactics_rng, m, "menu", battle.adv_tactics_hooks.mission_hooks(), u)
		battle.adv_mission_label = battle.adv_mission_entry(m, r)
		return 1 if (r is Array or int(r)) else 0

	func mission_command(u: int) -> int:
		var m: int = battle.adv_tactics_hooks.m
		if m == 0:
			return 0
		return int(AdvScripts.run(w, battle.adv_tactics_rng, m, "command", battle.adv_tactics_hooks.mission_hooks(), u))


class AdvAiHooks extends AiTurnHooks:
	## The computer's turn in the battle scene: its charges fight the melee (ovseg 8 0x77A
	## from ovseg 11 0x35BE), an enemy attacker using its weapon pocket unasked.
	var battle = null

	func melee(u: int, o: int) -> int:
		if battle == null:
			return Melee.melee(w, rng, u, o, w.ds8(0x50ADF1), easy)
		return battle.adv_melee(u, o, Callable())

	func react(u: int) -> int:
		## a computer unit's step (flag 0), shot or search (1): the player's reactions
		if battle == null:
			return 0
		return battle.adv_react(u, react_flag, self, easy)


class AdvStrikeHooks extends Strike.Hooks:
	## the strikes' and reinforcements' reaction fire (ovseg 19 / 20 / 22: 0x163D(list, u, 10));
	## easy: a leaving reinforcement's (ovseg 20 sets DS:0x9ABF bit 1 around it)
	var battle
	var ai: AiHooks

	func react(u: int, cands: Array, easy := false) -> int:
		return battle.adv_react(u, 10, ai, easy or battle.adv_tactics_w.adv_easy, cands)


func adv_melee(a: int, b: int, ask: Callable) -> int:
	## TACTICS3's melee (ovseg 8 0x77A) on the session's or the computer's turn (the worker
	## thread): Melee.melee on the PC-98 world with the alert (DS:0x48F2) and easy option, its
	## window (ovseg 8 0x0 / 0x24) drawn by melee_ui
	var tw := adv_tactics_w
	var res := Melee.melee(tw, adv_tactics_rng, a, b, tw.ds8(0x50ADF1), tw.adv_easy, ask, melee_ui.bind(a, b))
	adv_show()
	return res


# --- the melee window (TACTICS3 ovseg 8 0x0 / 0x24, Plus Dash 0x424AC0 / 0x424B50;
# Melee.window / redraw, rules.melee_window / melee_redraw) ------------------------------
var melee_win: GameWindow = null
var melee_skip := false


func melee_ui(ev: Array, a: int, b: int) -> void:
	## Melee.melee's ui (bound to its a, b): the events drawn on the main thread, in order;
	## "wait" waits on the worker thread (TACTICS3 5AC:8E5(0x1E, 1): 30 vertical syncs at
	## 56.4 Hz; Plus Dash ui_wait 500 ms; a click ends it), not on the main thread.
	## "undefined" (TACTICS3's never-set "before", the 100 path): play-safe P19 draws the
	## strike from the condition before it; else nothing is erased (the bar is undefined).
	if auto_react:
		return
	var worker := OS.get_thread_caller_id() != OS.get_main_thread_id()
	match str(ev[0]):
		"wait":
			if worker:
				melee_skip = false
				var ms := 532 if campaign.begins_with("adv") else 500
				var t0 := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t0 < ms and not melee_skip:
					OS.delay_msec(10)
			return
		"undefined":
			var mw: Pd2World = adv_tactics_w if campaign.begins_with("adv") and adv_tactics_w != null else w
			if mw.safe_hit("P19", "melee window: the strike's \"before\" is a local never set (TACTICS3 ovseg 8 0x4D6): the condition before it"):
				for e in Melee.redraw(mw, int(ev[1]), int(ev[2]), a, b):
					melee_ui(e, a, b)
			else:
				melee_ui(["wait"], a, b)
			return
	if worker:
		call_deferred("_melee_event", ev)
	else:
		_melee_event(ev)


func _melee_event(ev: Array) -> void:
	match str(ev[0]):
		"open":
			if melee_win != null and is_instance_valid(melee_win):
				melee_win.queue_free()
			# 5AC:954(1, 0x18, 0x14, 30, 11, 0x10, 1); Plus Dash centres it in the main window
			var adv := campaign.begins_with("adv")
			var x := 0x18 if adv else maxi((MAIN_W - 0x100) >> 1, 0)
			var y := 0x14 if adv else maxi((MAIN_H - 0xC0) >> 1, 0)
			melee_win = GameWindow.text_window(x, y, 30, 11, 1)
			melee_win.waits = false
			melee_win.gui_input.connect(func(e: InputEvent):
				if e is InputEventMouseButton and e.pressed:
					melee_skip = true)
			_win_root().add_child(melee_win)
		"text":
			if melee_win != null and is_instance_valid(melee_win):
				var args := []
				for v in ev.slice(2):
					args.append(_melee_arg(v))
				melee_win.print_text(GameData.format_text(_melee_text(int(ev[1])), args))
		"rect":
			if melee_win != null and is_instance_valid(melee_win):
				melee_win._rect(int(ev[1]), int(ev[2]), int(ev[3]), int(ev[4]), 0, int(ev[5]), 2)
				melee_win.queue_redraw()
		"close":
			if melee_win != null and is_instance_valid(melee_win):
				melee_win.queue_free()
			melee_win = null


func _melee_text(addr: int) -> String:
	## a window text by its address (TACTICS3's DS on Advanced: the Pd2.exe address holding
	## the same bytes, Melee.TEXTS), translated (exe.csv) or as the game has it
	var va := addr
	for k in Melee.TEXTS:
		if int(Melee.TEXTS[k][0]) == addr and campaign.begins_with("adv"):
			va = int(Melee.TEXTS[k][1])
	return GameData.exe_raw(campaign, va)


func _melee_arg(v: Variant) -> Variant:
	## the window's arguments: a text's address, ["given" / "family", n] (the name ids'
	## given / family names), ["machine", m]
	if v is Array:
		var i := int(v[1])
		var tb: Dictionary = GameData.tables(campaign)
		if str(v[0]) == "machine":
			var mn: Array = tb.get("machine_names", [])
			return str(mn[i]) if i >= 0 and i < mn.size() else ""
		var cn: Array = tb.get("crew_names", [])
		if i >= 0 and i < cn.size():
			return str(cn[i][0 if str(v[0]) == "given" else 1])
		if campaign.begins_with("adv"):         # (DS:0x5756's table running on)
			return _adv_row_arg(["given", i + (38 if str(v[0]) == "family" else 0)])
		return ""
	if v is String:
		return v
	var n := int(v)
	for k in Melee.TEXTS:
		if int(Melee.TEXTS[k][0 if campaign.begins_with("adv") else 1]) == n:
			return _melee_text(n)
	return n


class AdvStepHooks extends AiHooks:
	## The PC-98 steps' calls in the battle scene (the session's worker thread): the boxes
	## (5AC:492, default no) and notes (5AC:5F5), MES 0x1C7's window at a spotted unit
	## (7E4:2589), the redraws, the computer's reaction fire (0xF77 / 0x163D / 0x1538) and the
	## weapon picker (ovseg 6 0x0) for the mine, with its magazine items.
	var battle
	var w: Pd2World

	func react(u: int) -> int:
		return battle.adv_react(u, 0, self, w.adv_easy)

	func destroy(k: int) -> void:
		Action.destroy_pc98(w, k)

	func mine_blast(_x: int, _y: int) -> void:
		battle.adv_show()

	func shown(_u: int) -> void:
		battle.adv_show()

	func mine_found(_u: int) -> void:
		battle.call_deferred("note_box", battle.msg(0x1A6))

	func mine_clear(_u: int, msg := 0x1A3) -> bool:
		return battle.ask_box(battle.msg(msg), false)

	func mine_shoot_ask(_u: int) -> int:
		return 1 if battle.ask_box(battle.msg(0x1A4), false) else 0

	func pick(u: int) -> int:
		return battle.ask_weapon(u, 3, 0)   # (ovseg 6 0x0(u, 3, 0): the mine's picker)

	func item_check(u: int, i: int) -> Array:
		return battle.adv_item_check(u, i)

	func short_ap(ap: int) -> void:
		battle.call_deferred("note_box", battle.msg(0x1AE, [ap]))

	func item_use(u: int, i: int, kind: int) -> int:
		return battle.adv_item_use(u, i, kind)

	func note(mes: int) -> void:
		battle.call_deferred("note_box", battle.msg(mes))

	func spotted(k: int) -> void:
		var p := w.pos(k)
		battle.call_deferred("scroll_to_hex", p.x, p.y)
		battle.call_deferred("note_box", battle.msg(0x1C7))


class AdvCmdHooks extends Action.AllHooks:
	## ovseg 7 0x807 / 0x8B0 / 0x98F / 0xBC0's windows in the battle scene (the session's
	## worker thread): the notes (5AC:5F5; 0x7E2: MES 0x1AE), the prompt 7E4:2672 (its first
	## choice 0, the second looks at the map and asks again, a right click -2, as Plus Dash's
	## 0x47EBE0), the box 5AC:492 (default yes), the click on the marked hexes (7E4:4D8 mode 2),
	## the look at the map (mode 5: any hex, a right click ends), MES 0x1C7 at a spotted unit,
	## the redraws.
	var battle
	var w: Pd2World

	func menu() -> int:
		## ovseg 7 0x2235's window at the mouse (5AC:A61 on DS:0x8BCE's two rows, search and
		## conceal): the row, a right click -2
		var a: Variant = battle.ask_choice("", [[battle.ui("UI_SEARCH"), 0], [battle.ui("UI_CONCEAL"), 1]], -2)
		return int(a) if a is int else -2

	func note(mes: int) -> void:
		battle.call_deferred("note_box", battle.msg(mes))

	func short_ap(ap: int) -> void:
		battle.call_deferred("note_box", battle.msg(0x1AE, [ap]))

	func confirm(mes: int, args: Array) -> int:
		var parts := GameData.prompt_parts(battle.msg(mes, args))
		var labels: Array = parts[1] if parts[1].size() >= 2 else [battle.ui("UI_YES"), battle.ui("UI_NO")]
		var a: Variant = battle.ask_choice(parts[0], [[labels[0], 0], [labels[1], 1], [battle.ui("UI_CANCEL"), -2]], 0, "prompt")
		return int(a) if a is int else -2

	func ask(mes: int) -> int:
		return 1 if battle.ask_box(battle.msg(mes), true) else 0

	func click() -> Variant:
		var hexes := []
		for y in Pd2World.MAP:
			for x in Pd2World.MAP:
				if w.F[x + Pd2World.MAP * y] & 2:
					hexes.append(Vector2i(x, y))
		var v: Variant = battle.ask_map_click(hexes)
		return v if v is Vector2i else null

	func look() -> void:
		battle.ask_map_click([])

	func scroll(x: int, y: int) -> void:
		battle.call_deferred("scroll_to_hex", x, y)

	func view() -> void:
		battle.adv_show()

	func map_done() -> void:
		battle.adv_show()

	func spotted(k: int) -> void:
		var p := w.pos(k)
		battle.call_deferred("scroll_to_hex", p.x, p.y)
		battle.call_deferred("note_box", battle.msg(0x1C7))


class AdvShopHooks extends Action.ShopHooks:
	## ovseg 7 0x249D's window in the battle scene (the session's worker thread): a text
	## ending in "@" waits for a key (a box with OK), the others head the next list; the
	## lists at the cursor (5AC:A61) with the original rows: AP15 / AP20 / AP 0 / face / AP15 /
	## AP20 / AP35 / "" (DS:0x8BFE), the tunes (DS:0x8BD2), the mounts (DS:0x8C0E), the skills
	## (DS:0x8C16), the rounds (%14s), launchers and rounds (%14s %14s), machines (%16s); the
	## box 5AC:492; MES 0x1AE.
	var battle
	var head := ""

	func music_stop() -> void:
		GameAudio.adv_fade.call_deferred()

	func music(n: int) -> void:
		GameAudio.adv_music.call_deferred(n)

	func _raw_wait(mes: int) -> bool:
		return GameData.battle_raw(battle.campaign, mes).ends_with("@")

	func _name(key: String, i: int) -> String:
		var t: Variant = GameData.tables(battle.campaign).get(key, {})
		if t is Array:
			return str(t[i]) if i >= 0 and i < t.size() else ""
		return str(t.get(str(i), ""))

	func say(mes: int, args: Array = []) -> void:
		var a := args
		if mes == 0x219 and args.size() == 1:
			var cn: Array = GameData.tables(battle.campaign).crew_names
			var k: int = args[0]
			a = [str(cn[k][0]) if k >= 0 and k < cn.size() and cn[k] is Array else ""]
		var t: String = battle.msg(mes, a)
		if _raw_wait(mes):
			battle.ask_choice(t, [[battle.ui("UI_OK"), 0]], 0)
		else:
			head = t

	func clear() -> void:
		head = ""

	func close() -> void:
		head = ""

	func menu(kind: String, values: Array) -> int:
		var opts := []
		for i in values.size():
			var v: Variant = values[i]
			var label := ""
			match kind:
				"shop":
					label = ["AP15", "AP20", "AP 0", battle.ui("UI_SHOP_FACE"), "AP15", "AP20", "AP35", ""][int(v)]
				"music":
					label = battle.ui("UI_SHOP_MUSIC_%d" % int(v))
				"mounts":
					label = battle.ui("UI_MOUNT_%d" % int(v))
				"skills":
					label = battle.ui(["UI_SEARCH", "UI_CONCEAL", "UI_SKILL_ENGINEER", "UI_SKILL_COMMS"][int(v)])
				"items":
					label = "%14s" % _name("ammo_names", int(v))
				"weapons":
					label = "%14s %14s" % [_name("launcher_names", int(v[0])), _name("ammo_names", int(v[1]))]
				"machines":
					label = "%16s" % _name("machine_names", int(v))
			opts.append([label, i])
		var a: Variant = battle.ask_choice(head, opts, -2)
		return int(a) if a is int else -2

	func short_ap(ap: int) -> void:
		battle.ask_choice(battle.msg(0x1AE, [ap]), [[battle.ui("UI_OK"), 0]], 0)

	func ask(mes: int) -> int:
		return 1 if battle.ask_box(battle.msg(mes), false) else 0


const ADV_SHOP_FILE := "\u304A\u5E97"                                          # DS:0x8829
const ADV_KANA_FILE := "\uFF7C\uFF99\uFF8A\uFF9E\uFF70\uFF85\uFF72\uFF82"     # DS:0x61FE


func _adv_debug_files() -> Array:
	## 1476:0's three fopen on user://adv (RULES §6.4): tac_sys.bin's first word & 0xE111 (a
	## file shorter than 2 bytes leaves fread's local as it was: the engine takes its missing
	## bytes as 0, RULES 5.23), | 8 with DS:0x61FE's half-width kana name, | 0x800 with
	## DS:0x8829's (the shop, SJIS 82 A8 93 58; the names as Unicode escapes). Each
	## file is closed again, so the third fopen's FILE pointer, left in SI for the AI turn, is
	## the first free stream: DS:0x9700 (Turbo C's table DS:0x96B0, 16 B, the five standard
	## streams before it); 0 without the file. Returns [debug word, SI].
	var disk := SaveFiles.adv_disk()
	var ts := -1
	if disk.has(Brief3.TAC_SYS):
		var b: PackedByteArray = disk[Brief3.TAC_SYS].data
		ts = (b[0] if b.size() > 0 else 0) | ((b[1] if b.size() > 1 else 0) << 8)
	var mark := disk.has(ADV_SHOP_FILE)
	# (the Options' "Strike event" stands for the kana file)
	return [Turn.tactics_debug(ts, disk.has(ADV_KANA_FILE) or Settings.strike_event, mark), 0x9700 if mark else 0]


func adv_cmd_hooks() -> AdvCmdHooks:
	var hk := AdvCmdHooks.new()
	hk.battle = self
	hk.w = adv_tactics_w
	return hk


class AdvStatusHooks extends Action.StatusHooks:
	## ovseg 7 0x1FF7's windows in the battle scene (the session's worker thread): the status
	## window (ovseg 6 0x924, as Plus Dash's), the select windows (5AC:A61: the slot / pocket
	## menus, the pocket picker), the boxes with their names and AP, the fuse list (ovseg 7
	## 0x1BC1, as Plus Dash's 0x429200), the mission's bomb rule (DS:0xDA: AdvScripts "place");
	## the item command (ovseg 9 0x91B: Item.command_pc98 through AdvItemHooks). The rest as
	## AdvCmdHooks.
	var battle
	var w: Pd2World
	var cmd: AdvCmdHooks
	var u := -1
	var slot := 0

	func window(uu: int, _arg: int) -> int:
		u = uu
		var rs: Array = MachineStatus.rows(battle, uu)
		if rs.is_empty():
			return -2
		var v: int = battle.ask_status(uu, rs)
		if v >= 0:
			slot = v
		return v

	func menu(rows: Array) -> int:
		if not rows.is_empty() and rows[0] is Array:
			var t: String = battle.uif("UI_SLOT", [slot + 1]) if slot < 4 else battle.uif("UI_POCKET", [slot - 9])
			var i: int = battle._menu_pick(t, rows)
			return -2 if i < 0 else i
		var p: int = battle.magazine_table(u, slot)
		var i2 := rows.find(p)
		return -2 if i2 < 0 else i2

	func note_args(mes: int, args: Array) -> void:
		battle.call_deferred("note_box", battle.msg(mes, args))

	func ask_args(mes: int, args: Array) -> int:
		if args.size() == 2 and args[0] is String:
			var t: Dictionary = GameData.tables(battle.campaign).get("launcher_names" if args[0] == "launcher" else "ammo_names", {})
			return 1 if battle.ask_box(battle.msg(mes, [str(t.get(str(args[1]), ""))]), false) else 0
		return 1 if battle.ask_box(battle.msg(mes, args), mes == 0x1E8) else 0

	func fuse() -> int:
		var opts := []
		for i in 24:
			opts.append([GameData.exe_text(battle.campaign, 0x514240, [(1 + i) * 5]), i])
		opts.append(["", -2])
		var a: Variant = battle.ask_choice(battle.msg(0x1EB), opts, 0, "fuse")
		return int(a) if a is int else -2

	func use(uu: int, p: int, ap: int) -> void:
		var ih := AdvItemHooks.new()
		ih.st = self
		var before := []
		for k in w.n_units:
			before.append(w.ub(k, 0) & 1)
		Item.command_pc98(w, battle.adv_tactics_rng, uu, p, ap, ih, battle.adv_tactics_debug)
		for k in w.n_units:
			if w.ub(k, 0) & 1 and not before[k]:
				battle.call_deferred("say", "unit %d destroyed" % k)

	func place(uu: int) -> int:
		var m: int = battle.adv_tactics_hooks.m
		if m == 0:
			return -1
		return int(AdvScripts.run(w, battle.adv_tactics_rng, m, "place", battle.adv_tactics_hooks.mission_hooks(), uu))

	func short_ap(ap: int) -> void:
		cmd.short_ap(ap)

	func confirm(mes: int, args: Array) -> int:
		return cmd.confirm(mes, args)

	func click() -> Variant:
		return cmd.click()

	func look() -> void:
		cmd.look()

	func scroll(x: int, y: int) -> void:
		cmd.scroll(x, y)

	func view() -> void:
		cmd.view()

	func map_done() -> void:
		cmd.map_done()

	func spotted(k: int) -> void:
		cmd.spotted(k)


class AdvItemHooks extends Item.CmdHooks:
	## TACTICS3's item command (ovseg 9 0x91B) in the battle scene: the click on the marked
	## hexes, the question (7E4:2672), the redraws and the sensor's spotted windows as the
	## status window's command hooks; the animations (ovseg 12) not drawn.
	var st

	func click() -> Variant:
		return st.click()

	func confirm(mes: int, args: Array) -> int:
		return st.confirm(mes, args)

	func spotted(u: int) -> void:
		st.spotted(u)

	func view() -> void:
		st.view()

	func map_done() -> void:
		st.map_done()



class AdvSupportHooks extends Strike.SupportCmdHooks:
	## TACTICS3's support request (ovseg 22 0x12D5) in the battle scene: the unit list
	## (0x734, as Plus Dash's picker), the weapon list (0xD44: MES 0x1C5's header, the
	## refused rows kept open), the 0x1C2 prompt, the boxes 0x201 / 0x202, the click on the
	## marked hexes, the scroll and the redraws through the session's command hooks.
	var battle
	var w: Pd2World
	var cmd: AdvCmdHooks

	func short_ap(cost: int) -> void:
		cmd.short_ap(cost)

	func line(msg: int) -> void:
		battle.call_deferred("say_msg", msg)

	func pick(rows: Array) -> int:
		return battle.ask_table(battle.ui("UI_PICK_SUPPORT"), [], battle.support_unit_rows(rows), -2, battle.pick_table_cols(0x3B))

	func confirm(msg: int) -> int:
		return cmd.confirm(msg, [])

	func slot(k: int, g: int, _refused: Array) -> int:
		return battle.ask_table(battle.ui("UI_PICK_WEAPON"), battle.text_cells(battle.msg_raw(0x1C5), []),
				battle.cb_slot_rows(k, g, -1), -2, 0x31)

	func view() -> void:
		cmd.view()

	func click() -> Variant:
		return cmd.click()

	func scroll(x: int, y: int) -> void:
		cmd.scroll(x, y)

	func box(msg: int) -> int:
		return 1 if battle.ask_box(battle.msg(msg), false) else 0

func adv_status_hooks() -> AdvStatusHooks:
	var hk := AdvStatusHooks.new()
	hk.battle = self
	hk.w = adv_tactics_w
	hk.cmd = adv_cmd_hooks()
	return hk


class AdvFireHooks extends Action.FireCmdHooks:
	## ovseg 7 0x4D's windows in the battle scene (the session's worker thread): the picker
	## (ovseg 6 0x0), the notes (5AC:5F5), the boxes (5AC:492 on 0x1EE, 7E4:2672 default no),
	## the target list (ovseg 6 0x138F, A13), the click on the marked hexes (7E4:4D8 mode 2),
	## the debug hit chance (ovseg 7 0x0: WMES 0x211), the redraws, the magazine items
	## (adv_item_check / adv_item_use; 0x7E2: MES 0x1AE); the wait before an indirect shot's
	## question (5AC:8E5(10, 1): 10 vertical syncs, battle.pc98_wait).
	var battle
	var w: Pd2World

	func beep() -> void:
		battle.pc98_wait(10)

	func pick_weapon(u: int, mode: int) -> int:
		return battle.ask_weapon(u, mode, 0)

	func item_check(u: int, i: int) -> Array:
		return battle.adv_item_check(u, i)

	func short_ap(ap: int) -> void:
		battle.call_deferred("note_box", battle.msg(0x1AE, [ap]))

	func item_use(u: int, i: int, kind: int) -> int:
		return battle.adv_item_use(u, i, kind)

	func note(mes: int) -> void:
		battle.call_deferred("note_box", battle.msg(mes))

	func list_ask() -> int:
		return 1 if battle.ask_box(battle.msg(0x1EE), false) else 0

	func target_list(entries: Array) -> void:
		battle.adv_fire_list(entries)

	func click() -> Variant:
		var hexes := []
		for y in Pd2World.MAP:
			for x in Pd2World.MAP:
				if w.F[x + Pd2World.MAP * y] & 2:
					hexes.append(Vector2i(x, y))
		var v: Variant = battle.ask_map_click(hexes)
		return v if v is Vector2i else null

	func debug_chance(u: int, slot: int, t: int, mode: int) -> void:
		## ovseg 7 0x0: t on the hex: WMES 0x211 with min(100, ovseg 5 0x613(u, slot, t, mode, -1))
		if t != -1:
			battle.call_deferred("say_msg", 0x211, [mini(100, Ai.ai_hit_estimate(w, u, t, slot, mode, -1))])

	func confirm(mes: int, args: Array) -> int:
		return 0 if battle.ask_box(battle.msg(mes, args), false) else 1

	func view() -> void:
		battle.adv_show()

	func map_done() -> void:
		battle.adv_show()


func adv_item_check(u: int, s: int) -> Array:
	## ovseg 7 0xDFE (u, s, &ap, 1): the slot menu's swaps (Pockets.slot_menu picker, the same
	## rows: verify_pc98_p3 items) in a select window; [action, AP], or [-2, 0] (none, cancel)
	var menu := Pockets.slot_menu(w, u, s, true)
	if w.fault != "" or menu.is_empty():
		return [-2, 0]
	var i := _menu_pick(uif("UI_SLOT", [s + 1]), menu)
	return [-2, 0] if i < 0 else [menu[i][0], menu[i][1]]


func adv_item_use(u: int, s: int, kind: int) -> int:
	## ovseg 7 0x1430 (swap) / 0x1469 (reload) (u, s): the pocket picker (ovseg 6 0x1124: none,
	## MES 0x1D9), then Pockets.pick_magazine; 1 when a pocket was taken (the caller pays)
	if Ai.reload_pockets(w, u, s).is_empty():
		call_deferred("note_box", msg(0x1D9))
		return 0
	var p := magazine_table(u, s)
	return Pockets.pick_magazine(w, u, s, p, kind == 1)


func adv_fire(u: int, mode: int) -> void:
	## TACTICS3's fire command (ovseg 7 0x4D, the session's worker thread): Action.
	## fire_command_pc98 on the PC-98 world with the debug word; the shots' own calls through
	## AdvStepHooks (the destruction, the redraws). A stale local (another launcher kind) ends
	## it, logged.
	var tw := adv_tactics_w
	var fh := AdvFireHooks.new()
	fh.battle = self
	fh.w = tw
	var sh := AdvStepHooks.new()
	sh.battle = self
	sh.w = tw
	fh.fire = sh
	var before := []
	for k in tw.n_units:
		before.append(tw.ub(k, 0) & 1)
	Action.fire_command_pc98(tw, adv_tactics_rng, u, mode, fh, adv_tactics_debug)
	if tw.fault.begins_with("undefined"):
		print("fire command, unit %d: %s" % [u, tw.fault])
		tw.fault = ""
	for k in tw.n_units:
		if tw.ub(k, 0) & 1 and not before[k]:
			call_deferred("say", "unit %d destroyed" % k)
	adv_show()


func adv_fire_list(entries: Array) -> void:
	## ovseg 6 0x138F on a worker thread (Action.target_list_pc98): the spotted units at
	## status 3+ on the marked hexes, "%b%12s DP:%2d" with the machine's short name
	## (DS:0x5A6E, the tables' machine_codes); none: WMES 0x1EF in a note; else the list at
	## (0x1B8, 0x14), 0x12 columns, until a right click, a row scrolling the map to its hex.
	## The original keeps the list open between picks; here it opens again at the same place.
	## scripted / auto_react / the main thread: nothing.
	if not scripted.is_empty() or auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	var labels := adv_target_labels(entries)
	var ev := Action.target_list_pc98(w, entries,
			func(): return ask_select(0x1B8, 0x14, labels, 0x12),
			func(x, y): call_deferred("scroll_to_hex", x, y))
	if str(ev[0][0]) == "note":
		call_deferred("note_box", msg(0x1EF))


func adv_target_labels(entries: Array) -> Array:
	## the target list's rows (Action.target_rows_pc98) as DS:0x8B88 prints them
	var codes: Array = GameData.tables(campaign).get("machine_codes", [])
	var labels := []
	for r in Action.target_rows_pc98(w, entries)[0]:
		var m: int = r[1][1]
		labels.append(GameWindow.coded(text_cells(GameData.exe_raw(campaign, 0x51F878),
				[r[0], codes[m] if m >= 0 and m < codes.size() else "", r[2]])))
	return labels


class AdvReactionHooks extends Action.ReactionHooks:
	## ovseg 0 0x163D's player side in the battle scene (worker thread): the reactors' menu
	## (0x145A), the look at the map (7E4:4D8 mode 6), the weapon picker (ovseg 6 0x0)
	var battle

	func menu(units: Array, t: int) -> int:
		return battle.adv_reaction_menu(units, t)

	func look() -> void:
		battle.adv_reaction_look()

	func pick(b: int, mode: int, dist: int) -> int:
		return battle.ask_weapon(b, mode, dist)


func adv_react(u: int, flag: int, fire: AiHooks, easy: bool, cands: Variant = null) -> int:
	## TACTICS3 ovseg 0 0xF77(u) (the reactors: units 0-253; a strike's or reinforcement's
	## list is its caller's) and 0x163D(list, u, flag): a player's u draws the computer's fire,
	## a computer's u the player's menu and picker; the fire resolution through `fire`. The
	## uninitialised chance (R15, a searching unit) ends it there, logged.
	var tw := adv_tactics_w
	var list: Array = cands if cands != null else Sight.reaction_candidates(tw, u, tw.ds8(0x50ADF1), 254)
	if list.is_empty():
		return 0
	var rh := AdvReactionHooks.new()
	rh.battle = self
	rh.fire = fire
	adv_react_beeped = false              # (0x163D's [bp - 8]: 0 at each round)
	var r := Action.reactions_pc98(tw, adv_tactics_rng, list, u, flag, rh, easy)
	call_deferred("_adv_reaction_close")
	if tw.fault.begins_with("undefined"):
		print("reaction fire at unit %d: %s" % [u, tw.fault])
		tw.fault = ""
	if r:
		call_deferred("say", "reaction fire at unit %d%s" % [u, ": destroyed" if r >= 4 else ""])
	adv_show()
	return r


var adv_look_wait := false      # 7E4:4D8 mode 6: the reaction menu's look at the map, until a click
var adv_react_beeped := false   # (ovseg 0 0x163D's first-menu flag)
var _buzzer: AudioStreamPlayer = null

const PC98_VSYNC_HZ := 56.4     # (the CRTV interrupt that counts TACTICS's DS:0x8336 down)


func pc98_wait(n: int) -> void:
	## n vertical syncs on a worker thread (5AC:8E5(n, 1), 11E3:349 / 358); no wait with
	## auto_react, headless or on the main thread
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	OS.delay_msec(int(round(1000.0 * n / PC98_VSYNC_HZ)))


func pc98_beep(n: int) -> void:
	## res 115C:18C (n 3) / 19A (n 1), the PC-98 buzzer: each beep 3 vertical syncs on (port
	## 0x37 = 6), off (7), then 10 syncs; the tone is the machine's own (not set by TACTICS:
	## a 2 kHz square here)
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	for i in n:
		call_deferred("_buzz")
		pc98_wait(13)


func _buzz() -> void:
	if _buzzer == null:
		_buzzer = AudioStreamPlayer.new()
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_8_BITS
		wav.mix_rate = 22050
		var len := int(22050 * 3 / PC98_VSYNC_HZ)
		var data := PackedByteArray()
		data.resize(len)
		for i in len:
			data[i] = 40 if (i * 2000 * 2 / 22050) % 2 == 0 else 216    # (signed 8-bit: +40 / -40)
		wav.data = data
		_buzzer.stream = wav
		add_child(_buzzer)
	_buzzer.play()


func adv_reaction_menu(units: Array, t: int) -> int:
	## ovseg 0 0x145A (worker thread): the reactors' menu; -2 look, 0 ignore t, 1 wait, k >= 2
	## units[k - 2]. auto_react / the main thread: 1 (wait); scripted: its answer.
	if not adv_react_beeped:              # (115C:19A before the round's first menu)
		adv_react_beeped = true
		pc98_beep(1)
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return 1
	call_deferred("_adv_open_reaction_menu", units, t)
	waiting_on = "_adv_open_reaction_menu"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _adv_open_reaction_menu(units: Array, t: int) -> void:
	## 0x163D marks t (10B2:15D) and centres it (CAE:A4A; 115C:19A's beep before the first
	## menu: adv_reaction_menu); 0x12A1 marks the reactors and lists them after "ignore this unit"
	## (DS:0x88C2) and "wait and see" (0x88C4), each "%b%12s　%8s %8s" (DS:0x88EC: 0x7F, the
	## machine's code, the pilot's names by 7E4:EE6); 0x145A puts the 32-column window at the
	## mouse: x & ~7 - 0x50, y - 0x30, neither below 0; y + 16 min(n, 12) + 16 past 400 comes
	## up to it; x + 0x128 past 640 is 0x158
	react_target = t
	react_menu = units
	var tp := w.pos(t)
	scroll_to_hex(tp.x, tp.y)
	var labels := [GameData.exe_text(campaign, 0x517838), GameData.exe_text(campaign, 0x517850)]
	var codes: Array = GameData.tables(campaign).get("machine_codes", [])
	for b in units:
		var nm := intercept_names(b)
		var m := Pd2World.s8(w.ub(b, 0xC))
		labels.append(GameWindow.coded(text_cells(GameData.exe_raw(campaign, 0x517860),
				[0x7F, str(codes[m]) if m >= 0 and m < codes.size() else "", _name_part(nm[0], 8, true), _name_part(nm[1], 8, false)])))
	var hh := mini(labels.size(), 12) * 16
	var mp := _mouse_main()
	var x := maxi((int(mp.x) & 0xFFF8) - 0x50, 0)
	var y := maxi(int(mp.y) - 0x30, 0)
	if y + hh + 16 > MAIN_H:
		y = MAIN_H - hh - 16
	if x + 0x128 > MAIN_W:
		x = 0x158
	var gw := GameWindow.select_window(x, y, 0x20, 0, 0, labels, 0x20, [], true)
	gw.role = "reaction"
	_hold([gw])
	overlay.queue_redraw()
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		react_answer = v if v >= 0 else -2
		react_sem.post())


func adv_reaction_look() -> void:
	## 7E4:4D8(&x, &y, 6): the map until a click (the menu then comes back)
	if not scripted.is_empty() or auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	call_deferred("set", "adv_look_wait", true)
	waiting_on = "adv_reaction_look"
	react_sem.wait()
	waiting_on = ""


func _adv_reaction_close() -> void:
	## 0x13E1: the marks taken off (10B2:18C) and the view redrawn (CAE:678(0, 0))
	react_target = -1
	react_menu = []
	if overlay:
		overlay.queue_redraw()


var adv_menu_at := Vector2i(0, 0x60)   # where the session menu opens (Turn.session_menu_x_pc98)
var adv_mission_label := ""            # entry 11's text (the mission's menu hook, DS:0x6040)


func adv_mission_entry(m: int, r: Variant) -> String:
	## the text part 3's menu hooks point DS:0x6040 at: mission 1 sprintf's "爆薬捜索 %2dAP" /
	## "爆薬解除 %2dAP" (DS:0x9350 / 0x935F, AdvScripts' [1, variant, AP]) into DS:0x9342;
	## mission 3 writes w.adv_label's two digits at bytes 9-10 of "リンク     分" (DS:0x956C).
	## Translated as exe "adv.area.p3m1.0" / ".1" / "adv.area.p3m3" (their %2d / %s).
	## Part 1's mission 1: AdvPart1's [1, which, two digits], the digits at bytes 9-10 of its
	## three texts (DS:0x9398 / 0x93A6 / 0x93B4: "adv.area.p1m1.0" - ".2"). Mission 3: the
	## same (DS:0x9470 / 0x9462 / 0x947E), the digit at byte 10 of its second. Part 2: the
	## text as it is ("adv.area.p2m1.0", DS:0x967A).
	if campaign == "adv2":
		return GameData.adv_area_text(campaign, "p2m%d.%d" % [m, int(r[1])]) if r is Array else ""
	if campaign == "adv1":
		if not r is Array:
			return ""
		var l := GameData.adv_area_text(campaign, "p1m%d.%d" % [m if m > 2 else 1, int(r[1])])
		if r[2] == null:
			return l
		return l.replace("%s", str(r[2]).lpad(2)) if l.find("%s") != -1 else _patch_bytes(l, 9, str(r[2]).lpad(2))
	if m == 1 and r is Array:
		return _codes(GameData.adv_area_text(campaign, "p3m1.%d" % int(r[1]), [int(r[2])]))
	if m == 3 and not (r is Array) and int(r):
		var t := GameData.adv_area_text(campaign, "p3m3")
		if t.find("%s") != -1:
			return t.replace("%s", w.adv_label)
		return _patch_bytes(t, 9, w.adv_label)
	return ""


func adv_session_menu(u: int, n: int, digits: Dictionary) -> int:
	## 5AC:A61 for the session (worker thread): the n entries of DS:0x602A (entry 11 the
	## mission's text) in a 13-column select window at adv_menu_at (ovseg 1 0x3EA); the
	## entry or -2
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react:
		return -2
	var sk := w.crew[u * Pd2World.CREW + 8] if u < 64 else 0
	var labels := menu_labels("pd2", sk, digits.get(10) != null)
	if n > 11:
		labels.append(adv_mission_label)
	labels = labels.slice(0, n)
	return ask_select(adv_menu_at.x, adv_menu_at.y, labels, 13, "command")


func _adv_view(x: int, y: int) -> void:
	## res CAE:678(x, y): the map redrawn from origin (x, y); 0 keeps the view's own (DS:0x9ABA /
	## 0x9ABC), a negative one is 1
	var v := map_view_cells()
	set_view_origin(v.position.x if x == 0 else maxi(1, x), v.position.y if y == 0 else maxi(1, y))
	adv_view_cell = map_view_cells().position
	_adv_redraw()


func adv_show() -> void:
	## a redraw from the loop's thread: the overlay's copy of the world as it is now, then the
	## map and the panel redrawn (the loop goes on, changing the world itself)
	call_deferred("_adv_shown", w.duplicate_world())


func _adv_shown(c: Pd2World) -> void:
	if adv_loop_on and busy:
		view_w = c
	if not _adv_due:                          # (several in one frame: the last one's screen, drawn once)
		_adv_due = true
		_adv_shown_once.call_deferred()


var _adv_due := false


func _adv_shown_once() -> void:
	_adv_due = false
	_adv_redraw()


func shown_w() -> Pd2World:
	## the world the screen shows: the copy while Advanced's loop runs, else the battle's
	return view_w if adv_loop_on and busy and view_w != null else w


func _adv_redraw() -> void:
	_map_changed()
	if overlay:
		overlay.queue_redraw()
	panel_refresh()


class AdvPlayerHooks extends Turn.PlayerTurnHooks:
	## ovseg 1 0x913's screen in the battle scene (worker thread). The command session
	## (0x38B) and the handlers not read yet say so in the log.
	var battle
	var w: Pd2World

	func input() -> Array:
		return battle.adv_input()

	func pick() -> int:
		return int(Turn.input_state_pc98(battle.adv_tactics_st)["selected"])   # ovseg 10 0x0: DS:0x8E7D

	func command(u: int, mode: int) -> void:
		var sh := AdvSessionHooks.new()
		sh.battle = battle
		sh.w = w
		Turn.command_session_pc98(w, u, mode, sh, battle.adv_tactics_debug)

	func unit_list(_units: Array, rows: Array) -> int:
		## ovseg 1 0x0's window: 5AC:A61 at (0x30, 0x14), 0x36 columns, a WMES 0x1BC line
		## per unit through 3E0:3 (Brief3.fmt_1161, Turn.unit_list_rows_pc98's arguments); a
		## right click -2
		var labels := []
		for r in rows:
			labels.append(Brief3.fmt_1161(battle.msg_raw(0x1BC), (r as Array).map(battle._adv_row_arg)))
		return battle.ask_select(0x30, 0x14, labels, 0x36)

	func center(x: int, y: int) -> void:
		Turn.center_pc98(w, Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks(), x, y)

	func view(x: int, y: int) -> void:
		Turn.view_pc98(w, Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks(), x, y)

	func confirm(mes: int, default: int) -> int:
		return 1 if battle.ask_box(battle.msg(mes), default == 1, 1 if mes == 0x1E0 else 0) else 0

	func briefing() -> void:
		# ovseg 18 0xDFC(3E0:3(WMES 0x1A2), 0): the mission's summary in the message window
		battle.ask_message(battle.msg(0x1A2))

	func system_menu() -> int:
		if battle.adv_abort:
			return 0xC0
		return battle.adv_system_menu()

	func info(u: int) -> void:
		# ovseg 10 0x957's windows, 5AC:159D's wait, then closed
		var r: Variant = Turn.info_window_pc98(w, u, battle.adv_tactics_debug)
		if r == null:
			battle.call_deferred("say", w.fault)
			w.fault = ""
			return
		battle.ask_adv_info(u, r)

	func ov6_1544() -> void:
		var hk := AdvArmsHooks.new()
		hk.battle = battle
		hk.w = w
		hk.ph = self
		Turn.arms_menu_pc98(w, hk)

	func ov7_2235() -> void:
		Action.all_command_pc98(battle.adv_tactics_w, battle.adv_cmd_hooks())

	func ov7_1ff7(u: int, mode: int) -> void:
		Action.status_window_pc98(battle.adv_tactics_w, u, mode, battle.adv_status_hooks())

	func ov18_186() -> void:
		## ovseg 18 0x186 (Flight.map_menu_pc98), then res 144E:21D (refresh_panels: the
		## radar closed)
		var hk := AdvAreaMapHooks.new()
		hk.battle = battle
		hk.w = w
		Flight.map_menu_pc98(w, hk)
		Flight.refresh_panels(w)
		battle.call_deferred("area_close")


func adv_system_menu() -> int:
	## TACTICSn's system menu (ovseg 2 0x165E; Brief3.tactics_menu_pc98) on the worker thread:
	## its eight entries in Plus Dash's system menu window, BRIEFn's save lists and questions
	## (AdvTacticsMenuHooks) on user://adv; then the debug word kept. Its code: 0, 0xC0 (a
	## load of another campaign's save: the battle ends), 0x81 for "exit" (a load's CRC
	## failure: MES 9 shown, exit(0x81)).
	var hk := AdvTacticsMenuHooks.new()
	hk.battle = self
	hk.w = adv_tactics_w
	var before := SaveFiles.adv_disk()
	var disk := before.duplicate(true)
	var r: Variant = Brief3.tactics_menu_pc98(adv_tactics_w, adv_tactics_ds, disk, hk, adv_tactics_debug,
			GameData.adv_mission_raw(campaign), [0xFFFF, 1024, 1], SaveFiles.dos_now())
	SaveFiles.adv_commit(before, disk)
	if r == null:
		call_deferred("say", "system menu: " + Brief3.save_fault)
		return 0
	adv_tactics_debug = int(r[1])
	adv_tactics_w.adv_easy = adv_tactics_debug & 2 != 0
	adv_tactics_w.adv_debug = adv_tactics_debug
	adv_show()
	if str(r[0]) == "exit":
		return 0x81
	return int(r[0])


class AdvTacticsMenuHooks extends Brief3.MenuHooks:
	## ovseg 2 0x165E's windows in the battle scene (worker thread): the menu (DS:0x8982's
	## eight labels, as Plus Dash's DS:0x518224 .. in its system menu window), the options'
	## questions (5AC:492: MES boxes), F4E's save / load rows (154B:812's window at (0x78,
	## 0x70), 0x35 columns) and questions, the notes and lines; the load's map (ovseg 2 0x134
	## on the mission's S / M / H as the start's), redo hook, panel reset and view.
	var battle
	var w: Pd2World

	func loaded(name: String) -> void:
		w.fix_bugs = SaveFiles.adv_marked(name)
		SaveFiles.fix_bugs = w.fix_bugs
		w.rules = SaveFiles.adv_rules_of(name)
		SaveFiles.rules = w.rules

	func music_stop() -> void:
		GameAudio.adv_fade.call_deferred()

	func music(n: int) -> void:
		GameAudio.adv_music.call_deferred(n)

	func menu() -> int:
		var labels := []
		for a in Title.SYSTEM_LABELS:
			labels.append(SaveFiles.exe(a))
		return battle.ask_select(432 + 0x48, battle.MAIN_H - 0xB6, labels, 8)

	func box(mes: int) -> int:
		return 1 if battle.ask_box(battle.msg(mes), true) else 0

	func list(_kind: String, rows: Array) -> int:
		var labels := []
		for r in rows:
			labels.append(GameData.adv_save_text(battle.campaign, r))
		return battle.ask_select(0x78, 0x70, labels, 0x35)

	func ask(text: PackedByteArray) -> int:
		return 1 if battle.ask_box(GameData.adv_save_text(battle.campaign, text), true) else 0

	func _text(t: Variant) -> String:
		if t is Array and t.size() > 1 and str(t[0]) == "mes":
			return battle.mes(int(t[1]))
		if t is PackedByteArray:
			return GameData.adv_save_text(battle.campaign, t)
		return str(t)

	func note(t: Variant) -> void:
		battle.call_deferred("note_box", _text(t))

	func line(t: Variant) -> void:
		if t is Array and t.size() == 1 and str(t[0]) == "reload":
			return                                  # (1145:7: the texts read again)
		battle.call_deferred("say", _text(t))

	func error(t: PackedByteArray) -> void:
		battle.call_deferred("say", t.get_string_from_ascii())

	func deselect() -> void:
		Turn.panel_clear_pc98(Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks())

	func map_load(_k: int) -> bool:
		var doc = GameData.mission(battle.campaign, battle.adv_tactics_ds[0x143] - 1)
		Turn.map_load_pc98(w, doc.S, doc.M, doc.H)
		return true

	func redo() -> int:
		return battle.adv_tactics_hooks.redo() if battle.adv_tactics_hooks else 0

	func mission_window() -> void:
		battle.adv_show()

	func scroll(u: int) -> void:
		Turn.center_pc98(w, Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks(),
				w.sb(u, 9), w.sb(u, 0xA))


class AdvAreaMapHooks extends Flight.AreaMapHooks:
	## ovseg 18 0x186's windows in the battle scene (worker thread): the menu (DS:0x8FD8 =
	## Plus Dash's 0x510560 / 0x510570, 0xC columns at (0x1D8, 0x110)); the area map on its
	## own screen (ui/area_screen.gd: 0x3127's opening, 0x3849's cells, 0x3388's status list,
	## 0x1EC's regions and region 24's window, Flight's events); the height map's direction
	## (5AC:A61 at (0x218, 0x110), DS:0x8FD0's 南東 / 北東 / 北西 / 南西, 4 columns) and
	## relief (0x5A2). The cell picker 0x49C5 takes a click on the grid (its own drawing is
	## not read: notes/shortcuts-audit.md); the question as Plus Dash's.
	var battle
	var w: Pd2World
	var cell := Vector2i.ZERO

	func _st() -> Flight.AreaDraw:
		if battle.area_st == null:
			battle.area_st = Flight.AreaDraw.new()
		return battle.area_st

	func map_menu() -> int:
		var labels := Flight.MAP_MENU_LABELS.map(func(a): return GameData.exe_text("dash", a))
		return battle.ask_select(0x1D8, 0x110, labels, 0xC)

	func height_map() -> void:
		var labels := Flight.HEIGHT_MENU_LABELS.map(func(a): return GameData.exe_text("dash", a))
		var d: int = battle.ask_select(0x218, 0x110, labels, 4)
		battle.area_draw(Flight.height_map_pc98(w, _st(), d), true)

	func radar_window(param: int) -> int:
		var ds: PackedByteArray = battle.adv_tactics_ds
		battle.area_draw(Flight.area_open_pc98(w, _st(), param, ds[0x143] if ds.size() > 0x143 else 1))
		return 0

	func radar_draw() -> int:
		battle.area_draw(Flight.area_cells_pc98(w, _st()))
		return 0

	func air_report() -> int:
		battle.area_draw(Flight.area_status_pc98(w, _st()))
		return 0

	func region() -> int:
		var r: Array = battle.ask_area_region()
		cell = Vector2i((int(r[1].x) - 8) / 24, (int(r[1].y) - 0x20) / 24)
		return int(r[0])

	func grid_click() -> Vector2i:
		return cell

	func cell_info(x: int, y: int, _rows: Array, _air: int, _ground: int) -> void:
		battle.area_draw(Flight.area_cell_window_pc98(w, _st(), x, y))

	func point(_g: int, x: int, y: int) -> Variant:
		var r: Array = battle.ask_area_region(true)
		if int(r[0]) != 24:
			return null
		return Vector2i((int(r[1].x) - 8) / 24, (int(r[1].y) - 0x20) / 24)

	func confirm(g: int, x: int, y: int) -> int:
		var text: String = GameData.exe_text("dash", 0x5146F0,
				[GameData.call_sign(battle.campaign, Flight.gb(w, g, 1)), x, y])
		return int(battle.ask_order(text, [GameData.exe_text("dash", 0x510454),
				GameData.exe_text("dash", 0x51045C)], 4))


class AdvArmsHooks extends Turn.ArmsHooks:
	## ovseg 6 0x1544's windows in the battle scene (worker thread): the menu (DS:0x8B5A, 8
	## columns at the cursor), the lists ("%-18s%2d", 0x14 columns at (0xE8, 0x60)) and the
	## holders ("%-14s" of "%s %s", 0xE columns at (0xF8, 0x68)); a right click -2 (the
	## holders' -1 is any pick below 0). The scroll and the command session are the player
	## turn's.
	var battle
	var w: Pd2World
	var ph

	func mouse() -> Array:
		return [int(battle.adv_mouse.x), int(battle.adv_mouse.y)]

	func menu(x: int, y: int) -> int:
		# (DS:0x8B96 / 0x8B9F / 0x8BA8 are Plus Dash's DS:0x51F8C8 / 0x51F8E0 / 0x51F8F8)
		var labels := [GameData.exe_text("dash", 0x51F8C8), GameData.exe_text("dash", 0x51F8E0), GameData.exe_text("dash", 0x51F8F8)]
		return battle.ask_select(x, y, labels, 8)

	func _name(key: String, i: int) -> String:
		var t: Variant = GameData.tables(battle.campaign).get(key, {})
		if t is Array:
			return str(t[i]) if i >= 0 and i < t.size() else ""
		return str(t.get(str(i), ""))

	func rows(kind: int, rows_: Array) -> int:
		var key: String = ["machine_names", "launcher_names", "ammo_names"][kind]
		var labels := []
		for r in rows_:
			labels.append(battle.wsp("%-18s%2d", [_name(key, int(r[0])), int(r[1])]))
		return battle.ask_select(0xE8, 0x60, labels, 0x14)

	func who(_kind: int, _id: int, units: Array) -> int:
		var labels := []
		for c in units:
			var n := w.cb(c, 0)
			var nm: Array = battle.names.crew[n] if n < battle.names.crew.size() else ["", ""]
			labels.append(battle.wsp("%-14s", [battle._name_in(nm, 14)]))
		return battle.ask_select(0xF8, 0x68, labels, 0xE)

	func center(x: int, y: int) -> void:
		ph.center(x, y)

	func command(u: int) -> void:
		ph.command(u, 0)


class AdvMissionHooks extends AdvScripts.Hooks:
	## Part 3's mission scripts' windows in the battle scene (worker thread). The radio is
	## TACTICS3 ovseg 21: 0x0 (a portrait; with the radar closed, DS:0x8FEE = 0, ovseg 18
	## 0x3127(0) opens it first: Flight.grid_init), 0x20D (a line, waiting at its '@'), 0x34E(-1)
	## (every group's windows closed), with Plus Dash's radio windows (RadarView: the same
	## places by code); the notes res 5AC:5CE / 5F5 as the session's (5CE takes 5F5 when the
	## PAL98 palette driver, signature "pal98 grb", is resident with a brightness above 0,
	## B84:19D; else 6A4 prints on the text screen: no driver, or a line while faded out,
	## which no part 3 script does); the question ovseg 18 0xDFC(text, 2, 4, DS:0x5E3C 実行 /
	## 中止); the view res CAE:A4A and 144E:21D through Turn's forms; the flight turn the
	## PC-98 engine (Flight.flight_turn on w.pc98, the easy option w.adv_easy); the speech
	## window ovseg 18 0x4856 (AdvScripts.speech_window_pc98) on the radar. The explosion
	## windows (ovseg 14 0x278, 0 0x194B: Plus Dash's bomb frames; 12 0xA43: its kill frames,
	## 0x420CD0, at the record's target), none with the debug word's bit 4; their state, the
	## hex clears, is AdvScripts'. With no scene (battle null) only the flight turn and the
	## view's state.
	var battle = null
	var w: Pd2World
	var st := {}                       # (the screen state of a hook with no scene: the start's)

	func _init(w_: Pd2World, battle_ = null) -> void:
		w = w_
		battle = battle_
		var fh := BattleFlightHooks.new() if battle != null else Flight.Hooks.new()
		if battle != null:
			fh.battle = battle
		fh.easy = w.adv_easy
		flight = fh

	func _st() -> Dictionary:
		return Turn.input_state_pc98(battle.adv_tactics_st if battle != null else st)

	func _in():
		return battle.adv_input_hooks() if battle != null else Turn.InputHooks.new()

	func _arg(a: Variant) -> Variant:
		## the scripts' arguments: ["sign", n] DS:0x10A's three call signs (past them a
		## pointer of other data: undefined, safe_hit), ["name" / "name2", n] DS:0x5756 /
		## 0x57A2 (given / family names), ["rank", r] DS:0x5DA8 (BRIEFn's ranks), ["num", n]
		if not a is Array:
			return a
		var n: Variant = a[1]
		if n == null:
			w.safe_hit("P21", "a script's text argument with no crew record")
			return ""
		match str(a[0]):
			"sign":
				if int(n) < 0 or int(n) > 2:
					w.safe_hit("P21", "call sign %d past DS:0x10A's three" % int(n))
					return ""
				return GameData.adv_area_text(battle.campaign, "sign.%d" % int(n))
			"call":                               # DS:0x5D6E, the squads' call signs
				return GameData.call_sign(battle.campaign, int(n))
			"hhmm":
				return "%04d" % int(n)
			"mes":                                # a message of the mission's own
				return battle.msg(int(n), [])
			"clock":                              # 5AC:13A5
				return "%02d:%02d" % [int(n) / 100, int(n) % 100]
			"round":
				return str(GameData.tables(battle.campaign).ammo_names.get(str(int(n)), ""))
			"launcher":
				return str(GameData.tables(battle.campaign).launcher_names.get(str(int(n)), ""))
			"name":
				return battle._adv_row_arg(["given", int(n)])
			"name2":
				return battle._adv_row_arg(["given", int(n) + 38])
			"rank":
				var rk: Array = GameData.adv_brief_ranks(battle.campaign)
				return str(rk[int(n)]) if int(n) >= 0 and int(n) < rk.size() else ""
		return n

	func _text(msg: int, args: Array) -> String:
		var a := []
		for x in args:
			a.append(_arg(x))
		return battle.msg(msg, a)

	func talk(who: Variant, colour: int, extra: Variant = null) -> void:
		if not w.radar:
			Flight.grid_init(w, flight, 0)
		if battle != null:
			battle.call_deferred("radar_face", int(who), colour, int(extra) if extra != null else int(who))

	func text(msg: int, colour: int, args := []) -> void:
		if battle == null:
			return
		var t := _text(msg, args)
		battle.say(t.replace("@", "\n").strip_edges())
		if battle.auto_react or battle._headless():
			battle.call_deferred("radar_say", t, colour)
			return
		battle.call_deferred("radar_say_wait", t, colour)
		battle.waiting_on = "radar_say_wait"
		battle.react_sem.wait()
		battle.waiting_on = ""

	func wait(win := -1) -> void:
		if battle != null:
			battle.call_deferred("radar_close", win)

	func line(msg: int) -> void:
		if battle != null:                         # (2-3's two addresses: a text of the program's)
			battle.call_deferred("note_box", "scenario error" if msg > 0x9000 else battle.msg(msg))

	func line2(msg: int, args := []) -> void:
		if battle != null:
			battle.call_deferred("note_box", _text(msg, args))

	func confirm(msg: int, n: int) -> int:
		if battle == null:
			return 0
		var labels := [GameData.exe_text(battle.campaign, 0x510454), GameData.exe_text(battle.campaign, 0x51045C)]
		return int(battle.ask_order(battle.msg(msg, [n]), labels, 4))

	# part 1's (AdvPart1)
	func ask(msg: int, args := [], labels := 0) -> int:   # res 5AC:492
		if battle == null:
			return 0
		return 1 if battle.ask_box(_text(msg, args), false, labels) else 0

	## ovseg 18 0xDFC with two choices: DS:0x5EB8 了解 / 中止, DS:0x5EBC 実行 / 中止, 1-3's
	## DS:0x945E 降伏勧告をする / 戦闘を続ける (its list 14 columns wide)
	func agree(msg: int, args := [], labels := 0) -> int:
		if battle == null:
			return 0
		var c: String = battle.campaign
		if labels == 2:
			return int(battle.ask_order(_text(msg, args),
					[GameData.adv_area_text(c, "p1m3.yield"), GameData.adv_area_text(c, "p1m3.fight")], 14))
		if labels == 10:                      # (the strike event's DS:0x8A2A allow it / do not)
			return int(battle.ask_order(_text(msg, args),
					[GameData.adv_area_text(c, "strike.allow"), GameData.adv_area_text(c, "strike.deny")], 10))
		var own := {0: "agreed", 3: "p2m2.defuse", 4: "p2m3.set", 5: "p2m4.do", 6: "p2m4.do", 7: "p2m6.down",
				8: "p2m7.shut", 9: "p2m7.open"}
		var l := [GameData.adv_area_text(c, own[labels]) if labels in own else GameData.exe_text(c, 0x510454),
				GameData.adv_area_text(c, "p2m5.wait") if labels == 6 else GameData.exe_text(c, 0x51045C)]
		return int(battle.ask_order(_text(msg, args), l, 4))

	func click() -> Variant:                      # res 7E4:4D8 mode 2
		if battle == null:
			return null
		var hexes := []
		for y in Pd2World.MAP:
			for x in Pd2World.MAP:
				if w.F[x + Pd2World.MAP * y] & 2:
					hexes.append(Vector2i(x, y))
		var v: Variant = battle.ask_map_click(hexes)
		return v if v is Vector2i else null

	func view() -> void:
		if battle != null:
			battle.adv_show()

	func radar_hit(x: int, y: int) -> void:       # ovseg 21 0x1CAD, Plus Dash's 0x48BA40
		if battle != null:
			battle.script_window(battle.radar_ping.bind(Vector2i(x, y)))

	func radar_shot(x1: int, y1: int, x2: int, y2: int) -> void:
		if battle != null:
			battle.script_window(battle.radar_shot.bind(Vector2i(x1, y1), Vector2i(x2, y2)))

	var _line_on := false

	func map_line(x1: int, y1: int, x2: int, y2: int) -> void:   # res 5AC:15CF(.., 8, 4, 7, 4)
		if battle != null:
			battle.script_window(battle.radar_map_line.bind(Vector2i(x1, y1), Vector2i(x2, y2), _line_on))
		_line_on = not _line_on

	func map_box(x1: int, y1: int, x2: int, y2: int) -> void:    # (with the map open: opening it draws over the box)
		if battle != null:
			battle.call_deferred("radar_box", Rect2i(x1, y1, x2 - x1 + 1, y2 - y1 + 1))

	func map_route(x1: int, y1: int, x2: int, y2: int) -> void:
		if battle != null:
			battle.script_window(battle.radar_route.bind(Vector2i(x1, y1), Vector2i(x2, y2)))

	func picture(n: int) -> void:
		if battle != null:
			battle.call_deferred("map_picture", n)

	func picture_wait() -> void:
		if battle != null:
			battle.script_window(battle.map_picture_wait)

	func picture_close() -> void:
		if battle != null:
			battle.call_deferred("map_picture_close")

	func unit_window(face: int, msg: int) -> void:
		if battle == null:
			return
		var t := _text(msg, [])
		battle.say(t.replace("@", "\n").strip_edges())
		var h: int = battle.talk_slot()
		if h == -1:                                 # ("Event window full.")
			return
		battle.script_window(battle.talk_open.bind(h, face, t, -1, 0))
		battle.talk_close(h)

	func machine_names(to: int, by: int) -> void:
		if battle != null:
			GameData.machine_named(battle.campaign, to, by)
		else:
			GameData.machine_named("adv%d" % w.adv_part, to, by)

	func main_map() -> void:                      # the palette out, the new map, the palette in
		w.radar = false
		if battle == null:
			return
		battle.script_window(battle.fade_to.bind(0))
		battle.call_deferred("radar_hide")
		battle.adv_show()
		battle.script_window(battle.fade_to.bind(100))

	func explosion(x: int, y: int) -> void:
		if battle != null:
			battle.say(battle.uif("UI_BLAST", [x, y]))
			if not w.adv_debug & 0x10:           # (the window's own test: DS:0x9ABF bit 4)
				battle.anim_view(-1, -1, x, y)
				battle.anim_player(0x417410, x, y)

	## ovseg 12 0xA43 at the record's target: Plus Dash's kill frames (0x420CD0)
	func explosion_kill(x: int, y: int) -> void:
		if battle != null and not w.adv_debug & 0x10:
			battle.anim_view(-1, -1, x, y)
			battle.anim_player(0x420CD0, x, y)

	## ovseg 0 0x194B: the explosion window again on its own record (Plus Dash's bomb frames)
	func explosion_ground(x: int, y: int) -> void:
		if battle != null and w.on_map(x, y):
			battle.say(battle.uif("UI_BLAST", [x, y]))
			if not w.adv_debug & 0x10:
				battle.anim_view(-1, -1, x, y)
				battle.anim_player(0x417410, x, y)

	func flight_turn() -> Variant:
		return null

	func radar_open() -> void:
		Flight.grid_init(w, flight, 0)

	## ovseg 18 0x4856 runs (AdvScripts.speech_window_pc98) with these windows
	func speech_window() -> Variant:
		return null

	func air_report() -> void:                    # 0x3388: the status list (the radar's)
		if battle != null:
			flight.air_report()

	func message(msg: int, args := []) -> void:   # 0xDFC(msg, 0): a box and its click
		if battle != null:
			var t := _text(msg, args)
			battle.say(t.replace("@", "\n").strip_edges())
			battle.script_window(battle.order_message.bind(t))

	func radar_close() -> void:                   # 0x37A1
		if battle != null:
			battle.call_deferred("radar_hide")

	func ui_wait(n: int) -> void:                 # res 11E3:349 / 358: n vertical syncs
		if battle != null:
			battle.pc98_wait(n)

	func scroll(x: int, y: int) -> void:
		Turn.center_pc98(w, _st(), _in(), x, y)

	func refresh() -> void:
		Turn.refresh_pc98(w, _st(), _in())

	func redraw_hex(_x: int, _y: int) -> void:
		if battle != null:
			battle.adv_show()

	func patch_hex(_x: int, _y: int) -> void:     # (a flood is 1,000 hexes: the view's redraw shows them)
		pass

	func map_redraw() -> void:
		if battle != null:
			battle.adv_show()


class AdvStartHooks extends Turn.LoopHooks:
	## rules.BattleStartHooks / BattleLoopHooks (the loop's player turn not wired yet): part 3's mission hooks (AdvScripts, its boxes not drawn yet) and
	## the big passes' models without their displays
	var w: Pd2World
	var rng: Pd2Random
	var m := 0
	var debug := 0
	var si := 0                         # 1476:73's SI, the third debug file's fopen (AiTurn's)
	var battle = null                   # the scene, once the turn loop runs in it

	## res 115C:18C (3 beeps, before the player's turn) / 19A (1, the turn skipped)
	func beep(n: int) -> void:
		if battle != null:
			battle.pc98_beep(n)

	## ovseg 3 0xD3, each turn's start and before the computer's strikes (the date's windows,
	## 1420:41E, are on the panel this redraws)
	func redraw() -> void:
		if battle != null:
			battle.adv_show()

	## res 11E3:1AF: a mouse button held (with no player unit left the turn is skipped, unless
	## one is: the way back to the menu of a battle nothing ends)
	func buttons() -> bool:
		return battle != null and (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
				or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))

	## ovseg 1 0x913 with the scene's screen (none: 0xC0, the loop's end)
	func player_turn(_st: Dictionary) -> int:
		if battle == null:
			return 0xC0
		var ph := AdvPlayerHooks.new()
		ph.battle = battle
		ph.w = w
		return Turn.player_turn_pc98(w, ph)

	var _mh: AdvMissionHooks = null
	var st := {}                        # the screen state (adv_tactics_st), before the scene has the hooks

	## the scripts' windows (AdvMissionHooks), made again when the scene comes
	func mission_hooks() -> AdvMissionHooks:
		if _mh == null or _mh.battle != battle:
			_mh = AdvMissionHooks.new(w, battle)
			_mh.st = st
		return _mh

	func turn(stage: int) -> int:
		if m == 0:
			return 0
		return AdvScripts.run(w, rng, m, "turn", mission_hooks(), stage, Turn.TACTICS_TURN_STACK.get(stage, 0))

	func redo() -> int:
		return AdvScripts.run(w, rng, m, "redo", mission_hooks()) if m else 0

	## the loop's mission end hook (DS:0xCA by mission: rules.BattleLoopHooks.over)
	func over() -> void:
		if m:
			AdvScripts.run(w, rng, m, "over", mission_hooks())

	## ovseg 19 0x1353: the transports, flown by the player, and the landings
	func airdrop() -> void:
		var dh := AdvDropHooks.new()
		dh.battle = battle
		dh.w = w
		dh.rng = rng
		dh.ai = AdvAiHooks.new(w, bool(debug & 2), rng)
		dh.ai.battle = battle
		Drop.airdrop(w, rng, dh)
		if w.fault != "":
			print("airdrop: ", w.fault)
			w.fault = ""
		if battle != null:
			battle.call_deferred("_show_safe")
			battle.adv_show()

	func strikes(side: int) -> void:
		Strike.executor(w, rng, side, _strike_hooks(), bool(debug & 2))

	func reinforcements() -> void:
		Strike.reinforcements(w, rng, _strike_hooks())

	func _strike_hooks() -> AdvStrikeHooks:
		var sh := AdvStrikeHooks.new()
		sh.battle = battle
		sh.ai = AdvAiHooks.new(w, bool(debug & 2), rng)
		sh.ai.battle = battle
		return sh

	func sensors() -> void:
		Item.sensors_tick(w)
		for i in w.sensors.size() - 0xA3:       # the 42nd entry is the block's +0 .. +4 (7E4:3301 writes it)
			w.ds[i] = w.sensors[0xA3 + i]

	## res 7E4:2FD4 (AdvScripts.timed_explosives_pc98): the mission's blast hook by entry
	func bombs() -> void:
		w.adv_debug = debug
		AdvScripts.timed_explosives_pc98(w, rng, m, mission_hooks())
		if w.fault != "":
			print("timed explosives: ", w.fault)
			w.fault = ""

	func support(side: int) -> void:
		Turn.support_fire(w, side)          # ovseg 22 0x1666

	## ovseg 11 0x6115: the alert DS:0x48F2 (the block's +0xF1), easy the debug word's bit 1;
	## an undefined case ends that unit's order and the turn goes on (logged)
	func ai_turn() -> void:
		var undefined := []
		var ah := AdvAiHooks.new(w, bool(debug & 2), rng)
		ah.battle = battle
		AiTurn.run_pc98(w, rng, ah, w.ds8(0x50ADF1), false, undefined, si)
		if undefined.size():
			print("AI turn: order left undefined for units ", undefined)

	func autosave(name: PackedByteArray) -> void:
		## F4E:36B on user://adv: the battle's image (TACTICSn's DS, the world's parts put in)
		## written as a save under the name (PD2REC_q.BIN; DOS's names are upper case)
		if battle == null:
			return
		var ds: PackedByteArray = battle.adv_tactics_ds
		Brief3.tactics_image_put(w, ds)
		var before := SaveFiles.adv_disk()
		var disk := before.duplicate(true)
		Brief3.tactics_save(ds, disk, SaveFiles.dos_now(), name.get_string_from_ascii().to_upper())
		SaveFiles.adv_commit(before, disk)

	func state(slot: int, mode: int) -> int:
		## ovseg 2 0x14F7 on user://adv: the KEMURI state file (the read's errors on TACTICS'
		## text screen: printed to the log, the battle goes on)
		var before := SaveFiles.adv_disk()
		var disk := before.duplicate(true)
		var r := Brief3.battle_state_pc98(w, slot, mode, disk, StateHooks.new())
		SaveFiles.adv_commit(before, disk)
		return r


class StateHooks extends Brief3.MenuHooks:
	func error(t: PackedByteArray) -> void:
		print(t.get_string_from_ascii())

	func note(t: Variant) -> void:
		print(t.get_string_from_ascii() if t is PackedByteArray else str(t))


func _adv_hooks(world: Pd2World) -> AdvDriveHooks:
	var hk := AdvDriveHooks.new(sortie_answers)
	hk.y = sortie_act[2]
	hk.world = world
	hk.disk = SaveFiles.adv_disk()
	hk.names = GameData.adv_mission_raw(campaign)
	hk.now = adv_now
	return hk


var adv_now := [0, 0, 0, 1996, 1, 1]       # DOS's clock for this button's save (its key)


func _adv_state() -> Dictionary:
	return {"sel": sortie_sel, "layout": sortie_page, "scroll": sortie_pool_first, "mscroll": sortie_member_first}


func _adv_advance() -> void:
	var b: int = sortie_act[1]
	var mission := w.mem8(0x50663D)
	var dw := w.duplicate_world()
	var dh := _adv_hooks(dw)
	Brief3._button(dw, dh, _adv_state(), b, [], mission, 0)
	sortie_request = dh.request
	if sortie_request != null:
		_sortie_draw()
		return
	var hk := _adv_hooks(w)
	var st := _adv_state()
	var log := []
	var ret: Variant = Brief3._button(w, hk, st, b, log, mission, 0)
	SaveFiles.adv_commit(SaveFiles.adv_disk(), hk.disk)
	sortie_act = null
	sortie_sel = st.sel
	sortie_page = st.layout
	sortie_pool_first = st.scroll
	sortie_member_first = st.mscroll
	if w.fault != "":
		show_line("[color=red]%s[/color]" % w.fault, true)
	_adv_log(log)
	if hk.not_yet:
		note_box(ui("UI_ADV_NOT_YET"))
	for e in hk.said:
		if e[1] is Array and e[1][0] == "reload":       # 1145:7: the loaded mission's texts
			mission_index = w.mem8(0x50663D) - 1
		elif e[1] is Array:
			note_box(mes(int(e[1][1])))
		elif e[0] == "note":
			note_box(GameData.adv_save_text(campaign, e[1]))
		else:
			show_line(GameData.adv_save_text(campaign, e[1]), true)
	if hk.exit or ret != null and int(ret) == 1:   # aborted, or a load's bad CRC: 0x81 to the shell
		after_lines(_to_title)
		return
	if ret != null and int(ret) == 3:           # a battle's save loaded: 1940:3FA saves and runs TACTICSn
		_adv_to_tactics(3)
		return
	if ret != null and int(ret) == 2:           # back or a load: 1940:3FA's loop, the entry and the plan screen
		Brief3.reenter(w, GameData.mission(campaign, mission_index).get("record", PackedByteArray()))
		_sortie_close()
		_adv_plan_begin()
		return
	if not hk.screens.is_empty() and hk.screens[0][0] == "armament":
		_adv_arm_begin(int(hk.screens[0][1]))
		return
	_sortie_draw()
	if not hk.screens.is_empty() and hk.screens[0][0] == "profile":
		_adv_crew(int(hk.screens[0][1]))


func _adv_crew(c: int) -> void:
	## BRIEFn's crew screen 14CD:C (Brief3.crew_screen) in Plus Dash's frames: its windows
	## (flags 1, 16 px rows) in turn, the face at (8, 8); a click closes them. A class-3
	## machine's slot window takes its rows from a stale stack word: the title row only here.
	var raw := func(id: int) -> String: return GameData.base_raw(campaign, id, mission_index)
	var mes := {}
	for id in [0x1BA, 0x1BB, 0x1BC, 0x1BD, 0x1BE, 0x1BF, 0x1C0, 0x1C1, 0x1C2, 0x1C3, 0x1C4, 0x1C5, 0x1C6,
			0x1C7, 0x1C8, 0x1C9, 0x1CA, 0x1DD]:
		mes[id] = raw.call(id)
	var bd: Array = GameData._raw_tables(campaign).get("brief_data", [])
	var r := Brief3.crew_screen(w, c, GameData.adv_brief_names(campaign), names.crew, mes,
		[int(bd[0]), Marshalls.base64_to_raw(bd[1])] if bd.size() == 2 else [0, PackedByteArray()],
		GameData.adv_brief_ranks(campaign), [GameData.exe_text(campaign, 0x50CBB3), GameData.exe_text(campaign, 0x50CBB6),
		GameData.exe_text(campaign, 0x5158A8), GameData.exe_text(campaign, 0x5158AC)],
		GameData._raw_tables(campaign).get("brief_ranks", []))
	if r.is_empty():
		show_line("[color=red]%s[/color]" % w.fault, true)
		w.fault = ""
		return
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(hold)
	for e in r[0]:
		var gw := GameWindow.text_window(int(e[0]), int(e[1]), int(e[2]), maxi(int(e[3]), 1), 1)
		gw.waits = false
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hold.add_child(gw)
		gw.print_text("".join(e[4]))
		if int(e[1]) == 0 and int(e[0]) == 0:
			gw.blit("%s/images/face/%02d.bmp" % [GameData.ROOT, int(r[1])], 8, 8)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			hold.queue_free())


func _adv_log(log: Array) -> void:
	## the texts BRIEFn's buttons put in their boxes (["text", id] then ["box", ..])
	for i in log.size():
		var e: Array = log[i]
		if e[0] == "text" and i + 1 < log.size() and log[i + 1][0] == "box":
			note_box(mes(int(e[1])))


func _adv_request_win(dx: int) -> void:
	## an open BRIEFn list (AdvDriveHooks' request) in Pd2.exe's windows
	var kind: String = sortie_request[1]
	var data: Array = sortie_request[2]
	match kind:
		"system":
			var labels := [0x510504, 0x510510, 0x51051C].map(func(a): return GameData.exe_text(campaign, a))
			var gw := _sortie_list_win(0x1B2 + dx, 0x13A, 8, labels, [], "", 0, true, "sortie_system")
			gw.chosen.connect(func(v: int): _sortie_answer(v))
		"kinds":
			var gw := _sortie_list_win(0x1B8 + dx, 0x8C, 8, LIST_KINDS.map(func(a): return GameData.exe_text(campaign, a)), [], "", 0, true, "sortie_lists")
			gw.chosen.connect(func(v: int): _sortie_answer(v))
		"items", "crews":
			var it: Array = data[1] if kind == "items" else []
			var t: Dictionary = GameData.tables(campaign)
			var k: int = data[0]
			var names_t: Variant = t.get(["machine_names", "launcher_names", "ammo_names"][k], {})
			if kind == "crews":
				# the items' list stays up under the crews' (its labels from the last items request)
				it = sortie_adv_items[1]
			var rows := []
			for i in it.size():
				var nm := ""
				if names_t is Array:
					nm = str(names_t[it[i]]) if it[i] < names_t.size() else ""
				else:
					nm = str(names_t.get(str(it[i]), ""))
				rows.append(wsp("%-18s%2d", [nm, sortie_adv_items[2][i] if kind == "crews" else data[2][i]]))
			if kind == "items":
				sortie_adv_items = data.duplicate()
			var gw := _sortie_list_win(0xE8, 0x60, 0x14, rows, [], "", 0, kind == "items", "sortie_list_items")
			if kind == "items":
				gw.chosen.connect(func(v: int): _sortie_answer(v))
				return
			var labels := []
			for c in data[1]:
				var cn: Array = names.crew
				var n := w.cb(c, 0)
				var nm2: Array = cn[n] if n < cn.size() else ["", ""]
				labels.append(wsp("%-14s", [wsp("%s %s", [nm2[0], nm2[1] if nm2.size() > 1 else ""])]))
			var mw := _sortie_list_win(0xF8, 0x68, 0xE, labels, [], "", 0, true, "sortie_list_crews")
			mw.chosen.connect(func(v: int): _sortie_answer(v))
		"save_rows":                    # 154B:812's rows: FDC:A86 at (0x78, 0x70), 0x35 columns
			var rows := []
			for r in data[1]:
				rows.append(GameData.adv_save_text(campaign, r))
			var gw := _sortie_list_win(0x78, 0x70, 0x35, rows, [], "", 0, true, "adv_save_rows")
			gw.chosen.connect(func(v: int): _sortie_answer(v))
		"roster":
			sortie_request = ["roster", data]
			_sortie_request_win()
		"bulk_scope", "bulk_action":
			sortie_request = ["bulk", "scope" if kind == "bulk_scope" else "action"]
			_sortie_bulk_lists(dx, true)


var sortie_adv_items: Array = [0, [], []]    # BRIEFn's who-uses-what: the last items list shown


func _battle_hooks() -> void:
	mission_hooks = BattleMissionHooks.new()
	mission_hooks.battle = self
	flight_hooks = BattleFlightHooks.new()
	flight_hooks.battle = self
	flight_hooks.easy = options & 2 != 0
	mission_hooks.flight = flight_hooks
	mission_hooks.options = options
	hooks = SandboxHooks.new(w, false, rng)
	hooks.battle = self
	hooks.anims = options & 0x10 == 0         # set here too, not only per frame (_process): a turn
	hooks.follow = options & 8 != 0           # started before the next frame would play without them
	names = {"crew": GameData.tables(campaign).crew_names, "machine": GameData.tables(campaign).machine_names}
	w.map_chg = GameData.tables(campaign).get("map_chg", []) if campaign == "dash" else []


func _resume_battle() -> void:
	## game_mode_loop with the title's bit 0x80 (a save made in a battle): no mission start
	## (0x416CF0), DS:0x50663A = 1, then 0x436530: mission_loop on the save
	## (Title.mission_resume: the load script, KEMURInn.DAT, the start script; no
	## start_units nor upkeep), and the player's phase goes on.
	w.mode_663a = 1
	GameAudio.mission_music(Debrief.chunk(w))     # 0x436530: the mission's tune (RULES.md 5.26)
	var rh := ResumeHooks.new()
	rh.battle = self
	var r := Title.mission_resume(w, rng, rh)
	if r in Title.BATTLE_ABORTS:
		_game_closed(r)
		return
	if r:
		_end_mission(r, true)
		return
	_resumed_phase()


func _resumed_phase() -> void:
	## the loop's top: the date window, the flyers' list, the player's phase
	w.phase = 0
	squad = Mission.player_units(w)
	sandbox = squad.is_empty()
	_begin_done()


func _game_closed(code: int) -> void:
	## 0x10000 (a save that cannot be read back, a window gone): the game itself ends
	## there; the engine says so and goes back to the title
	mission_over = true
	debrief_done = true
	if auto_react or _headless():
		say("[color=red]%s[/color]" % uif("UI_GAME_CLOSED", ["0x%X" % code]))
		return
	show_line(uif("UI_GAME_CLOSED", ["0x%X" % code]), true)
	after_lines(_to_title)


class ResumeHooks extends Title.BattleSaveHooks:
	## mission_resume's files (user://saves) and the mission's scripts
	var battle

	func read(name: String) -> Variant:
		return SaveFiles.read(name)

	func error(text: int) -> void:
		battle.say("[color=red]%s[/color]" % battle.menu_text(text))

	func load_script() -> void:
		MissionScripts.run_load(battle.w)

	func start_script() -> int:
		return MissionScripts.run_start(battle.w, battle.rng, battle.mission_hooks)


func _begin_battle() -> void:
	w.mode_663a = 1                      # game_mode_loop: DS:0x50663A = 1, then the battle (0x436530)
	GameAudio.mission_music(Debrief.chunk(w))     # 0x436530: the mission's tune (RULES.md 5.26)
	# the sortie's squad: the player's groups as the sortie screen left them; with none
	# formed (the sortie refused, or left) the stand-in squad
	squad = Mission.player_units(w)
	sandbox = squad.is_empty()
	if sandbox:
		squad = Mission.sandbox_squad(w, 4)
	# the approach (0x4403D0) needs the sortie's groups: with the stand-in squad (no group
	# formed) it is skipped, as before; with them, the game's loop runs
	mission_hooks.stub_speech_window = sandbox
	# a new mission (mission_loop 0x436690 with DS:0x50AD94 = 0): the loader's layer reset
	# (0x482910), start_units (0x437490), the turn script's stage 2, the occupancy rebuilt
	# (0x483030), the mission's start script, the player's upkeep and AP, then the turn
	# start (LAB_00436b39)
	MissionScripts.run_load(w)           # mission_loop's first call: the load script (0x51F1B8)
	w.set_ds8(0x50ADF2, 0)               # mission_loop clears the end code first
	Mission.layers_reset(w)
	Mission.start_units(w)
	if auto_react or (_headless() and not Drop.pending(w)):
		var ec := _begin_rules()
		if ec:
			_end_mission(ec)
			return
		_begin_done()
		return
	# the turn script's stage 2 (the approach's flight window and radio: 0x4403D0), the
	# start script and the first turn start wait for the player: a worker thread runs them
	busy = true
	view_w = w.duplicate_world()
	ai_thread = Thread.new()
	ai_thread.start(func():
		var ec := _begin_rules()
		call_deferred("_begin_finished", ec))


func _begin_rules() -> int:
	## mission_loop from the turn script's stage 2 to the first turn start; the end code
	## when a script set one (the mission ends), else 0
	_script_turn(2)
	if w.ds8(0x50ADF2):                  # the end code after the start script: the mission ends
		return w.ds8(0x50ADF2)
	Mission.rebuild_occupancy(w)
	MissionScripts.run_start(w, rng, mission_hooks)   # the start script (table 0x51F0F8)
	w.phase = 0
	Turn.turn_upkeep(w, rng, Turn.PHASE_PLAYER, options, panel_ds)
	Turn.refill_ap(w, Turn.PHASE_PLAYER)
	w.phase = 3
	_turn_start()
	return 0


func _begin_finished(ec := 0) -> void:
	ai_thread.wait_to_finish()
	ai_thread = null
	view_w = null
	busy = false
	if ec:
		_end_mission(ec)
		return
	_begin_done()


func _begin_done() -> void:
	# the player's phase begins: the panels' refresh (ui_refresh_panels 0x4363D0) closes the
	# flight window the approach (0x4403D0) left open (0x43F060). (Deferred: the flight
	# engine's own calls to show and update it are deferred too, and queued before this.)
	call_deferred("radar_hide")
	var landed := squad.filter(func(u): return w.active(u))
	if not landed.is_empty():
		_select(landed[0])
	if _scan_pending:
		_scan_pending = false
		await _scan_show()
	_player_phase()
	if sandbox:
		say("Turn 1. %d DoLLS dropped; %d enemy units on the map." % [squad.size(), _count_side(3)])
	else:
		say("Turn 1. %d DoLLS in the sortie, %d on the map; %d enemy units." % [squad.size(), landed.size(), _count_side(3)])


# --- the sortie screen (0x45ED60) ----------------------------------------------------

class BattleSortieHooks extends Campaign.SortieHooks:
	## The sortie screen's windows in the battle: its dialogs and refusals go to the panel
	## (MES.PCK texts). The mission's deploy hook (table 0x51EC68, called only by the sortie
	## screen, 0x460D60; MissionScripts.run_deploy): 1 passes; a refusal shows its dialog
	## (0x4DD390 with no choices: a message window, notes/shortcuts-audit.md S3).
	var battle

	func deploy() -> int:
		return MissionScripts.run_deploy(battle.w, battle.mission_hooks)

	func dialog(msg: int, arg: Array) -> int:
		## 0x4DD390 with no choices (the start check's requirement refusals): its window
		battle.sortie_dialogs.append(battle.mes(msg, [battle.sortie_arg(arg), ""]))
		return 0

	func note(code: int, who: int) -> int:
		battle.sortie_say(battle.mes(code + 0x20, [battle.group_name(who)]))
		return 0


var sortie_hooks: BattleSortieHooks
var sortie_window := true       # false: the sortie screen presses start at once (tests)
var sortie_sel := 0
var sortie_panel: Control
var hud_panel: PanelContainer        # the command bar, hidden while the sortie screen is up
var sortie_text := ""
const JOIN_MESSAGES := {1: 0x1D8, 2: 0x1D7, 3: 0x1D6, 4: 0x1D5, 5: 0x1D4, 6: 0x1D3, 7: 0x1DB, 8: 0x1DC}


class SortieDriveHooks extends Campaign.SortieHooks:
	## The roster's and the bulk menu's lists and questions answered from a queue; past its
	## end the request is recorded and cancelled (lists -2, questions 0): a dry run finds the
	## next question (as EquipDriveHooks).
	var answers: Array
	var request: Variant = null
	var notes: Array = []

	func _init(a: Array) -> void:
		answers = a.duplicate()

	func _next(req: Array, d: int) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = req
		return d

	func roster(rows: Array) -> int:
		return _next(["roster", rows.duplicate()], -2)

	func bulk(which: String, n: int) -> int:
		return _next(["bulk", which, n], -2)

	func ask(msg: int) -> int:
		return _next(["ask", msg], 0)

	func note(code: int, who: int) -> int:
		notes.append(code)
		return 0


var sortie_act: Variant = null      # ["roster"] / ["bulk", air] being answered
var sortie_answers: Array = []
var sortie_request: Variant = null
const BULK_SCOPES := [0x510474, 0x51047C, 0x510488]      # DS:0x50D6E1's list (0x462390)
const BULK_ACTIONS := [0x510494, 0x5104A0, 0x5104B4]     # DS:0x50D6ED
const BULK_POOL_ACTIONS := [0x5104C8, 0x5104D4]          # DS:0x50D6F9 (its first two)


func _sortie_press(act: Array) -> void:
	sortie_act = act
	sortie_answers = []
	sortie_text = ""
	_sortie_advance()


func _sortie_answer(a: int) -> void:
	sortie_answers.append(a)
	if sortie_act != null and sortie_act[0] == "adv":
		_adv_advance()
		return
	_sortie_advance()


func _sortie_run(world: Pd2World, hk: SortieDriveHooks) -> Variant:
	if sortie_act[0] == "roster":
		return Campaign.sortie_roster(world, hk)
	return Campaign.sortie_bulk(world, hk, sortie_act[1], sortie_sel)


func _sortie_advance() -> void:
	## dry-run the roster / bulk menu with the answers so far; a new question shows, else
	## it runs on the world (the roster rewrites the pool and the members in its order)
	var dh := SortieDriveHooks.new(sortie_answers)
	_sortie_run(w.duplicate_world(), dh)
	sortie_request = dh.request
	var lines := []
	if sortie_request == null:
		var hk := SortieDriveHooks.new(sortie_answers)
		var r: Variant = _sortie_run(w, hk)
		if r is Array and r[1] != 0x40:
			sortie_sel = r[1]                  # a member picked: its group is selected
		sortie_act = null
		for n in hk.notes:
			lines.append(mes(n))
	else:
		for n in dh.notes:
			lines.append(mes(n))
	sortie_text = "\n".join(lines)
	_sortie_draw()


func header_words(id: int) -> Array:
	## a list window's column headers (MES 0x1AF, 0x1B2, 0x1B8, 0x1CD): the words of its
	## line, or of its two lines read down (the roster's vertical headers)
	var t := GameData.base_text(campaign, id, [], mission_index).replace("\r", "\n")
	var lines := []
	for l in t.split("\n"):
		var words := []
		for x in l.split(" ", false):
			words.append(x)
		if not words.is_empty():
			lines.append(words)
	if lines.size() == 2 and lines[0].size() == lines[1].size():
		var out := []
		for i in lines[0].size():
			out.append(lines[0][i] + lines[1][i])
		return out
	return lines[0] if not lines.is_empty() else []


func roster_row_text(c: int) -> String:
	## a roster row (0x46A6D0's columns): the pilot, its state, AP, ground / air attack,
	## melee, defence, the four skills (crew +8 bits 0-3), its machine
	var q := func(f: int) -> int: return w.crew[c * 16 + f]
	var st := "!" if q.call(6) & 1 else ("?" if q.call(6) & 2 else ("*" if q.call(5) != 0xFF else "-"))
	var skills := ""
	for b in 4:
		skills += "o" if q.call(8) & (1 << b) else "."
	return "%s  %s %2d %2d %2d %2d %2d %s" % [unit_name(c), st, Flight.s8(q.call(9)), Flight.s8(q.call(0xA)),
		Flight.s8(q.call(0xB)), Flight.s8(q.call(0xC)), Flight.s8(q.call(0xD)), skills]


func list_box(parent: Control) -> VBoxContainer:
	## a scrolling column for a list window's rows
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 200)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(sc)
	var v := VBoxContainer.new()
	sc.add_child(v)
	return v


func _sortie_request_ui(box: VBoxContainer) -> void:
	## the roster's / bulk menu's open list or question
	var q := VBoxContainer.new()
	box.add_child(q)
	match sortie_request[0]:
		"ask":
			var l := Label.new()
			l.text = mes(sortie_request[1])
			q.add_child(l)
			var hb := HBoxContainer.new()
			q.add_child(hb)
			for yes in [true, false]:
				var bt := Button.new()
				bt.text = ui("UI_YES") if yes else ui("UI_NO")
				bt.pressed.connect(_sortie_answer.bind(1 if yes else 0))
				hb.add_child(bt)
		"roster":
			var heads := HBoxContainer.new()
			q.add_child(heads)
			var words := header_words(0x1CD)
			for col in 12:
				var hb := Button.new()
				hb.text = words[col] if col < words.size() else str(col)
				hb.tooltip_text = ui("UI_SORT")
				hb.pressed.connect(_sortie_answer.bind(col))
				heads.add_child(hb)
			var rows: Array = sortie_request[1]
			var lb := list_box(q)
			for i in rows.size():
				var bt := Button.new()
				bt.text = roster_row_text(rows[i])
				bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
				bt.pressed.connect(_sortie_answer.bind(12 + i))
				lb.add_child(bt)
		"bulk":
			var which: String = sortie_request[1]
			var n: int = sortie_request[2]
			var texts: Array = BULK_SCOPES if which == "scope" else (BULK_ACTIONS if n == 3 else BULK_POOL_ACTIONS)
			for i in n:
				var bt := Button.new()
				bt.text = GameData.exe_text(campaign, texts[i])
				bt.pressed.connect(_sortie_answer.bind(i))
				q.add_child(bt)
	var cb := Button.new()
	cb.text = ui("UI_CANCEL") if sortie_request[0] != "roster" else ui("UI_CLOSE")
	cb.pressed.connect(_sortie_answer.bind(-2 if sortie_request[0] != "ask" else 0))
	q.add_child(cb)


func mes(id: int, args := []) -> String:
	## a base-screen message (MES.PCK), translated and formatted
	return GameData.base_text(campaign, id, args, mission_index).replace("@", "").replace("
", "
").strip_edges()


func group_name(g: int) -> String:
	## a group's name: entry +0 of the table at DS:0x50C881 (the call signs' second part)
	return GameData.unit_name(campaign, Flight.gb(w, g, 0))


func sortie_arg(arg: Array) -> String:
	if arg.is_empty():
		return ""
	return GameData.call_sign(campaign, arg[1] + (39 if arg[0] == "name" else 0))


func sortie_say(t: String) -> void:
	sortie_text = t


var sortie_dialogs: Array = []    # 0x4DD390's message windows (no choices) to show on the sortie
var briefing_now := false         # the briefing's init runs (its 0x4DD390 windows shown at once)


# --- the briefing (0x4DD2F0) and the operation plan (0x443F60, "plan_g.pac") ------------

var brief_code := 0             # the briefing's result, for 0x416CF0's loop (Plan.pre_battle_round)
var plan_code := 0              # the plan's
var plan_window := true         # false: the plan presses done at once (tests)
var plan_panel: PanelContainer
## the plan's state between buttons: mode "page" (k), "orders" (g, the selected group;
## ask: the open list or question), "list", "maps" (i)
var plan_st := {}


func _plan() -> void:
	## The operation plan before the sortie (Plan.plan_screen's buttons): the mission's
	## pages A-D, the orders (the player's groups' name, plan type, time, target), the
	## plans' list, the area maps, done. Without a window it presses done at once.
	if auto_react or not sortie_window or not plan_window:
		plan_code = Plan.plan_screen(w, Plan.Hooks.new(), [])
		_sortie()
		return
	if hud_panel:
		hud_panel.visible = false
	plan_st = {"mode": "page", "k": 0, "g": 0, "ask": null, "i": 0, "j": 0}
	_fade_now(0)                          # 0x443F60: the window drawn black, then faded in
	_plan_view_open()
	_plan_draw()
	screen_fade(100)


var plan_view: PlanView = null


func _plan_view_open() -> void:
	## the plan's window drawn from the import (ui/plan_view.gd), scaled to the screen; its
	## regions and clicks drive the same state as the button row
	plan_view = PlanView.new()
	plan_view.battle = self
	plan_view.chunk = Debrief.chunk(w)
	plan_view.title = SaveFiles.mission_name(script_no)
	if w.pc98:
		# BRIEFn 474:8: the name DS:0x5E79 by DS:0x121 in a window at (0x38, 0xA), SMAPq
		# picture DS:0x121 - 1 at (8, 0x20); its own palette (DS:0x854C) and regions
		plan_view.chunk = w.mem8(0x50663D)
		plan_view.title = GameData.adv_mission_name(campaign, plan_view.chunk)
		plan_view.pc98 = GameData.adv_plan_palette(campaign)
	plan_view.pressed.connect(_plan_region)
	plan_view.order_pressed.connect(_plan_order_region)
	plan_view.cell_pressed.connect(_plan_cell)
	plan_view.maps_nav.connect(func(k: int):
		# 0x444500's loop: next and the one before wrap over the four maps; close
		match k:
			0:
				plan_view.maps_i = 0 if plan_view.maps_i == 3 else plan_view.maps_i + 1
			1:
				plan_view.maps_i = 3 if plan_view.maps_i == 0 else plan_view.maps_i - 1
			2:
				plan_view.maps_i = -1
				plan_st.mode = "page"
		plan_st.i = maxi(plan_view.maps_i, 0)
		plan_view.queue_redraw())
	plan_view.advanced.connect(func(): plan_st.j += 1; _plan_draw())
	var vs := get_viewport().get_visible_rect().size
	var under := ColorRect.new()          # (the screen past the 640 x 400 window, as the sortie's)
	under.color = Color.BLACK
	under.size = vs
	under.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer.add_child(under)            # (behind the plan: its redraws free its own children)
	hud_layer.add_child(plan_view)
	plan_view.tree_exiting.connect(under.queue_free)
	# (the main window's client, as win_root: the game's plan window is the whole client;
	# a scale off the pixel grid would drop the pictures' and the letters' columns)
	var sc := minf(vs.x / PlanView.W, vs.y / PlanView.H)
	plan_view.scale = Vector2(sc, sc)
	plan_view.position = Vector2.ZERO


var plan_xms_shown := ""          # the XMS line last shown (tests)


func _plan_region(i: int) -> void:
	## the screen's regions (0x438210(9), DS:0x514968): pages A-D, the orders, the plans'
	## list, done, the area maps, XMS (a note: DS:0x50CBE4 0x514A98 "XMS : USE", else
	## 0x514AA4 "XMS : unUSE")
	if plan_st.mode == "orders":
		return
	if w.pc98:
		_adv_plan_region(i)
		return
	match i:
		0, 1, 2, 3:
			plan_st.mode = "page"
			plan_st.k = i
			plan_st.j = 0
		4:
			plan_st.mode = "orders"
			plan_st.g = 0
			plan_st.ask = null
		5:
			plan_st.mode = "list"
			if plan_view:
				_plan_list_show()
				return
		6:
			_plan_done()
			return
		7:
			plan_st.mode = "maps"
			plan_st.i = 0
			if plan_view:
				plan_view.maps_i = 0
		8:
			# 0x452200(text, 0): "XMS : USE" / "XMS : unUSE", a framed line as wide as the
			# text at ((80 - (n + 2)) / 2 x 8, 0xAA), no red, until a click
			var t := plan_exe(0x514A98 if w.mem8(0x50CBE4) else 0x514AA4)
			plan_xms_shown = t
			var n := mini(GameWindow.text_cols(t), 76)
			var gw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, 1, 1)
			gw.waits = not _headless()
			var hold := Control.new()
			hold.size = Vector2(PlanView.W, PlanView.H)
			hold.mouse_filter = Control.MOUSE_FILTER_STOP
			hold.add_child(gw)
			hold.gui_input.connect(func(ev: InputEvent):
				if ev is InputEventMouseButton and ev.pressed:
					gw.outside(ev.button_index))
			plan_view.add_child(hold)
			await gw.print_text(t + "\n")
			if is_instance_valid(hold):
				hold.queue_free()
	_plan_draw()


func _plan_list_show() -> void:
	## 0x4442C0: the title DS:0x50E060 in an unframed window at (0x188, 0x18) (28 x 1, 12 px),
	## then a window at (0x188, 0x38) (28 x 11 of 16 px, flags 1, no pattern) printing each
	## listed group's MES 0xF1 + type (0x0C, then the time 0x453900(+0x1D,
	## DS:0x506651), the call signs DS:0x50C881[+0] and DS:0x50C7E5[+1], the target), each
	## clearing the window and waiting for a click
	plan_view.page_title = ""
	plan_view.lines = []
	plan_view.blink = null
	plan_view.views = []
	plan_view.queue_redraw()
	for c in plan_view.get_children():
		c.queue_free()
	var mk := func(x: int, y: int, c: int, r: int, h: int) -> GameWindow:
		var gw := GameWindow.new()
		gw.cols = c
		gw.rows = r
		gw.lh = h
		gw.framed = false
		gw.black = true
		gw.code = 0x75
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gw.position = Vector2(x, y)
		gw._layout()
		plan_view.add_child(gw)
		return gw
	var tw: GameWindow = mk.call(0x188, 0x18, 0x1C, 1, 12)
	tw.waits = false
	tw.print_text(plan_exe(0x50E060))
	var lw: GameWindow = mk.call(0x188, 0x38, 0x1C, 0xB, 16)
	lw.waits = not _headless()
	plan_view.list_win = lw
	if w.pc98:
		for text in _adv_plan_list():
			if GameWindow.translated(text):
				text = GameWindow.fit(text, 0x1C)
			await lw.print_text(text)
			if not is_instance_valid(lw):
				return
		plan_view.list_win = null
		return
	for g in Plan.list_rows(w):
		var t := Flight.gb(w, g, 0x21) & 15
		var time := Flight.s16(Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8)
		var tgt := plan_target(g)
		if Plan.kind(w, g) == 0:                  # (here wsprintfA "%d-%d", DS:0x514AB0)
			tgt = "%d-%d" % [Flight.s8(Flight.gb(w, g, 0x1A)), Flight.s8(Flight.gb(w, g, 0x1B))]
		var text := GameData.base_text(campaign, 0xF1 + t, [plan_time(time), GameData.unit_name(campaign, Flight.gb(w, g, 0)),
				GameData.call_sign(campaign, Flight.gb(w, g, 1)), tgt, 5 * Flight.s8(Flight.gb(w, g, 0x20))], mission_index)   # (its 0x0C and '@' kept)
		if GameWindow.translated(text):
			text = GameWindow.fit(text, 0x1C)
			if not text.begins_with(char(0x0C)):
				text = char(0x0C) + text        # (the translations leave out the clear the Japanese starts with)
		await lw.print_text(text)
		if not is_instance_valid(lw):
			return
	plan_view.list_win = null


func _plan_view_update() -> void:
	if plan_view == null:
		return
	if plan_st.mode != "page":
		plan_view.views = []
	if plan_st.mode != "list":
		plan_view.list_win = null
		for c in plan_view.get_children():
			c.queue_free()                    # (the plans' list's windows)
	if plan_st.mode != "maps":
		plan_view.maps_i = -1
	if plan_st.mode != "orders":
		plan_view.order_fills = []
		plan_view.cell_frame = null
		plan_view.asking_cell = false
	if plan_st.mode == "orders":
		plan_view.orders = "open"
	elif plan_view.orders == "open":
		plan_view.orders = "closed"           # plan_gc.pac put back (0x444730's end)
	if plan_st.mode == "page" and w.pc98:
		_adv_page_view()
	elif plan_st.mode == "page":
		var st := Plan.view_step(w, plan_st.k, plan_st.j)
		plan_view.page_title = plan_exe(Plan.PAGE_TITLES[plan_st.k])
		plan_view.lines = st.lines.map(func(it): return plan_line(it))
		plan_view.views = st.views
		plan_view.blink = st.blink
	else:
		plan_view.page_title = ""
		plan_view.lines = []
		plan_view.blink = null
	plan_view.queue_redraw()


func plan_exe(va: int) -> String:
	return GameData.exe_text(campaign, va).replace(char(12), "").strip_edges()


func plan_time(t: int) -> String:
	## 0x453900: "HH:MM" of (t + DS:0x506651) x 5 minutes, the hour mod 24
	var m := (t + w.clock_start()) * 5
	return "%02d:%02d" % [(m / 60) % 24, m % 60]


func plan_line(item: Array) -> String:
	## a page's line: its MES text with its arguments (a crew's given name for "crew_of")
	var args := []
	for a in item[1]:
		if a is Array and a[0] == "crew_of":
			var cn: Array = GameData.tables(campaign).crew_names
			var n := Plan.crew_name_id(w, a[1])
			args.append(cn[n][0] if n >= 0 and n < cn.size() else "")
		else:
			args.append(a)
	return mes(item[0], args)


func plan_type_name(g: int) -> String:
	var names := SaveFiles.choice_texts(Plan.TYPE_NAMES)
	var i: int = w.scenario[Plan.entry(Flight.gb(w, g, 0x21))] if w.scenario.size() > Plan.entry(Flight.gb(w, g, 0x21)) else 0
	return names[i] if i < names.size() else "#%d" % i


func plan_target(g: int) -> String:
	## the orders' target line (0x446320): a cell, a direction, a site, or none
	match Plan.kind(w, g):
		0:
			return "%2d-%2d" % [Flight.s8(Flight.gb(w, g, 0x1A)), Flight.s8(Flight.gb(w, g, 0x1B))]
		1:
			var d := SaveFiles.choice_texts(Plan.DIRECTIONS)
			var i := Flight.s8(Flight.gb(w, g, 0x1F))
			return d[i].strip_edges() if i >= 0 and i < d.size() else ""
		2, 3:
			var s := SaveFiles.choice_texts(Plan.SITE_NAMES)
			var i := Flight.s8(Flight.gb(w, g, 0x1F))
			return s[i] if i >= 0 and i < s.size() else ""
	return ""


func _plan_draw() -> void:
	_plan_view_update()
	if plan_panel:
		plan_panel.queue_free()
	plan_panel = PanelContainer.new()
	var theme := Theme.new()
	theme.default_font_size = 8
	plan_panel.theme = theme
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.97)
	bg.set_content_margin_all(8)
	plan_panel.add_theme_stylebox_override("panel", bg)
	plan_panel.position = Vector2(4, 4)
	var box := VBoxContainer.new()
	plan_panel.add_child(box)
	if plan_view == null:
		var title := Label.new()
		title.text = "%s  %s" % [ui("UI_PLAN"), SaveFiles.mission_name(script_no)]
		box.add_child(title)
	var buttons := HBoxContainer.new()            # the screen's nine regions (0x438210(9))
	box.add_child(buttons)
	buttons.visible = plan_view == null           # (the plan's window takes its own clicks)
	var orders_open: bool = plan_st.mode == "orders"
	for k in 4:
		buttons.add_child(_plan_button(plan_exe(Plan.PAGE_TITLES[k]), func(): plan_st.mode = "page"; plan_st.k = k; plan_st.j = 0, orders_open))
	buttons.add_child(_plan_button(plan_exe(Plan.ORDERS_TITLE), func(): plan_st.mode = "orders"; plan_st.g = 0; plan_st.ask = null, orders_open))
	buttons.add_child(_plan_button(plan_exe(Plan.LIST_TITLE), func(): plan_st.mode = "list", orders_open))
	buttons.add_child(_plan_button(ui("UI_PLAN_MAPS"), func(): plan_st.mode = "maps"; plan_st.i = 0, orders_open))
	var done := Button.new()
	done.text = ui("UI_PLAN_DONE")
	done.disabled = orders_open
	done.pressed.connect(_plan_done)
	buttons.add_child(done)
	match plan_st.mode:
		"page":
			if plan_view == null:
				_plan_page_ui(box)
		"orders":
			_plan_orders_ui(box)
		"list":
			if plan_view == null:
				_plan_list_ui(box)
		"maps":
			if plan_view == null:
				_plan_maps_ui(box)
	hud_layer.add_child(plan_panel)
	# the orders are the plan window's own (0x444730 / 0x446320), the objective's question
	# (0x4DD390) and the site's picker (0x446F50) too
	plan_panel.visible = plan_view == null or (plan_st.mode == "orders" and plan_st.ask != null 			and plan_st.ask[0] in ["site_none"])
	if plan_view and plan_st.mode == "orders":
		_plan_orders_view()


func _plan_button(text: String, f: Callable, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.pressed.connect(func(): f.call(); _plan_draw())
	return b


func _plan_done() -> void:
	await screen_fade(0)                  # (0x443F60's 完了: faded out)
	plan_code = 0
	plan_panel.queue_free()
	plan_panel = null
	if plan_view:
		plan_view.queue_free()
		plan_view = null
	if w.pc98:
		_adv_sortie_begin()               # (474:8 returns; 1940:40E: 615:8)
		return
	_sortie()


func _plan_page_ui(box: VBoxContainer) -> void:
	## the mission's page k (its hook in tables 0x51EAE8 .. 0x51EC08): its lines, a blank
	## line where the game waits for a click
	var v := list_box(box)
	v.custom_minimum_size = Vector2(420, 0)
	var head := Label.new()
	head.text = plan_exe(Plan.PAGE_TITLES[plan_st.k])
	v.add_child(head)
	for item in Plan.page(w, plan_st.k):
		var l := Label.new()
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(400, 0)
		l.text = "" if item[0] < 0 else plan_line(item).replace("@", "\n")
		v.add_child(l)


func _plan_list_ui(box: VBoxContainer) -> void:
	## 0x4442C0: each group's call sign, then its type's line (MES 0xF1 + t) with its time
	var v := list_box(box)
	for g in Plan.list_rows(w):
		var t := Flight.gb(w, g, 0x21) & 15
		var time := Flight.s16(Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8)
		var l := Label.new()
		l.text = "%s  %s" % [GameData.call_sign(campaign, Flight.gb(w, g, 1)), mes(0xF1 + t, [plan_time(time)])]
		v.add_child(l)


func _plan_maps_ui(box: VBoxContainer) -> void:
	## 0x444500: AMAP.pac entry DS:0x50663D * 4 - 4 + i; next / the one before wrap
	var t := _plan_tex("%s/%s/images/amap/%02d.bmp" % [GameData.ROOT, campaign, mission_index * 4 + plan_st.i])
	if t:
		var r := TextureRect.new()
		r.texture = t
		box.add_child(r)
	else:
		var l := Label.new()
		l.text = "%s %d / 4" % [ui("UI_PLAN_MAPS"), plan_st.i + 1]
		box.add_child(l)
	var row := HBoxContainer.new()
	box.add_child(row)
	row.add_child(_plan_button("<", func(): plan_st.i = 3 if plan_st.i == 0 else plan_st.i - 1))
	row.add_child(_plan_button(">", func(): plan_st.i = 0 if plan_st.i == 3 else plan_st.i + 1))
	row.add_child(_plan_button(ui("UI_BACK"), func(): plan_st.mode = "page"; plan_st.k = 0))


var _plan_texs := {}


func _plan_tex(path: String) -> Texture2D:
	if not _plan_texs.has(path):
		var img := Image.load_from_file(path) if FileAccess.file_exists(path) else null
		_plan_texs[path] = ImageTexture.create_from_image(img) if img else null
	return _plan_texs[path]


func _plan_orders_ui(box: VBoxContainer) -> void:
	## 0x444730: the selected group's orders (0x446320's lines) and its six buttons
	var g: int = plan_st.g
	var t := Flight.gb(w, g, 0x21) & 15
	var time := Flight.s16(Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8)
	var info := VBoxContainer.new()
	box.add_child(info)
	for s in [GameData.call_sign(campaign, Flight.gb(w, g, 1)) + "  " + group_name(g),
			plan_type_name(g), mes(0xC1 + t) + "  " + plan_time(time),
			mes(0xD1 + t) + "  " + plan_target(g)]:
		var l := Label.new()
		l.text = s
		info.add_child(l)
	for id in Plan.requirements(w, g):
		var l := Label.new()
		l.text = mes(id)
		info.add_child(l)
	var ex := Label.new()
	ex.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ex.custom_minimum_size = Vector2(400, 0)
	ex.text = mes(0xE1 + t).replace("@", "\n")
	info.add_child(ex)
	if plan_st.ask != null:
		_plan_ask_ui(box)
		return
	var row := HBoxContainer.new()               # regions 0x438210(6): leave, group, name, type, time, target
	box.add_child(row)
	row.add_child(_plan_button(ui("UI_PLAN_LEAVE"), _plan_leave))
	row.add_child(_plan_button(ui("UI_PLAN_GROUP"), func(): plan_st.ask = ["group", Plan.rows_groups(w)]))
	row.add_child(_plan_button(ui("UI_PLAN_NAME"), func(): plan_st.ask = ["name", range(Plan.NAMES)]))
	row.add_child(_plan_button(ui("UI_PLAN_TYPE"), func():
		var rows := Plan.rows_types(w, g)
		if not rows.is_empty():
			plan_st.ask = ["type", rows]))
	row.add_child(_plan_button(ui("UI_PLAN_TIME"), func():
		var tt := Plan.times(w, g)
		if tt[1] > 0:
			plan_st.ask = ["time", range(tt[0], tt[0] + tt[1])]))
	row.add_child(_plan_button(ui("UI_PLAN_TARGET"), _plan_target_ask))


func _plan_win(x: int, y: int, c: int, r: int, h: int, filled: bool) -> GameWindow:
	## an unframed window of the orders in the plan's window: filled with the picture
	## table's 0x9A (pattern DS:0x50D699 with the solid 0x90) or black (none given)
	var gw := GameWindow.new()
	gw.cols = c
	gw.rows = r
	gw.lh = h
	gw.framed = false
	gw.black = true
	gw.transparent = filled
	gw.code = 0x75
	gw.waits = false
	gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gw.position = Vector2(x, y)
	gw._layout()
	if filled:
		plan_view.order_fills.append(Rect2(x, y, c * 8, r * h))
	plan_view.add_child(gw)
	return gw


func _plan_orders_view() -> void:
	## 0x446320 for the group being ordered, in the plan's window: the call sign "%a08%12s"
	## (DS:0x50C7E5[+1]) at (0x188, 0xF6), the name "%a05%15s" (DS:0x50C881[+0]) at (0x1F0,
	## 0xF6), the plan type "%a05%28s" (DS:0x50C965[the entry's +0]) at (0x188, 0x106) — 12 px
	## lines on 0x9A —; the requirements (MES 0x31 + 9 t + 3 j that hold, "\n" between) at
	## (0x188, 0x154) 28 x 3 of 16 px; "%a05%19s" MES 0xC1 + t at (0x188, 0x116) and the
	## time "%5s" at (0x230, 0x116); "%a05%17s" MES 0xD1 + t at (0x188, 0x136) and the target
	## at (0x218, 0x136) ("%2d-%2d" with the cell framed on the map, the direction, the site,
	## or "%10s" of nothing); MES 0xE1 + t at (0x188, 0x38) 28 x 11 of 16 px
	for c in plan_view.get_children():
		c.queue_free()
	plan_view.order_fills = []
	plan_view.cell_frame = null
	GameWindow.bmp(GameData.ROOT + "/images/plan_g/00.bmp")        # (the pictures' table)
	plan_view.fill_col = GameWindow._pal256[0x9A] if GameWindow._pal256.size() > 0x9A else Color.BLACK     # (+0x65 = 0x90, + 10: 0x4F0A10)
	var g: int = plan_st.g
	var t := Flight.gb(w, g, 0x21) & 15
	var time := Flight.s16(Flight.gb(w, g, 0x1D) | Flight.gb(w, g, 0x1E) << 8)
	var cs := func(n: int, _wd: int) -> String: return GameData.call_sign(campaign, n)
	var mk := func(x: int, y: int, c: int, code: int, text: String, filled := true) -> void:
		# "%a05%Ns": the text padded and cut to the window's columns (format_text's %s).
		# (engine-side: a translation uses the box's whole width: its 12 px letters step 6
		# px against the 8 px columns, c * 8 / 6 of them)
		var gw: GameWindow = _plan_win(x, y, c, 1, 12, filled)
		var n := c
		if GameWindow.translated(text):
			n = c * 8 / 6
			gw.wrap_cols = n
		gw.print_text("\u0001" + char(code) + GameData.format_text("%" + str(n) + "s", [text]))
	mk.call(0x188, 0xF6, 12, 0x08, _sign_fit(Flight.gb(w, g, 1), 16))
	mk.call(0x1F0, 0xF6, 15, 0x05, _sign_fit(39 + Flight.gb(w, g, 0), 20))
	mk.call(0x188, 0x106, 28, 0x05, plan_type_name(g))
	var rq: GameWindow = _plan_win(0x188, 0x154, 28, 3, 16, false)
	var reqs := Plan.requirements(w, g)
	if w.pc98:
		# (474:CD7: texts type x 9 + i x 3 + 0x31 of the shown ones, the group window's test)
		reqs = []
		for i in 3:
			if Brief3._req_ok(w, g, t, i):
				reqs.append(t * 9 + i * 3 + 0x31)
	var rt := ""
	for i in reqs.size():
		rt += mes(reqs[i]) + ("\n" if i < 2 and i < reqs.size() - 1 else "")
	rq.print_text(rt)
	mk.call(0x188, 0x116, 19, 0x05, mes(0xC1 + t))
	mk.call(0x230, 0x116, 5, 0x75, _adv_clock(time) if w.pc98 else plan_time(time), false)
	mk.call(0x188, 0x136, 17, 0x05, mes(0xD1 + t))
	var tg := plan_target(g)
	if w.pc98:
		tg = plan_st.adv.tgt
		plan_view.cell_frame = plan_st.adv.marker
		plan_view.page_title = plan_exe(Plan.ORDERS_TITLE)     # (DS:0x62C6 at (0x188, 0x18))
	elif Plan.kind(w, g) == 0:
		tg = "%2d-%2d" % [Flight.s8(Flight.gb(w, g, 0x1A)), Flight.s8(Flight.gb(w, g, 0x1B))]
		plan_view.cell_frame = [Flight.s8(Flight.gb(w, g, 0x1A)), Flight.s8(Flight.gb(w, g, 0x1B))]
	mk.call(0x218, 0x136, 10, 0x75, tg, false)
	var ex: GameWindow = _plan_win(0x188, 0x38, 28, 11, 16, false)
	var et := GameData.base_text(campaign, 0xE1 + t, [], mission_index).replace("@", "")
	if GameWindow.translated(et):
		et = GameWindow.fit(et, 28)
	ex.print_text(et)
	if plan_st.ask == null:
		plan_view.flashed = false
	plan_view.asking_cell = plan_st.ask != null and plan_st.ask[0] == "cell"
	if plan_st.ask != null and plan_st.ask[0] == "direction":
		var dh := Control.new()
		dh.size = Vector2(PlanView.W, PlanView.H)
		dh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_plan_map_window(dh)                 # (0x444730 case 1: the map under the list)
	if plan_st.ask != null and plan_st.ask[0] == "direction_blink":
		_plan_direction_blink(plan_st.ask[1])
	if plan_st.ask != null and plan_st.ask[0] in ["group", "name", "type", "time", "direction"]:
		_plan_list_window(plan_st.ask)
	if plan_st.ask != null and plan_st.ask[0] == "objective":
		_plan_objective_window(plan_st.ask[1])
	if plan_st.ask != null and plan_st.ask[0] == "site":
		_plan_site_window(plan_st.ask)
	plan_view.queue_redraw()


func _plan_map_window(hold: Control) -> GameWindow:
	## 0x446F50 / 0x444730 case 1: a framed window (0xA8, 0x48) 18 x 18 of 8 px (flags 2)
	## cleared, mmap.pac[DS:0x50663D - 1] at (0xB0, 0x50); the camera's cell flashes on the
	## plan's map first (0x446E80)
	var mw := GameWindow.text_window(0xA8, 0x48, 0x12, 0x12, 2)
	mw.lh = 8
	mw.black = true
	mw._layout()
	mw.waits = false
	mw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# (BRIEFn 474:163 / 167B: MMAPq picture DS:0x121 - 1 at (0xB0, 0x50))
	var mi := w.mem8(0x50663D) - 1 if w.pc98 else Debrief.chunk(w) - 1
	if w.pc98:
		mw.pal16 = plan_view.pc98             # (BRIEFn's palette DS:0x854C)
	mw.blit("%s/%s/images/mmap/%02d.bmp" % [GameData.ROOT, campaign, mi], 8, 8)
	hold.add_child(mw)
	plan_view.add_child(hold)
	if not plan_view.flashed:
		plan_view.flash_camera(w.ds16(0x50AD95), w.ds16(0x50AD97))
	return mw


func _plan_blink(hold: Control, mw: GameWindow, rects: Array, then: Callable) -> void:
	## 0x445750: two rects (from (0xB0, 0x50): left, top, right, bottom inclusive) XORed in
	## colour 15 every 0x85 ms until a left or right click, then `then`
	for r in rects:
		mw.blink_rects.append([r[0] + 8, r[1] + 8, r[2] + 8, r[3] + 8])
	var t := Timer.new()
	t.wait_time = 0.133
	t.autostart = true
	t.timeout.connect(func():
		mw.blink_on = not mw.blink_on
		mw.queue_redraw())
	hold.add_child(t)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			t.stop()
			then.call()
			_plan_draw())


## 0x444730 case 1: a direction's two bars at the map's edges (0x445750's rects from (0xB0,
## 0x50)): 北 .. 北西
const DIRECTION_BARS := [[[0x24, 0, 0x47, 7], [0x48, 0, 0x6B, 7]], [[0x6C, 0, 0x8F, 7], [0x88, 8, 0x8F, 0x23]],
	[[0x88, 0x24, 0x8F, 0x47], [0x88, 0x48, 0x8F, 0x6B]], [[0x88, 0x6C, 0x8F, 0x8F], [0x6C, 0x88, 0x87, 0x8F]],
	[[0x24, 0x88, 0x47, 0x8F], [0x48, 0x88, 0x6B, 0x8F]], [[0, 0x88, 0x23, 0x8F], [0, 0x6C, 7, 0x87]],
	[[0, 0x24, 7, 0x47], [0, 0x48, 7, 0x6B]], [[0, 0, 0x23, 7], [0, 8, 7, 0x23]]]


func _plan_direction_blink(v: int) -> void:
	## the picked direction's bars blink over the map window until a click, then +0x1F is set
	var hold := Control.new()
	hold.size = Vector2(PlanView.W, PlanView.H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	var mw := _plan_map_window(hold)
	var g: int = plan_st.g
	_plan_blink(hold, mw, DIRECTION_BARS[v], func():
		Flight.setgb(w, g, 0x1F, v)
		if w.pc98:
			_adv_show(g)
		plan_st.ask = null)


func _plan_site_window(a: Array) -> void:
	## 0x446F50 (a kind 2 / 3 plan's target): a framed window (0xA8, 0x48) 18 x 18 of 8 px
	## (flags 2) cleared, mmap.pac[DS:0x50663D - 1] at (0xB0, 0x50); the group's site (+0x1F)
	## marked by a fill of colour 7 (x 2 + 0xAE, y 2 + 0x4E)-(x 2 + 0xB4, y 2 + 0x54) of its
	## (x, y) (the table's shorts); the sites' names DS:0x50E075 (those whose x is not -1) a
	## list at (0x178, 0xE0), 8 columns; a pick moves the mark and asks 0x451E30 (0x514BB8,
	## kind 0): yes sets +0x1F, no lists again; a right click leaves. The pick first blinks
	## (0x445750) until a click.
	var g: int = plan_st.g
	var base: int = a[3]
	var blinking: bool = a.size() > 4 and a[4] == "blink"
	var cur: int = a[2] if a[2] >= 0 and not blinking else Flight.s8(Flight.gb(w, g, 0x1F))
	if w.pc98 and a.size() > 5 and a[4] == "mark":
		cur = a[5]               # (474:167B: after a "no" the mark stays on the site picked)
	var hold := Control.new()
	hold.size = Vector2(PlanView.W, PlanView.H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	var mw := _plan_map_window(hold)
	if cur >= 0 and cur < 8:
		var sx := w.ds16(base + 4 * cur)
		var sy := w.ds16(base + 4 * cur + 2)
		mw._rect(sx * 2 + 0xAE - 0xA8, sy * 2 + 0x4E - 0x48, sx * 2 + 0xB4 - 0xA8, sy * 2 + 0x54 - 0x48, 0, 7, 2)
	var names := SaveFiles.choice_texts(Plan.SITE_NAMES)
	# the names' list (0x452A10 at (0x178, 0xE0), 8 columns) stays up during the pick's blink
	# and its question (0x446F50 reuses it); it answers only when neither is up
	var labels := []
	for i in a[1]:
		labels.append(names[i] if i < names.size() else "")
	var ic := 8
	for lb in labels:
		ic = maxi(ic, GameWindow.text_cols(str(lb)))
	var gw := GameWindow.select_window(0x178, 0xE0, ic, 0, 0, labels, ic, [], true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.role = "plan_site"
	hold.add_child(gw)
	if blinking or a[2] >= 0:
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if blinking:
		# 0x445750 over the picked site: (x2 - 2, y2 - 2)-(x2 + 4, y2) and (x2 - 2, y2 + 1)-(x2 +
		# 4, y2 + 4) from (0xB0, 0x50), x2 / y2 its coordinates x 2, until a click
		var x2 := w.ds16(base + 4 * a[2]) * 2
		var y2 := w.ds16(base + 4 * a[2] + 2) * 2
		_plan_blink(hold, mw, [[x2 - 2, y2 - 2, x2 + 4, y2], [x2 - 2, y2 + 1, x2 + 4, y2 + 4]], func():
			plan_st.ask = ["site", a[1], a[2], base])
		return
	if a[2] >= 0:
		# the question (0x451E30, kind 0) over the moved mark
		var l: Array = BOX_LABELS[0]
		var wins := box_windows(plan_exe(Plan.SITE_QUESTION), [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])], 0xAA)
		for wn in wins:
			hold.add_child(wn)
		wins[0].print_text(wins[0].get_meta("text"))
		hold.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed:
				wins[1].outside(ev.button_index))
		wins[1].role = "plan_site_ask"
		wins[1].chosen.connect(func(v: int):
			if v == 0:
				Flight.setgb(w, g, 0x1F, a[2])
				if w.pc98:
					_adv_show(g)
				plan_st.ask = null
			elif w.pc98:
				plan_st.ask = ["site", a[1], -1, base, "mark", a[2]]
			else:
				plan_st.ask = ["site", a[1], -1, base]
			_plan_draw())
		return
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	gw.chosen.connect(func(v: int):
		if v < 0:
			plan_st.ask = null
		else:
			plan_st.ask = ["site", a[1], a[1][v], base, "blink"]
		_plan_draw())


func _plan_objective_window(m: int) -> void:
	## 0x4DD390 for the deploy hook's message (0x444730 region 0): MES m + 0x20; 0 leaves
	## the plan, 1 stays
	var gw := objective_window(plan_view, Vector2(PlanView.W, PlanView.H), GameData.base_text(campaign, m + 0x20, [], mission_index))
	gw.role = "plan_objective"
	gw.chosen.connect(func(v: int):
		if v < 0:
			return
		plan_st.ask = null
		if v == 0:
			plan_st.mode = "page"
			plan_st.k = 0
		_plan_draw())


func _sortie_dialog_windows() -> void:
	## 0x4DD390 with no choices: a framed window at (0x98, 0x90), 40 x 5 of 12 px (flags 1),
	## the text and a '@' (DS:0x51EDFC) unless it ends with one, a click; one after another
	var texts := sortie_dialogs.duplicate()
	sortie_dialogs = []
	for t in texts:
		if sortie_panel == null or not is_instance_valid(sortie_panel):
			return
		var hold := Control.new()
		hold.size = Vector2(MAIN_W, MAIN_H)
		hold.mouse_filter = Control.MOUSE_FILTER_STOP
		var tw := GameWindow.text_window(0x98, 0x90, 0x28, 5, 1)
		tw.lh = 12
		tw._layout()
		tw.role = "sortie_dialog"
		tw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hold.add_child(tw)
		hold.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed:
				tw.outside(ev.button_index))
		sortie_panel.add_child(hold)
		var x: String = t
		if GameWindow.translated(x):
			x = GameWindow.fit(x, 0x28)
		if not x.ends_with("@"):
			x += "@"
		await tw.print_text(x)
		if is_instance_valid(hold):
			hold.queue_free()


func objective_window(parent: Control, sz: Vector2, t: String) -> GameWindow:
	## 0x4DD390: the text in a framed window ((0x24 - 4) / 2 x 8 = 0x80, 0x90) 40 x 5 of 12
	## px (flags 1), its two answers DS:0x50E06D (無視, 再考) a 4-column list at (0x80 +
	## 0x150, 0x90), no right click; the answer list returned (its hold freed on a choice)
	var hold := Control.new()
	hold.size = sz
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := GameWindow.text_window(0x80, 0x90, 0x28, 5, 1)
	tw.lh = 12
	tw._layout()
	tw.waits = not auto_react
	tw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(tw)
	var labels := SaveFiles.choice_texts(Plan.OBJECTIVE_BUTTONS)
	var ic := 4
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var gw := GameWindow.select_window(0x80 + 0x150, 0x90, ic, 0, 0, labels.slice(0, 2), ic, [], false)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			if tw._waiting:
				tw.outside(ev.button_index)
			else:
				gw.outside(ev.button_index))
	parent.add_child(hold)
	if GameWindow.translated(t):
		t = GameWindow.fit(t, 0x28)
	tw.print_text(t)
	gw.chosen.connect(func(v: int):
		if v >= 0 and is_instance_valid(hold):
			hold.queue_free())
	return gw


func _plan_list_window(a: Array) -> void:
	## 0x452A10 at the game's places in the plan's window, no header, a right click going
	## back: the groups (0x1F8, 0xE0) 12 columns ("%s%-12s%s": %a7F for 0 2 4, %aEF for 6 8 10,
	## %aCF for the others, the call sign), the names (0x148, 0xE0) 15 ("%-15s" of
	## DS:0x50C881's 34), the plan types (0x178, 0xE0) 28 ("%-28s"), the times (0x178, 0xE0)
	## 5 ("%-5s"), the directions DS:0x50E009 (0x178, 0xE0) 4
	var labels := []
	var at := Vector2i(0x178, 0xE0)
	var c := 28
	match a[0]:
		"group":
			at = Vector2i(0x1F8, 0xE0)
			c = 12
			for g in a[1]:
				var pre := 0x7F if g in [0, 2, 4] else (0xEF if g in [6, 8, 10] else 0xCF)
				labels.append("\u0001" + char(pre) + GameData.call_sign(campaign, Flight.gb(w, g, 1)) + "\u0001" + char(0x7F))
		"name":
			at = Vector2i(0x148, 0xE0)
			c = 15
			for i in a[1]:
				labels.append(GameData.unit_name(campaign, i))
		"type":
			var names := SaveFiles.choice_texts(Plan.TYPE_NAMES)
			for v in a[1]:
				var n: int = w.scenario[Plan.entry(v)] if w.scenario.size() > Plan.entry(v) else 0
				labels.append(names[n] if n < names.size() else "")
		"time":
			c = 5
			for v in a[1]:
				labels.append(plan_time(v))
		"direction":
			c = 4
			var d := SaveFiles.choice_texts(Plan.DIRECTIONS)
			for v in a[1]:
				labels.append(d[v] if v < d.size() else "")
	var ic := c
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))      # (engine-side: a longer translation widens it)
	var hold := Control.new()
	hold.size = Vector2(PlanView.W, PlanView.H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	var gw := GameWindow.select_window(at.x, at.y, ic, 0, 0, labels, ic, [], true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.role = "plan_list"
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	plan_view.add_child(hold)
	gw.chosen.connect(func(v: int):
		if v < 0:
			plan_st.ask = null
		else:
			_plan_ask_apply(a[0], a[1][v])
		_plan_draw())


func _plan_ask_apply(kind: String, row_v: int) -> void:
	## an answer of the orders' lists (0x444730), as the plain panel's buttons apply it
	var g: int = plan_st.g
	match kind:
		"group":
			if w.pc98 and row_v != g:
				_adv_show(row_v)
			plan_st.g = row_v
		"name":
			if row_v != Flight.gb(w, g, 0):
				Flight.setgb(w, g, 0, row_v)
				if w.pc98:
					_adv_show(g)
		"type":
			if row_v != Flight.gb(w, g, 0x21) & 15:
				Plan.set_type(w, g, row_v)
				if w.pc98:
					plan_st.adv.last = -1      # (474:163: a new type forgets the group drawn last)
					_adv_show(g)
		"time":
			Plan.set_time(w, g, row_v)
			if w.pc98:
				_adv_show(g)
		"direction":
			if row_v != Flight.s8(Flight.gb(w, g, 0x1F)):
				if plan_view and not auto_react and not _headless():
					plan_st.ask = ["direction_blink", row_v]     # (0x445750 first, then set)
					return
				Flight.setgb(w, g, 0x1F, row_v)
	plan_st.ask = null


func _plan_order_region(i: int) -> void:
	## 0x444730's six regions
	if plan_st.mode != "orders" or (plan_st.ask != null and plan_st.ask[0] != "cell"):
		return
	var g: int = plan_st.g
	match i:
		0:
			if w.pc98:
				_adv_plan_leave()
			else:
				_plan_leave()
		1:
			plan_st.ask = ["group", Plan.rows_groups(w)]
			if w.pc98:
				# 474:163: groups 0-22 with +2 bit 0, the odd ones below 12 left out
				var rows := []
				for h in 23:
					if Flight.gb(w, h, 2) & 1 and (h >= 12 or h % 2 == 0):
						rows.append(h)
				plan_st.ask = ["group", rows]
		2:
			plan_st.ask = ["name", range(Plan.NAMES)]
		3:
			var rows := Plan.rows_types(w, g)
			if not rows.is_empty():
				plan_st.ask = ["type", rows]
		4:
			var tt := Plan.times(w, g)
			if tt[1] > 0:
				plan_st.ask = ["time", range(tt[0], tt[0] + tt[1])]
		5:
			_plan_target_ask()
	_plan_draw()


func _plan_cell(c: Vector2i) -> void:
	## 0x4459E0: a cell of the 15 x 15 grid, not the camera point's
	if plan_st.ask == null or plan_st.ask[0] != "cell":
		return
	if w.pc98:
		# 474:A5E: the right button cancels (c -1), the left picks a cell but the block's own
		# (the view checked it); a pick forgets the group drawn last
		if c.x >= 0:
			Flight.setgb(w, plan_st.g, 0x1A, c.x)
			Flight.setgb(w, plan_st.g, 0x1B, c.y)
			plan_st.adv.last = -1
			_adv_show(plan_st.g)
		plan_st.ask = null
		_plan_draw()
		return
	if c.x < 15 and c.y < 15 and (c.x != w.ds16(0x50AD95) or c.y != w.ds16(0x50AD97)):
		Flight.setgb(w, plan_st.g, 0x1A, c.x)
		Flight.setgb(w, plan_st.g, 0x1B, c.y)
		plan_st.ask = null
		_plan_draw()


func _plan_target_ask() -> void:
	## button 5, by the plan's kind: 0 a cell of the map, 1 a direction, 2 / 3 a site
	var g: int = plan_st.g
	match Plan.kind(w, g):
		0:
			plan_st.ask = ["cell"]
		1:
			plan_st.ask = ["direction", range(8)]
		2:
			plan_st.ask = ["site", Plan.sites(w, Plan.SITES_A), -1, Plan.SITES_A]
		3:
			plan_st.ask = ["site", Plan.sites(w, Plan.SITES_B), -1, Plan.SITES_B]


func plan_choices(arr: int) -> Array:
	return SaveFiles.choice_texts(arr)


func _plan_leave() -> void:
	## button 0: the mission's objective message, if any, with 無視 (leave) / 再考 (stay)
	var m := Plan.objective(w)
	if m < 0:
		plan_st.mode = "page"
		plan_st.k = 0
	else:
		plan_st.ask = ["objective", m]


func _plan_ask_ui(box: VBoxContainer) -> void:
	var a: Array = plan_st.ask
	var g: int = plan_st.g
	var v := list_box(box)
	var close := func(): plan_st.ask = null; _plan_draw()
	match a[0]:
		"objective":
			var l := Label.new()
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(400, 0)
			l.text = mes(a[1] + 0x20).replace("@", "\n")
			v.add_child(l)
			var labels := SaveFiles.choice_texts(Plan.OBJECTIVE_BUTTONS)
			for i in 2:
				var b := Button.new()
				b.text = labels[i] if i < labels.size() else str(i)
				b.pressed.connect(func():
					plan_st.ask = null
					if i == 0:
						plan_st.mode = "page"
						plan_st.k = 0
					_plan_draw())
				v.add_child(b)
		"cell":
			var r := TextureRect.new()
			r.texture = _plan_tex("%s/%s/images/smap/%02d.bmp" % [GameData.ROOT, campaign, mission_index])
			r.custom_minimum_size = Vector2(360, 360)
			r.mouse_filter = Control.MOUSE_FILTER_STOP
			r.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					var x := int(ev.position.x) / 24
					var y := int(ev.position.y) / 24
					# 0x4459E0: a cell of the 15 x 15 grid, not the camera point's
					if x < 15 and y < 15 and (x != w.ds16(0x50AD95) or y != w.ds16(0x50AD97)):
						Flight.setgb(w, g, 0x1A, x)
						Flight.setgb(w, g, 0x1B, y)
						plan_st.ask = null
						_plan_draw())
			v.add_child(r)
		"site":
			if a[2] >= 0:                          # 0x451E30: the site question (0x514BB8)
				var q := Label.new()
				q.text = plan_exe(Plan.SITE_QUESTION)
				v.add_child(q)
				for yes in [true, false]:
					var b := Button.new()
					b.text = ui("UI_YES") if yes else ui("UI_NO")
					b.pressed.connect(func():
						if yes:
							Flight.setgb(w, g, 0x1F, a[2])
							plan_st.ask = null
						else:
							plan_st.ask = ["site", a[1], -1, a[3]]
						_plan_draw())
					v.add_child(b)
			else:
				var names := SaveFiles.choice_texts(Plan.SITE_NAMES)
				for i in a[1]:
					var b := Button.new()
					b.text = names[i] if i < names.size() else str(i)
					b.pressed.connect(func(): plan_st.ask = ["site", a[1], i, a[3]]; _plan_draw())
					v.add_child(b)
		"direction_blink":
			pass                                     # (drawn in the plan window: its bars blink)
		_:
			for i in a[1].size():
				var row_v: int = a[1][i]
				var b := Button.new()
				match a[0]:
					"group":
						b.text = "%s  %s" % [GameData.call_sign(campaign, Flight.gb(w, row_v, 1)), group_name(row_v)]
					"name":
						b.text = GameData.unit_name(campaign, row_v)
					"type":
						var names := SaveFiles.choice_texts(Plan.TYPE_NAMES)
						var n: int = w.scenario[Plan.entry(row_v)] if w.scenario.size() > Plan.entry(row_v) else 0
						b.text = names[n] if n < names.size() else "#%d" % n
					"time":
						b.text = plan_time(row_v)
					"direction":
						var d := SaveFiles.choice_texts(Plan.DIRECTIONS)
						b.text = d[row_v].strip_edges() if row_v < d.size() else str(row_v)
				b.pressed.connect(func():
					match a[0]:
						"group":
							plan_st.g = row_v
						"name":
							if row_v != Flight.gb(w, g, 0):
								Flight.setgb(w, g, 0, row_v)
						"type":
							if row_v != Flight.gb(w, g, 0x21) & 15:
								Plan.set_type(w, g, row_v)
						"time":
							Plan.set_time(w, g, row_v)
						"direction":
							if row_v != Flight.s8(Flight.gb(w, g, 0x1F)):
								Flight.setgb(w, g, 0x1F, row_v)
					plan_st.ask = null
					_plan_draw())
				v.add_child(b)
	var c := Button.new()
	c.text = ui("UI_CANCEL")
	c.pressed.connect(close)
	box.add_child(c)


func _sortie() -> void:
	## The sortie screen before the battle: the formable groups (+2 bit 0), their members
	## and the free pilots; join, drop, start (the game's checks, then "start the
	## operation?"). Without a window (auto_react, sortie_window false) it presses start once.
	sortie_hooks = BattleSortieHooks.new()
	sortie_hooks.battle = self
	if auto_react or not sortie_window:
		var res: Variant = null
		auto_sortie_log = []
		Campaign.sortie_open(w)
		var st := Campaign.sortie_state()
		for a in (_auto_sortie_actions() if auto_form else [["start"]]):   # (Campaign.sortie_screen's loop)
			if a[0] == "equip":
				_auto_equip(a)
				continue
			res = Campaign.sortie_action(w, sortie_hooks, st, a, auto_sortie_log)
			if res != null:
				break
		if res == null:
			res = Campaign.sortie_back(sortie_hooks) & 0xFFFFFFFF
		Plan.pre_battle_round(w, brief_code, plan_code, int(res))
		_begin_battle()
		return
	Campaign.sortie_open(w)
	sortie_page = 1
	sortie_pool_first = 0
	sortie_member_first = 0
	sortie_sel = 0
	for g in 20:
		if Flight.gb(w, g, 2) & 1 and (g >= 12 or g % 2 == 0):
			sortie_sel = g
			break
	_fade_now(0)                          # 0x45ED60: drawn black, then faded in
	_sortie_draw()
	screen_fade(100)


func _auto_sortie_actions() -> Array:
	## (tests, auto_form) a squad formed as a player would: several ways of forming it are
	## tried on copies of the world, the game's own check (Campaign.sortie_check, with the
	## mission's deploy hook) judging each; the first that passes is played on the screen.
	## Its ["equip", ..] steps (a machine or pockets given on the armament screen,
	## Equipment.screen: _auto_equip) come in the order the copy took them, as a join
	## refused for want of a machine and taken later shifts the pool's rows. Each way:
	## the ground groups (even, 0-11) take ground pilots (PD2: Yao, crew 1, first), at most
	## 3 a group when it flies in; a group that flies in (+3 bit 0) takes air pilots until
	## their capacity (machine +9) covers its members' needs (+0xA), a machine-10 one first
	## when its plan asks for one (kind 0); a group whose plan asks for TX48 charges (kinds
	## 1 / 4 / 7) gets them in its members' pockets (some ways arm 4 in any case, for the
	## missions' deploy checks that count them); the air groups (12-19) take one air pilot
	## each whose machine suits the group: what its plan asks for (kind 2 / 8: 7 or 12,
	## kind 3: 8), a fighter (7 or 12) in a 0x60 group and none in a 0x30 / 0x40 one (the
	## missions' deploy checks); a pilot without one gets it on the armament screen.
	## A way's optional 4th and 5th fields: full (a group takes the most the game allows: 16,
	## or 12 when it flies in, the largest carriers first) and upgrade (_auto_upgrade: each
	## ground member in the stock's best-armoured machine, its weapons fitted again).
	auto_sortie_plan = []
	# (the ways with air groups first: an escort for the transports in the approach)
	var ways := [[1, true, false], [3, true, false], [1, true, true], [3, true, true], [1, false, false],
			[3, false, false], [1, false, true], [3, false, true], [6, true, true]]
	if campaign == "dash" and script_no in [11, 12, 14, 15, 18]:
		# (the missions held against an attack, and DASH 15's long way through the enemy: as
		# many drop groups as the check takes; charges in the first, for DASH 11's bridges
		# and dam)
		ways = [[6, true, true], [3, true, true], [6, true, false], [3, true, false]] + ways
	# (every mission: every ground pilot in, the most in a group the game takes, the machines
	# with the most armour in stock and the weapons refitted; then as before. First for DASH
	# 12, 15, 16, 18; the first way the check took left PD2 2's squad at 2 of its 4 dolls,
	# and the PD2 missions were all lost with no kill)
	ways = [[6, true, true, true, true], [1, true, true, true, true], [6, true, false, true, true],
			[6, false, true, true, true], [3, true, true, false, true]] + ways
	for way in ways:
		auto_skip = {}
		while true:
			var dry := w.duplicate_world()
			Campaign.sortie_open(dry)
			var plan := _auto_plan(dry, int(way[0]), bool(way[1]), bool(way[2]), way.size() > 3 and way[3], way.size() > 4 and way[4])
			var dh := AutoSortieHooks.new()
			dh.dw = dry
			dh.battle = self
			var r: Array = Campaign.sortie_check(dry, dh)
			auto_sortie_plan.append([way + ["without %s" % str(auto_skip.keys())] if auto_skip else way, r])
			if r[0] == "start":
				return plan.acts + [["start"]]
			# (a group the check names is left out and the way tried again: one drop group
			# short of a transport took the campaign's whole squad down to three dolls)
			var bad: int = int(r[1]) if r[0] == "need" else (int(r[2]) if r[0] == "refused" and int(r[1]) in [2, 4] else -1)
			if bad == -1 or auto_skip.has(bad):
				if way == ways[-1]:
					return plan.acts + [["start"]]
				break
			auto_skip[bad] = true
	return [["start"]]


class AutoSortieHooks extends Campaign.SortieHooks:
	## the dry check's hooks: no windows; the deploy hook on the copy
	var dw: Pd2World
	var battle

	func deploy() -> int:
		return MissionScripts.run_deploy(dw, battle.mission_hooks)

	func dialog(_msg: int, _arg: Array) -> int:
		return 0

	func note(_code: int, _arg: int) -> int:
		return 0


class AutoArmHooks extends Equipment.Hooks:
	## the armament screen's pocket button: "item", then the round (once; then cancel)
	var round := 12
	var picked := false

	func pick(kind: String, entries: Array) -> int:
		if kind == "pocket":
			return entries.find("item")
		if kind == "item" and not picked:
			picked = true
			var i := entries.find(round)
			return i + 7 if i >= 0 else -2
		return -2


class AutoMachineHooks extends Equipment.Hooks:
	## the armament screen's machine button: that machine (once; then cancel)
	var machine := -1
	var picked := false

	func pick(kind: String, entries: Array) -> int:
		if kind == "machine" and not picked:
			picked = true
			var i := entries.find(machine)
			return i + 6 if i >= 0 else -2
		return -2


class AutoPickHooks extends Equipment.Hooks:
	## the armament screen's pickers answered from want (kind -> the entry; once each)
	var want := {}

	func pick(kind: String, entries: Array) -> int:
		if not want.has(kind):
			return -2
		var v: Variant = want[kind]
		want.erase(kind)
		var i := entries.find(v)
		if i < 0:
			return -2
		return i + {"slot": 0xD, "item": 7, "pocket": 0, "machine": 6}[kind]


func _auto_equip(a: Array) -> void:
	## a planner's ["equip", "machine", unit, machine], ["equip", "pockets", unit, n],
	## ["equip", "slot", unit, slot, [launcher, round]] or ["equip", "pocket", unit, pocket,
	## launcher, round] (a spare magazine)
	match str(a[1]):
		"machine":
			_auto_machine(w, int(a[2]), int(a[3]))
		"slot":
			_auto_slot(w, int(a[2]), int(a[3]), a[4])
		"pocket":
			_auto_mag(w, int(a[2]), int(a[3]), int(a[4]), int(a[5]))
		_:
			_auto_arm(w, int(a[2]), int(a[3]))


func _auto_slot(wd: Pd2World, k: int, s: int, e: Array) -> void:
	## unit k's slot s given launcher e[0] with round e[1] on the armament screen
	var hk := AutoPickHooks.new()
	hk.want = {"slot": e}
	Equipment.screen(wd, k, hk, [["slot", s], "close"])


func _auto_mag(wd: Pd2World, k: int, p: int, lid: int, a: int) -> void:
	## unit k's pocket p given a spare magazine a of launcher lid on the armament screen
	var hk := AutoPickHooks.new()
	hk.want = {"pocket": ["magazine", lid], "item": a}
	Equipment.screen(wd, k, hk, [["pocket", p], "close"])


func _auto_strike_arm(dry: Pd2World, k: int) -> Array:
	## (tests, a planner's "upgrade" way) an air pilot of a strike or artillery group
	## (types 0x30 / 0x40 / 0x50): each slot given the strongest ground weapon in stock its
	## machine takes, when better than its own: the support request (Strike.cb_slot_refused)
	## takes a slot with ground accuracy (launcher +2, or warhead 8) and ground attack; an
	## air-to-air missile or an empty slot it refuses. The steps, for the screen.
	var acts := []
	var base := Equipment.UNITS + 55 * k
	var value := func(e: Array) -> int:
		var lb := Equipment.LAUNS + 17 * int(e[0])
		var ab := Equipment.AMMOS + 12 * int(e[1])
		if dry.mem8(lb + 2) == 0 and dry.mem8(ab + 8) & 0xF != 8:
			return 0
		return dry.mem8(lb + 3) + dry.mem8(ab + 1)
	for s in 6:
		var ents := Equipment.slot_list(dry, k, s).filter(func(e: Array) -> bool:
			return dry.mem8(Equipment.STOCK_LAUN + int(e[0])) > 0 and dry.mem8(Equipment.STOCK_AMMO + int(e[1])) > 0)
		var pick: Array = []
		for e in ents:
			if value.call(e) > 0 and (pick.is_empty() or value.call(e) > value.call(pick)):
				pick = e
		if pick.is_empty():
			continue
		var lid := Flight.s8(dry.mem8(base + 0xF + 2 * s))
		var have: int = 0 if lid == -1 else value.call([lid, Flight.s8(dry.mem8(base + 0x1B + 2 * (s + 6)))])
		if value.call(pick) <= have:
			continue
		_auto_slot(dry, k, s, pick)
		if Flight.s8(dry.mem8(base + 0xF + 2 * s)) == int(pick[0]):
			acts.append(["equip", "slot", k, s, pick])
	return acts


func _auto_upgrade(dry: Pd2World, k: int) -> Array:
	## (tests, a planner's "upgrade" way) ground unit k moved into the machine of its class 0
	## list with the most ground armour (+4) in stock, when better than its own; its slots
	## fitted again (a machine change empties them: Equipment's free_all): its old weapons
	## first where a slot takes them, else the strongest in stock (launcher +3 + round +1,
	## Fire.attack_power's ground value); its pockets given spare magazines of its fitted
	## magazine launchers (launcher +9 bit 3). The steps, for the screen.
	var acts := []
	var m := Campaign._machine(dry, k)
	if m < 0 or dry.cb(k, 3) != 0 or Flight._machine_class(dry, m) != 0:
		return acts
	var arm := func(c: int) -> int: return dry.mem8(Equipment.MACHS + 31 * c + 4)
	var best := m
	# (a recon machine (+7, the recon range, 8 or more: X4R 10, X4RR 18) is kept: the
	# squad's eyes; an X4S sees 2. Its slots are still refitted)
	if dry.mem8(Equipment.MACHS + 31 * m + 7) < 8:
		for c in Equipment.machine_list(dry, k):
			if Flight._machine_class(dry, c) == 0 and dry.mem8(Equipment.STOCK_MACH + c) > 0 and arm.call(c) > arm.call(best):
				best = c
	var base := Equipment.UNITS + 55 * k
	if best != m:
		_auto_machine(dry, k, best)
		if Campaign._machine(dry, k) != best:
			return acts
		acts.append(["equip", "machine", k, best])
	# (each slot: the stock's entry with the most damage a hit against the mission's
	# computer ground units, by count (_auto_roster: the warhead's damage class for each
	# armour class, the armour, the accuracy); the fitted one kept unless one does more.
	# The attack value alone (launcher +3 + round +1) took rifles and shrapnel against
	# DASH 12's 19 M58V (4.8 a hit) with AT missiles in stock (40-49))
	var roster := _auto_roster(dry)
	var value := func(e: Array) -> float:
		return _auto_ground_value(dry, e, roster)
	for s in 6:
		var in_stock := func(e: Array) -> bool:
			return dry.mem8(Equipment.STOCK_LAUN + int(e[0])) > 0 and dry.mem8(Equipment.STOCK_AMMO + int(e[1])) > 0
		var ents := Equipment.slot_list(dry, k, s).filter(in_stock)
		var lid := Flight.s8(dry.mem8(base + 0xF + 2 * s))
		var have: float = -1.0 if lid == -1 else value.call([lid, Flight.s8(dry.mem8(base + 0x1B + 2 * (s + 6)))])
		var pick: Array = []
		for e in ents:
			if pick.is_empty() or value.call(e) > value.call(pick):
				pick = e
		if pick.is_empty() or value.call(pick) <= have:
			continue
		_auto_slot(dry, k, s, pick)
		if Flight.s8(dry.mem8(base + 0xF + 2 * s)) == int(pick[0]):
			acts.append(["equip", "slot", k, s, pick])
	if dry.campaign != 0 and script_no == 5:
		# (PD2 5 counts the helicopters too: its last slot a doll can fire (0-3) given the
		# strongest launcher against aircraft in stock (+5 accuracy, +6 and the round's +2))
		var air := func(e: Array) -> int:
			var lb := Equipment.LAUNS + 17 * int(e[0])
			return dry.mem8(lb + 5) * (dry.mem8(lb + 6) + dry.mem8(Equipment.AMMOS + 12 * int(e[1]) + 2))
		var aa: Array = []
		var at := -1
		for s in [3, 2, 1, 0]:
			for e in Equipment.slot_list(dry, k, s):
				if dry.mem8(Equipment.STOCK_LAUN + int(e[0])) > 0 and dry.mem8(Equipment.STOCK_AMMO + int(e[1])) > 0 \
						and air.call(e) > (0 if aa.is_empty() else air.call(aa)):
					aa = e
					at = s
		if at != -1:
			_auto_slot(dry, k, at, aa)
			acts.append(["equip", "slot", k, at, aa])
	var mags := []
	for s in 6:
		var l := dry.mem8(base + 0xF + 2 * s)
		if l != 0xFF and dry.mem8(Equipment.LAUNS + 17 * Flight.s8(l) + 9) & 8:
			mags.append(l)
	if mags.is_empty():
		return acts
	if dry.campaign != 0 and script_no == 5:
		# (every spare magazine against aircraft: the ground units can be met in melee)
		var up := mags.filter(func(l): return dry.mem8(Equipment.LAUNS + 17 * Flight.s8(l) + 5) > 0)
		if not up.is_empty():
			mags = up
	for p in dry.mem8(Equipment.MACHS + 31 * best + 0x17):
		var l: int = mags[p % mags.size()]
		var a := -1
		for c in Equipment.magazine_list(dry, l):
			if dry.mem8(Equipment.STOCK_AMMO + c) > 0:
				a = c
				break
		if a == -1:
			continue
		_auto_mag(dry, k, p, l, a)
		if Flight.s8(dry.mem8(base + 0x1B + 2 * p)) == a:
			acts.append(["equip", "pocket", k, p, l, a])
	return acts


func _auto_roster(dry: Pd2World) -> Array:
	## (tests) the mission's computer ground units by machine: [armour class (+0 >> 4),
	## ground armour (+4), count]
	var by := {}
	for u in range(40, mini(254, dry.n_units)):
		if dry.sb(u, 0x36) < 3 or dry.ub(u, 0) & 1 or not dry.ub(u, 0xD):
			continue
		var c := Flight.s8(dry.ub(u, 0xC))
		if c < 0 or Flight._machine_class(dry, c) != 0:
			continue
		by[c] = by.get(c, 0) + 1
	var out := []
	for c in by:
		out.append([dry.mem8(Equipment.MACHS + 31 * c) >> 4, dry.mem8(Equipment.MACHS + 31 * c + 4), by[c]])
	return out


func _auto_ground_value(dry: Pd2World, e: Array, roster: Array) -> float:
	## (tests) launcher e[0] with round e[1]: the mean damage a hit (Fire.fire_damage's
	## mean, the crew's defence left out) times the hit chance (launcher +2, at most 100),
	## summed over the roster by count; with no roster, the attack value
	var a := dry.mem8(Equipment.LAUNS + 17 * int(e[0]) + 3) + dry.mem8(Equipment.AMMOS + 12 * int(e[1]) + 1)
	if roster.is_empty():
		return float(a)
	var acc := minf(dry.mem8(Equipment.LAUNS + 17 * int(e[0]) + 2), 100.0) / 100.0
	var wh := dry.mem8(Equipment.AMMOS + 12 * int(e[1]) + 8) & 15
	var tot := 0.0
	for r in roster:
		var dc: int = Fire.DAMAGE_CLASS[r[0]][wh] if r[0] < Fire.DAMAGE_CLASS.size() else 0
		var d := 0.0
		if dc == 200:
			d = 0.75 * maxi(0, (a * (100 - r[1])) / 100 - 1)
		else:
			d = (a * (100 - r[1]) * dc) / 10000.0
		tot += d * acc * r[2]
	return tot


func _auto_machine(wd: Pd2World, k: int, m: int) -> void:
	## unit k given machine m on the armament screen
	var hk := AutoMachineHooks.new()
	hk.machine = m
	Equipment.screen(wd, k, hk, ["machine", "close"])


func _auto_arm(wd: Pd2World, k: int, pockets: int) -> void:
	## unit k's first `pockets` pockets given TX48 (round 12) on the armament screen
	for p in pockets:
		var hk := AutoArmHooks.new()
		Equipment.screen(wd, k, hk, [["pocket", p], "close"])


var auto_skip := {}                # (tests) the groups _auto_plan leaves empty


func _auto_plan(dry: Pd2World, ground_groups: int, air: bool, arm4: bool, full := false, upgrade := false) -> Dictionary:
	var st := Campaign.sortie_state()
	var log := []
	var acts := []
	var pool_of := func(pred: Callable) -> Array:
		var out := []
		for i in dry.crew_pool_n:
			var k: int = dry.ds[2 + i]
			if pred.call(k):
				out.append(i)
		return out
	var mach := func(k: int) -> int: return Campaign._machine(dry, k)
	var mrec := func(m: int, f: int) -> int: return dry.mem8(Campaign.MACHS + 31 * m + f) if m >= 0 else 0
	var join := func(g: int, pred: Callable, limit: int) -> int:
		# join pilots that pass pred while the group has fewer than limit; the pool shifts
		var n := 0
		var guard := 0
		while Flight.gb(dry, g, 5) < limit and guard < 64:
			guard += 1
			var rows: Array = pool_of.call(pred)
			if rows.is_empty():
				break
			var at: int = rows[0]
			while st.scroll > at:                   # (scrolled into the four rows shown)
				var u := ["pool_up"]
				Campaign.sortie_action(dry, sortie_hooks, st, u, log)
				acts.append(u)
			while at > st.scroll + 3:
				var d := ["pool_down"]
				var was: int = st.scroll
				Campaign.sortie_action(dry, sortie_hooks, st, d, log)
				acts.append(d)
				if st.scroll == was:
					break
			var a := ["join", at - st.scroll, dry.ds[2 + at]]     # (the pilot expected there)
			var before := dry.crew_pool_n
			Campaign.sortie_action(dry, sortie_hooks, st, a, log)
			if dry.crew_pool_n == before:
				break                                   # (refused: not played on the screen)
			acts.append(a)
			n += 1
		return n
	var formed := 0
	for g in 20:
		if not (Flight.gb(dry, g, 2) & 1) or auto_skip.has(g):
			continue
		var typ := Flight.gb(dry, g, 0x21) & 0xF
		var kinds := []
		for i in 3:
			kinds.append(Campaign._record(dry, 7 + typ * 0x1C + 7 * i))
		if g < 12:
			if g % 2 == 1 or formed >= ground_groups:
				continue
			var a := ["select", g]
			Campaign.sortie_action(dry, sortie_hooks, st, a, log)
			acts.append(a)
			var flies := Flight.gb(dry, g, 3) & 1
			var cap := 3 if flies else 4
			if full:
				# (as many as the game takes: 16 a group (0x454690), or what two transports
				# carry when it flies in (two air pilots a group; a C559 carries 6))
				cap = 12 if flies else 16
			if dry.campaign != 0 and formed == 0:
				join.call(g, func(k): return k == 1, 1)          # Yao first (PD2's check: crew 1 in a group)
			join.call(g, func(k): return dry.cb(k, 3) == 0 and mach.call(k) >= 0, cap)
			# ground pilots without a machine: a PLD (class 0) from the stock, on the armament screen
			for i in dry.crew_pool_n:
				if Flight.gb(dry, g, 5) >= cap:
					break
				var k: int = dry.ds[2 + i]
				if dry.cb(k, 3) != 0 or mach.call(k) >= 0:
					continue
				for m in Equipment.machine_list(dry, k):
					if Flight._machine_class(dry, m) == 0 and dry.mem8(Equipment.STOCK_MACH + m) > 0:
						_auto_machine(dry, k, m)
						acts.append(["equip", "machine", k, m])
						join.call(g, func(q): return q == k, Flight.gb(dry, g, 5) + 1)
						break
			if Flight.gb(dry, g, 5) == 0:
				continue
			formed += 1
			if flies:
				if 0 in kinds:
					join.call(g, func(k): return dry.cb(k, 3) == 1 and mach.call(k) == 10, Flight.gb(dry, g, 5) + 1)
				var guard := 0
				while guard < 6:
					guard += 1
					var need := 0
					var have := 0
					for i in Flight.gb(dry, g, 5):
						var m: int = Flight.gb(dry, g, 6 + i)
						if dry.cb(m, 3) == 0:
							need += mrec.call(mach.call(m), 0xA)
						else:
							have += mrec.call(mach.call(m), 9)
					if have >= need:
						break
					# (the largest carrier first: two air pilots at most a group)
					var big := 0
					for i in dry.crew_pool_n:
						var q: int = dry.ds[2 + i]
						if dry.cb(q, 3) == 1:
							big = maxi(big, mrec.call(mach.call(q), 9))
					if big > 0 and join.call(g, func(k): return dry.cb(k, 3) == 1 and mrec.call(mach.call(k), 9) == big, Flight.gb(dry, g, 5) + 1) > 0:
						continue
					if join.call(g, func(k): return dry.cb(k, 3) == 1 and mrec.call(mach.call(k), 9) > 0, Flight.gb(dry, g, 5) + 1) == 0:
						# none carries: an air pilot given a transport on the armament screen
						var done := false
						for i in dry.crew_pool_n:
							var k: int = dry.ds[2 + i]
							if dry.cb(k, 3) != 1:
								continue
							for m in Equipment.machine_list(dry, k):
								if mrec.call(m, 9) > 0 and dry.mem8(Equipment.STOCK_MACH + m) > 0:
									_auto_machine(dry, k, m)
									acts.append(["equip", "machine", k, m])
									done = join.call(g, func(q): return q == k, Flight.gb(dry, g, 5) + 1) > 0
									break
							break
						if not done:
							break
			if upgrade:
				for i in Flight.gb(dry, g, 5):
					acts.append_array(_auto_upgrade(dry, Flight.gb(dry, g, 6 + i)))
			var want := 10 if 7 in kinds else (3 if 1 in kinds else (1 if 4 in kinds else 0))
			if arm4 and formed == 1:
				want = maxi(want, 4)
			if want and dry.campaign == 0 and script_no == 17:
				want = 6                        # (three sites, a spare each)
			if want and dry.campaign != 0 and script_no == 2:
				want = 8                        # (two bridges, three charges each)
			if want:
				var left := 0
				for i in Flight.gb(dry, g, 5):
					left += int(dry.cb(Flight.gb(dry, g, 6 + i), 3) == 0)
				for i in Flight.gb(dry, g, 5):
					var m: int = Flight.gb(dry, g, 6 + i)
					if want <= 0 or dry.cb(m, 3) != 0:
						continue
					# (shared out: two dolls with PD2 10's ten charges walked 45 turns)
					var n := mini(ceili(float(want) / maxi(1, left)), mrec.call(mach.call(m), 0x17))
					left -= 1
					if n > 0:
						_auto_arm(dry, m, n)
						acts.append(["equip", "pockets", m, n])
						want -= n
		elif air:
			var hi := Flight.gb(dry, g, 0x21) & 0xF0
			var fits := func(m: int) -> bool:
				if m < 0:
					return false
				if 3 in kinds:
					return m == 8
				if 2 in kinds or 8 in kinds or hi == 0x60:
					return m in [7, 12]
				if hi == 0x30 or hi == 0x40:
					return not m in [7, 12]
				return true
			var a := ["select", g]
			Campaign.sortie_action(dry, sortie_hooks, st, a, log)
			acts.append(a)
			if join.call(g, func(k): return dry.cb(k, 3) == 1 and fits.call(mach.call(k)), 1) == 0:
				# none fits: an air pilot's machine changed on the armament screen
				for i in dry.crew_pool_n:
					var k: int = dry.ds[2 + i]
					if dry.cb(k, 3) != 1:
						continue
					var to := -1
					for m in Equipment.machine_list(dry, k):
						if fits.call(m) and dry.mem8(Equipment.STOCK_MACH + m) > 0:
							to = m
							break
					if to == -1:
						continue
					_auto_machine(dry, k, to)
					acts.append(["equip", "machine", k, to])
					join.call(g, func(q): return q == k, 1)
					break
			if upgrade and hi in [0x30, 0x40, 0x50]:
				for i in Flight.gb(dry, g, 5):
					acts.append_array(_auto_strike_arm(dry, Flight.gb(dry, g, 6 + i)))
	return {"acts": acts, "log": log}


func _sortie_draw(confirm := false) -> void:
	## the sortie screen (ui/sortie_view.gd: 0x45ED60's windows and regions); its lists,
	## questions and notes are the game's windows over it
	if sortie_panel:
		sortie_panel.queue_free()
	if hud_panel:
		hud_panel.visible = false
	sortie_panel = Control.new()
	sortie_panel.size = Vector2(MAIN_W, MAIN_H)
	sortie_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_win_root().add_child(sortie_panel)
	_holds_on_top()
	var under := ColorRect.new()          # (the screen past the 640 x 400 window)
	under.color = Color.BLACK
	under.size = Vector2(MAIN_W, 480)
	under.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(under)
	sortie_view = SortieView.make(self, GameWindow.ui_data().get("sortie_regions", []))
	sortie_view.page = sortie_page
	sortie_view.pool_first = sortie_pool_first
	sortie_view.member_first = sortie_member_first
	sortie_panel.add_child(sortie_view)
	sortie_view.refresh()
	sortie_view.pressed.connect(_sortie_region)
	if not sortie_dialogs.is_empty():
		_sortie_dialog_windows()
	if sortie_text != "":
		# a note of the start's checks / the roster / the system menu: 0x45ED60's framed
		# window (0x98, 0xB4) 40 x 2 of 12 px, then '@'
		var hold := Control.new()
		hold.size = Vector2(MAIN_W, MAIN_H)
		hold.mouse_filter = Control.MOUSE_FILTER_STOP
		sortie_panel.add_child(hold)
		var nw := GameWindow.text_window(0x98, 0xB4, 0x28, 2, 1)
		nw.lh = 12
		nw._layout()
		nw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hold.add_child(nw)
		var t := sortie_text
		if GameWindow.translated(t):
			t = GameWindow.fit(t, 0x28)
		nw.print_text(t)
		hold.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed:
				sortie_text = ""
				hold.queue_free())
	var asking := sortie_request != null or confirm or sortie_saving >= 0 or sortie_loading >= 0 or sortie_aborting
	if not asking:
		return
	if sortie_request == null:
		_sortie_question(confirm)            # (the game's windows)
	else:
		_sortie_request_win()
	return
	var plain := PanelContainer.new()
	var theme := Theme.new()
	theme.default_font_size = 8
	plain.theme = theme
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.97)
	bg.set_content_margin_all(8)
	plain.add_theme_stylebox_override("panel", bg)
	plain.position = Vector2(0x98, 0x60)
	var box := VBoxContainer.new()
	plain.add_child(box)
	var buttons := HBoxContainer.new()
	if sortie_request != null:
		_sortie_request_ui(box)
	elif confirm:
		var q := Label.new()
		q.text = mes(0x1C)
		box.add_child(q)
		for yes in [true, false]:
			var b := Button.new()
			b.text = ui("UI_YES") if yes else ui("UI_NO")
			b.pressed.connect(func():
				Campaign.sortie_start(w, yes)
				if yes:
					Plan.pre_battle_round(w, brief_code, plan_code, 0)
					sortie_panel.queue_free()
					sortie_panel = null
					hud_panel.visible = hud_bar          # (the engine's bar stays as it was: H)
					_begin_battle()
				else:
					_sortie_draw())
			buttons.add_child(b)
	elif sortie_saving >= 0:
		_sortie_save_ui(box)
	elif sortie_loading >= 0:
		_sortie_load_ui(box)
	elif sortie_aborting:
		var q := Label.new()
		q.text = mes(0x1D9)
		box.add_child(q)
		for yes in [1, 0]:
			var b := Button.new()
			b.text = ui("UI_YES") if yes else ui("UI_NO")
			b.pressed.connect(_sortie_system_run.bind(0, yes))
			buttons.add_child(b)
	box.add_child(buttons)
	var hold2 := Control.new()
	hold2.size = Vector2(MAIN_W, MAIN_H)
	hold2.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(hold2)
	hold2.add_child(plain)


func _sortie_list_win(x: int, y: int, cols: int, labels: Array, regs: Array, head: String, head_rows: int, active: bool, role: String) -> GameWindow:
	## 0x452A10 over the sortie screen (a header of 16 px, flags 1, when given)
	var ic := cols
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var gw := GameWindow.select_window(x, y, ic, head_rows if head != "" else 0, 1, labels, ic, regs, true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.role = role
	gw.waits = false
	if head != "":
		gw.print_text(head)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP if active else Control.MOUSE_FILTER_IGNORE
	if not active:
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(gw)
	if active:
		hold.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed:
				gw.outside(ev.button_index))
	sortie_panel.add_child(hold)
	return gw


static func _name_in(nm: Array, cols: int) -> String:
	## "given family" for a column of the game's width (its %-14s). Engine-side: a translated
	## name too long for it (the Japanese ones fit) gives its first word as an initial
	## ("Margaret Schneider" -> "M. Schneider"; an air wing's designation is dropped: "TFW19
	## Silver Knights" -> "Silver Knights"), so the columns after it stay under their headings;
	## still too long, it is cut.
	var g: String = str(nm[0]) if nm.size() > 0 else ""
	var f: String = str(nm[1]) if nm.size() > 1 else ""
	var full := "%s %s" % [g, f]
	if GameWindow.text_cols(full) <= cols or g == "" or f == "":
		return full if GameWindow.text_cols(full) <= cols else full.substr(0, cols)
	# an air wing's designation as its first word (TFW19 Silver Knights): the nickname alone
	var short := f if RegEx.create_from_string("[0-9]").search(g) != null else "%s. %s" % [g.substr(0, 1), f]
	return short if GameWindow.text_cols(short) <= cols else short.substr(0, cols)


func _sign_fit(n: int, letters: int) -> String:
	## a call sign or group name (DS:0x50C7E5 / 0x50C881) for a box of the game's width.
	## Engine-side: a translation too long for it takes its short form (callsigns.csv
	## "<n>.short", 12 letters at most), else it is cut. In Japanese, the game's own.
	var t := GameData.call_sign(campaign, n)
	if not GameWindow.translated(t) or GameWindow.text_cols(t) <= letters:
		return t
	var sh := GameData.call_sign_short(n)
	if sh != "" and GameWindow.text_cols(sh) <= letters:
		return sh
	return (sh if sh != "" else t).substr(0, letters)


static func _name_part(t: String, cols: int, initial: bool) -> String:
	## one name in its own column of the game's width (WMES 0x1C4's %8s %8s). Engine-side,
	## for translated names too long for it: the first name as its initial, the family name
	## cut with a dot ("Rutherford" -> "Rutherf.")
	if GameWindow.text_cols(t) <= cols or t == "":
		return t
	if initial:
		return t.substr(0, 1) + "."
	return t.substr(0, cols - 1).strip_edges() + "."


func _sortie_request_win() -> void:
	## the roster (0x46A240: 0x452A10 at (0x38, 0x80), 0x40 columns, its header MES 0x1CD two
	## lines with 12 sorting regions (x 0x80 + 0x18 i .. 0x8F + 0x18 i, y 8 .. 0x28), rows
	## 0x46A6D0: MES 0x1CC "%-14s %s %s%s%%a7F %2d " of "given family", 地 / 空 (DS:0x5171EC
	## / F0 by crew +3), %a4F (+6 bits 0 / 1) or %a7F, 不 / 負 / 未 (+5 = 0xFF) / 編, +9; then
	## +0xA .. +0xD "%2X " ("%2d " below 0); then MES 0x1CB "%s %s %s %s %-16s" of 有 / 無 by
	## +8 bits 0 .. 3 and the machine's name DS:0x50C265); the bulk menu (0x462390: the scopes
	## DS:0x50D6E1 at (0x200 - 0xD8 page, 0x8C) 10 columns, the actions DS:0x50D6ED (0x1E0 -
	## .., 0x9C) 0x12 columns or for the pool DS:0x50D6F9 (0x218 - .., 0x9C) 8 columns, the
	## scopes' list staying up) and their question 0x451E30(MES 0x1CF, kind 1)
	var dx := -0xD8 * sortie_page
	if sortie_request[0] == "adv_list":
		_adv_request_win(dx)
		return
	if sortie_request[0] == "save_ask":         # 154B:C24's FDC:4A7(text, 1)
		_sortie_box(GameData.adv_save_text(campaign, sortie_request[1]), 1, func(yes: bool): _sortie_answer(1 if yes else 0))
		return
	match sortie_request[0]:
		"ask":
			if sortie_act != null and (sortie_act[0] == "bulk" or sortie_act[0] == "adv" and sortie_act[1] in [0x32, 0x33]):
				_sortie_bulk_lists(dx, false)
			_sortie_box(mes(sortie_request[1]), 1, func(yes: bool): _sortie_answer(1 if yes else 0))
		"roster":
			var rows: Array = sortie_request[1]
			var labels := []
			var codes := GameData.tables(campaign)
			var mn: Array = codes.get("machine_names", [])
			for c in rows:
				var s6 := w.cb(c, 6)
				var st := 0x5171DC if s6 & 1 else (0x5171E0 if s6 & 2 else (0x5171E8 if w.cb(c, 5) == 0xFF else 0x5171E4))
				var cn: Array = names.crew
				var n := w.cb(c, 0)
				var nm: Array = cn[n] if n < cn.size() else ["", ""]
				var r: String = wsp(GameData.base_raw(campaign, 0x1CC, mission_index), [_name_in(nm, 14),
					GameData.exe_text(campaign, 0x5171F0 if w.cb(c, 3) else 0x5171EC), "\u0001" + char(0x4F if s6 & 3 else 0x7F),
					GameData.exe_text(campaign, st), Flight.s8(w.cb(c, 9))])
				for f in [0xA, 0xB, 0xC, 0xD]:
					var v := Flight.s8(w.cb(c, f))
					r += ("%2d " % v) if v < 0 else ("%2X " % v)
				var m := Flight.s8(w.ub(c, 0xC))
				var sk := w.cb(c, 8)
				var yn := func(bit: int) -> String: return GameData.yes_no_cell(campaign, sk & bit != 0)
				r += wsp(GameData.base_raw(campaign, 0x1CB, mission_index), [yn.call(1), yn.call(2), yn.call(4), yn.call(8),
					str(mn[m]) if m >= 0 and m < mn.size() else ""])
				labels.append(_codes(r))
			var regs := []
			for i in 12:
				regs.append([0x80 + 0x18 * i, 8, 0x8F + 0x18 * i, 0x28, 2])
			var gw := _sortie_list_win(0x38, 0x80, 0x40, labels, regs, GameData.base_raw(campaign, 0x1CD, mission_index).replace("\r", "\n"), 2, true, "sortie_roster")
			gw.chosen.connect(func(v: int): _sortie_answer(v))
		"bulk":
			_sortie_bulk_lists(dx, true)


func _sortie_bulk_lists(dx: int, active: bool) -> void:
	var scope_t := BULK_SCOPES.map(func(a): return GameData.exe_text(campaign, a))      # (DS:0x50D6E1's)
	if sortie_request[0] == "bulk" and sortie_request[1] == "scope":
		var gw := _sortie_list_win(0x200 + dx, 0x8C, 10, scope_t.slice(0, 3), [], "", 0, active, "sortie_bulk")
		gw.chosen.connect(func(v: int): _sortie_answer(v))
		return
	_sortie_list_win(0x200 + dx, 0x8C, 10, scope_t.slice(0, 3), [], "", 0, false, "sortie_bulk_scope")
	var scope: int = sortie_answers[0] if not sortie_answers.is_empty() else 0
	var pool := scope == 2
	var acts: Array = (BULK_POOL_ACTIONS if pool else BULK_ACTIONS).map(func(a): return GameData.exe_text(campaign, a))
	var n := 2 if pool else 3
	var gw := _sortie_list_win((0x218 if pool else 0x1E0) + dx, 0x9C, 8 if pool else 0x12, acts.slice(0, n), [], "", 0,
		active and sortie_request[0] == "bulk", "sortie_bulk_action")
	if active and sortie_request[0] == "bulk":
		gw.chosen.connect(func(v: int): _sortie_answer(v))


func _sortie_box(text: String, kind: int, then: Callable) -> void:
	## 0x451E30(text, kind) over the sortie screen (y 0xAA): then(true) for the first answer
	var l: Array = BOX_LABELS[kind]
	var wins := box_windows(text, [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])], 0xAA)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	for wn in wins:
		hold.add_child(wn)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			wins[1].outside(ev.button_index))
	sortie_panel.add_child(hold)
	wins[0].print_text(wins[0].get_meta("text"))
	wins[1].role = "sortie_box"
	wins[1].chosen.connect(func(v: int): then.call(v == 0))


func _sortie_question(confirm: bool) -> void:
	## 0x45ED60's questions: start 0x451E30(MES 0x1C, kind 0); abort 0x451E30(MES 0x1D9,
	## kind 1); the save's / load's lists (0x497A10 / 0x498290) and their slot line
	## (0x498070: 0x451E30 of DS:0x519EF0 "%8s %-18s %-5sを%sします", kind 1)
	if confirm:
		_sortie_box(mes(0x1C), 0, func(yes: bool):
			Campaign.sortie_start(w, yes)
			if yes:
				Plan.pre_battle_round(w, brief_code, plan_code, 0)
				await screen_fade(0)          # (0x45ED60 leaves faded out; the map's window has its own colours)
				sortie_panel.queue_free()
				sortie_panel = null
				hud_panel.visible = hud_bar
				_fade_now(100)
				_begin_battle()
			else:
				_sortie_draw())
	elif sortie_aborting:
		_sortie_box(mes(0x1D9), 1, func(yes: bool): _sortie_system_run(0, 1 if yes else 0))
	elif sortie_saving == 0x29 or sortie_loading == 0x29:
		_sortie_slot_list(sortie_saving == 0x29)
	elif sortie_saving >= 0:
		var s := sortie_saving
		_sortie_box(SaveFiles.slot_line(s, 0x519ED8).substr(4), 1, func(yes: bool):
			_sortie_system_run(1, 1 if yes else 0, s))
	elif sortie_loading >= 0:
		var s := sortie_loading
		var line: Variant = Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % s), w.mode_663a & 0xFF, true)
		if line is String:                   # a save made in a battle: 0x498070's note 0x519F0C
			sortie_loading = 0x29
			sortie_text = SaveFiles.exe(0x519F0C)
			note_box(sortie_text)
			call_deferred("_sortie_draw")
			return
		_sortie_box(SaveFiles.slot_line(s, 0x519EE8).substr(4), 1, func(yes: bool):
			if yes:
				_sortie_system_run(2, 1, s)
			else:
				sortie_loading = 0x29
				_sortie_draw())


func _sortie_slot_list(saving: bool) -> void:
	## 0x497BC0's rows: the save files PD2REC??.BIN that are the game's, by their number
	## (0x4172B0 with 0x497F40), each "%2d:%8s %-18s %-5s %02d/%02d/%02d %02d:%02d" (DS:0x519E84:
	## the number, Campaign / One Shot / Rescue, the name, the time or 編成, the file's date:
	## its DOS year + 0x50, month, day, hour, minute); for a save first DS:0x4FD030 (New File)
	## while fewer than 0x28 files (the free space aside), which takes the count + 1. 0x452A10
	## at (0x78, 0x70), 0x35 columns, a right click leaving; none (MES 10 to save, 0xD to load:
	## 0x452170) leaves too
	var nums := []
	for sl in Title.SLOTS:
		if Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % sl), 0xFF, true) is Array:
			nums.append(sl)
	var rows := []
	var picks := []
	var room := nums.size() <= 0x27
	if saving and room:
		rows.append(GameData.exe_text(campaign, 0x4FD030))
		picks.append(nums.size() + 1)
	for sl in nums:
		var line: Array = Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % sl), 0xFF, false)
		var when: String = line[2] if line[2] != null else SaveFiles.exe(Title.SLOT_SORTIE_TIME)
		var t := SaveFiles.modified_time("PD2REC%02d.BIN" % sl)
		rows.append(wsp(GameData.exe_raw(campaign, 0x519E84), [sl, SaveFiles.exe(line[0]), SaveFiles.saved_name(line[1]), when,
			int(t.get("year", 1980)) - 1980 + 0x50, int(t.get("month", 1)), int(t.get("day", 1)), int(t.get("hour", 0)), int(t.get("minute", 0))]))
		picks.append(sl)
	if rows.is_empty():
		note_box(mes(10 if saving else 0xD))
		sortie_saving = -1
		sortie_loading = -1
		call_deferred("_sortie_draw")
		return
	var ic := 0x35
	for r in rows:
		ic = maxi(ic, GameWindow.text_cols(str(r)))
	var gw := GameWindow.select_window(0x78, 0x70, ic, 0, 0, rows, ic, [], true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.role = "sortie_slots"
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	sortie_panel.add_child(hold)
	gw.chosen.connect(func(v: int):
		if v < 0:
			sortie_saving = -1
			sortie_loading = -1
		elif saving:
			sortie_saving = picks[v]
		else:
			sortie_loading = picks[v]
		_sortie_draw())


var sortie_view: SortieView = null
var sortie_page := 1             # DS:0x50D741 (1 when the screen opens)
var sortie_pool_first := 0
var sortie_member_first := 0


func _sortie_region(r: int, at: Vector2) -> void:
	## 0x45ED60's answer to region r (DS:0x515FC8)
	if w.pc98:
		_adv_region(r, at)
		return
	var g := sortie_sel
	var n: int = w.crew_pool_n
	var units := Flight.gb(w, g, 5)
	var p := sortie_page
	if r < 0x18:
		var i := sortie_pool_first + ((r / 3 + 4) & 7)
		if i >= n:
			return
		var c: int = w.ds[2 + i]
		match r % 3:
			0:
				var code := Campaign.group_join(w, g, c)
				if JOIN_MESSAGES.has(code):
					note_box(mes(JOIN_MESSAGES[code]))
				elif w.crew_pool_n <= sortie_pool_first:
					sortie_pool_first = 0
			1:
				_sortie_arm(c)
				return
			2:
				_sortie_data(c)                               # 0x46B040, the pilot's data
				return
		_sortie_draw()
		return
	if r < 0x30:
		var k := sortie_member_first + (r - 0x18) / 3
		if k >= units:
			return
		var c := Flight.gb(w, g, 6 + k)
		match (r - 0x18) % 3:
			0:
				if Campaign.sortie_drop(w, g, c) == 1:
					note_box(mes(0x1CE))
				elif Flight.gb(w, g, 5) <= sortie_member_first:
					sortie_member_first = 0
			1:
				_sortie_arm(c)
				return
			2:
				_sortie_data(c)
				return
		_sortie_draw()
		return
	match r:
		0x30:
			_sortie_lists()                              # DS:0x50D701's lists (0x462C00 ..)
		0x31:
			_sortie_press(["roster"])
		0x32, 0x33:
			_sortie_press(["bulk", r - 0x32])
		0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40, 0x41:
			var ng := r * 2 - 0x68 if r < 0x3A else r - 0x2E
			if Flight.gb(w, ng, 2) & 1:
				sortie_sel = ng
				sortie_member_first = 0
				_sortie_draw()
		0x42, 0x43, 0x44:
			if p != r - 0x42:
				sortie_page = r - 0x42
				_sortie_draw()
		0x45:
			_sortie_system_list()
		0x46:
			_sortie_back_press()
		0x47:
			sortie_text = ""
			var res := Campaign.sortie_check(w, sortie_hooks)
			_sortie_draw(res[0] == "start")
		0x48, 0x49, 0x4A:
			if p == 2:
				return
			var shown := 4 if p != 0 else 8
			if r == 0x48 and sortie_pool_first > 0:
				sortie_pool_first -= 1
			elif r == 0x49 and sortie_pool_first + shown - 1 < n - 1:
				sortie_pool_first += 1
			elif r == 0x4A and shown <= n:
				sortie_pool_first = mini((int(at.y) - 0xB4) * n / 0xA8, n - shown)
			_sortie_draw()
		0x4B, 0x4C, 0x4D:
			if p == 0:
				return
			var shown := 4 if p != 2 else 8
			if r == 0x4B and sortie_member_first > 0:
				sortie_member_first -= 1
			elif r == 0x4C and sortie_member_first + shown - 1 < units - 1:
				sortie_member_first += 1
			elif r == 0x4D and shown <= units:
				sortie_member_first = mini((int(at.y) - 0xB4) * units / 0xA8, units - shown)
			_sortie_draw()
		0x4E:
			_sortie_brief()                              # 作戦要項


func _sortie_brief() -> void:
	## region 0x4E (作戦要項): a framed window (0x98, 0x90) 40 x 5 of 16 px (flags 1): MES 0xE1
	## + t formatted with the plan type (DS:0x50C965[the entry's +0]), the group's name
	## (DS:0x50C881[+0]), its call sign (DS:0x50C7E5[+1]), the target ("%2d-%2d", the
	## direction DS:0x50E009[+0x1F] or the site DS:0x50E075[+0x1F]) and +0x20 x 5; then for
	## each requirement that holds "\n" (DS:0x51698C) and MES 0x32 + 9 t + 3 j; then '@'
	var g := sortie_sel
	var t := Flight.gb(w, g, 0x21) & 15
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(hold)
	var tw := GameWindow.text_window(0x98, 0x90, 0x28, 5, 1)
	tw.waits = not auto_react and not _headless()
	tw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(tw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			tw.outside(ev.button_index))
	var txt := ""
	if w.pc98:
		# BRIEFn 615:1DAF (Brief3.group_window): the same window and texts, with BRIEF3's
		# place string (the direction keeps its spaces) and requirement test; a kind-4 type
		# prints bytes left in its frame (stale: none here)
		var gm := {0xE1 + t: GameData.base_raw(campaign, 0xE1 + t, mission_index)}
		for i in 3:
			gm[t * 9 + i * 3 + 0x32] = GameData.base_raw(campaign, t * 9 + i * 3 + 0x32, mission_index)
		txt = "".join(Brief3.group_window(w, g, gm, SaveFiles.choice_texts(Plan.TYPE_NAMES),
			GameData.unit_name(campaign, Flight.gb(w, g, 0)), GameData.call_sign(campaign, Flight.gb(w, g, 1)),
			SaveFiles.choice_texts(Plan.DIRECTIONS), SaveFiles.choice_texts(Plan.SITE_NAMES)))
		txt = txt.trim_suffix("@")
	else:
		txt = SortieView.fmt(GameData.base_raw(campaign, 0xE1 + t, mission_index), [plan_type_name(g),
			GameData.unit_name(campaign, Flight.gb(w, g, 0)), GameData.call_sign(campaign, Flight.gb(w, g, 1)),
			plan_target(g), Flight.s8(Flight.gb(w, g, 0x20)) * 5])
		for r in Plan.requirements(w, g):
			txt += "\n" + SortieView.fmt(GameData.base_raw(campaign, int(r) + 1, mission_index), [])
	if GameWindow.translated(txt):
		txt = GameWindow.fit(txt.replace("\r", "\n"), 0x28)
	await tw.print_text(txt + "@")
	hold.queue_free()


const LIST_KINDS := [0x5104E0, 0x5104EC, 0x5104F8]      # DS:0x50D701 (機体 / 武器 / 備品一覧)


func _sortie_lists() -> void:
	## region 0x30 (一覧): 0x452A10 of DS:0x50D701 at (0x1B8 - 0xD8 page, 0x8C), 8 columns,
	## closed on a pick; then 0x462C00 (machines, DS:0x50C265, a crew's +0xC), 0x462EA0
	## (launchers, DS:0x50BDE5, the slots' +0xF + 2 k) or 0x4631B0 (rounds, DS:0x50C365, the
	## pockets' +0x1B + 2 k) over the roster's crews (0x46A6D0's filter) aboard a machine:
	## each kind held "%-18s%2d" (DS:0x5169C0) with its count (crews for a machine, slots /
	## pockets for the others), in the
	## table's order, at (0xE8, 0x60) 0x14 columns (none: MES 0x1DF / 0x1E0 / 0x1E1 by
	## 0x452170); a pick opens 0x4634C0: the crews holding it, "%-14s" of "%s %s" (given,
	## family) at (0xF8, 0x68) 0x0E columns, the kinds' list staying up; a crew picked shows
	## its data (0x46B040), a right click goes back to the kinds; a right click on the
	## kinds' list leaves
	var kinds := LIST_KINDS.map(func(a): return GameData.exe_text(campaign, a))
	var gw := _sortie_list_win(0x1B8 - 0xD8 * sortie_page, 0x8C, 8, kinds, [], "", 0, true, "sortie_lists")
	gw.chosen.connect(func(v: int):
		gw.get_parent().queue_free()
		if v >= 0:
			_sortie_list_items(v, -1))


func _sortie_list_holds(kind: int, crew: int, item: int) -> bool:
	## LAB_00462E80 / 0x463160 / 0x463470: the crew's machine is the item, or one of its six
	## slots' launchers or pockets' rounds is
	if kind == 0:
		return Flight.s8(w.ub(crew, 0xC)) == item
	for k in 6:
		if Flight.s8(w.ub(crew, (0xF if kind == 1 else 0x1B) + 2 * k)) == item:
			return true
	return false


func _sortie_list_items(kind: int, keep: int) -> void:
	var t: Dictionary = GameData.tables(campaign)
	var crews := []
	for c in Campaign.sortie_roster_rows(w):
		if Flight.s8(w.ub(c, 0xC)) != -1:
			crews.append(c)
	var size: int = [32, 96, 96][kind]
	var count := []
	count.resize(size)
	count.fill(0)
	for c in crews:
		for k in (1 if kind == 0 else 6):         # (per slot / pocket: a launcher twice counts 2)
			var it := Flight.s8(w.ub(c, [0xC, 0xF, 0x1B][kind] + 2 * k))
			if it != -1:
				count[it] += 1
	var names_t: Variant = t.get(["machine_names", "launcher_names", "ammo_names"][kind], {})
	var rows := []
	var items := []
	for it in size:
		if count[it] == 0:
			continue
		var nm := ""
		if names_t is Array:
			nm = str(names_t[it]) if it < names_t.size() else ""
		else:
			nm = str(names_t.get(str(it), ""))
		rows.append(wsp("%-18s%2d", [nm, count[it]]))
		items.append(it)
	if rows.is_empty():
		note_box(mes([0x1DF, 0x1E0, 0x1E1][kind]))
		return
	var asking := keep >= 0
	var gw := _sortie_list_win(0xE8, 0x60, 0x14, rows, [], "", 0, not asking, "sortie_list_items")
	if not asking:
		gw.chosen.connect(func(v: int):
			gw.get_parent().queue_free()
			if v >= 0:
				_sortie_list_items(kind, items[v]))
		return
	var who := []
	for c in crews:
		if _sortie_list_holds(kind, c, keep):
			who.append(c)
	var labels := []
	for c in who:
		var cn: Array = names.crew
		var n := w.cb(c, 0)
		var nm: Array = cn[n] if n < cn.size() else ["", ""]
		labels.append(wsp("%-14s", [wsp("%s %s", [nm[0], nm[1] if nm.size() > 1 else ""])]))
	var mw := _sortie_list_win(0xF8, 0x68, 0xE, labels, [], "", 0, true, "sortie_list_crews")
	mw.chosen.connect(func(v: int):
		mw.get_parent().queue_free()
		gw.get_parent().queue_free()
		if v >= 0:
			_sortie_data(who[v])
		else:
			_sortie_list_items(kind, -1))


func _sortie_data(c: int) -> void:
	## 0x46B040, a pilot's data: framed windows (flags 1, 16 px) drawn in turn, then a click
	## closes them: with a machine, for a ground one (0x4538A0 = 0) the pockets (0x46BD10:
	## (0, 0x100) 42 x 7: MES 0x1BC, then per pocket 0-5 "\n" and MES 0x1BA "%14s%4d%5d%5d%4d:
	## %1d %2d:%2d " of DS:0x50C365, +0 (signed), +1, +2, +4, +5, -(+6 & 0x1F), +7 & 0x1F, or
	## 0x1BB (none), or 0x1DD past machine +0x17); the slots (0x46B960: (0, 0xA0) 0x47 x (4 /
	## 3 / 6 by the class) + 1: MES 0x1BE, then per slot "\n" and MES 0x1BD of the launcher's
	## name DS:0x50BDE5, range, "%4d" / "%4s" ** of +2, ground attack, +5, air attack, the
	## round's +4, +5, -0x450860, +8's low 5 bits, DS:0x50CBAA[+8 >> 5], +9 & 7, ○ / × by +9
	## bit 3, "%-17s" / "%-14sx%2d" of the round; or 0x1BB); the machine (0x46B810: (0xF8, 0)
	## 18 x 6, MES 0x1BF as 0x456FD0's 0x1AD); the pilot (0x46B200: (0, 0) 29 x 9: MES 0x1C8 ..
	## 0x1C5 each with "%2x(%3d)" (0x1C9; 0x1CA "%2d" below 0) of +0xA .. +0xD and their ranks,
	## 0x1C4 / 0x1C3 / 0x1C2 / 0x1C1 the skills (+8 bits 0 / 1 / 2 / 3; 0x1C2 with the given
	## name, 0x1C1 with "%2s%-10s " of "" and the family name), 0x1C0 "%s%s" of DS:0x50C949[+0xE
	## >> 5] and DS:0x50C909[+0xE & 0x1F], the AP per turn, +9 and its rank; the face (0x4485E0)
	## at (8, 8))
	var t: Dictionary = GameData.tables(campaign)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(hold)
	var win := func(x: int, y: int, cols: int, rows: int) -> GameWindow:
		var gw := GameWindow.text_window(x, y, cols, rows, 1)
		gw.waits = false
		gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hold.add_child(gw)
		return gw
	var raw := func(id: int) -> String: return GameData.base_raw(campaign, id, mission_index)
	var an: Dictionary = t.get("ammo_names", {})
	var m := Flight.s8(w.ub(c, 0xC))
	if m != -1:
		var cls: int = Pd2World.CLASS_BY_CATEGORY[w.machine(m, 0) & 15]
		if cls == 0:
			var pw: GameWindow = win.call(0, 0x100, 0x2A, 7)
			var txt: String = raw.call(0x1BC)
			for p in 6:
				txt += "\n"
				var a := Flight.s8(w.ub(c, 0x1B + 2 * p))
				if p >= w.machine(m, 0x17):
					txt += raw.call(0x1DD)
				elif a == -1:
					txt += raw.call(0x1BB)
				else:
					txt += wsp(raw.call(0x1BA), [str(an.get(str(a), "")), Flight.s8(w.ammo(a, 0)), w.ammo(a, 1), w.ammo(a, 2),
						w.ammo(a, 4), w.ammo(a, 5), -(w.ammo(a, 6) & 0x1F), w.ammo(a, 7) & 0x1F])
			pw.print_text(txt)
		var slots: int = [4, 3, 6, 6][cls]
		var ww: GameWindow = win.call(0, 0xA0, 0x47, slots + 1)
		var ln: Dictionary = t.get("launcher_names", {})
		var types := GameData.exe_text(campaign, 0x50CBAA)
		var st: String = raw.call(0x1BE)
		for sl in slots:
			st += "\n"
			var l := Flight.s8(w.ub(c, 0xF + 2 * sl))
			if l == -1:
				st += raw.call(0x1BB)
				continue
			var a := Flight.s8(w.ub(c, 0x1B + 2 * (w.ub(c, 0x10 + 2 * sl) & 0xF)))
			var hand := w.launcher(l, 7) & 0x1F
			if hand & 0x10:
				hand -= 32
			hand += w.ammo(a, 6) & 0x1F
			var low := w.launcher(l, 8) & 0x1F
			if low & 0x10:
				low -= 32
			var a0 := Flight.s8(w.ammo(a, 0))
			var rnd: String = wsp("%-17s", [str(an.get(str(a), ""))]) if a0 < 0 else wsp("%-14sx%2d", [str(an.get(str(a), "")), a0])
			var tc := w.launcher(l, 8) >> 5
			st += wsp(raw.call(0x1BD), [str(ln.get(str(l), "")), (w.ammo(a, 3) + w.launcher(l, 4)) & 0xFF, _equip_acc(w.launcher(l, 2)),
				(w.ammo(a, 1) + w.launcher(l, 3)) & 0xFF, _equip_acc(w.launcher(l, 5)), (w.launcher(l, 6) + w.ammo(a, 2)) & 0xFF,
				w.ammo(a, 4), w.ammo(a, 5), -(hand & 0xFF), low, types.substr(tc, 1) if tc < types.length() else " ",
				w.launcher(l, 9) & 7, GameData.exe_text(campaign, 0x519810 if w.launcher(l, 9) & 8 else 0x519814), rnd])
		ww.print_text(st)
		var mw: GameWindow = win.call(0xF8, 0, 0x12, 6)
		var mn: Array = t.get("machine_names", [])
		var rr := Sight.recon_range(w, c)
		mw.print_text(SortieView.fmt(raw.call(0x1BF), [str(mn[m]) if m < mn.size() else "", w.machine(m, 4), w.machine(m, 5),
			Ai.machine_melee_of(w, c) & 0xFF, w.machine(m, 6), rr.x & 0xFF, w.machine(m, 7), rr.y & 0xFF, w.machine(m, 8)]))
	var cw: GameWindow = win.call(0, 0, 0x1D, 9)
	var ct := ""
	var lv := [[0x1C8, 0xA, 1], [0x1C7, 0xB, 2], [0x1C6, 0xC, 3], [0x1C5, 0xD, 4]]
	for e in lv:
		var v := Flight.s8(w.cb(c, e[1]))
		ct += raw.call(e[0]) + SortieView.fmt(raw.call(0x1CA if v < 0 else 0x1C9), [v, MachineStatus._rank(w, c, e[1], e[2]) & 0xFF])
	var yn := func(bit: int) -> String: return GameData.exe_text(campaign, 0x50CBB3 if w.cb(c, 8) & bit else 0x50CBB6)
	var cn: Array = names.crew
	var nn := w.cb(c, 0)
	var nm: Array = cn[nn] if nn < cn.size() else ["", ""]
	ct += SortieView.fmt(raw.call(0x1C4), [yn.call(1)]) + SortieView.fmt(raw.call(0x1C3), [yn.call(2)])
	ct += SortieView.fmt(raw.call(0x1C2), [str(nm[0]), yn.call(4)])
	ct += SortieView.fmt(raw.call(0x1C1), [wsp("%2s%-10s ", ["", str(nm[1]) if nm.size() > 1 else ""]), yn.call(8)])
	var e_ := w.cb(c, 0xE)
	var br: Array = t.get("branches", [])
	var rk: Array = t.get("ranks", [])
	var rec := Flight.s8(w.cb(c, 0xF))
	var ap_rank := 1 if rec < 0 else Flight.s8((w.mem8(0x50CC11 + Flight.s8(w.cb(c, 9))) - w.mem8(0x506B34 + 13 * rec)) & 0xFF)
	ct += SortieView.fmt(raw.call(0x1C0), [str(br[e_ >> 5]) + str(rk[e_ & 0x1F] if (e_ & 0x1F) < rk.size() else ""),
		Move.max_ap(w, c) & 0xFF, Flight.s8(w.cb(c, 9)), ap_rank & 0xFF])
	cw.print_text(ct)
	cw.blit("%s/images/face/%02d.bmp" % [GameData.ROOT, Flight.s8(w.cb(c, 1))], 8, 8)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			hold.queue_free())


func _sortie_arm(c: int) -> void:
	## sub-region 1 of a card: the armament screen 0x454E60, the player's pilots only (crew
	## +2: the line DS:0x516728)
	if w.cb(c, 2) != 0:
		note_box(GameData.exe_text(campaign, 0x516728))
		return
	await screen_fade(0)                  # 0x45ED60 fades out, 0x454E60 draws and fades in
	_equip_begin(c)
	screen_fade(100)


func _sortie_system_list() -> void:
	## region 0x45: 0x452A10 of DS:0x50D70D (作戦中止, ＳＡＶＥ, ＬＯＡＤ) at (0x1B2 - 0xD8
	## page, 0x13A), 8 columns, a right click going back
	var sys := SaveFiles.choice_texts(0x50D70D)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	var labels := []
	var ic := 8
	for i in 3:
		labels.append(sys[i] if sys.size() > i else "")
		ic = maxi(ic, GameWindow.text_cols(labels[i]))
	var gw := GameWindow.select_window(0x1B2 - 0xD8 * sortie_page, 0x13A, ic, 0, 0, labels, ic, [], true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.role = "sortie_system"
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	sortie_panel.add_child(hold)
	gw.chosen.connect(func(v: int):
		hold.queue_free()
		if v >= 0:
			_sortie_system_press(v))


var sortie_saving := -1          # the sortie's save: 0x29 the slot list open, else the slot asked
var sortie_loading := -1         # the sortie's load: 0x29 the slot list open, else the slot asked
var sortie_aborting := false     # "abort the operation?" (MES 0x1D9) asked
var mission_record := PackedByteArray()     # the mission's SCN_MIS record (the briefing's, again in the loop)
var pre_battle_rounds := 0                  # 0x416CF0's rounds: briefing, plan, sortie


class SortieSystemHooks extends BattleSortieHooks:
	## Region 0x45's entries once the player has answered their windows (Campaign.
	## sortie_system): the list's entry, the abort question's answer, the save's slot and
	## answer (Title.save_game: PD2RECnn.BIN), the load's slot (Title.load_pick with rescue:
	## 0x4983A0, its confirm the slot line 0x498070 with 1); the files in user://saves.
	var entry := -2
	var answer := 0
	var pick := 0x29
	var notes: Array = []

	func system() -> int:
		return entry

	func ask(_msg: int) -> int:
		return answer

	func save_game(w: Pd2World) -> int:
		var wr := SaveFiles.Writer.new()
		wr.pick = pick
		wr.answer = answer
		var r := Title.save_game(w, wr)
		notes.append_array(wr.notes)
		return r

	func load_game(w: Pd2World) -> int:
		var lh := SortieLoadHooks.new()
		lh.chosen = pick
		lh.mode = w.mode_663a & 0xFF
		var r := Title.load_pick(w, lh, true)
		notes.append_array(lh.notes)
		return r

	func write(name: String, data: PackedByteArray) -> int:
		return 1 if SaveFiles.write(name, data) else 0

	func read(name: String) -> Variant:
		return SaveFiles.read(name)

	func campaign_set(w: Pd2World) -> void:
		var t := GameData.tables("pd2" if w.campaign else "dash")
		w.records = Pd2World.new(t.machines, t.launchers, t.ammo, PackedByteArray(), 1).records


class SortieLoadHooks extends Title.Hooks:
	## 0x4983A0's windows: the slot the player picked (then none), 0x498070 with 1 (its
	## question answered yes when the list was picked; another mode's save: the note
	## 0x519F0C and 0, back to the list, which then has nothing), the notes collected
	var chosen := 0x29
	var mode := 0
	var notes: Array = []

	func slot() -> int:
		var s := chosen
		chosen = 0x29
		return s

	func confirm(s: int) -> int:
		var line: Variant = Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % s), mode, true)
		if line is String:
			notes.append(0x519F0C)
			return 0
		return 1

	func box(text: Variant) -> int:
		notes.append(text)
		return 0

	func save_file(s: int) -> Variant:
		return SaveFiles.read("PD2REC%02d.BIN" % s)


func _sortie_system_press(entry: int) -> void:
	sortie_text = ""
	match entry:
		0:
			sortie_aborting = true
		1:
			sortie_saving = 0x29
		2:
			sortie_loading = 0x29
	_sortie_draw()


func _sortie_system_run(entry: int, answer: int, pick := 0x29) -> void:
	## Campaign.sortie_system with the player's answers; a result ends the screen
	var hk := SortieSystemHooks.new()
	hk.battle = self
	hk.entry = entry
	hk.answer = answer
	hk.pick = pick
	w.set_ds16(0x50AD90, rng.state)            # random()'s word goes into the save
	var r: Variant = Campaign.sortie_system(w, hk)
	rng.state = w.ds16(0x50AD90) & 0xFFFF      # (a load: the save's)
	sortie_text = "\n".join(hk.notes.map(func(t): return mes(int(t)) if int(t) < 0x500000 else SaveFiles.exe(int(t))))
	sortie_saving = -1
	sortie_loading = -1
	sortie_aborting = false
	if r == null:
		_sortie_draw()
		return
	_sortie_end(int(r))


func _sortie_back_press() -> void:
	_sortie_end(Campaign.sortie_back(sortie_hooks))


func _sortie_end(result: int) -> void:
	## the sortie's result into 0x416CF0's loop (Plan.pre_battle_round): 0 goes round again
	## (the briefing, the plan, the sortie), 0x80 the battle, the rest leave for the title
	if result >= 0x80000000:
		result -= 0x100000000
	var code: Array = Plan.pre_battle_round(w, brief_code, plan_code, result)
	if sortie_panel:
		sortie_panel.queue_free()
		sortie_panel = null
	if code[0] == 0:
		_pre_battle_again()
		return
	if code[0] == 0x80:
		# (the sortie's 3: a load that changed DS:0x50663A; savedata.tmp written, then the
		# battle on that save, as the title's bit 0x80)
		_reload_from_save(true)
		return
	say(uif("UI_SORTIE_LEFT", ["0x%X" % code[0]]))
	mission_over = true
	get_tree().change_scene_to_file("res://ui/boot.tscn")


func _pre_battle_again() -> void:
	## 0x416CF0's loop goes round: the briefing (0x4DD2F0, the mission's init) and the plan,
	## then the sortie again; a load of another mission's save gives that mission's scene
	if Debrief.chunk(w) - 1 != mission_index or ("pd2" if w.campaign else "dash") != campaign:
		_reload_from_save(false)
		return
	brief_code = Plan.briefing(w, mission_record, mission_hooks)
	pre_battle_rounds += 1
	_plan()


func _reload_from_save(resume: bool) -> void:
	var b: Node = load("res://ui/battle.tscn").instantiate()
	b.campaign = "pd2" if w.campaign else "dash"
	b.mission_index = Debrief.chunk(w) - 1
	b.title_carry = {"image": Debrief.save_image(w), "script": w.script_no, "stash": w.stash,
		"loop": not resume, "resume": resume}
	b.auto_react = auto_react
	b.auto_form = auto_form
	b.sortie_window = sortie_window
	b.plan_window = plan_window
	get_tree().root.add_child(b)
	get_tree().current_scene = b
	queue_free()


func _sortie_save_ui(box: VBoxContainer) -> void:
	## The sortie's save (0x497F60): the slot list (0x497A10), then the slot's line and the
	## overwrite question (0x498070 with 0); Title.sortie_save writes PD2RECnn.BIN,
	## KEMURInn.DAT and MEMBERnn.DAT to user://saves.
	if sortie_saving == 0x29:
		var v := list_box(box)
		for sl in Title.SLOTS:
			var b := Button.new()
			b.text = SaveFiles.slot_line(sl, 0x519ED8)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(func(): sortie_saving = sl; _sortie_draw())
			v.add_child(b)
		var c := Button.new()
		c.text = ui("UI_CANCEL")
		c.pressed.connect(func(): sortie_saving = -1; _sortie_draw())
		box.add_child(c)
		return
	var q := Label.new()
	q.text = SaveFiles.slot_line(sortie_saving, 0x519ED8)
	box.add_child(q)
	var row := HBoxContainer.new()
	box.add_child(row)
	for yes in [1, 0]:
		var b := Button.new()
		b.text = ui("UI_YES") if yes else ui("UI_NO")
		b.pressed.connect(_sortie_system_run.bind(1, yes, sortie_saving))
		row.add_child(b)


func _sortie_load_ui(box: VBoxContainer) -> void:
	## The sortie's load (0x4983A0): the slot list (0x498290: the saves there are), then
	## the slot's line and the load question (0x498070 with 1)
	if sortie_loading == 0x29:
		var v := list_box(box)
		for sl in Title.SLOTS:
			if not Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % sl), 0xFF, true) is Array:
				continue
			var b := Button.new()
			b.text = SaveFiles.slot_line(sl, 0x519EE8)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(func(): sortie_loading = sl; _sortie_draw())
			v.add_child(b)
		var c := Button.new()
		c.text = ui("UI_CANCEL")
		c.pressed.connect(func(): sortie_loading = -1; _sortie_draw())
		box.add_child(c)
		return
	var line: Variant = Title.slot_line(SaveFiles.read("PD2REC%02d.BIN" % sortie_loading), w.mode_663a & 0xFF, true)
	if line is String:                       # a save made in a battle: 0x498070's note 0x519F0C
		sortie_text = SaveFiles.exe(0x519F0C)
		sortie_loading = 0x29
		call_deferred("_sortie_draw")
		return
	var q := Label.new()
	q.text = SaveFiles.slot_line(sortie_loading, 0x519EE8)
	box.add_child(q)
	var row := HBoxContainer.new()
	box.add_child(row)
	for yes in [1, 0]:
		var b := Button.new()
		b.text = ui("UI_YES") if yes else ui("UI_NO")
		b.pressed.connect(func():
			if yes:
				_sortie_system_run(2, 1, sortie_loading)
			else:
				sortie_loading = 0x29
				_sortie_draw())
		row.add_child(b)


# --- the armament screen (0x454E60) ---------------------------------------------------

## BRIEFn's armament screen 9D4:0 (Brief3.equipment_screen) in the Plus Dash screen's
## frames (EquipView): the screen runs from the world it opened on with the buttons and
## answers so far (as _adv_advance); a run that leaves a list or question unanswered shows
## it, one whose buttons run out keeps the screen open, else it closed.
var adv_arm := {}

class AdvArmHooks extends Brief3.ArmHooks:
	var answers: Array
	var request: Variant = null
	var shown: Array = ["", []]
	var layout := 0
	var open := false

	func _init(a: Array) -> void:
		answers = a.duplicate()

	func list(n: int, headers: int) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = ["list", shown[0], shown[1], n, headers]
		return -2

	func ask(msg: int, default: int) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = ["ask", msg, default]
		return 0

	func showing(kind: String, data: Array) -> void:
		if kind == "layout":
			layout = data[0]
		else:
			shown = [kind, data]

	func ran_out() -> void:
		open = true


func _adv_arm_begin(k: int) -> void:
	equip_info = 0                     # (9D4:109: the pilot's window first)
	adv_arm = {"k": k, "w0": w.duplicate_world(), "buttons": [], "answers": [], "log": 0, "button": null}
	equip_request = null
	equip_text = ""
	_adv_arm_run(null)


func _adv_arm_run(b: Variant) -> void:
	## replay the screen with the buttons so far (+ b being answered) on its opening world
	var buttons: Array = adv_arm.buttons + ([b] if b != null else [])
	var wr: Pd2World = adv_arm.w0.duplicate_world()
	var hk := AdvArmHooks.new(adv_arm.answers)
	var log := Brief3.equipment_screen(wr, adv_arm.k, hk, buttons)
	equip_request = hk.request
	if equip_request != null:
		_equip_draw()
		return
	w = wr
	adv_arm.buttons = buttons
	adv_arm.button = null
	adv_arm.layout = hk.layout
	var lines := []
	for i in range(adv_arm.log, log.size()):
		var e: Array = log[i]
		if e[0] == "text" and i + 1 < log.size() and log[i + 1][0] == "box":
			lines.append(mes(int(e[1])))
	adv_arm.log = log.size()
	equip_text = "\n".join(lines)
	if w.fault != "":
		equip_text += "\n" + w.fault
	if hk.open and w.fault == "":
		equip_sess = {"k": adv_arm.k, "layout": hk.layout, "adv": true}
		_equip_draw()
		return
	for l in lines:
		note_box(l)
	adv_arm = {}
	equip_sess = {}
	equip_text = ""
	await screen_fade(0)
	_sortie_draw()
	screen_fade(100)


func _adv_arm_press(b: int) -> void:
	adv_arm.button = b
	_adv_arm_run(b)


func _adv_arm_answer(a: int) -> void:
	adv_arm.answers.append(a)
	_adv_arm_run(adv_arm.button)


func _adv_arm_request() -> void:
	## the open list or question in Pd2.exe's windows at BRIEF3's places (FDC:A86 at the
	## same places, columns and headers as 0x452A10's): the rows Brief3's row builders
	## (9D4:196F / 1F4E / 27B0), the headers MES 0x1AF / 0x1B2 / 0x1B8
	if equip_request[0] == "ask":                # FDC:4A7(text, kind): kind 1 実行 / 中止, 0 了解 / 中止
		var l: Array = BOX_LABELS[int(equip_request[2])]
		var wins := box_windows(mes(int(equip_request[1])), [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])], 0xAA)
		var hold := Control.new()
		hold.size = Vector2(MAIN_W, MAIN_H)
		hold.mouse_filter = Control.MOUSE_FILTER_STOP
		for wn in wins:
			hold.add_child(wn)
		hold.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed:
				wins[1].outside(ev.button_index))
		sortie_panel.add_child(hold)
		wins[0].print_text(wins[0].get_meta("text"))
		wins[1].role = "equip_ask"
		wins[1].chosen.connect(func(v: int): _adv_arm_answer(1 if v == 0 else 0))
		return
	var kind: String = equip_request[1]
	var data: Array = equip_request[2]
	var nm := GameData.adv_brief_names(campaign)
	var k: int = adv_arm.k
	var labels := []
	match kind:
		"machine":
			var all := Brief3.machine_rows(w, k, nm)
			var order := Equipment.machine_list(w, k)
			for e in data[0]:
				labels.append(_adv_row(all[order.find(e)]))
			var regs := _equip_head_regions([[0x90, 0xAF], [0xB8, 0xD7], [0xE0, 0xFF], [0x108, 0x127], [0x138, 0x167], [0x178, 0x187]])
			var gw := _equip_list(0x78, 0x80, 0x31, labels, regs, mes_raw_line(0x1AF), "equip_machine")
			gw.chosen.connect(func(v: int): _adv_arm_answer(v))
		"slot":
			var s: int = data[1]
			var all := Brief3.slot_rows(w, k, s, nm, GameData.base_raw(campaign, 0x1B5, mission_index),
				[0x5156C0, 0x5158A8, 0x5158AC].map(func(a): return GameData.exe_text(campaign, a)))
			var order := Brief3.slot_list(w, k, s)
			var first := 1 if not data[0].is_empty() and data[0][0] is String else 0
			for e in data[0]:
				if e is String:
					labels.append(_adv_row(all[0]))
				else:
					var j := -1
					for i in order.size():
						if order[i][0] == e[0] and order[i][1] == e[1]:
							j = i
							break
					labels.append(_adv_row(all[first + j]))
			var regs := _equip_head_regions([[0x70, 0x8F], [0x98, 0xB7], [0xC0, 0xCF], [0xD8, 0xF7], [0x100, 0x10F],
				[0x118, 0x137], [0x140, 0x157], [0x160, 0x16F], [0x178, 0x187], [400, 0x19F], [0x1A8, 0x1B7], [0x1C0, 0x247], [0x250, 0x25F]])
			var gw := _equip_list(0, 0x80, 0x4B, labels, regs, mes_raw_line(0x1B2), "equip_slot")
			gw.chosen.connect(func(v: int): _adv_arm_answer(v))
		"item":
			for r in Brief3.item_rows(w, data[0], nm, GameData.base_raw(campaign, 0x1B7, mission_index)):
				labels.append(_adv_row(r))
			var regs := _equip_head_regions([[0x80, 0x9F], [0xA8, 0xC7], [0xD0, 0xEF], [0xF8, 0x117], [0x120, 0x137], [0x140, 0x14F], [0x158, 0x167]])
			var gw := _equip_list(0x90, 0x80, 0x2C, labels, regs, mes_raw_line(0x1B8), "equip_item")
			gw.chosen.connect(func(v: int): _adv_arm_answer(v))
		"pocket":                                # 9D4:8E9: MES 0x1A6 of "" (DS:0x5E31), 0x1A7, 0x1A8 of each launcher's name
			if data[0]:
				labels.append(_adv_row(Brief3.c_sprintf(GameData.base_raw(campaign, 0x1A6, mission_index), [""])))
			labels.append(_adv_row(GameData.base_raw(campaign, 0x1A7, mission_index)))
			for l in data[1]:
				labels.append(_adv_row(Brief3.c_sprintf(GameData.base_raw(campaign, 0x1A8, mission_index), [Brief3._nm(nm, int(l))])))
			var gw := _equip_list(0xC8, 0x80, 0x1C, labels, [], "", "equip_pocket")
			gw.chosen.connect(func(v: int): _adv_arm_answer(v))
		_:                                       # (the template menu 36A4: not read yet)
			note_box(ui("UI_ADV_NOT_YET"))
			_adv_arm_answer.call_deferred(-2)


func mes_raw_line(id: int) -> String:
	## a header message as the list prints it (its colour codes kept)
	return _adv_row(GameData.base_raw(campaign, id, mission_index))


static func _adv_row(t: String) -> String:
	## BRIEFn's window printer codes "%aHH" as the port's windows take them (wsp's)
	var out := ""
	var i := 0
	while i < t.length():
		if t[i] == "%" and i + 3 < t.length() and t[i + 1] == "a":
			out += "\u0001" + char(("0x" + t.substr(i + 2, 2)).hex_to_int())
			i += 4
			continue
		out += t[i]
		i += 1
	return out


class EquipDriveHooks extends Equipment.Hooks:
	## Answers the screen's lists and questions from a queue; past its end it records the
	## request and cancels (lists -2, questions 0): a dry run finds the next question.
	var answers: Array
	var request: Variant = null
	var notes: Array = []

	func _init(a: Array) -> void:
		answers = a.duplicate()

	func pick(kind: String, entries: Array) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = ["pick", kind, entries]
		return -2

	func ask(msg: int) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = ["ask", msg]
		return 0

	func note(msg: int) -> int:
		notes.append(msg)
		return 0


var equip_sess: Dictionary = {}
var equip_button: Variant = null     # the button being answered
var equip_answers: Array = []
var equip_request: Variant = null
var equip_text := ""
const PICK_OFFSET := {"machine": 6, "slot": 0xD, "item": 7, "pocket": 0, "menu": 0, "register": 0,
		"recall": 0, "copy": 0}
const PICK_HEADERS := {"machine": 0x1AF, "slot": 0x1B2, "item": 0x1B8}   # the pickers' column headers
const TEMPLATE_LABELS := {"save": 0x51571C, "load": 0x51572C, "copy": 0x51573C, "new": 0x515B90,
		"all": 0x515B18, "machine+weapons": 0x515B44, "weapons": 0x515B64, "items": 0x515B7C}
const TEMPLATE_TITLES := {"menu": 0, "register": 0x515BA8, "recall": 0x515C0C, "copy": 0x515CAC}


func _equip_begin(k: int) -> void:
	# reg_unit.dat is read each time the screen opens (0x454E60): the player's, else as shipped
	var path := "user://%s/reg_unit.dat" % campaign
	w.reg_unit = Equipment.load_reg_unit(campaign) if FileAccess.file_exists(path) else GameData.reg_unit_shipped(campaign)
	if w.reg_unit.size() != Equipment.REG_SIZE:
		w.reg_unit = Equipment.reg_unit_blank()
	equip_sess = Equipment.open(w, k)
	equip_info = 0
	equip_button = null
	equip_text = ""
	_equip_draw()


func _equip_press(b: Variant) -> void:
	equip_preview = ""
	equip_button = b
	equip_answers = []
	equip_text = ""
	_equip_advance()


func _equip_answer(a: int) -> void:
	equip_answers.append(a)
	_equip_advance()


func _equip_advance() -> void:
	## dry-run the button with the answers so far; a new question shows, else it runs
	var dry := w.duplicate_world()
	var ds := equip_sess.duplicate(true)
	var dh := EquipDriveHooks.new(equip_answers)
	Equipment.step(dry, ds, dh, equip_button)
	equip_request = dh.request
	if equip_request == null:
		var hk := EquipDriveHooks.new(equip_answers)
		Equipment.step(w, equip_sess, hk, equip_button)
		equip_button = null
		if w.has_meta("reg_unit_written"):           # a register: the file is written (0x45CCE0)
			w.remove_meta("reg_unit_written")
			Equipment.save_reg_unit(campaign, w.reg_unit)
		var lines := []
		for n in hk.notes:
			lines.append(equip_note(n))
		equip_text = "\n".join(lines)
		if equip_sess.done:
			await screen_fade(0)              # (0x454E60 leaves faded out; the sortie fades in again)
			equip_sess = {}
			_sortie_draw()
			screen_fade(100)
			return
	else:
		var lines := []
		for n in dh.notes:
			lines.append(equip_note(n))
		equip_text = "\n".join(lines)
	_equip_draw()


## the armament screen's notes shown by 0x452200 with its red flag 0 (the debug menu's
## 0x459AA2, the template menu's 登録完了 at 0x45C1F7 / 0x45C43B); the others are 0x452170
const EQUIP_PLAIN_NOTES := [0x5159DC, 0x515BD0, 0x515BC4]


func equip_note(id: int) -> String:
	## a note's text, "\u0002" first when it is not red (note_box)
	return ("\u0002" if id in EQUIP_PLAIN_NOTES else "") + equip_msg(id)


func equip_msg(id: int) -> String:
	## the armament screen's texts: MES.PCK's, or Pd2.exe's own (the template menu's)
	return GameData.exe_text(campaign, id) if id >= 0x500000 else mes(id)


func _name_of(table: String, id: int) -> String:
	var t: Dictionary = GameData.tables(campaign).get(table, {})
	return str(t.get(str(id), "#%d" % id))


func _equip_entry_text(kind: String, e: Variant) -> String:
	if kind in ["menu", "register", "recall", "copy"]:
		var t: String = e
		if TEMPLATE_LABELS.has(t):
			return GameData.exe_text(campaign, TEMPLATE_LABELS[t])
		if t.begins_with("reg"):
			return GameData.exe_text(campaign, 0x515B9C, [int(t.substr(3))])
		if t.begins_with("crew"):
			var c := int(t.substr(4))
			var m := Flight.s8(w.ub(c, 0xC))
			var mn: Array = names.machine
			return "%s  %s" % [unit_name(c), mn[m] if m >= 0 and m < mn.size() else "-"]
		return t
	if e is String:
		return ui("UI_REMOVE") if e == "remove" else ui("UI_ITEM")
	match kind:
		"machine":
			var mn: Array = names.machine
			return "%s (%s)" % [mn[e] if e < mn.size() else "#%d" % e, ui("UI_STOCK") % w.mem8(Equipment.STOCK_MACH + e)]
		"slot":
			return "%s / %s (%s, %s)" % [_name_of("launcher_names", e[0]), _name_of("ammo_names", e[1]),
				ui("UI_STOCK") % w.mem8(Equipment.STOCK_LAUN + e[0]), ui("UI_STOCK") % w.mem8(Equipment.STOCK_AMMO + e[1])]
		"pocket":
			return ui("UI_MAGAZINE") % _name_of("launcher_names", Flight.s8(e[1]))
		_:
			return "%s (%s)" % [_name_of("ammo_names", e), ui("UI_STOCK") % w.mem8(Equipment.STOCK_AMMO + e)]


var equip_view: EquipView = null
var equip_cursor := Vector2(0x80, 0x90)   # the right click's place (the template menu's windows)
var equip_info := 0               # DS:0x523E74: the pilot's window (0) or the machine's (1)


func _equip_draw() -> void:
	## the armament screen (ui/equip_view.gd: 0x454E60's pictures, windows and regions); its
	## lists, questions and notes (0x452170) are the game's windows over it
	if sortie_panel:
		sortie_panel.queue_free()
	sortie_panel = Control.new()
	sortie_panel.size = Vector2(MAIN_W, MAIN_H)
	sortie_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_win_root().add_child(sortie_panel)
	_holds_on_top()
	var under := ColorRect.new()          # (the screen past the 640 x 400 window)
	under.color = Color.BLACK
	under.size = Vector2(MAIN_W, 480)
	under.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(under)
	var k: int = equip_sess.k
	equip_view = EquipView.make(self)
	equip_view.k = k
	equip_view.layout = int(equip_sess.get("layout", 0))
	equip_view.info = equip_info
	equip_view.right_cancel = true
	sortie_panel.add_child(equip_view)
	equip_view.refresh()
	equip_view.pressed.connect(_equip_region)
	equip_view.chosen.connect(func(v: int):
		if v == -2 and equip_request == null and adv_arm.is_empty():
			equip_cursor = equip_view.last
			_equip_press("menu"))
	if equip_text != "":
		for l in equip_text.split("\n"):
			if l.begins_with("\u0002"):
				note_box(l.substr(1), false)
			else:
				note_box(l)
		equip_text = ""
	if equip_request == null:
		return
	if equip_sess.get("adv", false) or not adv_arm.is_empty():
		_adv_arm_request()
		return
	if equip_request[0] == "ask":
		_equip_ask(equip_request[1])
		return
	match equip_request[1]:
		"machine":
			_equip_machine_list(equip_request[2])
			return
		"slot":
			_equip_slot_list(equip_request[2])
			return
		"item":
			_equip_item_list(equip_request[2])
			return
		"pocket":
			_equip_pocket_list(equip_request[2])
			return
		"menu", "register", "recall", "copy":
			_equip_template_list(equip_request[1], equip_request[2])
			return
	var plain := PanelContainer.new()
	var theme := Theme.new()
	theme.default_font_size = 8
	plain.theme = theme
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.97)
	bg.set_content_margin_all(8)
	plain.add_theme_stylebox_override("panel", bg)
	plain.position = Vector2(0xC8, 0x40)
	var q := VBoxContainer.new()
	plain.add_child(q)
	if equip_request[0] == "ask":
		var l := Label.new()
		l.text = equip_msg(equip_request[1])
		q.add_child(l)
		var hb := HBoxContainer.new()
		q.add_child(hb)
		for yes in [true, false]:
			var bt := Button.new()
			bt.text = ui("UI_YES") if yes else ui("UI_NO")
			bt.pressed.connect(_equip_answer.bind(1 if yes else 0))
			hb.add_child(bt)
	else:
		var kind: String = equip_request[1]
		var ents: Array = equip_request[2]
		if TEMPLATE_TITLES.get(kind, 0):
			var tl := Label.new()
			tl.text = GameData.exe_text(campaign, TEMPLATE_TITLES[kind])
			q.add_child(tl)
		if PICK_HEADERS.has(kind):                # the column headers sort the list
			var heads := HBoxContainer.new()
			q.add_child(heads)
			var words := header_words(PICK_HEADERS[kind])
			for col in PICK_OFFSET[kind]:
				var hb := Button.new()
				hb.text = words[col] if col < words.size() else str(col)
				hb.tooltip_text = ui("UI_SORT")
				hb.pressed.connect(_equip_answer.bind(col))
				heads.add_child(hb)
		var lb := list_box(q) if ents.size() > 6 else q
		for j in ents.size():
			var bt := Button.new()
			bt.text = _equip_entry_text(kind, ents[j])
			bt.pressed.connect(_equip_answer.bind(PICK_OFFSET[kind] + j))
			lb.add_child(bt)
		var cb := Button.new()
		cb.text = ui("UI_CANCEL")
		cb.pressed.connect(_equip_answer.bind(-2))
		q.add_child(cb)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	sortie_panel.add_child(hold)
	hold.add_child(plain)


func _equip_machine_list(ents: Array) -> void:
	## 0x457380: 0x452A10 at (0x78, 0x80), 0x31 columns, its header MES 0x1AF (one line of
	## 16 px, flags 1) with six sorting regions (x 0x90-0xAF, 0xB8-0xD7, 0xE0-0xFF,
	## 0x108-0x127, 0x138-0x167, 0x178-0x187; y 8-0x17), a right click cancelling; the rows
	## (0x457870): a ground pilot's "%s%-17s%4d %4d %4d %2d:%1d %2d0%%(%2d) %2d" with %a4F
	## (DS:0x50CBD6) for a machine out of stock, else %a7F (DS:0x50CBDB); an air pilot's
	## without the colour: the name DS:0x50C265, machine +4, +5, +6, +7, +8, +0x18, crew +9 x
	## +0x18 / 10, the stock. Its answers are Equipment's (0-5 sort, 6 + row, -2).
	var k: int = equip_sess.k
	var mn: Array = GameData.tables(campaign).get("machine_names", [])
	var labels := []
	for e in ents:
		if not e is int:
			labels.append(_equip_entry_text("machine", e))
			continue
		var m: int = e
		var stock := w.mem8(Equipment.STOCK_MACH + m)
		var pre := "" if w.cb(k, 3) != 0 else "\u0001" + char(0x4F if stock == 0 else 0x7F)
		var nm := str(mn[m]) if m < mn.size() else ""
		labels.append(pre + GameData.format_text("%17s", [nm]) + "%4d %4d %4d %2d:%1d %2d0%%(%2d) %2d" % [
			w.machine(m, 4), w.machine(m, 5), w.machine(m, 6), w.machine(m, 7), w.machine(m, 8), w.machine(m, 0x18),
			Flight.s8(w.cb(k, 9)) * w.machine(m, 0x18) / 10, stock])
	var regs := []
	for r in [[0x90, 0xAF], [0xB8, 0xD7], [0xE0, 0xFF], [0x108, 0x127], [0x138, 0x167], [0x178, 0x187]]:
		regs.append([r[0], 8, r[1], 0x17, 2])
	var ic := 0x31
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(l))           # (engine-side: a longer translation widens it)
	var gw := GameWindow.select_window(0x78, 0x80, ic, 1, 1, labels, ic, regs, true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	gw.role = "equip_machine"
	gw.pal16 = equip_view.palette16() if equip_view else []
	gw.waits = false
	gw.print_text(GameData.base_text(campaign, 0x1AF, [], mission_index))
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	sortie_panel.add_child(hold)
	gw.chosen.connect(func(v: int): _equip_answer(v))


static func wsp(t: String, args: Array) -> String:
	## wsprintfA as the armament screen's lists build their rows: %[-][width] s / d / u / c, a
	## string's width in Shift-JIS bytes (format_text's count), right-justified unless '-';
	## %% a percent sign; %aHH (no wsprintf meaning: its rows are printed through
	## format_text by the list, 0x40C090) kept as the colour code
	var out := ""
	var ai := 0
	var i := 0
	while i < t.length():
		var c := t[i]
		if c != "%" or i + 1 >= t.length():
			out += c
			i += 1
			continue
		i += 1
		if t[i] == "%":
			out += "%"
			i += 1
			continue
		if t[i] == "a" and i + 2 < t.length():
			out += "\u0001" + char(("0x" + t.substr(i + 1, 2)).hex_to_int())
			i += 3
			continue
		var left := false
		if t[i] == "-":
			left = true
			i += 1
		var wd := ""
		while i < t.length() and t[i] >= "0" and t[i] <= "9":
			wd += t[i]
			i += 1
		if i >= t.length():
			break
		var k := t[i]
		i += 1
		var a: Variant = args[ai] if ai < args.size() else 0
		ai += 1
		var v := ""
		match k:
			"s":
				v = str(a)
			"d":
				v = str(int(a))
			"u":
				v = str(int(a) & 0xFFFFFFFF)
			"c":
				v = str(a) if a is String else char(int(a))
			_:
				ai -= 1
				v = k
		var n := 0
		var j := 0
		while j < v.length():
			if v[j] == "\u0001":
				n += 4                               # (a colour code: wsprintf counts "%aHH", 4 bytes)
				j += 2
				continue
			n += 1 if GameData._single_byte(v.unicode_at(j)) else 2
			j += 1
		var pad := " ".repeat(maxi(0, int(wd) - n)) if wd != "" else ""
		out += (v + pad) if left else (pad + v)
	return out


func _equip_list(x: int, y: int, cols: int, labels: Array, regs: Array, head: String, role: String) -> GameWindow:
	## 0x452A10 over the armament screen: a header window (one line of 16 px, flags 1) when
	## head is given, its regions (sorting), the rows; a right click cancels (-2). Engine-side
	## fit: rows wider than the columns (translations) widen it.
	var ic := cols
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var gw := GameWindow.select_window(x, y, ic, 1 if head != "" else 0, 1, labels, ic, regs, true)
	gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	if x + gw.size.x > MAIN_W:
		gw.position.x = maxi(0, MAIN_W - int(gw.size.x)) & ~7
	gw.role = role
	gw.pal16 = equip_view.palette16() if equip_view else []
	gw.waits = false
	if head != "":
		gw.print_text(head)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	sortie_panel.add_child(hold)
	return gw


func _equip_head_regions(xs: Array) -> Array:
	var regs := []
	for r in xs:
		regs.append([r[0], 8, r[1], 0x17, 2])
	return regs


func _equip_acc(v: int) -> String:
	## wsprintf "%4d" of an accuracy, or "%4s" of "**" (DS:0x50CBE1) for 0xFF
	return wsp("%4s", [GameData.exe_text(campaign, 0x50CBE1)]) if v == 0xFF else wsp("%4d", [v])


func _equip_slot_list(ents: Array) -> void:
	## 0x457C80: 0x452A10 at (0, 0x80), 0x4B columns, header MES 0x1B2 with 13 sorting
	## regions (y 8-0x17: x 0x70-0x8F, 0x98-0xB7, 0xC0-0xCF, 0xD8-0xF7, 0x100-0x10F,
	## 0x118-0x137, 0x140-0x157, 0x160-0x16F, 0x178-0x187, 400-0x19F, 0x1A8-0x1B7,
	## 0x1C0-0x247, 0x250-0x25F); rows 0x4582D0: a slot holding a launcher first "%30s%-46s"
	## of %a7F and 武器をはずす (DS:0x5156C0); then MES 0x1B5 by wsprintf: %a4F when the
	## launcher's or the round's stock is 0 (else %a7F), the launcher's name DS:0x50BDE5,
	## range (0x4508D0), the ground accuracy (+2), ground attack (0x450940), air accuracy
	## (+5), air attack (0x4509B0), the round's +4 : +5, -(0x450860) : launcher +8's low 5
	## bits, DS:0x50CBAA[+8 >> 5] and +9 & 7, the launcher's stock, ○ / × (DS:0x5158A8 /
	## AC by +9 bit 3), the round ("%-20s" of its name when its +0 is negative, "%-14sx%2d"
	## with +0 when the launcher takes one round, else "%-14sx%2d %2d" with its stock)
	var t: Dictionary = GameData.tables(campaign)
	var ln: Dictionary = t.get("launcher_names", {})
	var an: Dictionary = t.get("ammo_names", {})
	var row := GameData.base_raw(campaign, 0x1B5, mission_index)
	var labels := []
	for e in ents:
		if e is String:
			labels.append(wsp("%30s%-46s", ["\u0001" + char(0x7F), GameData.exe_text(campaign, 0x5156C0)]))
			continue
		var l: int = e[0]
		var a: int = e[1]
		var ls := w.mem8(Equipment.STOCK_LAUN + l)
		var as_ := w.mem8(Equipment.STOCK_AMMO + a)
		var low := w.launcher(l, 8) & 0x1F
		if low & 0x10:
			low -= 32
		var hand := (w.launcher(l, 7) & 0x1F)
		if hand & 0x10:
			hand -= 32
		hand += w.ammo(a, 6) & 0x1F
		var types := GameData.exe_text(campaign, 0x50CBAA)
		var tc := w.launcher(l, 8) >> 5
		var a0 := Flight.s8(w.ammo(a, 0))
		var rnd := ""
		if a0 < 0:
			rnd = wsp("%-20s", [str(an.get(str(a), ""))])
		elif Flight.s8(w.launcher(l, 0xB)) == -1:
			rnd = wsp("%-14sx%2d", [str(an.get(str(a), "")), a0])
		else:
			rnd = wsp("%-14sx%2d %2d", [str(an.get(str(a), "")), a0, as_])
		labels.append(wsp(row, ["\u0001" + char(0x4F if ls == 0 or as_ == 0 else 0x7F),
			str(ln.get(str(l), "")), (w.ammo(a, 3) + w.launcher(l, 4)) & 0xFF, _equip_acc(w.launcher(l, 2)),
			(w.ammo(a, 1) + w.launcher(l, 3)) & 0xFF, _equip_acc(w.launcher(l, 5)), (w.launcher(l, 6) + w.ammo(a, 2)) & 0xFF,
			w.ammo(a, 4), w.ammo(a, 5), -(hand & 0xFF), low, types.substr(tc, 1) if tc < types.length() else " ",
			w.launcher(l, 9) & 7, ls, GameData.exe_text(campaign, 0x5158A8 if w.launcher(l, 9) & 8 else 0x5158AC), rnd]))
	var regs := _equip_head_regions([[0x70, 0x8F], [0x98, 0xB7], [0xC0, 0xCF], [0xD8, 0xF7], [0x100, 0x10F],
		[0x118, 0x137], [0x140, 0x157], [0x160, 0x16F], [0x178, 0x187], [400, 0x19F], [0x1A8, 0x1B7], [0x1C0, 0x247], [0x250, 0x25F]])
	var gw := _equip_list(0, 0x80, 0x4B, labels, regs, GameData.base_text(campaign, 0x1B2, [], mission_index), "equip_slot")
	gw.chosen.connect(func(v: int): _equip_answer(v))


func _equip_item_list(ents: Array) -> void:
	## 0x458E40 (the items 0x458B80, a launcher's magazines 0x459230): 0x452A10 at (0x90,
	## 0x80), 0x2C columns, header MES 0x1B8 with 7 sorting regions (y 8-0x17: x 0x80-0x9F,
	## 0xA8-0xC7, 0xD0-0xEF, 0xF8-0x117, 0x120-0x137, 0x140-0x14F, 0x158-0x167); rows
	## 0x458CD0: MES 0x1B7 of %a4F (stock 0) / %a7F, the round's name DS:0x50C365, +0
	## (signed), +1, +2, +4, +5, -(+6 & 0x1F), +7 & 0x1F, the stock
	var an: Dictionary = GameData.tables(campaign).get("ammo_names", {})
	var row := GameData.base_raw(campaign, 0x1B7, mission_index)
	var labels := []
	for e in ents:
		if e is String:
			labels.append(_equip_entry_text("item", e))
			continue
		var a: int = e
		var st := w.mem8(Equipment.STOCK_AMMO + a)
		labels.append(wsp(row, ["\u0001" + char(0x4F if st == 0 else 0x7F), str(an.get(str(a), "")),
			Flight.s8(w.ammo(a, 0)), w.ammo(a, 1), w.ammo(a, 2), w.ammo(a, 4), w.ammo(a, 5), -(w.ammo(a, 6) & 0x1F),
			w.ammo(a, 7) & 0x1F, st]))
	var regs := _equip_head_regions([[0x80, 0x9F], [0xA8, 0xC7], [0xD0, 0xEF], [0xF8, 0x117], [0x120, 0x137], [0x140, 0x14F], [0x158, 0x167]])
	var gw := _equip_list(0x90, 0x80, 0x2C, labels, regs, GameData.base_text(campaign, 0x1B8, [], mission_index), "equip_item")
	gw.chosen.connect(func(v: int): _equip_answer(v))


func _equip_pocket_list(ents: Array) -> void:
	## 0x454E60's pocket cases: 0x452A10 at (200, 0x80), 0x1C columns, no header: MES 0x1A6
	## with DS:0x50CBE0 ("") when the pocket holds a round, MES 0x1A7, MES 0x1A8 with each
	## magazine launcher's name DS:0x50BDE5
	var ln: Dictionary = GameData.tables(campaign).get("launcher_names", {})
	var labels := []
	for e in ents:
		if e is String:
			labels.append(wsp(GameData.base_raw(campaign, 0x1A6 if e == "remove" else 0x1A7, mission_index), [""]))
		else:
			labels.append(wsp(GameData.base_raw(campaign, 0x1A8, mission_index), [str(ln.get(str(Flight.s8(e[1])), ""))]))
	var gw := _equip_list(200, 0x80, 0x1C, labels, [], "", "equip_pocket")
	gw.chosen.connect(func(v: int): _equip_answer(v))


func _equip_menu_at() -> Vector2i:
	## the cursor as 0x454E60 takes it for the template menu: x & 0xFFF0 at most 0x250, y
	## at most 0x150
	var p := Vector2i(equip_cursor)
	return Vector2i(mini(p.x & 0xFFF0, 0x250), mini(p.y, 0x150))


func _equip_template_list(kind: String, ents: Array) -> void:
	## the right click's menu (0x452A10 of DS:0x51571C / 2C / 3C at the cursor, 4 columns);
	## 0x45A700's lists: a framed title window (x, y) of 16 px (register DS:0x515BA8 9
	## columns, recall DS:0x515C0C 0x19, copy DS:0x515CAC 0x1D) and the list at (x, y + 0x20):
	## register 9 columns ("新規登録" DS:0x515B90, "レジスタ%d" DS:0x515B9C); recall 0x19
	## (the registers, "レジスタ%d" DS:0x515C00) or 0x16 with the four copy choices first
	## ("%-22s" DS:0x515BF8); copy 0x1D (the members, "%-15s %10s" DS:0x515CA0 of "given
	## family" and the machine's code DS:0x50C2E5) or 0x1A with the choices ("%-26s"
	## DS:0x515C94); x, y the menu's place (0x80, 0x90 without one)
	var at := _equip_menu_at()
	var labels := []
	var codes: Array = GameData.tables(campaign).get("machine_codes", [])
	var opts := false
	for e in ents:
		var t: String = _equip_entry_text(kind, e)
		if e is String and str(e).begins_with("crew"):
			var c := int(str(e).substr(4))
			var cn: Array = names.crew
			var n := w.cb(c, 0)
			var nm: Array = cn[n] if n < cn.size() else ["", ""]
			var m := Flight.s8(w.ub(c, 0xC))
			t = wsp("%-15s %10s", [_name_in(nm, 15), str(codes[m]) if m >= 0 and m < codes.size() else ""])
		elif e is String and TEMPLATE_LABELS.has(e) and e in ["all", "machine+weapons", "weapons", "items"]:
			opts = true
			t = wsp("%-26s" if kind == "copy" else "%-22s", [t])
		labels.append(t)
	if kind == "menu":
		var gw := _equip_list(at.x, at.y, 4, labels, [], "", "equip_menu")
		gw.chosen.connect(func(v: int): _equip_answer(v))
		return
	var tc: int = {"register": 9, "recall": 0x19, "copy": 0x1D}[kind]
	var lc: int = {"register": 9, "recall": 0x16 if opts else 0x19, "copy": 0x1A if opts else 0x1D}[kind]
	var title := GameWindow.text_window(at.x, at.y, tc, 1, 1)
	title.waits = false
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tt := GameData.exe_text(campaign, TEMPLATE_TITLES[kind])
	if GameWindow.text_cols(tt) > tc:
		title.cols = GameWindow.text_cols(tt)        # (engine-side: a longer translation widens it)
		title._layout()
	title.print_text(tt)
	var gw := _equip_list(at.x, at.y + 0x20, lc, labels, [], "", "equip_" + kind)
	gw.get_parent().add_child(title)
	_equip_preview(kind, at, gw.get_parent())
	gw.chosen.connect(func(v: int):
		if v >= 0 and v < ents.size() and ents[v] is String and (str(ents[v]).begins_with("reg") or str(ents[v]).begins_with("crew")):
			equip_preview = ents[v]
		_equip_answer(v))


func _equip_ask(msg: int) -> void:
	## 0x451E30(text, kind): the text framed at ((80 - (len + 2)) / 2 x 8, 0xAA), its two
	## answers DS:0x50CBC9[kind] (kind 0 for the template's overwrite, else 1) as a 4-column
	## list at its right, y 0xCA; the first answers yes (1), the second or a right click 0
	var kind := 0 if msg == Equipment.TEMPLATE_TEXT.overwrite else 1
	var l: Array = BOX_LABELS[kind]
	var wins := box_windows(equip_msg(msg), [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])], 0xAA)
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	for wn in wins:
		hold.add_child(wn)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			wins[1].outside(ev.button_index))
	sortie_panel.add_child(hold)
	wins[0].print_text(wins[0].get_meta("text"))
	wins[1].role = "equip_ask"
	wins[1].chosen.connect(func(v: int): _equip_answer(1 if v == 0 else 0))


var equip_preview := ""          # the template list's row picked first ("regN" / "crewN"): its preview


func _equip_preview(kind: String, at: Vector2i, hold: Control) -> void:
	## 0x45A700's previews of the row picked first (framed windows, flags 1, stacked from the
	## list's y): a register at x + 0xC0 + 0x18 by its flags (bit 0 the machine 0x45C770, bit
	## 1 the slots 0x45C810, bit 2 the pockets 0x45C910), a member at x + 0xF8 + 0x18 (the
	## name 0x45C6A0, the machine, the slots, the pockets): the name "%s %s" 16 x 1, the
	## machine's name DS:0x50C265 16 x 1, slots 0-3 "%-14s %-14s" (DS:0x50BDE5, the slot's
	## pocket's round DS:0x50C365) or 装備無し (DS:0x515D38) 31 x 4, pockets 0-3 (PD2:
	## DS:0x554B10 set) / 0-5 the rounds' names or 装備無し 16 x 4 / 6; each window 0x10 px a
	## line plus its frame (+0x20, +0x50, +0x70)
	if equip_preview == "" or not kind in ["register", "recall", "copy"]:
		return
	var t: Dictionary = GameData.tables(campaign)
	var mn: Array = t.get("machine_names", [])
	var ln: Dictionary = t.get("launcher_names", {})
	var an: Dictionary = t.get("ammo_names", {})
	var none := GameData.exe_text(campaign, 0x515D38)
	var get_b: Callable
	var flags := 7
	var x := at.x
	var y := at.y
	if equip_preview.begins_with("crew"):
		var c := int(equip_preview.substr(4))
		get_b = func(f: int) -> int: return w.ub(c, f)
		x += 0xF8 + 0x18
		var cn: Array = names.crew
		var n := w.cb(c, 0)
		var nm: Array = cn[n] if n < cn.size() else ["", ""]
		_preview_win(hold, x, y, 0x10, 1, wsp("%s %s", [nm[0], nm[1] if nm.size() > 1 else ""]))
		y += 0x20
	elif equip_preview.begins_with("reg"):
		var r := int(equip_preview.substr(3))
		flags = Equipment._reg(w, r, 0)
		# (the register as the unit record it is copied to: unit +f is register +f - 0xB)
		get_b = func(f: int) -> int: return Equipment._reg(w, r, f - 0xB)
		x += 0xC0 + 0x18
	else:
		return
	if flags & 1:
		var m := Flight.s8(get_b.call(0xC))
		_preview_win(hold, x, y, 0x10, 1, str(mn[m]) if m >= 0 and m < mn.size() else "")
		y += 0x20
	if flags & 2:
		var lines := []
		for s in 4:
			var l := Flight.s8(get_b.call(0xF + 2 * s))
			if l == -1:
				lines.append(none)
			else:
				var a := Flight.s8(get_b.call(0x1B + 2 * (get_b.call(0x10 + 2 * s) & 0xF)))
				lines.append(wsp("%-14s %-14s", [str(ln.get(str(l), "")), str(an.get(str(a), ""))]))
		_preview_win(hold, x, y, 0x1F, 4, "\n".join(lines))
		y += 0x50
	if flags & 4:
		var n := 4 if campaign == "pd2" else 6
		var lines := []
		for p in n:
			var a := Flight.s8(get_b.call(0x1B + 2 * p))
			lines.append(none if a == -1 else str(an.get(str(a), "")))
		_preview_win(hold, x, y, 0x10, n, "\n".join(lines))


func _preview_win(hold: Control, x: int, y: int, c: int, r: int, t: String) -> void:
	var cc := c
	for l in t.split("\n"):
		cc = maxi(cc, GameWindow.text_cols(l))       # (engine-side: longer names widen it)
	var gw := GameWindow.text_window(x, y, cc, r, 1)
	gw.waits = false
	gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hold.add_child(gw)
	gw.print_text(t)


func _equip_region(r: int) -> void:
	## 0x454E60's answer to region r (its layout's table): 0 / 1 the pilot's or the machine's
	## window, 2 the machine, 3 clear, 4 close, 5 undo, 6 .. 11 the slots, 12 .. 17 and 19 ..
	## 24 the pockets, 18 the debug menu with Ctrl + Alt held (0x4595F0)
	if equip_request != null:
		return
	if not adv_arm.is_empty():
		# BRIEFn's buttons are EquipView's regions; 0 / 1 switch the info window (DS:0x8D6E:
		# 9D4:27A / 298, the pilot's, or the machine's when there is one), drawing only
		var am := Flight.s8(w.ub(adv_arm.k, 0xC))
		if r == 0 and equip_info == 1 or r == 1 and equip_info == 0 and am != -1:
			equip_info = r
			_equip_draw()
		elif r >= 2 and r <= 24 and r != 18:
			_adv_arm_press(r)
		return
	var m := Flight.s8(w.ub(equip_sess.k, 0xC))
	match r:
		0:
			if equip_info == 1:
				equip_info = 0
				_equip_draw()
		1:
			if equip_info == 0 and m != -1:
				equip_info = 1
				_equip_draw()
		2:
			_equip_press("machine")
		3:
			_equip_press("clear")
		4:
			_equip_press("close")
		5:
			_equip_press("undo")
		6, 7, 8, 9, 10, 11:
			_equip_press(["slot", r - 6])
		12, 13, 14, 15, 16, 17:
			_equip_press(["pocket", r - 12])
		19, 20, 21, 22, 23, 24:
			_equip_press(["pocket", r - 19])
		18:
			# 0x45ED60: region 0x12 with Ctrl and Alt held opens the debug menu (0x4595F0)
			if Input.is_key_pressed(KEY_CTRL) and Input.is_key_pressed(KEY_ALT):
				_equip_debug()


# --- geometry --------------------------------------------------------------------

static func hex_center(p: Vector2i) -> Vector2:
	return Vector2(p.x * TILE_W + TILE_W / 2 + (TILE_W / 2 if p.y & 1 else 0), p.y * TILE_H + TILE_H / 2)


static func hex_at(pt: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 1e9
	var ry := int(floor(pt.y / TILE_H))
	for y in range(ry - 1, ry + 2):
		var rx := int(floor((pt.x - (TILE_W / 2 if y & 1 else 0)) / TILE_W))
		for x in range(rx - 1, rx + 2):
			var d := hex_center(Vector2i(x, y)).distance_squared_to(pt)
			if d < bd:
				bd = d
				best = Vector2i(x, y)
	return best


# --- HUD -------------------------------------------------------------------------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	hud_layer = layer
	add_child(layer)
	_map_mask()
	var panel := PanelContainer.new()
	hud_panel = panel
	panel.position = Vector2(4, 4)
	var theme := Theme.new()
	theme.default_font_size = 8
	panel.theme = theme
	panel.modulate = Color(1, 1, 1, 0.92)
	layer.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	info = Label.new()
	info.custom_minimum_size = Vector2(200, 0)
	box.add_child(info)
	var row := HBoxContainer.new()
	box.add_child(row)
	for b in [["Move [M]", "move"], ["Fire [F]", "fire"], ["Aimed [A]", "aimed"], ["Anti-air [Q]", "aa"]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.pressed.connect(_fire_command.bind(b[1]))
		row.add_child(btn)
	var row2 := HBoxContainer.new()
	box.add_child(row2)
	for i in 3:
		var btn := Button.new()
		btn.text = ["High speed", "Normal", "Careful"][i]
		btn.pressed.connect(_set_move_mode.bind(i))
		row2.add_child(btn)
	var row3 := HBoxContainer.new()
	box.add_child(row3)
	for i in 4:
		var btn := Button.new()
		btn.text = "Slot %d" % (i + 1)
		btn.pressed.connect(_set_slot.bind(i))
		row3.add_child(btn)
		slot_buttons.append(btn)
	var row4 := HBoxContainer.new()
	box.add_child(row4)
	var cmds := [["Search [S]", _cmd_search], ["Conceal [C]", _cmd_conceal], ["Carry / release [K]", _cmd_carry_mode],
			[ui("UI_ITEM_USE"), _cmd_item_mode],
			["Next [Tab]", _next_unit], ["End turn [E]", _end_turn], [ui("UI_WITHDRAW") + " [W]", _cmd_withdraw]]
	# (the engine's bar: a generic label. The menu hook, table 0x51EF18, runs only for a unit
	# whose menu opens, as the game's: it reads around the unit, which isn't on the map yet
	# here, and some hooks write state)
	cmds.append([ui("UI_MISSION_COMMAND") + " [I]", _cmd_mission])
	cmds.append([ui("UI_EXPLOSIVES"), _cmd_explosives])
	cmds.append([ui("UI_SLOT_MENU") + " [G]", _cmd_slot_menu])
	cmds.append([ui("UI_POCKET_MENU") + " [P]", _cmd_pocket_menu])   # the machine status window (the menu's entry 7)
	cmds.append([ui("UI_SYSTEM") + " [Esc]", _cmd_system])     # the command menu's entry 0x10 (0x4847C0)
	for b in cmds:
		var btn := Button.new()
		btn.text = b[0]
		btn.pressed.connect(b[1])
		row4.add_child(btn)
	var back := Button.new()
	back.text = "Back to missions"
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://ui/boot.tscn"))
	box.add_child(back)
	log_box = RichTextLabel.new()
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.custom_minimum_size = Vector2(200, 110)
	box.add_child(log_box)
	# the game's own screen: the info panel (hex_g.pac) at the main window's right edge
	# (Pd2.exe places its window at x 0x1B2 with Windows' caption; the engine draws no
	# caption and puts the 208 px client at 640 - 208 so it stays on the screen); the
	# command bar above is the engine's own and stays hidden (H shows it)
	panel.visible = false
	info_panel = InfoPanel.make(self)
	info_panel.position.x = MAIN_W - 0xD0
	info_panel.region.connect(_panel_region)
	info_panel.right.connect(_panel_right)
	_win_root().add_child(info_panel)
	panel_refresh()


var log_hook: Callable             # (tests: each battle log line)
func say(t: String) -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		call_deferred("say", t)
		return
	if log_box:
		log_box.append_text(t + "\n")
	if log_hook.is_valid():
		log_hook.call(t)


func unit_name(u: int) -> String:
	var c := w.ucrew(u, 0)
	var crew_names: Array = names.crew
	var nm := ""
	if not w.is_enemy(u) and c < crew_names.size():
		nm = "".join(crew_names[c])
	var mach: Array = names.machine
	var m := w.ub(u, 0xC)
	var mn: String = mach[m] if m < mach.size() else "?"
	return ("%s (%s)" % [nm, mn]) if nm != "" else ("#%d %s" % [u, mn])


func _refresh_info() -> void:
	panel_refresh()
	if selected == -1:
		info.text = "No unit selected"
		return
	var u := selected
	var lines := [unit_name(u),
		"Condition %d   AP %d / %d   %s" % [w.ub(u, 0xD), w.sb(u, 0xE), Move.max_ap(w, u), ["high speed", "normal", "careful", "searching"][(w.ub(u, 4) >> 4) & 3]],
		"Command: %s   move mode: %s" % [mode, ["high speed", "normal", "careful"][move_mode]]]
	for k in 4:
		var lid := w.launcher_id(u, k)
		var txt := "-"
		if lid != -1:
			txt = "range %d  AP %d  rounds %d" % [w.weapon_range(u, k), Move.launcher_ap(w, lid), w.slot_count(u, k)]
		lines.append(("> " if k == slot else "  ") + "Slot %d: %s" % [k + 1, txt])
	lines.append("Turn %d" % turn)
	info.text = "\n".join(lines)


# --- input -----------------------------------------------------------------------

var _rpress := Vector2(-100, -100)
var hud_bar := false              # the engine's own command bar and log shown (H)


func view_tl(pos: Vector2 = Vector2.INF) -> Vector2:
	## the world point at the screen's top-left for the camera at pos (Camera2D centres the
	## screen, within its limits: Camera2D::get_camera_transform)
	if pos == Vector2.INF:
		pos = cam.position
	var size := get_viewport().get_visible_rect().size / cam.zoom
	var tl := pos - size / 2.0
	if not cam.limit_enabled:
		return tl
	var lo := Vector2(cam.limit_left, cam.limit_top)
	var hi := Vector2(cam.limit_right, cam.limit_bottom)
	for i in 2:
		if lo[i] > hi[i] - size[i]:
			tl[i] = (lo[i] + hi[i] - size[i]) / 2.0
		elif tl[i] < lo[i]:
			tl[i] = lo[i]
		elif tl[i] + size[i] > hi[i]:
			tl[i] = hi[i] - size[i]
	return tl


## The map DIB (0x407A30): hex 1's cell at its origin (the world's (48, 36)), 0xD20 x 0x9D8
## pixels: hexes 1-70 across, 1-70 down
const DIB_X := 48
const DIB_Y := 36
const DIB_W := 0xD20
const DIB_H := 0x9D8


func _map_size() -> Vector2:
	## the engine's map window: the screen left of the info panel, or (the Options' "game")
	## the game's default size without userinf.dat, 0x180 x 0x168 (0x407A30's minimum)
	var sc := win_root.scale.x if win_root and is_instance_valid(win_root) else 1.0   # (not _win_root(): it raises the windows)
	if Settings.map_window == "game":
		return Vector2(0x180 * sc, 0x168 * sc)
	return Vector2(432.0 * sc, get_viewport().get_visible_rect().size.y)


func _map_mask() -> void:
	## the screen outside the map window is black, under the panel and the windows: below the
	## panel, and (the Options' "game" size) around the smaller map window
	if hud_layer == null:
		return
	var ms := _map_size()
	var vs := get_viewport().get_visible_rect().size
	var sc := win_root.scale.x if win_root and is_instance_valid(win_root) else 1.0
	# (the screen right of the map window below the panel is not the map's either)
	var rects := [Rect2(ms.x, MAIN_H * sc, vs.x - ms.x, vs.y - MAIN_H * sc)]
	if Settings.map_window == "game":
		rects = [Rect2(ms.x, 0, vs.x - ms.x, vs.y), Rect2(0, ms.y, ms.x, vs.y - ms.y)]
	for r in rects:
		var cr := ColorRect.new()
		cr.color = Color.BLACK
		cr.position = r.position
		cr.size = r.size
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud_layer.add_child(cr)
		hud_layer.move_child(cr, 0)


func _cam_limits() -> void:
	## 0x4066F0 / 0x407A30: the window's pixel origin from 0 to the DIB's size less the
	## window's; the screen right of the map window is the info panel's
	var vs := get_viewport().get_visible_rect().size / cam.zoom
	var ms := _map_world()
	cam.limit_left = DIB_X
	cam.limit_top = DIB_Y
	cam.limit_right = DIB_X + DIB_W + int(vs.x - ms.x)
	cam.limit_bottom = DIB_Y + DIB_H + int(vs.y - ms.y)


func _map_world() -> Vector2:
	## the map window's size in the map's pixels (the Options' zoom divides it)
	return _map_size() / cam.zoom


const ZOOM_MIN := 0.25
const ZOOM_MAX := 2.0


func zoom_at(screen: Vector2, f: float) -> void:
	## (the port's, with the Options' map zoom) the map zoomed by f, the point under the
	## cursor kept
	var before := view_tl() + screen / cam.zoom
	var z := clampf(cam.zoom.x * f, ZOOM_MIN, ZOOM_MAX)
	cam.zoom = Vector2(z, z)
	_cam_limits()
	var tl := before - screen / cam.zoom
	cam.position = tl + get_viewport().get_visible_rect().size / cam.zoom / 2.0
	_clamp_cam()


func _clamp_cam() -> void:
	## the camera's centre kept where its limits put the view (view_tl stays its origin)
	cam.position = view_tl() + get_viewport().get_visible_rect().size / cam.zoom / 2.0
	if info_panel and is_instance_valid(info_panel):
		info_panel.view_frame()


func map_view_cells() -> Rect2i:
	## the map window's area in cells: its origin (DS:0x551D20 / 0x551D24, the pixel origin
	## / (0x30, 0x24) + 1) and its columns and rows (window +0x18 / +0x1C: (w + 0x2F) / 0x30,
	## (h + 0x23) / 0x24)
	var ms := _map_world()
	var tl := view_tl()
	var ox := int(floor(tl.x / TILE_W))
	var oy := int(floor(tl.y / TILE_H))
	return Rect2i(clampi(ox, 0, 71), clampi(oy, 0, 71), int(ms.x + 0x2F) / 0x30, int(ms.y + 0x23) / 0x24)


func set_view_origin(ox: int, oy: int) -> void:
	## 0x4066F0: the map window's origin cell, at most 0x47 less its size, at least 1; the
	## pixel origin ((ox - 1) x 0x30, (oy - 1) x 0x24) whatever the row's parity, kept
	## inside the DIB
	var v := map_view_cells()
	var ms := _map_world()
	ox = maxi(1, mini(ox, 0x47 - v.size.x))
	oy = maxi(1, mini(oy, 0x47 - v.size.y))
	var tl := Vector2(clampf(ox * TILE_W, DIB_X, maxf(DIB_X, DIB_X + DIB_W - ms.x)),
			clampf(oy * TILE_H, DIB_Y, maxf(DIB_Y, DIB_Y + DIB_H - ms.y)))
	cam.position = tl + get_viewport().get_visible_rect().size / cam.zoom / 2.0
	if info_panel and is_instance_valid(info_panel):
		info_panel.view_frame()


func minimap_scroll(px: int, py: int) -> void:
	## 0x40ECA0 (region 3, dragged): the view's origin from the cursor, (p - its size - the
	## minimap's corner) / 2 + 1, at most 0x47 less its size, at least 1; scroll_to there
	var v := map_view_cells()
	var ox := clampi(((px - v.size.x - 8) >> 1) + 1, 1, maxi(1, 0x47 - v.size.x))
	var oy := clampi(((py - v.size.y - 0xE4) >> 1) + 1, 1, maxi(1, 0x47 - v.size.y))
	set_view_origin(ox, oy)


func _map_edge_scroll(p: Vector2) -> bool:
	## ui_map_click's mouse move (0x47AC70 case 0): the cursor's cell (its column shifted
	## 0x18 px on an odd row: x - ((row + DS:0x551D24) & 1) x 0x18); on the first column the
	## origin goes a hex left, the last right, else on the first row up, the last down
	## (scroll_to 0x4066F0, kept inside the map)
	var ms := _map_size()
	if p.x >= ms.x or busy:
		return false
	var v := map_view_cells()
	var q := p / cam.zoom                  # (in the map's pixels)
	var row := int(q.y) / TILE_H
	var col := int(floor((q.x - ((row + v.position.y) & 1) * 0x18) / TILE_W))
	var d := Vector2i.ZERO
	if col < 1:
		d = Vector2i(-1, 0)
	elif col < v.size.x - 1:
		if row < 1:
			d = Vector2i(0, -1)
		elif row >= v.size.y - 1:
			d = Vector2i(0, 1)
	else:
		d = Vector2i(1, 0)
	if d == Vector2i.ZERO:
		return false
	var before := cam.position
	set_view_origin(v.position.x + d.x, v.position.y + d.y)
	return cam.position != before


func _unhandled_input(ev: InputEvent) -> void:
	# (the map's point is the event's own: the viewport's position plus the view's corner)
	# (a new campaign's pilot choice waits for the player while the map is built on a worker
	# thread: no world nor camera yet, so the map takes no input)
	if w == null or cam == null:
		return
	if ev is InputEventMouse and not Rect2(Vector2.ZERO, _map_size()).has_point(ev.position):
		return                            # (outside the map window: its clicks are not the map's)
	if Settings.map_zoom:
		# (the port's, with the Options' map zoom: the wheel zooms at the cursor, a right or
		# middle drag moves the map)
		if ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_at(ev.position, 1.15 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15)
			return
		if ev is InputEventMouseMotion and ev.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			cam.position -= ev.relative / cam.zoom
			_clamp_cam()
			return
	if ev is InputEventMouseMotion:
		var hv := hex_at(view_tl() + ev.position / cam.zoom)
		if ev.button_mask == 0 and _map_edge_scroll(ev.position):
			pass
		elif hv != hover and w.on_map(hv.x, hv.y) and info_panel and is_instance_valid(info_panel):
			info_panel.readouts(hv.x, hv.y, w.O[hv.x + MAP * hv.y] - 1)
		hover = hv
		overlay.queue_redraw()
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_RIGHT:
		# a right click (not a drag): the selected unit's command menu (0x4EF600's -2)
		if ev.pressed:
			_rpress = ev.position
		elif ev.position.distance_to(_rpress) < 4 and hex_pick_rc and not hex_pick.is_empty():
			hex_pick_rc = false
			_answer_hex(-2)
		elif ev.position.distance_to(_rpress) < 4 and adv_loop_on and not busy and hex_pick.is_empty():
			adv_rclick_pic = false               # (7E4:4D8's -2 off the picture: the panel's unit)
			_adv_send(-2)
		elif ev.position.distance_to(_rpress) < 4 and selected != -1 and not busy and react_look.is_empty() 				and w.active(selected) and not w.is_enemy(selected) and hex_pick.is_empty():
			_set_mode("")                       # (a command's right click ends it: its menu again)
			open_command_menu(selected)
	elif ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_LEFT and not react_look.is_empty():
			var rl := react_look
			react_look = []
			_show_reaction_units(rl[0], rl[1], rl[2])
		elif ev.button_index == MOUSE_BUTTON_LEFT and not hex_pick.is_empty():
			var h := hex_at(view_tl() + ev.position / cam.zoom)
			if h in hex_pick or hex_pick == ["any"]:
				_answer_hex(h)
		elif ev.button_index == MOUSE_BUTTON_LEFT and adv_look_wait:
			adv_look_wait = false
			react_sem.post()
		elif ev.button_index == MOUSE_BUTTON_LEFT and not busy and adv_loop_on:
			var h := hex_at(view_tl() + ev.position / cam.zoom)
			if w.on_map(h.x, h.y):
				_adv_send(9, h.x, h.y)            # 7E4:4D8's map: the hex (10B2:49 reads its unit)
		elif ev.button_index == MOUSE_BUTTON_LEFT and not busy:
			_click(hex_at(view_tl() + ev.position / cam.zoom))
	elif ev is InputEventKey and ev.pressed and not ev.echo and not busy and adv_loop_on:
		# (the port's shortcuts, as Plus Dash's: E end turn, W withdraw, Tab the unit list,
		# Esc the system menu, H the engine's bar)
		match ev.keycode:
			KEY_E: _adv_send(0x13)
			KEY_W: _adv_send(0x10)
			KEY_TAB: _adv_send(0xD)
			KEY_ESCAPE: _adv_send(0x15)
			KEY_H:
				hud_bar = not hud_bar
				if hud_panel:
					hud_panel.visible = hud_bar
	elif ev is InputEventKey and ev.pressed and not ev.echo and not busy:
		# (the port's shortcuts to the game's own commands and buttons; the game has none)
		match ev.keycode:
			KEY_M: _set_mode("move")
			KEY_F: _fire_command("fire")
			KEY_A: _fire_command("aimed")
			KEY_Q: _fire_command("aa")
			KEY_S: _cmd_search()
			KEY_C: _cmd_conceal()
			KEY_K: _cmd_carry_mode()
			KEY_E: _confirm(msg(0x1E0), _end_turn, 1)   # (as 終了: 0x1E0, a message box of kind 1)
			KEY_W: _cmd_withdraw()
			KEY_I: _cmd_mission()
			KEY_G: _cmd_slot_menu()
			KEY_P: _cmd_pocket_menu()
			KEY_ESCAPE: _cmd_system()
			KEY_TAB: _next_unit()
			KEY_H:                                    # the engine's own command bar and log (debugging)
				hud_bar = not hud_bar
				if hud_panel:
					hud_panel.visible = hud_bar
			KEY_R:                                    # the last flight window, to look at again
				if radar_view and not radar_view.snap.is_empty():
					radar_view.visible = not radar_view.visible


# --- the command menu (unit_command_menu 0x4EE8D0) and the info panel ---------------

var info_panel: InfoPanel = null


func command_menu_labels(u: int) -> Array:
	## 0x4DDF70: the entries DS:0x517EF0 0-10 (their %aHH codes as the printer's), the AP
	## digits written into them by the crew's skills (bit 1 search 4 / 8, bit 4 support 6 /
	## 12, bit 8 conceal 3 / 6, bit 2 carry 4 / 8), entry 10 carry (0x517F20) or release
	## (0x517F2E) by +0x34; the mission's own entry 11 (the menu hook of table 0x51EF18)
	# (the crew record at the unit's number, as 0x4DDF70 reads it: crews[(unit - 0x506C93) / 0x37])
	var sk := w.crew[u * Pd2World.CREW + 8] if u < 64 else 0
	var out := menu_labels(campaign, sk, w.ub(u, 0x34) == 0xFF)
	var e11 := MissionScripts.run_menu(w, u)
	if e11[0] == 1:
		out.append(mission_label(e11[1]))
	return out


func menu_labels(src: String, sk: int, carry: bool) -> Array:
	## the command menu's entries 0-10 (Plus Dash's DS:0x517EF0, the same bytes as TACTICS'
	## DS:0x602A) with the AP digits by the crew's skill bits sk (+8)
	var adds: Array = GameData.tables(src).get("script_choices", {}).get("517EF0", [])
	var digits := {6: (" 6" if sk & 4 else "12"), 8: (" 4" if sk & 1 else " 8"), 9: (" 3" if sk & 8 else " 6"),
		10: (" 4" if sk & 2 else " 8")}
	var out := []
	for i in 11:
		var va: int = (0x517F20 if carry else 0x517F2E) if i == 10 else str(adds[i]).hex_to_int() if i < adds.size() else 0
		var raw := GameData.exe_raw(src, va)
		if digits.has(i) and not (i == 10 and va == 0x517F2E):
			if raw.find("%") != -1 and raw.find("%a") == -1:
				raw = raw.replace("%2d", digits[i])            # (a translation: the number's place)
			else:
				raw = _patch_bytes(raw, 9, digits[i])         # bytes 9-10 (Shift-JIS) as the game writes them
		out.append(_codes(raw))
	return out


func _patch_bytes(t: String, at: int, two: String) -> String:
	## t with its Shift-JIS bytes at..at+1 replaced by two half-width characters
	var n := 0
	for i in t.length():
		if n == at and i + 1 < t.length():
			return t.substr(0, i) + two + t.substr(i + 2)
		n += 1 if GameWindow.half_width(t[i]) else 2
	return t


func _codes(t: String) -> String:
	## %aHH as the printer's colour codes (format_text's %s copies them so)
	var re := RegEx.create_from_string("%a([0-9A-Fa-f]{2})")
	var out := ""
	var last := 0
	for m in re.search_all(t):
		out += t.substr(last, m.get_start() - last) + "\u0001" + char(m.get_string(1).hex_to_int())
		last = m.get_end()
	return out + t.substr(last)


var _loop_u := -1                  # the unit whose command menu loops (unit_command_menu's while)
var _loop_back := Callable()      # where its right click goes: the 部隊 / 武装 list again
var _loop_due := false            # a command from the loop ended: the menu again when idle


func _command_over() -> void:
	## a command from a looping menu ended (done, refused or cancelled): unit_command_menu
	## shows the menu again (when the engine is idle)
	if _loop_u != -1:
		_loop_due = true


func _loop_idle() -> bool:
	return not busy and move_thread == null and react_panel == null and hex_pick.is_empty() 			and (_line_open == null or not is_instance_valid(_line_open)) and mode == "" and not mission_over


func open_command_menu(u: int, back := Callable()) -> void:
	## unit_command_menu (0x4EE8D0): a select window of 13 columns at the cursor ((x & ~7) -
	## 0x10, y; kept inside by 0x452450's size), a right click closing it; the entries:
	## 0-2 move high speed / normal / careful, 3-5 fire normal / aimed / anti-air (the
	## picker first), 6 the support request, 7 the machine status (with its pilot, damage
	## and machine windows), 8 search, 9 conceal, 10 carry / release, 11 the mission's own
	if busy or mission_over or auto_react:
		return
	# (unit_command_menu loops: after each command its menu again at the cursor, until a
	# right click, the unit destroyed or no AP left after a move; LAB_004ef3a3)
	if back.is_valid() or u != _loop_u:
		_loop_back = back
	_loop_u = u
	_loop_due = false
	var labels := command_menu_labels(u)
	var n := labels.size()
	var ww := (13 + (3 if n > GameWindow.SCROLL_SHOWN else 0)) * 8 + 16
	var hh := (mini(n, GameWindow.SCROLL_SHOWN) + 1) * 16
	var m := _mouse_main()
	var x := (int(m.x) & 0xFFF8) - 0x10
	var y := int(m.y)
	if ww - 1 + x > MAIN_W:
		x = MAIN_W - ww
	if y - 1 + hh > MAIN_H:
		y = MAIN_H - hh
	var gw := GameWindow.select_window(maxi(x, 0), maxi(y, 0), 13, 0, 0, labels, 13, [], true)
	gw.role = "command"
	_hold([gw])
	react_panel = null                  # (not a question of a waiting thread)
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v < 0:
			# a right click: unit_command_menu returns (the list it came from again)
			var cb := _loop_back if u == _loop_u else Callable()
			_loop_u = -1
			_loop_back = Callable()
			if cb.is_valid():
				cb.call()
			return
		_command(u, v))


func _command(u: int, v: int) -> void:
	_select(u)
	match v:
		0, 1, 2:
			_set_move_mode(v)
			_set_mode("move")
		3:
			_fire_command("fire")
		4:
			_fire_command("aimed")
		5:
			_fire_command("aa")
		6:
			_cmd_support_request()            # cmd_support_request (0x4DF680)
		7:
			_cmd_pocket_menu()
		8:
			_cmd_search()
		9:
			_cmd_conceal()
		10:
			_cmd_carry_mode()
		11:
			_cmd_mission()


func _panel_right(on_picture: bool) -> void:
	## a right click on the panel: 7E4:4D8's -2 (over the picture: the units cycle back)
	if adv_loop_on and not busy and not mission_over:
		adv_rclick_pic = on_picture
		_adv_send(-2)


func _panel_region(k: int) -> void:
	## the info panel's regions, as the player phase (0x4EF600) and ui_map_click (0x47AC70)
	## answer them
	if busy or mission_over:
		return
	if adv_loop_on:
		_adv_panel(k)
		return
	match k:
		4:
			face_click(false)                    # the face: 0x47AC70 case 4
		11:
			_cmd_withdraw()                      # 撤退: 0x1DE
		14:
			_confirm(msg(0x1E0), _end_turn, 1)  # 終了: 0x1E0, a message box of kind 1
		16:
			_cmd_system()                        # システム: 0x4847C0
		8:
			_units_list()                        # 部隊: 0x4EFC60
		9:
			_arms_menu()                         # 武装: 0x4E9D90
		12:
			# 作戦中止: WMES 0x1DF in a message box of kind 0; yes: the phase returns 0x81,
			# which mission_loop takes as the mission's end code (the title after it)
			_confirm(msg(0x1DF), func(): _end_mission(0x81), 0)
		22:
			# the weapons' box: ui_machine_status for an own unit, 0x467880's windows for another
			var pu: int = info_panel.unit if info_panel and is_instance_valid(info_panel) else selected
			if pu != -1 and w.active(pu):
				if w.sb(pu, 0x36) == 0:
					_cmd_pocket_menu()
				else:
					info_windows(pu)
		23:
			# the picture: 0x467880's windows for an active own unit
			var pu: int = info_panel.unit if info_panel and is_instance_valid(info_panel) else selected
			if pu != -1 and w.active(pu) and w.sb(pu, 0x36) == 0:
				info_windows(pu)
		13:
			_all_orders()                        # 一斉: 0x429540
		10:
			_map_menu()                          # マップ: 0x43A3E0
		15:
			_orders_sheet()                      # 指令書: 0x43BA20 with WMES 0x1A2
		0x13:
			# (200, 0)-(0xCF, 0): the version line DS:0x5188E0 as a message line
			show_line(SaveFiles.exe(0x5188E0))
		0x11:
			# (0xB9, 0xE1)-(0xBC, 0xE5): the panel's unit's crew of name id 0, 4, 6 or 7
			# flips DS:0x551D29 bit 0x20 (the game's own debug switch)
			var pu: int = info_panel.unit if info_panel and is_instance_valid(info_panel) else selected
			if pu >= 0 and Pd2World.s8(w.ub(pu, 0xB)) >= 0 and Pd2World.s8(w.ucrew(pu, 0)) in [0, 4, 6, 7]:
				options = options ^ 0x20
				mission_hooks.options = options
		5, 6, 7, 0x14:
			# with bit 0x20: bits 0x100 / 2 / 8 / 0x80 flipped
			if options & 0x20:
				options = options ^ {5: 0x100, 6: 2, 7: 8, 0x14: 0x80}[k]
				mission_hooks.options = options
				_update_move_map()
		2:
			# (0, 399)-(7, 399), with bit 0x20: the panel's unit refilled: its AP (0x450690),
			# condition 100, its parts' damage cleared (+1 = 0, +2's low nibble), and in the
			# PD2 campaign its slots' and pockets' states (+0x10 + 2 k & 0xCF, +0x1C + 2 p & 0x3F)
			var pu: int = info_panel.unit if info_panel and is_instance_valid(info_panel) else selected
			if options & 0x20 and pu >= 0:
				w.setb(pu, 0xE, Move.max_ap(w, pu) & 0xFF)
				w.setb(pu, 0xD, 100)
				w.setb(pu, 1, 0)
				w.setb(pu, 2, w.ub(pu, 2) & 0xF0)
				if w.campaign != 0:
					for q in 6:
						w.setb(pu, 0x10 + 2 * q, w.ub(pu, 0x10 + 2 * q) & 0xCF)
					for q in 12:
						w.setb(pu, 0x1C + 2 * q, w.ub(pu, 0x1C + 2 * q) & 0x3F)
				_update_move_map()


const PANEL_X := 432              # the info panel's client in the main window (DS:0x554FB8)


func _panel_popup(px: int, py: int, labels: Array, cols: int, role: String) -> GameWindow:
	## 0x40C090 at the panel's (px, py) mapped to the main window (MapWindowPoints), kept
	## inside by 0x452450's size (not below 0), a right click closing it
	var ic := cols
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))     # (engine-side: a longer translation widens it)
	var ww := ic * 8 + 16
	var hh := (labels.size() + 1) * 16
	var x := PANEL_X + px
	var y := py
	if ww - 1 + x > MAIN_W:
		x = MAIN_W - ww
	if hh - 1 + y > MAIN_H:
		y = MAIN_H - hh
	var gw := GameWindow.select_window(maxi(x, 0), maxi(y, 0), ic, 0, 0, labels, ic, [], true)
	gw.role = role
	_hold([gw])
	react_panel = null
	return gw


func _map_menu() -> void:
	## マップ (0x43A3E0): エリアマップ / 高低差マップ (DS:0x50DD45 -> 0x510560 / 0x510570), 12
	## columns at the panel's (0x28, 0x110); 0 the area map (0x43A570), 1 the height map
	## (0x43A900)
	var labels := Flight.MAP_MENU_LABELS.map(func(a): return GameData.exe_text(campaign, a))
	var gw := _panel_popup(0x28, 0x110, labels, 0xC, "map")
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v == 0:
			_area_map()                     # (its end refreshes the panels)
			return
		refresh_panels()                    # command_loop: ui_refresh_panels after 0x43A3E0
		if v == 1:
			_height_menu())


class BattleAreaMapHooks extends Flight.AreaMapHooks:
	## 0x43A570's windows: the flight window shown (0x43E510(1)), its regions and the grid's
	## cells picked on it, the question as 0x43BA20's windows
	var battle

	func radar_window(param: int) -> int:
		battle.call_deferred("radar_show", RadarView.take(battle.w), param)
		return 0

	func radar_draw() -> int:
		battle.call_deferred("radar_update", RadarView.take(battle.w))
		battle.w.grid.fill(0)               # (0x43F150 clears the grid once drawn: only the drawing reads it)
		return 0

	func air_report() -> int:
		battle.call_deferred("radar_update", RadarView.take(battle.w))
		return 0

	func region() -> int:
		return int(battle.ask_radar("region"))

	func point(g: int, x: int, y: int) -> Variant:
		return battle.ask_radar("cell", Vector2i(x, y))

	func confirm(g: int, x: int, y: int) -> int:
		var w: Pd2World = battle.w
		var text: String = GameData.exe_text(battle.campaign, 0x5146F0,
				[GameData.call_sign(battle.campaign, Flight.gb(w, g, 1)), x, y])
		return int(battle.ask_order(text, [GameData.exe_text(battle.campaign, 0x510454),
				GameData.exe_text(battle.campaign, 0x51045C)], 4))


func _area_map() -> void:
	## the area map (Flight.area_map, emulated) on a worker thread: its picks wait for clicks
	busy = true
	var hk := BattleAreaMapHooks.new()
	hk.battle = self
	if auto_react:
		_area_map_done(Flight.area_map(w, hk))
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		var res := Flight.area_map(w, hk)
		call_deferred("_area_map_finished", res))


func _area_map_finished(res: Array) -> void:
	move_thread.wait_to_finish()
	move_thread = null
	view_w = null
	_area_map_done(res)


func _area_map_done(res: Array) -> void:
	refresh_panels()                      # command_loop: ui_refresh_panels after 0x43A3E0
	radar_hide()
	busy = false
	_after_command()


func ask_radar(kind: String, start := Vector2i(-1, -1)) -> Variant:
	## the flight window's picks on a worker thread: "region" (0-20) or "cell" (Vector2i or
	## null). auto_react / the main thread: close / null.
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return 20 if kind == "region" else null
	call_deferred("_open_radar_pick", kind, start)
	waiting_on = "_open_radar_pick"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _open_radar_pick(kind: String, start := Vector2i(-1, -1)) -> void:
	var r := _radar()
	_radar_front(r)
	r.fire_cell = Vector2i(Flight.s16(w.ds16(0x50AD95)), Flight.s16(w.ds16(0x50AD97)))
	r.start_cell = start
	r.pick_open(kind)
	r.pick_cb = func(v: Variant):
		react_answer = v
		react_sem.post()
	r.queue_redraw()


func ask_order(text: String, labels: Array, cols: int) -> Variant:
	## 0x43BA20 with choices on a worker thread: the index chosen. auto_react: 0.
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return 0
	call_deferred("_open_order", text, labels, cols)
	waiting_on = "_open_order"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func order_message(t: String) -> void:
	## 0x43BA20 without choices: its window, the text with its '@' click, closed
	var gw := open_order(t, [])
	gw.waits = true
	await gw.print_text(gw.get_meta("text"))
	_close_window(gw)


func _open_order(text: String, labels: Array, cols: int) -> void:
	var gw := open_order(text, labels, cols)
	gw.chosen.connect(func(v: int): _answer_reaction(v))


func open_order(text: String, labels: Array, cols := 0) -> GameWindow:
	## 0x43BA20(text, n, cols, labels): a framed window of 0x28 columns and 5 rows of 16 px
	## (flags 1) at ((640 - w) / 2, (400 - 0x60) / 2), w 0x150 without choices, cols x 8 +
	## 0x160 with (kept inside, not below 0); the text printed; with choices their list of
	## `cols` columns at (x + 0x150, y), no right click (returned); without, a '@'
	## (DS:0x5147B8) unless the text's last character is one (the text window returned:
	## await its print, then close it)
	var ww := 0x150 if labels.is_empty() else cols * 8 + 0x160
	var x := (MAIN_W - ww) >> 1
	var y := (MAIN_H - 0x60) >> 1
	if ww - 1 + x > MAIN_W:
		x = MAIN_W - ww
	if y + 0x5F > MAIN_H:
		y = MAIN_H - 0x60
	x = maxi(x, 0)
	y = maxi(y, 0)
	var tw := GameWindow.text_window(x, y, 0x28, 5, 1)
	var wins := [tw]
	var t := text
	if GameWindow.translated(t):
		t = GameWindow.fit(t, 0x28)            # (engine-side: a translation wraps at its words)
	if labels.is_empty():
		if not t.ends_with("@"):
			t += "@"
		tw.set_meta("text", t)
		_hold(wins)
		return tw
	tw.waits = false
	var ic := cols
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var sw := GameWindow.select_window(x + 0x150, y, 0, 0, 0, labels, ic, [], false)
	sw.role = "order"
	wins.append(sw)
	_hold(wins)
	tw.print_text(t)
	return sw


func _orders_sheet() -> void:
	## 指令書 (the player phase's region 15): the mission's WMES 0x1A2 (format_text without
	## arguments) in 0x43BA20's window without choices, its '@' waits, then closed
	busy = true
	var tw := open_order(msg(0x1A2), [])
	tw.role = "orders"
	await tw.print_text(str(tw.get_meta("text")))
	_close_window(tw)
	busy = false


func _height_menu() -> void:
	## 0x43A900: 南東 / 北東 / 北西 / 南西 (DS:0x50DD4D) in 4 columns at the panel's (0x68,
	## 0x110), a right click ending it; then the height map seen from that corner
	var labels := Flight.HEIGHT_MENU_LABELS.map(func(a): return GameData.exe_text(campaign, a))
	var gw := _panel_popup(0x68, 0x110, labels, 4, "height")
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v >= 0 and v < 4:
			height_map(v))


## 0x43A900's corners: [a0, a1, b0, b1, c0, c1, e0, e1] (the two profiles' ranges)
const HEIGHT_RANGES := [[1, 0x46, 2, 0x46, 1, 0x46, 2, 0x46], [0x45, 1, 2, 0x46, 1, 0x46, 0x44, 1],
		[0x45, 1, 0x44, 1, 0x45, 1, 0x44, 1], [1, 0x46, 0x44, 1, 0x45, 1, 2, 0x46]]


func _hm_raw(x: int, y: int) -> int:
	return w.H[x + MAP * y] if x >= 0 and x < MAP and y >= 0 and y < MAP else 0


func _hm_h(x: int, y: int) -> int:
	## height_at, less 0x1E above 0x3B (0x43A900's scale)
	var h := _hm_raw(x, y)
	return h - 0x1E if h > 0x3B else h


func _hm_c(x: int, y: int) -> int:
	## 0x46EC20: the tile's colour (DS:0x50DA28, the S layer's bytes 256-511)
	return w.terrain[256 + w.layer(w.T, x, y)] & 15 if w.terrain.size() >= 512 else 0


func _hm_odd(x: int, y: int, red := false) -> void:
	## a height below 0x14: the game's note "%d %dの高さが変" as a message line, red (0x4521C0,
	## DS:0x514740 / 0x514750) at a profile's first hex, plain (ui_message_line, 0x514760 /
	## 0x514770) in the relief. The game passes one number (the second %d reads its stack);
	## the engine prints both coordinates
	if _hm_raw(x, y) < 0x14:
		var t := GameData.exe_text(campaign, 0x514740, [x, y])
		say(t)
		if not auto_react:
			show_line(t, red)


func height_map(d: int) -> void:
	## 0x43A900 (display): a framed window of 0x37 x 15 rows of 16 px centred (the pattern
	## DS:0x50C9E8), 0x0C (DS:0x51473C); the two edge profiles
	## (0x46C370 lines, type 0, in the tiles' colours) over the corner's ranges; '@' and
	## 0x0C (DS:0x514780); the relief, rows from the far corner, each hex a column 6 px wide
	## (its top 2 px in the tile's colour, a mark of 2 x 6 px in 7 for an own unit or 4 for a
	## spotted enemy, under it colour 0, 0xB on the map's edge in the second half);
	## "最高地点は%d@" (DS:0x514784) with the highest scaled height; the window closes.
	## Heights above 0x3B count 0x1E less. The game draws the columns one by one.
	var gw := GameWindow.text_window((MAIN_W - (0x37 * 8 + 16)) >> 1, (MAIN_H - (15 * 16 + 16)) >> 1, 0x37, 15, 0)
	gw.role = "height_map"
	_hold([gw])
	busy = true
	var R: Array = HEIGHT_RANGES[d]
	var a0: int = R[0]
	var a1: int = R[1]
	var b0: int = R[2]
	var b1: int = R[3]
	var c0: int = R[4]
	var c1: int = R[5]
	var e0: int = R[6]
	var e1: int = R[7]
	var sa := signi(a1 - a0)
	var sb := signi(b1 - b0)
	var sc := signi(c1 - c0)
	var se := signi(e1 - e0)
	var odd := d & 1
	var xx := 0xE0
	var yb := 0x69
	var a := a0
	while a != a1:
		if odd == 0:
			_hm_odd(a, sb + b0, true)
		else:
			_hm_odd(b0 + sb, a, true)
		var h0 := _hm_h(a, sb + b0) if odd == 0 else _hm_h(b0 + sb, a)
		var x := xx
		var y := yb
		var b := b0
		while b != b1:
			var X := a if odd == 0 else b
			var Y := b if odd == 0 else a
			_hm_odd(X, Y)
			var h := _hm_h(X, Y)
			gw._rect(x, y - 3 * h0 + 0x3B, x - 6, y - 3 * h + 0x3C, 0, _hm_c(X, Y), 0)
			x -= 3
			y += 1
			h0 = h
			b += sb
		xx += 3
		yb += 1
		a += sa
	xx = 0xDD
	yb = 0x69
	var c := c0
	while c != c1:
		var h0 := _hm_h(se + e0, c) if odd == 0 else _hm_h(c, se + e0)
		var x := xx
		var y := yb
		var e := e0
		while e != e1:
			var X := e if odd == 0 else c
			var Y := c if odd == 0 else e
			var h := _hm_h(X, Y)
			gw._rect(x, y - 3 * h0 + 0x3B, x + 6, y - 3 * h + 0x3C, 0, _hm_c(X, Y), 0)
			x += 3
			y += 1
			h0 = h
			e += se
		xx -= 3
		yb += 1
		c += sc
	gw.queue_redraw()
	# the record's row (+0x24) = 0xE first: the '@' waits on the last row; then 0x0C clears the
	# window to its background, and the relief is drawn over it (one DIB: not see-through)
	gw._row = 0xE
	gw._col = 0
	await gw.print_text(GameData.exe_raw(campaign, 0x514780) if GameData.exe_raw(campaign, 0x514780) != "" else "@\u000c")
	var top := 0
	var row := 0x68
	xx = 0xE0
	var n := 2
	var k40 := 0x46
	while true:
		var px := 0
		var py := 0
		var dx := 0
		var dy := 0
		match d:
			0:
				py = row - 0x67
				px = 1
				dx = 1
				dy = -1
			1:
				px = row - 0x67
				dx = -1
				py = 0x46
				dy = -1
			2:
				px = 0x46
				dx = -1
				py = k40
				dy = 1
			3:
				dx = 1
				py = 1
				px = k40
				dy = 1
		var x := xx
		for i in n:
			top = _hm_column(gw, px, py, x, row, top, false)
			py += dy
			x += 6
			px += dx
		var last := row
		k40 -= 1
		n += 1
		row += 1
		xx -= 3
		if not last - 0x66 < 0x46:
			break
	var k50 := 1
	var k34 := 1
	k40 = 0x46
	while true:
		var px := 0
		var py := 0
		var dx := 0
		var dy := 0
		match d:
			0:
				dx = 1
				py = 0x46
				dy = -1
				px = k50
			1:
				px = 0x46
				dx = -1
				dy = -1
				py = k40
			2:
				dx = -1
				py = 1
				dy = 1
				px = k40
			3:
				px = 1
				dx = 1
				dy = 1
				py = k50
		if k40 > 0:
			var x := xx
			for i in 0x47 - k34:
				top = _hm_column(gw, px, py, x, row, top, true)
				py += dy
				x += 6
				px += dx
		k50 += 1
		k40 -= 1
		k34 += 1
		row += 1
		xx += 3
		if not k40 > 1:
			break
	gw.queue_redraw()
	# the record's row (+0x24) = 0xE before the print: the last of the 15 rows (+0x45 = 1 only
	# repaints each print at once)
	gw._row = 0xE
	gw._col = 0
	await gw.print_text(GameData.exe_text(campaign, 0x514784, [top]))
	_close_window(gw)
	busy = false


func _hm_column(gw: GameWindow, x: int, y: int, sx: int, row: int, top: int, edge: bool) -> int:
	## one hex of the relief at (sx, row), skipped at height 0: the highest height so far
	if _hm_raw(x, y) == 0:
		return top
	var h := _hm_h(x, y)
	if h > top:
		top = h
	var mark := -1
	var o := w.O[x + MAP * y] - 1 if x >= 0 and x < MAP and y >= 0 and y < MAP else -1
	if o != -1:
		var st := w.sb(o, 0x36)
		if st == 0:
			mark = 7
		elif st == 3 and w.ub(o, 0) & 0x10:
			mark = 4
	var b := row - 3 * h
	gw._rect(sx, row + (0x14 - h) * 3, sx + 5, b + 0x3D, 0, _hm_c(x, y), 2)
	if mark != -1:
		gw._rect(sx + 2, b + 0x3C, sx + 3, b + 0x38, 0, mark, 2)
	var under := 0xB if edge and (y == 1 or y == 0x46 or x == 1 or x == 0x46) else 0
	gw._rect(sx, row, sx + 5, b + 0x3E, 0, under, 2)
	return top


func _all_orders() -> void:
	## 一斉 (0x429540): 索敵 / 隠蔽 (DS:0x5142A4 / 0x5142B4) in a popup of 4 columns at the
	## cursor ((x & ~7) - 0x10, y - 0x10; kept inside by 0x452450's size), a right click
	## closing it; 0 every unit searches (Action.all_search, emulated), 1 every unit is asked
	## to conceal (Action.all_conceal, emulated)
	var labels := [GameData.exe_text(campaign, 0x5142A4), GameData.exe_text(campaign, 0x5142B4)]
	var ic := 4
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))     # (engine-side: a longer translation widens it)
	var ww := ic * 8 + 16
	var hh := (labels.size() + 1) * 16
	var m := _mouse_main()
	var x := (int(m.x) & 0xFFF8) - 0x10
	var y := int(m.y) - 0x10
	if ww - 1 + x > MAIN_W:
		x = MAIN_W - ww
	if hh - 1 + y > MAIN_H:
		y = MAIN_H - hh
	var gw := GameWindow.select_window(maxi(x, 0), maxi(y, 0), ic, 0, 0, labels, ic, [], true)
	gw.role = "all"
	_hold([gw])
	react_panel = null
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v == 0 or v == 1:
			_all_run(v))


func _all_run(v: int) -> void:
	## the units' questions wait on a worker thread (as the move's)
	busy = true
	if auto_react:
		_all_done(v, _all_rule(v))
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		var res := _all_rule(v)
		call_deferred("_all_finished", v, res))


func _all_rule(v: int) -> Array:
	if v == 0:
		return Action.all_search(w, _all_search_confirm)
	return Action.all_conceal(w, _all_conceal_answer)


func _all_search_confirm(u: int) -> bool:
	## step_search's 0x1C8 prompt for unit u (the view on it: set_target_mark / scroll_to):
	## its first choice searches, a right click cancels; "check the area" asks again (the
	## map stays in view, as the recon round's)
	call_deferred("_look_unit", u)
	var parts := GameData.prompt_parts(msg(0x1C8))
	var labels: Array = parts[1] if parts[1].size() >= 2 else [ui("UI_YES"), ui("UI_NO")]
	while true:
		var a: Variant = ask_choice(parts[0], [[labels[0], 0], [labels[1], 1], [ui("UI_CANCEL"), -2]], 0)
		if not (a is int and a == 1):
			return a is int and a == 0
	return false


func _all_conceal_answer(u: int) -> int:
	## WMES 0x1B0 (the cost, the AP, the cover of its hex) at the cursor, the view on u
	call_deferred("_look_unit", u)
	var cost := 3 if (w.ucrew(u, 8) >> 3) & 1 else 6
	return 0 if ask_prompt(msg(0x1B0, [cost, w.sb(u, 0xE), w.cover(u)]), true) else 1


func _look_unit(u: int) -> void:
	scroll_to_hex(w.pos(u).x, w.pos(u).y)    # (scroll_to 0x4F4730)
	overlay.queue_redraw()


func _all_finished(v: int, res: Array) -> void:
	move_thread.wait_to_finish()
	move_thread = null
	view_w = null
	_all_done(v, res)


func _all_done(v: int, res: Array) -> void:
	busy = false
	if v == 0:
		for k in res:
			if w.is_enemy(k):
				say_msg(0x1C7)                   # 0x47E790: "enemy discovered"
				say("  enemy found: %s" % unit_name(k))
	else:
		for k in res:
			say("%s conceals." % unit_name(k))
	_after_command()


func _arms_units() -> Array:
	## 0x4EA050 / 0x4EA2F0 / 0x4EA620 / 0x4EA950's units: crew c (= unit c, c below 64) with
	## +4 at most DS:0x50AD92, +2 = 0, +6 & 3 = 0, the unit's status (+0x36) 0, a machine,
	## active
	var out := []
	for c in 64:
		if w.cb(c, 4) <= w.ds16(0x50AD92) and w.cb(c, 2) == 0 and w.cb(c, 6) & 3 == 0 \
				and w.ub(c, 0x36) == 0 and w.ub(c, 0xC) != 0xFF and w.active(c):
			out.append(c)
	return out


func _centred_list(labels: Array, cols: int, role: String) -> GameWindow:
	## 0x40C090 centred in the main window (0x452450's size), a right click cancelling
	var ic := cols
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var n := labels.size()
	var ww := (ic + (3 if n > GameWindow.SCROLL_SHOWN else 0)) * 8 + 16
	var hh := (mini(n, GameWindow.SCROLL_SHOWN) + 1) * 16
	var gw := GameWindow.select_window(maxi(0, (MAIN_W - ww) >> 1), maxi(0, (MAIN_H - hh) >> 1), ic, 0, 0, labels, ic, [], true)
	gw.role = role
	_hold([gw])
	react_panel = null
	return gw


func _arms_menu() -> void:
	## 武装 (0x4E9D90): 0x40C090 of DS:0x51F8C8 / 0x51F8E0 / 0x51F8F8 (機体一覧, 武器一覧,
	## 備品一覧), 8 columns at ((x & ~7) - 0x18, y - 0x18) of the cursor (kept inside, not
	## below 0), a right click closing it
	var labels := [GameData.exe_text(campaign, 0x51F8C8), GameData.exe_text(campaign, 0x51F8E0), GameData.exe_text(campaign, 0x51F8F8)]
	var ic := 8
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(l))
	var ww := ic * 8 + 16
	var hh := (labels.size() + 1) * 16
	var m := _mouse_main()
	var x := (int(m.x) & 0xFFF8) - 0x18
	var y := int(m.y) - 0x18
	if ww - 1 + x > MAIN_W:
		x = MAIN_W - ww
	if hh - 1 + y > MAIN_H:
		y = MAIN_H - hh
	var gw := GameWindow.select_window(maxi(x, 0), maxi(y, 0), ic, 0, 0, labels, ic, [], true)
	gw.role = "arms"
	_hold([gw])
	react_panel = null
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v >= 0:
			_arms_list(v))


func _arms_list(kind: int) -> void:
	## 0x4EA050 (machines: the unit's +0xC), 0x4EA2F0 (launchers: each slot's, its pocket
	## state +1 & 0x30 not 0x20), 0x4EA620 (rounds: each pocket's with a count, its state
	## +1 & 0xC0 not 0x80), counted over _arms_units; rows "%-18s%2d" (DS:0x51F6C4) of the
	## name (DS:0x50C265 / 0x50BDE5 / 0x50C365) and the count, 0x14 columns centred; none:
	## 武装 ends; a right click ends it; a row: its units (0x4EA950)
	var counts := {}
	for c in _arms_units():
		match kind:
			0:
				var m := w.ub(c, 0xC)
				counts[m] = counts.get(m, 0) + 1
			1:
				for s in 6:
					var l := w.ub(c, 0xF + 2 * s)
					if l != 0xFF and w.ub(c, 0x10 + 2 * s) & 0x30 != 0x20:
						counts[l] = counts.get(l, 0) + 1
			2:
				for p in 12:
					var a := w.ub(c, 0x1B + 2 * p)
					var cs := w.ub(c, 0x1C + 2 * p)
					if a != 0xFF and cs & 0xC0 != 0x80 and cs & 0x3F != 0:
						counts[a] = counts.get(a, 0) + 1
	if counts.is_empty():
		return
	var t: Dictionary = GameData.tables(campaign)
	var ids := counts.keys()
	ids.sort()
	var labels := []
	for i in ids:
		var nm := ""
		match kind:
			0:
				var mn: Array = t.get("machine_names", [])
				nm = str(mn[i]) if i < mn.size() else ""
			1:
				nm = str(t.get("launcher_names", {}).get(str(i), ""))
			2:
				nm = str(t.get("ammo_names", {}).get(str(i), ""))
		labels.append(wsp("%-18s%2d", [nm, counts[i]]))
	var gw := _centred_list(labels, 0x14, "arms_list")
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v >= 0:
			_arms_who(kind, ids[v]))


func _arms_who(kind: int, id: int) -> void:
	## 0x4EA950: _arms_units with the machine (0x4EA2D0), a slot's launcher (0x4EA5D0) or a
	## pocket's round with a count (0x4EA900); rows "%-14s" of "%s %s" (given, family), 0xE
	## columns centred; a right click: the list again; a unit: scroll_to and its command menu
	var who := []
	for c in _arms_units():
		var ok := false
		match kind:
			0:
				ok = w.ub(c, 0xC) == id
			1:
				for s in 6:
					ok = ok or w.ub(c, 0xF + 2 * s) == id
			2:
				for p in 12:
					ok = ok or (w.ub(c, 0x1B + 2 * p) == id and w.ub(c, 0x1C + 2 * p) & 0x3F != 0)
		if ok:
			who.append(c)
	if who.is_empty():
		_arms_list(kind)
		return
	var crew_names: Array = names.crew
	var labels := []
	for c in who:
		var n := w.cb(c, 0)
		var nm: Array = crew_names[n] if n < crew_names.size() else ["", ""]
		labels.append(wsp("%-14s", [wsp("%s %s", [nm[0], nm[1] if nm.size() > 1 else ""])]))
	var gw := _centred_list(labels, 0xE, "arms_who")
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v < 0:
			_arms_list(kind)
			return
		var u: int = who[v]
		_select(u)
		scroll_to_hex(w.pos(u).x, w.pos(u).y)    # scroll_to
		open_command_menu(u, _arms_who.bind(kind, id)))   # (then its list again)


func _units_list() -> void:
	## 部隊 (0x4EFC60 / 0x4EFD10): the active own units 0-39 sorted by AP (+0xE) from the
	## highest (0x4EFD10's exchange sort), each WMES 0x1BC of 0x70, the pilot's given name
	## DS:0x50BCB5, the machine's code DS:0x50C2E5, 0x4F1780's colour << 4 | 0xF and 100 -
	## condition (+0xD), 0x7F and the AP, 0x7F and Cover (+0 bit 0x20) / "  --- ", 0x4F and
	## Stack (+1 & 0xC = 8 or +1 & 0x30 = 0x20) / 0x7F and "  --- ", 0x7F and Carry (+0x34
	## not 0xFF) / "  --- "; a select window (0x40C090) of 0x36 columns centred in the main
	## window, a right click closing it; a unit is scrolled to and its command menu opens,
	## looping after each command as unit_command_menu does; its right click: the list again
	## (0x4EFC60 loops)
	var ids := []
	for u in 40:
		if w.active(u) and not w.is_enemy(u):
			ids.append(u)
	if ids.is_empty():
		return
	for i in ids.size():
		for j in range(i, ids.size()):
			if w.sb(ids[i], 0xE) < w.sb(ids[j], 0xE):
				var t: int = ids[i]
				ids[i] = ids[j]
				ids[j] = t
	var codes: Array = GameData.tables(campaign).get("machine_codes", [])
	var crew_names: Array = names.crew
	var dash := GameData.exe_text(campaign, 0x51FB30)
	var labels := []
	for u in ids:
		var n := w.ucrew(u, 0)
		var given: String = str(crew_names[n][0]) if n < crew_names.size() else ""
		var m := Pd2World.s8(w.ub(u, 0xC))
		var dmg := 100 - w.ub(u, 0xD)
		var cc := 7 if dmg < 0x32 else (4 if dmg > 0x4A else 15)
		var p1 := w.ub(u, 1)
		var stack := (p1 & 0xC) == 8 or (p1 & 0x30) == 0x20
		labels.append(SortieView.fmt(msg_raw(0x1BC), [0x70, given, str(codes[m]) if m >= 0 and m < codes.size() else "",
			cc << 4 | 0xF, dmg, 0x7F, w.sb(u, 0xE), 0x7F,
			GameData.exe_text(campaign, 0x51FB18) if w.ub(u, 0) & 0x20 else dash,
			0x4F if stack else 0x7F, GameData.exe_text(campaign, 0x51FB20) if stack else dash,
			0x7F, GameData.exe_text(campaign, 0x51FB28) if w.ub(u, 0x34) != 0xFF else dash]))
	var ic := 0x36
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(l))
	var n_ := labels.size()
	var ww := (ic + (3 if n_ > GameWindow.SCROLL_SHOWN else 0)) * 8 + 16
	var hh := (mini(n_, GameWindow.SCROLL_SHOWN) + 1) * 16
	var gw := GameWindow.select_window(maxi(0, (MAIN_W - ww) >> 1), maxi(0, (MAIN_H - hh) >> 1), ic, 0, 0, labels, ic, [], true)
	gw.role = "units"
	_hold([gw])
	react_panel = null
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v < 0 or v >= ids.size():
			return
		var u: int = ids[v]
		_select(u)
		scroll_to_hex(w.pos(u).x, w.pos(u).y)    # scroll_to
		open_command_menu(u, _units_list))      # (then the list again: 0x4EFC60 loops)


var panel_unit := -1              # a unit the panel shows that isn't the selected one (0x466790)


var panel_ds := -1                # DS:0x50DE02: the unit 0x466790 last showed (-1 at a mission's
								  # load, 0x466760, and at a refresh that closes the radar)


func panel_refresh() -> void:
	if info_panel and is_instance_valid(info_panel):
		info_panel.unit = panel_unit if panel_unit != -1 and shown_w().active(panel_unit) else selected
		info_panel.refresh()
		panel_ds = info_panel.unit


func refresh_panels(full := true) -> void:
	## ui_refresh_panels 0x4363D0: with DS:0x50DD44 at 1, 0x43F060 closes the radar (its
	## windows; the grid freed, so grid_init clears it next time), 0x466790(0, -1) (the
	## panel's unit -1) and the flag to 0. (full false: mission_loop's stage-2 test, 0x43F060
	## and the flag only.) Any thread.
	if w.radar != 1:
		return
	w.radar = 0
	w.grid.fill(0)
	if full:
		panel_ds = -1
	call_deferred("radar_hide")


func _set_mode(m: String) -> void:
	mode = m
	fire_marks = []
	_update_move_map()


func _fire_command(m: String) -> void:
	## the fire commands' own start (cmd_fire 0x425AF0): the weapon picker in the command's
	## mode (0 normal, 1 aimed, 6 anti-air); a slot goes to its target map, a magazine to
	## the slot menu as the picker's column (both arms broken: 0x1B9), a right click back
	## to moving. Without a window (auto_react), as before: the mode with the current slot.
	if selected == -1 or busy or mission_over or auto_react or not FIRE_MODES.has(m):
		_set_mode(m)
		return
	var u := selected
	fire_list = false
	_open_weapon(u, FIRE_MODES[m], 0, func(v: int):
		if v == -2:
			_set_mode("")
			_command_over()
		elif v < 4:
			slot = v
			_set_mode(m)
			_fire_range_question(_fire_start.bind(m))
		else:
			_set_mode(m)
			slot = v - 4
			_cmd_slot_menu())


func _set_move_mode(i: int) -> void:
	move_mode = i
	_update_move_map()


func _set_slot(i: int) -> void:
	slot = i
	_update_move_map()


func _select(u: int) -> void:
	selected = u
	panel_unit = -1
	slot = 0
	for k in 4:
		if w.launcher_id(u, k) != -1:
			slot = k
			break
	_update_move_map()


func _update_move_map() -> void:
	mm = null
	fire_map = null
	move_dests = []
	if selected != -1 and w.active(selected):
		mm = Move.move_map(w, selected, move_mode)
		if Action.move_refusal(w, selected) == -1:
			move_dests = Action.move_destinations(w, selected, mm)
		if mode in FIRE_MODES and w.launcher_id(selected, slot) != -1:
			fire_map = Action.fire_target_map(w, selected, slot, FIRE_MODES[mode])
		elif mode == "item" and w.pocket_ammo(selected, item_pocket) != -1:
			fire_map = Action.fire_target_map(w, selected, 0x80 + item_pocket, 0)
	_refresh_info()
	overlay.queue_redraw()


func _next_unit() -> void:
	var alive := squad.filter(func(u): return w.active(u))
	if alive.is_empty():
		return
	var i := alive.find(selected)
	_select(alive[(i + 1) % alive.size()])
	scroll_to_hex(w.pos(selected).x, w.pos(selected).y)


func _view_on(u: int) -> bool:
	## the map window's origin is the one scroll_to would give for u's hex
	var v := map_view_cells()
	var p := w.pos(u)
	var ox := maxi(1, mini(p.x - ((v.size.x - 1) >> 1), 0x47 - v.size.x))
	var oy := maxi(1, mini(p.y - ((v.size.y - 1) >> 1), 0x47 - v.size.y))
	return v.position == Vector2i(ox, oy)


func _show_unit(u: int) -> void:
	## 0x466790: the panel shows u (an own unit is the selected one)
	if u < 0:
		return
	scroll_to_hex(w.pos(u).x, w.pos(u).y)
	if w.sb(u, 0x36) == 0:
		_select(u)
	else:
		panel_unit = u
	panel_refresh()


func face_click(back: bool) -> void:
	## 0x47AC70 case 4 (a left click on the face) and case -2 inside (8, 0x30)-(0x57, 0x8F)
	## (a right click): with no active panel unit, view_first_doll; when the view is not on
	## the panel's unit, scroll_to it; else the next (back: the previous) active own unit by
	## index: forward from it (an enemy's: from 0), past 0xFD view_first_doll; back from it
	## (an enemy's: from 0x28) down to 0, then once more from 0x27
	if busy or mission_over:
		return
	var u: int = info_panel.unit if info_panel and is_instance_valid(info_panel) else selected
	if u < 0 or not w.active(u):
		for k in 254:
			if w.active(k) and not w.is_enemy(k):
				_show_unit(k)
				return
		return
	if not _view_on(u):
		scroll_to_hex(w.pos(u).x, w.pos(u).y)
		return
	var own := func(k: int) -> bool: return w.active(k) and w.sb(k, 0x36) == 0
	if not back:
		var k := 0 if w.sb(u, 0x36) > 2 else u
		k += 1
		while k <= 0xFD and not own.call(k):
			k += 1
		if k > 0xFD:
			for f in 254:
				if own.call(f):
					_show_unit(f)
					return
			return
		_show_unit(k)
		return
	var start := 0x28 if w.sb(u, 0x36) > 2 else u
	for wrap in 2:
		var k := start - 1
		while k >= 0 and not own.call(k):
			k -= 1
		if k >= 0:
			_show_unit(k)
			return
		start = 0x28


func _click(h: Vector2i) -> void:
	if not w.on_map(h.x, h.y):
		return
	var o := w.O[h.x + MAP * h.y] - 1
	if mode == "":
		# command_loop 0x4EF600 (ui_map_click 0x47AC70 mode 0): an own unit's hex opens its
		# command menu; an ally's (side 1-2), or a spotted enemy's (+0 bit 0x10, or option
		# 0x40), shows it in the panel (0x466790)
		if o != -1 and w.sb(o, 0x36) == 0 and o in squad:
			_select(o)
			if w.active(o):
				open_command_menu(o)
		elif o != -1 and (w.sb(o, 0x36) < 3 or w.ub(o, 0) & 0x10 or options & 0x40):
			panel_unit = o
			panel_refresh()
			if w.sb(o, 0x36) >= 3 and options & 0x40 and not busy:
				# (option 0x40: then 0x4E8930(unit, 1), the machine status window with
				# 0x467880's three windows; a pick only closes it)
				_enemy_status(o)
		return
	if selected == -1 or not w.active(selected):
		return
	if mode == "carry":
		_cmd_carry_click(h)
		return
	if mode == "item":
		_cmd_item_click(h)
		return
	if mode == "move":
		_cmd_move(h)
	else:
		_cmd_fire(h, FIRE_MODES[mode])


# --- commands ------------------------------------------------------------------

# --- the game's messages ------------------------------------------------------------

func msg_raw(id: int) -> String:
	## a battle message's format, its codes kept (for the list windows' coloured columns)
	return GameData.battle_raw(campaign, id, mission_index)


func msg(id: int, args := []) -> String:
	## a battle message (WMES.PCK, the mission's entry), translated and formatted as format_text does
	return GameData.battle_text(campaign, id, args, mission_index)


func intercept_names(t: int) -> Array:
	## 0x1E5's strings: given name (DS:0x50BCB5), family name (DS:0x50BD4D), both indexed by
	## crew_name_id (0x47C4D0: crew +0, or 1 without a crew), and the machine (DS:0x50C265,
	## the campaign's machine names)
	var tables := GameData.tables(campaign)
	var id := w.sb(t, 0xB)
	id = 1 if id < 0 else Pd2World.s8(w.ucrew(t, 0))
	var names: Array = tables.crew_names
	var mach: Array = tables.machine_names        # the campaign's set (0x409240 copies it to DS:0x50C265)
	var nm: Array = names[id] if id >= 0 and id < names.size() else ["", ""]
	return [nm[0], nm[1], mach[w.ub(t, 0xC)] if w.ub(t, 0xC) < mach.size() else ""]


func say_msg(id: int, args := []) -> void:
	## a message line (ui_message_line 0x452300), also in the log
	var t := msg(id, args)
	say(t.replace("@", "\n").strip_edges())
	if auto_react:
		return
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		script_window(line_wait.bind(t, false))     # (0x452300 waits for its click: so does the flow)
	else:
		show_line(t)


func ui(key: String) -> String:
	return GameData.ui_text(key)


func uif(key: String, args: Array) -> String:
	## a UI text with format arguments; without the translations (OpenPD2) the bare key
	var t := ui(key)
	return t % args if t.find("%") != -1 else t


func _cmd_move(h: Vector2i) -> void:
	## The move command (Action.player_move, from unit_command_menu 0x4EE8D0): only the
	## marked hexes take a click; the prompts and the mine dialogs are asked on the way.
	if mm == null:
		return
	var u := selected
	var why := Action.move_refusal(w, u)
	if why != -1:
		say_msg(why)
		_command_over()
		return
	if not h in move_dests:
		return
	busy = true
	if auto_react:
		_move_done(u, h, Action.player_move(w, rng, u, h.x, h.y, move_mode, mm, hooks, false, alert))
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(_move_worker.bind(u, h, mm))


func _move_worker(u: int, h: Vector2i, map: Move.MoveMap) -> void:
	var res := Action.player_move(w, rng, u, h.x, h.y, move_mode, map, hooks, false, alert)
	call_deferred("_move_finished", u, h, res)


func _move_finished(u: int, h: Vector2i, res: Array) -> void:
	move_thread.wait_to_finish()
	move_thread = null
	view_w = null
	_move_done(u, h, res)


func _move_done(u: int, h: Vector2i, res: Array) -> void:
	busy = false
	var kind: Variant = res[0]
	var r: Variant = res[1]
	if kind == "melee" and r != null:
		say("%s attacks in melee: %s" % [unit_name(u),
			["the defender falls", "both stand", "the attacker falls", "both fall"][r]])
	elif (kind == "walk" or kind == "path") and r != null:
		if r & 1:
			say("%s: contact." % unit_name(u))
		if r & 4 or not w.active(u):
			say("%s lost." % unit_name(u))
	# the move entry's loop (0x4EE8D0): clicks go on while the unit can move; then the
	# menu again, unless its AP are spent
	if not (w.active(u) and Action.can_move(w, u)):
		_set_mode("")
		if w.active(u) and w.sb(u, 0xE) == 0:
			_loop_u = -1
			_loop_back = Callable()
	_after_command()


# --- the move command's questions --------------------------------------------------

func ask_prompt(text: String, default: bool) -> bool:
	## ui_prompt_at_cursor (0x47EBE0): the choices are written in the message; 0 = the first,
	## a right click the second
	var parts := GameData.prompt_parts(text)
	var labels: Array = parts[1] if parts[1].size() >= 2 else [ui("UI_YES"), ui("UI_NO")]
	return ask_choice(text, [[labels[0], true], [labels[1], false]], default, "prompt")


## ui_message_box's buttons by caller (the kind each call site pushes): 0 了解 / 中止
## (DS:0x510444 / 0x51044C), 1 実行 / 中止 (0x510454 / 0x51045C)
const BOX_LABELS := [[0x510444, 0x51044C], [0x510454, 0x51045C]]


func ask_box(text: String, default: bool, kind := 0) -> bool:
	## ui_message_box (0x451FB0): the game reads non-zero as yes (step_mine_found 0x4756A0)
	var l: Array = BOX_LABELS[kind]
	return ask_choice(text, [[GameData.exe_text(campaign, l[0]), true], [GameData.exe_text(campaign, l[1]), false]],
			default, "box")


func ask_message(text: String) -> void:
	## TACTICS3 ovseg 18 0xDFC(text, 0) on a worker thread (Turn.message_window_pc98): the
	## window until its '@' is clicked. scripted: one answer taken; auto_react: not shown.
	if not scripted.is_empty():
		scripted.pop_front()
		return
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	call_deferred("_open_message", text)
	waiting_on = "_open_message"
	react_sem.wait()
	waiting_on = ""


func _open_message(text: String) -> void:
	## the window in Plus Dash's frames (40 x 5 at (0x98, 0x90), 16 px lines), a translated
	## text fitted to its 40 columns; the printer waits at the '@'
	var hold: Control = null
	var tw: GameWindow = null
	for e in Turn.message_window_pc98(text):
		match str(e[0]):
			"open":
				hold = Control.new()
				hold.size = Vector2(MAIN_W, MAIN_H)
				hold.mouse_filter = Control.MOUSE_FILTER_STOP
				tw = GameWindow.text_window(int(e[1]), int(e[2]), int(e[3]), int(e[4]), 1)
				tw.role = "message"
				tw.mouse_filter = Control.MOUSE_FILTER_IGNORE
				hold.add_child(tw)
				var gw := tw
				hold.gui_input.connect(func(ev: InputEvent):
					if ev is InputEventMouseButton and ev.pressed:
						gw.outside(ev.button_index))
				_win_root().add_child(hold)
			"text":
				var t: String = e[1]
				if GameWindow.translated(t):
					t = GameWindow.fit(t, 0x28)
				await tw.print_text(t)
			"close":
				if is_instance_valid(hold):
					hold.queue_free()
	_answer_reaction(0)


func ask_choice(text: String, options: Array, default: Variant, kind := "list") -> Variant:
	## Called on a worker thread (the move, the computer's turn): shows the question on the
	## main thread and waits for the answer. auto_react: the default, without asking.
	## kind: "prompt" (0x47EBE0), "box" (0x451FB0) or "list" (a select window, 0x40C090)
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react:
		return default
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		push_error("ask_choice on the main thread: %s" % text)   # would wait forever
		return default
	call_deferred("_open_choice", text, options, kind)
	waiting_on = "_open_choice"
	react_sem.wait()
	waiting_on = ""
	return react_answer


# --- the game's list windows (0x40C090) drawn from their message formats ------------

func pal_color(code: int) -> Color:
	## a %b colour code (format_text: byte 1 + code): the window printer 0x438FE0 takes its
	## high nibble into the 16-colour palette (DS:0x554B28, the battle's: the import's
	## tactical palette), each channel + 10
	var pal: Array = GameData.palette
	var i := (code >> 4) & 0xF
	if i >= pal.size():
		return Color.WHITE
	return Color8(mini(int(pal[i][0]) + 10, 255), mini(int(pal[i][1]) + 10, 255), mini(int(pal[i][2]) + 10, 255))


func text_cells(fmt: String, args: Array) -> Array:
	## a message format cut at its %b colour codes: [[text, colour code]], each part
	## formatted with its own arguments (format_text, which skips %b)
	var out := []
	var parts := fmt.split("%b")
	var ai := 0
	for pi in parts.size():
		var part: String = parts[pi]
		var code := 0xFF
		if pi > 0:
			code = int(args[ai]) if ai < args.size() else 0xFF
			ai += 1
		var n := 0
		var i := 0
		while i < part.length():
			if part[i] == "%":
				if i + 1 < part.length() and part[i + 1] == "%":
					i += 2
					continue
				if part.substr(i + 1, 1) != "a":      # (%aHH, a colour of its own: no argument)
					n += 1
			i += 1
		var sub := args.slice(ai, ai + n)
		ai += n
		if part != "":
			out.append([GameData.format_text(part, sub), code])
	return out


func _unit_row_fmt() -> String:
	## WMES 0x1C4 ("%b%12s %8s %8s %14s %b%2d%% %b%s"). Engine-side, outside Japanese: the
	## machine's column at 16, the width names.csv fits the machines' names to (the table then
	## sized to its rows: pick_table_cols)
	var f := msg_raw(0x1C4)
	return f if GameData.language == "ja" else f.replace("%14s", "%16s")


func pick_table_cols(cols: int) -> int:
	## the game's width for a table of the game's rows; outside Japanese its widest row (0)
	return cols if GameData.language == "ja" else 0


func support_unit_rows(rows: Array) -> Array:
	## 0x4DFE70's rows (WMES 0x1C4, as 0x4E3230's): the call sign, the pilot's names, the
	## machine, the damage, the state (SHIFT / BUSY / SUPPORT / STAND BY by
	## Strike.support_units, its colour); state 1 is refused (the list opens again)
	var out := []
	for rw in rows:
		var k: int = rw[0]
		var g := Ai.unit_group(w, k)
		var cond := w.ub(k, 0xD)
		var cc := 0x7F if cond >= 0x32 else (0xFF if cond >= 0x23 else 0x4F)
		var c := w.ucrew(k, 0)
		var cn: Array = names.crew
		var given: String = _name_part(cn[c][0] if c < cn.size() else "", 8, true)
		var family: String = _name_part(cn[c][1] if c < cn.size() and cn[c].size() > 1 else "", 8, false)
		var mn: Array = names.machine
		var m := Flight.s8(w.ub(k, 0xC))
		var sign := _sign_fit(Flight.gb(w, g, 1), 12) if g >= 0 else ""
		var args := [0xFF, sign, given, family, mn[m] if m >= 0 and m < mn.size() else "", cc,
				100 - cond, rw[3], GameData.exe_text(campaign, rw[2])]
		out.append({"cells": text_cells(_unit_row_fmt(), args), "refused": rw[1] == 1})
	return out


func cb_unit_rows(units: Array) -> Array:
	## 0x4E3230's rows (WMES 0x1C4): the group's call sign, the pilot's names, the machine,
	## the damage (100 - condition; colour by condition: below 35, 35-49, 50 up) and the
	## group's state (SHIFT / BUSY / SUPPORT / STAND BY); a row not standing by is refused
	var rows := []
	for k in units:
		var g := Ai.unit_group(w, k)
		var fl := Flight.gb(w, g, 2) & 0xC0
		var state := 0x51F3D0                  # STAND BY (exe texts: SHIFT, BUSY, SUPPORT, STAND BY)
		var sc := 0xFF
		var refused := true
		if fl == 0:
			if w.ub(k, 6) == 1 or w.ub(k, 6) == 2:
				state = 0x51F3C8
				sc = 0x4F
			else:
				refused = false
		elif fl == 0x40:
			state = 0x51F3B8
			sc = 0x4F
		else:
			state = 0x51F3C0
			sc = 0x4F
		var cond := w.ub(k, 0xD)
		var cc := 0x7F if cond >= 0x32 else (0xFF if cond >= 0x23 else 0x4F)
		var c := w.ucrew(k, 0)
		var cn: Array = names.crew
		var given: String = _name_part(cn[c][0] if c < cn.size() else "", 8, true)
		var family: String = _name_part(cn[c][1] if c < cn.size() and cn[c].size() > 1 else "", 8, false)
		var mn: Array = names.machine
		var m := Flight.s8(w.ub(k, 0xC))
		var args := [0xFF, _sign_fit(Flight.gb(w, g, 1), 12), given, family,
				mn[m] if m >= 0 and m < mn.size() else "", cc, 100 - cond, sc, GameData.exe_text(campaign, state)]
		rows.append({"cells": text_cells(_unit_row_fmt(), args), "refused": Strike.cb_unit_refused(w, k)})
	return rows


func cb_slot_rows(u: int, g: int, tg: int) -> Array:
	## 0x4E0450's rows (WMES 0x1C6 + 0x200, an empty slot 0x1D0) for unit u of group g
	## against group tg's position (-1: the fire point DS:0x50AD95): each column is red
	## (0x4F) and the row refused when out of range (types 5 or missiles), of the wrong
	## kind for the group's type, without accuracy or ground attack (unless warhead 8),
	## without rounds, or broken (state 2)
	var rows := []
	var tx := w.fire_point.x
	var ty := w.fire_point.y
	if tg >= 0:
		tx = Flight.s8(Flight.gb(w, tg, 0x16))
		ty = Flight.s8(Flight.gb(w, tg, 0x17))
	var gt := Flight.gb(w, g, 0x21) & 0xF0
	var gx := Flight.s8(Flight.gb(w, g, 0x16))
	var gy := Flight.s8(Flight.gb(w, g, 0x17))
	for s in 6:
		var lid := w.launcher_id(u, s)
		if lid == -1:
			rows.append({"cells": text_cells(msg_raw(0x1D0), [0x40]), "refused": true})
			continue
		var bad := false
		var rng_ := w.weapon_range(u, s) & 0xFF
		var kind := w.mem8(0x50B1D5 + 17 * lid + 8) >> 5
		var radius := w.mem8(0x50B1D5 + 17 * lid + 9) & 7
		var rc := 0xFF
		if gt == 0x50 or kind == 2:
			if rng_ * 10 < Ai.grid_distance(gx, gy, tx, ty):
				rc = 0x4F
				bad = true
		var kc := 0xFF
		if tg >= 0 and ((gt == 0x50 and kind != 1) or ((gt == 0x30 or gt == 0x40) and kind != 2)):
			kc = 0x4F
			bad = true
		var acc := w.mem8(0x50B1D5 + 17 * lid + 2)
		var wh := w.warhead(u, s)
		var acs := GameData.exe_text(campaign, 0x50CBE1)        # a launcher without accuracy
		var ac := 0xFF
		if acc != 0xFF:
			if acc == 0 and wh != 8:
				acs = " 0"
				ac = 0x4F
				bad = true
			else:
				acs = "%d%d" % [(acc / 10) % 10, acc % 10]
		var atk := Move.final_attack(w, u, s, false) & 0xFF
		var tc := 0xFF
		if atk == 0 and wh != 8:
			tc = 0x4F
			bad = true
		var cnt := w.slot_count(u, s)
		var cs := "x" + ("%d%d" % [(cnt / 10) % 10, cnt % 10] if cnt != 0 else " 0")
		var nc := 0xFF
		if cnt == 0:
			nc = 0x4F
			bad = true
		var st := w.slot_state(u, s)
		var sc := 0xFF
		var stt: String = GameData.exe_text(campaign, [0x51F6B4, 0x51F6B8, 0x51F6BC][st]) if st >= 0 and st <= 2 else ""
		if st == 2:
			sc = 0x4F
			bad = true
		var ln: Dictionary = GameData.tables(campaign).get("launcher_names", {})
		var an: Dictionary = GameData.tables(campaign).get("ammo_names", {})
		var a := w.ammo_id(u, s)
		var cells := text_cells(msg_raw(0x1C6), [0x40 if bad else 0xF0, str(ln.get(str(lid), "")), rc, rng_, ac, acs,
				tc, atk, kc, _kind_char(kind), 0xFF, radius])
		cells.append_array(text_cells(msg_raw(0x200), [str(an.get(str(a), "")), nc, cs, sc, stt]))
		# (the game's argument: tg + 1, 0 for the fire point; the colours above are display)
		rows.append({"cells": cells, "refused": Strike.cb_slot_refused(w, u, g, tg + 1 if tg >= 0 else 0, s)})
	return rows


func _kind_char(kind: int) -> String:
	## the launcher kind's letter: DS:0x50CBAA[kind]
	var t := GameData.exe_text(campaign, 0x50CBAA)
	return t[kind] if kind < t.length() else " "


func ask_select(x: int, y: int, labels: Array, cols: int, role := "") -> int:
	## 5AC:A61 on a worker thread: a select window of `cols` columns at (x, y) (kept inside the
	## main window), the row picked or -2 (a right click). auto_react / the main thread: -2.
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return -2
	call_deferred("_open_select", x, y, labels, cols, role)
	waiting_on = "_open_select"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func ask_adv_info(u: int, info: Array) -> void:
	## TACTICS3 ovseg 10 0x957 on a worker thread: its three windows (Turn.info_window_pc98's
	## [picture, 0x1E2's arguments, 0x1E3's]) until a click (5AC:159D), then closed
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	call_deferred("_open_adv_info", u, info)
	waiting_on = "_open_adv_info"
	react_sem.wait()
	waiting_on = ""


func _adv_info_arg(v: Variant) -> Variant:
	if not v is Array:
		return v
	var i := int(v[1])
	if str(v[0]) == "machine":
		var mn: Array = GameData.tables(campaign).machine_names
		return mn[i] if i >= 0 and i < mn.size() else ""
	var nm: Array = names.crew[i] if i >= 0 and i < names.crew.size() else ["", ""]
	return nm[0 if str(v[0]) == "given" else 1]


const _ADV_STATES := [0x51FB18, 0x51FB20, 0x51FB28]


func _adv_row_arg(v: Variant) -> Variant:
	## Turn.unit_list_rows_pc98's names: ["code", m] the name table's 320 + m (DS:0x5A6E),
	## ["given", c] DS:0x5756's entry c (given names, then family names, then the name
	## table; below 0 a word before the table: "", the game's crews never are), ["state", k]
	## TACTICS3's DS:0x88FC + 6 k ("Cover" / "Stack" / "Carry", Plus Dash's same words and
	## their translations; 3 " --- ", one space shorter than Plus Dash's)
	if not v is Array:
		return v
	var i := int(v[1])
	var tnames: Array = GameData.tables(campaign).get("names", [])
	match str(v[0]):
		"code":
			return str(tnames[320 + i]) if 320 + i >= 0 and 320 + i < tnames.size() else ""
		"given":
			if i < 0:
				return ""
			if i < 76:
				var nm: Array = names.crew[i % 38] if i % 38 < names.crew.size() else ["", ""]
				return str(nm[0 if i < 38 else 1])
			return str(tnames[i - 76]) if i - 76 < tnames.size() else ""
	if i >= 3:
		return " --- "
	var t := GameData.exe_raw(campaign, _ADV_STATES[i])
	return t if t != "" else ["Cover", "Stack", "Carry"][i]


func _open_adv_info(u: int, info: Array) -> void:
	# 5AC:954 (frame, x, y, columns, rows, ...): the picture (0x8A, 0x10) 14 x 10, the pilot
	# (0, 0) 15 x 11, the machine (0x108, 0x40) 16 x 7
	var w0 := GameWindow.text_window(0x8A, 0x10, 14, 10, 0)
	w0.black = true
	w0.clear()
	w0.blit("%s/images/hidan/%02d.bmp" % [GameData.ROOT, int(info[0])], 8, 4)
	MachineStatus.damage(w0, w, u)
	var w1 := GameWindow.text_window(0, 0, 15, 11, 0)
	w1.waits = false
	var w2 := GameWindow.text_window(0x108, 0x40, 16, 7, 0)
	w2.waits = false
	var hold := _hold([w1, w0, w2])
	react_panel = null
	w1.print_text(GameWindow.coded(text_cells(msg_raw(0x1E2), (info[1] as Array).map(_adv_info_arg))))
	w2.print_text(GameWindow.coded(text_cells(msg_raw(0x1E3), (info[2] as Array).map(_adv_info_arg))))
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and is_instance_valid(hold):
			hold.queue_free()
			_answer_reaction(0))


func _open_select(x: int, y: int, labels: Array, cols: int, role := "") -> void:
	## (TACTICSn's 5AC:A61: 12 rows shown when the list fits, DS:0x5E27 being set at start)
	var n := labels.size()
	var sh := 12 if n <= 12 else GameWindow.SCROLL_SHOWN
	var ww := (cols + (3 if n > sh else 0)) * 8 + 16
	var hh := (mini(n, sh) + 1) * 16
	var gw := GameWindow.select_window(clampi(x, 0, maxi(0, MAIN_W - ww)), clampi(y, 0, maxi(0, MAIN_H - hh)),
			cols, 0, 0, labels, cols, [], true, 12)
	if role != "":
		gw.role = role
	_hold([gw])
	react_panel = null
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		_answer_reaction(v if v >= 0 else -2))


func ask_table(title: String, header: Array, rows: Array, cancel: int, cols := 0) -> int:
	## a list window on a worker thread: a row's index, or cancel; refused rows keep the
	## list open (0x4E3230 / 0x4E0450). auto_react / the main thread: cancel. title is the
	## engine's own hint (the game shows none); cols the game's width (0: the rows' widest).
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return cancel
	call_deferred("_open_table", title, header, rows, cancel, cols)
	waiting_on = "_open_table"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func open_table(header: Array, rows: Array, cols: int) -> GameWindow:
	## the pickers' windows: with a header (ui_pocket_picker 0x4E95C0, 45 columns; the slot
	## picker 0x4E0450, 49) a one-line window (font 16 px) at ((640 - w) / 2, 400 / 2 - 0x20)
	## and the rows' select window under it (+0x20); without (0x4E3230, 59) the rows
	## centred both ways; w and h from 0x452450 (10 rows shown, 3 columns more scrolling),
	## kept inside the main window
	var n := rows.size()
	var lw := (cols + (3 if n > GameWindow.SCROLL_SHOWN else 0)) * 8 + 16
	var lh := (mini(n, GameWindow.SCROLL_SHOWN) + 1) * 16
	var x := (MAIN_W - lw) >> 1
	if x + lw - 1 > MAIN_W:
		x = MAIN_W - lw
	x = maxi(x, 0)
	var labels := rows.map(func(r): return GameWindow.coded(r.cells))
	var wins := []
	var y: int
	if header.is_empty():
		y = maxi(0, (MAIN_H - lh) >> 1)
	else:
		y = (MAIN_H >> 1) - 0x20
		if lh + 0x1F + y > MAIN_H:
			y = MAIN_H - (lh + 0x20)
		y = maxi(y, 0)
		var hd := GameWindow.text_window(x, y, cols, 1, 0)
		hd.waits = false
		hd.print_text(GameWindow.coded(header))
		wins.append(hd)
		y += 0x20
	var lst := GameWindow.select_window(x, y, cols, 0, 0, labels, cols, [], true)
	wins.append(lst)
	_hold(wins)
	return lst


func _open_table(title: String, header: Array, rows: Array, cancel: int, cols := 0) -> void:
	if cols <= 0:
		for r in rows:
			cols = maxi(cols, GameWindow.text_cols(GameWindow.coded(r.cells)))
		cols = maxi(cols, GameWindow.text_cols(GameWindow.coded(header)))
	var lst := open_table(header, rows, cols)
	# (the rows the game refuses, for the tests' driver: a refused pick keeps the list open)
	lst.set_meta("refused", rows.map(func(r): return bool(r.refused)))
	lst.chosen.connect(func(v: int):
		if v == -2:
			_answer_reaction(cancel)
		elif v >= 0 and v < rows.size() and not rows[v].refused:
			_answer_reaction(v))


func _cells_label(cells: Array) -> RichTextLabel:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.scroll_active = false
	l.custom_minimum_size = Vector2(560, 0)
	l.add_theme_font_override("normal_font", list_font())
	l.add_theme_font_size_override("normal_font_size", 12)
	var t := ""
	for c in cells:
		t += "[color=#%s]%s[/color]" % [pal_color(c[1]).to_html(false), str(c[0]).replace("[", "[lb]")]
	l.text = t
	return l


var _list_font: Font = null
func list_font() -> Font:
	## the list windows' fixed-width font: the game pads its columns for a Japanese
	## monospaced font (half-width kana half a cell)
	if _list_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["MS Gothic", "ＭＳ ゴシック", "Noto Sans Mono CJK JP", "Noto Sans Mono", "monospace"])
		_list_font = f
	return _list_font


func ask_hex(text: String, hexes: Array, default: Variant) -> Variant:
	## a hex clicked on the map (ui_map_click 0x47AC70), on a worker thread: no window, the
	## hexes marked ("any": every hex is taken), a right click answers -2. text is the
	## engine's own description (the log). auto_react / the main thread: default.
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return default
	say(text)
	call_deferred("_open_map_click", hexes)
	waiting_on = "_open_map_click"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _answer_hex(v: Variant) -> void:
	hex_pick = []
	hex_pick_rc = false
	_answer_reaction(v)


func _open_choice(text: String, options: Array, kind := "list") -> void:
	## the question's game window; its answer goes to the waiting thread
	var gw: GameWindow
	match kind:
		"prompt":
			gw = open_prompt(text)
			gw.chosen.connect(func(v: int): _answer_reaction(options[0][1] if v == 0 else options[1][1]))
		"box":
			gw = open_box(text, [options[0][0], options[1][0]])
			gw.chosen.connect(func(v: int): _answer_reaction(options[0][1] if v == 0 else options[1][1]))
		"fuse":
			var labels := []
			for o in options:
				if not (o[1] is int and o[1] == -2):
					labels.append(o[0])
			gw = open_fuse(text, labels)
			gw.chosen.connect(func(v: int): _answer_reaction(-2 if v < 0 else options[v][1]))
		"drop_menu", "drop_who":
			var labels := []
			for o in options:
				if not (o[1] is int and o[1] == -2):
					labels.append(o[0])
			gw = open_menu(labels, 10 if kind == "drop_menu" else 0x15, kind)
			gw.set_meta("place", kind)          # (tests: which list it is)
			gw.chosen.connect(func(v: int): _answer_reaction(-2 if v < 0 else options[v][1]))
		"menu":
			var labels := []
			for o in options:
				if not (o[1] is int and o[1] == -2):
					labels.append(o[0])
			gw = open_menu(labels)
			gw.chosen.connect(func(v: int): _answer_reaction(-2 if v < 0 else options[v][1]))
		_:
			var labels := []
			var vals := []
			var cancel: Variant = null
			for o in options:
				if o[1] is int and o[1] == -2:
					cancel = o[1]           # the select windows cancel with a right click
				else:
					labels.append(o[0])
					vals.append(o[1])
			gw = open_select(text, labels, cancel != null)
			gw.chosen.connect(func(v: int): _answer_reaction(cancel if v == -2 else vals[v]))


var waiting_on := "":            # (tests: the main-thread window a worker waits for)
	set(v):
		waiting_on = v
		if v != "" and adv_loop_on and OS.get_thread_caller_id() != OS.get_main_thread_id():
			adv_show()                      # (Advanced: the map under the question as it is now)
		elif v != "" and (ai_thread != null or end_thread != null) and not ai_running and OS.get_thread_caller_id() != OS.get_main_thread_id():
			# (the mission's start, the withdraw, the debrief: the same, their worker waits here)
			set_deferred("view_w", w.duplicate_world())
var dialog_msg := -1            # (tests: the message id of the script's question last asked)
static var test_seed := -1        # tests: start_seed of every battle made after (a campaign's)
var start_seed := test_seed              # tests: the RNG's seed at the battle's start (-1: the clock's)


const FIRE_MODES := {"fire": 0, "aimed": 1, "aa": 6}
func _cmd_fire(h: Vector2i, fmode: int) -> void:
	## The player's fire command (Action.fire_target_map / fire_check / player_fire,
	## ported from cmd_fire 0x425AF0): only hexes of the target map can be clicked.
	var u := selected
	var lid := w.launcher_id(u, slot)
	if lid == -1 or w.slot_count(u, slot) <= 0:
		say("No loaded weapon in slot %d." % (slot + 1))
		return
	var cost := Move.fire_ap(w, u, slot, fmode)
	if w.sb(u, 0xE) < cost:
		say_msg(0x1AE, [cost])                       # ui_not_enough_ap (0x426AE0)
		return
	if fire_map == null or fire_map.cell(h.x, h.y) != 1:
		return
	_fire_hit_line(u, fmode, h)
	var check := Action.fire_check(w, u, slot, fmode, h.x, h.y)
	if check[0] == Action.FIRE_REFUSED:
		if check[1] != -1:
			say_msg(check[1])
		if fire_list:
			_fire_range_list()
		return
	_fire_click_marks(u, fmode, h)
	if check[0] == Action.FIRE_CONFIRM:
		# 0x1AD shows the AP needed, the AP left and the distance (cmd_fire 0x4262DF); 0x1AC none
		var up := w.pos(u)
		var args := [cost, w.sb(u, 0xE), Pd2World.hexdist(up.x, up.y, h.x, h.y)] if check[1] == 0x1AD else []
		var lid0 := w.launcher_id(u, slot)
		if lid0 != -1 and w.launcher(lid0, 9) >> 4 == 1 and not auto_react and not _headless():
			await get_tree().create_timer(0xA7 / 1000.0).timeout     # (kind 1: ui_wait 0xA7 first)
		_confirm(msg(check[1], args), _do_fire.bind(u, fmode, h), -1, func():
			fire_marks = []
			overlay.queue_redraw()
			if fire_list:
				_fire_range_list())             # the loop goes on: its list again (cmd_fire)
		return
	_do_fire(u, fmode, h)


var fire_list := false            # option 0x2000 answered yes: the in-range list before each click
var fire_marks: Array = []        # cmd_fire's marks after the click (the target map's cleared)


func _fire_click_marks(u: int, fmode: int, h: Vector2i) -> void:
	## cmd_fire (0x425AF0) after the target's click: ui_map_hover clears the target map's
	## marks; with no blast radius (the anti-air modes 6 / 7 / 10, or a radius of 0) the
	## clicked hex is marked, else blast_area's hexes: for a launcher of kind 0 only those
	## holding a spotted unit of the other side of the mode's class (ground: class < 2,
	## anti-air: > 1), for kinds 1 and 2 all of them (set_target_mark)
	var lid := w.launcher_id(u, slot)
	if lid == -1:
		return
	var aa := fmode in [6, 7, 10]
	var radius := 0 if aa else w.launcher(lid, 9) & 7
	var kind := w.launcher(lid, 9) >> 4
	fire_marks = []
	if radius == 0:
		fire_marks = [h]
	else:
		for p in Ai.blast_area(w, h.x, h.y, radius):
			var q: Vector2i = p
			if kind == 0:
				var o := w.O[q.x + MAP * q.y] - 1 if w.on_map(q.x, q.y) else -1
				if o != -1 and w.sb(o, 0x36) > 2 and w.ub(o, 0) & 0x10 \
						and ((not aa and w.unit_class(o) < 2) or (aa and w.unit_class(o) > 1)):
					fire_marks.append(q)
			elif kind == 1 or kind == 2:
				fire_marks.append(q)
	overlay.queue_redraw()


func _fire_range_question(then := Callable()) -> void:
	## option 0x2000 (範囲内表) in cmd_fire (0x425AF0), after the target map: WMES 0x1EE in a
	## message box (kind 0); yes: before each map click the list of the enemies in range.
	## then runs after either answer (at once without the option)
	if not options & 0x2000 or auto_react:
		if then.is_valid():
			then.call()
		return
	var l: Array = BOX_LABELS[0]
	var gw := open_box(msg(0x1EE), [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])])
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		fire_list = v == 0
		if then.is_valid():
			then.call())


func _fire_start(m: String) -> void:
	## cmd_fire after the target map and option 0x2000's question: no map goes back to the
	## weapon picker; a map with nothing marked (move_destinations(map, 0) 0x47CED0 returns
	## 0) prints WMES 0x1EF and goes back to the picker after its click
	## (Action.fire_no_target, emulated); else the target loop, the list first when asked
	if fire_map == null or Action.fire_no_target(fire_map):
		if fire_map != null:
			say_msg(0x1EF)
		fire_list = false
		after_lines(_fire_command.bind(m))
		return
	if fire_list:
		_fire_range_list()


func _fire_range_list() -> void:
	## 0x4E9AC0 over the target map's marked hexes with an occupant (rows y then x): the
	## spotted enemies (status 3 up, +0 bit 0x10), "%b%12s DP:%2d" (DS:0x51F878: 0x70, the
	## machine's DS:0x50C2E5 name, 100 - condition) in a list of 0x12 columns centred; a row
	## scrolls the map to it and the list comes again, a right click ends it; none: 0x1EF
	if fire_map == null:
		return
	var occupied := 0                             # cmd_fire opens the list only with one
	var units := []
	for y in MAP:
		for x in MAP:
			if fire_map.cell(x, y) != 0xFF and fire_map.cell(x, y) != -1:
				var o := w.O[x + MAP * y] - 1
				if o != -1:
					occupied += 1
					if w.is_enemy(o) and w.ub(o, 0) & 0x10:
						units.append(o)
	if occupied == 0:
		return
	if units.is_empty():
		say_msg(0x1EF)
		return
	var mn: Array = names.machine
	var labels := []
	for o in units:
		var m := Flight.s8(w.ub(o, 0xC))
		labels.append(GameWindow.coded(text_cells(GameData.exe_raw(campaign, 0x51F878),
				[0x70, mn[m] if m >= 0 and m < mn.size() else "", 100 - w.ub(o, 0xD)])))
	var gw := _centred_list(labels, 0x12, "in_range")
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v >= 0:
			scroll_to_hex(w.pos(units[v]).x, w.pos(units[v]).y)    # (scroll_to 0x4F4730)
			_fire_range_list())


func _fire_hit_line(u: int, fmode: int, h: Vector2i) -> void:
	## option 0x4000 (命中率) after the click, for a launcher of kind 0: the occupant (an
	## unspotted enemy counts as none) gets ui_show_hit_estimate (0x426A50): WMES 0x211 with
	## min(100, ai_hit_estimate(u, it, slot, mode)) as a message line
	if not options & 0x4000:
		return
	var lid := w.launcher_id(u, slot)
	if lid == -1 or w.launcher(lid, 8) >> 5 != 0:
		return
	var o := w.O[h.x + MAP * h.y] - 1
	if o != -1 and w.is_enemy(o) and not w.ub(o, 0) & 0x10:
		o = -1
	if o != -1:
		say_msg(0x211, [mini(100, Ai.ai_hit_estimate(w, u, o, slot, fmode, -1))])


func _do_fire(u: int, fmode: int, h: Vector2i) -> void:
	## the shot runs on a worker thread: the return fire may ask the player (intercept)
	var before := {}
	for q in w.n_units:
		before[q] = w.ub(q, 0xD)
	var s := slot
	busy = true
	if auto_react:
		Action.player_fire(w, rng, u, s, fmode, h.x, h.y, hooks, false, alert)
		_fire_done(u, before)
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		Action.player_fire(w, rng, u, s, fmode, h.x, h.y, hooks, false, alert)
		call_deferred("_fire_finished", u, before))


func _fire_finished(u: int, before: Dictionary) -> void:
	move_thread.wait_to_finish()
	move_thread = null
	view_w = null
	_fire_done(u, before)


func _fire_done(u: int, before: Dictionary) -> void:
	busy = false
	fire_marks = []                       # (ui_map_hover_clear at the shot's end)
	var hit := false
	for q in w.n_units:
		if w.ub(q, 0xD) < before[q]:
			hit = true
			if w.is_enemy(q) == w.is_enemy(u):
				# (its own side: the return fire on it (Move.ai_reactions) or its blast)
				say("%s takes %d damage" % [unit_name(q), before[q] - w.ub(q, 0xD)])
			else:
				say("%s hits %s: %d damage" % [unit_name(u), unit_name(q), before[q] - w.ub(q, 0xD)])
	if not hit:
		say("%s fires: no hit." % unit_name(u))
	# cmd_fire's target loop goes on while the AP, the rounds and the unit last (option
	# 0x2000's list before each of its clicks); then the command menu again
	if not (mode in FIRE_MODES and selected == u and w.active(u) and w.slot_count(u, slot) > 0 			and w.sb(u, 0xE) >= Move.fire_ap(w, u, slot, FIRE_MODES[mode])):
		_set_mode("")
	_after_command()
	if fire_list and mode in FIRE_MODES and selected == u and w.active(u) and w.slot_count(u, slot) > 0 			and w.sb(u, 0xE) >= Move.fire_ap(w, u, slot, FIRE_MODES[mode]):
		_fire_range_list()


func _confirm(text: String, then: Callable, box_kind := -1, otherwise := Callable()) -> void:
	## a question on the main thread: the prompt at the cursor (its choices from the
	## message, 0 = the first), or with box_kind a message box (BOX_LABELS); then runs on
	## the first answer, otherwise (when given) on the others
	var gw: GameWindow
	if box_kind < 0:
		gw = open_prompt(text)
	else:
		var l: Array = BOX_LABELS[box_kind]
		gw = open_box(text, [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])])
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v == 0:
			then.call()
		elif otherwise.is_valid():
			otherwise.call())


# --- the game's windows (ui/game_window.gd), in the main window's 640 x 400 ------------

const MAIN_W := 640               # the main window's client (0x404AE0: 0x280 x 400)
const MAIN_H := 400
var win_root: Control
var _lines: Array = []            # message lines waiting for the one shown to be clicked away
var _line_open: Control = null


func _win_root() -> Control:
	if win_root == null or not is_instance_valid(win_root):
		win_root = Control.new()
		win_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		win_root.size = Vector2(MAIN_W, MAIN_H)
		hud_layer.add_child(win_root)
	var vs := get_viewport().get_visible_rect().size
	var sc := minf(vs.x / MAIN_W, vs.y / MAIN_H)
	win_root.scale = Vector2(sc, sc)
	hud_layer.move_child(win_root, -1)
	return win_root


func _hold(wins: Array) -> Control:
	## the windows' holder: modal over the main window (the game's windows run their own
	## message loops); a click outside them goes to the last one (a wait goes on, a right
	## click cancels where allowed)
	var r := _win_root()
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	for gw in wins:
		hold.add_child(gw)
	var top: GameWindow = wins[-1]
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			top.outside(ev.button_index))
	hold.set_meta("hold", true)
	r.add_child(hold)
	react_panel = hold
	return hold


func _holds_on_top() -> void:
	## (the game's windows are modal: a screen drawn anew under a waiting one, as the sortie's
	## after a join's note, stays under it)
	var r := _win_root()
	for c in r.get_children():
		if c.has_meta("hold"):
			r.move_child(c, -1)


func _close_window(gw: GameWindow) -> void:
	var hold := gw.get_parent()
	if hold and is_instance_valid(hold):
		if react_panel == hold:
			react_panel = null
		hold.queue_free()


var cursor_override := Vector2(-1, -1)      # tests: the cursor the prompts open at


func _mouse_main() -> Vector2:
	if cursor_override.x >= 0:
		return cursor_override
	return _win_root().get_local_mouse_position()


func open_prompt(text: String) -> GameWindow:
	## ui_prompt_at_cursor (0x47EBE0): a 20 x 4 window of 16 px lines (font 16 px) at the
	## cursor (x & ~7 - 0x28, y - 0x40; kept 0xB0 x 0x50 inside the window, not below 0),
	## the choices' regions (8, 0x38)-(0x48, 0x48) and (0x58, 0x38)-(0x98, 0x48); a right
	## click answers the second. A translation is laid out by the engine: the question
	## wrapped at its words, the choices centred in their regions on the last line (the
	## window grows when the question needs more than three lines).
	var m := _mouse_main()
	var x := (int(m.x) & 0xFFF8) - 0x28
	var y := int(m.y) - 0x40
	if (int(m.x) & 0xFFF8) + 0x88 > MAIN_W:
		x = MAIN_W - 0xB0
	if int(m.y) + 0x10 > MAIN_H:
		y = MAIN_H - 0x50
	x = maxi(x, 0)
	y = maxi(y, 0)
	var body := text
	var rows := 4
	if GameWindow.translated(text):
		var parts := GameData.prompt_parts(text)
		var head := GameWindow.fit(str(parts[0]).replace("@", "\n").strip_edges(), 20)
		var n := head.split("\n").size()
		rows = maxi(4, n + 1)
		body = head + "\n".repeat(rows - n)
		if parts[1].size() >= 2:
			body += GameWindow.centred(str(parts[1][0]), 8) + "・" + GameWindow.centred(str(parts[1][1]), 8)
	var dy := (rows - 4) * 16
	y = maxi(0, mini(y, MAIN_H - 0x50 - dy))
	var gw := GameWindow.select_window(x, y, 20, rows, 0, [], 0,
			[[8, 0x38 + dy, 0x48, 0x48 + dy, 1], [0x58, 0x38 + dy, 0x98, 0x48 + dy, 1]], true)
	gw.waits = false
	_hold([gw])
	gw.print_text(body.replace("@", ""))
	return gw


func open_box(text: String, labels: Array) -> GameWindow:
	## ui_message_box (0x451FB0): the message in a one-line window (font 12 px) centred,
	## x ((80 - (len + 2)) / 2) * 8, y (400 - 32) / 2; its two buttons a select window of 4
	## columns below it at its right ((.. + len + 2) * 8 - 0x30, y + 0x20); the first
	## answers 0, the second or a right click 1. Engine-side fit: a text wider than the
	## screen wraps (more lines), labels wider than 4 columns widen the buttons leftwards.
	var wins := box_windows(text, labels)
	_hold(wins)
	wins[0].print_text(wins[0].get_meta("text"))
	return wins[1]


func box_windows(text: String, labels: Array, at_y := -1) -> Array:
	## ui_message_box's two windows (open_box's layout): [the message's, the buttons'];
	## at_y: 0x451E30's message row (0xAA, the buttons at 0xCA) instead of the centre
	var t := text.replace("@", "").strip_edges()
	var n := GameWindow.text_cols(t)
	var rows := 1
	if n > 76:
		t = GameWindow.fit(t, 76)
		rows = t.split("\n").size()
		n = 0
		for l in t.split("\n"):
			n = maxi(n, GameWindow.text_cols(l))
	var x := ((80 - (n + 2)) / 2) * 8
	var y := (MAIN_H - 0x20) / 2 if at_y < 0 else at_y
	var mw := GameWindow.text_window(x, y, n, rows, 1)
	var ic := 4
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var right := (((80 - (n + 2)) / 2) + n + 2) * 8
	var bw := GameWindow.select_window(right - 16 - ic * 8, y + 0x20 + (rows - 1) * 16, 0, 0, 0, labels, ic, [], true)

	mw.waits = false
	mw.set_meta("text", t)
	return [mw, bw]


func open_menu(labels: Array, cols := 0xE, place := "") -> GameWindow:
	## the slot menu (0x427530) and the pocket menu (0x427FF0): a select window of 14
	## columns at the cursor (x & ~7 - 0x28, y - n x 16 / 2; x 640 - 0x80 when x & ~7 + 0x57
	## passes 640, y 400 - (n + 1) x 16 when the list would pass 400; not below 0), right
	## click cancelling
	var m := _mouse_main()
	var n := labels.size()
	var x := (int(m.x) & 0xFFF8) - 0x28
	var y := int(m.y) - (n * 16) / 2
	if (int(m.x) & 0xFFF8) + 0x57 > MAIN_W:
		x = MAIN_W - 0x80
	if y + 0xF + n * 16 > MAIN_H:
		y = MAIN_H - (n + 1) * 16
	if place == "drop_menu":             # 0x44C7F0: (x & ~7 - 0x18, y - 0x10)
		x = (int(m.x) & 0xFFF8) - 0x18
		if (int(m.x) & 0xFFF8) + 0x47 > MAIN_W:
			x = MAIN_W - 0x60
		y = int(m.y) - 0x10
		if int(m.y) + 0x1F > MAIN_H:
			y = MAIN_H - 0x30
	elif place == "drop_who":            # 0x44A7E0: (x & ~7 - 0x28, y - 0x40)
		x = (int(m.x) & 0xFFF8) - 0x28
		if (int(m.x) & 0xFFF8) + 0xE7 > MAIN_W:
			x = MAIN_W - 0x110
		y = int(m.y) - 0x40
		if n * 16 + 0xF + y > MAIN_H:
			y = MAIN_H - (n + 1) * 16
	var ic := cols
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))     # (engine-side: a longer translation widens it)
	var gw := GameWindow.select_window(maxi(x, 0), maxi(y, 0), ic, 0, 0, labels, ic, [], true)
	_hold([gw])
	return gw


func open_fuse(text: String, labels: Array) -> GameWindow:
	## 0x429200: the list (0x40C090, 5 columns, a right click cancelling) and over it a
	## framed window of the question's length (one line, flags 0), the pair centred on the
	## window (the list's size + 0x20 high), the list 0x20 under the header
	var t := text.replace("@", "").strip_edges()
	var ic := 5
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))       # (engine-side: a wider translation)
	var gw := GameWindow.select_window(0, 0, ic, 0, 0, labels, ic, [], true)
	var sz: Vector2 = gw.size
	var x := maxi(0, (MAIN_W - int(sz.x)) >> 1)
	var y := maxi(0, (MAIN_H - (int(sz.y) + 0x20)) >> 1)
	var n := GameWindow.text_cols(t)
	var hd := GameWindow.text_window(x, y, n, 1, 0)
	hd.waits = false
	gw.position = Vector2((x >> 3) << 3, y + 0x20)
	gw.role = "fuse"
	_hold([hd, gw])
	hd.print_text(t)
	return gw


func open_select(title: String, labels: Array, cancel: bool) -> GameWindow:
	## a select window (0x40C090 with x -1: centred) with the question as its header (font
	## 16 px) and the choices as items; a right click cancels where the question has a cancel
	var head := GameWindow.fit(title.replace("@", "\n").strip_edges(), 36)
	var hl := head.split("\n")
	var hc := 0
	for l in hl:
		hc = maxi(hc, GameWindow.text_cols(l))
	var ic := 0
	for l in labels:
		ic = maxi(ic, GameWindow.text_cols(str(l)))
	var c := maxi(hc, ic + (3 if labels.size() > GameWindow.SCROLL_SHOWN else 0))
	var hh := hl.size() * 16 + 16
	var ih := (mini(labels.size(), GameWindow.SCROLL_SHOWN) + 1) * 16
	var gw := GameWindow.select_window(((MAIN_W - (c * 8 + 16)) / 2) & ~7, (MAIN_H - hh - ih) / 2, c,
			hl.size(), 0, labels, ic, [], cancel)
	gw.waits = false
	_hold([gw])
	gw.print_text(head)
	return gw


# --- the attacks' animations (option 0x10 clear; ui/anime_view.gd) -------------------

var anim_sem := Semaphore.new()
var anim_skip := false
var anim_click := false          # a click since the player's last frame (ui_wait's 10 at the next wait)
var anim_listen := false


func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int, rec: Array) -> bool:
	## an animation player's frame i (the rules' hooks): its wait, then the frame; true when
	## a click came during the wait. Without a player (auto_react, headless, the main
	## thread) nothing is shown or waited and no click comes. The shooter's (0x40F730) is
	## one of the players (AnimeView.PLAYERS).
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return false
	if not AnimeView.PLAYERS.has(player) or anime_view == null:
		return false
	call_deferred("_anim_step", player, x, y, i, dy, dx, rec)
	anim_sem.wait()
	return anim_skip


var view_w: Pd2World = null:      # the world the overlay draws while the rules run on a worker
	set(v):
		view_w = v
		# (the map redrawn from the live world once a worker hands it back: the game's
		# windows repaint at once, not at the next mouse move)
		if overlay and is_instance_valid(overlay):
			overlay.queue_redraw()
var view_sem := Semaphore.new()
var steps_shown := 0               # (tests: the steps the map showed during a worker's turn)


func step_shown(u: int) -> void:
	## Action.ai_walk / ai_path's display after a step of a player's unit or a spotted
	## computer one (hooks.shown): UpdateWindow; 0x472390 (the hex outside the map window)
	## -> scroll_to; ui_wait(0x21) (33 ms). Called on the worker thread, which waits.
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	call_deferred("_step_shown", u)
	view_sem.wait()


func view_to(x: int, y: int) -> void:
	## ai_turn's scroll_to (option 8 in an alert): on the worker thread, which waits
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	call_deferred("_view_to", x, y)
	view_sem.wait()


func _view_to(x: int, y: int) -> void:
	_park_view()
	scroll_to_hex(x, y)
	view_sem.post()


func _step_shown(u: int) -> void:
	steps_shown += 1
	_park_view()
	var p := w.pos(u)
	if not hex_in_window(p.x, p.y):
		scroll_to_hex(p.x, p.y)
	await get_tree().create_timer(Settings.step_secs()).timeout   # (0x21 ms; the Options' pace)
	view_sem.post()


func rules_on_worker() -> bool:
	## the rules run on a worker thread (the mission's start, a move, the computer's phase, the
	## withdraw, the debrief): the map is drawn from view_w, never from the live world
	return ai_running or ai_thread != null or move_thread != null or end_thread != null


func _park_view() -> void:
	## main thread, while the worker waits on it: the overlay's copy of the world
	if rules_on_worker():
		view_w = w.duplicate_world()
		overlay.queue_redraw()
		if info_panel and is_instance_valid(info_panel):
			info_panel.view_frame()


func hex_in_window(x: int, y: int) -> bool:
	## 0x472390 == 0: x in [left, left + cols - (y & 1)), y in [top, top + rows - 1) of the
	## map window's cells (DS:0x551D20 / 0x551D24, window +0x18 / +0x1C)
	var v := map_view_cells()
	return x >= v.position.x and x < v.position.x + v.size.x - (y & 1) 			and y >= v.position.y and y < v.position.y + v.size.y - 1


func scroll_to_hex(x: int, y: int) -> void:
	## scroll_to (0x4F4730 -> 0x4066F0): the window's origin at (x - (cols - 1) / 2,
	## y - (rows - 1) / 2), at least 1 (0x4066F0 keeps it at most 0x47 less the size)
	var v := map_view_cells()
	set_view_origin(maxi(1, x - ((v.size.x - 1) >> 1)), maxi(1, y - ((v.size.y - 1) >> 1)))


func anim_view(k: int, sx: int, tx: int, ty: int) -> void:
	## 0x40F870 before a shot's animations (the record: shooter k at (sx, k's y), target (tx,
	## ty)). Called on the rules' thread, which waits while the main thread frames the view.
	if auto_react or _headless() or (options & 0x10) or tx < 0:
		return
	var unseen: bool = k < 0 or sx == -1 or (w.is_enemy(k) and not w.ub(k, 0) & 0x10)
	var sy := -1 if unseen else w.sb(k, 10)
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		_anim_view(unseen, sx, sy, tx, ty, false)
		return
	call_deferred("_anim_view", unseen, sx, sy, tx, ty, true)
	view_sem.wait()


var split_box: SubViewportContainer = null   # 0x40F870's second window: the target's half
var split_band: ColorRect = null             # the MisD window between the halves (0x405330)
var split_origin := Vector2i(-1, -1)         # the target's half's origin (window +0x98 / +0x9C)
var split_shooter_origin := Vector2i(-1, -1) # the shooter's half's (window +0x88 / +0x8C)


func _anim_view(unseen: bool, sx: int, sy: int, tx: int, ty: int, post: bool) -> void:
	## 0x40F870: no shooter or an unseen one: scroll_to the target. Else with dx = |sx - tx|,
	## dy = |sy - ty|: when dx >= cols - 3 - (both rows odd) or dy >= rows - 3 the window
	## splits (the shooter's half on top, the target's below: 0x40FCE0 / 0x40FD70, 0x40F300,
	## the band 0x405330); otherwise the origin frames both: x from the left one less
	## (cols - dx) / 2 (+2 from the shooter when dx > 3), y from the upper one less
	## (rows - dy) / 2 (+2 from the shooter above when dy > 5), at least 1 (0x4066F0).
	_park_view()
	if unseen:
		split_close()
		scroll_to_hex(tx, ty)
	else:
		var v := map_view_cells()
		var cols := v.size.x
		var rows := v.size.y
		var dx := absi(sx - tx)
		var dy := absi(sy - ty)
		var odd := 1 if (sy & 1) and (ty & 1) else 0
		if dx >= cols - odd - 3 or dy >= rows - 3:
			split_open(sx, sy, tx, ty)
		else:
			split_close()
			var ox: int
			var oy: int
			if tx < sx:
				ox = tx - (cols - dx) / 2
			else:
				ox = sx - (cols - dx) / 2 + (2 if dx > 3 else 0)
			if sy < ty:
				oy = sy - (rows - dy) / 2 + (2 if dy > 5 else 0)
			else:
				oy = ty - (rows - dy) / 2
			ox = maxi(1, ox)
			oy = maxi(1, oy)
			if Vector2i(ox, oy) != v.position:
				set_view_origin(ox, oy)
	if post:
		view_sem.post()


func _half_origin(x: int, y: int, cols: int, hr: int) -> Vector2i:
	## 0x40FCE0(x, y, 1, n) -> 0x40FD70: (x - (cols - 1) / 2, y - 2), at least 1, at most 0x47
	## less the size, its last cell before 0x46
	var ox := maxi(1, x - ((cols - 1) >> 1))
	var oy := maxi(1, y - 2)
	if 0x47 < cols + ox:
		ox = 0x47 - cols
	if 0x47 < hr + oy:
		oy = 0x47 - hr
	ox = maxi(1, ox)
	oy = maxi(1, oy)
	if cols - 1 + ox >= 0x46:
		ox = 0x46 - cols
	if hr - 1 + oy >= 0x46:
		oy = 0x46 - hr
	return Vector2i(maxi(1, ox), maxi(1, oy))


func split_open(sx: int, sy: int, tx: int, ty: int) -> void:
	## the split map window: (rows >> 1) - 1 rows a half; the shooter's half at the window's
	## top, a band of 0x24 px at half the height less 0x12 (0x405330's window, filled by
	## 0x46C370 mode 1: DIB index 10, the colour 0), the target's half under it (the window's
	## paint with +0x40 set). The half not being animated is frozen, as the game keeps it in a
	## memory DC (0x40F300): first the target's (0x40F300(0)), then, when the target's side
	## plays (0x4101A0 / 0x4102A0 / 0x4103A0, 0x41B320's stage 2: 0x40F300(1)), the shooter's.
	var v := map_view_cells()
	var hr := (v.size.y >> 1) - 1
	var so := _half_origin(sx, sy, v.size.x, hr)
	split_shooter_origin = so
	split_origin = _half_origin(tx, ty, v.size.x, hr)
	var vs := get_viewport().get_visible_rect().size
	var sc := win_root.scale.x if win_root and is_instance_valid(win_root) else 1.0
	var mw := 432.0 * sc
	var band_y := vs.y / 2.0 - 0x12 * cam.zoom.y
	var band_h := 0x24 * cam.zoom.y
	cam.limit_enabled = false
	var tl_s := hex_center(so) - Vector2(TILE_W / 2.0, TILE_H / 2.0)
	cam.position = tl_s + vs / cam.zoom / 2.0
	if split_box == null or not is_instance_valid(split_box):
		split_box = SubViewportContainer.new()
		split_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sv := SubViewport.new()
		sv.world_2d = get_viewport().world_2d
		sv.handle_input_locally = false
		sv.canvas_item_default_texture_filter = get_viewport().canvas_item_default_texture_filter
		var c2 := Camera2D.new()
		sv.add_child(c2)
		split_box.add_child(sv)
		hud_layer.add_child(split_box)
		hud_layer.move_child(split_box, 0)
		split_band = ColorRect.new()
		split_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hud_layer.add_child(split_band)
		hud_layer.move_child(split_band, 1)
	var sub: SubViewport = split_box.get_child(0)
	var hsize := Vector2(mw, vs.y - (band_y + band_h))
	# rendered at the window's resolution (the stretch's scale f), as the main view is: the
	# striped hexes mask every other pixel
	var f := get_viewport().get_final_transform().x.x
	split_box.position = Vector2(0, band_y + band_h)
	split_box.scale = Vector2(1.0 / f, 1.0 / f)
	split_box.size = hsize * f
	sub.size = Vector2i(hsize * f)
	var c: Camera2D = sub.get_child(0)
	c.zoom = cam.zoom * f
	var tl_t := hex_center(split_origin) - Vector2(TILE_W / 2.0, TILE_H / 2.0)
	c.position = tl_t + hsize / cam.zoom / 2.0
	split_band.color = GameWindow.color(0)
	split_band.position = Vector2(0, band_y)
	split_band.size = Vector2(mw, band_h)
	split_box.visible = true
	split_band.visible = true
	overlay.queue_redraw()
	_split_frozen("target")


func flight_window() -> Dictionary:
	## the map window's fields 0x41B320 reads, in the map bitmap's pixels (the engine's world
	## less (48, 36)): +0x20 .. +0x2C the window's rect (L, T, R, B), +0x14 its height (H);
	## split: +0x68 .. +0x74 the shooter's half (S), +0x78 .. +0x84 the target's (Q)
	var sc := win_root.scale.x if win_root and is_instance_valid(win_root) else 1.0
	var ww := int(432.0 * sc / cam.zoom.x)
	var hh := int(get_viewport().get_visible_rect().size.y / cam.zoom.y)
	var tl := view_tl() - Vector2(48, 36)
	var out := {"L": int(tl.x), "T": int(tl.y), "R": int(tl.x) + ww - 1, "B": int(tl.y) + hh - 1,
			"H": hh, "split": split_view_rect().has_area()}
	if out.split:
		for pair in [["S", split_shooter_origin], ["Q", split_origin]]:
			var o: Vector2i = pair[1]
			var l := (o.x - 1) * 48 + (o.y & 1) * 24
			var t := (o.y - 1) * 36
			out[pair[0]] = [l, t, l + ww - 1, t + (hh >> 1) - 0x13]
	return out


func split_view_rect() -> Rect2:
	## the world rect the target's half shows (empty when the window is not split)
	if split_box == null or not is_instance_valid(split_box) or not split_box.visible:
		return Rect2()
	var c: Camera2D = split_box.get_child(0).get_child(0)
	var size := split_box.size / c.zoom
	return Rect2(c.position - size / 2.0, size)


var split_live := ""                         # the half drawn live ("shooter" / "target")
var split_still: TextureRect = null          # the shooter's half while frozen


func _split_frozen(half: String) -> void:
	## 0x40F300: half goes into the memory DC (drawn as it was), the other one live
	if split_box == null or not is_instance_valid(split_box):
		return
	var sub: SubViewport = split_box.get_child(0)
	if half == "target":
		split_live = "shooter"
		_split_unstill()
		sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		await get_tree().process_frame               # (one frame of it drawn, then held)
		await RenderingServer.frame_post_draw
		if split_live == "shooter" and is_instance_valid(sub):
			sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		split_live = "target"
		if windows_headless:
			return                              # (no picture to hold without a screen)
		var img := get_viewport().get_texture().get_image()
		var top := split_band.position.y if split_band else 0.0
		var f := get_viewport().get_final_transform().x.x
		var region := Rect2i(0, 0, int(split_band.size.x * f), int(top * f))
		_split_unstill()
		if region.size.x > 0 and region.size.y > 0:
			split_still = TextureRect.new()
			split_still.texture = ImageTexture.create_from_image(img.get_region(region))
			split_still.mouse_filter = Control.MOUSE_FILTER_IGNORE
			split_still.scale = Vector2(1.0 / f, 1.0 / f)
			hud_layer.add_child(split_still)
			hud_layer.move_child(split_still, 0)
		sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _split_unstill() -> void:
	if split_still and is_instance_valid(split_still):
		split_still.queue_free()
	split_still = null


func _split_target_side(x: int, y: int) -> void:
	## a player at (x, y) in the target's half while the shooter's is live: the swap
	if split_live != "shooter" or split_box == null or not split_box.visible:
		return
	var v := map_view_cells()
	var hr := (v.size.y >> 1) - 1
	if x >= split_origin.x and x < split_origin.x + v.size.x and y >= split_origin.y and y < split_origin.y + hr:
		_split_frozen("shooter")


func split_close() -> void:
	## 0x40F4F0: the band goes, the window is whole again
	split_live = ""
	_split_unstill()
	if split_box and is_instance_valid(split_box):
		(split_box.get_child(0) as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if split_box and is_instance_valid(split_box) and split_box.visible:
		split_box.visible = false
		split_band.visible = false
		cam.limit_enabled = true
		overlay.queue_redraw()


func anim_close() -> void:
	## 0x410510 after a shot's animations: a split window closes and the view goes to the
	## target's half's origin, 3 rows up (unsplit, the framed origin, where the view is)
	if auto_react or _headless() or (options & 0x10):
		return
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		_anim_close(false)
		return
	call_deferred("_anim_close", true)
	view_sem.wait()


func _anim_close(post: bool) -> void:
	if split_box and is_instance_valid(split_box) and split_box.visible:
		_park_view()
		split_close()
		set_view_origin(split_origin.x, split_origin.y - 3)
	if post:
		view_sem.post()


## the missile's flight pace (engine-side: the game has no waits there, its pace was the
## machine's drawing speed): 2 steps a frame, about 120 a second at 60 fps, slower than
## the engine's first 8 to read as a period PC's redraws
const FLIGHT_STEPS_PER_FRAME := 2


func anim_flight(stage: int, rec: Array) -> void:
	## the missile's flight stage (0x410160 -> 0x41B320: kind 8 only, no waits in the game,
	## each step drawn; engine-side pace: Settings.flight_steps(), FLIGHT_STEPS_PER_FRAME at the Options' default; its lines: AnimeView.flight_segments);
	## 4 erases it
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	if anime_view == null or rec.size() < 5 or int(rec[0]) != 8:
		return
	call_deferred("_flight_step", stage, rec)
	anim_sem.wait()


func _flight_step(stage: int, rec: Array) -> void:
	_park_view()
	if stage == 4:
		anime_view.clear_missile()
		anim_sem.post()
		return
	if stage == 2 and split_live == "shooter":
		_split_frozen("shooter")                     # 0x41B320 stage 2: 0x40F300(1)
	var tex := anime_view.flight_sprite(rec)
	var pts := anime_view.flight_points(rec, stage)
	var k := 0
	for p in pts:
		anime_view.show_missile(p, tex)
		k += 1
		if k % Settings.flight_steps() == 0:
			await get_tree().process_frame
	anim_sem.post()


func anim_player(player: int, x: int, y: int) -> bool:
	## a whole player (the bombs' 0x417410): true when a click skipped it
	var spec: Dictionary = AnimeView.PLAYERS.get(player, {})
	for i in int(spec.get("frames", 0)):
		if anim_frame(player, x, y, i, 0, 0, []):
			return true
	return false


func _anim_step(player: int, x: int, y: int, i: int, dy: int, dx: int, rec: Array) -> void:
	var spec: Dictionary = AnimeView.PLAYERS[player]
	_park_view()
	if spec.get("turn", false):
		# 0x410020's waits (a click does not stop the turn): the facing is the map's drawing
		await get_tree().create_timer(Settings.anim_secs(int(spec.first_ms) if i == 0 else int(spec.ms))).timeout
		overlay.queue_redraw()
		anim_skip = false
		anim_sem.post()
		return
	if i == 0:
		anim_click = false
		_split_target_side(x, y)
	if AnimeView.sound_at(player, i):
		if campaign.begins_with("adv"):      # (ovseg 13-17's players: the same moments and numbers)
			GameAudio.adv_se(int(spec.se))
		else:
			GameAudio.se(int(spec.se))       # 0x40AFF0 before this wait (RULES.md 5.26)
	anim_listen = true
	await get_tree().create_timer(Settings.anim_secs(int(spec.ms))).timeout
	if anim_click:
		anime_view.clear()
		anim_skip = true
		anim_click = false
		anim_listen = false
	else:
		anim_skip = false
		if i < int(spec.frames) - 1:
			anime_view.show_frame(player, rec, x, y, i, dy, dx)
		else:
			anime_view.clear()              # (0x41F680 restores the map after the loop)
			anim_listen = false
	anim_sem.post()


func _input(ev: InputEvent) -> void:
	if anim_listen and ev is InputEventMouseButton and ev.pressed:
		anim_click = true
		get_viewport().set_input_as_handled()


var _drawn_view := Rect2()


func _process(_delta: float) -> void:
	if cam and overlay:
		# (the overlay draws the cells in view: the view moved, its new cells are drawn)
		var dv := Rect2(cam.position, cam.zoom)
		if dv != _drawn_view:
			_drawn_view = dv
			overlay.queue_redraw()
	if _loop_due and _loop_idle():
		_loop_due = false
		var u := _loop_u
		if u != -1 and w.active(u) and not w.is_enemy(u):
			_select(u)
			open_command_menu(u, _loop_back)
		elif _loop_back.is_valid():
			var cb := _loop_back
			_loop_u = -1
			_loop_back = Callable()
			cb.call()
	if hooks:
		hooks.anims = options & 0x10 == 0     # (DS:0x551D29 bit 0x10: the system menu's アニメ)
		hooks.follow = options & 8 != 0        # (bit 3: ai_turn scrolls to each unit in an alert)


# (tests/autoplay.gd only: a game without a screen plays its windows as one with a screen)
static var windows_headless := false
static var debrief_trace_path := ""      # (tests: each debrief's state before and after, a JSON line; verify_debrief_games)
static var clear_path := "user://clearinf.bin"      # (tests: a file of their own, not the player's)


func _headless() -> bool:
	return DisplayServer.get_name() == "headless" and not windows_headless


func show_line(text: String, red := false) -> void:
	## ui_message_line (0x452300; 0x4521C0 starts it red, "%a4F" DS:0x50CBD6): a one-line
	## window (font 12 px) centred at y (400 - 32) / 2, until a click. Lines said while one
	## is up wait for it.
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		call_deferred("show_line", text, red)
		return
	_lines.append([text.replace("@", "").strip_edges(), red])
	if _line_open == null or not is_instance_valid(_line_open):
		_next_line()


signal lines_done                 # the message lines' queue emptied (each clicked)


func after_lines(then: Callable) -> void:
	## runs then once the message lines up now are clicked away (at once when none is up)
	if _line_open != null and is_instance_valid(_line_open):
		lines_done.connect(then, CONNECT_ONE_SHOT)
	else:
		then.call()


func _next_line() -> void:
	_line_open = null
	if _lines.is_empty() or hud_layer == null:
		lines_done.emit()
		return
	var it: Array = _lines.pop_front()
	var t: String = it[0]
	if t == "":
		_next_line()
		return
	var n := mini(GameWindow.text_cols(t), 76)
	var rows := 1
	if GameWindow.text_cols(t) > 76:
		t = GameWindow.fit(t, 76)
		rows = t.split("\n").size()
	var gw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, (MAIN_H - 0x20) / 2, n, rows, 1)
	gw.waits = not _headless()
	var hold := _hold([gw])
	_line_open = hold
	if react_panel == hold:
		react_panel = null               # (not a question)
	await gw.print_text(("\u0001" + char(0x4F) if it[1] else "") + t + "\n")
	if is_instance_valid(hold):
		hold.queue_free()
	_next_line()


# --- the item command (the machine status window's "use", 0x4279F0 -> 0x4286D0 -> 0x4ECC60)

class BattleItemHooks extends Item.Hooks:
	func anim_view(k: int, sx: int, tx: int, ty: int) -> void:
		battle.anim_view(k, sx, tx, ty)

	func anim_close() -> void:
		battle.anim_close()

	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		return battle.anim_frame(player, x, y, i, dy, dx, anim_rec)

	func window_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> void:
		if anims:                       # a PC-98 record's window (no skip): Plus Dash's frames
			battle.anim_frame(player, x, y, i, dy, dx, anim_rec)

	## the throw's question was asked on the main thread before (answer 0 = yes)
	var battle

	func mine_blast(x: int, y: int) -> void:
		battle.hooks.mine_blast(x, y)

	func discovered(u: int) -> int:
		battle.say_msg(0x1C7)                      # 0x47E790: "enemy discovered"
		return 0


func _cmd_item_mode() -> void:
	## pick a pocket whose round can be used (ammo +8 bit 5, rounds left); a second press
	## goes to the next one
	if selected == -1:
		return
	var u := selected
	var usable := []
	for p in 4:
		var a := w.pocket_ammo(u, p)
		if a != -1 and w.ammo(a, 8) & 0x20 and w.pocket_count(u, p):
			usable.append(p)
	if usable.is_empty():
		say(ui("UI_NO_ITEM"))
		return
	var i := usable.find(item_pocket)
	item_pocket = usable[(i + 1) % usable.size()] if mode == "item" and i != -1 else usable[0]
	mode = "item"
	var a := w.pocket_ammo(u, item_pocket)
	var names: Dictionary = GameData.tables(campaign).get("ammo_names", {})
	say(uif("UI_ITEM_PICK", [item_pocket + 1, str(names.get(str(a), "#%d" % a)), Item.use_ap(w, u, item_pocket)]))
	_update_move_map()


func _cmd_item_click(h: Vector2i) -> void:
	## 0x4279F0's checks (both manipulators broken: 0x1B9; AP: ui_not_enough_ap), 0x4286D0's
	## (a broken pocket: 0x1B8), the target map, then 0x4ECC60 with its question
	var u := selected
	var p := item_pocket
	if w.pocket_ammo(u, p) == -1 or not w.pocket_count(u, p):
		return
	if Ai.manipulator_state(w, u) == 2:
		say_msg(0x1B9)
		return
	var ap := Item.use_ap(w, u, p)
	if w.sb(u, 0xE) < ap:
		say_msg(0x1AE, [ap])
		return
	if w.pocket_state(u, p) == 2:
		say_msg(0x1B8)
		return
	if fire_map == null or fire_map.cell(h.x, h.y) != 1:
		return
	var a := w.pocket_ammo(u, p)
	var wh := w.ammo(a, 8) & 15
	if wh == 9:
		_do_item(u, p, ap, h)
		return
	var up := w.pos(u)
	var radius := 0 if wh == Action.MINE_WARHEAD else 1
	var dist := Pd2World.hexdist(up.x, up.y, h.x, h.y)
	var q := 0x1CC if (radius < dist or wh != 1) else 0x1CB
	# 0x1CC shows the AP needed, the AP left and the distance (0x4ED25A); 0x1CB none
	_confirm(msg(q, [ap, w.sb(u, 0xE), dist] if q == 0x1CC else []), _do_item.bind(u, p, ap, h))


func _do_item(u: int, p: int, ap: int, h: Vector2i) -> void:
	var ih := BattleItemHooks.new()
	ih.battle = self
	ih.anims = options & 0x10 == 0
	var before := {}
	for q in w.n_units:
		before[q] = [w.ub(q, 0xD), w.ub(q, 0) & 0x10]
	Item.command(w, rng, u, p, ap, h.x, h.y, ih, options & 2 != 0)
	if w.pocket_count(u, p) == 0:
		w.setb(u, 0x1B + 2 * p, 0xFF)          # clear_pocket (0x4286D0)
	for q in w.n_units:
		if w.ub(q, 0xD) < before[q][0]:
			say("%s: %d damage" % [unit_name(q), before[q][0] - w.ub(q, 0xD)])
		elif w.is_enemy(q) and w.ub(q, 0) & 0x10 and not before[q][1]:
			say("%s spotted" % unit_name(q))
	mode = ""
	_after_command()


func _cmd_search() -> void:
	## cmd_search (Action.player_search, emulated).
	if selected == -1:
		return
	var u := selected
	if w.sb(u, 0xE) < Action.search_cost(w, u):
		say_msg(0x1AE, [Action.search_cost(w, u)])     # ui_not_enough_ap (cmd_search 0x426B10)
		return
	_confirm(msg(0x1C8), func():
		var found: Array = Action.player_search(w, u)
		var enemies := found.filter(func(k): return w.is_enemy(k))
		say("%s searches: %d enemy unit(s) found." % [unit_name(u), enemies.size()])
		for k in enemies:
			say("  enemy found: %s" % unit_name(k))
		_after_command())


func _cmd_conceal() -> void:
	## cmd_conceal (Action.conceal_check, then the AI's conceal rule; emulated).
	if selected == -1:
		return
	var u := selected
	var why: Variant = Action.conceal_check(w, u)
	var cost := 3 if (w.ucrew(u, 8) >> 3) & 1 else 6
	if not (why is String and why == ""):
		if why is String:                             # "ap": ui_not_enough_ap (cmd_conceal 0x426C00)
			say_msg(0x1AE, [cost])
		else:
			say_msg(why)
		return
	# 0x1B0 shows the AP needed, the AP left and the cover of the unit's hex
	_confirm(msg(0x1B0, [cost, w.sb(u, 0xE), w.cover(u)]), func():
		Ai.ai_conceal(w, u)
		say("%s conceals." % unit_name(u))
		_after_command())


func _cmd_carry_mode() -> void:
	## Carry when the unit carries nobody, release otherwise (the unit menu's entry 10).
	if selected == -1:
		return
	var u := selected
	var carrying := w.ub(u, 0x34) != 0xFF
	var res: Array = Action.release_candidates(w, u) if carrying else Action.carry_candidates(w, u)
	if res[0].is_empty():
		if res[1] is String:                          # "ap": ui_not_enough_ap (cmd_release: 2; cmd_carry: its cost)
			say_msg(0x1AE, [2 if carrying else Action.carry_cost(w, u)])
		else:
			say_msg(res[1])
		return
	carry_hexes = []
	for v in res[0]:
		carry_hexes.append(Vector2i(v.x, v.y))
	_set_mode("carry")


func _cmd_carry_click(h: Vector2i) -> void:
	if not h in carry_hexes:
		return
	var u := selected
	if w.ub(u, 0x34) == 0xFF:
		var o := w.O[h.x + MAP * h.y] - 1
		_confirm(msg(0x1B5), func():
			var why := Action.player_carry(w, u, o)
			if why != -1:
				say_msg(why)
			else:
				say("%s picks up %s." % [unit_name(u), unit_name(o)])
			_set_mode("")
			_after_command(), 1)                     # 0x427410: a message box, kind 1
	else:
		var carried := w.ub(u, 0x34)
		_confirm(msg(0x1B2), func():
			Action.player_release(w, u, h.x, h.y)
			if not carried in squad:
				pass
			say("%s sets down %s." % [unit_name(u), unit_name(carried)])
			_set_mode("")
			_after_command(), 1)                     # 0x426FD6: a message box, kind 1


var _safe_shown := 0


## RULES.md 5.23: the play-safe paths taken since the last report (the game would have
## crashed or hung there), shown in the log.
func _show_safe() -> void:
	while _safe_shown < w.safe_log.size():
		say("[color=orange]%s[/color]" % w.safe_log[_safe_shown])
		_safe_shown += 1


func _after_command() -> void:
	_command_over()
	_script_state()
	_show_safe()
	if w.fault != "":
		say("[color=red]rules fault: %s[/color]" % w.fault)
		w.fault = ""
	_update_move_map()
	_check_end()



# --- the battle's system menu (0x4847C0: Title.battle_menu) ------------------------------

class MenuDriveHooks extends Title.BattleSaveHooks:
	## The system menu's lists and questions answered from a queue (as SortieDriveHooks);
	## past its end the request is recorded and cancelled. A dry run (on a copy of the
	## world) writes no file and runs no script: it finds the next question; the real run
	## writes to user://saves and runs the mission's load and start scripts.
	var battle
	var answers: Array
	var request: Variant = null
	var dry := true
	var out := {}
	var rec := ""                    # the last PD2RECnn.BIN read (its "Fix bugs" mark)
	var notes: Array = []
	var loaded := false

	func _init(a: Array, b, d: bool) -> void:
		answers = a.duplicate()
		battle = b
		dry = d

	func _next(req: Array, d: int) -> int:
		if not answers.is_empty():
			return answers.pop_front()
		if request == null:
			request = req
		return d

	func menu() -> int:
		return _next(["menu"], -2)

	func box(msg: int) -> int:
		return _next(["box", msg], 0)

	func slot(load: bool) -> int:
		return _next(["slot", load], 0x29)

	func ask(line: Array) -> int:
		return _next(["ask", line], 0)

	func note(text: int) -> int:
		notes.append(text)
		return 0

	func error(text: int) -> void:
		notes.append(text)

	func read(name: String) -> Variant:
		if name.begins_with("PD2REC"):
			rec = name
		return out[name] if out.has(name) else SaveFiles.read(name)

	func write(name: String, data: PackedByteArray) -> bool:
		if dry:
			out[name] = data
			return true
		return SaveFiles.write(name, data)

	func campaign_set(w: Pd2World) -> void:
		var t := GameData.tables("pd2" if w.campaign else "dash")
		w.records = Pd2World.new(t.machines, t.launchers, t.ammo, PackedByteArray(), 1).records

	func load_script() -> void:
		loaded = true
		if not dry:
			battle.set_choices(SaveFiles.marked(rec), SaveFiles.rules_of(rec))
			battle.rng.state = battle.w.ds16(0x50AD90) & 0xFFFF     # the save's random() word
			MissionScripts.run_load(battle.w)

	func start_script() -> int:
		return 0 if dry else MissionScripts.run_start(battle.w, battle.rng, battle.mission_hooks)


var menu_answers: Array = []
var sysmenu_panel: Control = null
var menu_answers_scripted: Array = []      # tests: the system menu's answers, taken in turn


func _cmd_system() -> void:
	## the command menu's entry 0x10: the system menu (SAVE, LOAD and the six options)
	if busy or mission_over or sysmenu_panel != null:
		return
	menu_answers = []
	_menu_advance()


func _menu_advance() -> void:
	var dry := MenuDriveHooks.new(menu_answers, self, true)
	Title.battle_menu(w.duplicate_world(), dry)
	if dry.request != null:
		if not menu_answers_scripted.is_empty():
			menu_answers.append(menu_answers_scripted.pop_front())
			_menu_advance()
			return
		_menu_ask(dry.request)
		return
	_menu_close()
	var real := MenuDriveHooks.new(menu_answers, self, false)
	w.set_ds16(0x50AD90, rng.state)            # random()'s word goes into the save
	var r := Title.battle_menu(w, real)
	for t in real.notes:                 # (0x452170: a centred red line until a click)
		say(menu_text(t))
		if not auto_react and not _headless():
			await note_line(menu_text(t))
	if r in Title.BATTLE_ABORTS:
		_game_closed(r)
		return
	mission_hooks.options = w.options
	if real.loaded:
		_reload_scene()
		return
	_update_move_map()
	overlay.queue_redraw()


func menu_text(t: int) -> String:
	## a note's text: a battle message (WMES) below 0x500000, else Pd2.exe's
	## (0x408B70 prints 0x5181A8, "%s", with "KEMURI open error")
	return msg(t) if t < 0x500000 else SaveFiles.exe(0x518154 if t == 0x5181A8 else t)


func _reload_scene() -> void:
	## after the system menu's load: the battle scene of the loaded mission, with the world
	## as 0x4847C0 left it (the player's phase goes on)
	var b: Node = load("res://ui/battle.tscn").instantiate()
	b.campaign = "pd2" if w.campaign else "dash"
	b.mission_index = Debrief.chunk(w) - 1
	b.title_carry = {"world": w, "rng": rng}
	b.auto_react = auto_react
	b.auto_form = auto_form
	b.sortie_window = sortie_window
	b.plan_window = plan_window
	get_tree().root.add_child(b)
	get_tree().current_scene = b
	queue_free()


func _menu_close() -> void:
	if sysmenu_panel and is_instance_valid(sysmenu_panel):
		if react_panel == sysmenu_panel:
			react_panel = null
		sysmenu_panel.queue_free()
	sysmenu_panel = null


func _sysmenu_pick(v: int) -> void:
	menu_answers.append(v)
	_menu_close()
	_menu_advance()


func _menu_cancel() -> void:
	menu_answers = []
	_menu_close()


func menu_slot_line(line: Array) -> String:
	## 0x477EB0's line: wsprintfA's format 0x517990 with the mode, the name, the time
	## (0x453900; 0x50CBD1 for a save made outside a battle) and the verb
	var when: String = line[2] if line[2] != null else SaveFiles.exe(Title.SLOT_SORTIE_TIME)
	return GameData.exe_raw("dash", 0x517990) % [SaveFiles.exe(line[0]), SaveFiles.saved_name(line[1]),
		when, SaveFiles.exe(0x517988 if line[3] else 0x517978)]


func _menu_ask(req: Array) -> void:
	## 0x4847C0's windows (Title.battle_menu's questions, answered through menu_answers):
	## - the menu: 0x40C090 of its 8 entries (DS:0x518224 ..), 8 columns, at the info panel's
	##   client (x + 0x48, bottom - 0xB6), kept inside the main window; a right click cancels;
	## - an option's question: ui_message_box (kind 0), its first answer 1;
	## - the save's / load's lists (0x477580 / 0x477770): 0x477B10's rows ("%2d:%8s %-18s %-5s
	##   %02d/%02d/%02d %02d:%02d", DS:0x517930; New File DS:0x4FD008 first to save while
	##   there are at most 0x27), 0x40C090 of 0x35 columns centred, a right click 0x29; none:
	##   WMES 10 / 0xD as a red message line (0x4521C0), then 0x29;
	## - the slot's line (0x477EB0): wsprintfA of DS:0x517990 in ui_message_box (kind 1)
	_menu_close()
	match req[0]:
		"menu":
			var labels := []
			for i in Title.SYSTEM_LABELS.size():
				labels.append(SaveFiles.exe(Title.SYSTEM_LABELS[i]))
			var ic := 8                         # (engine-side: wider for longer translations)
			for t in labels:
				ic = maxi(ic, GameWindow.text_cols(str(t)))
			var gw := GameWindow.select_window(0, 0, ic, 0, 0, labels, ic, [], true)
			var x := 432 + 0x48
			var y := MAIN_H - 0xB6
			if x + int(gw.size.x) - 1 > MAIN_W:
				x = MAIN_W - int(gw.size.x)
			if y + int(gw.size.y) - 1 > MAIN_H:
				y = MAIN_H - int(gw.size.y)
			gw.position = Vector2((maxi(x, 0) >> 3) << 3, maxi(y, 0))
			gw.role = "system_menu"
			sysmenu_panel = _hold([gw])
			gw.chosen.connect(func(v: int):
				if v < 0:
					_menu_cancel()
				else:
					_sysmenu_pick(v))
		"box", "ask":
			var text := msg(req[1]) if req[0] == "box" else menu_slot_line(req[1])
			var l: Array = BOX_LABELS[0 if req[0] == "box" else 1]
			var gw := open_box(text, [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])])
			gw.role = "system_box"
			sysmenu_panel = gw.get_parent()
			gw.chosen.connect(func(v: int): _sysmenu_pick(1 if v == 0 else 0))
		"slot":
			var loading: bool = req[1]
			var saved := []
			for sl in Title.SLOTS:
				var d: Variant = SaveFiles.read(Title.rec_name(sl))
				if d != null and (d as PackedByteArray).size() >= 8 and (d as PackedByteArray).slice(0, 8) == Title.magic():
					saved.append(sl)
			var rows := []
			var picks := []
			if not loading and saved.size() <= 0x27:
				rows.append(GameData.exe_text(campaign, 0x4FD008))
				picks.append(saved.size() + 1)
			for sl in saved:
				var line: Variant = Title.slot_line(SaveFiles.read(Title.rec_name(sl)), 0xFF, false)
				if not line is Array:
					continue
				var when: String = line[2] if line[2] != null else SaveFiles.exe(Title.SLOT_SORTIE_TIME)
				var t := SaveFiles.modified_time(Title.rec_name(sl))
				rows.append(wsp(GameData.exe_raw("dash", 0x517930), [sl, SaveFiles.exe(line[0]), SaveFiles.saved_name(line[1]), when,
					int(t.get("year", 1980)) - 1980 + 0x50, int(t.get("month", 1)), int(t.get("day", 1)), int(t.get("hour", 0)), int(t.get("minute", 0))]))
				picks.append(sl)
			if rows.is_empty():
				show_line(msg(0xD if loading else 10), true)
				_sysmenu_pick(0x29)
				return
			var ic := 0x35
			for r in rows:
				ic = maxi(ic, GameWindow.text_cols(str(r)))
			var gw := GameWindow.select_window(0, 0, ic, 0, 0, rows, ic, [], true)
			gw.position = Vector2((maxi((MAIN_W - int(gw.size.x)) >> 1, 0) >> 3) << 3, maxi((MAIN_H - int(gw.size.y)) >> 1, 0))
			gw.role = "system_slots"
			sysmenu_panel = _hold([gw])
			gw.chosen.connect(func(v: int):
				_sysmenu_pick(picks[v] if v >= 0 and v < picks.size() else 0x29))
		_:
			_menu_cancel()


# --- the turn --------------------------------------------------------------------

func _view_reset(side: int) -> void:
	## mission_loop: clear_view (0x47D5C0), or view_all (0x437370) with option bit 7
	if options & 0x80:
		Turn.view_all(w, side)
	else:
		Turn.clear_view(w, side)


func _turn_start() -> void:
	## mission_loop's LAB_00436b39 (w.phase is 3 here): smoke clears (0x483B50), spotted
	## flags (0x437440), the computer's view and recon pass, the AI memory of spotted
	## DoLLS (0x480C60); then the player's phase, view and recon pass, the player's
	## fire-support strikes (0x4E37A0(0)) and their marks (0x483ED0(0), as refresh_strikes),
	## the reinforcements (0x44F2E0), the sensors (0x480910), the timed explosives
	## (0x480280) and the reaction flags cleared. (The date window 0x4361C0, the camera
	## 0x436360 and 0x4F3DA0 are display.) The airdrop (0x44AEA0) comes first.
	Turn.smoke_clears(w, rng)
	Turn.clear_spotted_all(w, options)
	Turn.clear_view(w, 3)
	Turn.recon_pass(w, 3)
	Turn.memory_record(w)
	w.phase = 0
	_view_reset(0)
	Turn.recon_pass(w, 0)
	_scan_window()                        # WMES 0x1FE's window, 500 ms, the date window
	_airdrop()                            # 0x44AEA0
	_strikes(0)
	AiTurn.refresh_strikes(w, 0)         # 0x483ED0(0)
	_reinforcements()                     # 0x44F2E0
	Item.sensors_tick(w)                  # 0x480910
	_bombs()                              # 0x480280
	Turn.clear_reacted_all(w)


func _end_turn() -> void:
	## mission_loop (0x436690) after the player's commands, call by call. It runs on a
	## worker thread: the computer's turn, its strikes and the mission script may ask the
	## player (reactions, interception, counter-battery, escapes).
	if busy or mission_over:
		return
	# (the player's phase ends: a command left open (the move entry, a fire pick) ends with
	# it; the next phase starts command_loop afresh, idle)
	_set_mode("")
	_loop_due = false
	_loop_u = -1
	_loop_back = Callable()
	busy = true
	say("[b]Enemy phase[/b]")
	if auto_react:
		var r := _enemy_phase()
		_end_turn_finish(r[0], r[1], r[2])
		return
	ai_running = true
	view_w = w.duplicate_world()
	ai_thread = Thread.new()
	ai_thread.start(_ai_phase)


func _autosave() -> void:
	## mission_loop after the player's phase (command_loop's 0): __save__.dat by 0x4778D0 (the
	## image with its CRC, which also goes into DS:0x50ADF3 / F4) and KEMURI__.DAT by
	## mission_state(-1, 0) (0x484160: the F layer packed, the AI memory). Nothing reads them
	## back; a failed write is the game's 0x10000 (not taken here: the engine goes on)
	SaveFiles.write("__save__.dat", Title.write_save(w))
	var size := Title.KEMURI_PD2 if w.campaign else Title.KEMURI_DASH
	SaveFiles.write("KEMURI__.DAT", Title.kemuri_pack(w).slice(0, size))


func _enemy_phase() -> Array:
	## [the computer's result, its undefined units, the end code]: mission_loop leaves its
	## turn loop when DS:0x50ADF2 is set after the turn script's stage 1 or stage 0
	_autosave()
	Turn.support_fire(w, 0)
	_script_turn(1)
	if w.ds8(0x50ADF2):
		return [0, [], w.ds8(0x50ADF2)]
	Turn.clear_spotted_all(w, options)
	_view_reset(0)
	Turn.recon_pass(w, 0)                # still the player's phase
	w.phase = 3
	Turn.turn_upkeep(w, rng, Turn.PHASE_ENEMY, options, panel_ds)
	Turn.refill_ap(w, Turn.PHASE_ENEMY)
	Turn.clear_view(w, 3)
	Turn.recon_pass(w, 3)
	var sres := _strikes(3)                # 0x4E37A0(3)
	if sres in Ai.AI_ABORT:
		return [sres, [], 0]
	Turn.memory_forget(w)
	Turn.clear_reacted_all(w)
	hooks.flag = 0
	var undefined := []
	# ENEMY THINK's other ticks (ai_progress inside ai_move, the fields, the behaviours ...),
	# deferred to the main thread as hooks.progress() is
	Ai.progress_cb = func() -> void: call_deferred("_think", true)
	var res := AiTurn.run(w, rng, hooks, w.ds8(0x50ADF1), false, undefined)
	Ai.progress_cb = Callable()
	Turn.support_fire(w, 3)
	w.phase = 0
	Turn.turn_upkeep(w, rng, Turn.PHASE_PLAYER, options, panel_ds)
	Turn.refill_ap(w, Turn.PHASE_PLAYER)
	w.phase = 3
	_script_turn(0)
	if w.ds8(0x50ADF2):
		return [res, undefined, w.ds8(0x50ADF2)]
	Turn.clear_strikes(w)                # 0x46F590(0)
	_turn_start()
	return [res, undefined, 0]


func _ai_phase() -> void:
	## Worker thread: the enemy phase. Only the questions talk to the main thread meanwhile;
	## input is blocked by `busy`.
	var r := _enemy_phase()
	call_deferred("_ai_done", r[0], r[1], r[2])


# --- the flight window (RadarView) ----------------------------------------------------

var radar_view: RadarView


func _radar() -> RadarView:
	if radar_view == null:
		radar_view = RadarView.new()
		radar_view.battle = self
		radar_view.visible = false
		# (in the main window's client with its windows and the panel: 640 x 400)
		_win_root().add_child(radar_view)
	radar_view.scale = Vector2.ONE
	radar_view.position = Vector2.ZERO
	return radar_view


func _radar_front(r: RadarView) -> void:
	## the flight window (640 x 400, DS:0x554FBC) opens over the panel too: its status rows
	## (x 400-495) and close button (0x24A, 0x181) are under the port's side panel otherwise
	if not r.visible:
		r.get_parent().move_child(r, -1)   # (windows opened after it go over it)
	r.visible = true


func radar_show(snap: Dictionary, param := 0) -> void:
	var r := _radar()
	r.close_button = param == 1           # (0x43E510(1): the area map's 戻る)
	r.snap = snap
	_radar_front(r)
	r.queue_redraw()


func radar_update(snap: Dictionary) -> void:
	var r := _radar()
	r.snap = snap
	r.queue_redraw()


func radar_face(a: int, code: int, b: int) -> void:
	var r := _radar()
	_radar_front(r)
	r.radio_face(a, code, b)


func radar_say(t: String, code: int) -> void:
	var r := _radar()
	var gw = r.radio_say(t, code)
	gw.print_text(str(r.lines[(code >> 4) & 0xF][0]))


func radar_say_wait(t: String, code: int) -> void:
	var r := _radar()
	_radar_front(r)                      # (the radio's windows are the flight window's)
	var gw = r.radio_say(t, code)
	gw.waits = true
	await gw.print_text(str(r.lines[(code >> 4) & 0xF][0]))
	react_sem.post()


var area_screen: AreaScreen = null
var area_st = null                 # Flight.AreaDraw: the area map's window records (ovseg 18)


func area_draw(ev: Array, transparent := false) -> void:
	## on a worker thread: the area map's events (Flight's) played on its screen, waiting
	## until they are done (their '@' clicked). auto_react: not shown.
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id() or ev.is_empty():
		return
	call_deferred("_area_play", ev, transparent)
	waiting_on = "_area_play"
	react_sem.wait()
	waiting_on = ""


func _area(transparent := false) -> AreaScreen:
	if area_screen == null or not is_instance_valid(area_screen):
		area_screen = AreaScreen.new()
		area_screen.battle = self
		area_screen.campaign = campaign
		area_screen.mouse_filter = Control.MOUSE_FILTER_PASS if transparent else Control.MOUSE_FILTER_STOP
		_win_root().add_child(area_screen)
	return area_screen


func _area_play(ev: Array, transparent: bool) -> void:
	var a := _area(transparent)
	await a.play(ev)
	if transparent and not w.radar:
		area_close()                   # (the height map over the battle map: its window closed)
	react_sem.post()


func area_close() -> void:
	## 0x37A1: the area map's windows and screen gone (DS:0x8FEE is the flow's)
	if area_screen and is_instance_valid(area_screen):
		area_screen.queue_free()
	area_screen = null
	area_st = null


func ask_area_region(grid_only := false) -> Array:
	## 1126:39 on 0x1EC's regions (worker thread): [index, click position]; a right click is
	## ignored. grid_only: the cell picker's click (region 24 or none). auto_react: close.
	if not scripted.is_empty():
		var v: Variant = scripted.pop_front()
		return v if v is Array else [int(v), Vector2i.ZERO]
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return [-1 if grid_only else 23, Vector2i.ZERO]
	call_deferred("_open_area_region")
	waiting_on = "_open_area_region"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _open_area_region() -> void:
	var a := _area()
	a.area_regions()
	a.picking = true
	a.region_picked.connect(func(r: int, at: Vector2i):
		react_answer = [r, at]
		react_sem.post(), CONNECT_ONE_SHOT)


func radar_close(n: int) -> void:
	_radar().radio_close(n)


func radar_hide() -> void:
	## 0x43F060 (from the panels' refresh, ui_refresh_panels 0x4363D0): the window goes
	if radar_view:
		radar_view.visible = false
		radar_view.radio_close(-1)


func _think(tick: bool) -> void:
	## ENEMY THINK's bar in the info panel (0x42B2A0 / 0x42B360)
	if info_panel and is_instance_valid(info_panel):
		if tick:
			info_panel.think_tick()
		else:
			info_panel.think_reset()


func _ai_done(res: int, undefined: Array, end_code := 0) -> void:
	radar_hide()
	ai_thread.wait_to_finish()
	ai_thread = null
	ai_running = false
	view_w = null
	overlay.queue_redraw()
	_end_turn_finish(res, undefined, end_code)


func _end_turn_finish(res: int, undefined: Array, end_code := 0) -> void:
	if end_code:
		busy = false
		_end_mission(end_code)
		return
	last_ai_result = res
	if not undefined.is_empty():
		say("[color=gray](%d unit(s) reached a case the game leaves undefined; their orders ended there)[/color]" % undefined.size())
	if res in Ai.AI_ABORT:
		say("The computer's turn ended early (code 0x%X: its path-search pool ran out)." % res)
	_show_safe()
	if w.fault != "":
		say("[color=red]rules fault: %s[/color]" % w.fault)
		w.fault = ""
	turn += 1
	say("[b]Turn %d[/b]" % turn)
	busy = false
	if selected != -1 and not w.active(selected):
		_next_unit()
	_update_move_map()
	_check_end()
	if not mission_over:
		_player_phase()


var _scan_pending := false
var _scan_win: GameWindow = null


func _scan_window() -> void:
	## mission_loop's turn change: a framed 18 x 1 window centred with WMES 0x1FE (索敵マップ
	## 作成中) while the views are worked out, the map redrawn (0x4F3DA0), a 500 ms wait
	## (0x452740), the window closed, then ui_date_window. On the main thread (the first
	## turn's start) it is shown by _begin_done.
	if auto_react or _headless():
		return
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		_scan_pending = true
		return
	call_deferred("_scan_open")
	OS.delay_msec(500)
	call_deferred("_scan_close")


func _scan_show() -> void:
	_scan_open()
	await get_tree().create_timer(0.5).timeout
	_scan_close()


func _scan_open() -> void:
	var gw := GameWindow.text_window(0, 0, 0x12, 1, 0)
	gw.waits = false
	gw.position = Vector2(((MAIN_W - int(gw.size.x)) >> 4) << 3, (MAIN_H - int(gw.size.y)) >> 1)
	gw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_win_root().add_child(gw)
	gw.print_text(msg(0x1FE))
	_scan_win = gw


func _scan_close() -> void:
	if _scan_win != null and is_instance_valid(_scan_win):
		_scan_win.queue_free()
	_scan_win = null
	_refresh_info()                       # ui_date_window 0x4361C0


func _player_phase() -> void:
	## mission_loop's player phase: ui_date_window, view_first_doll (scroll_to the first own
	## active unit by index), then ui_message_line WMES 0x1E1 (ユーザーターン開始) until its
	## click, then command_loop; with no own unit active and no mouse button held the phase
	## is skipped
	if auto_react or _headless():
		return
	_refresh_info()
	var first := -1
	for u in 254:
		if w.active(u) and not w.is_enemy(u):
			first = u
			break
	if first != -1:
		scroll_to_hex(w.pos(first).x, w.pos(first).y)
	elif not (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
		_end_turn()
		return
	show_line(msg(0x1E1))


# --- the mission's event scripts (MissionScripts; DS:0x50CE72 selects them) --------------

class BattleMissionHooks extends MissionScripts.Hooks:
	var battle

	## 0x43BA20's cols by the label array (or its first label) the call passes: the list
	## window is that wide, its labels printed "%NNs" (read at each call site)
	const DIALOG_COLS := {0x517F88: 6, 0x50CBC1: 4, 0x517F80: 4, 0x517F78: 4, 0x51AD78: 0xA,
		0x50CBB9: 4, 0x51E840: 0xE, 0x51D864: 0xC, 0x51E200: 4, 0x51E220: 4, 0x51E8CC: 0x10,
		0x51E894: 8, 0x51E908: 0xE, 0x51E948: 0xE}

	func dialog(msg: int, args: Array, choices: int) -> int:
		## 0x43BA20 with its choice labels (MissionScripts.CHOICES: the label arrays the
		## mission passes, e.g. 実行 / 中止 DS:0x50CBC1, はい / いいえ DS:0x517F88); the escape
		## question of missions 1 and 3 (0xAA) names the pilot (given and family names)
		var a := _args(args)
		var labels := [battle.ui("UI_YES"), battle.ui("UI_NO")]
		## (or the labels' own addresses, which mission 9 of DASH pushes one by one)
		var arr: Variant = MissionScripts.CHOICES.get(battle.script_no, {}).get(msg, 0)
		var ptrs: Array = []
		if arr is Array:
			for pt in arr:
				ptrs.append("%X" % pt)
		else:
			ptrs = GameData.tables(battle.campaign).get("script_choices", {}).get("%X" % arr, [])
		if ptrs.size() >= 2:
			labels = []
			for pt in ptrs:
				labels.append(GameData.exe_text(battle.campaign, str(pt).hex_to_int()))
		var nd: Variant = MissionScripts.NAME_DIALOGS.get(battle.script_no, -1)
		if (nd is Array and msg in nd) or (nd is int and nd == msg):
			var names: Array = GameData.tables(battle.campaign).crew_names
			var nm: Array = names[args[0]] if args[0] < names.size() else ["", ""]
			a = [nm[0], nm[1]]
		## (a question of Pd2.exe's own, e.g. mission 8's pickup point 0x51AEFC)
		var text: String = GameData.exe_text(battle.campaign, msg, a) if msg >= 0x500000 else battle.msg(msg, a)
		## 0x43BA20 with choices: the text window and the list at (x + 0x150, y), no right
		## click (open_order; the list as wide as its widest label)
		battle.say(text.replace("@", "\n").strip_edges())
		var key: int = arr if arr is int else (int(arr[0]) if arr is Array and not arr.is_empty() else 0)
		battle.dialog_msg = msg
		return int(battle.ask_order(text, labels.slice(0, maxi(choices, 2)), DIALOG_COLS.get(key, 0)))

	func message(msg: int, args := []) -> int:
		## 0x43BA20 without choices: the framed 40 x 5 window centred, the text and its '@'
		## click (open_order)
		var t: String = battle.msg(msg, _args(args))
		battle.say(t.replace("@", "\n").strip_edges())
		battle.script_window(battle.order_message.bind(t))
		return 0

	func note(msg: int) -> int:
		## 0x452170 from an init (the pre-battle screen: MES.PCK), e.g. mission 10's 0x1CE:
		## 0x452200 with its red start, a centred line at y 0xAA until a click
		battle.say(battle.mes(msg))
		battle.script_window(battle.note_line.bind(battle.mes(msg)))
		return 0

	func scroll(x: int, y: int) -> int:
		## scroll_to (0x4F4730): the map window's view centred on the hex (its redraw)
		if not battle.auto_react:
			battle.call_deferred("scroll_to_hex", x, y)
		return 0

	func speech() -> int:
		## the mission's speech hook (table 0x51EEB8; mission 1's runs the flight turn and
		## the arrival scenes, 0x499830)
		return MissionScripts.run_speech(battle.w, battle.rng, self)

	func end_dialog(msg: int, sign := -1) -> int:
		## 0x4DD390 with no choices in the sortie (the deploy hook's refusal, MES.PCK, with
		## a group's call sign for its %s): its window on the sortie screen; the hook looks
		## only at the abort codes. In the briefing (an init's message) it is shown at once.
		# (mission 13's 0x12A names the group twice: 0x4B1A3B pushes the call sign two times)
		var name: String = battle.sortie_arg(["sign", sign]) if sign >= 0 else ""
		var t: String = battle.mes(msg, [name, name])
		if battle.briefing_now:
			battle.say(t)
			battle.script_window(battle.dialog_wait.bind(t))
			return 0
		battle.sortie_dialogs.append(t)
		return 0

	func box(msg: int, args: Array, kind: int) -> int:
		## ui_message_box: buttons DS:0x50CBC9[kind] (了解 / 中止, 実行 / 中止): 1 the first
		var l0: int = 0x510454 if kind == 1 else 0x510444
		var text: String = battle.msg(msg, _args(args))
		battle.dialog_msg = msg             # (tests: the question being asked; cleared after)
		var r: int = battle.ask_choice(text, [[GameData.exe_text(battle.campaign, l0), 1],
				[GameData.exe_text(battle.campaign, l0 + 8), 0]], 1)
		battle.dialog_msg = -1
		return r

	func line(msg: int, args := []) -> int:
		## 0x4521C0: ui_message_line(text, red) of a message, or of one of Pd2.exe's own
		## strings (an address)
		var t: String = GameData.exe_text(battle.campaign, msg, _args(args)) if msg >= 0x500000 else battle.msg(msg, _args(args))
		battle.say(t.replace("@", "\n").strip_edges())
		battle.script_window(battle.line_wait.bind(t, true))
		return 0

	func prompt(msg: int, args := []) -> int:
		## ui_prompt_at_cursor 0x47EBE0: the text carries its own two words (設置 / 中止); 0 the
		## first, a right click the second
		var text: String = battle.msg(msg, _args(args))
		return 0 if battle.ask_prompt(text, true) else 1

	func fuse(msg: int, low: int) -> int:
		## 0x429200: the fuse list, "%3d分" from low x 5 in steps of 5 (25 - low entries)
		## (DS:0x514240 per row), under a header window of the question; a right click -2
		var opts := []
		for i in 25 - low:
			opts.append([GameData.exe_text(battle.campaign, 0x514240, [(low + i) * 5]), i])
		opts.append(["", -2])
		return battle.ask_choice(battle.msg(msg), opts, 0, "fuse")

	func blast_start(x: int, y: int) -> int:
		battle.say(battle.uif("UI_BLAST", [x, y]))
		return 0

	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		var skipped: bool = battle.anim_frame(player, x, y, i, dy, dx, [])
		if skipped:
			_shot_skip = true
		return skipped

	func blast(x: int, y: int) -> int:
		## 0x417410 (anime_bomb): 0x80000 when a click skipped it
		battle.say(battle.uif("UI_BLAST", [x, y]))
		return 0x80000 if battle.anim_player(0x417410, x, y) else 0

	## DASH script 13's windows: the talk windows (0x48BF90 / 0x48C260 / 0x48C2B0, a
	## portrait and a text), the centred red line (0x452200), the escape's data window
	## (ui_window_print, its pictures), the fades (0x4875D0 / 0x487AE0), the radar's point
	## (0x48BA40) and route (0x453CD0), the shot's hit and kill animations (0x4101A0 /
	## 0x4103A0), the pauses (ui_wait)
	func talk(face: int, msg: int, args: Array, x: int, place: int) -> int:
		var t := _text(msg, args)
		battle.say(t)
		var h: int = battle.talk_slot()
		if h < 0:                                    # (all five in use)
			line(0x518B90)                           # "Event window full."
			return 0x10000
		battle.script_window(battle.talk_open.bind(h, face, t, x, place))
		return h

	func talk_more(h: int, msg: int, args: Array) -> int:
		var t := _text(msg, args)
		battle.say(t)
		if h >= 0 and h < 5 and battle.talk_used[h]:
			battle.script_window(battle.talk_print.bind(h, t))
		return 0

	func talk_close(h: int) -> int:
		battle.talk_close(h)
		return 0

	func notice(msg: int, args := []) -> int:
		## 0x452200(text, red 1): a centred line at y 0xAA until a click (MES.PCK)
		battle.say(battle.mes(msg))
		battle.script_window(battle.note_line.bind(battle.mes(msg)))
		return 0

	func print_text(msg: int, args := []) -> int:
		## ui_window_print into the escape's data window: its first print (DS:0x51C788, a
		## clear) is the picture window's, the others the text window's
		if msg == 0x51C788:
			battle.script_window(battle.data_open)
		elif msg < 0x500000:
			var a := _args(args)
			if msg == 0x13B:
				## (0x4B34E7's pushes: the name, the working set's machine +4, +5, the
				## unit's melee 0x4509E0 and +6, its recon 0x450A80 and +7, 0x450AF0 and +8,
				## the pockets +0x17; unit 0x2F)
				var w: Pd2World = battle.w
				var m := Pd2World.s8(w.ub(0x2F, 0xC))
				var rr := Sight.recon_range(w, 0x2F)
				a = [a[0] if a.size() > 0 else "", w.machine(m, 4), w.machine(m, 5),
						Ai.machine_melee_of(w, 0x2F), w.machine(m, 6), rr.x, w.machine(m, 7),
						rr.y, w.machine(m, 8), w.machine(m, 0x17)]
			var t: String = battle.msg(msg, a)
			battle.say(t)
			battle.script_window(battle.data_print.bind(t))
		return 0

	func picture() -> int:
		## the data window's pictures of unit 0x2F's machine (+0x19): datau.pac (0x40DFE0),
		## then hidan.pac (0x40E410), at (8, 6)
		battle.script_window(battle.data_picture)
		return 0

	func fade(level: int) -> int:
		battle.script_window(battle.fade_to.bind(level))
		return 0

	func fade_level() -> int:
		return battle.fade_lvl

	func ping(x: int, y: int) -> int:
		battle.script_window(battle.radar_ping.bind(Vector2i(x, y)))
		return 0

	func wait() -> int:
		## 0x453CD0 in script 13's stage 0: the route from DS:0x51C678 / 0x51C67A to
		## DS:0x50AD95 / 0x50AD97 drawn on the radar, 4 px squares every 4 px, 17 ms each
		var w: Pd2World = battle.w
		var p0 := Vector2i(Flight.s16(w.mem8(0x51C678) | w.mem8(0x51C679) << 8) * 0x18 + 8,
				Flight.s16(w.mem8(0x51C67A) | w.mem8(0x51C67B) << 8) * 0x18 + 8)
		var q := MissionScripts.m13_ds95(w)
		var p1 := Vector2i(q.x * 0x18 + 8, q.y * 0x18 + 0x20)
		battle.script_window(battle.radar_route.bind(p0, p1))
		return 0

	func ui_wait(ms: int) -> int:
		## ui_wait 0x452650: a plain pause
		battle.script_pause(ms)
		return 0

	func date_window() -> int:
		## ui_date_window 0x4361C0: the panel's TIME and PASSES boxes printed again
		if not battle.auto_react:
			battle.call_deferred("_refresh_info")
		return 0

	var _shot_skip := false

	func blast_open() -> int:
		_shot_skip = false
		return 0

	func shot_anim() -> int:
		## 0x4101A0 for 0x40F590(0x2F, 0)'s record (script 13's board): the hit's player of
		## 0x2F's launcher kind at 0x2E's hex (with its random draws for kinds 0 / 1), unless
		## the shooter's animation was skipped by a click (RULES.md 5.25)
		var w: Pd2World = battle.w
		if options & 0x10 or _shot_skip:
			return 0
		var lid := w.launcher_id(0x2F, 0)
		var ak := w.launcher(lid, 9) >> 4 if lid != -1 else 9
		Action.anim_hit(w, battle.rng, self, ak, w.sb(0x2E, 9), w.sb(0x2E, 10))
		return 0

	func hit_anim() -> int:
		## 0x4103A0: the kill's player (0x420CD0) at 0x2E's hex, the hex emptied at its end
		var w: Pd2World = battle.w
		if options & 0x10:
			return 0
		Action.anim_kill(w, battle.rng, self, w.sb(0x2E, 9), w.sb(0x2E, 10))
		return 0

	func _text(msg: int, args: Array) -> String:
		if msg >= 0x500000:                          # a format of Pd2.exe's (DS:0x51C728 "%s%s@")
			return GameData.exe_text(battle.campaign, msg, _args(args))
		return battle.msg(msg, _args(args))

	func click(mode: int) -> Variant:
		## ui_map_click: a hex of the map; the marked ones (F bit 1, set_target_mark) shown
		var marks := []
		for i in 72 * 72:
			if battle.w.F[i] & 2:
				marks.append(Vector2i(i % 72, i / 72))
		var r: Variant = battle.ask_hex(battle.ui("UI_PICK_HEX"), marks, -2)
		return r if r is Vector2i else int(r)

	func _args(args: Array) -> Array:
		## the scripts' format arguments: ["sign", n] is the radio call sign n (DS:0x50C7E5)
		var out := []
		for a in args:
			if a is Array and a.size() == 2 and str(a[0]) == "sign":
				out.append(GameData.call_sign(battle.campaign, int(a[1])))
			elif a is Array and a.size() == 2 and (str(a[0]) == "crew" or str(a[0]) == "family"):
				## a crew's given name (DS:0x50BCB5) or family name (DS:0x50BD4D), by its name id
				var names: Array = GameData.tables(battle.campaign).crew_names
				var nm: Array = names[int(a[1])] if int(a[1]) >= 0 and int(a[1]) < names.size() else ["", ""]
				out.append(nm[0] if str(a[0]) == "crew" else nm[1])
			elif a is Array and a.size() == 2 and str(a[0]) == "machine":    # a machine's name (DS:0x50C265)
				var mn: Array = GameData.tables(battle.campaign).get("machine_names", [])
				out.append(mn[int(a[1])] if int(a[1]) < mn.size() else "")
			else:
				out.append(a)
		return out


class BattleFlightHooks extends Flight.Hooks:
	## The flight engine's windows in the battle: the flight window (the radar map, its
	## status list, the radio's talk windows with their portraits: RadarView) and the
	## message log for the radio's lines; the air fight's melee asks its weapon prompt
	## (0x1A7, as 0x424490). Runs on the computer turn's thread: the world is copied here
	## and the window drawn on the main thread.
	var battle

	func radar_ping(x: int, y: int) -> int:           # 0x48BA40 from 0x43CC90: a contact flashed
		battle.script_window(battle.radar_ping.bind(Vector2i(x, y)))
		return 0

	func air_anim_draw(a: Vector2i, b: Vector2i) -> int:   # 0x441D70 past the radar check
		battle.script_window(battle.radar_air_anim.bind(a, b))
		return 0

	func radar_window(param: int) -> int:           # 0x43E510: the window opens
		battle.call_deferred("radar_show", RadarView.take(battle.w), param)
		return 0

	func radar_draw() -> int:                        # 0x43F150: the grid redrawn
		battle.call_deferred("radar_update", RadarView.take(battle.w))
		battle.w.grid.fill(0)               # (0x43F150 clears the grid once drawn: only the drawing reads it)
		return 0

	func air_report() -> int:                        # 0x43E9D0: the status list
		battle.call_deferred("radar_update", RadarView.take(battle.w))
		return 0

	func radio_face(a: Variant, code: Variant, b: Variant) -> int:
		if a is int and code is int:
			battle.call_deferred("radar_face", a, code, b if b is int else a)
		return 0

	func radio_say(msg: int, args: Array, code: Variant) -> int:
		var t: String = battle.msg(msg, battle.radio_args(args))
		battle.say(t.replace("@", "\n").strip_edges())   # (the log only: 0x4896C0 prints through 0x489140 alone)
		if code is int:
			if battle.auto_react or battle._headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
				battle.call_deferred("radar_say", t, code)
			else:
				# the line's window waits for its clicks ('@', a full window), as the game's
				# printer does, before the flight engine goes on
				battle.call_deferred("radar_say_wait", t, code)
				battle.waiting_on = "radar_say_wait"
				battle.react_sem.wait()
				battle.waiting_on = ""
		return 0

	func radio_close(n: int) -> int:
		battle.call_deferred("radar_close", n)
		return 0

	func use_weapon(a: int, p: int) -> bool:
		return battle.ask_prompt(battle.msg(0x1A7), true)


class BattleStrikeHooks extends Strike.Hooks:
	func panels_refreshed() -> void:
		## (0x4363D0's display part: the panel's unit -1, the flight window closed)
		battle.panel_ds = -1
		battle.call_deferred("radar_hide")

	func anim_flight(stage: int) -> void:
		battle.anim_flight(stage, anim_rec)

	func anim_view(k: int, sx: int, tx: int, ty: int) -> void:
		battle.anim_view(k, sx, tx, ty)

	func anim_close() -> void:
		battle.anim_close()

	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		return battle.anim_frame(player, x, y, i, dy, dx, anim_rec)

	func window_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> void:
		if anims:                       # a PC-98 record's window (no skip): Plus Dash's frames
			battle.anim_frame(player, x, y, i, dy, dx, anim_rec)

	## The strike executor (0x4E37A0) in the battle: a striker flying in draws the reaction
	## fire of the live hooks (flag 10), the radio goes through the flight engine's, the
	## lines and questions to the message log and the question box. The pickers (0x4E3230 /
	## 0x4E0450) are drawn as the game's lists (battle.cb_unit_rows / cb_slot_rows).
	var battle
	var w: Pd2World
	var rng: Pd2Random

	func react(u: int, cands: Array, easy := false) -> int:
		var h = battle.hooks
		var f: int = h.flag
		var e: bool = h.easy
		h.flag = 10
		h.easy = h.easy or easy        # DS:0x551D29 bit 1 forced on (a leaving reinforcement)
		var res: int = h.react(u)
		h.flag = f
		h.easy = e
		return res

	func radio(kind: int, g: int) -> int:
		return Flight.radio(w, rng, kind, g, battle.flight_hooks)

	func line(msg: int, args: Array = []) -> void:
		battle.say_msg(msg, battle.radio_args(args))

	func ask(msg: int) -> int:
		return 1 if battle.ask_box(battle.msg(msg), false) else 0

	func cb_pick(units: Array) -> int:
		var rows: Array = battle.cb_unit_rows(units)
		if rows.is_empty():                   # 0x4E3230: none listed, MES 0x1C3
			battle.say_msg(0x1C3)
			return -1
		var i: int = battle.ask_table(battle.ui("UI_PICK_SUPPORT"), [], rows, -2, battle.pick_table_cols(0x3B))
		return -1 if i == -2 else units[i]

	func cb_slot(u: int, g: int) -> int:
		return battle.ask_table(battle.ui("UI_PICK_WEAPON"), battle.text_cells(battle.msg_raw(0x1C5), []),
				battle.cb_slot_rows(u, g, cb_target), -2, 0x31)

	func mine_blast(x: int, y: int) -> void:
		battle.hooks.mine_blast(x, y)

	func intercept_choice(t: int, best: int) -> int:
		return battle.hooks.intercept_choice(t, best)


class BattleSupportHooks extends Strike.SupportHooks:
	## cmd_support_request's windows (0x4DF680) on the worker thread: the unit picker
	## (0x4DFE70: 0x3B columns centred, a refused row keeps it open), the 0x1C2 prompt, the
	## weapon picker (0x4E0450 against the fire point), the map click (ui_map_click mode 2:
	## the hexes marked, kind 2 the spotted enemy ground units, else every hex; a right
	## click cancels) and the boxes 0x201 / 0x202 (kind 0)
	var battle
	var w: Pd2World

	func line(msg: int) -> void:
		battle.say_msg(msg)

	func pick(rows: Array) -> int:
		return battle.ask_table(battle.ui("UI_PICK_SUPPORT"), [], battle.support_unit_rows(rows), -2, battle.pick_table_cols(0x3B))

	func prompt(msg: int) -> int:
		return 0 if battle.ask_prompt(battle.msg(msg), true) else 1

	func slot(k: int, g: int) -> int:
		return battle.ask_table(battle.ui("UI_PICK_WEAPON"), battle.text_cells(battle.msg_raw(0x1C5), []),
				battle.cb_slot_rows(k, g, -1), -2, 0x31)

	func click(k: int, s: int, kind: int, radius: int) -> Variant:
		var hexes := []
		if kind == 2:
			for y in 72:
				for x in 72:
					var o := w.O[x + 72 * y] - 1
					if o != -1 and w.is_enemy(o) and w.ub(o, 0) & 0x10 and w.unit_class(o) < 2:
						hexes.append(Vector2i(x, y))
		var v: Variant = battle.ask_map_click(hexes)
		return null if v is int else v

	func box(msg: int) -> int:
		return 1 if battle.ask_box(battle.msg(msg), false) else 0


func _cmd_support_request() -> void:
	## cmd_support_request (0x4DF680, Strike.support_request, emulated): short of 12 AP (6
	## with crew +8 bit 2) ui_not_enough_ap; else the pickers, the click and the boxes on a
	## worker thread until the unit runs out of AP or a picker is cancelled
	if selected == -1:
		return
	var u := selected
	var cost := Strike.support_cost(w, u)
	if w.sb(u, 0xE) < cost:
		say_msg(0x1AE, [cost])
		return
	var sh := BattleSupportHooks.new()
	sh.battle = self
	sh.w = w
	busy = true
	if auto_react:
		_support_done(u, Strike.support_request(w, u, sh))
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		var res: Variant = Strike.support_request(w, u, sh)
		call_deferred("_support_finished", u, res))


func _support_finished(u: int, res: Variant) -> void:
	move_thread.wait_to_finish()
	move_thread = null
	view_w = null
	_support_done(u, res)


func _support_done(u: int, res: Variant) -> void:
	busy = false
	hex_pick = []
	hex_pick_rc = false
	if res is Array:
		for o in res:
			say("%s calls support: %s, slot %d at (%d, %d)." % [unit_name(u), unit_name(o[0]), o[1] + 1, o[2], o[3]])
	_after_command()


func ask_map_click(hexes: Array) -> Variant:
	## ui_map_click on a worker thread (mode 2: no window, the hexes marked; "any" when
	## empty): the hex clicked, or -2 for a right click. auto_react / the main thread: -2.
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return -2
	call_deferred("_open_map_click", hexes)
	waiting_on = "_open_map_click"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _open_map_click(hexes: Array) -> void:
	hex_pick = hexes if not hexes.is_empty() else ["any"]
	hex_pick_rc = true
	overlay.queue_redraw()


func _strikes(side: int) -> int:
	## strike_executor (0x4E37A0, Strike.executor): the side's fire-support orders
	var sh := BattleStrikeHooks.new()
	sh.battle = self
	sh.w = w
	sh.rng = rng
	sh.anims = options & 0x10 == 0
	var before := []
	for k in w.n_units:
		before.append(w.ub(k, 0) & 1)
	var res := Strike.executor(w, rng, side, sh, options & 2 != 0)
	for k in w.n_units:
		if w.ub(k, 0) & 1 and not before[k]:
			say("[color=orange]%s destroyed[/color]" % unit_name(k))
	return res


func _reinforcements() -> int:
	## 0x44F2E0 (Strike.reinforcements): type-6 groups on the called point arrive or leave.
	## The game's leftover locals start at 0.
	var sh := BattleStrikeHooks.new()
	sh.battle = self
	sh.w = w
	sh.rng = rng
	var before := []
	for k in w.n_units:
		before.append([w.ub(k, 0) & 1, w.pos(k)])
	var res := Strike.reinforcements(w, rng, sh)
	for k in w.n_units:
		if w.ub(k, 0) & 1 and not before[k][0]:
			say("[color=orange]%s destroyed[/color]" % unit_name(k))
		elif before[k][1] == Vector2i(-1, -1) and w.active(k):
			say("%s enters the map" % unit_name(k))
	_show_safe()
	if w.fault != "":
		say("[color=red]rules fault: %s[/color]" % w.fault)
		w.fault = ""
	return res

class BattleBombHooks extends Turn.BombHooks:
	## The explosions: anime_bomb's frames (and a line in the log). The bomb hook (table
	## 0x51F158): MissionScripts.run_bomb, a no-op for the missions without one.
	var battle

	func explosion(x: int, y: int) -> bool:
		## anime_bomb (0x417410): its frames; true when a click skipped it (the view on the
		## hex first: 0x40F730's framing for a record without a shooter is the target's)
		battle.say("explosion at %d, %d" % [x, y])
		battle.anim_view(-1, -1, x, y)
		return battle.anim_player(0x417410, x, y)

	func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
		return battle.anim_frame(player, x, y, i, dy, dx, [])

	func mine_blast(x: int, y: int) -> void:
		battle.say("mine explodes at %d, %d" % [x, y])

	func bomb_hook(i: int) -> int:
		## the mission's bomb hook (table 0x51F158) for entry i
		return MissionScripts.run_bomb(battle.w, battle.rng, i, battle.mission_hooks)


func _bombs() -> int:
	## 0x480280 (Turn.timed_explosives): the fuses count down, a bomb at 0 goes off.
	var bh := BattleBombHooks.new()
	bh.battle = self
	var before := []
	for k in w.n_units:
		before.append(w.ub(k, 0) & 1)
	var res := Turn.timed_explosives(w, rng, bh, options)
	for k in w.n_units:
		if w.ub(k, 0) & 1 and not before[k]:
			say("[color=orange]%s destroyed[/color]" % unit_name(k))
	return res


class BattleDropHooks extends Drop.Hooks:
	## The airdrop in the battle: the transport's clicks, its menu, the passengers and their
	## hexes are asked on the worker thread (auto_react: the transport opens its menu at
	## once and drops everyone); melee is the game's; the reaction fire the live hooks'.
	var battle
	var w: Pd2World
	var rng: Pd2Random

	func line(msg: int, args: Array = []) -> void:
		battle.say_msg(msg, battle.radio_args(args))

	func react(u: int, cands: Array, easy := false) -> int:
		var h = battle.hooks
		var f: int = h.flag
		h.flag = 10
		var res: int = h.react(u)
		h.flag = f
		return res

	func discovered(u: int) -> int:
		battle.say_msg(0x1C7)
		return 0

	func panel(u: int) -> void:
		battle.call_deferred("_focus", u)

	func click(u: int, dests: Array) -> Variant:
		# ui_map_click mode 4 takes the marked hexes: the move command's and the transport's
		return battle.ask_hex(battle.uif("UI_TRANSPORT_MOVE", [battle.unit_name(u), w.sb(u, 0xE)]), dests + [w.pos(u)], w.pos(u))

	func ask2(msg: int, args: Array) -> int:
		return 0 if battle.ask_prompt(battle.msg(msg, args), true) else 1

	func drop_menu(u: int) -> int:
		## 0x44C7F0: 0x40C090 of DS:0x514DB8 / 0x514DD0 (降下 / 一斉降下), 10 columns at the
		## cursor, a right click cancelling
		return battle.ask_choice("", [[GameData.exe_text(battle.campaign, 0x514DB8), 0],
			[GameData.exe_text(battle.campaign, 0x514DD0), 1], ["", -2]], 1, "drop_menu")

	func pick(units: Array) -> int:
		## 0x44A7E0: a row per passenger, message 499 (%b 0x7F, the machine's code, the
		## pilot's given and family names), 21 columns at the cursor, a right click cancelling
		var opts := []
		var codes: Array = GameData.tables(battle.campaign).get("machine_codes", [])
		var names: Array = GameData.tables(battle.campaign).crew_names
		for k in units:
			var m := Pd2World.s8(w.ub(k, 0xC))
			var c := Pd2World.s8(w.ub(k, 0xB))
			var id := Pd2World.s8(w.crew[16 * c]) if c >= 0 else -1
			var nm: Array = names[id] if id >= 0 and id < names.size() else ["", ""]
			opts.append([battle.msg(0x1F3, [0x7F, codes[m] if m >= 0 and m < codes.size() else "", nm[0], nm[1]]), k])
		opts.append(["", -2])
		return battle.ask_choice("", opts, -2, "drop_who")

	func drop_click(k: int, hexes: Array) -> Variant:
		return battle.ask_hex(battle.uif("UI_DROP_WHERE", [battle.unit_name(k)]), hexes, -2)

	func box(msg: int) -> int:
		return 1 if battle.ask_box(battle.msg(msg), true) else 0

	func melee(a: int, b: int) -> int:
		return battle.hooks.melee(a, b)


class AdvDropHooks extends BattleDropHooks:
	## TACTICSn ovseg 19's windows in the battle scene (worker thread): the transport's and the
	## landing's clicks (7E4:4D8 mode 4 on the marked hexes), the question 0x1DC (7E4:2672), the
	## menu and the passengers' list as Plus Dash's (the same places), the notes (5AC:5F5) and
	## 0x1F7's window (7E4:262D) each waiting for its click, melee, the reaction fire
	## (0x163D(list, u, 10)). auto_react, or no scene: the menu at once, everyone dropped.
	var ai: AiHooks

	func line(msg: int, args: Array = []) -> void:
		if battle == null:
			return
		var t: String = battle.msg(msg, battle.radio_args(args))
		battle.say(t.replace("@", "\n").strip_edges())
		battle.script_window(battle.note_line.bind(t.trim_suffix("@"), msg != 0x1F7))

	func react(u: int, cands: Array, easy := false) -> int:
		return battle.adv_react(u, 10, ai, easy or w.adv_easy, cands) if battle != null else 0

	func discovered(u: int) -> int:
		if battle != null:
			var p := w.pos(u)
			battle.call_deferred("scroll_to_hex", p.x, p.y)
			battle.adv_show()
			battle.script_window(battle.note_line.bind(battle.msg(0x1C7).trim_suffix("@"), false))
		return 0

	func panel(u: int) -> void:
		if battle != null:
			Turn.panel_pc98(w, Turn.input_state_pc98(battle.adv_tactics_st), battle.adv_input_hooks(), u, Turn.PANEL_SLOT_SET)

	func moved(u: int) -> void:                   # (0x598: the view follows; 5AC:8E5(1, 1) and (2, 1))
		if battle == null or w.is_enemy(u):
			return
		var p := w.pos(u)
		battle.adv_show()
		battle.call_deferred("scroll_to_hex", p.x, p.y)
		battle.pc98_wait(3)

	func _click(u: int, hexes: Array, default: Variant) -> Variant:
		if battle == null:
			return default
		if battle.adv_abort:
			return 0x10000
		if battle.adv_pilot.is_valid():
			return battle.adv_pilot.call(u, hexes, default)
		if battle.auto_react and battle.scripted.is_empty():
			return default
		battle.adv_show()
		battle.adv_click_for = [default is Vector2i, u]
		battle.call_deferred("_adv_marks", hexes)
		var r: Array = battle.adv_input(4)
		battle.adv_click_for = []
		battle.call_deferred("_adv_marks", [])
		if battle.adv_abort:
			return 0x10000
		return -2 if int(r[0]) == -2 else Vector2i(r[1], r[2])

	func click(u: int, dests: Array) -> Variant:
		return _click(u, dests + [w.pos(u)], w.pos(u))

	func drop_click(k: int, hexes: Array) -> Variant:
		return _click(k, hexes, -2)

	func ask2(msg: int, args: Array) -> int:
		return battle.adv_cmd_hooks().confirm(msg, args) if battle != null else 0

	func drop_menu(u: int) -> int:
		return super.drop_menu(u) if battle != null else 1

	func pick(units: Array) -> int:
		if battle == null:
			return -2
		var opts := []
		for k in units:
			var c := Pd2World.s8(w.ucrew(k, 0))
			opts.append([Brief3.fmt_1161(battle.msg_raw(0x1F3), [0x7F, ["code", w.sb(k, 0xC)], ["given", c],
					["given", c + 38]].map(battle._adv_row_arg)), k])
		opts.append(["", -2])
		return battle.ask_choice("", opts, -2, "drop_who")

	func box(msg: int) -> int:
		return super.box(msg) if battle != null else 1

	func melee(a: int, b: int) -> int:
		if battle == null:
			return Melee.melee(w, rng, a, b, w.ds8(0x50ADF1), w.adv_easy)
		var ask := func(_a: int, _p: int) -> int:
			return 0 if battle.ask_box(battle.msg(0x1A7), false) else 1
		return battle.adv_melee(a, b, ask)


var adv_click_for := []                  # (the landing's click waited for: [the transport's flight, not a drop, its unit])
var adv_pilot := Callable()               # (the probes: a landing's click (unit, hexes, default) -> a hex or -2)


func _focus(u: int) -> void:
	if w.on_map(w.pos(u).x, w.pos(u).y):
		scroll_to_hex(w.pos(u).x, w.pos(u).y)    # (scroll_to 0x4F4730)


func _airdrop() -> int:
	## 0x44AEA0 (Drop.airdrop): transports on the called point bring their passengers in
	var dh := BattleDropHooks.new()
	dh.battle = self
	dh.w = w
	dh.rng = rng
	var before := []
	for k in w.n_units:
		before.append([w.ub(k, 0) & 1, w.active(k)])
	var res := Drop.airdrop(w, rng, dh)
	for k in w.n_units:
		if w.ub(k, 0) & 1 and not before[k][0]:
			say("[color=orange]%s destroyed[/color]" % unit_name(k))
		elif w.active(k) and not before[k][1]:
			say("%s lands" % unit_name(k))
	_show_safe()
	if w.fault != "":
		say("[color=red]rules fault: %s[/color]" % w.fault)
		w.fault = ""
	return res

func radio_args(args: Array) -> Array:
	## the radio's format arguments as text: a call sign (DS:0x50C7E5), the time of
	## 0x453900 ("HH:MM" of (t + d) x 5 minutes, hours past 23 wrapped) or a number (%d)
	var out := []
	for a in args:
		if not a is Array:                           # a plain number (%d)
			out.append(a)
			continue
		match a[0]:
			"sign":
				out.append(GameData.call_sign(campaign, a[1]))
			"name":
				out.append(GameData.unit_name(campaign, a[1]))   # a group name (DS:0x50C881)
			"crew":
				var cn: Array = GameData.tables(campaign).crew_names
				out.append(cn[a[1]][0] if a[1] >= 0 and a[1] < cn.size() else "")   # a crew's given name (DS:0x50BCB5)
			"exe":
				out.append(GameData.exe_text(campaign, a[1]))          # a string of Pd2.exe's (DASH mission 8's squad names)
			"time":
				var m: int = (a[1] + a[2]) * 5
				var h := m / 60
				m = m % 60
				if h > 23:
					h = h % 24
				out.append(String.chr(48 + h / 10) + String.chr(48 + h % 10) + ":" + String.chr(48 + m / 10) + String.chr(48 + m % 10))
			_:
				out.append(str(a[2]))
	return out


func _script_turn(stage: int) -> void:
	## the turn script (table 0x51EFD8): stage 2 at a new mission, 1 after the player's turn,
	## 0 in the computer's turn (which runs the speech hook). MissionScripts.PORTED lists the
	## missions whose scripts are in.
	if MissionScripts.has_scripts(script_no):
		MissionScripts.run_turn(w, rng, stage, mission_hooks)
		_show_safe()
		if w.fault != "":
			say("[color=red]rules fault: %s[/color]" % w.fault)
			w.fault = ""
	# mission_loop then: ui_refresh_panels (0x4363D0) after stages 1 and 0; for stage 2 its
	# own test (0x436868): with DS:0x50DD44 at 1, 0x43F060 and the flag to 0
	refresh_panels(stage != 2)


func _script_state() -> void:
	## After a command: command_loop (0x4EF600) ends the player's phase when the end code
	## DS:0x50ADF2 is set; mission_loop then runs to its check after the turn script.
	if mission_over or busy:
		return
	if w.ds8(0x50ADF2):
		_end_turn()


func _cmd_withdraw() -> void:
	## The command menu's withdraw (entry 0xB): WMES 0x1DE, yes = 0x82; mission_loop leaves
	## its turn loop, the mission's scenario hook (table 0x51F038) sets the end code.
	if busy or mission_over:
		return
	if auto_react:
		_withdraw()
		return
	_confirm(msg(0x1DE), _withdraw, 0)          # 0x4EF600: a message box of kind 0


func _withdraw() -> void:
	var code := -1
	if auto_react or _headless():
		code = Debrief.scenario_command(w, script_no, rng, mission_hooks)
	else:
		# (its scenario hook's windows, e.g. DASH script 13's talks, wait for the player:
		# the hook runs on a worker thread meanwhile)
		busy = true
		view_w = w.duplicate_world()
		end_thread = Thread.new()
		end_thread.start(func(): return Debrief.scenario_command(w, script_no, rng, mission_hooks))
		while end_thread.is_alive():
			await get_tree().process_frame
		code = end_thread.wait_to_finish()
		end_thread = null
		view_w = null
		busy = false
	if code == -1:
		say(uif("UI_NOT_PORTED_HOOK", ["0x51F038", script_no]))
		return
	_end_mission(code, true)


var end_code_hook: Callable       # (tests: the end code given to the debrief, a harness's forced win)
func _end_mission(code: int, exited := false) -> void:
	## mission_loop's exit (Debrief.mission_exit: the mission's end, 0x4373B0 / 0x4374C0),
	## then game_mode_loop: a result from 0x80 up (but 0x81) goes to the debrief 0x48FA40
	## (DS:0x50663A = 2); its 0x80 starts the next mission while the campaign goes on.
	if mission_over:
		return
	mission_over = true
	if not exited:
		code = Debrief.mission_exit(w, code)
	if end_code_hook.is_valid():
		code = end_code_hook.call(code)
	end_code = code
	say("[b]%s[/b]" % uif("UI_MISSION_END", ["0x%X" % code]))
	w.set_ds16(0x50AD90, rng.state)            # random()'s word goes into the save
	if code < 0x80 or code == 0x81:
		debrief_result = 0x81
		_show_debrief([], [])
		return
	var dh := BattleDebriefHooks.new()
	dh.battle = self
	var crt := Campaign.CrtRand.new(int(Time.get_unix_time_from_system()))
	var traced := {"before": _debrief_state(code, crt)} if debrief_trace_path != "" else {}
	if _pick_interactive():
		# PD2's hand-over to DASH runs the new campaign's pilot choice (0x421B90), whose
		# windows wait for the player: the debrief runs on a worker thread meanwhile
		dh.interactive = true
		view_w = w.duplicate_world()
		end_thread = Thread.new()
		end_thread.start(func(): return Debrief.debrief(w, code, rng, crt, dh))
		while end_thread.is_alive():
			await get_tree().process_frame
		debrief_result = end_thread.wait_to_finish()
		end_thread = null
		view_w = null
		_pick_close()
	else:
		debrief_result = Debrief.debrief(w, code, rng, crt, dh)
	if not traced.is_empty():
		traced["after"] = _debrief_state(debrief_result, crt)
		traced["pick"] = dh.pick_images
		var tf := FileAccess.open(debrief_trace_path, FileAccess.READ_WRITE if FileAccess.file_exists(debrief_trace_path) else FileAccess.WRITE)
		tf.seek_end()
		tf.store_line(JSON.stringify(traced))
		tf.close()
	_show_safe()
	if w.fault != "":
		say("[color=red]rules fault: %s[/color]" % w.fault)
		w.fault = ""
	_show_debrief(dh.lines, Debrief.next_mission(w) if debrief_result == 0x80 else [], dh.screens.slice(dh.shown))


func _debrief_state(code: int, crt) -> Dictionary:
	## (tests: debrief_trace_path) what the debrief reads and writes
	return {"code": code, "camp": w.campaign, "script": w.script_no, "rng": rng.state, "crt": crt.state,
		"stash": w.stash.map(func(x): return x.hex_encode()), "img": Debrief.save_image(w).hex_encode(),
		"clear": FileAccess.get_file_as_bytes(clear_path).hex_encode() if FileAccess.file_exists(clear_path) else ""}


class BattleDebriefHooks extends Debrief.Hooks:
	## The debrief's pictures and lists as lines of the debrief panel (the pictures and
	## the credits are not shown); SAVEDATA.ORG and the record sets from the import; the
	## new campaign's pilot choice (PD2's hand-over to DASH) in its windows when the
	## debrief runs on its worker thread (interactive), else filled at random (the tests);
	## clearinf.bin's flags in user://clearinf.bin.
	var battle
	var lines := []
	var screens := []           # the screens the game shows (DebriefView replays them)
	var shown := 0              # those already shown (before the hand-over's pilot choice)
	var interactive := false    # the hand-over's pilot choice waits for the player
	var pick_images := []       # (tests: the save before and after the pilot choice, traced)

	func music(n: int) -> void:
		screens.append(["music", n])        # (music_start, in its order among the screens)

	func screen(kind: String, data: Variant = null) -> int:
		if kind in ["clear", "fail", "gameover", "single", "results", "ending", "new_items", "recruits", "recovered", "drop_error", "handover"]:
			screens.append([kind, data.duplicate() if data is Array else data])
		match kind:
			"clear", "fail", "gameover", "ending", "single":
				lines.append("[b]%s[/b]" % battle.ui("UI_DEBRIEF_" + kind.to_upper()))
				for id in data:
					var t: String = GameData.debrief_text(battle.campaign, id)
					if t != "":
						lines.append(t)
			"results":
				for r in data:
					var st: String = battle.ui(["UI_DEBRIEF_OK", "UI_DEBRIEF_INJURED", "UI_DEBRIEF_HURT", "UI_DEBRIEF_INJURED"][r[1]])
					if r[4]:
						st = battle.ui("UI_DEBRIEF_LOST")
					lines.append("  %s: %s (%s %d)" % [battle.crew_name(r[0]), st, battle.machine_name(r[2]), r[3]])
			"new_items":
				for i in data[0]:
					lines.append(battle.uif("UI_DEBRIEF_NEW", [battle.machine_name(i)]))
				for i in data[1]:
					lines.append(battle.uif("UI_DEBRIEF_NEW", [battle._name_of("launcher_names", i)]))
				for i in data[2]:
					lines.append(battle.uif("UI_DEBRIEF_NEW", [battle._name_of("ammo_names", i)]))
			"recruits":
				for c in data:
					lines.append(battle.uif("UI_DEBRIEF_RECRUIT", [battle.crew_name(c)]))
			"recovered":
				lines.append(battle.uif("UI_DEBRIEF_RECOVERED", [battle.crew_name(data[0])]))
			"handover":
				lines.append("[b]%s[/b]" % battle.ui("UI_DEBRIEF_HANDOVER"))
		return 0

	func load_save(flag: int) -> PackedByteArray:
		var img: Array = GameData.save_image("pd2" if flag else "dash")
		return img[1] if img.size() == 2 else PackedByteArray()

	func new_campaign(w: Pd2World) -> int:
		## 0x421B90 at the hand-over: the screens so far (to kabe4.pac) shown, then the pilot
		## choice's windows in the new campaign's texts; filled at random when not interactive
		var crt := Campaign.CrtRand.new(int(Time.get_unix_time_from_system()))
		if not interactive:
			return Campaign.new_campaign(w, crt, Campaign.Hooks.new())
		battle.call_deferred("_debrief_screens_now", screens.slice(shown))
		battle.waiting_on = "_debrief_screens_now"
		battle.react_sem.wait()
		battle.waiting_on = ""
		shown = screens.size()
		battle.pick_camp = "pd2" if w.campaign else "dash"
		var ph := BattlePickHooks.new()
		ph.battle = battle
		if battle.debrief_trace_path != "":
			pick_images.append(Debrief.save_image(w).hex_encode())
		var res := Campaign.new_campaign(w, crt, ph)
		if battle.debrief_trace_path != "":
			pick_images.append(Debrief.save_image(w).hex_encode())
		battle.pick_camp = ""
		battle.call_deferred("_pick_close")
		return res

	func campaign_set(w: Pd2World) -> void:
		var t := GameData.tables("pd2" if w.campaign else "dash")
		w.records = Pd2World.new(t.machines, t.launchers, t.ammo, PackedByteArray(), 1).records

	func clear_flag(i: int) -> void:
		var path: String = battle.clear_path
		var buf := PackedByteArray()
		if FileAccess.file_exists(path):
			buf = FileAccess.get_file_as_bytes(path)
		if buf.size() < 0x22:
			buf = "CLEAR_FLAG".to_ascii_buffer()
			buf.resize(0x22)
		if i < buf.size():
			buf[i] = 1
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_buffer(buf)


func crew_name(c: int) -> String:
	var crew_names: Array = names.crew
	var n := w.cb(c, 0) if c >= 0 and c < 64 else -1
	return "".join(crew_names[n]) if n >= 0 and n < crew_names.size() else "#%d" % c


func machine_name(m: int) -> String:
	var mach: Array = names.machine
	return mach[m] if m >= 0 and m < mach.size() else "-"


# --- the mission scripts' windows (BattleMissionHooks) --------------------------------

var talk_used := [false, false, false, false, false]   # DS:0x5240D8: the talk windows in use
var _talk_holds := [null, null, null, null, null]
var _talk_texts := [null, null, null, null, null]       # the text windows (DS:0x5240E0)
var _data_hold: Control = null                          # the escape's data window pair
var _data_pics := 0
var fade_lvl := 100                                     # 0x487AE0: the palette's level
var _fade_rect: ColorRect = null


func script_window(fn: Callable) -> void:
	## a script's window drawn on the main thread: the script's worker thread waits for it
	## (its clicks, its animation); from the main thread (an init during the briefing, a
	## withdraw) it opens and the script goes on
	if auto_react or _headless():
		return
	if OS.get_thread_caller_id() == OS.get_main_thread_id():
		fn.call()
		return
	call_deferred("_script_window_run", fn)
	waiting_on = "_script_window_run: " + fn.get_method()
	react_sem.wait()
	waiting_on = ""


func _script_window_run(fn: Callable) -> void:
	await fn.call()
	react_sem.post()


func script_pause(ms: int) -> void:
	## ui_wait in a script: the worker thread sleeps (the windows stay drawn)
	if auto_react or _headless() or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return
	OS.delay_msec(ms)


func note_line(t: String, red := true) -> void:
	## 0x452200(text, red): with red "%a4F" first, the line in a framed window of its length
	## at ((80 - (len + 2)) / 2 x 8, 0xAA) (flags 1), then a click
	var n := mini(GameWindow.text_cols(t), 76)
	if GameWindow.text_cols(t) > 76:
		t = GameWindow.fit(t, 76)
	var gw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, t.split("\n").size(), 1)
	gw.waits = true
	_hold([gw])
	await gw.print_text(("\u0001" + char(0x4F) if red else "") + t + "\n")
	_close_window(gw)


func line_wait(t: String, red: bool) -> void:
	## ui_message_line (0x452300) from a script: its line, the script waiting for its click
	show_line(t, red)
	if _line_open != null and is_instance_valid(_line_open):
		await lines_done


var _notes: Array = []
var _note_on := false


func note_box(t: String, red := true) -> void:
	## 0x452170 on the pre-battle screens (the sortie's and the armament's notes; 0x452200
	## with red 0 for a few): note_line one after another, each until its click
	if auto_react or _headless():
		return
	_notes.append([t, red])
	if _note_on:
		return
	_note_on = true
	while not _notes.is_empty():
		var it: Array = _notes.pop_front()
		await note_line(it[0], it[1])
	_note_on = false


func talk_slot() -> int:
	## 0x48BF90's free slot (of five), taken
	for i in 5:
		if not talk_used[i]:
			talk_used[i] = true
			return i
	return -1


func talk_open(h: int, face: int, t: String, x: int, place: int) -> void:
	## 0x48BF90: at x (place its y), or with x -1 by place: 0 (0xB8, 0x90), 1 (0x18, 0x2C),
	## 2 (0x158, 0x2C), 3 (0x18, 0xF4), 4 (0x158, 0xF4); a framed window 31 x 6 (16 px
	## lines) with dface.pac's portrait at (8, 8) and the text in an unframed one (20 x 6,
	## flags 1) at (+0x60, +8)
	var y := place
	if x == -1:
		var at: Array = {1: [0x18, 0x2C], 2: [0x158, 0x2C], 3: [0x18, 0xF4], 4: [0x158, 0xF4]}.get(place, [0xB8, 0x90])
		x = at[0]
		y = at[1]
	var outer := GameWindow.text_window(x, y, 0x1F, 6, 0)
	outer.waits = false
	if face >= 0:
		outer.blit("%s/images/dface/%02d.bmp" % [GameData.ROOT, face], 8, 8)
	var inner := GameWindow.text_window(x + 0x60, y + 8, 0x14, 6, 1, false)
	inner.waits = true
	var hold := _hold([outer, inner])
	if react_panel == hold:
		react_panel = null
	_talk_holds[h] = hold
	_talk_texts[h] = inner
	await talk_print(h, t)


func talk_print(h: int, t: String) -> void:
	## 0x48C260 / ui_window_print into talk window h: its '@' and full window wait
	var gw = _talk_texts[h]
	var hold = _talk_holds[h]
	if gw == null or not is_instance_valid(gw):
		return
	if GameWindow.translated(t):
		t = GameWindow.fit(t, 0x14, gw._col)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	await gw.print_text(t)
	if is_instance_valid(hold):
		hold.mouse_filter = Control.MOUSE_FILTER_IGNORE


func talk_close(h: int) -> void:
	## 0x48C2B0: talk window h closed (-2: all); the escape's data window with them
	for i in (range(5) if h == -2 else [h]):
		if i >= 0 and i < 5:
			talk_used[i] = false
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		call_deferred("_talk_free", h)
		return
	_talk_free(h)


func _talk_free(h: int) -> void:
	## (the windows only: by now the script may have given the slot to its next speaker)
	for i in (range(5) if h == -2 else [h]):
		if i < 0 or i >= 5:
			continue
		if _talk_holds[i] != null and is_instance_valid(_talk_holds[i]):
			_talk_holds[i].queue_free()
		_talk_holds[i] = null
		_talk_texts[i] = null
	if h == -2 and _data_hold != null and is_instance_valid(_data_hold):
		_data_hold.queue_free()
		_data_hold = null


func data_open() -> void:
	## script 13's escape: the picture window (framed, 14 x 10, flags 0) at (0xB0, 0x28) and
	## the text window (framed, 18 x 10, flags 1) at (0x130, 0x28)
	var pw := GameWindow.text_window(0xB0, 0x28, 0xE, 10, 0)
	pw.waits = false
	var tw := GameWindow.text_window(0x130, 0x28, 0x12, 10, 1)
	tw.waits = true
	_data_hold = _hold([pw, tw])
	if react_panel == _data_hold:
		react_panel = null
	_data_hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_data_pics = 0


func data_picture() -> void:
	if _data_hold == null or not is_instance_valid(_data_hold):
		return
	var pw: GameWindow = _data_hold.get_child(0)
	var m := Pd2World.s8(w.ub(0x2F, 0xC))
	var pic := w.umachine(0x2F, 0x19) if m >= 0 else 0
	if _data_pics == 0:
		pw.blit("%s/%s/images/datau/%02d.bmp" % [GameData.ROOT, campaign, pic], 8, 6)
	else:
		pw.blit("%s/images/hidan/%02d.bmp" % [GameData.ROOT, pic], 8, 6)
	_data_pics += 1


func data_print(t: String) -> void:
	if _data_hold == null or not is_instance_valid(_data_hold):
		return
	var tw: GameWindow = _data_hold.get_child(1)
	if GameWindow.translated(t):
		t = GameWindow.fit(t, 0x12, tw._col)
	_data_hold.mouse_filter = Control.MOUSE_FILTER_STOP
	await tw.print_text(t)
	_data_hold.mouse_filter = Control.MOUSE_FILTER_IGNORE


func fade_to(level: int) -> void:
	## 0x4875D0: the screen's palette taken to level (0 black, 100 normal, 200 white) 5 at a
	## time, 17 ms a step
	if _fade_rect == null or not is_instance_valid(_fade_rect):
		_fade_rect = ColorRect.new()
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_rect.size = get_viewport().get_visible_rect().size
		_fade_rect.color = Color(0, 0, 0, 0)
		hud_layer.add_child(_fade_rect)
	_fade_block(fade_lvl != level)
	while fade_lvl != level:
		fade_lvl = int(move_toward(fade_lvl, level, 5))
		_fade_rect.color = Color(0, 0, 0, (100 - fade_lvl) / 100.0) if fade_lvl <= 100 else Color(1, 1, 1, (fade_lvl - 100) / 100.0)
		hud_layer.move_child(_fade_rect, -1)
		await get_tree().create_timer(0.017).timeout
	_fade_block(false)


var _fade_blocker: Control = null


func _fade_block(on: bool) -> void:
	## (0x4875D0 runs inside the game's own loop: no click reaches a window or the map while
	## the palette steps; here a cover over every layer takes them for the fade's length)
	if _fade_blocker == null or not is_instance_valid(_fade_blocker):
		var layer := CanvasLayer.new()
		layer.layer = 120
		add_child(layer)
		_fade_blocker = Control.new()
		_fade_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
		_fade_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fade_blocker.size = get_viewport().get_visible_rect().size
		layer.add_child(_fade_blocker)
	_fade_blocker.visible = on


func _fade_now(level: int) -> void:
	## the palette at a level at once (0x487A20)
	if auto_react or _headless():
		return
	if _fade_rect == null or not is_instance_valid(_fade_rect):
		_fade_rect = ColorRect.new()
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_rect.size = get_viewport().get_visible_rect().size
		hud_layer.add_child(_fade_rect)
	fade_lvl = level
	_fade_rect.color = Color(0, 0, 0, (100 - fade_lvl) / 100.0) if fade_lvl <= 100 else Color(1, 1, 1, (fade_lvl - 100) / 100.0)
	hud_layer.move_child(_fade_rect, -1)


func screen_fade(level: int) -> void:
	## 0x4875D0 on a screen of the pre-battle loop (the plan, the sortie, the armament)
	if auto_react or _headless():
		return
	await fade_to(level)


func radar_ping(c: Vector2i) -> void:
	## 0x48BA40 on the flight window; the route's window (0x453CD0's) closes after it
	var r := _radar()
	if r.visible:
		await r.ping(c)
	r.route = []
	r.queue_redraw()


func radar_route(p0: Vector2i, p1: Vector2i) -> void:
	## 0x453CD0 (script 13): 4 px squares every 4 px in colour 15 (mode 0), in the window's DIB
	var r := _radar()
	if r.visible:
		await r.route_line(p0, p1, 4, 4, 15, false)


func radar_box(r: Rect2i) -> void:
	## res 11A1:8 with colour 15 filled
	if _radar().visible:
		_radar().box = r
		_radar()._redraw()


func radar_shot(a: Vector2i, b: Vector2i) -> void:
	## TACTICS1 ovseg 29 0x388E: 0x441D70's line without its flashes
	var r := _radar()
	if not r.visible:
		return
	var p0 := Vector2i(a.x * 0x18 + 0x14, a.y * 0x18 + 0x2C)
	var p1 := Vector2i(b.x * 0x18 + 0x14, b.y * 0x18 + 0x2C)
	await r.route_line(p0, p1, 2, 2, 7, true)
	await r.route_line(p0, p1, 2, 2, 7, true, true)
	r.route = []


func radar_map_line(p0: Vector2i, p1: Vector2i, off: bool) -> void:
	## res 5AC:15CF(x1, y1, x2, y2, 8, 4, 7, 4): 4 px squares every 8 px XORed in colour 7 (again: gone)
	var r := _radar()
	if r.visible:
		await r.route_line(p0, p1, 8, 4, 7, true, off)


var _map_pic: Control = null           # 1-7's small map window (MMAP1.ASK)


func map_picture(n: int) -> void:
	## TACTICS1 ovseg 29 0x32E4: a framed window (0xA0, 0x48) 18 x 9 of 16 px, the picture at (0xAE, 0x50)
	if auto_react or _headless():
		return
	map_picture_close()
	var mw := GameWindow.text_window(0xA0, 0x48, 0x12, 9, 0)
	mw.black = true
	mw.waits = false
	mw.pal16 = GameData.adv_plan_palette(campaign)       # (the area map's colours, set under it)
	mw.blit("%s/%s/images/mmap/%02d.bmp" % [GameData.ROOT, campaign, n], 0xE, 8)
	_map_pic = _hold([mw])
	if react_panel == _map_pic:
		react_panel = null
	_map_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE


func map_picture_wait() -> void:
	## 0x35C3: the box (0xFB, 0xAE)-(0x10D, 0xBA) XORed every 5 ticks (5AC:8E5) until a mouse button
	if _map_pic == null or not is_instance_valid(_map_pic):
		return
	var mw: GameWindow = _map_pic.get_child(0)
	mw.blink_rects = [[0xFB - 0xA0, 0xAE - 0x48, 0x10D - 0xA0, 0xBA - 0x48]]
	while Input.get_mouse_button_mask():
		await get_tree().process_frame
	var next := Time.get_ticks_msec()
	while is_inside_tree() and not Input.get_mouse_button_mask():
		if Time.get_ticks_msec() >= next:
			mw.blink_on = not mw.blink_on
			mw.queue_redraw()
			next += 85
		await get_tree().process_frame
	mw.blink_on = false
	mw.queue_redraw()


func map_picture_close() -> void:
	if _map_pic != null and is_instance_valid(_map_pic):
		_map_pic.queue_free()
	_map_pic = null


func radar_air_anim(a: Vector2i, b: Vector2i) -> void:
	## 0x441D70: a flash at a (0x48BA40); unless b is a, the line from (a x 0x18 + 0x14, a y
	## x 0x18 + 0x2C) to b's: 2 px squares every 2 px XORed in colour 7, drawn twice (on, then
	## off), then a flash at b
	var r := _radar()
	if not r.visible:
		return
	await r.ping(a)
	if a == b:
		return
	var p0 := Vector2i(a.x * 0x18 + 0x14, a.y * 0x18 + 0x2C)
	var p1 := Vector2i(b.x * 0x18 + 0x14, b.y * 0x18 + 0x2C)
	await r.route_line(p0, p1, 2, 2, 7, true)
	await r.route_line(p0, p1, 2, 2, 7, true, true)
	r.route = []
	await r.ping(b)


func _show_debrief(lines: Array, nxt: Array, screens := []) -> void:
	## The debrief's screens as the game shows them (ui/debrief_view.gd: the pictures, the
	## texts, the results, the lists), then game_mode_loop goes on (RULES.md 5.18): the next
	## mission's start (0x416CF0 with the debrief's save) while the campaign goes on (mode 1,
	## DS:0x50AD92 up to 20), else the title. The tests' runs (auto_react, headless) stop at
	## debrief_done and drive the next round themselves.
	if not screens.is_empty() and not auto_react and not _headless():
		var dv := DebriefView.new()
		dv.battle = self
		dv.screens = screens
		var under := _screen_under()      # (the screen past the 640 x 400 window: black)
		_win_root().add_child(dv)
		await dv.play()
		dv.queue_free()
		under.queue_free()
	else:
		for s in screens:                # (no screens shown: the tunes still start in turn)
			if s[0] == "music":
				GameAudio.music_start(int(s[1]))
	debrief_lines = lines
	debrief_next = nxt
	debrief_done = true
	if auto_react or _headless():
		return
	if not nxt.is_empty():
		_next_mission(nxt)
	else:
		_to_title()


func _screen_under() -> ColorRect:
	## a black cover behind a 640 x 400 screen of the main window (the sortie's, the
	## debrief's): the battle's map is not seen past it
	var under := ColorRect.new()
	under.color = Color.BLACK
	under.size = Vector2(MAIN_W, 480)
	under.mouse_filter = Control.MOUSE_FILTER_STOP
	_win_root().add_child(under)
	return under


func _to_title() -> void:
	## game_mode_loop's title (StartWindow) again
	get_tree().change_scene_to_file("res://ui/boot.tscn")


func _debrief_screens_now(screens: Array) -> void:
	## (the debrief's worker thread) its screens up to the hand-over's pilot choice
	if not screens.is_empty():
		var dv := DebriefView.new()
		dv.battle = self
		dv.screens = screens
		var under := _screen_under()      # (the screen past the 640 x 400 window: black)
		_win_root().add_child(dv)
		await dv.play()
		dv.queue_free()
		under.queue_free()
	react_sem.post()


func _next_mission(nxt: Array) -> void:
	## game_mode_loop's next round: the next battle scene with the debrief's save (its
	## campaign flag and chunk DS:0x50663D), the mission number and PD2's kept crews
	carry = {"image": Debrief.save_image(w), "script": w.script_no, "stash": w.stash}
	var scene: PackedScene = load("res://ui/battle.tscn")
	var b := scene.instantiate()
	b.campaign = "pd2" if nxt[0] else "dash"
	b.mission_index = int(nxt[1]) - 1
	b.auto_react = auto_react
	b.auto_form = auto_form
	b.sortie_window = sortie_window
	b.plan_window = plan_window
	get_tree().root.add_child(b)
	get_tree().current_scene = b
	queue_free()


func mission_label(addr: int) -> String:
	## entry 11's label; mission 8's menu hook writes the AP digit into its string (0x51AED2)
	var t := GameData.exe_text(campaign, addr)
	if addr == 0x51AEC8:
		t = t.replace("0", char(w.mem8(0x51AED2)))
	return t


func _cmd_mission() -> void:
	## the mission's own command (unit menu entry 11, table 0x51EF78; its label from the
	## menu hook, table 0x51EF18)
	if selected == -1 or busy or mission_over or MissionScripts.run_menu(w, selected)[0] != 1:
		return
	var u := selected
	busy = true
	if auto_react:
		_mission_cmd_refresh(MissionScripts.run_command(w, rng, u, mission_hooks))
		_mission_cmd_done()
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		_mission_cmd_refresh(MissionScripts.run_command(w, rng, u, mission_hooks))
		call_deferred("_mission_cmd_finished"))


func _mission_cmd_refresh(r: Variant) -> void:
	## unit_command_menu's entry 0xB: ui_refresh_panels after the hook, unless it returned 1
	## or an abort code
	if not (r is int and (r == 1 or r in [0x10000, 0x20000, 0x40000])):
		refresh_panels()


func _cmd_explosives() -> void:
	## the machine status window's "set explosives" (pocket menu entry 7, 0x427FF0): the
	## first pocket with a warhead-13 round left and not broken; its AP is the round's
	## (ammo +7, low 5 bits), halved for an engineer (crew skills bit 1). Then 0x428D80
	## (MissionScripts.lay_explosive, with the mission's bomb rule); laid, the AP is paid.
	if selected == -1 or busy or mission_over:
		return
	var u := selected
	var p := -1
	for k in 4:
		var a := w.pocket_ammo(u, k)
		if a != -1 and a < 96 and w.ammo(a, 8) & 15 == 13 and w.pocket_count(u, k) and w.pocket_state(u, k) != 2:
			p = k
			break
	if p == -1:
		say(ui("UI_NO_EXPLOSIVES"))
		return
	if Ai.manipulator_state(w, u) == 2:
		say_msg(0x1B9)
		return
	var ap := (w.ammo(w.pocket_ammo(u, p), 7) & 0x1F) / (2 if (w.ucrew(u, 8) >> 1) & 1 == 1 else 1)
	busy = true
	var run := func():
		if MissionScripts.lay_explosive(w, u, p, ap, mission_hooks) == 1:
			Ai.spend_ap(w, u, ap)
	if auto_react:
		run.call()
		_mission_cmd_done()
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		run.call()
		call_deferred("_mission_cmd_finished"))



# --- the pocket actions (Pockets: the slot menu 0x427530, the pocket menu 0x427FF0, the
# pocket picker 0x4E95C0, the swaps 0x427930 / 0x427980, handing over 0x4287A0)

class BattleHandHooks extends Pockets.HandHooks:
	## 0x4287A0's clicks (the marked neighbours are highlighted; the panel's button cancels)
	## and its 0x1E8 box, on the command's thread
	var battle
	var marks: Array = []

	func click() -> Variant:
		var r: Variant = battle.ask_hex(battle.ui("UI_PICK_RECIPIENT"), marks, -2)
		return r if r is Vector2i else null

	func ask(ap: int) -> int:
		return 1 if battle.ask_box(battle.msg(0x1E8, [ap]), false, 1) else 0     # 0x428B44: kind 1

	func line(msg: int) -> int:
		battle.say_msg(msg)
		return 0


class BattleDiscardHooks extends Pockets.DiscardHooks:
	## 0x428400 / 0x4284F0's question (0x1B6 / 0x1B7) with the item's name
	var battle

	func box(msg: int, kind: String, idx: int) -> int:
		var t: Dictionary = GameData.tables(battle.campaign).get("launcher_names" if kind == "launcher" else "ammo_names", {})
		return 1 if battle.ask_box(battle.msg(msg, [str(t.get(str(idx), ""))]), false) else 0


class BattleReconHooks extends Pockets.ReconHooks:
	## 0x4285E0's 0x1C8 prompt (its two choices, Cancel for the right click) and the
	## 0x47E790 window for each enemy found; the map stays in view, so "check the area"
	## asks again at once
	var battle

	func prompt() -> int:
		var parts := GameData.prompt_parts(battle.msg(0x1C8))
		var labels: Array = parts[1] if parts[1].size() >= 2 else [battle.ui("UI_YES"), battle.ui("UI_NO")]
		return battle.ask_choice(parts[0], [[labels[0], 0], [labels[1], 1], [battle.ui("UI_CANCEL"), -2]], 0)

	func discovered(o: int) -> int:
		battle.say_msg(0x1C7)
		return 0


func drop_flow(u: int, item: int, act: int, ap: int) -> int:
	## discard (0x428400, 0x1B6) / unequip (0x4284F0, 0x1B7); done, the AP is paid
	var hk := BattleDiscardHooks.new()
	hk.battle = self
	if Pockets.drop_item(w, u, item, 0x1B6 if act == Pockets.DISCARD else 0x1B7, hk) == 1:
		Ai.spend_ap(w, u, ap)
		return 1
	return 0


func pocket_action_text(a: int, ap: int) -> String:
	## the menus' entries (exe 0x514008 ...: "%2dAP")
	return GameData.exe_text(campaign, Pockets.ACTION_TEXT[a], [ap])


func both_arms_broken(u: int) -> bool:
	## cmd_fire 0x425AF0, step_mine_found 0x4756A0, the machine status window 0x4279F0
	return (w.ub(u, 1) & 0xC0) == 0x80 and (w.ub(u, 2) & 3) == 2


func magazine_table(u: int, s: int) -> int:
	## ui_pocket_picker (0x4E95C0): the pocket picked for slot s, or -2 (none: 0x1D9)
	var rows := Pockets.magazine_rows(w, u, s)
	if w.fault != "":
		return -2
	if rows.is_empty():
		say_msg(0x1D9)
		return -2
	var an: Dictionary = GameData.tables(campaign).get("ammo_names", {})
	var cells := []
	for r in rows:
		var args := [0xF0, str(an.get(str(r[1]), "")), r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9],
				GameData.exe_text(campaign, r[10])]
		cells.append({"cells": text_cells(msg_raw(0x1D8), args), "refused": false})
	var i := ask_table(ui("UI_PICK_POCKET"), text_cells(msg_codes(0x1D7), []), cells, -2, 0x2D)
	return -2 if i < 0 or i >= rows.size() else int(rows[i][0])


func _menu_pick(title: String, menu: Array) -> int:
	var opts := []
	for i in menu.size():
		opts.append([pocket_action_text(menu[i][0], menu[i][1]), i])
	opts.append([ui("UI_CANCEL"), -2])
	return ask_choice(title, opts, -2, "menu")


func hand_over_flow(u: int, item: int, ap: int) -> int:
	## 0x4287A0, then the AP of both (the machine status window's entry 2)
	var hk := BattleHandHooks.new()
	hk.battle = self
	var keep := w.F.duplicate()
	hk.marks = Pockets.hand_over_marks(w, u, item, ap)
	w.F = keep                                    # hand_over sets the marks itself
	var o := Pockets.hand_over(w, u, item, ap, hk)
	if o in Pockets.ABORT or o == -1:
		return 0
	Ai.spend_ap(w, u, ap)
	Ai.spend_ap(w, o, ap)
	say(uif("UI_HANDED_OVER", [unit_name(u), unit_name(o)]))
	return 1


func slot_menu_flow(u: int, s: int, picker: bool) -> int:
	## the slot menu (0x427530) as cmd_fire / the mine dialog (picker: the magazine column)
	## and the machine status window run it: both arms broken 0x1B9; an entry; its AP
	## (ui_not_enough_ap 0x1AE); the swaps through the pocket picker, handing over
	if both_arms_broken(u):
		say_msg(0x1B9)
		return 0
	var menu := Pockets.slot_menu(w, u, s, picker)
	if w.fault != "" or menu.is_empty():
		return 0
	var i := _menu_pick(uif("UI_SLOT", [s + 1]), menu)
	if i < 0:
		return 0
	var act: int = menu[i][0]
	var ap: int = menu[i][1]
	if w.sb(u, 0xE) < ap:
		say_msg(0x1AE, [ap])
		return 0
	if act == Pockets.SWAP or act == Pockets.RELOAD:
		var p := magazine_table(u, s)
		if Pockets.pick_magazine(w, u, s, p, act == Pockets.RELOAD) == 1:
			Ai.spend_ap(w, u, ap)
			say(uif("UI_MAGAZINE_SWAPPED", [s + 1, p + 1]))
			return 1
		return 0
	if act == Pockets.HAND_OVER:
		return hand_over_flow(u, s, ap)
	return drop_flow(u, s, act, ap)


func pocket_menu_flow(u: int, p: int) -> int:
	## the machine status window's pocket (0x4279F0): manipulators broken 0x1B9; the pocket
	## menu (0x427FF0); its AP (0x1AE); handing over (0x4287A0), setting explosives
	## (0x428D80), recon (0x4285E0), discard (0x428400); "use" goes to the item command's
	## target click
	if Ai.manipulator_state(w, u) == 2:
		say_msg(0x1B9)
		return 0
	var menu := Pockets.pocket_menu(w, u, p)
	if w.fault != "":
		return 0
	var i := _menu_pick(uif("UI_POCKET", [p + 1]), menu)
	if i < 0:
		return 0
	var act: int = menu[i][0]
	var ap: int = menu[i][1]
	if w.sb(u, 0xE) < ap:
		say_msg(0x1AE, [ap])
		return 0
	match act:
		Pockets.HAND_OVER:
			return hand_over_flow(u, 10 + p, ap)
		Pockets.SET:
			if MissionScripts.lay_explosive(w, u, p, ap, mission_hooks) == 1:
				Ai.spend_ap(w, u, ap)
				return 1
			return 0
		Pockets.THROW:
			_status_stop = true                  # (the item command's target click follows)
			call_deferred("_item_pocket_mode", p)
			return 0
		Pockets.SEARCH:
			var hk := BattleReconHooks.new()
			hk.battle = self
			var res := Pockets.recon_round(w, u, p, hk)
			if res != 0 and not res in Pockets.ABORT:
				Pockets.recon_spend(w, u, p, ap)
				return 1
			return 0
	return drop_flow(u, 10 + p, act, ap)


func _item_pocket_mode(p: int) -> void:
	item_pocket = p
	mode = "item"
	var an: Dictionary = GameData.tables(campaign).get("ammo_names", {})
	say(uif("UI_ITEM_PICK", [p + 1, str(an.get(str(w.pocket_ammo(selected, p)), "")), Item.use_ap(w, selected, p)]))
	_update_move_map()


func _pocket_run(job: Callable) -> void:
	## a pocket action on the command thread (its windows wait for the player); auto_react:
	## on the main thread with the scripted answers
	busy = true
	if auto_react:
		job.call()
		_mission_cmd_done()
		return
	view_w = w.duplicate_world()
	move_thread = Thread.new()
	move_thread.start(func():
		job.call()
		call_deferred("_mission_cmd_finished"))


func _cmd_slot_menu() -> void:
	## the current slot: in a fire mode as cmd_fire's magazine column (offered when the
	## weapon picker enables it, Action.weapon_choices), else the machine status window's
	if selected == -1 or busy or mission_over:
		return
	var u := selected
	var s := slot
	if mode in FIRE_MODES:
		if not (s + 4) in Action.weapon_choices(w, u, FIRE_MODES[mode], 0):
			say(ui("UI_NO_MAGAZINE_SWAP"))
			return
		_pocket_run(func(): slot_menu_flow(u, s, true))
		return
	_pocket_run(func(): machine_status_flow(u))


func _cmd_pocket_menu() -> void:
	## the machine status window (the command menu's 機体状況, entry 7: ui_machine_status
	## 0x4279F0 with its pilot, machine and damage windows)
	if selected == -1 or busy or mission_over:
		return
	var u := selected
	_pocket_run(func(): machine_status_flow(u))


var _status_stop := false


func machine_status_flow(u: int) -> void:
	## ui_machine_status (0x4279F0): the window (0x4E8930) until a right click; a slot's
	## row runs the slot menu, a pocket's the pocket menu (their refusals, AP and actions:
	## slot_menu_flow / pocket_menu_flow); none listed: 0x1D6
	_status_stop = false
	while not _status_stop:
		var rs := MachineStatus.rows(self, u)
		if rs.is_empty():
			say_msg(0x1D6)
			return
		var v: int = ask_status(u, rs)
		if v == -2:
			return
		if v < 4:
			slot_menu_flow(u, v, false)
		else:
			pocket_menu_flow(u, v - 10)


func ask_status(u: int, rs: Array) -> int:
	## the status window on the main thread, waited for (auto_react / scripted: as ask_choice)
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return -2
	call_deferred("_open_status", u, rs)
	waiting_on = "_open_status"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func msg_codes(id: int) -> String:
	## a message's format with its %aHH codes as the printer's (byte 1 + HH): format_text
	## turns them into the same
	var t := msg_raw(id)
	var re := RegEx.create_from_string("%a([0-9A-Fa-f]{2})")
	var out := ""
	var last := 0
	for m in re.search_all(t):
		out += t.substr(last, m.get_start() - last) + "\u0001" + char(m.get_string(1).hex_to_int())
		last = m.get_end()
	return out + t.substr(last)


func open_status(u: int, rs: Array) -> GameWindow:
	## 0x4E8930 / 0x467880 in the main window: the pilot's window (15 x 11) at (x, y - 0xC0),
	## the damage diagram (14 x 10, black inside: hidan.pac by machine +0x19 at (8, 4), the
	## broken parts XORed) at (x + 0x88, y - 0xB0), the machine's window (16 x 7) at
	## (x + 0x108, y - 0x80), x = (640 - 0x260) / 2, y = max(400 / 2 - 0x20, 0xC0); the header
	## 0x1D2 (74 columns, one line) and the rows' select window under it, centred on the
	## screen's width (fonts 16 px)
	var py := maxi((MAIN_H >> 1) - 0x20, 0xC0)
	var three := _info_windows(u)
	var w1: GameWindow = three[0]
	var w0: GameWindow = three[1]
	var w2: GameWindow = three[2]
	var lw := (0x4A + (3 if rs.size() > GameWindow.SCROLL_SHOWN else 0)) * 8 + 16
	var x := maxi(0, (MAIN_W - lw) >> 1)
	var y := py
	var hd := GameWindow.text_window(x, y, 0x4A, 1, 0)
	hd.waits = false
	var labels := rs.map(func(r): return r[0])
	var lst := GameWindow.select_window(x, y + 0x20, 0x4A, 0, 0, labels, 0x4A, [], true)
	_hold([w1, w0, w2, hd, lst])
	w1.print_text(MachineStatus.pilot_text(self, u))
	w2.print_text(MachineStatus.machine_text(self, u))
	hd.print_text(GameWindow.coded(text_cells(msg_codes(0x1D2), [])))
	return lst


func _info_windows(u: int) -> Array:
	## 0x467880's three windows (the pilot's, the damage diagram, the machine's): see
	## open_status; printed once held
	var ux := maxi(0, (MAIN_W - 0x260) >> 1)
	var py := maxi((MAIN_H >> 1) - 0x20, 0xC0)
	var w1 := GameWindow.text_window(ux, py - 0xC0, 15, 11, 0)
	w1.waits = false
	var w0 := GameWindow.text_window(ux + 0x88, py - 0xB0, 14, 10, 0)
	w0.black = true
	w0.clear()
	var m := Pd2World.s8(w.ub(u, 0xC))
	var pic := w.umachine(u, 0x19) if m >= 0 else 0
	if pic > 7:
		pic = 0
	w0.blit("%s/images/hidan/%02d.bmp" % [GameData.ROOT, pic], 8, 4)
	MachineStatus.damage(w0, w, u)
	var w2 := GameWindow.text_window(ux + 0x108, py - 0x80, 16, 7, 0)
	w2.waits = false
	return [w1, w0, w2]


func info_windows(u: int) -> void:
	## command_loop's regions 0x16 (another side's unit) and 0x17 (an own unit): 0x467880's
	## three windows, a click (0x453B80), then closed
	var three := _info_windows(u)
	var w1: GameWindow = three[0]
	var w2: GameWindow = three[2]
	var hold := _hold(three)
	react_panel = null
	w1.print_text(MachineStatus.pilot_text(self, u))
	w2.print_text(MachineStatus.machine_text(self, u))
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and is_instance_valid(hold):
			hold.queue_free())


var _enemy_thread: Thread = null


func _enemy_status(u: int) -> void:
	## ui_map_click mode 0 with option 0x40 (0x47AC70 → 0x4E8930(unit, 1)): the window once,
	## its answer dropped; no rows: 0x467880's windows, 0x1D6 and a click (0x453B80)
	if auto_react:
		return
	busy = true
	_enemy_thread = Thread.new()
	_enemy_thread.start(func():
		var rs := MachineStatus.rows(self, u)
		if rs.is_empty():
			call_deferred("info_windows", u)
			say_msg(0x1D6)
		else:
			ask_status(u, rs)
		call_deferred("_enemy_status_done"))


func _enemy_status_done() -> void:
	_enemy_thread.wait_to_finish()
	_enemy_thread = null
	busy = false


func _open_status(u: int, rs: Array) -> void:
	var lst := open_status(u, rs)
	lst.role = "status"
	lst.chosen.connect(func(v: int): _answer_reaction(-2 if v < 0 or v >= rs.size() else int(rs[v][1])))


func _pocket_pick(u: int) -> void:
	var opts := []
	var an: Dictionary = GameData.tables(campaign).get("ammo_names", {})
	for p in 12:
		var a := w.pocket_ammo(u, p)
		if a != -1:
			opts.append([uif("UI_POCKET_ROUND", [p + 1, str(an.get(str(a), "#%d" % a)), w.pocket_count(u, p)]), p])
	if opts.is_empty():
		say(ui("UI_NO_ITEM"))
		return
	opts.append([ui("UI_CANCEL"), -2])
	var p: int = ask_choice(ui("UI_POCKET_MENU"), opts, -2)
	if p >= 0:
		pocket_menu_flow(u, p)


func _mission_cmd_finished() -> void:
	move_thread.wait_to_finish()
	move_thread = null
	view_w = null
	_mission_cmd_done()


func _mission_cmd_done() -> void:
	busy = false
	_after_command()


# --- the new campaign's pilot choice (0x422050) --------------------------------------

class BattlePickHooks extends Campaign.Hooks:
	## Campaign.campaign_pick's windows on the build's worker thread
	var battle

	func pick_list(entries: Array, picked: Array) -> int:
		var rows := []
		for i in entries.size():
			rows.append(battle.pick_row(world, entries[i], picked[i]))
		battle.call_deferred("_open_pick", rows, picked.duplicate())
		battle.waiting_on = "_open_pick"
		battle.react_sem.wait()
		battle.waiting_on = ""
		return battle.react_answer

	func pick_ask(text: int, arg: Variant) -> int:
		## 0x451E30: a message box of kind 1 in the start window; yes = 1
		var t: String = GameData.exe_text(battle._pick_camp(), text, [arg] if arg != null else [])
		battle.call_deferred("_open_pick_box", t)
		battle.waiting_on = "_open_pick_box"
		battle.react_sem.wait()
		battle.waiting_on = ""
		return battle.react_answer

	func pick_note(text: int) -> int:
		## 0x452170: a red line at y 0xAA, until a click
		battle.call_deferred("_open_pick_note", GameData.exe_text(battle._pick_camp(), text))
		battle.waiting_on = "_open_pick_note"
		battle.react_sem.wait()
		battle.waiting_on = ""
		return 0


var _pick_layer: CanvasLayer = null
var _pick_count := 0


var pick_window := true          # false: the pilot choice fills at random at once (tools)
var pick_camp := ""              # the pilot choice's campaign when not the battle's (the hand-over)


func _pick_camp() -> String:
	return pick_camp if pick_camp != "" else campaign


func _pick_interactive() -> bool:
	return pick_window and not auto_react and sortie_window and not _headless() and scripted.is_empty()


func pick_row(wd: Pd2World, c: int, picked: bool) -> String:
	## 0x422950's row for crew c: "%aFF%-14s %2d " (given and family name, crew +9), crew
	## +0xA..+0xD as "%2X " (or "%2d " when negative), the skill bits 1 2 4 8 as 有 / 無
	## ("%s %s %s %s%aFF"); a picked row's colour byte 'F' becomes 'C' (0x43, green)
	var camp := _pick_camp()
	var nm: Array = GameData.tables(camp).crew_names
	var id := Pd2World.s8(wd.crew[c * 16])
	var n: Array = nm[id] if id >= 0 and id < nm.size() else ["", ""]
	var name := _name_in(n, 14)
	var pad := 14 - GameWindow.text_cols(name)
	var t := "\u0001" + char(0xCF if picked else 0xFF) + name + " ".repeat(maxi(pad, 0)) + " %2d " % Pd2World.s8(wd.crew[c * 16 + 9])
	for f in [0xA, 0xB, 0xC, 0xD]:
		var v := Pd2World.s8(wd.crew[c * 16 + f])
		t += ("%2X " % v) if v >= 0 else ("%2d " % v)
	var sk := wd.crew[c * 16 + 8]
	var yn := func(b: int) -> String: return GameData.yes_no_cell(camp, sk & b != 0)
	t += "%s %s %s %s" % [yn.call(1), yn.call(2), yn.call(4), yn.call(8)] + "\u0001" + char(0xFF)
	return t


func _pick_root() -> Control:
	## the start window (DS:0x554FA4, 640 x 400, empty) while the choice is up
	if _pick_layer == null:
		_pick_layer = CanvasLayer.new()
		_pick_layer.layer = 5
		add_child(_pick_layer)
		var bg := ColorRect.new()
		bg.color = Color.BLACK
		bg.size = get_viewport().get_visible_rect().size
		_pick_layer.add_child(bg)
		var r := Control.new()
		r.size = Vector2(MAIN_W, MAIN_H)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vs := get_viewport().get_visible_rect().size
		var sc := minf(vs.x / MAIN_W, vs.y / MAIN_H)
		r.scale = Vector2(sc, sc)
		_pick_layer.add_child(r)
		r.name = "root"
	return _pick_layer.get_node("root")


func _pick_hold(wins: Array) -> Control:
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	for gw in wins:
		hold.add_child(gw)
	var top = wins[-1]
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			top.outside(ev.button_index))
	_pick_root().add_child(hold)
	react_panel = hold
	return hold


func _open_pick(rows: Array, picked: Array) -> void:
	## 0x422050: the count line in a framed window at (0x38, 0x30) (42 x 1, flags 1:
	## "現在%2d名選択 あと%2d名です", DASH DS:0x513A80 / PD2 0x513A64), the list (0x452A10)
	## at (0x38, 0x50): its header DS:0x513A9C (42 x 2) whose nine columns (x 0x80 + 0x18 k
	## .. +0x10, y 8 .. 0x27) are the sort buttons (0-8), the rows (9 + row), a right click
	## the done / fill question (-2)
	var camp := _pick_camp()
	var pd2 := camp != "dash"
	var need: int = Campaign.PICK_COUNT[1 if pd2 else 0]
	var n := 0
	for p in picked:
		if p:
			n += 1
	var cw := GameWindow.text_window(0x38, 0x30, 0x2A, 1, 1)
	cw.waits = false
	var regs := []
	for k in 9:
		regs.append([0x80 + 0x18 * k, 8, 0x90 + 0x18 * k, 0x27, 2])
	var lst := GameWindow.select_window(0x38, 0x50, 0x2A, 2, 1, rows, 0x2A, regs, true)
	lst.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
	lst.role = "pick"
	lst.waits = false
	_pick_hold([cw, lst])
	cw.print_text(GameData.exe_text(camp, 0x513A64 if pd2 else 0x513A80, [n, need - n]))
	lst.print_text(GameData.exe_text(camp, 0x513A9C))
	lst.chosen.connect(func(v: int):
		react_panel.queue_free()
		react_panel = null
		react_answer = v
		react_sem.post())


func _open_pick_box(t: String) -> void:
	## 0x451E30: ui_message_box's layout (kind 1: 実行 / 中止) in the start window
	var l: Array = BOX_LABELS[1]
	var camp := _pick_camp()
	var labels := [GameData.exe_text(camp, l[0]), GameData.exe_text(camp, l[1])]
	var wins := box_windows(t, labels, 0xAA)
	_pick_hold(wins)
	wins[0].print_text(wins[0].get_meta("text"))
	wins[1].chosen.connect(func(v: int):
		react_panel.queue_free()
		react_panel = null
		react_answer = 1 if v == 0 else 0
		react_sem.post())


func _open_pick_note(t: String) -> void:
	## 0x452200 at y 0xAA: "%a4F" then the line, a click
	var n := mini(GameWindow.text_cols(t), 76)
	var gw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, 1, 1)
	gw.waits = not _headless()
	var hold := _pick_hold([gw])
	await gw.print_text("\u0001" + char(0x4F) + t + "\n")
	hold.queue_free()
	react_panel = null
	react_sem.post()


func _pick_close() -> void:
	if _pick_layer:
		_pick_layer.queue_free()
		_pick_layer = null


# --- the reaction menu ------------------------------------------------------------

func ask_reaction(menu: Array, t: int, mode: int) -> Variant:
	## Called on the computer's thread by Action.player_reactions: shows the menu on the
	## main thread and waits for the answer (0 ignore the enemy, 1 done, [unit, [slot]]).
	call_deferred("_open_reaction_menu", menu, t, mode)
	waiting_on = "_open_reaction_menu"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _open_reaction_menu(menu: Array, t: int, mode: int) -> void:
	react_target = t
	react_menu = menu
	scroll_to_hex(w.pos(t).x, w.pos(t).y)    # (scroll_to 0x4F4730)
	_show_reaction_units(menu, t, mode)
	overlay.queue_redraw()


func _reaction_panel(title: String) -> VBoxContainer:
	if react_panel:
		react_panel.queue_free()
	react_panel = PanelContainer.new()
	var theme := Theme.new()
	theme.default_font_size = 8
	react_panel.theme = theme
	react_panel.position = Vector2(get_viewport().get_visible_rect().size.x - 236, 40)
	var box := VBoxContainer.new()
	react_panel.add_child(box)
	var lbl := Label.new()
	lbl.text = title
	box.add_child(lbl)
	hud_layer.add_child(react_panel)
	return box


func _show_reaction_units(menu: Array, t: int, mode: int) -> void:
	## reaction_menu_list (0x472ED0) and ui_reaction_menu (0x4730E0): a select window of 32
	## columns at the cursor (x & ~7 - 0x50, y - 0x30; 640 - 0x128 when x & ~7 + 0xD7 passes
	## 640, 400 - min(n, 12) x 16 - 16 when the list would pass 400; not below 0): "ignore
	## this unit" (DS:0x517838), "wait and see" (0x517850), then the units that have not
	## reacted (+0 bit 0x40), each "%b%12s　%8s %8s" (DS:0x517860: 0x7F, the machine's code
	## DS:0x50C2E5, the pilot's names); a unit goes on to the weapon picker (mode 5 / 10, the
	## distance to the target), a right click looks at the map until a click (ui_map_click
	## mode 6)
	var listed := []
	var labels := [GameData.exe_text(campaign, 0x517838), GameData.exe_text(campaign, 0x517850)]
	var codes: Array = GameData.tables(campaign).get("machine_codes", [])
	for b in menu:
		if w.ub(b, 0) & 0x40:
			continue
		listed.append(b)
		var nm := intercept_names(b)
		var m := Pd2World.s8(w.ub(b, 0xC))
		labels.append(GameWindow.coded(text_cells(GameData.exe_raw(campaign, 0x517860),
				[0x7F, str(codes[m]) if m >= 0 and m < codes.size() else "", _name_part(nm[0], 8, true), _name_part(nm[1], 8, false)])))
	var n := mini(labels.size(), 12)
	var mp := _mouse_main()
	var x := (int(mp.x) & 0xFFF8) - 0x50
	var y := int(mp.y) - 0x30
	if (int(mp.x) & 0xFFF8) + 0xD7 > MAIN_W:
		x = MAIN_W - 0x128
	if int(mp.y) - 0x21 + n * 16 > MAIN_H:
		y = MAIN_H - n * 16 - 16
	var gw := GameWindow.select_window(maxi(x, 0), maxi(y, 0), 0x20, 0, 0, labels, 0x20, [], true)
	gw.role = "reaction"
	_hold([gw])
	gw.chosen.connect(func(v: int):
		_close_window(gw)
		if v == -2:
			react_look = [menu, t, mode]
		elif v == 0 or v == 1:
			_answer_reaction(v)
		else:
			_show_reaction_weapons(menu, t, mode, listed[v - 2]))


var react_look: Array = []      # the reaction menu put away to look at the map (a click brings it back)


func _show_reaction_weapons(menu: Array, t: int, mode: int, b: int) -> void:
	## 0x472920: the weapon picker (0x4E7EE0) for b until a slot fires (reaction_shot) or a
	## right click goes back to the menu; a magazine answer shows the picker again
	var bp := w.pos(b)
	var tp := w.pos(t)
	_open_weapon(b, mode, Pd2World.hexdist(bp.x, bp.y, tp.x, tp.y), func(v: int):
		if v == -2:
			_show_reaction_units(menu, t, mode)
		elif v >= 4:
			_show_reaction_weapons(menu, t, mode, b)
		else:
			_answer_reaction([b, [v]]))



# --- the weapon picker (ui_reaction_weapon_picker 0x4E7EE0) --------------------------

func weapon_picker_rows(u: int, mode: int, dist: int) -> Array:
	## 0x4E7EE0's four rows (WMES 0x1D1 then the round 0x1CE / 0x1CF / 0x1D0, a slot without
	## a launcher 0x1D0): each column red (0x4F) where the mode refuses it, the row's name
	## 0x40 when any is; [text, refused] per slot (display: the answers are
	## Action.weapon_choices', emulated)
	var ln: Dictionary = GameData.tables(campaign).get("launcher_names", {})
	var an: Dictionary = GameData.tables(campaign).get("ammo_names", {})
	var out := []
	for k in 4:
		var lid := w.launcher_id(u, k)
		if lid == -1:
			out.append([GameWindow.coded(text_cells(msg_raw(0x1D0), [0x40])), true])
			continue
		var bad := false
		var rng_ := w.weapon_range(u, k) & 0xFF
		var rc := 0xFF
		if rng_ == 0:
			rc = 0x4F
			bad = true
		if (mode == 5 or mode == 10) and rng_ < dist:
			rc = 0x4F
			bad = true
		if k > 1 and both_arms_broken(u):
			rc = 0x4F
			bad = true
		var acs := ""
		var ac := 0xFF
		var tc := 0xFF
		var atk := 0
		var radius := w.launcher(lid, 9) & 7
		var dc := 0xFF
		if mode == 6 or mode == 7 or mode == 10:
			var acc := w.launcher(lid, 5)
			if acc == 0xFF:
				acs = GameData.exe_text(campaign, 0x50CBE1)
			elif acc != 0:
				acs = "%d%d" % [(acc / 10) % 10, acc % 10]
			else:
				acs = " 0"
				ac = 0x4F
				bad = true
			atk = Move.final_attack(w, u, k, true) & 0xFF
			if atk == 0:
				tc = 0x4F
				bad = true
		else:
			var acc := w.launcher(lid, 2)
			var wh := w.warhead(u, k)
			if acc == 0xFF:
				acs = GameData.exe_text(campaign, 0x50CBE1)
			elif acc != 0 or wh == 8:
				acs = "%d%d" % [(acc / 10) % 10, acc % 10]
			else:
				acs = " 0"
				ac = 0x4F
				bad = true
			atk = Move.final_attack(w, u, k, false) & 0xFF
			if atk == 0 and wh != 8:
				tc = 0x4F
				bad = true
			if (mode == 1 and radius != 0) or (mode == 5 and radius != 1):
				dc = 0x4F
				bad = true
		var ap := Move.launcher_ap(w, lid) * (2 if mode == 1 else 1)
		var pc := 0xFF
		if w.sb(u, 0xE) < ap and mode != 5 and mode != 10 and mode != 7:
			pc = 0x4F
			bad = true
		var kind := w.launcher(lid, 8) >> 5
		var kc := 0xFF
		if kind == 3 or (kind != 0 and (mode == 1 or mode == 5)) or (mode == 7 and kind == 2):
			kc = 0x4F
			bad = true
		var cnt := w.slot_count(u, k)
		var magazine := (w.launcher(lid, 9) & 8) != 0
		var tail := ""
		var st := w.slot_state(u, k)
		var sc := 0x4F if st == 2 else 0xFF
		if st == 2:
			bad = true
		var stt: String = GameData.exe_text(campaign, [0x51F6B4, 0x51F6B8, 0x51F6BC][st]) if st >= 0 and st <= 2 else ""
		if cnt == 0:
			bad = true
			if magazine:
				tail = GameWindow.coded(text_cells(msg_raw(0x1CF), [0x4F, sc, stt]))
			else:
				tail = GameWindow.coded(text_cells(msg_raw(0x1D0), [0x4F]))
		else:
			var amc := 0xFF
			var name := ""
			if Pd2World.s8(w.launcher(lid, 11)) != -1:
				name = str(an.get(str(w.ammo_id(u, k)), ""))
				if (w.ub(u, 0x1C + 2 * (w.ub(u, 0x10 + 2 * k) & 15)) >> 6) & 3 == 2:
					amc = 0x4F
					bad = true
			var cs := GameData.exe_text(campaign, 0x51F6C0) if cnt == -1 else "x%d%d" % [(cnt / 10) % 10, cnt % 10]
			tail = GameWindow.coded(text_cells(msg_raw(0x1CE), [amc, name, 0xFF, cs, sc, stt]))
		var head := text_cells(msg_raw(0x1D1), [0x40 if bad else 0xF0, str(ln.get(str(lid), "")), rc, rng_,
				ac, acs, tc, atk, pc, ap, kc, _kind_char(kind), dc, radius])
		out.append([GameWindow.coded(head) + tail, bad])
	return out


func open_weapon_picker(u: int, mode: int, dist: int) -> GameWindow:
	## 0x4E7EE0: a select window with no items, its header 52 x 5 of 16 px ("%s\n%s\n%s\n%s\n%s",
	## DS:0x51F6D0: 0x1CD and the four rows) centred on the screen, eight regions: the rows
	## (8, 0x18 + 16 k)-(0xF7, 0x27 + 16 k) answer slot k, their right part (0xF8 ..)-(0x187
	## ..) its magazine (4 + k); a right click cancels
	var rs := weapon_picker_rows(u, mode, dist)
	var t := GameWindow.coded(text_cells(msg_codes(0x1CD), []))
	for r in rs:
		t += "\n" + str(r[0])
	var regs := []
	for k in 4:
		regs.append([8, 0x18 + 16 * k, 0xF7, 0x27 + 16 * k, 1])
	for k in 4:
		regs.append([0xF8, 0x18 + 16 * k, 0x187, 0x27 + 16 * k, 1])
	var ww := 0x34 * 8 + 16
	var hh := 5 * 16 + 16
	var gw := GameWindow.select_window((MAIN_W - ww) >> 1, (MAIN_H - hh) >> 1, 0x34, 5, 0, [], 0, regs, true)
	gw.role = "weapon"
	gw.waits = false
	_hold([gw])
	gw.print_text(t)
	return gw


func ask_weapon(u: int, mode: int, dist: int) -> int:
	## the weapon picker on a worker thread: a slot 0-3, its magazine 4-7, or -2; a choice
	## the picker refuses (not in Action.weapon_choices) keeps it open, as its loop does.
	## auto_react / scripted: as ask_choice.
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return -2
	call_deferred("_open_weapon", u, mode, dist)
	waiting_on = "_open_weapon"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _open_weapon(u: int, mode: int, dist: int, then := Callable()) -> void:
	var ok := Action.weapon_choices(w, u, mode, dist)
	var gw := open_weapon_picker(u, mode, dist)
	gw.set_meta("choices", ok)                    # (tests/autoplay.gd: the answers it takes)
	gw.chosen.connect(func(v: int):
		if v >= 0 and not v in ok:
			return                               # refused: the picker stays
		if then.is_valid():
			_close_window(gw)
			then.call(v)
		else:
			_answer_reaction(v))


func _answer_reaction(v: Variant) -> void:
	if react_panel:
		react_panel.queue_free()
		react_panel = null
	react_target = -1
	react_menu = []
	react_answer = v
	overlay.queue_redraw()
	react_sem.post()


func _count_side(side: int) -> int:
	var n := 0
	for u in w.n_units:
		if w.active(u) and (3 if w.is_enemy(u) else 0) == side:
			n += 1
	return n


func _check_end() -> void:
	# lost: nobody on the map nor still in a group (a group flying in lands later)
	if squad.all(func(u): return not w.active(u) and not u in Mission.player_units(w)):
		say("[color=red]The squad is lost.[/color]")
	elif _count_side(3) == 0:
		say("[color=lime]No enemy unit left.[/color]")


# --- drawing ---------------------------------------------------------------------

func drawn_w() -> Pd2World:
	## the world the map is drawn from (null: nothing to draw yet)
	if adv_loop_on and busy:
		return shown_w()                    # (Advanced's loop on its thread: its last redraw or question)
	if rules_on_worker() and react_panel == null:
		# the rules run on a worker thread: draw the world as it was when the worker last
		# stopped for the display (a step, an animation's frame, a question)
		return view_w
	return w


func _draw_overlay() -> void:
	## redraw_hex's layers over the map (ui/map_pieces.gd): out of view striped, the marks
	## (the F layer's and the engine's sets the game marks the same way: the move, fire,
	## carry, pick and reaction hexes), smoke, the units with their numbers and icons, the
	## mines and strikes (option 0x8000, DASH)
	if w == null:
		return
	MapPieces.use(campaign)                 # (Advanced: its own 16 colours)
	var dw := drawn_w()
	if dw == null:
		return
	var inv := overlay.get_viewport().get_canvas_transform().affine_inverse()
	var vr: Rect2 = inv * Rect2(Vector2.ZERO, overlay.get_viewport().get_visible_rect().size)
	var rects := [vr]
	var sr := split_view_rect()
	if sr.has_area():
		rects.append(sr)
	var done_cells := {}
	for r in rects:
		_draw_cells(dw, r, done_cells)


func _draw_cells(dw: Pd2World, vr: Rect2, done_cells: Dictionary) -> void:
	var y0 := maxi(0, int(vr.position.y / TILE_H) - 2)
	var y1 := mini(MAP - 1, int(vr.end.y / TILE_H) + 1)
	var x0 := maxi(0, int(vr.position.x / TILE_W) - 2)
	var x1 := mini(MAP - 1, int(vr.end.x / TILE_W) + 1)
	var marked := {}
	if mode == "carry":
		for hx in carry_hexes:
			marked[hx] = true
	for hx in adv_marks:
		marked[hx] = true
	for h in hex_pick:
		if h is Vector2i:
			marked[h] = true
	if not fire_marks.is_empty():
		for hx in fire_marks:
			marked[hx] = true
	elif fire_map != null and mode != "move" and mode != "carry":
		for ly in fire_map.h:
			for lx in fire_map.w:
				if fire_map.at(lx, ly) == 1:
					marked[Vector2i(fire_map.x0 + lx, fire_map.y0 + ly)] = true
	if mm != null and mode == "move":
		for hx in move_dests:
			marked[hx] = true
	if react_target != -1:
		marked[dw.pos(react_target)] = true
		for b in react_menu:
			marked[dw.pos(b)] = true
	var see_all := (options & 0x40) != 0
	var large := (options & 0x1000) != 0
	# the whole map's redraw (0x4F3DA0) in PD2 (DS:0x554B10 = 1): in the computer's phase
	# (DS:0x50DDC8 = 3) with option 8, a hex the computer's side sees is not striped either
	# (DASH's branch and redraw_hex stripe by in_view(x, y, 0) alone; the engine redraws the
	# whole map, so its single-hex redraws do not stripe those hexes again)
	var unstripe3 := campaign == "pd2" and dw.phase == 3 and (options & 8) != 0
	var order := []
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var edge := (y & 1) == 1 and (x == 0 or x == 0x46)
			if done_cells.has(x + MAP * y) or not (dw.on_map(x, y) or edge):
				continue
			var o := Vector2(x * TILE_W + (TILE_W / 2 if y & 1 else 0), y * TILE_H)
			# (an odd row's half hexes at the view's edges, 0x48D6D0: the off-map column's tile,
			# striped by in_view like the others; then its smoke, unit and DASH marks, no target
			# mark)
			done_cells[x + MAP * y] = true
			_draw_tile(dw, x, y, o)
			if not Ai.in_view(dw, x, y, 0) and not (unstripe3 and Ai.in_view(dw, x, y, 3)):
				overlay.draw_texture(MapPieces.stripes(), o)
			order.append(Vector2i(x, y))
	if campaign == "dash":
		order.reverse()
	for c: Vector2i in order:
		var x := c.x
		var y := c.y
		var o := Vector2(x * TILE_W + (TILE_W / 2 if y & 1 else 0), y * TILE_H)
		var edge := (y & 1) == 1 and (x == 0 or x == 0x46)
		if not edge and (MissionScripts.target_mark_at(dw, x, y) or marked.has(Vector2i(x, y))):
			overlay.draw_texture(MapPieces.hexmark(), o)
		var f := dw.layer(dw.F, x, y)
		if f & 1:
			overlay.draw_texture(MapPieces.smoke(campaign), o)
		var u := dw.O[x + MAP * y] - 1
		if u >= 0 and u < dw.n_units:         # (whoever stands there, 0x46EC80: a landing's transport too)
			_draw_unit(dw, u, o, see_all, large)
		if campaign == "dash" and options & 0x8000:
			if f & 0x80:
				overlay.draw_texture(MapPieces.mark(0), o + Vector2(24, 8))
			if f & 0x10 and dw.phase == 0:     # (a strike only in the player's phase)
				overlay.draw_texture(MapPieces.mark(1), o + Vector2(24, 10))


func _draw_unit(dw: Pd2World, u: int, o: Vector2, see_all: bool, large: bool) -> void:
	## 0x4F17F0 at the cell's origin o (Advanced: _draw_unit_pc98)
	if dw.pc98:
		_draw_unit_pc98(dw, u, o)
		return
	var enemy := dw.is_enemy(u)
	var spotted := (dw.ub(u, 0) & 0x10) != 0
	if enemy and not spotted and not see_all and not (dw.phase == 3 and options & 8):
		return                              # (0x4F17F0's mode is the phase DS:0x50DDC8)
	var t := MapPieces.sprite(campaign, dw.umachine(u, 26), dw.ub(u, 5) & 7)
	if t:
		overlay.draw_texture(t, o + Vector2(8, 4))
	var dmg := 100 - dw.ub(u, 0xD)
	var cc := 7 if dmg < 0x32 else (4 if dmg > 0x4A else 15)
	MapPieces.number(overlay, o + Vector2(8, 8), dmg, cc, large)
	if enemy and not (options & 8):
		return
	MapPieces.number(overlay, o + Vector2(8, 28), dw.sb(u, 0xE), Fire.ap_colour(dw, u, options), large)
	var ic := (2 if dw.ub(u, 0) & 0x20 else 0) | (1 if dw.ub(u, 0x34) != 0xFF else 0)
	if ic:
		MapPieces.icons(overlay, o + Vector2(32, 28), ic)


func _draw_unit_pc98(dw: Pd2World, u: int, o: Vector2) -> void:
	## TACTICSn's res CAE:33A at the cell's origin o (Turn.unit_cell_pc98, unit_sprite_pc98):
	## the debug word stands for Plus Dash's options (0x40 see all, 0x80 the AP's colour,
	## 0x1000 the large digits); the offsets as 0x4F17F0's
	MapPieces.use(campaign)
	var dbg := adv_tactics_debug
	for e in Turn.unit_cell_pc98(dw, u, dbg):
		if str(e[0]) == "sprite":
			var sp := Turn.unit_sprite_pc98(dw, u)
			if sp.is_empty():
				continue
			var kind: int = int(sp[1]) + {"m": 0, "t": 8, "h": 0x19}[sp[0]]
			var t := MapPieces.sprite(campaign, kind, int(sp[2]))
			if t:
				overlay.draw_texture(t, o + Vector2(8, 4))
		elif int(e[0]) == 0x8C4:
			MapPieces.icons(overlay, o + Vector2(32, 28), int(e[2]))
		else:
			MapPieces.number(overlay, o + (Vector2(8, 8) if int(e[0]) == 0x281 else Vector2(8, 28)), int(e[1]),
					int(e[2]), (dbg & 0x1000) != 0)


# --- the armament screen's debug menu (0x4595F0; Equipment.debug_menu, emulated) -------------

var debug_thread: Thread = null


class BattleDebugHooks extends Equipment.DebugHooks:
	## the debug menu's windows, opened on the main thread while the menu runs on a worker
	var battle

	func pick(kind: String, rows: Array) -> int:
		return int(battle.debug_ask("pick", [kind, rows]))

	func ask(msg: int) -> int:
		return int(battle.debug_ask("ask", [msg]))

	func note(msg: int) -> int:
		return int(battle.debug_ask("note", [msg]))


func _equip_debug() -> void:
	## region 0x12 with Ctrl + Alt held (0x45ED60's GetKeyState(0x11) / (0x12)): 0x4595F0
	if debug_thread != null or equip_request != null:
		return
	var hk := BattleDebugHooks.new()
	hk.battle = self
	debug_thread = Thread.new()
	debug_thread.start(func():
		var r := Equipment.debug_menu(w, hk)
		call_deferred("_equip_debug_done", r))


func _equip_debug_done(r: int) -> void:
	debug_thread.wait_to_finish()
	debug_thread = null
	if r == -0x65 or r == -0x66 or r == -0x67:
		# 0x454E60: below -0x65 it returns, -0x65 destroys its window and returns: the
		# screen closes, as the template menu's aborts do
		await screen_fade(0)
		equip_sess = {}
		_sortie_draw()
		screen_fade(100)
		return
	_equip_draw()


func debug_ask(kind: String, data: Array) -> int:
	## on the worker thread: a debug window on the main thread, then its answer
	if not scripted.is_empty():
		return scripted.pop_front()
	if auto_react or OS.get_thread_caller_id() == OS.get_main_thread_id():
		return -2 if kind == "pick" else 0
	call_deferred("_debug_open", kind, data)
	waiting_on = "_debug_open"
	react_sem.wait()
	waiting_on = ""
	return react_answer


func _debug_name(nid: int) -> String:
	## the crew list's name: given and family names with a space (DS:0x50BCB5 / 0x50BD4D)
	var cn: Array = names.crew
	if nid < 0 or nid >= cn.size():
		return ""
	return "%s %s" % [cn[nid][0], cn[nid][1] if cn[nid].size() > 1 else ""]


func _debug_name_extra(kind: String, rows: Array) -> int:
	## engine-side: the columns a translated name needs beyond the game's %-14s (the Japanese
	## names fit in 14 bytes; some translated ones do not). The name column, the list and its
	## header widen by as much, so the numbers stay under their headings. 0 in Japanese.
	if kind != "crew":
		return 0
	var n := 14
	for r in rows:
		n = maxi(n, GameWindow.text_cols(_debug_name(r[1])))
	return n - 14


func _debug_rows(kind: String, rows: Array) -> Array:
	## the lists' rows as 0x459750 / 0x459CA0 / 0x45A020 / 0x45A390 format them (wsprintfA of
	## DS:0x515958 / 0x515A38 / 0x515A80 / 0x515AC8), cut to the list's columns as it shows them
	var out := []
	var extra := _debug_name_extra(kind, rows)
	var cols: int = {"crew": 0x2F, "machine": 0x14, "launcher": 0x11, "ammo": 0x14}[kind] + extra
	for r in rows:
		var t := ""
		match kind:
			"crew":
				var fmt := GameData.exe_raw(campaign, 0x515958).replace("%-14s", "%%-%ds" % (14 + extra))
				t = wsp(fmt, [_debug_name(r[1]), r[2], r[3], r[4], r[5], r[6], r[7], r[8]])
			"machine":
				var mn: Array = names.machine
				t = wsp(GameData.exe_raw(campaign, 0x515A38), [mn[r[0]] if r[0] < mn.size() else "", r[1]])
			"launcher":
				t = wsp(GameData.exe_raw(campaign, 0x515A80), [_name_of("launcher_names", r[0]), r[1]])
			"ammo":
				t = wsp(GameData.exe_raw(campaign, 0x515AC8), [_name_of("ammo_names", r[0]), r[1]])
		out.append(GameWindow.fit(t, cols).split("\n")[0])
	return out


func _debug_open(kind: String, data: Array) -> void:
	var done := func(v: int, hold: Control) -> void:
		if is_instance_valid(hold):
			hold.queue_free()
		react_answer = v
		react_sem.post()
	match kind:
		"pick":
			var k: String = data[0]
			if k == "menu":
				# 0x452A10(NULL, 4, the labels, 0, 0, 4 columns, right click allowed)
				var labels := []
				for a in Equipment.DEBUG_LABELS:
					labels.append(GameData.exe_text(campaign, a))
				var ic := 4
				for l in labels:
					ic = maxi(ic, GameWindow.text_cols(str(l)))
				var gw := GameWindow.select_window(0, 0, ic, 0, 0, labels, ic, [], true)
				gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
				gw.role = "debug_menu"
				var hold := _debug_hold(gw)
				gw.chosen.connect(func(v: int): done.call(v, hold))
				return
			# the header window (ui_window_create at (0, 0), the list's columns, 1 row) with
			# DS:0x51597C / 0x515A44 / 0x515A8C / 0x515AD4 of "", then 0x452A10 at (0, 0x20)
			var extra := _debug_name_extra(k, data[1])
			var cols: int = {"crew": 0x2F, "machine": 0x14, "launcher": 0x11, "ammo": 0x14}[k] + extra
			var head: int = {"crew": 0x51597C, "machine": 0x515A44, "launcher": 0x515A8C, "ammo": 0x515AD4}[k]
			var rows := _debug_rows(k, data[1])
			var hd := GameWindow.text_window(0, 0, cols, 1, 1)
			hd.waits = false
			hd.print_text(" ".repeat(extra) + wsp(GameData.exe_raw(campaign, head), [""]))
			var gw := GameWindow.select_window(0, 0x20, cols, 0, 0, rows, cols, [], true)
			gw.blink_ms = 50                 # (a 0x452A10 list: 50 ms blinks)
			gw.role = "debug_list"
			var hold := _debug_hold(gw)
			hold.add_child(hd)
			gw.chosen.connect(func(v: int): done.call(v, hold))
		"ask":
			# 0x451E30(text, 1): 実行 / 中止 at y 0xAA
			var l: Array = BOX_LABELS[1]
			var wins := box_windows(GameData.exe_text(campaign, int(data[0])), [GameData.exe_text(campaign, l[0]), GameData.exe_text(campaign, l[1])], 0xAA)
			var hold := _debug_hold(wins[1])
			hold.add_child(wins[0])
			wins[0].print_text(wins[0].get_meta("text"))
			wins[1].role = "debug_ask"
			wins[1].chosen.connect(func(v: int): done.call(1 if v == 0 else 0, hold))
		"note":
			# 0x452200(text, flag 0): its line end waits for a click
			var t := GameData.exe_text(campaign, int(data[0]))
			var n := mini(GameWindow.text_cols(t), 76)
			var tw := GameWindow.text_window(((80 - (n + 2)) / 2) * 8, 0xAA, n, 1, 1)
			tw.role = "debug_note"
			tw.waits = not _headless()
			var hold := _debug_hold(tw)
			await tw.print_text(GameWindow.fit(t, 76).split("\n")[0] + "\n")
			done.call(0, hold)


func _debug_hold(gw: GameWindow) -> Control:
	var hold := Control.new()
	hold.size = Vector2(MAIN_W, MAIN_H)
	hold.mouse_filter = Control.MOUSE_FILTER_STOP
	hold.add_child(gw)
	hold.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			gw.outside(ev.button_index))
	(sortie_panel if sortie_panel else _win_root()).add_child(hold)
	return hold

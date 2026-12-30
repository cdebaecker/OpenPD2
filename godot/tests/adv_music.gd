extends SceneTree
## Advanced's music and sound effects (notes/adv-music.md): the import's files, the player's
## rules (the same tune goes on, another waits for the fade out, the loop), the tune of each
## campaign and mission, and the scenes' cues: the title's list, the plan, the battle, its
## load and shop, the report, the attacks' sounds.
## godot --headless --path engine/godot -s tests/adv_music.gd

var bad := 0
var done := 0
var ga


func check(name: String, c: bool, got: Variant = "") -> void:
	bad += 0 if c else 1
	print("  %s %s %s" % ["ok " if c else "BAD", name, "" if c else str(got)])


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _init() -> void:
	await process_frame
	ga = root.get_node("GameAudio")
	var gd = root.get_node("GameData")
	gd.language = "en"
	if gd.adv_parts().is_empty() or ga.adv.is_empty():
		print("adv_music: no import")
		quit(1)
		return
	var tunes: Dictionary = ga.adv.tunes
	var whole := tunes.size() == 11
	for n in tunes:
		var e: Dictionary = tunes[n]
		var s: AudioStream = ga._stream(str(e.file), ga.ADV_DIR)
		whole = whole and s != null and absf(s.get_length() - float(e.seconds)) < 0.05 \
				and float(e.loop) > 0.0 and float(e.loop) < float(e.seconds) and e.se.size() == 5
	check("the 11 tunes, their loops and their 5 sounds", whole)
	# the player
	ga.log.clear()
	ga.music_start(5)
	ga.adv_music(1)
	var p: AudioStreamPlayer = ga._adv
	check("a tune starts at once over nothing", p.playing and p.stream == ga._stream("adpd_10m.ogg", ga.ADV_DIR) and ga.playing == "")
	check("it loops from its loop's start", p.stream.loop and absf(p.stream.loop_offset - float(tunes["1"].loop)) < 0.001)
	ga.adv_music(1)
	check("the same tune: no fade", ga._adv_out == null)
	ga.adv_music(2)
	await create_timer(0.3).timeout
	check("another: the first fades out", ga._adv_out != null and ga._adv_level < 1.0 and p.stream == ga._stream("adpd_10m.ogg", ga.ADV_DIR))
	ga.adv_music(5)
	await create_timer(float(tunes["1"].fade) + 0.2).timeout
	check("then the last one asked starts", ga._adv_level == 1.0 and p.playing and p.stream == ga._stream("adpd_a0m.ogg", ga.ADV_DIR))
	ga.adv_se(3)
	check("a sound at the tune's tempo", ga._wave.stream == ga._stream("adpd_a0m_se3.ogg", ga.ADV_DIR))
	ga.adv_fade()
	await create_timer(float(tunes["5"].fade) + 0.2).timeout
	check("the fade out ends in silence", not p.playing and ga.adv_playing == 0)
	ga.adv_music(3)
	ga.music_start(5)
	check("Plus Dash's music takes over", ga.adv_playing == 0 and ga._adv_out != null)
	await create_timer(float(tunes["3"].fade) + 0.2).timeout
	ga.music_stop()
	await _fm(p)
	await _recorded(p)
	# the title's list and back
	load("res://ui/title_view.gd").logos_done = true
	var boot = load("res://ui/boot.tscn").instantiate()
	root.add_child(boot)
	await frames(3)
	ga.log.clear()
	boot._advanced()
	await frames(2)
	for c in boot.title.holder.get_children():
		for g in c.get_children():
			if g.has_signal("chosen"):
				g.chosen.emit(-2)
	await frames(3)
	check("the title's list: tune 1, and Plus Dash's 5 when left", ga.log == [["adv_music", 1], ["music", 5], ["adv_fade"]], ga.log)
	boot.queue_free()
	await frames(2)
	# each part's plan and battle
	for part in gd.adv_parts():
		for m in ([1, 7] if part == 2 else [1]):
			await _mission(gd, part, m)
	check("every mission looked at", done == gd.adv_parts().size() + (1 if 2 in gd.adv_parts() else 0), done)
	print("adv music: bad %d" % bad)
	quit(1 if bad else 0)


func _fm(p: AudioStreamPlayer) -> void:
	## the FM version: its streams, the waves an effect takes, its fade out, the choice
	var fm: Dictionary = ga.adv.fm
	var whole := fm.size() == 11
	for n in fm:
		var e: Dictionary = fm[n]
		var battle: bool = int(n) in [5, 6, 7, 8]
		whole = whole and e.files.size() == (4 if battle else 2) and e.get("hiss", []).size() == (2 if battle else 0) \
				and float(e.loop) > 0.0 and float(e.loop) < float(e.seconds) and e.se.size() == 5
		for f in e.files + e.get("hiss", []):
			var s: AudioStream = ga._stream(str(f), ga.ADV_DIR)
			whole = whole and s != null and absf(s.get_length() - float(e.seconds)) < 0.05
	check("FM: the 11 tunes, their streams, their 5 sounds", whole)
	check("the four versions", ga.adv_sources() == ["midi", "fm", "cd", "win"], ga.adv_sources())
	ga.adv_music(6)
	ga.set_adv_source("fm")
	check("FM chosen: its streams", p.stream is AudioStreamSynchronized)
	if not p.stream is AudioStreamSynchronized:
		return
	var y: AudioStreamSynchronized = p.stream
	var vol := func() -> Array: return range(y.stream_count).map(func(i): return y.get_sync_stream_volume(i))
	check("FM chosen: the tune starts again from it", p.playing and y.stream_count == 6 and y.get_sync_stream(0) == ga._stream("adpd_b0f.ogg", ga.ADV_DIR))
	check("its waves without the noise", vol.call() == [0.0, 0.0, 0.0, 0.0, -80.0, -80.0], vol.call())
	check("its streams loop", range(6).all(func(i): return y.get_sync_stream(i).loop and absf(y.get_sync_stream(i).loop_offset - float(fm["6"].loop)) < 0.001))
	ga.adv_se(0)
	check("sound 0 takes the third wave, its noise on the others", vol.call() == [0.0, -80.0, -80.0, -80.0, 0.0, 0.0], vol.call())
	ga.adv_se(2)
	check("sound 2 (a higher priority) takes two", vol.call() == [0.0, -80.0, -80.0, -80.0, 0.0, -80.0], vol.call())
	var w: AudioStream = ga._wave.stream
	ga.adv_se(1)
	check("nothing over sound 2", ga._wave.stream == w and w == ga._stream(str(fm["6"].se[2].file), ga.ADV_DIR))
	await create_timer(float(fm["6"].se[2].seconds) + 0.1).timeout
	check("the waves given back", vol.call() == [0.0, 0.0, 0.0, 0.0, -80.0, -80.0], vol.call())
	ga.adv_se(1)
	check("then sound 1", ga._wave.stream == ga._stream(str(fm["6"].se[1].file), ga.ADV_DIR))
	await create_timer(float(fm["6"].se[1].seconds) + 0.1).timeout
	var tick := float(fm["6"].tick)
	ga.adv_fade()
	await create_timer(22.5 * tick).timeout
	check("the fade out's third step", vol.call().slice(0, 4) == [-6.75, -9.0, -9.0, -9.0], vol.call())
	await create_timer(60 * tick).timeout
	check("still fading", p.playing, vol.call())
	await create_timer(16.5 * tick + 0.1).timeout
	check("stopped at the twelfth", not p.playing)
	ga.adv_music(1)
	check("the title's tune: two streams at their level", p.playing and p.stream.stream_count == 2 and p.stream.get_sync_stream_volume(1) == 0.0)
	ga.adv_fade()
	await create_timer(99 * float(fm["1"].tick) + 0.1).timeout
	var kept: Dictionary = ga.adv.tunes
	var rec: Array = [ga.adv.cd, ga.adv.win]
	ga.adv.cd = {}
	ga.adv.win = {}
	ga.adv.tunes = {}
	ga.adv_source = "midi"
	check("only FM imported: it plays", ga._adv_tune(1).has("files") and ga.adv_sources() == ["fm"])
	ga.adv.tunes = kept
	ga.adv.fm = {}
	ga.adv_source = "fm"
	check("only MIDI imported: it plays", ga._adv_tune(1).has("file") and ga.adv_sources() == ["midi"])
	ga.adv.fm = fm
	ga.adv.cd = rec[0]
	ga.adv.win = rec[1]
	ga.adv_source = "midi"
	check("MIDI again", not ga._adv_tune(1).has("files"))


func _recorded(p: AudioStreamPlayer) -> void:
	## the recordings: the PC-98 CD driver's (tools/verify_pc98_cd.py) and the Windows edition's
	var win: Dictionary = ga.adv.win
	var whole := win.size() == 11
	for n in win:
		var e: Dictionary = win[n]
		var s: AudioStream = ga._stream(str(e.file), ga.ADV_DIR)
		whole = whole and s != null and absf(s.get_length() - float(e.seconds)) < 0.05 and float(e.loop) < float(e.seconds)
	check("Windows: the 11 tunes", whole)
	ga.adv_music(5)
	await frames(2)
	ga.set_adv_source("cd")
	check("CD chosen: tune 5 is track 6, from its start", p.playing and p.stream == ga._stream("cd/track06.ogg") and p.stream.loop and p.stream.loop_offset == 0.0)
	var tracks := []
	for n in range(1, 12):
		ga.adv_music(n)
		tracks.append(range(2, 14).filter(func(t): return p.playing and p.stream == ga._stream("cd/track%02d.ogg" % t)))
	check("each tune's track, at once", tracks == [[2], [3], [4], [8], [6], [5], [7], [6], [11], [9], [10]], tracks)
	ga._wave.stream = null
	ga.adv_se(1)
	check("the CD: no sound effect", ga._wave.stream == null)
	ga.adv_fade()
	check("the CD stops at once", not p.playing and ga._adv_out == null)
	ga.adv_music(9)
	ga.set_adv_source("win")
	check("Windows chosen: tune 9, its loop", p.playing and p.stream == ga._stream("win_09.ogg", ga.ADV_DIR) and p.stream.loop \
			and absf(p.stream.loop_offset - 3079112 / 176400.0) < 0.001, p.stream.loop_offset)
	ga.adv_se(3)
	check("its sound 3: PD2_SE4", ga._wave.stream != null and ga._wave.stream == ga._stream("se/pd2_se4.wav"))
	ga.adv_music(11)
	check("Windows: the next at once", p.playing and ga._adv_out == null and p.stream == ga._stream("win_11.ogg", ga.ADV_DIR) and p.stream.loop_offset == 0.0)
	await create_timer(0.2).timeout
	var at := p.get_playback_position()
	ga.adv_music(11)
	check("the same tune goes on", p.playing and at > 0.0 and p.get_playback_position() >= at)
	p.seek(float(win["11"].seconds) - 0.1)
	await create_timer(0.5).timeout
	check("the end goes back to the loop's start", p.playing and p.get_playback_position() < 1.0, p.get_playback_position())
	var cd: Dictionary = ga.meta.cd
	ga.meta.cd = {}
	ga.adv_source = "cd"
	check("no CD imported: MIDI", ga._adv_tune(1).has("fade") and ga.adv_sources() == ["midi", "fm", "win"])
	ga.meta.cd = cd
	ga.set_adv_source("win")
	ga.set_adv_source("midi")
	check("back to MIDI", p.stream == ga._stream("adpd_60m.ogg", ga.ADV_DIR))
	ga.adv_fade()
	await create_timer(float(ga.adv.tunes["11"].fade) + 0.2).timeout


func _mission(gd, part: int, m: int) -> void:
	var tag := "%d-%d" % [part, m]
	var bw: Pd2World = gd.adv_brief3_world(part, m)
	ProbeSortie.landed(bw)
	ga.log.clear()
	var b = load("res://ui/battle.tscn").instantiate()
	b.campaign = "adv%d" % part
	b.mission_index = m - 1
	b.title_carry = {"adv_world": bw}
	root.add_child(b)
	await process_frame
	check("%s's plan: tune %d" % [tag, part + 1], ga.log == [["adv_music", part + 1]], ga.log)
	ga.log.clear()
	b.auto_react = true
	b.adv_chain = false
	b._adv_to_tactics(0)
	for i in 600:
		if b.adv_waiting or b.adv_battle_end != -1 and not b.adv_loop_on:
			break
		await process_frame
	var tune: int = 8 if part == 2 and m == 7 else 4 + part
	check("%s's battle: tune %d" % [tag, tune], ga.cues("adv_music") == [["adv_music", tune]], ga.log)
	# a load inside the battle, and the shop's list
	# (a world of its own: the battle's is in the enemy's turn, no time for a load)
	var w: Pd2World = b.adv_tactics_w.duplicate_world()
	check("%s's shop: tune %d put back" % [tag, tune], Action._shop_music(w, m, true) == tune, Action._shop_music(w, m, true))
	var hk = b.AdvShopHooks.new()
	hk.battle = b
	ga.log.clear()
	hk.music_stop()
	hk.music(9)
	await frames(2)
	check("%s's shop plays" % tag, ga.log == [["adv_fade"], ["adv_music", 9]], ga.log)
	var mh := LoadHooks.new()
	var disk := {}
	check("%s saved" % tag, await _menu(b, w, disk, mh, 0) != null and disk.size() > 0, disk.keys())
	mh.tunes.clear()
	var r: Variant = await _menu(b, w, disk, mh, 1)
	check("%s's load: stopped, tune %d" % [tag, tune], mh.tunes == [0, tune], [r, mh.tunes])
	# the attacks' sounds
	ga.log.clear()
	b._anim_step(0x420CD0, 10, 10, 0, 0, 0, [])
	check("%s's explosion: sound 1" % tag, ga.log == [["adv_se", 1]], ga.log)
	await create_timer(0.2).timeout
	# the report's screens
	ga.log.clear()
	var dv = load("res://ui/debrief_view.gd").new()
	dv.battle = b
	dv.screens = [["music", 10], ["music", 11]]
	b.add_child(dv)
	await dv.play()
	check("%s's report: its tunes" % tag, ga.log == [["adv_music", 10], ["adv_music", 11]], ga.log)
	b.queue_free()
	await frames(3)
	done += 1


func _menu(b, w: Pd2World, disk: Dictionary, mh, row: int) -> Variant:
	mh.row = row
	return Brief3.tactics_menu_pc98(w, b.adv_tactics_ds, disk, mh, 0, root.get_node("GameData").adv_mission_raw(b.campaign))


class LoadHooks extends Brief3.MenuHooks:
	var row := 0
	var tunes := []

	func menu() -> int:
		return row

	func list(_k: String, _r: Array) -> int:
		return 0

	func ask(_t: PackedByteArray) -> int:
		return 1

	func box(_m: int) -> int:
		return 1

	func music_stop() -> void:
		tunes.append(0)

	func music(n: int) -> void:
		tunes.append(n)

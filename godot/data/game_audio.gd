extends Node
## The game's sounds and music, as Pd2.exe plays them (RULES.md 5.26), from what the importer
## wrote to user://import/audio (audio.json: Pd2.exe's tables; the WAVs; the CD-DA tracks;
## the MIDI tunes rendered at import).
## - Waves (PlaySound through 0x40D440: one sound at a time, a new one stops the last):
##   se(n) is 0x40AFF0(n), slot n + 1, PD2_SE<n + 1>.WAV, played asynchronously;
##   wave("title1" / "title2", sync) the title's slot 0 (0x40D440(0, 1) / (0, 2): 2 waits
##   for its end, the caller awaits the seconds returned).
## - Music (the MIDI window 0x40A1B0, sent 0xC03C by music_start 0x40AFA0 and 0xC03D by
##   music_stop 0x40AF80): music_start(n), n 1-13 (else Pd2.exe's "Select Error" and no
##   change), the file of DS:0x5127EC + 4n; the same name while it plays changes nothing;
##   mode 0 plays the CD-DA track of DS:0x512690 (by the name's two digits) and mode 1 the
##   MIDI file; at its end (MM_MCINOTIFY, successful) it starts again from the beginning.
##   mode is DS:0x50CE71: 1 (MIDI) when the CD is not there; with the CD the title asks
##   (list DS:0x518918: CD-DA 0, MIDI 1). Pd2.exe sets no volume and has no option that
##   turns the sound or the music off (DS:0x554902 is always 7).
## - Advanced's (the PC-98 game's MIDI or FM driver, notes/adv-music.md; user://import/adv/audio,
##   music.json: the 11 tunes of each, with their loop, their fade out and the sound effects at
##   their tempo): adv_music(n), adv_fade(), adv_se(n). The FM tunes play as the board's parts:
##   the sound effects take square waves from them. Two recorded versions besides (_adv_tune): the
##   PC-98 CD driver's (CDP.COM: the POWER DoLLS 2 CD's tracks by CDDA.CFG, no sound effect) and
##   Advanced's Windows edition's (its own tunes recorded, Plus Dash's sound effects): no fade out.
## log: every cue in order, for the tests (they run headless, with no audio heard).

const DIR := "user://import/audio"
const ADV_DIR := "user://import/adv/audio"

var meta := {}
var mode := 1                   # DS:0x50CE71: 0 the CD's tracks, 1 the MIDI files
var mode_asked := false         # the title has asked (once a run, as game_mode_loop does)
var title_shown := false        # DS:0x524094: title2.wav has played (the first title only)
var log: Array = []             # [["music", n] / ["stop"] / ["se", n] / ["wave", name, sync], ...]
var playing := ""               # the MIDI window's name (+9) while it plays (+4 = 1)
var _music: AudioStreamPlayer
var _wave: AudioStreamPlayer
var _cache := {}
var adv := {}                   # music.json
var adv_playing := 0            # the PC-98 programs' current tune (1-11), 0 none
var _adv: AudioStreamPlayer
var _adv_level := 1.0           # the driver's volume (80h = 1)
var _adv_out: Tween             # the fade out, and the tune waiting for its end
var _adv_db := 0.0
var _adv_last := 0              # the tune whose tempo the sound effects take
var adv_source := "midi"        # the version chosen: "midi", "fm", "cd", "win"
var _adv_fm: AudioStreamSynchronized   # the FM tune playing: its FM parts, its square waves
var _adv_fx := []               # the FM effect playing: [its priority, the waves it has]
var _adv_fx_end: Tween


func _ready() -> void:
	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	add_child(_music)
	_wave = AudioStreamPlayer.new()
	_wave.name = "Wave"
	add_child(_wave)
	_adv = AudioStreamPlayer.new()
	_adv.name = "AdvMusic"
	add_child(_adv)
	reload()


func reload() -> void:
	meta = {}
	var p := DIR + "/audio.json"
	if FileAccess.file_exists(p):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary:
			meta = d
	adv = {}
	var a := ADV_DIR + "/music.json"
	if FileAccess.file_exists(a):
		var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(a))
		if j is Dictionary:
			adv = j
	mode = 1
	_cache.clear()


func set_volumes(music: float, sfx: float) -> void:
	## the Options' volumes (0-1; the port's own: the game has none)
	_music.volume_db = linear_to_db(music) if music > 0.0 else -80.0
	_wave.volume_db = linear_to_db(sfx) if sfx > 0.0 else -80.0
	_adv_db = _music.volume_db
	_adv_volume(_adv_level)


func cd_present() -> bool:
	## the MIDI window's WM_CREATE finds the CD ("PD2" volume): the CD-DA tracks were imported
	return not meta.get("cd", {}).is_empty()


func choices() -> Array:
	## the title's list DS:0x518918 (asked when the CD is there): CD-DA 0, MIDI 1
	return [GameData.exe_text("dash", 0x518920).strip_edges(), GameData.exe_text("dash", 0x51892C).strip_edges()]


func _stream(rel: String, dir := DIR) -> AudioStream:
	var p := dir + "/" + rel
	if _cache.has(p):
		return _cache[p]
	var s: AudioStream = null
	if FileAccess.file_exists(p):
		if rel.ends_with(".ogg"):
			s = AudioStreamOggVorbis.load_from_file(p)
		else:
			s = AudioStreamWAV.load_from_file(p, {})
	_cache[p] = s
	return s


# --- the waves (0x40D440) ------------------------------------------------------------

func se(n: int) -> void:
	## 0x40AFF0(n): slot n + 1 (PD2_SE1-5.WAV, loaded by 0x40AE40), asynchronously
	log.append(["se", n])
	_play_wave("pd2_se%d" % (n + 1))


func wave(name: String, sync := false) -> float:
	## the title's slot 0 (title1.wav / title2.wav); sync (0x40D440(0, 2): SND_SYNC) returns
	## the seconds the game waits for its end, else 0
	log.append(["wave", name, sync])
	_play_wave(name)
	return float(meta.get("se", {}).get(name, {}).get("seconds", 0.0)) if sync else 0.0


func _play_wave(name: String) -> void:
	var e: Dictionary = meta.get("se", {}).get(name, {})
	var s := _stream(str(e.get("file", ""))) if not e.is_empty() else null
	_wave_start(s)


func _wave_start(s: AudioStream) -> void:
	if s == null:
		return
	_wave.stream = s                # (PlaySound: the sound playing stops)
	_wave.play()


# --- the music (the MIDI window 0x40A1B0) ---------------------------------------------

func music_start(n: int) -> int:
	## 0x40AFA0: 0x10000 (after its "Select Error  music_start()" box) out of 1-13, else 0x20000
	log.append(["music", n])
	if n < 1 or n > 13:
		push_warning("Select Error  music_start() %d" % n)
		return 0x10000
	var name := str(meta.get("tunes", {}).get(str(n), ""))
	if name == "":
		return 0x20000
	if adv_playing:
		adv_fade()
	if playing == name:                 # 0xC03C: the same name while it plays
		return 0x20000
	_music.stop()
	playing = ""
	var rel := ""
	if mode == 0:
		var tr := int(meta.get("cd_track", {}).get(name, 0))
		rel = str(meta.get("cd", {}).get(str(tr), {}).get("file", ""))
	else:
		rel = str(meta.get("midi", {}).get(name, {}).get("file", ""))
	var s := _stream(rel) if rel != "" else null
	if s == null:                       # (no CD, no MIDI render: nothing plays, +4 stays 0)
		return 0x20000
	playing = name
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true          # MM_MCINOTIFY: played again from 0
	elif s is AudioStreamWAV:
		var wv := s as AudioStreamWAV
		wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wv.loop_begin = 0
		wv.loop_end = int(wv.get_length() * wv.mix_rate)
	_music.stream = s
	_music.play()
	return 0x20000


func music_stop() -> int:
	## 0x40AF80 (0xC03D)
	log.append(["stop"])
	_music.stop()
	playing = ""
	return 0x20000


func mission_tune(chunk1: int) -> int:
	## 0x436530 / 0x4847C0: music_start's n, the dword at DS:0x50DDC5 + 4 x DS:0x50663D
	## (the chunk + 1); -1 past the table (music_start's error)
	var t: Array = meta.get("mission_tune", [])
	return int(t[chunk1 - 1]) if chunk1 >= 1 and chunk1 <= t.size() else -1


func mission_music(chunk1: int) -> int:
	return music_start(mission_tune(chunk1))


# --- Advanced's music (the PC-98 programs' module over their driver) ---------------------

func adv_music(n: int) -> void:
	## 51C:525(n), n 1-11 (MIDI.CFG's order): nothing when it is the current tune; else the
	## current one fades out first, then n starts from its beginning and loops
	log.append(["adv_music", n])
	if n == adv_playing:
		return
	_music.stop()
	playing = ""
	adv_playing = n
	if _adv.playing:
		_adv_fade_out()
	else:
		_adv_start()


func adv_fade() -> void:
	## 51C:6D1: the current tune fades out and stops
	log.append(["adv_fade"])
	adv_playing = 0
	if _adv.playing:
		_adv_fade_out()


func adv_se(n: int) -> void:
	## 51C:769(n): the driver's sound effect 0-4, one at a time (the attacks' windows)
	log.append(["adv_se", n])
	var e := _adv_tune(_adv_last)
	if e.has("waves"):                   # (the Windows edition: PD2_SE1-5.WAV, as Plus Dash)
		_play_wave("pd2_se%d" % (n + 1))
		return
	var l: Array = e.get("se", [])
	if n < 0 or n >= l.size():
		return
	if l[n] is Dictionary:
		_fm_se(l[n])
	else:
		_wave_start(_stream(str(l[n]), ADV_DIR))


func _fm_se(e: Dictionary) -> void:
	## EMI.COM's function 0Ah: nothing over an effect of a higher priority
	if not _adv_fx.is_empty() and int(_adv_fx[0]) > int(e.prio):
		return
	if _adv_fx_end != null:
		_adv_fx_end.kill()
	_adv_fx = [int(e.prio), int(e.mask)]
	_wave_start(_stream(str(e.file), ADV_DIR))
	_fm_mix()
	_adv_fx_end = create_tween()
	_adv_fx_end.tween_interval(float(e.seconds))
	_adv_fx_end.tween_callback(func():
		_adv_fx = []
		_fm_mix())


func adv_sources() -> Array:
	## the drivers whose tunes were imported
	return ["midi", "fm", "cd", "win"].filter(func(s): return not _adv_entry(s, 1).is_empty())


func set_adv_source(s: String) -> void:
	## (the port's option: STARTUP.EXE's choice) the current tune starts again from it
	if s == adv_source:
		return
	adv_source = s
	if adv_playing and _adv_out == null:
		_adv_start()


func _adv_tune(n: int) -> Dictionary:
	## tune n in the chosen version, or the first one imported
	for s in [adv_source, "midi", "fm", "win", "cd"]:
		var e := _adv_entry(s, n)
		if not e.is_empty():
			return e
	return {}


func _adv_entry(source: String, n: int) -> Dictionary:
	match source:
		"midi":
			return adv.get("tunes", {}).get(str(n), {})
		"cd":
			## CDP.COM: the whole track of CDDA.CFG's line n, again from its start once passed
			## (function 8, called by the programs' loops). The CD is the PC-98 POWER DoLLS 2's;
			## Plus Dash's has its tracks
			var t: Dictionary = meta.get("cd", {}).get(str(int(adv.get("cd", {}).get(str(n), 0))), {})
			return {} if t.is_empty() else {"file": t.file, "dir": DIR, "seconds": t.seconds, "loop": 0.0}
	return adv.get(source, {}).get(str(n), {})


func _adv_volume(f: float) -> void:
	_adv_level = f
	_adv.volume_db = _adv_db + (linear_to_db(f * f) if f > 0.001 else -80.0)


var _fm_down := 0                 # the fade out's steps taken

func _fm_mix() -> void:
	## the FM tune's streams: the FM parts; the square waves (one stream, or in the battles'
	## tunes three, and the first two with the noise an effect sends to every wave). A step of
	## the fade out is 3 of the chip's 0.75 dB on the FM parts, one of the waves' 16 levels (3 dB)
	if _adv_fm == null:
		return
	var own := _adv_fm.stream_count == 6
	for i in _adv_fm.stream_count:
		var on := true
		if own and i > 0:
			var c := (i - 1) % 3
			on = i <= 3 if _adv_fx.is_empty() else i > 3 and not int(_adv_fx[1]) >> c & 1
		_adv_fm.set_sync_stream_volume(i, (-2.25 if i == 0 else -3.0) * _fm_down if on else -80.0)


func _fm_step(k: int) -> void:
	if k != _fm_down:
		_fm_down = k
		_fm_mix()


func _adv_fade_out() -> void:
	if _adv_out != null:                 # (fading already)
		return
	if _adv_fm == null and not _adv_tune(_adv_last).has("fade"):   # (the recordings stop at once)
		_adv_start()
		return
	_adv_out = create_tween()
	if _adv_fm != null:                  # speed 8: a step every 9 ticks, stopped at the 12th
		_adv_out.tween_method(func(x: float): _fm_step(mini(int(x) + 1, 11)), 0.0, 11.0, 99 * float(_adv_tune(_adv_last).tick))
		_adv_out.tween_callback(_adv_start)
		return
	_adv_out.tween_method(_adv_volume, 1.0, 0.0, float(_adv_tune(_adv_last).fade))
	_adv_out.tween_callback(_adv_start)


func _adv_start() -> void:
	## the tune asked last (none: silence)
	_adv_out = null
	_adv.stop()
	_adv_volume(1.0)
	_adv_fm = null
	_fm_down = 0
	var e := _adv_tune(adv_playing)
	if e.is_empty():
		return
	var s: AudioStream
	if e.has("files"):
		var l: Array = e.files + e.get("hiss", [])
		var y := AudioStreamSynchronized.new()
		y.stream_count = l.size()
		for i in l.size():
			y.set_sync_stream(i, _adv_loop(_stream(str(l[i]), ADV_DIR), e))
		_adv_fm = y
		_fm_mix()
		s = y
	else:
		s = _adv_loop(_stream(str(e.file), e.get("dir", ADV_DIR)), e)
	if s == null:
		return
	_adv_last = adv_playing
	_adv.stream = s
	_adv.play()


func _adv_loop(s: AudioStream, e: Dictionary) -> AudioStream:
	## the stream going back to its loop's start
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = e.loop != null
		(s as AudioStreamOggVorbis).loop_offset = float(e.loop) if e.loop != null else 0.0
	elif s is AudioStreamWAV and e.loop != null:
		var wv := s as AudioStreamWAV
		wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wv.loop_begin = int(float(e.loop) * wv.mix_rate)
		wv.loop_end = int(float(e.seconds) * wv.mix_rate)
	return s


func cues(kind := "") -> Array:
	## the log's cues of a kind ("music", "se", "wave", "stop"), or all
	return log.filter(func(c): return kind == "" or c[0] == kind)

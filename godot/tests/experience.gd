extends SceneTree
## The experience won in battle (Pd2World.grow, RULES 2) in the game's own worlds: Plus Dash's two
## campaigns as Mission.build makes them, Advanced's three parts as the battle takes them. For each
## ability of the first pilot with a record: single gains until the level rises (the counter back at 0,
## as many gains as the information window's "to go"), the cap, a pilot without the skill; then the
## battle's image saved and loaded: the levels and counters are there.
## godot --headless --path engine/godot -s tests/experience.gd

var ok := true
const ABILITIES := ["AP", "ATTACK", "AA", "CC", "DEF"]


func want(c: bool, t: String) -> void:
	if not c:
		print("  BAD ", t)
	ok = ok and c


func to_go(w: Pd2World, c: int, k: int) -> int:
	if w.pc98:
		return Turn._info_rank_pc98(w, c, 9 + k, k)
	return Debrief.grow_threshold(w, k, w.cb(c, 9 + k)) - w.mem8(Debrief.EXP_ADDR + 13 * w.cb(c, 15) + k)


func pilots(name: String, w: Pd2World) -> void:
	want(w.grow_live, name + ": the gains are given")
	var u := -1
	for k in 64:
		var c := w.sb(k, 0xB)
		if c >= 0 and c < 64 and Pd2World.s8(w.cb(c, 15)) >= 0:
			u = k
			break
	if u == -1:
		want(false, name + ": no pilot with a record")
		return
	var c := w.sb(u, 0xB)
	var told := []
	for k in 5:
		w.crew[16 * c + 9 + k] = 25 if k == 0 else 3
		w.mem_write(Debrief.EXP_ADDR + 13 * w.cb(c, 15) + k, 7)
		var n := to_go(w, c, k)
		var lv := w.cb(c, 9 + k)
		var got := 0
		while w.cb(c, 9 + k) == lv and got < 300:
			w.grow(u, ABILITIES[k], 1)
			got += 1
		want(got == n and w.cb(c, 9 + k) == lv + 1 and w.mem8(Debrief.EXP_ADDR + 13 * w.cb(c, 15) + k) == 0,
				"%s %s: %d gains, %d were to go, level %d -> %d" % [name, ABILITIES[k], got, n, lv, w.cb(c, 9 + k)])
		told.append("%s %d" % [ABILITIES[k], got])
		w.grow(u, ABILITIES[k], 5)
	var keep := w.cb(c, 10)
	w.crew[16 * c + 10] = 10
	for i in 300:
		w.grow(u, "ATTACK", 5)
	want(w.cb(c, 10) == 10, name + ": the cap")
	w.crew[16 * c + 10] = keep
	w.mem_write(Debrief.EXP_ADDR + 13 * w.cb(c, 15) + 1, 5)
	w.crew[16 * c + 12] = 0xFF
	w.grow(u, "CC", 1)
	want(w.cb(c, 12) == 0xFF and w.fault == "", "%s: without the skill, fault '%s'" % [name, w.fault])
	var crew := w.crew.duplicate()
	var recs := w.exp0 + w.combat
	if w.pc98:
		var ds := PackedByteArray()
		ds.resize(0x10000)
		Brief3.tactics_image_put(w, ds)
		w.crew.fill(0)
		w.exp0.fill(0)
		w.combat.fill(0)
		Brief3.tactics_image_get(w, ds)
	else:
		var img := Debrief.save_image(w)
		w.crew.fill(0)
		w.exp0.fill(0)
		w.combat.fill(0)
		Debrief.load_image(w, img)
	want(w.crew == crew and w.exp0 + w.combat == recs, name + ": saved and loaded")
	print("  %s: pilot %d, gains for a level: %s" % [name, c, ", ".join(told)])


func _init() -> void:
	await process_frame
	var gd = root.get_node("GameData")
	for camp in ["pd2", "dash"]:
		pilots(camp, Mission.build(gd.tables(camp), gd.mission(camp, 0), camp, gd.save_image(camp)))
	for part in [1, 2, 3]:
		var bw: Pd2World = gd.adv_brief3_world(part, 1)
		if bw == null:
			want(false, "adv%d: no import" % part)
			continue
		ProbeSortie.landed(bw)
		var b = load("res://ui/battle.tscn").instantiate()
		b.campaign = "adv%d" % part
		b.carry = {"adv_world": bw}
		root.add_child(b)
		await process_frame
		b.adv_loop = false
		b._adv_to_tactics(0)
		pilots("adv%d" % part, b.adv_tactics_w)
		b.queue_free()
		await process_frame
	print("experience: %s" % ("ok" if ok else "FAILED"))
	quit(0 if ok else 1)

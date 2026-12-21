class_name ProbeSortie
extends RefCounted
## The Advanced probes' stand-in for a sortie (part 3, mission 1): a new campaign's world
## has no player unit in the battle, so the mission's turn hook ends it at once (the
## approach, ovseg 18 0x4856, finds no group: 0x82). Here the approach is marked flown
## (block +0x4E bit 0) and the player's first four DoLLS stand landed on the map near
## (34, 30), in play (+0 bits 2-3), status 0, condition 100 (the briefing's world has no
## map: the battle's start rebuilds the occupancy, ovseg 2 0x99D).


static func landed(w: Pd2World) -> void:
	w.ds[0x4E] |= 1
	var spots := [Vector2i(34, 30), Vector2i(35, 30), Vector2i(34, 31), Vector2i(35, 31)]
	var i := 0
	for k in 40:
		if i == spots.size():
			break
		if w.ub(k, 0xB) == 0xFF:
			continue
		var p: Vector2i = spots[i]
		w.units[Pd2World.UNIT * k] = (w.ub(k, 0) | 0xC) & 0xFE
		w.units[Pd2World.UNIT * k + 0xD] = 100
		w.units[Pd2World.UNIT * k + 9] = p.x
		w.units[Pd2World.UNIT * k + 10] = p.y
		w.units[Pd2World.UNIT * k + 0x36] = 0
		i += 1

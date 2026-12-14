class_name AiTurnHooks
extends AiHooks
## What a behaviour leaves to the game, with the real reload, shots, steps and unit
## removal (rules.AiTurnHooks). Melee, reactions and mine blasts stay hooks.

var w: Pd2World
var easy := false
var follow := false             # option DS:0x551D29 bit 3: the view follows the computer's units
var rng: Pd2Random
var b10_words: Variant = null    # PC-98: the words order 10 left ([bp-8], [bp-0xA]), for the next


func _init(w_: Pd2World, easy_ := false, rng_: Pd2Random = null) -> void:
	w = w_
	easy = easy_
	rng = rng_


## ENEMY THINK's bar (display): 0x42B2A0 resets it, ai_progress (0x42B360) adds a pixel.
func progress_reset() -> void:
	pass


func progress() -> void:
	pass


## PC-98 order 10's entry: the [bp-8] / [bp-0xA] words it reads (tests log them).
func b10_entry(_k: int, _words: Array) -> void:
	pass


func reload(u: int) -> int:
	return Ai.ai_reload(w, u)


func fire(u: int, slot: int, x: int, y: int) -> int:
	return Action.ai_fire(w, rng, u, slot, x, y, self, easy)


func step(kind: String, x: int, y: int, movemode: int, mm: Move.MoveMap, u := -1) -> int:
	if kind == "walk":
		return Action.ai_walk(w, rng, u, x, y, movemode, mm, self, easy)
	return Action.ai_path(w, rng, u, x, y, movemode, mm, self, easy)


func destroy(k: int) -> void:             # 0x480140 (Action.destroy, emulated)
	Action.destroy(w, k)

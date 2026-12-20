class_name AiHooks
extends RefCounted
## What the rules leave to the game (rules.py AiHooks, EngageHooks, SearchHooks,
## FireHooks, StepHooks in one): steps, melee, unit removal, shots, reloading, reaction
## fire, mine blasts, the player's intercept prompt. The defaults do nothing.


func step(kind: String, x: int, y: int, movemode: int, mm: Move.MoveMap, u := -1) -> int:
	return 0


func melee(u: int, o: int) -> int:        # 0x424490
	return 4


func destroy(k: int) -> void:             # 0x480140
	pass


func fire(u: int, slot: int, x: int, y: int) -> int:   # 0x415D50
	return 0


func reload(u: int) -> int:               # 0x42D140
	return 0


func react(u: int) -> int:                # 0x472410 / 0x472920
	return 0


## The PC-98 reaction loop's flag (ovseg 0 0x163D's third argument) at react's caller: 0 a step
## (ovseg 0 0x21FC), 1 a shot (ovseg 5 0x1E5A) or a search (ovseg 11 0xE74); set around the call.
var react_flag := 0


## The attacks' animations play (option DS:0x551D29 bit 0x10 clear, the map window up).
var anims := false

## The record's kind and the shooter's hex for the drawing ([kind, x, y]; set by the shots)
var anim_rec: Array = []


## An animation player's frame i at (x, y), its jitter dy rows / dx x 8 px: waits and shows
## it; true when a click skipped it there (rules.FireHooks.anim_frame).
func anim_frame(player: int, x: int, y: int, i: int, dy: int, dx: int) -> bool:
	return false


func mine_blast(x: int, y: int) -> void:
	pass


## Display only (rules.StepHooks.shown): after a step of a player's unit or a spotted
## computer one, the map shows it, scrolls to u when its hex is outside the map window
## (0x472390 -> scroll_to) and waits 0x21 ms (ui_wait).
func shown(u: int) -> void:
	pass


## Display only: option 8 in an alert, ai_turn's scroll_to before each unit's orders.
func view_to(x: int, y: int) -> void:
	pass


## The player's phase (w.phase 0): "mine found!" (0x1A6), in careful mode before any question.
func mine_found(u: int) -> void:
	pass


## The player's phase: clear the mine found? (msg 0x1A3 on a step, 0x1C9 on a path)
func mine_clear(u: int, msg := 0x1A3) -> bool:
	return false


## Destroy the mine by shooting? (0x1A4): null to decline, or the weapon picker's answers
## (mode 3) ending with a slot 0-3 or -2 (no magazine swaps).
func mine_shoot(u: int) -> Variant:
	return null


# PC-98 (TACTICS3 ovseg 0 0x1AF3 / 0x1DDD / 0x21FC; rules.StepHooks), the player's phase:

## res 5AC:5F5 on MES mes (0x1B9, 0x1A5)
func note(mes: int) -> void:
	pass


## res 5AC:492 on MES 0x1A4: 1 yes
func mine_shoot_ask(u: int) -> int:
	return 0


## ovseg 6 0x0 (u, 3, 0): a slot 0-3, an item 4+ (k - 4), -2
func pick(u: int) -> int:
	return -2


## ovseg 7 0xDFE (u, i, &ap, 1): [kind, ap]; kind -2 nothing
func item_check(u: int, i: int) -> Array:
	return [-2, 0]


## ovseg 7 0x7E2 (ap): not enough AP
func short_ap(ap: int) -> void:
	pass


## ovseg 7 0x1430 (kind 0) / 0x1469 (kind 1) (u, i): the AP paid when not 0
func item_use(u: int, i: int, kind: int) -> int:
	return 0


## res 7E4:2589 (k): MES 0x1C7's window at k's hex (display)
func spotted(k: int) -> void:
	pass


## The move command's prompts, with the values the game shows: 0x1DC (move along the path?
## [the hex's AP, u's AP, the hex's cover]) and 0x1E4 (melee? [the hex's AP]).
func confirm(msg: int, args: Array) -> bool:
	return true


## melee's own prompt: use the melee weapon in pocket p?
func use_weapon(a: int, p: int) -> bool:
	return true


## the melee window's events (Melee.melee's ui, bound to the melee's a, b)
func melee_ui(_ev: Array, _a: int, _b: int) -> void:
	pass


## the melee's display afterwards (0x40EB70)
func melee_done() -> void:
	pass


## the player's "intercept?" prompt: the slot, or -1 to decline
func intercept_choice(t: int, best: int) -> int:
	return -1

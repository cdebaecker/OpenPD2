class_name Pd2Random
extends RefCounted
## The game's 16-bit generator (Pd2.exe 0x48F800; state word DS:0x50AD90).
## call(n) returns 0..n-1; n = 0xFFFF returns the raw new state. rules.Random.

var state: int
var pc98 := false       # Advanced (PC-98, TACTICS res 13A0:6, state DS:0x4911): R17


func _init(s: int = 0, pc98_ := false) -> void:
	state = s & 0xFFFF
	pc98 = pc98_


func next_raw() -> int:
	var s := state
	if pc98:
		# the same swap, ror 4 and rol 1, but the bit mixed in is bit 0 XOR bit 8 of the
		# rotated word (xor al, ah), where Plus Dash takes bit 8 alone
		var sw := ((s & 0xFF) << 8) | (s >> 8)
		var r := ((sw >> 4) | (sw << 12)) & 0xFFFF
		var b := (r ^ (r >> 8)) & 1
		state = (((sw << 1) | (sw >> 15)) & 0xFFFF) ^ b
		return state
	var eax := ((s & 0xFF) << 8) | ((s >> 8) & 0xFF)
	var esi := eax
	for i in 4:
		var ecx := (eax << 15) & 0xFFFFFFFF
		eax = (eax & 0xFFFF0000) | ((eax & 0xFFFF) >> 1)
		eax |= ecx
	var bit := (eax >> 8) & 1
	var rot := ((esi << 1) | ((esi & 0xFFFF) >> 15)) & 0xFFFFFFFF
	var out := bit ^ rot
	state = out & 0xFFFF
	return out


func roll(n: int) -> int:
	var raw := next_raw()
	var n1 := (n + 1) & 0xFFFF
	if n1 == 0:
		return raw
	var div := (n1 - 1) & 0xFFFF
	if div == 0:
		return 0
	return (raw & 0xFFFF) % div


## rng(n) & 0xFFFF: what most callers keep.
func r16(n: int) -> int:
	return roll(n) & 0xFFFF

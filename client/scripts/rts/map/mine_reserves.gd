extends RefCounted
## Class 9 initialization at 0x405760. Every record rolls independently,
## even when several deposits share a single entrance.

const SimMath := preload("res://scripts/sim/sim_math.gd")
var state: int
var fixed: bool


func _init(seed_state: int, fixed_reserve := false) -> void:
	state = seed_state & 0xffffffff
	fixed = fixed_reserve


func draw() -> int:
	# A nonzero 0x946ccd selects the largest reserve without consuming a draw.
	if fixed:
		return 10000
	var step := SimMath.rng_step(state)
	state = step.seed_state
	return [8000, 9000, 10000][int(step.value) % 3]

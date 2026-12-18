extends RefCounted
## Pure-logic integer math, MSVC-compatible RNG (CORE-R102), pacing gate (CORE-R101)
## and save header check (SAVE-R101). No Godot scene-tree dependencies.

const U32_MASK := 0xFFFFFFFF
const U16_MASK := 0xFFFF
const I32_HALF := 0x80000000
const I32_MOD := 0x100000000


static func signed32(v: int) -> int:
	var wrapped := (v + I32_HALF) & U32_MASK
	return wrapped - I32_HALF


static func u32(v: int) -> int:
	return v & U32_MASK


static func u16(v: int) -> int:
	return v & U16_MASK


static func trunc_div(v: int, d: int) -> int:
	# Truncate toward zero (matches x86 signed idiv).
	if v == 0:
		return 0
	var sign := 1 if v >= 0 else -1
	@warning_ignore("integer_division")
	return sign * (absi(v) / d)


static func rng_step(seed_state: int) -> Dictionary:
	# CORE-R102: MSVC CRT LCG.
	var next_seed := (seed_state * 214013 + 2531011) & U32_MASK
	var value := (next_seed >> 16) & 0x7FFF
	return {"seed_state": next_seed, "value": value}


static func clock_gate(previous: int, elapsed: int, pacing: int, video: bool) -> Dictionary:
	# CORE-R101: Main loop idle throttle gate.
	if pacing == 0 and not video:
		return {"allowed": true, "previous": previous}
	var diff := signed32(elapsed - previous)
	var limit := signed32(13 * (9 if video else pacing))
	var permit := diff > limit
	return {
		"allowed": permit,
		"previous": elapsed if (permit or diff < 0) else previous,
	}


static func save_header_valid(major: int, tag_matches_exactly: bool) -> bool:
	# SAVE-R101
	return major == 1 and tag_matches_exactly

extends RefCounted
## Gameplay clock 0, FUN_004687d0/FUN_004689e0. A local game with no
## networking has three integer millisecond gates. Replay calibration is a
## fourth choice for the supplied recording, independent of render rate.

const STEP := preload("res://scripts/rts/map/harvest_step.gd").STEP_SECONDS
enum Profile { RECORDING, SLOW, NORMAL, FAST }
const LABELS := ["录像", "原版慢", "原版中", "原版快"]
const GATES_MS := [24, 41, 25, 20]
var profile := Profile.RECORDING
var _elapsed_ms := 0.0
var _fraction := 0.0


func take_frame(delta: float) -> bool:
	_elapsed_ms += delta * 1000.0
	if _elapsed_ms + 0.000001 < GATES_MS[profile]:
		return false
	# Original sets the last update to 'now', even when late.
	_elapsed_ms = 0.0
	return true


func steps(delta: float) -> int:
	_fraction += delta
	var count := floori((_fraction + 0.0000001) / STEP)
	_fraction -= count * STEP
	return count

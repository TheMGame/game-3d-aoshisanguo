extends RefCounted
## One dispatch inside an independent worker's resource extraction state.
## Assumes a valid target, no cart, one cargo type and ordinary game modifiers.

const STEP_SECONDS := 0.024
const CUT_STEPS := 31


static func steps_per_item(wood: bool, level: int) -> int:
	return ceili(1000.0 / ((level + 4) * (8 if wood else 2))) + 1


static func step(resource: String, level: int, xp: int, cargo: int, capacity: int,
		remaining: int, progress: int) -> Dictionary:
	var result := {"status": "unsupported", "level": level, "xp": xp, "cargo": cargo,
			"remaining": remaining, "progress": progress, "taken": 0}
	if resource != "wood" and resource != "iron":
		return result
	var wood := resource == "wood"
	var max_source := 255 if wood else 65535
	if level < 1 or level > 5 or xp < 0 or xp > 65535 or cargo < 0 or cargo > 255 \
			or capacity < 1 or capacity > 255 or remaining < 0 or remaining > max_source \
			or progress < 0 or progress > 65535:
		return result
	if wood and cargo >= capacity:
		result.status = "return_requested"
		return result
	if remaining == 0:
		result.status = "return_requested" if wood and cargo > 0 else "target_finished"
		return result
	if progress < 1000:
		result.progress = progress + (level + 4) * (8 if wood else 2)
		result.status = "working"
		return result
	result.progress = 0
	result.remaining = remaining - 1
	result.taken = 1
	result.cargo = (cargo + 1) & 255
	if not wood and result.cargo == capacity:
		result.status = "return_requested"
		return result
	result.status = "harvested"
	result.xp = (xp + 1) & 65535
	if level < 5 and result.xp > level * 100:
		result.level = level + 1
		result.xp = 0
	return result

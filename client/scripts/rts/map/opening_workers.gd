extends RefCounted
## Candidate rules WORLD-R001 and SCENARIO-R001. Eligibility belongs to the caller.

const MISSING := Vector2i(-1, -1)


static func search_center(arch: Vector2i, office: Vector2i) -> Vector2i:
	if arch != MISSING:
		return arch + Vector2i(-8, 4)
	if office != MISSING:
		return office + Vector2i(-9, 6)
	return Vector2i.ONE


static func find_cell(size: Vector2i, center: Vector2i, eligible: Callable,
		first_radius: int = 1, last_radius: int = 20) -> Vector2i:
	for radius in range(first_radius, last_radius + 1):
		var low := (center - Vector2i.ONE * radius).clamp(Vector2i.ZERO, size - Vector2i.ONE)
		var high := (center + Vector2i.ONE * radius).clamp(Vector2i.ZERO, size - Vector2i.ONE)
		if high.x < size.x - 1:
			for y in range(low.y, high.y + 1):
				if eligible.call(Vector2i(high.x, y)):
					return Vector2i(high.x, y)
		if low.y > 0:
			for x in range(low.x, high.x + 1):
				if eligible.call(Vector2i(x, low.y)):
					return Vector2i(x, low.y)
		if low.x > 0:
			for y in range(low.y, high.y + 1):
				if eligible.call(Vector2i(low.x, y)):
					return Vector2i(low.x, y)
		if high.y < size.y - 1:
			for x in range(low.x, high.x + 1):
				if eligible.call(Vector2i(x, high.y)):
					return Vector2i(x, high.y)
	return MISSING


static func populate(active: bool, arch: Vector2i, office: Vector2i, search: Callable, create: Callable) -> void:
	if active:
		var center := search_center(arch, office)
		for attempt in 5:
			var cell: Vector2i = search.call(center)
			if cell != MISSING:
				create.call(cell)

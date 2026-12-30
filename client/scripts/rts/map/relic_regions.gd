extends RefCounted
## Map 0x12A5 contains one 0x170-byte record per navigation region. Only
## the two representative coordinates are needed by the relic placement roll.

const BLOCK := 32
const MAX_REGIONS := 256
const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]


static func centers(region: RtsRegion) -> Array[Vector2i]:
	var results: Array[Vector2i] = []
	var bounds := region.playable_cells.intersection(region.path_grid.region)
	var open: Dictionary[Vector2i, bool] = {}
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			if region.is_open(cell):
				open[cell] = true
	# Keep one mutually accessible land mass. With corner cutting disabled
	# every permitted diagonal is also reachable by cardinal steps.
	var largest: Array[Vector2i] = []
	for seed: Vector2i in open.keys():
		if open.has(seed):
			var group := _flood(open, seed, bounds)
			if group.size() > largest.size():
				largest = group
	if largest.is_empty():
		return results
	for cell in largest:
		open[cell] = true
	# 4C4B85 / 4C631A: scan 32x32 blocks from left to right, clipping
	# the last row and column. A barrier can split one block into regions
	# which are connected via another block and need separate candidates.
	for top in range(bounds.position.y, bounds.end.y, BLOCK):
		for left in range(bounds.position.x, bounds.end.x, BLOCK):
			var block := Rect2i(left, top, BLOCK, BLOCK).intersection(bounds)
			for y in range(top, block.end.y):
				for x in range(left, block.end.x):
					var seed := Vector2i(x, y)
					if not open.has(seed):
						continue
					results.append(_center(_flood(open, seed, block)))
					if results.size() == MAX_REGIONS:
						return results
	return results


static func _flood(open: Dictionary[Vector2i, bool], seed: Vector2i, bounds: Rect2i) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [seed]
	open.erase(seed)
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for step: Vector2i in DIRECTIONS:
			var next := cell + step
			if bounds.has_point(next) and open.erase(next):
				queue.append(next)
	return queue


static func _center(group: Array[Vector2i]) -> Vector2i:
	# 4C6256, 4C9FC0 and 4CAD20. The bounding-box midpoint can be in a
	# lake. Scan its middle column and keep the first longest open run.
	var lo := group[0]
	var hi := lo
	for cell in group:
		lo = lo.min(cell)
		hi = hi.max(cell)
	var x := (hi.x + lo.x) >> 1
	var column := PackedByteArray()
	column.resize(hi.y - lo.y + 1)
	for cell in group:
		if cell.x == x:
			column[cell.y - lo.y] = 1
	var length := 0
	var best := 0
	var y := 0
	for i in column.size():
		length = length + 1 if column[i] else 0
		if length > best:
			best = length
			y = lo.y + i - (length >> 1)
	return Vector2i(x, y)

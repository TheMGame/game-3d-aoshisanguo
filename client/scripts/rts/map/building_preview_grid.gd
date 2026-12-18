extends AStarGrid2D
## Adjacent grid centers may lie on opposite sides of a rotated pillar.

var closed_edges: Dictionary[Vector4i, bool] = {}


func _compute_cost(from: Vector2i, to: Vector2i) -> float:
	return INF if closed_edges.has(Vector4i(from.x, from.y, to.x, to.y)) else from.distance_to(to)


func update_entrances(profiles: Dictionary) -> void:
	closed_edges.clear()
	for entrance: RtsBuildingAccess in profiles:
		var bounds: Rect2i = profiles[entrance]
		for z in range(bounds.position.y, bounds.end.y):
			for x in range(bounds.position.x, bounds.end.x):
				var start := Vector3(x + 0.5, 0, z + 0.5)
				for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE, Vector2i(-1, 1)]:
					var end := start + Vector3(step.x, 0, step.y)
					if entrance.blocks_segment(start, end):
						closed_edges[Vector4i(x, z, x + step.x, z + step.y)] = true
						closed_edges[Vector4i(x + step.x, z + step.y, x, z)] = true


func traversable_path(start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var path := get_id_path(start, goal)
	# AStar can return an infinite-cost path if the only connection is impassable.
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		if closed_edges.has(Vector4i(a.x, a.y, b.x, b.y)):
			return []
	return path

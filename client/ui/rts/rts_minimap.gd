class_name RtsMinimap
extends Control

signal focused(index: int, point: Vector3)
signal city_clicked(index: int, double_click: bool)
signal move_requested(index: int, point: Vector3, queued: bool)

var controller: Control
var map_index := 0
var match_game: RtsMatch
var show_inactive_view := false
const CITY := preload("res://ui/assets/hud/city.png")
const ENEMY := preload("res://ui/assets/hud/enemy.png")
const CITY_MARKER_SIZE := 14.0

var _marks: Dictionary = {}
var _terrain := Node2D.new()
var _terrain_state := []
var _cities: Array[Dictionary] = []
var _view_state := []
var _outlines: Array[PackedVector2Array] = []


func _ready() -> void:
	custom_minimum_size = Vector2(152, 124)
	# Retain the terrain texture and resource dots behind the moving markers.
	_terrain.show_behind_parent = true
	_terrain.draw.connect(_draw_terrain)
	add_child(_terrain)
	for key in ["gate", "supply_camp"]:
		_marks[key] = load("res://ui/assets/minimap/%s.png" % key)


func _process(_delta: float) -> void:
	if not is_visible_in_tree() or not is_instance_valid(match_game) or map_index >= match_game.maps.size():
		return
	var map := match_game.maps[map_index]
	var state := [map, map.minimap_revision, size]
	if state != _terrain_state:
		_terrain_state = state
		_terrain.queue_redraw()
		_cities.clear()
		if map_index == 1:
			for city: Dictionary in match_game.passages.cities:
				if map.is_world_city_explored(city):
					_cities.append(city)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT and not match_game.maps.is_empty():
		focused.emit(map_index, _world(event.position))
		accept_event()
		return
	if not event is InputEventMouseButton or not event.pressed or match_game.maps.is_empty():
		return
	var bounds := match_game.maps[map_index].playable_cells
	var point := _world(event.position)
	if event.button_index == MOUSE_BUTTON_LEFT:
		var city := _city_at_marker(event.position, bounds) if map_index == 1 else -1
		if city < 0 or not event.double_click:
			focused.emit(map_index, point)
		if city >= 0:
			city_clicked.emit(city, event.double_click)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		move_requested.emit(map_index, point, event.shift_pressed)
	else:
		return
	accept_event()


func _world(at: Vector2) -> Vector3:
	var bounds := match_game.maps[map_index].playable_cells
	var cell := Vector2(bounds.position) + (at / size).clamp(Vector2.ZERO, Vector2.ONE) * Vector2(bounds.size)
	return Vector3(cell.x, 0, cell.y)


func _draw_terrain() -> void:
	var grid := Rect2(Vector2.ZERO, size)
	_terrain.draw_rect(grid, Color("#242b20"))
	if not is_instance_valid(match_game) or map_index >= match_game.maps.size():
		return
	var map := match_game.maps[map_index]
	var bounds := map.playable_cells
	_terrain.draw_texture_rect(map.overview, grid, false)
	for tree: WoodSource in map.wood_sources.get_children():
		if tree.remaining > 0 and tree.visible and map.is_explored(tree.position):
			_terrain.draw_circle(_map(tree.position, bounds), 1.9, Color("#aec4cf") if tree.resource_kind == "iron" else Color("#6e8957"))


func _draw() -> void:
	if not is_instance_valid(match_game) or map_index >= match_game.maps.size():
		return
	var map := match_game.maps[map_index]
	var bounds := map.playable_cells
	var grid := Rect2(Vector2.ZERO, size)
	for edge: Dictionary in match_game.passages.edges[map_index]:
		if edge.terrain == "road" and map.is_explored(edge.point):
			_mark("gate", _map(edge.point, bounds), Color("#cab179"), 9)
	for city in _cities:
		var icon := CITY if match_game.owns_city(city.map) else ENEMY
		_city_marker(icon, city.map, _map(city.center, bounds))
	for item in match_game.structures:
		if item.destroyed or item.map_index != map_index or not map.is_explored(item.position):
			continue
		var ink := Color("#c1a779") if item.side < 0 else match_game.faction_color(item.side)
		var p := _map(item.position, bounds)
		if item.kind == "village":
			var village_color := Color("#99855b") if item.side < 0 else match_game.faction_color(item.side)
			draw_rect(Rect2(p - Vector2(3, 2), Vector2(6, 4)), village_color)
			draw_colored_polygon(PackedVector2Array([p + Vector2(-4,-2), p + Vector2(0,-5), p + Vector2(4,-2)]), village_color.darkened(0.28))
		elif item.kind == "office":
			_city_marker(ENEMY if item.side > 0 else CITY, item.map_index, p)
		elif item.kind == "camp":
			_mark("supply_camp", p, ink, 13)
		else:
			var base := item.foundation_bounds()
			var extent := Vector2(base.size) / Vector2(bounds.size) * size
			var pos := (Vector2(base.position) - Vector2(bounds.position)) / Vector2(bounds.size) * size
			draw_rect(Rect2(pos, extent), Color(ink, 0.75 if item.is_complete() else 0.4))
			draw_rect(Rect2(pos, extent), ink, false, 1.0)
	for cell in match_game.fields.detected_traps(match_game, map_index, 0):
		var at := _map(map.cell_center(cell), bounds)
		draw_line(at - Vector2(3, 3), at + Vector2(3, 3), Color("#ff8840"), 1.5)
		draw_line(at - Vector2(3, -3), at + Vector2(3, -3), Color("#ff8840"), 1.5)
	for unit in match_game.units:
		if unit.visible and unit.alive and not unit.in_training and not unit.indoors and unit.map_index == map_index and map.is_explored(unit.position):
			draw_circle(_map(unit.position, bounds), 2.2, match_game.faction_color(unit.side) if unit.side >= 0 else Color("#c1a779"))
	draw_rect(grid, Color("#776952"), false, 1.0)
	var active := match_game.active_map == map_index
	if not active and not show_inactive_view:
		return
	var view: Rect2 = controller.play_rect() if controller != null else match_game.camera().get_viewport().get_visible_rect()
	var camera := map.get_node("CameraRig/Camera3D") as Camera3D
	var state := [map, size, view, camera.get_camera_transform(), camera.get_camera_projection(),
			camera.get_viewport().get_visible_rect(), map.building_entrances.size()]
	if state != _view_state:
		_view_state = state
		_outlines = _project_view(view, bounds)
	for polygon in _outlines:
		if active:
			draw_colored_polygon(polygon, Color("#fff4cb12"))
		draw_polyline(polygon + PackedVector2Array([polygon[0]]), Color("#fffcea") if active else Color("#b6ad22"), 1.0, true)


func _project_view(view: Rect2, bounds: Rect2i) -> Array[PackedVector2Array]:
	var corners := PackedVector2Array()
	for corner in [view.position, Vector2(view.end.x, view.position.y), view.end, Vector2(view.position.x, view.end.y)]:
		corners.append(_map(match_game.ground_point(corner, map_index), bounds))
	var minimap_bounds := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	return Geometry2D.intersect_polygons(corners, minimap_bounds)


func _city_at_marker(point: Vector2, bounds: Rect2i) -> int:
	var nearest := -1
	var limit := CITY_MARKER_SIZE * 0.65
	for city: Dictionary in match_game.passages.cities:
		if not match_game.can_view(city.map) or not match_game.maps[map_index].is_world_city_explored(city):
			continue
		var distance := _map(city.center, bounds).distance_to(point)
		if distance < limit:
			limit = distance
			nearest = city.map
	return nearest


func _city_marker(texture: Texture2D, index: int, point: Vector2) -> void:
	var color := match_game.city_color(index)
	var frame := Rect2(point - Vector2.ONE * 8.0, Vector2.ONE * 16.0)
	draw_rect(frame, Color(color.darkened(0.73), 0.93))
	draw_rect(frame, color, false, 1.0)
	_marker(texture, point, Color.WHITE, CITY_MARKER_SIZE)


func _map(position_3d: Vector3, bounds: Rect2i) -> Vector2:
	return (Vector2(position_3d.x, position_3d.z) - Vector2(bounds.position)) / Vector2(bounds.size) * size


func _mark(key: String, point: Vector2, color: Color, width: float) -> void:
	_marker(_marks[key], point, color, width)


func _marker(texture: Texture2D, point: Vector2, color: Color, width: float) -> void:
	var extent := Vector2.ONE * width
	draw_texture_rect(texture, Rect2(point - extent * 0.5, extent), false, color)

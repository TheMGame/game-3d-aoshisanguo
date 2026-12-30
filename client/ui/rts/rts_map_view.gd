class_name RtsMapView
extends Control

const WORKER_RING := preload("res://ui/assets/worker/ring.png")
const WORKER_IDLE := preload("res://ui/assets/worker/idle.png")
const WORKER_WOOD := preload("res://ui/assets/worker/wood.png")
const WORKER_IRON := preload("res://ui/assets/worker/iron.png")
const PRODUCE := {
	"grain": preload("res://ui/assets/hud/grain.png"),
	"meat": preload("res://ui/assets/hud/meat.png"),
	"food": preload("res://ui/assets/hud/food.png"),
	"wine": preload("res://ui/assets/hud/wine.png"),
}
const IDLE := preload("res://ui/assets/worker/idle_worker.png")
const ALERT := preload("res://ui/assets/hud/alert.png")
const WOOD := preload("res://ui/assets/hud/wood.png")
const IRON := preload("res://ui/assets/hud/iron.png")
const FREE_GROUND := Color("#9aebaa")
const BLOCKED_GROUND := Color("#ff7564")
const SHORTAGE := Color("#ffce63")
const GATHER_STAGES := [
	preload("res://ui/assets/hud/gather_1.png"), preload("res://ui/assets/hud/gather_2.png"),
	preload("res://ui/assets/hud/gather_3.png"), preload("res://ui/assets/hud/gather_4.png"),
	preload("res://ui/assets/hud/gather_5.png"), preload("res://ui/assets/hud/gather_6.png"),
]

var match_game: RtsMatch
var controller: Control
var cursor := Vector2.ZERO
var drag_from := Vector2.INF
var preview := ""
var clicked_world := Vector3.INF
var clicked_at := -10.0
var _ghost_node: RtsStructure
var _ghost_kind := ""
var _ghost_map := -1
var _ghost_materials: Array[StandardMaterial3D] = []
var _ghost_tint := Color.TRANSPARENT
var _placement := {}
var worker_style := false


func _process(_delta: float) -> void:
	_sync_ghost()
	queue_redraw()


func _hide_ghost() -> void:
	_placement.clear()
	if is_instance_valid(_ghost_node):
		_ghost_node.visible = false


func _sync_ghost() -> void:
	if not is_instance_valid(match_game) or match_game.maps.is_empty():
		_hide_ghost()
		return
	if preview.is_empty() or not match_game.config.buildings.has(preview) or not controller.play_rect().has_point(cursor):
		_hide_ghost()
		return
	var hovered := get_viewport().gui_get_hovered_control()
	if worker_style and hovered != null and controller.group_bar.is_ancestor_of(hovered):
		_hide_ghost()
		return
	var index := match_game.active_map
	var region := match_game.maps[index]
	if not is_instance_valid(_ghost_node) or _ghost_kind != preview or _ghost_map != index:
		if is_instance_valid(_ghost_node):
			_ghost_node.queue_free()
		_ghost_kind = preview
		_ghost_map = index
		var def: Dictionary = match_game.config.buildings[preview]
		_ghost_node = RtsStructure.new()
		_ghost_node.name = "PlacementGhost"
		_ghost_node.configure(preview, 0, index, def, true, true)
		_ghost_materials.clear()
		_ghost_tint = Color.TRANSPARENT
		for mesh: MeshInstance3D in _ghost_node.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for surface in mesh.mesh.get_surface_count():
				var original := mesh.get_active_material(surface) as BaseMaterial3D
				var ghost := RtsStructure.preview_material(original)
				mesh.set_surface_override_material(surface, ghost)
				_ghost_materials.append(ghost)
			mesh.material_override = null
		region.add_child(_ghost_node)
	var target := match_game.ground_point(cursor)
	var bounds := match_game.build_bounds(preview, index, target)
	var center := Vector2(bounds.position) + Vector2(bounds.size) * 0.5
	# Keep the fitted mesh pivot intact and use the same snapped height as the placed site.
	var anchor := region.cell_center(region.world_to_cell(target))
	_ghost_node.position = Vector3(center.x, region.ground_position(anchor).y, center.y)
	# The model, ground overlay and message share one check, including moving units.
	_placement = match_game.placement_info(preview, index, target)
	var tint := Color(1.0, 0.97, 0.87, 0.63)
	if not _placement.site_available:
		tint = Color(1.0, 0.70, 0.63, 0.47)
	elif not _placement.reason.is_empty():
		tint = Color(1.0, 0.77, 0.39, 0.54)
	if _ghost_tint != tint:
		_ghost_tint = tint
		for ghost in _ghost_materials:
			ghost.albedo_color = tint
	_ghost_node.visible = true


func _draw() -> void:
	if not is_instance_valid(match_game) or match_game.maps.is_empty():
		return
	var cam := match_game.camera()
	var index := match_game.active_map
	var map := match_game.maps[index]
	var placing := not _placement.is_empty() and preview == _ghost_kind and index == _ghost_map
	var footprint := Rect2()
	if placing:
		var ink := FREE_GROUND
		if not _placement.reason.is_empty() and _placement.blocked.is_empty():
			ink = SHORTAGE if _placement.site_available else BLOCKED_GROUND
		footprint = _draw_areas(cam, _placement.areas, ink, 0.08, true, _placement.blocked)
	for item in match_game.structures:
		if item.destroyed or item.map_index != index or not item.visible:
			continue
		if item.side != 0 and not map.can_see(item.position):
			continue
		var offset := Vector3.UP * float(item.data.height)
		var point := cam.unproject_position(item.position + offset)
		if not get_rect().has_point(point):
			continue
		var ratio := item.health / float(item.data.hp)
		var color := Color("#db8a77") if item.side > 0 else Color("#8baa78")
		if not item.is_complete():
			ratio = item.progress
			color = Color("#d8ab61")
		elif item.capture > 0:
			ratio = item.capture / float(match_game.config.capture_seconds)
			color = Color("#e9cb85")
		if item == controller.selected_building and item.kind in ["office", "farm"] and item.is_complete():
			continue
		if not worker_style and (ratio < 1.0 or item.side > 0 or (item == controller.selected_building and item.kind != "arch")):
			_bar(point, ratio, 42, color)
	for unit in match_game.units:
		if not unit.visible or not unit.alive or unit.in_training or unit.indoors or unit.inside_mine() or unit.map_index != index or not map.is_explored(unit.position):
			continue
		var point := cam.unproject_position(unit.mine_position() + Vector3.UP * 2.45 * unit.display_scale)
		if not get_rect().has_point(point):
			continue
		var ratio := unit.health / float(unit.data.hp)
		if worker_style and unit in controller.selected_units:
			var number: int = controller.group_bar.unit_numbers.get(unit, -1)
			if number >= 0:
				_draw_group_number(unit, cam, number)
		if worker_style and unit.kind == "worker" and unit.side == 0:
			_draw_worker(unit, cam, point, ratio)
			continue
		if unit in controller.selected_units:
			var feet := cam.unproject_position(unit.position)
			if worker_style:
				var scale_ui := minf(size.x / 800.0, size.y / 600.0)
				var base := Rect2(feet + Vector2(-15, 15) * scale_ui, Vector2(30, 4) * scale_ui)
				draw_rect(base, Color.BLACK)
				var meter := base.grow(-scale_ui * 0.7)
				meter.size.x *= ratio
				draw_rect(meter, Color("#008511"))
				if unit.kind == "general" and unit.mana_limit() > 0:
					meter.size.x = (base.size.x - scale_ui * 1.4) * unit.magic.mana / float(unit.mana_limit())
					draw_rect(Rect2(base.position + Vector2.DOWN * base.size.y, base.size), Color.BLACK)
					draw_rect(Rect2(meter.position + Vector2.DOWN * base.size.y, meter.size), Color("#2872bb"))
			else:
				_bar(feet + Vector2(0, 9), ratio, 27, Color("#74a258"))
		elif unit.side > 0 or ratio < 1.0:
			_bar(point, ratio, 21, Color("#d27761") if unit.side > 0 else Color("#9ebc7a"))
		if unit.magic.locked() or unit.magic.anchored() or unit.magic.controlled() or unit.magic.effects.has(27):
			const Art := preload("res://ui/rts/command_emblems.gd")
			var mark := 27
			for id in [40, 26, 37, 14, 17, 31, 39]:
				if unit.magic.effects.has(id):
					mark = id
					break
			var tone := "jade" if mark in [37, 39] else ("indigo" if mark == 40 else "red")
			var icon := Art.texture(Art.SKILL_ICON[mark], tone)
			draw_texture_rect(icon, Rect2(point - Vector2(10, 28), Vector2(20, 20)), false)
		elif unit.side == 0:
			_draw_unit_status(unit, point - Vector2(0, 7))
	var source: WoodSource = controller.selected_resource
	if is_instance_valid(source):
		var at := cam.unproject_position(source.position)
		_draw_brackets(Rect2(at - Vector2(20, 10), Vector2(40, 20)), Color("#efc682"))
	if index == RtsMatch.CityConnections.FIELD:
		_draw_cities(cam, map)
	if worker_style and index != RtsMatch.CityConnections.FIELD:
		if controller.prop_id == controller.GATE_ID:
			_draw_gate(cam, index)
		_draw_siege(cam, index)
	for edge: Dictionary in match_game.passages.edges[index]:
		if worker_style:
			continue
		var point := map.surface_position(edge.point) + Vector3.UP * 0.45
		if not map.is_explored(point):
			continue
		var at := cam.unproject_position(point)
		if not get_rect().has_point(at):
			continue
		var color := Color("#dfbb76")
		if edge.terrain == "river":
			color = Color("#9fc7d3")
		elif edge.terrain == "mountain":
			color = Color("#c3b3a0")
		draw_circle(at, 9, Color("#202722"))
		draw_arc(at, 8, 0, TAU, 18, color, 1.5, true)
		draw_string(get_theme_default_font(), at + Vector2(14, 5), edge.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
	var selected: RtsStructure = controller.selected_building
	if selected != null and selected.map_index == index:
		if worker_style and selected.kind == "farm" and "selected_plot" in controller and not controller.selected_plot.is_empty():
			var plot: Dictionary = controller.selected_plot
			if plot in selected.plots:
				var target: Vector3 = plot.base.global_position + Vector3.UP * 0.25 if plot.job == "grain" else plot.yard.selection_point()
				var center := cam.unproject_position(target)
				var width := clampf(size.y / cam.size * 4.0, 48, 144)
				var extent := Vector2(width, width * 0.6)
				_draw_brackets(Rect2(center - extent * 0.5, extent), Color("#d8b946"))
		elif worker_style or (selected.kind in ["arch", "office", "farm"] and selected.is_complete()):
			var center := cam.unproject_position(selected.position + Vector3.UP * float(selected.data.height) * 0.55)
			var width := clampf(size.y / cam.size * 4.0, 48, 144)
			var extent := Vector2(width, width * 0.6)
			var box := Rect2(center - extent * 0.5, extent)
			_draw_brackets(box, Color("#d8b946") if selected.kind == "arch" else Color.WHITE)
			if selected.kind != "arch":
				var value := selected.health / float(selected.data.hp) if selected.is_complete() else selected.progress
				_bar(Vector2(center.x, box.position.y - 2), value, width * 0.3, Color("#31a337"))
		elif not selected.areas.is_empty():
			_draw_areas(cam, selected.areas, match_game.team_color, 0.06)
		if selected.rally.is_finite():
			var target := selected.rally_target
			if (is_instance_valid(target) and ((target is WoodSource and target.remaining > 0)
					or (target is RtsStructure and target.is_complete()))):
				var at := cam.unproject_position(target.position)
				var width := clampf(size.y / cam.size * (3.5 if target is RtsStructure else 1.6), 42, 144)
				_draw_brackets(Rect2(at - Vector2(width * 0.5, width * 0.25), Vector2(width, width * 0.5)), Color("#3454f0"))
			else:
				_draw_rally_flag(cam, selected.rally)
	if drag_from.is_finite():
		var marquee := Rect2(drag_from, cursor - drag_from).abs()
		draw_rect(marquee, Color(1, 0.9, 0.7, 0.11))
		draw_rect(marquee, Color("#efcd8a"), false, 1.5)
	var age := match_game.elapsed - clicked_at
	if clicked_world.is_finite() and age < 0.6:
		var point := cam.unproject_position(clicked_world)
		var opacity := 1.0 - age / 0.6
		draw_arc(point, 5 + age * 20.0, 0, TAU, 24, Color(0.98, 0.81, 0.54, opacity), 2.0, true)
	if placing and not _placement.reason.is_empty():
		_draw_placement_warning(footprint)


func _draw_worker(unit: RtsUnit, cam: Camera3D, head: Vector2, ratio: float) -> void:
	var feet := cam.unproject_position(unit.mine_position())
	var factor := minf(size.x / 800.0, size.y / 600.0)
	var width := clampf(size.y / cam.size * 0.9, 19.0 * factor, 30.0 * factor)
	var selected: bool = unit in controller.selected_units
	if selected:
		var extent := Vector2(width, width * 0.53)
		draw_texture_rect(WORKER_RING, Rect2(feet - extent * 0.5, extent), false)
	if selected or ratio < 1.0:
		var bar := Rect2(feet + Vector2(-width * 0.5, width * 0.55), Vector2(width, 4.0 * factor))
		draw_rect(bar, Color.BLACK)
		bar = bar.grow(-maxf(1.0, factor * 0.8))
		bar.size.x *= clampf(ratio, 0.0, 1.0)
		draw_rect(bar, Color("#008511"))
	var icon: Texture2D
	if unit.hungry:
		icon = ALERT
	elif unit.cargo_material > 0:
		if unit.material_kind in ["wood", "iron"]:
			icon = WORKER_IRON if unit.material_kind == "iron" else WORKER_WOOD
		else:
			icon = PRODUCE.get(unit.material_kind)
	elif not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.GATHER:
		icon = WORKER_IRON if unit.orders[0].option == "iron" else WORKER_WOOD
	elif unit.assigned != null and unit.assigned.kind == "farm" and not unit.resting:
		var job: String = unit.assigned.reserved_jobs.get(unit, "")
		icon = preload("res://ui/assets/opening/meat.png") if job == "meat" else PRODUCE.get(job)
	elif match_game.is_idle(unit) and (not selected or not preview.is_empty()):
		icon = WORKER_IDLE
	if icon != null:
		var side := 15.0 * factor
		if icon.get_width() >= 40:
			draw_circle(head - Vector2(0, side * 0.5), side * 0.56, Color("#fffbed"))
			head.y -= side * 0.14
			side *= 0.72
		draw_texture_rect(icon, Rect2(head - Vector2(side * 0.5, side), Vector2.ONE * side), false)


func _draw_group_number(unit: RtsUnit, cam: Camera3D, number: int) -> void:
	var factor := minf(size.x / 800.0, size.y / 600.0)
	var width := clampf(size.y / cam.size * 0.9, 19.0 * factor, 30.0 * factor)
	var label := cam.unproject_position(unit.mine_position()) + Vector2(width * 0.82, width * 0.37)
	# Keep the group number off the next unit's face in a tight formation.
	for other: RtsUnit in controller.selected_units:
		if other == unit or other.map_index != unit.map_index or other.inside_mine():
			continue
		var offset := cam.unproject_position(other.mine_position()) - label
		if absf(offset.x) < width * 0.4 and offset.y > -width * 0.45 and offset.y < width * 1.2:
			return
	draw_string(get_theme_default_font(), label, str(number), HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(12 * factor), Color.WHITE)


func _draw_unit_status(unit: RtsUnit, at: Vector2) -> void:
	var icon: Texture2D
	if unit.hungry:
		icon = ALERT
	elif match_game.is_idle(unit):
		icon = IDLE
	elif unit.cargo_material > 0:
		icon = PRODUCE.get(unit.material_kind, IRON if unit.material_kind == "iron" else WOOD)
	elif unit.work_time > 0 and not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.GATHER:
		var progress := unit.work_time / 1000.0
		var frame := clampi(int(progress * GATHER_STAGES.size()), 0, GATHER_STAGES.size() - 1)
		icon = GATHER_STAGES[frame]
	if icon == null:
		return
	draw_circle(at, 10, Color("#423021"), true, -1.0, true)
	draw_circle(at, 9, Color("#dbc8a2"), true, -1.0, true)
	draw_texture_rect(icon, Rect2(at - Vector2.ONE * 8, Vector2.ONE * 16), false)


func _screen_box(cam: Camera3D, bounds: AABB, frame := Transform3D.IDENTITY) -> Rect2:
	var box := Rect2(cam.unproject_position(frame * bounds.position), Vector2.ZERO)
	for i in 8:
		box = box.expand(cam.unproject_position(frame * bounds.get_endpoint(i)))
	return box


func _draw_gate(cam: Camera3D, index: int) -> void:
	var gate = match_game.city_gate(index)
	if gate == null:
		return
	# Project the aperture from the hinges to the grille. It stays put while the leaves swing.
	var hinge := Vector3(gate.left_door.position.x, 0, gate.left_door.position.z)
	var corner := Vector3(gate.right_door.position.x, gate.left_door.get_aabb().end.y, gate.portcullis.position.z)
	var box := _screen_box(cam, AABB(hinge, corner - hinge), gate.global_transform)
	box = box.grow(5).intersection(controller.play_rect().grow(-9))
	if box.size.x >= 18 and box.size.y >= 18:
		_draw_brackets(box, Color("#d8b946"))
		if gate.side == 0 and gate.health < gate.MAX_HEALTH:
			_bar(Vector2(box.get_center().x, box.position.y - 7), gate.health / float(gate.MAX_HEALTH),
					minf(box.size.x * 0.7, 112), Color("#31a337"))
	if gate.side == 0 and gate.rally.is_finite():
		_draw_rally_flag(cam, gate.rally)


func _draw_siege(cam: Camera3D, index: int) -> void:
	var gate = match_game.city_gate(index)
	if gate == null or gate.side <= 0 or not match_game.maps[index].can_see(gate.global_position):
		return
	var at := cam.unproject_position(gate.to_global(Vector3(-0.08, 5.3, 2.2)))
	if not controller.play_rect().has_point(at):
		return
	var factor := minf(size.x / 800.0, size.y / 600.0)
	var width := 108.0 * factor
	var label := "城门已攻破" if gate.broken else "城门 %d/%d" % [gate.health, gate.MAX_HEALTH]
	var start := at - Vector2(width * 0.5, 4 * factor)
	var font := get_theme_default_font()
	var pixels := roundi(12 * factor)
	draw_string_outline(font, start, label, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, 3, Color.BLACK)
	draw_string(font, start, label, HORIZONTAL_ALIGNMENT_CENTER, width, pixels, match_game.city_color(index).lightened(0.24))
	if not gate.broken:
		_bar(at, gate.health / float(gate.MAX_HEALTH), width, Color("#d27761"))


func _draw_cities(cam: Camera3D, field: Node3D) -> void:
	var factor := minf(size.x / 800.0, size.y / 600.0)
	var font := get_theme_default_font()
	var pixels := roundi(13 * factor)
	for city: Dictionary in match_game.passages.cities:
		var marker: Node3D = field.city_markers.get(city.map)
		if marker == null:
			continue
		if controller.selected_city == city.map:
			var box := _screen_box(cam, field.world_city_bounds(city))
			if get_rect().intersects(box):
				_draw_brackets(box, match_game.city_color(city.map))
		if not worker_style:
			continue
		var at := cam.unproject_position(marker.position + Vector3.UP * 6.8)
		if not controller.play_rect().has_point(at) or not match_game.city_discovered(city.map):
			continue
		var start := at - Vector2(48 * factor, 0)
		draw_string_outline(font, start, city.label, HORIZONTAL_ALIGNMENT_CENTER, 96 * factor, pixels, 4, Color.BLACK)
		draw_string(font, start, city.label, HORIZONTAL_ALIGNMENT_CENTER, 96 * factor, pixels, match_game.city_color(city.map).lightened(0.24))


func _draw_brackets(rect: Rect2, color: Color) -> void:
	var center := rect.get_center()
	var length := Vector2(clampf(rect.size.x * 0.18, 7.0, 22.0), clampf(rect.size.y * 0.25, 5.0, 20.0))
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point: Vector2 = center + corner * rect.size * 0.5
		draw_polyline(PackedVector2Array([
			point - Vector2(length.x * corner.x, 0), point, point - Vector2(0, length.y * corner.y)
		]), color, 2.0, true)


func _draw_rally_flag(cam: Camera3D, position_3d: Vector3) -> void:
	var at := cam.unproject_position(position_3d)
	if not get_rect().has_point(at):
		return
	var scale_ui := clampf(size.y / 600.0, 0.8, 2.5)
	draw_set_transform(at, 0, Vector2.ONE * scale_ui)
	var gold := Color("#e1b647")
	var top := Vector2(0, -46)
	var bronze := Color("#633917")
	var red := Color("#b61d14")
	draw_line(Vector2.ZERO, Vector2(13, 6), Color(0.1, 0.06, 0.0, 0.35), 4, true)
	for i in 4:
		var axis := Vector2.from_angle(i * PI * 0.5)
		var wing := axis.orthogonal() * 3
		var tip := axis * 12
		var base := axis * 3
		draw_colored_polygon(PackedVector2Array([tip, base + wing, base - wing]), gold)
	draw_arc(Vector2.ZERO, 6, 0, TAU, 16, gold, 1, true)
	draw_line(Vector2.ZERO, top, bronze, 2.5)
	draw_line(Vector2.ZERO, top, gold, 1)
	draw_circle(top, 2, gold)
	draw_line(top + Vector2(-10, 4), top + Vector2(10, 4), bronze, 3)
	draw_line(top + Vector2(-10, 3), top + Vector2(10, 3), gold, 1)
	var cloth := Rect2(top + Vector2(-8, 5), Vector2(16, 23))
	draw_rect(cloth, bronze)
	draw_rect(cloth.grow(-1), Color("#ffe4a1"))
	for i in 6:
		var start := cloth.position + Vector2(2 + i * 2.4, 22)
		draw_line(start, start + Vector2(0, 3), red, 1.5)
	var emblem := cloth.get_center() - Vector2(0, 3)
	for i in 4:
		var axis := Vector2.from_angle((i + 0.5) * PI * 0.5)
		var wing := axis.orthogonal() * 2
		var base := emblem + axis * 5
		draw_colored_polygon(PackedVector2Array([emblem, base + wing, base - wing]), red)
		draw_line(base, emblem + axis * 7, red, 1.5, true)
	draw_set_transform(Vector2.ZERO)


func _draw_placement_warning(footprint: Rect2) -> void:
	var reason: String = _placement.reason
	var warning := SHORTAGE if _placement.site_available else BLOCKED_GROUND
	# Prefer a clear side of the footprint, away from the cursor and the HUD.
	var factor := clampf(minf(size.x / 800.0, size.y / 600.0), 1.0, 2.5)
	var font := get_theme_default_font()
	var px := maxi(14, roundi(12 * factor))
	var pad := Vector2(8, 4) * factor
	var play: Rect2 = controller.play_rect().grow(-pad.x)
	var extent := font.get_string_size(reason, HORIZONTAL_ALIGNMENT_LEFT, -1, px) + pad * 2
	var pos := Vector2(maxf(footprint.end.x, cursor.x + 30 * factor) + pad.x, footprint.end.y - extent.y / 2)
	if pos.x + extent.x > play.end.x:
		pos.x = footprint.position.x - extent.x - pad.x
	if pos.x < play.position.x:
		pos = Vector2(footprint.get_center().x - extent.x / 2, footprint.end.y + pad.x)
	pos = pos.clamp(play.position, play.end - extent).round()
	draw_rect(Rect2(pos, extent), Color("#241911ed"))
	draw_rect(Rect2(pos, extent), warning.darkened(0.2), false, 1.0)
	draw_string(font, pos + pad + Vector2.DOWN * font.get_ascent(px), reason,
			HORIZONTAL_ALIGNMENT_LEFT, -1, px, warning.lightened(0.42))


func _draw_areas(cam: Camera3D, areas: Array[Rect2i], ink: Color, opacity: float,
		grid := false, blocked: Dictionary = {}) -> Rect2:
	var region := match_game.maps[match_game.active_map]
	var marked := {}
	for area in areas:
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				marked[Vector2i(x, y)] = true
	var points := {}
	var bounds := Rect2(cursor, Vector2.ZERO)
	var offsets := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.ONE, Vector2i.DOWN]
	var neighbors := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
	for cell: Vector2i in marked:
		var quad := PackedVector2Array()
		for offset: Vector2i in offsets:
			var at := cell + offset
			if not points.has(at):
				points[at] = cam.unproject_position(region.ground_position(Vector3(at.x, 0, at.y)))
				bounds = bounds.expand(points[at])
			quad.append(points[at])
		var conflict := blocked.has(cell)
		var color := BLOCKED_GROUND if conflict else ink
		draw_primitive(quad, PackedColorArray([Color(color, 0.38 if conflict else opacity)]), PackedVector2Array())
		if conflict:
			draw_line(quad[3].lerp(quad[1], 0.2), quad[1].lerp(quad[3], 0.2), color, 1.5, true)
		for i in 4:
			var next: Vector2i = cell + neighbors[i]
			if not marked.has(next) or (conflict and not blocked.has(next)):
				draw_line(quad[i], quad[(i + 1) % 4], color, 2.0, true)
			elif grid and i < 2 and conflict == blocked.has(next):
				draw_line(quad[i], quad[i + 1], Color(color, 0.50 if conflict else 0.24), 1.0, true)
	return bounds


func _bar(at: Vector2, ratio: float, width: float, color: Color) -> void:
	var rect := Rect2(at - Vector2(width * 0.5, 0), Vector2(width, 4))
	draw_rect(rect.grow(1), Color("#1a1b16"))
	rect.size.x *= clampf(ratio, 0.0, 1.0)
	draw_rect(rect, color)

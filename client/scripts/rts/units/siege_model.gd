extends "res://scripts/rts/units/ship_model.gd"
## The base shares the ballista running gear. Moving parts pivot in local space.
const Parts := preload("res://scripts/rts/units/ballista_parts.gd")
var tent: MeshInstance3D
var arm: MeshInstance3D
var payload: MeshInstance3D
var wheels: Array[MeshInstance3D] = []
var previous := Vector3.INF


func assemble(kind: String, color: Color) -> void:
	Parts.place(self, "Chassis")
	for z in [-0.54, 0.54]:
		for x in [-0.468, 0.468]:
			wheels.append(Parts.place(self, "Wheel", Vector3(x, Parts.WHEEL_RADIUS, z)))
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = color
	Parts.place(self, "Livery").material_override = cloth
	_begin()
	_box(Vector3(0, 0.82, 0), Vector3(0.87, 0.14, 1.65), TIMBER)
	match kind:
		"catapult", "thunder_cart":
			for x: float in [-0.35, 0.35]:
				_box(Vector3(x, 1.18, 0), Vector3(0.14, 0.76, 0.24), DECK)
				_box(Vector3(x, 1.48, 0), Vector3(0.18, 0.12, 0.28), BRASS)
			_finish()
			_begin()
			_box(Vector3.ZERO, Vector3(0.96, 0.13, 0.15), TILE)
			_box(Vector3(0, 0, -0.46), Vector3(0.14, 0.16, 2.0), DECK)
			_box(Vector3(0, 0, 0.51), Vector3(0.43, 0.52, 0.29), TILE)
			_box(Vector3(0, 0, -1.38), Vector3(0.47, 0.16, 0.42), TIMBER)
			_box(Vector3(0, 0.2, -1.38), Vector3.ONE * 0.32, Color.ORANGE_RED if kind == "thunder_cart" else TILE)
			arm = _finish()
			arm.position.y = 1.48
			arm.rotation.x = 0.28
			if kind == "thunder_cart":
				arm.scale *= 1.22
			return
		"ladder":
			_finish()
			_begin()
			for x: float in [-0.33, 0.33]:
				_box(Vector3(x, 0, -1.4), Vector3(0.1, 0.14, 3.6), TIMBER)
			for i in 12:
				_box(Vector3(0, 0, 0.28 - i * 0.3), Vector3(0.69, 0.08, 0.09), DECK)
			arm = _finish()
			arm.position = Vector3(0, 0.96, 0.68)
			arm.rotation.x = 0.32
			return
		"supply_cart":
			_finish()
			_begin()
			for side: float in [-1, 1]:
				_box(Vector3(side * 1.18, 0.7, 0), Vector3(0.09, 1.4, 3.3), Color.BISQUE)
				_box(Vector3(side * 0.67, 1.88, 0), Vector3(1.8, 0.1, 3.65), Color.WHEAT, side * 0.68)
				_box(Vector3(side * 1.22, 1.26, 0), Vector3(0.1, 0.2, 3.48), color)
				_box(Vector3(side * 0.82, 0.68, 1.62), Vector3(0.76, 1.4, 0.09), Color.BISQUE)
			_box(Vector3(0, 0.7, -1.61), Vector3(2.34, 1.4, 0.09), Color.BISQUE)
			_box(Vector3(0, 2.45, 0), Vector3(0.14, 0.12, 3.75), TIMBER)
			_box(Vector3(0, 2.8, 1.55), Vector3(0.06, 1.04, 0.06), TIMBER)
			_box(Vector3(0.36, 3.09, 1.55), Vector3(0.72, 0.39, 0.04), color)
			tent = _finish()
			tent.hide()
			_begin()
			for i in 5:
				_box(Vector3(0, 1.09, i * 0.31 - 0.62), Vector3(0.88, 0.43, 0.29), DECK)
			for side: float in [-1, 1]:
				_box(Vector3(0.26 * side, 1.52, 0), Vector3(0.7, 0.09, 1.8), Color.BISQUE, side * 0.68)
				_box(Vector3(0.45 * side, 1.1, 0), Vector3(0.06, 0.15, 1.65), color)
		_:
			_box(Vector3(0, 1.32, 0), Vector3(0.11, 0.94, 0.11), DECK)
			_finish()
			_begin()
			if kind == "kite_cart":
				for side: float in [-1, 1]:
					_quad(Vector3(0, 0, 0.86), Vector3(1.19 * side, 0.33, -0.36),
							Vector3(0.65 * side, 0.19, -0.29), Vector3(0, 0, -0.87), color)
					_box(Vector3(0.54 * side, 0.16, -0.31), Vector3(1.2, 0.04, 0.05), BRASS, -side * 0.29)
				_box(Vector3.ZERO, Vector3(0.08, 0.1, 1.76), TIMBER)
			else:
				_box(Vector3.ZERO, Vector3(0.72, 0.89, 0.72), Color.CORAL)
				for y: float in [-0.43, 0, 0.43]:
					_box(Vector3(0, y, 0), Vector3(0.76, 0.05, 0.76), BRASS)
			payload = _finish()
			payload.position.y = 1.83
			return
	_finish()


func deploy(active: bool) -> void:
	if arm != null:
		arm.rotation.x = 1.04 if active else 0.32
		arm.scale.z = 1.85 if active else 1.0
	else:
		for part in get_children():
			part.visible = active if part == tent else not active


func throw_stone() -> void:
	var motion := create_tween()
	motion.tween_property(arm, "rotation:x", 1.96, 0.15)
	motion.tween_property(arm, "rotation:x", 0.28, 1.7)


func _process(_delta: float) -> void:
	if previous.is_finite():
		var distance := (global_position - previous).dot(global_basis.z.normalized())
		for wheel in wheels:
			wheel.rotate_x(distance / Parts.WHEEL_RADIUS)
	previous = global_position

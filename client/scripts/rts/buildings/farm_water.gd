extends RefCounted
## The exported rotor is centered on its local X axle. Keep all effects in
## model space so they inherit placement, yaw and the footprint fit.
const WATER := preload("res://assets/buildings/farm/pond.gdshader")
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
# Farm group 3 holds each of its ten poses for six game ticks.
const POSE_TIME := 6.0 * STEP
const PADDLE_TIME := 10.0 * POSE_TIME
const PADDLES := 8
const SPRAY_COUNT := 18
const RUNOFF_COUNT := 48
const BLADE_RADIUS := 1.24656 # Board centers, inside the tips of the spokes.
const BLADE_ANGLE := 0.23

var wheel: MeshInstance3D
var water := ShaderMaterial.new()
var spray := MultiMeshInstance3D.new()
var flow := 0.0
var speed := 0.0
var _time := 0.0
var _waterline: float
var _contact: float
var _rest_basis: Basis


func _init(model: Node3D) -> void:
	wheel = model.find_child("WaterWheel", true, false)
	_rest_basis = wheel.basis
	var pond := model.find_child("Pond", true, false) as MeshInstance3D
	_waterline = (pond.transform * pond.get_aabb().get_center()).y
	_contact = sqrt(maxf(0.0, BLADE_RADIUS * BLADE_RADIUS - pow(wheel.position.y - _waterline, 2)))
	water.shader = WATER
	water.set_shader_parameter("hub", Vector2(wheel.position.x, wheel.position.z))
	water.set_shader_parameter("contact", _contact)
	pond.material_override = water
	pond.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bead := SphereMesh.new()
	bead.radial_segments = 5
	bead.rings = 2
	bead.radius = 0.028
	bead.height = 0.13
	var foam := StandardMaterial3D.new()
	foam.vertex_color_use_as_albedo = true
	foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bead.material = foam
	spray.multimesh = MultiMesh.new()
	spray.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	spray.multimesh.use_colors = true
	spray.multimesh.mesh = bead
	spray.multimesh.instance_count = SPRAY_COUNT + RUNOFF_COUNT
	for i in spray.multimesh.instance_count:
		spray.multimesh.set_instance_color(i, Color("#526569").lerp(Color("#dceff3"), fposmod(i * 0.372, 1.0)).srgb_to_linear())
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spray.hide()
	model.add_child(spray)


func advance(delta: float, running: bool, empty: bool) -> void:
	speed = 1.0 if running else 0.0
	if running:
		_time = fposmod(_time + delta, PADDLES * PADDLE_TIME)
		# Set the absolute pose to avoid accumulating scale and axle drift.
		var pose := floori((_time + 0.000001) / POSE_TIME)
		wheel.basis = Basis(Vector3.RIGHT, TAU * pose / (10 * PADDLES)) * _rest_basis
	elif empty and _time > 0.0:
		wheel.basis = _rest_basis
		_time = 0.0
	flow += delta * (0.42 + speed)
	if not wheel.is_visible_in_tree():
		return
	water.set_shader_parameter("flow", flow)
	water.set_shader_parameter("strength", speed)
	spray.visible = speed > 0.0
	if not spray.visible:
		return
	for i in SPRAY_COUNT:
		var u := fposmod(flow * (1.45 + 0.09 * (i % 4)) + i * 0.618, 1.0)
		var side := 1.0 if i % 3 == 0 else -1.0
		var height := (0.18 + 0.34 * (i % 5) / 4.0) * speed
		var at := Vector3(wheel.position.x + 0.46 * sin(i * 4.1 + u), _waterline + height * 4.0 * u * (1.0 - u),
				wheel.position.z + side * (_contact + u * 0.46))
		spray.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
	_runoff()


func _runoff() -> void:
	# From the city camera the waterline is behind the eaves. Water draining
	# from the lifted boards is visible above the roof (03:15 in the clip).
	var spacing := TAU / PADDLES
	for i in RUNOFF_COUNT:
		var age := fposmod(_time / (PADDLE_TIME / 4.0) + i * 0.618, 1.0)
		var t := age * PADDLE_TIME / 4.0
		var phase := fposmod(BLADE_ANGLE + (_time - t) * spacing / PADDLE_TIME, spacing)
		var angle := phase - spacing * (1 if i % 2 == 0 else 0)
		var rim := BLADE_RADIUS + 0.039 * cos(i * 2.57)
		var along := -0.42 - 0.19 * age if i % 3 else 0.39 * sin(i * 2.37)
		var at := wheel.position + Vector3(along, cos(angle) * rim - 7.2 * t * t,
				sin(angle) * rim + (0.51 + 0.32 * sin(i * 3.72)) * t)
		var size := Vector3(1.14, 0.53 + 1.96 * age, 1.14) * (1.0 - age * age)
		spray.multimesh.set_instance_transform(SPRAY_COUNT + i, Transform3D(Basis.from_scale(size), at))

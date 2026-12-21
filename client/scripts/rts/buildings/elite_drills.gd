extends Node3D
## The two source layers depict drums, lamps and poles. The raised standards
## and weapon practice are 3D feedback for the paid recruit at the queue head.

const STATIONS := {
	"axeman": Vector3(-0.055, 0.034, 0.050),
	"gold_spearman": Vector3(-0.085, 0.034, 0.003),
	"crossbowman": Vector3(0.002, 0.034, -0.135),
}
const TARGET := Vector3(0.004, 0.034, 0.115)
const RELEASE := 15.0 / 30.0
const FLIGHT := 0.17
const PERIOD := 1.8
const SCALE := 0.072
const FLASH_OFFSET := Vector3(-0.021, 0.014, 0.022)

var running: bool:
	get: return _yard.visible
var _yard := Node3D.new()
var _role := ""
var _time := 0.0
var _soldier: CharacterModel
var _bolts: Array[MeshInstance3D] = []
var _target: Node3D
var _flash: Sprite3D
var _flags: Array[MeshInstance3D] = []
static var _standard: QuadMesh
static var _glow: GradientTexture2D


func _init() -> void:
	name = "EliteDrills"
	_yard.name = "Practice"
	_yard.hide()
	add_child(_yard)


func advance(delta: float, role: String) -> void:
	if not STATIONS.has(role) or not is_visible_in_tree():
		_yard.hide()
		_time = 0.0
		return
	if _flags.is_empty():
		_prepare()
	if _role != role:
		_equip(role)
	_yard.show()
	_time += delta
	for flag in _flags:
		flag.set_instance_shader_parameter("phase", _time + flag.position.z)
	var at := fmod(_time, PERIOD)
	var action := "attack" if at < _soldier.anim.get_animation("attack").length else "idle"
	if action != _soldier.current_action:
		_soldier.play(action)
	_soldier.anim.advance(delta)
	_soldier.anim.seek(at, true)
	# Contact poses measured on each rig. Both axe heads strike the shield.
	var age := at - 0.4
	if role == "axeman":
		age = at - (5.0 / 30.0 if at < 13.0 / 30.0 else 13.0 / 30.0)
	elif role == "crossbowman":
		age = at - RELEASE - FLIGHT
		for i in _bolts.size():
			var flight_time := at - RELEASE - i * RtsCombat.BOLT_INTERVAL
			_fly(_bolts[i], flight_time, i)
			if flight_time >= FLIGHT:
				age = flight_time - FLIGHT
	_target.rotation.x = 0.0 if age < 0.0 else 0.19 * sin(34.0 * age) * exp(-9.0 * age)
	_flash.visible = age >= 0.0 and age < 0.18
	if _flash.visible:
		_flash.modulate.a = 1.0 - age / 0.18
		_flash.scale = Vector3.ONE * (0.65 + 5.0 * age)


func _equip(role: String) -> void:
	if _soldier != null:
		_yard.remove_child(_soldier)
		_soldier.queue_free()
	_role = role
	_time = 0.0
	_soldier = CharacterModel.new()
	_yard.add_child(_soldier)
	_soldier.setup("res://assets/characters/" + role)
	_soldier.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_soldier.scale = Vector3.ONE * SCALE
	_soldier.position = STATIONS[role]
	var aim := TARGET - _soldier.position
	_soldier.rotation.y = atan2(aim.x, aim.z)
	for bolt in _bolts:
		bolt.hide()
		if role == "crossbowman":
			bolt.mesh = _soldier.props.Bolt.mesh


func _fly(bolt: MeshInstance3D, age: float, index: int) -> void:
	bolt.visible = age >= 0.0 and age < FLIGHT + 0.6
	if not bolt.visible:
		return
	var start := _soldier.transform * Vector3(-0.048, 1.378, 0.883)
	var end := TARGET + Vector3(-0.014, 0.075 + index * 0.008, -0.008)
	var t := clampf(age / FLIGHT, 0.0, 1.0)
	var tangent := (end - start + Vector3.UP * 0.016 * (1.0 - 2.0 * t)).normalized()
	# The mesh extends along local -X. Retain the bolt length at release
	# and widen its shaft for the orthographic camera.
	bolt.basis = Basis(Quaternion(Vector3.LEFT, tangent)).scaled_local(SCALE * Vector3(0.666, 1.65, 1.65))
	bolt.position = start.lerp(end, t) + Vector3.UP * 0.016 * t * (1.0 - t) - tangent * (0.031 * t)


func _prepare() -> void:
	if _standard == null:
		_standard = QuadMesh.new()
		_standard.size = Vector2(0.119, 0.080)
		_standard.center_offset = Vector3(0.0595, -0.040, 0)
		_standard.subdivide_width = 16
		_standard.subdivide_depth = 6
		var silk := ShaderMaterial.new()
		silk.shader = preload("res://scripts/rts/buildings/elite_standard.gdshader")
		_standard.material = silk
		_glow = GradientTexture2D.new()
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
		_glow.gradient = Gradient.new()
		_glow.gradient.offsets = PackedFloat32Array([0.0, 0.16, 0.35, 0.64, 1.0])
		_glow.gradient.colors = PackedColorArray([Color("fffde5"), Color("fff5bc"),
				Color("ffba51cf"), Color("ff96314a"), Color("ff7c2200")])
	for side in [-1, 1]:
		_glow_at(Vector3(-0.458, 0.200, 0.092 * side), 0.092)
		var flag := MeshInstance3D.new()
		flag.position = Vector3(-0.106, 0.428, 0.278 * side)
		flag.mesh = _standard
		flag.extra_cull_margin = 0.06
		_yard.add_child(flag)
		_flags.append(flag)
	var brass := StandardMaterial3D.new()
	brass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	brass.albedo_color = Color("fff0b2")
	for i in 3:
		var bolt := MeshInstance3D.new()
		bolt.material_override = brass
		bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_yard.add_child(bolt)
		_bolts.append(bolt)
	_target = Node3D.new()
	_target.position = TARGET
	_yard.add_child(_target)
	_make_target()
	_flash = _glow_at(TARGET + Vector3.UP * 0.08, 0.105)


func _glow_at(at: Vector3, width: float) -> Sprite3D:
	var light := Sprite3D.new()
	light.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.texture = _glow
	light.position = at + FLASH_OFFSET
	light.pixel_size = width / _glow.get_width()
	_yard.add_child(light)
	return light


func _make_target() -> void:
	var stone := BoxMesh.new()
	stone.size = Vector3(0.259, 0.034, 0.36)
	var paving := StandardMaterial3D.new()
	paving.albedo_texture = preload("res://assets/environment/terrain/gravel_albedo_height.png")
	paving.albedo_color = Color(1.18, 1.14, 1.10)
	paving.uv1_scale = Vector3(6, 6, 1)
	stone.material = paving
	var platform := MeshInstance3D.new()
	platform.mesh = stone
	platform.position = Vector3(-0.088, 0.017, -0.008)
	_yard.add_child(platform)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("834720")
	var post := CylinderMesh.new()
	post.top_radius = 0.009
	post.bottom_radius = 0.017
	post.height = 0.104
	post.radial_segments = 8
	post.material = wood
	var stand := MeshInstance3D.new()
	stand.mesh = post
	stand.position.y = 0.052
	_target.add_child(stand)
	var shield := preload("res://assets/characters/gold_spearman/shield.glb").instantiate() as Node3D
	shield.scale = Vector3.ONE * 0.119
	shield.position = Vector3(-0.015, 0.020, -0.002)
	shield.rotation_degrees.y = -106
	_target.add_child(shield)

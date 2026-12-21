extends Node3D
## One demonstration per occupied yard. All anchors are in the fitted GLB's
## local space. These models have no orders, collision, or combat projectiles.

const Props := preload("res://scripts/rts/buildings/barracks_props.gd")
const POSE := 6.0 * preload("res://scripts/rts/map/worker_clock.gd").STEP
const TROOPS := {"sword_hall": "swordsman", "spear_hall": "spearman", "bow_hall": "archer"}
const TARGETS := [Vector3(-0.213, 0.043, -0.497), Vector3(-0.113, 0.044, -0.472),
		Vector3(-0.029, 0.044, -0.413)]
const BOWL := Vector3(0.126, 0.498, -0.123)
const PERIOD := POSE * 16
const RELEASE := 0.46667
const FLIGHT := 0.27
const SPEED := 0.65

var running: bool:
	get: return _active.visible
var _hall: String
var _active := Node3D.new()
var _lamps := Node3D.new()
var _elapsed := 0.0
var _soldier: CharacterModel
var _post: Node3D
var _fire: MeshInstance3D
var _light: OmniLight3D
var _arrow: MeshInstance3D
var _chips: MultiMeshInstance3D
var _slash: MeshInstance3D
static var _blade_arc: ArrayMesh


func _init(asset: String) -> void:
	name = "BarracksDrills"
	_hall = asset
	_active.name = "Practice"
	_active.hide()
	add_child(_active)
	_lamps.name = "Lights"
	_active.add_child(_lamps)
	_post = Props.attach(self, _lamps, asset)


func advance(delta: float, count: int) -> void:
	if count <= 0 or not is_visible_in_tree():
		if running:
			_active.hide()
			_elapsed = 0.0
			if _post != null:
				_post.rotation.x = 0.0
		return
	_active.show()
	if _soldier == null:
		_prepare()
	_elapsed += delta
	var pose := floori((_elapsed + 0.000001) / POSE)
	# All three yards share the long hold and the three brighter lamp poses.
	if _elapsed == delta or pose != floori((_elapsed - delta + 0.000001) / POSE):
		var pulse := pose % 13
		var alpha := 0.77 if pulse < 10 else (1.0 if pulse == 11 else 0.88)
		for lamp: Sprite3D in _lamps.get_children():
			lamp.modulate.a = alpha
	var time := fmod(_elapsed, PERIOD)
	var shooting := _hall == "bow_hall"
	var action := "shoot" if shooting else "attack"
	var speed := SPEED
	if _hall == "sword_hall":
		# Group 5 repeats six strike poses twice, then holds for 60 ticks.
		time = fmod(_elapsed, POSE * 22)
		if time >= POSE * 6:
			time -= POSE * 6
		speed = 1.0
	var at := time * speed
	if at >= _soldier.anim.get_animation(action).length:
		action = "idle"
	if action != _soldier.current_action:
		_soldier.play(action)
	_soldier.anim.advance(delta)
	_soldier.anim.seek(at, true)
	if shooting:
		_shoot(time)
	else:
		var spear := _hall == "spear_hall"
		var since_hit := time - (0.82 if spear else 0.57) / speed
		if spear:
			var phase := (pose % 11) * POSE
			_fire.set_instance_shader_parameter("phase", phase)
			_light.light_energy = 1.25 + 0.18 * sin(12 * phase) + 0.1 * sin(23 * phase)
		else:
			_slash.visible = absf(since_hit) < 0.095
			if _slash.visible:
				_slash.transparency = absf(since_hit) / 0.095
				_slash.rotation.x = since_hit * 4.5
		_post.rotation.x = 0.0 if since_hit < 0.0 else 0.20 * sin(30 * since_hit) * exp(-7 * since_hit)
		_impact(since_hit, _post.position + Vector3.UP * (0.068 if spear else 0.087))


func _prepare() -> void:
	_soldier = CharacterModel.new()
	_active.add_child(_soldier)
	_soldier.setup("res://assets/characters/" + TROOPS[_hall])
	_soldier.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_soldier.scale = Vector3.ONE * 0.072
	_chips = MultiMeshInstance3D.new()
	_chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chips.multimesh = MultiMesh.new()
	_chips.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var flake := BoxMesh.new()
	flake.size = Vector3(0.004, 0.004, 0.018)
	flake.material = StandardMaterial3D.new()
	flake.material.albedo_color = Color("ffda7a")
	flake.material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chips.multimesh.mesh = flake
	_chips.multimesh.instance_count = 8
	_active.add_child(_chips)
	match _hall:
		"sword_hall":
			_soldier.position = Vector3(-0.075, 0.057, -0.145)
			_soldier.rotation_degrees.y = 23.0
			if _blade_arc == null:
				_blade_arc = _arc_mesh()
			_slash = MeshInstance3D.new()
			_slash.mesh = _blade_arc
			_slash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_slash.position = Vector3(-0.4, 1.32, 0.21)
			_soldier.add_child(_slash)
		"spear_hall":
			_soldier.scale = Vector3.ONE * 0.066
			_soldier.position = Vector3(0.072, 0.187, 0.163)
			_soldier.rotation_degrees.y = 78.0
			_make_brazier()
		"bow_hall":
			_soldier.position = Vector3(-0.199, 0.008, -0.113)
			var nocked := _soldier.find_child("NockedArrow", true, false) as MeshInstance3D
			_arrow = MeshInstance3D.new()
			_arrow.mesh = nocked.mesh
			_arrow.material_override = StandardMaterial3D.new()
			_arrow.material_override.albedo_color = Color("ffe6ad")
			_arrow.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_active.add_child(_arrow)


func _shoot(time: float) -> void:
	var i := floori(_elapsed / PERIOD) % TARGETS.size()
	var target: Vector3 = TARGETS[i]
	var direction := target - _soldier.position
	# The authored nock sits 0.14 character units to the left of centre.
	_soldier.rotation.y = atan2(direction.x, direction.z) + asin(0.14 * _soldier.scale.x / direction.length())
	var since_release := time - RELEASE / SPEED
	_arrow.visible = since_release >= 0.0
	if not _arrow.visible:
		_chips.hide()
		return
	var start := _soldier.transform * Vector3(-0.14, 1.36, 0.41)
	var travel := target - start
	var t := clampf(since_release / FLIGHT, 0.0, 1.0)
	var height := 0.018
	var tangent := (travel + Vector3.UP * 4 * height * (1.0 - 2.0 * t)).normalized()
	# Widen only the shaft at the city camera's scale. Its length and nock
	# placement agree with the arrow in the archer's hand.
	var shaft := Basis(Quaternion(Vector3.LEFT, tangent)).scaled_local(_soldier.scale * Vector3(1, 2.2, 2.2))
	# Keep the arrowhead fixed in the target until the next draw.
	_arrow.basis = shaft
	_arrow.position = start.lerp(target, t) + Vector3.UP * 4 * height * t * (1.0 - t) - tangent * (0.048 * t)
	_impact(since_release - FLIGHT, target)


func _impact(age: float, point: Vector3) -> void:
	_chips.visible = age >= 0.0 and age < 0.32
	if not _chips.visible:
		return
	_chips.position = point
	for i in _chips.multimesh.instance_count:
		var angle := 2.4 * i
		var velocity := Vector3(cos(angle), 0.6 + (i % 3) * 0.5, sin(angle)) * 0.25
		var offset := age * (velocity + Vector3.DOWN * 0.97 * age)
		var axes := Basis(Quaternion(Vector3.BACK, velocity.normalized())).scaled(Vector3.ONE * (1.0 - age / 0.32))
		_chips.multimesh.set_instance_transform(i, Transform3D(axes, offset))


func _make_brazier() -> void:
	var size := global_basis.get_scale().x
	var quad := QuadMesh.new()
	# The gate's fire shader billboards its vertices in world units.
	quad.size = Vector2(0.102, 0.111) * size
	var flame := ShaderMaterial.new()
	flame.shader = preload("res://assets/buildings/gate/brazier.gdshader")
	quad.material = flame
	_fire = MeshInstance3D.new()
	_fire.mesh = quad
	_fire.scale = Vector3.ONE / size
	_fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire.position = BOWL + Vector3.UP * 0.053
	_active.add_child(_fire)
	_light = OmniLight3D.new()
	_light.light_color = Color("ff8a30")
	_light.omni_range = 0.19 * size
	_light.position = BOWL + Vector3.UP * 0.032
	_active.add_child(_light)


static func _arc_mesh() -> ArrayMesh:
	# A tapered glint along the saber tip's downward stroke in the attack clip.
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var arc := SurfaceTool.new()
	arc.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	arc.set_material(material)
	for i in 17:
		var t := i / 16.0
		var radial := Vector3.UP.rotated(Vector3.RIGHT, 1.62 * t)
		var width := sin(t * PI)
		arc.set_color(Color(0.86, 0.95, 1.0, width * 0.88))
		arc.add_vertex(radial * 1.08)
		arc.set_color(Color(0.36, 0.65, 1.0, 0.0))
		arc.add_vertex(radial * (1.08 - width * 0.22))
	return arc.commit()

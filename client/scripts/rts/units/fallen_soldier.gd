extends Node3D
## Display only. The unit has already left combat, selection and collision.
## MODEL-040 / sprite 2151 holds its four poses for 6, 1500, 1500, 1500 ticks.
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const WEATHERED := 1506
const BONES := 3006
const LIFETIMES := [4506, 3604, 3004]
const NORMAL := 0
const SCATTER := 1
const WIDE := 2

var started: float
var variant: int
var stage := -1
var _model: CharacterModel
var _mark: MeshInstance3D
var _fragments: Array[MeshInstance3D] = []
var _clip_length := 0.0
static var _stains: Dictionary = {}


static func choose(damage: float, mounted: bool) -> int:
	# 0x5ED2FA tests the final damage, including overkill.
	if not mounted and damage >= 100.0 and damage <= 10000.0 and randi() % 3 == 0:
		return SCATTER + randi() % 2
	return NORMAL


func setup(model: CharacterModel, time: float, style: int) -> void:
	_model = model
	started = time
	variant = style
	transform = model.transform
	var anim := model.anim
	anim.stop()
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if variant == NORMAL:
		var clip := "death" if anim.has_animation("death") else "fall_back_a"
		model.play(clip)
		anim.pause()
		_clip_length = anim.get_animation(clip).length
	else:
		model.hide()
		_make_fragments()
	_mark = MeshInstance3D.new()
	_mark.name = "GroundMark"
	_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.position = Vector3(0.0, 0.018, -0.59 if variant == NORMAL else 0.0)
	add_child(_mark)


func advance(now: float) -> bool:
	var ticks := maxf(0.0, (now - started) / STEP + 0.00001)
	if ticks >= LIFETIMES[variant]:
		return false
	if variant != NORMAL:
		_advance_scatter(ticks)
		return true
	var next := 0 if ticks < 6 else (1 if ticks < WEATHERED else (2 if ticks < BONES else 3))
	if stage == next and stage != 0:
		return true
	# The filmed defender is prone on the very first frame after the hit.
	# Use the landing and settling part of the rigged clip, then hold it.
	if stage < 1:
		_model.anim.seek(_clip_length * lerpf(0.82, 1.0, minf(ticks / 6.0, 1.0)), true)
	if stage != next:
		stage = next
		_mark.mesh = _stain(stage)
		if stage >= 2:
			_age_body(stage == 3)
	return true


func _age_body(bones: bool) -> void:
	# Only change the skinned body. The detached bow, shield, etc. stay
	# in the positions authored in each individual death clip.
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null or mesh.mesh == null:
			continue
		if bones:
			mesh.hide()
			continue
		for i in mesh.mesh.get_surface_count():
			var source := mesh.mesh.surface_get_material(i) as BaseMaterial3D
			if source != null:
				var faded := source.duplicate() as BaseMaterial3D
				faded.albedo_color = Color("#93856a")
				mesh.set_surface_override_material(i, faded)
	if bones:
		var skeleton := preload("res://scripts/rts/units/soldier_bones.gd").make(_model)
		add_child(skeleton)


static func _stain(phase: int) -> ArrayMesh:
	if _stains.has(phase):
		return _stains[phase]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var colors := [Color("#9b0911"), Color("#740d13"), Color("#4d1d12"), Color("#37261b")]
	var color: Color = colors[phase].srgb_to_linear()
	var radius: float = [0.54, 0.49, 0.36, 0.24][phase]
	var rng := RandomNumberGenerator.new()
	rng.seed = 2151
	for patch in 23:
		var center := Vector3.ZERO
		var size := radius
		if patch in [1, 2]:
			center = Vector3(-0.55, 0, 0.36) * radius if patch == 1 else Vector3(0.44, 0, -0.37) * radius
			size *= 0.52
		elif patch > 2:
			center = Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU) * radius * rng.randf_range(0.97, 1.64)
			size *= rng.randf_range(0.025, 0.13)
		var count := 44 if patch < 3 else 7
		var rim := PackedVector3Array()
		for i in count:
			var angle := TAU * i / count
			var dir := Vector3.FORWARD.rotated(Vector3.UP, angle)
			var edge := 1.0 + 0.14 * sin(5.0 * angle) + 0.09 * cos(3.0 * angle) + rng.randf_range(-0.06, 0.06)
			rim.append(center + dir * Vector3(0.87, 1, 1.24) * size * edge)
		for i in count:
			surface.set_color(color.darkened(0.55))
			surface.add_vertex(center)
			surface.set_color(Color(color, 0.9 - 0.14 * phase))
			surface.add_vertex(rim[i])
			surface.add_vertex(rim[(i + 1) % count])
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.metallic_specular = 0.0
	material.roughness = 1.0
	surface.set_material(material)
	surface.generate_normals()
	var result := surface.commit()
	_stains[phase] = result
	return result


func _make_fragments() -> void:
	# MODEL-042 replaces the ordinary remains on some heavy hits.
	var chip := SphereMesh.new()
	chip.radial_segments = 6
	chip.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#821b18")
	chip.material = mat
	for i in 12:
		var node := MeshInstance3D.new()
		node.mesh = chip
		node.scale = Vector3(0.18, 0.055, 0.25) if i < 2 else Vector3(0.044, 0.023, 0.05)
		add_child(node)
		_fragments.append(node)


func _advance_scatter(ticks: float) -> void:
	var progress: float = ticks / LIFETIMES[variant]
	var next := 0 if progress < 0.33 else (1 if progress < 0.66 else 2)
	if next != stage:
		stage = next
		_mark.mesh = _stain(stage)
	var duration := 21.0 if variant == SCATTER else 27.0
	var t := minf(ticks / duration, 1.0)
	if t == 1.0 and _fragments.size() == 2:
		return
	for i in _fragments.size():
		var phi := i * 2.4
		var speed := (0.85 if variant == SCATTER else 1.2) * (0.8 + 0.3 * cos(i * 1.7))
		var height := lerpf(0.77, 0.045, t) + (1.8 + sin(phi)) * t * (1.0 - t)
		_fragments[i].position = Vector3(cos(phi) * speed * t, height, sin(phi) * speed * t)
		_fragments[i].rotation.y = phi + 6.0 * t
	if t == 1.0:
		while _fragments.size() > 2:
			_fragments.pop_back().queue_free()

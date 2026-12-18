extends RefCounted
## The open stalls reuse the existing shed atlas. One animated herd is
## instanced beneath its eaves, behind the long trough at local -X.
const SOURCE := preload("res://assets/buildings/farm/plots/pigpen.glb")
const SHELTER := preload("res://assets/buildings/farm/plots/pig_stalls.glb")
const HOG := preload("res://scripts/rts/buildings/feeding_hogs.gdshader")
const TIMBER := preload("res://scripts/rts/buildings/stall_wood.gdshader")
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
# MODEL-169 faces southeast, tracks 5–7 run independently at the trough.
const HOG_FRAMES := [[6, 6, 7, 6, 6, 30], [6, 30, 10, 6, 6, 6, 6, 6, 40, 6], [6, 7, 6, 60, 6, 7, 20, 6, 6, 6]]
const HOG_CYCLES := [61, 122, 130]
static var _thatch: Material
static var _timber: ShaderMaterial
static var _spent_roof: ShaderMaterial
var _roof: MeshInstance3D
var _frame: MeshInstance3D
var _skin := ShaderMaterial.new()
var _pigs := MultiMesh.new()
var _decay := 0


func _init(plot: Node3D) -> void:
	if _thatch == null:
		var source := SOURCE.instantiate()
		var walls := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		_thatch = walls.get_active_material(0)
		source.free()
		_timber = ShaderMaterial.new()
		_timber.shader = TIMBER
		_spent_roof = ShaderMaterial.new()
		_spent_roof.shader = TIMBER
		_spent_roof.set_shader_parameter("is_roof", true)
		_spent_roof.set_shader_parameter("roof_atlas", (_thatch as StandardMaterial3D).albedo_texture)
	var stall := SHELTER.instantiate() as Node3D
	plot.add_child(stall)
	stall.position.x = -0.83
	_roof = stall.get_node("Thatch")
	_frame = stall.get_node("Stalls")
	_roof.material_override = _thatch
	_frame.material_override = _timber
	var model := stall.get_node("Hog") as MeshInstance3D
	_pigs.transform_format = MultiMesh.TRANSFORM_3D
	_pigs.use_custom_data = true
	_pigs.mesh = model.mesh
	model.free()
	_pigs.instance_count = 3
	for i in 3:
		_pigs.set_instance_custom_data(i, Color(i * 2.64 + 0.2, i, 0, 1))
		_pigs.set_instance_transform(i, hog_transform(i))
	set_stock(1.0, true, 1.0)
	var herd := MultiMeshInstance3D.new()
	herd.name = "FeedingHogs"
	herd.multimesh = _pigs
	_skin.shader = HOG
	herd.material_override = _skin
	stall.add_child(herd)


func selection_point() -> Vector3:
	# The open front lies off-centre in the plot, over the long trough.
	return _frame.to_global(Vector3(-0.66, 0.38, 0.0))


func feed(seconds: float) -> void:
	_skin.set_shader_parameter("feed_time", seconds)
	var phase := Vector3.ZERO
	for i in 3:
		var t := fposmod(seconds / STEP, HOG_CYCLES[i])
		var frames: Array = HOG_FRAMES[i]
		for frame in frames.size():
			var duration := float(frames[frame])
			if t < duration:
				# Keep long pauses on the pose, then blend over the last six ticks.
				var blend := smoothstep(duration - 6, duration, t)
				# Each track repeats the same three or five poses twice, with
				# different hold times the second time through (spr 1006).
				phase[i] = TAU * fposmod(2.0 * (frame + blend) / frames.size(), 1.0)
				break
			t -= duration
	_skin.set_shader_parameter("feeding_phase", phase)


func set_stock(_growth_ratio: float, ready: bool, stock_ratio: float) -> void:
	# 4273e0 draws all three heads until 427730 empties the last unit.
	var count := 0 if ready and stock_ratio <= 0.0 else 3
	if count != _pigs.visible_instance_count:
		_pigs.visible_instance_count = count
		_set_decay(1 if count == 0 else 0)


func retire(steps_left: int) -> void:
	# 427610 plays groups 2–4 for 199, 299 and 499 updates.
	_set_decay(3 if steps_left <= 499 else (2 if steps_left <= 798 else 1))


func _set_decay(stage: int) -> void:
	if stage == _decay:
		return
	_decay = stage
	_roof.material_override = _spent_roof if stage > 0 else _thatch
	_roof.set_instance_shader_parameter("decay", stage)
	_frame.set_instance_shader_parameter("decay", stage)


func hog_transform(i: int) -> Transform3D:
	var scale: float = [0.96, 1.04, 1.0][i]
	var offset := Vector3(-0.838 + 0.52 * scale, 0.057, (i - 1) * 0.737)
	var basis := Basis(Vector3.UP, 0.09 * (i - 1)).scaled(Vector3.ONE * scale)
	return Transform3D(basis, offset)

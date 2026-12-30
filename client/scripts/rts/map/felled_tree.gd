extends Node3D
## A felled trunk stays harvestable at the original map cell until the wood runs out.
const Logs := preload("res://scripts/rts/units/worker_load.gd")
const FALL_SECONDS := 0.88
static var _stump: ArrayMesh
static var _trunk: ArrayMesh
static var _bamboo_stumps: Dictionary[int, ArrayMesh] = {}
static var _bamboo_poles: Dictionary[int, ArrayMesh] = {}
var _canopy: Node3D
var _axis: Vector3
var _start: float
var _game: RtsMatch


static func prepare_meshes() -> void:
	# Build both shared meshes during loading, before the first tree falls.
	if _stump == null:
		_stump = _make_stump()
		_trunk = _make_trunk()


func fell(game: RtsMatch, tree: WoodSource, from: Vector3) -> void:
	name = "FelledTree"
	_game = game
	_start = game.elapsed
	_canopy = tree.get_node("Canopy")
	tree.add_child(self)
	var away := tree.to_local(tree.position + (tree.position - from))
	away.y = 0
	away = away.normalized() if away.length_squared() > 0.001 else Vector3.RIGHT
	_axis = Vector3.UP.cross(away)
	rotation.y = atan2(away.x, away.z)
	var culms := int(_canopy.get_meta("culms", 0))
	if not culms:
		prepare_meshes()
	elif not _bamboo_stumps.has(culms):
		_bamboo_stumps[culms] = _make_bamboo(culms, true)
		_bamboo_poles[culms] = _make_bamboo(culms, false)
	var old := tree.get_node_or_null("Stump") as Node3D
	if old == null:
		var stump := MeshInstance3D.new()
		stump.name = "Stump"
		stump.mesh = _bamboo_stumps[culms] if culms else _stump
		tree.add_child(stump)
	else:
		old.show()
	var log_mesh := MeshInstance3D.new()
	if culms:
		log_mesh.mesh = _bamboo_poles[culms]
		log_mesh.scale.z = float(_canopy.get_meta("canopy_height")) / 4.5
	else:
		log_mesh.mesh = _trunk
	add_child(log_mesh)
	tree.depleted.connect(_depleted)
	hide()


func _process(_delta: float) -> void:
	var phase := clampf((_game.elapsed - _start) / FALL_SECONDS, 0.0, 1.0)
	_canopy.basis = Basis(_axis, phase * phase * 1.47)
	if phase >= 1.0:
		_canopy.hide()
		show()
		set_process(false)


func _depleted(_source: WoodSource) -> void:
	_canopy.hide()
	hide()
	set_process(false)


static func _make_stump() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Logs.timber(st, Vector3.DOWN * 0.08, Vector3(0.03, 0.41, 0.02), 0.285, 0.199, Color("#805738"))
	for i in 5:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 5.0)
		Logs.timber(st, Vector3.UP * 0.15, out * 0.49, 0.122, 0.04, Color("#705139"), false)
	return Logs.finish(st)


static func _make_bamboo(count: int, stump: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in count:
		var color := Color("#768836").lightened(0.04 * (i % 3))
		var offset := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / count) * (0.21 if count > 1 else 0.0)
		if stump:
			Logs.timber(st, offset - Vector3.UP * 0.05, offset * 1.06 + Vector3.UP * (0.26 + 0.045 * (i % 3)),
					0.074, 0.067, color)
		else:
			var base := offset + Vector3(0, 0.09, 0.46)
			var tip := base + Vector3(offset.x * 0.85, 0.0, 2.74 + 0.16 * (i % 3))
			Logs.timber(st, base, tip, 0.071, 0.046, color)
			for j in range(1, 8):
				var joint := base.lerp(tip, j * 0.125)
				var radius := 0.081 - 0.003 * j
				Logs.timber(st, joint, joint + Vector3.BACK * 0.033, radius, radius, color.lightened(0.22), false)
	return Logs.finish(st)


static func _make_trunk() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := Color("#967050")
	Logs.timber(st, Vector3(0, 0.24, 0.32), Vector3(0.04, 0.18, 1.86), 0.204, 0.153, bark)
	Logs.timber(st, Vector3(0.04, 0.18, 1.74), Vector3(0.3, 0.18, 3.21), 0.151, 0.075, bark)
	Logs.timber(st, Vector3(0, 0.21, 1.17), Vector3(-0.46, 0.32, 1.59), 0.089, 0.052, bark)
	Logs.timber(st, Vector3(-0.46, 0.32, 1.59), Vector3(-0.64, 0.16, 2.55), 0.056, 0.02, bark)
	Logs.timber(st, Vector3(0.18, 0.21, 2.36), Vector3(0.7, 0.45, 2.73), 0.084, 0.04, bark)
	return Logs.finish(st)

extends MeshInstance3D
## The same back socket drives the wicker basket, timber and iron. Build one
## shared mesh per load so a line of porters doesn't multiply the draw calls.

static var _timber: ArrayMesh
static var _ore: ArrayMesh
var _rest: Transform3D
var _last_action := ""
var _last_kind := ""


func _init(model: CharacterModel) -> void:
	name = "WorkerLoad"
	var basket: Node3D = model.props.CarryBasket
	_rest = basket.transform
	basket.get_parent().add_child(self)
	hide()


func display(model: CharacterModel, action: String, kind: String) -> void:
	if action == _last_action and kind == _last_kind:
		return
	_last_action = action
	_last_kind = kind
	var basket: Node3D = model.props.CarryBasket
	if action.contains("dropoff"):
		model.props.HatBack.hide()
	# Outside the loaded walk clip this socket rests between the shoulders.
	var mount := _rest
	if action == "idle" and not kind.is_empty():
		mount = mount.translated_local(Vector3(0, -0.36, -0.26))
		model.props.HatBack.hide()
	elif action == "idle":
		model.props.HatBack.show()
	basket.transform = mount
	basket.visible = (not kind.is_empty() and kind != "wood") or (action == "carry_walk" and kind.is_empty())
	model.props.CarryStraps.visible = action == "carry_walk" or ((action == "idle" or action.contains("dropoff")) and not kind.is_empty())
	visible = kind in ["wood", "iron"]
	if not visible:
		return
	transform = mount
	if kind == "wood":
		if _timber == null:
			_timber = _make_bundle()
		mesh = _timber
	else:
		if _ore == null:
			_ore = _make_ore()
		mesh = _ore


func lower(model: CharacterModel, weight: float) -> void:
	# The drop clip has no animated BackLoadSocket. Express the load in
	# rig coordinates so it slips round the shoulder to the hands, then
	# stays level as it settles on the receiving floor.
	var rig := model.skeleton
	var socket := rig.get_bone_global_pose(rig.find_bone("BackLoadSocket"))
	var wood := _last_kind == "wood"
	var release := smoothstep(0.0, 0.72, weight)
	var settle := smoothstep(0.68, 1.0, weight)
	var arc := sin(PI * release)
	var center := Vector3(0, 1.22, -0.46).lerp(Vector3(0.0, 0.79, 0.79), release)
	center.x += arc * (0.65 if wood else 0.61)
	center.y += arc * 0.31 - settle * 0.51
	var turn := Basis(Vector3.UP, arc * 1.3) * Basis(Vector3.BACK, arc * 0.23)
	var pivot := Vector3(0, 0.37, -0.16) if wood else Vector3(0, 0.27, 0)
	var mount := socket.affine_inverse() * Transform3D(turn, center - turn * pivot)
	transform = mount
	model.props.CarryBasket.transform = mount
	model.props.CarryStraps.visible = weight < 0.45


static func _make_bundle() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Uneven, bark-covered lengths with exposed end grain, bound twice.
	var center := Vector3(0, 0.37, -0.16)
	for i in 7:
		var angle := TAU * i / 6.0
		var offset := Vector3(0, cos(angle), sin(angle)) * (0.161 if i < 6 else 0.0)
		var start := center + offset - Vector3.RIGHT * (0.68 + (3 * i % 5) * 0.047)
		var end := center + offset + Vector3.RIGHT * (0.66 + (5 * i % 7) * 0.029)
		timber(st, start, end, 0.084, 0.079, Color("#8e4826").lightened(0.033 * (i % 3)))
	for side: int in [-1, 1]:
		for x: float in [0.392, 0.43]:
			var point := center + Vector3.RIGHT * x * side
			for i in 16:
				var a := TAU * i / 16.0
				var b := TAU * (i + 1) / 16.0
				timber(st, point + Vector3(0, cos(a), sin(a)) * 0.241,
						point + Vector3(0, cos(b), sin(b)) * 0.241, 0.024, 0.024, Color("#e2b868"), false)
	return finish(st)


static func _make_ore() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 9:
		var at := Vector3((i % 3 - 1) * 0.14, 0.52 + 0.024 * ((i * 7) % 5), (floori(i / 3.0) - 1) * 0.105)
		var tip := at + Vector3(cos(i) * 0.04, 0.085 + 0.024 * (i % 3), sin(i) * 0.04)
		timber(st, at - Vector3.UP * 0.04, tip, 0.112, 0.056, Color("#788baa").lightened(0.075 * (i % 4)), false)
	return finish(st, true)


static func finish(st: SurfaceTool, metal := false) -> ArrayMesh:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.46 if metal else 0.93
	mat.metallic = 0.36 if metal else 0.0
	st.set_material(mat)
	st.generate_normals()
	st.index()
	return st.commit()


static func timber(st: SurfaceTool, start: Vector3, end: Vector3, radius: float, tip: float,
		color: Color, cut := true) -> void:
	var axis := start.direction_to(end)
	var right := axis.cross(Vector3.UP if absf(axis.y) < 0.99 else Vector3.RIGHT).normalized()
	var edges := 9 if cut else 5
	for i in edges:
		var a := right.rotated(axis, TAU * i / edges)
		var b := right.rotated(axis, TAU * (i + 1) / edges)
		var s := start + a * radius
		var t := start + b * radius
		var u := end + a * tip
		var v := end + b * tip
		st.set_smooth_group(-1)
		st.set_color(color.darkened(0.065 * ((3 * i) % 5)))
		for p: Vector3 in [s, u, t, t, u, v]:
			st.add_vertex(p)
		st.set_color(Color("#e7ad66") if cut else color.lightened(0.08))
		for p: Vector3 in [start, s, t, end, v, u]:
			st.add_vertex(p)

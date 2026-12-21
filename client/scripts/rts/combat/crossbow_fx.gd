extends Node3D
## One shared surface per pose. The match advances each impact over 20 steps.

const HEAT := ["fff4a3", "ffca55", "ff8528", "e44513", "8c200e"]
static var _shaft: ArrayMesh
static var _sparks: Array[ArrayMesh] = []
static var _material: StandardMaterial3D
var _visual := MeshInstance3D.new()
var _frame := -1


func _init() -> void:
	_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_visual)


static func bolt() -> Node3D:
	if _shaft == null:
		var surface := _surface()
		# The tip faces local -Z. The hot iron collar contrasts with the red vanes.
		_shard(surface, Vector3.BACK * 0.24, Vector3.FORWARD * 0.19, 0.030, "9b2c13", "ff8e24")
		_shard(surface, Vector3.FORWARD * 0.063, Vector3.FORWARD * 0.24, 0.055, "ff5e18", "fff5ad")
		for i in 3:
			var fin := Vector3.RIGHT.rotated(Vector3.FORWARD, TAU * i / 3.0)
			_shard(surface, Vector3.BACK * 0.237 + fin * 0.052, Vector3.BACK * 0.062,
					0.021, "b62313", "ff5820")
		surface.index()
		_shaft = surface.commit()
	var shot := new()
	shot._visual.mesh = _shaft
	return shot


static func impact() -> Node3D:
	if _sparks.is_empty():
		for i in HEAT.size():
			_sparks.append(_burst(i))
	var hit := new()
	# Stagger the three hits without consuming the simulation's random numbers.
	hit.rotation.y = float(hit.get_instance_id() % 17) * TAU / 17.0
	hit._frame = 0
	hit._visual.mesh = _sparks[0]
	return hit


func advance(ratio: float) -> void:
	if _frame < 0:
		return
	var frame := clampi(floori(ratio * HEAT.size() + 0.000001), 0, HEAT.size() - 1)
	if frame != _frame:
		_frame = frame
		_visual.mesh = _sparks[frame]


static func _burst(frame: int) -> ArrayMesh:
	var surface := _surface()
	var heat: String = HEAT[frame]
	var edge: String = HEAT[mini(frame + 2, HEAT.size() - 1)]
	var size := 1.0 - frame * 0.18
	var age := frame * 0.096
	var center := Vector3.UP * (age * 0.75 - age * age)
	_shard(surface, center - Vector3.UP * 0.13 * size, center + Vector3.UP * 0.17 * size,
			0.135 * size, edge, heat)
	for i in 10 - frame:
		var angle := i * 2.4
		var ray := Vector3(cos(angle), (i % 4) * 0.6 - 0.6, sin(angle)).normalized()
		var start := center + ray * (0.052 + age * 0.13)
		var length := (0.20 + (i % 3) * 0.063) * size
		_shard(surface, start, start + ray * length, 0.036 * size, heat, edge)
	surface.index()
	return surface.commit()


static func _surface() -> SurfaceTool:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_material)
	return surface


static func _shard(surface: SurfaceTool, start: Vector3, tip: Vector3, radius: float,
		base_color: String, tip_color: String) -> void:
	var axis := (tip - start).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.y) > 0.95 else Vector3.UP).normalized()
	var middle := start.lerp(tip, 0.4)
	var base := Color(base_color).srgb_to_linear()
	var head := Color(tip_color).srgb_to_linear()
	var rim := base.lerp(head, 0.55)
	var a := middle + side * radius
	for i in 4:
		var b := middle + side.rotated(axis, PI * 0.5 * (i + 1)) * radius
		surface.set_color(base)
		surface.add_vertex(start)
		surface.set_color(rim)
		surface.add_vertex(a)
		surface.add_vertex(b)
		surface.add_vertex(b)
		surface.add_vertex(a)
		surface.set_color(head)
		surface.add_vertex(tip)
		a = b

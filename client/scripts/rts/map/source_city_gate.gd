extends Node3D
## The imported gatehouse stays fixed. Both door meshes have hinge-local origins.

const MODEL := preload("res://assets/buildings/gate/gate.glb")
const IRON := preload("res://assets/buildings/gate/portcullis.gdshader")
const FIRE := preload("res://assets/buildings/gate/brazier.gdshader")
const Occlusion := preload("res://scripts/rts/map/structure_occlusion.gd")
const WallJoint := preload("res://scripts/rts/map/source_wall_joint.gd")
const MODEL_SCALE := 1.08
const LEFT_JOIN := Vector3(-7.08, 0, 0.0)
const RIGHT_JOIN := Vector3(9.48, 0, 0.0)
# The first stretch of the right wall walk shares the gatehouse mesh.
const RIGHT_WALK_X := -LEFT_JOIN.x
const PICK_BOUNDS := AABB(Vector3(-7.5, 0.0, -3.68), Vector3(14.3, 13.36, 7.18))
# Keep the opening clickable even when the door leaves are swung out of view.
const DOORWAY := AABB(Vector3(-2.29, 0.0, -2.0), Vector3(4.42, 5.0, 4.0))
const MAX_HEALTH := 10000
const SWING_SECONDS := 0.65
const LIFT_SECONDS := 0.6
# Bowl centres measured on the two unequal balconies of gate.glb.
const BOWLS := [Vector3(-5.31, 6.85, 2.39), Vector3(3.96, 7.01, 2.08)]

var health := MAX_HEALTH
var map_index := -1
var side := -1
var rally := Vector3.INF
var garrison: Array[RtsUnit] = []
var open_ticks := 0
var is_open := false
var locked := false
var broken := false
var left_door: MeshInstance3D
var right_door: MeshInstance3D
var portcullis := MeshInstance3D.new()
var braziers := Node3D.new()

static var _ironwork: ArrayMesh
static var _gatehouse: ArrayMesh
static var _flame_mesh: QuadMesh
var _debris := MeshInstance3D.new()
var _swing := 0.0
var _lift := 1.0
var _damage := 0.0
var _fire_time := 0.0


func configure() -> void:
	var model := MODEL.instantiate()
	for part in model.get_children():
		if part is MeshInstance3D and part.get_aabb().end.x >= RIGHT_JOIN.x:
			if _gatehouse == null:
				_gatehouse = WallJoint.widen(part.mesh, true)
			part.mesh = _gatehouse
	Occlusion.prepare_picking(model)
	model.name = "Gatehouse"
	add_child(model)
	left_door = model.get_node("LeftDoor")
	right_door = model.get_node("RightDoor")
	for part in model.get_children():
		if part is MeshInstance3D:
			part.lod_bias = 10.0
	if _ironwork == null:
		_ironwork = _make_portcullis()
		_flame_mesh = QuadMesh.new()
		_flame_mesh.size = Vector2(1.26, 1.55)
		var fire := ShaderMaterial.new()
		fire.shader = FIRE
		_flame_mesh.material = fire
	portcullis.name = "Portcullis"
	portcullis.mesh = _ironwork
	# The hinges at x = -2.29 / 2.13 face a recessed arch on the +Z side.
	portcullis.position = Vector3(-0.08, 0, 1.95)
	portcullis.visible = false
	add_child(portcullis)
	_debris.name = "Splinters"
	_debris.visible = false
	add_child(_debris)
	braziers.name = "Braziers"
	add_child(braziers)
	for bowl: Vector3 in BOWLS:
		var flame := MeshInstance3D.new()
		flame.mesh = _flame_mesh
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame.position = bowl + Vector3.UP * 0.73
		braziers.add_child(flame)
		var light := OmniLight3D.new()
		light.light_color = Color("ff7a20")
		light.omni_range = 2.15
		light.position.y = -0.33
		flame.add_child(light)
	sync_garrison()


func set_open(value: bool) -> void:
	is_open = broken or (value and not locked)


func set_locked(value: bool) -> void:
	locked = value and not broken
	if locked:
		open_ticks = 0
		set_open(false)


func is_passable() -> bool:
	return is_open and _swing >= 0.8 and _lift >= 0.8


func sync_garrison() -> void:
	braziers.visible = not broken and not garrison.is_empty()


func advance(delta: float, refresh_pose := false) -> void:
	var target_swing := 1.0 if is_open else 0.0
	var target_lift := 0.0 if locked else 1.0
	var target_damage := 1.0 if broken else 0.0
	var leaves_moving := refresh_pose or _swing != target_swing or _damage != target_damage
	var grille_moving := refresh_pose or _lift != target_lift
	if leaves_moving:
		if broken != _debris.visible:
			sync_garrison()
			if broken and _debris.mesh == null:
				_debris.mesh = _make_splinters()
			_debris.visible = broken
		_swing = move_toward(_swing, target_swing, delta / SWING_SECONDS)
		_damage = move_toward(_damage, target_damage, delta / SWING_SECONDS)
		var angle := smoothstep(0.0, 1.0, _swing) * PI / 2.0
		left_door.rotation = Vector3(0.13 * _damage, angle, 0.0)
		right_door.rotation = Vector3(0.06 * _damage, -angle, 0.0)
		left_door.position.y = -0.21 * _damage
		right_door.position.y = -0.14 * _damage
	if grille_moving:
		_lift = move_toward(_lift, target_lift, delta / LIFT_SECONDS)
		portcullis.visible = _lift < 1.0
		portcullis.set_instance_shader_parameter("lift", smoothstep(0.0, 1.0, _lift))
	if braziers.visible:
		_fire_time += delta
		for flame: MeshInstance3D in braziers.get_children():
			var phase := _fire_time + flame.position.x
			flame.set_instance_shader_parameter("phase", phase)
			var light := flame.get_child(0) as OmniLight3D
			light.light_energy = 1.15 + 0.20 * sin(phase * 12.0) + 0.12 * sin(phase * 23.0)


static func _make_portcullis() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var picket := BoxMesh.new()
	picket.size = Vector3(0.17, 4.63, 0.17)
	var spike := CylinderMesh.new()
	spike.radial_segments = 4
	spike.rings = 0
	spike.top_radius = 0.12
	spike.bottom_radius = 0.0
	spike.height = 0.32
	var strap := BoxMesh.new()
	strap.size = Vector3(4.60, 0.21, 0.11)
	var bolt := SphereMesh.new()
	bolt.radial_segments = 8
	bolt.rings = 3
	bolt.radius = 0.064
	bolt.height = 0.128
	for i in range(-4, 5):
		var x := i * 0.49
		surface.append_from(picket, 0, Transform3D(Basis.IDENTITY, Vector3(x, 2.72, 0)))
		surface.append_from(spike, 0, Transform3D(Basis(Vector3.UP, PI / 4), Vector3(x, 0.25, 0)))
		for y in [0.65, 1.86, 3.07, 4.28]:
			if i == 0:
				surface.append_from(strap, 0, Transform3D(Basis.IDENTITY, Vector3(0, y, 0.12)))
			surface.append_from(bolt, 0, Transform3D(Basis.IDENTITY, Vector3(x, y, 0.18)))
	var metal := ShaderMaterial.new()
	metal.shader = IRON
	surface.set_material(metal)
	return surface.commit()


static func _make_splinters() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("592919")
	surface.set_material(wood)
	var piece := PrismMesh.new()
	piece.left_to_right = 0.12
	for i in 12:
		var pos := Vector3(1.55 * sin(2.27 * i), 0.155, 1.85 + 0.98 * cos(3.74 * i))
		var angle := Basis(Vector3.UP, i * 0.74) * Basis(Vector3.RIGHT, PI / 2.0)
		piece.size = Vector3(0.12 + (i % 3) * 0.06, 0.39 + (i % 4) * 0.28, 0.09)
		surface.append_from(piece, 0, Transform3D(angle, pos))
		piece.size *= Vector3(0.42, 0.6, 0.78)
		surface.append_from(piece, 0, Transform3D(angle, pos + angle.x * 0.17))
	return surface.commit()


func hit_test(origin: Vector3, direction: Vector3) -> bool:
	var local := global_transform.affine_inverse()
	var start := local * origin
	var ray := local.basis * direction
	if PICK_BOUNDS.intersects_ray(start, ray) == null:
		return false
	if DOORWAY.intersects_ray(start, ray) != null:
		return true
	# An oblique ray can enter the gate's bounds behind the visible shoulder.
	# Use the frontmost triangle to distinguish the wall from the gate.
	var distance := Occlusion.surface_distance(self, origin, direction)
	return is_finite(distance) and to_local(origin + direction.normalized() * distance).x < RIGHT_WALK_X

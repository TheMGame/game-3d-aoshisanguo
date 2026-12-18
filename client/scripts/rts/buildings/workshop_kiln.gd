extends MultiMeshInstance3D
## Smoke and both fireboxes share the workshop's transform and simulation clock.
## These anchors are in workshop_yard.glb coordinates, before footprint fitting.
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const POSE_TIME := 6.0 * STEP
const SMOKE_POSES := 8
const FIRE_POSES := 11
const OUTLET := Vector3(0.008, 0.205, -0.225)
const FIREBOXES := [Vector3(-0.082, 0.027, -0.064), Vector3(0.003, 0.026, -0.052)]

var emitting: bool:
	get: return visible
var _effect := ShaderMaterial.new()
var _elapsed := 0.0
var _pose := 0


func _init() -> void:
	name = "WorkshopKiln"
	hide()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_effect.shader = preload("res://scripts/rts/buildings/kiln_smoke.gdshader")
	_effect.set_shader_parameter("phase", Vector2.ZERO)
	material_override = _effect
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = 3
	_panel(0, OUTLET, Vector2(0.133, 0.20))
	_panel(1, FIREBOXES[0], Vector2(0.047, 0.036))
	_panel(2, FIREBOXES[1], Vector2(0.041, 0.034))
	# The smoke panel is anchored at its lower edge, above the mesh bounds.
	extra_cull_margin = 0.22


func _panel(index: int, at: Vector3, size: Vector2) -> void:
	var axes := Basis.from_scale(Vector3(size.x, size.y, 1.0))
	multimesh.set_instance_transform(index, Transform3D(axes, at))


func advance(delta: float, running: bool) -> void:
	visible = running
	if not running:
		return
	# 42b310 advances only a lit kiln. Groups 2–6 represent alternative smoke
	# directions, and groups 7 and 8 the two simultaneous eleven-pose fires.
	_elapsed += delta
	var count := floori((_elapsed + 0.0000001) / POSE_TIME)
	if count == 0:
		return
	_elapsed -= count * POSE_TIME
	_pose = (_pose + count) % (SMOKE_POSES * FIRE_POSES)
	_effect.set_shader_parameter("phase", Vector2(
			TAU * (_pose % SMOKE_POSES) / SMOKE_POSES,
			TAU * (_pose % FIRE_POSES) / FIRE_POSES))

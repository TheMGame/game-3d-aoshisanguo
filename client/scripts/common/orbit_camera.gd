class_name OrbitCamera
extends Camera3D
## 绕目标点旋转的相机。右键或中键拖动旋转，滚轮缩放。

@export var target := Vector3(0, 0.9, 0)
@export var distance := 4.0
@export var yaw_deg := 30.0
@export var pitch_deg := 25.0
@export var min_distance := 1.0
@export var max_distance := 80.0

var _dragging := false


func _ready() -> void:
	_apply()


func set_view(new_target: Vector3, new_distance: float, new_pitch: float, new_yaw := yaw_deg) -> void:
	target = new_target
	distance = new_distance
	pitch_deg = new_pitch
	yaw_deg = new_yaw
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = max(min_distance, distance * 0.9)
			_apply()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = min(max_distance, distance * 1.1)
			_apply()
	elif event is InputEventMouseMotion and _dragging:
		yaw_deg -= event.relative.x * 0.3
		pitch_deg = clamp(pitch_deg + event.relative.y * 0.3, -10.0, 89.0)
		_apply()


func _apply() -> void:
	var yaw := deg_to_rad(yaw_deg)
	var pitch := deg_to_rad(pitch_deg)
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	global_position = target + dir * distance
	look_at(target, Vector3.UP)

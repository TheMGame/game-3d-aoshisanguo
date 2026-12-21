class_name RtsCameraRig
extends Node3D

const PAN_REFERENCE_SIZE := 46.0
const PAN_ACCELERATION_TIME := 0.12
const PAN_STOP_TIME := 0.08
const PAN_FRAME_LIMIT := 0.05
const WHEEL_RESPONSE := 18.0
const ELEVATION_RESPONSE := 7.0

@export var map: RtsRegion
@export var ground_bounds := Rect2(78, 78, 100, 100)
@export_range(0.0, 360.0) var yaw_degrees := 45.0
@export_range(15.0, 75.0) var pitch_degrees := 36.0
@export var zoom_min := 18.0
@export var zoom_max := 100.0
@export var pan_speed := 35.0

@onready var camera: Camera3D = $Camera3D

# Keep the original orthographic framing when crossing a lake or ridge.
var follow_terrain := true
var _pan_velocity := Vector3.ZERO
var _wheel_remaining := Vector3.ZERO
var _pan_height := 0.0


func _ready() -> void:
	var pitch := deg_to_rad(pitch_degrees)
	var yaw := deg_to_rad(yaw_degrees)
	var backward := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	camera.position = backward * 78.0
	camera.rotation = Vector3(-pitch, yaw, 0.0)
	map.ready.connect(focus.bind(position), CONNECT_ONE_SHOT)


func focus(point: Vector3) -> void:
	stop_pan()
	var target := _within_bounds(point)
	position = map.ground_position(target) if follow_terrain else Vector3(target.x, 0.0, target.z)
	_pan_height = position.y


func stop_pan() -> void:
	_pan_velocity = Vector3.ZERO
	_wheel_remaining = Vector3.ZERO


func pan_wheel(direction: Vector2, seconds: float) -> void:
	_wheel_remaining += _screen_direction(direction) * _pan_speed_at_zoom() * seconds


func pan_screen(direction: Vector2, delta: float) -> void:
	var step := minf(delta, PAN_FRAME_LIMIT)
	var speed := _pan_speed_at_zoom()
	var response := PAN_STOP_TIME if direction == Vector2.ZERO else PAN_ACCELERATION_TIME
	var target_velocity := _screen_direction(direction) * speed
	_pan_velocity = _pan_velocity.move_toward(target_velocity, speed * step / response)

	var wheel_step := _wheel_remaining * (1.0 - exp(-WHEEL_RESPONSE * step))
	_wheel_remaining -= wheel_step
	if _wheel_remaining.length_squared() < 0.000001:
		wheel_step += _wheel_remaining
		_wheel_remaining = Vector3.ZERO

	var movement := _pan_velocity * step + wheel_step
	var target := _within_bounds(position + movement)
	if follow_terrain and (target.x != position.x or target.z != position.z):
		_pan_height = map.ground_position(target).y
	var height := lerpf(position.y, _pan_height, 1.0 - exp(-ELEVATION_RESPONSE * step))
	target.y = _pan_height if absf(height - _pan_height) < 0.002 else height
	if target != position:
		position = target


func _within_bounds(point: Vector3) -> Vector3:
	var target := Vector2(point.x, point.z).clamp(ground_bounds.position, ground_bounds.end)
	return Vector3(target.x, point.y, target.y)


func _pan_speed_at_zoom() -> float:
	return pan_speed * camera.size / PAN_REFERENCE_SIZE


func _screen_direction(direction: Vector2) -> Vector3:
	var right := camera.basis.x
	var down := camera.basis.z.slide(Vector3.UP).normalized()
	return (right * direction.x + down * direction.y).normalized()


func zoom(factor: float) -> void:
	camera.size = clampf(camera.size * factor, zoom_min, zoom_max)


func _process(delta: float) -> void:
	var direction := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))
			- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
			- float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	pan_screen(direction, delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				zoom(0.88)
			MOUSE_BUTTON_WHEEL_DOWN:
				zoom(1.0 / 0.88)

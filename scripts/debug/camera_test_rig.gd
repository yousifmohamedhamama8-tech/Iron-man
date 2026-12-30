class_name CameraTestRig
extends Node3D
## TEMPORARY test rig used ONLY to exercise the camera and environment before
## the hero character exists. It is a scale reference (1.9 m height marker,
## facing arrow, footprint ring) — NOT the character and not a placeholder
## for it. It will be removed when the real character scene is integrated.
##
## Moves relative to the camera: WASD / left stick / on-screen joystick,
## Space/E up, Ctrl/Q down, Shift fast. Ground-clamped at y = 0.

@export var camera_rig: ThirdPersonCamera
@export var move_speed := 6.0
@export var fast_multiplier := 4.0
@export var vertical_speed := 5.0
@export var turn_sharpness := 10.0

## Set by the on-screen joystick (x = right, y = back), length 0..1.
var touch_move := Vector2.ZERO
## Set by on-screen up/down buttons: -1, 0, 1.
var touch_vertical := 0.0

var _spawn_transform: Transform3D


func _ready() -> void:
	_spawn_transform = global_transform


func reset_to_spawn() -> void:
	global_transform = _spawn_transform
	if camera_rig:
		camera_rig.snap_to_target()
	DebugTools.log_info("CameraTestRig", "Reset to spawn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_reset_rig"):
		reset_to_spawn()


func _process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if touch_move.length() > input.length():
		input = touch_move
	var vertical := Input.get_axis("move_down", "move_up")
	if absf(touch_vertical) > absf(vertical):
		vertical = touch_vertical

	var speed := move_speed * (fast_multiplier if Input.is_action_pressed("move_fast") else 1.0)
	var dir := Vector3.ZERO
	if camera_rig:
		dir = camera_rig.get_flat_right() * input.x - camera_rig.get_flat_forward() * input.y
	else:
		dir = Vector3(input.x, 0.0, input.y)

	global_position += dir * speed * delta
	global_position.y = maxf(0.0, global_position.y + vertical * vertical_speed * delta)

	if dir.length_squared() > 0.0001:
		var target_yaw := atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-turn_sharpness * delta))

	DebugTools.watch("rig.position", "%.2f, %.2f, %.2f" % [global_position.x, global_position.y, global_position.z])

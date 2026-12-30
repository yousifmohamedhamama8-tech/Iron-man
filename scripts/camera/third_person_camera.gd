class_name ThirdPersonCamera
extends Node3D
## Third-person orbit camera foundation.
##
## Hierarchy (see scenes/camera/third_person_camera.tscn):
##   ThirdPersonCamera (this, follows target position with smoothing)
##     └ YawPivot (rotates around Y)
##         └ PitchPivot (rotates around X)
##             └ SpringArm3D (collision-aware boom, pulls in when blocked)
##                 └ Camera3D
##
## Input: mouse drag / captured mouse, touch drag on the right side of the
## screen, pinch & mouse wheel zoom, gamepad right stick.
## The future player character only needs to be assigned as `target`.

@export var target: Node3D
@export var target_offset := Vector3(0.0, 1.6, 0.0)  ## Pivot height (approx. shoulder level of a ~1.9 m hero)
@export var shoulder_offset := 0.45  ## Over-the-shoulder lateral offset (m)
@export_range(0.0, 30.0) var follow_sharpness := 12.0

@export_group("Distance")
@export var distance := 4.5
@export var min_distance := 1.5
@export var max_distance := 14.0
@export var zoom_step := 0.6
@export_range(0.0, 30.0) var zoom_sharpness := 10.0

@export_group("Rotation")
@export var mouse_sensitivity := 0.25  ## degrees per pixel
@export var touch_sensitivity := 0.2  ## degrees per pixel
@export var gamepad_sensitivity := 140.0  ## degrees per second
@export var min_pitch := -70.0
@export var max_pitch := 50.0
@export var invert_y := false

@onready var yaw_pivot: Node3D = $YawPivot
@onready var pitch_pivot: Node3D = $YawPivot/PitchPivot
@onready var spring_arm: SpringArm3D = $YawPivot/PitchPivot/SpringArm3D
@onready var camera: Camera3D = $YawPivot/PitchPivot/SpringArm3D/Camera3D

var yaw := 0.0
var pitch := -15.0
var _target_distance := 4.5
var _touch_points: Dictionary = {}  # index -> position (only touches owned by the camera)
var _pinch_start_dist := 0.0
var _pinch_start_zoom := 0.0


func _ready() -> void:
	_target_distance = distance
	spring_arm.spring_length = distance
	spring_arm.position.x = shoulder_offset
	if target:
		global_position = target.global_position + target_offset
	_apply_rotation()
	camera.make_current()


## Instantly places the camera behind the target (used on spawn / reset).
func snap_to_target() -> void:
	if target:
		global_position = target.global_position + target_offset
	yaw = rad_to_deg(target.global_rotation.y) if target else 0.0
	pitch = -15.0
	_apply_rotation()


## Horizontal forward direction of the camera, for camera-relative movement.
func get_flat_forward() -> Vector3:
	var f := -yaw_pivot.global_basis.z
	f.y = 0.0
	return f.normalized()


func get_flat_right() -> Vector3:
	var r := yaw_pivot.global_basis.x
	r.y = 0.0
	return r.normalized()


func _unhandled_input(event: InputEvent) -> void:
	# Mouse look: when captured, or while right/left button dragging on desktop.
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_rotate_by(mm.relative * mouse_sensitivity)
	elif event is InputEventMouseButton and event.is_pressed():
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_distance -= zoom_step
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_distance += zoom_step
		_target_distance = clampf(_target_distance, min_distance, max_distance)

	# Touch look: any touch not consumed by UI (the joystick handles its own).
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_points[st.index] = st.position
		else:
			_touch_points.erase(st.index)
		_pinch_start_dist = 0.0
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touch_points.has(sd.index):
			return
		_touch_points[sd.index] = sd.position
		if _touch_points.size() >= 2:
			_handle_pinch()
		else:
			_rotate_by(sd.relative * touch_sensitivity)


func _handle_pinch() -> void:
	var pts: Array = _touch_points.values()
	var d: float = (pts[0] as Vector2).distance_to(pts[1])
	if _pinch_start_dist <= 0.0:
		_pinch_start_dist = d
		_pinch_start_zoom = _target_distance
		return
	_target_distance = clampf(_pinch_start_zoom * _pinch_start_dist / maxf(d, 1.0), min_distance, max_distance)


func _rotate_by(delta_deg: Vector2) -> void:
	yaw -= delta_deg.x
	pitch += (delta_deg.y if invert_y else -delta_deg.y)
	pitch = clampf(pitch, min_pitch, max_pitch)
	_apply_rotation()


func _apply_rotation() -> void:
	yaw = fposmod(yaw, 360.0)
	yaw_pivot.rotation_degrees.y = yaw
	pitch_pivot.rotation_degrees.x = pitch


func _process(delta: float) -> void:
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.15:
		_rotate_by(stick * gamepad_sensitivity * delta)

	if target:
		var desired := target.global_position + target_offset
		global_position = global_position.lerp(desired, 1.0 - exp(-follow_sharpness * delta))

	spring_arm.spring_length = lerpf(spring_arm.spring_length, _target_distance,
			1.0 - exp(-zoom_sharpness * delta))

	DebugTools.watch("camera.yaw/pitch", "%.1f / %.1f" % [yaw, pitch])
	DebugTools.watch("camera.distance", "%.2f (arm hit: %.2f)" % [_target_distance, spring_arm.get_hit_length()])

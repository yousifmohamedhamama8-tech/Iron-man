class_name ThirdPersonCamera
extends Node3D
## Third-person orbit camera with dynamic ground, hover, cruise flight, and combat
## aim profiles, speed-reactive FOV, trauma micro-shake, aiming raycast, and ground
## clearance clamping. Preserves all Phase 1 public methods and exports.

enum CameraMode {
	GROUND,
	FLIGHT_HOVER,
	FLIGHT_CRUISE,
	COMBAT_AIM,
}

@export var target: Node3D
@export var target_offset := Vector3(0.0, 1.55, 0.0)
@export var shoulder_offset := 0.48
@export_range(0.0, 30.0) var follow_sharpness := 12.0

@export_group("Distance")
@export var distance := 4.5
@export var min_distance := 1.4
@export var max_distance := 16.0
@export var zoom_step := 0.6
@export_range(0.0, 30.0) var zoom_sharpness := 10.0

@export_group("Rotation")
@export var mouse_sensitivity := 0.25
@export var touch_sensitivity := 0.2
@export var gamepad_sensitivity := 140.0
@export var min_pitch := -70.0
@export var max_pitch := 50.0
@export var invert_y := false

@onready var yaw_pivot: Node3D = $YawPivot
@onready var pitch_pivot: Node3D = $YawPivot/PitchPivot
@onready var spring_arm: SpringArm3D = $YawPivot/PitchPivot/SpringArm3D
@onready var camera: Camera3D = $YawPivot/PitchPivot/SpringArm3D/Camera3D

var yaw := 0.0
var pitch := -12.0
var mode: CameraMode = CameraMode.GROUND
var manual_override := false

var _target_distance := 4.5
var _mode_offset := Vector3(0.0, 1.55, 0.0)
var _mode_shoulder := 0.48
var _mode_fov := 65.0
var _user_zoom_offset := 0.0
var _shake_trauma := 0.0
var _shake_time := 0.0
var _touch_points: Dictionary = {}
var _pinch_start_dist := 0.0
var _pinch_start_zoom := 0.0


func _ready() -> void:
	_target_distance = distance
	_mode_offset = target_offset
	_mode_shoulder = shoulder_offset
	spring_arm.spring_length = distance
	spring_arm.position.x = shoulder_offset
	if target:
		global_position = target.global_position + target_offset
	_apply_rotation()
	camera.make_current()


func set_mode(new_mode: CameraMode, speed_mps: float = 0.0) -> void:
	if manual_override:
		return
	mode = new_mode
	match mode:
		CameraMode.GROUND:
			_target_distance = clampf(4.5 + _user_zoom_offset, min_distance, max_distance)
			_mode_offset = Vector3(0.0, 1.55, 0.0)
			_mode_shoulder = 0.48
			_mode_fov = 64.0
		CameraMode.FLIGHT_HOVER:
			_target_distance = clampf(5.4 + _user_zoom_offset, min_distance, max_distance)
			_mode_offset = Vector3(0.0, 1.48, 0.0)
			_mode_shoulder = 0.55
			_mode_fov = 68.0
		CameraMode.FLIGHT_CRUISE:
			var boost_extra := clampf((speed_mps - 15.0) * 0.06, 0.0, 2.0)
			_target_distance = clampf(6.8 + boost_extra + _user_zoom_offset, min_distance, max_distance)
			_mode_offset = Vector3(0.0, 1.25, 0.0)
			_mode_shoulder = 0.25
			_mode_fov = 72.0 + clampf((speed_mps - 12.0) * 0.45, 0.0, 14.0)
		CameraMode.COMBAT_AIM:
			_target_distance = clampf(3.6 + _user_zoom_offset, min_distance, max_distance)
			_mode_offset = Vector3(0.0, 1.60, 0.0)
			_mode_shoulder = 0.72
			_mode_fov = 58.0


func add_shake(amount: float) -> void:
	_shake_trauma = clampf(_shake_trauma + amount, 0.0, 1.0)


func get_aim_point(max_dist: float = 160.0, exclude_rids: Array[RID] = []) -> Vector3:
	if not camera:
		return global_position + Vector3(0, 0, -50)
	var origin := camera.global_position
	var dir := -camera.global_basis.z
	var to := origin + dir * max_dist
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin, to)
	q.collision_mask = 1 | 4 | 8
	q.exclude = exclude_rids
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return hit.position
	return to


func snap_to_target() -> void:
	if target:
		global_position = target.global_position + target_offset
	yaw = rad_to_deg(target.global_rotation.y) if target else 0.0
	pitch = -12.0
	_apply_rotation()


func get_flat_forward() -> Vector3:
	var f := -yaw_pivot.global_basis.z
	f.y = 0.0
	return f.normalized()


func get_flat_right() -> Vector3:
	var r := yaw_pivot.global_basis.x
	r.y = 0.0
	return r.normalized()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_rotate_by(mm.relative * mouse_sensitivity)
	elif event is InputEventMouseButton and event.is_pressed():
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_user_zoom_offset = clampf(_user_zoom_offset - zoom_step, -2.5, 8.0)
			_target_distance = clampf(_target_distance - zoom_step, min_distance, max_distance)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_user_zoom_offset = clampf(_user_zoom_offset + zoom_step, -2.5, 8.0)
			_target_distance = clampf(_target_distance + zoom_step, min_distance, max_distance)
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
	_user_zoom_offset = _target_distance - 4.5


func _rotate_by(delta_deg: Vector2) -> void:
	yaw -= delta_deg.x
	pitch += (delta_deg.y if invert_y else -delta_deg.y)
	pitch = clampf(pitch, min_pitch, max_pitch)
	_apply_rotation()


func _apply_rotation() -> void:
	yaw = fposmod(yaw, 360.0)
	yaw_pivot.rotation_degrees.y = yaw
	pitch_pivot.rotation_degrees.x = pitch
	if spring_arm and pitch > 0.5:
		var safe_len := maxf(0.4, (global_position.y - 0.35) / maxf(sin(deg_to_rad(pitch)), 0.01))
		spring_arm.spring_length = minf(spring_arm.spring_length, safe_len)


func _process(delta: float) -> void:
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.15:
		_rotate_by(stick * gamepad_sensitivity * delta)

	target_offset = target_offset.lerp(_mode_offset, 1.0 - exp(-8.0 * delta))
	if target:
		var desired := target.global_position + target_offset
		global_position = global_position.lerp(desired, 1.0 - exp(-follow_sharpness * delta))

	var desired_len := lerpf(spring_arm.spring_length, _target_distance, 1.0 - exp(-zoom_sharpness * delta))
	# Prevent spring arm from piercing the ground plane at y = 0 (even when pitched steeply upward)
	if pitch > 0.5:
		var sin_p := sin(deg_to_rad(pitch))
		var safe_len := maxf(0.4, (global_position.y - 0.35) / maxf(sin_p, 0.01))
		desired_len = minf(desired_len, safe_len)
	spring_arm.spring_length = desired_len
	spring_arm.position.x = lerpf(spring_arm.position.x, _mode_shoulder, 1.0 - exp(-8.0 * delta))
	camera.fov = lerpf(camera.fov, _mode_fov, 1.0 - exp(-6.0 * delta))

	# Trauma shake
	if _shake_trauma > 0.001:
		_shake_trauma = maxf(0.0, _shake_trauma - delta * 2.2)
		_shake_time += delta * 42.0
		var mag := _shake_trauma * _shake_trauma * 0.14
		camera.h_offset = sin(_shake_time * 1.7) * mag
		camera.v_offset = cos(_shake_time * 2.3) * mag
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	# Enforce minimum world height after spring arm placement
	if camera.global_position.y < 0.35:
		camera.global_position.y = 0.35

	DebugTools.watch("camera.yaw/pitch", "%.1f / %.1f" % [yaw, pitch])
	DebugTools.watch("camera.distance", "%.2f (arm hit: %.2f)" % [_target_distance, spring_arm.get_hit_length()])

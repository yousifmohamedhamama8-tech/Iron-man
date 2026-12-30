class_name Mark85Character
extends CharacterBody3D
## Playable Iron Man Mark 85 character controller.
## Handles ground locomotion (idle/walk/run/crouch/jump/fall/land), full physical
## 3D flight (takeoff/hover/cruise/boost/strafe/ascend/descend/landing), suit
## mechanisms, thrusters, weapons, targeting, audio, and camera coordination.

enum LocomotionState {
	GROUND_IDLE,
	GROUND_WALK,
	GROUND_RUN,
	GROUND_CROUCH,
	GROUND_JUMP,
	GROUND_FALL,
	GROUND_LAND,
	FLIGHT_TAKEOFF,
	FLIGHT_HOVER,
	FLIGHT_CRUISE,
	FLIGHT_LANDING,
}

signal state_changed(new_state: LocomotionState)

@export var camera_rig: ThirdPersonCamera

@export_group("Ground Movement")
@export var walk_speed := 4.4
@export var run_speed := 8.8
@export var crouch_speed := 2.4
@export var ground_accel := 18.0
@export var ground_friction := 16.0
@export var jump_velocity := 9.2
@export var gravity := 22.0
@export var turn_sharpness := 12.0

@export_group("Flight Movement")
@export var flight_hover_speed := 10.5
@export var flight_cruise_speed := 24.0
@export var flight_boost_speed := 44.0
@export var flight_vertical_speed := 12.0
@export var flight_accel := 8.5
@export var flight_drag := 4.8

@onready var visual_root: Node3D = $VisualRoot
@onready var stats: Mark85SuitStats = $SuitStats
@onready var anim_ctrl: Mark85AnimationController = $AnimationController
@onready var suit_mech: Mark85SuitMechanisms = $SuitMechanisms
@onready var thrusters: Mark85ThrusterVFX = $ThrusterVFX
@onready var weapons: Mark85WeaponSystem = $WeaponSystem
@onready var audio_ctrl: Mark85AudioController = $AudioController
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

var state: LocomotionState = LocomotionState.GROUND_IDLE
var is_flying := false
var is_crouching := false
var is_boosting := false

## Touch inputs written by Mark85TouchControls
var touch_move := Vector2.ZERO
var touch_vertical := 0.0
var touch_boost := false

var _spawn_transform: Transform3D
var _state_timer := 0.0
var _step_accum := 0.0
var _was_on_floor := true
var _smooth_bank := 0.0
var _smooth_pitch := 0.0
var _combat_timer := 0.0


func _ready() -> void:
	_spawn_transform = global_transform
	anim_ctrl.initialize(visual_root)
	suit_mech.initialize(visual_root, stats, anim_ctrl, audio_ctrl)
	thrusters.initialize(anim_ctrl.skeleton, self)
	weapons.initialize(self, stats, anim_ctrl, suit_mech, thrusters, audio_ctrl, camera_rig)
	weapons.weapon_fired.connect(func(_w: String) -> void: _combat_timer = 1.6)
	DebugTools.log_info("Mark85", "Ready | bones=%d | anims=%d | mats=%d | sfx=%d" % [
		anim_ctrl.skeleton.get_bone_count() if anim_ctrl.skeleton else 0,
		anim_ctrl.get_animation_list().size(),
		suit_mech.get_material_names().size(),
		audio_ctrl.get_loaded_count(),
	])


func set_camera_rig(rig: ThirdPersonCamera) -> void:
	camera_rig = rig
	if weapons:
		weapons.camera_rig = rig


func reset_to_spawn() -> void:
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	is_flying = false
	is_crouching = false
	is_boosting = false
	_combat_timer = 0.0
	stats.reset_all()
	suit_mech.set_helmet_open(false)
	weapons.clear_target_lock()
	anim_ctrl.cancel_suit_sequence()
	_set_state(LocomotionState.GROUND_IDLE)
	anim_ctrl.play_state_anim("idle", 0.0, 1.0)
	if camera_rig:
		camera_rig.snap_to_target()
	DebugTools.log_info("Mark85", "Reset to spawn")


func get_altitude() -> float:
	return maxf(0.0, global_position.y)


func get_speed_mps() -> float:
	return velocity.length()


func get_mode_name() -> String:
	if is_boosting and is_flying:
		return "BOOST"
	match state:
		LocomotionState.FLIGHT_TAKEOFF: return "TAKEOFF"
		LocomotionState.FLIGHT_HOVER: return "HOVER"
		LocomotionState.FLIGHT_CRUISE: return "FLIGHT"
		LocomotionState.FLIGHT_LANDING: return "LANDING"
		LocomotionState.GROUND_CROUCH: return "CROUCH"
		LocomotionState.GROUND_RUN: return "RUN"
		LocomotionState.GROUND_WALK: return "WALK"
		LocomotionState.GROUND_JUMP: return "JUMP"
		LocomotionState.GROUND_FALL: return "FALL"
		_: return "GROUND"


func toggle_flight() -> void:
	if is_flying:
		is_flying = false
		is_boosting = false
		if is_on_floor():
			_set_state(LocomotionState.GROUND_IDLE)
		else:
			_set_state(LocomotionState.FLIGHT_LANDING)
		return
	if not stats.arc_reactor_active or not stats.suit_equipped:
		return
	is_flying = true
	is_crouching = false
	velocity.y = maxf(velocity.y, 6.2)
	_state_timer = 0.45
	_set_state(LocomotionState.FLIGHT_TAKEOFF)
	audio_ctrl.play_sfx("thruster_ignite")
	if camera_rig:
		camera_rig.add_shake(0.22)


func trigger_jump() -> void:
	if is_flying:
		return
	if is_on_floor():
		is_crouching = false
		velocity.y = jump_velocity
		_set_state(LocomotionState.GROUND_JUMP)
		audio_ctrl.play_sfx("jump_launch")
	elif stats.arc_reactor_active and stats.suit_equipped:
		# Pressing jump mid-air engages repulsor flight!
		toggle_flight()


func toggle_crouch() -> void:
	if is_flying:
		return
	is_crouching = not is_crouching
	_update_collider_height()


func fire_left_repulsor() -> bool:
	return weapons.fire_left()


func fire_right_repulsor() -> bool:
	return weapons.fire_right()


func fire_dual_repulsor() -> bool:
	return weapons.fire_dual()


func begin_charge_attack() -> bool:
	return weapons.begin_charge()


func release_charge_attack() -> bool:
	return weapons.release_charge()


func launch_missiles() -> bool:
	return weapons.launch_missiles(2)


func toggle_target_lock() -> void:
	weapons.toggle_target_lock()


func toggle_helmet() -> void:
	suit_mech.toggle_helmet()


func toggle_arc_reactor() -> void:
	suit_mech.toggle_arc_reactor()
	if not stats.arc_reactor_active and is_flying:
		is_flying = false
		is_boosting = false
		_set_state(LocomotionState.GROUND_FALL)


func toggle_suit_assembly() -> void:
	if is_flying:
		is_flying = false
	suit_mech.toggle_suit_assembly()


func apply_test_damage(amount: float = 25.0) -> void:
	stats.apply_damage(amount)
	if camera_rig:
		camera_rig.add_shake(0.32)


func repair_suit() -> void:
	stats.repair_suit(100.0)


func _update_collider_height() -> void:
	var cap := collision_shape.shape as CapsuleShape3D
	if cap:
		cap.height = 1.25 if is_crouching else 1.90
		collision_shape.position.y = cap.height * 0.5


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_flight"):
		toggle_flight()
	elif event.is_action_pressed("jump") and not is_flying:
		trigger_jump()
	elif event.is_action_pressed("crouch"):
		toggle_crouch()
	elif event.is_action_pressed("fire_repulsor_left"):
		fire_left_repulsor()
	elif event.is_action_pressed("fire_repulsor_right"):
		fire_right_repulsor()
	elif event.is_action_pressed("fire_repulsor_dual"):
		fire_dual_repulsor()
	elif event.is_action_pressed("charge_attack"):
		begin_charge_attack()
	elif event.is_action_released("charge_attack"):
		release_charge_attack()
	elif event.is_action_pressed("launch_missile"):
		launch_missiles()
	elif event.is_action_pressed("target_lock"):
		toggle_target_lock()
	elif event.is_action_pressed("toggle_helmet"):
		toggle_helmet()
	elif event.is_action_pressed("toggle_arc_reactor"):
		toggle_arc_reactor()
	elif event.is_action_pressed("toggle_suit_assembly"):
		toggle_suit_assembly()
	elif event.is_action_pressed("debug_test_damage"):
		apply_test_damage(25.0)
	elif event.is_action_pressed("debug_repair_suit"):
		repair_suit()
	elif event.is_action_pressed("debug_reset_rig"):
		reset_to_spawn()


func _physics_process(delta: float) -> void:
	_state_timer = maxf(0.0, _state_timer - delta)
	_combat_timer = maxf(0.0, _combat_timer - delta)

	# Force safe fall if Arc Reactor powers down mid-flight
	if is_flying and (not stats.arc_reactor_active or not stats.suit_equipped):
		is_flying = false
		is_boosting = false

	var move_in := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if touch_move.length() > move_in.length():
		move_in = touch_move
	var vert_in := Input.get_axis("move_down", "move_up")
	if absf(touch_vertical) > absf(vert_in):
		vert_in = touch_vertical
	var want_fast := Input.is_action_pressed("move_fast") or touch_boost or touch_move.length() > 0.85

	var cam_fwd := camera_rig.get_flat_forward() if camera_rig else -global_basis.z
	var cam_right := camera_rig.get_flat_right() if camera_rig else global_basis.x
	var wish_dir := (cam_right * move_in.x - cam_fwd * move_in.y)
	if wish_dir.length_squared() > 1.0:
		wish_dir = wish_dir.normalized()

	if is_flying:
		_process_flight(delta, wish_dir, vert_in, want_fast)
	else:
		_process_ground(delta, wish_dir, want_fast)

	move_and_slide()

	# Detect landing transition
	var on_floor_now := is_on_floor()
	if on_floor_now and not _was_on_floor:
		if is_flying and state == LocomotionState.FLIGHT_LANDING:
			is_flying = false
		_state_timer = 0.45
		_set_state(LocomotionState.GROUND_LAND)
		audio_ctrl.play_sfx("land_heavy")
		if camera_rig:
			camera_rig.add_shake(0.28)
	_was_on_floor = on_floor_now

	_update_subsystems(delta, move_in)


func _process_ground(delta: float, wish_dir: Vector3, want_fast: bool) -> void:
	is_boosting = false
	var target_spd := crouch_speed if is_crouching else (run_speed if want_fast else walk_speed)
	var target_vel := wish_dir * target_spd
	var accel := ground_accel if wish_dir.length_squared() > 0.01 else ground_friction
	velocity.x = move_toward(velocity.x, target_vel.x, accel * delta)
	velocity.z = move_toward(velocity.z, target_vel.z, accel * delta)

	if not is_on_floor():
		velocity.y -= gravity * delta
		if velocity.y < -0.5 and state != LocomotionState.FLIGHT_LANDING:
			_set_state(LocomotionState.GROUND_FALL)
	else:
		velocity.y = maxf(velocity.y, -0.5)
		if _state_timer <= 0.0:
			var h_spd := Vector2(velocity.x, velocity.z).length()
			if is_crouching:
				_set_state(LocomotionState.GROUND_CROUCH)
			elif h_spd > 5.8:
				_set_state(LocomotionState.GROUND_RUN)
			elif h_spd > 0.4:
				_set_state(LocomotionState.GROUND_WALK)
			else:
				_set_state(LocomotionState.GROUND_IDLE)

	# Smoothly rotate character toward movement or camera when fighting
	if wish_dir.length_squared() > 0.04:
		var tyaw := atan2(-wish_dir.x, -wish_dir.z)
		rotation.y = lerp_angle(rotation.y, tyaw, 1.0 - exp(-turn_sharpness * delta))
	elif _combat_timer > 0.0 and camera_rig:
		var cyaw := atan2(-camera_rig.get_flat_forward().x, -camera_rig.get_flat_forward().z)
		rotation.y = lerp_angle(rotation.y, cyaw, 1.0 - exp(-turn_sharpness * 1.4 * delta))

	# Footsteps synced to ground speed
	if is_on_floor() and Vector2(velocity.x, velocity.z).length() > 0.8:
		_step_accum += Vector2(velocity.x, velocity.z).length() * delta
		var stride := 2.4 if want_fast else 1.85
		if _step_accum >= stride:
			_step_accum = 0.0
			audio_ctrl.play_sfx("footstep_metal", -6.0, randf_range(0.92, 1.08))
	else:
		_step_accum = 0.0


func _process_flight(delta: float, wish_dir: Vector3, vert_in: float, want_fast: bool) -> void:
	is_boosting = want_fast and wish_dir.length_squared() > 0.1 and stats.energy > 2.0
	if is_boosting:
		stats.drain_energy_continuous(5.5 * delta)

	var horiz_spd := flight_boost_speed if is_boosting else (flight_cruise_speed if wish_dir.length_squared() > 0.2 else flight_hover_speed)
	var target_vel := wish_dir * horiz_spd
	target_vel.y = vert_in * (flight_vertical_speed * (1.45 if is_boosting else 1.0))

	var rate := flight_accel if (wish_dir.length_squared() > 0.01 or absf(vert_in) > 0.05) else flight_drag
	velocity = velocity.lerp(target_vel, 1.0 - exp(-rate * delta))

	# Gentle safety floor clamp so descending smoothly lands
	if is_on_floor() and vert_in < -0.2:
		is_flying = false
		is_boosting = false
		_state_timer = 0.4
		_set_state(LocomotionState.GROUND_LAND)
		return

	if _state_timer <= 0.0:
		var spd := Vector2(velocity.x, velocity.z).length()
		if spd > 4.5:
			_set_state(LocomotionState.FLIGHT_CRUISE)
		else:
			_set_state(LocomotionState.FLIGHT_HOVER)

	# Align yaw smoothly toward camera/flight direction
	if wish_dir.length_squared() > 0.04:
		var tyaw := atan2(-wish_dir.x, -wish_dir.z)
		rotation.y = lerp_angle(rotation.y, tyaw, 1.0 - exp(-turn_sharpness * 0.85 * delta))
	elif camera_rig:
		var cyaw := atan2(-camera_rig.get_flat_forward().x, -camera_rig.get_flat_forward().z)
		rotation.y = lerp_angle(rotation.y, cyaw, 1.0 - exp(-turn_sharpness * 0.45 * delta))


func _update_subsystems(delta: float, move_in: Vector2) -> void:
	# Choose animation state
	var h_spd := Vector2(velocity.x, velocity.z).length()
	match state:
		LocomotionState.GROUND_IDLE: anim_ctrl.play_state_anim("idle", 0.2, 1.0)
		LocomotionState.GROUND_WALK: anim_ctrl.play_state_anim("walk", 0.16, clampf(h_spd / walk_speed, 0.75, 1.3))
		LocomotionState.GROUND_RUN: anim_ctrl.play_state_anim("run", 0.14, clampf(h_spd / run_speed, 0.85, 1.35))
		LocomotionState.GROUND_CROUCH:
			anim_ctrl.play_state_anim("crouch_walk" if h_spd > 0.35 else "crouch_idle", 0.16, 1.0)
		LocomotionState.GROUND_JUMP: anim_ctrl.play_state_anim("jump_start", 0.08, 1.0)
		LocomotionState.GROUND_FALL: anim_ctrl.play_state_anim("fall_loop", 0.15, 1.0)
		LocomotionState.GROUND_LAND: anim_ctrl.play_state_anim("land", 0.08, 1.0)
		LocomotionState.FLIGHT_TAKEOFF: anim_ctrl.play_state_anim("flight_takeoff", 0.12, 1.0)
		LocomotionState.FLIGHT_HOVER: anim_ctrl.play_state_anim("flight_hover", 0.22, 1.0)
		LocomotionState.FLIGHT_LANDING: anim_ctrl.play_state_anim("flight_land", 0.15, 1.0)
		LocomotionState.FLIGHT_CRUISE:
			if move_in.y > 0.35:
				anim_ctrl.play_state_anim("flight_backward", 0.2, 1.0)
			elif absf(move_in.x) > absf(move_in.y) + 0.2:
				anim_ctrl.play_state_anim("flight_strafe_left" if move_in.x < 0.0 else "flight_strafe_right", 0.2, 1.0)
			else:
				anim_ctrl.play_state_anim("flight_forward", 0.22, 1.2 if is_boosting else 1.0)

	# Head look tracking toward camera forward
	if camera_rig:
		var fwd := camera_rig.get_flat_forward()
		var local_fwd := global_basis.inverse() * fwd
		anim_ctrl.head_aim_yaw = clampf(atan2(-local_fwd.x, -local_fwd.z), -0.75, 0.75) * 0.65
		anim_ctrl.head_aim_pitch = clampf(deg_to_rad(camera_rig.pitch + 12.0), -0.45, 0.45)

	# Flight banking & back stabilizer flaps
	var target_bank := clampf(-move_in.x * 0.32, -0.35, 0.35) if is_flying else 0.0
	var target_pitch := clampf(velocity.y * 0.02, -0.25, 0.25) if state == LocomotionState.FLIGHT_CRUISE else 0.0
	_smooth_bank = lerpf(_smooth_bank, target_bank, 1.0 - exp(-6.0 * delta))
	_smooth_pitch = lerpf(_smooth_pitch, target_pitch, 1.0 - exp(-5.0 * delta))
	anim_ctrl.flight_bank_roll = _smooth_bank
	anim_ctrl.flight_pitch = _smooth_pitch
	anim_ctrl.back_flap_target = 1.0 if (is_flying and (is_boosting or velocity.length() > 14.0)) else (0.45 if is_flying else 0.0)
	anim_ctrl.update_animation(delta)

	# Thruster VFX & Audio
	var boot_t := 0.0
	var palm_t := 0.0
	if is_flying:
		boot_t = 1.65 if is_boosting else (1.15 if state == LocomotionState.FLIGHT_CRUISE else 0.85)
		palm_t = 0.75 if state == LocomotionState.FLIGHT_HOVER else 0.55
	elif state == LocomotionState.GROUND_JUMP and velocity.y > 0.5:
		boot_t = 0.75
		palm_t = 0.25
	thrusters.target_boot_intensity = boot_t
	thrusters.target_palm_intensity = palm_t
	thrusters.boost_factor = 1.0 if is_boosting else 0.0
	thrusters.ground_distance = get_altitude()
	thrusters.update_vfx(delta, global_position, is_flying and (is_boosting or velocity.length() > 12.0))
	suit_mech.set_boot_glow(boot_t)
	audio_ctrl.update_thruster_loop(boot_t * 0.65, 1.0 if is_boosting else 0.0)

	# Camera mode synchronization
	if camera_rig and camera_rig.has_method("set_mode"):
		if _combat_timer > 0.0 or weapons.is_charging:
			camera_rig.set_mode(ThirdPersonCamera.CameraMode.COMBAT_AIM, get_speed_mps())
		elif is_flying and (state == LocomotionState.FLIGHT_CRUISE or is_boosting):
			camera_rig.set_mode(ThirdPersonCamera.CameraMode.FLIGHT_CRUISE, get_speed_mps())
		elif is_flying:
			camera_rig.set_mode(ThirdPersonCamera.CameraMode.FLIGHT_HOVER, get_speed_mps())
		else:
			camera_rig.set_mode(ThirdPersonCamera.CameraMode.GROUND, get_speed_mps())

	# Debug telemetry watches
	DebugTools.watch("mark85.mode", get_mode_name())
	DebugTools.watch("mark85.pos", "%.1f, %.1f, %.1f" % [global_position.x, global_position.y, global_position.z])
	DebugTools.watch("mark85.speed", "%.1f m/s (%.0f km/h)" % [get_speed_mps(), get_speed_mps() * 3.6])
	DebugTools.watch("mark85.suit", "HP %.0f | ARM %.0f | EN %.0f | MSL %d" % [stats.health, stats.armor_integrity, stats.energy, stats.missile_ammo])


func _set_state(new_state: LocomotionState) -> void:
	if state == new_state:
		return
	state = new_state
	state_changed.emit(new_state)

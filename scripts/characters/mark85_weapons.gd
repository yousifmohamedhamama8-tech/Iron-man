class_name Mark85WeaponSystem
extends Node
## Implements all Mark 85 weapons & targeting:
## - Left / Right / Dual Repulsors
## - Hold-to-charge Energy / Unibeam Attack
## - Shoulder Micro-Missile Salvo (with pod pop-open animation)
## - Target Aiming (camera raycast) & Target Locking (targetable nodes OR 3D aim lock)
## - Full cooldowns, energy costs, recoil shake, animations, and SFX.

const REPULSOR_SCENE := preload("res://scenes/weapons/repulsor_projectile.tscn")
const MISSILE_SCENE := preload("res://scenes/weapons/micro_missile.tscn")

signal weapon_fired(weapon_name: String)
signal target_lock_changed(locked: bool, label: String)

const REPULSOR_CD := 0.28
const DUAL_CD := 0.58
const CHARGE_CD := 1.4
const MISSILE_CD := 2.4
const CHARGE_TIME := 1.15

var stats: Mark85SuitStats
var anim_ctrl: Mark85AnimationController
var suit_mech: Mark85SuitMechanisms
var thrusters: Mark85ThrusterVFX
var audio_ctrl: Mark85AudioController
var camera_rig: ThirdPersonCamera
var owner_body: CharacterBody3D

var left_cd := 0.0
var right_cd := 0.0
var dual_cd := 0.0
var charge_cd := 0.0
var missile_cd := 0.0

var is_charging := false
var charge_progress := 0.0

var has_target_lock := false
var locked_node: Node3D
var locked_point := Vector3.ZERO
var locked_label := ""


func initialize(
	p_owner: CharacterBody3D,
	p_stats: Mark85SuitStats,
	p_anim: Mark85AnimationController,
	p_mech: Mark85SuitMechanisms,
	p_thrusters: Mark85ThrusterVFX,
	p_audio: Mark85AudioController,
	p_camera: ThirdPersonCamera
) -> void:
	owner_body = p_owner
	stats = p_stats
	anim_ctrl = p_anim
	suit_mech = p_mech
	thrusters = p_thrusters
	audio_ctrl = p_audio
	camera_rig = p_camera


func _process(delta: float) -> void:
	left_cd = maxf(0.0, left_cd - delta)
	right_cd = maxf(0.0, right_cd - delta)
	dual_cd = maxf(0.0, dual_cd - delta)
	charge_cd = maxf(0.0, charge_cd - delta)
	missile_cd = maxf(0.0, missile_cd - delta)

	if is_charging:
		if not stats.arc_reactor_active or not stats.suit_equipped:
			cancel_charge()
		else:
			charge_progress = minf(1.0, charge_progress + delta / CHARGE_TIME)
			stats.drain_energy_continuous(14.0 * delta)
			if thrusters:
				thrusters.reactor_charge_ratio = charge_progress
				thrusters.left_palm_boost = 0.6 + charge_progress * 0.9
				thrusters.right_palm_boost = 0.6 + charge_progress * 0.9
			if anim_ctrl:
				anim_ctrl.set_charge_pose(true)
	elif thrusters:
		thrusters.reactor_charge_ratio = move_toward(thrusters.reactor_charge_ratio, 0.0, delta * 5.0)

	if has_target_lock and locked_node and not is_instance_valid(locked_node):
		clear_target_lock()


func _get_aim_point() -> Vector3:
	if has_target_lock:
		if locked_node and is_instance_valid(locked_node):
			return locked_node.global_position + Vector3(0.0, 1.0, 0.0)
		return locked_point
	var excl: Array[RID] = [owner_body.get_rid()] if owner_body else []
	if camera_rig and camera_rig.has_method("get_aim_point"):
		return camera_rig.get_aim_point(160.0, excl)
	if owner_body:
		return owner_body.global_position + (-owner_body.global_basis.z * 60.0) + Vector3(0, 1.4, 0)
	return Vector3(0, 1.4, -60)


func fire_left() -> bool:
	if left_cd > 0.0 or not stats.consume_energy(8.0):
		return false
	left_cd = REPULSOR_CD
	var origin := thrusters.get_socket_world_pos("left_palm")
	if origin == Vector3.ZERO and owner_body:
		origin = owner_body.global_position + Vector3(-0.35, 1.38, -0.35)
	_spawn_repulsor(origin, _get_aim_point(), 95.0, 26.0, 1.0, Color(0.45, 0.94, 1.0))
	anim_ctrl.trigger_arm_aim("left", 0.50)
	suit_mech.pulse_repulsor_emissive("left", 2.8)
	thrusters.left_palm_boost = 1.6
	audio_ctrl.play_sfx("repulsor_fire")
	if camera_rig:
		camera_rig.add_shake(0.14)
	weapon_fired.emit("repulsor_left")
	return true


func fire_right() -> bool:
	if right_cd > 0.0 or not stats.consume_energy(8.0):
		return false
	right_cd = REPULSOR_CD
	var origin := thrusters.get_socket_world_pos("right_palm")
	if origin == Vector3.ZERO and owner_body:
		origin = owner_body.global_position + Vector3(0.35, 1.38, -0.35)
	_spawn_repulsor(origin, _get_aim_point(), 95.0, 26.0, 1.0, Color(0.45, 0.94, 1.0))
	anim_ctrl.trigger_arm_aim("right", 0.50)
	suit_mech.pulse_repulsor_emissive("right", 2.8)
	thrusters.right_palm_boost = 1.6
	audio_ctrl.play_sfx("repulsor_fire")
	if camera_rig:
		camera_rig.add_shake(0.14)
	weapon_fired.emit("repulsor_right")
	return true


func fire_dual() -> bool:
	if dual_cd > 0.0 or not stats.consume_energy(16.0):
		return false
	dual_cd = DUAL_CD
	left_cd = maxf(left_cd, 0.25)
	right_cd = maxf(right_cd, 0.25)
	var aim := _get_aim_point()
	var ol := thrusters.get_socket_world_pos("left_palm")
	var or_p := thrusters.get_socket_world_pos("right_palm")
	if ol == Vector3.ZERO:
		ol = owner_body.global_position + Vector3(-0.35, 1.38, -0.35)
	if or_p == Vector3.ZERO:
		or_p = owner_body.global_position + Vector3(0.35, 1.38, -0.35)
	_spawn_repulsor(ol, aim, 102.0, 30.0, 1.25, Color(0.45, 0.96, 1.0))
	_spawn_repulsor(or_p, aim, 102.0, 30.0, 1.25, Color(0.45, 0.96, 1.0))
	anim_ctrl.trigger_arm_aim("dual", 0.65)
	suit_mech.pulse_repulsor_emissive("dual", 3.4)
	thrusters.left_palm_boost = 1.9
	thrusters.right_palm_boost = 1.9
	audio_ctrl.play_sfx("repulsor_fire")
	if camera_rig:
		camera_rig.add_shake(0.26)
	weapon_fired.emit("repulsor_dual")
	return true


func begin_charge() -> bool:
	if is_charging or charge_cd > 0.0 or not stats.arc_reactor_active or not stats.suit_equipped or stats.energy < 15.0:
		return false
	is_charging = true
	charge_progress = 0.0
	anim_ctrl.set_charge_pose(true)
	audio_ctrl.play_sfx("repulsor_charge")
	return true


func release_charge() -> bool:
	if not is_charging:
		return false
	var p := charge_progress
	is_charging = false
	charge_progress = 0.0
	anim_ctrl.set_charge_pose(false)
	if p < 0.25:
		return fire_dual()
	if not stats.consume_energy(18.0 + p * 12.0):
		return false
	charge_cd = CHARGE_CD
	var origin := thrusters.get_socket_world_pos("reactor")
	if origin == Vector3.ZERO and owner_body:
		origin = owner_body.global_position + Vector3(0, 1.39, -0.25)
	var b_scale := 1.8 + p * 2.2
	_spawn_repulsor(origin, _get_aim_point(), 125.0, 60.0 + p * 80.0, b_scale, Color(0.85, 0.98, 1.0))
	anim_ctrl.trigger_arm_aim("dual", 0.85)
	suit_mech.pulse_repulsor_emissive("dual", 4.0)
	thrusters.left_palm_boost = 2.2
	thrusters.right_palm_boost = 2.2
	audio_ctrl.play_sfx("unibeam_fire")
	if camera_rig:
		camera_rig.add_shake(0.45 + p * 0.25)
	weapon_fired.emit("unibeam_charge")
	return true


func cancel_charge() -> void:
	is_charging = false
	charge_progress = 0.0
	if anim_ctrl:
		anim_ctrl.set_charge_pose(false)


func launch_missiles(count: int = 2) -> bool:
	if missile_cd > 0.0 or not stats.consume_missile(count):
		return false
	missile_cd = MISSILE_CD
	anim_ctrl.pulse_missile_pods(1.2)
	audio_ctrl.play_sfx("missile_launch")
	var parent_node := get_tree().current_scene if get_tree() else owner_body.get_parent()
	if not parent_node:
		return false
	var aim := _get_aim_point()
	var excl: Array[RID] = [owner_body.get_rid()] if owner_body else []
	var fwd := (-owner_body.global_basis.z).normalized()
	var right := owner_body.global_basis.x.normalized()
	for i in count:
		var side := -1.0 if (i % 2 == 0) else 1.0
		var spawn_pos := owner_body.global_position + Vector3(0, 1.62, 0) + right * (side * 0.24)
		var launch_dir := (fwd * 0.35 + Vector3.UP * 0.85 + right * side * 0.35).normalized()
		var m := MISSILE_SCENE.instantiate() as MicroMissile
		parent_node.add_child(m)
		m.global_position = spawn_pos
		m.setup(launch_dir, locked_node, aim, excl)
	if camera_rig:
		camera_rig.add_shake(0.22)
	weapon_fired.emit("missile_launch")
	return true


func toggle_target_lock() -> void:
	if has_target_lock:
		clear_target_lock()
		return
	var best_node: Node3D = null
	var best_dist := 140.0
	var fwd := -camera_rig.camera.global_basis.z if camera_rig else -owner_body.global_basis.z
	var cam_pos := camera_rig.camera.global_position if camera_rig else owner_body.global_position + Vector3(0, 1.6, 0)

	for node in get_tree().get_nodes_in_group("targetable"):
		if node is Node3D:
			var to_n := ((node as Node3D).global_position - cam_pos)
			var d := to_n.length()
			if d < best_dist and fwd.dot(to_n.normalized()) > 0.65:
				best_dist = d
				best_node = node as Node3D

	if best_node:
		locked_node = best_node
		locked_point = best_node.global_position
		locked_label = best_node.name.to_upper()
	else:
		# Empty test world: lock directly onto a 3D spatial aim coordinate so lock & homing missiles work!
		locked_node = null
		var excl: Array[RID] = [owner_body.get_rid()] if owner_body else []
		locked_point = camera_rig.get_aim_point(120.0, excl) if camera_rig else owner_body.global_position + (-owner_body.global_basis.z * 45.0)
		locked_label = "SPATIAL LOCK"
	has_target_lock = true
	audio_ctrl.play_sfx("target_lock")
	target_lock_changed.emit(true, locked_label)


func clear_target_lock() -> void:
	has_target_lock = false
	locked_node = null
	locked_label = ""
	target_lock_changed.emit(false, "")


func _spawn_repulsor(origin: Vector3, aim_point: Vector3, spd: float, dmg: float, b_scale: float, col: Color) -> void:
	var parent_node := get_tree().current_scene if get_tree() else owner_body.get_parent()
	if not parent_node:
		return
	var dir := (aim_point - origin).normalized()
	var bolt := REPULSOR_SCENE.instantiate() as RepulsorProjectile
	var excl: Array[RID] = [owner_body.get_rid()] if owner_body else []
	parent_node.add_child(bolt)
	bolt.global_position = origin
	bolt.setup(dir, spd, dmg, b_scale, col, excl)
	bolt.look_at(origin + dir, Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT)

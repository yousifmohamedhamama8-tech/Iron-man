class_name Mark85AnimationController
extends Node
## Drives Mark 85 Skeleton3D + embedded AnimationPlayer clips in MANUAL callback mode
## and layers independent procedural bone overlays on top of blended animations:
## head/helmet aim tracking, faceplate open/close, back stabilizer flaps,
## shoulder missile pods, upper-body repulsor aiming/finger splay, and flight banking.

signal suit_sequence_finished(equipped: bool)

var skeleton: Skeleton3D
var anim_player: AnimationPlayer
var visual_root: Node3D

var current_anim := ""
var faceplate_open_amount := 0.0
var faceplate_target := 0.0
var back_flap_deploy := 0.0
var back_flap_target := 0.0
var missile_pod_open := 0.0
var missile_pod_target := 0.0
var head_aim_yaw := 0.0
var head_aim_pitch := 0.0
var flight_bank_roll := 0.0
var flight_pitch := 0.0

var _aim_left_weight := 0.0
var _aim_right_weight := 0.0
var _aim_left_timer := 0.0
var _aim_right_timer := 0.0
var _charge_active := false
var _suit_seq_active := false
var _suit_seq_equipping := true
var _suit_seq_timer := 0.0
var _suit_seq_duration := 2.4

var _bone_idx: Dictionary = {}
var _rest_pos: Dictionary = {}
var _rest_rot: Dictionary = {}


func initialize(p_visual_root: Node3D) -> void:
	visual_root = p_visual_root
	skeleton = _find_node_of_type(visual_root, "Skeleton3D") as Skeleton3D
	anim_player = _find_node_of_type(visual_root, "AnimationPlayer") as AnimationPlayer

	if skeleton:
		for i in skeleton.get_bone_count():
			var bname := skeleton.get_bone_name(i)
			_bone_idx[bname] = i
			var rest := skeleton.get_bone_rest(i)
			_rest_pos[bname] = rest.origin
			_rest_rot[bname] = rest.basis.get_rotation_quaternion()

	if anim_player:
		anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		# Mark looping clips explicitly in case glTF imported them non-looping
		var loop_clips := ["idle", "walk", "run", "fall", "fall_loop", "crouch_idle", "crouch_walk",
			"flight_hover", "flight_forward", "flight_backward", "flight_strafe_left",
			"flight_strafe_right", "repulsor_charge"]
		for cname: String in loop_clips:
			if anim_player.has_animation(cname):
				anim_player.get_animation(cname).loop_mode = Animation.LOOP_LINEAR
		play_state_anim("idle", 0.0, 1.0)


func _find_node_of_type(root: Node, type_name: String) -> Node:
	if root.get_class() == type_name:
		return root
	for c in root.get_children():
		var found := _find_node_of_type(c, type_name)
		if found:
			return found
	return null


func get_bone_index(bname: String) -> int:
	return _bone_idx.get(bname, -1)


func get_animation_list() -> PackedStringArray:
	if anim_player:
		return anim_player.get_animation_list()
	return PackedStringArray()


func play_state_anim(anim_name: String, blend: float = 0.16, speed: float = 1.0) -> void:
	if not anim_player or _suit_seq_active:
		return
	var target_name := anim_name
	if not anim_player.has_animation(target_name) and target_name.ends_with("_loop"):
		var stripped := target_name.trim_suffix("_loop")
		if anim_player.has_animation(stripped):
			target_name = stripped
	if not anim_player.has_animation(target_name):
		return
	if current_anim == target_name and anim_player.is_playing():
		anim_player.speed_scale = speed
		return
	current_anim = target_name
	anim_player.play(target_name, blend, speed)


func trigger_suit_sequence(equip: bool) -> void:
	if not anim_player:
		return
	var cname := "suit_assemble" if equip else "suit_disassemble"
	if not anim_player.has_animation(cname):
		suit_sequence_finished.emit(equip)
		return
	_suit_seq_active = true
	_suit_seq_equipping = equip
	_suit_seq_timer = 0.0
	_suit_seq_duration = anim_player.get_animation(cname).length
	current_anim = cname
	anim_player.play(cname, 0.1, 1.0)


func is_suit_sequence_playing() -> bool:
	return _suit_seq_active


func cancel_suit_sequence() -> void:
	_suit_seq_active = false
	_suit_seq_timer = 0.0


func trigger_arm_aim(side: String, duration: float = 0.55) -> void:
	if side == "left" or side == "dual":
		_aim_left_timer = maxf(_aim_left_timer, duration)
	if side == "right" or side == "dual":
		_aim_right_timer = maxf(_aim_right_timer, duration)


func set_charge_pose(active: bool) -> void:
	_charge_active = active


func pulse_missile_pods(duration: float = 1.1) -> void:
	missile_pod_target = 1.0
	var tw := create_tween()
	tw.tween_interval(duration)
	tw.tween_callback(func() -> void: missile_pod_target = 0.0)


func update_animation(delta: float) -> void:
	if not anim_player or not skeleton:
		return

	# Advance embedded glTF animation first
	anim_player.advance(delta)

	if _suit_seq_active:
		_suit_seq_timer += delta
		if _suit_seq_timer >= _suit_seq_duration:
			_suit_seq_active = false
			if _suit_seq_equipping:
				play_state_anim("idle", 0.15, 1.0)
			else:
				anim_player.pause()
			suit_sequence_finished.emit(_suit_seq_equipping)
		# Do not overwrite suit assembly keyframe offsets while playing!
		return

	# Update procedural overlay timers
	faceplate_open_amount = move_toward(faceplate_open_amount, faceplate_target, delta * 1.45)
	back_flap_deploy = move_toward(back_flap_deploy, back_flap_target, delta * 3.0)
	missile_pod_open = move_toward(missile_pod_open, missile_pod_target, delta * 4.5)

	if _charge_active:
		_aim_left_timer = maxf(_aim_left_timer, 0.25)
		_aim_right_timer = maxf(_aim_right_timer, 0.25)
	else:
		_aim_left_timer = maxf(0.0, _aim_left_timer - delta)
		_aim_right_timer = maxf(0.0, _aim_right_timer - delta)
	_aim_left_weight = move_toward(_aim_left_weight, 1.0 if _aim_left_timer > 0.0 else 0.0, delta * 8.5)
	_aim_right_weight = move_toward(_aim_right_weight, 1.0 if _aim_right_timer > 0.0 else 0.0, delta * 8.5)

	# 1. Head & neck look tracking (clamped natural arc)
	_apply_additive_rot("Neck", Vector3(head_aim_pitch * 0.35, head_aim_yaw * 0.35, 0.0))
	_apply_additive_rot("Head", Vector3(head_aim_pitch * 0.65, head_aim_yaw * 0.65, 0.0))

	# 2. Helmet faceplate & chin jaw mechanism (always works over any anim!)
	if faceplate_open_amount > 0.001:
		var t := faceplate_open_amount
		var e := t * t * (3.0 - 2.0 * t)
		var fp_off := Vector3(0.0, lerpf(0.0, 0.095, e), lerpf(0.0, -0.045, e))
		if t < 0.35:
			var k := t / 0.35
			fp_off = Vector3(0.0, lerpf(0.0, 0.018, k), lerpf(0.0, 0.042, k))
		_set_pose_offset("Faceplate", fp_off, Vector3(-1.26 * e, 0.0, 0.0))
		_set_pose_offset("HelmetJaw", Vector3(0.0, -0.022 * e, 0.016 * e), Vector3(0.32 * e, 0.0, 0.0))

	# 3. Back stabilizer flaps
	if back_flap_deploy > 0.001:
		var fl := back_flap_deploy
		_apply_additive_rot("BackFlapL", Vector3(-0.55 * fl, 0.38 * fl, 0.0))
		_apply_additive_rot("BackFlapR", Vector3(-0.55 * fl, -0.38 * fl, 0.0))

	# 4. Shoulder micro-missile pods
	if missile_pod_open > 0.001:
		var mp := missile_pod_open
		_apply_additive_pos("ShoulderPodL", Vector3(0.0, 0.055 * mp, 0.022 * mp))
		_apply_additive_pos("ShoulderPodR", Vector3(0.0, 0.055 * mp, 0.022 * mp))

	# 5. Upper-body arm/wrist/finger weapon aiming (works in idle, walk, hover, OR flight!)
	if _aim_left_weight > 0.01:
		_blend_arm_aim("Left", 1.0, _aim_left_weight)
	if _aim_right_weight > 0.01:
		_blend_arm_aim("Right", -1.0, _aim_right_weight)

	# 6. Dynamic flight banking/pitch
	if absf(flight_bank_roll) > 0.001 or absf(flight_pitch) > 0.001:
		_apply_additive_rot("Hips", Vector3(flight_pitch, 0.0, flight_bank_roll))


func _blend_arm_aim(side: String, sx: float, w: float) -> void:
	var ua_name := "%sUpperArm" % side
	var la_name := "%sLowerArm" % side
	var hd_name := "%sHand" % side
	if _bone_idx.has(ua_name):
		var idx: int = _bone_idx[ua_name]
		var target_q := Quaternion.from_euler(Vector3(-1.54, -sx * 0.06, sx * 0.12))
		skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(target_q, w))
	if _bone_idx.has(la_name):
		var idx: int = _bone_idx[la_name]
		var target_q := Quaternion.from_euler(Vector3(-0.08, 0.0, 0.0))
		skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(target_q, w))
	if _bone_idx.has(hd_name):
		var idx: int = _bone_idx[hd_name]
		# Rotate palm forward (+Z in glTF rest space)
		var target_q := Quaternion.from_euler(Vector3(0.0, -sx * 1.48, 0.0))
		skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(target_q, w))
	# Splay fingers wide open when firing/charging repulsor
	for fn: String in ["Thumb", "Index", "Middle", "Ring", "Pinky"]:
		var b1 := "%s%s1" % [side, fn]
		if _bone_idx.has(b1):
			var idx: int = _bone_idx[b1]
			var splay_q := Quaternion.from_euler(Vector3(0.0, 0.0, sx * 0.18))
			skeleton.set_bone_pose_rotation(idx, skeleton.get_bone_pose_rotation(idx).slerp(splay_q, w))


func _set_pose_offset(bname: String, pos_off: Vector3, rot_euler: Vector3) -> void:
	if not _bone_idx.has(bname):
		return
	var idx: int = _bone_idx[bname]
	var rp: Vector3 = _rest_pos[bname]
	var rr: Quaternion = _rest_rot[bname]
	skeleton.set_bone_pose_position(idx, rp + pos_off)
	skeleton.set_bone_pose_rotation(idx, rr * Quaternion.from_euler(rot_euler))


func _apply_additive_rot(bname: String, rot_euler: Vector3) -> void:
	if not _bone_idx.has(bname):
		return
	var idx: int = _bone_idx[bname]
	var cur := skeleton.get_bone_pose_rotation(idx)
	skeleton.set_bone_pose_rotation(idx, cur * Quaternion.from_euler(rot_euler))


func _apply_additive_pos(bname: String, pos_off: Vector3) -> void:
	if not _bone_idx.has(bname):
		return
	var idx: int = _bone_idx[bname]
	var cur := skeleton.get_bone_pose_position(idx)
	skeleton.set_bone_pose_position(idx, cur + pos_off)

extends SceneTree
## Comprehensive headless integration tests for the Mark 85 character & test environment.
## Uses dynamic typing for game classes so Godot 4.4 -s SceneTree startup does not parse
## autoload-referencing scripts before autoloads are registered.
## Run:  godot --headless --path . -s res://tests/run_tests.gd

var _failures := 0
var _passes := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, name: String) -> void:
	if cond:
		_passes += 1
		print("  PASS  ", name)
	else:
		_failures += 1
		printerr("  FAIL  ", name)


func _step_frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _run() -> void:
	Engine.max_fps = 60
	await process_frame  # ensure autoloads are registered
	print("== Iron Man Mark 85: Integration Tests ==")

	# --- Project configuration ------------------------------------------------
	_check(ProjectSettings.get_setting("display/window/handheld/orientation") == 4,
			"orientation is sensor-landscape (landscape only)")
	_check(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile") == "mobile",
			"mobile renderer configured")
	_check(ProjectSettings.get_setting("rendering/textures/vram_compression/import_etc2_astc") == true,
			"ETC2/ASTC texture compression enabled for Android")
	for a: String in ["move_forward", "move_back", "move_left", "move_right", "move_up", "move_down",
			"jump", "crouch", "toggle_flight", "fire_repulsor_left", "fire_repulsor_right",
			"fire_repulsor_dual", "charge_attack", "launch_missile", "target_lock",
			"toggle_helmet", "toggle_arc_reactor", "toggle_suit_assembly", "debug_toggle_overlay",
			"debug_reset_rig"]:
		_check(InputMap.has_action(a), "input action '%s' registered" % a)

	# --- Environment invariants -----------------------------------------------
	var packed: PackedScene = load("res://scenes/test/test_environment.tscn")
	_check(packed != null, "test environment scene loads")
	var scene: Node3D = packed.instantiate()
	root.add_child(scene)
	current_scene = scene
	await _step_frames(6)

	var we := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	_check(we != null and we.environment.sky != null, "sky configured")
	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	_check(sun != null and sun.shadow_enabled, "directional sun with shadows")
	var ground_mesh := scene.get_node_or_null("Ground/GroundMesh") as MeshInstance3D
	_check(ground_mesh != null and (ground_mesh.mesh as PlaneMesh).size.x >= 1000.0,
			"large ground plane (>= 1 km)")

	# Ground collision
	var space := scene.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(37, 50, -81), Vector3(37, -50, -81)))
	_check(not hit.is_empty() and absf(hit.position.y) < 0.01, "ground collision at y=0")

	var cam_rig = scene.get_node_or_null("ThirdPersonCamera")
	var hero = scene.get_node_or_null("Mark85Character")
	var hud = scene.get_node_or_null("Mark85HUD")
	var touch = scene.get_node_or_null("Mark85TouchControls")
	_check(cam_rig != null and cam_rig.camera.current, "third-person camera active")
	_check(hero != null and cam_rig.target == hero, "camera targets Mark85Character")
	_check(hud != null and touch != null, "Mark85HUD and Mark85TouchControls present")

	# Strict scope allow-list
	var allowed := ["WorldEnvironment", "Sun", "Ground", "Mark85Character", "ThirdPersonCamera",
			"Mark85HUD", "Mark85TouchControls", "DebugOverlay"]
	var extra := []
	for c in scene.get_children():
		if not allowed.has(String(c.name)):
			extra.append(c.name)
	_check(extra.is_empty(), "scene stays strictly scoped %s" % str(extra))

	# --- Mark 85 Skeleton, Materials, Animations, Audio -----------------------
	var skel: Skeleton3D = hero.anim_ctrl.skeleton
	_check(skel != null and skel.get_bone_count() >= 60,
			"skeleton loaded (%d bones)" % (skel.get_bone_count() if skel else 0))
	for b: String in ["Root", "Hips", "Spine", "Chest", "UpperChest", "ChestPlate", "ArcReactorHousing",
			"BackFlapL", "BackFlapR", "ShoulderPodL", "ShoulderPodR", "Neck", "Head",
			"HelmetCrown", "Faceplate", "HelmetJaw", "LeftPauldron", "RightPauldron",
			"LeftPalmRepulsor", "RightPalmRepulsor", "LeftThumb1", "RightIndex2",
			"LeftPinky2", "RightPinky2", "LeftBootThruster", "RightBootThruster"]:
		_check(hero.anim_ctrl.get_bone_index(b) >= 0, "bone '%s' present" % b)

	# Verify orientation after VisualRoot 180 deg rotation: right hand (+X), left hand (-X)
	var lh_pos: Vector3 = hero.thrusters.get_socket_world_pos("left_palm") - hero.global_position
	var rh_pos: Vector3 = hero.thrusters.get_socket_world_pos("right_palm") - hero.global_position
	_check(lh_pos.x < -0.15 and rh_pos.x > 0.15, "left/right palm orientation matches Godot -Z forward (L=%.2f, R=%.2f)" % [lh_pos.x, rh_pos.x])

	var mats: Array = hero.suit_mech.get_material_names()
	_check(mats.size() >= 8, "all 8 PBR armor/emissive materials loaded (%d)" % mats.size())
	for mn: String in ["Mat_ArmorRed", "Mat_ArmorGold", "Mat_MechanicalFrame", "Mat_ArcReactor",
			"Mat_EyeGlow", "Mat_RepulsorLeft", "Mat_RepulsorRight", "Mat_BootThrusters"]:
		_check(mats.has(mn), "material '%s' loaded" % mn)

	var anims: PackedStringArray = hero.anim_ctrl.get_animation_list()
	_check(anims.size() >= 25, "embedded animations loaded (%d)" % anims.size())
	for an: String in ["idle", "walk", "run", "jump_start", "fall_loop", "land", "crouch_idle",
			"flight_takeoff", "flight_hover", "flight_forward", "flight_backward",
			"flight_strafe_left", "flight_strafe_right", "flight_land",
			"repulsor_left", "repulsor_right", "repulsor_dual", "repulsor_charge",
			"missile_launch", "helmet_open", "helmet_close", "suit_assemble", "suit_disassemble"]:
		var ok := anims.has(an) or (an.ends_with("_loop") and anims.has(an.trim_suffix("_loop")))
		_check(ok, "animation '%s' present" % an)

	_check(hero.audio_ctrl.get_loaded_count() >= 19,
			"all 19 SFX WAV streams loaded (%d)" % hero.audio_ctrl.get_loaded_count())

	# --- Ground Movement, Crouch, Jump ---------------------------------------
	var p0: Vector3 = hero.global_position
	hero.touch_move = Vector2(0, -0.6)
	await _step_frames(35)
	_check(hero.global_position.distance_to(p0) > 0.8, "ground walk moves character")
	hero.touch_move = Vector2.ZERO
	await _step_frames(12)

	hero.toggle_crouch()
	await _step_frames(8)
	_check(hero.is_crouching and (hero.collision_shape.shape as CapsuleShape3D).height < 1.5,
			"crouch lowers collider")
	hero.toggle_crouch()
	await _step_frames(8)

	hero.trigger_jump()
	await _step_frames(16)
	_check(hero.global_position.y > 0.6, "jump launches upward (y=%.2f)" % hero.global_position.y)
	await _step_frames(65)
	_check(hero.global_position.y < 0.25, "character lands back on ground (y=%.2f)" % hero.global_position.y)

	# --- Flight, Thrusters & Adaptive Touch Controls -------------------------
	touch.visible = true
	_check(touch.btn_jump.visible and not touch.btn_ascend.visible, "touch controls show ground buttons on ground")

	hero.toggle_flight()
	await _step_frames(30)
	_check(hero.is_flying and hero.global_position.y > 0.8,
			"flight takeoff lifts off ground (y=%.2f)" % hero.global_position.y)
	_check(hero.thrusters.boot_intensity > 0.3, "boot thrusters ignite during flight (%.2f)" % hero.thrusters.boot_intensity)
	_check(not touch.btn_jump.visible and touch.btn_ascend.visible and touch.btn_boost.visible,
			"touch controls switch to flight buttons when airborne")

	var y_before_asc: float = hero.global_position.y
	hero.touch_vertical = 1.0
	await _step_frames(30)
	hero.touch_vertical = 0.0
	_check(hero.global_position.y > y_before_asc + 1.5, "flight ascent raises altitude")

	var pos_before_fly: Vector3 = hero.global_position
	hero.touch_move = Vector2(0, -1.0)
	hero.touch_boost = true
	await _step_frames(35)
	_check(hero.is_boosting, "flight boost activates")
	var dist_flew: float = hero.global_position.distance_to(pos_before_fly)
	_check(dist_flew > 6.0, "boosted forward flight moves fast (%.1f m)" % dist_flew)
	hero.touch_move = Vector2.ZERO
	hero.touch_boost = false

	# --- Weapons & Target Lock -----------------------------------------------
	var en0: float = hero.stats.energy
	_check(hero.fire_left_repulsor(), "left repulsor fires")
	_check(not hero.fire_left_repulsor(), "left repulsor respects cooldown")
	_check(hero.stats.energy < en0, "repulsor consumes energy")
	await _step_frames(22)
	_check(hero.fire_right_repulsor(), "right repulsor fires")
	await _step_frames(22)
	_check(hero.fire_dual_repulsor(), "dual repulsor fires")

	_check(hero.begin_charge_attack(), "charge attack starts")
	await _step_frames(28)
	_check(hero.weapons.charge_progress > 0.25, "charge builds over time (%.2f)" % hero.weapons.charge_progress)
	_check(hero.release_charge_attack(), "charged unibeam fires on release")

	hero.toggle_target_lock()
	_check(hero.weapons.has_target_lock, "target lock acquires spatial aim lock")
	var m0: int = hero.stats.missile_ammo
	_check(hero.launch_missiles(), "micro-missile salvo launches")
	_check(hero.stats.missile_ammo == m0 - 2, "missile ammo decrements by 2")

	# --- Suit Mechanisms: Helmet, Arc Reactor, Damage/Repair -----------------
	var fp_idx: int = hero.anim_ctrl.get_bone_index("Faceplate")
	var fp_rest_rot := skel.get_bone_rest(fp_idx).basis.get_rotation_quaternion()
	hero.toggle_helmet()
	await _step_frames(65)
	var fp_open_rot := skel.get_bone_pose_rotation(fp_idx)
	_check(hero.stats.helmet_open and fp_open_rot.angle_to(fp_rest_rot) > 0.5,
			"helmet open rotates Faceplate (%.2f rad)" % fp_open_rot.angle_to(fp_rest_rot))
	hero.toggle_helmet()
	await _step_frames(65)
	_check(not hero.stats.helmet_open, "helmet closes cleanly")

	hero.apply_test_damage(40.0)
	_check(hero.stats.armor_integrity < 100.0 and hero.stats.health < 100.0, "damage reduces armor and health")
	hero.repair_suit()
	_check(hero.stats.armor_integrity >= 99.9 and hero.stats.health >= 99.9, "repair restores armor and health")

	hero.toggle_arc_reactor()
	await _step_frames(4)
	_check(not hero.stats.arc_reactor_active and not hero.is_flying, "arc reactor shutdown cuts flight")
	_check(not hero.fire_left_repulsor(), "weapons blocked when arc reactor offline")
	hero.toggle_arc_reactor()
	await _step_frames(4)

	# --- Suit disassembly / assembly plate animation -------------------------
	var cp_idx: int = hero.anim_ctrl.get_bone_index("ChestPlate")
	var cp_rest_pos := skel.get_bone_rest(cp_idx).origin
	hero.toggle_suit_assembly()
	_check(not hero.stats.suit_equipped and hero.anim_ctrl.is_suit_sequence_playing(),
			"suit disassembly sequence starts cleanly")
	await _step_frames(95)
	var cp_disp := skel.get_bone_pose_position(cp_idx).distance_to(cp_rest_pos)
	_check(cp_disp > 0.1, "suit disassembly separates ChestPlate (%.2f m)" % cp_disp)

	# --- Reset, Camera clamp & Debug overlay ---------------------------------
	hero.reset_to_spawn()
	await _step_frames(15)
	_check(hero.global_position.is_zero_approx(), "reset returns character to spawn")
	_check(hero.thrusters.target_boot_intensity == 0.0, "boot thrusters off after landing/reset")

	cam_rig._rotate_by(Vector2(0, -1000))
	await _step_frames(3)
	_check(is_equal_approx(cam_rig.pitch, cam_rig.max_pitch) or is_equal_approx(cam_rig.pitch, cam_rig.min_pitch),
			"camera pitch clamped")
	_check(cam_rig.camera.global_position.y >= 0.24, "camera clears ground plane (y=%.2f)" % cam_rig.camera.global_position.y)

	var dbg = root.get_node("DebugTools")
	var was: bool = dbg.overlay_visible
	dbg.toggle_overlay()
	_check(dbg.overlay_visible != was, "debug overlay toggles")
	_check(dbg.get_watches().has("mark85.mode"), "debug watches populated with mark85 telemetry")

	scene.queue_free()
	await _step_frames(3)

	print("== %d passed, %d failed ==" % [_passes, _failures])
	await process_frame
	quit(1 if _failures > 0 else 0)

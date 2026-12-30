extends SceneTree
## Headless smoke/integration tests for the Phase 1 test environment.
## Run:  godot --headless --path . -s res://tests/run_tests.gd
## Exit code 0 = all passed, 1 = failures.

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


func _run() -> void:
	# Headless runs uncapped; cap it so frame-count waits equal real seconds.
	Engine.max_fps = 60
	print("== Project AEGIS: Phase 1 tests ==")

	# --- Project configuration ------------------------------------------------
	_check(ProjectSettings.get_setting("display/window/handheld/orientation") == 4,
			"orientation is sensor-landscape (landscape only)")
	_check(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile") == "mobile",
			"mobile renderer configured")
	_check(ProjectSettings.get_setting("rendering/textures/vram_compression/import_etc2_astc") == true,
			"ETC2/ASTC texture compression enabled for Android")
	for a in ["move_forward", "move_back", "move_left", "move_right", "move_up", "move_down",
			"debug_toggle_overlay", "debug_reset_rig"]:
		_check(InputMap.has_action(a), "input action '%s' registered" % a)

	# --- Scene structure -------------------------------------------------------
	var packed: PackedScene = load("res://scenes/test/test_environment.tscn")
	_check(packed != null, "test environment scene loads")
	var scene: Node3D = packed.instantiate()
	root.add_child(scene)
	current_scene = scene
	await process_frame
	await physics_frame

	var we := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	_check(we != null and we.environment.sky != null, "sky configured")
	var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
	_check(sun != null and sun.shadow_enabled, "directional sun with shadows")
	var ground_mesh := scene.get_node_or_null("Ground/GroundMesh") as MeshInstance3D
	_check(ground_mesh != null and (ground_mesh.mesh as PlaneMesh).size.x >= 1000.0,
			"large ground plane (>= 1 km)")
	var cam_rig := scene.get_node_or_null("ThirdPersonCamera") as ThirdPersonCamera
	_check(cam_rig != null and cam_rig.camera.current, "third-person camera active")
	var rig := scene.get_node_or_null("CameraTestRig") as CameraTestRig
	_check(rig != null and cam_rig.target == rig, "camera targets test rig")

	# Only the permitted content exists: no gameplay nodes beyond the allow-list.
	var allowed := ["WorldEnvironment", "Sun", "Ground", "CameraTestRig", "ThirdPersonCamera",
			"DebugOverlay", "TouchControls"]
	var extra := []
	for c in scene.get_children():
		if not allowed.has(String(c.name)):
			extra.append(c.name)
	_check(extra.is_empty(), "scene contains only environment/debug nodes %s" % str(extra))

	# --- Ground collision -----------------------------------------------------
	var space := scene.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(37, 50, -81), Vector3(37, -50, -81))
	var hit := space.intersect_ray(q)
	_check(not hit.is_empty() and absf(hit.position.y) < 0.01, "ground collision at y=0")

	# --- Camera follow & behaviour -------------------------------------------
	rig.global_position = Vector3(20, 0, -30)
	for i in 120:
		await process_frame
	var expected := rig.global_position + cam_rig.target_offset
	_check(cam_rig.global_position.distance_to(expected) < 0.1,
			"camera follows rig (err %.3f m)" % cam_rig.global_position.distance_to(expected))
	_check(cam_rig.camera.global_position.y > 0.0, "camera stays above ground")

	cam_rig._rotate_by(Vector2(0, -1000))  # extreme pitch input
	_check(is_equal_approx(cam_rig.pitch, cam_rig.max_pitch) or is_equal_approx(cam_rig.pitch, cam_rig.min_pitch),
			"camera pitch clamped (%.1f)" % cam_rig.pitch)

	var fwd := cam_rig.get_flat_forward()
	_check(is_zero_approx(fwd.y) and is_equal_approx(fwd.length(), 1.0), "flat forward vector normalized")

	# --- Rig movement + ground clamp -----------------------------------------
	rig.touch_vertical = -1.0
	for i in 30:
		await process_frame
	_check(rig.global_position.y >= 0.0, "rig clamped at ground")
	rig.touch_vertical = 0.0
	var before := rig.global_position
	rig.touch_move = Vector2(0, -1)  # forward
	for i in 30:
		await process_frame
	rig.touch_move = Vector2.ZERO
	_check(rig.global_position.distance_to(before) > 0.5, "rig moves with touch input")
	rig.reset_to_spawn()
	_check(rig.global_position.is_zero_approx(), "rig reset to spawn")

	# --- Debug tools ----------------------------------------------------------
	var dbg = root.get_node("DebugTools")
	var was: bool = dbg.overlay_visible
	dbg.toggle_overlay()
	_check(dbg.overlay_visible != was, "debug overlay toggles")
	_check(dbg.get_watches().has("camera.distance"), "debug watches populated")

	print("== %d passed, %d failed ==" % [_passes, _failures])
	quit(1 if _failures > 0 else 0)

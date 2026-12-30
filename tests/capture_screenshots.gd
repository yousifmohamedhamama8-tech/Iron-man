extends SceneTree
## Renders 8 showcase 1920x1080 PNG screenshots of the Mark 85 character & all
## systems inside the existing empty test environment.
## Uses dynamic typing so Godot 4.4 -s startup does not parse autoload refs too early.

var _out_dir := ""
var _saved := 0


func _initialize() -> void:
	_run.call_deferred()


func _step(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir.path_join("%s.png" % name)
	if img and img.save_png(path) == OK:
		_saved += 1
		print("Saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	else:
		printerr("Failed to save ", path)


func _run() -> void:
	_out_dir = ProjectSettings.globalize_path("user://screenshots")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	Engine.max_fps = 60
	await process_frame
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	print("Renderer: %s | adapter: %s" % [RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name()])

	var scene: Node3D = (load("res://scenes/test/test_environment.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var hero = scene.get_node("Mark85Character")
	var cam = scene.get_node("ThirdPersonCamera")
	var hud = scene.get_node("Mark85HUD")
	var touch = scene.get_node("Mark85TouchControls")
	var dbg_panel: Control = scene.get_node("DebugOverlay/Panel")
	dbg_panel.visible = false
	touch.visible = false

	await _step(20)

	# 1. Front 3/4 hero shot (clean centered framing of full red & gold armor)
	hud._canvas.visible = false
	cam.manual_override = true
	cam._target_distance = 3.2
	cam._mode_offset = Vector3(0.0, 1.0, 0.0)
	cam.target_offset = Vector3(0.0, 1.0, 0.0)
	cam._mode_shoulder = 0.0
	cam._mode_fov = 58.0
	cam.yaw = 152.0
	cam.pitch = -6.0
	cam._apply_rotation()
	await _step(35)
	await _snap("01_mark85_front_hero")

	# 2. Default third-person gameplay view with futuristic Mark 85 HUD
	cam.manual_override = false
	hud._canvas.visible = true
	cam.yaw = 0.0
	cam.pitch = -12.0
	cam._user_zoom_offset = 0.0
	cam.set_mode(0, 0.0)
	cam._apply_rotation()
	await _step(30)
	await _snap("02_mark85_third_person_hud")

	# 3. Close-up: helmet open + glowing eyes + proud hexagonal Arc Reactor
	hud._canvas.visible = false
	hero.suit_mech.set_helmet_open(true)
	cam.manual_override = true
	cam._target_distance = 1.45
	cam._mode_offset = Vector3(0.0, 1.56, 0.0)
	cam.target_offset = Vector3(0.0, 1.56, 0.0)
	cam._mode_shoulder = 0.0
	cam._mode_fov = 48.0
	cam.yaw = 165.0
	cam.pitch = -3.0
	cam._apply_rotation()
	await _step(65)
	await _snap("03_mark85_helmet_open_closeup")
	hero.suit_mech.set_helmet_open(false)
	await _step(45)

	# 4. Mid suit-assembly sequence (separated armor plates flying in!)
	cam.manual_override = true
	cam._target_distance = 3.6
	cam._mode_offset = Vector3(0.0, 1.05, 0.0)
	cam.target_offset = Vector3(0.0, 1.05, 0.0)
	cam._mode_shoulder = 0.0
	cam._mode_fov = 58.0
	cam.yaw = 148.0
	cam.pitch = -8.0
	cam._apply_rotation()
	hero.anim_ctrl.trigger_suit_sequence(true)
	await _step(28)
	await _snap("04_mark85_suit_assembly")
	await _step(125)

	# 5. Airborne hover with palm & boot thruster jets + flight HUD
	cam.manual_override = false
	hud._canvas.visible = true
	cam.yaw = 28.0
	cam.pitch = -8.0
	cam._user_zoom_offset = -0.5
	cam._apply_rotation()
	hero.toggle_flight()
	await _step(48)
	await _snap("05_mark85_hover_thrusters")

	# 6. Supersonic boosted forward horizontal flight + trails + back flaps
	cam.yaw = 32.0
	cam.pitch = -10.0
	cam._user_zoom_offset = 0.4
	cam._apply_rotation()
	hero.touch_move = Vector2(0, -1.0)
	hero.touch_boost = true
	await _step(40)
	await _snap("06_mark85_supersonic_flight")
	hero.touch_move = Vector2.ZERO
	hero.touch_boost = false

	# 7. Combat weapons: target lock + dual repulsor fire + micro-missile salvo
	cam.yaw = -18.0
	cam.pitch = -8.0
	cam._user_zoom_offset = -0.4
	cam._apply_rotation()
	await _step(10)
	hero.toggle_target_lock()
	hero.fire_dual_repulsor()
	hero.launch_missiles()
	await _step(12)
	await _snap("07_mark85_combat_weapons")

	# 8. Android landscape touchscreen UI (adaptive flight buttons + Suit Ops drawer)
	touch.visible = true
	touch.suit_drawer.visible = true
	cam.yaw = 0.0
	cam.pitch = -12.0
	cam._user_zoom_offset = 0.0
	cam._apply_rotation()
	await _step(15)
	await _snap("08_mark85_android_touch_ui")

	scene.queue_free()
	await _step(2)
	print("== Captured %d / 8 screenshots ==" % _saved)
	await process_frame
	quit(0 if _saved == 8 else 1)

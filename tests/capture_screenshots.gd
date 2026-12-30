extends SceneTree
## Renders the empty test environment from several camera angles and saves
## PNG screenshots. Requires a real display (use xvfb-run in CI).
## Run: godot --path . -s res://tests/capture_screenshots.gd -- --out=/abs/dir

const SHOTS := [
	# name, yaw, pitch, distance, show_debug_overlay, show_touch_controls
	["01_default_third_person", 0.0, -15.0, 4.5, true, false],
	["02_wide_high_angle", 35.0, -40.0, 14.0, false, false],
	["03_low_angle_horizon", 160.0, 8.0, 6.0, false, false],
	["04_mobile_touch_ui", 0.0, -15.0, 4.5, true, true],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out_dir := ProjectSettings.globalize_path("user://screenshots")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out_dir)

	Engine.max_fps = 60
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	print("Renderer: %s | adapter: %s" % [RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name()])

	var scene: Node3D = (load("res://scenes/test/test_environment.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	var cam = scene.get_node("ThirdPersonCamera")
	var overlay_panel: Control = scene.get_node("DebugOverlay/Panel")
	var touch: CanvasLayer = scene.get_node("TouchControls")

	var saved := 0
	for shot in SHOTS:
		cam.yaw = shot[1]
		cam.pitch = shot[2]
		cam._apply_rotation()
		cam._target_distance = shot[3]
		overlay_panel.visible = shot[4]
		touch.visible = shot[5]
		for i in 90:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var path := out_dir.path_join("%s.png" % shot[0])
		if img and img.save_png(path) == OK:
			saved += 1
			print("Saved %s (%dx%d)" % [path, img.get_width(), img.get_height()])
		else:
			printerr("Failed to save ", path)
	quit(0 if saved == SHOTS.size() else 1)

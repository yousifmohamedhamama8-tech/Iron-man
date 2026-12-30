extends Node3D
## Root controller for the empty character test environment.
## Preserves Ground, Sun, WorldEnvironment, and DebugOverlay; wires the playable
## Mark85Character to ThirdPersonCamera, Mark85HUD, and Mark85TouchControls.

@onready var camera_rig: ThirdPersonCamera = $ThirdPersonCamera
@onready var character: Mark85Character = $Mark85Character
@onready var hud: Mark85HUD = $Mark85HUD
@onready var touch_controls: Mark85TouchControls = $Mark85TouchControls


func _ready() -> void:
	character.set_camera_rig(camera_rig)
	camera_rig.target = character
	camera_rig.snap_to_target()

	hud.bind_character(character)
	touch_controls.hud = hud
	touch_controls.bind_character(character)

	var is_mobile := OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
	touch_controls.visible = is_mobile

	DebugTools.log_info("TestEnvironment", "Mark 85 ready. Touch controls: %s. Window: %s" % [
		"on" if is_mobile else "off", str(DisplayServer.window_get_size())])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_touch_ui"):
		touch_controls.visible = not touch_controls.visible
	if OS.has_feature("mobile"):
		return
	if event.is_action_pressed("debug_toggle_mouse_capture"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
				else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.is_pressed() \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and not touch_controls.visible \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

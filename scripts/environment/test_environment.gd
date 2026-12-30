extends Node3D
## Root controller for the empty character test environment.
## Wires the camera to the active subject, hooks up touch controls and
## handles desktop mouse capture. Contains no gameplay.

@onready var camera_rig: ThirdPersonCamera = $ThirdPersonCamera
@onready var test_rig: CameraTestRig = $CameraTestRig
@onready var touch_controls: CanvasLayer = $TouchControls
@onready var joystick: VirtualJoystick = $TouchControls/Joystick


func _ready() -> void:
	camera_rig.target = test_rig
	test_rig.camera_rig = camera_rig
	camera_rig.snap_to_target()

	var is_mobile := OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
	touch_controls.visible = is_mobile
	joystick.value_changed.connect(func(v: Vector2) -> void: test_rig.touch_move = v)
	_bind_hold_button($TouchControls/UpButton, 1.0)
	_bind_hold_button($TouchControls/DownButton, -1.0)
	($TouchControls/DebugButton as Button).pressed.connect(DebugTools.toggle_overlay)
	($TouchControls/ResetButton as Button).pressed.connect(test_rig.reset_to_spawn)

	DebugTools.log_info("TestEnvironment", "Ready. Touch controls: %s. Window: %s" % [
		"on" if is_mobile else "off", str(DisplayServer.window_get_size())])


func _bind_hold_button(button: Button, dir: float) -> void:
	button.button_down.connect(func() -> void: test_rig.touch_vertical = dir)
	button.button_up.connect(func() -> void: test_rig.touch_vertical = 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if OS.has_feature("mobile"):
		return
	if event.is_action_pressed("debug_toggle_mouse_capture"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
				else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.is_pressed() \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

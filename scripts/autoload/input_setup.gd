extends Node
## Registers all input actions in code so bindings live in one reviewable place.
## Preserves all Phase 1 actions and adds Mark 85 movement, flight, combat,
## suit-mechanism, and UI toggles.

const KEY_BINDINGS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"move_up": [KEY_SPACE, KEY_E],
	"move_down": [KEY_CTRL, KEY_Q],
	"move_fast": [KEY_SHIFT],
	"jump": [KEY_SPACE],
	"crouch": [KEY_C],
	"toggle_flight": [KEY_F],
	"fire_repulsor_left": [KEY_J],
	"fire_repulsor_right": [KEY_K],
	"fire_repulsor_dual": [KEY_G],
	"charge_attack": [KEY_V],
	"launch_missile": [KEY_M, KEY_1],
	"target_lock": [KEY_TAB, KEY_T],
	"toggle_helmet": [KEY_H],
	"toggle_arc_reactor": [KEY_U],
	"toggle_suit_assembly": [KEY_B],
	"debug_test_damage": [KEY_X],
	"debug_repair_suit": [KEY_Z],
	"toggle_touch_ui": [KEY_F2],
	"debug_toggle_overlay": [KEY_F3],
	"debug_toggle_wireframe": [KEY_F4],
	"debug_reset_rig": [KEY_R],
	"debug_toggle_mouse_capture": [KEY_ESCAPE],
}

const JOY_AXIS_BINDINGS := {
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0],
	"move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
}


func _enter_tree() -> void:
	for action: String in KEY_BINDINGS:
		_ensure_action(action)
		for keycode: int in KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode as Key
			InputMap.action_add_event(action, ev)
	for action: String in JOY_AXIS_BINDINGS:
		_ensure_action(action)
		var ev := InputEventJoypadMotion.new()
		ev.axis = JOY_AXIS_BINDINGS[action][0]
		ev.axis_value = JOY_AXIS_BINDINGS[action][1]
		InputMap.action_add_event(action, ev)


func _ensure_action(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)

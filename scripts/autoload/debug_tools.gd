extends Node
## Global debug services: structured logging, wireframe toggle, and a
## registry of live "watch" values displayed by the debug overlay.

signal overlay_toggled(visible: bool)

var overlay_visible := false
var _watches: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	log_info("DebugTools", "Iron Man Mark 85 %s | Godot %s | OS %s | renderer %s" % [
		ProjectSettings.get_setting("application/config/version"),
		Engine.get_version_info().string,
		OS.get_name(),
		RenderingServer.get_current_rendering_method(),
	])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_toggle_overlay"):
		toggle_overlay()
	elif event.is_action_pressed("debug_toggle_wireframe"):
		toggle_wireframe()


func toggle_overlay() -> void:
	overlay_visible = not overlay_visible
	overlay_toggled.emit(overlay_visible)


func toggle_wireframe() -> void:
	var vp := get_viewport()
	if vp.debug_draw == Viewport.DEBUG_DRAW_WIREFRAME:
		vp.debug_draw = Viewport.DEBUG_DRAW_DISABLED
	else:
		# Wireframe requires this flag on some renderers.
		RenderingServer.set_debug_generate_wireframes(true)
		vp.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
	log_info("DebugTools", "Debug draw mode: %d" % vp.debug_draw)


## Publishes a named value for the overlay. Call every frame from any system.
func watch(key: String, value: Variant) -> void:
	_watches[key] = value


func get_watches() -> Dictionary:
	return _watches


func log_info(tag: String, msg: String) -> void:
	print("[%s][%s] %s" % [Time.get_time_string_from_system(), tag, msg])


func log_warn(tag: String, msg: String) -> void:
	push_warning("[%s] %s" % [tag, msg])

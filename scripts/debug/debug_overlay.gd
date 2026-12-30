extends CanvasLayer
## On-screen debug HUD: FPS, frame time, draw calls, primitives, memory,
## device/renderer info, plus every value published via DebugTools.watch().
## Toggle: F3 or the "DBG" touch button.

@onready var _panel: PanelContainer = $Panel
@onready var _label: Label = $Panel/Margin/Stats

var _accum := 0.0


func _ready() -> void:
	DebugTools.overlay_toggled.connect(func(v: bool) -> void: _panel.visible = v)
	_panel.visible = DebugTools.overlay_visible


func _process(delta: float) -> void:
	_accum += delta
	if _accum < 0.25 or not _panel.visible:
		return
	_accum = 0.0
	var lines := PackedStringArray()
	lines.append("IRON MAN MARK 85  |  test environment  |  v%s" % ProjectSettings.get_setting("application/config/version"))
	lines.append("FPS %d   (%.2f ms)" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
	lines.append("Draw calls %d   Primitives %d   Objects %d" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
	])
	lines.append("Static mem %.1f MB   VRAM %.1f MB" % [
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	])
	lines.append("%s | %s | %s" % [OS.get_name(), RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name()])
	lines.append("Viewport %s" % str(get_viewport().get_visible_rect().size))
	var w := DebugTools.get_watches()
	for k: String in w:
		lines.append("%s: %s" % [k, str(w[k])])
	lines.append("F3 overlay | F4 wireframe | R reset | Esc mouse capture")
	_label.text = "\n".join(lines)

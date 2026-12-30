class_name VirtualJoystick
extends Control
## Minimal on-screen joystick for touch devices. Claims the first touch that
## starts inside its rect and marks the event handled so the camera does not
## also rotate. Output: `value` (x = right, y = down/back), length 0..1.

signal value_changed(value: Vector2)

@export var radius := 110.0
@export var knob_radius := 45.0
@export var dead_zone := 0.12

var value := Vector2.ZERO
var _touch_index := -1
var _knob_offset := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # we read raw touch in _input


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _touch_index == -1 and get_global_rect().has_point(st.position):
			_touch_index = st.index
			_update(st.position)
			get_viewport().set_input_as_handled()
		elif not st.pressed and st.index == _touch_index:
			_touch_index = -1
			_set_value(Vector2.ZERO)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _touch_index:
			_update(sd.position)
			get_viewport().set_input_as_handled()


func _update(screen_pos: Vector2) -> void:
	var center := get_global_rect().get_center()
	var offset := (screen_pos - center).limit_length(radius)
	var v := offset / radius
	_set_value(Vector2.ZERO if v.length() < dead_zone else v)
	_knob_offset = offset


func _set_value(v: Vector2) -> void:
	if v == Vector2.ZERO:
		_knob_offset = Vector2.ZERO
	value = v
	value_changed.emit(v)
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, radius, Color(1, 1, 1, 0.12))
	draw_arc(c, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	draw_circle(c + _knob_offset, knob_radius, Color(1, 1, 1, 0.45))

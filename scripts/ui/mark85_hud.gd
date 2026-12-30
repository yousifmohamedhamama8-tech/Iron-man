class_name Mark85HUD
extends CanvasLayer
## Futuristic holographic Iron Man Mark 85 HUD readable in 1920x1080 landscape.
## Displays Arc Reactor ring, Health, Armor Condition, Energy, Flight status,
## Altitude, Speed, Helmet/Suit state, dynamic Reticle + charge ring, flight
## pitch ladder, projected 2D Target Lock bracket, weapon cooldown strip, and
## low-armor crimson vignette.

@export var character: Mark85Character

@onready var _canvas: Control = $HudCanvas
@onready var _reactor_lbl: Label = $HudCanvas/TopLeft/ReactorRow/ReactorStatus
@onready var _hp_bar: ProgressBar = $HudCanvas/TopLeft/HealthRow/Bar
@onready var _hp_val: Label = $HudCanvas/TopLeft/HealthRow/Val
@onready var _arm_bar: ProgressBar = $HudCanvas/TopLeft/ArmorRow/Bar
@onready var _arm_val: Label = $HudCanvas/TopLeft/ArmorRow/Val
@onready var _en_bar: ProgressBar = $HudCanvas/TopLeft/EnergyRow/Bar
@onready var _en_val: Label = $HudCanvas/TopLeft/EnergyRow/Val

@onready var _mode_lbl: Label = $HudCanvas/TopRight/ModeBadge
@onready var _alt_lbl: Label = $HudCanvas/TopRight/TelemetryGrid/AltVal
@onready var _spd_lbl: Label = $HudCanvas/TopRight/TelemetryGrid/SpdVal
@onready var _suit_lbl: Label = $HudCanvas/TopRight/SuitFlags
@onready var _target_lbl: Label = $HudCanvas/TopRight/TargetFlag

@onready var _lrep_bar: ProgressBar = $HudCanvas/WeaponStrip/LRep/Bar
@onready var _rrep_bar: ProgressBar = $HudCanvas/WeaponStrip/RRep/Bar
@onready var _dual_bar: ProgressBar = $HudCanvas/WeaponStrip/Dual/Bar
@onready var _chg_bar: ProgressBar = $HudCanvas/WeaponStrip/Charge/Bar
@onready var _msl_bar: ProgressBar = $HudCanvas/WeaponStrip/Missile/Bar
@onready var _msl_lbl: Label = $HudCanvas/WeaponStrip/Missile/Title

@onready var _vignette: ColorRect = $HudCanvas/DamageVignette

var _pulse := 0.0
var _damage_flash := 0.0
var _hud_visible := true


func _ready() -> void:
	_canvas.draw.connect(_on_draw_holo)
	if character:
		bind_character(character)


func bind_character(c: Mark85Character) -> void:
	character = c
	if character and character.stats:
		character.stats.damage_taken.connect(func(_a: float) -> void: _damage_flash = 0.65)


func toggle_hud() -> void:
	_hud_visible = not _hud_visible
	_canvas.visible = _hud_visible


func _process(delta: float) -> void:
	if not character or not _canvas.visible:
		return
	_pulse += delta * 4.5
	_damage_flash = maxf(0.0, _damage_flash - delta * 1.4)

	var st := character.stats
	var wp := character.weapons

	# Top-left suit vitals
	_hp_bar.value = (st.health / maxf(st.max_health, 1.0)) * 100.0
	_hp_val.text = "%d%%" % int(round(st.health))
	_arm_bar.value = (st.armor_integrity / maxf(st.max_armor, 1.0)) * 100.0
	_arm_val.text = "%d%%" % int(round(st.armor_integrity))
	_en_bar.value = (st.energy / maxf(st.max_energy, 1.0)) * 100.0
	_en_val.text = "%d%%" % int(round(st.energy))

	if st.arc_reactor_active and st.suit_equipped:
		_reactor_lbl.text = "ARC REACTOR // ONLINE"
		_reactor_lbl.modulate = Color(0.42, 0.96, 1.0)
	elif not st.suit_equipped:
		_reactor_lbl.text = "ARMOR // DISENGAGED"
		_reactor_lbl.modulate = Color(1.0, 0.68, 0.25)
	else:
		_reactor_lbl.text = "ARC REACTOR // OFFLINE"
		_reactor_lbl.modulate = Color(1.0, 0.32, 0.28)

	# Top-right flight telemetry
	_mode_lbl.text = character.get_mode_name()
	_mode_lbl.modulate = Color(1.0, 0.78, 0.26) if character.is_boosting else (Color(0.42, 0.96, 1.0) if character.is_flying else Color(0.75, 0.94, 1.0))
	_alt_lbl.text = "%.1f m" % character.get_altitude()
	var spd := character.get_speed_mps()
	_spd_lbl.text = "%.0f km/h  (%.1f m/s)" % [spd * 3.6, spd]
	_suit_lbl.text = "HELMET: %s   |   SUIT: %s" % [
		"OPEN" if st.helmet_open else "SEALED",
		"ENGAGED" if st.suit_equipped else "OFF",
	]
	if wp.has_target_lock:
		var tpos := wp.locked_node.global_position if (wp.locked_node and is_instance_valid(wp.locked_node)) else wp.locked_point
		_target_lbl.text = "LOCK: %s  (%.0f m)" % [wp.locked_label, character.global_position.distance_to(tpos)]
		_target_lbl.modulate = Color(1.0, 0.42, 0.24)
	else:
		_target_lbl.text = "TARGET: STANDBY"
		_target_lbl.modulate = Color(0.55, 0.85, 0.92, 0.75)

	# Bottom weapon strip
	_lrep_bar.value = (1.0 - clampf(wp.left_cd / Mark85WeaponSystem.REPULSOR_CD, 0.0, 1.0)) * 100.0
	_rrep_bar.value = (1.0 - clampf(wp.right_cd / Mark85WeaponSystem.REPULSOR_CD, 0.0, 1.0)) * 100.0
	_dual_bar.value = (1.0 - clampf(wp.dual_cd / Mark85WeaponSystem.DUAL_CD, 0.0, 1.0)) * 100.0
	_chg_bar.value = (wp.charge_progress * 100.0) if wp.is_charging else (1.0 - clampf(wp.charge_cd / Mark85WeaponSystem.CHARGE_CD, 0.0, 1.0)) * 100.0
	_msl_bar.value = (1.0 - clampf(wp.missile_cd / Mark85WeaponSystem.MISSILE_CD, 0.0, 1.0)) * 100.0
	_msl_lbl.text = "MSL %d/%d" % [st.missile_ammo, st.max_missile_ammo]

	# Damage vignette
	var low_arm := clampf((35.0 - st.armor_integrity) / 35.0, 0.0, 0.35)
	_vignette.color = Color(0.85, 0.08, 0.06, clampf(maxf(_damage_flash * 0.38, low_arm * (0.65 + 0.35 * sin(_pulse))), 0.0, 0.42))

	_canvas.queue_redraw()


func _on_draw_holo() -> void:
	if not character:
		return
	var sz := _canvas.size
	var c := sz * 0.5
	var cyan := Color(0.32, 0.94, 1.0, 0.72)
	var gold := Color(1.0, 0.76, 0.25, 0.65)
	var red := Color(1.0, 0.32, 0.24, 0.88)

	# 1. Subtle holographic visor corner brackets
	var bw := 64.0
	var m := 22.0
	_canvas.draw_line(Vector2(m, m), Vector2(m + bw, m), cyan, 2.0)
	_canvas.draw_line(Vector2(m, m), Vector2(m, m + bw), cyan, 2.0)
	_canvas.draw_line(Vector2(sz.x - m, m), Vector2(sz.x - m - bw, m), cyan, 2.0)
	_canvas.draw_line(Vector2(sz.x - m, m), Vector2(sz.x - m, m + bw), cyan, 2.0)
	_canvas.draw_line(Vector2(m, sz.y - m), Vector2(m + bw, sz.y - m), cyan, 2.0)
	_canvas.draw_line(Vector2(m, sz.y - m), Vector2(m, sz.y - m - bw), cyan, 2.0)
	_canvas.draw_line(Vector2(sz.x - m, sz.y - m), Vector2(sz.x - m - bw, sz.y - m), cyan, 2.0)
	_canvas.draw_line(Vector2(sz.x - m, sz.y - m), Vector2(sz.x - m, sz.y - m - bw), cyan, 2.0)

	# 2. Pulsing Arc Reactor ring icon in top-left (around (56, 56))
	var rc := Vector2(56, 56)
	var r_col := cyan if character.stats.arc_reactor_active else red
	var pulse_r := 22.0 + sin(_pulse) * 2.0
	_canvas.draw_arc(rc, pulse_r, 0.0, TAU, 32, r_col, 3.0, true)
	_canvas.draw_arc(rc, 14.0, _pulse * 0.4, _pulse * 0.4 + PI * 1.4, 24, gold, 2.5, true)
	_canvas.draw_circle(rc, 7.0, Color(r_col.r, r_col.g, r_col.b, 0.9))

	# 3. Dynamic center aiming reticle + radial charge ring
	var wp := character.weapons
	var ret_r := 24.0 if wp.is_charging else 18.0
	_canvas.draw_arc(c, ret_r, 0.0, TAU, 36, cyan, 1.8, true)
	_canvas.draw_circle(c, 2.5, Color(0.9, 1.0, 1.0, 0.95))
	for a: float in [0.0, PI * 0.5, PI, PI * 1.5]:
		var d := Vector2(cos(a), sin(a))
		_canvas.draw_line(c + d * (ret_r + 3.0), c + d * (ret_r + 12.0), cyan, 2.0)
	if wp.charge_progress > 0.02:
		_canvas.draw_arc(c, 34.0, -PI * 0.5, -PI * 0.5 + TAU * wp.charge_progress, 40, gold, 4.5, true)

	# 4. Flight pitch-ladder ticks when airborne
	if character.is_flying:
		var pitch_deg := character.camera_rig.pitch if character.camera_rig else 0.0
		for off_y: float in [-120.0, -60.0, 60.0, 120.0]:
			var ly: float = c.y + off_y + clampf(pitch_deg, -25.0, 25.0) * 1.2
			var hw: float = 180.0 if absf(off_y) < 80.0 else 135.0
			_canvas.draw_line(Vector2(c.x - hw, ly), Vector2(c.x - hw + 36.0, ly), Color(cyan.r, cyan.g, cyan.b, 0.45), 2.0)
			_canvas.draw_line(Vector2(c.x + hw - 36.0, ly), Vector2(c.x + hw, ly), Color(cyan.r, cyan.g, cyan.b, 0.45), 2.0)

	# 5. Projected 2D Target Lock-On diamond/bracket
	if wp.has_target_lock and character.camera_rig and character.camera_rig.camera:
		var cam := character.camera_rig.camera
		var tpos := wp.locked_node.global_position + Vector3(0, 1.0, 0) if (wp.locked_node and is_instance_valid(wp.locked_node)) else wp.locked_point
		if not cam.is_position_behind(tpos):
			var sp := cam.unproject_position(tpos)
			var bs := 36.0
			_canvas.draw_arc(sp, bs * 0.72, 0.0, TAU, 4, red, 2.5, true)
			_canvas.draw_line(sp + Vector2(-bs, -bs), sp + Vector2(-bs + 14, -bs), red, 2.5)
			_canvas.draw_line(sp + Vector2(-bs, -bs), sp + Vector2(-bs, -bs + 14), red, 2.5)
			_canvas.draw_line(sp + Vector2(bs, -bs), sp + Vector2(bs - 14, -bs), red, 2.5)
			_canvas.draw_line(sp + Vector2(bs, -bs), sp + Vector2(bs, -bs + 14), red, 2.5)
			_canvas.draw_line(sp + Vector2(-bs, bs), sp + Vector2(-bs + 14, bs), red, 2.5)
			_canvas.draw_line(sp + Vector2(-bs, bs), sp + Vector2(-bs, bs - 14), red, 2.5)
			_canvas.draw_line(sp + Vector2(bs, bs), sp + Vector2(bs - 14, bs), red, 2.5)
			_canvas.draw_line(sp + Vector2(bs, bs), sp + Vector2(bs, bs - 14), red, 2.5)

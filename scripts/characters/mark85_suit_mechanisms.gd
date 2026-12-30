class_name Mark85SuitMechanisms
extends Node
## Controls Mark 85 suit mechanisms:
## - Helmet open/close + faceplate articulation
## - Suit assembly / suit removal sequences with locking spark bursts
## - Arc Reactor activation/deactivation
## - Dynamic PBR material emissive lighting (arc reactor, eyes, palms, boots)
## - Real-time armor damage visuals (scorch albedo/roughness + electric spark bursts + flicker)

signal helmet_changed(is_open: bool)
signal suit_assembly_changed(is_equipped: bool)

var stats: Mark85SuitStats
var anim_ctrl: Mark85AnimationController
var audio_ctrl: Mark85AudioController
var skeleton: Skeleton3D

var _materials: Dictionary = {}  # mat_name -> StandardMaterial3D
var _base_albedo: Dictionary = {}
var _base_rough: Dictionary = {}
var _damage_sparks: GPUParticles3D
var _flicker_timer := 0.0
var _reactor_glow := 1.0
var _left_rep_pulse := 0.0
var _right_rep_pulse := 0.0
var _boot_glow := 0.25


func initialize(p_visual_root: Node3D, p_stats: Mark85SuitStats, p_anim: Mark85AnimationController, p_audio: Mark85AudioController) -> void:
	stats = p_stats
	anim_ctrl = p_anim
	audio_ctrl = p_audio
	skeleton = anim_ctrl.skeleton

	_collect_and_duplicate_materials(p_visual_root)
	_build_damage_sparks()
	if anim_ctrl:
		anim_ctrl.suit_sequence_finished.connect(_on_suit_sequence_finished)
	if stats:
		stats.stats_changed.connect(_update_damage_materials)
		stats.damage_taken.connect(_on_damage_taken)
	_update_damage_materials()
	_apply_emissives()


func _collect_and_duplicate_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat and mat is BaseMaterial3D:
					var mname := mat.resource_name
					if not _materials.has(mname):
						var dup := mat.duplicate() as BaseMaterial3D
						_materials[mname] = dup
						_base_albedo[mname] = dup.albedo_color
						_base_rough[mname] = dup.roughness
					mi.set_surface_override_material(s, _materials[mname])
	for c in node.get_children():
		_collect_and_duplicate_materials(c)


func _build_damage_sparks() -> void:
	_damage_sparks = GPUParticles3D.new()
	_damage_sparks.name = "DamageSparks"
	_damage_sparks.amount = 16
	_damage_sparks.lifetime = 0.45
	_damage_sparks.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 110.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, -12, 0)
	pm.scale_min = 0.03
	pm.scale_max = 0.07
	_damage_sparks.process_material = pm
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.03, 0.14)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(1.0, 0.85, 0.35)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.72, 0.25)
	bmat.emission_energy_multiplier = 3.5
	bm.material = bmat
	_damage_sparks.draw_pass_1 = bm
	_damage_sparks.position = Vector3(0.0, 1.38, 0.12)
	add_child(_damage_sparks)


func get_material(mat_name: String) -> BaseMaterial3D:
	return _materials.get(mat_name, null)


func get_material_names() -> Array:
	return _materials.keys()


func toggle_helmet() -> void:
	set_helmet_open(not stats.helmet_open)


func set_helmet_open(open: bool) -> void:
	if stats.helmet_open == open:
		return
	stats.helmet_open = open
	anim_ctrl.faceplate_target = 1.0 if open else 0.0
	if audio_ctrl:
		audio_ctrl.play_sfx("helmet_open" if open else "helmet_close")
	helmet_changed.emit(open)
	stats.stats_changed.emit()


func toggle_arc_reactor() -> void:
	set_arc_reactor_active(not stats.arc_reactor_active)


func set_arc_reactor_active(active: bool) -> void:
	stats.set_arc_reactor(active)
	if audio_ctrl:
		audio_ctrl.play_sfx("arc_reactor_on" if active else "arc_reactor_off")


func toggle_suit_assembly() -> void:
	if anim_ctrl.is_suit_sequence_playing():
		return
	var equip_target := not stats.suit_equipped
	stats.suit_equipped = equip_target
	anim_ctrl.trigger_suit_sequence(equip_target)
	if audio_ctrl:
		audio_ctrl.play_sfx("suit_up" if equip_target else "suit_remove")
	if _damage_sparks:
		_damage_sparks.emitting = true
	stats.stats_changed.emit()


func _on_suit_sequence_finished(equipped: bool) -> void:
	stats.suit_equipped = equipped
	if _damage_sparks:
		_damage_sparks.emitting = stats.armor_integrity < 50.0
	suit_assembly_changed.emit(equipped)
	stats.stats_changed.emit()


func pulse_repulsor_emissive(side: String, amount: float = 2.6) -> void:
	if side == "left" or side == "dual":
		_left_rep_pulse = maxf(_left_rep_pulse, amount)
	if side == "right" or side == "dual":
		_right_rep_pulse = maxf(_right_rep_pulse, amount)


func set_boot_glow(amount: float) -> void:
	_boot_glow = amount


func _on_damage_taken(_amount: float) -> void:
	if _damage_sparks:
		_damage_sparks.restart()
		_damage_sparks.emitting = true
	if audio_ctrl:
		audio_ctrl.play_sfx("armor_damage")


func _update_damage_materials() -> void:
	var dmg := 1.0 - clampf(stats.armor_integrity / maxf(stats.max_armor, 1.0), 0.0, 1.0)
	if _materials.has("Mat_ArmorRed"):
		var mr: StandardMaterial3D = _materials["Mat_ArmorRed"] as StandardMaterial3D
		if mr:
			mr.metallic = 0.62
			mr.clearcoat_enabled = true
			mr.clearcoat = 0.85 * (1.0 - dmg * 0.6)
			mr.clearcoat_roughness = 0.14 + dmg * 0.35
			mr.albedo_color = Color(1.0, 0.92, 0.92).lerp(Color(0.22, 0.18, 0.17), dmg * 0.48)
			mr.roughness = clampf(0.32 + dmg * 0.35, 0.22, 0.92)
	if _materials.has("Mat_ArmorGold"):
		var mg: StandardMaterial3D = _materials["Mat_ArmorGold"] as StandardMaterial3D
		if mg:
			mg.metallic = 0.78
			mg.clearcoat_enabled = true
			mg.clearcoat = 0.75 * (1.0 - dmg * 0.6)
			mg.clearcoat_roughness = 0.16 + dmg * 0.32
			mg.albedo_color = Color(1.0, 0.96, 0.88).lerp(Color(0.28, 0.24, 0.18), dmg * 0.45)
			mg.roughness = clampf(0.28 + dmg * 0.32, 0.18, 0.88)
	if _damage_sparks:
		_damage_sparks.emitting = dmg > 0.50


func _process(delta: float) -> void:
	if not stats:
		return
	var target_reactor := 1.0 if (stats.arc_reactor_active and stats.suit_equipped) else 0.0
	_reactor_glow = move_toward(_reactor_glow, target_reactor, delta * 2.5)
	_left_rep_pulse = move_toward(_left_rep_pulse, 0.0, delta * 5.0)
	_right_rep_pulse = move_toward(_right_rep_pulse, 0.0, delta * 5.0)

	# Low armor subtle electric flicker
	_flicker_timer += delta
	var flicker := 1.0
	if stats.armor_integrity < 25.0 and stats.arc_reactor_active:
		flicker = 0.55 + 0.45 * absf(sin(_flicker_timer * 23.0) * cos(_flicker_timer * 11.0))

	_apply_emissives(flicker)


func _apply_emissives(flicker: float = 1.0) -> void:
	var g := _reactor_glow * flicker
	if _materials.has("Mat_ArcReactor"):
		var m: BaseMaterial3D = _materials["Mat_ArcReactor"]
		m.emission_enabled = true
		m.emission = Color(0.35, 0.94, 1.0)
		m.emission_energy_multiplier = 2.8 * g
	if _materials.has("Mat_EyeGlow"):
		var m: BaseMaterial3D = _materials["Mat_EyeGlow"]
		m.emission_enabled = true
		m.emission = Color(0.55, 0.97, 1.0)
		m.emission_energy_multiplier = 3.2 * g
	if _materials.has("Mat_RepulsorLeft"):
		var m: BaseMaterial3D = _materials["Mat_RepulsorLeft"]
		m.emission_enabled = true
		m.emission = Color(0.45, 0.94, 1.0)
		m.emission_energy_multiplier = (1.6 + _left_rep_pulse * 2.2) * g
	if _materials.has("Mat_RepulsorRight"):
		var m: BaseMaterial3D = _materials["Mat_RepulsorRight"]
		m.emission_enabled = true
		m.emission = Color(0.45, 0.94, 1.0)
		m.emission_energy_multiplier = (1.6 + _right_rep_pulse * 2.2) * g
	if _materials.has("Mat_BootThrusters"):
		var m: BaseMaterial3D = _materials["Mat_BootThrusters"]
		m.emission_enabled = true
		m.emission = Color(0.38, 0.92, 1.0)
		m.emission_energy_multiplier = (1.2 + _boot_glow * 3.0) * g

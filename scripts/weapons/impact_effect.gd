class_name ImpactEffect
extends Node3D
## Expanding plasma shockwave ring, spark particles, and transient OmniLight flash.
## Auto-frees after duration.

@export var base_color := Color(0.35, 0.92, 1.0)
@export var max_scale := 2.6
@export var duration := 0.65

@onready var _ring: MeshInstance3D = $ShockwaveRing
@onready var _core: MeshInstance3D = $FlashCore
@onready var _sparks: GPUParticles3D = $Sparks
@onready var _light: OmniLight3D = $FlashLight

var _age := 0.0
var _ring_mat: ShaderMaterial
var _core_mat: ShaderMaterial


func _ready() -> void:
	_ring_mat = _ring.material_override as ShaderMaterial
	if _ring_mat:
		_ring_mat = _ring_mat.duplicate() as ShaderMaterial
		_ring.material_override = _ring_mat
		_ring_mat.set_shader_parameter("glow_color", base_color)
	_core_mat = _core.material_override as ShaderMaterial
	if _core_mat:
		_core_mat = _core_mat.duplicate() as ShaderMaterial
		_core.material_override = _core_mat
		_core_mat.set_shader_parameter("glow_color", base_color)
	_light.light_color = base_color
	_sparks.emitting = true


func configure(color: Color, scale_mult: float = 1.0, light_energy: float = 4.5) -> void:
	base_color = color
	max_scale = 2.6 * scale_mult
	if _ring_mat:
		_ring_mat.set_shader_parameter("glow_color", color)
	if _core_mat:
		_core_mat.set_shader_parameter("glow_color", color)
	if _light:
		_light.light_color = color
		_light.light_energy = light_energy


func _process(delta: float) -> void:
	_age += delta
	var t := clampf(_age / maxf(duration, 0.05), 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - t, 3.0)
	_ring.scale = Vector3.ONE * (0.2 + ease_out * max_scale)
	_core.scale = Vector3.ONE * maxf(0.01, (1.0 - t) * max_scale * 0.45)
	if _ring_mat:
		_ring_mat.set_shader_parameter("intensity", (1.0 - t) * 2.4)
	if _core_mat:
		_core_mat.set_shader_parameter("intensity", (1.0 - t) * 3.8)
	_light.light_energy = (1.0 - t) * (1.0 - t) * 4.5
	if _age >= duration + 0.15:
		queue_free()

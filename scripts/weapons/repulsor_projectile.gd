class_name RepulsorProjectile
extends Node3D
## High-speed glowing plasma bolt for left/right/dual repulsors and charged unibeam blasts.
## Uses swept raycast collision against world (layer 1) and targetable objects.

const IMPACT_SCENE := preload("res://scenes/weapons/impact_effect.tscn")

signal impacted(pos: Vector3, normal: Vector3, hit_body: Object)

@export var speed := 95.0
@export var damage := 25.0
@export var max_lifetime := 2.4
@export var beam_scale := 1.0
@export var blast_color := Color(0.45, 0.94, 1.0)

var direction := Vector3.FORWARD
var exclude_rids: Array[RID] = []
var _age := 0.0
var _hit := false

@onready var _core: MeshInstance3D = $BoltCore
@onready var _halo: MeshInstance3D = $BoltHalo
@onready var _light: OmniLight3D = $BoltLight


func setup(dir: Vector3, p_speed: float, p_damage: float, p_scale: float, p_color: Color, p_excludes: Array[RID] = []) -> void:
	direction = dir.normalized()
	speed = p_speed
	damage = p_damage
	beam_scale = p_scale
	blast_color = p_color
	exclude_rids = p_excludes.duplicate()
	if is_inside_tree():
		_apply_visuals()


func _ready() -> void:
	_apply_visuals()
	if direction.length_squared() > 0.001:
		look_at(global_position + direction, Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT)


func _apply_visuals() -> void:
	if _core:
		_core.scale = Vector3(beam_scale, beam_scale, beam_scale * 1.4)
		var cm := (_core.material_override as ShaderMaterial)
		if cm:
			cm = cm.duplicate() as ShaderMaterial
			_core.material_override = cm
			cm.set_shader_parameter("glow_color", blast_color)
	if _halo:
		_halo.scale = Vector3(beam_scale * 1.65, beam_scale * 1.65, beam_scale * 2.1)
		var hm := (_halo.material_override as ShaderMaterial)
		if hm:
			hm = hm.duplicate() as ShaderMaterial
			_halo.material_override = hm
			hm.set_shader_parameter("glow_color", blast_color)
	if _light:
		_light.light_color = blast_color
		_light.light_energy = 2.6 * minf(beam_scale, 2.5)


func _physics_process(delta: float) -> void:
	if _hit:
		return
	_age += delta
	var step := direction * speed * delta
	var from := global_position
	var to := from + step

	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1 | 4 | 8
	q.exclude = exclude_rids
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		_on_impact(hit.position, hit.normal, hit.collider)
		return

	global_position = to
	if global_position.y <= 0.0:
		_on_impact(Vector3(global_position.x, 0.02, global_position.z), Vector3.UP, null)
		return

	if _age >= max_lifetime:
		queue_free()


func _on_impact(pos: Vector3, normal: Vector3, collider: Object) -> void:
	_hit = true
	if collider and collider.has_method("take_damage"):
		collider.take_damage(damage)
	var parent_node := get_tree().current_scene if get_tree() else null
	if parent_node:
		var imp := IMPACT_SCENE.instantiate() as ImpactEffect
		parent_node.add_child(imp)
		imp.global_position = pos + normal * 0.05
		imp.configure(blast_color, clampf(beam_scale * 0.85, 0.7, 2.4), 4.0 * minf(beam_scale, 2.2))
	impacted.emit(pos, normal, collider)
	queue_free()

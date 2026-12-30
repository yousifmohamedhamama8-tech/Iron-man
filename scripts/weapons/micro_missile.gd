class_name MicroMissile
extends Node3D
## Homing shoulder micro-missile with curved ejection arc, exhaust flame,
## trail ribbon, and plasma/thermal impact detonation.

const IMPACT_SCENE := preload("res://scenes/weapons/impact_effect.tscn")
const EXPLOSION_SFX := preload("res://assets/audio/sfx/impact_explosion.wav")

signal detonated(pos: Vector3, hit_body: Object)

@export var initial_speed := 18.0
@export var max_speed := 52.0
@export var acceleration := 38.0
@export var turn_rate := 5.2
@export var damage := 45.0
@export var max_lifetime := 4.0

var target_node: Node3D
var target_point := Vector3.ZERO
var has_target_point := false
var exclude_rids: Array[RID] = []

var _velocity := Vector3.FORWARD * 18.0
var _age := 0.0
var _detonated := false
var _trail_points: PackedVector3Array = PackedVector3Array()
var _trail_mesh: ImmediateMesh
var _trail_node: MeshInstance3D


func setup(launch_dir: Vector3, p_target_node: Node3D, p_target_point: Vector3, p_excludes: Array[RID] = []) -> void:
	_velocity = launch_dir.normalized() * initial_speed
	target_node = p_target_node
	target_point = p_target_point
	has_target_point = true
	exclude_rids = p_excludes.duplicate()


func _ready() -> void:
	_trail_mesh = ImmediateMesh.new()
	_trail_node = MeshInstance3D.new()
	_trail_node.mesh = _trail_mesh
	_trail_node.top_level = true
	_trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.72, 0.35, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_node.material_override = mat
	add_child(_trail_node)
	_trail_points.append(global_position)


func _physics_process(delta: float) -> void:
	if _detonated:
		return
	_age += delta

	# Homing kicks in after brief upward/outward ejection clearance
	if _age > 0.14:
		var aim := target_point
		if target_node and is_instance_valid(target_node):
			aim = target_node.global_position + Vector3(0.0, 1.0, 0.0)
		if has_target_point or (target_node and is_instance_valid(target_node)):
			var desired_dir := (aim - global_position).normalized()
			var cur_dir := _velocity.normalized()
			var new_dir := cur_dir.slerp(desired_dir, clampf(turn_rate * delta, 0.0, 1.0)).normalized()
			var spd := minf(_velocity.length() + acceleration * delta, max_speed)
			_velocity = new_dir * spd
			if global_position.distance_to(aim) < 1.0:
				_detonate(aim, target_node)
				return

	var from := global_position
	var to := from + _velocity * delta
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1 | 4 | 8
	q.exclude = exclude_rids
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		_detonate(hit.position, hit.collider)
		return

	global_position = to
	if _velocity.length_squared() > 0.1:
		look_at(global_position + _velocity.normalized(), Vector3.UP if absf(_velocity.normalized().dot(Vector3.UP)) < 0.96 else Vector3.RIGHT)
	if global_position.y <= 0.05:
		_detonate(Vector3(global_position.x, 0.05, global_position.z), null)
		return

	_update_trail()
	if _age >= max_lifetime:
		_detonate(global_position, null)


func _update_trail() -> void:
	_trail_points.append(global_position)
	if _trail_points.size() > 18:
		_trail_points.remove_at(0)
	_trail_mesh.clear_surfaces()
	if _trail_points.size() < 2:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in _trail_points:
		_trail_mesh.surface_add_vertex(p)
	_trail_mesh.surface_end()


func _detonate(pos: Vector3, collider: Object) -> void:
	if _detonated:
		return
	_detonated = true
	if collider and collider.has_method("take_damage"):
		collider.take_damage(damage)
	var parent_node := get_tree().current_scene if get_tree() else null
	if parent_node:
		var imp := IMPACT_SCENE.instantiate() as ImpactEffect
		parent_node.add_child(imp)
		imp.global_position = pos
		imp.configure(Color(1.0, 0.56, 0.18), 1.85, 6.0)
		var snd := AudioStreamPlayer3D.new()
		snd.stream = EXPLOSION_SFX
		snd.max_distance = 160.0
		parent_node.add_child(snd)
		snd.global_position = pos
		snd.finished.connect(snd.queue_free)
		snd.play()
	detonated.emit(pos, collider)
	queue_free()

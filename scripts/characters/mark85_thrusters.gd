class_name Mark85ThrusterVFX
extends Node
## Attaches palm repulsor flames, boot thruster jets, glow halos, mobile-friendly
## exhaust sparks, ground-wash dust, dynamic flight ribbon trails, and budgeted OmniLights
## to BoneAttachment3D sockets on the Mark 85 Skeleton3D.

const FLAME_SHADER := preload("res://shaders/thruster_flame.gdshader")
const GLOW_SHADER := preload("res://shaders/repulsor_glow.gdshader")

var boot_intensity := 0.0
var palm_intensity := 0.0
var target_boot_intensity := 0.0
var target_palm_intensity := 0.0
var boost_factor := 0.0
var ground_distance := 0.0
var left_palm_boost := 0.0
var right_palm_boost := 0.0
var reactor_charge_ratio := 0.0

var left_palm_socket: BoneAttachment3D
var right_palm_socket: BoneAttachment3D
var left_boot_socket: BoneAttachment3D
var right_boot_socket: BoneAttachment3D
var reactor_socket: BoneAttachment3D

var _boot_flames: Array[MeshInstance3D] = []
var _boot_mats: Array[ShaderMaterial] = []
var _palm_flames: Array[MeshInstance3D] = []
var _palm_mats: Array[ShaderMaterial] = []
var _palm_halos: Array[MeshInstance3D] = []
var _charge_orb: MeshInstance3D
var _charge_mat: ShaderMaterial
var _ground_wash: GPUParticles3D
var _boot_light: OmniLight3D
var _palm_light: OmniLight3D
var _trails: Array[Dictionary] = []  # {socket, mesh, points}
var _exhaust_sparks: Array[GPUParticles3D] = []


func initialize(skeleton: Skeleton3D, owner_node: Node3D) -> void:
	if not skeleton:
		return
	left_palm_socket = _attach_socket(skeleton, "LeftPalmRepulsor")
	right_palm_socket = _attach_socket(skeleton, "RightPalmRepulsor")
	left_boot_socket = _attach_socket(skeleton, "LeftBootThruster")
	right_boot_socket = _attach_socket(skeleton, "RightBootThruster")
	reactor_socket = _attach_socket(skeleton, "ArcReactorHousing")

	# Boot jets (pointing -Y straight down out of soles)
	for sock in [left_boot_socket, right_boot_socket]:
		var f := _create_flame_cone(0.055, 0.008, 0.72, Vector3(0, -0.36, 0), Vector3.ZERO)
		sock.add_child(f)
		_boot_flames.append(f)
		_boot_mats.append(f.material_override as ShaderMaterial)
		var sp := _create_spark_emitter(10, 0.25, Vector3(0, -1, 0), 6.0)
		sock.add_child(sp)
		_exhaust_sparks.append(sp)
		_trails.append(_create_trail(sock, owner_node, Color(0.42, 0.92, 1.0, 0.55)))

	# Palm repulsor jets & glowing halos
	var i := 0
	for sock in [left_palm_socket, right_palm_socket]:
		var sx := 1.0 if i == 0 else -1.0  # Left palm in glTF faces -X inward
		var rot := Vector3(0, 0, sx * PI * 0.5)
		var f := _create_flame_cone(0.036, 0.006, 0.48, Vector3(-sx * 0.24, 0, 0), rot)
		sock.add_child(f)
		_palm_flames.append(f)
		_palm_mats.append(f.material_override as ShaderMaterial)
		var halo := _create_glow_orb(0.065)
		sock.add_child(halo)
		_palm_halos.append(halo)
		_trails.append(_create_trail(sock, owner_node, Color(0.35, 0.88, 1.0, 0.35)))
		i += 1

	# Converging charge orb on reactor / forward chest
	if reactor_socket:
		_charge_orb = _create_glow_orb(0.18)
		_charge_orb.position = Vector3(0, 0, 0.16)
		_charge_orb.visible = false
		_charge_mat = _charge_orb.material_override as ShaderMaterial
		reactor_socket.add_child(_charge_orb)

	# Budgeted dynamic lights (only 2 total for mobile performance!)
	_boot_light = OmniLight3D.new()
	_boot_light.light_color = Color(0.35, 0.88, 1.0)
	_boot_light.omni_range = 6.5
	_boot_light.light_energy = 0.0
	_boot_light.position = Vector3(0, 0.15, 0)
	owner_node.add_child(_boot_light)

	_palm_light = OmniLight3D.new()
	_palm_light.light_color = Color(0.45, 0.95, 1.0)
	_palm_light.omni_range = 5.0
	_palm_light.light_energy = 0.0
	_palm_light.position = Vector3(0, 1.25, -0.35)
	owner_node.add_child(_palm_light)

	# Ground-wash dust particles (active when hovering low over ground)
	_ground_wash = GPUParticles3D.new()
	_ground_wash.amount = 18
	_ground_wash.lifetime = 0.7
	_ground_wash.emitting = false
	_ground_wash.top_level = true
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.25, 0)
	pm.spread = 90.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 6.0
	pm.gravity = Vector3(0, -1.5, 0)
	pm.scale_min = 0.14
	pm.scale_max = 0.34
	pm.color = Color(0.76, 0.78, 0.82, 0.38)
	_ground_wash.process_material = pm
	var dm := SphereMesh.new()
	dm.radius = 0.25
	dm.height = 0.5
	dm.radial_segments = 8
	dm.rings = 4
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.albedo_color = Color(0.78, 0.8, 0.84, 0.26)
	dm.material = dmat
	_ground_wash.draw_pass_1 = dm
	owner_node.add_child(_ground_wash)


func _attach_socket(skeleton: Skeleton3D, bone_name: String) -> BoneAttachment3D:
	var att := BoneAttachment3D.new()
	att.name = bone_name + "Socket"
	att.bone_name = bone_name
	skeleton.add_child(att)
	return att


func _create_flame_cone(r_top: float, r_bot: float, height: float, pos: Vector3, rot: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = height
	cm.radial_segments = 12
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	var mat := ShaderMaterial.new()
	mat.shader = FLAME_SHADER
	mat.set_shader_parameter("intensity", 0.0)
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi


func _create_glow_orb(radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 12
	sm.rings = 6
	mi.mesh = sm
	var mat := ShaderMaterial.new()
	mat.shader = GLOW_SHADER
	mat.set_shader_parameter("intensity", 2.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi


func _create_spark_emitter(amount: int, life: float, dir: Vector3, speed: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = dir
	pm.spread = 18.0
	pm.initial_velocity_min = speed * 0.7
	pm.initial_velocity_max = speed * 1.2
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.03
	pm.scale_max = 0.06
	p.process_material = pm
	var bm := BoxMesh.new()
	bm.size = Vector3(0.03, 0.14, 0.03)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(0.55, 0.94, 1.0)
	bm.material = bmat
	p.draw_pass_1 = bm
	return p


func _create_trail(sock: BoneAttachment3D, owner_node: Node3D, col: Color) -> Dictionary:
	var mesh := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = col
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	owner_node.add_child(mi)
	return {"socket": sock, "mesh": mesh, "points": PackedVector3Array()}


func update_vfx(delta: float, char_pos: Vector3, emit_trails: bool) -> void:
	boot_intensity = move_toward(boot_intensity, target_boot_intensity, delta * 5.2)
	palm_intensity = move_toward(palm_intensity, target_palm_intensity, delta * 6.0)
	left_palm_boost = move_toward(left_palm_boost, 0.0, delta * 5.5)
	right_palm_boost = move_toward(right_palm_boost, 0.0, delta * 5.5)

	var b_scale_y := 0.55 + boot_intensity * (0.95 + boost_factor * 1.15)
	for i in _boot_flames.size():
		var f := _boot_flames[i]
		var active := boot_intensity > 0.03
		f.visible = active
		if active:
			f.scale = Vector3(1.0 + boost_factor * 0.35, b_scale_y, 1.0 + boost_factor * 0.35)
			_boot_mats[i].set_shader_parameter("intensity", boot_intensity * (1.2 + boost_factor * 0.9))
			_boot_mats[i].set_shader_parameter("heat_mix", boost_factor * 0.75)
		if i < _exhaust_sparks.size():
			_exhaust_sparks[i].emitting = boot_intensity > 0.35

	var palm_boosts := [left_palm_boost, right_palm_boost]
	for i in _palm_flames.size():
		var eff := clampf(palm_intensity + palm_boosts[i], 0.0, 2.2)
		var f := _palm_flames[i]
		var h := _palm_halos[i]
		f.visible = eff > 0.05
		h.visible = eff > 0.05
		if f.visible:
			f.scale = Vector3(0.85, 0.45 + eff * 0.75, 0.85)
			_palm_mats[i].set_shader_parameter("intensity", eff * 1.15)
			h.scale = Vector3.ONE * (0.65 + eff * 0.75)

	if _charge_orb:
		_charge_orb.visible = reactor_charge_ratio > 0.02
		if _charge_orb.visible:
			_charge_orb.scale = Vector3.ONE * (0.45 + reactor_charge_ratio * 2.1)
			_charge_mat.set_shader_parameter("intensity", 1.8 + reactor_charge_ratio * 3.0)

	# Budgeted dynamic lights
	if _boot_light:
		_boot_light.light_energy = boot_intensity * (1.9 + boost_factor * 1.8)
		_boot_light.visible = _boot_light.light_energy > 0.02
	if _palm_light:
		var pe := maxf(palm_intensity, maxf(left_palm_boost, right_palm_boost)) + reactor_charge_ratio * 1.5
		_palm_light.light_energy = pe * 1.8
		_palm_light.visible = _palm_light.light_energy > 0.02

	# Ground-wash dust when hovering near ground
	if _ground_wash:
		_ground_wash.global_position = Vector3(char_pos.x, 0.12, char_pos.z)
		_ground_wash.emitting = boot_intensity > 0.25 and ground_distance < 4.5

	# Flight ribbon trails
	for tr in _trails:
		var sock: BoneAttachment3D = tr["socket"]
		var mesh: ImmediateMesh = tr["mesh"]
		var pts: PackedVector3Array = tr["points"]
		if emit_trails and boot_intensity > 0.35:
			pts.append(sock.global_position)
			if pts.size() > 14:
				pts.remove_at(0)
		elif pts.size() > 0:
			pts.remove_at(0)
		tr["points"] = pts
		mesh.clear_surfaces()
		if pts.size() >= 2:
			mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
			for p in pts:
				mesh.surface_add_vertex(p)
			mesh.surface_end()


func get_socket_world_pos(which: String) -> Vector3:
	match which:
		"left_palm": return left_palm_socket.global_position if left_palm_socket else Vector3.ZERO
		"right_palm": return right_palm_socket.global_position if right_palm_socket else Vector3.ZERO
		"left_boot": return left_boot_socket.global_position if left_boot_socket else Vector3.ZERO
		"right_boot": return right_boot_socket.global_position if right_boot_socket else Vector3.ZERO
		"reactor": return reactor_socket.global_position if reactor_socket else Vector3.ZERO
	return Vector3.ZERO

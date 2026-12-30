class_name Mark85AudioController
extends Node
## Spatial SFX manager for Mark 85 suit, footsteps, continuous thruster loop,
## weapon blasts, missiles, impacts, and target lock.

const SFX_PATHS := {
	"servo_mech": "res://assets/audio/sfx/servo_mech.wav",
	"helmet_open": "res://assets/audio/sfx/helmet_open.wav",
	"helmet_close": "res://assets/audio/sfx/helmet_close.wav",
	"suit_up": "res://assets/audio/sfx/suit_up.wav",
	"suit_remove": "res://assets/audio/sfx/suit_remove.wav",
	"arc_reactor_on": "res://assets/audio/sfx/arc_reactor_on.wav",
	"arc_reactor_off": "res://assets/audio/sfx/arc_reactor_off.wav",
	"footstep_metal": "res://assets/audio/sfx/footstep_metal.wav",
	"jump_launch": "res://assets/audio/sfx/jump_launch.wav",
	"land_heavy": "res://assets/audio/sfx/land_heavy.wav",
	"thruster_ignite": "res://assets/audio/sfx/thruster_ignite.wav",
	"thruster_loop": "res://assets/audio/sfx/thruster_loop.wav",
	"repulsor_fire": "res://assets/audio/sfx/repulsor_fire.wav",
	"repulsor_charge": "res://assets/audio/sfx/repulsor_charge.wav",
	"unibeam_fire": "res://assets/audio/sfx/unibeam_fire.wav",
	"missile_launch": "res://assets/audio/sfx/missile_launch.wav",
	"impact_explosion": "res://assets/audio/sfx/impact_explosion.wav",
	"target_lock": "res://assets/audio/sfx/target_lock.wav",
	"armor_damage": "res://assets/audio/sfx/armor_damage.wav",
}

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer3D] = []
var _thruster_player: AudioStreamPlayer3D


func _ready() -> void:
	for k: String in SFX_PATHS:
		if ResourceLoader.exists(SFX_PATHS[k]):
			_streams[k] = load(SFX_PATHS[k])
	for i in 6:
		var p := AudioStreamPlayer3D.new()
		p.max_distance = 120.0
		add_child(p)
		_pool.append(p)
	_thruster_player = AudioStreamPlayer3D.new()
	_thruster_player.max_distance = 120.0
	_thruster_player.volume_db = -40.0
	if _streams.has("thruster_loop"):
		var s := (_streams["thruster_loop"] as AudioStreamWAV).duplicate() as AudioStreamWAV
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = int(s.get_length() * s.mix_rate)
		_thruster_player.stream = s
	add_child(_thruster_player)


func get_loaded_count() -> int:
	return _streams.size()


func play_sfx(key: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if not _streams.has(key):
		return
	var chosen: AudioStreamPlayer3D = _pool[0]
	for p in _pool:
		if not p.playing:
			chosen = p
			break
	chosen.stream = _streams[key]
	chosen.volume_db = volume_db
	chosen.pitch_scale = pitch
	chosen.play()


func update_thruster_loop(intensity: float, boost: float) -> void:
	if not _thruster_player or not _thruster_player.stream:
		return
	if intensity > 0.06:
		if not _thruster_player.playing:
			_thruster_player.play()
		_thruster_player.volume_db = lerpf(-26.0, -3.0, clampf(intensity, 0.0, 1.0)) + boost * 3.0
		_thruster_player.pitch_scale = 0.78 + intensity * 0.42 + boost * 0.38
	else:
		if _thruster_player.playing:
			_thruster_player.stop()

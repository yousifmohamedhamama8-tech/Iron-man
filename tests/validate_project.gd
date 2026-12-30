extends SceneTree
## Engine-level validation of all project resources (.gd, .gdshader, .tscn, .glb, .wav).
## Uses default ResourceLoader cache mode (avoids Godot 4.4 headless CACHE_MODE_IGNORE SIGABRT).
## Run: godot --headless --path . -s res://tests/validate_project.gd

var _errors := 0
var _counts := {"gd": 0, "gdshader": 0, "tscn": 0, "glb": 0, "wav": 0}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== Validating Mark 85 project resources ==")
	_walk("res://")
	print("== Checked %d scripts, %d shaders, %d scenes, %d models, %d audio; %d errors ==" % [
		_counts.gd, _counts.gdshader, _counts.tscn, _counts.glb, _counts.wav, _errors])
	await process_frame
	quit(1 if _errors > 0 else 0)


func _walk(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if sub.begins_with(".") or sub == "build" or sub == "android" or sub == "tools" or sub == "tests":
			continue
		_walk(dir_path.path_join(sub))
	for f in dir.get_files():
		var ext := f.get_extension().to_lower()
		if _counts.has(ext):
			_counts[ext] += 1
			_validate(dir_path.path_join(f), ext)


func _fail(path: String, why: String) -> void:
	_errors += 1
	printerr("  FAIL  %s: %s" % [path, why])


func _validate(path: String, ext: String) -> void:
	var res := ResourceLoader.load(path)
	if res == null:
		_fail(path, "failed to load")
		return
	match ext:
		"gd":
			var s := res as GDScript
			if s == null or not s.can_instantiate():
				_fail(path, "script did not compile")
				return
		"gdshader":
			var sh := res as Shader
			if sh == null or sh.code.strip_edges().is_empty():
				_fail(path, "empty or invalid shader")
				return
			var mat := ShaderMaterial.new()
			mat.shader = sh
		"tscn", "glb":
			var ps := res as PackedScene
			if ps == null or not ps.can_instantiate():
				_fail(path, "scene/model cannot be instantiated")
				return
			var inst := ps.instantiate()
			if inst == null:
				_fail(path, "instantiate() returned null")
				return
			inst.free()
		"wav":
			var wav := res as AudioStreamWAV
			if wav == null or wav.get_length() <= 0.0:
				_fail(path, "invalid or empty audio WAV")
				return
	print("  OK    ", path)

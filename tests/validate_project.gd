extends SceneTree
## Engine-level validation of every project resource.
## Loads all .gd scripts, .gdshader files and .tscn scenes through the real
## Godot loader. Parse/compile errors are also printed by the engine itself;
## the CI step additionally greps the log for "SCRIPT ERROR"/"Parse Error".
## Run: godot --headless --path . -s res://tests/validate_project.gd

var _errors := 0
var _counts := {"gd": 0, "gdshader": 0, "tscn": 0}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== Validating project resources ==")
	_walk("res://")
	print("== Checked %d scripts, %d shaders, %d scenes; %d errors ==" % [
		_counts.gd, _counts.gdshader, _counts.tscn, _errors])
	quit(1 if _errors > 0 else 0)


func _walk(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if sub.begins_with(".") or sub == "build" or sub == "android":
			continue
		_walk(dir_path.path_join(sub))
	for f in dir.get_files():
		var ext := f.get_extension()
		if _counts.has(ext):
			_counts[ext] += 1
			_validate(dir_path.path_join(f), ext)


func _fail(path: String, why: String) -> void:
	_errors += 1
	printerr("  FAIL  %s: %s" % [path, why])


func _validate(path: String, ext: String) -> void:
	var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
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
			# Instantiate a material so the shader is parsed for uniforms.
			var mat := ShaderMaterial.new()
			mat.shader = sh
		"tscn":
			var ps := res as PackedScene
			if ps == null or not ps.can_instantiate():
				_fail(path, "scene cannot be instantiated")
				return
			var inst := ps.instantiate()
			if inst == null:
				_fail(path, "instantiate() returned null")
				return
			inst.free()
	print("  OK    ", path)

extends SceneTree

func _initialize() -> void:
	# Let the root enter the tree before integration tests add scenes.
	run_suites.call_deferred()

func run_suites() -> void:
	var failed: int = 0
	var count: int = 0
	for file: String in DirAccess.get_files_at("res://tests"):
		if not file.match("test_*.gd"):
			continue
		var script: Script = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			printerr("FAIL ", file)
			failed += 1
			continue
		var suite: RefCounted = script.new()
		for method: Dictionary in suite.get_method_list():
			if not method.name.begins_with("test_"):
				continue
			count += 1
			if suite.call(method.name) != true:
				printerr("FAIL ", file, " ", method.name)
				failed += 1
	print(count, " tests, ", failed, " failures")
	quit(1 if failed > 0 or count == 0 else 0)

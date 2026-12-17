extends SceneTree

# Engine tests always run with the demo theme, whatever themes/active says.
# Each folder under tests/ that holds test_*.gd files runs in its own process
# with the theme named in its tests.json ({"theme": "<id>"}), or the project's
# active theme when that file is missing.
#
#   godot --headless --script res://tests/run_tests.gd
#   godot --headless --script res://tests/run_tests.gd -- --theme=<id> --dir=res://tests/<folder>
const ROOT := "res://tests"
const ENGINE_THEME := "demo"

func _initialize() -> void:
	# Let the root enter the tree before integration tests add scenes.
	start.call_deferred()

func option(key: String) -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--%s="%key):
			return arg.trim_prefix("--%s="%key)
	return ""

func start() -> void:
	var theme := option("theme")
	var folder := option("dir")
	if theme.is_empty():
		quit(run_all())
	else:
		quit(await run_suites(ROOT if folder.is_empty() else folder))

static func has_tests(folder: String) -> bool:
	for file: String in DirAccess.get_files_at(folder):
		if file.match("test_*.gd"):
			return true
	return false

static func suite_theme(folder: String) -> String:
	var setting: Variant = ProjectSettings.get_setting("themes/active",ENGINE_THEME)
	var file := folder.path_join("tests.json")
	if FileAccess.file_exists(file):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
		if data is Dictionary and data.get("theme") is String:
			return data.theme
		printerr("FAIL ",file," must be an object with a theme")
		return ""
	return str(setting)

# Folders below tests/ that hold their own suites, in a stable order.
static func folders() -> PackedStringArray:
	var found := PackedStringArray()
	var pending := PackedStringArray([ROOT])
	while not pending.is_empty():
		var folder := pending[0]
		pending.remove_at(0)
		var children := DirAccess.get_directories_at(folder)
		children.sort()
		for child: String in children:
			if child.begins_with("."):
				continue
			var path := folder.path_join(child)
			if has_tests(path):
				found.append(path)
			pending.append(path)
	return found

func run_all() -> int:
	var failed := run_child(ENGINE_THEME,ROOT)
	for folder: String in folders():
		var theme := suite_theme(folder)
		failed += 1 if theme.is_empty() else run_child(theme,folder)
	return 1 if failed>0 else 0

func run_child(theme: String, folder: String) -> int:
	print("== ",folder," (theme ",theme,")")
	var args := PackedStringArray()
	if DisplayServer.get_name()=="headless":
		args.append("--headless")
	args.append_array(["--path",ProjectSettings.globalize_path("res://"),"--script",ROOT.path_join("run_tests.gd"),"--","--theme="+theme,"--dir="+folder])
	var output := []
	var code := OS.execute(OS.get_executable_path(),args,output,true)
	for text: String in output:
		printraw(text)
	if code!=0:
		printerr("FAIL ",folder," exited with ",code)
		return 1
	return 0

func run_suites(folder: String) -> int:
	var failed: int = 0
	var count: int = 0
	for file: String in DirAccess.get_files_at(folder):
		if not file.match("test_*.gd"):
			continue
		var script: Script = load(folder.path_join(file))
		if script == null or not script.can_instantiate():
			printerr("FAIL ", file)
			failed += 1
			continue
		var suite: RefCounted = script.new()
		for method: Dictionary in suite.get_method_list():
			if not method.name.begins_with("test_"):
				continue
			count += 1
			# A test that awaits frames hands back its state; wait for its result.
			var result: Variant = suite.call(method.name)
			if result is Object and result.has_signal("completed"):
				result = await result.completed
			if result != true:
				printerr("FAIL ", file, " ", method.name)
				failed += 1
	print(count, " tests, ", failed, " failures")
	return 1 if failed > 0 or count == 0 else 0

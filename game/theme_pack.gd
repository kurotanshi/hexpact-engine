extends RefCounted

const B = preload("../core/balance.gd")

# Chosen once, before any of the UI's static tables or textures are cached.
static var default_id: String = default_theme()
static var id: String = select(ProjectSettings.get_setting("themes/active",default_id),OS.get_cmdline_user_args())
static var manifest: Dictionary = json_at(path(id,"pack.json"))
static var fallback: String = id if manifest.get("standalone",false) else default_id
static var base: Dictionary = json_at(path(fallback,"theme.json"))
static var config: Dictionary = base if id==fallback else dictionary("theme.json")

static var balance_error: String = B.load_balance(path(id,"balance"))

static func _static_init() -> void:
	if not balance_error.is_empty():
		push_error(balance_error)
	# Older standalone packs have no separate UI accent.
	config.colors.get_or_add("accent",config.colors.frost)

static func default_theme() -> String:
	var pack: String = ProjectSettings.get_setting("themes/base","demo")
	return pack if FileAccess.file_exists(path(pack,"pack.json")) else "demo"

static func select(setting: String, args: PackedStringArray) -> String:
	for arg: String in args:
		if arg.begins_with("--theme="):
			setting = arg.trim_prefix("--theme=")
	if setting==default_id:
		return default_id
	if not setting.is_empty() and ("_"+setting.replace("-","_")).is_valid_unicode_identifier():
		var candidate: Variant = json_at(path(setting,"pack.json"))
		if candidate is Dictionary and candidate.get("id")==setting:
			return setting
	push_warning("Unknown theme, using "+default_id)
	return default_id

static func path(pack: String, file: String) -> String:
	if file.is_absolute_path() or ".." in file or ":" in file or "\\" in file:
		return ""
	return "res://themes/%s/%s" % [pack,file]

static func json_at(file: String) -> Variant:
	if file.is_empty() or not FileAccess.file_exists(file):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(file))

static func resolve(file: String) -> String:
	var active := path(id,file)
	return active if FileAccess.file_exists(active) else path(fallback,file)

static func array(file: String) -> Array:
	return json_at(resolve(file))

static func overlay(target: Dictionary, changes: Dictionary) -> Dictionary:
	for key: String in changes:
		if target.get(key) is Dictionary and changes[key] is Dictionary:
			overlay(target[key],changes[key])
		else:
			target[key] = changes[key]
	return target

static func dictionary(file: String) -> Dictionary:
	var data: Variant = json_at(path(fallback,file))
	var result: Dictionary = data if data is Dictionary else {}
	if id!=fallback:
		var active: Variant = json_at(path(id,file))
		if active is Dictionary:
			overlay(result,active)
	return result

# Try all formats in the active pack before consulting the built-in roots.
static func asset(group: String, name: String = "") -> String:
	for pack: String in ([id,fallback] if id!=fallback else [fallback]):
		var settings := config if pack==id else base
		var relative: String
		match group:
			"font": relative = settings.fonts.fallback
			"audio": relative = settings.audio_root.path_join(name)
			_: relative = settings.roots[group].path_join(name)
		var file := path(pack,relative)
		if file.is_empty():
			continue
		if group=="font" and file.get_extension().to_lower() not in ["ttf","otf","woff","woff2"]:
			continue
		if group=="ui" and name.ends_with(".json"):
			if FileAccess.file_exists(file):
				return file
		elif group in ["audio","font"]:
			if ResourceLoader.exists(file):
				return file
		else:
			for ext: String in [".png",".svg"]:
				if ResourceLoader.exists(file+ext):
					return file+ext
	return ""

# Display rows can translate existing entries but cannot change battle rules.
const DISPLAY_FIELDS := ["name","description","weapon","oath_line","attack_name","skill_name","faction","arc","personality"]

static func apply_text(records: Dictionary, rows: Array) -> void:
	for row: Dictionary in rows:
		if not records.has(row.get("id")):
			continue
		var record: Dictionary = records[row.id]
		for field: String in DISPLAY_FIELDS:
			if row.get(field) is Dictionary:
				record[field] = overlay(record.get(field,{}),row[field])

static func records(table: String) -> Dictionary:
	var file := table+".json"
	var result: Dictionary = {}
	var roster: Array
	match table:
		"creatures": roster = B.creatures.values()
		"spells": roster = B.spells.values()
		"classes": roster = B.classes.values()
		"masters": roster = json_at("res://data/rules/masters.json")
		_: return {}
	for row: Dictionary in roster:
		var record: Dictionary = row if table=="masters" else {"id":row.id}
		# Keep every rule ID addressable, including units outside the demo.
		for field: String in ["name","attack_name","skill_name","weapon","description"]:
			record[field] = {"zh":row.id,"en":row.id}
		result[row.id] = record
	for pack: String in ([fallback,id] if id!=fallback else [id]):
		var rows: Variant = json_at(path(pack,file))
		if rows is Array:
			apply_text(result,rows)
	return result

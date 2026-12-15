extends RefCounted

const B = preload("../core/balance.gd")

# Chosen once, before any of the UI's static tables or textures are cached.
static var default_id: String = default_theme()
static var theme_error := ""
static var id: String = select(ProjectSettings.get_setting("themes/active",default_id),OS.get_cmdline_user_args())
static var manifest: Dictionary = json_at(path(id,"pack.json"))
static var fallback: String = id if manifest.get("standalone",false) else default_id
static var base: Dictionary = json_at(path(fallback,"theme.json"))
static var config: Dictionary = base if id==fallback else dictionary("theme.json")

static var skirmish_adjustment: int = B.tuning.adjustment
static var balance_error: String = load_rules()

static func load_rules() -> String:
	var value: Variant = B.integers(manifest.get("skirmish_adjustment",B.tuning.adjustment))
	if not value is int or B.adjustment(value)<0:
		return path(id,"pack.json")+" skirmish_adjustment must be an integer from 0 to 39"
	skirmish_adjustment = value
	return B.load_balance(path(id,"balance"))

static var terms: Dictionary = dictionary("terms.json")

static func next_language(lang: String) -> String:
	var languages := terms.title.keys() as Array
	return languages[(languages.find(lang)+1)%languages.size()]

static func fill_languages(value: Variant) -> void:
	if value is Dictionary:
		if value.has("en") and value.has("zh"):
			for lang: String in terms.title:
				value.get_or_add(lang,value.en)
		else:
			for key: Variant in value:
				fill_languages(value[key])
	elif value is Array:
		for row: Variant in value:
			fill_languages(row)

static func _static_init() -> void:
	# Standalone packs predating these labels have no demo dictionary to inherit.
	terms.get_or_add("player_number",{"zh":"P%d","en":"P%d"})
	terms.get_or_add("tile_healing",{"zh":"+1 HP","en":"+1 HP"})
	terms.get_or_add("balance_mismatch",{"zh":"存檔的數值版本不同","en":"Different balance version"})
	terms.get_or_add("album",{"zh":"收藏冊","en":"Collection"})
	terms.get_or_add("decor",{"zh":"場景裝飾","en":"Scene detail"})
	terms.get_or_add("decor_levels",{"zh":["關閉","減量","完整"],"en":["Off","Reduced","Full"]})
	fill_languages(terms)
	if not balance_error.is_empty():
		push_error(balance_error)
	if config.get("piece_outline","side") not in ["ink","side"]:
		push_warning("Unknown piece_outline, using side")
		config.piece_outline = "side"
	# Older standalone packs have no separate UI accent.
	config.colors.get_or_add("accent",config.colors.frost)

static func read_pixel_size(value: Variant, fallback_size: float, source: String) -> float:
	if (value is int or value is float) and is_finite(value) and value>0:
		return value
	push_warning("Expected a positive pixel size in "+source)
	return fallback_size

# Optional battle look. Themes without these keys keep the v0.1.0 picture.
const DEFAULT_PITCH := 41.0
const PITCH_RANGE := Vector2(20.0,70.0)
# Upper limits keep a typo from flooding the board with shadow or motion.
const GROUNDING_LIMITS := {"shadow_strength":1.0,"shadow_length":4.0,"hop_height":1.0,"breath_amplitude":0.2}

static func number(value: Variant, low: float, high: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value>=low and value<=high

static func camera_pitch() -> float:
	var camera: Variant = config.get("camera",{})
	if not camera is Dictionary or not camera.has("pitch"):
		return DEFAULT_PITCH
	if number(camera.pitch,PITCH_RANGE.x,PITCH_RANGE.y):
		return float(camera.pitch)
	push_warning("theme.json camera.pitch must be from %d to %d degrees, using %d"%[PITCH_RANGE.x,PITCH_RANGE.y,DEFAULT_PITCH])
	return DEFAULT_PITCH

# Empty when the theme has no grounding block. Missing or invalid keys turn
# only their own part off, so a theme can adopt one effect at a time.
static func grounding() -> Dictionary:
	return read_grounding(config.get("grounding"))

static func read_grounding(source: Variant) -> Dictionary:
	if source==null:
		return {}
	if not source is Dictionary:
		push_warning("theme.json grounding must be an object, ignoring it")
		return {}
	var result := {}
	for key: String in GROUNDING_LIMITS:
		result[key] = 0.0
		if not source.has(key):
			continue
		if number(source[key],0.0,GROUNDING_LIMITS[key]):
			result[key] = float(source[key])
		else:
			push_warning("theme.json grounding.%s must be from 0 to %s, turning it off"%[key,GROUNDING_LIMITS[key]])
	return result

# The scene detail setting matters only to themes with these optional blocks.
static func decor_available() -> bool:
	return config.get("grounding") is Dictionary or config.get("scenery") is Dictionary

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
	theme_error = "Unknown theme '%s', using %s" % [setting,default_id]
	push_warning(theme_error)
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

# Legacy short descriptions follow the original spell IDs, never the current
# caster's slots. Explicit descriptions from the same pack take precedence.
static func apply_short_spells(records: Dictionary, labels: Dictionary) -> void:
	var ids := B.spells.keys().slice(0,B.MASTER_SLOTS)
	for lang: String in labels:
		if labels[lang] is Array:
			for i: int in mini(ids.size(),labels[lang].size()):
				if labels[lang][i] is String:
					records[ids[i]].description[lang] = labels[lang][i]

static func records(table: String) -> Dictionary:
	var file := table+".json"
	var result: Dictionary = {}
	var roster: Array
	match table:
		"creatures": roster = B.creatures.values()
		"spells": roster = B.spells.values()
		"classes": roster = B.classes.values()
		"masters": roster = B.masters.values()
		_: return {}
	for row: Dictionary in roster:
		var record: Dictionary = row.duplicate(true) if table=="masters" else {"id":row.id}
		# Keep every rule ID addressable, including units outside the demo.
		for field: String in ["name","attack_name","skill_name","weapon","description"]:
			record[field] = {"zh":row.id,"en":row.id}
		result[row.id] = record
	for pack: String in ([fallback,id] if id!=fallback else [id]):
		if table=="spells":
			var labels: Variant = json_at(path(pack,"terms.json"))
			if labels is Dictionary and labels.get("short_spells") is Dictionary:
				apply_short_spells(result,labels.short_spells)
		var rows: Variant = json_at(path(pack,file))
		if rows is Array:
			apply_text(result,rows)
	fill_languages(result)
	return result

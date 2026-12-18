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
static var skirmish_ids: Array[String] = []
static var balance_error: String = load_rules()

static func load_rules() -> String:
	var value: Variant = B.integers(manifest.get("skirmish_adjustment",B.tuning.adjustment))
	if not value is int or B.adjustment(value)<0:
		return path(id,"pack.json")+" skirmish_adjustment must be an integer from 0 to 39"
	skirmish_adjustment = value
	var error := B.load_balance(path(id,"balance"))
	if not error.is_empty():
		return error
	var roster: Variant = manifest.get("skirmish_masters",B.masters.keys())
	var playable: Array[String] = []
	var seen := {}
	if roster is Array:
		for key: Variant in roster:
			if not key is String or not B.masters.has(key) or seen.has(key):
				return path(id,"pack.json")+" invalid or duplicate skirmish master "+str(key)
			seen[key] = true
			if B.masters[key].get("skirmish",true):
				playable.append(key)
	if playable.size()<2:
		return path(id,"pack.json")+" needs at least two playable skirmish masters"
	skirmish_ids = playable
	return ""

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
	terms.get_or_add("third_party",{"zh":"第三方","en":"Third party"})
	terms.get_or_add("tile_healing",{"zh":"+1 HP","en":"+1 HP"})
	terms.get_or_add("balance_mismatch",{"zh":"存檔的數值版本不同","en":"Different balance version"})
	terms.get_or_add("album",{"zh":"收藏冊","en":"Collection"})
	terms.get_or_add("decor",{"zh":"場景裝飾","en":"Scene detail"})
	terms.get_or_add("decor_levels",{"zh":["關閉","減量","完整"],"en":["Off","Reduced","Full"]})
	terms.get_or_add("scenery",{"zh":"場景","en":"Scenery"})
	terms.get_or_add("scenery_from_map",{"zh":"依地圖","en":"Map default"})
	terms.get_or_add("select_scenery",{"zh":"選擇戰場場景","en":"Choose the battlefield scenery"})
	terms.get_or_add("continue_story",{"zh":"繼續劇情","en":"Continue the story"})
	terms.get_or_add("easier_retry",{"zh":"降低難度再戰","en":"Retry, easier"})
	terms.get_or_add("objective_win",{"zh":"勝利","en":"Victory"})
	terms.get_or_add("objective_lose",{"zh":"敗北","en":"Defeat"})
	terms.get_or_add("objective_time",{"zh":"時間到 %s","en":"Time reaches %s"})
	terms.get_or_add("objective_reach",{"zh":"%s 抵達目標地點","en":"%s reaches the marked tiles"})
	terms.get_or_add("objective_dead",{"zh":"%s 陣亡","en":"%s falls"})
	terms.get_or_add("objective_sides",{"zh":["我方任一單位","敵方任一單位"],"en":["Any of our units","Any enemy unit"]})
	fill_languages(terms)
	if not balance_error.is_empty():
		push_error(balance_error)
	if config.get("piece_outline","side") not in ["ink","side"]:
		push_warning("Unknown piece_outline, using side")
		config.piece_outline = "side"
	# Older standalone packs have no separate UI accent.
	config.colors.get_or_add("accent",config.colors.frost)
	# Third parties default to yellow, apart from both side colors in every period.
	config.colors.get_or_add("third","F2C230")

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

# Optional per-terrain look, keyed by terrain ID such as terrain_crystal1:
# "surface" lifts the top by a small amount (drawing, standing and picking all
# use it), "material" names a material or shader in the pack for the top.
const SURFACE_LIMIT := 0.2
const MATERIAL_TYPES := ["tres","res","material","gdshader"]

static func tile_styles() -> Dictionary:
	var source: Variant = config.get("tile_styles",{})
	var result := {}
	if not source is Dictionary:
		push_warning("theme.json tile_styles must be an object, ignoring it")
		return result
	for key: Variant in source:
		var index := -1
		for i: int in B.terrain.size():
			if B.terrain[i].id==key:
				index = i
		var style: Variant = source[key]
		if index<0 or not style is Dictionary:
			push_warning("theme.json tile_styles.%s is not a terrain ID with an object, ignoring it"%str(key))
			continue
		var entry := {"surface":0.0,"material":""}
		if style.has("surface"):
			if number(style.surface,-SURFACE_LIMIT,SURFACE_LIMIT):
				entry.surface = float(style.surface)
			else:
				push_warning("theme.json tile_styles.%s.surface must be from -%s to %s, using 0"%[key,SURFACE_LIMIT,SURFACE_LIMIT])
		if style.has("material"):
			var file: Variant = style.material
			if file is String and file.get_extension() in MATERIAL_TYPES and exists(resolve(file)):
				entry.material = resolve(file)
			else:
				push_warning("theme.json tile_styles.%s.material must be a material or shader file in the pack, ignoring it"%key)
		result[index] = entry
	return result

static func tile_material(file: String) -> Material:
	if file.is_empty():
		return null
	var resource: Resource = load(file)
	if resource is Shader:
		var shaded := ShaderMaterial.new()
		shaded.shader = resource
		return shaded
	return resource as Material

# The figure that floats beside the hero in cutscenes. It keeps its own pixel
# size, and an optional offset [left, up] in world units from the hero's feet.
static func companion() -> Dictionary:
	var source: Variant = config.get("companion",{})
	if not source is Dictionary:
		push_warning("theme.json companion must be an object, ignoring it")
		source = {}
	var size := read_pixel_size(config.get("piece_pixel_size",0.044),0.044,"theme.json")
	var result := {"pixel_size":size}
	if source.has("pixel_size"):
		result.pixel_size = read_pixel_size(source.pixel_size,size,"theme.json companion")
	var offset: Variant = source.get("offset")
	if offset is Array and offset.size()==2 and number(offset[0],-4.0,4.0) and number(offset[1],-4.0,4.0):
		result.offset = Vector2(offset[0],offset[1])
	elif offset!=null:
		push_warning("theme.json companion.offset must be [left, up] from -4 to 4, ignoring it")
	result.presence = "float"
	var presence: Variant = source.get("presence","float")
	if presence in ["float","actor"]:
		result.presence = presence
	else:
		push_warning("theme.json companion.presence must be \"float\" or \"actor\", using float")
	return result

# With presence "actor" the advisor stands on the map in scenes like any other
# figure, using the motion sheet <advisor prefix without the _>_motion.png.
static func advisor_acts() -> bool:
	return companion().presence=="actor"

static func advisor_art() -> String:
	return str(config.get("advisor","")).trim_suffix("_")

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

# Optional scenery sets in theme.json:
# {"default": "harbor", "sets": {"harbor": {...}}}. Each set can hold terrain
# top variants, side and bank textures, a vista, night lights and props. A
# missing or broken part is dropped on its own, so the rest of the set still
# shows, and a missing picture falls back to the theme's terrain art.
const VARIANT_LIMIT := 16
const VISTA_LIMITS := {"parallax":[0.0,1.0,0.15],"distance":[20.0,200.0,70.0],"height":[2.0,100.0,24.0],"lift":[-20.0,20.0,0.0]}
const LIGHT_LIMIT := 32
const STAR_LIMIT := 400
const PROP_LIMITS := {"density":[0.0,1.0,0.25],"height":[0.1,4.0,0.8],"light_radius":[0.0,4.0,0.0],"light_energy":[0.0,4.0,1.0]}
const PROP_KINDS := 16
const PICTURE_TYPES := ["png","svg","webp","jpg","jpeg"]

static func scenery() -> Dictionary:
	return read_scenery(config.get("scenery"))

static func picture(file: Variant, source: String) -> String:
	if file is String and file.get_extension().to_lower() in PICTURE_TYPES:
		for pack: String in ([id,fallback] if id!=fallback else [fallback]):
			var found := path(pack,file)
			if not found.is_empty() and ResourceLoader.exists(found):
				return found
	push_warning("%s must be a picture in the pack, ignoring it"%source)
	return ""

static func terrain_index(key: Variant) -> int:
	for i: int in B.terrain.size():
		if B.terrain[i].id==key:
			return i
	return -1

static func color_value(value: Variant) -> Variant:
	if value is String and Color.html_is_valid(value):
		return Color.html(value)
	return null

static func read_scenery(source: Variant) -> Dictionary:
	var result := {"default":"","sets":{}}
	if source==null:
		return result
	if not source is Dictionary or not source.get("sets") is Dictionary:
		push_warning("theme.json scenery must be an object with sets, ignoring it")
		return result
	for name: Variant in source.sets:
		var entry: Variant = source.sets[name]
		if not name is String or name.is_empty() or not entry is Dictionary:
			push_warning("theme.json scenery.sets.%s must be an object, ignoring it"%str(name))
			continue
		result.sets[name] = read_scenery_set(entry,"theme.json scenery.sets."+name)
	var chosen: Variant = source.get("default","")
	if chosen is String and (chosen.is_empty() or result.sets.has(chosen)):
		result.default = chosen
	else:
		push_warning("theme.json scenery.default must name one of the sets, ignoring it")
	return result

static func read_scenery_set(entry: Dictionary, where: String) -> Dictionary:
	var result := {"name":{},"tops":{},"sides":{},"side":"","bank":"","vista":{},"lights":[],"stars":0,"night_light":[],"props":[]}
	if entry.get("name") is Dictionary:
		for lang: Variant in entry.name:
			if lang is String and entry.name[lang] is String:
				result.name[lang] = entry.name[lang]
	for key: String in ["side","bank"]:
		if entry.has(key):
			result[key] = picture(entry[key],"%s.%s"%[where,key])
	var terrain: Variant = entry.get("terrain",{})
	if not terrain is Dictionary:
		push_warning(where+".terrain must be an object, ignoring it")
		terrain = {}
	for key: Variant in terrain:
		var index := terrain_index(key)
		var look: Variant = terrain[key]
		if index<0 or not look is Dictionary:
			push_warning("%s.terrain.%s is not a terrain ID with an object, ignoring it"%[where,str(key)])
			continue
		var tops: Array[String] = []
		var listed: Variant = look.get("tops",[])
		if not listed is Array or listed.size()>VARIANT_LIMIT:
			push_warning("%s.terrain.%s.tops must list up to %d pictures, ignoring it"%[where,key,VARIANT_LIMIT])
			listed = []
		for file: Variant in listed:
			var found := picture(file,"%s.terrain.%s.tops"%[where,key])
			if not found.is_empty():
				tops.append(found)
		if not tops.is_empty():
			result.tops[index] = tops
		if look.has("side"):
			var side := picture(look.side,"%s.terrain.%s.side"%[where,key])
			if not side.is_empty():
				result.sides[index] = side
	if entry.has("vista"):
		result.vista = read_vista(entry.vista,where+".vista")
	var lights: Variant = entry.get("lights",[])
	if not lights is Array or lights.size()>LIGHT_LIMIT:
		push_warning("%s.lights must list up to %d lights, ignoring it"%[where,LIGHT_LIMIT])
		lights = []
	for light: Variant in lights:
		var at: Variant = light.get("at") if light is Dictionary else null
		var tint: Variant = color_value(light.get("color")) if light is Dictionary else null
		var radius: Variant = light.get("size",0.01) if light is Dictionary else null
		if at is Array and at.size()==2 and number(at[0],0.0,1.0) and number(at[1],0.0,1.0) and tint!=null and number(radius,0.001,0.2):
			result.lights.append({"at":Vector2(at[0],at[1]),"color":tint,"size":float(radius)})
		else:
			push_warning(where+".lights entries need at [0-1, 0-1], a colour and a size from 0.001 to 0.2, ignoring one")
	if entry.has("stars"):
		if entry.stars is int and entry.stars>=0 and entry.stars<=STAR_LIMIT:
			result.stars = entry.stars
		elif entry.stars is float and is_equal_approx(entry.stars,roundf(entry.stars)) and number(entry.stars,0,STAR_LIMIT):
			result.stars = int(entry.stars)
		else:
			push_warning("%s.stars must be a whole number from 0 to %d, ignoring it"%[where,STAR_LIMIT])
	if entry.has("night_light"):
		result.night_light = read_light_row(entry.night_light,where+".night_light")
	var props: Variant = entry.get("props",[])
	if not props is Array or props.size()>PROP_KINDS:
		push_warning("%s.props must list up to %d kinds, ignoring it"%[where,PROP_KINDS])
		props = []
	for prop: Variant in props:
		if not prop is Dictionary:
			push_warning(where+".props entries must be objects, ignoring one")
			continue
		var image := picture(prop.get("image"),where+".props.image")
		var cells: Array[int] = []
		var kinds: Variant = prop.get("terrain",[])
		for key: Variant in (kinds if kinds is Array else []):
			var index := terrain_index(key)
			if index>=0:
				cells.append(index)
		if image.is_empty() or cells.is_empty():
			push_warning(where+".props entries need an image and terrain IDs, ignoring one")
			continue
		var row := {"image":image,"terrain":cells,"lit":prop.get("lit",false)==true,"glow":Color(1.0,0.85,0.55)}
		for key: String in PROP_LIMITS:
			var limits: Array = PROP_LIMITS[key]
			row[key] = limits[2]
			if prop.has(key):
				if number(prop[key],limits[0],limits[1]):
					row[key] = float(prop[key])
				else:
					push_warning("%s.props.%s must be from %s to %s, using %s"%[where,key,limits[0],limits[1],limits[2]])
		var glow: Variant = color_value(prop.get("glow"))
		if glow!=null:
			row.glow = glow
		# #79: only the bright parts of this picture glow.
		row.glow_mask = picture(prop.glow_mask,where+".props.glow_mask") if prop.has("glow_mask") else ""
		result.props.append(row)
	return result

static func read_vista(source: Variant, where: String) -> Dictionary:
	if not source is Dictionary:
		push_warning(where+" must be an object, ignoring it")
		return {}
	var image := picture(source.get("image"),where+".image")
	if image.is_empty():
		return {}
	var result := {"image":image,"reverse":""}
	if source.has("reverse"):
		result.reverse = picture(source.reverse,where+".reverse")
	for key: String in VISTA_LIMITS:
		var limits: Array = VISTA_LIMITS[key]
		result[key] = limits[2]
		if source.has(key):
			if number(source[key],limits[0],limits[1]):
				result[key] = float(source[key])
			else:
				push_warning("%s.%s must be from %s to %s, using %s"%[where,key,limits[0],limits[1],limits[2]])
	return result

# Same layout as one row of theme.json lights: angle, light colour, energy,
# ambient colour and background colour.
static func read_light_row(row: Variant, where: String) -> Array:
	if row is Array and row.size()==5 and number(row[0],0.0,90.0) and number(row[2],0.0,8.0):
		var colours := [row[1],row[3],row[4]]
		if colours.all(func(value: Variant) -> bool: return color_value(value)!=null):
			return row.duplicate()
	push_warning(where+" must match a row of lights: [angle, colour, energy, ambient, background], ignoring it")
	return []

# Level first, then the map, then the theme's default. A name that is not a
# set falls through to the next. An empty result keeps the current picture.
static func choose_scenery(sets: Dictionary, choices: Array) -> String:
	for choice: Variant in choices:
		if choice is String and sets.sets.has(choice):
			return choice
	return sets.default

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

# Exported builds turn text resources into binary ones and leave a .remap
# stub at the old path, so only the resource loader still finds them (#66).
static func exists(file: String) -> bool:
	return not file.is_empty() and (FileAccess.file_exists(file) or ResourceLoader.exists(file))

static func resolve(file: String) -> String:
	var active := path(id,file)
	return active if exists(active) else path(fallback,file)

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
const DISPLAY_FIELDS := ["name","description","summary","weapon","oath_line","attack_name","skill_name","faction","arc","personality"]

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
	if table=="spells":
		# Lists show the short summary, tooltips the full description.
		for record: Dictionary in result.values():
			var summary: Dictionary = record.get("summary",{})
			for lang: String in record.description:
				summary.get_or_add(lang,record.description[lang])
			record.summary = summary
	fill_languages(result)
	return result

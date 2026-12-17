extends ColorRect

# Weather drawn over the field (#71): visual only, never part of the rules.
# A map's "weather" sets it for the battle and its cutscenes, and the cutscene
# command "weather" changes it mid-scene. Hidden while there is none.
const Pack = preload("res://game/theme_pack.gd")
const KINDS: Array[String] = ["none","rain","snow","fog"]
const LAYERS: Array[String] = ["rain","snow","fog"]

var values := {"rain":0.0,"snow":0.0,"fog":0.0}
# Reduced motion holds the drops and flakes still.
var still := false
var clock := 0.0

func _init() -> void:
	color = Color.WHITE
	mouse_filter = MOUSE_FILTER_IGNORE
	show_behind_parent = true
	visible = false
	var shaded := ShaderMaterial.new()
	shaded.shader = preload("weather.gdshader")
	material = shaded
	var custom := pictures()
	for layer: String in custom:
		shaded.set_shader_parameter(layer+"_picture",custom[layer])
		shaded.set_shader_parameter(layer+"_custom",true)

# A map or script value: unknown values warn once and show no weather.
static func kind_of(value: Variant, source: String) -> String:
	if value==null or value is String and value.is_empty():
		return "none"
	if value is String and value in KINDS:
		return value
	push_warning("%s weather must be none, rain, snow or fog, using none" % source)
	return "none"

# Optional theme pictures: theme.json "weather": {"rain": "art/weather/rain.png"}.
# Each tiles over the screen and scrolls in place of the drawn layer.
static func pictures() -> Dictionary:
	var source: Variant = Pack.config.get("weather",{})
	var result := {}
	if not source is Dictionary:
		push_warning("theme.json weather must be an object, ignoring it")
		return result
	for key: Variant in source:
		var file: Variant = source[key]
		var path := Pack.resolve(file) if file is String else ""
		var picture: Texture2D = load(path) as Texture2D if key in LAYERS and Pack.exists(path) else null
		if picture:
			result[key] = picture
		else:
			push_warning("theme.json weather.%s must be rain, snow or fog with a picture in the pack, ignoring it" % str(key))
	return result

static func goal(kind: String, strength: float = 1.0) -> Dictionary:
	var result := {}
	for layer: String in LAYERS:
		result[layer] = strength if layer==kind else 0.0
	return result

func apply(next: Dictionary) -> void:
	for layer: String in LAYERS:
		values[layer] = float(next.get(layer,0.0))
		material.set_shader_parameter(layer,values[layer])
	visible = values.values().any(func(v: float) -> bool: return v>0.0)

func show_kind(kind: String) -> void:
	apply(goal(kind))

func _process(delta: float) -> void:
	if not visible:
		return
	if not still:
		clock += delta
	material.set_shader_parameter("clock",clock)
	material.set_shader_parameter("pixels",size)

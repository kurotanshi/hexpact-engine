extends RefCounted

const Pack = preload("../theme_pack.gd")
static var config: Dictionary = Pack.config
static var terms: Dictionary = Pack.terms
static var margins: Dictionary = frame_margins()
static var textures: Dictionary = {}
static var fonts: Dictionary = {}
static var colors: Dictionary = {}
const ELEMENTS := ["neutral","earth","water","fire","sky"]
const MOVES := ["walk1","walk2","swim1","swim2","fly"]
const STATUS := {0:"",1:"alloy",2:"stone",4:"frost"}

const ARC_HEIGHTS := [16,24,30]

static func trajectory(e: Dictionary,lang: String) -> String:
	if e.mode==0 and e.range!=1:
		return terms.reach[lang]%e.range
	var label: String = terms.range[lang][e.mode]
	if e.mode==1:
		label = label%terms.arc[lang][ARC_HEIGHTS.find(e.arc)]
	if e.mode in [1,2,3]:
		return terms.range_distance[lang]%[label,e.range]
	return label

static func c(key: String) -> Color:
	if not colors.has(key):
		colors[key] = Color(config.colors[key])
	return colors[key]

# Optional per-team colors for third parties (side 2 and later), from map third_parties.
static var party_colors: Array[Color] = []

static func use_parties(parties: Array) -> void:
	party_colors.clear()
	for party: Variant in parties:
		var custom: Variant = party.get("color","") if party is Dictionary else ""
		party_colors.append(Color.from_string(custom if custom is String else "",c("third")))

# Text color key for a side.
static func side_key(i: int) -> String:
	return "third" if i>=2 else ("a" if i==0 else "b")

static func side(i: int, bright: bool = true) -> Color:
	if i>=2:
		var color: Color = party_colors[i-2] if i-2<party_colors.size() else c("third")
		return color if bright else color.darkened(0.35)
	return c((["a","b","neutral"] if bright else ["blue","red"])[i])

static func frame_margins() -> Dictionary:
	var data: Variant = Pack.json_at(Pack.asset("ui","nine_slice.json"))
	return data if data is Dictionary else {}

# Seven rows of pixels per badge: crown, mountain, drop, flame, wing and question mark.
const GLYPHS := [
	[0,8,73,107,127,62,0],
	[0,8,28,54,99,127,0],
	[8,8,28,62,46,62,28],
	[4,12,29,63,119,119,54],
	[0,127,63,6,30,12,8],
	[28,34,2,12,8,0,8],
]

static func token(element: int) -> Texture2D:
	var key := "token/"+str(element)
	if not textures.has(key):
		var img := Image.create_empty(36,40,false,Image.FORMAT_RGBA8)
		var tint := c(ELEMENTS[element] if element>=0 else "muted")
		for y: int in 40:
			var inset := maxi(0,absi(2*y-39)-19)*17/20
			img.fill_rect(Rect2i(inset,y,36-2*inset,1),c("ink"))
			if y>=3 and y<37:
				img.fill_rect(Rect2i(inset+3,y,30-2*inset,1),tint.darkened(0.25))
		var glyph: Array = GLYPHS[element] # -1 selects the question mark.
		for y: int in 7:
			for x: int in 7:
				if glyph[y] & (64>>x):
					img.fill_rect(Rect2i(8+3*x,10+3*y,3,3),c("paper"))
		textures[key] = ImageTexture.create_from_image(img)
	return textures[key]

static func blank_portrait(square: bool) -> Texture2D:
	var key := "blank/"+str(square)
	if not textures.has(key):
		var img := Image.create_empty(80,80 if square else 100,false,Image.FORMAT_RGBA8)
		img.fill(c("bronze"))
		img.fill_rect(Rect2i(Vector2i.ZERO,img.get_size()).grow(-2),c("recess"))
		textures[key] = ImageTexture.create_from_image(img)
	return textures[key]

static func art(id: String, group: String = "ui") -> Texture2D:
	var key := group+"/"+id
	if not textures.has(key):
		var file := Pack.asset(group,id)
		textures[key] = load(file) if not file.is_empty() else null
		if not textures[key]:
			if group in ["portraits","avatars"] or (group=="ui" and id.begins_with(config.advisor)):
				textures[key] = blank_portrait(group!="portraits")
			elif group=="sprites" and id.begins_with(config.advisor):
				textures[key] = token(0)
			elif group=="ui" and id.begins_with("glyph_"):
				textures[key] = token(-1)
	return textures[key]

static func icon(id: String) -> Texture2D:
	var tex := art("icon_"+id)
	if not tex and config.aliases.has(id):
		tex = art("icon_"+config.aliases[id])
	return tex if tex else token(ELEMENTS.find(id))

static func fallback_font() -> Font:
	var path := Pack.asset("font")
	return null if path.is_empty() else load(path)

static func font(role: String) -> Font:
	if not fonts.has(role):
		var fallback := fallback_font()
		if fallback and config.fonts[role].is_empty():
			fonts[role] = fallback
			return fallback
		var f := SystemFont.new()
		f.font_names = PackedStringArray(config.fonts[role])
		f.font_weight = 600 if role == "display" else 500
		if fallback:
			f.fallbacks = [fallback]
		fonts[role] = f
	return fonts[role]

static func box(kind: String, edge: String = "brass") -> StyleBox:
	var key := "frame_"+kind
	var tex := art(key)
	if tex and margins.has(key):
		var frame := StyleBoxTexture.new()
		frame.texture = tex
		for i: int in 4:
			frame.set_texture_margin(i,margins[key][["left","top","right","bottom"][i]])
		return frame
	var style := StyleBoxFlat.new()
	style.bg_color = c("accent" if kind=="button_primary" else kind)
	style.border_color = c(edge)
	style.set_border_width_all(1)
	style.set_corner_radius_all(5 if kind=="drawer" else 4)
	style.corner_detail = 1
	return style

static func hero_id(gender: String, job: String) -> String:
	return config.get("hero_art",{}).get(gender,"hero_%s_%s" % [gender,job])

static func show_problem(parent: Control, problem: String) -> void:
	push_error(problem)
	var label := Label.new()
	label.text = problem
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

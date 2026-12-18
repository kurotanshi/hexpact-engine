extends RefCounted

const Pack = preload("../theme_pack.gd")
static var config: Dictionary = Pack.config
static var terms: Dictionary = Pack.terms
static var margins: Dictionary = frame_margins()
static var textures: Dictionary = {}
# Keys in textures that hold a stand-in, not a picture of the theme.
static var stand_ins: Dictionary = {}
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
	# "party_<i>": the map color of third-party team i, set per battle.
	if key.begins_with("party_"):
		var index := key.trim_prefix("party_").to_int()
		return party_colors[index] if index<party_colors.size() else c("third")
	if not colors.has(key):
		colors[key] = Color(config.colors[key])
	return colors[key]

# Optional per-team colors for third parties (side 2 and later), from map third_parties.
static var party_colors: Array[Color] = []
# The master side whose color a third party wears ("color": "side"), or -1.
static var party_sides: Array[int] = []
# Teams with their own map color, whose text takes that color too.
static var party_custom: Array[bool] = []

static func use_parties(parties: Array) -> void:
	party_colors.clear()
	party_sides.clear()
	party_custom.clear()
	for party: Variant in parties:
		var custom: Variant = party.get("color","") if party is Dictionary else ""
		var allied: Variant = party.get("allied_with") if party is Dictionary else null
		party_sides.append(allied if custom=="side" and allied is int and allied in [0,1] else -1)
		party_colors.append(Color.from_string(custom if custom is String else "",c("third")))
		party_custom.append(party_colors.back()!=c("third"))

# The side whose colors a side shows: a master side, or the third party itself.
static func shown_side(i: int) -> int:
	return party_sides[i-2] if i>=2 and i-2<party_sides.size() and party_sides[i-2]>=0 else i

# Text color key for a side.
static func side_key(i: int) -> String:
	i = shown_side(i)
	if i>=2:
		return "party_%d"%(i-2) if i-2<party_custom.size() and party_custom[i-2] else "third"
	return "a" if i==0 else "b"

static func side(i: int, bright: bool = true) -> Color:
	i = shown_side(i)
	if i>=2:
		var color: Color = party_colors[i-2] if i-2<party_colors.size() else c("third")
		return color if bright else color.darkened(0.35)
	return c((["a","b","neutral"] if bright else ["blue","red"])[i])

# Optional trim on panels and drawers from theme.json "ornaments". Pictures
# are UI art names, like the frames. Empty keeps the original look.
const CORNERS := ["top_left","top_right","bottom_left","bottom_right"]
const KINDS := ["panel","drawer"]
static var ornaments: Dictionary = read_ornaments(config.get("ornaments"))

static func read_ornaments(source: Variant) -> Dictionary:
	var result := {}
	if source==null:
		return result
	if not source is Dictionary:
		push_warning("theme.json ornaments must be an object, ignoring it")
		return result
	var corners: Variant = source.get("corners",{})
	if not corners is Dictionary:
		push_warning("theme.json ornaments.corners must be an object, ignoring it")
		corners = {}
	for key: Variant in corners:
		var entry: Variant = corners[key]
		if entry is String:
			entry = {"image":entry}
		var tex: Texture2D = art(entry.get("image","")) if key in CORNERS and entry is Dictionary and entry.get("image") is String else null
		var size: Variant = entry.get("scale",1.0) if entry is Dictionary else null
		if not tex or not Pack.number(size,0.1,4.0):
			push_warning("theme.json ornaments.corners.%s needs a UI picture and a scale from 0.1 to 4, ignoring it"%str(key))
			continue
		result.get_or_add("corners",{})[key] = {"texture":tex,"scale":float(size)}
	var inset: Variant = source.get("inset")
	if inset is String:
		inset = {"image":inset}
	if inset!=null:
		var tex: Texture2D = art(inset.get("image","")) if inset is Dictionary and inset.get("image") is String else null
		var distance: Variant = inset.get("distance",4) if inset is Dictionary else null
		if tex and margins.get(inset.image) is Dictionary and Pack.number(distance,0,64):
			var box := StyleBoxTexture.new()
			box.texture = tex
			box.draw_center = false
			for i: int in 4:
				box.set_texture_margin(i,margins[inset.image].get(["left","top","right","bottom"][i],0))
			result.inset = {"box":box,"distance":float(distance)}
		else:
			push_warning("theme.json ornaments.inset needs a UI picture with margins in nine_slice.json and a distance from 0 to 64, ignoring it")
	for key: String in ["texture","divider"]:
		if source.has(key):
			var tex: Texture2D = art(source[key]) if source[key] is String else null
			if tex:
				result[key] = tex
			else:
				push_warning("theme.json ornaments.%s must name a UI picture, ignoring it"%key)
	return result

# Optional gauge pictures from theme.json "gauges". A missing block, entry or
# picture keeps that part of the gauge a plain rectangle.
const GAUGES := ["hp","hp_timeline","mp","income","upkeep"]
const GAUGE_HEIGHTS := {"hp":8.0,"hp_timeline":3.0,"mp":10.0,"income":6.0,"upkeep":6.0}
const GAUGE_HEIGHT_LIMIT := 16
const GAUGE_GAP_LIMIT := 8
static var gauges: Dictionary = read_gauges(config.get("gauges"))

static func read_gauges(source: Variant) -> Dictionary:
	var result := {}
	if source==null:
		return result
	if not source is Dictionary:
		push_warning("theme.json gauges must be an object, ignoring it")
		return result
	for kind: Variant in source:
		var entry: Variant = source[kind]
		if not kind in GAUGES or not entry is Dictionary:
			push_warning("theme.json gauges.%s must be one of %s with an object, ignoring it"%[str(kind),", ".join(GAUGES)])
			continue
		var look := {"tint":false,"segments":false,"crop":false,"inset":true}
		for key: String in ["tint","segments","crop","inset"]:
			if entry.has(key):
				if entry[key] is bool:
					look[key] = entry[key]
				else:
					push_warning("theme.json gauges.%s.%s must be true or false, using %s"%[kind,key,look[key]])
		for key: String in ["fill","empty","tick","frame"]:
			if not entry.has(key):
				continue
			var tex: Texture2D = art(entry[key]) if entry[key] is String else null
			if tex:
				look[key] = tex
			else:
				push_warning("theme.json gauges.%s.%s must name a UI picture, drawing a plain bar"%[kind,key])
		if look.has("frame"):
			# Without margins, the frame picture's own row in nine_slice.json.
			var known: Variant = margins.get(entry.frame)
			if not known is Dictionary:
				known = {}
			var sides: Variant = entry.get("margins",[known.get("left",0),known.get("top",0),known.get("right",0),known.get("bottom",0)])
			if not (sides is Array and sides.size()==4 and sides.all(func(n: Variant) -> bool: return Pack.number(n,0,256))):
				push_warning("theme.json gauges.%s.margins must be [left, top, right, bottom] from 0 to 256, using 0"%kind)
				sides = [0,0,0,0]
			var box := StyleBoxTexture.new()
			box.texture = look.frame
			box.draw_center = false
			for i: int in 4:
				box.set_texture_margin(i,sides[i])
			look.frame = box
		if entry.has("gap"):
			if Pack.number(entry.gap,0,GAUGE_GAP_LIMIT):
				look.gap = float(entry.gap)
			else:
				push_warning("theme.json gauges.%s.gap must be from 0 to %d, using the default"%[kind,GAUGE_GAP_LIMIT])
		if entry.has("height"):
			if Pack.number(entry.height,1,GAUGE_HEIGHT_LIMIT):
				look.height = float(entry.height)
			else:
				push_warning("theme.json gauges.%s.height must be from 1 to %d, using the default"%[kind,GAUGE_HEIGHT_LIMIT])
		result[kind] = look
	return result

# Height of a gauge: the theme's height, or the bar's own height today.
static func gauge_height(kind: String) -> float:
	return gauge(kind).get("height",GAUGE_HEIGHTS[kind])

# The look of one gauge. The timeline sliver uses the HP pictures unless it has its own.
static func gauge(kind: String) -> Dictionary:
	if kind=="hp_timeline" and not gauges.has(kind) and gauges.has("hp"):
		# The sliver keeps its own height and spacing: the card's would not fit it.
		var look: Dictionary = gauges.hp.duplicate()
		look.erase("height")
		look.erase("gap")
		return look
	return gauges.get(kind,{})

# Theme option "hud": {"meter_padding": 2} adds room under the status
# panel's last gauge row, inside the panel's growth limit.
const METER_PADDING_LIMIT := 8
static var meter_padding: float = read_meter_padding(config.get("hud"))

static func read_meter_padding(source: Variant) -> float:
	var value: Variant = source.get("meter_padding",0) if source is Dictionary else 0
	if Pack.number(value,0,METER_PADDING_LIMIT):
		return float(value)
	push_warning("theme.json hud.meter_padding must be from 0 to %d, using 0"%METER_PADDING_LIMIT)
	return 0.0

# Optional theme.json "menu": background pictures for the menu pages, the ring
# pattern, a dim layer, a title picture and the title page illustration.
# Without the block every menu page draws exactly as before.
const MENU_PAGES := ["title","new","stages","defeat","dialogue","album","log","settings","save","continue","pause"]
static var menu: Dictionary = read_menu(config.get("menu"))
static var warned_pictures: Dictionary = {}

static func read_menu(source: Variant) -> Dictionary:
	var result := {"backgrounds":{},"dim":0.0,"subtitle":true}
	if source==null:
		return result
	if not source is Dictionary:
		push_warning("theme.json menu must be an object, ignoring it")
		return result
	if source.has("background"):
		var tex := menu_picture(source.background,"background")
		if tex:
			result.background = tex
	var pages: Variant = source.get("backgrounds",{})
	if not pages is Dictionary:
		push_warning("theme.json menu.backgrounds must be an object, ignoring it")
		pages = {}
	for page: Variant in pages:
		if not page in MENU_PAGES:
			push_warning("theme.json menu.backgrounds.%s must be one of %s, ignoring it"%[str(page),", ".join(MENU_PAGES)])
			continue
		var tex := menu_picture(pages[page],"backgrounds."+page)
		if tex:
			result.backgrounds[page] = tex
	for key: String in ["rings","title_subtitle"]:
		if source.has(key):
			if source[key] is bool:
				result["rings" if key=="rings" else "subtitle"] = source[key]
			else:
				push_warning("theme.json menu.%s must be true or false, ignoring it"%key)
	if source.has("dim"):
		if Pack.number(source.dim,0,1):
			result.dim = float(source.dim)
		else:
			push_warning("theme.json menu.dim must be from 0 to 1, using 0")
	if source.has("title_logo"):
		var tex := menu_picture(source.title_logo,"title_logo")
		if tex:
			result.title_logo = tex
	if source.has("title_art"):
		if source.title_art is bool and not source.title_art:
			result.title_art = false
		else:
			var tex := menu_picture(source.title_art,"title_art")
			if tex:
				result.title_art = tex
	return result

static func menu_picture(value: Variant, key: String) -> Texture2D:
	var tex: Texture2D = art(value) if value is String and not value.is_empty() else null
	if not tex:
		push_warning("theme.json menu.%s must name a UI picture, drawing the default"%key)
	return tex

# A campaign stage may name its own dialogue background. A missing picture
# warns once and the theme's menu background is used.
static func stage_picture(value: Variant) -> Texture2D:
	if not value is String or value.is_empty():
		return null
	var tex := art(value)
	if not tex and not warned_pictures.has(value):
		warned_pictures[value] = true
		push_warning("campaign.json dialogue_background %s is not a UI picture, using the menu background"%value)
	return tex

# The picture behind a menu page: the stage's own dialogue picture, the
# page's entry in menu.backgrounds, then menu.background. The log opens from
# the dialogue page, so it keeps the stage's picture instead of jumping.
static func menu_background(page: String, stage_picture_name: Variant = null) -> Texture2D:
	if page in ["dialogue","log"]:
		var tex := stage_picture(stage_picture_name)
		if tex:
			return tex
	return menu.backgrounds.get(page,menu.get("background"))

# The rings are optional decoration. They stay on without a picture and turn
# off behind one, unless the theme sets menu.rings.
static func menu_rings(pictured: bool) -> bool:
	return menu.get("rings",not pictured)

# The title page's large element pictures fall back to the HUD icons.
static func title_icon(id: String) -> Texture2D:
	var tex := art("title_"+id)
	return tex if tex else icon(id)

# Theme option "hud": {"side_numbers": false} hides the P1/P2 prefix.
static var side_numbers: bool = read_side_numbers(config.get("hud"))

static func read_side_numbers(source: Variant) -> bool:
	var value: Variant = true if source==null else (source.get("side_numbers",true) if source is Dictionary else null)
	if not value is bool:
		push_warning("theme.json hud must be an object and hud.side_numbers true or false, showing side numbers")
		value = true
	for lang: String in numbered_wins(value):
		push_warning("terms.json wins.%s shows the winner's number while side numbers are hidden; use %%s for the name"%lang)
	return value

# Theme option "hud": {"marks_on_top": true} draws tile marks over the figures,
# as before #93. By default figures stand in front of the marks.
static var marks_on_top: bool = read_marks_on_top(config.get("hud"))

static func read_marks_on_top(source: Variant) -> bool:
	var value: Variant = false if source==null else (source.get("marks_on_top",false) if source is Dictionary else null)
	if not value is bool:
		push_warning("theme.json hud must be an object and hud.marks_on_top true or false, drawing marks under figures")
		return false
	return value

# Languages whose end banner would still show "P1": side numbers hidden (by the
# hud option or an empty player_number) but wins takes %d and no %s.
static func numbered_wins(shown: bool) -> PackedStringArray:
	var found := PackedStringArray()
	var wins: Variant = terms.get("wins")
	var numbers: Variant = terms.get("player_number")
	if not wins is Dictionary:
		return found
	for lang: Variant in wins:
		var line := str(wins[lang])
		var number := str(numbers.get(lang,"%d")) if numbers is Dictionary else "%d"
		if (not shown or number.is_empty()) and line.contains("%d") and not line.contains("%s"):
			found.append(str(lang))
	return found

# Where trim may sit on a panel: the frame's border band, at least 8 pixels.
static func trim_margins(kind: String) -> Vector4:
	var key := "frame_"+kind
	if art(key) and margins.has(key):
		var m: Dictionary = margins[key]
		return Vector4(maxf(m.get("left",8),8),maxf(m.get("top",8),8),maxf(m.get("right",8),8),maxf(m.get("bottom",8),8))
	return Vector4.ONE*8

# Corner rectangles, each scaled on its own and kept inside the border band
# and a third of the panel, so it never reaches the text area.
static func corner_rects(rect: Rect2, kind: String) -> Dictionary:
	var result := {}
	var band := trim_margins(kind)
	var cap := minf(rect.size.x,rect.size.y)/3.0
	for key: String in ornaments.get("corners",{}):
		var entry: Dictionary = ornaments.corners[key]
		var size: Vector2 = entry.texture.get_size()*entry.scale
		var room := Vector2(band.x if key.ends_with("left") else band.z,band.y if key.begins_with("top") else band.w)
		var fit := minf(1.0,minf(minf(room.x,cap)/maxf(size.x,1),minf(room.y,cap)/maxf(size.y,1)))
		size *= fit
		var at := Vector2(rect.position.x if key.ends_with("left") else rect.end.x-size.x,
			rect.position.y if key.begins_with("top") else rect.end.y-size.y)
		result[key] = Rect2(at,size)
	return result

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
			if textures[key]:
				stand_ins[key] = true
	return textures[key]

# The theme's own picture, or null: never the stand-in art() draws for a
# missing guide sprite, portrait or glyph (#82).
static func own_art(id: String, group: String = "ui") -> Texture2D:
	var key := group+"/"+id
	if textures.has(key):
		return null if stand_ins.has(key) else textures[key]
	if Pack.asset(group,id).is_empty():
		return null
	return art(id,group)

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

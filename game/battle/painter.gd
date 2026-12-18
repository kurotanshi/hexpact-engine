extends Control

const Story = preload("../campaign.gd")
const BOX := 188.0
const STAT_KEYS := ["attack","defense","magic","resistance","speed","move"]
const Style = preload("skin.gd")
signal sound(id: String)
var hovered_button: Rect2

func hover_sound(item: Dictionary) -> void:
	var area: Rect2 = item.rect if item.get("callback",Callable()).is_valid() else Rect2()
	if area!=hovered_button and area.has_area():
		sound.emit("ui_hover")
	hovered_button = area

func activate(item: Dictionary) -> void:
	var callback: Callable = item.get("callback",Callable())
	if callback.is_valid():
		if callback.get_method()!=&"advance":
			sound.emit(item.get("cue","ui_click"))
		callback.call()
	elif item.has("cue") or item.get("tag") in ["spell","summon"]:
		sound.emit("ui_error")

var offset: Vector2
var cursor: Vector2
var zones: Array[Dictionary] = []
var boxes: Dictionary = {}
var help: String
var instant: bool
var elapsed: float
var hot: Rect2
var hot_since: float
var pressed: Rect2
var alpha := 1.0
var interactive := true
var minimum_text_size := 11
var primary_style := "button_primary"

func faded(color: Color) -> Color:
	return Color(color,color.a*alpha)

func c(key: String) -> Color:
	return Style.c(key)

func _has_point(point: Vector2) -> bool:
	for zone: Dictionary in zones:
		if zone.rect.has_point(point):
			return true
	return false

func hit(point: Vector2) -> Dictionary:
	for i: int in range(zones.size()-1,-1,-1):
		if zones[i].rect.has_point(point):
			return zones[i]
	return {}

func _get_tooltip(at_position: Vector2) -> String:
	var item := hit(at_position)
	var hint: String = item.get("hint","")
	var shortcut: String = item.get("shortcut","")
	return hint if shortcut.is_empty() else hint+"\n[ "+shortcut+" ]"

func zone(r: Rect2, callback: Callable = Callable(), hint: String = "", tag: String = "", value: Variant = null, shortcut: String = "") -> void:
	if not interactive:
		return
	r.position += offset
	zones.append({"rect":r,"callback":callback,"tag":tag,"value":value,"hint":hint,"shortcut":shortcut})
	if r.has_point(cursor) and hint!="":
		help = hint

func plate(rect: Rect2, kind: String = "panel", edge: String = "brass") -> void:
	var key := kind+edge
	if not boxes.has(key):
		boxes[key] = Style.box(kind,edge)
	var box: StyleBox = boxes[key]
	rect.position += offset
	if alpha<1.0:
		box = box.duplicate()
		if box is StyleBoxTexture:
			box.modulate_color = faded(box.modulate_color)
		else:
			box.bg_color = faded(box.bg_color)
			box.border_color = faded(box.border_color)
	var ratio := 1.0
	if box is StyleBoxTexture:
		ratio = minf(0.5,rect.size.y/(box.get_minimum_size().y+2))
	if ratio<1:
		draw_set_transform(rect.position,0,Vector2.ONE*ratio)
		draw_style_box(box,Rect2(Vector2.ZERO,rect.size/ratio))
		draw_set_transform(Vector2.ZERO)
	else:
		draw_style_box(box,rect)
		if kind in Style.KINDS and alpha>=0.5:
			trim(rect,kind)

# The default hairlines and studs, or the theme's ornaments. Drawn right
# after the panel, so every label and button drawn later sits on top.
func trim(rect: Rect2, kind: String) -> void:
	var look := Style.ornaments
	if look.has("texture"):
		var band := Style.trim_margins(kind)
		var inner := rect.grow_individual(-band.x,-band.y,-band.z,-band.w)
		for strip: Rect2 in [Rect2(rect.position,Vector2(rect.size.x,band.y)),Rect2(rect.position.x,inner.end.y,rect.size.x,band.w),
				Rect2(rect.position.x,inner.position.y,band.x,inner.size.y),Rect2(inner.end.x,inner.position.y,band.z,inner.size.y)]:
			if strip.has_area():
				draw_texture_rect(look.texture,strip,true,faded(Color.WHITE))
	var r := rect.grow(-3)
	if look.has("inset"):
		var inset: Rect2 = rect.grow(-look.inset.distance)
		if inset.has_area():
			draw_style_box(look.inset.box,inset)
	else:
		draw_line(r.position+Vector2(6,0),r.end-Vector2(6,r.size.y),c("inner"))
		draw_line(r.position+Vector2(6,r.size.y),r.end-Vector2(6,0),c("bronze"))
	if look.has("corners"):
		var spots := Style.corner_rects(rect,kind)
		for key: String in spots:
			draw_texture_rect(look.corners[key].texture,spots[key],false,faded(Color.WHITE))
	else:
		for x: float in [r.position.x+1,r.end.x-1]:
			for y: float in [r.position.y+1,r.end.y-1]:
				draw_circle(Vector2(x,y),1.45,c("brass"),true,-1,true)

# A 1-pixel rule inside a panel, or the theme's divider picture over a strip
# of its panel texture. It keeps to the rule's own row or column.
func divider(x: float, y: float, length: float, vertical: bool = false) -> void:
	var look := Style.ornaments
	if not look.has("divider"):
		if vertical:
			rect(x,y,1,length,c("bronze"))
		else:
			rect(x,y,length,1,c("bronze"))
		return
	var tex: Texture2D = look.divider
	var thickness := clampf(tex.get_height(),1.0,8.0)
	# A vertical rule is the same picture turned a quarter.
	draw_set_transform(offset+(Vector2(x+0.5,y) if vertical else Vector2(x,y+0.5)),PI/2 if vertical else 0.0)
	var strip := Rect2(0,-thickness*0.5,length,thickness)
	if look.has("texture"):
		draw_texture_rect(look.texture,strip,true,faded(Color.WHITE))
	draw_texture_rect(tex,strip,false,faded(Color.WHITE))
	draw_set_transform(Vector2.ZERO)

func panel(x: float, y: float, width: float, height: float, kind: String = "panel") -> void:
	offset = Vector2(x,y)
	var r := Rect2(0,0,width,height)
	plate(r,kind)
	zone(r)

func rect(x: float, y: float, w: float, h: float, color: Color) -> void:
	draw_rect(Rect2(offset+Vector2(x,y),Vector2(w,h)),faded(color))

# One stretch of a gauge, from and to as parts of its width: the theme's
# picture, multiplied by tint when the gauge asks for it, or a plain
# rectangle in plain. force tints even an untinted picture, for previews.
func gauge_part(look: Dictionary, key: String, area: Rect2, from: float, to: float, tint: Color, plain: Color, force: bool = false) -> void:
	from = clampf(from,0,1)
	to = clampf(to,0,1)
	if to<=from:
		return
	var part := Rect2(area.position.x+area.size.x*from,area.position.y,area.size.x*(to-from),area.size.y)
	var tex: Texture2D = look.get(key)
	if not tex:
		rect(part.position.x,part.position.y,part.size.x,part.size.y,plain)
		return
	var color := faded(tint if look.tint or force else Color(Color.WHITE,tint.a))
	part.position += offset
	if look.crop:
		var dim := tex.get_size()
		draw_texture_rect_region(tex,part,Rect2(dim.x*from,0,dim.x*(to-from),dim.y),color)
	else:
		draw_texture_rect(tex,part,false,color)

# How far a frame shrinks to fit a gauge thinner than its margins.
func frame_ratio(box: StyleBoxTexture, area: Rect2) -> float:
	var need := box.get_minimum_size()
	return minf(1,minf(area.size.x/maxf(need.x,1),area.size.y/maxf(need.y,1)))

# Where fill and empty go: the whole gauge, or inside the frame's margins
# when the gauge asks for inset.
func gauge_inner(look: Dictionary, area: Rect2) -> Rect2:
	var box: StyleBoxTexture = look.get("frame")
	if not box or not look.get("inset",false):
		return area
	var ratio := frame_ratio(box,area)
	var inner := area.grow_individual(-box.texture_margin_left*ratio,-box.texture_margin_top*ratio,-box.texture_margin_right*ratio,-box.texture_margin_bottom*ratio)
	return inner if inner.has_area() else area

# The gauge's nine-slice frame over area, shrunk to fit a thin gauge.
func gauge_frame(look: Dictionary, area: Rect2) -> void:
	var box: StyleBoxTexture = look.get("frame")
	if not box:
		return
	if alpha<1.0:
		box = box.duplicate()
		box.modulate_color = faded(box.modulate_color)
	area.position += offset
	var ratio := frame_ratio(box,area)
	if ratio<1:
		draw_set_transform(area.position,0,Vector2.ONE*ratio)
		draw_style_box(box,Rect2(Vector2.ZERO,area.size/ratio))
		draw_set_transform(Vector2.ZERO)
	else:
		draw_style_box(box,area)

# A 10-MP mark across the gauges: the theme's tick picture centred on x,
# or a thin brass line.
func gauge_mark(look: Dictionary, x: float, y: float, height: float) -> void:
	var tick: Texture2D = look.get("tick")
	if not tick:
		rect(x,y,1,height,Color(c("brass"),0.55))
		return
	var width := maxf(1,tick.get_width()*height/maxf(tick.get_height(),1))
	draw_texture_rect(tick,Rect2(offset+Vector2(x-width/2,y),Vector2(width,height)),false,faded(Color.WHITE))

func txt(value: String, x: float, y: float, width: float, px: int = 13, color: String = "paper", center: bool = false, role: String = "body") -> void:
	var font := Style.font(role)
	px = maxi(px,minimum_text_size)
	while px>minimum_text_size and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
		px -= 1
	if width<=0:
		return
	if font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
		var line := TextLine.new()
		line.width = width
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_string(value,font,px)
		line.draw(get_canvas_item(),(offset+Vector2(x,y-line.get_size().y/2)).round(),faded(c(color)))
		return
	var pos := offset+Vector2(x,y+(font.get_ascent(px)-font.get_descent(px))/2)
	draw_string(font,pos.round(),value,HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT,width,px,faded(c(color)),TextServer.JUSTIFICATION_NONE,TextServer.DIRECTION_LTR)

# Allow breaks inside runs without dictionary word boundaries (Web CJK).
const WRAP := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE

func paragraph(value: String, x: float, y: float, width: float, rows: int, px: int = 13, color: String = "paper") -> void:
	var f := Style.font("body")
	px = maxi(px,minimum_text_size)
	while px>minimum_text_size and f.get_multiline_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,width,px,-1,WRAP).y>f.get_height(px)*rows+1:
		px -= 1
	var block := TextParagraph.new()
	block.width = width
	block.break_flags = WRAP
	block.max_lines_visible = rows
	block.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	block.add_string(value,f,px)
	block.draw(get_canvas_item(),offset+Vector2(x,y),faded(c(color)))

func image(tex: Texture2D, x: float, y: float, d: float, pixel: bool = false) -> void:
	if not tex:
		return
	var dim := tex.get_size()*d/maxf(tex.get_width(),tex.get_height())
	var dest := Rect2(offset+Vector2(x,y)+(Vector2.ONE*d-dim)/2,dim)
	if pixel:
		dest.position = dest.position.round()
	draw_texture_rect(tex,dest,false,Color(Color.WHITE,alpha))

func icon(id: String, x: float, y: float, d: float) -> void:
	image(Style.icon(id),x,y,d)

func portrait(id: String, master: bool, x: float, y: float, d: float, active: bool = false) -> void:
	var tex := Style.art(id,"avatars") if master else Style.art(id+"_front","sprites")
	if not tex:
		tex = Style.token(Style.ELEMENTS.find(id.get_slice("_",0)))
	if master:
		plate(Rect2(x,y,d,d),"recess","gold" if active else "bronze")
	image(tex,x+1,y+1,d-2,not master)
	if master:
		image(Style.art("frame_portrait_ring"),x,y,d)

func button(value: String, x: float, y: float, w: float, h: float, click: Callable, primary: bool = false, enabled: bool = true, icon_id: String = "", hint: String = "", shortcut: String = "", danger: bool = false) -> void:
	var r := Rect2(x,y,w,h)
	zone(r,click if enabled else Callable(),hint if hint!="" else value,"",null,shortcut)
	if interactive:
		zones.back().cue = "ui_cancel" if click.get_method() in [&"back",&"title",&"resume",&"stages"] else ("ui_confirm" if primary else "ui_click")
	var global := Rect2(offset+r.position,r.size)
	var over := interactive and enabled and global.has_point(cursor)
	var down := over and pressed==global
	if down:
		y += 1
		r.position.y += 1
	if over and hot!=global:
		hot = global
		hot_since = elapsed
	plate(r,"recess" if down else (primary_style if primary else ("button" if enabled else "inner")),"bronze" if not enabled else "brass")
	if danger and not down:
		draw_rect(Rect2(offset+r.position,r.size).grow(-3),c("red"))
	if over:
		draw_rect(Rect2(offset+r.position,r.size).grow(-1),Color(c("frost"),1.0 if instant else minf(1,(elapsed-hot_since)/0.07)),false,1.5)
	var d := minf(16 if w<82 else 22,h-6) if icon_id!="" and Style.icon(icon_id) else 0.0
	if d>0:
		icon(icon_id,x+5,y+(h-d)/2,d)
	txt(value,x+d+4,y+h/2,w-d-8,18 if h>=50 else (14 if h>=28 else 12),"muted" if not enabled else ("ink" if primary and not down else "paper"),true)

func dialogue_box(story: Story, lang: String, line: Dictionary, shown: int, waiting: bool) -> void:
	var width := minf(1120.0,size.x-64)
	offset = Vector2((size.x-width)/2,size.y-BOX-24)
	plate(Rect2(0,0,width,BOX),"drawer")
	var id: String = line.speaker
	var left := 36.0
	var art := story.face_art(id,line.get("portrait",""))
	if art:
		var d := BOX-40
		plate(Rect2(20,20,d,d),"recess","bronze")
		var source := Rect2(Vector2.ZERO,art.get_size())
		if art.get_height()>art.get_width():
			# Tall portraits: keep the head and shoulders.
			source = Rect2(art.get_width()*0.1,0,art.get_width()*0.8,art.get_width()*0.8)
		draw_texture_rect_region(art,Rect2(offset+Vector2(22,22),Vector2(d-4,d-4)),source)
		left = 20+d+26
	var text: String = line.text
	if id!="narrator":
		plate(Rect2(left-10,-24,300,44),"panel")
		txt(story.speaker_name(id,lang,line.get("speaker_alias")),left+4,-2,276,20,"accent",false,"display")
	# What this line unlocked, when the theme or the line shows it (#86).
	if line.has("notice"):
		plate(Rect2(width-430,-24,410,44),"panel")
		txt(line.notice,width-420,-2,390,16,"move",true)
	paragraph(text.substr(0,shown),left,34,width-left-40,4,22,"mist" if id=="narrator" else "paper")
	if waiting and shown>=text.length():
		var tip := offset+Vector2(width-34,BOX-24+3*sin(elapsed*6))
		draw_colored_polygon(PackedVector2Array([tip,tip+Vector2(-8,-9),tip+Vector2(8,-9)]),c("accent"))

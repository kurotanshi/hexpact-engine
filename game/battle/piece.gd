extends Node3D

const Terrain = preload("terrain.gd")
const Lens = preload("lens.gd")
const Unit = preload("res://core/unit.gd")
const Grid = preload("grid.gd")
const Hex = preload("res://core/hex.gd")
const Style = preload("skin.gd")
const Visibility = preload("visibility.gd")
# World units per sprite texel, shared by rendering, picking and visibility.
const PIXEL := 0.044
const UPRIGHT := 1.0 / cos(deg_to_rad(Lens.PITCH))
const IMPACT := 0.32
const HEAL_START := 0.15
enum Motion { IDLE = 0, MOVE = 8, ATTACK = 16, CAST = 28, HIT = 36, FALL = 40 }

# Both views share a foot anchor. Cache tight regions and alpha masks once
# per sheet so repeated summons can share the same texture and hit data.
# An optional second sheet uses the same layout for the two views facing
# screen left, which the main sheet would otherwise show mirrored.
class MotionSheet:
	const COLUMNS := 8
	const PER_VIEW := 48
	const CELL := Vector2i(96,96)
	const ANCHOR := Vector2i(48,84)
	const SIZE := CELL*Vector2i(COLUMNS,PER_VIEW*2/COLUMNS)
	const IDLE_FRAMES := 8
	var regions: Array[Rect2i] = []
	var offsets: Array[Vector2] = []
	var masks: Array[BitMap] = []
	var covers: Array[Dictionary] = []
	var idle_height: int
	var pixel_override := 0.0
	var texture: Texture2D

	func _init(atlas: Texture2D) -> void:
		texture = atlas
		if not texture.resource_path.is_empty():
			var path := texture.resource_path.get_basename()+".json"
			if FileAccess.file_exists(path):
				var metadata: Variant = Style.Pack.json_at(path)
				if metadata is Dictionary and metadata.has("pixel_size"):
					pixel_override = Style.Pack.read_pixel_size(metadata.pixel_size,0.0,path)
				elif not metadata is Dictionary:
					push_warning("Invalid motion metadata: "+path)
		var image := texture.get_image()
		for index: int in PER_VIEW*2:
			var cell := Vector2i(index%COLUMNS,index/COLUMNS)*CELL
			var frame := image.get_region(Rect2i(cell,CELL))
			var box := frame.get_used_rect().grow(1).intersection(Rect2i(Vector2i.ZERO,CELL))
			regions.append(Rect2i(cell+box.position,box.size))
			offsets.append(Vector2(box.position.x-ANCHOR.x,ANCHOR.y-box.end.y))
			var mask := BitMap.new()
			mask.create_from_image_alpha(frame.get_region(box),0.5)
			masks.append(mask)
			if index%PER_VIEW<Motion.MOVE:
				idle_height = maxi(idle_height,ANCHOR.y-box.position.y)
		for view: int in 2:
			var frames: Array = []
			for local: int in IDLE_FRAMES:
				var index := view*PER_VIEW+local
				var cell := Vector2i(index%COLUMNS,index/COLUMNS)*CELL
				frames.append({"at":regions[index].position-cell,"mask":masks[index]})
			var united: Dictionary = Visibility.unite(frames,CELL)
			var origin: Vector2i = united.origin
			var cover: BitMap = united.mask
			covers.append({"mask":cover,"rect":Rect2(Vector2(origin)-Vector2(ANCHOR),Vector2(cover.get_size()))})

static var sheets: Dictionary[Texture2D,MotionSheet] = {}
static var warned: Dictionary[String,bool] = {}
var sheet: MotionSheet
# The second sheet, when present and compatible, replaces mirroring.
var alt: MotionSheet
# The sheet whose frames, masks and covers are on screen now.
var shown: MotionSheet
var frame_index: int = -1
var mask: BitMap
# Idle masks and anchors stay in source texels. Only world-space attachments scale.
var idle_height: float
var footprint := 1.0
var base: StandardMaterial3D
var tint_base: Color
var filter := Color.WHITE # Cutscenes animate the alpha channel.
var halo_time: float
var status: int
var halo: MeshInstance3D
var shadow: MeshInstance3D
var sprite := Sprite3D.new()
var body := ShaderMaterial.new()
var xray := ShaderMaterial.new()
var masks: Array[BitMap]
var pose_index: int
var highlighted: bool
var faded: bool:
	set(value):
		if faded != value:
			faded = value
			body.set_shader_parameter("opacity",0.45 if faded else 1.0)
var tile: MeshInstance3D
var arrow: MeshInstance3D
var poses: Array[Texture2D]
var normals: Array[Texture2D]
var ink_outline: bool = Style.config.get("piece_outline","side")=="ink"
var elapsed: float
var movement: String
var stride: float
var ranged: bool
var casting: bool
var recoil: Vector3
var struck: bool
var healed: bool
var fallen: bool
var summoned: bool
# Cutscenes show the figure without the battle's facing arrow.
var bare: bool

static func theme_pixel_size() -> float:
	return Style.Pack.read_pixel_size(Style.config.get("piece_pixel_size",PIXEL),PIXEL,"theme.json")

func world_height() -> float:
	return idle_height*sprite.pixel_size*sprite.scale.y

static func direction(facing: int) -> Vector3:
	var step: Vector2i = Hex.STEPS[facing]
	return Vector3(step.x*Grid.HALF,0,step.y*1.5).normalized()

static func sheet_for(atlas: Texture2D) -> MotionSheet:
	if not sheets.has(atlas):
		sheets[atlas] = MotionSheet.new(atlas)
	return sheets[atlas]

static func sheet_pixel_size(motion: MotionSheet) -> float:
	return motion.pixel_override if motion.pixel_override>0 else theme_pixel_size()

static func warn_once(message: String) -> void:
	if not warned.has(message):
		warned[message] = true
		push_warning(message)

# Accept the second sheet only when it lines up with the main sheet. Anchors
# are fixed by the layout, so the size and the pixel size are what can differ.
static func alternate_for(id: String, main: MotionSheet) -> MotionSheet:
	var atlas := Style.art(id+"_sheet_alt","sprites")
	if not atlas or atlas==Style.token(0):
		return null
	var source := atlas.resource_path if not atlas.resource_path.is_empty() else id+"_sheet_alt"
	if not main:
		warn_once("Alternate motion sheet needs "+id+"_motion.png, ignoring "+source)
		return null
	if atlas.get_size()!=Vector2(MotionSheet.SIZE):
		warn_once("Alternate motion sheet size differs from the motion sheet, mirroring instead: "+source)
		return null
	var other := sheet_for(atlas)
	if not is_equal_approx(sheet_pixel_size(other),sheet_pixel_size(main)):
		warn_once("Alternate motion sheet pixel_size differs from the motion sheet, mirroring instead: "+source)
		return null
	return other

static func pose(facing: int, sign_x: int) -> Vector2i:
	var dir := direction(facing)*sign_x
	return Vector2i(int(dir.z < 0),int(dir.x < 0))

# Resolve beside the actual sprite so a theme override cannot inherit an unrelated normal.
static func normal_for(texture: Texture2D) -> Texture2D:
	if not texture or texture.resource_path.is_empty():
		return null
	var path := texture.resource_path.get_basename()+"_normal.png"
	if not Style.textures.has(path):
		Style.textures[path] = load(path) if ResourceLoader.exists(path) else null
	var normal := Style.textures[path] as Texture2D
	return normal if normal and normal.get_size()==texture.get_size() else null

func build(u: Unit, id: String, tint: Color) -> void:
	movement = Style.MOVES[Unit.B.creatures.get(u.id,{}).get("movement",Unit.B.tuning.master_movement)]
	ranged = u.basic().range > 1
	add_child(sprite)
	body.shader = preload("piece.gdshader")
	body.set_shader_parameter("glint",Style.c("paper"))
	body.set_shader_parameter("moss",Style.c("gain"))
	xray.shader = preload("occluded.gdshader")
	xray.render_priority = 120
	sprite.material_override = body
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.pixel_size = theme_pixel_size()
	# A Y-axis billboard stays upright, so the tilted camera foreshortens it by
	# cos(pitch). Stretch it back so pixel art keeps its drawn proportions.
	sprite.scale.y = UPRIGHT
	sprite.centered = false
	var atlas := Style.art(id+"_motion","sprites")
	if atlas and atlas.get_size()==Vector2(MotionSheet.SIZE):
		sheet = sheet_for(atlas)
		alt = alternate_for(id,sheet)
		idle_height = sheet.idle_height
		if alt:
			idle_height = maxi(sheet.idle_height,alt.idle_height)
		if sheet.pixel_override>0:
			sprite.pixel_size = sheet.pixel_override
		sprite.region_enabled = true
		for material: ShaderMaterial in [body,xray]:
			material.set_shader_parameter("framed",true)
		use_sheet(sheet)
		show_frame(0)
	else:
		alternate_for(id,null)
		for suffix: String in ["front","back"]:
			var tex := Style.art(id+"_"+suffix,"sprites")
			normals.append(normal_for(tex))
			poses.append(tex if tex else Style.token(u.element()))
			var silhouette := BitMap.new()
			silhouette.create_from_image_alpha(poses.back().get_image(),0.5)
			masks.append(silhouette)
		idle_height = poses[0].get_height()
	body.set_shader_parameter("pixel_size",sprite.pixel_size)
	xray.set_shader_parameter("pixel_size",sprite.pixel_size)
	# A 40-texel token is one standard base. Keep the base inside its hex.
	if not is_equal_approx(sprite.pixel_size,PIXEL):
		footprint = clampf(idle_height*sprite.pixel_size/(40*PIXEL),0.5,1.0)
	tile = highlight_mesh()
	tile.visible = false
	var disc := CylinderMesh.new()
	disc.top_radius = 0.48*footprint
	disc.bottom_radius = 0.48*footprint
	disc.height = 0.01
	disc.radial_segments = 20
	shadow = Terrain.instance(self,disc,Terrain.paint(Style.c("shadow"),true))
	shadow.position.y = 0.043
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tint_base = Style.side(u.side,false)
	base = Terrain.paint(tint_base,true)
	# Ring for P1, diamond for P2 and hexagon for third parties, so shape alone tells sides apart.
	loop(0.56,0.09,base,[36,4][u.side] if u.side<2 else 6)
	halo = loop(0.74,0.045,Terrain.paint(Style.c("paper"),true))
	halo.visible = false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v: Vector3 in [Vector3(0,0,0.86),Vector3(-0.18,0,0.53),Vector3(0.18,0,0.53)]:
		st.add_vertex(v)
	arrow = Terrain.instance(self,st.commit(),Terrain.paint(tint,true))
	arrow.position.y = 0.065
	for i: int in 2:
		var trim := Terrain.instance(arrow,arrow.mesh,Terrain.paint(Style.c("ink" if i==0 else "brass"),true))
		trim.scale = Vector3(1.28 if i==0 else 0.12,1,1.06 if i==0 else 1.0)
		trim.position.y = -0.008 if i==0 else 0.008
	elapsed = u.serial*1.7
	halo_time = elapsed

func highlight_mesh() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in 6:
		var a := Terrain.corner(i)*0.99
		var b := Terrain.corner(i+1)*0.99
		st.set_color(Color(Color.WHITE,0.42))
		for v: Vector3 in [Vector3.ZERO,a*0.87,b*0.87]:
			st.add_vertex(v)
		st.set_color(Color.WHITE)
		for v: Vector3 in [a,b,a*0.87,b,b*0.87,a*0.87]:
			st.add_vertex(v)
	var mat := Terrain.paint(Color(Color.WHITE,0.99),true)
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = -1
	var mesh := Terrain.instance(self,st.commit(),mat)
	mesh.position.y = 0.037
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh

func loop(radius: float, width: float, material: Material, rings: int = 36) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = (radius-width*0.5)*footprint
	mesh.outer_radius = (radius+width*0.5)*footprint
	mesh.rings = rings
	mesh.ring_segments = 6
	var ring := Terrain.instance(self,mesh,material)
	ring.position.y = 0.06
	ring.scale.y = 0.25
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ring

func mark(u: Unit, bright: bool, choosing: bool, active: bool, located: bool, hovered: bool, selected: bool, enemy: bool) -> void:
	highlighted = active or hovered or selected
	var color := Style.c("paper") if hovered else (Style.c("gold") if active else Style.side(u.side))
	var outline := color
	if ink_outline:
		outline = Style.c("gold") if active else (Style.side(u.side) if hovered or selected else Style.c("ink"))
	body.set_shader_parameter("outline",outline)
	xray.set_shader_parameter("outline",outline)
	body.next_pass = xray if highlighted else null
	tile.visible = highlighted
	tile.material_override.albedo_color = Style.c("red") if selected and enemy and not hovered and not active else color
	var effect := (u.flags & 7) if u.remaining>0 else 0
	if status != effect:
		status = effect
		body.set_shader_parameter("status",status)
		if status:
			body.set_shader_parameter("material_color",Style.c(Style.STATUS[status]))
	base.albedo_color = tint_base*(1.35 if bright else 1.0)
	halo.visible = active or located
	halo.material_override.albedo_color = Style.c("gold" if active and not located else "paper")
	arrow.scale = Vector3.ONE*footprint*(1.35 if choosing else 1.0)
	arrow.material_override.albedo_color = Style.c("gold") if active and choosing else Color(Style.side(u.side),1.0 if bright else 0.78)
	arrow.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

func use_sheet(next: MotionSheet) -> void:
	if shown==next:
		return
	shown = next
	sprite.texture = next.texture
	body.set_shader_parameter("pose_normal",normal_for(next.texture))
	for material: ShaderMaterial in [body,xray]:
		material.set_shader_parameter("pose",next.texture)

func face(facing: int, sign_x: int) -> void:
	var view := pose(facing,sign_x)
	pose_index = view.x
	sprite.rotation.y = PI if sign_x < 0 else 0.0
	sprite.flip_h = bool(view.y)
	if sheet:
		# The second sheet draws the views facing screen left as they are.
		if alt:
			use_sheet(alt if view.y else sheet)
			sprite.flip_h = false
		show_frame(frame_index%MotionSheet.PER_VIEW)
	else:
		if sprite.texture!=poses[view.x]:
			body.set_shader_parameter("pose_normal",normals[view.x])
		body.set_shader_parameter("mirrored",sprite.flip_h)
		sprite.texture = poses[view.x]
		body.set_shader_parameter("pose",sprite.texture)
		xray.set_shader_parameter("pose",sprite.texture)
		sprite.offset.x = -sprite.texture.get_width()*0.5
		mask = masks[view.x]
	var dir := direction(facing)
	arrow.rotation.y = atan2(dir.x,dir.z)

func show_frame(local_frame: int) -> void:
	frame_index = pose_index*MotionSheet.PER_VIEW+local_frame
	sprite.region_rect = shown.regions[frame_index]
	var rect := sprite.region_rect
	var bounds := Vector4(rect.position.x,rect.position.y,rect.end.x,rect.end.y)
	for material: ShaderMaterial in [body,xray]:
		material.set_shader_parameter("frame_bounds",bounds)
		material.set_shader_parameter("mirrored",sprite.flip_h)
	mask = shown.masks[frame_index]
	var offset := shown.offsets[frame_index]
	if sprite.flip_h:
		offset.x = -offset.x-sprite.region_rect.size.x
	sprite.offset = offset

func pixel_rect() -> Rect2:
	var size := Vector2(mask.get_size())
	return Rect2(Vector2(sprite.offset.x,-sprite.offset.y-size.y),size)

func cover_mask() -> BitMap:
	if shown and shown.covers[pose_index].mask.get_true_bit_count()>0:
		return shown.covers[pose_index].mask
	return mask

func cover_rect() -> Rect2:
	if shown and shown.covers[pose_index].mask.get_true_bit_count()>0:
		var rect: Rect2 = shown.covers[pose_index].rect
		if sprite.flip_h:
			rect.position.x = -rect.end.x
		return rect
	return pixel_rect()

func project(lens: Lens, rect: Rect2) -> Rect2:
	var world := sprite.global_position-lens.global_position
	var depth := -world.z*lens.sign_x
	if depth <= 0:
		return Rect2()
	var scale_px := Vector2(1,sprite.scale.y)*sprite.pixel_size
	var origin := Vector2(world.x*lens.sign_x,-world.y)+rect.position*scale_px
	return Rect2(origin/depth,rect.size*scale_px/depth)

func bounds(lens: Lens) -> Rect2:
	return project(lens,pixel_rect())

func particles() -> void:
	var sparks := CPUParticles3D.new()
	sparks.one_shot = true
	sparks.amount = 28
	sparks.lifetime = 0.68
	sparks.explosiveness = 0.92
	sparks.direction = Vector3.UP
	sparks.spread = 34
	sparks.initial_velocity_min = 1.6
	sparks.initial_velocity_max = 4.4
	sparks.gravity = Vector3(0,-3,0)
	var mote := BoxMesh.new()
	mote.size = Vector3(0.065,0.13,0.065)
	mote.material = Terrain.paint(Style.c("summon")*3.0,true)
	sparks.mesh = mote
	add_child(sparks)
	sparks.finished.connect(sparks.queue_free)
	sparks.emitting = true

func step(t: float) -> void:
	stride = t
	animate(0,1)

func animate(delta: float, t: float) -> void:
	halo_time += delta
	if not status:
		elapsed += delta
	if sheet:
		animate_sheet(t)
	else:
		animate_pose(t)
	var flash := Vector3.ONE*maxf(0.0,sprite.modulate.r-1.0)
	if healed:
		var pulse := smoothstep(HEAL_START,IMPACT,t)*(1.0-smoothstep(IMPACT,1.0,t))
		var gain := Style.c("gain").srgb_to_linear()
		flash += Vector3(gain.r,gain.g,gain.b)*pulse
		sprite.modulate *= Color.WHITE.lerp(Color(Style.c("gain")*1.6,1.0),pulse*0.45)
	shadow.position = Vector3(sprite.position.x,0.043,sprite.position.z)
	var radius := 1.0-0.65*maxf(0.0,sprite.position.y-0.05)
	shadow.scale = Vector3(radius,1,radius)
	xray.set_shader_parameter("opacity",sprite.modulate.a)
	body.set_shader_parameter("flash",flash)
	body.set_shader_parameter("tint",sprite.modulate)
	if highlighted:
		var mat: StandardMaterial3D = tile.material_override
		mat.albedo_color = Color(mat.albedo_color,0.8+0.19*sin(halo_time*TAU/1.8))
	arrow.visible = not fallen and not bare

func motion_frame(t: float) -> int:
	if fallen and t>=IMPACT:
		return Motion.FALL+mini(7,int(inverse_lerp(IMPACT,1.0,t)*8))
	if struck and t>=IMPACT and t<0.76:
		return Motion.HIT+int(inverse_lerp(IMPACT,0.76,t)*4)
	if recoil!=Vector3.ZERO:
		# Frame five must coincide with HP text and projectile arrival.
		if t<IMPACT:
			return Motion.ATTACK+int(t/IMPACT*4)
		return Motion.ATTACK+4+mini(7,int(inverse_lerp(IMPACT,1.0,t)*8))
	if casting or summoned:
		return Motion.CAST+mini(7,int(t*8))
	if stride>0 and stride<1:
		return Motion.MOVE+int(stride*8)
	return Motion.IDLE+int(elapsed*8)%8

func animate_sheet(t: float) -> void:
	var next := motion_frame(t)
	if next!=frame_index%MotionSheet.PER_VIEW:
		show_frame(next)
	var fade := smoothstep(0.72,1.0,t) if fallen else 0.0
	var glow := 0.0
	if struck and t>=IMPACT:
		glow = 0.42*(1.0-smoothstep(IMPACT,0.52,t))
	var lift := 0.24 if movement=="fly" else 0.0
	if summoned:
		lift -= 1.6*pow(maxf(0,1-t*1.5),2)
	sprite.position = Vector3.UP*(0.05+lift)
	# Separate coplanar sprites by a fraction of a pixel so the acting
	# unit's hands remain visible against a target on the same row.
	if recoil!=Vector3.ZERO or casting:
		sprite.position.z = sprite.basis.z.z*sprite.pixel_size*0.1
	sprite.modulate = filter*Color(1+glow,1+glow,1+glow,1-fade)

func animate_pose(t: float) -> void:
	var breath := sin(elapsed*3.0)
	var height := 1.0
	var lift := 0.05
	var joints := Vector4.ZERO
	var glow := 0.0
	var fall := smoothstep(IMPACT,1.0,t) if fallen else 0.0
	sprite.position = Vector3.ZERO
	if movement=="fly":
		var beat := elapsed*6.0
		joints.z = 0.26*sin(beat)
		lift += 0.24-0.07*cos(beat)
	else:
		# Breathe from the hip with both feet planted.
		joints.x = 0.025*breath
		joints.w = -0.075*breath
	if stride>0 and stride<1:
		var push := sin(PI*stride)
		var swing := sin(TAU*stride)
		if movement=="fly":
			joints.z += 0.33*swing
			lift += 0.24*push
		elif movement.begins_with("swim"):
			joints.x = 0.17*swing
			lift += 0.12*push
		else:
			joints = Vector4(0.14*push,0.34*swing,0,-0.2*swing)
			height -= 0.045*absf(swing)
	if recoil!=Vector3.ZERO:
		# Draw back, strike at the impact frame, then settle.
		var windup := sin(PI*minf(1.0,t/0.23))
		var strike := smoothstep(0.14,IMPACT,t)*(1.0-smoothstep(IMPACT,0.78,t))
		if ranged:
			joints.x = 0.08*windup-0.14*strike
			joints.w = -0.36*windup+0.12*strike
			sprite.position = -recoil*0.36*strike
		else:
			joints.x = -0.13*windup+0.22*strike
			joints.w = -0.32*windup+0.19*strike
			sprite.position = recoil*(strike-0.24*windup)
		height -= 0.09*windup
	if casting:
		var channel := smoothstep(0.0,IMPACT,t)*(1.0-smoothstep(IMPACT,0.85,t))
		joints.w = -0.40*channel
		joints.x = -0.1*channel
		lift += 0.34*channel
		glow = 0.24*channel
	if summoned:
		lift -= 1.6*pow(maxf(0,1-t*1.5),2)
	if struck:
		var hit := smoothstep(IMPACT-0.04,IMPACT,t)*(1.0-smoothstep(IMPACT,0.67,t))
		joints.x -= 0.22*hit
		height -= 0.15*hit
		sprite.position.x += hit*0.15*sin(60*t)
		glow += 0.42*hit
	sprite.position.y += lift
	sprite.scale.y = UPRIGHT*height*(1.0-0.64*fall)
	sprite.rotation.z = fall*(-0.94 if sprite.flip_h else 0.94)
	sprite.modulate = filter*Color(1+glow,1+glow,1+glow,1-fall)
	body.set_shader_parameter("joints",joints)
	xray.set_shader_parameter("joints",joints)

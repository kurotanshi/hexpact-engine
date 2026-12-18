extends Camera3D

const Grid = preload("grid.gd")
const State = preload("res://core/battle_state.gd")
const Style = preload("skin.gd")
# Degrees below the horizon. A theme sets it with camera.pitch (default 41).
# Framing, panning, picking, occlusion, focus and the capture tools all read
# this one value; tests may assign it and refit.
static var PITCH: float = Style.Pack.camera_pitch()
static var LIGHTS: Array = Style.config.lights
# Moonlight and the fixed indoor lights keep their original angles.
const NIGHT_SUN := Vector2(44.0,35.0)
const DAY_YAW := -38.0
# Daylight that follows the map clock, part of the theme's grounding block.
var sun_follows_clock: bool = not Style.Pack.grounding().is_empty()
# A scenery set's own night light, in the layout of a lights row.
var night_light: Array = []
var safe: Rect2
var ratio := Vector2.ONE
var sun := DirectionalLight3D.new()
var post := ShaderMaterial.new()
var desktop: bool
var target: Vector3
var following := Vector3.INF
var extent: Vector3
var distance: float
var fitted: float
var sign_x: int = 1
var pixels: Vector2

func configure() -> void:
	desktop = RenderingServer.get_current_rendering_method() == "forward_plus"
	post.shader = preload("tilt.gdshader")
	post.set_shader_parameter("blur",not desktop)
	fov = 24
	near = 0.4
	far = 260
	get_parent().add_child(sun)
	sun.shadow_enabled = desktop
	sun.directional_shadow_max_distance = 180
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_energy = 0.64
	environment.glow_enabled = true
	if desktop:
		environment.ssao_enabled = true
		environment.ssao_radius = 0.65
		environment.ssao_intensity = 2.1
		var optics := CameraAttributesPractical.new()
		optics.dof_blur_near_enabled = true
		optics.dof_blur_far_enabled = true
		optics.dof_blur_amount = 0.075
		attributes = optics

func light(s: State) -> void:
	# period() also resolves fixed indoor lighting.
	var period: int = s.period()
	var settings: Array = night_light if period==2 and not night_light.is_empty() else LIGHTS[period]
	sun.rotation_degrees = Vector3(-settings[0],DAY_YAW if period != 2 else NIGHT_SUN.y,0)
	sun.light_color = Color(settings[1])
	sun.light_energy = settings[2]
	environment.ambient_light_color = Color(settings[3])
	environment.background_color = Color(settings[4])
	environment.glow_intensity = 1.05 if period == 2 else 0.7
	if sun_follows_clock and s.fixed_period<0 and period!=2:
		daylight(hour_of(s))

static func hour_of(s: State) -> float:
	var cycle: int = maxi(1,s.board.day_cycle_hours*60)
	return float(s.clock%cycle)*24.0/cycle

# Elevation and yaw in degrees. The sun rises on the right of the default
# view (+X), stands highest at noon behind the board and sets on the left.
# It never drops below 8 degrees, so dawn and dusk shadows stay finite.
static func sun_angles(hour: float) -> Vector2:
	var day := clampf((hour-6.0)/12.0,0.0,1.0)
	return Vector2(lerpf(8.0,56.0,sin(PI*day)),lerpf(70.0,-70.0,day))

func daylight(hour: float) -> void:
	var angles := sun_angles(hour)
	sun.rotation_degrees = Vector3(-angles.x,angles.y,0)
	# Low sun takes the dawn colours, high sun the midday colours.
	var w := smoothstep(10.0,40.0,angles.x)
	var dawn: Array = LIGHTS[0]
	var noon: Array = LIGHTS[1]
	sun.light_color = Color(dawn[1]).lerp(Color(noon[1]),w)
	sun.light_energy = lerpf(dawn[2],noon[2],w)
	environment.ambient_light_color = Color(dawn[3]).lerp(Color(noon[3]),w)
	environment.background_color = Color(dawn[4]).lerp(Color(noon[4]),w)

# Direction the light travels, in world space.
func light_direction() -> Vector3:
	return -sun.basis.z

func sun_elevation() -> float:
	return rad_to_deg(asin(clampf(-light_direction().y,-1.0,1.0)))

func fit(dim: Vector2i, view: Vector2, overview: bool = false) -> void:
	following = Vector3.INF
	pixels = view
	extent = Vector3((dim.x*2-1)*Grid.HALF,0,(dim.y-1)*1.5)
	target = extent*0.5
	var pitch := deg_to_rad(PITCH)
	var half_depth: float = extent.z*0.5+1
	var usable := safe.size if safe.has_area() else view
	var height: float = maxf((extent.x+2)*0.5*view.y/usable.x,(half_depth*sin(pitch)+3.6)*view.y/usable.y)
	fitted = height/tan(deg_to_rad(fov*0.5))+half_depth*cos(pitch)
	distance = fitted if overview else minf(fitted,40.0*view.y/720.0)
	update_pose()

func update_pose() -> void:
	rotation_degrees = Vector3(-PITCH,0 if sign_x == 1 else 180,0)
	var field := safe if safe.has_area() else Rect2(Vector2.ZERO,pixels)
	var shift := pixels*0.5-field.get_center()
	var step := 2.0*distance*tan(deg_to_rad(fov*0.5))/pixels.y
	var eye := basis.z*distance+(basis.x*shift.x*ratio.x/ratio.y-basis.y*shift.y)*step
	# Project the safe rectangle onto the board relative to the target.
	# The far edge is wider and the HUD shifts it off center.
	var across := basis.x*field.size.x*ratio.x/ratio.y*step*0.5
	var up := basis.y*field.size.y*step*0.5
	var ground := Plane(Vector3.UP,-target.y)
	var top: Vector3 = ground.intersects_ray(eye,up-across-eye)
	var bottom: Vector3 = ground.intersects_ray(eye,across-up-eye)
	var right: Vector3 = ground.intersects_ray(eye,up+across-eye)
	var left_limit := -minf(top.x,right.x)-2*Grid.HALF
	var right_limit := extent.x-maxf(top.x,right.x)+2*Grid.HALF
	target.x = clampf(target.x,left_limit,right_limit) if absf(right.x-top.x)<extent.x else extent.x*0.5
	# Reserve another HUD strip plus one tile at the far edge. Intersect
	# the inset ray so the HUD allowance stays in pixels at every zoom.
	var top_inset := minf(field.position.y+2.0/step,field.size.y*0.5)
	var far_edge: Vector3 = ground.intersects_ray(eye,up-basis.y*top_inset*step-eye)
	var near_z := bottom.z-sign_x*1.5
	var low := -minf(far_edge.z,near_z)
	var high := extent.z-maxf(far_edge.z,near_z)
	target.z = clampf(target.z,low,high) if absf(bottom.z-top.z)<extent.z else extent.z*0.5
	position = target+eye
	# Near corners can fall outside the narrower end of the trapezoid.
	# Move only enough to keep a followed unit clear of the HUD.
	if following.is_finite():
		var anchor := screen(following)
		var inset := field.grow_individual(-32,-96,-32,-32)
		var visible_at := anchor.clamp(inset.position,inset.end)
		if anchor!=visible_at:
			var plane := Plane(Vector3.UP,following.y)
			var hit: Vector3 = plane.intersects_ray(position,project_ray_normal(visible_at*ratio))
			target += following-hit
			position = target+eye

func screen(pos: Vector3) -> Vector2:
	return unproject_position(pos)/ratio

func jump(pos: Vector2) -> void:
	following = Vector3.INF
	target = Vector3(pos.x,0,pos.y)
	update_pose()

func footprint() -> PackedVector2Array:
	var points := PackedVector2Array()
	var plane := Plane(Vector3.UP,0)
	var field := safe if safe.has_area() else Rect2(Vector2.ZERO,pixels)
	for pixel: Vector2 in [field.position,Vector2(field.end.x,field.position.y),field.end,Vector2(field.position.x,field.end.y),field.position]:
		var hit: Vector3 = plane.intersects_ray(position,project_ray_normal(pixel*ratio))
		points.append(Vector2(hit.x,hit.z))
	return points

func pan(delta: Vector2) -> void:
	following = Vector3.INF
	var step: float = sign_x*2.0*distance*tan(deg_to_rad(fov*0.5))/pixels.y
	target += Vector3(delta.x,0,delta.y/sin(deg_to_rad(PITCH)))*step
	update_pose()

func zoom(mouse: Vector2, closer: bool, height: float = 0) -> void:
	following = Vector3.INF
	mouse *= ratio
	var plane := Plane(Vector3.UP,height)
	var before: Vector3 = plane.intersects_ray(position,project_ray_normal(mouse))
	distance = clampf(distance*(0.87 if closer else 1.0/0.87),10,fitted*1.25)
	update_pose()
	var after: Vector3 = plane.intersects_ray(position,project_ray_normal(mouse))
	target += before-after
	update_pose()

# 0 off, 1 blur only outside the board, 2 full focus during playback.
# height keeps the figure standing on pos sharp from its feet to its head.
func focus(pos: Vector3, mode: int = 1, height: float = 0.0) -> void:
	var cinematic := mode==2
	post.set_shader_parameter("blur",cinematic and not desktop)
	post.set_shader_parameter("edge",mode==1)
	if mode==1:
		var box := board_uv()
		post.set_shader_parameter("board",Vector4(box.position.x,box.position.y,box.end.x,box.end.y))
	elif cinematic and not desktop and pixels.y>0:
		var middle := pos+Vector3.UP*height*0.5
		post.set_shader_parameter("focus",clampf(screen(middle).y/pixels.y,0,1))
		post.set_shader_parameter("spread",0.0)
	if not desktop or attributes==null:
		return
	var optics: CameraAttributesPractical = attributes
	optics.dof_blur_near_enabled = cinematic
	optics.dof_blur_far_enabled = cinematic
	if not cinematic:
		return
	var depth: float = (position-pos).dot(basis.z)
	var head: float = (position-pos-Vector3.UP*height).dot(basis.z)
	optics.dof_blur_near_distance = maxf(0.1,minf(depth,head)-2)
	optics.dof_blur_far_distance = maxf(depth,head)+2
	optics.dof_blur_near_transition = distance*0.23
	optics.dof_blur_far_transition = distance*0.23

# The focus that keeps every point sharp (#75): x and y are the nearest and
# farthest camera depths, z the middle screen row and w half the rows between
# the highest and lowest point, both 0 to 1. Points behind the camera are left
# out; with none left the span is the camera target.
func span(points: Array[Vector3]) -> Vector4:
	var near_depth := INF
	var far_depth := -INF
	var top := INF
	var bottom := -INF
	var rows := pixels.y>0 and is_inside_tree()
	for p: Vector3 in points:
		var depth: float = (position-p).dot(basis.z)
		if depth<=near:
			continue
		near_depth = minf(near_depth,depth)
		far_depth = maxf(far_depth,depth)
		if rows:
			var row := clampf(screen(p).y/pixels.y,0,1)
			top = minf(top,row)
			bottom = maxf(bottom,row)
	if near_depth==INF:
		var depth: float = (position-target).dot(basis.z)
		return Vector4(depth,depth,0.5,0.0)
	if top==INF:
		return Vector4(near_depth,far_depth,0.5,0.0)
	return Vector4(near_depth,far_depth,(top+bottom)*0.5,(bottom-top)*0.5)

# Cinematic depth of field over a span from span(), sharp across all of it.
func hold(area: Vector4) -> void:
	post.set_shader_parameter("blur",not desktop)
	post.set_shader_parameter("edge",false)
	if not desktop:
		post.set_shader_parameter("focus",area.z)
		post.set_shader_parameter("spread",area.w)
	if not desktop or attributes==null:
		return
	var optics: CameraAttributesPractical = attributes
	optics.dof_blur_near_enabled = true
	optics.dof_blur_far_enabled = true
	optics.dof_blur_near_distance = maxf(0.1,area.x-2)
	optics.dof_blur_far_distance = area.y+2
	optics.dof_blur_near_transition = distance*0.23
	optics.dof_blur_far_transition = distance*0.23

func board_uv() -> Rect2:
	var view := pixels*ratio
	if not is_inside_tree() or view.x<=1.0 or view.y<=1.0:
		return Rect2(0,0,1,1)
	var min_uv := Vector2(INF,INF)
	var max_uv := Vector2(-INF,-INF)
	# extent spans tile centres. Reach out to the outer hex edges as well, so a
	# close zoom does not blur the outermost tiles.
	var low := Vector3(-Grid.HALF,0,-1)
	var high := Vector3(extent.x+Grid.HALF,0,extent.z+1)
	var corners: Array[Vector3] = [low,Vector3(high.x,0,low.z),Vector3(low.x,0,high.z),high]
	for corner: Vector3 in corners:
		if is_position_behind(corner):
			return Rect2(0,0,1,1)
		var uv := unproject_position(corner)/view
		min_uv = min_uv.min(uv)
		max_uv = max_uv.max(uv)
	# Keep standing sprites inside the sharp region, above the far ground edge.
	return Rect2(min_uv,max_uv-min_uv).grow_individual(0.02,0.08,0.02,0.03)

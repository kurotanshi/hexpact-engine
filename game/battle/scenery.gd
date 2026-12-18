extends Node3D

# The battlefield's scenery set: a vista behind the board with night lights
# and stars, and upright props batched per picture. Props never take a pick
# (picking only reads pieces and tiles) and fade when they hide a figure in focus.
const Grid = preload("grid.gd")
const Board = preload("res://core/battle_map.gd")
const MapDecor = preload("map_decor.gd")
const FADED := 0.3
const PROP_SALT := 7919
# Lit props with a light_radius light the tile tops around them at night
# (#77), in one batch of hexagons, and figures nearby pick up their glow.
const POOL_LIFT := 0.02
# Just inside the tile's rim, so a pool lifted off the top never overhangs a
# drop to a lower tile when seen from the side, while the edge band stays lit.
const POOL_SCALE := 0.985
const FIGURE_LIGHT := 0.6

var look: Dictionary = {}
var vista: MeshInstance3D
var vista_material: ShaderMaterial
var vista_width := 1.0
var kinds: Array[Dictionary] = []
var lamps: Array[Dictionary] = []
var pool: MultiMeshInstance3D
var pool_material: ShaderMaterial
var pool_cells: Array[Vector2i] = []
var pool_lamps: Array[int] = []
var decor := 2:
	set(value):
		decor = clampi(value,0,2)
		show_props()
var night := 0.0:
	set(value):
		night = clampf(value,0.0,1.0)
		if vista_material:
			vista_material.set_shader_parameter("night",night)
		for kind: Dictionary in kinds:
			kind.material.set_shader_parameter("night",night)
		if pool_material:
			pool_material.set_shader_parameter("night",night)

static func chance(p: Vector2i, salt: int) -> float:
	return float(posmod((p.x*374761393)^(p.y*668265263)^(salt*2246822519),10007))/10007.0

# Props stand on cells of the listed terrain, chosen and placed from the cell
# position alone, so the same map always looks the same. Lit props come
# first, then the half of the rest that the reduced setting keeps.
# Cells with a hand-placed decoration (#72) stay clear.
static func placements(board: Board, tiles: Array[Vector2i], prop: Dictionary, salt: int, clear: Dictionary = {}) -> Array[Dictionary]:
	var kept: Array[Dictionary] = []
	var extra: Array[Dictionary] = []
	for p: Vector2i in tiles:
		if not board.terrain[p.y][p.x] in prop.terrain or board.crystal(p) or clear.has(p):
			continue
		if chance(p,salt)>=prop.density:
			continue
		var angle := chance(p,salt+1)*TAU
		var spot := {"cell":p,"offset":Vector2(cos(angle),sin(angle))*0.55}
		if prop.lit or chance(p,salt+2)<0.5:
			kept.append(spot)
		else:
			extra.append(spot)
	return kept+extra

static func shown_count(total: int, reduced: int, level: int) -> int:
	return [0,reduced,total][clampi(level,0,2)]

func build(board: Board, tiles: Array[Vector2i], scenery: Dictionary) -> void:
	look = scenery
	if look.is_empty():
		return
	var sky: Dictionary = look.get("vista",{})
	if not sky.is_empty() or look.get("stars",0)>0 or not look.get("lights",[]).is_empty():
		build_vista(sky)
	var clear := MapDecor.covered(board)
	for i: int in look.get("props",[]).size():
		build_props(board,tiles,look.props[i],PROP_SALT*(i+1),clear)
	build_pool(board,tiles)
	show_props()

func build_vista(sky: Dictionary) -> void:
	vista_material = ShaderMaterial.new()
	vista_material.shader = preload("vista.gdshader")
	vista_material.render_priority = -100
	var tex: Texture2D = load(sky.image) if sky.has("image") else null
	var aspect := 2.5
	if tex:
		aspect = float(tex.get_width())/maxf(1.0,tex.get_height())
		vista_material.set_shader_parameter("picture",tex)
		vista_material.set_shader_parameter("has_picture",true)
	vista_material.set_shader_parameter("aspect",aspect)
	var spots := PackedVector4Array()
	var colours := PackedColorArray()
	for light: Dictionary in look.get("lights",[]):
		spots.append(Vector4(light.at.x,light.at.y,light.size,0))
		colours.append(light.color)
	vista_material.set_shader_parameter("lights",spots)
	vista_material.set_shader_parameter("light_colors",colours)
	vista_material.set_shader_parameter("light_count",spots.size())
	vista_material.set_shader_parameter("star_count",look.get("stars",0))
	var height: float = sky.get("height",24.0)
	vista_width = height*aspect
	var quad := QuadMesh.new()
	quad.size = Vector2(vista_width,height)
	vista = MeshInstance3D.new()
	vista.mesh = quad
	vista.material_override = vista_material
	vista.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Hidden until place() has a real view to measure against.
	vista.visible = false
	add_child(vista)

func build_props(board: Board, tiles: Array[Vector2i], prop: Dictionary, salt: int, clear: Dictionary = {}) -> void:
	var spots := placements(board,tiles,prop,salt,clear)
	if spots.is_empty():
		return
	var tex: Texture2D = load(prop.image)
	if not tex:
		return
	var height: float = prop.height
	var quad := QuadMesh.new()
	quad.size = Vector2(height*tex.get_width()/maxf(1.0,tex.get_height()),height)
	quad.center_offset = Vector3(0,height*0.5,0)
	var material := ShaderMaterial.new()
	material.shader = preload("prop.gdshader")
	material.set_shader_parameter("picture",tex)
	material.set_shader_parameter("lit",prop.lit)
	material.set_shader_parameter("glow",prop.glow)
	material.set_shader_parameter("night",night)
	var mask := glow_mask_for(prop,tex)
	material.set_shader_parameter("masked",mask!=null)
	if mask:
		material.set_shader_parameter("glow_mask",mask)
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.use_custom_data = true
	batch.multimesh.mesh = quad
	batch.multimesh.instance_count = spots.size()
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var points: Array[Vector3] = []
	for i: int in spots.size():
		var spot: Dictionary = spots[i]
		var at := Grid.center(board,spot.cell)+Vector3(spot.offset.x,0,spot.offset.y)
		points.append(at)
		batch.multimesh.set_instance_transform(i,Transform3D(Basis(),at))
		batch.multimesh.set_instance_custom_data(i,Color(0,0,0,1))
	add_child(batch)
	var reduced := 0
	for spot: Dictionary in spots:
		if prop.lit or chance(spot.cell,salt+2)<0.5:
			reduced += 1
	if prop.lit and prop.get("light_radius",0.0)>0.0 and prop.get("light_energy",1.0)>0.0:
		for at: Vector3 in points:
			lamps.append({"at":at,"reach":prop.light_radius*Grid.HALF*2.0,"energy":prop.get("light_energy",1.0),"glow":prop.glow})
	kinds.append({"batch":batch,"material":material,"points":points,"size":quad.size,
		"reduced":reduced,"faded":[]})
	kinds[-1].faded.resize(spots.size())
	kinds[-1].faded.fill(0)

static func corner(i: int) -> Vector3:
	var angle: float = i*TAU/6
	return Vector3(sin(angle),0,-cos(angle))

# A flat hexagon just inside a tile top, pointy side north like the tiles.
static func hexagon() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in 6:
		for v: Vector3 in [Vector3.ZERO,corner(i)*POOL_SCALE,corner(i+1)*POOL_SCALE]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()

# Every tile within a lamp's reach gets one hexagon for that lamp.
func build_pool(board: Board, tiles: Array[Vector2i]) -> void:
	if lamps.is_empty():
		return
	var rows: Array[Array] = []
	for i: int in lamps.size():
		var lamp: Dictionary = lamps[i]
		for p: Vector2i in tiles:
			if board.terrain[p.y][p.x]==11:
				continue
			var middle := Grid.center(board,p)
			if Vector2(middle.x-lamp.at.x,middle.z-lamp.at.z).length()<lamp.reach+1.0:
				rows.append([p,i])
	if rows.is_empty():
		return
	pool_material = ShaderMaterial.new()
	pool_material.shader = preload("lamp_pool.gdshader")
	pool_material.set_shader_parameter("night",night)
	pool = MultiMeshInstance3D.new()
	pool.multimesh = MultiMesh.new()
	pool.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	pool.multimesh.use_colors = true
	pool.multimesh.use_custom_data = true
	pool.multimesh.mesh = hexagon()
	pool.multimesh.instance_count = rows.size()
	pool.material_override = pool_material
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for j: int in rows.size():
		var lamp: Dictionary = lamps[rows[j][1]]
		pool_cells.append(rows[j][0])
		pool_lamps.append(rows[j][1])
		pool.multimesh.set_instance_color(j,lamp.glow)
		pool.multimesh.set_instance_custom_data(j,Color(lamp.at.x,lamp.at.z,lamp.reach,lamp.energy))
	add_child(pool)
	sync(board)

# Keep the pools on the tile tops when a tide changes the water.
func sync(board: Board) -> void:
	if not pool:
		return
	for j: int in pool_cells.size():
		pool.multimesh.set_instance_transform(j,Transform3D(Basis(),Grid.center(board,pool_cells[j])+Vector3.UP*POOL_LIFT))

# The lamp light a figure standing at point picks up, as an emission scale.
func lamp_at(point: Vector3) -> Vector3:
	if lamps.is_empty() or decor==0 or night<=0.0:
		return Vector3.ZERO
	var at := to_local(point) if is_inside_tree() else point
	var sum := Vector3.ZERO
	for lamp: Dictionary in lamps:
		var near := clampf(1.0-Vector2(at.x-lamp.at.x,at.z-lamp.at.z).length()/lamp.reach,0.0,1.0)
		var glow: Color = lamp.glow
		sum += Vector3(glow.r,glow.g,glow.b)*lamp.energy*near*near
	return sum*night*FIGURE_LIGHT

# A lit prop's glow mask (#79), used only when it matches the picture's size.
static func glow_mask_for(prop: Dictionary, picture: Texture2D) -> Texture2D:
	var file: String = prop.get("glow_mask","")
	if file.is_empty() or not prop.get("lit",false):
		return null
	var mask: Texture2D = load(file)
	if not mask or mask.get_size()!=picture.get_size():
		push_warning("scenery prop glow_mask %s must be a picture the size of %s, glowing all over instead" % [file,prop.image])
		return null
	return mask

func show_props() -> void:
	for kind: Dictionary in kinds:
		var mesh: MultiMesh = kind.batch.multimesh
		mesh.visible_instance_count = shown_count(mesh.instance_count,kind.reduced,decor)
		kind.batch.visible = mesh.visible_instance_count>0
	# The pools go with the lamps when the scene decoration is off.
	if pool:
		pool.visible = decor>0

func prop_count() -> int:
	var count := 0
	for kind: Dictionary in kinds:
		if kind.batch.visible:
			count += kind.batch.multimesh.visible_instance_count
	return count

func batch_count() -> int:
	var count := 0
	for kind: Dictionary in kinds:
		count += int(kind.batch.visible)
	if vista:
		count += 1
	if pool and pool.visible:
		count += 1
	return count

# Keep the vista behind the board from wherever the camera looks. The board's
# own reverse picture is used after a half turn; without one the same picture
# moves on by half its width.
func place(lens: Camera3D, sign_x: int) -> void:
	if not vista:
		return
	var sky: Dictionary = look.get("vista",{})
	var target: Vector3 = lens.get("target")
	var height: float = sky.get("height",24.0)
	# Anchor the sky to the top of the frustum, beyond the board's focus plane.
	var depth := minf(lens.far-1.0,(lens.global_position-target).dot(lens.global_basis.z)+sky.get("distance",70.0))
	var screen := lens.get_viewport().get_visible_rect().size
	# Before the first layout the view has no size and the projection gives NaN:
	# keep the last good placement until there is something to measure.
	if screen.x<=0 or screen.y<=0 or not is_finite(depth) or depth<=lens.near:
		return
	var top := lens.project_position(Vector2(screen.x*0.5,0),depth)
	var width := top.distance_to(lens.project_position(Vector2.ZERO,depth))*2.0
	if not top.is_finite() or not is_finite(width) or not lens.global_basis.is_finite():
		return
	vista.visible = true
	vista.global_basis = lens.global_basis
	vista.global_position = top+lens.global_basis.y*(sky.get("lift",0.0)-height*0.5)
	var repeats := maxf(1.0,width/vista_width)
	vista.scale.x = repeats
	vista_material.set_shader_parameter("repeats",repeats)
	var reverse: String = sky.get("reverse","")
	var turned := sign_x<0
	if not reverse.is_empty():
		vista_material.set_shader_parameter("picture",load(reverse if turned else sky.image))
	var shift: float = target.x*sign_x*sky.get("parallax",0.15)/maxf(1.0,vista_width)
	if turned and reverse.is_empty():
		shift += 0.5
	vista_material.set_shader_parameter("shift",shift)

# Same screen space as Piece.project: x right, y down, divided by depth.
func project(lens: Camera3D, sign_x: int, point: Vector3, size: Vector2) -> Array:
	var world := point-lens.global_position
	var depth := -world.z*sign_x
	if depth<=0:
		return [Rect2(),depth]
	var origin := Vector2(world.x*sign_x-size.x*0.5,-world.y-size.y)
	return [Rect2(origin/depth,size/depth),depth]

# Fade a prop that stands in front of a figure in focus and overlaps it.
func occlude(lens: Camera3D, sign_x: int, figures: Array[Rect2], depths: Array[float]) -> void:
	for kind: Dictionary in kinds:
		if not kind.batch.visible:
			continue
		var mesh: MultiMesh = kind.batch.multimesh
		for i: int in mesh.visible_instance_count:
			var hit := project(lens,sign_x,kind.points[i],kind.size)
			var cover := false
			if hit[1]>0:
				for j: int in figures.size():
					if hit[1]<depths[j] and hit[0].intersects(figures[j]):
						cover = true
						break
			if kind.faded[i]!=int(cover):
				kind.faded[i] = int(cover)
				mesh.set_instance_custom_data(i,Color(0,0,0,FADED if cover else 1.0))

func faded_count() -> int:
	var count := 0
	for kind: Dictionary in kinds:
		for flag: int in kind.faded:
			count += flag
	return count

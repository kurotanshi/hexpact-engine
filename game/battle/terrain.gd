extends Node3D

const Grid = preload("grid.gd")
const B = preload("res://core/balance.gd")
const Board = preload("res://core/battle_map.gd")
const Style = preload("skin.gd")
const Hex = preload("res://core/hex.gd")
static var TILES: Array = Style.config.tiles
static var GEMS := [Style.side(0),Style.side(1),Style.side(-1)]
var batches: Dictionary[int,MultiMeshInstance3D]
var groups: Dictionary[int,Array]
var gems: Dictionary[Vector2i,MeshInstance3D]
var materials: Dictionary[int,Material]
var column: ArrayMesh
var offset: int
# The chosen scenery set, from the theme's scenery block. Empty keeps the
# theme's terrain art.
var look: Dictionary = {}
var side_materials: Dictionary[String,Material]

const CAPTURE_SECONDS := 0.5
var gem_owners: Dictionary[Vector2i,int]
var sweeps: Dictionary[Vector2i,float]
var instant: bool:
	set(value):
		instant = value
		for gem: MeshInstance3D in gems.values():
			gem.material_override.set_shader_parameter("animate",not instant)
		if instant:
			_process(CAPTURE_SECONDS)

static func paint(color: Color, flat: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if flat:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat

static func instance(parent: Node3D, mesh: Mesh, mat: Material = null) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	obj.mesh = mesh
	obj.material_override = mat
	parent.add_child(obj)
	return obj

static func corner(i: int) -> Vector3:
	var angle: float = i * TAU / 6
	return Vector3(sin(angle),0,-cos(angle))

static func face(st: SurfaceTool, vertices: Array[Vector3], normal: Vector3) -> void:
	for v: Vector3 in vertices:
		st.set_normal(normal)
		if normal == Vector3.UP:
			st.set_uv(Vector2(v.x,v.z)*0.5+Vector2.ONE*0.5)
			st.set_color(Color.WHITE if v.length_squared()<0.99 else Style.c("edge"))
		else:
			st.set_uv(Vector2(v.dot(normal.cross(Vector3.UP))+0.5,-v.y))
		st.add_vertex(v)

# All cells share two surfaces. The local top is y=0, the base y=-1.
static func prism() -> ArrayMesh:
	var top := SurfaceTool.new()
	var wall := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in 6:
		var a := corner(i)
		var b := corner(i+1)
		var c := a*0.958
		var d := b*0.958
		face(top,[Vector3.ZERO,c,d,c,a,b,c,b,d],Vector3.UP)
		face(wall,[a,a+Vector3.DOWN,b,b,a+Vector3.DOWN,b+Vector3.DOWN],(a+b).normalized())
	return wall.commit(top.commit())

static func top(index: int) -> Texture2D:
	var key: String = B.terrain[index].id.trim_prefix("terrain_")
	return Style.art(("crystal" if key.begins_with("crystal") else key)+"_top","terrain")

# Batches sharing one terrain, top variant and side texture. The plain key
# is the terrain index, so boards without scenery keep their old batches.
const KEY_STEP := 100

static func batch_key(tile: int, variant: int, bank: bool) -> int:
	return tile+KEY_STEP*(variant*2+int(bank))

static func key_tile(key: int) -> int:
	return key%KEY_STEP

static func key_variant(key: int) -> int:
	return key/KEY_STEP/2

static func key_bank(key: int) -> bool:
	return (key/KEY_STEP)%2==1

# The same cell always gets the same picture, and no battle random numbers are used.
static func variant(p: Vector2i, count: int) -> int:
	if count<=1:
		return 0
	return posmod((p.x*73856093)^(p.y*19349663)^0x5bd1e995,count)

static func water(tile: int) -> bool:
	return tile>=6 and tile<=9

# Land next to water uses the set's bank texture on its sides.
static func bank_cell(board: Board, p: Vector2i) -> bool:
	if water(board.terrain[p.y][p.x]):
		return false
	for facing: int in 6:
		var q := Hex.neighbor(p,facing)
		if board.contains(q) and water(board.terrain[q.y][q.x]):
			return true
	return false

func variant_count(tile: int) -> int:
	return look.get("tops",{}).get(tile,[]).size()

func top_variant(tile: int, index: int) -> Texture2D:
	var tops: Array = look.get("tops",{}).get(tile,[])
	if index<tops.size():
		var tex: Texture2D = Style.textures.get(tops[index])
		if not Style.textures.has(tops[index]):
			tex = load(tops[index]) as Texture2D
			Style.textures[tops[index]] = tex
		if tex:
			return tex
	return null

func surface(index: int, choice: int = 0) -> Material:
	var key := index+KEY_STEP*choice
	if materials.has(key):
		return materials[key]
	var styled := Style.Pack.tile_material(Grid.STYLES.get(index,{}).get("material",""))
	if styled:
		materials[key] = styled
		return styled
	var tex := top_variant(index,choice)
	if not tex:
		tex = top(index)
	var tint := Color(TILES[index])
	if index in [6,7,8,9]:
		var water := ShaderMaterial.new()
		water.shader = preload("water.gdshader")
		if tex:
			tint = Color.WHITE
		else:
			tex = Style.art("water_top","terrain")
			if tex:
				tint = Color.WHITE.darkened((index-6)*0.15)
		water.set_shader_parameter("surface",tex)
		water.set_shader_parameter("crest_color",Style.c("crest"))
		water.set_shader_parameter("tint",tint)
		materials[key] = water
	else:
		var mat := paint(Color.WHITE if tex else tint)
		mat.albedo_texture = tex
		mat.vertex_color_use_as_albedo = true
		materials[key] = mat
	return materials[key]

# Side texture: the set's bank beside water, its per-terrain side, its
# shared side, then the theme's cliff.
func side_material(tile: int, bank: bool) -> Material:
	var file: String = ""
	if bank:
		file = look.get("bank","")
	if file.is_empty():
		file = look.get("sides",{}).get(tile,look.get("side",""))
	if side_materials.has(file):
		return side_materials[file]
	var tex: Texture2D = null
	if not file.is_empty():
		tex = load(file) as Texture2D
	if not tex:
		tex = Style.art("cliff","terrain")
	var mat := paint(Color.WHITE if tex else Style.c("cliff"))
	mat.albedo_texture = tex
	side_materials[file] = mat
	return mat

# A theme's crystal material must be a shader: owners recolour it through the
# same base_color, side_color, tip_color, capture and owned parameters.
static func crystal_material(tile: int) -> ShaderMaterial:
	var styled := Style.Pack.tile_material(Grid.STYLES.get(tile,{}).get("material",""))
	if styled is ShaderMaterial:
		return styled.duplicate() as ShaderMaterial
	if styled:
		push_warning("tile_styles material for crystals must be a shader, using the default")
	var mat := ShaderMaterial.new()
	mat.shader = preload("crystal.gdshader")
	return mat

static func crystal_palette(side: int) -> PackedColorArray:
	var ends: Array = Style.config.crystals[["a","b","neutral"][side]]
	return PackedColorArray([Color(ends[0]),GEMS[side],Color(ends[1])])

func build(board: Board, tiles: Array[Vector2i], scenery: Dictionary = {}) -> void:
	look = scenery
	column = prism()
	column.surface_set_material(1,side_material(-1,false))
	offset = board.offset
	for p: Vector2i in tiles:
		var tile: int = board.terrain[p.y][p.x]
		if tile == 11:
			continue
		if board.crystal(p):
			var mat := crystal_material(tile)
			mat.set_shader_parameter("animate",not instant)
			var gem := instance(self,column,mat)
			gem.transform = column_transform(Grid.center(board,p))
			gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gems[p] = gem
			continue
		var key := batch_key(tile,variant(p,variant_count(tile)),not look.is_empty() and bank_cell(board,p))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(p)
	for key: int in groups:
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = MultiMesh.new()
		batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		batch.multimesh.mesh = column.duplicate()
		if not look.is_empty():
			batch.multimesh.mesh.surface_set_material(1,side_material(key_tile(key),key_bank(key)))
		batch.multimesh.instance_count = groups[key].size()
		batches[key] = batch
		add_child(batch)
		update_batch(board,key)
	sync(board)

func update_batch(board: Board, key: int) -> void:
	var mesh: MultiMesh = batches[key].multimesh
	var shown := board.tile(groups[key][0])
	# A tide can turn water into another depth: keep the variant only while it exists there.
	var choice := key_variant(key) if key_variant(key)<variant_count(shown) else 0
	mesh.mesh.surface_set_material(0,surface(shown,choice))
	for i: int in groups[key].size():
		var pos := Grid.center(board,groups[key][i])
		mesh.set_instance_transform(i,column_transform(pos))

static func column_transform(pos: Vector3) -> Transform3D:
	return Transform3D(Basis.from_scale(Vector3(1,pos.y-Grid.BASE,1)),pos)

func sync(board: Board) -> void:
	if board.offset != offset:
		offset = board.offset
		for key: int in batches:
			if water(key_tile(key)):
				update_batch(board,key)
	for p: Vector2i in gems:
		var side: int = board.owners.get(p,-1)
		if gem_owners.get(p) == side:
			continue
		var previous: int = gem_owners.get(p,side)
		gem_owners[p] = side
		var mat: ShaderMaterial = gems[p].material_override
		var old := crystal_palette(previous)
		var colors := crystal_palette(side)
		for i: int in 3:
			var key: String = ["base_color","side_color","tip_color"][i]
			mat.set_shader_parameter("old_"+key,old[i])
			mat.set_shader_parameter(key,colors[i])
		mat.set_shader_parameter("owned",side>=0)
		if previous != side and not instant:
			sweeps[p] = 0.0
			mat.set_shader_parameter("capture",0.0)
		else:
			mat.set_shader_parameter("capture",1.0)
	set_process(not sweeps.is_empty())

func _process(delta: float) -> void:
	for p: Vector2i in sweeps.keys():
		var progress := minf(1.0,sweeps[p]+delta/CAPTURE_SECONDS)
		gems[p].material_override.set_shader_parameter("capture",progress)
		if progress >= 1.0:
			sweeps.erase(p)
		else:
			sweeps[p] = progress
	set_process(not sweeps.is_empty())

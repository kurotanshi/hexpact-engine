extends Node3D

# Hand-placed decorations on tile tops (#72), listed in the map's "decor":
# a crate on one cell, or a line of rails or road with "connect": true. A
# connected cell picks a piece from its neighbours in the same entry and
# turns it in 60° steps, so the cells draw one unbroken line. Visual only.
#
# Pictures are square and cover the cell's top from above, north (row -1) up,
# with the hexagon's points up and down. The pieces sit beside the given
# picture, "track.png" giving "track_straight.png" and so on, drawn in this
# reference turn: straight joins west and east, bend (120°) joins east and
# north-west, sharp (60°) joins east and north-east, and end leads east.
const Grid = preload("grid.gd")
const Hex = preload("res://core/hex.gd")
const Board = preload("res://core/battle_map.gd")
const Pack = preload("res://game/theme_pack.gd")
const Terrain = preload("terrain.gd")
const PIECES: Array[String] = ["straight","bend","sharp","end"]
const LIFT := 0.012
const SIZE := 2.0

var placed: Array[Dictionary] = []
var materials: Dictionary[String,Material] = {}
var plane: PlaneMesh

static func cell(value: Variant) -> Vector2i:
	if value is Array and value.size()==2 and (value[0] is float or value[0] is int) and (value[1] is float or value[1] is int) \
			and value[0]==floorf(value[0]) and value[1]==floorf(value[1]):
		return Vector2i(int(value[0]),int(value[1]))
	return Grid.NONE

# The map's entries that can be drawn: picture path, cells and connect.
# Bad entries are warned about (unless quiet) and left out.
static func read(board: Board, quiet: bool = false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for i: int in board.decor.size():
		var entry: Variant = board.decor[i]
		var issue := ""
		var cells: Array[Vector2i] = []
		var path := ""
		if not entry is Dictionary:
			issue = "must be an object"
		else:
			path = Pack.resolve(entry.image) if entry.get("image") is String and not entry.image.is_empty() else ""
			if path.is_empty() or not Pack.exists(path):
				issue = "image must be a picture in the pack"
			elif not entry.get("cells") is Array or entry.cells.is_empty():
				issue = "cells must list cells"
			elif entry.has("connect") and not entry.connect is bool:
				issue = "connect must be true or false"
			else:
				for value: Variant in entry.cells:
					var p := cell(value)
					if not board.contains(p):
						issue = "cell %s is not on the board" % str(value)
						break
					if not cells.has(p):
						cells.append(p)
		if not issue.is_empty():
			if not quiet:
				push_warning("map decor[%d]: %s, ignoring it" % [i,issue])
			continue
		result.append({"image":path,"cells":cells,"connect":entry.get("connect",false)})
	return result

static func covered(board: Board) -> Dictionary:
	var result := {}
	for entry: Dictionary in read(board,true):
		for p: Vector2i in entry.cells:
			result[p] = true
	return result

# Counterclockwise sixths from east, seen from above with north up.
static func turn_of(facing: int) -> int:
	return posmod(3-facing,6)

# Which piece a cell shows and how many sixths it turns, from the facings of
# its neighbours in the same entry. "" is the given picture itself: a lone
# cell, or a junction, which has no piece yet.
static func piece(links: Array[int]) -> Dictionary:
	match links.size():
		1:
			return {"piece":"end","turn":turn_of(links[0])}
		2:
			var a := turn_of(links[0])
			var b := turn_of(links[1])
			var k := posmod(b-a,6)
			if k==3:
				return {"piece":"straight","turn":mini(a,b)}
			if k==2 or k==4:
				return {"piece":"bend","turn":a if k==2 else b}
			return {"piece":"sharp","turn":a if k==1 else b}
	return {"piece":"","turn":0}

static func links(p: Vector2i, cells: Array[Vector2i]) -> Array[int]:
	var result: Array[int] = []
	for facing: int in 6:
		if cells.has(Hex.neighbor(p,facing)):
			result.append(facing)
	return result

static func picture_for(image: String, kind: String) -> String:
	if kind.is_empty():
		return image
	var named := "%s_%s.%s" % [image.get_basename(),kind,image.get_extension()]
	return named if Pack.exists(named) else ""

func build(board: Board) -> void:
	plane = PlaneMesh.new()
	plane.size = Vector2(SIZE,SIZE)
	for entry: Dictionary in read(board):
		var warned := {}
		for p: Vector2i in entry.cells:
			var choice := piece(links(p,entry.cells)) if entry.connect else {"piece":"","turn":0}
			if entry.connect and links(p,entry.cells).size()>2 and not warned.has("junction"):
				warned.junction = true
				push_warning("map decor %s: junctions are not supported yet, drawing the plain picture" % entry.image)
			var path := picture_for(entry.image,choice.piece)
			if path.is_empty():
				if not warned.has(choice.piece):
					warned[choice.piece] = true
					push_warning("map decor %s: no %s piece, using the plain picture" % [entry.image,choice.piece])
				path = entry.image
			var tile := MeshInstance3D.new()
			tile.mesh = plane
			tile.material_override = material(path)
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tile.rotation.y = choice.turn*TAU/6.0
			add_child(tile)
			placed.append({"cell":p,"node":tile,"piece":choice.piece,"turn":choice.turn,"image":path})
	sync(board)

func material(path: String) -> Material:
	if not materials.has(path):
		var mat := Terrain.paint(Color.WHITE)
		mat.albedo_texture = load(path)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mat.render_priority = -1
		materials[path] = mat
	return materials[path]

# Back on the tile tops after the water level changes.
func sync(board: Board) -> void:
	for entry: Dictionary in placed:
		entry.node.position = Grid.center(board,entry.cell)+Vector3.UP*LIFT

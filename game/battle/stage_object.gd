extends Sprite3D

# A large non-character object on the board (#73): a parked vehicle, a cart,
# a boat or a gate. It stands upright and turns to the camera like the figures,
# takes the board's light and never blocks anything. A cutscene places, slides
# and removes it; a map can list objects that are there from the start, and
# with "battle": true also during the battle.
const Grid = preload("grid.gd")
const Hex = preload("res://core/hex.gd")
const Board = preload("res://core/battle_map.gd")
const Pack = preload("res://game/theme_pack.gd")
const Piece = preload("piece.gd")
# An object spans its cells from "at" toward "face", or to the right without one.
const FACING := 3
const MOST_CELLS := 8
const WIDTH := Grid.HALF*2.0
# "scale" draws the picture larger or smaller than its cells imply (#83),
# still standing on the middle of them.
const SCALES := Vector2(0.5,3.0)

var id := ""
var at := Grid.NONE
var cells := 1
var facing := FACING
var drawn := 1.0

static func cell(value: Variant) -> Vector2i:
	if value is Array and value.size()==2 and (value[0] is float or value[0] is int) and (value[1] is float or value[1] is int):
		return Vector2i(int(value[0]),int(value[1]))
	return Grid.NONE

static func count(value: Variant) -> int:
	if (value is int or value is float) and value==floorf(value) and value>=1 and value<=MOST_CELLS:
		return int(value)
	return 0

static func size_of(value: Variant) -> float:
	if (value is int or value is float) and value>=SCALES.x and value<=SCALES.y:
		return float(value)
	return 0.0

static func span(from: Vector2i, size: int, toward: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = [from]
	while result.size()<size:
		result.append(Hex.neighbor(result.back(),toward))
	return result

static func fits(board: Board, from: Vector2i, size: int, toward: int) -> bool:
	return span(from,size,toward).all(func(p: Vector2i) -> bool: return board.contains(p))

static func picture(image: Variant) -> Texture2D:
	if not image is String or image.is_empty():
		return null
	var path := Pack.resolve(image)
	return load(path) as Texture2D if Pack.exists(path) else null

# Facing from "at" toward a cell; the default when there is none or it is "at".
static func facing_to(from: Vector2i, goal: Vector2i) -> int:
	return FACING if goal==Grid.NONE or goal==from else Hex.direction(from,goal)

# The problem with one object, or "" when it can be shown. Map objects name
# their facing by a cell; a script may also name a figure or another object.
static func problem(board: Board, entry: Dictionary, goal: Vector2i) -> String:
	if not entry.get("id") is String or entry.id.is_empty():
		return "needs an id"
	if picture(entry.get("image"))==null:
		return "image must be a picture in the pack"
	var from := cell(entry.get("at"))
	if not board.contains(from):
		return "at must be a cell on the board"
	var size := count(entry.get("cells",1))
	if size==0:
		return "cells must be a whole number from 1 to %d" % MOST_CELLS
	if entry.has("face") and goal==Grid.NONE:
		return "face must be a cell on the board or someone on stage"
	if entry.has("scale") and size_of(entry.scale)==0.0:
		return "scale must be a number from %s to %s" % [SCALES.x,SCALES.y]
	if not fits(board,from,size,facing_to(from,goal)):
		return "the object does not fit on the board"
	return ""

# The map's objects that can be shown, each once; the rest are warned about.
static func read(board: Board) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen := {}
	for i: int in board.objects.size():
		var entry: Variant = board.objects[i]
		var issue := "must be an object" if not entry is Dictionary else ""
		if issue.is_empty():
			var goal := cell(entry.face) if entry.has("face") else Grid.NONE
			issue = problem(board,entry,goal if board.contains(goal) else Grid.NONE)
			if issue.is_empty() and seen.has(entry.id):
				issue = "repeats the id "+entry.id
			if issue.is_empty() and entry.has("battle") and not entry.battle is bool:
				issue = "battle must be true or false"
		if not issue.is_empty():
			push_warning("map objects[%d]: %s, ignoring it" % [i,issue])
			continue
		seen[entry.id] = true
		result.append(entry)
	return result

func setup(board: Board, entry: Dictionary, toward: int) -> void:
	id = entry.id
	cells = count(entry.get("cells",1))
	drawn = size_of(entry.get("scale",1.0))
	facing = toward
	texture = picture(entry.image)
	billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	shaded = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pixel_size = WIDTH*cells*drawn/maxf(1.0,texture.get_width())
	scale.y = Piece.upright()
	# The bottom edge stands on the board.
	offset = Vector2(0,texture.get_height()*0.5)
	move_to(board,cell(entry.at))

func cover(from: Vector2i) -> Array[Vector2i]:
	return span(from,cells,facing)

# The middle of the cells it covers.
func spot(board: Board, from: Vector2i) -> Vector3:
	var sum := Vector3.ZERO
	var covered := cover(from)
	for p: Vector2i in covered:
		sum += Grid.center(board,p)
	return sum/covered.size()

func move_to(board: Board, from: Vector2i) -> void:
	at = from
	position = spot(board,from)

# Pictures face right, toward "face". An object laid out toward the screen's
# left shows mirrored, and turns again when the camera goes round.
func turn_to(sign_x: int) -> void:
	flip_h = (facing in [0,1,5])!=(sign_x<0)

# The cell a figure faces when it looks at this object.
func middle() -> Vector2i:
	return cover(at)[cells/2]

extends RefCounted

const Board = preload("res://core/battle_map.gd")
const Hex = preload("res://core/hex.gd")
const Pack = preload("res://game/theme_pack.gd")
const NONE := Vector2i(-1,-1)
const HALF := 0.8660254
const STEP := 0.42
const BASE := -0.93
# Small per-terrain lifts from the theme's tile_styles, by terrain index.
static var STYLES: Dictionary = Pack.tile_styles()

static func surface(tile: int) -> float:
	return STYLES[tile].surface if STYLES.has(tile) else 0.0

# Top centre of a cell. Drawing, standing and picking all start from here.
static func center(board: Board, p: Vector2i) -> Vector3:
	return Vector3(Hex.doubled(p).x * HALF, board.elevation(p) * STEP + surface(board.tile(p)), p.y * 1.5)

static func cells(board: Board) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y: int in board.size.y:
		for x: int in board.size.x:
			result.append(Vector2i(x,y))
	return result

# Intersect the ray with the top and the three pairs of parallel prism faces.
static func pick(board: Board, tiles: Array[Vector2i], eye: Vector3, ray: Vector3, limit: float = INF) -> Vector2i:
	var best: float = limit
	var result := NONE
	if ray.y >= 0:
		return NONE
	var bottom: float = (BASE-eye.y)/ray.y
	for p: Vector2i in tiles:
		if board.tile(p) == 11:
			continue
		var d: Vector3 = center(board,p)-eye
		var enter: float = maxf(0,d.y/ray.y)
		var leave: float = minf(bottom,best)
		if enter >= leave or absf(d.x-ray.x*enter) > HALF+absf(ray.x)*(leave-enter):
			continue
		for normal: Vector3 in [Vector3.RIGHT,Vector3(0.5,0,HALF),Vector3(-0.5,0,HALF)]:
			var speed: float = ray.dot(normal)
			var dist: float = d.dot(normal)
			if is_zero_approx(speed):
				if absf(dist) > HALF:
					leave = -1
					break
				continue
			var a: float = (dist-HALF)/speed
			var b: float = (dist+HALF)/speed
			enter = maxf(enter,minf(a,b))
			leave = minf(leave,maxf(a,b))
		if enter < leave:
			best = enter
			result = p
	return result

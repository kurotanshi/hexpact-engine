extends RefCounted

const STEPS: Array[Vector2i] = [
	Vector2i(-2, 0), Vector2i(-1, -1), Vector2i(1, -1),
	Vector2i(2, 0), Vector2i(1, 1), Vector2i(-1, 1)
]

static func doubled(p: Vector2i) -> Vector2i:
	return Vector2i(2 * p.x + (p.y & 1), p.y)

static func neighbor(p: Vector2i, facing: int) -> Vector2i:
	var v: Vector2i = doubled(p) + STEPS[facing]
	return Vector2i((v.x - (v.y & 1)) / 2, v.y)

static func distance(a: Vector2i, b: Vector2i) -> int:
	var v: Vector2i = (doubled(b) - doubled(a)).abs()
	return maxi(v.y, (v.x + v.y) / 2)

static func direction(a: Vector2i, b: Vector2i) -> int:
	# D-8: strict comparison preserves the lowest sector on ties.
	var v: Vector2i = doubled(b) - doubled(a)
	var best: int = -1
	var result: int = 0
	for i: int in 6:
		var score: int = v.x * STEPS[i].x + 3 * v.y * STEPS[i].y
		if score > best:
			best = score
			result = i
	return result

static func sample(a: Vector2i, b: Vector2i, i: int, d: int) -> Vector2i:
	# D-7: squared cube distance scaled by d². Iterate in row/column order.
	var v: Vector2i = doubled(a) * (d - i) + doubled(b) * i
	var q: int = (v.x - v.y) / 2
	var first: int = (q - posmod(q, d)) / d
	var best: int = -1
	var result: Vector2i
	for y: int in range(v.y / d, v.y / d + 2):
		for x: int in range(first, first + 2):
			var dx: int = x * d - q
			var dy: int = y * d - v.y
			var score: int = dx * dx + dy * dy + (dx + dy) * (dx + dy)
			if best < 0 or score < best:
				best = score
				result = Vector2i(x + (y - (y & 1)) / 2, y)
	return result

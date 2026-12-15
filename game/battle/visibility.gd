extends RefCounted

# The upright quads are parallel. Along any one ray their Z order is
# independent of elevation, camera pitch and distance to the sprite origin.
static func front_first(depths: Dictionary[int,float]) -> Array[int]:
	var ids: Array[int] = depths.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		return a > b if depths[a] == depths[b] else depths[a] > depths[b])
	return ids

static func occluders(order: Array[int], bounds: Dictionary[int,Rect2], focused: Array[int], masks: Dictionary[int,BitMap], flips: Dictionary[int,bool]) -> Dictionary[int,bool]:
	var faded: Dictionary[int,bool] = {}
	for id: int in focused:
		for other: int in order:
			if other == id:
				break
			if faded.has(other) or not bounds[id].intersects(bounds[other]):
				continue
			if overlap(bounds[id],masks[id],flips[id],bounds[other],masks[other],flips[other]):
				faded[other] = true
	return faded

# Merge cropped frame masks into one bitmap in a shared cell. Idle frames then
# share a mask, so a breathing pose cannot flicker the fade on and off.
static func unite(frames: Array, cell: Vector2i) -> Dictionary:
	var cover := BitMap.new()
	cover.create(cell)
	var area := Rect2i(Vector2i.ZERO,cell)
	var min_p := cell
	var max_p := Vector2i(-1,-1)
	var any := false
	for frame: Variant in frames:
		var entry: Dictionary = frame
		var at: Vector2i = entry.at
		var mask: BitMap = entry.mask
		var size := mask.get_size()
		for y: int in size.y:
			for x: int in size.x:
				if not mask.get_bit(x,y):
					continue
				var p := at+Vector2i(x,y)
				if not area.has_point(p):
					continue
				cover.set_bitv(p,true)
				min_p = min_p.min(p)
				max_p = max_p.max(p)
				any = true
	if not any:
		var empty := BitMap.new()
		empty.create(Vector2i.ONE)
		return {"mask":empty,"origin":Vector2i.ZERO}
	var cropped_size := max_p-min_p+Vector2i.ONE
	var cropped := BitMap.new()
	cropped.create(cropped_size)
	for y: int in cropped_size.y:
		for x: int in cropped_size.x:
			if cover.get_bitv(min_p+Vector2i(x,y)):
				cropped.set_bit(x,y,true)
	return {"mask":cropped,"origin":min_p}


static func hit(mask: BitMap, pixel: Vector2, flipped: bool) -> bool:
	var p := Vector2i(pixel.floor())
	if not Rect2i(Vector2i.ZERO,mask.get_size()).has_point(p):
		return false
	if flipped:
		p.x = mask.get_size().x-1-p.x
	return mask.get_bitv(p)


# Both quads project to axis-aligned rectangles on a common upright plane.
# Check only the intersecting texels, including partially covered edge pixels.
static func overlap(a: Rect2, ma: BitMap, flip_a: bool, b: Rect2, mb: BitMap, flip_b: bool) -> bool:
	var region := a.intersection(b)
	if not region.has_area():
		return false
	var da := a.size/Vector2(ma.get_size())
	var db := b.size/Vector2(mb.get_size())
	var start := Vector2i(((region.position-a.position)/da).floor())
	var stop := Vector2i(((region.end-a.position)/da).ceil())
	for y: int in range(start.y,stop.y):
		for x: int in range(start.x,stop.x):
			if not hit(ma,Vector2(x,y),flip_a):
				continue
			var first := (a.position-b.position+Vector2(x,y)*da)/db
			var end := first+da/db
			for row: int in range(floori(first.y),ceili(end.y)):
				for col: int in range(floori(first.x),ceili(end.x)):
					if hit(mb,Vector2(col,row),flip_b):
						return true
	return false

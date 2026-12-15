extends RefCounted

const State = preload("res://core/battle_state.gd")
const Unit = preload("res://core/unit.gd")
const B = preload("res://core/balance.gd")
const Movement = preload("res://core/movement.gd")
const Combat = preload("res://core/combat.gd")
const Timeline = preload("res://core/timeline.gd")
enum { MOVE, ATTACK, MAGIC, AREA, INFO, THREAT, MOVE_ATK, MOVE_MAG, ALL, FOES }

static func stranded(s: State, u: Unit) -> bool:
	var tile := s.board.tile(u.pos)
	return tile in [6,7,8,9] and Movement.cost(tile,B.creatures.get(u.id,{}),true)<0

# Enumerate geometric reach, including empty hexes. Move the cloned caster so
# its old position cannot block a ray. Spread uses the engine's lower ray.
static func project(s: State, u: Unit, e: Dictionary, centers: Dictionary, splash: Dictionary, expand: bool) -> void:
	var origin := u.pos
	var board := s.board
	if e.mode == 5:
		for y: int in board.size.y:
			for x: int in board.size.x:
				centers[Vector2i(x,y)] = true
		return
	var r: int = e.range
	if e.mode == 1:
		r += (board.elevation(origin)+1)/2
	for y: int in range(maxi(origin.y-r,0),mini(origin.y+r+1,board.size.y)):
		for x: int in range(maxi(origin.x-r,0),mini(origin.x+r+1,board.size.x)):
			var p := Vector2i(x,y)
			if e.mode != 4 and ((p == origin and e.radius == 0 and e.kind in [0,2]) or not Combat.reaches(s,origin,p,e)):
				continue
			centers[p] = true
			if expand and e.radius > 0:
				for j: int in range(-e.radius,e.radius+1):
					for i: int in range(-e.radius,e.radius+1):
						var q := p+Vector2i(i,j)
						if not splash.has(q) and Combat.reaches(s,p,q,e,true):
							splash[q] = true

static func layers(state: State, serial: int, mode: int) -> Dictionary:
	var s := state.clone()
	var u: Unit = s.units[serial]
	var threat: bool = mode == THREAT
	if threat:
		Timeline.advance(s,u.wait+u.remaining,[])
		if not u.alive():
			return {}
	var stops: Dictionary = Movement.routes(s,u).stops if mode in [MOVE,THREAT,MOVE_ATK,MOVE_MAG,ALL] else {u.pos:true}
	var result: Dictionary = {}
	if mode in [MOVE,MOVE_ATK,MOVE_MAG,ALL]:
		result.move = stops
	var atk: Dictionary = {}
	var magic: Dictionary = {}
	var area: Dictionary = {}
	for p: Vector2i in stops:
		u.pos = p
		if mode in [ATTACK,MOVE_ATK,ALL,THREAT]:
			project(s,u,u.basic(),atk,atk,true)
		if mode in [MAGIC,AREA,MOVE_MAG,ALL,THREAT]:
			for id: String in u.skills:
				var e: Dictionary = B.spells[id]
				if threat and (e.kind not in [0,2] or s.price(u.side,e)>s.mp[u.side]):
					continue
				if e.mode == 5 and magic.size()==s.board.size.x*s.board.size.y:
					continue
				project(s,u,e,magic,area,mode!=MAGIC)
	if threat:
		atk.merge(magic)
		atk.merge(area)
		return {"threat":atk}
	if not atk.is_empty():
		result.attack = atk
	if not area.is_empty() and mode==AREA:
		result.spread = area
	else:
		magic.merge(area)
	if not magic.is_empty():
		result.magic = magic
	return result

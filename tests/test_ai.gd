extends "fixture.gd"

const Session = preload("../core/battle_session.gd")
const Replay = preload("../core/battle_replay.gd")
const CPU = preload("../core/ai/cpu.gd")
const Score = preload("../core/ai/scoring.gd")

func arena(dim: Vector2i = Vector2i(16,12)) -> State:
	var map: Board = Board.new()
	map.size = dim
	map.starts = [Vector2i(2, 5), Vector2i(13, 5)]
	for y: int in map.size.y:
		var row: Array[int] = []
		row.resize(map.size.x)
		row.fill(0)
		map.terrain.append(row)
		map.heights.append(row.duplicate())
	var s: State = State.new()
	s.setup(map, 123, [{"id":"class_00"}, {"id":"class_01"}])
	return s

func test_timing() -> bool:
	return benchmark(Vector2i(16,12), 200000)

func test_large_timing() -> bool:
	return benchmark(Vector2i(32,32), 300000)

func benchmark(dim: Vector2i, budget: int) -> bool:
	var s: State = arena(dim)
	for side: int in 2:
		assert(s.units[side].species.size()==24)
		for i: int in 9:
			s.create(side, ["earth_1", "sky_2", "earth_4"][i % 3], Vector2i(5 + side * 5, i + 1))
	s.units[4].pos = Vector2i(7, 6)
	var total: int = 0
	var peak: int = 0
	var actors: Array[int] = [0, 1, 2, 3, 4, 5, 0]
	for sample: int in actors.size():
		var i: int = actors[sample]
		if sample == actors.size() - 1:
			s.units[0].pos = Vector2i(7, 5)
			s.units[0].adjustment = 39
			s.mp[0] = s.units[0].stat("max_mp")
		activate(s, s.units[i])
		s.units[1 if i == 0 else (0 if i < 4 else 2)].wait = 5
		var start: int = Time.get_ticks_usec()
		var cmd: Dictionary = CPU.choose(s, i)
		var elapsed: int = Time.get_ticks_usec() - start
		total += elapsed
		peak = maxi(peak, elapsed)
		if not A.apply(s.clone(), cmd).ok:
			return false
	print("CPU ", dim, ", 20 units, mean ", total / (1000.0 * actors.size()), " ms, peak ", peak / 1000.0, " ms")
	return peak <= budget

func test_full_roster_scores() -> bool:
	var s := arena()
	for side: int in 2:
		s.units[side].adjustment = 39
		s.mp[side] = s.units[side].stat("max_mp")
		var scores := Score.new(s,side).species_scores()
		assert(scores.size()==24 and scores.has_all(B.creatures.keys()))
	return true

func test_summon_and_rng() -> bool:
	var s: State = arena()
	var expected: State = s.clone()
	for row: Dictionary in B.creatures.values():
		if row.summon_mp <= s.mp[0]:
			expected.roll()
	for p: Vector2i in M.routes(s, s.units[0]).stops:
		expected.roll()
	var cmd: Dictionary = CPU.choose(s, 0)
	return cmd.kind == "summon" and snapshot(s) == snapshot(expected) and A.apply(s, cmd).ok

func test_unlimited_summons() -> bool:
	var s: State = arena()
	s.units[0].species = ["earth_1"]
	for i: int in 26:
		assert(s.place(0, "earth_1", Vector2i(i % 16, i / 16)))
	var score: Score = Score.new(s, 0)
	assert(score.species_scores().has("earth_1"))
	for i: int in 26:
		assert(A.dismiss(s, 0, i + 2).ok)
	var cmd: Dictionary = CPU.choose(s, 0)
	return cmd.kind == "summon" and A.apply(s, cmd).ok and s.created == [28,1]

func test_deficit() -> bool:
	var s: State = arena()
	s.units[0].species = ["earth_1"]
	for i: int in 4:
		s.create(0, "earth_1", Vector2i(i, 0))
	var score: Score = Score.new(s, 0)
	return (score.penalty(16, 2) == -100000 and A.can_summon(s, s.units[0], "earth_1", Vector2i(3, 5))
		and CPU.choose(s, 0).kind != "summon")

func test_attack() -> bool:
	var s: State = arena()
	var u: Unit = s.create(0, "earth_2", Vector2i(4, 4))
	var v: Unit = s.create(1, "earth_1", Vector2i(5, 4))
	v.hp = 1
	activate(s, u)
	var cmd: Dictionary = CPU.choose(s, u.serial)
	return (cmd.kind == "attack" and cmd.target == v.pos and cmd.facing == H.direction(cmd.dest, v.pos)
		and A.apply(s, cmd).ok and not v.alive())

func test_crystal() -> bool:
	var s: State = arena()
	var u: Unit = s.create(0, "earth_1", Vector2i(4, 4))
	var p: Vector2i = Vector2i(5, 4)
	s.board.terrain[p.y][p.x] = 12
	activate(s, u)
	var cmd: Dictionary = CPU.choose(s, u.serial)
	return cmd.dest == p and A.apply(s, cmd).ok and s.board.owners.get(p) == 0

# Always replay the first demo skirmish, regardless of the project's active theme.
func demo_state(full: bool) -> State:
	const Pack = preload("../game/theme_pack.gd")
	var demo: Dictionary = Pack.json_at(Pack.path("demo","pack.json"))
	var maps: Array = Pack.json_at(Pack.path("demo","skirmish.json"))
	var board := Board.new()
	board.read(Pack.path("demo","maps/%s.json" % maps[0]))
	var roster := Pack.records("masters")
	var players: Array = []
	for id: String in demo.skirmish_masters:
		var row: Dictionary = roster[id]
		players.append({"id":row.class_id,"species":row.creatures})
	var s := State.new()
	if full:
		if not s.setup_skirmish(board,1,players[0].id,players[1].id):
			return null
		for side: int in 2:
			if s.units[side].species.size()!=24 or s.units[side].species!=B.creatures.keys():
				return null
	elif not s.setup(board,1,players) or s.units[0].species.size()!=4 or s.units[1].species.size()!=6:
		return null
	return s

func demo_log(full: bool) -> String:
	var s := demo_state(full)
	if not s:
		return ""
	var session := Session.new(s)
	var recorder := Replay.new(session)
	var events: Array = []
	var replay: PackedStringArray = []
	for turn: int in 150:
		var advance := session.advance()
		if advance.actor < 0:
			return ""
		events.append_array(advance.events)
		var cmd := CPU.choose(s,advance.actor)
		replay.append(JSON.stringify([s.clock,s.rng,cmd]))
		var result := recorder.submit(cmd)
		if not result.ok:
			return ""
		events.append_array(result.events)
		if s.winner!=State.ONGOING:
			break
	if s.winner==State.ONGOING:
		printerr("Demo seed 1 exceeded turn limit, last step ", replay[-1], " state ", snapshot(s))
		return ""
	print("Demo self-play ", replay.size(), " turns, winner ", s.winner)
	var file := FileAccess.create_temp(FileAccess.WRITE_READ,"hex-demo-replay","json")
	if not file or not file.store_string(JSON.stringify(recorder.data)):
		return ""
	file.seek(0)
	var played := Replay.play(JSON.parse_string(file.get_as_text()))
	if not played.ok:
		printerr(played)
		return ""
	if played.events!=events or snapshot(played.state)!=snapshot(s):
		return ""
	replay.append(JSON.stringify(snapshot(s)))
	return "[\n"+",\n".join(replay)+"\n]\n"

func test_self_play() -> bool:
	var replay := demo_log(false)
	return not replay.is_empty() and replay==FileAccess.get_file_as_string("res://tests/golden/demo.json") and replay==demo_log(false)

func test_skirmish_self_play() -> bool:
	var replay := demo_log(true)
	return not replay.is_empty() and replay==FileAccess.get_file_as_string("res://tests/golden/demo_skirmish.json") and replay==demo_log(true)

# #91: on the demo ford the second master would cast Harden on the first
# master and its creature in turn forever; the CPU stops after two control
# casts in a row and the battle ends.
func test_cpu_breaks_a_cast_lock() -> bool:
	const Campaign = preload("../game/campaign.gd")
	const Style = preload("../game/battle/skin.gd")
	var board: Board = Board.new()
	board.read(Style.Pack.resolve("maps/ford.json"))
	var s: State = State.new()
	var ids: Array = Style.Pack.skirmish_ids
	assert(s.setup_skirmish(board,1,Campaign.masters[ids[0]],Campaign.masters[ids[1]],Style.Pack.skirmish_adjustment))
	var session := Session.new(s)
	var longest := 0
	for turn: int in 400:
		session.advance()
		if session.actor == null:
			break
		assert(session.submit(CPU.choose(s,session.actor.serial)).ok)
		for u: Unit in s.units:
			longest = maxi(longest,u.control_streak)
		if s.winner != State.ONGOING:
			break
	print("Ford self-play clock ",s.clock," winner ",s.winner," longest streak ",longest)
	return longest == CPU.CONTROL_CASTS and s.winner != State.ONGOING

# The CPU drops a barred cast from its candidates, but not for an opponent it predicts.
func test_barred_casts_leave_the_candidates() -> bool:
	var s := battle()
	var session := Session.new(s)
	session.advance()
	var u: Unit = session.actor
	var binds := func(limited: bool) -> int:
		return CPU.generate(s,u.serial,[],limited).filter(func(r: Dictionary) -> bool: return r.cmd.kind == "cast" and r.cmd.id == "spell_bind").size()
	var free: int = binds.call(true)
	u.control_streak = CPU.CONTROL_CASTS
	var held: int = binds.call(true)
	var predicted: int = binds.call(false)
	u.control_streak = 0
	u.cast_id = "spell_bind"
	u.cast_streak = CPU.REPEAT_CASTS
	return free > 0 and held == 0 and predicted == free and binds.call(true) == 0

func test_cast_streak() -> bool:
	var s := battle()
	var u: Unit = s.units[0]
	u.cast_id = "spell_bind"
	u.cast_streak = 3
	var copy: Unit = u.clone()
	A._resolve(s,[{"type":"action","unit":0,"kind":"wait","id":"","target":null}])
	u.control_streak = 2
	var barred := CPU.barred(u,"spell_bind") and CPU.barred(u,"skill_water_4") and not CPU.barred(u,"spell_burst")
	u.control_streak = 0
	u.cast_id = "spell_burst"
	u.cast_streak = 5
	barred = barred and CPU.barred(u,"spell_burst") and not CPU.barred(u,"spell_bind")
	u.control_streak = 1
	var burst := battle()
	burst.units[0].control_streak = 1
	A._resolve(burst,[{"type":"action","unit":0,"kind":"cast","id":"spell_burst","target":Vector2i(5,1)}])
	barred = barred and burst.units[0].control_streak == 0 and burst.units[0].cast_streak == 1 and burst.units[0].cast_id == "spell_burst"
	A._resolve(s,[{"type":"action","unit":0,"kind":"wait","id":"","target":null}])
	return barred and u.cast_streak == 0 and u.cast_id.is_empty() and u.control_streak == 0 \
		and copy.cast_streak == 3 and copy.cast_id == "spell_bind"

func test_random_legal() -> bool:
	var random: State = arena()
	for trial: int in 100:
		var s: State = arena()
		s.rng = random.roll()
		s.clock = random.roll() % 1440
		for side: int in 2:
			s.mp[side] = random.roll() % 61
		for i: int in 6:
			var p: Vector2i = Vector2i(random.roll() % 16, random.roll() % 12)
			while s.at(p) != null:
				p.x = (p.x + 1) % 16
			var id: String = B.creatures.keys()[random.roll() % B.creatures.size()]
			if B.creatures[id].movement == 2:
				s.board.terrain[p.y][p.x] = 7
			var v: Unit = s.create(i % 2, id, p)
			v.hp = 1 + random.roll() % 10
			v.facing = random.roll() % 6
		var u: Unit = s.units[random.roll() % s.units.size()]
		activate(s, u)
		var cmd: Dictionary = CPU.choose(s, u.serial)
		if not A.apply(s, cmd).ok:
			printerr("Illegal command at trial ", trial, " ", cmd)
			return false
	return true

func test_effects() -> bool:
	var s: State = arena()
	var u: Unit = s.create(0, "water_4", Vector2i(3, 3))
	var v: Unit = s.create(1, "earth_1", Vector2i(4, 3))
	var ally: Unit = s.create(0, "earth_1", Vector2i(3, 4))
	var score: Score = Score.new(s, u.serial)
	v.remaining = 100
	ally.remaining = 55
	ally.hp = 9
	if (score.effect_value(B.actions[26], v.pos) != 10000
			or score.effect_value(B.actions[14], ally.pos) != 27500
			or score.effect_value(B.actions[22], ally.pos) != 10000
			or score.effect_value(B.actions[13], null) != 10000):
		return false
	v.remaining = 140
	v.hp = 1
	ally.hp = 1
	var ring: Dictionary = B.actions[30]
	var net: int = score.hp_value(v, ring) + score.hp_value(ally, ring) + score.hp_value(s.units[0], ring)
	return (score.effect_value(B.actions[26], v.pos) == 0 and score.effect_value(ring, u.pos) == net
		and score.hp_value(v, u.basic()) == 40000 and score.hp_value(ally, ring) == -40000)

func test_global() -> bool:
	var s: State = arena()
	s.units[0].species = []
	var ally: Unit = s.create(0, "fire_1", Vector2i(1, 0))
	ally.hp = 8
	s.board.terrain[2][4] = 6
	var score: Score = Score.new(s, 0)
	if score.effect_value(B.actions[10], null) != -1000 or s.board.offset != 0:
		return false
	var cmd: Dictionary = CPU.choose(s, 0)
	return cmd.kind == "cast" and cmd.id == "spell_renew" and A.apply(s, cmd).ok and ally.hp == 9

func test_reserve_and_duplicates() -> bool:
	var s: State = arena()
	s.create(0, "earth_5", Vector2i(0, 1))
	s.create(0, "earth_5", Vector2i(1, 1))
	s.units[0].species = ["earth_5"]
	var score: Score = Score.new(s, 0)
	# T = E = 6, L = 8, R = 32. Net after another summon is 1.
	s.mp[0] = 28
	if (score.penalty(29, 0) != -2000000000 or score.penalty(24, 3) != -120 * 24 * (28 + 12) - 900):
		return false
	s.mp[0] = 60
	var value: int = 12000 * 185 / 256
	value = value * 128 / 256
	value = value * (800 + s.clone().roll() % 500) / 1000
	return score.species_scores()["earth_5"] == value - 900

func test_wait_and_direction() -> bool:
	var s: State = arena()
	s.units[1].pos = Vector2i(14, 5)
	var u: Unit = s.create(0, "water_3", Vector2i(6, 5))
	s.board.terrain[5][6] = 7
	activate(s, u)
	var cmd: Dictionary = CPU.choose(s, u.serial)
	return cmd.kind == "wait" and cmd.facing == 5 and A.apply(s, cmd).ok

func test_arrears_preview() -> bool:
	var s: State = arena()
	s.clock = 539
	s.mp[0] = 0
	s.create(0, "water_6", Vector2i(0, 0))
	s.board.terrain[0][0] = 7
	activate(s, s.units[0])
	var first: Dictionary = {"cmd":{"actor":0, "kind":"wait"}, "score":0, "original":0}
	var before: Array = snapshot(s)
	# This master's next turn is 28 minutes away. The hour removes the creature.
	var preview := s.clone()
	assert(A.wait(preview, 0).ok)
	T.advance(preview, 28, [])
	var reply: Dictionary = CPU.generate(preview, 0, [])[0]
	var gain: int = reply.score - reply.original
	var expected: int = CPU.discount(gain, 28) - CPU.discount(32000, 28)
	return gain > 0 and CPU.simulate(s, first) == expected and snapshot(s) == before

func test_large_area_reply() -> bool:
	var s := arena(Vector2i(32,32))
	for master: Unit in s.units:
		master.adjustment = 39
		master.pos += Vector2i(6,10)
		s.mp[master.side] = master.stat("max_mp")
	for i: int in 18:
		s.create(i%2,"earth_4" if i == 0 else "earth_1",Vector2i(12+i%6,13+i/6))
	for y: int in 10:
		s.board.terrain[y].fill(6)
	activate(s,s.units[0])
	s.units[2].wait = 5
	var start: int = Time.get_ticks_usec()
	var cmd: Dictionary = CPU.choose(s,0)
	var elapsed: int = Time.get_ticks_usec()-start
	print("CPU 32x32, area reply ",elapsed/1000.0," ms")
	return elapsed <= 300000 and A.apply(s,cmd).ok

func test_area_pruning() -> bool:
	var s := arena(Vector2i(32,32))
	var caster := s.create(0,"earth_4",Vector2i(8,8))
	var target := s.create(1,"earth_1",Vector2i(14,8))
	activate(s,caster)
	s.board.heights[8][8] = 4
	var scoring := Score.new(s,caster.serial)
	var centers: Array = scoring.area_targets()["skill_earth_4"]
	assert(centers.has(target.pos) and not centers.has(caster.pos))
	var all: Array[Dictionary] = A.legal_actions(s,caster.serial)
	for action: Dictionary in all:
		if action.kind == "cast" and action.dest == caster.pos and action.target == target.pos:
			return true
	return false

func test_area_pruning_matches_full_search() -> bool:
	var s := arena()
	var caster := s.create(0,"earth_4",Vector2i(5,5))
	s.create(1,"earth_1",Vector2i(7,5))
	s.create(1,"earth_1",Vector2i(8,5))
	s.create(0,"earth_1",Vector2i(6,5))
	activate(s,caster)
	var centers := Score.new(s,caster.serial).area_targets()
	var full := best_area_hits(s,caster,{})
	assert(not full.is_empty() and centers.has("skill_earth_4"))
	return best_area_hits(s,caster,centers)==full

func best_area_hits(s: State, caster: Unit, centers: Dictionary) -> Dictionary:
	var scoring := Score.new(s.clone(),caster.serial)
	var effect: Dictionary = B.spells.skill_earth_4
	var best := {}
	for cmd: Dictionary in A.legal_actions(s,caster.serial,{},false,centers):
		if cmd.kind!="cast" or cmd.id!=effect.id:
			continue
		scoring.u.pos = cmd.dest
		var value := scoring.effect_value(effect,cmd.target)+scoring.penalty(effect.mp,0)
		if value>0 and (not best.has(cmd.dest) or value>best[cmd.dest].value):
			best[cmd.dest] = {"value":value,"target":cmd.target}
	return best

func test_attack_after_zoc_entry() -> bool:
	var s: State = arena()
	var u: Unit = s.create(0, "earth_2", Vector2i(4, 4))
	var v: Unit = s.create(1, "earth_1", Vector2i(6, 4))
	v.hp = 1
	activate(s, u)
	var cmd: Dictionary = CPU.choose(s, u.serial)
	assert(cmd.kind == "attack" and cmd.target == v.pos and H.distance(cmd.dest, v.pos) == 1)
	return A.apply(s, cmd).ok and not v.alive()

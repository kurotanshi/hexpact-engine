extends "fixture.gd"

const Session = preload("../core/battle_session.gd")
const Replay = preload("../core/battle_replay.gd")

func test_replay_dismiss_then_summon() -> bool:
	var s := battle()
	s.create(0,"earth_1",Vector2i.ONE)
	activate(s,s.units[0])
	var session := Session.new(s)
	var recorder := Replay.new(session)
	var events: Array = session.advance().events
	assert(not recorder.submit({"kind":"dismiss","actor":0,"target":1}).ok)
	assert(recorder.data.steps.is_empty())
	var dismiss := recorder.submit({"kind":"dismiss","actor":0,"target":2})
	assert(dismiss.ok)
	events.append_array(dismiss.events)
	s.roll()
	var summon := recorder.submit({"kind":"summon","actor":0,"id":"earth_1","target":Vector2i.ONE})
	assert(summon.ok)
	events.append_array(summon.events)
	assert(recorder.data.steps[1].command.target == [1,1])
	var played := Replay.play(recorder.data)
	return played.ok and played.events == events and snapshot(played.state) == snapshot(s)

func test_replay_first_difference() -> bool:
	var session := Session.new(battle())
	var recorder := Replay.new(session)
	for i: int in 2:
		var turn := session.advance()
		assert(recorder.submit({"actor":turn.actor, "kind":"wait"}).ok)
	var data := recorder.data
	for key: String in ["version","rules_version","seed"]:
		var bad := data.duplicate(true)
		bad[key] += 1
		assert(Replay.play(bad).step == 0)
		bad[key] = false
		assert(Replay.play(bad).step == 0)
	var corrupt := data.duplicate(true)
	corrupt.initial.board.terrain = []
	assert(Replay.play(corrupt).step == 0)
	for key: String in ["clock","rng"]:
		var bad := data.duplicate(true)
		bad.steps[1][key] += 1
		var result := Replay.play(bad)
		assert(not result.ok and result.step == 2 and result.expected != result.actual)
	for change: Dictionary in [{"actor":99},{"kind":"unknown"},{"kind":{}},{"dest":[0]},
			{"dest":[4294967296,1]},{"dest":[0.5,1]}]:
		var bad := data.duplicate(true)
		bad.steps[0].command.merge(change,true)
		assert(Replay.play(bad).step == 1)
	return Replay.play(data).ok

func test_replay_hash() -> bool:
	var s := battle()
	activate(s,s.units[0])
	var session := Session.new(s)
	var original := Replay.state_hash(session)
	var owners := s.board.owners
	owners.erase(Vector2i(3,1))
	owners[Vector2i(3,1)] = 1
	assert(Replay.state_hash(session) == original)
	owners[Vector2i(3,1)] = 0
	assert(Replay.state_hash(session) != original)
	owners[Vector2i(3,1)] = 1
	s.units[1].wait += 1
	assert(Replay.state_hash(session) != original)
	s.units[1].wait -= 1
	session.advance()
	return Replay.state_hash(session) != original

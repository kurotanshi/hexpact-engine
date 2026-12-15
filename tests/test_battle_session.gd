extends "fixture.gd"

const Replay = preload("../core/battle_replay.gd")
const Session = preload("../core/battle_session.gd")

func compare(session: Session, cmd: Dictionary) -> Dictionary:
	var before := snapshot(session.state)
	var actor := session.actor
	var first := session.preview(cmd)
	var second := session.preview(cmd)
	assert(first.result == second.result and snapshot(first.state) == snapshot(second.state))
	assert(snapshot(session.state) == before and session.actor == actor)
	var result := session.submit(cmd)
	assert(result == first.result and snapshot(session.state) == snapshot(first.state))
	return result

func test_session_turn_and_dismissals() -> bool:
	var s := battle()
	s.create(0,"earth_1",Vector2i.ONE)
	s.create(0,"sky_1",Vector2i.ZERO)
	activate(s,s.units[0])
	var session := Session.new(s)
	assert(not session.submit({"actor":0,"kind":"wait"}).ok)
	var before := snapshot(s)
	assert(session.advance().actor==0)
	for bad: Dictionary in [{"actor":1,"kind":"wait"},{"actor":0,"kind":false},
			{"actor":0,"kind":"dismiss"},{"actor":0,"kind":"dismiss","target":1},
			{"actor":0,"kind":"move","dest":Vector2i(-1,0)}]:
		assert(not compare(session,bad).ok and snapshot(s)==before)
	for target: int in [2,3]:
		assert(compare(session,{"actor":0,"kind":"dismiss","target":target}).ok)
		assert(session.advance()=={"actor":0,"events":[]})
		assert(s.clock==before[0] and s.mp==before[6] and s.created==before[5])
	assert(compare(session,{"actor":0,"kind":"summon","id":"earth_1","target":Vector2i.ONE}).ok)
	return session.actor==null and s.mp[0]<60 and s.units[0].wait>0

func test_preview_friendly_fire_and_poison() -> bool:
	var s := battle()
	var u := s.create(0,"earth_4",Vector2i(2,1))
	var ally := s.create(0,"earth_1",Vector2i.ONE)
	s.units[1].pos = Vector2i(1,2)
	activate(s,u)
	var session := Session.new(s)
	session.advance()
	var result := compare(session,{"actor":u.serial,"kind":"cast","id":u.skills[0],"target":Vector2i(2,2)})
	assert(result.ok and ally.hp<10 and s.units[1].hp<10 and u.wait>0)
	var hits: Array = result.events.filter(func(e: Dictionary) -> bool: return e.type=="hp" and e.unit==u.serial)
	return hits.size()==2 and hits[1].hp==u.hp

func test_preview_capture_level_and_end() -> bool:
	var s := battle()
	var u := s.create(0,"earth_1",Vector2i.ONE)
	u.sat = 99
	s.units[1].pos = Vector2i(4,1)
	s.units[1].hp = 1
	activate(s,u)
	var session := Session.new(s)
	session.advance()
	var result := compare(session,{"actor":u.serial,"kind":"attack","target":Vector2i(4,1),"dest":Vector2i(3,1),"facing":0})
	assert(result.ok and u.level==2 and u.facing==0 and s.board.owners[u.pos]==0 and s.winner==0)
	assert(session.advance()=={"actor":-1,"events":[]})
	assert(not session.submit({"actor":0,"kind":"wait"}).ok)
	return Session.new(State.new()).advance().actor==-1

func test_commit_events_are_detached() -> bool:
	var s := battle()
	var u := s.create(0,"earth_1",Vector2i.ONE)
	s.units[1].pos = Vector2i(4,1)
	activate(s,u)
	var session := Session.new(s)
	session.advance()
	var cmd := {"actor":u.serial,"kind":"attack","target":Vector2i(4,1),"dest":Vector2i(3,1)}
	var expected := session.preview(cmd)
	var partial := session.commit(cmd)
	assert(partial.ok)
	partial.events[0].path.clear()
	partial.events.back().target = Vector2i.ZERO
	assert(session.resolve()==expected.result)
	assert(snapshot(s)==snapshot(expected.state))
	return true

func test_cleared_commit_still_resolves() -> bool:
	var s := battle()
	activate(s,s.units[0])
	var session := Session.new(s)
	session.advance()
	var cmd := {"actor":0,"kind":"summon","id":"earth_1","dest":Vector2i.ONE,"target":Vector2i(2,1)}
	var expected := session.preview(cmd)
	var partial := session.commit(cmd)
	assert(partial.ok)
	partial.events.clear()
	assert(session.resolve()==expected.result)
	return snapshot(s)==snapshot(expected.state)

func test_pending_rejects_operations() -> bool:
	var s := battle()
	activate(s,s.units[0])
	var session := Session.new(s)
	session.advance()
	var cmd := {"actor":0,"kind":"wait"}
	assert(session.commit(cmd).ok)
	var before := snapshot(s)
	var blocked := {"ok":false,"reason":"pending_resolution","events":[]}
	assert(session.advance()==blocked)
	assert(session.commit(cmd)==blocked and session.submit(cmd)==blocked)
	assert(session.preview(cmd)=={"state":null,"result":blocked})
	assert(snapshot(s)==before)
	assert(Replay.Snapshot.encode(s).is_empty() and Replay.Snapshot.encode(s.clone()).is_empty())
	assert(Replay.state_hash(session).is_empty())
	var invalid := Replay.new(session)
	assert(invalid.data.is_empty() and not invalid.submit(cmd).ok)
	assert(not A.apply(s,cmd).ok and not Session.new(s).advance().ok)
	assert(session.resolve().ok and not session.resolve().ok)
	assert(not Replay.Snapshot.encode(s).is_empty() and not Replay.state_hash(session).is_empty())
	return true

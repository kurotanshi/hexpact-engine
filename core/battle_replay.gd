extends RefCounted

const B = preload("balance.gd")
const Session = preload("battle_session.gd")
const Snapshot = preload("battle_save.gd")
const VERSION := 1
const RULES_VERSION := 1

var session: Session
var data: Dictionary

# Start before the first advance. The caller still selects each command.
func _init(battle: Session) -> void:
	session = battle
	if battle.state.pending_resolution:
		data = {}
		return
	data = {"balance_hash":B.fingerprint(), "version":VERSION, "rules_version":RULES_VERSION, "seed":battle.state.rng,
		"initial":Snapshot.encode(battle.state), "steps":[]}

static func state_hash(battle: Session) -> String:
	var snapshot := Snapshot.encode(battle.state)
	if snapshot.is_empty():
		return ""
	# An active actor distinguishes waiting for a command from awaiting advance.
	snapshot.actor = battle.actor.serial if battle.actor != null else -1
	# #91: the CPU's cast streak is not part of the rules.
	for row: Dictionary in snapshot.units:
		row.erase("streak")
	snapshot.board.owners.sort_custom(func(a: Array, b: Array) -> bool:
		return a[1] < b[1] or (a[1] == b[1] and a[0] < b[0]))
	return JSON.stringify(snapshot, "", true).sha256_text()

func submit(command: Dictionary) -> Dictionary:
	if data.is_empty():
		return {"ok":false,"reason":"invalid_initial_state","events":[]}
	var clock := session.state.clock
	var rng := session.state.rng
	var result := session.submit(command)
	if result.ok:
		var cmd := command.duplicate()
		for key: String in ["dest", "target"]:
			if cmd.get(key) is Vector2i:
				cmd[key] = [cmd[key].x, cmd[key].y]
		data.steps.append({"clock":clock, "rng":rng, "command":cmd, "hash":state_hash(session)})
	return result

static func failure(step: int, expected: Variant, actual: Variant) -> Dictionary:
	return {"ok":false, "step":step, "expected":expected, "actual":actual}

static func matches_number(value: Variant, expected: int) -> bool:
	return (value is int or value is float) and value == expected

# Step zero denotes a bad header. Playback owns its state even on failure.
static func play(record: Variant) -> Dictionary:
	if not record is Dictionary or not record.get("initial") is Dictionary or not record.get("steps") is Array:
		return failure(0, "replay", "invalid header")
	if not matches_number(record.get("version"), VERSION) or not matches_number(record.get("rules_version"), RULES_VERSION):
		return failure(0, [VERSION, RULES_VERSION], [record.get("version"), record.get("rules_version")])
	if record.has("balance_hash") and (not record.balance_hash is String or record.balance_hash != B.fingerprint()):
		return failure(0, "matching balance_hash", "different balance version")
	var state := Snapshot.decode(record.initial)
	if state == null or not matches_number(record.get("seed"), state.rng):
		return failure(0, "initial state matching seed", "invalid snapshot")
	var battle := Session.new(state)
	var events: Array = []
	for i: int in record.steps.size():
		var row: Variant = record.steps[i]
		if not row is Dictionary or not row.get("command") is Dictionary:
			return failure(i+1, "command", row)
		var step: Dictionary = B.integers(row.duplicate(true))
		var cmd: Dictionary = step.command
		if not Snapshot.between(step.get("rng"),0,0xffffffff):
			return failure(i+1, "uint32", step.get("rng"))
		if battle.actor == null:
			events.append_array(battle.advance().events)
		var actor: int = battle.actor.serial if battle.actor != null else -1
		if actor < 0 or [actor, state.clock] != [cmd.get("actor"), step.get("clock")]:
			return failure(i+1, [actor, state.clock], [cmd.get("actor"), step.get("clock")])
		if not cmd.get("kind") is String:
			return failure(i+1, "command kind", cmd.get("kind"))
		for key: String in ["dest", "target"]:
			var p: Variant = cmd.get(key)
			if p == null or (key == "target" and cmd.kind == "dismiss" and p is int):
				continue
			if not Snapshot.point(p,state.board.size):
				return failure(i+1, "board position", p)
			cmd[key] = Vector2i(p[0], p[1])
		# D-11: search consumed RNG before submitting this command.
		state.rng = step.rng
		var result := battle.submit(cmd)
		if not result.ok:
			return failure(i+1, "legal command", cmd)
		var actual := state_hash(battle)
		if not step.get("hash") is String or actual != step.hash:
			return failure(i+1, step.get("hash"), actual)
		events.append_array(result.events)
	return {"ok":true, "state":state, "events":events}

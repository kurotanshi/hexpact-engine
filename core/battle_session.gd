extends RefCounted

const State = preload("battle_state.gd")
const Unit = preload("unit.gd")
const Timeline = preload("timeline.gd")
const Actions = preload("actions.gd")

var state: State
var actor: Unit
var _pending: Array = []

func _init(initial: State) -> void:
	state = initial

# A ready actor costs zero time, including after a free dismissal or pause.
func advance() -> Dictionary:
	if not _pending.is_empty():
		return {"actor":-1,"events":[]}
	var events: Array = []
	actor = Timeline.advance_to_turn(state,events)
	return {"actor":actor.serial if actor else -1,"events":events}

func submit(cmd: Dictionary) -> Dictionary:
	var result := commit(cmd)
	if result.ok:
		resolve()
	return result

# Dismissals complete immediately. Turn actions pause after movement and facing.
func commit(cmd: Dictionary) -> Dictionary:
	if not actor or not cmd.get("kind") is String or not cmd.get("actor") is int or cmd.actor != actor.serial:
		return {"ok":false,"events":[]}
	if cmd.get("kind") == "dismiss":
		if not cmd.get("target") is int:
			return {"ok":false,"events":[]}
		return Actions.dismiss(state,actor.serial,cmd.target)
	var result := Actions.commit(state,cmd)
	if result.ok:
		_pending = result.events
		actor = null
	return result

func resolve() -> void:
	if not _pending.is_empty():
		Actions.resolve(state,_pending)
		_pending = []

func preview(cmd: Dictionary) -> Dictionary:
	var simulation: RefCounted = get_script().new(state.clone())
	if actor:
		simulation.actor = simulation.state.units[actor.serial]
	return {"state":simulation.state,"result":simulation.submit(cmd)}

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
	if state.pending_resolution:
		return _blocked()
	var events: Array = []
	actor = Timeline.advance_to_turn(state,events)
	return {"actor":actor.serial if actor else -1,"events":events}

func submit(cmd: Dictionary) -> Dictionary:
	return _execute(cmd,false)

func _blocked() -> Dictionary:
	return {"ok":false,"reason":"pending_resolution","events":[]}

# Dismissals complete immediately. Turn actions pause after movement and facing.
func commit(cmd: Dictionary) -> Dictionary:
	return _execute(cmd,true)

func _execute(cmd: Dictionary, split: bool) -> Dictionary:
	if state.pending_resolution:
		return _blocked()
	if not actor or not cmd.get("kind") is String or not cmd.get("actor") is int or cmd.actor != actor.serial:
		return {"ok":false,"events":[]}
	if cmd.get("kind") == "dismiss":
		if not cmd.get("target") is int:
			return {"ok":false,"events":[]}
		return Actions.dismiss(state,actor.serial,cmd.target)
	var result := Actions._commit(state,cmd) if split else Actions.apply(state,cmd)
	if result.ok:
		actor = null
		if split:
			state.pending_resolution = true
			_pending = result.events
			return result.duplicate(true)
	return result

func resolve() -> Dictionary:
	if _pending.is_empty():
		return {"ok":false,"reason":"no_pending_resolution","events":[]}
	var events := _pending
	Actions._resolve(state,events)
	_pending = []
	state.pending_resolution = false
	return {"ok":true,"events":events}

func preview(cmd: Dictionary) -> Dictionary:
	if state.pending_resolution:
		return {"state":null,"result":_blocked()}
	var simulation: RefCounted = get_script().new(state.clone())
	if actor:
		simulation.actor = simulation.state.units[actor.serial]
	return {"state":simulation.state,"result":simulation.submit(cmd)}

extends RefCounted

const CPU = preload("res://core/ai/cpu.gd")

# Workers own a snapshot. Only the active decision may publish RNG and a command.
class Decision:
	var snapshot: PactBattle
	var command: Dictionary
	var task: int

	func _init(source: PactBattle, serial: int) -> void:
		snapshot = source.clone()
		task = WorkerThreadPool.add_task(search.bind(serial))

	func search(serial: int) -> void:
		command = CPU.choose(snapshot,serial)

var pending: Array[Decision] = []
var active: Decision
var delay: float

func start(state: PactBattle, serial: int, wait: float) -> void:
	delay = wait
	active = Decision.new(state,serial)
	pending.append(active)

func cancel() -> void:
	active = null

func finish() -> void:
	for job: Decision in pending:
		WorkerThreadPool.wait_for_task_completion(job.task)
	pending.clear()
	active = null

func poll(delta: float) -> Decision:
	if pending.is_empty():
		return null
	delay -= delta
	for i: int in range(pending.size()-1,-1,-1):
		var job := pending[i]
		if (job==active and delay>0) or not WorkerThreadPool.is_task_completed(job.task):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		pending.remove_at(i)
		if job!=active:
			continue
		active = null
		return job
	return null

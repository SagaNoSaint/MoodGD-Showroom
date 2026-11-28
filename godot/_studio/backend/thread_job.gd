class_name ThreadJob
extends RefCounted

static var _active: Dictionary = {}
static var history: PackedStringArray = []

static func run(tree: SceneTree, job: Callable, label: String = "job") -> Variant:
	history.append(label)
	if history.size() > 64:
		history = history.slice(history.size() - 64)
	if tree == null:
		return job.call()
	var box := {"done": false, "result": null}
	var task := WorkerThreadPool.add_task(func() -> void:
		box["result"] = job.call()
		box["done"] = true
	, false, label)
	_active[task] = label
	while _active.has(task) and not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
	if _active.has(task):
		WorkerThreadPool.wait_for_task_completion(task)
		_active.erase(task)
	if not bool(box["done"]):
		return {"ok": false, "error": "The background step '%s' stopped with an error." % label}
	return box["result"]

static func busy() -> bool:
	return not _active.is_empty()

static func wait_all() -> void:
	for task: Variant in _active.keys():
		WorkerThreadPool.wait_for_task_completion(int(task))
	_active.clear()

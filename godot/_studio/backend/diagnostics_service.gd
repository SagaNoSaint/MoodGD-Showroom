class_name DiagnosticsService
extends RefCounted

signal diagnostics_changed()
signal event_logged(entry: Dictionary)
signal signal_event_logged(entry: Dictionary)

const MAX_ENTRIES := 400
const MAX_SIGNAL_EVENTS := 250

var _entries: Array[Dictionary] = []
var _signal_events: Array[Dictionary] = []
var _last_validation: Dictionary = {}

func clear_all() -> void:
	_entries.clear()
	_signal_events.clear()
	diagnostics_changed.emit()

func clear_signals() -> void:
	_signal_events.clear()
	diagnostics_changed.emit()

func log_event(level: String, category: String, message: String, source: String = "", details: Dictionary = {}) -> Dictionary:
	var item := {
		"timestamp": StudioContracts.now_iso(),
		"level": level,
		"category": category,
		"message": message,
		"source": source,
		"details": details.duplicate(true),
	}
	_entries.append(item)
	if _entries.size() > MAX_ENTRIES:
		_entries = _entries.slice(_entries.size() - MAX_ENTRIES)
	event_logged.emit(item)
	diagnostics_changed.emit()
	return item

func log_error(category: String, message: String, source: String = "", details: Dictionary = {}) -> Dictionary:
	return log_event("error", category, message, source, details)

func log_warning(category: String, message: String, source: String = "", details: Dictionary = {}) -> Dictionary:
	return log_event("warning", category, message, source, details)

func log_info(category: String, message: String, source: String = "", details: Dictionary = {}) -> Dictionary:
	return log_event("info", category, message, source, details)

func record_signal_event(node_path: String, signal_name: String, args: Array) -> Dictionary:
	var serialized_args: Array = []
	for a: Variant in args:
		serialized_args.append(StudioContracts.variant_to_json(a))
	var ev := {
		"timestamp": StudioContracts.now_iso(),
		"node_path": node_path,
		"signal": signal_name,
		"args": serialized_args,
	}
	_signal_events.append(ev)
	if _signal_events.size() > MAX_SIGNAL_EVENTS:
		_signal_events = _signal_events.slice(_signal_events.size() - MAX_SIGNAL_EVENTS)
	signal_event_logged.emit(ev)
	diagnostics_changed.emit()
	return ev

func set_last_validation(report: Dictionary) -> void:
	_last_validation = report.duplicate(true)
	diagnostics_changed.emit()

func get_last_validation() -> Dictionary:
	return _last_validation.duplicate(true)

func ingest_engine_log(log_text: String, source: String = "worker") -> void:
	for raw_line: String in log_text.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty():
			continue
		var low := line.to_lower()
		if low.contains("shader") and (low.contains("error") or low.contains("failed")):
			log_error("shader", line, source)
		elif low.contains("script error") or low.contains("parse error") or low.contains("gdscript"):
			if low.contains("error") or low.contains("failed") or low.contains("invalid"):
				log_error("script", line, source)
		elif low.contains("error:"):
			log_error("resource", line, source)
		elif low.contains("warning:"):
			log_warning("resource", line, source)

func get_snapshot() -> Dictionary:
	var script_errors: Array[Dictionary] = []
	var shader_errors: Array[Dictionary] = []
	var resource_warnings: Array[Dictionary] = []
	var other_errors: Array[Dictionary] = []
	for e: Dictionary in _entries:
		var lvl := str(e.get("level", "info"))
		var cat := str(e.get("category", ""))
		if lvl == "error":
			if cat == "script":
				script_errors.append(e)
			elif cat == "shader":
				shader_errors.append(e)
			else:
				other_errors.append(e)
		elif lvl == "warning":
			resource_warnings.append(e)
	return {
		"entries": _entries.duplicate(true),
		"script_errors": script_errors,
		"shader_errors": shader_errors,
		"resource_warnings": resource_warnings,
		"other_errors": other_errors,
		"error_count": script_errors.size() + shader_errors.size() + other_errors.size(),
		"warning_count": resource_warnings.size(),
		"signal_events": _signal_events.duplicate(true),
		"validation": _last_validation.duplicate(true),
	}

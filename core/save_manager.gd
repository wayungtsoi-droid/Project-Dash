class_name SaveManager
extends RefCounted

## Single readable JSON save manager with schema_version validation,
## per-turn snapshots, and SHA-256 checksum verification.

const CURRENT_SCHEMA_VERSION: int = 1

var _snapshots: Dictionary = {}  # turn_index (int) -> serialized save string


static func canonical_json(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			if v == floor(v):
				return str(int(v))
			return JSON.stringify(v)
		TYPE_STRING:
			return JSON.stringify(v)
		TYPE_ARRAY:
			var arr: Array = v as Array
			var parts: PackedStringArray = PackedStringArray()
			for item in arr:
				parts.append(canonical_json(item))
			return "[" + ",".join(parts) + "]"
		TYPE_DICTIONARY:
			var d: Dictionary = v as Dictionary
			var keys: Array = d.keys()
			keys.sort()
			var parts: PackedStringArray = PackedStringArray()
			for k in keys:
				parts.append(JSON.stringify(str(k)) + ":" + canonical_json(d[k]))
			return "{" + ",".join(parts) + "}"
		_:
			return JSON.stringify(v)


static func compute_checksum(payload_json: String) -> String:
	return payload_json.sha256_text()


func build_envelope(state: Dictionary) -> Dictionary:
	var payload_json: String = canonical_json(state)
	return {
		"schema_version": CURRENT_SCHEMA_VERSION,
		"checksum": compute_checksum(payload_json),
		"state": state.duplicate(true),
	}


func save_to_file(path: String, state: Dictionary) -> Dictionary:
	var envelope: Dictionary = build_envelope(state)
	var text: String = JSON.stringify(envelope, "\t")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "reason": "open_write_failed"}
	f.store_string(text)
	f.close()
	return {"ok": true, "checksum": str(envelope["checksum"])}


func load_from_file(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "open_read_failed"}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid_json"}
	var envelope: Dictionary = parsed as Dictionary
	var ver: int = int(envelope.get("schema_version", -1))
	if ver != CURRENT_SCHEMA_VERSION:
		return {"ok": false, "reason": "schema_version_mismatch", "found": ver}
	var expected_sum: String = str(envelope.get("checksum", ""))
	var state: Dictionary = envelope.get("state", {})
	var actual_sum: String = compute_checksum(canonical_json(state))
	if expected_sum != actual_sum:
		return {"ok": false, "reason": "checksum_mismatch"}
	return {"ok": true, "state": state}


func record_turn_snapshot(turn_index: int, state: Dictionary) -> void:
	_snapshots[turn_index] = JSON.stringify(build_envelope(state))


func restore_turn_snapshot(turn_index: int) -> Dictionary:
	if not _snapshots.has(turn_index):
		return {"ok": false, "reason": "snapshot_not_found"}
	var envelope: Variant = JSON.parse_string(str(_snapshots[turn_index]))
	if typeof(envelope) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "snapshot_corrupt"}
	var env: Dictionary = envelope as Dictionary
	return {"ok": true, "state": env.get("state", {})}

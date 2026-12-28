class_name DeterministicRng
extends RefCounted

## Deterministic 64-bit SplitMix64 RNG with isolated named sub-streams (doc / bombing / threshold).
## UI operations must never draw from core streams; same master_seed reproduces identical sequences.

const STREAM_NAMES: Array[String] = ["doc", "bombing", "threshold"]

var master_seed: int = 0
var _states: Dictionary = {}


func _init(seed_val: int = 0) -> void:
	reset(seed_val)


func reset(seed_val: int) -> void:
	master_seed = seed_val
	_states.clear()
	for i in range(STREAM_NAMES.size()):
		var name: String = STREAM_NAMES[i]
		# Derive independent 64-bit state per stream from master_seed and stream index.
		var derived: int = _splitmix64(seed_val + (i + 1) * -7046029254386353131)
		_states[name] = derived


func _splitmix64(x: int) -> int:
	# Note: GDScript int is signed 64-bit two's complement; arithmetic wraps on overflow in release/debug.
	var z: int = x + -7046029254386353131
	z = (z ^ ((z >> 30) & 0x3FFFFFFFF)) * -4658895280553007687
	z = (z ^ ((z >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685
	z = z ^ ((z >> 31) & 0x1FFFFFFFF)
	return z


func next_int64(stream: String) -> int:
	if not _states.has(stream):
		_states[stream] = _splitmix64(master_seed + stream.hash())
	var state: int = int(_states[stream]) + -7046029254386353131
	_states[stream] = state
	return _splitmix64(state)


func next_nonneg_int(stream: String) -> int:
	return next_int64(stream) & 0x7FFFFFFFFFFFFFFF


func next_range(stream: String, min_inclusive: int, max_inclusive: int) -> int:
	if max_inclusive <= min_inclusive:
		return min_inclusive
	var span: int = (max_inclusive - min_inclusive) + 1
	return min_inclusive + (next_nonneg_int(stream) % span)


func pick_index(stream: String, array_size: int) -> int:
	if array_size <= 0:
		return -1
	return next_nonneg_int(stream) % array_size


func to_dict() -> Dictionary:
	var str_states: Dictionary = {}
	for k in _states.keys():
		str_states[str(k)] = str(_states[k])
	return {
		"master_seed": str(master_seed),
		"states": str_states,
	}


func from_dict(data: Dictionary) -> void:
	master_seed = int(data.get("master_seed", "0"))
	_states.clear()
	var saved_states: Dictionary = data.get("states", {})
	for k in saved_states.keys():
		_states[str(k)] = int(saved_states[k])

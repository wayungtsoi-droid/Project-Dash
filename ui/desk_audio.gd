class_name DeskAudio
extends Node

## Procedural placeholder audio synthesizer for S3.7 desk experience.
## ZERO external audio assets. Completely safe in headless mode and supports mute toggle.

var muted: bool = false
var _players: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 37001
	_register("stamp", _make_thud(1500, 0.20, 0.004, 115.0))
	_register("ping", _make_ping(1400))
	_register("scratch", _make_noise(1200, 0.35, 68.0))
	_register("brass_click", _make_click(650, 0.42, 85.0))
	_register("typewriter", _make_click(420, 0.65, 72.0))
	_register("table_slam", _make_thud(2200, 0.14, 0.008, 120.0))
	_register("telegraph", _make_telegraph(2400))
	_register("phone_ring", _make_phone_ring(4600))
	_register("bribe_drop", _make_thud(1000, 0.28, 0.006, 80.0))
	_register("frontline_call", _make_frontline_call(5200))


func _register(sfx_name: String, stream: AudioStreamWAV) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = -8.0
	add_child(p)
	_players[sfx_name] = p


func set_muted(value: bool) -> void:
	muted = value


func toggle_muted() -> bool:
	muted = not muted
	return muted


func _can_play() -> bool:
	return (not muted) and DisplayServer.get_name() != "headless"


func play_sfx(sfx_name: String, pitch_scale: float = 1.0, volume_offset_db: float = 0.0) -> void:
	if not _can_play():
		return
	if not _players.has(sfx_name):
		return
	var p: AudioStreamPlayer = _players[sfx_name] as AudioStreamPlayer
	p.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
	p.volume_db = -8.0 + volume_offset_db
	p.play()


func play_stamp_thud() -> void:
	play_sfx("stamp", _rng.randf_range(0.94, 1.06), 1.0)


func play_hitstop_ping() -> void:
	play_sfx("ping", 1.0, 0.0)


func play_pen_scratch() -> void:
	play_sfx("scratch", _rng.randf_range(0.92, 1.12), -2.0)


func play_brass_click() -> void:
	play_sfx("brass_click", _rng.randf_range(0.96, 1.08), -1.0)


func play_typewriter_tick(pitch_mult: float = 1.0) -> void:
	play_sfx("typewriter", pitch_mult * _rng.randf_range(0.93, 1.07), -6.0)


func play_table_slam() -> void:
	play_sfx("table_slam", _rng.randf_range(0.88, 0.98), 2.5)


func play_telegraph_click() -> void:
	play_sfx("telegraph", 1.0, -3.0)


func play_phone_ring() -> void:
	play_sfx("phone_ring", 1.0, -1.0)


func play_bribe_drop() -> void:
	play_sfx("bribe_drop", 0.92, -1.5)


func play_frontline_call() -> void:
	play_sfx("frontline_call", 1.0, -2.5)


func _build_wav(samples: PackedByteArray, mix_rate: int = 11025) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = mix_rate
	stream.data = samples
	return stream


func _make_thud(count: int, freq: float, decay: float, amp: float) -> AudioStreamWAV:
	var samples := PackedByteArray()
	samples.resize(count)
	for i in range(count):
		var env: float = exp(-float(i) * decay)
		var f: float = freq * (0.45 + 0.55 * env)
		var s: float = (sin(float(i) * f) + 0.25 * _rng.randf_range(-1.0, 1.0) * env) * env
		samples[i] = clampi(int(s * amp), -127, 127)
	return _build_wav(samples)


func _make_ping(count: int) -> AudioStreamWAV:
	var samples := PackedByteArray()
	samples.resize(count)
	for i in range(count):
		var t: float = float(i) / float(count)
		var env: float = (1.0 - t) * (1.0 - t)
		var s: float = (sin(float(i) * 0.78) * 0.65 + sin(float(i) * 1.56) * 0.25) * env
		if i < 180:
			s += _rng.randf_range(-0.35, 0.35) * (1.0 - float(i) / 180.0)
		samples[i] = clampi(int(s * 90.0), -127, 127)
	return _build_wav(samples)


func _make_noise(count: int, rough: float, amp: float) -> AudioStreamWAV:
	var samples := PackedByteArray()
	samples.resize(count)
	var prev: float = 0.0
	for i in range(count):
		var env: float = sin(PI * float(i) / float(count))
		var n: float = _rng.randf_range(-1.0, 1.0)
		prev = prev * (1.0 - rough) + n * rough
		samples[i] = clampi(int(prev * env * amp), -127, 127)
	return _build_wav(samples)


func _make_click(count: int, freq: float, amp: float) -> AudioStreamWAV:
	var samples := PackedByteArray()
	samples.resize(count)
	for i in range(count):
		var env: float = pow(1.0 - float(i) / float(count), 3.0)
		var s: float = (sin(float(i) * freq) * 0.5 + _rng.randf_range(-0.5, 0.5)) * env
		samples[i] = clampi(int(s * amp), -127, 127)
	return _build_wav(samples)


func _make_telegraph(count: int) -> AudioStreamWAV:
	var samples := PackedByteArray()
	samples.resize(count)
	for i in range(count):
		var gate: float = 1.0 if ((i / 280) % 2 == 0) else 0.15
		var local: float = float(i % 280) / 280.0
		var env: float = (1.0 - local) * gate
		var s: float = (sin(float(i) * 0.92) * 0.6 + _rng.randf_range(-0.4, 0.4)) * env
		samples[i] = clampi(int(s * 76.0), -127, 127)
	return _build_wav(samples)


func _make_phone_ring(count: int) -> AudioStreamWAV:
	var samples := PackedByteArray()
	samples.resize(count)
	for i in range(count):
		var trill: float = 0.55 + 0.45 * sin(float(i) * 0.085)
		var env: float = 1.0 - float(i) / float(count) * 0.35
		var s: float = (sin(float(i) * 0.68) * 0.55 + sin(float(i) * 1.12) * 0.45) * trill * env
		samples[i] = clampi(int(s * 84.0), -127, 127)
	return _build_wav(samples)


func _make_frontline_call(count: int) -> AudioStreamWAV:
	## Radio static crackle + muffled distant artillery thump
	var samples := PackedByteArray()
	samples.resize(count)
	for i in range(count):
		var t: float = float(i) / float(count)
		var env: float = sin(PI * t)
		var crackle: float = _rng.randf_range(-0.35, 0.35) if (i % 7 < 2) else _rng.randf_range(-0.10, 0.10)
		var rumble_env: float = exp(-float(i % 2100) * 0.0028)
		var rumble: float = sin(float(i) * 0.045) * rumble_env * 0.65
		var s: float = (crackle + rumble) * env
		samples[i] = clampi(int(s * 82.0), -127, 127)
	return _build_wav(samples)

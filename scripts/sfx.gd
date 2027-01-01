class_name Sfx
extends Node
## All sounds are synthesised at start-up, so the project ships no audio files.

const RATE := 22050

var _bank := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _engines: Array[AudioStreamPlayer] = []


func _ready() -> void:
	_bank = {
		"clang": _make(0.7, func(t: float) -> float:
			var s := 0.0
			for f: float in [523.0, 1187.0, 1873.0, 2741.0]:
				s += sin(TAU * f * t) * exp(-t * (4.0 + f * 0.003))
			return s * 0.3 + _noise() * exp(-t * 60.0) * 0.6),
		"thud": _make(0.3, func(t: float) -> float:
			return sin(TAU * (70.0 * t - 60.0 * t * t)) * exp(-t * 14.0) + _noise() * exp(-t * 50.0) * 0.3),
		"crunch": _make(0.4, func(t: float) -> float:
			return _noise() * exp(-t * 11.0) * (0.55 + 0.45 * signf(sin(TAU * 43.0 * t))) * 0.8),
		"wreck": _make(1.2, func(t: float) -> float:
			return sin(TAU * (190.0 * t - 65.0 * t * t)) * exp(-t * 2.5) * 0.5 + _noise() * exp(-t * 5.0) * 0.5),
		"boing": _make(0.45, func(t: float) -> float:
			return sin(TAU * (240.0 * t + 14.0 * sin(TAU * 11.0 * t))) * exp(-t * 7.0) * 0.8),
		"tick": _make(0.12, func(t: float) -> float: return sin(TAU * 660.0 * t) * exp(-t * 25.0) * 0.6),
		"horn": _make(0.7, func(t: float) -> float:
			var f := 392.0 if t < 0.16 else 523.0
			return (sin(TAU * f * t) + 0.5 * sin(TAU * f * 2.0 * t) + 0.3 * sin(TAU * f * 3.0 * t)) * 0.35 * minf(1.0, (0.7 - t) * 5.0)),
		"jump": _make(0.3, func(t: float) -> float:
			return sin(TAU * (180.0 * t + 700.0 * t * t)) * exp(-t * 9.0) * 0.7),
		"pickup": _make(0.35, func(t: float) -> float:
			var f := 784.0 if t < 0.09 else 1175.0
			return (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * exp(-t * 8.0) * 0.6),
		"guard": _make(0.14, func(t: float) -> float: return _noise() * sin(PI * t / 0.14) * 0.35),
		# Steel on concrete.
		"scrape": _make(0.22, func(t: float) -> float:
			return (_noise() * 0.5 + sin(TAU * 2100.0 * t + 3.0 * sin(TAU * 90.0 * t)) * 0.25) * sin(PI * t / 0.22)),
		"zap": _make(0.18, func(t: float) -> float: return _noise() * (0.35 if fmod(t, 0.03) < 0.012 else 0.05) * exp(-t * 9.0)),
		"parry": _make(0.9, func(t: float) -> float:
			return (sin(TAU * 1568.0 * t) + 0.6 * sin(TAU * 2349.0 * t) + 0.3 * sin(TAU * 3951.0 * t)) * exp(-t * 5.0) * 0.45),
		# Two quick rising notes: block back, now.
		"alert": _make(0.24, func(t: float) -> float:
			var f := 880.0 if t < 0.08 else 1320.0
			return signf(sin(TAU * f * t)) * 0.3 * minf(1.0, (0.24 - t) * 12.0)),
		"cheer": _make_cheer(),
	}
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	# Exactly 0.5 s of whole cycles, so the loop is seamless.
	var hum := _make(0.5, func(t: float) -> float:
		return sin(TAU * 60.0 * t) * 0.4 + sin(TAU * 120.0 * t) * 0.25 + sin(TAU * 242.0 * t) * 0.12)
	hum.loop_mode = AudioStreamWAV.LOOP_FORWARD
	hum.loop_end = RATE / 2
	for i in 2:
		var e := AudioStreamPlayer.new()
		e.stream = hum
		e.volume_db = -80.0
		add_child(e)
		_engines.append(e)


func play(sound: String, _at := Vector2.INF, power := 1.0) -> void:
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _bank[sound]
	p.volume_db = linear_to_db(clampf(0.25 + power * 0.6, 0.05, 0.9)) - 4.0
	p.pitch_scale = 1.0 if sound in ["tick", "horn"] else randf_range(0.9, 1.1)
	p.play()


## speed < 0 silences the engine.
func engine(i: int, speed: float) -> void:
	var e := _engines[i]
	if speed < 0.0:
		e.stop()
		return
	if not e.playing:
		e.play()
	e.pitch_scale = 0.7 + speed * 0.07
	e.volume_db = linear_to_db(0.05 + speed * 0.012)


static func _noise() -> float:
	return randf_range(-1.0, 1.0)


func _make(seconds: float, f: Callable) -> AudioStreamWAV:
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v: float = f.call(float(i) / RATE)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = data
	return s


func _make_cheer() -> AudioStreamWAV:
	var low := [0.0]
	return _make(2.0, func(t: float) -> float:
		low[0] += (_noise() - low[0]) * 0.18
		return low[0] * sin(PI * t / 2.0) * (0.8 + 0.2 * sin(TAU * 6.0 * t)) * 1.1)

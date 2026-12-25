class_name RemoteDriver
extends RefCounted
## Host side of a player in another browser: replays the last input received.
## Inputs are only wishes. Speed, lance turn rate and damage are worked out by
## the match, so an altered client cannot exceed them.

const STALE := 0.5

var throttle := 0.0
var steer := 0.0
var aim := INF
var pitch := 0.0
var tick := 0.0              ## The client's clock, as best we can tell.
var _age := 0.0
var _last := -1
var _jumps := -1             ## Jump presses acted on.
var _press := false
var _blocks := -1            ## The same for blocks.
var _raise := false


func think(car: Car, _cars: Array[Car], dt: float) -> void:
	_age += dt
	tick += dt * 120.0
	var live := _age < STALE
	car.throttle = throttle if live else 0.0
	car.steer = steer if live else 0.0
	if is_finite(aim):
		car.aim = aim
		car.aim_pitch = pitch
	car.jump = _press
	_press = false
	car.block = _raise
	_raise = false


func receive(m: Array) -> void:
	if m.size() != 8:
		return
	for i in range(1, 8):
		if not (m[i] is float or m[i] is int) or not is_finite(m[i]):
			return
	var t := int(m[1])
	if t <= _last:
		return
	_last = t
	_age = 0.0
	throttle = clampf(m[2], -1.0, 1.0)
	steer = clampf(m[3], -1.0, 1.0)
	aim = wrapf(m[4], -PI, PI)
	pitch = clampf(m[5], Rules.PITCH_DOWN, Rules.PITCH_UP)
	# The first packet only sets the count: old presses are old news.
	var presses := int(m[6])
	_press = _press or (_jumps >= 0 and presses > _jumps)
	_jumps = maxi(_jumps, presses)
	var raises := int(m[7])
	_raise = _raise or (_blocks >= 0 and raises > _blocks)
	_blocks = maxi(_blocks, raises)
	# Follow the client's clock smoothly rather than jumping with the jitter.
	tick = float(t) if absf(t - tick) > 24.0 else lerpf(tick, t, 0.1)


## How many jump presses the car has been told about so far.
func presses_done() -> int:
	return _jumps - int(_press)


## Connected for a while without a single usable input: an old version, most likely.
func silent() -> bool:
	return _last < 0 and _age > 10.0


func reset_clock() -> void:
	_last = -1
	throttle = 0.0
	steer = 0.0

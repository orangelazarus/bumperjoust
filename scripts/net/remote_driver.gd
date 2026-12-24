class_name RemoteDriver
extends RefCounted
## Host side of a player in another browser: replays the last input received.
## Inputs are only wishes. Speed, lance turn rate and damage are worked out by
## the match, so an altered client cannot exceed them.

const STALE := 0.5

var throttle := 0.0
var steer := 0.0
var aim := INF
var tick := 0.0              ## The client's clock, as best we can tell.
var _age := 0.0
var _last := -1


func think(car: Car, _cars: Array[Car], dt: float) -> void:
	_age += dt
	tick += dt * 120.0
	var live := _age < STALE
	car.throttle = throttle if live else 0.0
	car.steer = steer if live else 0.0
	if is_finite(aim):
		car.aim = aim


func receive(m: Array) -> void:
	if m.size() != 5:
		return
	for i in range(1, 5):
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
	# Follow the client's clock smoothly rather than jumping with the jitter.
	tick = float(t) if absf(t - tick) > 24.0 else lerpf(tick, t, 0.1)


func reset_clock() -> void:
	_last = -1
	throttle = 0.0
	steer = 0.0

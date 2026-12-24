class_name FakeLink
extends NetLink
## Two ends of a simulated bad internet connection.

var id := ""
var other: FakeLink
var delay := 0.05
var jitter := 0.02
var loss := 0.05
var rng := RandomNumberGenerator.new()
var _now := 0.0
var _queue: Array = []
var _last_reliable := 0.0


static func pair(a: String, b: String) -> Array[FakeLink]:
	var x := FakeLink.new()
	var y := FakeLink.new()
	x.id = a
	y.id = b
	x.other = y
	y.other = x
	return [x, y]


func send(_to: String, data: PackedByteArray, reliable: bool) -> void:
	if not reliable and rng.randf() < loss:
		return
	var at := _now + delay + rng.randf() * jitter
	if reliable:
		at = maxf(at, _last_reliable)
		_last_reliable = at
	other._queue.append([at, data])


func poll(dt: float) -> void:
	_now += dt
	var due := _queue.filter(func(q: Array) -> bool: return q[0] <= _now)
	_queue = _queue.filter(func(q: Array) -> bool: return q[0] > _now)
	due.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	for q: Array in due:
		packet.emit(other.id, q[1])

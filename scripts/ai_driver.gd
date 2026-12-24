class_name AIDriver
extends RefCounted
## Computer opponent: charge, strike, peel away to build up speed, repeat.
## Once wrecked it keeps its lance on whoever is coming.

enum Mode { CHARGE, RETREAT, UNSTICK }

## Per difficulty: lance wobble (radians), steering lead (0..1), run-up (metres).
const LEVELS := [
	{"wobble": 0.26, "lead": 0.2, "runup": 11.0, "gas": 0.8},
	{"wobble": 0.13, "lead": 0.7, "runup": 16.0, "gas": 1.0},
	{"wobble": 0.05, "lead": 1.0, "runup": 20.0, "gas": 1.0},
]

var level: Dictionary
var mode := Mode.CHARGE
var target: Car
var _timer := 0.0
var _stuck := 0.0
var _goal := Vector2.ZERO
var _clock := randf() * 20.0
var _retarget := 0.0
var _flank := 0.0           ## Seconds spent circling a wreck on this approach.
var _swerve := 0.0          ## Metres to one side of the target to aim the car.


func _init(difficulty := 1) -> void:
	level = LEVELS[difficulty]


func think(car: Car, cars: Array[Car], dt: float) -> void:
	_clock += dt
	_timer -= dt
	_retarget -= dt
	if target == null or not target.alive() or _retarget <= 0.0:
		_pick_target(car, cars)
	if target == null:
		car.throttle = 0.0
		car.steer = 0.0
		return

	var to := target.pos - car.pos
	var dist := to.length()
	var wobble: float = level.wobble * (sin(_clock * 1.7) + 0.6 * sin(_clock * 3.1 + 1.0)) / 1.3
	car.aim = to.angle() + wobble

	match mode:
		Mode.CHARGE:
			var closing := maxf((car.vel - target.vel).dot(to / maxf(dist, 0.01)), 7.0)
			var lead: float = level.lead * minf(dist / closing, 1.2)
			var side := to.normalized().orthogonal() * _swerve * clampf(dist / 12.0, 0.0, 1.0)
			_drive_to(car, car.map.clamp_inside(target.pos + target.vel * lead + side, 2.0))
			# Circle a wreck until its lance has fallen behind, then go in.
			if target.wrecked() and dist < 14.0 and _flank < 4.0:
				var guard := angle_difference(target.lance_angle, (-to).angle())
				if absf(guard) < 0.6:
					_flank += dt
					var way := signf(car.vel.cross(to)) * -1.0
					if way == 0.0:
						way = 1.0
					var ring := (-to).normalized().rotated(way * 0.8) * 7.5
					_drive_to(car, car.map.clamp_inside(target.pos + ring, 2.0))
			# After an impact, or when tangled up with no speed, get clear.
			if (car.since_contact < 0.1 and _timer <= 0.0) or (dist < 4.5 and car.vel.length() < 4.0):
				_start_retreat(car)
		Mode.RETREAT:
			_drive_to(car, _goal)
			var runup: float = level.runup
			if dist > runup or _timer <= 0.0 or car.pos.distance_to(_goal) < 4.0:
				mode = Mode.CHARGE
				_timer = 0.5
		Mode.UNSTICK:
			car.throttle = -1.0
			car.steer = 0.6
			if _timer <= 0.0:
				mode = Mode.CHARGE
				_timer = 0.5

	if mode != Mode.UNSTICK:
		_stuck = _stuck + dt if car.vel.length() < 1.0 else 0.0
		if _stuck > 0.9:
			_stuck = 0.0
			mode = Mode.UNSTICK
			_timer = 0.7


func _start_retreat(car: Car) -> void:
	mode = Mode.RETREAT
	_timer = 3.0
	_swerve = randf_range(-5.0, 5.0)
	_flank = 0.0
	var best := -INF
	for i in 12:
		var p := car.map.push_out(car.map.clamp_inside(Vector2.from_angle(TAU * i / 12.0) * car.map.half_x * 1.33, 4.0), 2.5)
		var away := p - car.pos
		var score := p.distance_to(target.pos) + 14.0 * away.normalized().dot(car.forward())
		# Do not drive back through the opponent.
		score -= 14.0 * maxf(0.0, away.normalized().dot((target.pos - car.pos).normalized()))
		if score > best:
			best = score
			_goal = p


func _drive_to(car: Car, point: Vector2) -> void:
	point = car.map.detour(car.pos, point)
	var err := angle_difference(car.heading, (point - car.pos).angle())
	car.steer = clampf(err * 2.5, -1.0, 1.0)
	var gas: float = level.gas
	car.throttle = gas * (1.0 if absf(err) < 1.0 else 0.45)


func _pick_target(car: Car, cars: Array[Car]) -> void:
	_retarget = 4.0
	target = null
	var best := INF
	for c in cars:
		if c != car and c.alive():
			var d := c.pos.distance_to(car.pos) + randf() * 8.0
			if d < best:
				best = d
				target = c

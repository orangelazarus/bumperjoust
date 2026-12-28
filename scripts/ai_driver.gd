class_name AIDriver
extends RefCounted
## Computer opponent: charge, strike, peel away to build up speed, repeat.
## Once wrecked it keeps its lance on whoever is coming.

enum Mode { CHARGE, RETREAT, UNSTICK }

## Per difficulty: lance wobble (radians), steering lead (0..1), run-up (metres),
## chance of jumping a lance, chance of blocking it otherwise, height aimed at (1.6 and up is the face),
## seconds of shoving on the hill before leaving it for a run-up, chance of cancelling a block.
const LEVELS := [
	{"wobble": 0.26, "lead": 0.2, "runup": 11.0, "gas": 0.8, "jump": 0.15, "block": 0.1, "height": 1.35, "brawl": 1.5, "cancel": 0.05},
	{"wobble": 0.13, "lead": 0.7, "runup": 16.0, "gas": 1.0, "jump": 0.35, "block": 0.25, "height": 1.45, "brawl": 3.0, "cancel": 0.2},
	{"wobble": 0.05, "lead": 1.0, "runup": 20.0, "gas": 1.0, "jump": 0.5, "block": 0.45, "height": 1.7, "brawl": 4.0, "cancel": 0.4},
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
var _threat: Car            ## Whose lance I have already decided about.
var _block_in := -1.0       ## Seconds until I raise my guard; below 0: not planned.
var _clashed := false       ## Already decided whether to cancel this block.
var _way := Vector2.ZERO    ## Next point on the route, worked out now and then.
var _way_age := 99.0
var _direct := true
var _back_off := 0.0        ## Brawling on the hill: seconds left of reversing for another go.
var _brawled := 0.0         ## Seconds of that since I came up.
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
		if car.map.has_hill() and not car.wrecked():
			_hold_hill(car, dt)  # Everybody else is out for a moment.
		return

	var to := target.pos - car.pos
	var dist := to.length()
	var wobble: float = level.wobble * (sin(_clock * 1.7) + 0.6 * sin(_clock * 3.1 + 1.0)) / 1.3
	car.aim = to.angle() + wobble
	var level_y: float = level.height
	car.aim_pitch = atan2(target.y + level_y - car.y - Rules.LANCE_HEIGHT, maxf(dist, 1.0)) + wobble * 0.3
	_dodge(car, cars, dt)

	if mode != Mode.UNSTICK and _wants_hill(car, cars):
		_hold_hill(car, dt)
		return
	if mode != Mode.UNSTICK and _brawl(car, cars, dt):
		return

	match mode:
		Mode.CHARGE:
			var closing := maxf((car.vel - target.vel).dot(to / maxf(dist, 0.01)), 7.0)
			var lead: float = level.lead * minf(dist / closing, 1.2)
			var side := to.normalized().orthogonal() * _swerve * clampf(dist / 12.0, 0.0, 1.0)
			_drive_to(car, car.map.clamp_inside(target.pos + target.vel * lead + side, 2.0), target.y)
			# Circle a wreck until its lance has fallen behind, then go in.
			if target.wrecked() and dist < 14.0 and absf(target.y - car.y) < 1.0 and _flank < 4.0:
				var guard := angle_difference(target.lance_angle, (-to).angle())
				if absf(guard) < 0.6:
					_flank += dt
					var way := signf(car.vel.cross(to)) * -1.0
					if way == 0.0:
						way = 1.0
					var ring := (-to).normalized().rotated(way * 0.8) * 7.5
					_drive_to(car, car.map.clamp_inside(target.pos + ring, 2.0), target.y)
			# After an impact, or when tangled up with no speed, get clear.
			if (car.since_contact < 0.1 and _timer <= 0.0) or (dist < 4.5 and car.vel.length() < 4.0):
				_start_retreat(car)
		Mode.RETREAT:
			_drive_to(car, _goal, car.map.ground(_goal))
			var runup: float = level.runup
			if (dist > runup and car.map.barrier(car.pos, car.y, target.pos) == null) or dist > runup * 1.6 or _timer <= 0.0 or car.pos.distance_to(_goal) < 4.0:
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


## King of the hill: go up and stay up, and only fight when somebody else is
## there. They are then who _pick_target() finds.
func _wants_hill(car: Car, cars: Array[Car]) -> bool:
	if not car.map.has_hill() or car.wrecked():
		return false
	for c in cars:
		if c != car and c.alive() and not c.wrecked() and car.map.on_hill(c.pos, c.y):
			if target != c and not car.map.on_hill(target.pos, target.y):
				target = c
			return false
	return true


## Up on the hill with a rival: stay there, which stops their clock, and keep
## ramming. After a while, or if somebody else is there to do it, go for a proper
## run-up instead: shoving alone settles nothing. False if not brawling.
func _brawl(car: Car, cars: Array[Car], dt: float) -> bool:
	var map := car.map
	if car.wrecked() or not map.on_hill(car.pos, car.y) or not map.on_hill(target.pos, target.y):
		_back_off = 0.0
		if not map.on_hill(car.pos, car.y):
			_brawled = 0.0
		return false
	for c in cars:
		if c != car and c != target and c.alive() and not c.wrecked() and map.on_hill(c.pos, c.y):
			return false
	_brawled += dt
	if _brawled > level.brawl:
		return false
	mode = Mode.CHARGE
	var to := target.pos - car.pos
	_back_off -= dt
	if _back_off <= 0.0 and to.length() < 3.2 and car.vel.length() < 3.0:
		_back_off = 0.7
	if _back_off > 0.0:
		if map.hill.has_point(car.pos - car.forward() * 2.0 + car.vel * 0.2):
			car.throttle = -1.0
			car.steer = 0.0
			return true
		_back_off = 0.0
	_drive_to(car, target.pos + target.vel * 0.2, target.y)
	# Going too fast to stop before the edge, with nobody in between to hit.
	if not map.hill.has_point(car.pos + car.vel * 0.4) and car.vel.dot(to) < car.vel.length() * to.length() * 0.8:
		car.throttle = -signf(car.vel.dot(car.forward()))
	return true


func _hold_hill(car: Car, dt: float) -> void:
	mode = Mode.CHARGE
	var there := car.map.on_hill(car.pos, car.y)
	var off := car.pos.length()
	if there and off < minf(car.map.hill.size.x, car.map.hill.size.y) * 0.3:
		# Stop here and turn to face whoever is nearest.
		car.throttle = clampf(-car.vel.dot(car.forward()), -1.0, 1.0)
		if target:
			car.steer = clampf(angle_difference(car.heading, (target.pos - car.pos).angle()) * 2.5, -1.0, 1.0)
		_stuck = 0.0
		return
	_drive_to(car, Vector2.ZERO, car.map.hill_y)
	if there and car.vel.length() > 2.0 + off:
		car.throttle = -1.0  # Don't sail over the far edge.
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
		# A charge needs a clear run, both getting there and coming back.
		if car.map.barrier(car.pos, car.y, p):
			score -= 25.0
		if car.map.barrier(p, 0.0, target.pos):
			score -= 12.0
		if score > best:
			best = score
			_goal = p
	# Out of jumps or blocks: fetch one on the way, if that is not far.
	if car.jumps == 0 or car.blocks == 0:
		for k in car.map.pickups:
			if (car.blocks if k.block else car.jumps) == 0 and k.wait <= 0.0 and k.pos.distance_to(car.pos) < 18.0 and k.pos.distance_to(target.pos) > 6.0:
				_goal = k.pos
				_timer = 4.0
				break


## Hop over or block a lance that is about to arrive. Each one is judged once.
func _dodge(car: Car, cars: Array[Car], dt: float) -> void:
	if _block_in >= 0.0:
		_block_in -= dt
		car.block = _block_in < 0.0
	if car.clash <= 0.0:
		_clashed = false
	elif not _clashed:
		_clashed = true
		_block_in = -1.0  # Whatever I had in mind, this changes it.
		if car.blocks > 0 and randf() < level.cancel:
			_block_in = randf_range(0.13, 0.25)
	if _threat:
		if not _threat.alive() or _threat.pos.distance_to(car.pos) > 14.0 or _threat.lance_cooldown > 0.0:
			_threat = null
		return
	for c in cars:
		if c == car or not c.alive() or c.lance_cooldown > 0.0 or absf(c.y - car.y) > 4.0:
			continue
		var to_me := car.pos - c.pos
		var closing := (c.vel - car.vel).dot(to_me.normalized())
		if closing < 9.0 or absf(angle_difference(c.lance_angle, to_me.angle())) > 0.3:
			continue
		var arrives := (to_me.length() - Rules.LANCE_LENGTH - Rules.CAR_RADIUS) / closing
		if arrives > 0.0 and arrives < 0.24:
			_threat = c
			var can_jump := car.jumps > 0 and car.grounded and not car.wrecked() and absf(c.y - car.y) < 0.8 and c.lance_pitch < 0.15
			if can_jump and randf() < level.jump:
				car.jump = true
			elif car.blocks > 0 and c.vel.dot(to_me.normalized()) >= closing * Rules.GUARD_FAIR and randf() < level.block:
				_block_in = maxf(0.0, arrives - randf_range(0.04, 0.2))
			return


func _drive_to(car: Car, point: Vector2, height: float) -> void:
	_way_age += 1.0
	if _way_age >= 8.0:
		_way_age = 0.0
		_way = car.map.route(car.pos, car.y, point, height)
		_direct = _way == point
	if not _direct:
		point = _way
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
			if car.map.on_hill(c.pos, c.y) and not c.wrecked():
				d -= 100.0
			if d < best:
				best = d
				target = c

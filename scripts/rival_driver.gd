class_name RivalDriver
extends AIDriver
## A computer opponent with a person's limits. It sees everybody a moment late,
## its hand overshoots and corrects, it presses buttons early or late, and it
## sticks with a plan for a while before thinking again.
##
## LIMITS are what it cannot do, set by the difficulty. Weights are what it
## likes to do. tools/ai/tune.py changes only the weights: left to itself it
## would tune the limits away and end up with a machine.

enum Plan { CHARGE, FLANK, RUN_UP, PICKUP, HILL }
## What it does about a burning trail in its way. UNSEEN: drives into it unawares.
enum Fire { NONE, UNSEEN, THROUGH, AROUND, JUMP }

## react: seconds late it sees others. hand: aiming error (radians). twitch: seconds
## between corrections of the aim. timing: error in pressing a button (seconds).
## miss: chance of not noticing an attack at all. whim: randomness of its choices.
const LIMITS := [
	{"react": 0.34, "hand": 0.17, "twitch": 0.46, "timing": 0.12, "miss": 0.45, "whim": 0.5, "gas": 0.9},
	{"react": 0.25, "hand": 0.10, "twitch": 0.37, "timing": 0.07, "miss": 0.25, "whim": 0.3, "gas": 1.0},
	{"react": 0.19, "hand": 0.06, "twitch": 0.29, "timing": 0.045, "miss": 0.12, "whim": 0.18, "gas": 1.0},
]

## Untuned starting point; also the list of what can be tuned.
const DEFAULTS := {
	"charge": 1.0,     ## Going straight for somebody.
	"flank": 0.5,      ## Coming at them from beside their lance.
	"breathe": 1.2,    ## Getting clear for a run-up when tangled up and slow.
	"space": 13.0,     ## Metres it likes to have around it when it is not attacking.
	"crowd": 0.5,      ## Not going where several of them are.
	"greed": 0.7,      ## Fetching jumps and blocks.
	"hill": 1.5,       ## King of the hill: being up there.
	"finish": 0.8,     ## Going for whoever is nearly beaten.
	"caution": 0.7,    ## Staying away when nearly beaten.
	"wary": 0.6,       ## Not driving into a lance that points this way.
	"punish": 0.4,     ## Going in while their lance is recovering.
	"near": 0.6,       ## Preferring whoever is close.
	"stick": 0.4,      ## Not changing its mind.
	"commit": 0.8,     ## Seconds between decisions.
	"runup": 15.0,     ## Metres it likes to charge from.
	"lead": 0.6,       ## How far ahead of a moving target it steers.
	"height": 1.45,    ## Where it aims, above their wheels. 1.6 to 2.0 is the face.
	"jump": 0.35,
	"block": 0.4,
	"feint": 0.15,     ## Chance of checking a charge to draw out a block.
	"glance": 0.3,     ## Chance of looking where it is going, not at them, while they are far.
	"brawl": 3.0,
	"chase": 0.0,      ## Behind on points with time running out: taking risks, and going for the leader.
	"protect": 0.0,    ## Ahead on points then: keeping clear.
	"fire": 1.0,       ## Minding burning trails. At 0 it never does.
	"drag": 0.6,       ## Chance of leaving a burning trail when it is driving away from or around somebody.
	"contest": 0.0,    ## King of the hill: staying up there with others, which stops their clock.
}

## Weights found by tools/ai/tune.py, at the middle difficulty.
const STYLES := {
	"allround": {
		"charge": 0.976, "flank": 0.29, "breathe": 1.909, "greed": 1.495, "space": 7.402, "crowd": 1.498, "hill": 3.267,
		"finish": 0.32, "caution": 1.694, "wary": 0.374, "punish": 0.672, "near": 1.085, "stick": 0.324, "commit": 1.082,
		"runup": 11.033, "lead": 0.471, "height": 1.675, "jump": 0.193, "block": 0.857, "feint": 0.204, "glance": 0.171,
		"brawl": 7.446,
		# Not from tune.py: from trying the last 30 seconds over and over. Protecting a
		# lead harder wins more, but by keeping out of every fight.
		"chase": 2.0, "protect": 1.0,
	},
}

## How keen it is to stay up on a crowded hill ("contest"). From 3.2 it wins far
## more, but by parking there and shoving, and rounds between such drivers drag on.
const MOB := 2.8

const LATE := 30.0           ## Seconds before the end that it starts to mind the points.

const SAMPLE := 0.016
const FIRE_SKIP := 1.5       ## Metres ahead it looks for fire from: nearer than this it is too late.
const DRAG_TILT := -0.6      ## Well below where the ground stops it, so a shaky hand keeps it down.
const FIRE_VIEW := 1.2       ## Fire further than this from where it looks goes unseen (radians).


## Another car as it was a moment ago.
class Seen extends RefCounted:
	var car: Car
	var time := 0.0
	var pos: Vector2
	var vel: Vector2
	var y := 0.0
	var lance := 0.0
	var pitch := 0.0
	var ready := true
	var rider := 0.0
	var broken := false
	var blocks := 0
	var turn := 0.0
	var at: Vector2          ## Where it should be by now, had it carried on turning
	var going: Vector2       ## and moving as it was, and its velocity there.


var limits: Dictionary
var weights: Dictionary
var plan := Plan.CHARGE
var _memory := {}            ## Car -> Array[Seen], oldest first.
var _views: Array[Seen] = []
var _foe: Seen
var _leader: Car             ## Of the others.
var _sampled := -1.0
var _last_pos := Vector2.INF
var _decide_in := 0.0
var _hit := false            ## Already reacting to the last collision.
var _hands_in := 0.0         ## Until the next change of steering.
var _hands_gap := 0.0
var _gas := 0.0
var _wheel := 0.0
var _hand := Vector2.ZERO    ## Aim (angle, tilt): where the mouse is...
var _hand_vel := Vector2.ZERO
var _off := Vector2.ZERO     ## ...and how wrong the spot is that it is heading for.
var _off_in := 0.0
var _looking_ahead := false
var _feint := 0.0
var _feinted := false
var _press_in := -1.0
var _press_jump := false
var _unstick := 0.0
var _fire := Fire.NONE
var _dragging := false       ## In the mood for that, while this plan lasts.
var _fire_until := 0.0       ## When it thinks again, or forgets about it.
var _fire_side := 0.0        ## Which way round it is going.


## The computer driver for a match of this many cars.
static func pick(difficulty: int, map: ArenaMap, cars: int) -> RivalDriver:
	var likes: Dictionary = STYLES.allround.duplicate()
	if map.has_hill() and cars > 2:
		likes.contest = MOB
	return RivalDriver.new(difficulty, likes)


func _init(difficulty := 1, p_weights := {}) -> void:
	super(difficulty)
	limits = LIMITS[difficulty]
	weights = DEFAULTS.duplicate()
	weights.merge(p_weights, true)
	# What the inherited driving looks at.
	level = {"gas": limits.gas, "runup": weights.runup, "brawl": weights.brawl, "cancel": LEVELS[difficulty].cancel}


func think(car: Car, cars: Array[Car], dt: float) -> void:
	_clock += dt
	if car.pos.distance_to(_last_pos) > 3.0:
		_start_over(car)
	_last_pos = car.pos
	_watch(car, cars)

	_decide_in -= dt
	# A collision changes everything, once it has sunk in.
	if car.since_contact > limits.react and not _hit:
		_hit = true
		_decide_in = 0.0
	elif car.since_contact < limits.react:
		_hit = false
	if _decide_in <= 0.0 or (_foe and not _foe in _views and not _refind()):
		_decide(car)
	else:
		_refind()

	_aim(car, dt)
	_defend(car, dt)
	if car.wrecked():
		return
	_hands_in -= dt
	_hands_gap += dt
	_unstick -= dt
	_feint -= dt
	if _hands_in <= 0.0:
		_drive(car, cars, _hands_gap)
		_gas = car.throttle
		# People turn the wheel too far, then correct it.
		_wheel = clampf(car.steer * 1.7 + randfn(0.0, 0.15), -1.0, 1.0)
		_hands_gap = 0.0
		_hands_in = randf_range(0.09, 0.2)
	car.throttle = _gas
	car.steer = _wheel


func _start_over(car: Car) -> void:
	_memory.clear()
	_views.clear()
	_foe = null
	target = null
	_threat = null
	plan = Plan.CHARGE
	mode = Mode.CHARGE
	_decide_in = 0.0
	_press_in = -1.0
	_clashed = false
	_unstick = 0.0
	_fire = Fire.NONE
	_dragging = false
	_stuck = 0.0
	_brawled = 0.0
	_hand = Vector2(car.heading, 0.0)
	_hand_vel = Vector2.ZERO


# --- Seeing -------------------------------------------------------------------

func _watch(car: Car, cars: Array[Car]) -> void:
	var sample := _clock - _sampled >= SAMPLE
	if sample:
		_sampled = _clock
	_views.clear()
	for c in cars:
		if c == car:
			continue
		var past: Array = _memory.get_or_add(c, [])
		if not c.alive():
			past.clear()
			continue
		if sample or past.is_empty():
			var s := Seen.new()
			s.car = c
			s.time = _clock
			s.pos = c.pos
			s.vel = c.vel
			s.y = c.y
			s.turn = c.yaw_vel if c.vel.length() > 2.0 else 0.0
			s.lance = c.lance_angle
			s.pitch = c.lance_pitch
			s.ready = c.lance_cooldown <= 0.0
			s.rider = c.rider_hp
			s.broken = c.wrecked()
			s.blocks = c.blocks
			past.append(s)
		while past.size() > 1 and past[1].time <= _clock - limits.react:
			past.pop_front()
		var seen: Seen = past[0]
		# Follow the curve it was on: half the turn is the average direction.
		var age := _clock - seen.time
		seen.going = seen.vel.rotated(seen.turn * age)
		seen.at = car.map.clamp_inside(seen.pos + seen.vel.rotated(seen.turn * age * 0.5) * age, 1.0)
		_views.append(seen)


## The latest view of the car it is after.
func _refind() -> bool:
	if _foe:
		for s in _views:
			if s.car == _foe.car:
				_foe = s
				return true
	_foe = null
	return false


# --- Choosing -----------------------------------------------------------------

func _decide(car: Car) -> void:
	_decide_in = weights.commit * randf_range(0.6, 1.5)
	var was := plan
	var before: Car = _foe.car if _foe else null
	var best := -INF
	var hurt := 1.0 - car.rider_hp / Rules.MAX_HP
	var need := _need(car)   # Above 0: behind on points and running out of time; below 0: ahead.
	var chase: float = maxf(need, 0.0) * weights.chase
	var protect: float = maxf(-need, 0.0) * weights.protect
	var care := maxf(0.0, 1.0 - chase * 0.5)
	var on_hill := car.map.on_hill(car.pos, car.y)
	var rival_up := false
	var pressed := 0.0       # How many are too close, and how much.
	_foe = null
	for s in _views:
		var to := s.at - car.pos
		var dist := maxf(to.length(), 0.1)
		pressed += maxf(0.0, 1.0 - dist / weights.space) * (0.4 if s.broken else 1.0)
		var weak := 1.0 - s.rider / Rules.MAX_HP
		var coming := car.vel.dot(to / dist)
		var ready := clampf(maxf(dist / weights.runup, coming / 11.0), 0.0, 1.0)
		var facing := maxf(0.0, cos(angle_difference(s.lance, (-to).angle())))
		var up := car.map.on_hill(s.pos, s.y) and not s.broken
		rival_up = rival_up or up
		var worth: float = weights.finish * weak + weights.near * (1.0 - minf(dist / 40.0, 1.0)) - weights.caution * care * hurt * (1.0 - weak)
		if s.car == _leader:
			worth += chase
		if up:
			worth += weights.hill
		if not s.ready:
			worth += weights.punish
		var danger: float = weights.wary * (care + protect) * facing * (1.0 if s.broken else 0.5)
		for other in _views:
			if other != s and other.at.distance_to(s.at) < 10.0:
				worth -= weights.crowd * care * (0.5 if other.broken else 1.0)
		for p: Plan in [Plan.CHARGE, Plan.FLANK]:
			var score: float = worth + _whim()
			if p == Plan.CHARGE:
				score += weights.charge - danger - (1.0 - ready)
			else:
				score += weights.flank - (0.0 if dist > 5.0 else 1.0)
			if p == was and s.car == before:
				score += weights.stick
			if score > best:
				best = score
				plan = p
				_foe = s
	target = _foe.car if _foe else null
	if car.wrecked():
		return

	if _foe:
		var slow := 1.0 - minf(car.vel.length() / 14.0, 1.0)
		var score: float = weights.breathe * care * pressed * (1.0 + slow) + weights.caution * care * hurt * 0.5 + protect + _whim()
		if was == Plan.RUN_UP:
			score += weights.stick
		if score > best:
			best = score
			plan = Plan.RUN_UP
	for k in car.map.pickups:
		var have := car.blocks if k.block else car.jumps
		if k.wait > 0.0 or have >= (Rules.BLOCK_MAX if k.block else Rules.JUMP_MAX):
			continue
		var score: float = weights.greed * 2.0 / (1.0 + have) * (1.0 - k.pos.distance_to(car.pos) / 25.0) + _whim() * 0.5
		if score > best:
			best = score
			plan = Plan.PICKUP
			_goal = k.pos
	if car.map.has_hill() and not rival_up:
		if 1.0 + weights.hill * (1.5 if on_hill else 1.0) + _whim() > best or _foe == null:
			plan = Plan.HILL
	elif rival_up and weights.contest > 0.0:
		if weights.contest * (1.5 if on_hill else 1.0) + _whim() > best:
			plan = Plan.HILL

	if plan != was or plan == Plan.RUN_UP:
		_feinted = randf() >= weights.feint
		_swerve = randf_range(-3.0, 3.0)
	if plan != was:
		_dragging = plan in [Plan.RUN_UP, Plan.PICKUP, Plan.FLANK] and randf() < weights.drag
	if plan == Plan.RUN_UP and (was != Plan.RUN_UP or car.pos.distance_to(_goal) < 5.0):
		_find_room(car)
	_looking_ahead = randf() < weights.glance


## How badly it needs points: 0 with time to spare, up to 1 when behind at the
## very end, down to -1 when well ahead. Everybody can see the points and the clock.
func _need(car: Car) -> float:
	_leader = null
	var game := car.get_parent() as JoustMatch
	if game == null or car.map.has_hill():
		return 0.0
	for s in _views:
		if _leader == null or s.car.points > _leader.points:
			_leader = s.car
	if _leader == null:
		return 0.0
	var late := clampf(1.0 - game.clock / LATE, 0.0, 1.0)
	var lead := car.points - _leader.points
	return late if lead <= 0.0 else -late * minf(lead / Rules.KNOCKOUT_POINTS, 1.0)


## Somewhere with nobody about, that can be reached without driving past them.
func _find_room(car: Car) -> void:
	var best := -INF
	for i in 12:
		var p := car.map.push_out(car.map.clamp_inside(Vector2.from_angle(TAU * i / 12.0) * car.map.half_x * 1.33, 4.0), 2.5)
		var way := (p - car.pos).normalized()
		var score := 10.0 * way.dot(car.forward()) - 0.25 * p.distance_to(car.pos) + randf() * 4.0
		if car.map.barrier(car.pos, car.y, p):
			score -= 20.0
		for s in _views:
			score += minf(p.distance_to(s.at), 25.0) / _views.size()
			score -= 14.0 * maxf(0.0, way.dot((s.at - car.pos).normalized())) * clampf(1.5 - s.at.distance_to(car.pos) / 20.0, 0.0, 1.0)
		if score > best:
			best = score
			_goal = p


func _whim() -> float:
	return randfn(0.0, limits.whim)


# --- Driving ------------------------------------------------------------------

func _drive(car: Car, cars: Array[Car], dt: float) -> void:
	_way_age = 99.0
	if _unstick > 0.0:
		car.throttle = -1.0
		car.steer = 0.6
		return
	mode = Mode.CHARGE
	if plan == Plan.HILL or (_foe == null and car.map.has_hill()):
		# With somebody else up there: shove them, but stay.
		if _foe and weights.contest > 0.0 and _brawl(car, [car, target], dt):
			return
		_hold_hill(car, dt)
		if mode == Mode.UNSTICK:
			_unstick = 0.7
		return
	if _foe == null:
		car.throttle = 0.0
		car.steer = 0.0
		return
	var to := _foe.at - car.pos
	var dist := maxf(to.length(), 0.1)
	match plan:
		Plan.CHARGE:
			if _brawl(car, cars, dt):
				return
			var closing := maxf((car.vel - _foe.going).dot(to / dist), 7.0)
			var side := to.orthogonal() / dist * _swerve * clampf(dist / 12.0 - 0.4, 0.0, 1.0)
			var ahead: Vector2 = _foe.going * weights.lead * minf(dist / closing, 1.2)
			_drive_to(car, car.map.clamp_inside(_foe.at + ahead + side, 2.0), _foe.y)
			if not _feinted and dist < 11.0 and closing > 9.0 and _foe.blocks > 0:
				_feinted = true
				_feint = 0.35
			if _feint > 0.0:
				car.throttle = -1.0
			if dist < 4.0 and car.vel.length() < 4.0:
				_decide_in = minf(_decide_in, 0.15)
		Plan.FLANK:
			var off := angle_difference(_foe.lance, (-to).angle())
			if absf(off) > 1.0 and dist < 12.0:
				plan = Plan.CHARGE
				_swerve = 0.0
			var way := signf(off) if off != 0.0 else 1.0
			var beside := _foe.at + Vector2.from_angle(_foe.lance + way * 1.7) * 7.0
			_drive_to(car, car.map.clamp_inside(beside, 2.0), _foe.y)
		Plan.RUN_UP, Plan.PICKUP:
			_drive_to(car, _goal, car.map.ground(_goal))
			if car.pos.distance_to(_goal) < (4.0 if plan == Plan.RUN_UP else 1.5):
				_decide_in = 0.0
	_stuck = _stuck + dt if car.vel.length() < 1.0 else 0.0
	if _stuck > 0.9:
		_stuck = 0.0
		_unstick = 0.7


func _drive_to(car: Car, point: Vector2, height: float) -> void:
	super(car, point, height)
	if weights.fire > 0.0:
		_mind_fire(car, point if _direct else _way)


## A burning trail in the way: it may not notice, and if it does, a burn can be
## worth it. It makes up its mind once, and sticks with that for a moment.
func _mind_fire(car: Car, point: Vector2) -> void:
	if _clock > _fire_until:
		_fire = Fire.NONE
	var pieces := _fire_in_view(car)
	if pieces.is_empty() or not car.grounded:
		return
	var speed := car.vel.length()
	var reach := minf(clampf(speed * 1.3, 5.0, 16.0), car.pos.distance_to(point))
	var way := (point - car.pos).angle()
	var gap := _fire_ahead(car.pos, way, reach, pieces)
	if gap == INF:
		return
	if _fire == Fire.NONE:
		_fire = _choose_fire(car)
		_fire_side = 0.0
		_fire_until = _clock + randf_range(0.8, 1.6)
	if _fire == Fire.AROUND:
		var turn := _way_round(car, way, reach, pieces)
		if turn != 0.0:
			_fire_side = signf(turn)
			_fire_until = maxf(_fire_until, _clock + 0.4)  # Not halfway round.
			var err := angle_difference(car.heading, way + turn)
			car.steer = clampf(err * 2.5, -1.0, 1.0)
			if absf(err) > 1.0:
				car.throttle = minf(car.throttle, 0.45)
			return
		# No way round: over it, or never mind.
		_fire = Fire.JUMP if car.jumps > 0 else Fire.THROUGH
	if _fire == Fire.JUMP and _press_in < 0.0 and speed > 5.0 and gap / speed < 0.4:
		_press_jump = true
		_press_in = maxf(0.0, gap / speed - 0.15 + randfn(0.0, limits.timing))
		_fire = Fire.THROUGH  # Done all it can.


func _choose_fire(car: Car) -> Fire:
	var near := 0.0          # How much its mind is on somebody close by.
	var keen := 0.0
	if _foe:
		near = clampf(1.5 - _foe.at.distance_to(car.pos) / 10.0, 0.0, 1.0)
		if plan == Plan.CHARGE:
			keen = near * (0.6 + weights.finish * 2.0 * (1.0 - _foe.rider / Rules.MAX_HP))
	if randf() < limits.miss * (1.0 + near):
		return Fire.UNSEEN
	keen += 0.3 + maxf(_need(car), 0.0) * 0.5
	# A burn matters more the less is left of the car.
	var mind: float = weights.fire * (0.7 + 1.3 * (1.0 - car.car_hp / Rules.MAX_HP))
	if mind + _whim() < keen:
		return Fire.THROUGH
	return Fire.JUMP if car.jumps > 1 and randf() < 0.3 else Fire.AROUND


## Pieces it has had time to see, roughly where it looks or drives, on its level.
func _fire_in_view(car: Car) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var game := car.get_parent() as JoustMatch
	if game == null:
		return out
	for t in game.trail:
		if t.by == car or Rules.TRAIL_TIME - t.left < limits.react or absf(t.a.y - car.y) > 1.0:
			continue
		var to := Vector2(t.b.x, t.b.z) - car.pos
		if to.length() < 16.0 and minf(absf(angle_difference(to.angle(), _hand.x)), absf(angle_difference(to.angle(), car.heading))) < FIRE_VIEW:
			out.append(t)
	return out


## Metres until fire when driving straight that way, or INF.
func _fire_ahead(from: Vector2, way: float, reach: float, pieces: Array[Dictionary]) -> float:
	var dir := Vector2.from_angle(way)
	var nearest := INF
	if reach <= FIRE_SKIP:
		return nearest
	for t in pieces:
		var near := Geometry2D.get_closest_points_between_segments(from + dir * FIRE_SKIP, from + dir * reach, Vector2(t.a.x, t.a.z), Vector2(t.b.x, t.b.z))
		if near[0].distance_to(near[1]) < Rules.TRAIL_REACH + 0.2:
			nearest = minf(nearest, maxf(0.0, from.distance_to(near[0]) - Rules.TRAIL_REACH))
	return nearest


## The smallest turn away from `way` that misses the fire and everything solid, or 0.
func _way_round(car: Car, way: float, reach: float, pieces: Array[Dictionary]) -> float:
	var first := _fire_side if _fire_side != 0.0 else signf(angle_difference(way, car.heading))
	if first == 0.0:
		first = 1.0
	for side: float in [first, -first]:
		for i in range(1, 7):
			var turn := side * i * 0.22
			var p := car.pos + Vector2.from_angle(way + turn) * reach
			if _fire_ahead(car.pos, way + turn, reach, pieces) == INF and car.map.clamp_inside(p, 1.5) == p \
					and car.map.push_out(p, Rules.CAR_RADIUS) == p and car.map.barrier(car.pos, car.y, p) == null:
				return turn
	return 0.0


# --- Hands --------------------------------------------------------------------

## The aim jumps towards a spot that is a bit off, overshoots, and is corrected
## a few times a second. Under pressure it is further off.
func _aim(car: Car, dt: float) -> void:
	var want := Vector2(car.heading, 0.0)
	var pressure := 0.0
	var drift := 0.0         # How fast the target crosses my view (radians a second).
	if _foe:
		var to := _foe.at - car.pos
		var dist := maxf(to.length(), 1.0)
		if not (_looking_ahead and dist > 10.0):
			want = Vector2(to.angle(), atan2(_foe.y + weights.height - car.y - Rules.LANCE_HEIGHT, dist))
			drift = clampf(to.cross(_foe.going - car.vel) / (dist * dist), -4.0, 4.0)
			pressure = clampf((car.vel - _foe.going).dot(to / dist) / 25.0, 0.0, 1.0) * clampf(2.0 - dist / 10.0, 0.0, 1.0)
	var after := _follower(car) if _dragging else null
	if after:
		# Onto the ground between us.
		want = Vector2((after.at - car.pos).angle(), DRAG_TILT)
		drift = 0.0
	_off_in -= dt
	if _off_in <= 0.0:
		_off_in = limits.twitch * randf_range(0.6, 1.5)
		var error: float = limits.hand * (0.7 + 0.8 * pressure)
		_off = Vector2(randfn(0.0, error), randfn(0.0, error * 0.35))
	var gap := Vector2(angle_difference(_hand.x, want.x + _off.x), want.y + _off.y - _hand.y)
	# A slightly loose spring, that moves along with the target.
	_hand_vel += (gap * 196.0 - (_hand_vel - Vector2(drift, 0.0)) * 17.0) * dt
	_hand += _hand_vel * dt
	_hand.x = wrapf(_hand.x, -PI, PI)
	car.aim = _hand.x
	car.aim_pitch = _hand.y


## The nearest one who could drive into a trail left now, if everybody is far
## enough off that it can do without its lance for a moment.
func _follower(car: Car) -> Seen:
	if not car.grounded or car.vel.length() < 5.0:
		return null
	var best: Seen = null
	var nearest := 18.0
	for s in _views:
		var to := s.at - car.pos
		var dist := maxf(to.length(), 0.1)
		var closing := (car.vel - s.going).dot(to / dist)
		if not s.broken and dist < 6.0 + maxf(closing, 0.0) * 0.4:
			return null  # Needs the lance up, for them.
		if not s.broken and dist < nearest and absf(s.y - car.y) < 1.0 and s.going.dot(-to / dist) > 0.0:
			nearest = dist
			best = s
	return best


## Sees a lance coming, guesses when it lands, and presses about then. Somebody
## who pulls out of the charge has drawn the block for nothing.
func _defend(car: Car, dt: float) -> void:
	if _press_in >= 0.0:
		_press_in -= dt
		if _press_in < 0.0:
			if _press_jump:
				car.jump = true
			else:
				car.block = true
	# My strike was blocked: sometimes I see it in time to block back.
	if car.clash <= 0.0:
		_clashed = false
	elif not _clashed:
		_clashed = true
		if not _press_jump:
			_press_in = -1.0  # Whatever I had in mind, this changes it.
		if car.blocks > 0 and randf() < level.cancel:
			_press_jump = false
			_press_in = maxf(Rules.CLASH_EARLY + 0.02, limits.react * 0.7 + randfn(0.0, limits.timing))
	if _threat:
		for s in _views:
			if s.car == _threat and s.ready and s.at.distance_to(car.pos) < 16.0:
				return
		_threat = null
	for s in _views:
		if not s.ready or absf(s.y - car.y) > 4.0:
			continue
		var to_me := car.pos - s.at
		var closing := (s.going - car.vel).dot(to_me.normalized())
		if closing < 8.0 or absf(angle_difference(s.lance, to_me.angle())) > 0.35:
			continue
		var arrives := (to_me.length() - Rules.LANCE_LENGTH - Rules.CAR_RADIUS) / closing
		if arrives <= 0.0 or arrives > 0.45:
			continue
		_threat = s.car
		if randf() < limits.miss * (1.0 if s == _foe else 1.6):
			return
		var can_jump := car.jumps > 0 and car.grounded and not car.wrecked() and absf(s.y - car.y) < 0.8 and s.pitch < 0.15
		if can_jump and randf() < weights.jump:
			_press_jump = true
			_press_in = maxf(0.0, arrives - 0.2 + randfn(0.0, limits.timing))
		elif car.blocks > 0 and randf() < weights.block:
			_press_jump = false
			_press_in = maxf(0.0, arrives - 0.08 + randfn(0.0, limits.timing))
			_foe = s  # The guard has to point at them.
			target = s.car
		return

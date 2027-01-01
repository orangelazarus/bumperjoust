class_name JoustMatch
extends Node3D
## Runs the simulation and the rounds. Call step() directly to run it without
## a display (see tests/).

signal message(text: String, seconds: float, why: String)
signal shake(pos: Vector2, amount: float)
signal match_finished(awards: Array)  ## See Awards.give().
signal obstacles_changed
signal effect(kind: String, args: Array)
signal clashed(car: Car, what: String)  ## Its strike was blocked: "locked", then "cancelled" or "thrown".

enum Phase { COUNTDOWN, FIGHT, ROUND_END, MATCH_END }

const WINS_NEEDED := 3
const ROUND_TIME := 99.0
const LANCE_UP := Rules.LANCE_HEIGHT

var map: ArenaMap
var rng := RandomNumberGenerator.new()
var cars: Array[Car] = []
var scores: Array[int] = []
var phase := Phase.COUNTDOWN
var timer := 0.0
var clock := ROUND_TIME
var round_no := 0
var starts := PackedInt32Array() ## Per car: which start it has this round.
var endless := false         ## Menu backdrop: never declare a match winner.
var sfx: Sfx
var online := false          ## A NetSession calls step(); no freeze frames.
var replica := false         ## Following a remote host: move cars, judge nothing.
var ping_ms := -1
var _hitstop := 0.0
var _ember_mat: StandardMaterial3D
var _toughness := 1.0
var _count := 0
var haywire := true          ## Broken cars drive themselves.
var _broken := false         ## Every car left is a wreck.
var _last_call := false      ## Players have been told what decides the round.
var _late: Array[Dictionary] = []  ## Strikes waiting for a remote player's block.
var trail: Array[Dictionary] = []  ## Burning pieces of ground, {a, b, by, left}, left by dragged lances.
var _drags := {}             ## Per car dragging its lance: where the next piece starts, and since when.
var _clashes: Array[Dictionary] = [] ## Blocks that the attacker can still cancel.


func _init(p_map: ArenaMap = null) -> void:
	map = p_map if p_map else ArenaMap.new()
	rng.randomize()


func add_car(car: Car, driver: RefCounted) -> void:
	car.driver = driver
	car.map = map
	cars.append(car)
	scores.append(0)
	add_child(car)


func start_round() -> void:
	round_no += 1
	_toughness = Rules.MELEE_TOUGHNESS if cars.size() > 2 else 1.0
	map.scatter(rng)
	_choose_starts()
	obstacles_changed.emit()
	_to_starts()
	phase = Phase.COUNTDOWN
	timer = 3.0
	_count = 4
	# Big arenas take longer to cross.
	clock = ROUND_TIME * clampf(map.half_x / 30.0, 1.0, 1.5)
	_broken = false
	_last_call = false
	_hitstop = 0.0
	_late.clear()
	_clashes.clear()
	trail.clear()
	_drags.clear()


func _physics_process(dt: float) -> void:
	if not cars.is_empty() and not online:
		step(dt)


func step(dt: float) -> void:
	if _hitstop > 0.0 and not online:
		_hitstop -= dt
		return
	match phase:
		Phase.COUNTDOWN:
			timer -= dt
			var c := ceili(timer)
			if c < _count and c > 0:
				_count = c
				_say(str(c), 0.9)
				_play("tick")
			if timer <= 0.0:
				phase = Phase.FIGHT
				_say("TAKE THE HILL!" if map.has_hill() else "JOUST!", 1.0)
				_play("horn")
		Phase.FIGHT:
			clock = maxf(0.0, clock - dt)
		Phase.ROUND_END:
			timer -= dt
			if timer <= 0.0:
				start_round()

	for car in cars:
		if car.alive():
			car.driver.think(car, cars, dt)
		if phase == Phase.COUNTDOWN or not car.alive() or car.wrecked():
			car.throttle = 0.0
			car.steer = 0.0
		if car.wrecked() and haywire and car.haywire(dt):
			_play("zap", car.pos, 0.4)
			_sparks(Vector3(car.pos.x, car.y + 0.7, car.pos.y), 10)
		_move(car, dt)
	_pickups(dt)
	_settle_clashes(dt)
	_settle_late(dt)
	_lances()
	_drag_lances(dt)
	_burn(dt)
	for i in cars.size():
		for j in range(i + 1, cars.size()):
			_bump(cars[i], cars[j])
	for car in cars:
		car.sync_visuals(dt)
	if phase == Phase.FIGHT:
		_watch(dt)
		if map.has_hill():
			_check_hill(dt)
		else:
			_check_round(dt)


## Movement and collisions only, no damage: how a client predicts the match.
## Takes the inputs already on the cars.
func advance(dt: float) -> void:
	for car in cars:
		if phase == Phase.COUNTDOWN or not (car.alive() or car.wrecked()):
			car.throttle = 0.0
			car.steer = 0.0
		_move(car, dt)
	for i in cars.size():
		for j in range(i + 1, cars.size()):
			_bump(cars[i], cars[j])


func _move(car: Car, dt: float) -> void:
	if phase == Phase.COUNTDOWN:
		car.jump = false
		car.block = false
	var had := car.jumps
	car.integrate(dt)
	if car.guard >= Rules.GUARD_TIME:
		car.tally("wasted")  # Taken back if it stops something.
		_play("guard", car.pos, 0.35)
	if car.jumps < had:
		_play("jump", car.pos, 0.6)
		car.tally("jumps")
	_walls(car)
	_obstacles(car)
	_solids(car)
	var landing := car.settle(dt)
	car.rest_lance()
	if landing > 5.0:
		_play("thud", car.pos, landing / 25.0)


## Jump points lying about. The host decides who gets them.
func _pickups(dt: float) -> void:
	for k in map.pickups:
		if k.wait > 0.0:
			k.wait = maxf(0.0, k.wait - dt)
			continue
		if phase != Phase.FIGHT:
			continue
		var h := map.ground(k.pos)
		for car in cars:
			var room := car.blocks < Rules.BLOCK_MAX if k.block else car.jumps < Rules.JUMP_MAX
			if car.alive() and room and absf(car.y - h) < 1.5 and car.pos.distance_to(k.pos) < Rules.PICKUP_RADIUS:
				if k.block:
					car.blocks += 1
				else:
					car.jumps += 1
				k.wait = Rules.PICKUP_RESPAWN
				car.tally("pickups")
				_play("pickup", k.pos, 0.6)
				_popup(_over(car), "+1 BLOCK" if k.block else "+1 JUMP", Color(0.45, 0.8, 1.0) if k.block else Color(0.5, 1.0, 0.6), 0.9)
				break


## Drawn at random for a match. Then everybody moves on one start, clockwise seen
## from above, each round, so nobody keeps the best or the worst one.
func _choose_starts() -> void:
	var n := cars.size()
	if starts.size() != n:
		starts = PackedInt32Array(range(n))
		for i in range(n - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var other := starts[i]
			starts[i] = starts[j]
			starts[j] = other
		return
	for i in n:
		starts[i] = (starts[i] + 1) % n


func _to_starts() -> void:
	for i in cars.size():
		var p := map.spawn(starts[i], cars.size())
		cars[i].reset(p, (-p).angle())
		cars[i].held = 0.0
		cars[i].points = 0.0
		if cars[i].driver is PlayerDriver:
			(cars[i].driver as PlayerDriver).reset()


## Client side of start_round(): the host has chosen the layout and the starts.
func follow_round(number: int, obstacles: Array[ArenaMap.Obstacle], pickups: Array[ArenaMap.Pickup], p_starts: PackedInt32Array) -> void:
	round_no = number
	starts = p_starts
	map.obstacles = obstacles
	map.pickups = pickups
	obstacles_changed.emit()
	_to_starts()
	phase = Phase.COUNTDOWN
	timer = 3.0


func update_lances() -> void:
	_lances()


func _walls(car: Car) -> void:
	for n in ArenaMap.NORMALS:
		var depth := car.pos.dot(n) + Rules.CAR_RADIUS - map.wall_distance(n)
		if depth > 0.0:
			car.pos -= n * depth
			var into := car.vel.dot(n)
			if into > 0.0:
				car.vel -= n * into * (1.0 + Rules.WALL_BOUNCE)
				if into > 3.0:
					_play("thud", car.pos, into / 25.0)
					_jolt(car, n, into)
				if into > 6.0:
					car.tally("crashes")


func _obstacles(car: Car) -> void:
	for o in map.obstacles:
		if car.y > o.top() - 0.15:
			continue  # Jumped clean over it.
		var d := car.pos - o.pos
		var reach := o.radius + Rules.CAR_RADIUS
		if d.length_squared() >= reach * reach:
			continue
		var out := d.normalized() if d.length() > 0.001 else Vector2.RIGHT
		if o.kind == ArenaMap.Kind.BUMPER and not car.grounded and car.vy < -1.0 and car.y > o.top() - 0.6 and d.length() < o.radius + Rules.CAR_RADIUS * 0.7:
			# Came down on top of it: up again, higher.
			car.y = o.top()
			car.vy = Rules.BUMPER_LIFT
			if car.vel.length() < Rules.BUMPER_SLIDE:
				car.vel = (car.vel.normalized() if car.vel.length() > 0.5 else out) * Rules.BUMPER_SLIDE
			_play("boing", o.pos, 1.0)
			car.tally("bounces")
			continue
		car.pos = o.pos + out * reach
		var into := -car.vel.dot(out)
		if into <= 0.0:
			continue
		var bounce := Rules.WALL_BOUNCE
		if o.kind == ArenaMap.Kind.TYRES:
			bounce = Rules.TYRE_BOUNCE
		car.vel += out * into * (1.0 + bounce)
		if o.kind == ArenaMap.Kind.BUMPER and into > 1.0:
			car.vel += out * maxf(0.0, Rules.BUMPER_KICK - car.vel.dot(out))
			_play("boing", o.pos, 0.6)
			car.tally("bounces")
			_jolt(car, -out, 12.0)
		elif into > 3.0:
			_play("thud", car.pos, into / 25.0)
			_jolt(car, -out, into)


## The sides of decks and ramps.
func _solids(car: Car) -> void:
	for s in map.solids:
		var near := s.nearest(car.pos)
		var d := car.pos - near
		if d.length_squared() >= Rules.CAR_RADIUS * Rules.CAR_RADIUS or s.height_at(near) <= car.y + Rules.STEP:
			continue
		var out := d.normalized()
		var depth := Rules.CAR_RADIUS - d.length()
		if d == Vector2.ZERO:
			# The middle is inside: leave by the nearest side.
			var gaps := {
				Vector2.LEFT: near.x - s.rect.position.x, Vector2.RIGHT: s.rect.end.x - near.x,
				Vector2.UP: near.y - s.rect.position.y, Vector2.DOWN: s.rect.end.y - near.y,
			}
			out = Vector2.LEFT
			for side: Vector2 in gaps:
				if gaps[side] < gaps[out]:
					out = side
			depth = gaps[out] + Rules.CAR_RADIUS
		car.pos += out * depth
		var into := -car.vel.dot(out)
		if into > 0.0:
			car.vel += out * into * (1.0 + Rules.WALL_BOUNCE)
			if into > 3.0:
				_play("thud", car.pos, into / 25.0)
				_jolt(car, -out, into)


## Where the business end of a's lance touches b: {offset, height}, or empty.
func _contact(a: Car, b: Car) -> Dictionary:
	var rel := b.pos - a.pos
	if rel.length() > Rules.LANCE_LENGTH + Rules.CAR_RADIUS:
		return {}
	var from := a.lance_origin()
	var dir := a.lance_dir3()
	var touching := false
	for i in 5:
		var p := from + dir * (Rules.LANCE_LENGTH - Rules.LANCE_HEAD * i / 4.0)
		var up := p.y - b.y
		if up >= 0.0 and up <= Rules.BODY_TOP and Vector2(p.x, p.z).distance_to(b.pos) < Rules.CAR_RADIUS:
			touching = true
			if map.lance_obstructed(from, p):
				return {}
			break
	if not touching:
		return {}
	var along := rel.dot(a.lance_dir())
	return {"offset": rel.cross(a.lance_dir()), "height": from.y - b.y + tan(a.lance_pitch) * along}


## All strikes in a tick are measured before any is applied, so when two lances
## land together both of them count.
func _lances() -> void:
	var strikes: Array[Dictionary] = []
	for a in cars:
		a.lance_blocked = false
		if not a.alive():
			continue
		var flat := a.lance_dir()
		var dir := a.lance_dir3()
		var reach := Rules.LANCE_LENGTH * cos(a.lance_pitch)
		for b in cars:
			if b == a or not b.alive():
				continue
			if not replica and a.lance_cooldown <= 0.0 and a.guard <= 0.0 and phase == Phase.FIGHT:
				var closing := Rules.closing_speed(a.vel3(), b.vel3(), dir)
				if closing > Rules.STRIKE_MIN_SPEED:
					var touch := _contact(a, b)
					if not touch.is_empty():
						strikes.append({"a": a, "b": b, "dir": dir, "closing": closing, "offset": touch.offset, "height": touch.height, "wreck": a.wrecked(),
							"brought": clampf(a.vel3().dot(dir) / closing, 0.0, 1.0)})
						break
			var rel := b.pos - a.pos
			var along := rel.dot(flat)
			var shaft := clampf(along, 0.0, reach)
			if Vector2(along - shaft, rel.cross(flat)).length() < Rules.CAR_RADIUS * 0.8:
				var up := a.y - b.y + LANCE_UP + tan(a.lance_pitch) * shaft
				if up > 0.0 and up < Rules.BODY_TOP:
					a.lance_blocked = true
		if map.lance_obstructed(a.lance_origin(), a.lance_origin() + dir * Rules.LANCE_LENGTH):
			a.lance_blocked = true
	for s in strikes:
		if s.b.driver is RemoteDriver and s.b.guard <= 0.0:
			# Their block may be on its way.
			s.a.lance_cooldown = Rules.STRIKE_COOLDOWN
			s.left = Rules.LATE_GUARD
			_late.append(s)
		else:
			_apply_strike(s.a, s.b, s.dir, s.closing, s.offset, s.height, s.wreck, s.brought)


## A lance dragged along the ground throws sparks and leaves a burning trail.
func _drag_lances(dt: float) -> void:
	for car in cars:
		# A lance that is recovering, blocking or in somebody's way is held up.
		if phase != Phase.FIGHT or not car.lance_down or car.lance_cooldown > 0.0 or car.guard > 0.0 or car.lance_blocked:
			_drags.erase(car)
			continue
		var tip := car.lance_origin() + car.lance_dir3() * Rules.LANCE_LENGTH
		var d: Dictionary = _drags.get_or_add(car, {"from": tip, "time": 0.0, "count": 0})
		d.time += dt
		var gone := tip.distance_to(d.from)
		if gone >= Rules.DRAG_STEP:
			if absf(tip.y - d.from.y) < Rules.STEP:  # Else it dropped off an edge.
				trail.append({"a": d.from, "b": tip, "by": car, "left": Rules.TRAIL_TIME})
				_fx("trail", [d.from, tip])
				if d.count % 3 == 0:
					_play("scrape", car.pos, 0.2)
				d.count += 1
			d.from = tip
			d.time = 0.0
		elif d.time > Rules.DRAG_STEP / Rules.DRAG_SPEED:
			d.from = tip
			d.time = 0.0


## Trails hurt every working car that touches them, except whoever made them:
## with the lance in front, they drive over their own at once.
func _burn(dt: float) -> void:
	for t: Dictionary in trail:
		t.left -= dt
	trail = trail.filter(func(t: Dictionary) -> bool: return t.left > 0.0)
	if phase != Phase.FIGHT:
		return
	for car in cars:
		if car.singed > 0.0 or not car.alive() or car.wrecked():
			continue
		for t in trail:
			if t.by == car or absf(car.y - minf(t.a.y, t.b.y)) > Rules.TRAIL_CLEAR:
				continue
			var near := Geometry2D.get_closest_point_to_segment(car.pos, Vector2(t.a.x, t.a.z), Vector2(t.b.x, t.b.z))
			if near.distance_to(car.pos) > Rules.TRAIL_REACH:
				continue
			car.singed = Rules.TRAIL_WAIT
			var amount := Rules.TRAIL_DAMAGE / _toughness
			_hurt(t.by, car, 0.0, amount)
			_play("zap", car.pos, 0.6)
			_sparks(Vector3(near.x, car.y + 0.3, near.y), 14)
			_popup(_over(car), "%d burn" % roundi(amount), Color(1, 0.6, 0.2), 0.9)
			_after_damage(car, true, false, Vector2.ZERO, 0.0)
			break


func _settle_late(dt: float) -> void:
	for s: Dictionary in _late.duplicate():
		s.left -= dt
		if s.left <= 0.0 or s.b.guard > 0.0:
			_late.erase(s)
			if phase == Phase.FIGHT and s.b.alive():
				_apply_strike(s.a, s.b, s.dir, s.closing, s.offset, s.height, s.wreck, s.brought)


func _apply_strike(a: Car, b: Car, dir3: Vector3, closing: float, offset: float, height: float, from_wreck: bool, brought: float) -> void:
	var dir := Vector2(dir3.x, dir3.z)
	var fall := b.vy - a.vy
	var dmg := Rules.strike_damage(closing, offset, height)
	dmg.car /= _toughness
	if from_wreck:
		dmg.rider *= Rules.WRECK_LANCE_DAMAGE
		dmg.car *= Rules.WRECK_LANCE_DAMAGE
	var held := b.guard_against(dir3, brought)
	var ran_into := brought < Rules.GUARD_FAIR and b.guard > 0.0
	if held.share > 0.0:
		_fx("guarded", [cars.find(b), held.perfect])
		b.tally("wasted", -1.0)
		if held.share >= Rules.BLOCK_WINS:
			b.tally("blocked")
	if held.perfect:
		# Only what the attacker brought goes back, not the blocker's own speed.
		dmg.rider *= brought
		dmg.car *= brought
		_throw_back(a, b, dir, closing, dmg)
		return
	dmg.rider *= 1.0 - held.share
	dmg.car *= 1.0 - held.share
	var was_alive := b.alive()
	var was_wrecked := b.wrecked()
	var before := a.points
	_hurt(a, b, dmg.rider, dmg.car)
	var did := a.points - before - (0.0 if b.alive() else Rules.KNOCKOUT_POINTS)
	a.tally("hits")
	a.stats.best_hit = maxf(a.stats.get("best_hit", 0.0), did)
	if dmg.clean:
		a.tally("clean")
	if dmg.face:
		a.tally("face")
	if dir.normalized().dot(b.forward()) > 0.7:
		a.tally("behind")
	if fall > 6.0 and dir3.y < -0.25:
		a.tally("above")
	a.lance_cooldown = Rules.STRIKE_COOLDOWN
	a.since_contact = 0.0
	b.since_contact = 0.0
	a.vel -= dir * closing * Rules.STRIKE_KICK
	b.vel += dir * closing * Rules.STRIKE_KICK
	# A stab downwards breaks the fall.
	a.vy -= dir3.y * closing * Rules.STRIKE_KICK
	if a.vy > 0.0:
		a.grounded = false
	b.yaw_vel += clampf(offset * closing * 0.25, -6.0, 6.0)
	_jolt(b, dir, closing)

	var at := b.pos - dir * 0.6
	var power := clampf(closing / 28.0, 0.15, 1.0)
	var clean: bool = dmg.clean
	_hitstop = maxf(_hitstop, power * (0.11 if clean else 0.05))
	_shake(at, power * (1.0 if clean else 0.6))
	_play("clang", at, power)
	if clean:
		_play("crunch", at, power)
	_sparks(Vector3(at.x, b.y + clampf(height, 0.3, Rules.BODY_TOP), at.y), int(12 + 40 * power))
	var label := "%d" % roundi(dmg.rider if clean else dmg.car)
	if ran_into:
		label = "RAN INTO IT! " + label
	elif held.share > 0.0:
		label = "BLOCKED %d%%  %s" % [roundi(held.share * 100.0), label]
	elif clean and fall > 6.0 and dir3.y < -0.25:
		label = "FROM ABOVE! " + label
	elif dmg.face:
		label = "IN THE FACE! " + label
	elif from_wreck:
		label = "IMPALED! " + label
	elif clean:
		label = "CLEAN HIT! " + label
	else:
		label += " glance"
	_popup(_over(b), label, a.color.lightened(0.55), 1.0 + power * 0.5)
	_after_damage(b, was_alive, was_wrecked, dir, closing)
	if held.share >= Rules.BLOCK_WINS and b.alive():
		_clash(a, b, dir, closing, {})


## Their lances lock for a moment. Then the attacker is thrown off, or, if they
## block back in time, the blocker is. `back` is the damage a perfect block returns.
func _clash(a: Car, b: Car, dir: Vector2, closing: float, back: Dictionary) -> void:
	if not a.alive():
		return  # Both lances landed at once.
	# Neither gets any closer meanwhile.
	var shared := (a.vel + b.vel) * 0.5
	a.vel = shared
	b.vel = shared
	a.clash = Rules.CLASH_TIME
	a.clash_early = Rules.CLASH_EARLY
	if a.driver is RemoteDriver:
		# They see it later, and their block takes a while to get here.
		a.clash += Rules.LATE_GUARD
		a.clash_early += Rules.LATE_GUARD
	b.lance_cooldown = maxf(b.lance_cooldown, a.clash)  # Locked too.
	_clashes.append({"a": a, "b": b, "dir": dir, "closing": closing, "back": back, "spark": 0.0})
	if a.blocks > 0 and a.guard_wait < a.clash:
		_fx("cue", [cars.find(a), a.clash])
	clashed.emit(a, "locked")


func _settle_clashes(dt: float) -> void:
	for s: Dictionary in _clashes.duplicate():
		var a: Car = s.a
		var b: Car = s.b
		a.clash = maxf(0.0, a.clash - dt)
		s.spark -= dt
		if s.spark <= 0.0:
			# Lances grinding where they meet, for as long as it is undecided.
			s.spark = 0.05
			var mid := (a.pos + b.pos) * 0.5
			_sparks(Vector3(mid.x, (a.y + b.y) * 0.5 + Rules.LANCE_HEIGHT, mid.y), 10)
		if phase != Phase.FIGHT or not a.alive() or not b.alive():
			a.clash = 0.0
			_clashes.erase(s)
		elif a.guard > 0.0:
			a.clash = 0.0
			_clashes.erase(s)
			_fx("guarded", [cars.find(a), true])
			_popup(_over(a), "BLOCK CANCELLED!", Color(1.0, 0.95, 0.6), 1.6)
			_play("parry", a.pos, 1.0)
			# Their shield is gone, and their lance is no danger for a while either.
			b.guard = 0.0
			b.lance_cooldown = Rules.STRIKE_COOLDOWN
			_throw_off(b, s.dir)
			_fx("cue", [cars.find(a), 0.0])
			clashed.emit(a, "cancelled")
			a.tally("cancels")
			a.tally("wasted", -1.0)
		elif a.clash <= 0.0:
			_clashes.erase(s)
			_throw_off(a, -s.dir)
			clashed.emit(a, "thrown")
			if not s.back.is_empty():
				var was_wrecked := a.wrecked()
				_hurt(b, a, s.back.rider, s.back.car)
				_popup(_over(a), "%d back!" % roundi(maxf(s.back.rider, s.back.car)), b.color.lightened(0.55), 1.3)
				_after_damage(a, true, was_wrecked, -s.dir, s.closing)


## Lost a block: bounced away as if off a pinball bumper.
func _throw_off(car: Car, out: Vector2) -> void:
	car.vel += out * maxf(0.0, Rules.BLOCK_KICK - car.vel.dot(out))
	car.since_contact = 0.0
	_play("boing", car.pos, 0.6)
	_jolt(car, out, 12.0)


## A perfect block: the strike goes back to whoever made it, unless they cancel it.
func _throw_back(a: Car, b: Car, dir: Vector2, closing: float, dmg: Dictionary) -> void:
	a.lance_cooldown = Rules.STRIKE_COOLDOWN
	a.since_contact = 0.0
	b.since_contact = 0.0
	var power := clampf(closing / 28.0, 0.3, 1.0)
	_hitstop = maxf(_hitstop, power * 0.12)
	_shake(a.pos, power)
	_play("parry", b.pos, 1.0)
	_jolt(a, -dir, closing)
	var at := b.pos - dir * 1.4
	_sparks(Vector3(at.x, b.y + Rules.LANCE_HEIGHT, at.y), int(20 + 40 * power))
	_popup(_over(b), "PERFECT BLOCK!", Color(1.0, 0.95, 0.6), 1.6)
	_clash(a, b, dir, closing, dmg)


func _bump(a: Car, b: Car) -> void:
	var d := b.pos - a.pos
	var dist := d.length()
	if dist >= Rules.CAR_RADIUS * 2.0 or absf(a.y - b.y) >= Rules.STACK:
		return
	if absf(a.y - b.y) > Rules.STACK * 0.5:
		var top := a if a.y > b.y else b
		var under := b if top == a else a
		if top.vy < under.vy - 1.0:
			_stomp(top, under)
			return
	var n := d / dist if dist > 0.001 else Vector2.RIGHT
	var fix := n * (Rules.CAR_RADIUS * 2.0 - dist) * 0.5
	a.pos -= fix
	b.pos += fix
	var closing := (a.vel - b.vel).dot(n)
	if closing <= 0.0:
		return
	var dmg := Rules.ram_damage(a.vel, b.vel, n) / _toughness
	var impulse := n * closing * (1.0 + Rules.CAR_BOUNCE) * 0.5
	var spin := (a.vel - b.vel).cross(n) * 0.12
	a.vel -= impulse
	b.vel += impulse
	a.yaw_vel -= spin
	b.yaw_vel -= spin
	a.since_contact = 0.0
	b.since_contact = 0.0
	if closing < 1.5:
		return
	var at := (a.pos + b.pos) * 0.5
	var power := clampf(closing / 28.0, 0.05, 1.0)
	_jolt(a, -n, closing)
	_jolt(b, n, closing)
	_play("thud", at, power)
	if replica or dmg == Vector2.ZERO or phase != Phase.FIGHT:
		return
	_play("crunch", at, power * 0.8)
	_shake(at, power * 0.8)
	_hitstop = maxf(_hitstop, power * 0.06)
	_sparks(Vector3(at.x, a.y + 0.5, at.y), int(8 + 20 * power))
	for pair: Array in [[a, dmg.x, -n, b], [b, dmg.y, n, a]]:
		var car: Car = pair[0]
		var amount: float = pair[1]
		var was_alive := car.alive()
		var was_wrecked := car.wrecked()
		if was_alive:
			_hurt(pair[3], car, 0.0, amount, true)
			(pair[3] as Car).tally("ram", amount)
			if amount >= 3.0:
				_popup(_over(car), "%d ram" % roundi(amount), Color(1, 0.5, 0.3), 0.9)
			_after_damage(car, was_alive, was_wrecked, pair[2], closing)


## Landing on somebody: they take it like a ram, and you bounce off.
func _stomp(top: Car, under: Car) -> void:
	var speed := under.vy - top.vy
	top.y = under.y + Rules.STACK
	top.vy = maxf(Rules.STOMP_BOUNCE, speed * 0.35)
	top.grounded = false
	# Slide off rather than bouncing on the same spot.
	var away := top.pos - under.pos
	top.vel += (away.normalized() if away.length() > 0.01 else top.forward()) * 2.0
	top.since_contact = 0.0
	under.since_contact = 0.0
	var amount := maxf(0.0, speed - Rules.RAM_MIN_SPEED) * Rules.RAM_DAMAGE / _toughness
	_play("thud", top.pos, speed / 20.0)
	_shake(top.pos, clampf(speed / 25.0, 0.1, 0.8))
	if replica or amount <= 0.0 or phase != Phase.FIGHT or not under.alive():
		return
	_play("crunch", under.pos, speed / 25.0)
	_sparks(Vector3(under.pos.x, under.y + 1.2, under.pos.y), int(8 + speed))
	var was_wrecked := under.wrecked()
	_hurt(top, under, 0.0, amount, true)
	top.tally("above")
	_popup(_over(under), "STOMP! %d" % roundi(amount), Color(1, 0.6, 0.3), 1.2)
	_after_damage(under, true, was_wrecked, -away.normalized(), speed)


## Where text about a car appears.
func _over(car: Car) -> Vector3:
	return Vector3(car.pos.x, car.y + 2.6, car.pos.y)


## Damage, and the points for it: only for what there was left to take.
func _hurt(by: Car, car: Car, to_rider: float, to_car: float, spill := false) -> void:
	var had := car.rider_hp + car.car_hp
	var was_alive := car.alive()
	car.hurt_rider(to_rider)
	car.hurt_car(to_car, spill)
	var did := had - car.rider_hp - car.car_hp
	car.tally("taken", did)
	by.tally("dealt", did)
	if was_alive and not car.alive():
		by.tally("knockouts")
	if not by.alive():
		return
	by.points += did
	if was_alive and not car.alive():
		by.points += Rules.KNOCKOUT_POINTS
		if not map.has_hill():
			_popup(_over(by), "KNOCKOUT! +%d" % roundi(Rules.KNOCKOUT_POINTS), Color(1, 0.87, 0.4), 1.5)


func _after_damage(car: Car, was_alive: bool, was_wrecked: bool, dir: Vector2, speed: float) -> void:
	if was_alive and not car.alive():
		_fx("unseat", [cars.find(car), dir, speed])
		_popup(_over(car), "UNSEATED!", Color(1, 0.3, 0.3), 1.8)
		_play("cheer")
	elif car.wrecked() and not was_wrecked:
		_popup(_over(car), "WRECKED!", Color(1, 0.55, 0.1), 1.6)
		_play("wreck", car.pos, 1.0)


## How everybody spends their time, for the awards.
func _watch(dt: float) -> void:
	for car in cars:
		if not car.alive():
			continue
		car.tally("seated", dt)
		if car.wrecked():
			continue
		car.tally("metres", car.vel.length() * dt)
		var near: Car
		for c in cars:
			if c != car and c.alive() and (near == null or c.pos.distance_to(car.pos) < near.pos.distance_to(car.pos)):
				near = c
		if near and car.vel.dot((near.pos - car.pos).normalized()) < -5.0:
			car.tally("fled", dt)


func _check_round(_dt: float) -> void:
	var standing: Array[Car] = []
	var all_wrecked := true
	for c in cars:
		if c.alive():
			standing.append(c)
			if not c.wrecked():
				all_wrecked = false
	if standing.size() <= 1:
		_end_round(standing[0] if standing.size() == 1 else null, "", "Last one seated" if standing.size() == 1 else "Nobody left in their seat")
		return
	# Nobody is in control any more: a last bit of chaos, then points decide.
	if all_wrecked and not _broken:
		_broken = true
		if clock > Rules.WRECKED_TIME:
			clock = Rules.WRECKED_TIME
			_last_call = true
			_say("EVERY CAR IS BROKEN", 2.5, "%d seconds left, then most points wins" % roundi(clock))
	_call_time("Most points wins when time runs out")
	if clock <= 0.0:
		var order := by_points()
		var gap := order[0].points - order[1].points
		var tie := gap < 0.5
		var why := "Most points: %d to %d" % [roundi(order[0].points), roundi(order[1].points)]
		if tie and absf(order[0].rider_hp - order[1].rider_hp) >= 0.5:
			tie = false
			why = "Level on points, healthier rider"
		_end_round(null if tie else order[0], "TIME! ", "Level on points and health" if tie else why)


## Whoever is still seated, best first: by points, or if level by the rider's health.
func by_points() -> Array[Car]:
	var order := cars.filter(func(c: Car) -> bool: return c.alive())
	order.sort_custom(func(x: Car, y: Car) -> bool:
		return x.points > y.points if absf(x.points - y.points) >= 0.5 else x.rider_hp > y.rider_hp)
	return order


func _call_time(rule: String) -> void:
	if not _last_call and clock > 0.0 and clock <= Rules.LAST_CALL:
		_last_call = true
		_say("%d SECONDS LEFT" % roundi(Rules.LAST_CALL), 2.5, rule)


# --- King of the hill ---------------------------------------------------------

## Working cars on the hill. One is its king; more, and nobody is. A broken car
## is only in the way.
func on_hill() -> Array[Car]:
	return cars.filter(func(c: Car) -> bool: return c.alive() and not c.wrecked() and map.on_hill(c.pos, c.y))


## Seconds on the hill that win the round.
func hold_time() -> float:
	return Rules.HILL_HOLD_MELEE if cars.size() > 2 else Rules.HILL_HOLD


func _check_hill(dt: float) -> void:
	for car in cars:
		if car.alive() and not car.wrecked():
			continue
		if car.back <= 0.0:
			car.back = Rules.HILL_TOW if car.alive() else Rules.HILL_BACK
		elif not car.alive():
			car.back = minf(car.back, Rules.HILL_BACK)  # Unseated from a wreck.
		car.back -= dt
		if car.back <= 0.0:
			_bring_back(car)
	var up := on_hill()
	if up.size() == 1:
		up[0].held += dt
		up[0].tally("hill", dt)
		if up[0].held >= hold_time():
			_end_round(up[0], "", "%d seconds alone on the hill" % roundi(hold_time()))
			return
	_call_time("Longest on the hill wins when time runs out")
	if clock <= 0.0:
		var order := cars.duplicate()
		order.sort_custom(func(x: Car, y: Car) -> bool: return x.held > y.held)
		var tie: bool = order[0].held - order[1].held < 0.05
		_end_round(null if tie else order[0], "TIME! ", "Level on the hill" if tie else "Longest on the hill: %.1f s to %.1f s" % [order[0].held, order[1].held])


## A fresh car at whichever start is furthest from everybody else.
func _bring_back(car: Car) -> void:
	var best := Vector2.ZERO
	var most := -1.0
	for i in 4:
		var p := map.spawn(i, 4)
		var room := INF
		for c in cars:
			if c != car:
				room = minf(room, c.pos.distance_to(p))
		if room > most:
			most = room
			best = p
	# Nothing that was under way still applies to them.
	_late = _late.filter(func(s: Dictionary) -> bool: return s.a != car and s.b != car)
	_clashes = _clashes.filter(func(s: Dictionary) -> bool: return s.a != car and s.b != car)
	car.reset(best, (-best).angle())
	_fx("back", [cars.find(car), car.heading])
	_play("pickup", best, 0.8)


func _end_round(winner: Car, prefix: String, why: String) -> void:
	phase = Phase.ROUND_END
	timer = 3.5
	if winner == null:
		_say(prefix + "DRAW", 3.0, why)
		return
	var i := cars.find(winner)
	var plural := "" if winner.display_name == "YOU" else "S"
	scores[i] += 1
	_play("cheer")
	if scores[i] >= WINS_NEEDED and not endless:
		phase = Phase.MATCH_END
		_say(prefix + "%s WIN%s THE MATCH" % [winner.display_name, plural], 9999.0, why)
		_fx("won", [Awards.give(cars)])
	else:
		_say(prefix + "%s TAKE%s THE ROUND" % [winner.display_name, plural], 3.0, why)


# --- Effects ------------------------------------------------------------------
# Everything seen or heard goes through _fx, so an online host can pass it on.

func _fx(kind: String, args: Array) -> void:
	if replica:
		return
	effect.emit(kind, args)
	show_effect(kind, args)


func show_effect(kind: String, args: Array) -> void:
	match kind:
		"play":
			if sfx:
				sfx.play(args[0], args[1], args[2])
		"popup":
			_draw_popup(args[0], args[1], args[2], args[3])
		"sparks":
			_draw_sparks(args[0], args[1])
		"trail":
			_draw_trail(args[0], args[1])
		"shake":
			shake.emit(args[0], args[1])
		"say":
			message.emit(args[0], args[1], args[2])
		"jolt":
			cars[args[0]].jolt(args[1], args[2])
		"guarded":
			cars[args[0]].guarded(args[1])
		"cue":
			# Only for whoever is playing that car on this screen.
			var told := cars[args[0]]
			if told.driver is PlayerDriver:
				told.cue = args[1]
				if sfx and told.cue > 0.0:
					sfx.play("alert")
		"unseat":
			cars[args[0]].unseat(args[1], args[2])
		"back":
			var car := cars[args[0]]
			car.remount()
			if car.driver is PlayerDriver:
				(car.driver as PlayerDriver).fresh_start(args[1])
		"won":
			match_finished.emit(args[0])


func _play(sound: String, at := Vector2.INF, power := 1.0) -> void:
	_fx("play", [sound, at, power])


func _popup(at: Vector3, text: String, color: Color, size: float) -> void:
	_fx("popup", [at, text, color, size])


func _sparks(at: Vector3, amount: int) -> void:
	_fx("sparks", [at, amount])


func _shake(at: Vector2, amount: float) -> void:
	_fx("shake", [at, amount])


func _say(text: String, seconds: float, why := "") -> void:
	_fx("say", [text, seconds, why])


func _jolt(car: Car, dir: Vector2, strength: float) -> void:
	_fx("jolt", [cars.find(car), dir, strength])


func _draw_popup(at: Vector3, text: String, color: Color, size: float) -> void:
	if not is_inside_tree():
		return
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.outline_modulate = Color(0.05, 0.03, 0.08)
	l.outline_size = 18
	l.font_size = 72
	l.pixel_size = 0.0065 * size
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = at + Vector3(randf_range(-0.6, 0.6), randf() * 0.8, 0)
	add_child(l)
	var t := l.create_tween()
	t.tween_property(l, "position:y", l.position.y + 2.0, 1.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.4).set_delay(0.8)
	t.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.4).set_delay(0.8)
	t.tween_callback(l.queue_free)


func _draw_sparks(at: Vector3, amount: int) -> void:
	if not is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.6
	p.position = at
	p.direction = Vector3.UP
	p.spread = 85
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 11.0
	p.gravity = Vector3(0, -18, 0)
	p.scale_amount_min = 0.5
	var m := BoxMesh.new()
	m.size = Vector3.ONE * 0.09
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0.8, 0.35)
	m.material = mat
	p.mesh = m
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## A piece of burning ground: a glowing strip that narrows as it dies, with embers.
func _draw_trail(a: Vector3, b: Vector3) -> void:
	if not is_inside_tree():
		return
	_draw_sparks(b, 6)
	if _ember_mat == null:
		_ember_mat = StandardMaterial3D.new()
		_ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ember_mat.albedo_color = Color(1.0, 0.45, 0.1)
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP).normalized()
	var strip := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(a.distance_to(b) + 0.1, 0.04, 0.3)
	box.material = _ember_mat
	strip.mesh = box
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strip.transform = Transform3D(Basis(along, side.cross(along), side), (a + b) * 0.5 + Vector3.DOWN * (Rules.LANCE_REST - 0.02))
	add_child(strip)
	var p := CPUParticles3D.new()
	p.amount = 5
	p.lifetime = 0.5
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(box.size.x * 0.5, 0.02, 0.1)
	p.direction = Vector3.UP
	p.spread = 30
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, -4, 0)
	var dot := BoxMesh.new()
	dot.size = Vector3.ONE * 0.08
	dot.material = _ember_mat
	p.mesh = dot
	strip.add_child(p)
	var t := strip.create_tween()
	t.tween_property(strip, "scale:z", 0.25, Rules.TRAIL_TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	t.tween_callback(strip.queue_free)

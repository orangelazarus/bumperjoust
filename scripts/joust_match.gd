class_name JoustMatch
extends Node3D
## Runs the simulation and the rounds. Call step() directly to run it without
## a display (see tests/).

signal message(text: String, seconds: float)
signal shake(pos: Vector2, amount: float)
signal match_finished(winner: Car)
signal obstacles_changed
signal effect(kind: String, args: Array)

enum Phase { COUNTDOWN, FIGHT, ROUND_END, MATCH_END }

const WINS_NEEDED := 3
const ROUND_TIME := 99.0

var map: ArenaMap
var rng := RandomNumberGenerator.new()
var cars: Array[Car] = []
var scores: Array[int] = []
var phase := Phase.COUNTDOWN
var timer := 0.0
var clock := ROUND_TIME
var round_no := 0
var endless := false         ## Menu backdrop: never declare a match winner.
var sfx: Sfx
var online := false          ## A NetSession calls step(); no freeze frames.
var replica := false         ## Following a remote host: move cars, judge nothing.
var ping_ms := -1
var _hitstop := 0.0
var _toughness := 1.0
var _count := 0
var _stalemate := 0.0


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
	obstacles_changed.emit()
	var n := cars.size()
	for i in n:
		var p := map.spawn(i, n)
		cars[i].reset(p, (-p).angle())
		if cars[i].driver is PlayerDriver:
			(cars[i].driver as PlayerDriver).reset()
	phase = Phase.COUNTDOWN
	timer = 3.0
	_count = 4
	# Big arenas take longer to cross.
	clock = ROUND_TIME * clampf(map.half_x / 30.0, 1.0, 1.5)
	_stalemate = 0.0
	_hitstop = 0.0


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
				_say("JOUST!", 1.0)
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
		if phase == Phase.COUNTDOWN or not car.alive():
			car.throttle = 0.0
			car.steer = 0.0
		car.integrate(dt)
		_walls(car)
		_obstacles(car)
	_lances()
	for i in cars.size():
		for j in range(i + 1, cars.size()):
			_bump(cars[i], cars[j])
	for car in cars:
		car.sync_visuals(dt)
	if phase == Phase.FIGHT:
		_check_round(dt)


## Movement and collisions only, no damage: how a client predicts the match.
## Takes the inputs already on the cars.
func advance(dt: float) -> void:
	for car in cars:
		if phase == Phase.COUNTDOWN or not car.alive():
			car.throttle = 0.0
			car.steer = 0.0
		car.integrate(dt)
		_walls(car)
		_obstacles(car)
	for i in cars.size():
		for j in range(i + 1, cars.size()):
			_bump(cars[i], cars[j])


## Client side of start_round(): the host has chosen the layout.
func follow_round(number: int, obstacles: Array[ArenaMap.Obstacle]) -> void:
	round_no = number
	map.obstacles = obstacles
	obstacles_changed.emit()
	for i in cars.size():
		var p := map.spawn(i, cars.size())
		cars[i].reset(p, (-p).angle())
		if cars[i].driver is PlayerDriver:
			(cars[i].driver as PlayerDriver).reset()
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


func _obstacles(car: Car) -> void:
	for o in map.obstacles:
		var d := car.pos - o.pos
		var reach := o.radius + Rules.CAR_RADIUS
		if d.length_squared() >= reach * reach:
			continue
		var out := d.normalized() if d.length() > 0.001 else Vector2.RIGHT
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
			_jolt(car, -out, 12.0)
		elif into > 3.0:
			_play("thud", car.pos, into / 25.0)
			_jolt(car, -out, into)


## All strikes in a tick are measured before any is applied, so when two lances
## land together both of them count.
func _lances() -> void:
	var strikes: Array[Dictionary] = []
	for a in cars:
		a.lance_blocked = false
		if not a.alive():
			continue
		var dir := a.lance_dir()
		for b in cars:
			if b == a or not b.alive():
				continue
			var along := (b.pos - a.pos).dot(dir)
			var offset := (b.pos - a.pos).cross(dir)
			var head := clampf(along, Rules.LANCE_LENGTH - Rules.LANCE_HEAD, Rules.LANCE_LENGTH)
			var touching := Vector2(along - head, offset).length() < Rules.CAR_RADIUS
			var closing := Rules.closing_speed(a.vel, b.vel, dir)
			if touching and map.lance_obstructed(a.pos, a.pos + dir * head):
				touching = false
			if not replica and touching and closing > Rules.STRIKE_MIN_SPEED and a.lance_cooldown <= 0.0 and phase == Phase.FIGHT:
				strikes.append({"a": a, "b": b, "dir": dir, "closing": closing, "offset": offset, "wreck": a.wrecked()})
				break
			var shaft := clampf(along, 0.0, Rules.LANCE_LENGTH)
			if Vector2(along - shaft, offset).length() < Rules.CAR_RADIUS * 0.8:
				a.lance_blocked = true
		if map.lance_obstructed(a.pos, a.lance_tip()):
			a.lance_blocked = true
	for s in strikes:
		_apply_strike(s.a, s.b, s.dir, s.closing, s.offset, s.wreck)


func _apply_strike(a: Car, b: Car, dir: Vector2, closing: float, offset: float, from_wreck: bool) -> void:
	var dmg := Rules.strike_damage(closing, offset)
	dmg.car /= _toughness
	if from_wreck:
		dmg.rider *= Rules.WRECK_LANCE_DAMAGE
		dmg.car *= Rules.WRECK_LANCE_DAMAGE
	var was_alive := b.alive()
	var was_wrecked := b.wrecked()
	b.hurt_rider(dmg.rider)
	b.hurt_car(dmg.car)
	a.lance_cooldown = Rules.STRIKE_COOLDOWN
	a.since_contact = 0.0
	b.since_contact = 0.0
	a.vel -= dir * closing * Rules.STRIKE_KICK
	b.vel += dir * closing * Rules.STRIKE_KICK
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
	_sparks(at, Car.LANCE_HEIGHT, int(12 + 40 * power))
	var label := "%d" % roundi(dmg.rider if clean else dmg.car)
	if from_wreck:
		label = "IMPALED! " + label
	elif clean:
		label = "CLEAN HIT! " + label
	else:
		label += " glance"
	_popup(at, label, a.color.lightened(0.55), 1.0 + power * 0.5)
	_after_damage(b, was_alive, was_wrecked, dir, closing)


func _bump(a: Car, b: Car) -> void:
	var d := b.pos - a.pos
	var dist := d.length()
	if dist >= Rules.CAR_RADIUS * 2.0:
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
	_sparks(at, 0.5, int(8 + 20 * power))
	for pair: Array in [[a, dmg.x, -n], [b, dmg.y, n]]:
		var car: Car = pair[0]
		var amount: float = pair[1]
		var was_alive := car.alive()
		var was_wrecked := car.wrecked()
		if was_alive:
			car.hurt_car(amount, true)
			if amount >= 3.0:
				_popup(car.pos, "%d ram" % roundi(amount), Color(1, 0.5, 0.3), 0.9)
			_after_damage(car, was_alive, was_wrecked, pair[2], closing)


func _after_damage(car: Car, was_alive: bool, was_wrecked: bool, dir: Vector2, speed: float) -> void:
	if was_alive and not car.alive():
		_fx("unseat", [cars.find(car), dir, speed])
		_popup(car.pos, "UNSEATED!", Color(1, 0.3, 0.3), 1.8)
		_play("cheer")
	elif car.wrecked() and not was_wrecked:
		_popup(car.pos, "WRECKED!", Color(1, 0.55, 0.1), 1.6)
		_play("wreck", car.pos, 1.0)


func _check_round(dt: float) -> void:
	var standing: Array[Car] = []
	var frozen := true
	for c in cars:
		if c.alive():
			standing.append(c)
			if not c.wrecked() or c.vel.length() > 0.3:
				frozen = false
	if standing.size() <= 1:
		_end_round(standing[0] if standing.size() == 1 else null, "")
		return
	# Nobody can drive any more, so no lance can land: the judges decide.
	_stalemate = _stalemate + dt if frozen else 0.0
	if _stalemate > 1.5 or clock <= 0.0:
		standing.sort_custom(func(x: Car, y: Car) -> bool: return x.rider_hp > y.rider_hp)
		var tie := standing[0].rider_hp - standing[1].rider_hp < 0.5
		_end_round(null if tie else standing[0], "TIME! " if clock <= 0.0 else "ALL WRECKED! ")


func _end_round(winner: Car, prefix: String) -> void:
	phase = Phase.ROUND_END
	timer = 3.5
	if winner == null:
		_say(prefix + "DRAW", 3.0)
		return
	var i := cars.find(winner)
	var plural := "" if winner.display_name == "YOU" else "S"
	scores[i] += 1
	_play("cheer")
	if scores[i] >= WINS_NEEDED and not endless:
		phase = Phase.MATCH_END
		_say(prefix + "%s WIN%s THE MATCH" % [winner.display_name, plural], 9999.0)
		_fx("won", [i])
	else:
		_say(prefix + "%s TAKE%s THE ROUND" % [winner.display_name, plural], 3.0)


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
			_draw_sparks(args[0], args[1], args[2])
		"shake":
			shake.emit(args[0], args[1])
		"say":
			message.emit(args[0], args[1])
		"jolt":
			cars[args[0]].jolt(args[1], args[2])
		"unseat":
			cars[args[0]].unseat(args[1], args[2])
		"won":
			match_finished.emit(cars[args[0]])


func _play(sound: String, at := Vector2.INF, power := 1.0) -> void:
	_fx("play", [sound, at, power])


func _popup(at: Vector2, text: String, color: Color, size: float) -> void:
	_fx("popup", [at, text, color, size])


func _sparks(at: Vector2, height: float, amount: int) -> void:
	_fx("sparks", [at, height, amount])


func _shake(at: Vector2, amount: float) -> void:
	_fx("shake", [at, amount])


func _say(text: String, seconds: float) -> void:
	_fx("say", [text, seconds])


func _jolt(car: Car, dir: Vector2, strength: float) -> void:
	_fx("jolt", [cars.find(car), dir, strength])


func _draw_popup(at: Vector2, text: String, color: Color, size: float) -> void:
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
	l.position = Vector3(at.x + randf_range(-0.6, 0.6), 2.6 + randf() * 0.8, at.y)
	add_child(l)
	var t := l.create_tween()
	t.tween_property(l, "position:y", l.position.y + 2.0, 1.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.parallel().tween_property(l, "modulate:a", 0.0, 0.4).set_delay(0.8)
	t.parallel().tween_property(l, "outline_modulate:a", 0.0, 0.4).set_delay(0.8)
	t.tween_callback(l.queue_free)


func _draw_sparks(at: Vector2, height: float, amount: int) -> void:
	if not is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.6
	p.position = Vector3(at.x, height, at.y)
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

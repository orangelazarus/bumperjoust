extends SceneTree
## godot --headless --path . -s tests/run_tests.gd
## Add `-- rules`, `-- ai2`, `-- ai4`, `-- net`, `-- maps`, `-- hill`, `-- rival`, `-- map0` to `map3`, `-- hill0` to `hill3` or `-- wreck0` to `wreck2` to run one part; they are independent.

var _fails := 0


func _initialize() -> void:
	seed(1)
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty() or "rules" in parts:
		_test_rules()
		_test_starts()
		_test_wreck()
		_test_haywire()
		_test_ram()
		_test_stalemate()
		_test_vertical()
		_test_decks()
		_test_drag()
		_test_pickups()
		_test_block()
		_test_clash()
		_test_recorder()
		_test_bouncer()
	if parts.is_empty() or "rival" in parts:
		_test_rival()
		_test_rival_fire()
		_test_rival_drag()
		_test_recorder_frames()
	if parts.is_empty() or "ai2" in parts:
		_test_ai_rounds(2)
	if parts.is_empty() or "net" in parts:
		_test_net(0.0, 0.0)
		_test_net(0.05, 0.05)
		_test_net(0.12, 0.10)
		_test_net_jumps()
		_test_net_blocks()
		_test_net_abuse()
		_test_net_rejoin()
		_test_net_alone()
	if parts.is_empty() or "maps" in parts:
		_test_layouts()
		_test_pillar()
	for arena in ArenaMap.ARENAS.size():
		if parts.is_empty() or "map%d" % arena in parts:
			_test_map(arena)
	if parts.is_empty() or "hill" in parts:
		_test_hill()
		_test_hill_layouts()
		_test_net_hill()
	for arena in ArenaMap.ARENAS.size():
		if parts.is_empty() or "hill%d" % arena in parts:
			_test_hill_play(arena)
	for level in 3:
		if parts.is_empty() or "wreck%d" % level in parts:
			_test_wreck_odds(level)
	if parts.is_empty() or "ai4" in parts:
		_test_ai_rounds(4)
	print("FAILED: %d" % _fails if _fails else "ALL PASSED")
	quit(1 if _fails else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		_fails += 1


class Dummy extends RefCounted:
	var gas := 0.0
	func think(car: Car, _cars: Array[Car], _dt: float) -> void:
		car.throttle = gas


func duel() -> JoustMatch:
	var m := JoustMatch.new(ArenaMap.flat())
	m.add_car(Car.new("A", Color.RED), Dummy.new())
	m.add_car(Car.new("B", Color.BLUE), Dummy.new())
	m.haywire = false  # Has its own test; the others need a wreck to hold still.
	m.start_round()
	m.map.pickups.clear()
	m.phase = JoustMatch.Phase.FIGHT
	return m


## Put the cars on the x axis, B to the right facing A, both lances raised level.
func place(m: JoustMatch, gap: float, va: float, vb: float) -> void:
	m.cars[0].reset(Vector2(-gap / 2, 0), 0.0)
	m.cars[1].reset(Vector2(gap / 2, 0), PI)
	m.cars[0].vel = Vector2(va, 0)
	m.cars[1].vel = Vector2(-vb, 0)


func run(m: JoustMatch, seconds: float) -> void:
	for i in int(seconds * 120):
		m.step(1.0 / 120)


func _test_starts() -> void:
	print("start positions")
	var moved_on := true
	var clockwise := true
	var facing := true
	var shared := false
	for n: int in [2, 3, 4]:
		for s in 60:
			var m := JoustMatch.new(ArenaMap.new(s % 4, 1, 0))
			m.rng.seed = s
			m.endless = true
			for i in n:
				m.add_car(Car.new("CPU%d" % i, Color.RED), Dummy.new())
			m.start_round()
			for r in 5:
				var was: Array = m.cars.map(func(c: Car) -> Vector2: return c.pos)
				m.start_round()
				var spots := {}
				for i in n:
					var c := m.cars[i]
					spots[m.starts[i]] = true
					# On screen x runs right and y down, so a growing angle is clockwise.
					var turn := wrapf(c.pos.angle() - was[i].angle(), 0.0, TAU)
					clockwise = clockwise and turn > 0.1 and turn < PI + 0.1
					moved_on = moved_on and c.pos.is_equal_approx(m.map.spawn(posmod(m.starts[i], n), n))
					facing = facing and absf(angle_difference(c.heading, (-c.pos).angle())) < 0.01
				shared = shared or spots.size() != n
			m.free()
	var drawn := {}
	var four := JoustMatch.new(ArenaMap.flat())
	four.rng.seed = 1
	for i in 4:
		four.add_car(Car.new("CPU%d" % i, Color.RED), Dummy.new())
	for i in 4800:
		four.starts.clear()
		four._choose_starts()
		drawn[str(four.starts)] = drawn.get(str(four.starts), 0) + 1
	four.free()
	check(drawn.size() == 24 and drawn.values().min() > 140 and drawn.values().max() < 260, "every order is as likely (%d to %d times, 200 expected)" % [drawn.values().min(), drawn.values().max()])
	check(moved_on and clockwise, "each round everybody moves on one start, clockwise")
	check(facing and not shared, "facing the middle, each with a start of their own")


func _test_rules() -> void:
	print("rules")
	var d := Vector3.RIGHT
	check(is_equal_approx(Rules.closing_speed(d * 15, Vector3.ZERO, d), Rules.closing_speed(Vector3.ZERO, -d * 15, d)), "same closing speed whoever is moving")
	var slow: float = Rules.strike_damage(8, 0).rider
	var fast: float = Rules.strike_damage(16, 0).rider
	check(fast > slow and slow > 0, "faster strike hurts more")
	var off := Rules.closing_speed(d * 15, Vector3.ZERO, d.rotated(Vector3.UP, 1.0))
	check(off < 15 * 0.6, "badly aimed lance hurts less")
	check(Rules.closing_speed(d * 15, Vector3.ZERO, -d) < 0, "lance pointing away does nothing")
	var e := Vector2.RIGHT
	var r := Rules.ram_damage(e * 15, Vector2.ZERO, e)
	check(r.y > r.x * 3, "rammed car takes most of the damage")


func _test_wreck() -> void:
	print("wreck")
	var m := duel()
	place(m, 8, 0, 0)
	m.cars[1].car_hp = 0
	(m.cars[1].driver as Dummy).gas = 1.0
	run(m, 1.0)
	check(m.cars[1].pos.is_equal_approx(Vector2(4, 0)), "its driver has no control over a wreck")
	m.cars[1].aim = PI / 2
	run(m, 2.5)
	check(absf(angle_difference(m.cars[1].lance_angle, PI / 2)) < 0.01, "wreck can still aim")

	# A charges a wreck; only the wreck's lance is on target.
	var taken: Array[float] = []
	for speed: float in [8.0, 16.0]:
		place(m, 8, speed, 0)
		m.cars[1].car_hp = 0
		m.cars[0].lance_angle = PI
		m.cars[0].aim = PI
		while m.cars[1].lance_cooldown == 0.0 and m.cars[0].vel.x > 1.0:
			m.step(1.0 / 120)
		taken.append(100.0 - m.cars[0].rider_hp)
	check(taken[0] > 0 and taken[1] > taken[0] * 1.8, "wreck's lance hurts by charger's speed %s" % [taken])

	place(m, 8, 14, 0)
	m.cars[1].car_hp = 0
	while m.cars[1].lance_cooldown == 0.0:
		m.step(1.0 / 120)
	var hurt := 100.0 - m.cars[0].rider_hp
	var dealt := 100.0 - m.cars[1].rider_hp
	check(hurt > 0 and is_equal_approx(hurt, dealt * Rules.WRECK_LANCE_DAMAGE), "wreck hits back, but softer (%.0f vs %.0f)" % [hurt, dealt])
	m.free()


func _test_haywire() -> void:
	print("broken cars go haywire")
	for rider: String in ["alive", "dead"]:
		var m := duel()
		m.add_car(Car.new("C", Color.GREEN), Dummy.new())
		m.haywire = true
		m.start_round()
		m.phase = JoustMatch.Phase.FIGHT
		place(m, 24, 0, 0)
		m.cars[2].reset(Vector2(0, 18), 0.0)
		m.cars[1].car_hp = 0
		if rider == "dead":
			m.cars[1].rider_hp = 0
		var went := 0.0
		var turned := 0.0
		var inside := true
		for i in 120 * 10:
			var was := m.cars[1].pos
			var facing := m.cars[1].heading
			m.step(1.0 / 120)
			went += was.distance_to(m.cars[1].pos)
			turned += absf(angle_difference(facing, m.cars[1].heading))
			inside = inside and m.map.clamp_inside(m.cars[1].pos, 0.5) == m.cars[1].pos
		check(went > 20.0 and turned > 4.0 and inside, "rider %s: it drives itself (%.0f m, %.0f turns in 10 s)" % [rider, went, turned / TAU])
		m.free()
	var still := duel()
	still.haywire = true
	place(still, 20, 0, 0)
	still.cars[1].rider_hp = 0
	run(still, 1.0)
	check(still.cars[1].vel == Vector2.ZERO, "a car that still works stops when its rider is gone")
	still.free()


func _test_ram() -> void:
	print("ram")
	var m := duel()
	place(m, 4, 14, 0)
	for c in m.cars:
		c.lance_angle = PI / 2
		c.aim = PI / 2
	run(m, 0.5)
	check(m.cars[1].car_hp < 85 and m.cars[1].rider_hp == 100, "ram damages car, not rider")
	check(m.cars[0].car_hp > m.cars[1].car_hp, "rammer comes off better")
	m.free()


func _test_stalemate() -> void:
	print("stalemate")
	var m := duel()
	place(m, 20, 0, 0)
	for c in m.cars:
		c.car_hp = 0
	m.cars[1].rider_hp = 40
	m.cars[1].points = 60
	var said := []
	m.message.connect(func(text: String, _s: float, why: String) -> void: said.append([text, why]))
	run(m, Rules.WRECKED_TIME - 1.0)
	check(m.scores == [0, 0] and said.size() == 1 and m.clock < 1.1, "both wrecked: a while to settle it themselves, and they are told %s" % [said])
	run(m, 1.5)
	check(m.scores == [0, 1] and said[-1][1] == "Most points: 60 to 0", "then most points wins, not the healthier rider")
	m.free()
	for want: Array in [[30.0, 30.2, 80.0, 50.0, [1, 0], "level on points: healthier rider"], [30.0, 30.0, 80.0, 80.0, [0, 0], "level on both: a draw"], [30.0, 90.0, 80.0, 0.0, [1, 0], "points are no use to somebody unseated"]]:
		m = duel()
		place(m, 20, 0, 0)
		for i in 2:
			m.cars[i].points = want[i]
			m.cars[i].rider_hp = want[2 + i]
		m.clock = 0.05
		run(m, 0.2)
		check(m.scores == want[4], want[5])
		m.free()
	_test_points()
	_test_awards()


func _test_awards() -> void:
	var m := duel()
	var cars := m.cars
	place(m, 6.6, 14, 0)
	cars[1].lance_cooldown = 9.0
	run(m, 0.6)
	check(cars[0].stats.hits == 1 and cars[0].stats.best_hit > 5.0 and is_equal_approx(cars[0].stats.dealt, cars[1].stats.taken), "a hit is counted for both")
	check(cars[0].stats.metres > 1.0 and cars[1].stats.seated > 0.3, "and so is what they do otherwise")
	m.start_round()
	check(cars[0].stats.hits == 1, "over the whole match")
	cars[0].stats = {"knockouts": 3, "seated": 90.0, "metres": 700.0, "hits": 4, "clean": 1, "dealt": 300.0}
	cars[1].stats = {"knockouts": 1, "seated": 90.0, "metres": 300.0, "hits": 4, "clean": 1, "dealt": 20.0}
	var got := Awards.give(cars)
	check([1, "MOST HARMLESS", "only 20 damage dealt"] in got and [0, "MOST DEADLY", "3 knockouts"] in got, "awards go to whoever stands out %s" % [got])
	check(got.all(func(a: Array) -> bool: return a[1] != "MARKSMAN" and a[1] != "LONGEST LIFE"), "and nobody gets one for being level")
	cars[0].stats = {}
	cars[1].stats = {}
	check(Awards.give(cars) == [[0, "GOOD SPORT", "showed up, held on"], [1, "GOOD SPORT", "showed up, held on"]], "nobody goes without")
	m.scores[0] = JoustMatch.WINS_NEEDED - 1
	var told := []
	m.match_finished.connect(func(a: Array) -> void: told.append(a))
	m._end_round(cars[0], "", "")
	check(told.size() == 1 and told[0].size() == 2, "they are given when the match is won")
	m.free()


func _test_points() -> void:
	var m := duel()
	var a := m.cars[0]
	var b := m.cars[1]
	m._hurt(a, b, 30.0, 20.0)
	check(a.points == 50.0 and b.points == 0.0, "a point for each point of damage, to rider or car")
	m._hurt(a, b, 500.0, 0.0)
	check(is_equal_approx(a.points, 50.0 + 70.0 + Rules.KNOCKOUT_POINTS), "nothing for overkill, and extra for a knockout")
	m.start_round()
	check(a.points == 0.0, "from nothing each round")
	m.phase = JoustMatch.Phase.FIGHT
	place(m, 6.6, 14, 0)
	b.lance_cooldown = 9.0
	run(m, 0.6)
	check(a.points > 5.0 and is_equal_approx(a.points, 200.0 - b.rider_hp - b.car_hp) and is_equal_approx(b.points, 200.0 - a.rider_hp - a.car_hp), "a charge scores what it did (%.0f)" % a.points)
	m.free()
	m = duel()
	m.cars[1].lance_cooldown = 9.0
	m.cars[0].lance_cooldown = 9.0
	place(m, 1.4, 0, 0)
	m.cars[0].lance_cooldown = 9.0
	m.cars[1].lance_cooldown = 9.0
	m.cars[0].y = 4.0
	m.cars[0].vy = -12.0
	m.cars[0].grounded = false
	run(m, 0.4)
	check(m.cars[0].points > 0.0 and is_equal_approx(m.cars[0].points, 200.0 - m.cars[1].rider_hp - m.cars[1].car_hp), "so does a stomp (%.0f)" % m.cars[0].points)
	m.free()


## A charges B with the lance at `pitch`; B may jump `early` seconds before contact.
func charge(m: JoustMatch, speed: float, pitch: float, early := -1.0) -> void:
	place(m, 16, speed, 0)
	m.cars[1].lance_angle = PI / 2
	m.cars[1].aim = PI / 2
	m.cars[0].lance_pitch = pitch
	m.cars[0].aim_pitch = pitch
	(m.cars[0].driver as Dummy).gas = 1.0
	var jumped := false
	while m.cars[0].lance_cooldown == 0.0 and m.cars[0].pos.x < m.cars[1].pos.x - 1.0 and m.cars[1].since_contact > 1.0:
		var gap := m.cars[1].pos.x - m.cars[0].pos.x - Rules.LANCE_LENGTH - Rules.CAR_RADIUS
		if early >= 0.0 and not jumped and gap / m.cars[0].vel.x < early:
			m.cars[1].jump = true
			jumped = true
		m.step(1.0 / 120)
	(m.cars[0].driver as Dummy).gas = 0.0


func _test_vertical() -> void:
	print("jumping and aiming up and down")
	var m := duel()
	charge(m, 14, 0.0)
	var body := 100.0 - m.cars[1].rider_hp
	charge(m, 14, 0.09)
	var face := 100.0 - m.cars[1].rider_hp
	charge(m, 14, 0.3)
	var over := 100.0 - m.cars[1].rider_hp
	charge(m, 14, -0.2)
	var low := [100.0 - m.cars[1].rider_hp, 100.0 - m.cars[1].car_hp]
	check(body > 10 and face > body * 1.25, "the face hurts more than the body (%.0f vs %.0f)" % [face, body])
	check(over == 0, "too high goes over their head")
	check(low[0] < body * 0.5 and low[1] > low[0], "too low hits the car")
	charge(m, 14, 0.0, 0.2)
	check(m.cars[1].rider_hp == 100 and m.cars[1].jumps == Rules.JUMP_START - 1, "a well-timed jump clears a lance")
	charge(m, 14, 0.0, 0.02)
	check(m.cars[1].rider_hp < 100, "a late one does not")

	place(m, 30, 0, 0)
	var peak := 0.0
	var presses := 0
	for i in 360:
		m.cars[0].jump = i % 5 == 0
		m.step(1.0 / 120)
		peak = maxf(peak, m.cars[0].y)
	check(peak > 1.8 and peak < 2.3 and m.cars[0].jumps == 0 and m.cars[0].y == 0.0, "one point, one jump of %.1f m" % peak)
	m.cars[0].jumps = 1
	m.cars[0].car_hp = 0
	m.cars[0].jump = true
	m.step(1.0 / 120)
	check(m.cars[0].jumps == 1 and m.cars[0].grounded, "a wreck cannot jump")

	# Dropped from a height onto someone standing still, lance pointing down.
	var hurt: Array[float] = []
	for drop: float in [5.0, 6.5, 8.5]:
		place(m, 1.6, 0, 0)
		m.cars[0].y = drop
		m.cars[0].grounded = false
		m.cars[0].lance_pitch = -1.05
		m.cars[0].aim_pitch = -1.05
		for i in 150:
			m.step(1.0 / 120)
			if m.cars[0].lance_cooldown > 0.0:
				break
		hurt.append(100.0 - m.cars[1].rider_hp)
	check(hurt[0] > 0 and hurt[1] > hurt[0] * 1.3 and hurt[2] > hurt[1] * 1.2, "stabbing from above hurts by how far you fell %s" % [hurt])

	place(m, 0.5, 0, 0)
	m.cars[0].y = 4.0
	m.cars[0].grounded = false
	m.cars[0].lance_angle = PI
	m.cars[0].aim = PI
	run(m, 0.5)
	check(m.cars[1].car_hp < 90 and m.cars[0].car_hp == 100, "landing on a car stomps it (%.0f left)" % m.cars[1].car_hp)
	m.free()


func _test_decks() -> void:
	print("decks and ramps")
	for arena in ArenaMap.ARENAS.size():
		var m := JoustMatch.new(ArenaMap.new(arena, 0))
		m.add_car(Car.new("A", Color.RED), Dummy.new())
		m.add_car(Car.new("B", Color.BLUE), Dummy.new())
		m.start_round()
		m.phase = JoustMatch.Phase.FIGHT
		var name: String = ArenaMap.ARENAS[arena].name
		m.cars[1].pos = Vector2(0, m.map.half_z - 2.0)
		var ok := true
		for s in m.map.solids:
			if s.uphill == 0.0:
				continue
			# Up every ramp, onto its deck, at a crawl and at speed.
			for speed: float in [4.0, 16.0]:
				var a := m.cars[0]
				a.reset(s.foot(), 0.0 if s.uphill > 0.0 else PI)
				a.vel = Vector2(s.uphill * speed, 0)
				(a.driver as Dummy).gas = 0.6
				for i in 400:
					m.step(1.0 / 120)
					if (a.pos.x - s.head().x) * s.uphill > 0.0:
						break
				ok = ok and absf(a.y - s.high) < 0.7
		check(ok, "%s: every ramp leads up" % name)
		# Into the side of a deck, then off the top of it.
		var deck := m.map.solids[0]
		var a := m.cars[0]
		(a.driver as Dummy).gas = 0.0
		a.reset(Vector2(deck.rect.get_center().x, deck.rect.end.y + 4.0), -PI / 2)
		a.vel = Vector2(0, -16)
		run(m, 0.6)
		var stopped := a.y == 0.0 and a.pos.y > deck.rect.end.y + 1.0
		a.reset(deck.rect.get_center() + Vector2(0, deck.rect.size.y * 0.5 - 1.0), PI / 2)
		var from := a.y
		a.vel = Vector2(0, 10)
		run(m, 1.0)
		check(stopped and from > 2.0 and a.y == 0.0, "%s: walls stop you, edges drop you" % name)
		m.free()


## Lowest that any part of the lance is above what is under it.
func clearance(car: Car) -> float:
	var least := INF
	for i in range(1, 23):
		var p := car.lance_origin() + car.lance_dir3() * Rules.LANCE_LENGTH * i / 22.0
		least = minf(least, p.y - car.map.ground(Vector2(p.x, p.z), car.y + Rules.LANCE_HEIGHT + 0.3 - Rules.STEP))
	return least


func _test_drag() -> void:
	print("dragging the lance")
	for arena in ArenaMap.ARENAS.size():
		var m := JoustMatch.new(ArenaMap.new(arena, 0))
		m.add_car(Car.new("A", Color.RED), Dummy.new())
		m.add_car(Car.new("B", Color.BLUE), Dummy.new())
		m.start_round()
		m.phase = JoustMatch.Phase.FIGHT
		var a := m.cars[0]
		m.cars[1].pos = Vector2(0, m.map.half_z - 2.0)
		(a.driver as Dummy).gas = 0.7
		var least := INF
		# Over every ramp and deck and off the edges, sweeping the lance about.
		for s in m.map.solids:
			for way: float in [0.0, PI * 0.5, PI, PI * 1.5]:
				a.reset(s.rect.get_center() - Vector2.from_angle(way) * 2.0, way)
				a.vel = Vector2.from_angle(way) * 8.0
				a.aim_pitch = Rules.PITCH_DOWN
				for i in 200:
					a.aim = way + sin(i * 0.05) * 2.0
					m.step(1.0 / 120)
					least = minf(least, clearance(a))
		check(least > -0.06, "%s: the lance stays out of the ground (%.2f m)" % [ArenaMap.ARENAS[arena].name, least])
		m.free()

	var m := duel()
	var a := m.cars[0]
	var b := m.cars[1]
	# A drives by, dragging; B then crosses the trail behind it.
	var cross := func(pitch: float, speed: float, height: float, wait: float) -> float:
		place(m, 20, speed, 0)
		m.trail.clear()
		b.reset(Vector2(30, 15), PI / 2)
		a.aim_pitch = pitch
		run(m, 1.0)
		a.aim_pitch = 0.0
		a.vel = Vector2.ZERO
		run(m, wait)
		b.reset(Vector2(-3, -4), PI / 2)
		b.y = height
		b.vel = Vector2(0, 12)
		b.grounded = height == 0.0
		b.vy = 0.0 if height == 0.0 else 6.0
		run(m, 0.6)
		return 100.0 - b.car_hp
	var points := a.points
	var burnt: float = cross.call(-0.6, 12.0, 0.0, 0.1)
	check(burnt == Rules.TRAIL_DAMAGE and b.rider_hp == 100 and is_equal_approx(a.points - points, burnt), "crossing a trail costs the car %.0f, and scores" % burnt)
	check(a.car_hp == 100, "whoever made it is safe")
	check(cross.call(-0.2, 12.0, 0.0, 0.1) == 0.0, "no trail with the lance off the ground")
	check(cross.call(-0.6, 0.0, 0.0, 0.1) == 0.0, "nor with it lying still")
	check(cross.call(-0.6, 12.0, 1.0, 0.1) == 0.0, "a jump clears it")
	check(cross.call(-0.6, 12.0, 0.0, Rules.TRAIL_TIME) == 0.0, "it burns out")
	m.trail.clear()
	cross.call(-0.6, 12.0, 0.0, 0.0)
	b.reset(Vector2(-3, 0), 0.0)
	run(m, 1.2)
	check(b.car_hp < 100 - Rules.TRAIL_DAMAGE * 1.5, "staying on it keeps hurting (%.0f left)" % b.car_hp)
	m.start_round()
	check(m.trail.is_empty(), "gone by the next round")
	m.free()


func _test_pickups() -> void:
	print("jump pickups")
	var m := JoustMatch.new()
	m.add_car(Car.new("A", Color.RED), Dummy.new())
	m.add_car(Car.new("B", Color.BLUE), Dummy.new())
	m.start_round()
	m.phase = JoustMatch.Phase.FIGHT
	var k := m.map.pickups[0]
	check(m.map.pickups.size() >= 3 and m.map.ground(k.pos) > 2.0, "one is up on the deck")
	m.cars[0].reset(k.pos, 0.0)
	run(m, 0.1)
	check(m.cars[0].jumps == Rules.JUMP_START + 1 and k.wait > 0.0, "driving over it gives a jump point")
	run(m, Rules.PICKUP_RESPAWN + 0.1)
	check(m.cars[0].jumps == Rules.JUMP_START + 2, "it comes back")
	run(m, Rules.PICKUP_RESPAWN + 0.1)
	check(m.cars[0].jumps == Rules.JUMP_MAX and k.wait == 0.0, "a full car leaves it for others")
	for arena in ArenaMap.ARENAS.size():
		var l := ArenaMap.new(arena, 1)
		var rng := RandomNumberGenerator.new()
		for i in 20:
			rng.seed = i
			l.scatter(rng)
			var shields := l.pickups.filter(func(q: ArenaMap.Pickup) -> bool: return q.block)
			if shields.size() < 2 or shields.any(func(q: ArenaMap.Pickup) -> bool: return l.clamp_inside(q.pos, 8.9) != q.pos):
				check(false, "arena %d, layout %d: shields to fetch, away from the walls" % [arena, i])
	var s: ArenaMap.Pickup = m.map.pickups.filter(func(q: ArenaMap.Pickup) -> bool: return q.block)[0]
	m.cars[0].reset(s.pos, 0.0)
	run(m, 0.1)
	check(m.cars[0].blocks == Rules.BLOCK_START + 1 and m.cars[0].jumps == Rules.JUMP_START, "a shield gives a block, not a jump")
	m.free()


func _test_bouncer() -> void:
	print("bouncing off a pinball bumper")
	var hurt := {}
	for bouncer: bool in [false, true]:
		var m := duel()
		var o := ArenaMap.Obstacle.new()
		o.kind = ArenaMap.Kind.BUMPER
		o.radius = 1.2
		o.pos = Vector2(-20, 0)
		m.map.obstacles.clear()
		if bouncer:
			m.map.obstacles.append(o)
		# Jump at it with a run-up, lance out of the way.
		var a := m.cars[0]
		a.reset(o.pos - Vector2(6, 0), 0.0)
		a.vel = Vector2(9, 0)
		a.lance_angle = PI
		a.aim = PI
		m.cars[1].reset(Vector2(30, 20), 0.0)
		a.jump = true
		var peak := 0.0
		var bounces := 0
		var fall := 0.0
		for i in 120 * 4:
			var was := a.vy
			m.step(1.0 / 120)
			peak = maxf(peak, a.y)
			bounces += int(was < 0.0 and a.vy > 10.0)
			fall = minf(fall, a.vy)
		check((peak > 5.0 and bounces == 1) if bouncer else peak < 2.3, "%s: %.1f m high" % ["bouncer" if bouncer else "plain jump", peak])
		# The same run at somebody standing further on: the best hit from any distance.
		for stab: bool in [false, true]:
			var best := 0.0
			for step in 40:
				m.clock = 60.0  # Many runs, one round.
				var b := m.cars[1]
				b.reset(o.pos + Vector2(3.0 + step * 0.4, 0), 0.0)
				b.lance_cooldown = 9.0
				a.reset(o.pos - Vector2(6, 0), 0.0)
				a.vel = Vector2(9, 0)
				a.lance_angle = PI
				a.aim = PI
				a.jump = true
				for i in 360:
					m.step(1.0 / 120)
					if stab and a.pos.x > o.pos.x + (0.0 if bouncer else -4.0) and a.vy < 6.0:
						a.lance_angle = 0.0
						a.aim = 0.0
						a.lance_pitch = Rules.PITCH_DOWN
						a.aim_pitch = Rules.PITCH_DOWN
					if b.car_hp + b.rider_hp < 200.0 or (a.grounded and i > 30):
						break
				if not a.grounded:
					best = maxf(best, 100.0 - (b.rider_hp if stab else b.car_hp))
			hurt[[bouncer, stab]] = best
		m.free()
	check(hurt[[true, false]] > hurt[[false, false]] * 1.7, "stomp: up to %.0f, against %.0f from a jump" % [hurt[[true, false]], hurt[[false, false]]])
	check(hurt[[true, true]] > hurt[[false, true]] * 1.3, "stab from above: up to %.0f, against %.0f" % [hurt[[true, true]], hurt[[false, true]]])
	# Dropped dead centre, it is thrown clear instead of hopping there for good.
	var m := duel()
	var o := ArenaMap.Obstacle.new()
	o.kind = ArenaMap.Kind.BUMPER
	o.radius = 1.2
	m.map.obstacles.assign([o])
	m.cars[1].reset(Vector2(30, 20), 0.0)
	m.cars[0].reset(Vector2.ZERO, 0.0)
	m.cars[0].y = 3.0
	m.cars[0].grounded = false
	run(m, 3.0)
	check(m.cars[0].grounded and m.cars[0].y == 0.0, "nobody hops on one for good")
	m.free()


## Equal riders, equal skill, but one car is dead: how often does the wreck win?
func _test_wreck_odds(level: int) -> void:
	var m := JoustMatch.new()
	m.rng.seed = 11
	m.endless = true
	m.add_car(Car.new("Driver", Color.RED), AIDriver.new(level))
	m.add_car(Car.new("Wreck", Color.BLUE), AIDriver.new(level))
	var hp_left := 0.0
	var n := 100
	for r in n:
		m.start_round()
		m.phase = JoustMatch.Phase.FIGHT
		m.cars[0].car_hp = 60
		m.cars[1].car_hp = 0
		# What each has done to the other so far.
		m.cars[0].points = 100
		m.cars[1].points = 40
		while m.phase == JoustMatch.Phase.FIGHT:
			m.step(1.0 / 120)
		hp_left += m.cars[0].rider_hp / n
	print("wreck odds, level %d: driver %d, wreck %d of %d, driver hp left %.0f" % [level, m.scores[0], m.scores[1], n, hp_left])
	# Usual results: about 72 to 25 at level 0, 91 to 8 at level 1. The limits leave
	# room for luck, which the seed does not remove: rounds differ between machines.
	check(m.scores[0] >= 55, "a working car is a clear advantage")
	if level < 2: # Champions rarely throw away a lead.
		check(m.scores[1] >= 2, "a wreck still has a chance")
	m.free()


func _test_ai_rounds(n: int) -> void:
	print("AI rounds, %d cars" % n)
	var m := JoustMatch.new()
	m.rng.seed = 11
	m.endless = true
	for i in n:
		m.add_car(Car.new("CPU%d" % i, Color.RED), AIDriver.new(1))
	var lengths: Array[float] = []
	var wrecks := 0
	var decided_by_judges := 0
	var top := 0.0
	var inside := true
	for r in 40:
		m.start_round()
		var t := 0.0
		while m.phase != JoustMatch.Phase.ROUND_END and t < 120:
			m.step(1.0 / 120)
			t += 1.0 / 120
			for c in m.cars:
				top = maxf(top, c.vel.length())
				inside = inside and c.pos.is_finite() and m.map.clamp_inside(c.pos, 1.0).distance_to(c.pos) < 0.2
		lengths.append(t - 3.0)
		decided_by_judges += int(m.cars.filter(func(c: Car) -> bool: return c.alive()).size() > 1)
		for c in m.cars:
			wrecks += int(c.wrecked())
	lengths.sort()
	print("  round length min/median/max: %.0f / %.0f / %.0f s, wrecks %d, judged %d, top speed %.1f, wins %s" % [lengths[0], lengths[20], lengths[39], wrecks, decided_by_judges, top, m.scores])
	check(inside, "cars stay in the arena")
	check(lengths[39] < 115, "every round finishes")
	check(wrecks >= 8, "wrecked cars are a regular event")
	check(decided_by_judges <= 20, "most rounds end with an unseating")
	m.free()


func _test_rival() -> void:
	print("rival driver")
	var m := JoustMatch.new(ArenaMap.flat())
	var me := RivalDriver.new(1)
	m.add_car(Car.new("A", Color.RED), me)
	m.add_car(Car.new("B", Color.BLUE), Dummy.new())
	var a := m.cars[0]
	var b := m.cars[1]
	a.reset(Vector2(-10, 0), 0.0)
	b.reset(Vector2(10, 0), 0.0)
	var dt := 1.0 / 120
	for i in 60:
		me.think(a, m.cars, dt)
	b.pos = Vector2(10, 9)
	var late := 0
	while me._views[0].pos.y < 5.0 and late < 120:
		me.think(a, m.cars, dt)
		late += 1
	check(absf(late * dt - me.limits.react) < 0.04, "sees a change after its reaction time (%.2f s)" % (late * dt))

	# Blocked: as often as the difficulty says, and never at once, it blocks back.
	me.level.cancel = 1.0
	var pressed := 0
	var soonest := 1.0
	for i in 40:
		a.clash = 0.0
		me.think(a, m.cars, dt)
		a.block = false
		var t := 0.0
		while t < Rules.CLASH_TIME:
			a.clash = Rules.CLASH_TIME - t
			t += dt
			me.think(a, m.cars, dt)
			if a.block:
				pressed += 1
				soonest = minf(soonest, t)
				break
	check(pressed > 25, "can block back in time (%d of 40)" % pressed)
	check(soonest > Rules.CLASH_EARLY, "but never too soon to count (%.2f s)" % soonest)
	m.free()

	# The last seconds: it knows whether it needs points.
	var needs := []
	for want: Array in [[60.0, 10.0, 80.0], [15.0, 10.0, 80.0], [0.0, 10.0, 80.0], [0.0, 80.0, 10.0], [0.0, 80.0, 79.0]]:
		m = duel()
		var one := RivalDriver.pick(1, m.map, 2)
		m.cars[0].driver = one
		m.clock = want[0]
		m.cars[0].points = want[1]
		m.cars[1].points = want[2]
		one._watch(m.cars[0], m.cars)
		needs.append(snappedf(one._need(m.cars[0]), 0.01))
		m.free()
	check(needs == [0.0, 0.5, 1.0, -1.0, -0.02], "minds the points only when time runs out %s" % [needs])
	m = JoustMatch.new(ArenaMap.new(0, 0, 1))
	m.add_car(Car.new("A", Color.RED), RivalDriver.pick(1, m.map, 2))
	m.add_car(Car.new("B", Color.BLUE), Dummy.new())
	m.start_round()
	m.clock = 1.0
	m.cars[0].driver._watch(m.cars[0], m.cars)
	check(m.cars[0].driver._need(m.cars[0]) == 0.0, "and never on the hill, where they do not count")
	m.free()

	# A crowded hill: it stays up there to stop their clock, and shoves.
	var up := {}
	for contest: float in [0.0, RivalDriver.MOB]:
		m = JoustMatch.new(ArenaMap.new(0, 0, 1))
		m.rng.seed = 7
		m.endless = true
		seed(7)
		m.add_car(Car.new("Me", Color.RED), RivalDriver.new(1, RivalDriver.STYLES.allround.merged({"contest": contest})))
		for i in 3:
			m.add_car(Car.new("CPU%d" % i, Color.BLUE), AIDriver.new(1))
		var shared := 0
		var fought := 0
		for r in 6:
			m.start_round()
			while m.phase != JoustMatch.Phase.ROUND_END:
				m.step(dt)
				if m.phase == JoustMatch.Phase.FIGHT:
					fought += 1
					shared += int(m.cars[0] in m.on_hill())
		up[contest] = float(shared) / fought
		m.free()
	check(up[RivalDriver.MOB] > up[0.0], "contests a crowded hill (up there %.0f%% of the time, %.0f%% without)" % [up[RivalDriver.MOB] * 100, up[0.0] * 100])
	check(RivalDriver.pick(1, ArenaMap.new(0, 1, 1), 4).weights.contest == RivalDriver.MOB, "which matches of three or more ask for")
	check(RivalDriver.pick(1, ArenaMap.new(0, 1, 1), 2).weights.contest == 0.0, "but duels do not")

	for goal in 2:
		m = JoustMatch.new(ArenaMap.new(0, 1, goal))
		m.rng.seed = 3
		m.endless = true
		for i in 3:
			m.add_car(Car.new("CPU%d" % i, Color.RED), RivalDriver.new(i))
		var inside := true
		var finished := 0
		for r in 4:
			m.start_round()
			var t := 0.0
			while m.phase != JoustMatch.Phase.ROUND_END and t < 160.0:
				m.step(dt)
				t += dt
				for c in m.cars:
					inside = inside and c.pos.is_finite() and is_finite(c.lance_angle) and m.map.clamp_inside(c.pos, 1.0).distance_to(c.pos) < 0.2
			finished += int(m.phase == JoustMatch.Phase.ROUND_END)
		check(inside and finished == 4, "rounds finish, goal %d" % goal)
		m.free()


## Drives a computer at a burning line, somebody standing far behind it, many
## times. Returns how often it got burnt, and what it had decided.
func _face_fire(level: int, minds: float, car_hp: float, age: float) -> Array:
	var m := duel()
	var a := m.cars[0]
	var burnt := 0
	var chose := {}
	for i in 100:
		var me := RivalDriver.new(level, RivalDriver.STYLES.allround.merged({"fire": minds}))
		a.driver = me
		place(m, 34, 11, 0)
		a.car_hp = car_hp
		a.jumps = 0
		m.cars[1].rider_hp = 100
		m.clock = 90.0
		m.trail.clear()
		for k in 8:
			m.trail.append({"a": Vector3(-6, 0, k - 4.0), "b": Vector3(-6, 0, k - 3.0), "by": m.cars[1], "left": Rules.TRAIL_TIME - age})
		var seen := {}
		for t in 240:
			m.step(1.0 / 120)
			seen[me._fire] = true
		for f: int in seen:
			chose[f] = chose.get(f, 0) + 1
		burnt += int(a.car_hp < car_hp)
	m.free()
	return [burnt, chose]


func _test_rival_fire() -> void:
	print("rival driver and burning trails")
	var blind: Array = _face_fire(1, 0.0, 100, 0.5)
	var fresh: Array = _face_fire(1, 1.0, 100, 0.5)
	var hurt: Array = _face_fire(1, 1.0, 30, 0.5)
	var easy: Array = _face_fire(0, 1.0, 30, 0.5)
	var hard: Array = _face_fire(2, 1.0, 30, 0.5)
	print("  burnt of 100: not minding %d, whole car %d, broken-down car %d; that on easy %d, on hard %d" % [blind[0], fresh[0], hurt[0], easy[0], hard[0]])
	check(fresh[0] < blind[0] - 15, "avoids some trails")
	check(hurt[0] < fresh[0], "more so with little left of the car")
	check(hard[0] < easy[0] and hard[0] > 0, "better drivers more often, but nobody always")
	var kinds: Dictionary = fresh[1]
	check(kinds.has(RivalDriver.Fire.UNSEEN) and kinds.has(RivalDriver.Fire.THROUGH) and kinds.has(RivalDriver.Fire.AROUND), "some go unnoticed, some are worth it, some are not %s" % kinds)


## Metres of trail a computer leaves while it drives away from somebody `gap` behind.
func _flee(drags: float, gap: float) -> float:
	var m := duel()
	var me := RivalDriver.new(1, RivalDriver.STYLES.allround.merged({"drag": drags}))
	var a := m.cars[0]
	a.driver = me
	place(m, gap, 0, 0)
	a.reset(Vector2(-10, 0), PI)
	a.vel = Vector2(-10, 0)
	m.cars[1].reset(Vector2(-10 + gap, 0), PI)
	m.cars[1].vel = Vector2(-10, 0)
	var laid := [0]
	m.effect.connect(func(kind: String, _args: Array) -> void: laid[0] += int(kind == "trail"))
	for i in 120:
		me._decide_in = 9.0
		me.plan = RivalDriver.Plan.RUN_UP
		me._goal = Vector2(-28, 0)
		if i == 1:
			me._refind()
			me._dragging = drags > 0.0
		m.cars[1].pos = a.pos + Vector2(gap, 0)  # Keeps up.
		m.cars[1].vel = a.vel
		m.step(1.0 / 120)
	m.free()
	return laid[0] * Rules.DRAG_STEP


func _test_rival_drag() -> void:
	print("rival driver leaving trails")
	var far := _flee(1.0, 11.0)
	check(far > 2.0, "drags its lance when somebody is coming after it (%.1f m)" % far)
	check(_flee(0.0, 11.0) == 0.0, "not when it is not in the mood")
	check(_flee(1.0, 5.0) == 0.0, "nor when they are so close that it needs the lance")


func _test_recorder_frames() -> void:
	print("recorder")
	var m := JoustMatch.new(ArenaMap.flat())
	m.endless = true
	m.add_car(Car.new("A", Color.RED), AIDriver.new(1))
	m.add_car(Car.new("B", Color.BLUE), RivalDriver.new(1))
	var rec := Recorder.new(m, ["old", "rival"])
	m.start_round()
	var steps := 0
	while steps < 1200:
		m.step(1.0 / 120)
		rec.sample()
		steps += int(m.phase == JoustMatch.Phase.FIGHT)
		if m.phase == JoustMatch.Phase.ROUND_END:
			break
	var rows := rec.frames.size() / (Car.PACKED * 2)
	check(rec.frames.size() % (Car.PACKED * 2) == 0 and rows > 30 and rows <= steps / Recorder.EVERY + 1, "keeps 30 frames a second (%d)" % rows)
	var last := rec.frames.slice(rec.frames.size() - Car.PACKED * 2)
	check(Vector2(last[0], last[1]).distance_to(m.cars[0].pos) < 2.0, "of where the cars are")
	rec.free()
	m.free()


func _test_layouts() -> void:
	print("random layouts")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ok := true
	var seen := {}
	for arena in ArenaMap.ARENAS.size():
		var map := ArenaMap.new(arena, 2)
		var fewest := 999
		for r in 100:
			map.scatter(rng)
			fewest = mini(fewest, map.obstacles.size())
			if not map.obstacles.is_empty():
				seen[map.obstacles[0].pos] = true
			for o in map.obstacles:
				ok = ok and map.clamp_inside(o.pos, o.radius + 3.0) == o.pos
				for i in 4:
					ok = ok and o.pos.distance_to(map.spawn(i, 4)) > o.radius + 5.0
				for q in map.obstacles:
					ok = ok and (q == o or q.pos.distance_to(o.pos) > q.radius + o.radius + Rules.CAR_RADIUS * 2.0)
		check(fewest >= 6, "%s, lots: at least %d obstacles" % [ArenaMap.ARENAS[arena].name, fewest])
	check(ok, "starts are clear and every gap fits a car")
	check(seen.size() > 390, "every round is different")


func _test_pillar() -> void:
	print("obstacles")
	for kind: ArenaMap.Kind in [ArenaMap.Kind.PILLAR, ArenaMap.Kind.TYRES, ArenaMap.Kind.BUMPER]:
		var m := duel()
		var o := ArenaMap.Obstacle.new()
		o.kind = kind
		o.radius = 0.6
		m.map.obstacles.append(o)
		# Lances reach across the obstacle: only a pillar should stop them.
		place(m, 4.6, 0, 0)
		m.cars[0].vel.x = 8.0
		m.step(1.0 / 120)
		var hit := m.cars[1].rider_hp < 100
		check(hit == (kind != ArenaMap.Kind.PILLAR), "%s %s lances" % [ArenaMap.Kind.keys()[kind], "lets through" if hit else "blocks"])
		place(m, 40, 12, 0)
		m.cars[0].pos = Vector2(-4, 0)
		run(m, 0.5)
		var back := -m.cars[0].vel.x
		check(m.cars[0].pos.x < 0 and (back > 8.0 if kind == ArenaMap.Kind.BUMPER else back < 8.0), "  car thrown back at %.1f m/s" % back)
		m.free()


func _test_map(arena: int) -> void:
	for clutter: int in [1, 2]:
		var m := JoustMatch.new(ArenaMap.new(arena, clutter))
		m.rng.seed = 11
		m.endless = true
		for i in 4 if clutter == 2 else 2:
			m.add_car(Car.new("CPU%d" % i, Color.RED), AIDriver.new(1))
		var clear := true
		var climbed := 0.0
		var buried := {}
		var judged := 0
		var time := 0.0
		var n := 12
		for r in n:
			m.start_round()
			while m.phase != JoustMatch.Phase.ROUND_END:
				m.step(1.0 / 120)
				time += 1.0 / 120 / n
				for c in m.cars:
					clear = clear and c.pos.is_finite() and m.map.clamp_inside(c.pos, 1.0).distance_to(c.pos) < 0.3
					for o in m.map.obstacles:
						clear = clear and (c.y > 0.5 or c.pos.distance_to(o.pos) > o.radius + 0.6)
					# Never inside a deck, and up on each storey now and then.
					# (A shove up a slope is put right on the next tick.)
					var sunk := c.y < m.map.ground(c.pos, c.y) - 0.15 or m.map.ground(c.pos) > c.y + Rules.STEP + 0.15
					buried[c] = buried.get(c, 0) + 1 if sunk else 0
					clear = clear and buried[c] < 3
					climbed = maxf(climbed, c.y if c.grounded else 0.0)
			judged += int(m.cars.filter(func(c: Car) -> bool: return c.alive()).size() > 1)
		print("%s, %s, %d cars: average %.0f s, judged %d of %d" % [ArenaMap.ARENAS[arena].name, ArenaMap.CLUTTER[clutter], m.cars.size(), time - 3.0, judged, n])
		check(climbed > 2.3, "the high ground gets used (%.1f m)" % climbed)
		check(clear, "nobody ends up inside an obstacle or wall")
		check(judged <= n / 2, "most rounds end with an unseating")
		m.free()


func _test_hill() -> void:
	print("king of the hill")
	var m := JoustMatch.new(ArenaMap.new(0, 0, 1))
	m.haywire = false
	for i in 3:
		m.add_car(Car.new("ABC"[i], Color.RED), Dummy.new())
	m.start_round()
	m.map.pickups.clear()
	m.phase = JoustMatch.Phase.FIGHT
	var a := m.cars[0]
	var b := m.cars[1]
	var c := m.cars[2]
	run(m, 1.0)
	check(a.held + b.held + c.held == 0.0, "nobody on the hill, nobody scores")
	a.reset(Vector2(-3, 0), 0.0)
	run(m, 2.0)
	check(absf(a.held - 2.0) < 0.05 and b.held == 0.0, "alone on it, the king's time runs")
	b.reset(Vector2(3, 3), 0.0)
	run(m, 2.0)
	check(absf(a.held - 2.0) < 0.05 and b.held == 0.0, "two on it: nobody's does")
	b.car_hp = 0.0
	run(m, 1.0)
	check(absf(a.held - 3.0) < 0.05 and b.held == 0.0, "a broken car does not count")
	run(m, Rules.HILL_TOW - 0.9)
	check(b.car_hp == 100.0 and b.pos.length() > 15.0, "and is replaced, away from the hill")
	a.hurt_rider(200)
	run(m, 1.0)
	check(m.phase == JoustMatch.Phase.FIGHT and not a.alive(), "unseating somebody does not end the round")
	var had := a.held
	run(m, Rules.HILL_BACK)
	check(a.alive() and a.back == 0.0 and a.held == had and not m.map.on_hill(a.pos, a.y), "they come back, and keep their time")
	# Broken first, then unseated: no longer wait than for being unseated.
	c.car_hp = 0.0
	run(m, 1.0)
	c.hurt_rider(200)
	run(m, Rules.HILL_BACK + 0.1)
	check(c.alive() and not c.wrecked(), "unseated from a broken car, the shorter wait counts")
	# Everybody out at once.
	for car in m.cars:
		car.hurt_rider(200)
	run(m, Rules.HILL_BACK + 0.1)
	check(m.phase == JoustMatch.Phase.FIGHT and m.cars.all(func(x: Car) -> bool: return x.alive()), "all out at once: all back")
	var apart := INF
	for x in m.cars:
		for y in m.cars:
			if x != y:
				apart = minf(apart, x.pos.distance_to(y.pos))
	check(apart > Rules.CAR_RADIUS * 4.0, "and not on top of each other (%.0f m)" % apart)
	# Beside the hill, at floor level against the deck, is not on it.
	check(not m.map.on_hill(Vector2(0, 0), 0.0) and m.map.on_hill(Vector2.ZERO, m.map.hill_y + 2.0), "under it is not on it, over it is")
	a.reset(Vector2.ZERO, 0.0)
	a.held = m.hold_time() - 0.5
	run(m, 1.0)
	check(m.phase == JoustMatch.Phase.ROUND_END and m.scores == [1, 0, 0], "enough time takes the round")
	run(m, 4.0)
	check(m.round_no == 2 and a.held == 0.0, "and the next starts from nothing")
	for late: bool in [false, true]:
		m.phase = JoustMatch.Phase.FIGHT
		for car in m.cars:
			car.held = 0.0
		b.held = 4.0 if late else 0.0
		m.clock = 0.01
		run(m, 0.1)
		check(m.phase == JoustMatch.Phase.ROUND_END and m.scores == [1, int(late), 0], "out of time: %s" % ("the longest reign wins" if late else "no reign, no winner"))
	m.free()
	m = duel()
	m.cars[1].hurt_rider(200)
	run(m, 0.1)
	check(m.phase == JoustMatch.Phase.ROUND_END and not m.map.has_hill(), "without a hill, the last one seated still wins")
	m.free()


func _test_hill_layouts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var clear := true
	for arena in ArenaMap.ARENAS.size():
		var map := ArenaMap.new(arena, 2, 1)
		clear = clear and map.on_hill(Vector2.ZERO, map.ground(Vector2.ZERO))
		for i in 4:
			clear = clear and not map.hill.grow(4.0).has_point(map.spawn(i, 4))
		for r in 50:
			map.scatter(rng)
			for o in map.obstacles:
				clear = clear and not map.hill.grow(o.radius + 1.0).has_point(o.pos)
			for k in map.pickups:
				clear = clear and not map.hill.has_point(k.pos)
	check(clear, "no obstacles, pickups or starts on any hill")


## CPUs playing for it: it must be fought over, and rounds must be decided.
func _test_hill_play(arena: int) -> void:
	for n: int in [2, 4]:
		var m := JoustMatch.new(ArenaMap.new(arena, 1, 1))
		m.rng.seed = 11
		m.endless = true
		for i in n:
			m.add_car(Car.new("CPU%d" % i, Color.RED), AIDriver.new(1))
		var rounds := 12
		var time := 0.0
		var used := [0, 0, 0]  # Ticks with nobody, a king, several.
		var by_hold := 0
		var draws := 0
		var outs := 0
		var broken := 0
		var kings := {}
		for r in rounds:
			m.start_round()
			var before := 0
			for s in m.scores:
				before += s
			var was := {}
			while m.phase != JoustMatch.Phase.ROUND_END:
				m.step(1.0 / 120)
				if m.phase == JoustMatch.Phase.COUNTDOWN:
					continue
				time += 1.0 / 120 / rounds
				used[mini(m.on_hill().size(), 2)] += 1
				for c in m.cars:
					outs += int(was.get(c, true) and not c.alive())
					was[c] = c.alive()
					broken += int(c.wrecked() and not was.get([c], false))
					was[[c]] = c.wrecked()
			for c in m.cars:
				by_hold += int(c.held >= m.hold_time())
				if c.held > 1.0:
					kings[[r, c]] = true
			var after := 0
			for s in m.scores:
				after += s
			draws += int(after == before)
		var all: float = used[0] + used[1] + used[2]
		print("hill, %s, %d cars: average %.0f s, %d of %d by holding, %d draws, free %d%% held %d%% contested %d%%, kings a round %.1f, unseated a round %.1f, broken %.1f, wins %s" % [
			ArenaMap.ARENAS[arena].name, n, time, by_hold, rounds, draws, used[0] * 100 / all, used[1] * 100 / all, used[2] * 100 / all, float(kings.size()) / rounds, float(outs) / rounds, float(broken) / rounds, m.scores])
		check(draws <= 1, "rounds are decided")
		check(by_hold >= rounds / 2, "mostly by holding the hill")
		check(kings.size() > rounds * 1.3, "and the hill changes hands")
		m.free()


# --- Online: a host and a client in one process, over a simulated connection ---

class Pair extends RefCounted:
	var host := NetSession.new()
	var client := NetSession.new()
	var links: Array[FakeLink]
	var client_driver: RefCounted

	func _init(delay: float, loss: float, p_client_driver: RefCounted, host_driver: RefCounted = null, goal := 0) -> void:
		client_driver = p_client_driver
		links = FakeLink.pair("h", "c")
		for l in links:
			l.delay = delay
			l.jitter = delay * 0.4
			l.loss = loss
			l.rng.seed = 9
		var people := [{"id": "h", "name": "Host"}, {"id": "c", "name": "Guest"}]
		host.setup(links[0], "h", "h", people, 0, 1, goal)
		client.setup(links[1], "c", "h", people)
		host.ready_to_play.connect(build.bind(host, host_driver if host_driver else AIDriver.new(1)))
		client.ready_to_play.connect(build.bind(client, client_driver))
		host.begin()
		client.begin()
		links[1].joined.emit("h")
		links[0].joined.emit("c")

	func build(info: Dictionary, net: NetSession, driver: RefCounted) -> void:
		var m := JoustMatch.new(ArenaMap.new(info.arena, info.clutter, info.goal))
		m.rng.seed = 3
		m.endless = true
		for i in 2:
			m.add_car(Car.new(info.names[i], Color.RED), driver if i == info.me else null)
		net.attach(m)

	func run(seconds: float, each := Callable()) -> void:
		for i in int(seconds * 120):
			host.tick(1.0 / 120)
			client.tick(1.0 / 120)
			if each.is_valid():
				each.call()

	func done() -> void:
		host.game.free()
		client.game.free()
		host.free()
		client.free()


func _test_net(delay: float, loss: float) -> void:
	print("online, %d ms each way, %d%% loss" % [delay * 1000, loss * 100])
	var p := Pair.new(delay, loss, AIDriver.new(1))
	p.run(1.0)
	check(p.client.game != null and p.client.game.map.obstacles.size() == p.host.game.map.obstacles.size(), "client gets the host's arena")
	# How far a correction moves my own car, and how far off the drawn cars are.
	var fix := [0.0, 0.0, 0]
	var agree := [0, 0]
	check(p.client.game.starts == p.host.game.starts and p.client.game.starts.size() == 2, "and starts where the host says")
	p.run(90.0, func() -> void:
		# A round can outlast this test: cut a long first one short.
		if p.host.game.round_no == 1 and p.host.game.phase == JoustMatch.Phase.FIGHT and p.host.game.clock < 40.0:
			p.host.game.clock = 0.0
		var c := p.client.game.cars[1]
		fix[0] += c.shown_pos().distance_to(c.pos)
		fix[1] = maxf(fix[1], c.shown_pos().distance_to(c.pos))
		fix[2] += 1
		agree[1] += 1
		if p.client.game.round_no == p.host.game.round_no:
			agree[0] += 1)
	print("  own car: average hidden correction %.2f m, largest %.2f m, ping shown %d ms, rounds %d" % [fix[0] / fix[2], fix[1], p.client.game.ping_ms, p.host.game.round_no])
	check(fix[0] / fix[2] < 0.35, "own car runs smoothly")
	check(p.host.game.round_no > 1 and agree[0] > agree[1] * 0.95, "rounds stay in step")
	check(not [PackedInt32Array([0, 0]), PackedInt32Array([1]), PackedInt32Array([0, 2]), [0, 1], null].any(p.client._are_starts) and p.client._are_starts(PackedInt32Array([1, 0])), "nonsense starts are refused")
	check(p.host.game.cars[1].rider_hp < 100 or p.host.game.scores != [0, 0], "fighting happens")
	# Their own car breaks: the host drives it from now on.
	fix[0] = 0.0
	fix[2] = 0
	var went := [0.0, p.host.game.cars[1].pos]
	p.run(10.0, func() -> void:
		if p.host.game.phase != JoustMatch.Phase.FIGHT:
			return
		p.host.game.cars[0].rider_hp = 100.0
		p.host.game.cars[1].rider_hp = 100.0
		p.host.game.cars[1].car_hp = 0.0
		var c := p.client.game.cars[1]
		fix[0] += c.shown_pos().distance_to(c.pos)
		fix[2] += 1
		went[0] += p.host.game.cars[1].pos.distance_to(went[1])
		went[1] = p.host.game.cars[1].pos)
	print("  own car broken: average hidden correction %.2f m over %.0f m" % [fix[0] / maxi(fix[2], 1), went[0]])
	check(went[0] > 10.0 and fix[0] / maxi(fix[2], 1) < 0.5, "a broken car runs smoothly too")
	var told := []
	p.client.game.match_finished.connect(func(a: Array) -> void: told.append(a))
	p.host.game._fx("won", [Awards.give(p.host.game.cars)])
	p.run(1.0)
	check(told.size() == 1 and told[0].size() >= 2 and told[0][0][1] is String, "the awards reach the client")
	# Stop everything and let the last packets land: both sides must match.
	for l in p.links:
		l.loss = 0.0
	var worst := [0.0]
	p.host.game.phase = JoustMatch.Phase.MATCH_END
	p.host.game.haywire = false
	for c in p.host.game.cars:
		c.car_hp = 0.0
	p.run(5.0)
	for i in 2:
		worst[0] = maxf(worst[0], p.host.game.cars[i].pos.distance_to(p.client.game.cars[i].pos))
		worst[0] = maxf(worst[0], absf(p.host.game.cars[i].rider_hp - p.client.game.cars[i].rider_hp))
	check(worst[0] < 0.05 and p.host.game.scores == p.client.game.scores, "both sides end with the same positions, health and score")
	p.done()


class Hopper extends RefCounted:
	var n := 0
	var pressed := 0
	func think(car: Car, _cars: Array[Car], _dt: float) -> void:
		n += 1
		car.throttle = 0.3
		car.jump = n % 150 == 0
		pressed += int(car.jump)


## Lost packets must neither lose a jump nor repeat one.
func _test_net_jumps() -> void:
	print("online, jumping with 20% loss")
	var hopper := Hopper.new()
	var p := Pair.new(0.05, 0.2, hopper, Dummy.new())
	p.run(3.6)
	p.host.game.map.pickups.clear()
	p.host.game.cars[1].jumps = 99
	var seen := [0, true, hopper.pressed, 0.0]
	p.run(12.0, func() -> void:
		var up := not p.host.game.cars[1].grounded and p.host.game.cars[1].vy > 0.0
		seen[0] += int(up and not seen[1])
		seen[1] = up
		seen[3] = maxf(seen[3], absf(p.client.game.cars[1]._drift_y)))
	var asked: int = hopper.pressed - seen[2]
	check(absi(seen[0] - asked) <= 1 and asked > 5, "%d presses, %d jumps" % [asked, seen[0]])
	check(seen[3] < 0.6, "and they look smooth (largest height correction %.2f m)" % seen[3])
	p.done()


## Lance-first charge at someone who raises their guard `early` seconds before
## the hit, facing `off` radians away from it. Returns [attacker lost, defender lost].
func parry(early: float, off: float, wreck := false, speed := 14.0, mine := 0.0) -> Array:
	var m := duel()
	place(m, 16 if mine == 0.0 else 8, speed, mine)
	var b := m.cars[1]
	b.lance_angle = PI + off
	b.aim = PI + off
	if wreck:
		b.car_hp = 0
	b.lance_cooldown = 9.0  # Only the block is being tested.
	var done := false
	for i in 600:
		if m.cars[0].lance_cooldown > 0.0 or m.cars[0].pos.x >= b.pos.x - 1.0:
			break
		var gap := b.pos.x - m.cars[0].pos.x - Rules.LANCE_LENGTH - Rules.CAR_RADIUS
		if not done and gap / (m.cars[0].vel.x - b.vel.x) < early:
			b.block = true
			done = true
		m.step(1.0 / 120)
	while not m._clashes.is_empty():
		m.step(1.0 / 120)
	var r := [100.0 - m.cars[0].rider_hp, 100.0 - b.rider_hp]
	m.free()
	return r


## A charges B, who blocks `early` seconds before the hit. A blocks back `after`
## seconds into the clash (below 0: never). Returns the match just after it is settled.
func clash(early: float, after: float, blocks := 1, wreck := false) -> JoustMatch:
	var m := duel()
	place(m, 16, 14, 0)
	var a := m.cars[0]
	var b := m.cars[1]
	a.blocks = blocks
	b.lance_cooldown = 9.0
	if wreck:
		b.car_hp = 0
	var raised := false
	for i in 200:
		if a.lance_cooldown > 0.0:
			break
		if not raised and (b.pos.x - a.pos.x - Rules.LANCE_LENGTH - Rules.CAR_RADIUS) / a.vel.x < early:
			raised = true
			b.block = true
		m.step(1.0 / 120)
	var t := 0.0
	var pressed := false
	while t < Rules.CLASH_TIME + 0.2 and maxf(absf(a.vel.x), absf(b.vel.x)) < Rules.BLOCK_KICK * 0.9:
		if after >= 0.0 and t >= after and not pressed:
			pressed = true
			a.block = true
		var frozen := m._hitstop > 0.0
		m.step(1.0 / 120)
		if not frozen:
			t += 1.0 / 120
	return m


func _test_clash() -> void:
	print("cancelling a block")
	for early: float in [0.08, 0.25]:
		var kind := "perfect" if early < Rules.PERFECT_TIME else "ordinary"
		var m := clash(early, -1.0)
		check(m.cars[0].vel.x < -Rules.BLOCK_KICK * 0.9 and absf(m.cars[1].vel.x) < 8.0, "%s block: the attacker is thrown off" % kind)
		check((m.cars[0].rider_hp < 100.0) == (kind == "perfect"), "and only a perfect one hurts them")
		m.free()
		m = clash(early, 0.12)
		check(m.cars[1].vel.x > Rules.BLOCK_KICK * 0.9 and absf(m.cars[0].vel.x) < 8.0, "%s block cancelled: the blocker is thrown off instead" % kind)
		check(m.cars[0].rider_hp == 100.0 and m.cars[0].blocks == 0, "nothing goes back, and it costs a block")
		# Straight back onto the blocker's lance: it has to recover first.
		check(m.cars[1].guard == 0.0 and m.cars[1].lance_cooldown > Rules.STRIKE_COOLDOWN - 0.1, "the blocker's shield is gone and their lance is out of action")
		m.cars[0].pos = m.cars[1].pos - Vector2(6.5, 0)
		m.cars[0].vel = Vector2(4, 0)
		m.cars[1].vel = Vector2(-6, 0)
		m.cars[1].lance_angle = PI
		m.cars[1].aim = PI
		run(m, 0.3)
		check(m.cars[0].rider_hp == 100.0, "so they cannot hurt the canceller")
		m.free()
	for late: Array in [[Rules.CLASH_TIME + 0.05, 1, "too late"], [0.15, 0, "no blocks left"], [0.0, 1, "pressed at once"], [Rules.CLASH_EARLY - 0.03, 1, "too soon to have seen it"]]:
		var m := clash(0.08, late[0], late[1])
		check(m.cars[0].vel.x < -Rules.BLOCK_KICK * 0.9 and m.cars[0].rider_hp < 100.0, "%s: no cancel" % late[2])
		if late[0] < Rules.CLASH_EARLY:
			check(m.cars[0].blocks == late[1], "and it costs nothing")
		m.free()
	var m2 := duel()
	place(m2, 6.6, 14, 0)
	m2.cars[1].lance_cooldown = 9.0
	m2.cars[1].block = true
	var since := -1.0
	for i in 90:
		var locked := m2.cars[0].clash > 0.0
		if locked and m2._hitstop <= 0.0:
			since += 1.0 / 120 if since >= 0.0 else 1.0
			m2.cars[0].block = absf(since - 0.05) < 0.005 or absf(since - 0.2) < 0.005
		m2.step(1.0 / 120)
	check(m2.cars[1].vel.x > 0.0 and m2.cars[0].blocks == 0, "pressing again in time still cancels")
	m2.free()
	_test_starting_points()
	_test_cue()
	var w := clash(0.08, -1.0, 1, true)
	check(w.cars[0].vel.x > -5.0 and w.cars[0].clash == 0.0, "a wreck's half block throws nobody")
	w.free()


## Tells the player who can block back, and nobody else.
func _test_cue() -> void:
	for blocks in 2:
		var m := duel()
		m.cars[0].driver = PlayerDriver.new()
		place(m, 6.6, 14, 0)
		m.cars[0].blocks = blocks
		m.cars[1].lance_cooldown = 9.0
		m.cars[1].block = true
		var most := [0.0, 0.0]
		for i in 120:
			m.step(1.0 / 120)
			for k in 2:
				most[k] = maxf(most[k], m.cars[k].cue)
		check((most[0] > Rules.CLASH_TIME * 0.9) == (blocks > 0) and most[1] == 0.0 and m.cars[0].cue == 0.0, "with %d blocks left, %s" % [blocks, "the player is told to block back, for as long as they can" if blocks else "nobody is told to"])
		m.free()


func _test_starting_points() -> void:
	var m := duel()
	var c := m.cars[0]
	c.start_blocks = 3
	c.start_jumps = 0
	m.start_round()
	check(c.blocks == 3 and c.jumps == 0 and m.cars[1].blocks == Rules.BLOCK_START, "start with as many blocks and jumps as were chosen")
	m._bring_back(c)
	check(c.blocks == 3 and c.jumps == 0, "also when put back in King of the Hill")
	m.free()


## What a recording says about a block being cancelled, and not.
func _test_recorder() -> void:
	print("recorder")
	for press: bool in [true, false]:
		var m := duel()
		var rec := Recorder.new(m, ["human", "old"])
		place(m, 6.6, 14, 0)
		m.cars[1].lance_cooldown = 9.0
		m.cars[1].block = true
		var wait := 32  # Steps, of which some pass in the freeze of the hit.
		for i in 90:
			m.step(1.0 / 120)
			rec.sample()
			if m.cars[0].clash > 0.0:
				wait -= 1
				m.cars[0].block = press and wait == 0
		var said := rec.events.filter(func(e: Array) -> bool: return e[3] == 0).map(func(e: Array) -> String: return e[0])
		check(said == (["locked", "cancelled", "guard"] if press else ["locked", "thrown"]), "notes what happened: %s" % [said])
		check(rec.frames.size() > 0 and rec.frames.size() % (Car.PACKED * 2) == 0, "and where the cars were")
		rec.free()
		m.free()


func _test_block() -> void:
	print("blocking")
	var open := parry(-1.0, 0.0)
	var perfect := parry(0.08, 0.0)
	check(open[1] > 10 and open[0] == 0, "no block: %.0f damage" % open[1])
	check(perfect[1] == 0 and is_equal_approx(perfect[0], open[1]), "perfect block: all of it goes back")
	var early := parry(0.25, 0.0)
	check(early[0] == 0 and early[1] > 0 and early[1] < open[1] * 0.25, "a little early: most of it stopped (%.0f)" % early[1])
	check(is_equal_approx(parry(0.5, 0.0)[1], open[1]), "far too early: guard is down again")
	var taken: Array[float] = []
	for off: float in [0.3, 0.55, 0.85, 1.2]:
		taken.append(parry(0.08, off)[1])
	check(taken[0] < taken[1] and taken[1] < taken[2] and taken[2] < taken[3] and taken[2] > open[1] * 0.75 and is_equal_approx(taken[3], open[1]), "worse the further off it points %s" % [taken])
	var wreck := parry(0.08, 0.0, true)
	check(wreck[0] == 0 and wreck[1] > open[1] * 0.5 and wreck[1] < open[1] * 0.65, "a wreck blocks by less than half and sends nothing back")

	# Whose speed is it? Here the blocker drives at the lance too.
	var into := parry(0.08, 0.0, false, 0.0, 14.0)
	var into_open := parry(-1.0, 0.0, false, 0.0, 14.0)
	check(into[0] == 0 and into[1] > 10 and is_equal_approx(into[1], into_open[1]), "driving into a lance that stands still: a block does nothing %s" % [into])
	var mostly := parry(0.08, 0.0, false, 3.0, 12.0)
	var mostly_open := parry(-1.0, 0.0, false, 3.0, 12.0)
	check(mostly[0] == 0 and mostly[1] > mostly_open[1] * 0.4 and mostly[1] < mostly_open[1], "mostly my own speed: a weak block, nothing back %s of %.0f" % [mostly, mostly_open[1]])
	var both := parry(0.08, 0.0, false, 9.0, 9.0)
	var both_open := parry(-1.0, 0.0, false, 9.0, 9.0)
	check(both[1] == 0 and absf(both[0] / both_open[1] - 0.5) < 0.1, "charging each other: perfect, and their half goes back %s of %.0f" % [both, both_open[1]])

	var m := duel()
	place(m, 30, 0, 0)
	var up := 0
	m.cars[0].blocks = 3
	for i in 240:
		m.cars[0].block = true
		var was := m.cars[0].guard
		m.step(1.0 / 120)
		up += int(m.cars[0].guard > was)
	check(up == 2, "holding or mashing it gives one guard per %.1f s" % Rules.GUARD_WAIT)
	check(m.cars[0].blocks == 1, "each one costs a block")
	m.cars[0].blocks = 0
	run(m, 1.5)
	m.cars[0].block = true
	run(m, 0.1)
	check(m.cars[0].guard == 0.0, "no blocks left, no guard")
	# Guard up, lance on target, plenty of speed: no strike until it drops.
	place(m, 5.8, 10, 0)
	m.cars[1].lance_angle = PI / 2
	m.cars[1].aim = PI / 2
	m.cars[0].block = true
	run(m, 0.15)
	check(m.cars[1].rider_hp == 100, "no striking from behind a guard")
	# Rams go through.
	place(m, 4, 14, 0)
	m.cars[0].lance_angle = PI / 2
	m.cars[0].aim = PI / 2
	m.cars[1].block = true
	run(m, 0.3)
	check(m.cars[1].car_hp < 85, "a ram beats a block")
	m.free()


class Guarder extends RefCounted:
	var now := false
	func think(car: Car, _cars: Array[Car], _dt: float) -> void:
		car.throttle = 0.0
		car.aim = PI
		car.block = now
		now = false


## The host strikes a remote player who blocks when the hit is `ahead` seconds away on their own screen.
func _remote_block(delay: float, loss: float, ahead: float) -> Array:
	var guarder := Guarder.new()
	var p := Pair.new(delay, loss, guarder, Dummy.new())
	p.run(4.0)
	for g: JoustMatch in [p.host.game, p.client.game]:
		g.map.solids.clear()
		g.map.obstacles.clear()
		g.map.pickups.clear()
	var a := p.host.game.cars[0]
	var b := p.host.game.cars[1]
	a.reset(Vector2(-14, 0), 0.0)
	b.reset(Vector2(8, 0), PI)
	a.vel = Vector2(12, 0)
	(a.driver as Dummy).gas = 0.7
	b.lance_cooldown = 9.0
	var s := {"pressed": false}
	p.run(2.5, func() -> void:
		var x := p.client.game.cars[0]
		var gap := p.client.game.cars[1].pos.x - x.pos.x - Rules.LANCE_LENGTH - Rules.CAR_RADIUS
		if not s.pressed and x.vel.x > 5.0 and gap / x.vel.x < ahead:
			s.pressed = true
			guarder.now = true)
	var r := [100.0 - a.rider_hp, 100.0 - b.rider_hp]
	p.done()
	return r


func _test_net_blocks() -> void:
	print("online, blocking with delay")
	for delay: float in [0.02, 0.06, 0.12]:
		var r := _remote_block(delay, 0.05, 0.05)
		check(r[0] > 5 and r[1] == 0, "%d ms ping: a block timed on their own screen is perfect %s" % [delay * 2000, r])
	var missed := _remote_block(0.06, 0.05, -9.0)
	check(missed[0] == 0 and missed[1] > 5, "no block, no mercy %s" % [missed])
	for delay: float in [0.02, 0.06]:
		check(_remote_cancel(delay, 0.2), "%d ms ping: blocking back 0.2 s after seeing the block cancels it" % (delay * 2000))
	check(not _remote_cancel(0.02, 0.5), "but not half a second after")
	check(not _remote_cancel(0.02, 0.05), "nor sooner than anybody could react")


## A remote player strikes the host, who blocks; the player blocks back `wait`
## seconds after that shows on their screen. True if the host is thrown off.
func _remote_cancel(delay: float, wait: float) -> bool:
	var guarder := Guarder.new()
	var p := Pair.new(delay, 0.0, guarder, Dummy.new())
	p.run(4.0)
	for g: JoustMatch in [p.host.game, p.client.game]:
		g.map.solids.clear()
		g.map.obstacles.clear()
		g.map.pickups.clear()
	var a := p.host.game.cars[0]
	var b := p.host.game.cars[1]
	a.reset(Vector2(-5, 0), 0.0)
	b.reset(Vector2(8, 0), PI)
	b.vel = Vector2(-14, 0)
	a.lance_cooldown = 9.0
	var s := {"since": -1.0, "pressed": false, "thrown": 0.0}
	p.run(1.5, func() -> void:
		var gap := b.pos.x - a.pos.x - Rules.LANCE_LENGTH - Rules.CAR_RADIUS
		if s.since < 0.0 and b.vel.x < -5.0 and gap / -b.vel.x < 0.08:
			a.block = true
		if b.clash > 0.0 and s.since < 0.0:
			s.since = 0.0
		elif s.since >= 0.0:
			s.since += 1.0 / 120
		if s.since > delay + wait and not s.pressed:
			s.pressed = true
			guarder.now = true
		s.thrown = minf(s.thrown, a.vel.x))
	p.done()
	return s.since >= 0.0 and s.thrown < -Rules.BLOCK_KICK * 0.9


## An altered client: flips its aim every tick, wants 50x throttle, sends junk.
class Cheat extends RefCounted:
	var n := 0
	func think(car: Car, _cars: Array[Car], _dt: float) -> void:
		n += 1
		car.throttle = 50.0
		car.aim = wrapf(car.lance_angle + 3.0, -PI, PI)
		car.aim_pitch = 9.0 if n % 2 else -9.0
		car.jump = true


func _test_net_abuse() -> void:
	print("online, cheating client")
	var p := Pair.new(0.02, 0.0, Cheat.new(), Dummy.new())
	p.run(3.5)
	var seen := [0.0, 0.0, p.host.game.cars[1].lance_angle, 0.0, 0]
	p.host.game.map.pickups.clear()
	p.run(6.0, func() -> void:
		var c := p.host.game.cars[1]
		seen[0] = maxf(seen[0], c.vel.length())
		seen[1] = maxf(seen[1], absf(angle_difference(seen[2], c.lance_angle)) * 120.0)
		seen[2] = c.lance_angle
		seen[3] = maxf(seen[3], absf(c.lance_pitch))
		seen[4] = mini(seen[4], c.jumps))
	check(seen[0] < 18.5, "speed limit holds (%.1f m/s)" % seen[0])
	check(seen[1] < Rules.LANCE_TURN * 1.05, "lance speed limit holds (%.2f rad/s)" % seen[1])
	check(seen[3] <= -Rules.PITCH_DOWN and seen[4] == 0 and p.host.game.cars[1].jumps == 0, "no jumping without points")
	var before := p.host.game.cars[1].rider_hp
	var state := PackedFloat32Array()
	state.resize(Car.PACKED * 2)
	for junk: Variant in [[], ["x"], [4], [4, NAN, NAN, NAN, NAN, NAN, NAN, NAN], [4, "a", [], {}, null, 1, 1, 1], [4, 1e6, 1, 1, 1, 1, 1], [2, 9999, 1, 0, 1, 0, 0, [3, 3], state, 0, 0], [3, [["unseat", [0, Vector2.RIGHT, 9.0]]]], [1, 5, state, PackedVector3Array()], 7, "hello"]:
		p.links[1].send("h", var_to_bytes(junk), true)
	p.links[1].send("h", PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9]), true)
	p.run(0.5)
	check(p.host.game.scores == [0, 0] and p.host.game.cars[1].rider_hp <= before and p.host.game.cars[0].pos.is_finite(), "junk and forged results are ignored")
	p.done()


func _test_net_hill() -> void:
	print("online, king of the hill")
	# The client is only told the goal by the host.
	var p := Pair.new(0.05, 0.05, Dummy.new(), Dummy.new(), 1)
	p.run(4.0)
	check(p.client.game.map.has_hill() and p.client.goal == 1, "the client plays the host's goal")
	var h := p.host.game
	var c := p.client.game
	h.haywire = false
	h.cars[1].reset(Vector2.ZERO, 0.0)
	p.run(3.0)
	check(h.cars[1].held > 2.5 and absf(h.cars[1].held - c.cars[1].held) < 0.3, "both see the king's time")
	check(c.on_hill() == [c.cars[1]], "and who the king is")
	h.cars[1].hurt_rider(200)
	h._after_damage(h.cars[1], true, false, Vector2.RIGHT, 5.0)
	p.run(1.0)
	check(not c.cars[1].alive() and c.cars[1].back > 0.0 and c.cars[1]._flying, "the client sees itself unseated, and how long for")
	p.run(Rules.HILL_BACK)
	check(c.cars[1].alive() and not c.cars[1]._flying and c.cars[1]._lance_pivot.visible, "then back in the seat")
	check(c.cars[1].pos.distance_to(h.cars[1].pos) < 0.5, "in the same place")
	p.done()


func _test_net_rejoin() -> void:
	print("online, dropped connection")
	var p := Pair.new(0.03, 0.0, Dummy.new(), Dummy.new())
	p.run(4.0)
	p.links[0].left.emit("c")
	check(p.host.game.cars[1].driver is AIDriver, "CPU takes over")
	p.run(1.0)
	var old := p.client.game
	p.links[0].joined.emit("c")
	p.run(1.0)
	check(p.host.game.cars[1].driver is RemoteDriver and p.client.game != old, "player gets their car back")
	check(p.client.game.cars[1].pos.distance_to(p.host.game.cars[1].pos) < 1.5, "and carries on from where it was")
	old.free()
	p.done()


func _test_net_alone() -> void:
	print("online, playing alone")
	var net := NetSession.new()
	var given := [{"id": "h", "name": "Host"}]
	net.setup(NetLink.new(), "h", "h", given, 0, 1)
	net.ready_to_play.connect(func(info: Dictionary) -> void:
		var m := JoustMatch.new(ArenaMap.new(info.arena, info.clutter))
		for i in info.names.size():
			m.add_car(Car.new(info.names[i], Color.RED), AIDriver.new(1) if i == info.me else null)
		net.attach(m))
	net.begin()
	check(net.game != null and net.game.cars.size() == 4 and given.size() == 1, "starts at once with three computer drivers")
	check(net.game.cars.slice(1).all(func(c: Car) -> bool: return c.driver is AIDriver), "who drive themselves")
	check(net.players.map(func(p: Dictionary) -> String: return p.id) == ["h", "cpu1", "cpu2", "cpu3"], "under the ids the site expects")
	net.set_roster(["h"])
	for i in 120 * 110 * 15:
		net.tick(1.0 / 120)
		if net.game.phase == JoustMatch.Phase.MATCH_END:
			break
	check(net.game.scores.count(JoustMatch.WINS_NEEDED) == 1, "and somebody wins it %s" % [net.game.scores])
	net.game.free()
	net.free()

extends SceneTree
## godot --headless --path . -s tests/run_tests.gd
## Add `-- rules`, `-- ai2`, `-- maps`, `-- wreck` or `-- ai4` to run one part; they are independent.

var _fails := 0


func _initialize() -> void:
	seed(1)
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty() or "rules" in parts:
		_test_rules()
		_test_wreck()
		_test_ram()
		_test_stalemate()
	if parts.is_empty() or "ai2" in parts:
		_test_ai_rounds(2)
	if parts.is_empty() or "maps" in parts:
		_test_layouts()
		_test_pillar()
		for arena in ArenaMap.ARENAS.size():
			_test_map(arena)
	if parts.is_empty() or "wreck" in parts:
		for level in 3:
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
	var m := JoustMatch.new()
	m.add_car(Car.new("A", Color.RED), Dummy.new())
	m.add_car(Car.new("B", Color.BLUE), Dummy.new())
	m.start_round()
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


func _test_rules() -> void:
	print("rules")
	var d := Vector2.RIGHT
	check(is_equal_approx(Rules.closing_speed(d * 15, Vector2.ZERO, d), Rules.closing_speed(Vector2.ZERO, -d * 15, d)), "same closing speed whoever is moving")
	var slow: float = Rules.strike_damage(8, 0).rider
	var fast: float = Rules.strike_damage(16, 0).rider
	check(fast > slow and slow > 0, "faster strike hurts more")
	var off := Rules.closing_speed(d * 15, Vector2.ZERO, d.rotated(1.0))
	check(off < 15 * 0.6, "badly aimed lance hurts less")
	check(Rules.closing_speed(d * 15, Vector2.ZERO, -d) < 0, "lance pointing away does nothing")
	var r := Rules.ram_damage(d * 15, Vector2.ZERO, d)
	check(r.y > r.x * 3, "rammed car takes most of the damage")


func _test_wreck() -> void:
	print("wreck")
	var m := duel()
	place(m, 8, 0, 0)
	m.cars[1].car_hp = 0
	(m.cars[1].driver as Dummy).gas = 1.0
	run(m, 1.0)
	check(m.cars[1].pos.is_equal_approx(Vector2(4, 0)), "wreck cannot drive")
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
	run(m, 3)
	check(m.scores[0] == 1, "both wrecked: healthier rider wins")
	m.free()


## Equal riders, equal skill, but one car is dead: how often does the wreck win?
func _test_wreck_odds(level: int) -> void:
	var m := JoustMatch.new()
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
		while m.phase == JoustMatch.Phase.FIGHT:
			m.step(1.0 / 120)
		hp_left += m.cars[0].rider_hp / n
	print("wreck odds, level %d: driver %d, wreck %d of %d, driver hp left %.0f" % [level, m.scores[0], m.scores[1], n, hp_left])
	check(m.scores[0] >= 65, "a working car is a clear advantage")
	if level < 2: # Champions rarely throw away a lead.
		check(m.scores[1] >= 5, "a wreck still has a chance")
	m.free()


func _test_ai_rounds(n: int) -> void:
	print("AI rounds, %d cars" % n)
	var m := JoustMatch.new()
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
	check(decided_by_judges <= 14, "most rounds end with an unseating")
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
						clear = clear and c.pos.distance_to(o.pos) > o.radius + 0.6
			judged += int(m.cars.filter(func(c: Car) -> bool: return c.alive()).size() > 1)
		print("%s, %s, %d cars: average %.0f s, judged %d of %d" % [ArenaMap.ARENAS[arena].name, ArenaMap.CLUTTER[clutter], m.cars.size(), time - 3.0, judged, n])
		check(clear, "nobody ends up inside an obstacle or wall")
		check(judged <= n / 2, "most rounds end with an unseating")
		m.free()

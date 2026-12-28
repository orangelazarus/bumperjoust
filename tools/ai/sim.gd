extends SceneTree
## Plays matches between computer drivers without a display, as fast as it can.
## godot --headless --path . -s tools/ai/sim.gd -- jobs.json results.json
## A job: {arena, goal, clutter, seed, rounds, cars: [{ai, level, weights}]},
## (and limits, to try without one), where ai is "old", "rival" or "camper". tune.py writes these.

const Traits := preload("res://tools/ai/traits.gd")
const DT := 1.0 / 120


## Somebody who just hangs about on the hill.
class Camper extends AIDriver:
	func _wants_hill(car: Car, _cars: Array[Car]) -> bool:
		return not car.wrecked()

	func _brawl(_car: Car, _cars: Array[Car], _dt: float) -> bool:
		return false

	func _hold_hill(car: Car, dt: float) -> void:
		if not car.map.on_hill(car.pos, car.y):
			super(car, dt)
			return
		var size := car.map.hill.size
		_drive_to(car, Vector2.from_angle(_clock * 0.8) * minf(size.x, size.y) * 0.22, car.map.hill_y)
		if car.vel.length() > 5.0:
			car.throttle = -0.5


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var jobs: Array = JSON.parse_string(FileAccess.get_file_as_string(a[0]))
	var out := []
	for j: Dictionary in jobs:
		out.append(play(j))
	var f := FileAccess.open(a[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()


func driver(d: Dictionary) -> RefCounted:
	match d.ai:
		"rival":
			var r := RivalDriver.new(int(d.level), d.get("weights", {}))
			r.limits = r.limits.duplicate()
			r.limits.merge(d.get("limits", {}), true)  # Only to see what each one costs.
			return r
		"camper": return Camper.new(int(d.level))
	return AIDriver.new(int(d.level))


func play(j: Dictionary) -> Dictionary:
	seed(int(j.seed))
	var m := JoustMatch.new(ArenaMap.new(int(j.arena), int(j.get("clutter", 1)), int(j.goal)))
	m.rng.seed = int(j.seed)
	m.endless = true
	var who: Array[String] = []
	for d: Dictionary in j.cars:
		m.add_car(Car.new(d.ai, Color.RED), driver(d))
		who.append(d.ai)
	var rec := Recorder.new(m, who)
	var traits := []
	for c in m.cars:
		traits.append([])
	var secs := 0.0
	for r in int(j.rounds):
		m.start_round()
		rec.frames.clear()
		while m.phase != JoustMatch.Phase.ROUND_END:
			m.step(DT)
			rec.sample()
			secs += DT
		if j.get("traits", false):
			for i in m.cars.size():
				var t := Traits.of(rec.frames, Car.PACKED, m.cars.size(), i)
				if not t.is_empty():
					traits[i].append(t)
	rec.free()
	var wins := m.scores.duplicate()
	m.free()
	return {"wins": wins, "rounds": int(j.rounds), "seconds": secs, "traits": traits, "tag": j.get("tag")}

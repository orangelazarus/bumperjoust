class_name ArenaMap
extends RefCounted
## The shape of an arena and what is standing in it. Pure data and geometry, so
## the simulation, the computer drivers and the visuals all agree.

enum Kind { PILLAR, TYRES, BUMPER }

const S := 0.70710678
const NORMALS: Array[Vector2] = [
	Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
	Vector2(S, S), Vector2(S, -S), Vector2(-S, S), Vector2(-S, -S),
]

## Half width, half depth, and how much is cut off each corner (metres).
## Decks are [x, z, width, depth, height]. Ramps are [x, z, width, depth, low,
## high, uphill x] and climb along x. Both are given by their centre, are solid
## down to the floor, and appear twice: once as written, once turned half round.
## The hill of King of the Hill is [width, depth], always in the very middle.
## Grand has no deck there, so one is put up for it: lower than the others by
## more than a step, or drivers would take the wrong ramps to it.
const ARENAS := [
	{"name": "Classic", "x": 30.0, "z": 21.0, "corner": 9.0,
		"decks": [[0, 0, 12, 10, 2.4]], "ramps": [[10, 0, 8, 7, 0, 2.4, -1]], "hill": [12, 10]},
	{"name": "Grand", "x": 44.0, "z": 31.0, "corner": 13.0,
		"decks": [[18, -13, 10, 10, 3.0]], "ramps": [[8.5, -13, 9, 6, 0, 3.0, 1], [27.5, -13, 9, 6, 0, 3.0, -1]], "hill": [12, 10],
		"hill_deck": [0, 0, 12, 10, 2.3], "hill_ramp": [10, 0, 8, 7, 0, 2.3, -1]},
	{"name": "Colossal", "x": 60.0, "z": 42.0, "corner": 18.0,
		"decks": [[0, 0, 32, 18, 2.4], [0, 0, 8, 8, 4.8]], "ramps": [[20, 0, 8, 8, 0, 2.4, -1], [7.5, 0, 7, 6, 2.4, 4.8, -1]], "hill": [8, 8]},
	{"name": "Tiltyard", "x": 50.0, "z": 14.0, "corner": 5.0,
		"decks": [[0, 0, 18, 5.5, 2.4]], "ramps": [[13, 0, 8, 5.5, 0, 2.4, -1]], "hill": [12, 5.5]},
]
const CLUTTER: Array[String] = ["None", "A few", "Lots"]
const GOALS: Array[String] = ["Last one seated", "King of the hill"]

const AREA_PER_PAIR := 900.0
const GAP := 3.6             ## Always leaves room for a car to drive through.
const SPAWN_CLEAR := 6.0


class Obstacle extends RefCounted:
	var pos: Vector2
	var radius: float
	var kind: Kind

	func top() -> float:
		return 2.65 if kind == Kind.PILLAR else 1.0


## A deck or a ramp.
class Solid extends RefCounted:
	var rect: Rect2
	var low: float
	var high: float
	var uphill := 0.0        ## +1 or -1 along x; 0 for a deck.

	func height_at(p: Vector2) -> float:
		if uphill == 0.0:
			return high
		var t := clampf((p.x - rect.position.x) / rect.size.x, 0.0, 1.0)
		return lerpf(low, high, t if uphill > 0.0 else 1.0 - t)

	func nearest(p: Vector2) -> Vector2:
		return p.clamp(rect.position, rect.end)

	func foot() -> Vector2:
		return rect.get_center() - Vector2(uphill * (rect.size.x * 0.5 + 2.5), 0)

	func head() -> Vector2:
		return rect.get_center() + Vector2(uphill * (rect.size.x * 0.5 + 1.5), 0)


class Pickup extends RefCounted:
	var pos: Vector2
	var block := false       ## Gives a block instead of a jump.
	var wait := 0.0          ## Seconds until it is back; 0 = there.


var solids: Array[Solid] = []
var pickups: Array[Pickup] = []
var half_x: float
var half_z: float
var corner: float
var clutter: int
var obstacles: Array[Obstacle] = []
var hill := Rect2()          ## Empty unless playing King of the Hill.
var hill_y := 0.0


func _init(arena := 0, p_clutter := 0, goal := 0) -> void:
	var a: Dictionary = ARENAS[arena]
	half_x = a.x
	half_z = a.z
	corner = a.corner
	clutter = p_clutter
	var decks: Array = a.decks.duplicate()
	var ramps: Array = a.ramps.duplicate()
	if goal == 1 and a.has("hill_deck"):
		decks.append(a.hill_deck)
		ramps.append(a.hill_ramp)
	for d: Array in decks:
		_add_solid(Rect2(d[0] - d[2] * 0.5, d[1] - d[3] * 0.5, d[2], d[3]), d[4], d[4], 0.0)
	for r: Array in ramps:
		_add_solid(Rect2(r[0] - r[2] * 0.5, r[1] - r[3] * 0.5, r[2], r[3]), r[4], r[5], r[6])
	if goal == 1:
		var size := Vector2(a.hill[0], a.hill[1])
		hill = Rect2(-size * 0.5, size)
		hill_y = ground(Vector2.ZERO)


func has_hill() -> bool:
	return hill.has_area()


## Is something with its wheels at height `y` on the hill, or in the air over it?
func on_hill(p: Vector2, y: float) -> bool:
	return has_hill() and hill.has_point(p) and y > hill_y - Rules.HILL_BELOW


func _off_hill(p: Vector2, margin: float) -> bool:
	return not has_hill() or not hill.grow(margin).has_point(p)


## The Classic arena without its hill.
static func flat() -> ArenaMap:
	var m := ArenaMap.new()
	m.solids.clear()
	return m


func _add_solid(rect: Rect2, low: float, high: float, uphill: float) -> void:
	for turn: float in [1.0, -1.0]:
		var s := Solid.new()
		s.rect = rect if turn > 0.0 else Rect2(-rect.end, rect.size)
		s.low = low
		s.high = high
		s.uphill = uphill * turn
		if turn > 0.0 or s.rect != rect:
			solids.append(s)


## Height of the surface under `p` for something whose wheels are at `y`.
## Anything more than a step above it is a wall, not a floor.
func ground(p: Vector2, y := INF) -> float:
	var best := 0.0
	for s in solids:
		if s.rect.has_point(p):
			var h := s.height_at(p)
			if h > best and h <= y + Rules.STEP:
				best = h
	return best


## The first solid that a car at height `y` would run into on the way, or null.
func barrier(from: Vector2, y: float, to: Vector2) -> Solid:
	if solids.is_empty():
		return null
	var n := ceili(from.distance_to(to))
	for i in range(1, n + 1):
		var p := from.lerp(to, float(i) / n)
		for s in solids:
			if s.rect.has_point(p) and s.height_at(p) > y + Rules.STEP:
				return s
		y = ground(p, y)
	return null


## Distance from the centre to the wall whose outward normal is n.
func wall_distance(n: Vector2) -> float:
	if n.y == 0.0:
		return half_x
	if n.x == 0.0:
		return half_z
	return (half_x + half_z - corner) * S


func clamp_inside(p: Vector2, margin: float) -> Vector2:
	for n in NORMALS:
		var over := p.dot(n) - (wall_distance(n) - margin)
		if over > 0.0:
			p -= n * over
	return p


## Corners of the octagon grown outwards by `grow`.
func corners(grow := 0.0) -> PackedVector2Array:
	var x := half_x + grow
	var z := half_z + grow
	var c := corner + grow * (2.0 - sqrt(2.0))
	return PackedVector2Array([
		Vector2(x, -z + c), Vector2(x, z - c), Vector2(x - c, z), Vector2(-x + c, z),
		Vector2(-x, z - c), Vector2(-x, -z + c), Vector2(-x + c, -z), Vector2(x - c, -z),
	])


func spawn(i: int, count: int) -> Vector2:
	var a := PI + TAU * i / count
	return Vector2(cos(a) * half_x * 0.73, sin(a) * half_z * 0.66)


## New random layout. Obstacles come in pairs on opposite sides of the centre,
## so neither side of a duel gets the better half.
func scatter(rng: RandomNumberGenerator) -> void:
	obstacles.clear()
	var area := 4.0 * half_x * half_z - 2.0 * corner * corner
	var pairs := roundi(area / AREA_PER_PAIR * clutter)
	for i in pairs:
		for attempt in 40:
			var o := Obstacle.new()
			var roll := rng.randf()
			if roll < 0.45:
				o.kind = Kind.PILLAR
				o.radius = rng.randf_range(0.9, 1.7)
			elif roll < 0.75:
				o.kind = Kind.TYRES
				o.radius = rng.randf_range(1.0, 1.4)
			else:
				o.kind = Kind.BUMPER
				o.radius = 1.25
			o.pos = Vector2(rng.randf_range(-half_x, half_x), rng.randf_range(-half_z, half_z))
			if _fits(o):
				var twin := Obstacle.new()
				twin.kind = o.kind
				twin.radius = o.radius
				twin.pos = -o.pos
				obstacles.append(o)
				obstacles.append(twin)
				break
	_scatter_pickups(rng, area)


## One on each top deck, worth the climb (unless it is the hill, whose holder
## needs no more help), and the rest at random on the floor.
func _scatter_pickups(rng: RandomNumberGenerator, area: float) -> void:
	pickups.clear()
	var highest := 0.0
	for s in solids:
		highest = maxf(highest, s.high)
	for s in solids:
		if s.uphill == 0.0 and s.high == highest and _off_hill(s.rect.get_center(), 0.0):
			_add_pickup(s.rect.get_center())
	for i in 1 + roundi(area / 3500.0):
		for attempt in 40:
			var p := Vector2(rng.randf_range(-half_x, half_x), rng.randf_range(-half_z, half_z))
			if clamp_inside(p, 3.0) == p and p.length() > 4.0 and _off_hill(p, 2.0) and _off_solids(p, 2.0) and push_out(p, 2.0) == p:
				if pickups.all(func(q: Pickup) -> bool: return q.pos.distance_to(p) > 8.0):
					_add_pickup(p)
					_add_pickup(-p)
					break
	# Blocks lie well away from the walls, so nobody can sit in a corner on one.
	for i in 1 + roundi(area / 3500.0):
		for attempt in 60:
			var p := Vector2(rng.randf_range(-half_x, half_x), rng.randf_range(-half_z, half_z))
			if clamp_inside(p, 9.0) == p and p.length() > 4.0 and _off_hill(p, 2.0) and _off_solids(p, 2.0) and push_out(p, 2.0) == p:
				if pickups.all(func(q: Pickup) -> bool: return q.pos.distance_to(p) > 6.0):
					_add_pickup(p, true)
					_add_pickup(-p, true)
					break


func _add_pickup(p: Vector2, block := false) -> void:
	var k := Pickup.new()
	k.pos = p
	k.block = block
	pickups.append(k)


func _off_solids(p: Vector2, margin: float) -> bool:
	return solids.all(func(s: Solid) -> bool: return s.nearest(p).distance_to(p) >= margin)


func _fits(o: Obstacle) -> bool:
	if clamp_inside(o.pos, o.radius + GAP) != o.pos:
		return false
	if o.pos.length() < o.radius + GAP * 0.5:
		return false  # Would touch its own twin.
	if not _off_hill(o.pos, o.radius + GAP):
		return false
	if not _off_solids(o.pos, o.radius + GAP):
		return false
	for s in solids:
		if s.uphill != 0.0 and o.pos.distance_to(s.foot()) < o.radius + GAP + 1.0:
			return false  # Leave a way onto the ramps.
	for i in 4:
		if o.pos.distance_to(spawn(i, 4)) < o.radius + SPAWN_CLEAR:
			return false
	for other in obstacles:
		if o.pos.distance_to(other.pos) < o.radius + other.radius + GAP:
			return false
	return true


## Moves a point out of any obstacle, keeping `margin` clear.
func push_out(p: Vector2, margin: float) -> Vector2:
	for o in obstacles:
		var d := p - o.pos
		if d.length() < o.radius + margin:
			p = o.pos + (d.normalized() if d.length() > 0.01 else Vector2.RIGHT) * (o.radius + margin)
	return p


## True if a pillar, deck or ramp is in the way of a lance. Points are (x, height, z).
func lance_obstructed(from: Vector3, to: Vector3) -> bool:
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	for o in obstacles:
		if o.kind == Kind.PILLAR:
			var p := Geometry2D.get_closest_point_to_segment(o.pos, a, b)
			if p.distance_to(o.pos) < o.radius:
				var t := a.distance_to(p) / maxf(a.distance_to(b), 0.001)
				if lerpf(from.y, to.y, t) < o.top():
					return true
	for s in solids:
		if s.nearest(a).distance_to(a) > Rules.LANCE_LENGTH:
			continue
		for i in range(1, 7):
			var q := from.lerp(to, i / 6.0)
			var flat_q := Vector2(q.x, q.z)
			if s.rect.has_point(flat_q) and s.height_at(flat_q) > q.y + 0.05:
				return true
	return false


## Next place to head for on the way to `goal`, which is at height `goal_y`:
## straight there if nothing is in the way, else a ramp or the corner of a deck.
func route(from: Vector2, y: float, goal: Vector2, goal_y: float) -> Vector2:
	if solids.is_empty():
		return goal
	if goal_y > y + Rules.STEP:
		# Climb one storey at a time.
		var best_ramp: Solid = null
		var best := INF
		for s in solids:
			if s.uphill == 0.0 or s.high > goal_y + Rules.STEP:
				continue
			if s.rect.has_point(from) and y > s.low + 0.1:
				return s.head()
			if absf(y - s.low) < Rules.STEP:
				var d := from.distance_to(s.foot()) + s.head().distance_to(goal)
				if d < best:
					best = d
					best_ramp = s
		if best_ramp:
			var foot := best_ramp.foot()
			# Close enough and lined up: go for the top.
			var beyond := (foot.x - from.x) * best_ramp.uphill
			if absf(from.y - foot.y) < best_ramp.rect.size.y * 0.5 - 0.8 and beyond > -3.0:
				return best_ramp.head()
			goal = foot
	var wall := barrier(from, y, goal)
	if wall == null:
		return goal
	var way := goal
	var shortest := INF
	var box := wall.rect.grow(2.4)
	for c: Vector2 in [box.position, box.end, Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y)]:
		var d := from.distance_to(c) + c.distance_to(goal)
		if d < shortest and from.distance_to(c) > 1.5 and barrier(from, y, c) == null:
			shortest = d
			way = c
	return way


## Where to steer to reach `goal` without hitting anything on the way.
func detour(from: Vector2, goal: Vector2) -> Vector2:
	var way := goal - from
	var reach := minf(way.length(), 16.0)
	if reach < 0.5:
		return goal
	var dir := way.normalized()
	var nearest := INF
	var result := goal
	for o in obstacles:
		var rel := o.pos - from
		var along := rel.dot(dir)
		var side := dir.cross(rel)
		var room := o.radius + Rules.CAR_RADIUS + 0.4
		if along > 0.0 and along < reach + o.radius and absf(side) < room and along < nearest:
			nearest = along
			result = o.pos + dir.orthogonal() * (1.0 if side >= 0.0 else -1.0) * (room + 0.7)
	return result

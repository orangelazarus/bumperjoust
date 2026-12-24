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
const ARENAS := [
	{"name": "Classic", "x": 30.0, "z": 21.0, "corner": 9.0},
	{"name": "Grand", "x": 44.0, "z": 31.0, "corner": 13.0},
	{"name": "Colossal", "x": 60.0, "z": 42.0, "corner": 18.0},
	{"name": "Tiltyard", "x": 50.0, "z": 14.0, "corner": 5.0},
]
const CLUTTER: Array[String] = ["None", "A few", "Lots"]

const AREA_PER_PAIR := 900.0
const GAP := 3.6             ## Always leaves room for a car to drive through.
const SPAWN_CLEAR := 6.0


class Obstacle extends RefCounted:
	var pos: Vector2
	var radius: float
	var kind: Kind


var half_x: float
var half_z: float
var corner: float
var clutter: int
var obstacles: Array[Obstacle] = []


func _init(arena := 0, p_clutter := 0) -> void:
	var a: Dictionary = ARENAS[arena]
	half_x = a.x
	half_z = a.z
	corner = a.corner
	clutter = p_clutter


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


func _fits(o: Obstacle) -> bool:
	if clamp_inside(o.pos, o.radius + GAP) != o.pos:
		return false
	if o.pos.length() < o.radius + GAP * 0.5:
		return false  # Would touch its own twin.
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


## True if a pillar stands between two points. Other obstacles are too low.
func lance_obstructed(from: Vector2, to: Vector2) -> bool:
	for o in obstacles:
		if o.kind == Kind.PILLAR:
			if Geometry2D.get_closest_point_to_segment(o.pos, from, to).distance_to(o.pos) < o.radius:
				return true
	return false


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

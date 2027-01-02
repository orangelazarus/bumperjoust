class_name Car
extends Node3D
## One bumper car, its rider and lance. Positions are Vector2(x, z) plus a
## height `y` for the wheels; angles are clockwise seen from above.

const LANCE_HEIGHT := Rules.LANCE_HEIGHT

var display_name := "Car"
var color := Color.RED
var is_human := false
var driver: RefCounted
var map: ArenaMap

# Input, written by the driver each tick.
var throttle := 0.0
var steer := 0.0
var aim := 0.0               ## Desired lance angle (world).
var aim_pitch := 0.0         ## Desired tilt, up is positive.
var jump := false            ## True for the one tick the button goes down.
var block := false           ## Likewise.

# Simulation state.
var pos := Vector2.ZERO
var vel := Vector2.ZERO
var y := 0.0
var vy := 0.0
var grounded := true
var jumps := Rules.JUMP_START ## Jump points left.
var blocks := Rules.BLOCK_START ## Blocks left.
var start_jumps := Rules.JUMP_START ## What a fresh start gives; set from the menu.
var start_blocks := Rules.BLOCK_START
var heading := 0.0
var yaw_vel := 0.0
var lance_angle := 0.0
var lance_pitch := 0.0
var lance_cooldown := 0.0
var guard := 0.0             ## Seconds the guard stays up; 0 = down.
var guard_wait := 0.0        ## Seconds until it can go up again.
var clash := 0.0             ## My strike was just blocked: seconds left to cancel that.
var clash_early := 0.0       ## Seconds left of that in which a press to block is ignored.
var cue := 0.0               ## Looks only: seconds left of telling the player to block back.
var lance_blocked := false   ## Someone is inside the lance's reach.
var lance_down := false      ## The tip is being pressed onto the ground.
var singed := 0.0            ## Seconds until a burning trail can hurt again.
var car_hp := Rules.MAX_HP
var rider_hp := Rules.MAX_HP
var since_contact := 99.0
var points := 0.0            ## Damage dealt this round, and knockouts. Decides it when time runs out.
var stats := {}              ## Counted over the whole match, for Awards. Only right on the host.
var held := 0.0              ## King of the hill: seconds held this round...
var back := 0.0              ## ...and seconds until a fresh start, 0 = none due.

# Visuals.
var _body: Node3D
var _rider: Node3D
var _lance_pivot: Node3D
var _lance: Node3D
var _guide: MeshInstance3D
var _smoke: CPUParticles3D
var _fire: CPUParticles3D
var _paint: StandardMaterial3D
var _lift := 0.0
var _jump_wait := 0.0
var _fit := 0.0              ## Seconds left of what a broken car is doing now.
var _fit_gas := 0.0
var _fit_steer := 0.0
var _shield: Node3D
var _shield_mat: StandardMaterial3D
var _flash := 0.0
var _drift_y := 0.0
var _slope := 0.0
var _drift := Vector2.ZERO   ## Online: hides corrections by easing them in.
var _drift_turn := 0.0
var _tilt := Vector2.ZERO
var _flying := false
var _fly_vel := Vector3.ZERO


func _init(p_name := "Car", p_color := Color.RED, p_human := false) -> void:
	display_name = p_name
	color = p_color
	is_human = p_human
	_build()


func wrecked() -> bool:
	return car_hp <= 0.0


func alive() -> bool:
	return rider_hp > 0.0


func lance_turn() -> float:
	return Rules.WRECK_LANCE_TURN if wrecked() else Rules.LANCE_TURN


func forward() -> Vector2:
	return Vector2.from_angle(heading)


func lance_dir() -> Vector2:
	return Vector2.from_angle(lance_angle)


## The next three are (x, height, z).
func lance_dir3() -> Vector3:
	var flat := Vector2.from_angle(lance_angle) * cos(lance_pitch)
	return Vector3(flat.x, sin(lance_pitch), flat.y)


func tally(what: String, amount := 1.0) -> void:
	stats[what] = stats.get(what, 0.0) + amount


func lance_origin() -> Vector3:
	return Vector3(pos.x, y + LANCE_HEIGHT, pos.y)


func vel3() -> Vector3:
	return Vector3(vel.x, vy, vel.y)


## `held` and `points` are not touched: they outlive a fresh start.
func reset(p_pos: Vector2, p_heading: float) -> void:
	back = 0.0
	pos = p_pos
	y = map.ground(pos) if map else 0.0
	vy = 0.0
	grounded = true
	jumps = start_jumps
	blocks = start_blocks
	_fit = 0.0
	jump = false
	block = false
	guard = 0.0
	guard_wait = 0.0
	clash = 0.0
	clash_early = 0.0
	cue = 0.0
	_flash = 0.0
	_jump_wait = 0.0
	lance_pitch = 0.0
	aim_pitch = 0.0
	_drift_y = 0.0
	heading = p_heading
	lance_angle = p_heading
	aim = p_heading
	vel = Vector2.ZERO
	yaw_vel = 0.0
	throttle = 0.0
	steer = 0.0
	lance_cooldown = 0.0
	lance_blocked = false
	lance_down = false
	singed = 0.0
	since_contact = 99.0
	car_hp = Rules.MAX_HP
	rider_hp = Rules.MAX_HP
	_lift = 0.0
	_tilt = Vector2.ZERO
	_drift = Vector2.ZERO
	_drift_turn = 0.0
	remount()
	sync_visuals(0.0)


## Rider back in the seat, lance in hand, fire out. Looks only.
func remount() -> void:
	_flying = false
	_rider.transform = Transform3D(Basis.IDENTITY, Vector3(-0.15, 0.75, 0))
	_rider.visible = true
	_lance_pivot.visible = true
	for p in [_smoke, _fire] as Array[CPUParticles3D]:
		if is_inside_tree():
			p.restart()
		p.emitting = false


func integrate(dt: float) -> void:
	since_contact += dt
	singed = maxf(0.0, singed - dt)
	lance_cooldown = maxf(0.0, lance_cooldown - dt)
	if alive():
		lance_angle = rotate_toward(lance_angle, aim, lance_turn() * dt)
		lance_pitch = move_toward(lance_pitch, clampf(aim_pitch, Rules.PITCH_DOWN, Rules.PITCH_UP), lance_turn() * dt)

	guard = maxf(0.0, guard - dt)
	guard_wait = maxf(0.0, guard_wait - dt)
	clash_early = maxf(0.0, clash_early - dt)
	if block and blocks > 0 and guard_wait <= 0.0 and clash_early <= 0.0 and alive():
		blocks -= 1
		guard = Rules.GUARD_TIME
		guard_wait = Rules.GUARD_WAIT
	block = false

	_jump_wait = Rules.JUMP_BUFFER if jump else maxf(0.0, _jump_wait - dt)
	jump = false
	if _jump_wait > 0.0 and grounded and jumps > 0 and alive() and not wrecked():
		jumps -= 1
		_jump_wait = 0.0
		vy = Rules.JUMP_SPEED
		grounded = false

	if not grounded:
		# Nothing to push against: only a little steering in the air.
		if alive() and not wrecked():
			yaw_vel = lerpf(yaw_vel, steer * Rules.TURN_RATE * 0.6, 1.0 - exp(-3.0 * dt))
	elif (wrecked() or not alive()) and throttle == 0.0:
		# Dead weight: it can be shoved around.
		vel = vel.move_toward(Vector2.ZERO, Rules.WRECK_FRICTION * dt)
		yaw_vel = move_toward(yaw_vel, 0.0, 4.0 * dt)
	else:
		var fwd := forward()
		var side := fwd.orthogonal()
		var vf := vel.dot(fwd)
		var vs := vel.dot(side)
		var power := Rules.ACCEL * (1.0 - Rules.HURT_POWER_LOSS * (1.0 - car_hp / Rules.MAX_HP))
		if wrecked():
			power = Rules.ACCEL * Rules.HAYWIRE_POWER
		if throttle * vf < 0.0:
			vf += throttle * Rules.BRAKE * dt
		else:
			vf += throttle * power * (1.0 if throttle > 0.0 else Rules.REVERSE_FACTOR) * dt
		vf -= vf * Rules.DRAG * dt
		vs *= exp(-Rules.GRIP * dt)
		vel = fwd * vf + side * vs
		var authority := clampf(absf(vf) / 5.0, 0.45, 1.0)
		var direction := -1.0 if vf < -0.8 else 1.0
		yaw_vel = lerpf(yaw_vel, steer * direction * Rules.TURN_RATE * authority, 1.0 - exp(-7.0 * dt))

	heading = wrapf(heading + yaw_vel * dt, -PI, PI)
	pos += vel * dt


## A broken car drives itself, whoever is or is not in it: it bolts, reverses,
## spins, stalls and hops. Returns true when it starts something new.
func haywire(dt: float) -> bool:
	_fit -= dt
	var fresh := _fit <= 0.0
	if fresh:
		var roll := randf()
		_fit_steer = randf_range(-1.3, 1.3)
		if roll < 0.5:
			_fit_gas = 1.0
			_fit = randf_range(0.7, 1.8)
		elif roll < 0.65:
			_fit_gas = -1.0
			_fit = randf_range(0.4, 0.9)
		elif roll < 0.88:
			_fit_gas = 0.6
			_fit_steer = 2.2 if randf() < 0.5 else -2.2
			_fit = randf_range(0.5, 1.4)
		else:
			_fit_gas = 0.0
			_fit = randf_range(0.15, 0.4)
		if grounded and randf() < 0.2:
			vy = Rules.HAYWIRE_HOP
			grounded = false
	throttle = _fit_gas
	steer = _fit_steer
	return fresh


## Falls, lands, and follows ramps. Returns the speed of a landing, else 0.
func settle(dt: float) -> float:
	var floor_y := map.ground(pos, y)
	if grounded:
		if floor_y >= y - 0.12:
			if floor_y > y + 0.12:
				_drift_y -= floor_y - y
			y = floor_y
			vy = 0.0
			return 0.0
		grounded = false
	vy -= Rules.GRAVITY * dt
	y += vy * dt
	if vy <= 0.0 and y <= floor_y:
		if floor_y > y + 0.12:
			_drift_y -= floor_y - y
		var speed := -vy
		y = floor_y
		vy = 0.0
		grounded = true
		return speed
	if y < floor_y:
		# Rising, but the ramp below rises faster.
		_drift_y -= floor_y - y
		y = floor_y
	return 0.0


## The ground stops the lance: call after moving. Whatever is under any part of
## it holds it up. Decks too high to rest on are walls, as for the lance's strikes.
func rest_lance() -> void:
	var from := lance_origin()
	var flat := lance_dir()
	var highest := from.y + 0.3 - Rules.STEP
	lance_down = false
	# On open floor only the tip can touch. Near a deck or ramp any part can.
	var parts := 1
	for s in map.solids:
		if s.nearest(pos).distance_to(pos) < Rules.LANCE_LENGTH:
			parts = 20
			break
	# Raising it moves the tip outwards, perhaps over something higher.
	for turn in 4:
		var lowest := -PI
		var by_tip := false
		for i in range(1, parts + 1):
			var r := Rules.LANCE_LENGTH * i / parts
			var under := map.ground(pos + flat * r * cos(lance_pitch), highest) + Rules.LANCE_REST
			var need := asin(clampf((under - from.y) / r, -1.0, 1.0))
			if need >= lowest:
				lowest = need
				by_tip = i == parts
		if lance_pitch >= lowest:
			return
		lance_pitch = lowest
		lance_down = by_tip and alive() and aim_pitch < lowest


## Ram damage lands on the car; once the car is dead some reaches the rider.
func hurt_car(amount: float, spill := false) -> void:
	var to_car := minf(amount, car_hp)
	car_hp -= to_car
	if car_hp < 0.01:
		car_hp = 0.0
	if spill:
		hurt_rider((amount - to_car) * Rules.WRECK_SPILL)


func hurt_rider(amount: float) -> void:
	rider_hp = maxf(0.0, rider_hp - amount)
	if rider_hp < 0.01:
		rider_hp = 0.0


## What my guard does to a strike travelling along `dir`; see Rules.block().
func guard_against(dir: Vector3, brought: float) -> Dictionary:
	if guard <= 0.0 or not alive():
		return {"share": 0.0, "perfect": false}
	return Rules.block(lance_dir3().angle_to(-dir), Rules.GUARD_TIME - guard, wrecked(), brought)


## The guard stopped something: it is ready again sooner.
func guarded(perfect: bool) -> void:
	guard = 0.0
	guard_wait = Rules.GUARD_WAIT_HIT
	_flash = 1.0 if perfect else 0.5


## Kick the body visually in the direction of a hit.
func jolt(dir: Vector2, strength: float) -> void:
	_tilt = (_tilt + dir.rotated(-heading) * strength * 0.02).limit_length(0.4)


func unseat(dir: Vector2, speed: float) -> void:
	_flying = true
	_lance_pivot.visible = false
	var local := dir.rotated(-heading) * clampf(speed * 0.5, 4.0, 12.0)
	_fly_vel = Vector3(local.x, 8.0, local.y)


## Where the car is drawn, which online may lag its true position slightly.
func shown_pos() -> Vector2:
	return pos + _drift


func shown_y() -> float:
	return y + _drift_y


func shown_heading() -> float:
	return heading + _drift_turn


## The state just jumped; keep drawing from `old_pos` and ease across.
func ease_from(old_pos: Vector2, old_heading: float, old_y: float) -> void:
	_drift = old_pos - pos
	_drift_y = old_y - y
	_drift_turn = angle_difference(heading, old_heading)
	if _drift.length() > 5.0:
		_drift = Vector2.ZERO
		_drift_turn = 0.0
		_drift_y = 0.0


const PACKED := 24

func pack() -> PackedFloat32Array:
	return PackedFloat32Array([pos.x, pos.y, vel.x, vel.y, heading, yaw_vel, lance_angle,
		lance_cooldown, car_hp, rider_hp, throttle, steer, aim,
		y, vy, lance_pitch, aim_pitch, jumps, guard, guard_wait, blocks, held, back, points])


func unpack(f: PackedFloat32Array, at: int) -> void:
	pos = Vector2(f[at], f[at + 1])
	vel = Vector2(f[at + 2], f[at + 3])
	heading = f[at + 4]
	yaw_vel = f[at + 5]
	lance_angle = f[at + 6]
	lance_cooldown = f[at + 7]
	car_hp = f[at + 8]
	rider_hp = f[at + 9]
	throttle = f[at + 10]
	steer = f[at + 11]
	aim = f[at + 12]
	y = f[at + 13]
	vy = f[at + 14]
	lance_pitch = f[at + 15]
	aim_pitch = f[at + 16]
	jumps = int(f[at + 17])
	guard = f[at + 18]
	guard_wait = f[at + 19]
	blocks = int(f[at + 20])
	held = f[at + 21]
	back = f[at + 22]
	points = f[at + 23]
	grounded = vy <= 0.0 and y <= map.ground(pos, y) + 0.02
	jump = false
	_jump_wait = 0.0


func sync_visuals(dt: float) -> void:
	cue = maxf(0.0, cue - dt)
	var ease_out := exp(-10.0 * dt)
	_drift *= ease_out
	_drift_turn *= ease_out
	_drift_y *= ease_out
	position = Vector3(shown_pos().x, shown_y(), shown_pos().y)
	rotation.y = -shown_heading()
	_tilt = _tilt.lerp(Vector2.ZERO, 1.0 - exp(-6.0 * dt))
	# Nose up or down with the ramp, or with the jump.
	var lean := clampf(vy * 0.025, -0.35, 0.25)
	if grounded and map:
		var d := forward() * 0.8
		lean = atan2(map.ground(pos + d, y) - map.ground(pos - d, y), 1.6) if y > 0.0 else 0.0
	_slope = lerpf(_slope, clampf(lean, -0.4, 0.4), 1.0 - exp(-12.0 * dt))
	_body.rotation = Vector3(_tilt.y, 0, _slope - _tilt.x)
	_body.position.y = absf(_slope) * 0.5

	var up := 0.0
	if guard > 0.0:
		up = 1.1
	elif lance_cooldown > 0.1:
		up = 0.75
	elif lance_blocked:
		up = 0.55
	_lift = lerpf(_lift, up, 1.0 - exp(-14.0 * dt))
	_lance_pivot.rotation.y = -(lance_angle - shown_heading())
	_lance.rotation.z = lance_pitch + _lift
	_flash = move_toward(_flash, 0.0, dt * 2.5)
	_shield.visible = alive() and (guard > 0.0 or _flash > 0.0)
	_shield.rotation.z = lance_pitch
	_shield.scale = Vector3.ONE * (1.0 + _flash * 0.5)
	_shield_mat.albedo_color = Color(0.45, 0.8, 1.0, 0.55).lerp(Color(1.0, 0.95, 0.6, 0.95), _flash)
	_guide.visible = is_human and alive() and lance_cooldown <= 0.1 and guard <= 0.0

	if is_inside_tree():
		if _smoke.emitting != (car_hp < 50.0):
			_smoke.emitting = car_hp < 50.0
		if _fire.emitting != wrecked():
			_fire.emitting = wrecked()
	_paint.albedo_color = color.lerp(Color(0.09, 0.08, 0.08), 0.75 * (1.0 - car_hp / Rules.MAX_HP))

	if _flying and _rider.visible:
		_fly_vel.y -= 18.0 * dt
		_rider.position += _fly_vel * dt
		var at := to_global(_rider.position) if is_inside_tree() else _rider.position
		var rest := (map.ground(Vector2(at.x, at.z), at.y) if map else 0.0) - position.y + 0.3
		if _rider.position.y > rest:
			_rider.rotation += Vector3(5, 2, 7) * dt
		else:
			_rider.position.y = rest
			_fly_vel = Vector3.ZERO


# --- Model (faces +X) ---------------------------------------------------------

func _build() -> void:
	_paint = _mat(color, 0.25, 0.3)
	var rubber := _mat(Color(0.05, 0.05, 0.06), 0.9)
	var chrome := _mat(Color(0.85, 0.86, 0.9), 0.2, 0.9)
	var cream := _mat(Color(0.96, 0.91, 0.8), 0.5)

	_body = Node3D.new()
	add_child(_body)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.82
	ring.outer_radius = 1.2
	_mesh(_body, ring, rubber, Vector3(0, 0.36, 0), Vector3(1.06, 1.35, 0.95))
	var tub := CylinderMesh.new()
	tub.top_radius = 0.86
	tub.bottom_radius = 1.02
	tub.height = 0.5
	_mesh(_body, tub, _paint, Vector3(0, 0.5, 0), Vector3(1.08, 1, 0.92))
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	_mesh(_body, ball, _paint, Vector3(0.5, 0.68, 0), Vector3(1.1, 0.62, 1.3))
	var back := BoxMesh.new()
	back.size = Vector3(0.22, 0.75, 1.05)
	_mesh(_body, back, _paint, Vector3(-0.72, 1.0, 0))
	var stripe := BoxMesh.new()
	stripe.size = Vector3(0.24, 0.77, 0.22)
	_mesh(_body, stripe, cream, Vector3(-0.72, 1.0, 0))
	var glow := _mat(Color(1, 0.95, 0.7), 0.3)
	glow.emission_enabled = true
	glow.emission = Color(1, 0.9, 0.6)
	glow.emission_energy_multiplier = 1.6
	for z: float in [-0.36, 0.36]:
		_mesh(_body, ball, chrome, Vector3(0.88, 0.72, z), Vector3.ONE * 0.3)
		_mesh(_body, ball, glow, Vector3(0.94, 0.72, z), Vector3.ONE * 0.24)

	_rider = Node3D.new()
	add_child(_rider)
	_rider.position = Vector3(-0.15, 0.75, 0)
	var torso := CapsuleMesh.new()
	torso.radius = 0.3
	torso.height = 0.95
	_mesh(_rider, torso, chrome, Vector3(0, 0.35, 0))
	var tabard := CylinderMesh.new()
	tabard.top_radius = 0.31
	tabard.bottom_radius = 0.35
	tabard.height = 0.36
	_mesh(_rider, tabard, _mat(color.lightened(0.15), 0.8), Vector3(0, 0.3, 0))
	_mesh(_rider, ball, chrome, Vector3(0, 1.02, 0), Vector3(0.56, 0.64, 0.54))
	var visor := BoxMesh.new()
	visor.size = Vector3(0.1, 0.07, 0.36)
	_mesh(_rider, visor, rubber, Vector3(0.25, 1.05, 0))
	var plume := _mat(color.lightened(0.25), 0.9)
	for i in 4:
		_mesh(_rider, ball, plume, Vector3(0.05 - i * 0.12, 1.4 - i * i * 0.025, 0), Vector3.ONE * (0.27 - i * 0.03))

	_lance_pivot = Node3D.new()
	_lance_pivot.position.y = LANCE_HEIGHT
	add_child(_lance_pivot)
	_lance = Node3D.new()
	_lance_pivot.add_child(_lance)
	# Striped, tapering shaft made of short sections.
	var start := -0.5
	var sections := 9
	var step := (Rules.LANCE_LENGTH - 0.35 - start) / sections
	for i in sections:
		var c := CylinderMesh.new()
		c.bottom_radius = lerpf(0.115, 0.05, float(i) / sections)
		c.top_radius = lerpf(0.115, 0.05, float(i + 1) / sections)
		c.height = step
		c.radial_segments = 12
		var m := _mesh(_lance, c, cream if i % 2 else _mat(color.lightened(0.1), 0.5), Vector3(start + step * (i + 0.5), 0, 0))
		m.rotation.z = -PI / 2
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = 0.1
	tip.height = 0.4
	_mesh(_lance, tip, chrome, Vector3(Rules.LANCE_LENGTH - 0.2, 0, 0)).rotation.z = -PI / 2
	var guard := CylinderMesh.new()
	guard.top_radius = 0.1
	guard.bottom_radius = 0.34
	guard.height = 0.3
	_mesh(_lance, guard, chrome, Vector3(0.65, 0, 0)).rotation.z = -PI / 2

	# Faint line carrying on from a human's lance, to aim by.
	var beam := BoxMesh.new()
	beam.size = Vector3(9, 0.035, 0.035)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(color.lightened(0.5), 0.35)
	_guide = _mesh(_lance, beam, gm, Vector3(Rules.LANCE_LENGTH + 4.6, 0, 0))
	_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Raised guard: a see-through shield facing the way the lance points.
	_shield = Node3D.new()
	_shield.visible = false
	_lance_pivot.add_child(_shield)
	_shield_mat = StandardMaterial3D.new()
	_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shield_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dome := SphereMesh.new()
	dome.radius = 1.0
	dome.height = 2.0
	_mesh(_shield, dome, _shield_mat, Vector3(1.35, 0, 0), Vector3(0.22, 1.0, 1.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rim := TorusMesh.new()
	rim.inner_radius = 0.93
	rim.outer_radius = 1.05
	_mesh(_shield, rim, chrome, Vector3(1.35, 0, 0)).rotation.z = PI / 2

	_smoke = _puffs(Color(0.25, 0.25, 0.27, 0.5), 1.4, 0.5)
	_fire = _puffs(Color(1.0, 0.45, 0.1, 0.8), 0.5, 0.3)


func _puffs(c: Color, life: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 18
	p.lifetime = life
	p.position = Vector3(0.5, 0.9, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.direction = Vector3.UP
	p.spread = 15
	p.gravity = Vector3(0, 1.5, 0)
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.8
	var m := SphereMesh.new()
	m.radius = size * 0.5
	m.height = size
	m.radial_segments = 8
	m.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	var ramp := Gradient.new()
	ramp.set_color(0, c)
	ramp.set_color(1, Color(c, 0))
	p.color_ramp = ramp
	add_child(p)
	return p


static func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _mesh(parent: Node3D, mesh: Mesh, mat: Material, at: Vector3, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.scale = scl
	parent.add_child(mi)
	return mi

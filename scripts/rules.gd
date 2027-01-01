class_name Rules
## Every tuning number, plus the damage maths. No state and no nodes, so the
## tests can check the rules directly.

# --- Driving (metres, seconds) ---
const ACCEL := 9.0
const DRAG := 0.5            ## Top speed = ACCEL / DRAG = 18 m/s, built up over ~4 s.
const REVERSE_FACTOR := 0.55
const BRAKE := 20.0
const GRIP := 3.2            ## How fast sideways sliding is scrubbed off.
const TURN_RATE := 2.5
const WRECK_FRICTION := 5.0
const HAYWIRE_POWER := 1.2   ## Engine of a broken car driving itself, against a healthy one.
const HAYWIRE_HOP := 5.0      ## Speed of the odd hop.
const WRECKED_TIME := 15.0   ## Nobody left with a working car: the round has this long left.
const LAST_CALL := 15.0      ## Players are told what decides the round this long before time.
const KNOCKOUT_POINTS := 50.0 ## For unseating somebody, on top of a point for each point of damage.
const HURT_POWER_LOSS := 0.25 ## Engine power lost as the car nears zero.

# --- Height ---
const GRAVITY := 22.0
const JUMP_SPEED := 9.6      ## Peak 2.1 m: clears a level lance (1.4 m) for almost half a second.
const JUMP_START := 1        ## Jump points at the start of a round.
const JUMP_MAX := 3
const JUMP_BUFFER := 0.12    ## Pressing this long before landing still counts.
const PICKUP_RADIUS := 1.9
const PICKUP_RESPAWN := 9.0
const STEP := 0.6            ## Ledges lower than this are driven up, not hit.
const STACK := 1.6           ## A car this far above another is clear of it.
const STOMP_BOUNCE := 5.0

# --- King of the hill ---
const HILL_HOLD := 20.0      ## Seconds alone on the hill that win the round...
const HILL_HOLD_MELEE := 10.0 ## ...and with 3+ cars about, who are rarely alone.
const HILL_BACK := 3.0       ## An unseated rider returns after this long...
const HILL_TOW := 7.0        ## ...and a broken car is replaced after this.
const HILL_BELOW := 0.5      ## Wheels this far under the top still count as on it.

# --- Bodies ---
const CAR_RADIUS := 1.2
const CAR_BOUNCE := 0.65
const WALL_BOUNCE := 0.5
const TYRE_BOUNCE := 0.05    ## Tyre stacks soak up speed.
const BUMPER_LIFT := 14.5    ## Landing on top of one: peak about 5.8 m, against 2.1 m for a jump.
const BUMPER_SLIDE := 4.0    ## And at least this fast sideways, so nobody hops on the spot forever.
const BUMPER_KICK := 13.0    ## Pinball bumpers throw you off at least this fast.

# --- Lance ---
const LANCE_LENGTH := 4.4    ## Car centre to tip.
const LANCE_HEAD := 0.9      ## Only this much of the end can score a strike.
const LANCE_TURN := 2.3      ## rad/s. Limited, so a wreck can be flanked.
const STRIKE_COOLDOWN := 0.8
const STRIKE_KICK := 0.2      ## Share of closing speed each car loses. Low, so rams follow through.
const CLEAN_OFFSET := 0.55   ## Lance line passes this near the rider = clean hit.
const LANCE_HEIGHT := 1.42   ## Above the car's wheels.
const PITCH_UP := 0.6        ## How far the lance tilts (radians).
const PITCH_DOWN := -1.1
## Heights above the target's wheels. Below RIDER_LOW is car, above BODY_TOP is air.
const RIDER_LOW := 0.9
const BODY_TOP := 2.1
const FACE_LOW := 1.6
const FACE_HIGH := 2.0
const FACE_OFFSET := 0.3
const FACE_DAMAGE := 1.4

# --- Dragging the lance along the ground ---
const LANCE_REST := 0.06     ## The lance stays this far above the ground.
const DRAG_STEP := 0.8       ## The trail is laid in pieces this long...
const DRAG_SPEED := 3.5      ## ...and only while the tip goes at least this fast.
const TRAIL_TIME := 2.5      ## Seconds a piece keeps burning.
const TRAIL_REACH := 1.0     ## Closer than this to a car's middle, it burns the car.
const TRAIL_CLEAR := 0.5     ## Wheels this far above it are clear of it.
const TRAIL_DAMAGE := 5.0    ## To the car, never the rider...
const TRAIL_WAIT := 0.5      ## ...and again after this long, for whoever stays on it.

# --- Blocking ---
const BLOCK_START := 1       ## Blocks at the start of a round. Raising the guard costs one, hit or miss.
const BLOCK_MAX := 3
# A block beats a lance, a ram beats a block, a lance beats a ram.
const GUARD_TIME := 0.32     ## How long a raised guard lasts.
const GUARD_WAIT := 1.1      ## From raising it until it can be raised again...
const GUARD_WAIT_HIT := 0.3  ## ...or this long after stopping something.
const PERFECT_TIME := 0.15   ## Raised this shortly before the hit, and
const PERFECT_ANGLE := 0.22  ## pointing this close to it (radians): all of it goes back.
const GUARD_ANGLE := 0.9     ## Pointing further off than this stops nothing.
const GUARD_BEST := 0.85     ## Share stopped by an ordinary block that is on target...
const GUARD_EDGE := 0.15     ## ...and by one that only just reaches.
const GUARD_FAIR := 0.4      ## Works in full if the attacker brings this share of the closing
                             ## speed. Less, and it weakens: you are running into the lance.
const WRECK_GUARD := 0.5     ## A wreck is a turret already: half as much, never perfect.
const BLOCK_WINS := 0.5      ## A block that stops this share throws the attacker off...
const CLASH_TIME := 0.35     ## ...unless they block back this soon after: then the blocker is thrown.
const CLASH_EARLY := 0.1     ## A press sooner than this was made before they could know: it does nothing.
const BLOCK_KICK := 13.0     ## Thrown off at least this fast, like off a pinball bumper.
const LATE_GUARD := 0.08     ## Online: a remote player's block may arrive this late.

# --- Damage ---
const MAX_HP := 100.0
const STRIKE_MIN_SPEED := 3.0
const STRIKE_DAMAGE := 2.05   ## Per m/s of closing speed above the minimum.
const RAM_MIN_SPEED := 4.0
const RAM_DAMAGE := 3.3
const RAM_SELF := 0.25       ## Share of a ram that comes back at the rammer.
const MELEE_TOUGHNESS := 1.75 ## Cars take this many times less damage with 3+ cars about.
const WRECK_LANCE_TURN := 1.3 ## rad/s once the car is dead: slow enough to circle around.
const WRECK_LANCE_DAMAGE := 0.75 ## A wreck has no weight behind its lance.
const WRECK_SPILL := 0.5     ## Ram damage to a dead car reaches the rider at this rate.


## Speed at which the lance is being driven into the target. It uses RELATIVE
## velocity, so it makes no difference who is moving: charging onto a parked
## lance is as fast a hit as being charged. (Wrecks then deal WRECK_LANCE_DAMAGE.) Pointing the lance away
## from the line of the charge lowers it by the cosine of the error. Falling is
## speed like any other, so a stab from above is as hard as the drop was long.
static func closing_speed(holder_vel: Vector3, target_vel: Vector3, lance_dir: Vector3) -> float:
	return (holder_vel - target_vel).dot(lance_dir)


## Returns {rider, car, clean, face} for a lance strike whose line passes the
## target's middle `offset` to one side, `height` above its wheels.
static func strike_damage(closing: float, offset: float, height := LANCE_HEIGHT) -> Dictionary:
	var base := maxf(0.0, closing - STRIKE_MIN_SPEED) * STRIKE_DAMAGE
	if absf(offset) <= CLEAN_OFFSET and height >= RIDER_LOW and height <= BODY_TOP:
		if absf(offset) <= FACE_OFFSET and height >= FACE_LOW and height <= FACE_HIGH:
			return {"rider": base * FACE_DAMAGE, "car": base * 0.3, "clean": true, "face": true}
		return {"rider": base, "car": base * 0.6, "clean": true, "face": false}
	return {"rider": base * 0.25, "car": base * 1.2, "clean": false, "face": false}


## How much of a strike a guard stops: {share, perfect}. `error` is the angle
## between the guard and where the strike comes from, `age` how long ago it went
## up, `brought` the share of the closing speed that is the attacker's own.
static func block(error: float, age: float, wreck: bool, brought: float) -> Dictionary:
	if error > GUARD_ANGLE or brought <= 0.0:
		return {"share": 0.0, "perfect": false}
	if error <= PERFECT_ANGLE and age <= PERFECT_TIME and not wreck and brought >= GUARD_FAIR:
		return {"share": 1.0, "perfect": true}
	var share := remap(maxf(error, PERFECT_ANGLE), PERFECT_ANGLE, GUARD_ANGLE, GUARD_BEST, GUARD_EDGE)
	share *= minf(1.0, brought / GUARD_FAIR)
	return {"share": share * (WRECK_GUARD if wreck else 1.0), "perfect": false}


## Returns Vector2(damage to A's car, damage to B's car). `normal` points A -> B.
## Whoever brought the speed deals the damage.
static func ram_damage(vel_a: Vector2, vel_b: Vector2, normal: Vector2) -> Vector2:
	var push_a := maxf(0.0, vel_a.dot(normal))
	var push_b := maxf(0.0, -vel_b.dot(normal))
	var closing := (vel_a - vel_b).dot(normal)
	if closing <= RAM_MIN_SPEED or push_a + push_b <= 0.0:
		return Vector2.ZERO
	var base := (closing - RAM_MIN_SPEED) * RAM_DAMAGE
	var share_a := push_a / (push_a + push_b)
	var share_b := 1.0 - share_a
	return Vector2(base * (share_b + share_a * RAM_SELF), base * (share_a + share_b * RAM_SELF))

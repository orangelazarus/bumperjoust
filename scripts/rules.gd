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
const HURT_POWER_LOSS := 0.25 ## Engine power lost as the car nears zero.

# --- Bodies ---
const CAR_RADIUS := 1.2
const CAR_BOUNCE := 0.65
const WALL_BOUNCE := 0.5
const TYRE_BOUNCE := 0.05    ## Tyre stacks soak up speed.
const BUMPER_KICK := 13.0    ## Pinball bumpers throw you off at least this fast.

# --- Lance ---
const LANCE_LENGTH := 4.4    ## Car centre to tip.
const LANCE_HEAD := 0.9      ## Only this much of the end can score a strike.
const LANCE_TURN := 2.3      ## rad/s. Limited, so a wreck can be flanked.
const STRIKE_COOLDOWN := 0.8
const STRIKE_KICK := 0.2      ## Share of closing speed each car loses. Low, so rams follow through.
const CLEAN_OFFSET := 0.55   ## Lance line passes this near the rider = clean hit.

# --- Damage ---
const MAX_HP := 100.0
const STRIKE_MIN_SPEED := 3.0
const STRIKE_DAMAGE := 1.5   ## Per m/s of closing speed above the minimum.
const RAM_MIN_SPEED := 4.0
const RAM_DAMAGE := 3.3
const RAM_SELF := 0.25       ## Share of a ram that comes back at the rammer.
const MELEE_TOUGHNESS := 2.0 ## Cars take this many times less damage with 3+ cars about.
const WRECK_LANCE_TURN := 1.3 ## rad/s once the car is dead: slow enough to circle around.
const WRECK_LANCE_DAMAGE := 0.75 ## A wreck has no weight behind its lance.
const WRECK_SPILL := 0.5     ## Ram damage to a dead car reaches the rider at this rate.


## Speed at which the lance is being driven into the target. It uses RELATIVE
## velocity, so it makes no difference who is moving: charging onto a parked
## lance is as fast a hit as being charged. (Wrecks then deal WRECK_LANCE_DAMAGE.) Pointing the lance away
## from the line of the charge lowers it by the cosine of the error.
static func closing_speed(holder_vel: Vector2, target_vel: Vector2, lance_dir: Vector2) -> float:
	return (holder_vel - target_vel).dot(lance_dir)


## Returns {rider, car, clean} for a lance strike.
static func strike_damage(closing: float, offset: float) -> Dictionary:
	var base := maxf(0.0, closing - STRIKE_MIN_SPEED) * STRIKE_DAMAGE
	if absf(offset) <= CLEAN_OFFSET:
		return {"rider": base, "car": base * 0.6, "clean": true}
	return {"rider": base * 0.25, "car": base * 1.2, "clean": false}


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

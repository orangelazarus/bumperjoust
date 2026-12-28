extends RefCounted
## Describes how somebody played a round, from the frames a Recorder keeps. The
## same sums are done for people and computers, so they can be compared.

const HZ := 30.0
# Places in Car.pack().
const X := 0
const VX := 2
const HEADING := 4
const LANCE := 6
const CAR_HP := 8
const RIDER_HP := 9
const STEER := 11
const Y := 13
const JUMPS := 17
const BLOCKS := 20


## Empty if there is too little to go on.
static func of(frames: PackedFloat32Array, stride: int, cars: int, me: int) -> Dictionary:
	var row := stride * cars
	var n := frames.size() / row
	var live := 0
	var t := {"speed": 0.0, "slow": 0.0, "backwards": 0.0, "gap": 0.0, "closing": 0.0, "steer_flips": 0.0,
		"aim_flips": 0.0, "aim_speed": 0.0, "looking_away": 0.0, "raised": 0.0, "jumps": 0.0, "blocks": 0.0, "hits_taken": 0.0}
	var errors: Array[float] = []
	var last_steer := 0.0
	var last_turn := 0.0
	for i in range(1, n):
		var a := i * row + me * stride
		var b := a - row
		if frames[a + RIDER_HP] <= 0.0 or frames[a + CAR_HP] <= 0.0 or frames[b + RIDER_HP] <= 0.0:
			continue
		var pos := Vector2(frames[a + X], frames[a + X + 1])
		if pos.distance_to(Vector2(frames[b + X], frames[b + X + 1])) > 3.0:
			continue  # Put back at the start.
		live += 1
		var vel := Vector2(frames[a + VX], frames[a + VX + 1])
		var speed := vel.length()
		t.speed += speed
		t.slow += float(speed < 4.0)
		t.backwards += float(vel.dot(Vector2.from_angle(frames[a + HEADING])) < -1.0)
		t.raised += float(frames[a + Y] > 1.0)
		t.jumps += maxf(0.0, frames[b + JUMPS] - frames[a + JUMPS])
		t.blocks += maxf(0.0, frames[b + BLOCKS] - frames[a + BLOCKS])
		t.hits_taken += float(frames[a + RIDER_HP] < frames[b + RIDER_HP] - 1.0 or frames[a + CAR_HP] < frames[b + CAR_HP] - 1.0)
		var steer := frames[a + STEER]
		if absf(steer) > 0.2:
			t.steer_flips += float(signf(steer) == -signf(last_steer))
			last_steer = steer
		var turn := angle_difference(frames[b + LANCE], frames[a + LANCE])
		t.aim_speed += absf(turn) * HZ
		if absf(turn) > 0.004:
			t.aim_flips += float(signf(turn) == -signf(last_turn))
			last_turn = turn
		var near := INF
		var best := -1
		for j in cars:
			var o := i * row + j * stride
			if j != me and frames[o + RIDER_HP] > 0.0:
				var d := pos.distance_to(Vector2(frames[o + X], frames[o + X + 1]))
				if d < near:
					near = d
					best = o
		if best < 0:
			continue
		t.gap += near
		var to := Vector2(frames[best + X], frames[best + X + 1]) - pos
		var closing := (vel - Vector2(frames[best + VX], frames[best + VX + 1])).dot(to.normalized())
		t.closing += float(closing > 4.0)
		var error := absf(angle_difference(frames[a + LANCE], to.angle()))
		t.looking_away += float(error > 0.8)
		if near < 14.0 and closing > 6.0:
			errors.append(error)
	if live < HZ * 4:
		return {}
	for k: String in t:
		t[k] /= live
	for k: String in ["steer_flips", "aim_flips"]:
		t[k] *= HZ         # A second.
	for k: String in ["jumps", "blocks", "hits_taken"]:
		t[k] *= HZ * 60.0  # A minute.
	if errors.size() >= 10:
		errors.sort()
		t["aim_error"] = errors[errors.size() / 2]
		t["aim_error_worst"] = errors[errors.size() * 9 / 10]
	t["seconds"] = live / HZ
	return t

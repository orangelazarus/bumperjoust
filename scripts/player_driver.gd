class_name PlayerDriver
extends RefCounted
## Keyboard, mouse and gamepad input. Two ways to aim, whichever was used last:
## LOOK: mouse or right stick turns the camera and the lance points where it looks.
## KEYS: keys swing and tilt the lance and the camera follows the car.

enum Aim { LOOK, KEYS }

var index := 0
var solo := true
var view: PlayerView         ## Used to turn mouse and stick into world directions.
var aim_mode := Aim.KEYS
var touch := Vector2.ZERO    ## On-screen thumb stick, set by PlayerView.
var tapped := false          ## A tap on the screen: jump.
var tapped_block := false
var _jump_held := false
var _block_held := false
var _rel_pitch := 0.0
var _rel := 0.0              ## Lance angle relative to the car, for key aiming.


func _init(p_index := 0, p_solo := true) -> void:
	index = p_index
	solo = p_solo


func think(car: Car, _cars: Array[Car], dt: float) -> void:
	var up := _key(KEY_W) if index == 0 else _key(KEY_UP)
	var down := _key(KEY_S) if index == 0 else _key(KEY_DOWN)
	var left := _key(KEY_A) if index == 0 else _key(KEY_LEFT)
	var right := _key(KEY_D) if index == 0 else _key(KEY_RIGHT)
	if solo:
		up = up or _key(KEY_UP)
		down = down or _key(KEY_DOWN)
		left = left or _key(KEY_LEFT)
		right = right or _key(KEY_RIGHT)
	car.throttle = float(up) - float(down)
	car.steer = float(right) - float(left)
	var stick := _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
	if stick == Vector2.ZERO:
		stick = touch
	if stick != Vector2.ZERO:
		aim_mode = Aim.LOOK
		car.throttle = -stick.y
		car.steer = stick.x
	if aim_mode == Aim.LOOK and view:
		_drive_by_camera(car, Vector2(car.throttle, car.steer).limit_length(1.0))

	var ccw := _key(KEY_Q) if index == 0 else _key(KEY_COMMA)
	var cw := _key(KEY_E) if index == 0 else _key(KEY_PERIOD)
	var spin := float(cw) - float(ccw)
	if spin != 0.0:
		if aim_mode != Aim.KEYS:
			aim_mode = Aim.KEYS
			_rel = angle_difference(car.heading, car.lance_angle)
			_rel_pitch = car.lance_pitch
		_rel = wrapf(_rel + spin * car.lance_turn() * dt, -PI, PI)

	var raise := (_key(KEY_R) if index == 0 else _key(KEY_SEMICOLON))
	var lower := (_key(KEY_F) if index == 0 else _key(KEY_SLASH))
	var tilt := float(raise) - float(lower)
	if tilt != 0.0:
		if aim_mode != Aim.KEYS:
			aim_mode = Aim.KEYS
			_rel = angle_difference(car.heading, car.lance_angle)
			_rel_pitch = car.lance_pitch
		if tilt > 0.0:
			_rel_pitch = maxf(_rel_pitch, car.lance_pitch)  # The ground may have stopped it.
		_rel_pitch = clampf(_rel_pitch + tilt * car.lance_turn() * 0.5 * dt, Rules.PITCH_DOWN, Rules.PITCH_UP)

	var pad := _pad()
	var held := _key(KEY_SPACE) if index == 0 else _key(KEY_ENTER)
	if pad >= 0:
		held = held or Input.is_joy_button_pressed(pad, JOY_BUTTON_A) or Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)
	car.jump = tapped or (held and not _jump_held)
	_jump_held = held
	tapped = false

	var guard := _key(KEY_C) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) if index == 0 else _key(KEY_APOSTROPHE)
	if pad >= 0:
		guard = guard or Input.is_joy_button_pressed(pad, JOY_BUTTON_B) or Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_SHOULDER)
	car.block = tapped_block or (guard and not _block_held)
	_block_held = guard
	tapped_block = false

	match aim_mode:
		Aim.KEYS:
			car.aim = car.heading + _rel
			car.aim_pitch = _rel_pitch
		Aim.LOOK:
			if view:
				car.aim = view.look_angle()
				car.aim_pitch = view.look_pitch()


## Right stick, for turning the camera.
func look_stick() -> Vector2:
	return _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)


## Zero inside the dead zone, then rising smoothly to length 1.
func _stick(x: JoyAxis, y: JoyAxis) -> Vector2:
	var pad := _pad()
	if pad < 0:
		return Vector2.ZERO
	var v := Vector2(Input.get_joy_axis(pad, x), Input.get_joy_axis(pad, y))
	return v.normalized() * clampf((v.length() - 0.18) / 0.77, 0.0, 1.0)


## With a free camera, input means directions on screen: x = away from the camera,
## y = right. The car steers itself that way. "Back" reverses if the car is
## already facing away, rather than making a U-turn.
func _drive_by_camera(car: Car, keys: Vector2) -> void:
	car.throttle = 0.0
	car.steer = 0.0
	if keys == Vector2.ZERO:
		return
	var err := angle_difference(car.heading, view.look_angle() + keys.angle())
	var gas := 1.0
	if keys.x < 0.0 and absf(err) > 1.75:
		gas = -1.0
		err = wrapf(err + PI, -PI, PI)
	# Car.integrate() flips steering while rolling backwards; undo that here.
	var rolling := -1.0 if car.vel.dot(car.forward()) < -0.8 else 1.0
	car.steer = clampf(err * 3.0, -1.0, 1.0) * rolling
	car.throttle = gas * keys.length() * (1.0 if absf(err) < 1.2 else 0.6)


func reset() -> void:
	_rel = 0.0
	_rel_pitch = 0.0


## Back in the match with a new car: look and aim the way it faces.
func fresh_start(heading: float) -> void:
	reset()
	if view:
		view.face(heading)


func _key(code: Key) -> bool:
	return Input.is_physical_key_pressed(code)


## Solo: first pad. Two players: a lone pad goes to player 2.
func _pad() -> int:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return -1
	if solo:
		return pads[0]
	if pads.size() == 1:
		return pads[0] if index == 1 else -1
	return pads[index]

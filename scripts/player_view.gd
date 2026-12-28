class_name PlayerView
extends SubViewportContainer
## One player's screen (or half of it): chase camera plus HUD. With no car it
## orbits the arena, which the menu uses as a backdrop.

const BACK := 9.0
const HEIGHT := 6.8
const MOUSE_SENSITIVITY := 0.0025 ## Radians per pixel, at 100%.
const TOUCH_SENSITIVITY := 0.007 ## Radians per pixel dragged, at 100%.
const BLOCK_SIZE := 46.0
const THUMB_REACH := 80.0    ## Pixels from centre to full speed.
const PITCH_SHARE := 0.6    ## Up and down is slower than round and round.
const STICK_SPEED := 3.5     ## Radians per second with the stick fully over, at 100%.

var car: Car
var game: JoustMatch
var _cam: Camera3D
var _hud: Hud
var look_enabled := false    ## Off while a menu is open.
var _yaw := 0.0
var _pitch := 0.0           ## The lance's tilt; the camera follows it.
var _floor := 0.0           ## Height of the car, smoothed.
var _shake := 0.0
var _orbit := 0.0
var thumb := -1              ## Finger on the drive stick, or -1.
var thumb_from := Vector2.ZERO
var thumb_at := Vector2.ZERO
var _tap_at := 0
var _tap_moved := 0.0


func setup(p_game: JoustMatch, p_car: Car, world: World3D) -> void:
	game = p_game
	car = p_car
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var vp := SubViewport.new()
	vp.world_3d = world
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	_cam = Camera3D.new()
	_cam.fov = 62
	_cam.far = 200
	vp.add_child(_cam)
	_cam.current = true
	if car:
		_yaw = car.heading
		_hud = Hud.new()
		_hud.game = game
		_hud.car = car
		_hud.cam = _cam
		_hud.view = self
		add_child(_hud)
		game.message.connect(_hud.show_message)
	game.shake.connect(_on_shake)
	_place(1.0)


func _on_shake(at: Vector2, amount: float) -> void:
	if car:
		amount *= clampf(1.6 - at.distance_to(car.pos) / 18.0, 0.15, 1.0)
	else:
		amount *= 0.3
	_shake = minf(1.0, maxf(_shake, amount))


func _process(dt: float) -> void:
	_stick_look(dt)
	_place(dt)


func _place(dt: float) -> void:
	_shake = move_toward(_shake, 0.0, dt * 2.0)
	if car == null or not car.alive():
		_orbit += dt * 0.12
		_cam.position = Vector3(cos(_orbit) * game.map.half_x * 0.9, 7.0 + game.map.half_x * 0.23, sin(_orbit) * maxf(game.map.half_z * 0.95, 18.0))
		_cam.look_at(Vector3(0, 0, 0))
	else:
		var want := car.heading
		var rate := 4.0
		if game.phase == JoustMatch.Phase.COUNTDOWN and game.timer > 2.9:
			_yaw = want
			_pitch = 0.0
		if car.wrecked():
			# Stuck: swing round to keep the nearest threat on screen.
			rate = 2.0
			var best := INF
			for c in game.cars:
				if c != car and c.alive() and c.pos.distance_to(car.pos) < best:
					best = c.pos.distance_to(car.pos)
					want = (c.pos - car.pos).angle()
		var driver := car.driver as PlayerDriver
		if driver == null or driver.aim_mode != PlayerDriver.Aim.LOOK:
			# Nobody is steering the camera, so follow the car.
			_yaw = lerp_angle(_yaw, want, 1.0 - exp(-rate * dt))
			_pitch = lerpf(_pitch, car.lance_pitch * 0.6, 1.0 - exp(-rate * dt))
		var d := Vector2.from_angle(_yaw)
		var p := game.map.clamp_inside(car.shown_pos() - d * BACK, -4.0)
		_floor = lerpf(_floor, car.shown_y(), 1.0 - exp(-9.0 * dt))
		# Aiming down lifts the camera to look over the car; aiming up lowers it.
		var up := clampf(HEIGHT - _pitch * 6.0, 3.6, 12.5) + _floor
		_cam.position = Vector3(p.x, maxf(up, game.map.ground(p) + 1.2), p.y)
		_cam.look_at(Vector3(car.shown_pos().x + d.x * 4.5, _floor + 0.8 + maxf(0.0, _pitch) * 5.0, car.shown_pos().y + d.y * 4.5))
	var s := _shake * _shake * 0.5
	_cam.h_offset = randf_range(-s, s)
	_cam.v_offset = randf_range(-s, s)


func clear_message() -> void:
	_hud.show_message("", 0.0, "")


## Look this way at once, after a fresh start.
func face(angle: float) -> void:
	_yaw = angle
	_pitch = 0.0
	if car:
		_floor = car.y


## Direction the camera faces, which is also where the lance aims.
func look_angle() -> float:
	return _yaw


## Where the on-screen block button is, for touch.
func block_button() -> Vector2:
	return size - Vector2(BLOCK_SIZE + 24.0, BLOCK_SIZE + 24.0)


func look_pitch() -> float:
	return _pitch


func _tilt(amount: float) -> void:
	_pitch = clampf(_pitch + amount, Rules.PITCH_DOWN, Rules.PITCH_UP)


## Left half of the screen drives, right half looks. A quick tap there jumps.
func _touch(event: InputEvent, driver: PlayerDriver) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and thumb < 0 and t.position.x < size.x * 0.5:
			thumb = t.index
			thumb_from = t.position
			thumb_at = t.position
		elif t.pressed and t.position.distance_to(block_button()) < BLOCK_SIZE * 1.2:
			driver.tapped_block = true
		elif t.pressed:
			_tap_at = Time.get_ticks_msec()
			_tap_moved = 0.0
		elif t.index == thumb:
			thumb = -1
			driver.touch = Vector2.ZERO
		elif Time.get_ticks_msec() - _tap_at < 250 and _tap_moved < 14.0:
			driver.tapped = true
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		driver.aim_mode = PlayerDriver.Aim.LOOK
		if d.index == thumb:
			thumb_at = d.position
			driver.touch = ((thumb_at - thumb_from) / THUMB_REACH).limit_length(1.0)
		else:
			_yaw = wrapf(_yaw + d.relative.x * TOUCH_SENSITIVITY * Settings.mouse_look, -PI, PI)
			_tilt(-d.relative.y * TOUCH_SENSITIVITY * PITCH_SHARE * Settings.mouse_look)
			_tap_moved += d.relative.length()


func _input(event: InputEvent) -> void:
	if car and look_enabled and car.driver is PlayerDriver and (car.driver as PlayerDriver).index == 0:
		_touch(event, car.driver as PlayerDriver)
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return  # A finger pretending to be a mouse.
	if not look_enabled or not event is InputEventMouseMotion or car == null:
		return
	var driver := car.driver as PlayerDriver
	if driver == null or driver.index != 0:
		return
	var motion: Vector2 = (event as InputEventMouseMotion).screen_relative * Settings.mouse_look
	if driver.aim_mode != PlayerDriver.Aim.LOOK:
		if motion.length() < 2.0:
			return
		driver.aim_mode = PlayerDriver.Aim.LOOK
	_yaw = wrapf(_yaw + motion.x * MOUSE_SENSITIVITY, -PI, PI)
	_tilt(-motion.y * MOUSE_SENSITIVITY * PITCH_SHARE)


func _stick_look(dt: float) -> void:
	if not look_enabled or car == null or not car.driver is PlayerDriver:
		return
	var driver := car.driver as PlayerDriver
	var stick := driver.look_stick()
	if stick == Vector2.ZERO:
		return
	driver.aim_mode = PlayerDriver.Aim.LOOK
	# Squared, so small pushes give fine aim.
	var push := stick * stick.length() * Settings.stick_look * dt
	_yaw = wrapf(_yaw + push.x * STICK_SPEED, -PI, PI)
	_tilt(-push.y * STICK_SPEED * 0.4)


class Hud extends Control:
	const INK := Color(0.05, 0.03, 0.08, 0.78)
	var game: JoustMatch
	var car: Car
	var cam: Camera3D
	var view: PlayerView
	var _font := FontVariation.new()
	var _text := ""
	var _why := ""
	var _left := 0.0
	var _age := 0.0
	var _ghost := Vector2(100, 100)

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_font.base_font = ThemeDB.fallback_font
		_font.variation_embolden = 0.9

	func show_message(text: String, seconds: float, why: String) -> void:
		_text = text
		_why = why
		_left = seconds
		_age = 0.0

	func _process(dt: float) -> void:
		_left -= dt
		_age += dt
		_ghost.x = maxf(car.rider_hp, _ghost.x - dt * 45.0)
		_ghost.y = maxf(car.car_hp, _ghost.y - dt * 45.0)
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		# Own status, bottom left.
		var r := Rect2(20, h - 138, 300, 118)
		draw_rect(r, INK)
		draw_rect(Rect2(r.position, Vector2(5, r.size.y)), car.color)
		_label(Vector2(36, h - 106), "JUMP", 14, Color.WHITE)
		for k in Rules.JUMP_MAX:
			var tip := Vector2(102 + k * 26, h - 124)
			var has := k < car.jumps
			draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(10, 18), tip + Vector2(-10, 18)]), Color(0.5, 1.0, 0.6) if has else Color(1, 1, 1, 0.15))
		_label(Vector2(196, h - 106), "BLOCK", 14, Color.WHITE)
		var ready := 1.0 - car.guard_wait / Rules.GUARD_WAIT
		for k in Rules.BLOCK_MAX:
			var spot := Vector2(258 + k * 20, h - 111)
			draw_circle(spot, 8, Color(1, 1, 1, 0.15))
			if k < car.blocks:
				draw_circle(spot, 8 * ready, Color(0.45, 0.8, 1.0, 1.0 if ready >= 1.0 else 0.45))
		if DisplayServer.is_touchscreen_available() and view.look_enabled:
			var spot := view.block_button()
			draw_circle(spot, BLOCK_SIZE, Color(0.45, 0.8, 1.0, 0.35 if ready >= 1.0 and car.blocks > 0 else 0.12))
			_centered(spot + Vector2(0, 6), "BLOCK", 16, Color.WHITE)
		_bar(Rect2(92, h - 98, 214, 20), "RIDER", car.rider_hp, _ghost.x, Color(0.95, 0.27, 0.3))
		_bar(Rect2(92, h - 68, 214, 20), "CAR", car.car_hp, _ghost.y, Color(0.3, 0.72, 0.95))
		var state := "%2d m/s" % roundi(car.vel.length())
		if car.alive() and car.wrecked():
			state = "NEW CAR IN %d - AIM YOUR LANCE!" % ceili(car.back) if car.back > 0.0 else "OUT OF CONTROL - AIM YOUR LANCE!"
		elif not car.alive():
			state = "UNSEATED - BACK IN %d" % ceili(car.back) if car.back > 0.0 else "UNSEATED"
		_label(Vector2(36, h - 28), state, 16, Color(1, 0.85, 0.45))

		# Scores and clock, top centre.
		var n := game.cars.size()
		var chip := minf(168.0, (w - 24.0) / n - 2.0)
		var x := w / 2.0 - chip * n / 2.0
		var order := game.by_points()
		var leader: Car = order[0] if order.size() > 1 and order[0].points - order[1].points >= 0.5 else null
		if game.map.has_hill():
			order = game.cars.duplicate()
			order.sort_custom(func(a: Car, b: Car) -> bool: return a.held > b.held)
			leader = order[0] if order[0].held - order[1].held >= 0.05 else null
		for i in n:
			var c := game.cars[i]
			var box := Rect2(x + i * chip + 2, 12, chip - 4, 42)
			draw_rect(box, INK)
			draw_rect(Rect2(box.position, Vector2(box.size.x, 4)), c.color if c.alive() else Color(0.35, 0.35, 0.4))
			var ink := Color.WHITE if c.alive() else Color(0.55, 0.55, 0.6)
			# Points, in gold for whoever would win on them now. On the hill it is time that counts.
			var got := "%ds" % floori(c.held) if game.map.has_hill() else str(roundi(c.points))
			var wide := _font.get_string_size(got, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			_label(box.position + Vector2(box.size.x - wide - 8, 23), got, 16, Color(1, 0.8, 0.3) if c == leader else ink)
			_label(box.position + Vector2(8, 22), _fitted(c.display_name, 14, box.size.x - wide - 24), 14, ink)
			for k in JoustMatch.WINS_NEEDED:
				var at := box.position + Vector2(13 + k * 14, 32)
				draw_circle(at, 4.5, Color(1, 0.8, 0.3) if k < game.scores[i] else Color(1, 1, 1, 0.18))
			if game.map.has_hill():
				var bar := Rect2(box.position + Vector2(0, 45), Vector2(box.size.x, 9))
				draw_rect(bar, INK)
				bar.size.x *= clampf(c.held / game.hold_time(), 0.0, 1.0)
				draw_rect(bar, c.color.lightened(0.25))
		if game.map.has_hill():
			_hill(w)
		_centered(Vector2(w / 2, 86 if game.map.has_hill() else 76), str(ceili(game.clock)), 20, Color.WHITE if game.clock > 10.0 else Color(1, 0.4, 0.3))

		# Bars above opponents.
		for c in game.cars:
			if c == car or not c.alive():
				continue
			var p3 := Vector3(c.shown_pos().x, 3.0 + c.shown_y(), c.shown_pos().y)
			var p := Vector2(-1, -1) if cam.is_position_behind(p3) else cam.unproject_position(p3)
			if not Rect2(Vector2.ZERO, size).has_point(p):
				_pointer(c)
				continue
			_centered(p - Vector2(0, 8), c.display_name, 13, c.color.lightened(0.45))
			draw_rect(Rect2(p.x - 33, p.y - 3, 66, 15), INK)
			draw_rect(Rect2(p.x - 31, p.y - 1, 62 * c.rider_hp / 100.0, 6), Color(0.95, 0.27, 0.3))
			draw_rect(Rect2(p.x - 31, p.y + 6, 62 * c.car_hp / 100.0, 4), Color(0.3, 0.72, 0.95))

		if car.cue > 0.0:
			var at := Vector2(w / 2, h * 0.4)
			var wide := minf(460.0, w - 20.0)
			draw_rect(Rect2(at.x - wide / 2, at.y - 46, wide, 72), INK)
			_centered(at, "BLOCKED!  BLOCK BACK!", int(minf(36.0, w / 16.0)), Color(0.55, 0.88, 1.0))
			draw_rect(Rect2(at.x - wide / 2, at.y + 18, wide * minf(car.cue / Rules.CLASH_TIME, 1.0), 8), Color(1.0, 0.87, 0.4))

		if view.thumb >= 0:
			draw_circle(view.thumb_from, THUMB_REACH, Color(1, 1, 1, 0.10))
			draw_circle(view.thumb_from + (view.thumb_at - view.thumb_from).limit_length(THUMB_REACH), 30, Color(1, 1, 1, 0.35))
		if game.ping_ms >= 0:
			_label(Vector2(w - 84, 30), "%d ms" % game.ping_ms, 14, Color(0.8, 0.8, 0.9))

		if _left > 0.0:
			var pop := 1.0 + 0.5 * maxf(0.0, 1.0 - _age * 6.0)
			var fs := 76.0 if _text.length() < 8 else 44.0
			var width := _font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
			fs *= minf(1.0, (w - 40.0) / width)
			_centered(Vector2(w / 2, h * 0.33), _text, int(fs * pop), Color(1, 0.87, 0.4))
			if _why:
				_centered(Vector2(w / 2, h * 0.33 + 34), _why, int(minf(22.0, w / 20.0)), Color.WHITE)

	## Who has the hill, and the way there while it is out of view.
	func _hill(w: float) -> void:
		var up := game.on_hill()
		var text := "THE HILL IS FREE"
		var color := Color(1, 0.87, 0.4)
		if up.size() > 1:
			text = "CONTESTED!"
			color = Color.WHITE
		elif up.size() == 1:
			text = "%s %s THE HILL" % [up[0].display_name, "HOLD" if up[0].display_name == "YOU" else "HOLDS"]
			color = up[0].color.lightened(0.45)
		_centered(Vector2(w / 2, 108), text, 18, color)
		if not car.alive() or car in up:
			return
		var p3 := Vector3(0, game.map.hill_y, 0)
		var p := Vector2(-1, -1) if cam.is_position_behind(p3) else cam.unproject_position(p3)
		if not Rect2(Vector2.ZERO, size).has_point(p):
			_arrow(Vector2.ZERO, color, "HILL")

	## Arrow near the screen edge towards an opponent who is out of view.
	func _pointer(c: Car) -> void:
		if not car.alive():
			return
		_arrow(c.pos, c.color.lightened(0.25), "%dm" % roundi(c.pos.distance_to(car.pos)))

	func _arrow(point: Vector2, color: Color, text: String) -> void:
		var to := point - car.pos
		var dir := Vector2.from_angle(angle_difference(view.look_angle(), to.angle()) - PI / 2)
		var at := size / 2.0 + dir * Vector2(size.x * 0.44, size.y * 0.36)
		var side := dir.orthogonal()
		var tri := PackedVector2Array([at + dir * 20, at - dir * 10 + side * 14, at - dir * 10 - side * 14])
		draw_colored_polygon(tri, color)
		tri.append(tri[0])
		draw_polyline(tri, Color(0.05, 0.03, 0.08), 3.0, true)
		_centered(at - dir * 26 + Vector2(0, 5), text, 14, Color.WHITE)

	func _bar(rect: Rect2, title: String, value: float, ghost: float, color: Color) -> void:
		_label(Vector2(36, rect.end.y - 4), title, 14, Color.WHITE)
		draw_rect(rect, Color(1, 1, 1, 0.12))
		draw_rect(Rect2(rect.position, Vector2(rect.size.x * ghost / 100.0, rect.size.y)), Color(1, 1, 1, 0.6))
		draw_rect(Rect2(rect.position, Vector2(rect.size.x * value / 100.0, rect.size.y)), color)
		_label(Vector2(rect.position.x + 6, rect.end.y - 4), str(ceili(value)), 14, Color.WHITE)

	func _label(at: Vector2, text: String, fs: int, color: Color) -> void:
		draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(4, fs / 6), Color(0.05, 0.03, 0.08))
		draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)

	## As much of a name as there is room for.
	func _fitted(text: String, fs: int, room: float) -> String:
		while text.length() > 1 and _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			text = text.left(-1)
		return text

	func _centered(at: Vector2, text: String, fs: int, color: Color) -> void:
		var tw := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_label(at - Vector2(tw / 2, 0), text, fs, color)

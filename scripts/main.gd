extends Node3D
## Menu, pause, and building a match for the chosen mode.

const COLORS: Array[Color] = [
	Color(0.9, 0.16, 0.18), Color(0.13, 0.45, 0.95), Color(0.15, 0.7, 0.35), Color(0.72, 0.3, 0.9),
]
const CPU_NAMES: Array[String] = ["Sir Dent", "Lady Crash", "Baron Bump", "Dame Dodgem"]
const LEVEL_NAMES: Array[String] = ["Squire", "Knight", "Champion"]

var game: JoustMatch
var arena: Arena
var sfx: Sfx
var _mode := ""
var _views: HBoxContainer
var _menu: Control
var _pause: Control
var _pause_title: Label
var _resume: Button
var _again: Button
var _menu_button: Button
var _status: Label
var _awards: GridContainer
var _sliders: Control
var _pause_touch: Button
var _portal: Object           ## Portal in a browser, PoolDooks in a download.
var _join: Control
var _join_name: LineEdit
var _join_code: LineEdit
var _join_go: Button
var _join_status: Label
var _net: NetSession
var _link: WebRTCLink
var _was_captured := false
var _blind := false          ## See _cpu_driver().


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	randomize()
	Settings.load_file()
	sfx = Sfx.new()
	add_child(sfx)
	var ui := CanvasLayer.new()
	add_child(ui)
	_views = HBoxContainer.new()
	_views.add_theme_constant_override("separation", 4)
	_views.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(_views)
	_menu = _build_menu()
	ui.add_child(_menu)
	_join = _build_join()
	_join.visible = false
	ui.add_child(_join)
	_pause = _build_pause()
	ui.add_child(_pause)
	_status = _text("", 26, Color(1, 0.87, 0.4))
	_status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_status)
	_pause_touch = _button("pause_touch", "II", func() -> void: _set_paused(true))
	_pause_touch.custom_minimum_size = Vector2(52, 44)
	_pause_touch.focus_mode = Control.FOCUS_NONE
	_pause_touch.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	ui.add_child(_pause_touch)
	if Portal.wanted():
		_open_portal()
	else:
		show_menu()
		if PoolDooks.available():
			_join_from_command_line()


# --- Online -------------------------------------------------------------------

func _open_portal() -> void:
	start("attract")
	_menu.visible = false
	_status.text = "Connecting..."
	_portal = Portal.new()
	_portal.received.connect(_on_portal)
	_portal.open()


func _on_portal(m: Dictionary) -> void:
	match m.type:
		"init":
			if m.get("me") is String and m.get("host") is String and m.get("players") is Array:
				_join_online(m)
		"signal":
			if _link and m.get("from") is String and m.get("data") is Dictionary:
				_link.signal_in(m.from, m.data)
		"roster":
			if _net and m.get("ids") is Array:
				_net.set_roster(m.ids)


# Downloads have no page around them, so they have a screen for joining instead.

func _show_join() -> void:
	_menu.visible = false
	_join.visible = true
	_join_status.text = ""
	_set_joining(false)
	(_join_code if _join_name.text != "" else _join_name).grab_focus()


func _set_joining(on: bool) -> void:
	_join_go.disabled = on
	_join_name.editable = not on
	_join_code.editable = not on


## BumperJoust -- --join=ABC123 --name=Alex   (--site= is for testing)
func _join_from_command_line() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--name="):
			_join_name.text = a.trim_prefix("--name=")
		elif a.begins_with("--join="):
			_join_code.text = a.trim_prefix("--join=")
	if _join_code.text != "":
		_show_join()
		_join_pressed()


func _join_pressed() -> void:
	if _portal:
		return
	var who := _join_name.text.strip_edges()
	var code := PoolDooks.read_code(_join_code.text)
	if who.length() < PoolDooks.NAME_MIN:
		_join_status.text = "Your name needs at least %d characters." % PoolDooks.NAME_MIN
		return
	if code == "":
		_join_status.text = "The share code is 6 letters and numbers."
		return
	_set_joining(true)
	_join_status.text = "Joining..."
	var pd := PoolDooks.new()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--site="):
			pd.site = a.trim_prefix("--site=")
	pd.received.connect(_on_portal)
	pd.lobby.connect(func(names: Array) -> void:
		_join_status.text = "You're in!  Waiting for the host to start.\n%s" % ",  ".join(names))
	pd.failed.connect(func(text: String) -> void:
		_portal = null
		pd.queue_free()
		_set_joining(false)
		_join_status.text = text)
	pd.ended.connect(_end_download)
	_portal = pd
	add_child(pd)
	pd.join(code, who)


func _playing_download() -> bool:
	return _portal is PoolDooks


func _close_net() -> void:
	if _net:
		_link.close()
		_net.queue_free()
		_net = null
		_link = null
	_status.text = ""


func _leave_download() -> void:
	if _playing_download():
		(_portal as PoolDooks).leave()
		_portal = null
	_close_net()
	_join.visible = false
	show_menu()


## The session is over; the match may or may not have finished here.
func _end_download(text: String) -> void:
	if not _playing_download():
		return
	(_portal as PoolDooks).stop()
	_portal = null
	_close_net()
	if _mode != "online":
		_show_join()
		_join_status.text = text + "."
		return
	_pause_title.text = text.to_upper()
	_awards.visible = game.phase == JoustMatch.Phase.MATCH_END and _awards.get_child_count() > 0
	_sliders.visible = not _awards.visible
	_resume.visible = false
	_again.visible = false
	_menu_button.visible = true
	_pause.visible = true
	_menu_button.grab_focus()


## Also called again if the host changes, which starts the match afresh.
func _join_online(m: Dictionary) -> void:
	if _net:
		_link.close()
		_net.queue_free()
		start("attract")
		_menu.visible = false
		_join.visible = _playing_download()
	var hosting: bool = m.me == m.host
	_link = WebRTCLink.new("" if hosting else m.host)
	_link.signal_out.connect(func(to: String, data: Dictionary) -> void:
		_portal.post({"type": "signal", "to": to, "data": data}))
	_net = NetSession.new()
	_net.status.connect(func(text: String) -> void:
		if _join.visible:
			_join_status.text = text
		else:
			_status.text = text)
	_net.ready_to_play.connect(_start_online)
	_net.setup(_link, m.me, m.host, m.players, clampi(int(m.get("arena", 0)), 0, ArenaMap.ARENAS.size() - 1), clampi(int(m.get("clutter", 0)), 0, ArenaMap.CLUTTER.size() - 1), clampi(int(m.get("goal", 0)), 0, ArenaMap.GOALS.size() - 1))
	add_child(_net)
	_net.begin()
	_link.call_host()


func _start_online(info: Dictionary) -> void:
	_clear()
	_mode = "online"
	_build_match(info.arena, info.clutter, info.goal)
	for i in info.names.size():
		var mine: bool = i == info.me
		game.add_car(Car.new(info.names[i], COLORS[i % COLORS.size()], mine), PlayerDriver.new(0, true) if mine else null)
	game.sfx = sfx
	_add_view(game.cars[info.me])
	_menu.visible = false
	_join.visible = false
	_status.text = ""
	_pause.visible = false
	_net.attach(game)


func start(mode: String) -> void:
	_clear()
	_mode = mode
	_build_match(Settings.arena, Settings.clutter, Settings.goal)
	var humans := 0
	var total := 4
	match mode:
		"duel":
			humans = 1
			total = 2
		"melee":
			humans = 1
		"versus":
			humans = 2
			total = 2
	for i in total:
		if i < humans:
			var who := "You" if humans == 1 else "Player %d" % (i + 1)
			game.add_car(Car.new(who.to_upper(), COLORS[i], true), PlayerDriver.new(i, humans == 1))
		else:
			game.add_car(Car.new(CPU_NAMES[i], COLORS[i]), _cpu_driver(total))
	for c in game.cars:
		c.start_blocks = Settings.blocks
		c.start_jumps = Settings.jumps
	game.endless = humans == 0
	if humans > 0 and "--record" in OS.get_cmdline_user_args():
		var who: Array[String] = []
		for c in game.cars:
			who.append("human" if c.driver is PlayerDriver else "rival" if c.driver is RivalDriver else "old")
		game.add_child(Recorder.new(game, who))
	if humans > 0:
		game.sfx = sfx
	game.start_round()
	for i in maxi(1, humans):
		_add_view(game.cars[i] if humans > 0 else null)
	_menu.visible = humans == 0
	_pause.visible = false
	get_tree().paused = false


## For comparing computer drivers: `-- --ai=old` for the previous one, or `-- --ai=blind`
## to have either picked at random each match, without saying which.
func _cpu_driver(cars: int) -> AIDriver:
	var args := OS.get_cmdline_user_args()
	if game.cars.size() == 1:
		_blind = randf() < 0.5
	if "--ai=old" in args or ("--ai=blind" in args and _blind):
		return AIDriver.new(Settings.skill)
	return RivalDriver.pick(Settings.skill, game.map, cars)


func _build_match(which: int, clutter: int, goal: int) -> void:
	var map := ArenaMap.new(which, clutter, goal)
	arena = Arena.new(map)
	add_child(arena)
	game = JoustMatch.new(map)
	arena.game = game
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	game.obstacles_changed.connect(arena.show_obstacles)
	game.shake.connect(func(_at: Vector2, amount: float) -> void: arena.cheer(amount * 0.6))
	game.match_finished.connect(_on_finished)
	add_child(game)


func _add_view(car: Car) -> void:
	var v := PlayerView.new()
	_views.add_child(v)
	v.setup(game, car, get_world_3d())
	if car:
		(car.driver as PlayerDriver).view = v


func show_menu() -> void:
	start("attract")
	_menu.find_child("duel", true, false).grab_focus()


func _clear() -> void:
	for v in _views.get_children():
		_views.remove_child(v)
		v.queue_free()
	if game:
		remove_child(game)
		game.queue_free()
		game = null
	if arena:
		remove_child(arena)
		arena.queue_free()
		arena = null


func _process(_dt: float) -> void:
	var playing := _mode != "attract" and not _pause.visible
	_pause_touch.visible = playing and DisplayServer.is_touchscreen_available()
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if not playing and captured:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif playing and not captured and not OS.has_feature("web"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif playing and _was_captured and not captured:
		_set_paused(true)  # Browsers use Esc to let go of the mouse.
	_was_captured = captured
	for v: PlayerView in _views.get_children():
		v.look_enabled = playing
	for i in 2:
		var speed := -1.0
		if _mode != "attract" and not get_tree().paused and i < game.cars.size():
			var c := game.cars[i]
			if c.is_human and c.alive() and not c.wrecked():
				speed = c.vel.length()
		sfx.engine(i, speed)


## Browsers only hand over the mouse in response to a click.
func _input(event: InputEvent) -> void:
	if OS.has_feature("web") and event is InputEventMouseButton and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
		if _mode != "attract" and not _pause.visible:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if _mode == "attract" or (_mode == "online" and _net == null):
		return
	var pad_start: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START
	if event.is_action_pressed("ui_cancel") and event is InputEventKey or pad_start:
		if game.phase != JoustMatch.Phase.MATCH_END:
			_set_paused(not _pause.visible)


func _set_paused(on: bool) -> void:
	# An online match carries on without you.
	get_tree().paused = on and _mode != "online"
	_pause.visible = on
	_pause_title.text = "OPTIONS" if _mode == "online" else "PAUSED"
	_again.visible = _mode != "online"
	_menu_button.visible = _mode != "online" or _playing_download()
	_resume.visible = true
	_awards.visible = false
	_sliders.visible = true
	if on:
		_resume.grab_focus()


func _on_finished(awards: Array) -> void:
	var finished := game
	await get_tree().create_timer(2.5).timeout
	if game != finished:
		return
	_show_awards(awards)
	if _mode != "online":
		_again.visible = true
		_menu_button.visible = true
		_again.grab_focus()
		return
	# Time to read them, before the page moves on to the result.
	if _net.is_host:
		await get_tree().create_timer(8.0).timeout
		if game == finished:
			var scores := {}
			for i in game.scores.size():
				scores[_net.players[i].id] = game.scores[i]
			_portal.post({"type": "result", "scores": scores})
	elif _playing_download():
		# The host reports the score and goes; don't wait to be told.
		await get_tree().create_timer(7.0).timeout
		if game == finished:
			_end_download("Good joust")


## What everybody did best, or worst, on a card each.
func _show_awards(awards: Array) -> void:
	for old in _awards.get_children():
		_awards.remove_child(old)
		old.queue_free()
	_awards.columns = game.cars.size() if get_viewport().get_visible_rect().size.x >= 250 * game.cars.size() else 2
	for i in game.cars.size():
		var car := game.cars[i]
		var card := PanelContainer.new()
		var look := StyleBoxFlat.new()
		look.bg_color = Color(0.09, 0.06, 0.16, 0.94)
		look.border_color = car.color
		look.border_width_top = 5
		look.set_corner_radius_all(6)
		look.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", look)
		card.custom_minimum_size.x = 232
		var lines := VBoxContainer.new()
		lines.add_child(_text(car.display_name, 22, car.color.lightened(0.45)))
		lines.add_child(_text("%d round%s" % [game.scores[i], "" if game.scores[i] == 1 else "s"], 15, Color(0.8, 0.78, 0.92)))
		for a: Variant in awards:
			if a is Array and a.size() == 3 and a[0] is int and a[0] == i:
				lines.add_child(_gap(4))
				lines.add_child(_text(str(a[1]), 18, Color(1, 0.82, 0.35)))
				lines.add_child(_text(str(a[2]), 15, Color.WHITE))
		card.add_child(lines)
		_awards.add_child(card)
	_pause_title.text = "GOOD JOUST"
	var best := game.scores.find(JoustMatch.WINS_NEEDED)
	if best >= 0:
		var who := game.cars[best].display_name
		_pause_title.text = "%s WIN%s THE MATCH" % [who.to_upper(), "" if who == "YOU" else "S"]
	for v: PlayerView in _views.get_children():
		v.clear_message()
	_awards.visible = true
	_sliders.visible = false
	_resume.visible = false
	_again.visible = false
	_menu_button.visible = false
	_pause.visible = true


# --- UI -----------------------------------------------------------------------

func _build_menu() -> Control:
	var root := _overlay(Color(0.04, 0.02, 0.08, 0.5))
	var box: VBoxContainer = root.find_child("box", true, false)
	box.add_child(_text("BUMPER JOUST", 76, Color(1, 0.82, 0.35)))
	box.add_child(_text("Build up speed. Point the pointy end at them.", 20, Color(0.9, 0.88, 1)))
	box.add_child(_gap(14))
	box.add_child(_button("duel", "Duel  -  you vs 1 CPU", start.bind("duel")))
	box.add_child(_button("melee", "Melee  -  you vs 3 CPUs", start.bind("melee")))
	var people := HBoxContainer.new()
	people.alignment = BoxContainer.ALIGNMENT_CENTER
	people.add_theme_constant_override("separation", 10)
	people.add_child(_button("versus", "2 Players  -  split screen", start.bind("versus")))
	if PoolDooks.available():
		people.add_child(_button("online", "Join online game  -  pooldooks.com", _show_join))
	box.add_child(people)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.add_child(_choice("goal", "Goal", ArenaMap.GOALS))
	row.add_child(_choice("skill", "CPU", LEVEL_NAMES))
	var arenas: Array[String] = []
	for a: Dictionary in ArenaMap.ARENAS:
		arenas.append(a.name)
	row.add_child(_choice("arena", "Arena", arenas))
	row.add_child(_choice("clutter", "Obstacles", ArenaMap.CLUTTER))
	box.add_child(row)
	var points := HBoxContainer.new()
	points.alignment = BoxContainer.ALIGNMENT_CENTER
	points.add_theme_constant_override("separation", 10)
	points.add_child(_choice("blocks", "Start with blocks", _counts(Rules.BLOCK_MAX)))
	points.add_child(_choice("jumps", "Start with jumps", _counts(Rules.JUMP_MAX)))
	box.add_child(points)
	box.add_child(_look_sliders())
	if not OS.has_feature("web"):
		box.add_child(_button("quit", "Quit", get_tree().quit))
	box.add_child(_gap(10))
	var touch := "Touch:  left thumb drives,  right thumb aims,  tap right side to jump\n" if OS.has_feature("web") else ""
	box.add_child(_text("Solo / Player 1:  WASD drive,  mouse aims (up and down too),  Space jumps,  right click blocks\nPlayer 2:  arrows drive,  , . ; / aim,  Enter jumps,  ' blocks\nGamepad:  left stick drive,  right stick aims,  A jumps,  B blocks\n" + touch + "Esc pauses", 16, Color(0.8, 0.78, 0.92)))
	return root


func _build_join() -> Control:
	var root := _overlay(Color(0.04, 0.02, 0.08, 0.6))
	var box: VBoxContainer = root.find_child("box", true, false)
	box.add_child(_text("JOIN ONLINE GAME", 52, Color(1, 0.82, 0.35)))
	box.add_child(_text("Someone starts a Bumper Joust game on pooldooks.com\nand gives you its share code.", 20, Color(0.9, 0.88, 1)))
	box.add_child(_gap(8))
	_join_name = _field("Your name", PoolDooks.saved_name())
	_join_name.max_length = PoolDooks.NAME_MAX
	box.add_child(_join_name)
	_join_code = _field("Share code or invite link", "")
	box.add_child(_join_code)
	for field: LineEdit in [_join_name, _join_code]:
		field.text_submitted.connect(func(_text: String) -> void: _join_pressed())
	_join_go = _button("join", "Join", _join_pressed)
	box.add_child(_join_go)
	box.add_child(_button("back", "Back", _leave_download))
	_join_status = _text("", 20, Color(1, 0.87, 0.4))
	_join_status.custom_minimum_size.y = 60
	box.add_child(_join_status)
	box.add_child(_text("Players connect to the host directly, so you and the host can learn each other's IP address.", 14, Color(0.8, 0.78, 0.92)))
	return root


func _field(hint: String, value: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.text = value
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	e.custom_minimum_size = Vector2(360, 48)
	e.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	e.add_theme_font_size_override("font_size", 20)
	return e


func _build_pause() -> Control:
	var root := _overlay(Color(0.04, 0.02, 0.08, 0.55))
	var box: VBoxContainer = root.find_child("box", true, false)
	_pause_title = _text("PAUSED", 56, Color(1, 0.82, 0.35))
	box.add_child(_pause_title)
	_awards = GridContainer.new()
	_awards.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_awards.add_theme_constant_override("h_separation", 14)
	_awards.add_theme_constant_override("v_separation", 14)
	box.add_child(_awards)
	_resume = _button("resume", "Resume", func() -> void: _set_paused(false))
	box.add_child(_resume)
	_sliders = _look_sliders()
	box.add_child(_sliders)
	_again = _button("again", "Restart match", func() -> void: start(_mode))
	box.add_child(_again)
	_menu_button = _button("menu", "Main menu", func() -> void:
		if _mode == "online":
			_leave_download()
		else:
			show_menu())
	box.add_child(_menu_button)
	return root


## Button that steps through the values of one Settings field.
func _counts(most: int) -> Array[String]:
	var names: Array[String] = []
	for i in most + 1:
		names.append(str(i))
	return names


func _choice(field: String, title: String, names: Array[String]) -> Button:
	var b := _button(field, "", Callable())
	b.custom_minimum_size.x = 270 if field == "goal" else 226
	var current := func() -> int:
		match field:
			"skill": return Settings.skill
			"arena": return Settings.arena
			"goal": return Settings.goal
			"blocks": return Settings.blocks
			"jumps": return Settings.jumps
		return Settings.clutter
	var label := func() -> void: b.text = "%s:  %s" % [title, names[current.call()]]
	label.call()
	b.pressed.connect(func() -> void:
		var next: int = (current.call() + 1) % names.size()
		match field:
			"skill": Settings.skill = next
			"arena": Settings.arena = next
			"goal": Settings.goal = next
			"clutter": Settings.clutter = next
			"blocks": Settings.blocks = next
			"jumps": Settings.jumps = next
		Settings.save_file()
		label.call()
		start("attract"))  # Show the choice behind the menu.
	return b


func _look_sliders() -> Control:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 12)
	for which: String in ["mouse_look", "stick_look"]:
		var title := _text("Mouse look" if which == "mouse_look" else "Stick look", 17, Color(0.9, 0.88, 1))
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(title)
		var slider := HSlider.new()
		slider.name = which
		slider.min_value = Settings.MIN_LOOK
		slider.max_value = Settings.MAX_LOOK
		slider.step = 0.05
		slider.custom_minimum_size = Vector2(190, 26)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(slider)
		var amount := _text("", 17, Color(1, 0.82, 0.35))
		amount.custom_minimum_size.x = 56
		grid.add_child(amount)
		var refresh := func() -> void:
			var v: float = Settings.mouse_look if which == "mouse_look" else Settings.stick_look
			slider.set_value_no_signal(v)
			amount.text = "%d%%" % roundi(v * 100)
		slider.value_changed.connect(func(v: float) -> void:
			if which == "mouse_look":
				Settings.mouse_look = v
			else:
				Settings.stick_look = v
			Settings.save_file()
			refresh.call())
		# The same sliders are in both menus, so catch up when shown.
		grid.visibility_changed.connect(refresh)
		refresh.call()
	return grid


func _overlay(color: Color) -> Control:
	var root := ColorRect.new()
	root.color = color
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var box := VBoxContainer.new()
	box.name = "box"
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)
	# find_child(owned = false) is used throughout, so no owner is needed.
	return root


func _text(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.1))
	l.add_theme_constant_override("outline_size", maxi(5, size / 6))
	return l


func _gap(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = height
	return c


func _button(id: String, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = text
	b.custom_minimum_size = Vector2(360, 48)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 20)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var s := StyleBoxFlat.new()
		s.set_corner_radius_all(8)
		s.bg_color = Color(0.16, 0.12, 0.27, 0.95)
		if state == "hover":
			s.bg_color = Color(0.72, 0.15, 0.2)
		elif state == "pressed":
			s.bg_color = Color(0.5, 0.1, 0.14)
		elif state == "focus":
			s.draw_center = false
			s.set_border_width_all(3)
			s.border_color = Color(1, 0.82, 0.35)
		b.add_theme_stylebox_override(state, s)
	if action.is_valid():
		b.pressed.connect(action)
	return b

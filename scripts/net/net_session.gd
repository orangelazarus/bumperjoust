class_name NetSession
extends Node
## One online match. The host's copy is the real one: it runs the rules and
## sends snapshots. Everyone else sends steering and aim, moves all cars forward
## locally so nothing waits for the network, and corrects to each snapshot.

signal ready_to_play(match_info: Dictionary)
signal status(text: String)  ## "" when there is nothing to report.

enum Msg { START, ROUND, SNAPSHOT, EFFECTS, INPUT }

const TICK := 1.0 / 120.0
const SNAPSHOT_EVERY := 4    ## 30 a second.
const INPUT_EVERY := 2
const MAX_REPLAY := 48       ## Ticks; beyond 400 ms prediction is just guessing.
const FILL_AFTER := 40.0     ## Seconds before absent players are played by the CPU.

var link: NetLink
var is_host := false
var my_id := ""
var players: Array = []      ## [{id, name}] in seat order, the same for everyone.
var game: JoustMatch
var arena := 0
var clutter := 0

var _here := {}
var _tick := 0
var _seq := 0
var _waited := 0.0
var _silence := 0.0
var _fx: Array = []
var _history := {}
var _me := -1
var _round_seen := -1


func setup(p_link: NetLink, p_my_id: String, host_id: String, p_players: Array, p_arena := 0, p_clutter := 0) -> void:
	link = p_link
	my_id = p_my_id
	is_host = my_id == host_id
	players = p_players
	arena = p_arena
	clutter = p_clutter
	link.packet.connect(_on_packet)
	link.joined.connect(_on_joined)
	link.left.connect(_on_left)


func begin() -> void:
	if is_host and players.size() < 2:
		_start_hosting()
	else:
		_report_waiting()


func _physics_process(dt: float) -> void:
	tick(dt)


func tick(dt: float) -> void:
	link.poll(dt)
	if game == null:
		if is_host:
			_waited += dt
			if _waited > FILL_AFTER:
				_start_hosting()
		return
	if is_host:
		_host_tick(dt)
	else:
		_client_tick(dt)


## Players who left for good (not just a dropped connection).
func set_roster(ids: Array) -> void:
	if is_host and game:
		for i in players.size():
			if players[i].id != my_id and not players[i].id in ids:
				_hand_to_cpu(i)


# --- Host ---------------------------------------------------------------------

func _start_hosting() -> void:
	ready_to_play.emit({"arena": arena, "clutter": clutter, "me": _seat(my_id), "names": _names()})
	# main (or a test) has now built the match and called attach().


func attach(p_game: JoustMatch) -> void:
	game = p_game
	game.online = true
	game.replica = not is_host
	_me = _seat(my_id)
	status.emit("")
	if not is_host:
		return
	for i in game.cars.size():
		if i != _me:
			game.cars[i].driver = RemoteDriver.new()
			if not _here.has(players[i].id):
				_hand_to_cpu(i)
	game.effect.connect(func(kind: String, args: Array) -> void: _fx.append([kind, args]))
	game.obstacles_changed.connect(_send_round)
	_broadcast([Msg.START, arena, clutter, players], true)
	game.start_round()


func _host_tick(dt: float) -> void:
	game.step(dt)
	_tick += 1
	if not _fx.is_empty():
		_broadcast([Msg.EFFECTS, _fx], true)
		_fx = []
	if _tick % SNAPSHOT_EVERY == 0:
		_seq += 1
		var state := PackedFloat32Array()
		for c in game.cars:
			state.append_array(c.pack())
		for i in game.cars.size():
			if _here.has(players[i].id) and game.cars[i].driver is RemoteDriver:
				var ack := roundi((game.cars[i].driver as RemoteDriver).tick)
				_send(players[i].id, [Msg.SNAPSHOT, _seq, game.round_no, ack, game.phase, game.timer, game.clock, game.scores, state], false)


func _send_round() -> void:
	_broadcast(_round_message(), true)


func _round_message() -> Array:
	var o := PackedFloat32Array()
	for x in game.map.obstacles:
		o.append_array([x.kind, x.pos.x, x.pos.y, x.radius])
	return [Msg.ROUND, game.round_no, o]


func _hand_to_cpu(i: int) -> void:
	if not game.cars[i].driver is AIDriver:
		game.cars[i].driver = AIDriver.new(1)


# --- Client -------------------------------------------------------------------

func _client_tick(dt: float) -> void:
	_silence += dt
	if _silence > 1.5:
		status.emit("Waiting for the host...")
		return
	_tick += 1
	var mine := game.cars[_me]
	if mine.alive():
		mine.driver.think(mine, game.cars, dt)
	_history[_tick] = [mine.throttle, mine.steer, mine.aim]
	_history.erase(_tick - MAX_REPLAY * 2)
	if _tick % INPUT_EVERY == 0:
		_broadcast([Msg.INPUT, _tick, mine.throttle, mine.steer, mine.aim], false)
	game.advance(dt)
	game.update_lances()
	for c in game.cars:
		c.sync_visuals(dt)


func _apply_snapshot(m: Array) -> void:
	if m.size() != 9 or not m[8] is PackedFloat32Array or not m[7] is Array:
		return
	var state: PackedFloat32Array = m[8]
	if state.size() != game.cars.size() * Car.PACKED or m[7].size() != game.cars.size():
		return
	for f in state:
		if not is_finite(f):
			return
	if int(m[1]) <= _seq or int(m[2]) != game.round_no:
		return
	_seq = m[1]
	if _silence > 1.5:
		status.emit("")
	_silence = 0.0
	game.phase = m[4]
	game.timer = m[5]
	game.clock = m[6]
	for i in game.scores.size():
		game.scores[i] = m[7][i]

	var before: Array = []
	for i in game.cars.size():
		var c := game.cars[i]
		before.append([c.shown_pos(), c.shown_heading()])
		c.unpack(state, i * Car.PACKED)
	# The snapshot is from the past: play forward to now, with my own inputs.
	var behind := clampi(_tick - int(m[3]), 0, MAX_REPLAY)
	var mine := game.cars[_me]
	for t in range(_tick - behind + 1, _tick + 1):
		if _history.has(t):
			var h: Array = _history[t]
			mine.throttle = h[0]
			mine.steer = h[1]
			mine.aim = h[2]
		game.advance(TICK)
	for i in game.cars.size():
		game.cars[i].ease_from(before[i][0], before[i][1])
	var ping := behind * TICK * 1000.0
	game.ping_ms = roundi(ping if game.ping_ms < 0 else lerpf(game.ping_ms, ping, 0.1))


# --- Messages -----------------------------------------------------------------

func _on_joined(id: String) -> void:
	_here[id] = true
	if not is_host:
		status.emit("Connected. Waiting for the match to start...")
		return
	if game:
		# Back after a dropped connection, or late: give them their car back.
		var i := _seat(id)
		if i < 0:
			return
		game.cars[i].driver = RemoteDriver.new()
		_send(id, [Msg.START, arena, clutter, players], true)
		_send(id, _round_message(), true)
	elif _here.size() >= players.size() - 1:
		_start_hosting()
	else:
		_report_waiting()


func _on_left(id: String) -> void:
	_here.erase(id)
	if is_host and game:
		var i := _seat(id)
		if i >= 0:
			_hand_to_cpu(i)
	elif not is_host:
		_silence = 2.0
		status.emit("Lost the host. Reconnecting...")
	else:
		_report_waiting()


func _on_packet(from: String, data: PackedByteArray) -> void:
	if data.size() < 8 or data.size() > 65536:
		return
	var v: Variant = bytes_to_var(data)  # Never decodes objects.
	if not v is Array or v.is_empty() or not v[0] is int:
		return
	var m: Array = v
	if is_host:
		var i := _seat(from)
		if m[0] == Msg.INPUT and game and i >= 0 and game.cars[i].driver is RemoteDriver:
			(game.cars[i].driver as RemoteDriver).receive(m)
		return
	match m[0]:
		Msg.START:
			_follow(m)
		Msg.ROUND:
			if game and m.size() == 3 and m[2] is PackedFloat32Array:
				_follow_round(m[1], m[2])
		Msg.SNAPSHOT:
			if game:
				_apply_snapshot(m)
		Msg.EFFECTS:
			if game and m.size() == 2 and m[1] is Array:
				for e: Variant in m[1]:
					if e is Array and e.size() == 2 and e[0] is String and e[1] is Array:
						game.show_effect(e[0], e[1])


func _follow(m: Array) -> void:
	if m.size() != 4 or not m[3] is Array:
		return
	arena = clampi(int(m[1]), 0, ArenaMap.ARENAS.size() - 1)
	clutter = clampi(int(m[2]), 0, ArenaMap.CLUTTER.size() - 1)
	players = m[3]
	if _seat(my_id) < 0:
		return
	_seq = 0
	_silence = 0.0
	_history.clear()
	game = null
	ready_to_play.emit({"arena": arena, "clutter": clutter, "me": _seat(my_id), "names": _names()})


func _follow_round(number: int, o: PackedFloat32Array) -> void:
	var list: Array[ArenaMap.Obstacle] = []
	for i in range(0, o.size() - 3, 4):
		var x := ArenaMap.Obstacle.new()
		x.kind = clampi(int(o[i]), 0, 2) as ArenaMap.Kind
		x.pos = Vector2(o[i + 1], o[i + 2])
		x.radius = o[i + 3]
		list.append(x)
	_silence = 0.0
	game.follow_round(number, list)


func _seat(id: String) -> int:
	for i in players.size():
		if players[i].id == id:
			return i
	return -1


func _names() -> Array:
	return players.map(func(p: Dictionary) -> String: return str(p.name).left(14))


func _report_waiting() -> void:
	if is_host:
		status.emit("Waiting for players...  %d of %d here" % [_here.size() + 1, players.size()])
	else:
		status.emit("Connecting to the host...")


## A client's only link is to the host, so for them this is "send to host".
func _broadcast(m: Array, reliable: bool) -> void:
	for id: String in _here:
		_send(id, m, reliable)


func _send(id: String, m: Array, reliable: bool) -> void:
	link.send(id, var_to_bytes(m), reliable)

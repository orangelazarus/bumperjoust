class_name Recorder
extends Node
## Writes local matches to user://recordings, one file per round, so computer
## drivers can be compared with people. Off unless the game is started with
## `-- --record`. Nothing leaves the computer, and online games are not recorded.

const DIR := "user://recordings"
const EVERY := 4             ## Simulation steps per frame kept: 30 a second.

var game: JoustMatch
var who: Array[String] = []  ## Per car: "human", or which computer driver.
var frames := PackedFloat32Array()
## [what, round clock, real milliseconds, car, blocks left]: "guard" raised, own strike
## blocked and "locked", then "cancelled" or "thrown". Finer than the frames.
var events: Array = []
var _blocks: Array[int] = []
var _steps := 0
var _clock := -1.0
var _saved := true


func _init(p_game: JoustMatch, p_who: Array[String]) -> void:
	game = p_game
	who = p_who
	process_physics_priority = 10
	game.clashed.connect(func(car: Car, what: String) -> void: _note(what, game.cars.find(car)))


func _physics_process(_dt: float) -> void:
	sample()
	if game.phase == JoustMatch.Phase.FIGHT:
		_saved = false
	elif not _saved and frames.size() > 0:
		_saved = true
		save()


## Call after every step.
func sample() -> void:
	if game.phase == JoustMatch.Phase.COUNTDOWN:
		frames.clear()
		events.clear()
		_blocks.clear()
		_steps = 0
		return
	if game.phase != JoustMatch.Phase.FIGHT or game.clock == _clock:
		return  # Over, or in a freeze frame.
	_clock = game.clock
	_note_blocks()
	if _steps % EVERY == 0:
		for c in game.cars:
			frames.append_array(c.pack())
	_steps += 1


## Every block point spent is a guard raised, also one that cancels a block at once.
func _note_blocks() -> void:
	_blocks.resize(game.cars.size())
	for i in game.cars.size():
		if game.cars[i].blocks < _blocks[i]:
			_note("guard", i)
		_blocks[i] = game.cars[i].blocks


func _note(what: String, i: int) -> void:
	events.append([what, game.clock, Time.get_ticks_msec(), i, game.cars[i].blocks])


func save() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := "%s/%s_%02d.round" % [DIR, Time.get_datetime_string_from_system().replace(":", "-"), game.round_no]
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("Could not save " + path)
		return
	f.store_var({"version": 3, "events": events, "blocks": Settings.blocks, "jumps": Settings.jumps, "stride": Car.PACKED, "who": who, "half_x": game.map.half_x, "arena": Settings.arena,
		"clutter": Settings.clutter, "goal": Settings.goal, "skill": Settings.skill, "scores": game.scores, "frames": frames})
	f.close()

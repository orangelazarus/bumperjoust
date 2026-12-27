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
var _steps := 0
var _clock := -1.0
var _saved := true


func _init(p_game: JoustMatch, p_who: Array[String]) -> void:
	game = p_game
	who = p_who
	process_physics_priority = 10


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
		_steps = 0
		return
	if game.phase != JoustMatch.Phase.FIGHT or game.clock == _clock:
		return  # Over, or in a freeze frame.
	_clock = game.clock
	if _steps % EVERY == 0:
		for c in game.cars:
			frames.append_array(c.pack())
	_steps += 1


func save() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := "%s/%s_%02d.round" % [DIR, Time.get_datetime_string_from_system().replace(":", "-"), game.round_no]
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("Could not save " + path)
		return
	f.store_var({"version": 1, "stride": Car.PACKED, "who": who, "half_x": game.map.half_x, "arena": Settings.arena,
		"clutter": Settings.clutter, "goal": Settings.goal, "skill": Settings.skill, "scores": game.scores, "frames": frames})
	f.close()

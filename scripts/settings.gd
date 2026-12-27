class_name Settings
## Choices remembered between runs. Look speeds only affect the camera: the lance
## has its own speed limit in Rules.

const PATH := "user://settings.cfg"
const MIN_LOOK := 0.2
const MAX_LOOK := 3.0

static var mouse_look := 1.0
static var stick_look := 1.0
static var skill := 1
static var arena := 0
static var clutter := 1
static var goal := 0        ## Index into ArenaMap.GOALS.


static func load_file() -> void:
	var f := ConfigFile.new()
	if f.load(PATH) == OK:
		mouse_look = clampf(float(f.get_value("look", "mouse", 1.0)), MIN_LOOK, MAX_LOOK)
		stick_look = clampf(float(f.get_value("look", "stick", 1.0)), MIN_LOOK, MAX_LOOK)
		skill = clampi(int(f.get_value("game", "skill", 1)), 0, AIDriver.LEVELS.size() - 1)
		arena = clampi(int(f.get_value("game", "arena", 0)), 0, ArenaMap.ARENAS.size() - 1)
		clutter = clampi(int(f.get_value("game", "clutter", 1)), 0, ArenaMap.CLUTTER.size() - 1)
		goal = clampi(int(f.get_value("game", "goal", 0)), 0, ArenaMap.GOALS.size() - 1)


static func save_file() -> void:
	var f := ConfigFile.new()
	f.set_value("look", "mouse", mouse_look)
	f.set_value("look", "stick", stick_look)
	f.set_value("game", "skill", skill)
	f.set_value("game", "arena", arena)
	f.set_value("game", "clutter", clutter)
	f.set_value("game", "goal", goal)
	f.save(PATH)

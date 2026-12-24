class_name Settings
## Per-player comfort settings, remembered between runs. These only affect the
## camera: the lance has its own speed limit in Rules.

const PATH := "user://settings.cfg"
const MIN_LOOK := 0.2
const MAX_LOOK := 3.0

static var mouse_look := 1.0
static var stick_look := 1.0


static func load_file() -> void:
	var f := ConfigFile.new()
	if f.load(PATH) == OK:
		mouse_look = clampf(float(f.get_value("look", "mouse", 1.0)), MIN_LOOK, MAX_LOOK)
		stick_look = clampf(float(f.get_value("look", "stick", 1.0)), MIN_LOOK, MAX_LOOK)


static func save_file() -> void:
	var f := ConfigFile.new()
	f.set_value("look", "mouse", mouse_look)
	f.set_value("look", "stick", stick_look)
	f.save(PATH)

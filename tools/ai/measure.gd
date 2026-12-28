extends SceneTree
## Prints the traits of every driver in recorded rounds as JSON, for tune.py.
## godot --headless --path . -s tools/ai/measure.gd -- out.json a.round b.round ...

const Traits := preload("res://tools/ai/traits.gd")


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var out := []
	for path in a.slice(1):
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			printerr("Not a recording: ", path)
			continue
		var d: Dictionary = f.get_var()
		for i in d.who.size():
			var t := Traits.of(d.frames, d.stride, d.who.size(), i)
			if not t.is_empty():
				out.append({"who": d.who[i], "file": path.get_file(), "arena": d.arena, "goal": d.goal, "clutter": d.clutter, "cars": d.who.size(), "skill": d.skill, "traits": t})
	var o := FileAccess.open(a[0], FileAccess.WRITE)
	o.store_string(JSON.stringify(out))
	o.close()
	quit()

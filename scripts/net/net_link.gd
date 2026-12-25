class_name NetLink
extends RefCounted
## Carries packets between players, addressed by player id. NetSession only
## knows this interface, so tests can swap the internet for a simulated one.

@warning_ignore_start("unused_signal")
signal joined(id: String)
signal left(id: String)
signal packet(from: String, data: PackedByteArray)
@warning_ignore_restore("unused_signal")


func send(_to: String, _data: PackedByteArray, _reliable: bool) -> void:
	pass


func poll(_dt: float) -> void:
	pass


func close() -> void:
	pass

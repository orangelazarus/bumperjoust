class_name Portal
extends RefCounted
## Talks to the web page this game is embedded in (pooldooks.com), which knows
## who is playing and carries the introductions between browsers. Messages are
## JSON strings:
##   page -> game  {type: "init", me, host, players: [{id, name}], arena, clutter,
##                  goal}  (goal: 0 or left out = last one seated, 1 = king of the hill)
##                 {type: "roster", ids}   {type: "signal", from, data}
##   game -> page  {type: "ready"}   {type: "signal", to, data}
##                 {type: "result", scores: {id: wins}}

signal received(message: Dictionary)

const LISTEN := """
window.addEventListener('message', function (e) {
	if (e.source !== window.parent || typeof e.data !== 'string') return;
	if (!/^(https:\\/\\/(www\\.)?pooldooks\\.com|http:\\/\\/(localhost|127\\.0\\.0\\.1)(:\\d+)?)$/.test(e.origin)) return;
	window.bumperJoustPage = e.origin;
	window.bumperJoustReceive(e.data);
});
"""

var _callback: JavaScriptObject  # Must stay referenced or it is freed.


## True when opened by a page that wants an online match.
static func wanted() -> bool:
	return OS.has_feature("web") and bool(JavaScriptBridge.eval("window.parent !== window && new URLSearchParams(location.search).has('online')", true))


func open() -> void:
	_callback = JavaScriptBridge.create_callback(_on_message)
	JavaScriptBridge.get_interface("window").bumperJoustReceive = _callback
	JavaScriptBridge.eval(LISTEN, true)
	# Says nothing private, so it may go out before we know who is listening.
	JavaScriptBridge.eval("window.parent.postMessage('{\"type\":\"ready\"}', '*')", true)


func post(message: Dictionary) -> void:
	var text := JSON.stringify(JSON.stringify(message))
	JavaScriptBridge.eval("if (window.bumperJoustPage) window.parent.postMessage(%s, window.bumperJoustPage)" % text, true)


func _on_message(args: Array) -> void:
	var m: Variant = JSON.parse_string(str(args[0]))
	if m is Dictionary and m.get("type") is String:
		received.emit(m)

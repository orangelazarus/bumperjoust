class_name PoolDooks
extends Node
## Joins a game on pooldooks.com from the downloaded build. Does the job Portal
## does in a browser, and sends the same messages, but there is no web page to
## help: it signs in as a guest, takes a seat by share code, and asks the site
## for news every few seconds.

signal received(message: Dictionary)  ## The same messages a page sends; see Portal.
signal lobby(names: Array)            ## Seated and waiting for the host to start.
signal failed(text: String)           ## Couldn't get in.
signal ended(text: String)            ## The session is over, for whatever reason.

const SAVE := "user://pooldooks.cfg"
const NAME_MIN := 3
const NAME_MAX := 30
const AUTH := "https://afitclfmgnporsbzchin.supabase.co"
## Public by design: the site sends this key to every visitor. It only allows signing in.
const PUBLIC_KEY := "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFmaXRjbGZtZ25wb3JzYnpjaGluIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODczNTM2NTAsImV4cCI6MjEwMjkyOTY1MH0.AIC0WKOIhjiYMD_51KwjgU0msM2LHnMBshRUUMx-5qQ"

var site := "https://pooldooks.com"
var _code := ""
var _session := {}      ## access_token, refresh_token, expires_at, name.
var _running := false
var _host := ""
var _roster: Array = []
var _delivered := {}
var _started_at := 0


## Needs the WebRTC extension (tools/get_webrtc.sh); browsers use Portal instead.
static func available() -> bool:
	return not OS.has_feature("web") and ClassDB.class_exists("WebRTCLibPeerConnection")


static func saved_name() -> String:
	var f := ConfigFile.new()
	return str(f.get_value("guest", "name", "")) if f.load(SAVE) == OK else ""


## Accepts a code or a pasted invite link. "" if it is neither.
static func read_code(text: String) -> String:
	var t := text.strip_edges()
	if "/sessions/" in t:
		t = t.get_slice("/sessions/", 1).left(6)
	t = t.to_upper()
	return t if RegEx.create_from_string("^[A-Z0-9]{6}$").search(t) else ""


func join(code: String, player_name: String) -> void:
	_code = code
	_running = true
	var problem := await _sign_in(player_name)
	if problem == "":
		problem = await _take_seat()
	if not _running:
		return
	if problem != "":
		_running = false
		failed.emit(problem)
		return
	_watch()


## Gives up the seat, then frees this node.
func leave() -> void:
	_running = false
	if _session.has("access_token"):
		await _site("POST", "/api/sessions/%s/leave" % _code)
	queue_free()


## Stops without leaving: the session is already over.
func stop() -> void:
	_running = false
	queue_free()


## The same messages a page accepts from Portal.
func post(message: Dictionary) -> void:
	match message.get("type"):
		"signal":
			# If this gets lost, the link calls again by itself.
			_site("POST", _game_path("signal"), {"to": message.to, "data": message.data})
		"result":
			for attempt in 3:
				var r := await _site("POST", _game_path("result"), {"scores": message.scores})
				if r.code == 200:
					break
				await get_tree().create_timer(1.0).timeout


# --- Getting in ---------------------------------------------------------------

func _sign_in(player_name: String) -> String:
	var f := ConfigFile.new()
	if f.load(SAVE) == OK and f.get_value("guest", "name", "") == player_name:
		_session = {
			"name": player_name,
			"access_token": str(f.get_value("guest", "access_token", "")),
			"refresh_token": str(f.get_value("guest", "refresh_token", "")),
			"expires_at": int(f.get_value("guest", "expires_at", 0)),
		}
		if await _keep_fresh():
			return ""
		if not _session.is_empty():
			return "Couldn't reach pooldooks.com. Check your connection and try again."

	var r := await _request("POST", AUTH + "/auth/v1/signup", _auth_headers(), {})
	if r.code == 429:
		return "Too many new guests from your network. Try again in an hour."
	if r.code != 200 or not _accept_tokens(r.data):
		return "Couldn't sign in. Check your connection and try again."
	var id := str(r.data.get("user", {}).get("id", ""))
	# The name may be taken; the site adds a short ending in that case too.
	for final_name: String in [player_name, "%s_%03x" % [player_name.left(NAME_MAX - 4), randi() % 4096]]:
		r = await _site("POST", "/api/auth/profile", {"userId": id, "username": final_name})
		if r.code != 409:
			break
	if r.code != 201:
		_session = {}
		return "Couldn't set up your name. Please try again."
	_session.name = player_name
	_save()
	return ""


func _take_seat() -> String:
	var r := await _site("GET", _game_path("desktop"))
	if r.code == 200 and _is_seated(r.data):
		return ""  # Back in a game I was already in.
	if r.code == 404:
		return "No Bumper Joust game has that code."
	r = await _site("POST", "/api/sessions/%s/join" % _code)
	if r.code in [200, 201]:
		return ""
	if r.data is Dictionary and r.data.get("error") is String:
		return r.data.error + "."
	return "Couldn't join. Check your connection and try again."


# --- Following the session ----------------------------------------------------

func _watch() -> void:
	var misses := 0
	while _running:
		var r := await _site("GET", _game_path("desktop"))
		if not _running:
			return
		if r.code == 200 and r.data is Dictionary:
			misses = 0
			_take_news(r.data)
		elif r.code in [403, 404]:
			_end("You're no longer in this game")
		else:
			misses += 1
			# A running match doesn't need the site, so only a lobby gives up.
			if misses >= 10 and _host == "":
				_end("Lost contact with pooldooks.com")
		if not _running:
			return
		var connecting := _host != "" and Time.get_ticks_msec() - _started_at < 60000
		await get_tree().create_timer(1.5 if connecting else 3.0).timeout


func _take_news(m: Dictionary) -> void:
	if not m.get("players") is Array or not m.get("settings") is Dictionary or not m.get("inbox") is Array:
		return
	if m.status == "completed" or m.status == "expired":
		_end("The match is over")
		return
	if not _is_seated(m):
		_end("You're no longer in this game")
		return
	if m.status == "lobby":
		lobby.emit(m.players.map(func(p: Dictionary) -> String: return str(p.name)))
		return

	var ids: Array = m.players.map(func(p: Dictionary) -> String: return str(p.id))
	if _host != str(m.hostId):
		# Just started, or a new host: either way, a new match.
		_host = str(m.hostId)
		_roster = ids
		_delivered.clear()
		_started_at = Time.get_ticks_msec()
		received.emit({
			"type": "init", "me": str(m.me), "host": _host, "players": m.players,
			"arena": m.settings.get("arena", 0), "clutter": m.settings.get("obstacles", 0),
			"goal": m.settings.get("goal", 0),
		})
	elif ids != _roster:
		_roster = ids
		received.emit({"type": "roster", "ids": ids})
	for i: Variant in m.inbox:
		if i is Dictionary and i.get("data") is Dictionary:
			var key := "%s:%s" % [i.get("from"), i.data.get("id")]
			if not _delivered.has(key):
				_delivered[key] = true
				received.emit({"type": "signal", "from": str(i.get("from")), "data": i.data})


func _is_seated(m: Variant) -> bool:
	return m is Dictionary and m.get("players") is Array and m.players.any(func(p: Dictionary) -> bool: return p.id == m.get("me"))


func _end(text: String) -> void:
	_running = false
	ended.emit(text)


# --- Talking to the site ------------------------------------------------------

func _game_path(action: String) -> String:
	return "/api/games/bumper_joust/sessions/%s/%s" % [_code, action]


## The site knows its visitors by a cookie; this is that cookie.
func _site(method: String, path: String, body: Variant = null) -> Dictionary:
	await _keep_fresh()
	if not _session.has("access_token"):
		return {"code": 0, "data": null}
	var cookie := JSON.stringify({
		"access_token": _session.access_token, "refresh_token": _session.refresh_token,
		"expires_at": _session.expires_at, "expires_in": 3600, "token_type": "bearer",
	})
	var value := Marshalls.utf8_to_base64(cookie).replace("+", "-").replace("/", "_").rstrip("=")
	var project := AUTH.get_slice("//", 1).get_slice(".", 0)
	return await _request(method, site + path, ["Cookie: sb-%s-auth-token=base64-%s" % [project, value]], body)


var _refreshing := false

## Swaps the sign-in for a new one before it runs out. Tokens to do so work only
## once, so requests made meanwhile wait for the answer.
func _keep_fresh() -> bool:
	while _refreshing:
		await get_tree().process_frame
	if not _session.has("refresh_token"):
		return false
	if int(_session.expires_at) - Time.get_unix_time_from_system() > 300:
		return true
	_refreshing = true
	var r := await _request("POST", AUTH + "/auth/v1/token?grant_type=refresh_token", _auth_headers(), {"refresh_token": _session.refresh_token})
	var ok: bool = r.code == 200 and _accept_tokens(r.data)
	if ok:
		_save()
	elif r.code >= 400 and r.code < 429:
		_session = {}  # That guest is gone.
	_refreshing = false
	return ok


func _auth_headers() -> Array:
	return ["apikey: " + PUBLIC_KEY]


func _accept_tokens(data: Variant) -> bool:
	if not data is Dictionary or not data.get("access_token") is String or not data.get("refresh_token") is String:
		return false
	_session.access_token = data.access_token
	_session.refresh_token = data.refresh_token
	# By this computer's clock, which may be wrong but is the one we compare with.
	_session.expires_at = int(Time.get_unix_time_from_system()) + int(data.get("expires_in", 3600))
	return true


func _save() -> void:
	var f := ConfigFile.new()
	for key: String in _session:
		f.set_value("guest", key, _session[key])
	f.save(SAVE)


func _request(method: String, url: String, headers: Array, body: Variant = null) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 12.0
	add_child(http)
	var all := PackedStringArray(headers)
	all.append("Content-Type: application/json")
	var verb := HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET
	if http.request(url, all, verb, "" if body == null else JSON.stringify(body)) != OK:
		http.queue_free()
		return {"code": 0, "data": null}
	var answer: Array = await http.request_completed
	http.queue_free()
	if answer[0] != HTTPRequest.RESULT_SUCCESS:
		return {"code": 0, "data": null}
	return {"code": int(answer[1]), "data": JSON.parse_string((answer[3] as PackedByteArray).get_string_from_utf8())}

class_name WebRTCLink
extends NetLink
## Direct browser-to-browser connections. Somebody else has to carry the first
## few introductions ("signals"); after that no server is involved.
##
## Players call the host. Each call has its own id, so answers to an abandoned
## call are recognised and ignored. All network details are gathered first and
## sent as one message, so an introduction is just one offer and one answer.

signal signal_out(to: String, data: Dictionary)

const VERSION := 1             ## Of the introduction, not of the game; see NetSession.RULES.
const ICE := {"iceServers": [{"urls": ["stun:stun.l.google.com:19302", "stun:stun.cloudflare.com:3478"]}]}
const GATHER_LIMIT := 2.5
const CALL_LIMIT := 14.0


class Peer extends RefCounted:
	var call_id := ""
	var pc: WebRTCPeerConnection
	var fast: WebRTCDataChannel
	var safe: WebRTCDataChannel
	var sdp := ""
	var ice: Array = []
	var sent := false
	var open := false
	var age := 0.0
	var gathering := 0.0


var host_id := ""            ## Empty when I am the host.
var _peers := {}
var _ended := false


func _init(p_host_id := "") -> void:
	host_id = p_host_id


func call_host() -> void:
	if host_id != "" and not _ended:
		_dial(host_id, "%08x%08x" % [randi(), randi()]).pc.create_offer()


func signal_in(from: String, data: Dictionary) -> void:
	if _ended or not data.get("sdp") is String or not data.get("ice") is Array or not data.get("id") is String:
		return
	var id: String = data.id
	var peer: Peer = _peers.get(from)
	if host_id == "":
		if peer and peer.call_id == id:
			return  # Seen this call already.
		peer = _dial(from, id)
		peer.pc.set_remote_description("offer", data.sdp)
	else:
		if from != host_id or peer == null or peer.call_id != id or peer.open:
			return
		peer.pc.set_remote_description("answer", data.sdp)
	for c: Variant in data.ice:
		if c is Array and c.size() == 3:
			peer.pc.add_ice_candidate(str(c[0]), int(c[1]), str(c[2]))


func send(to: String, data: PackedByteArray, reliable: bool) -> void:
	var peer: Peer = _peers.get(to)
	if peer == null or not peer.open:
		return
	var channel := peer.safe if reliable else peer.fast
	# On a clogged line, drop old news instead of queueing it.
	if channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN and (reliable or channel.get_buffered_amount() < 16384):
		channel.put_packet(data)


func poll(dt: float) -> void:
	for id: String in _peers.keys():
		var p: Peer = _peers.get(id)
		if p:
			_poll_peer(id, p, dt)


func close() -> void:
	_ended = true
	for p: Peer in _peers.values():
		p.pc.close()
	_peers.clear()


func _dial(id: String, call_id: String) -> Peer:
	if _peers.has(id):
		_drop(id)
	var p := Peer.new()
	p.call_id = call_id
	p.pc = WebRTCPeerConnection.new()
	p.pc.initialize(ICE)
	p.pc.session_description_created.connect(func(type: String, sdp: String) -> void:
		p.sdp = sdp
		p.pc.set_local_description(type, sdp))
	p.pc.ice_candidate_created.connect(func(media: String, index: int, text: String) -> void:
		p.ice.append([media, index, text]))
	p.fast = p.pc.create_data_channel("fast", {"negotiated": true, "id": 1, "ordered": false, "maxRetransmits": 0})
	p.safe = p.pc.create_data_channel("safe", {"negotiated": true, "id": 2})
	_peers[id] = p
	return p


func _drop(id: String) -> void:
	var p: Peer = _peers[id]
	_peers.erase(id)
	p.pc.close()
	if p.open:
		left.emit(id)


func _poll_peer(id: String, p: Peer, dt: float) -> void:
	p.pc.poll()
	p.age += dt
	if p.sdp != "" and not p.sent:
		p.gathering += dt
		if p.pc.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE or p.gathering > GATHER_LIMIT:
			p.sent = true
			signal_out.emit(id, {"v": VERSION, "id": p.call_id, "sdp": p.sdp, "ice": p.ice})
	if not p.open and p.safe.get_ready_state() == WebRTCDataChannel.STATE_OPEN and p.fast.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
		p.open = true
		joined.emit(id)
	if p.open:
		for channel: WebRTCDataChannel in [p.safe, p.fast]:
			while _peers.get(id) == p and channel.get_available_packet_count() > 0:
				packet.emit(id, channel.get_packet())

	var state := p.pc.get_connection_state()
	var dead := state in [WebRTCPeerConnection.STATE_FAILED, WebRTCPeerConnection.STATE_CLOSED]
	if p.open and p.safe.get_ready_state() >= WebRTCDataChannel.STATE_CLOSING:
		dead = true
	if not p.open and p.age > CALL_LIMIT:
		dead = true
	if dead and _peers.get(id) == p:
		_drop(id)
		if host_id != "":
			call_host()  # Keep trying: the host may still be loading, or reloading.

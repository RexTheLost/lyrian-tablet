class_name NetLink
extends Node
## One connection to the relay (relay/src/index.js): host a room, come back to it, or join one.
## Messages are JSON text. To the game this is just: send(to, message) and the signals below.

signal welcomed(id: int)            # connected; our peer id (the host is 1)
signal peer_joined(id: int)
signal peer_left(id: int)
signal received(from: int, msg: Dictionary)
signal host_gone                    # players: the GM dropped (they may come back)
signal host_back
signal ended(reason: String)        # the connection is over

const DEFAULT_RELAY := "https://angels-table-relay.pinball-leaderboard.workers.dev"
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var relay := DEFAULT_RELAY
var ws := WebSocketPeer.new()
var my_id := 0
var hosting := false
var code := ""
var key := ""
var open := false
var error_text := ""
var _was_open := false
var _connecting_ms := 0          # when the connection attempt started (0 = not trying)
const CONNECT_TIMEOUT_MS := 15000


static func is_code(text: String) -> bool:
	var c := text.strip_edges().to_upper()
	if c.length() != 6:
		return false
	for i in c.length():
		if not CODE_ALPHABET.contains(c[i]):
			return false
	return true


## Ask the relay for a fresh room. Returns {code, key} or {} (error_text says why).
func new_room() -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	var err := http.request(relay + "/new", PackedStringArray(), HTTPClient.METHOD_POST, "")
	if err != OK:
		http.queue_free()
		error_text = "Couldn't reach the relay."
		return {}
	var res: Array = await http.request_completed
	http.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		error_text = "The relay didn't answer (%s)." % str(res[1])
		return {}
	var d = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if typeof(d) != TYPE_DICTIONARY or not d.has("code"):
		error_text = "The relay sent something odd."
		return {}
	return d


func _ws_url(c: String, role: String) -> String:
	var base := relay.replace("https://", "wss://").replace("http://", "ws://")
	var u := "%s/room/%s?role=%s" % [base, c, role]
	if role == "host":
		u += "&key=" + key.uri_encode()
	return u


## Host a new room (or come back to `resume_code` with `resume_key`).
func host(resume_code := "", resume_key := "") -> bool:
	hosting = true
	if resume_code != "":
		code = resume_code
		key = resume_key
	else:
		var r := await new_room()
		if r.is_empty():
			return false
		code = str(r.code)
		key = str(r.key)
	return _connect(_ws_url(code, "host"))


func join(c: String) -> bool:
	hosting = false
	code = c.strip_edges().to_upper()
	return _connect(_ws_url(code, "join"))


func _connect(url: String) -> bool:
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 8 * 1024 * 1024
	ws.outbound_buffer_size = 8 * 1024 * 1024
	ws.max_queued_packets = 4096
	error_text = ""
	_was_open = false
	open = false
	if ws.connect_to_url(url) != OK:
		error_text = "Couldn't open the connection."
		return false
	_connecting_ms = maxi(1, Time.get_ticks_msec())
	return true


## to: 0 = everyone, N = that peer, -N = everyone but N. Players can only reach the host.
func send(to: int, msg: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify({"to": to, "m": msg}))


func close() -> void:
	if ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		ws.close(1000, "bye")
	open = false


func _process(_delta: float) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not _was_open and error_text == "":
		return
	ws.poll()
	var st := ws.get_ready_state()
	# a connection that never got going (no internet, blocked, relay down) must say so, not hang
	if _connecting_ms > 0 and not _was_open:
		if st == WebSocketPeer.STATE_CLOSED and error_text == "" and ws.get_close_code() == 4001 and ws.get_close_reason() != "":
			error_text = ws.get_close_reason()      # the relay said no: "That table is full." etc.
		elif st == WebSocketPeer.STATE_CLOSED and error_text == "":
			error_text = "Couldn't connect to the relay (%s). Check the internet connection and try again." % ("code %d" % ws.get_close_code() if ws.get_close_code() > 0 else "no answer")
		elif st != WebSocketPeer.STATE_CLOSED and Time.get_ticks_msec() - _connecting_ms > CONNECT_TIMEOUT_MS:
			error_text = "The relay didn't answer in %d seconds. Check the internet connection and try again." % (CONNECT_TIMEOUT_MS / 1000)
			ws.close()
			st = WebSocketPeer.STATE_CLOSED
	if _was_open or error_text != "":
		_connecting_ms = 0
	if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CLOSING:
		while ws.get_available_packet_count() > 0:
			var text := ws.get_packet().get_string_from_utf8()
			var d = JSON.parse_string(text)
			if typeof(d) != TYPE_DICTIONARY:
				continue
			if d.has("t"):
				_control(d)
			elif d.has("from"):
				received.emit(int(d.from), d.get("m", {}) if typeof(d.get("m")) == TYPE_DICTIONARY else {})
	if st == WebSocketPeer.STATE_CLOSED and (_was_open or open or error_text != ""):
		var reason := error_text if error_text != "" else (ws.get_close_reason() if ws.get_close_reason() != "" else "The connection closed.")
		_was_open = false
		open = false
		error_text = ""
		ended.emit(reason)


func _control(d: Dictionary) -> void:
	match str(d.t):
		"welcome":
			my_id = int(d.get("id", 0))
			open = true
			_was_open = true
			welcomed.emit(my_id)
		"join":
			peer_joined.emit(int(d.get("id", 0)))
		"leave":
			peer_left.emit(int(d.get("id", 0)))
		"host_gone":
			host_gone.emit()
		"host_back":
			host_back.emit()
		"closed":
			error_text = "The GM closed the table."
		"error":
			error_text = str(d.get("m", "The relay refused the connection."))

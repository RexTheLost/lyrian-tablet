class_name TableNet
extends Node
## Online play for the table (step 8). The GM's game is the host and owns the only real state;
## players send intents ("move token 3 to 8,7", "Heavy attack on 5", "use Magic Missile on 5")
## and the host checks them against the rules with the same code the GM uses, then sends every
## player a snapshot of the table (player view: fogged / hidden tokens left out). Questions a
## player must answer (Dodge or Block?, upkeep, opportunity attacks...) are sent to that player.
## Seats: each player is known by a key kept on their PC, so rejoining gives them their tokens back.

signal answered(pid: int, id: String)

const SNAPSHOT_EVERY := 0.25      # seconds between change checks on the host
const LOG_LINES := 150            # roll log lines sent to players

var tb: Node3D
var link: NetLink
var role := ""                    # "host" or "join"
var peers := {}                   # host: peer id -> {"name", "key"}
var status_text := ""
var sheet := {}                   # player: the character they bring
var people: Array = []            # player: who is at the table [{id, name}] (for whispers)
var _last_hash := 0
var _timer := 0.0
var _next_pid := 1
var _waiting := {}                # host: pid -> {"peer", "default"}
var _dice_out: Array = []         # host: [sides, value] rolled since the last send (every player sees them)
var _bg_sent := {}                # host: peer -> hash of the map image it has
var _seq := 0                     # number of the last shared update (host: sent; player: applied)
var _base := {}                   # host: the shared view the players were last brought up to
var _need_full := {}              # host: peer -> true: send them the whole table next time
var _you_sent := {}               # host: peer -> hash of the private part they have
var _snap := {}                   # player: the whole table as we hold it
var _resync_ms := 0               # player: when we last asked for the whole table
## Your own minis travel in chunks (the relay takes up to 2 MB a message): host -> players who lack
## a file a token uses, player -> host when they pick one of theirs. One chunk goes out per frame.
const MINI_CHUNK := 900 * 1024
var _mini_in := {}                # hash -> {"n", "parts": {i: bytes}, "name", "anims"}
var _mini_sent := {}              # host: peer -> {hash: true}
var _mini_out: Array = []         # [peer, message]
var _uploaded := {}               # player: hashes already sent to the host
## PRIVATE BUILD 2026-12-18 (host load; Claude Opus): the map image (megabytes) is hashed only when it was
## set again (TableState.bg_rev) or the table was swapped, and the change check leaves it out of the JSON.
var _bg_hash := 0
var _bg_of := [0, -1]             # [state instance id, bg_rev] that _bg_hash belongs to
var bg_hashes := 0                # how many times the image was hashed (tests read it)


func _init(table: Node3D) -> void:
	tb = table


func _ready() -> void:
	link = NetLink.new()
	link.relay = Session.relay()
	add_child(link)
	link.welcomed.connect(_on_welcome)
	link.peer_joined.connect(_on_joined)
	link.peer_left.connect(_on_left)
	link.received.connect(_on_msg)
	link.host_gone.connect(func(): _status("The GM dropped out — waiting for them to come back…"))
	link.host_back.connect(func(): _status("The GM is back."))
	link.ended.connect(_on_ended)


func start_host(resume_code := "", resume_key := "") -> void:
	role = "host"
	_status("Opening a room…")
	if not await link.host(resume_code, resume_key):
		_status("Couldn't host: " + link.error_text)


func start_join(code: String, sheet_path: String) -> void:
	role = "join"
	if sheet_path != "" and FileAccess.file_exists(sheet_path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(sheet_path))
		if typeof(d) == TYPE_DICTIONARY:
			sheet = d
	_status("Joining %s…" % code)
	if not link.join(code):
		_status("Couldn't join: " + link.error_text)


func _status(s: String) -> void:
	status_text = s
	tb._log("[color=#7a6446][Online] %s[/color]" % s)
	tb._update_net_label()


func _on_welcome(id: int) -> void:
	if role == "host":
		Session.settings.last_host = {"code": link.code, "key": link.key}
		Session.save_settings()
		if Session.campaign:      # a campaign keeps its room code from session to session
			Session.campaign.settings.room = {"code": link.code, "key": link.key}
			Session.campaign.save()
		_status("Table open. Room code [b]%s[/b] — give it to your players." % link.code)
		_last_hash = 0
		_base = {}      # (re)opened: everyone here gets the whole table
	else:
		Session.settings.last_join = {"code": link.code, "sheet": Session.sheet_path}
		Session.save_settings()
		_status("Connected to room %s as peer %d." % [link.code, id])
		link.send(1, {"k": "hello", "name": Session.player_name(), "key": str(Session.settings.player_key), "sheet": sheet, "forge": ModelJob.forge_supported()})


func _on_ended(reason: String) -> void:
	if role == "host" and Session.campaign and not link.open and "another GM" in reason:
		# the campaign's old code was taken while it was closed: open a fresh room instead
		_status("The campaign's old room code is taken now — opening a new room…")
		Session.campaign.settings.erase("room")
		start_host()
		return
	_status("Disconnected: %s" % reason)
	for pid in _waiting.keys():
		answered.emit(pid, str(_waiting[pid].default))


# ================================================================ host

func _on_joined(id: int) -> void:
	if role == "host":
		tb._log("[color=#7a6446][Online] Someone is connecting (peer %d)…[/color]" % id)


func _on_left(id: int) -> void:
	if role != "host":
		return
	var p: Dictionary = peers.get(id, {})
	peers.erase(id)
	_need_full.erase(id)
	_you_sent.erase(id)
	_last_hash = 0      # the people list changed
	tb._log("[color=#7a6446][Online] %s left.[/color]" % p.get("name", "Peer %d" % id))
	for pid in _waiting.keys():
		if int(_waiting[pid].peer) == id:
			answered.emit(pid, str(_waiting[pid].default))
	tb._update_net_label()


func peer_for_token(token_id: int) -> int:
	for pid in peers:
		var seat: Dictionary = tb.state.seats.get(str(peers[pid].key), {})
		if (seat.get("tokens", []) as Array).has(token_id):
			return int(pid)
	return 0


func key_of(peer: int) -> String:
	return str(peers.get(peer, {}).get("key", ""))


func _on_msg(from: int, m: Dictionary) -> void:
	if role == "join":
		_client_msg(m)
		return
	match str(m.get("k", "")):
		"hello":
			var key := str(m.get("key", ""))
			var nm := str(m.get("name", "Player")).substr(0, 40)
			if key == "":
				return
			peers[from] = {"name": nm, "key": key, "forge": bool(m.get("forge", false))}
			var seat: Dictionary = tb.state.seats.get(key, {"name": nm, "tokens": []})
			seat.name = nm
			seat.tokens = (seat.get("tokens", []) as Array).filter(func(id): return not tb.state.token(int(id)).is_empty())
			var sh = m.get("sheet", {})
			if typeof(sh) == TYPE_DICTIONARY and not sh.is_empty() and seat.tokens.is_empty():
				sh = await tb.camp_ui.pick_sheet(nm, key, sh)      # campaign: their sheet vs the kept copy
				if tb.in_combat() and not AiGm.quick_of(Session.campaign).is_empty() and tb.ai_gm.enabled():
					tb.ai_gm.quick_wait(sh, key, nm)      # Quick Play: they come in when this fight is over
				else:
					var t: Dictionary = tb.add_character_sheet(sh, key)
					if not t.is_empty():
						seat.tokens.append(int(t.id))
			tb.state.seats[key] = seat
			# rejoining: the GM's copy of their sheet is the current one (trades, awards)
			for id in seat.tokens:
				var st: Dictionary = tb.state.token(int(id))
				if st.has("sheet"):
					link.send(from, {"k": "sheet", "token": int(id), "sheet": st.sheet})
			tb._log("[b]%s[/b] joins the table%s." % [nm, (" with " + ", ".join(seat.tokens.map(func(id): return str(tb.state.token(int(id)).name)))) if not seat.tokens.is_empty() else ""])
			_last_hash = 0
			_need_full[from] = true
			tb._update_net_label()
			tb.camp_ui.send_to(from)
		"answer":
			answered.emit(int(m.get("pid", 0)), str(m.get("id", "")))
		"resync":
			if peers.has(from):
				_need_full[from] = true
		"mini_part":
			var got := _take_part(m)
			if got != "":
				if not _mini_sent.has(from):
					_mini_sent[from] = {}
				_mini_sent[from][got] = true
				tb.refresh_minis()
		"intent":
			tb.remote_intent(from, key_of(from), m)
		"forge_req":
			_host_forge_req(from, m)
		"forge_res":
			_forge_back(int(m.get("back", 0)), m)
		"chat":
			var said := str(m.get("text", "")).substr(0, 300)
			var seat_t: Array = tb.state.seats.get(key_of(from), {}).get("tokens", [])
			if tb.ai_gm.enabled() and not tb.in_combat() and not seat_t.is_empty():
				# with the AI GM running, what a player says is their character's action this round
				tb.ai_gm.declare(str(tb.state.token(int(seat_t[0])).get("name", "?")), said)
			else:
				tb._log("[b]%s[/b]: %s" % [peers.get(from, {}).get("name", "?"), said])
		"whisper":
			# fully private: passed on, never shown to the GM unless it's for the GM
			var text := str(m.get("text", "")).substr(0, 500)
			var to := int(m.get("to", 0))
			var nm2 := str(peers.get(from, {}).get("name", "?"))
			if to == 1:
				tb.private_line("[whisper from %s] %s" % [nm2, text])
			elif peers.has(to):
				link.send(to, {"k": "whisper", "from": from, "from_name": nm2, "text": text})
			else:
				toast(from, "That player isn't here any more.")


## Host: every die the rules roll is shown on every player's table too (landing on that value).
## Host: the players' tables show this action on the token's mini (older players ignore it).
func anim(id: int, target: int, roles: Array, fallback: String) -> void:
	if role == "host" and link != null and link.open:
		for pid in peers:
			link.send(int(pid), {"k": "anim", "id": id, "target": target, "roles": roles, "fb": fallback})


## Host (equip-on-mini prototype): the players' tables show the same flying object (only a picture).
func shot(id: int, target: int, what: Dictionary) -> void:
	if role == "host" and link != null and link.open:
		for pid in peers:
			link.send(int(pid), {"k": "shot", "id": id, "target": target, "shot": what})


func dice_rolled(sides: int, value: int) -> void:
	if role == "host" and link != null and link.open and not peers.is_empty():
		_dice_out.append([sides, value])


func _process(delta: float) -> void:
	if link == null or not link.open:
		return
	if not _mini_out.is_empty():
		var o: Array = _mini_out.pop_front()
		link.send(int(o[0]), o[1])
	if role != "host":
		return
	if not _dice_out.is_empty():
		var batch := _dice_out.duplicate()
		_dice_out.clear()
		for pid in peers:
			link.send(int(pid), {"k": "dice", "rolls": batch})
	_timer += delta
	if _timer < SNAPSHOT_EVERY:
		return
	# the map image goes once per change, apart from the snapshots (it's big)
	var bgh: int = _bg_hash_now()      # PRIVATE BUILD 2026-12-18 (host load; Claude Opus): was tb.state.bg.hash() every tick
	for pid in peers:
		if int(_bg_sent.get(pid, 0)) != bgh:
			_bg_sent[pid] = bgh
			link.send(int(pid), {"k": "bg", "data": tb.state.bg})
	_timer = 0.0
	_send_needed_minis()
	# PRIVATE BUILD 2026-12-18 (host load; Claude Opus): the table without the image, plus the image's kept hash
	# (was JSON.stringify(tb.state.to_dict()).hash(), image included, every 0.25 s)
	var d: Dictionary = tb.state.to_dict()
	d.erase("bg")
	var h := [JSON.stringify(d).hash(), bgh].hash()
	if h == _last_hash and _need_full.is_empty():
		return
	_last_hash = h
	_send_updates()


## PRIVATE BUILD 2026-12-18 (host load; Claude Opus): the map image's hash, worked out again only when it changed.
func _bg_hash_now() -> int:
	var at := [tb.state.get_instance_id(), tb.state.bg_rev]
	if at != _bg_of:
		_bg_of = at
		_bg_hash = tb.state.bg.hash()
		bg_hashes += 1
	return _bg_hash


## What every player sees (the same for all of them): the table in player view without the map
## image (sent apart), the seats or anyone's trades, plus the sheets of the tokens they can see.
func common_view() -> Dictionary:
	var d: Dictionary = tb.state.to_dict().duplicate(true)
	d.erase("bg")      # sent on its own (see _process)
	d.erase("seats")
	d.erase("trades")  # private: each player gets only their own (private_view)
	d.tokens = (d.tokens as Array).filter(func(t): return not tb.state.hidden_from_players(t))
	var lg: Array = d.get("log", [])
	var hid: Array = tb._hidden_names()
	d.log = lg.map(func(e): return TableState.player_line_now(e, hid)).filter(func(e): return not e.is_empty())
	d.log = d.log.slice(maxi(0, d.log.size() - LOG_LINES))
	var sheets := {}
	for t in d.tokens:
		var ch: Character = tb.characters.get(int(t.id))
		if ch != null:
			sheets[str(int(t.id))] = ch.to_dict()
	return {"state": d, "sheets": sheets, "players": peers.values().map(func(p): return p.name),
		"people": [{"id": 1, "name": "GM"}] + peers.keys().map(func(k): return {"id": int(k), "name": peers[k].name})}


## What only this player gets: which tokens are theirs and the trades they are part of.
func private_view(peer: int) -> Dictionary:
	var seat: Dictionary = tb.state.seats.get(key_of(peer), {})
	var mine: Array = seat.get("tokens", [])
	var trades: Array = tb.state.to_dict().get("trades", []).duplicate(true)
	return {"tokens": mine, "name": seat.get("name", ""),
		"trades": trades.filter(func(tr): return mine.has(int(tr.a)) or mine.has(int(tr.b)))}


## A whole table for one player (joining, or out of step): the shared view + their own part.
func snapshot_for(peer: int) -> Dictionary:
	var c := common_view()
	var you := private_view(peer)
	c.state.trades = you.trades
	return {"k": "snap", "seq": _seq, "state": c.state, "sheets": c.sheets, "you": {"tokens": you.tokens, "name": you.name},
		"players": c.players, "people": c.people}


## Host: one shared update for everyone, holding only what changed since the last one (a moved
## token is about 1 KB, where the whole table is 50-150 KB), sent once and fanned out by the relay.
## New players and players who fell out of step get the whole table; private parts go to each
## player only when theirs changed.
func _send_updates() -> void:
	var c := common_view()
	if _base.is_empty():
		_seq += 1
		_base = c
		_need_full = {}
		for pid in peers:
			_need_full[pid] = true
	else:
		var diff := NetDiff.diff_view(_base, c)
		if not diff.is_empty():
			_seq += 1
			diff.k = "delta"
			diff.seq = _seq
			link.send(0, diff)
			_base = c
	for pid in peers:
		var you := private_view(int(pid))
		var yh := JSON.stringify(you).hash()
		if _need_full.has(pid):
			var full := {"k": "snap", "seq": _seq, "state": _base.state.duplicate(), "sheets": _base.sheets, "you": {"tokens": you.tokens, "name": you.name},
				"players": _base.players, "people": _base.people}
			full.state.trades = you.trades
			link.send(int(pid), full)
		elif int(_you_sent.get(pid, 0)) != yh:
			link.send(int(pid), {"k": "you", "you": you})
		_you_sent[pid] = yh
	_need_full = {}


## Ask a player and wait for the answer (falls back to `options[0]` if they leave).
func ask_remote(peer: int, title: String, body: String, options: Array) -> String:
	var pid := _next_pid
	_next_pid += 1
	var default := ""
	for o in options:
		if bool(o.get("ok", true)):
			default = str(o.id)
			break
	_waiting[pid] = {"peer": peer, "default": default}
	link.send(peer, {"k": "ask", "pid": pid, "title": title, "body": body, "options": options})
	tb._log("[color=#7a6446]Waiting for %s to answer: %s…[/color]" % [peers.get(peer, {}).get("name", "a player"), title])
	while true:
		var r: Array = await answered
		if int(r[0]) == pid:
			_waiting.erase(pid)
			return str(r[1])
	return default


func toast(peer: int, text: String) -> void:
	link.send(peer, {"k": "toast", "text": text})


# ================================================================ player

func _client_msg(m: Dictionary) -> void:
	match str(m.get("k", "")):
		"anim":
			var ta: Dictionary = tb.state.token(int(m.get("id", -1)))
			var td: Dictionary = tb.state.token(int(m.get("target", -1)))
			if not ta.is_empty():
				tb.mini_attack(ta, td if not td.is_empty() else ta, m.get("roles", []), str(m.get("fb", "attack")))
		"shot":
			var sa: Dictionary = tb.state.token(int(m.get("id", -1)))
			var sd: Dictionary = tb.state.token(int(m.get("target", -1)))
			if not sa.is_empty() and m.get("shot") is Dictionary:
				var aim = null
				var at: Array = (m.shot as Dictionary).get("at", [])
				if at.size() == 2:
					aim = Vector2i(int(at[0]), int(at[1]))
				tb.fly_shot(sa, sd if not sd.is_empty() else sa, m.shot, aim)
		"snap":
			_snap = m
			_seq = int(m.get("seq", 0))
			_resync_ms = 0
			_show_snap()
		"delta":
			# a shared update: only good on top of the table it was made from
			if _snap.is_empty():
				return      # the whole table comes once the GM has our hello
			if int(m.get("seq", 0)) != _seq + 1:
				_ask_resync()
				return
			NetDiff.apply_diff(_snap, m)
			_seq += 1
			_show_snap()
		"you":
			if _snap.is_empty():
				return
			var you: Dictionary = m.get("you", {})
			_snap.you = {"tokens": you.get("tokens", []), "name": you.get("name", "")}
			_snap.state.trades = you.get("trades", [])
			_show_snap()
		"whisper":
			tb.private_line("[whisper from %s] %s" % [str(m.get("from_name", "?")), str(m.get("text", ""))])
		"sheet":
			_save_my_sheet(m.get("sheet", {}))
		"ask":
			var r: String = await tb._ask(str(m.get("title", "")), str(m.get("body", "")), m.get("options", []))
			link.send(1, {"k": "answer", "pid": int(m.get("pid", 0)), "id": r})
		"toast":
			tb._log("[color=#9c2a1c]%s[/color]" % str(m.get("text", "")))
		"bg":
			tb.net_bg = str(m.get("data", ""))
			tb._rebuild_map()
		"dice":
			# the host's dice: our own thrown (still blank) dice take these values, else new dice fall
			if tb.dice3d:
				for r in m.get("rolls", []):
					if r is Array and r.size() == 2:
						tb.dice3d.show_roll(int(r[0]), int(r[1]))
		"camp":
			if typeof(m.get("view")) == TYPE_DICTIONARY:
				tb.camp_ui.got_view(m.view)
		"mini_part":
			if _take_part(m) != "":
				tb.refresh_minis()
		"forge_req":
			# the GM passed us a phone player's picture: make the model here and send it back
			var rid := int(m.get("rid", 0))
			var back := int(m.get("back", 0))
			_make_for(str(m.get("who", "A player")), str(m.get("png", "")), func(res: Dictionary):
				link.send(1, {"k": "forge_res", "rid": rid, "back": back, "res": res}))
		"forge_res":
			_forge_done(int(m.get("rid", 0)), m.get("res", {}))


func _show_snap() -> void:
	people = _snap.get("people", [])
	tb.apply_snapshot(_snap.duplicate(true))      # the table works on its own copy; ours takes the next update


## Missed an update (dropped, or joined mid-stream): ask the GM for the whole table, at most every 2 s.
func _ask_resync() -> void:
	var now := Time.get_ticks_msec()
	if _resync_ms > 0 and now - _resync_ms < 2000:
		return
	_resync_ms = now
	link.send(1, {"k": "resync"})


# ================================================================ your own minis

## The chunks of one mini file, ready to send to `peer`.
func _queue_mini(peer: int, h: String) -> void:
	if not UserMinis.has(h):
		return
	var bytes := FileAccess.get_file_as_bytes(UserMinis.path(h))
	var meta := UserMinis.meta(h)
	var n := ceili(bytes.size() / float(MINI_CHUNK))
	for i in n:
		_mini_out.append([peer, {"k": "mini_part", "h": h, "i": i, "n": n, "name": str(meta.get("name", "")), "anims": meta.get("anims", {}),
			"data": Marshalls.raw_to_base64(bytes.slice(i * MINI_CHUNK, mini((i + 1) * MINI_CHUNK, bytes.size())))}])


## Host: every player gets the files of the minis on the table that they don't have yet.
func _send_needed_minis() -> void:
	var hashes := {}
	for t in tb.state.tokens:
		var id: String = tb.mini_for(t)
		if id.begins_with("user:") and UserMinis.has(UserMinis.hash_of(id)):
			hashes[UserMinis.hash_of(id)] = true
	for pid in peers:
		if not _mini_sent.has(pid):
			_mini_sent[pid] = {}
		for h in hashes:
			if not _mini_sent[pid].has(h):
				_mini_sent[pid][h] = true
				_queue_mini(int(pid), h)


## Player: send one of my minis to the host (once).
func upload_mini(id: String) -> void:
	var h := UserMinis.hash_of(id)
	if _uploaded.has(h) or not UserMinis.has(h):
		return
	_uploaded[h] = true
	_queue_mini(1, h)


## Collects a chunk; when the file is whole it's checked against its hash and stored. Returns the
## hash when a file was completed, else "".
func _take_part(m: Dictionary) -> String:
	var h := str(m.get("h", ""))
	var n := int(m.get("n", 0))
	var i := int(m.get("i", -1))
	if h.length() != 16 or not h.is_valid_hex_number() or n < 1 or n > 12 or i < 0 or i >= n or UserMinis.has(h):
		return ""
	if not _mini_in.has(h):
		_mini_in[h] = {"n": n, "parts": {}, "name": str(m.get("name", "")).substr(0, 60), "anims": m.get("anims", {}) if m.get("anims") is Dictionary else {}}
	var e: Dictionary = _mini_in[h]
	e.parts[i] = Marshalls.base64_to_raw(str(m.get("data", "")))
	if (e.parts as Dictionary).size() < int(e.n):
		return ""
	var bytes := PackedByteArray()
	for k in int(e.n):
		bytes.append_array(e.parts[k])
	_mini_in.erase(h)
	if bytes.size() > UserMinis.MAX_BYTES:
		return ""
	return UserMinis.save_bytes(bytes, {"name": e.name, "anims": e.anims}, h)


func intent(m: Dictionary) -> void:
	m.k = "intent"
	m.what = m.get("what", "")
	link.send(1, m)


func chat(text: String) -> void:
	link.send(1, {"k": "chat", "text": text})


## Private message. Players: to the GM (1) or another player (passed on by the GM's game,
## never shown there). The GM: straight to that player.
func whisper(to: int, text: String) -> void:
	if role == "host":
		link.send(to, {"k": "whisper", "from": 1, "from_name": "GM", "text": text})
	else:
		link.send(1, {"k": "whisper", "to": to, "text": text})


## The GM changed our character (trade, award): keep our own file in step.
func _save_my_sheet(s: Dictionary) -> void:
	if s.is_empty() or Session.sheet_path == "" or not FileAccess.file_exists(Session.sheet_path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(Session.sheet_path))
	if typeof(d) != TYPE_DICTIONARY or str(d.get("name", "")) != str(s.get("name", "")):
		return
	var f := FileAccess.open(Session.sheet_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(UserMinis.keep_in_file(s, d), "\t"))      # PRIVATE BUILD 2026-12-18 (the file keeps its own mini; Claude Opus)
	f.close()
	tb._log("[color=#2f6b2a][Online] Your character sheet was updated and saved.[/color]")


# ================================================================ 3D minis made by a PC at the table
## A phone can't run meshforge (ModelJob), so PictureMiniPanel.remote_forge sends the cut-out
## picture here: a player's request goes to the GM, whose PC makes it; a GM on a phone (or a GM
## request) is passed to a player whose PC said "forge" in its hello. The .glb comes back the same
## way: forge_res {"rid", "res": {"glb": base64} | {"why"}}.

const FORGE_MAX_PNG := 1500 * 1024
var _forge_wait := {}             # rid -> Callable(result) on the asking device
var _forge_busy := false          # this PC is making one already


## Called by PictureMiniPanel through remote_forge. done(result) gets {"bytes"} or {"why"}.
func request_forge(png: PackedByteArray, done: Callable) -> void:
	if png.size() > FORGE_MAX_PNG:
		done.call({"why": "That picture is too big to send."})
		return
	var rid := randi() % 1000000000
	_forge_wait[rid] = done
	var m := {"k": "forge_req", "rid": rid, "png": Marshalls.raw_to_base64(png)}
	if role == "host":
		_host_forge_req(1, m)
	else:
		link.send(1, m)


## Host: make it here if this PC can, else pass it to a player's PC.
func _host_forge_req(from: int, m: Dictionary) -> void:
	var rid := int(m.get("rid", 0))
	var who := "You" if from == 1 else str(peers.get(from, {}).get("name", "A player"))
	if ModelJob.forge_supported():
		_make_for(who, str(m.get("png", "")), func(res: Dictionary): _forge_back(from, {"rid": rid, "res": res}))
		return
	for pid in peers:
		if int(pid) != from and bool(peers[pid].get("forge", false)):
			link.send(int(pid), {"k": "forge_req", "rid": rid, "back": from, "who": who, "png": m.get("png", "")})
			return
	_forge_back(from, {"rid": rid, "res": {"why": "No PC at the table can make 3D models. Try a standee, or 3D online with your own key."}})


## Host: a finished model goes to whoever asked (maybe the GM themself).
func _forge_back(to: int, m: Dictionary) -> void:
	if to == 1:
		_forge_done(int(m.get("rid", 0)), m.get("res", {}))
	elif peers.has(to):
		link.send(to, {"k": "forge_res", "rid": int(m.get("rid", 0)), "res": m.get("res", {})})


func _forge_done(rid: int, res) -> void:
	var cb = _forge_wait.get(rid)
	_forge_wait.erase(rid)
	if not (cb is Callable) or not (cb as Callable).is_valid():
		return
	var r: Dictionary = res if res is Dictionary else {}
	if r.has("glb"):
		(cb as Callable).call({"bytes": Marshalls.base64_to_raw(str(r.glb))})
	else:
		(cb as Callable).call({"why": str(r.get("why", "The PC couldn't make it."))})


## This PC makes a model for someone at the table. The first time, its owner is asked before the
## 3D maker is downloaded.
func _make_for(who: String, png_b64: String, reply: Callable) -> void:
	if _forge_busy:
		reply.call({"why": "That PC is busy making another model; try again in a moment."})
		return
	var img := Image.new()
	if png_b64.length() > FORGE_MAX_PNG * 2 or img.load_png_from_buffer(Marshalls.base64_to_raw(png_b64)) != OK:
		reply.call({"why": "The picture didn't arrive whole."})
		return
	_forge_busy = true
	var job := ModelJob.new()
	add_child(job)
	if not ModelJob.forge_installed():
		var ok: String = await tb._ask("Make a 3D mini?", "[b]%s[/b] wants a 3D mini made from a picture on this PC. The 3D maker has to be downloaded first (%d MB, once)." % [who, ModelJob.FORGE_MB],
			[{"id": "yes", "label": "Download and make it", "ok": true}, {"id": "no", "label": "No", "ok": true}])
		if ok != "yes":
			job.queue_free()
			_forge_busy = false
			reply.call({"why": "The PC's owner said no to downloading the 3D maker."})
			return
		job.start_install()
		var ins: Dictionary = await job.finished
		job.queue_free()
		if ins.has("why"):
			_forge_busy = false
			reply.call(ins)
			return
		job = ModelJob.new()
		add_child(job)
	tb._log("Making a 3D mini for [b]%s[/b]..." % who)
	job.start_forge(img)
	var r: Dictionary = await job.finished
	job.queue_free()
	_forge_busy = false
	if r.has("bytes"):
		reply.call({"glb": Marshalls.raw_to_base64(r.bytes)})
	else:
		reply.call({"why": str(r.get("why", "It failed."))})

extends SceneTree
## A full online table: the GM + 15 players in one process, through a relay (local:
## cd relay; npx wrangler dev --port 8788). Checks that everyone joins with their own character,
## a 16th player is turned away, one GM move reaches all 15, hidden tokens stay hidden, a player
## who misses an update catches up, and how big the updates are.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_net15.gd -- <out_dir> [relay url]

const PLAYERS := 15

var out_dir := "D:/AI/scratch/tmp/at_net15"
var relay := "http://127.0.0.1:8788"
var fails := 0
var host: Node3D
var clients: Array = []


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


## Only `t` is drawn and takes input (16 tables share one window).
func show_only(t: Node3D) -> void:
	for n in [host] + clients:
		n.visible = n == t
		n.ui.visible = n == t
		n.set_process_input(n == t)
		n.set_process_unhandled_input(n == t)
	t.cam.make_current()


func shot(name: String, t: Node3D) -> void:
	show_only(t)
	await frames(8)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		relay = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	var keep_settings: Dictionary = session.settings.duplicate(true)
	session.relay_override = relay
	session.mode = "host"
	session.code = ""
	host = load("res://ui/table/table.tscn").instantiate()
	root.add_child(host)
	ok(await until(func(): return host.net.link.open, 20.0), "GM: room open (%s)" % host.net.link.code)
	var code: String = host.net.link.code
	var foe: Dictionary = host.add_monster("acolyte")
	var sneak: Dictionary = host.add_monster("acolyte")
	sneak.hidden = true

	var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/characters/rhea-unvale.json"))
	var t0 := Time.get_ticks_msec()
	for i in PLAYERS:
		# each player is a different PC: own key, own name, own character
		session.settings.player_key = "net15-key-%02d" % i
		session.settings.name = "Player %d" % (i + 1)
		var sh: Dictionary = src.duplicate(true)
		sh.name = "Hero %d" % (i + 1)
		var path := ProjectSettings.globalize_path("res://saves/net15-p%d.json" % i)
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify(sh))
		f.close()
		session.mode = "join"
		session.code = code
		session.sheet_path = path
		var c: Node3D = load("res://ui/table/table.tscn").instantiate()
		root.add_child(c)
		clients.append(c)
		show_only(host)
		if not await until(func(): return not c.my_tokens.is_empty(), 20.0):
			ok(false, "player %d joined (link open %s, status: %s)" % [i + 1, c.net.link.open, c.net.status_text])
			break
	ok(clients.all(func(c): return not c.my_tokens.is_empty()), "all %d players joined with a character (%.1f s)" % [PLAYERS, (Time.get_ticks_msec() - t0) / 1000.0])
	ok(host.net.peers.size() == PLAYERS, "GM sees %d players (%d)" % [PLAYERS, host.net.peers.size()])
	var mine := {}
	for c in clients:
		if not c.my_tokens.is_empty():
			mine[int(c.my_tokens[0])] = true
	ok(mine.size() == PLAYERS, "every player holds a different character")
	ok(await until(func(): return clients.all(func(c): return c.net.people.size() == PLAYERS + 1), 10.0), "everyone's people list has the GM + %d players" % PLAYERS)
	ok(clients.all(func(c): return not c.state.tokens.any(func(t): return int(t.id) == int(sneak.id))), "a hidden token reaches no player")

	# a 16th player is turned away by the relay
	var extra := NetLink.new()
	extra.relay = relay
	root.add_child(extra)
	var why := [""]
	extra.ended.connect(func(r): why[0] = r)
	extra.join(code)
	ok(await until(func(): return why[0] != "", 15.0) and "full" in why[0], "player 16 is turned away: %s" % why[0])
	extra.queue_free()

	# one GM move reaches everyone, as a small shared update
	await until(func(): return false, 1.0)
	var before: Dictionary = host.net._base.duplicate(true)
	foe.cell = [12, 3]
	host._rebuild_tokens()
	var moved_at := Time.get_ticks_msec()
	ok(await until(func(): return clients.all(func(c): return TableState.cell_of(c.state.token(int(foe.id))) == Vector2i(12, 3)), 10.0),
		"a GM move reaches all %d players (%.2f s)" % [PLAYERS, (Time.get_ticks_msec() - moved_at) / 1000.0])
	var full_size := JSON.stringify(host.net.snapshot_for(int(host.net.peers.keys()[0]))).length()
	var delta_size := JSON.stringify(NetDiff.diff_view(before, host.net._base)).length()
	print("SIZE  whole table %d bytes, the move's update %d bytes" % [full_size, delta_size])
	print("SIZE  per move, GM upload: old way %d KB (one table per player), now %.1f KB (one shared update)" % [full_size * PLAYERS / 1024, delta_size / 1024.0])
	ok(delta_size * 10 < full_size, "a move's update is under a tenth of the whole table")

	# a player who missed an update asks for the whole table and catches up
	var lag: Node3D = clients[3]
	lag.net._seq -= 1
	foe.cell = [13, 4]
	host._rebuild_tokens()
	ok(await until(func(): return TableState.cell_of(lag.state.token(int(foe.id))) == Vector2i(13, 4), 10.0), "a player out of step resyncs and sees the move")
	ok(lag.net._seq == host.net._seq, "(back on the GM's numbering)")

	# a player leaves: the others' people lists shrink
	var gone: Node3D = clients.pop_back()
	gone.net.link.close()
	gone.queue_free()
	ok(await until(func(): return host.net.peers.size() == PLAYERS - 1, 10.0), "GM sees a player leave")
	ok(await until(func(): return clients.all(func(c): return c.net.people.size() == PLAYERS), 10.0), "the others' people lists drop them")

	# a fight with 14 heroes in the turn order, as player 1 sees it
	host.start_combat([])
	host.begin_round()
	ok(await until(func(): return clients[0].cmb().active(), 10.0), "player sees the fight start")
	await until(func(): return false, 1.0)
	var leaks: Array = clients[0].state.roll_log.filter(func(e): return TableState.mentions(str(e.text), str(sneak.name)))
	ok(leaks.is_empty(), "the hidden foe's name is in no player's log (%s)" % (leaks[0].text if not leaks.is_empty() else "none"))
	ok(host.state.roll_log.any(func(e): return TableState.mentions(str(e.text), str(sneak.name))), "(the GM's log has it)")
	await frames(20)
	# the turn strip: stays left of the side panel, scrolls, and keeps the current turn in view
	var p1: Node3D = clients[0]
	show_only(p1)
	await frames(5)
	var sc: ScrollContainer = p1.turn_strip.get_parent()
	var strip: Control = sc.get_parent()
	ok(p1.turn_strip.get_child_count() >= PLAYERS + 2, "turn strip lists everyone in the fight (%d)" % p1.turn_strip.get_child_count())
	ok(strip.get_global_rect().end.x <= p1.right_panel.get_global_rect().position.x + 1, "turn strip ends before the side panel")
	ok(p1.turn_strip.size.x > sc.size.x, "(the names are wider than the strip: %d > %d)" % [p1.turn_strip.size.x, sc.size.x])
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = sc.get_global_rect().get_center()
	wheel.global_position = wheel.position
	var x0 := sc.scroll_horizontal
	var mm := InputEventMouseMotion.new()
	mm.position = wheel.position
	mm.global_position = wheel.position
	root.push_input(mm)
	await frames(2)
	for i in 6:
		root.push_input(wheel)
		var up: InputEventMouseButton = wheel.duplicate()
		up.pressed = false
		root.push_input(up)
	await frames(3)
	ok(sc.scroll_horizontal > x0, "the mouse wheel scrolls the turn strip (%d -> %d)" % [x0, sc.scroll_horizontal])
	# play on to a late turn: its name comes into view by itself
	var order: Array = host.state.combat.order
	var at := order.size() - 2
	if int(order[at]) == int(sneak.id):      # players can't see the hidden one: no name to show
		at -= 1
	var late := int(order[at])
	host.state.combat.turn = at
	host._rebuild_tokens()
	host._refresh_turn_strip()
	ok(await until(func(): return p1.cmb().current_id() == late, 10.0), "the player sees the turn move to a late name")
	var in_view := func():
		var cb: Control = p1._strip_current
		return cb != null and is_instance_valid(cb) and sc.get_global_rect().grow(1).encloses(cb.get_global_rect())
	var seen: bool = await until(in_view, 5.0)
	var cb2: Control = p1._strip_current
	ok(seen, "the current turn's name is scrolled into view%s" % ("" if seen else " (scroll %d, strip %s, name %s, names %d wide, current %s)" % [sc.scroll_horizontal, sc.get_global_rect(), cb2.get_global_rect() if cb2 and is_instance_valid(cb2) else "none", p1.turn_strip.size.x, p1.cmb().current_id()]))
	await shot("1_player_view_14_heroes", clients[0])
	clients[0].chat_to.show_popup()
	await shot("2_whisper_list", clients[0])
	clients[0].chat_to.get_popup().hide()
	await shot("3_gm_view", host)

	for i in PLAYERS:
		DirAccess.remove_absolute(ProjectSettings.globalize_path("res://saves/net15-p%d.json" % i))
	session.settings = keep_settings
	session.save_settings()
	print("net15 capture: %d failed" % fails)
	quit(1 if fails else 0)

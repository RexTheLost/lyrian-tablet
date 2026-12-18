extends SceneTree
## PRIVATE BUILD 2026-12-18 (host load; code: Opus): the GM's game checks for changes cheaply.
##   1. The table's change check (table_net.gd, every 0.25 s) no longer turns the map picture into
##      JSON or hashes it each time: a change is still sent, no change sends nothing, a new picture is
##      still sent, and a check with a 4 MB picture costs about the same as one without.
##   2. The campaign's public view (campaign_panel.gd) is checked on the same 0.25 s timer, not
##      every frame; a change still reaches the players within 0.25 s.
## No network: the host's link is a stand-in that only records what would be sent.
## Written so it also runs (and fails check by check) on the game from before the change.

var passed := 0
var failed := 0


## The stand-ins are made when the test runs (the game's own classes need the autoloads, which a
## test script compiled at start-up does not have yet).
## Records what the host would send instead of sending it.
const FAKE_LINK := "extends NetLink\nvar sent: Array = []\nfunc send(to: int, msg: Dictionary) -> void:\n\tsent.append([to, msg])\n"
## Counts how often the panel asks for the public view.
const COUNTING_CAMPAIGN := "extends Campaign\nvar views := 0\nfunc public_view() -> Dictionary:\n\tviews += 1\n\treturn super.public_view()\n"
const EVERY := 0.25      # the host's SNAPSHOT_EVERY in table_net.gd (checked below)


func made(source: String) -> Object:
	var s := GDScript.new()
	s.source_code = source
	s.reload()
	return s.new()


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("PASS  ", what)
	else:
		failed += 1
		print("FAIL  ", what)


func _initialize() -> void:
	run.call_deferred()


var table: Node3D
var net
var link


func run() -> void:
	create_timer(240.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	root.size = Vector2i(1280, 720)
	table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	for i in 3:
		await process_frame
	table.camp_ui.set_process(false)      # driven by hand below
	table.add_monster("acolyte")
	table.add_monster("acolyte")
	net = load("res://ui/table/table_net.gd").new(table)      # not in the tree: its link is never opened, ticks are driven by hand
	link = made(FAKE_LINK)
	link.open = true
	net.link = link
	net.role = "host"
	net.peers = {2: {"name": "Player", "key": "test-key-2"}}
	check(is_equal_approx(float(net.SNAPSHOT_EVERY), EVERY), "the host checks every %s s" % net.SNAPSHOT_EVERY)
	await table_checks()
	await campaign_checks()
	Session_of().campaign = null
	table.net = null
	print("Host load: %d passed, %d failed" % [passed, failed])
	table.queue_free()
	link.free()
	net.free()
	await process_frame
	quit(1 if failed else 0)


func Session_of() -> Node:
	return root.get_node("Session")


## One change check on the host (a quarter second passed); returns what was sent.
func tick() -> Array:
	link.sent.clear()
	net._process(EVERY + 0.01)
	return link.sent.duplicate()


func kinds(sent: Array) -> Array:
	return sent.map(func(s): return str(s[1].get("k", "")))


## A picture string of about `mb` megabytes (base64 of noise, like a big JPEG map).
func picture(mb: float, salt: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = salt
	var raw := PackedByteArray()
	raw.resize(int(mb * 1024 * 1024 * 3 / 4))
	for i in range(0, raw.size(), 4096):
		raw[i] = rng.randi() & 255
	raw[0] = salt & 255
	return Marshalls.raw_to_base64(raw)


## Median time of `n` change checks with nothing changed, in milliseconds.
func idle_ms(n: int) -> float:
	var times: Array = []
	for i in n:
		var t0 := Time.get_ticks_usec()
		net._process(EVERY + 0.01)
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
	link.sent.clear()
	times.sort()
	return times[n / 2]


func table_checks() -> void:
	table.state.bg = ""
	var first := tick()
	check(kinds(first).has("snap"), "first check: the player gets the whole table (%s)" % [kinds(first)])
	check(tick().is_empty(), "no change: nothing is sent")
	var tok: Dictionary = table.state.tokens[0]
	tok.cell = [int(tok.cell[0]) + 1, int(tok.cell[1])]
	var moved := tick()
	check(kinds(moved).has("delta"), "a moved token is sent (%s)" % [kinds(moved)])
	check(JSON.stringify(moved).contains("\"cell\""), "  the update carries the new square")
	check(tick().is_empty(), "no change after it: nothing is sent")
	table._log("A test line")
	check(kinds(tick()).has("delta"), "a new log line is sent")

	var small_ms := idle_ms(21)
	var big := picture(4.0, 1)
	table.state.bg = big
	var got := tick()
	var bgs := got.filter(func(s): return s[1].get("k") == "bg")
	check(bgs.size() == 1 and int(bgs[0][0]) == 2 and str(bgs[0][1].data) == big, "a new 4 MB picture is sent once, to the player")
	check(not kinds(got).has("snap"), "  the picture alone sends no whole table")
	check(tick().is_empty(), "no change with the picture: nothing is sent")
	var hashed_before = net.get("bg_hashes")
	var big_ms := idle_ms(21)
	var hashed_after = net.get("bg_hashes")
	print("TIMING change check, nothing changed (median of 21): no picture %.3f ms, 4 MB picture %.3f ms (picture %d chars)" % [small_ms, big_ms, big.length()])
	check(hashed_before != null and hashed_before == hashed_after, "21 checks with no change hash the picture 0 times (%s -> %s)" % [hashed_before, hashed_after])
	check(big_ms < small_ms * 3.0 + 1.0, "a check with a 4 MB picture costs about the same as without (%.3f vs %.3f ms)" % [big_ms, small_ms])
	var big2 := picture(4.0, 2)
	check(big2.length() == big.length() and big2 != big, "  (second picture: same size, other content)")
	table.state.bg = big2
	bgs = tick().filter(func(s): return s[1].get("k") == "bg")
	check(bgs.size() == 1 and str(bgs[0][1].data) == big2, "a changed picture of the same size is sent")
	check(tick().is_empty(), "  and then nothing")
	tok.cell = [int(tok.cell[0]) - 1, int(tok.cell[1])]
	check(kinds(tick()).has("delta"), "a token change with the picture set is still sent")
	# a whole new table (loading a saved one): the picture is checked again
	var keep_bg: String = table.state.bg
	table.state = table.state.get_script().from_dict(table.state.to_dict())
	check(table.state.bg == keep_bg, "  (reloaded table, same picture)")
	check(not kinds(tick()).has("bg"), "a reloaded table with the same picture does not send it again")
	table.state.bg = ""
	bgs = tick().filter(func(s): return s[1].get("k") == "bg")
	check(bgs.size() == 1 and str(bgs[0][1].data) == "", "taking the picture away is sent")


func campaign_checks() -> void:
	var c = made(COUNTING_CAMPAIGN)
	c.name = "Host load test"
	Session_of().campaign = c
	table.net = net
	var panel = table.camp_ui
	var frame := 1.0 / 60.0
	var sends := func() -> int:
		return link.sent.filter(func(s): return s[1].get("k") == "camp").size()
	link.sent.clear()
	for i in 20:      # a third of a second
		panel._process(frame)
	check(sends.call() == 1, "the campaign view goes to the player once at the start (%d)" % sends.call())
	link.sent.clear()
	c.views = 0
	for i in 60:      # one second, nothing changed
		panel._process(frame)
	check(sends.call() == 0, "no campaign change in a second: nothing is sent")
	check(c.views <= 5, "one second of frames builds the public view at most 5 times, not every frame (%d)" % c.views)
	c.quests.append({"id": "q1", "title": "Find the bell", "notes": "", "done": false, "at": 0})
	link.sent.clear()
	var frames_to_send := 0
	for i in 30:
		panel._process(frame)
		if sends.call() > 0:
			frames_to_send = i + 1
			break
	check(frames_to_send > 0 and frames_to_send * frame <= EVERY + frame, "a new quest reaches the player within 0.25 s (%d frames)" % frames_to_send)
	check(sends.call() == 1 and JSON.stringify(link.sent).contains("Find the bell"), "  once, with the quest in it")
	# frame cost with a long campaign log (300 lines kept in the view)
	for i in 400:
		c.log.append({"at": 0, "session": 1, "kind": "note", "text": "Line %d of the campaign log, long enough to matter a little." % i})
	for i in 30:
		panel._process(frame)
	link.sent.clear()
	var t0 := Time.get_ticks_usec()
	for i in 60:
		panel._process(frame)
	print("TIMING campaign check, 60 frames with a 400-line log: %.3f ms in all" % ((Time.get_ticks_usec() - t0) / 1000.0))

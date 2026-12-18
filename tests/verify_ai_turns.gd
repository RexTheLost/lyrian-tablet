extends SceneTree
## AI monster turns: a knocked-down monster stands up, and a monster keeps acting until its AP
## runs out (not one action a turn). A scripted-GM Quick Play fight with the AI playing both sides.
##   godot --headless --path D:/AI/lyrian-tablet --script res://tests/verify_ai_turns.gd

var fails := 0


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


func rm_dir(d: String) -> void:
	if not DirAccess.dir_exists_absolute(d):
		return
	for sub in DirAccess.get_directories_at(d):
		rm_dir(d.path_join(sub))
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(f))
	DirAccess.remove_absolute(d)


func _initialize() -> void:
	_run.call_deferred()
	create_timer(180.0).timeout.connect(func(): print("verify: timed out"); quit(1))


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-aiturns")
	rm_dir(test_root)
	var qp: Control = load("res://ui/quick/quick_play.tscn").instantiate()
	root.add_child(qp)
	await frames(4)
	qp.opts.focus = "combat"
	qp.opts.length = "oneshot"
	qp.opts.difficulty = "easy"
	qp.add_pregen(0)
	qp.use_scripted()
	var c: Campaign = qp.start(false, test_root)
	qp.queue_free()
	var find_table := func() -> Node3D:
		for n in root.get_children():
			if n is Node3D and n.has_method("quick_done"):
				return n
		return null
	await until(func(): return find_table.call() != null)
	var t: Node3D = find_table.call()
	var ai: AiDirector = t.ai_gm
	c.settings.ai.heroes = true          # the AI plays the heroes too: both sides act by themselves
	# get to the first fight: roll the checks the GM asks for
	var guard := 0
	while not t.in_combat() and guard < 30:
		guard += 1
		if t.modal != null:
			t._close_modal()
		for p in (ai.ai().pending as Array).duplicate():
			await ai.roll_pending(str(p.id))
			await frames(2)
		await until(func(): return not ai.thinking, 10)
		await frames(5)
	ok(t.in_combat(), "a fight starts")
	if not t.in_combat():
		quit(1)
		return
	var cmb: Combat = t.cmb()
	await until(func(): return cmb.phase() == "turns", 20)
	# watch turns: AP at the start and end of each one
	var multi := 0
	var stood := false
	var turns := 0
	var cur := -1
	var ap0 := 0
	var acts := 0
	var last_ap := 0
	var knocked := false
	var t0 := Time.get_ticks_msec()
	while turns < 14 and t.in_combat() and Time.get_ticks_msec() - t0 < 120000:
		var id := int(cmb.current_id())
		var tok: Dictionary = t.state.token(id)
		if id != cur:
			if cur >= 0:
				print("  turn %s: AP %d -> %d, %d AP spends" % [t.state.token(cur).get("name", "?"), ap0, last_ap, acts])
				if acts >= 2:
					multi += 1
			cur = id
			turns += 1
			ap0 = int(tok.get("ap", 0))
			last_ap = ap0
			acts = 0
			if not knocked and str(tok.get("side", "")) != "enemy":
				knocked = true
				for e in t.state.tokens:      # knock every monster down during a hero's turn
					if str(e.get("side", "")) == "enemy" and cmb.alive(e):
						e.prone = true
		if not tok.is_empty() and int(tok.get("ap", 0)) < last_ap:
			acts += 1
			last_ap = int(tok.get("ap", 0))
		if knocked and not stood and str(tok.get("side", "")) == "enemy" and not bool(tok.get("prone", false)) and int(tok.get("ap", 0)) < ap0:
			stood = true
		if t.modal != null:
			t._close_modal()
		for p in (ai.ai().pending as Array).duplicate():
			await ai.roll_pending(str(p.id))
		await process_frame
	ok(turns >= 4, "turns keep going (%d turns watched, no stall)" % turns)
	ok(stood, "a knocked-down monster stands up")
	ok(multi >= 1, "turns with 2+ actions: %d" % multi)
	print("verify: %d failed" % fails)
	if OS.has_environment("VERIFY_LOG"):
		for e in t.state.roll_log:
			print("LOG " + RegEx.create_from_string("\\[[^\\]]*\\]").sub(str(e.get("text", "")), "", true))
	await until(func(): return not ai.thinking, 10)
	t.queue_free()
	session.campaign = null
	rm_dir(test_root)
	quit(1 if fails > 0 else 0)

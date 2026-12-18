extends "res://tests/regress_hands.gd"
## PRIVATE BUILD 2026-12-18 (host load part 2; code: Opus). The GM's table keeps a token's node when nothing it
## is built from changed, and remakes the props only when the prop list changed. Pictures and checks after a
## move, an attack, a token added, a token removed and a map change: every token still shows (mini, held
## weapon, selection ring, its state), nothing is left behind. Runs on the game before the change too (same
## pictures and checks; the "kept" lines then fail, by design).
## usage: check.py feature <label> shot_host_keep <out_dir> --no-update-check
## Nothing online is pressed.

var out := ""


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _settle(secs := 1.6) -> void:
	await create_timer(secs).timeout
	await _frames(3)


func _view() -> void:
	table.cam_pivot.position = Vector3(11.5, 0.4, 11)
	table.yaw = 0.6
	table.pitch = 0.55
	table.dist = 9.0
	table._update_camera()
	table.cam.fov = 40


func _snap(name: String) -> void:
	_view()
	await _frames(2)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


## Every token has one live node in place, with its mini and the ring only on the selected one; no node is left over.
func sound(step: String) -> void:
	var live := 0
	for ch in table.map_root.get_children():
		if ch is Node3D and ch.has_meta("sig") and not ch.is_queued_for_deletion():
			live += 1
	check(live == table.state.tokens.size(), "%s: one token node per token (%d nodes, %d tokens)" % [step, live, table.state.tokens.size()])
	for t in table.state.tokens:
		var n = table.token_nodes.get(int(t.id))
		var okn: bool = is_instance_valid(n) and not n.is_queued_for_deletion()
		check(okn, "%s: %s has a node" % [step, t.name])
		if not okn:
			continue
		check(n.position.distance_to(table._token_pos(t)) < 0.01, "%s: %s stands on its square" % [step, t.name])
		check(n.get_node("Ring").visible == (int(t.id) == table.selected), "%s: %s ring %s" % [step, t.name, "shown" if int(t.id) == table.selected else "hidden"])
		check(str(n.get_meta("sig", "")) == table._token_sig(t), "%s: %s built from its current look" % [step, t.name])
	var mm = table.token_nodes[ME].get_node_or_null("Mini") if table.token_nodes.has(ME) else null
	if parts_mini:
		check(mm != null and mm.held_showing("R") and mm.held_showing("L"), "%s: the sword and the shield are in the mini's hands" % step)
	# what each mini is doing (printed: the pictures are judged with it)
	for t in table.state.tokens:
		var mn = table.token_nodes[int(t.id)].get_node_or_null("Mini")
		if mn != null:
			print("MINI %s %s: clip=%s playing=%s pos=%.2f busy=%s down=%s heldR=%s heldL=%s yaw=%.2f" % [step, t.name, mn.anim.current_animation if mn.anim else "-",
				mn.anim.is_playing() if mn.anim else false, mn.anim.current_animation_position if mn.anim and mn.anim.current_animation != "" else -1.0,
				mn._busy, mn.down, mn.held_showing("R"), mn.held_showing("L"), mn.rotation.y])


var parts_mini := false


func ids() -> Dictionary:
	var d := {}
	for id in table.token_nodes:
		d[id] = table.token_nodes[id].get_instance_id()
	return d


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	var args := OS.get_cmdline_user_args()
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	check(args.has("--no-update-check"), "started with --no-update-check")
	check(DisplayServer.get_name() != "headless", "a real window")
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	root.size = Vector2i(1600, 900)
	gear(SWORD, [], {"shield": SHIELD}, {"me": [10, 10], "pal": [12, 12], "foe": [11, 10], "foe2": [14, 11]})
	# a parts mini (made by the builder's own save, into this run's user folder) dressed with the sword and shield
	var pdir := OS.get_environment("LYRIAN_MINI_PACK")
	var pk := MiniAssembler.load_pack(pdir)
	MiniWorkshop.default_pack = pdir
	var rec := MiniAssembler.resolve(pk, {"v": 1, "body": "std_m", "parts": {"outfit": "outfit/rogue", "hand_r": "hand/staff"},
		"colours": {"cloth1": "#802020", "cloth2": "#d0a030", "metal": "#c9a646"}, "paint": "resin"})
	var saved := MiniParts.save_recipe(pk, pdir, rec, "host-keep-test")
	check(not saved.has("error"), "a parts mini was saved for the test")
	me.mini = str(saved.get("id", ""))
	parts_mini = true
	table.selected = ME
	table._rebuild_tokens()
	await _settle()
	var has_mini: bool = table.token_nodes.get(ME).get_node_or_null("Mini") != null
	print("MINIS: me has a mini: ", has_mini)
	sound("start")
	await _snap("0_start")

	# a move: the others keep their nodes
	var before := ids()
	await step(Vector2i(10, 11))
	table._rebuild_tokens()
	await _settle()
	sound("move")
	var after := ids()
	check(after[FOE] == before[FOE] and after[1] == before[1], "move: the tokens that did not change kept their nodes")
	await _snap("1_move")

	# an attack (the target loses HP), and a status: the target is knocked prone
	before = ids()
	var dmg := await hit(15)
	print("ATTACK damage ", dmg)
	foe.prone = true
	table._rebuild_tokens()
	await _settle()
	sound("attack")
	check(int(foe.hp) < int(foe.max_hp), "attack: the target lost HP (%d / %d)" % [int(foe.hp), int(foe.max_hp)])
	after = ids()
	check(after[1] == before[1], "attack: a bystander kept its node")
	var bar: Node3D = table.token_nodes[FOE].get_node("Face/HpBar")
	check(bar.scale.x < 0.999, "attack: the target's HP bar shows the loss (%.3f)" % bar.scale.x)
	table.selected = FOE
	table._rebuild_tokens()
	await _settle(0.5)
	sound("select")
	check(str(table.token_nodes[FOE].get_node("Label").text).contains("rone"), "the target's label names its state (%s)" % str(table.token_nodes[FOE].get_node("Label").text).replace("\n", " / "))
	await _snap("2_attack_prone_selected")

	# a token added, then one removed
	before = ids()
	var added: Dictionary = table.add_monster("acolyte")
	added.cell = [12, 10]
	table._rebuild_tokens()
	await _settle()
	sound("add")
	after = ids()
	check(after[ME] == before[ME], "add: the others kept their nodes")
	await _snap("3_added")
	table.state.remove_token(FOE2)
	table.selected = ME
	table._rebuild_tokens()
	await _settle()
	sound("remove")
	check(not table.token_nodes.has(FOE2), "remove: the removed token has no node")
	await _snap("4_removed")

	# the map: a prop placed, then a square painted (props kept), then the prop list changed
	var cat: Array = table.prop_catalog()
	check(not cat.is_empty(), "map: the prop catalogue has props (%d)" % cat.size())
	table.state.map.props.append({"id": str(cat[0].id), "x": 9, "y": 12, "size": 1})
	table.state.map.props.append({"id": str(cat[min(5, cat.size() - 1)].id), "x": 13, "y": 9, "size": 1})
	table._rebuild_map()
	await _settle(0.5)
	var props_a: Array = table.prop_nodes.map(func(pn): return (pn[0] as Node3D).get_instance_id())
	check(props_a.size() == table.state.map.props.size(), "map: one model per prop (%d)" % props_a.size())
	table.state.map.set_terrain(Vector2i(13, 13), BattleMap.T.WALL)
	table._rebuild_map()
	await _settle(0.5)
	var props_b: Array = table.prop_nodes.map(func(pn): return (pn[0] as Node3D).get_instance_id())
	check(props_b.size() == props_a.size(), "map: after painting a square, still one model per prop")
	check(props_b == props_a, "map: painting a square did not remake the prop models")
	var live_props := 0
	for n in table.props_root.get_children():
		if not n.is_queued_for_deletion():
			live_props += 1
	check(live_props == table.state.map.props.size(), "map: no prop model left over (%d)" % live_props)
	sound("map")
	await _snap("5_map_wall_prop")
	table.state.map.props.clear()
	table._rebuild_map()
	await _settle(0.5)
	live_props = 0
	for n in table.props_root.get_children():
		if not n.is_queued_for_deletion():
			live_props += 1
	check(live_props == 0 and table.prop_nodes.is_empty(), "map: a removed prop is gone (%d)" % live_props)
	await _snap("6_prop_removed")
	print("Host keep: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

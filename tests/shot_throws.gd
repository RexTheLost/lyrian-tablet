extends "res://tests/shot_projectiles.gd"
## PRIVATE TOOL (throws round, 2026-12-11; not the author's code). Mid-flight pictures of each throw kind on the real table:
## the knife and javelin point first, the axe end over end, the flask lobbed (20 ft) and tossed underhand (5 ft), the sling stone.
## usage (through check.py): shot_throws <pack_dir> <folder>


func run() -> void:
	var args := OS.get_cmdline_user_args()
	pdir = args[0]
	out = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1600, 900)
	pack = MiniAssembler.load_pack(pdir)
	MiniWorkshop.default_pack = pdir
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	base_mini()
	var far := [14, 10]
	var near5 := [11, 10]
	for j in [
			["t1-knife-point-first", "small-weapons--one-handed-", "thrown_light", "", 0.4, "flight", "side"], far,
			["t2-javelin-point-first", THROWN, "thrown_light", "", 0.4, "flight", "side"], far,
			["t3-axe-end-over-end-a", "axe--one-handed-", "thrown_light", "", 0.3, "flight", "side"], far,
			["t3-axe-end-over-end-b", "axe--one-handed-", "thrown_light", "", 0.6, "flight", "side"], far,
			["t4-flask-overhand-lob-20ft", "light-sword--one-handed-", "flask", "flame-oil-flask", 0.45, "flight", "side"], far,
			["t4u-flask-underhand-5ft", "light-sword--one-handed-", "flask", "flame-oil-flask", 0.4, "flight", "side"], near5,
			["t5-sling-stone", "shepherd-s-sling--one-handed-", "attack", "", 0.4, "flight", "side"], far,
			["t6-greataxe-two-hand-throw", "axe--two-handed-", "thrown_heavy", "", 0.4, "flight", "side"], far]:
		if j is Array and (j as Array).size() > 2:
			_job = j
			continue
		await one_at(_job, j)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


var _job := []


func one_at(j: Array, foe_cell: Array) -> void:
	var main: String = j[1]
	var how: String = j[2]
	var what: String = j[3]
	arm(main, {}, {"me": [10, 10], "foe": foe_cell}, [what] if how in ["spell", "area"] else [])
	if how == "flask":
		me.sheet.items[what] = 2
	rebuild()
	set_minis(true)
	me.mini = base_id
	foe.mini = "poly/adventurer_a"
	me.mana = 30
	me.ap = 8
	table.refresh_minis()
	table.shots_flown.clear()
	_hide_ui()
	_frame_camera()
	await create_timer(0.4).timeout
	dice.next_d20 = [15, 15, 15]
	if how == "flask":
		table._execute_ability(me, flask_card(what), [foe], 0)
	elif how == "spell":
		table._execute_ability(me, card(what), [foe], 0)
	elif how == "area":
		var cd := card(what)
		table.exec_area = {"area": table.abl().area_of(cd), "aim": Vector2i(14, 10)}
		table._execute_ability(me, cd, [foe], 0)
	else:
		table.attack(me, foe, how if how != "attack" else "light")
	if j.size() > 7:
		await create_timer(float(j[7])).timeout     # a frame of the throw itself, not the flight
	# wait for the moment wanted
	var t := 0.0
	while t < 3.0:
		await create_timer(0.005).timeout
		t += 0.005
		if table.shots_flown.is_empty():
			continue
		var rec: Dictionary = table.shots_flown[-1]
		if j[5] == "flight":
			if not is_instance_valid(rec.node):
				break
			var d: float = (rec.from as Vector3).distance_to(rec.to)
			var p: float = (rec.node as Node3D).global_position.distance_to(rec.from) / maxf(d, 0.01)
			if p >= float(j[4]):
				break
		else:
			var bursts: Array = table.map_root.find_children("Burst", "", true, false)
			if not bursts.is_empty():
				await create_timer(float(j[4])).timeout
				break
	Engine.time_scale = 0.0
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var ok: bool = not table.shots_flown.is_empty()
	check(ok, str(j[0]) + ": something flew")
	if ok:
		var rec: Dictionary = table.shots_flown[-1]
		var tok: Dictionary = table.state.token(int(me.id))
		print("GEAR ", j[0], " ", table._equip_of(tok), " tok-sheet=", (tok.get("sheet", {}) as Dictionary).get("equipped", "-"), " same=", is_same(tok, me), " char-items=", table.characters[int(me.id)].items)
		var mm: TokenMini = table.token_nodes.get(int(me.id)).get_node_or_null("Mini")
		print("SHOT ", j[0], " kind=", rec.kind, " hand=", rec.hand, " clip=", rec.clip, " from=", rec.from, " to=", rec.to,
			" now=", mm.anim.current_animation if mm and mm.anim else "-", " pos=", mm.anim.current_animation_position if mm and mm.anim and mm.anim.is_playing() else -1.0)
	var wide: Image = root.get_texture().get_image()
	# a close look at the moment (time stays frozen): the camera moves up to the object or the splash
	var look_at := Vector3.INF
	if ok:
		var rec2: Dictionary = table.shots_flown[-1]
		if j[5] == "flight" and is_instance_valid(rec2.node):
			look_at = (rec2.node as Node3D).global_position
			if str(rec2.kind) == "bullet":
				look_at = (rec2.from as Vector3).lerp(rec2.node.global_position, 0.5)
		else:
			var bs: Array = table.map_root.find_children("Burst", "", true, false)
			if not bs.is_empty():
				look_at = (bs[-1] as Node3D).global_position + Vector3.UP * 0.1
	if look_at != Vector3.INF:
		var cam: Camera3D = table.get_node("ShotCam")
		var near := 0.75 if j[5] == "flight" else 2.0
		cam.global_position = look_at + (Vector3(0.0, 0.25 * near, 1.25 * near) if str(j[6]) == "side" else Vector3(-0.25 * near, 0.3 * near, near))
		cam.look_at(look_at, Vector3.UP)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var close: Image = root.get_texture().get_image()
		wide.resize(560, 315)
		close.blit_rect(wide, Rect2i(0, 0, 560, 315), Vector2i(close.get_width() - 572, 12))
		close.save_png(out.path_join(str(j[0]) + ".png"))
	else:
		wide.save_png(out.path_join(str(j[0]) + ".png"))
	Engine.time_scale = 1.0
	await create_timer(1.4).timeout
	table.busy = false
	table.target_mode = ""



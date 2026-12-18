extends "res://tests/test_projectiles.gd"
## PRIVATE TOOL (equip on mini, priority 4, 2026-12-11; not the author's code). Pictures of the flying
## objects on the real table, frozen at the moment named (Engine.time_scale = 0 while the frame is taken).
## usage (through check.py, which draws off the screen): shot_projectiles <pack_dir> <folder for the pictures>

var out := ""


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
	var jobs := [
		["01-bow-arrow-midflight", BOW, "attack", "", 0.45, "flight"],
		["02-crossbow-bolt-midflight", XBOW, "attack", "", 0.45, "flight"],
		["03-musket-bullet-flash", MUSKET, "attack", "", 0.03, "flight"],
		["04-cannon-flash", CANNON, "attack", "", 0.03, "flight"],
		["05-thrown-dagger-midflight", THROWN, "thrown_light", "", 0.5, "flight"],
		["06-flask-flight-flame-oil", "", "flask", "flame-oil-flask", 0.5, "flight"],
		["07-splash-fire", "", "flask", "flame-oil-flask", 0.12, "burst"],
		["08-splash-ice", "", "flask", "ice-flask", 0.12, "burst"],
		["09-splash-acid", "", "flask", "corrosive-flask", 0.12, "burst"],
		["10-splash-smoke", "", "flask", "smoke-flask", 0.12, "burst"],
		["11-splash-water-balloon", "", "flask", "water-balloon", 0.12, "burst"],
		["12-splash-ink", "", "flask", "inky-oil-flask", 0.12, "burst"],
		["13-spell-fire-bolt", "", "spell", "corona-burst", 0.5, "flight"],
		["14-spell-ice-bolt", "", "spell", "icicle-nail", 0.5, "flight"],
		["15-area-burst-fireball", "", "area", "fireball", 0.14, "burst"],
	]
	for j in jobs:
		await one(j)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func one(j: Array) -> void:
	var main: String = j[1]
	var how: String = j[2]
	var what: String = j[3]
	arm(main, {}, {"me": [10, 10], "foe": [14, 10]}, [what] if how in ["spell", "area"] else [])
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
		print("SHOT ", j[0], " kind=", rec.kind, " hand=", rec.hand, " clip=", rec.clip, " from=", rec.from, " to=", rec.to)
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
		cam.global_position = look_at + Vector3(-0.25 * near, 0.3 * near, near)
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


func _hide_ui() -> void:
	for n in table.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	for n in table.get_children():
		if n is Control:
			(n as Control).visible = false
	if table.dice3d:
		table.dice3d.visible = false


## A side view of the line from the shooter (10,10) to the target (14,10), a little from above.
func _frame_camera() -> void:
	var a: Node3D = table.token_nodes.get(ME)
	var b: Node3D = table.token_nodes.get(FOE)
	if a == null or b == null:
		return
	var mid := (a.global_position + b.global_position) * 0.5 + Vector3.UP * 0.5
	var old: Node = table.get_node_or_null("ShotCam")
	if old:
		old.free()
	var cam := Camera3D.new()
	cam.name = "ShotCam"
	cam.fov = 50
	table.add_child(cam)
	cam.global_position = mid + Vector3(0.0, 1.3, 3.6)
	cam.look_at(mid, Vector3.UP)
	cam.current = true

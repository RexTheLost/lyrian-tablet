extends "res://tests/regress_hands.gd"
## PRIVATE BUILD, step 3 of the 0.28.17 port: one windowed look at the merged copy (equip on mini).
## usage (through check.py, which gives shot_* scripts a real window off the screen):
##   check.py feature <label> shot_step3_window <out_dir> --no-update-check
## The real table (the scripted one the hands suite uses, on the sample table combat-preview.json),
## a character token with a parts-built mini, then through the game's own calls:
##   equip a sword and a shield on the sheet, draw in a fight, attack, block;
##   heavy armour on a bull and a bear (the plate kit).
## Pictures come from the game's own viewport. Nothing online is pressed: no Play online, Quick Play,
## updater, key boxes, report send or picture-mini Make. The two base minis are saved as parts minis
## (as the equip suite does); the dressed copies are the feature's own hidden bakes.

const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")
const HEAVY := "armor--heavy-"

var out := ""
var pack := {}
var pdir := ""
var shots: Array = []
var bursts := 0        # picture bursts still running (the script waits for them before it moves on)


func _snap(name: String, focus: Node3D = null) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out.path_join(name + ".png")
	img.save_png(path)
	shots.append(path)
	var playing := ""
	if focus and is_instance_valid(focus):
		var tm = focus.get_node_or_null("Mini")
		if tm and tm.anim:
			playing = "%s @%.2f last=%s heldR=%s heldL=%s" % [tm.anim.current_animation, tm.anim.current_animation_position if tm.anim.current_animation != "" else -1.0, tm.last_clip, tm.held_showing("R"), tm.held_showing("L")]
	print("SHOT ", path.get_file(), "  ", playing)
	if name.begins_with("4_draw_100") or name.begins_with("3_equipped"):
		var tm2 = focus.get_node_or_null("Mini") if focus and is_instance_valid(focus) else null
		if tm2 and tm2.model:
			for mi in tm2.model.find_children("*", "MeshInstance3D", true, false):
				var mats := []
				if mi.mesh:
					for si in mi.mesh.get_surface_count():
						var mt = mi.mesh.surface_get_material(si)
						mats.append(str(mt.resource_name) if mt else "-")
				var ov = mi.material_override
				print("  MESH ", mi.get_path(), " vis=", mi.is_visible_in_tree(), " surf=", mats, " override=", ov.resource_name if ov else "-", " sk=", mi.skeleton)
	if focus and is_instance_valid(focus) and table.cam:
		# a close crop around the mini from the next frame, with the other tokens hidden for it only
		# (the camera has to stand on the target's side to see the front of a mini that faces it)
		var others := []
		for id in table.token_nodes:
			var o: Node3D = table.token_nodes[id]
			if is_instance_valid(o) and o != focus and o.visible:
				o.visible = false
				others.append(o)
		await RenderingServer.frame_post_draw
		img = root.get_texture().get_image()
		for o in others:
			if is_instance_valid(o):
				o.visible = true
		if not is_instance_valid(focus):
			print("NOTE: no close crop for ", name, " (the token was remade)")
			return
		var c: Vector2 = table.cam.unproject_position(focus.global_position + Vector3(0, 0.55, 0))
		var s := mini(img.get_height(), 720)
		var x := clampi(int(c.x) - s / 2, 0, img.get_width() - s)
		var y := clampi(int(c.y) - s / 2, 0, img.get_height() - s)
		var crop := img.get_region(Rect2i(x, y, s, s))
		var cp := out.path_join(name + "_close.png")
		crop.save_png(cp)
		shots.append(cp)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Point the table's own camera at a token: `yaw` round the token, low pitch, narrow lens.
func _look_at(id: int, yaw := 0.8, pitch := 0.32, fov := 16.0) -> void:
	var n: Node3D = table.token_nodes.get(id)
	if n == null:
		return
	table.cam_pivot.position = n.position
	table.yaw = yaw
	table.pitch = pitch
	table.dist = 9.0
	table._update_camera()
	table.cam.fov = fov


func node() -> Node3D:
	return table.token_nodes.get(ME)


func look() -> Dictionary:
	var base_id := str(me.mini)
	var id: String = table._dressed_mini(me, base_id)
	return UserMinis.meta(UserMinis.hash_of(id)).get("recipe", {}).get("parts", {})


func clip_of(role: String) -> String:
	var m = node().get_node_or_null("Mini") if node() else null
	return str(m.clips.get(role, "")) if m else "(no mini)"


## Pictures while a move plays: wait until the table has asked a mini for `role`, then shoot at the times given.
func _during(role: String, who: int, name: String, times: Array, start_count: int) -> void:
	bursts += 1
	await _during_inner(role, who, name, times, start_count)
	bursts -= 1


## Prints every change of the clip a token's mini plays, with the time, for `sec` seconds (a log for the pictures).
func _watch(who: int, sec: float, tag: String) -> void:
	var t0 := Time.get_ticks_msec()
	var last := "?"
	var t_prev := 0
	while Time.get_ticks_msec() - t0 < int(sec * 1000):
		var n: Node3D = table.token_nodes.get(who)
		var tm = n.get_node_or_null("Mini") if n and is_instance_valid(n) else null
		var now := "%s (node %s)" % [tm.anim.current_animation if tm and tm.anim else "-", n.get_instance_id() if n else 0]
		var gap := Time.get_ticks_msec() - t_prev if t_prev > 0 else 0
		t_prev = Time.get_ticks_msec()
		if gap > 60:
			print("WATCH %s +%dms long frame %d ms" % [tag, Time.get_ticks_msec() - t0, gap])
		if now != last:
			print("WATCH %s +%dms %s played=%d" % [tag, Time.get_ticks_msec() - t0, now, (table.played as Array).size()])
			last = now
		await process_frame


func _bursts_done() -> void:
	for i in 1200:
		if bursts == 0:
			return
		await process_frame


func _during_inner(role: String, who: int, name: String, times: Array, start_count: int) -> void:
	for i in 240:
		if (table.played as Array).slice(start_count).any(func(p): return int(p.id) == who and ((p.roles as Array).has(role) or str(p.fallback) == role)):
			break
		await process_frame
	var t0 := 0.0
	for t in times:
		await _wait(float(t) - t0)
		t0 = float(t)
		await _snap("%s_%03dms" % [name, int(float(t) * 1000)], table.token_nodes.get(who))


func save_parts_mini(body: String, outfit: String, name: String) -> String:
	var colours := {"cloth1": "#7a2a2a", "cloth2": "#c9a646", "cloth3": "#e0d8c0", "leather": "#5a3a22", "hair": "#3a2a1a", "iris": "#3b6ea5"}
	var recipe := MiniAssembler.resolve(pack, {"v": 1, "body": body, "parts": {"outfit": outfit}, "colours": colours, "paint": "defaults", "name": name})
	var saved := MiniParts.save_recipe(pack, pdir, recipe, name)
	check(not saved.has("error") and bool(saved.get("skinned", false)), "a parts mini saved, rigged: %s (%s)" % [name, body])
	return str(saved.get("id", ""))


func run() -> void:
	create_timer(600.0).timeout.connect(func():
		print("FAIL: timed out")
		print("STEP3 WINDOW: %d passed, %d failed" % [passed, failed + 1])
		quit(1))
	var args := OS.get_cmdline_user_args()
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	check(args.has("--no-update-check"), "started with --no-update-check")
	var session = root.get_node_or_null("Session")
	check(session != null and session.settings.get("auto_update", true) == false, "settings.json has auto_update false")
	pdir = OS.get_environment("LYRIAN_MINI_PACK")
	check(pdir.ends_with("parts-pack-main-round21"), "the live pack is round21: " + pdir)
	pack = MiniAssembler.load_pack(pdir)
	MiniWorkshop.default_pack = pdir
	rd = RulesData.open()
	check(DisplayServer.get_name() != "headless", "a real window (" + DisplayServer.get_name() + ")")

	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	check(table.minis_on(), "minis are shown on the table")

	# ---- 1. a parts-built character token on the sample table, nothing equipped
	var fem := save_parts_mini("std_f", "outfit/fighter", "step3-window-std_f")
	gear("", [], {}, {"foe": [11, 11]})
	table.state.combat.active = false
	me.mini = fem
	table.refresh_minis()
	await _frames(20)
	_look_at(ME, 2.4, 0.95, 40.0)
	await _frames(30)
	await _snap("1_sample_table_parts_token")
	_look_at(ME)
	await _frames(30)
	await _snap("2_parts_token_as_built", node())

	# ---- 2. equip a sword and a shield through the sheet (as the inventory panel does), out of a fight
	var sheet: Dictionary = table.sheet_of(me).duplicate(true)
	sheet.equipped = {"main": SWORD, "off": "", "shield": SHIELD, "armor": ""}
	sheet.items = {SWORD: 1, SHIELD: 1}
	if sheet.get("creation") is Dictionary and (sheet.creation as Dictionary).has("equipped"):
		sheet.creation.equipped = sheet.equipped
	table.store_sheet(me, sheet)
	await _frames(30)
	_look_at(ME)
	check([look().get("hand_r"), look().get("hand_l")] == ["hand/sword_light", "hand/shield"], "equipped: sword in the right hand, shield in the left (%s)" % [look()])
	await _wait(0.6)
	await _snap("3_equipped_sword_shield_idle", node())

	# ---- 3. in a fight: sheathe, then draw (the table plays the draw move)
	table.state.combat.active = true
	me.ap = 9
	await want("", "")
	await _frames(20)
	check(not look().has("hand_r"), "sheathed: the sword is away")
	me.ap = 9
	_look_at(ME, 1.7)
	await _frames(5)
	var n0: int = (table.played as Array).size()
	_during("draw", ME, "4_draw", [0.02, 0.05, 0.08, 0.11, 0.14, 0.17, 0.20, 0.25, 0.30] if args.has("--draw-probe") else [0.10, 0.30, 0.50, 0.75, 1.10], n0)
	await want(SWORD, SHIELD)
	await _wait(1.4)
	await _bursts_done()
	check([look().get("hand_r"), look().get("hand_l")] == ["hand/sword_light", "hand/shield"], "drawn: the sword and the shield are in hand again (%s)" % [look()])
	check((table.played as Array).slice(n0).any(func(p): return int(p.id) == ME and (p.roles as Array).has("draw")), "the table asked the mini for its draw move")
	print("draw clip: ", clip_of("draw"), "  idle: ", clip_of("idle"), "  attack: ", clip_of("attack"), "  block: ", clip_of("block"))

	# ---- 4. attack the target (a real attack through the rules), seen from two sides
	# (the mini turns to face the target at (11,11): yaw 0.8 would look straight at its front, which hides a blade
	# pointing forward, so the camera stands 50 degrees off its front, once on each side)
	var hp0 := int(foe.hp)
	for view in [["a", 1.7], ["b", -0.1]]:
		me.ap = 9
		_look_at(ME, float(view[1]))
		await _frames(5)
		n0 = (table.played as Array).size()
		dice.next_d20 = [16]
		_during("attack", ME, "5_attack_" + str(view[0]), [0.10, 0.25, 0.40, 0.55, 0.75], n0)
		await table.attack(me, foe, "light")
		await _wait(1.4)
		await _bursts_done()
		check((table.played as Array).slice(n0).any(func(p): return int(p.id) == ME), "the attack played on the mini (view %s)" % view[0])
	print("attack done: target hp %d -> %d" % [hp0, int(foe.hp)])

	# ---- 5. the target attacks; the token blocks with its shield (the player picks Block), from two sides
	table.manual = [ME]
	table.answers = {"%s is attacked" % me.name: "block"}
	var blocks := 0
	for view in [["a", 1.7], ["b", -0.1]]:
		_look_at(ME, float(view[1]))
		await _frames(5)
		n0 = (table.played as Array).size()
		dice.next_d20 = [14]
		_during("block", ME, "6_block_" + str(view[0]), [0.10, 0.30, 0.50, 0.80], n0)
		var me_hp := int(me.hp)
		foe.ap = 9
		await table.attack(foe, me, "light")
		await _wait(1.2)
		await _bursts_done()
		if (table.played as Array).slice(n0).any(func(p): return int(p.id) == ME and (p.roles as Array).has("block")):
			blocks += 1
		print("block %s: hp %d -> %d" % [view[0], me_hp, int(me.hp)])
	var reax := (table.rolls as Array).filter(func(r): return int(r.att) == FOE).map(func(r): return str(r.reaction))
	print("block: reactions %s, asked %s" % [reax, table.asked])
	check(blocks == 2, "the player blocked both attacks, and the table played the block on the mini (%d of 2)" % blocks)
	check(clip_of("block").contains("Block_Shield"), "the mini blocks with the shield clip: " + clip_of("block"))
	table.manual = []

	# ---- 6. heavy armour on the bulky bodies: bull and bear (the plate kit), plus heavy_f
	for b in [["heavy_bull_m", "outfit/martial"], ["heavy_bear_m", "outfit/martial"], ["heavy_f", "outfit/fighter"]]:
		var bid := save_parts_mini(str(b[0]), str(b[1]), "step3-window-" + str(b[0]))
		gear("heavy-blade--two-handed-", [], {"armor": HEAVY}, {"foe": [11, 11]})
		table.state.combat.active = false
		me.mini = bid
		table.refresh_minis()
		await _frames(30)
		check(look().get("outfit") == "outfit/armour_plate", "heavy armour on %s shows the plate kit (%s)" % [b[0], look().get("outfit")])
		_look_at(ME)
		await _wait(0.6)
		await _snap("7_%s_heavy_armour_idle" % b[0], node())
		_look_at(ME, -0.9)
		await _frames(10)
		await _snap("7_%s_heavy_armour_idle_other_side" % b[0], node())
		table.state.combat.active = true
		for view in [["a", 1.7], ["b", -0.1]]:
			_look_at(ME, float(view[1]))
			await _frames(5)
			me.ap = 9
			n0 = (table.played as Array).size()
			dice.next_d20 = [16]
			_during("attack", ME, "8_%s_heavy_armour_attack_%s" % [b[0], view[0]], [0.20, 0.45, 0.70, 0.95], n0)
			await table.attack(me, foe, "light")
			await _wait(1.4)
			await _bursts_done()
	print("pictures: ", shots.size())
	print("STEP3 WINDOW: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

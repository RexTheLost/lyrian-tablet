extends "res://tests/regress_hands.gd"
## PRIVATE BUILD 2026-12-17 (the builder's Colour tab; Claude Opus). A mini coloured in the builder's
## Colour tab, saved with its Save, stood on the real table (the scripted table the hands suite uses):
## plain, then with a sword and a shield equipped through the sheet (the table bakes the dressed view).
## usage: check.py feature <label> shot_colour_table <out_dir> --no-update-check
## Nothing online is pressed.

var out := ""
var pack := {}
var pdir := ""


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _look(yaw := 0.8, pitch := 0.32, fov := 16.0) -> void:
	var n: Node3D = table.token_nodes.get(ME)
	table.cam_pivot.position = n.position + Vector3(0, 0.5, 0)      # the figure in the middle of the picture
	table.yaw = yaw
	table.pitch = pitch
	table.dist = 9.0
	table._update_camera()
	table.cam.fov = fov


func _snap(name: String, close := false) -> void:
	var others := []
	if close:
		# the other tokens hidden for this picture only, and a square crop round our mini
		for id in table.token_nodes:
			var o: Node3D = table.token_nodes[id]
			if is_instance_valid(o) and id != ME and o.visible:
				o.visible = false
				others.append(o)
		await _frames(2)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	for o in others:
		o.visible = true
	if close:
		var n: Node3D = table.token_nodes.get(ME)
		var c: Vector2 = table.cam.unproject_position(n.global_position + Vector3(0, 0.5, 0))
		var sz := mini(img.get_height() - 200, 700)
		var x := clampi(int(c.x) - sz / 2, 0, img.get_width() - sz)
		var y := clampi(int(c.y) - sz / 2, 100, img.get_height() - sz)      # (below the table's top bar)
		img = img.get_region(Rect2i(x, y, sz, sz))
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name)


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	var args := OS.get_cmdline_user_args()
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	check(args.has("--no-update-check"), "started with --no-update-check")
	pdir = OS.get_environment("LYRIAN_MINI_PACK")
	pack = MiniAssembler.load_pack(pdir)
	MiniWorkshop.default_pack = pdir
	rd = RulesData.open()
	check(DisplayServer.get_name() != "headless", "a real window")
	# the mini, made the way a player makes it: the builder, the Colour tab, Save
	var host := Control.new()
	host.theme = UiTheme.parchment(18)
	root.add_child(host)
	var w := MiniWorkshop.new({}, pdir)
	host.add_child(w)
	await _frames(2)
	for pick in [["outfit", "outfit/fighter"], ["hair", "hair/hair-ponytail"], ["cloak", "cloak/cloak-hooded"]]:
		w.slot = pick[0]
		w._pick(pick[1])
	w.show_tab(true)
	(w.colour_panel.find_child("Set_EmberGuard", true, false) as Button).pressed.emit()
	MiniColours.set_area(w.recipe, "hair", "#d8c07a")
	MiniColours.set_area(w.recipe, "cloth1", "#2c4a8a", "cloak")
	w.colours_changed()
	w.title = "test-colour-table"
	var id := w._save(false)
	check(id.begins_with("user:"), "saved through the builder")
	host.queue_free()

	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	gear("", [], {}, {"foe": [11, 11]})
	table.state.combat.active = false
	me.mini = id
	table.refresh_minis()
	await _frames(20)
	_look(2.4, 0.95, 40.0)
	await _frames(30)
	await _snap("11a_table_coloured_mini_wide")
	_look(0.8, 0.42, 14.0)
	await _frames(30)
	await _snap("11b_table_coloured_mini_plain", true)
	var sheet: Dictionary = table.sheet_of(me).duplicate(true)
	sheet.equipped = {"main": SWORD, "off": "", "shield": SHIELD, "armor": ""}
	sheet.items = {SWORD: 1, SHIELD: 1}
	if sheet.get("creation") is Dictionary and (sheet.creation as Dictionary).has("equipped"):
		sheet.creation.equipped = sheet.equipped
	table.store_sheet(me, sheet)
	await _frames(30)
	_look()
	var dressed: String = table._dressed_mini(me, id)
	check(dressed != id, "the table shows a dressed view")
	var dm := UserMinis.meta(UserMinis.hash_of(dressed))
	var base := UserMinis.meta(UserMinis.hash_of(id))
	check(JSON.stringify(dm.get("recipe", {}).get("colours")) == JSON.stringify(base.get("recipe", {}).get("colours")), "the dressed view keeps every chosen colour")
	_look(0.8, 0.42, 14.0)
	await _frames(30)
	await _snap("11c_table_coloured_mini_sword_and_shield", true)
	_look(-0.4, 0.42, 14.0)
	await _frames(20)
	await _snap("11d_table_coloured_mini_sword_and_shield_other_side", true)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

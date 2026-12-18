extends "res://tests/regress_weapon_groups.gd"
## PRIVATE TOOL 2026-12-13 (table fixes): before / after pictures of fixes 1-3 and 6, on the real
## (scripted) table. Run the same script on the old copy and on the fixed one.
## usage (through check.py, which gives shot_* scripts a real window off the screen):
##   check.py <project> <label> shot_table_fixes <out_dir> --no-update-check
## Nothing online is pressed: no Play online, Quick Play, updater, key boxes, report send or
## picture-mini Make. Nothing is saved but one scratch table file in the run's own user folder.

const SWORD := "light-sword--one-handed-"
const AXE := "axe--one-handed-"

var out := ""


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	if not args.has("--no-update-check"):
		print("FAIL: start it with --no-update-check")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1600, 900)
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	# 1. turn bar: a fight, then a table with no fight, then another saved fight
	table.apply_state_dict(fight_table(true, "First"))
	table._refresh_turn_strip()
	look(Vector2(10.5, 12.0), 22.0)
	await shot("1a-turn-bar-first-fight")
	var calm := OS.get_user_data_dir().path_join("table-fixes-calm.json")
	var f := FileAccess.open(calm, FileAccess.WRITE)
	f.store_string(JSON.stringify(fight_table(false, "Calm")))
	f.close()
	table.load_table(calm)
	await shot("1b-turn-bar-after-loading-a-table-with-no-fight")
	table.apply_state_dict(fight_table(true, "Second"))
	await shot("1c-turn-bar-after-loading-another-fight")
	# 2. an area ability's top line (Purification Circle, as in the night review)
	arm(SWORD, {}, {"pal": [14, 9], "foe": [15, 11]}, ["purification-circle"])
	rebuild()
	table._rebuild_tokens()
	table._select(ME)
	look(Vector2(13.5, 10.5), 17.0)
	await table._use_ability(ME, card("purification-circle"))
	table.hover_cell = Vector2i(14, 10)
	table._show_hover()
	await shot("2-area-ability-top-line", "top")
	table._cancel_target()
	# 3. the weapon property line on the attack card
	arm(AXE)
	rebuild()
	table._rebuild_tokens()
	table._select(ME)
	table._show_info()
	look(Vector2(10.5, 10.5), 12.0)
	await shot("3-weapon-property-line", "Attacks")
	# 6. the sample table with the Arachne minis, freshly opened
	table.queue_free()
	await process_frame
	table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	table.load_table("res://saves/tables/miniature-fitting-room-r17b.json")
	for i in 3:
		await process_frame
	for b in table.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == "Close":
			b.pressed.emit()
			break
	look(Vector2(6.4, 4.9), 13.6, 0.15, 0.54)
	await shot("6a-arachne-sample-table")
	look(Vector2(6.3, 4.8), 8.5, 0.35, 0.8)
	await shot("6b-arachne-close")
	var sizes := []
	for t in table.state.tokens:
		sizes.append("%s: %s" % [t.name, t.size])
	print("sizes: ", "; ".join(sizes))
	print("PICTURES DONE")
	quit(0)


func fight_table(fight: bool, rename: String) -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	for t in d.tokens:
		t.erase("character")
		t.name = "%s %s" % [rename, t.name]
	if fight:
		d.combat = {"active": true, "phase": "turns", "mode": "combat", "round": 2,
			"order": d.tokens.map(func(t): return int(t.id)), "turn": 0, "concluded": []}
	else:
		d.combat = {}
	return d


func rebuild() -> void:
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))


func look(at: Vector2, dist: float, yaw := -0.5, pitch := 0.95) -> void:
	table.cam_pivot.position = Vector3(at.x, 0.1, at.y)
	table.yaw = yaw
	table.pitch = pitch
	table.dist = dist
	table._update_camera()


## `heading`: scroll the side panel so this heading is at the top.
func shot(file: String, heading := "") -> void:
	for i in 6:
		await process_frame
	if heading == "top":
		var top: Node = table.info_box.get_parent()
		while top and not top is ScrollContainer:
			top = top.get_parent()
		(top as ScrollContainer).scroll_vertical = 0
	elif heading != "":
		for n in table.info_box.get_children():
			if n is Label and (n as Label).text == heading or n is RichTextLabel and (n as RichTextLabel).get_parsed_text() == heading:
				var up: Node = table.info_box.get_parent()
				while up and not up is ScrollContainer:
					up = up.get_parent()
				if up:
					(up as ScrollContainer).scroll_vertical = int(n.position.y)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(file + ".png"))
	print("shot ", file)

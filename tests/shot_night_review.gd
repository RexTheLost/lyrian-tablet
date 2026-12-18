extends "res://tests/regress_weapon_groups.gd"
## PRIVATE TOOL (not the author's code). Pictures of the newest table boxes and the re-made sample minis,
## on the real table at its normal window size and at a small laptop size.
## usage (through check.py, which draws off the screen): shot_night_review <folder for the pictures>

const LONG := "longsword--one-handed-two-handed-"
const SWORD := "light-sword--one-handed-"
const AXE := "axe--one-handed-"
const GREAT := "heavy-blade--two-handed-"

var out := ""


func run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1600, 900)
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for small in [false, true]:
		var tag := "-small" if small else ""
		root.size = Vector2i(1280, 720) if small else Vector2i(1600, 900)
		hold(SWORD, [AXE, GREAT])
		look(Vector2(10.5, 10.5), 12.0)
		await shot("01-in-hand-box" + tag, "In hand")
		table._hands_dialog(me)
		await shot("02-swap-dialog" + tag)
		var picks: Array = table.modal.find_children("*", "OptionButton", true, false)
		for i in picks[0].item_count:
			if str(picks[0].get_item_metadata(i)) == GREAT:
				picks[0].select(i)
				picks[0].item_selected.emit(i)
		await shot("03-swap-dialog-great-sword" + tag)
		table._close_modal()
		await table._hands_act(me, {"drop": SWORD})
		await shot("04-in-hand-after-a-drop" + tag, "In hand")
		hold(AXE)
		await shot("05-attack-card-weapon-property" + tag, "Attacks")
		hold(LONG)
		await shot("06-longsword-grip-button" + tag, "Attacks")
	root.size = Vector2i(1600, 900)
	arm(SWORD, {}, {"pal": [14, 9], "foe": [15, 11]}, ["purification-circle"])
	rebuild()
	table._rebuild_tokens()
	table._select(ME)
	look(Vector2(13.5, 10.5), 17.0)
	table._use_ability(ME, card("purification-circle"))
	table.hover_cell = Vector2i(14, 10)
	table._show_hover()
	await shot("07-purification-circle-aiming", "top")
	await table._target_click(Vector2i(14, 10))
	await shot("08-purification-circle-placed", "top")
	table._cancel_target()
	table.queue_free()      # (a fresh table, as after starting the game)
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
	await shot("09-samples-whole-table")
	for role in ["", "attack", "down"]:
		for t in table.state.tokens:
			var mini: TokenMini = table.token_nodes[int(t.id)].get_node("Mini")
			if role == "attack":
				mini.attack()
			elif role == "down":
				mini.set_down(true)
			if role != "":
				mini.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
				mini.anim.advance(0.15)      # (past the blend from the pose before)
				mini.anim.seek(mini.anim.current_animation_length * (0.45 if role == "attack" else 0.98), true)
		var say := "" if role == "" else "-attacking" if role == "attack" else "-down"
		for s in [["10-arachne-women", Vector2(6.3, 2.8), 5.6], ["11-arachne-men", Vector2(6.3, 6.8), 5.6], ["12-lizard", Vector2(10.5, 2.5), 4.0]]:
			look(s[1], s[2], 0.35, 0.5)
			await shot(s[0] + say)
	print("PICTURES DONE")
	quit(0)


func rebuild() -> void:
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))


func hold(main: String, carry := []) -> void:
	arm(main)
	for id in carry:
		me.sheet.items[id] = int(me.sheet.items.get(id, 0)) + 1
	rebuild()
	table._rebuild_tokens()
	table._select(ME)
	table._show_info()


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

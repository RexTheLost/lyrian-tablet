extends SceneTree
## Offline regression checks on a private project copy. Pass a disposable output folder after --.
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		print("FAIL ", label)

func write_json(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var work := OS.get_cmdline_user_args()
	if work.is_empty():
		push_error("Pass a disposable output directory after --")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(work[0])
	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	var builder := CharacterBuilder.new(table.rd)
	builder.set_race("human")
	builder.name = "Table regression"
	builder.main = {"power": 5, "focus": 4, "agility": 5, "toughness": 4}
	var pc_path := work[0].path_join("creation.json")
	var table_file := work[0].path_join("original.json")
	write_json(pc_path, {"creation": builder.to_dict()})
	var pc: Dictionary = table.add_character_file(pc_path)
	check(pc.get("name") == builder.name, "adding a creation-only sheet builds the character")
	var original_hp: int = table.characters[int(pc.id)].max_hp()
	table.gm.rested_recently = true
	table.save_table(table_file)
	table.gm.rested_recently = false
	table.load_table(table_file)
	check(table.characters[int(pc.id)].name == builder.name and table.characters[int(pc.id)].max_hp() == original_hp, "creation-only sheet rebuilds after saving and opening the table")
	check(table.gm.rested_recently, "opening a saved table restores its GM Rest reminder")
	var legacy: Dictionary = table.state.to_dict()
	legacy.erase("rested_recently")
	table.gm.rested_recently = true
	table.apply_state_dict(legacy)
	check(not table.gm.rested_recently, "an old table starts without the previous table's Rest reminder")
	DirAccess.remove_absolute(pc_path)
	table.load_table(table_file)
	check(table.characters[int(pc.id)].name == builder.name, "a moved file still falls back to its embedded sheet")

	var editor: MapEditor = table.editor
	var map_title := "regression-map-" + str(OS.get_process_id())
	table.state.bg_rect = [2.5, 4.0, 7.0, 8.0]
	var lib_file := editor.save_map(map_title)
	table.state.bg_rect = [9, 9, 9, 9]
	editor.load_map(lib_file)
	check(table.state.bg_rect == [2.5, 4.0, 7.0, 8.0], "a library map restores its own picture rectangle")
	check(table.table_path == "" and table.table_path_for(map_title) != table_file, "library map detaches from prior saved table")
	var old_map := work[0].path_join("legacy-map.json")
	write_json(old_map, table.state.map.to_dict())
	editor.load_map(old_map)
	check(table.state.bg_rect.is_empty(), "old library maps use the full map instead of the last picture rectangle")
	DirAccess.remove_absolute(lib_file)

	table.table_path = table_file
	table.state.map = BattleMap.new(18, 18)
	var old_cell := [16, 16]
	var heights := {"16,16": 10}
	var placed := [{"name": "Raised earth", "cells": [[16, 16, 0]], "owner": -1}]
	table.state.token(int(pc.id)).cell = old_cell.duplicate()
	table.state.heights = heights.duplicate()
	table.state.placed = placed.duplicate(true)
	editor.gen_size = Vector2i(10, 10)
	editor.generate(121)
	check(table.table_path == "", "saving a random preview cannot overwrite the original table")
	check(table.state.token(int(pc.id)).cell != old_cell, "a smaller random map moves a token inside the preview")
	editor.cancel_generated()
	check(table.table_path == table_file, "cancelling the random preview keeps the original save link")
	check(table.state.heights == heights and table.state.placed == placed and table.state.token(int(pc.id)).cell == old_cell, "cancel restores elevation, placed terrain and token positions")
	editor.generate(121)
	var preview_cell: Array = table.state.token(int(pc.id)).cell.duplicate()
	editor.keep_generated()
	check(table.table_path == "", "keeping a random map starts a new table file")
	check(editor.undo() and table.table_path == table_file and table.state.heights == heights and table.state.placed == placed and table.state.token(int(pc.id)).cell == old_cell, "undo restores the linked table and its contents together")
	check(editor.redo() and table.table_path == "" and table.state.heights.is_empty() and table.state.placed.is_empty() and table.state.token(int(pc.id)).cell == preview_cell, "redo restores the generated map and its token positions")
	table.table_path = ""
	check(table.table_path_for("CON").get_file().get_slice(".", 0).to_upper() != "CON", "reserved map name yields a usable table filename")
	check(table.table_path_for("").get_file() != ".json", "an unnamed map gets a readable table filename")

	pc = table.state.token(int(pc.id))
	table.auto_party = false
	table.auto_enemies = false
	var cmb: Combat = table.cmb()
	pc.conditions = {}
	table._adapt(pc)
	table.choice_made.emit("power")
	table.choice_made.emit("agility")
	check(cmb.cond_value(pc, "power_up") == -2 and cmb.cond_value(pc, "agility_up") == 2, "Adapt initially shifts two points")
	table._adapt(pc)
	table.choice_made.emit("agility")
	table.choice_made.emit("power")
	check(cmb.cond_value(pc, "power_up") == 0 and cmb.cond_value(pc, "agility_up") == 0, "reversing Adapt restores both starting stats")

	var first: Dictionary = table.add_monster("acolyte")
	var second: Dictionary = table.add_monster("acolyte")
	var abilities := Abilities.new(cmb)
	for mark in ["vital_flurry", "chase"]:
		abilities.apply_effects(pc, second, [{"mark_self": mark}])
		abilities.apply_effects(pc, first, [{"mark_self": mark}])
		check(cmb.cond_value(pc, mark) == int(first.id), "%s stores the most recent target even when its ID is smaller" % mark)
	cmb.add_condition(pc, "burning", 2)
	pc.conditions.burning.keep = true
	cmb.add_condition(pc, "burning", 4, cmb.until_end_of_next(int(pc.id)))
	check(cmb.cond_value(pc, "burning") == 4 and pc.conditions.burning.get("keep", false) and pc.conditions.burning.until.is_empty(), "stronger Burning respects the GM's until-removed duration")
	cmb.add_condition(pc, "burning", 1)
	check(cmb.cond_value(pc, "burning") == 4, "ordinary weaker Burning still cannot replace stronger Burning")
	pc.rp = 2
	pc.defend = true
	pc.conditions.all_out = {"value": 0}
	check(not cmb.burn_block_option(pc).ok, "zero Block is not offered for Burning")
	pc.conditions.erase("all_out")
	pc.conditions.block_up = {"value": 5}
	pc.conditions.stun = {"value": 0}
	check(not cmb.burn_block_option(pc).ok, "stun prevents even a free Defend Block")
	pc.conditions.erase("stun")
	check(cmb.burn_block_option(pc).ok and cmb.burn_block_option(pc).rp == 0, "a conscious defender can still Block Burning at no RP cost")
	pc.erase("defend")
	check(cmb.burn_block_option(pc).ok and cmb.burn_block_option(pc).rp == 1, "a regular Block against Burning still costs one RP")
	print("TABLE REGRESSION: ", passed, " passed, ", failed, " failed.")
	quit(1 if failed else 0)

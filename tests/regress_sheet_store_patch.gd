extends SceneTree
## The GM Rest action updates the same sheet on the table, on disk and inside a table save.
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL ", label)

func write_json(path: String, value: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(value))
	f.close()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(2)
		return
	var work := args[0].path_join("sheet-store")
	DirAccess.make_dir_recursive_absolute(work)
	var file := work.path_join("creation-only.json")
	var scene_file := work.path_join("rested-table.json")
	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	var b := CharacterBuilder.new(table.rd)
	b.name = "Resting Traveller"
	b.set_race("human")
	b.set_class_steps("fighter", 1)
	b.main = {"power": 5, "focus": 4, "agility": 3, "toughness": 6}
	var fixture := {"creation": b.to_dict(), "materials": {"Food": 90}, "extra_fixture_field": "survives"}
	write_json(file, fixture)
	var pc: Dictionary = table.add_character_file(file)
	var id := int(pc.id)
	var hp: int = table.characters[id].max_hp()
	var known: Array = table.characters[id].abilities.duplicate()
	check(known.size() > 0 and table.characters[id].name == b.name, "creation-only sheet first opens with class abilities")
	var sheet: Dictionary = table.sheet_of(pc)
	check(sheet.get("name") == b.name and sheet.get("abilities", []) == known, "campaign actions read the playable character sheet")
	table.gm.rest_plan[id] = {"action": "none", "food": "40 food units"}
	table.gm._do_rest()
	var after: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	check(table.characters[id].name == b.name and table.characters[id].max_hp() == hp and table.characters[id].abilities == known, "GM Rest preserves the playable character immediately")
	check(after.get("name") == b.name and after.get("abilities", []) == known, "the written character file contains the derived playable sheet")
	check(int(after.materials.Food) == 50 and after.get("extra_fixture_field") == "survives", "GM Rest consumes 40 food and preserves campaign extras")
	table.save_table(scene_file)
	DirAccess.remove_absolute(file)
	table.load_table(scene_file)
	pc = table.state.token(id)
	check(table.characters[id].name == b.name and int(table.sheet_of(pc).materials.Food) == 50, "a reopened table without the external file retains the character and food")
	pc.sheet = fixture.duplicate(true)
	check(table.sheet_of(pc).get("name") == b.name, "a legacy creation-only embedded sheet also builds on read")
	table.store_sheet(pc, fixture.duplicate(true))
	check(table.characters[id].name == b.name and pc.sheet.get("abilities") == known, "direct creation-only store normalizes the embedded sheet")
	var previous: Dictionary = pc.sheet.duplicate(true)
	table.store_sheet(pc, {})
	check(table.characters[id].name == b.name and pc.sheet == previous, "an empty store cannot erase a valid token")
	print("SHEET STORE: ", passed, " passed, ", failed, " failed.")
	quit(1 if failed else 0)

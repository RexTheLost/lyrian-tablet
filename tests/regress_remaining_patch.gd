extends SceneTree
## Isolated, offline Creator and table regressions. Pass a disposable output directory after --.
var passed := 0
var failed := 0

class ImageErrors extends Logger:
	var count := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, _error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		count += 1

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		print("FAIL ", label)

func write_text(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()

func press(panel: Control, label: String) -> void:
	for item in panel.find_children("*", "Button", true, false):
		if (item as Button).text == label:
			(item as Button).pressed.emit()
			return
	check(false, "button present: " + label)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(2)
		return
	var work := args[0]
	DirAccess.make_dir_recursive_absolute(work)
	var tag := str(OS.get_process_id())
	var creator = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(creator)
	await process_frame
	var veteran := "Test Veteran " + tag
	var original: String = creator.save_path_for(veteran)
	creator.b.name = veteran
	creator.b.awards = {"exp": 160, "ip": 1, "clim": 60, "items": {}}
	creator.keep = {"injuries": ["Leg Injury"], "materials": {"Iron": 12}, "crafted": [{"name": "Test potion"}]}
	creator._save()
	var old_data := FileAccess.get_file_as_string(original)
	creator.load_file(original)
	creator.make_random("fighter", "human", 4242)
	check(creator.file_path.is_empty(), "Random starts a separately saved character")
	check(creator.keep.is_empty(), "campaign inventory, injuries and crafting do not follow a random character")
	check(creator.b.awards.exp == 160 and creator.b.awards.ip == 1 and creator.b.awards.clim == 60, "Random retains the chosen EXP, IP and Clim")
	creator.b.name = veteran
	creator._save()
	check(creator.file_path != original and FileAccess.get_file_as_string(original) == old_data, "a same-name random character leaves the opened sheet intact")
	if creator.file_path != original:
		DirAccess.remove_absolute(creator.file_path)
	DirAccess.remove_absolute(original)
	creator.queue_free()
	await process_frame

	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	var img := Image.create(4, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 0.5, 0.25, 0.5))
	var capture := ImageErrors.new()
	OS.add_logger(capture)
	table.state.bg = Marshalls.raw_to_base64(img.save_png_to_buffer())
	var png: Texture2D = table._map_bg_texture()
	var png_errors := capture.count
	img.convert(Image.FORMAT_RGB8)
	table.state.bg = Marshalls.raw_to_base64(img.save_jpg_to_buffer())
	var jpg: Texture2D = table._map_bg_texture()
	OS.remove_logger(capture)
	check(png != null and png_errors == 0, "a valid transparent PNG loads without an engine error")
	check(jpg != null and capture.count == png_errors, "existing JPEG maps still decode on their first try")
	check(table._map_bg_texture() == jpg, "repeated map draws use the cached texture")

	var editor: MapEditor = table.editor
	editor.open(true)
	var name_tag := "Regression-Library-" + tag
	editor.lib_name = name_tag
	var map_file := editor.maps_dir().path_join(name_tag.to_lower() + ".map.json")
	var prior_map := "{\"name\":\"prior map\"}"
	write_text(map_file, prior_map)
	press(editor.panel, "Save map")
	check(is_instance_valid(table.modal) and FileAccess.get_file_as_string(map_file) == prior_map, "same-name map prompts before changing the file")
	if is_instance_valid(table.modal):
		table.choice_made.emit("cancel")
	check(FileAccess.get_file_as_string(map_file) == prior_map, "cancelling preserves the saved map")
	await process_frame
	press(editor.panel, "Save map")
	if is_instance_valid(table.modal):
		table.choice_made.emit("replace")
	check(JSON.parse_string(FileAccess.get_file_as_string(map_file)).get("name") == name_tag, "confirming updates the chosen library map")
	DirAccess.remove_absolute(map_file)
	editor.open(false)
	var gm: GmTools = table.gm
	gm.me.name = name_tag
	gm.tab = "Make enemy"
	var monster_file := gm._my_dir().path_join(name_tag.to_lower() + ".json")
	var prior_enemy := "{\"name\":\"prior enemy\"}"
	write_text(monster_file, prior_enemy)
	gm.toggle()
	press(gm.panel, "Save to my bestiary")
	check(is_instance_valid(table.modal) and FileAccess.get_file_as_string(monster_file) == prior_enemy, "same-name bestiary entry prompts before changing the file")
	if is_instance_valid(table.modal):
		table.choice_made.emit("cancel")
	check(FileAccess.get_file_as_string(monster_file) == prior_enemy, "cancelling preserves the saved enemy")
	await process_frame
	press(gm.panel, "Save to my bestiary")
	if is_instance_valid(table.modal):
		table.choice_made.emit("replace")
	check(JSON.parse_string(FileAccess.get_file_as_string(monster_file)).get("name") == name_tag, "confirming updates the chosen bestiary entry")
	DirAccess.remove_absolute(monster_file)

	var prior_logger := AppLog.instance
	for saturated in [false, true]:
		var test_log := AppLog.new()
		var p := work.path_join("shutdown-%s.log" % saturated)
		test_log._file = FileAccess.open(p, FileAccess.WRITE)
		test_log._lines = AppLog.MAX_LINES - 1 if saturated else 0
		test_log._write("last allowed event")
		test_log._write("subsequent event")
		AppLog.instance = test_log
		AppLog.finish()
		AppLog.finish()
		AppLog.instance = prior_logger
		var result := FileAccess.get_file_as_string(p)
		check(result.strip_edges().ends_with(AppLog.CLEAN_END) and result.count(AppLog.CLEAN_END) == 1, "shutdown writes exactly one final marker at log capacity=%s" % saturated)
		check(result.contains("subsequent event") == not saturated, "engine messages obey the log bound at capacity=%s" % saturated)
	print("REMAINING REGRESSION: ", passed, " passed, ", failed, " failed.")
	quit(1 if failed else 0)

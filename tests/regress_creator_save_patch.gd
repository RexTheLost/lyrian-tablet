extends SceneTree
## Drives the real Review button in a private project copy; optional second arg is a locked test file.
var passed := 0
var failed := 0

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL ", label)

func press_save(creator) -> void:
	for button in creator.find_children("*", "Button", true, false):
		if button.text.strip_edges() == "Save character" and not button.is_queued_for_deletion():
			button.pressed.emit()
			return
	check(false, "Review screen has a Save character button")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(2)
		return
	var work := args[0].path_join("creator-save")
	DirAccess.make_dir_recursive_absolute(work)
	var cr = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(cr)
	await process_frame
	cr._show_step(cr.STEPS.size() - 1)
	await process_frame
	cr.b.name = "!!!"
	var planned: String = cr.save_path_for(cr.b.name)
	check(planned.get_file().begins_with("character"), "a punctuation-only display name gets a readable default filename")
	if planned.get_file() != ".json":
		press_save(cr)
		var p: String = cr.file_path
		check(FileAccess.file_exists(p) and JSON.parse_string(FileAccess.get_file_as_string(p)).get("name") == "!!!", "the Review button keeps the typed display name inside the fallback file")
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	else:
		check(false, "the Review button keeps the typed display name inside the fallback file")
	cr.file_path = ""
	check(cr.save_path_for("CON").get_file().begins_with("character-con"), "a Windows device name is given a usable local filename")

	cr.b.name = "Creator File Test " + str(OS.get_process_id())
	var original: String = cr.save_path_for(cr.b.name)
	press_save(cr)
	await process_frame
	check(cr.file_path == original and FileAccess.file_exists(original), "normal first save uses the expected name")
	cr.keep.materials = {"Food": 17}
	press_save(cr)
	await process_frame
	check(cr.file_path == original and JSON.parse_string(FileAccess.get_file_as_string(original)).get("materials", {}).get("Food") == 17, "saving again updates the same file on disk")
	cr.file_path = ""
	press_save(cr)
	await process_frame
	var second: String = cr.file_path
	check(second != original and second.ends_with("-2.json"), "a new same-name character gets its own numbered file")
	for p in [original, second]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

	var blocked := work.path_join("occupied.json")
	if args.size() > 1:
		blocked = args[1]
	else:
		DirAccess.make_dir_recursive_absolute(blocked)
	cr.b.name = blocked.get_file().get_basename()
	cr.file_path = blocked
	cr.status_msg = "Saved earlier revision"
	cr.error_label.text = ""
	press_save(cr)
	check("Could not save" in cr.error_label.text and cr.status_msg.is_empty(), "the Review button reports a failed OS write and clears stale success")
	check(cr.file_path == blocked, "a failed save preserves the opened file association for retry")
	print("CREATOR SAVE: ", passed, " passed, ", failed, " failed.")
	quit(1 if failed else 0)

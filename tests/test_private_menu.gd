extends "res://tools/private_play.gd"
var passed := 0
var failed := 0

func check(ok: bool, name_: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", name_)

func _initialize() -> void:
	super()
	verify.call_deferred()

func verify() -> void:
	await process_frame
	await process_frame
	var menu = current_scene
	check(menu != null and menu.scene_file_path == "res://ui/menu/menu.tscn", "normal menu opened")
	var entry = menu.find_child("MiniFromPicture", true, false) if menu else null
	check(entry != null and entry.text == "Make a mini", "mini menu entry exists")
	if entry:
		entry.pressed.emit()
		var chooser = menu.find_child("MiniChooser", true, false)
		var from_parts = null
		if chooser:
			for control in chooser.find_children("*", "Button", true, false):
				if control.text.to_lower().contains("parts"):
					from_parts = control
					break
		check(from_parts != null, "parts button is reachable")
		if from_parts:
			from_parts.pressed.emit()
			var overlay = menu.find_child("PartsBuilder", true, false)
			var workshop = null
			if overlay:
				for node in overlay.find_children("*", "", true, false):
					if node is MiniWorkshop:
						workshop = node
						break
			var manifest = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("LYRIAN_MINI_PACK").path_join("pack.json")))
			var expected: Array = manifest.get("bodies", {}).keys() if manifest is Dictionary else []
			var listed: bool = workshop != null and not expected.is_empty() and workshop.body_opt.item_count == expected.size()
			if listed:
				for body in expected:
					listed = listed and body in workshop._bodies
			check(listed, "normal builder lists every body in the selected pack")
			check(workshop != null and workshop.dir == OS.get_environment("LYRIAN_MINI_PACK"), "normal menu loads the selected real pack")
	print("Private menu: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

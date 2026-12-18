extends SceneTree
## Use the current parts pack in the ordinary offline game menu and character mini picker.
## The test fixtures retain their original small bundled pack.
func _initialize() -> void:
	var pack := OS.get_environment("LYRIAN_MINI_PACK")
	if not FileAccess.file_exists(pack.path_join("pack.json")):
		push_error("The mini parts pack is missing. Check LYRIAN_MINI_PACK.")
		quit(2)
		return
	MiniWorkshop.default_pack = pack
	change_scene_to_file.call_deferred(str(ProjectSettings.get_setting("application/run/main_scene")))

extends SceneTree
## PRIVATE BUILD 2026-12-18 (quit leak; code: Opus). Picture of a saved table of parts-pack minis after
## menu -> table -> menu -> table, so the minis, their held weapons and their rings can be checked after the
## cache change. Nothing online is pressed.
##   check.py feature <label> shot_quit_leak <out_dir> <picture name> [table file] --no-update-check

const MENU := "res://ui/menu/menu.tscn"
const TABLE := "res://ui/table/table.tscn"


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	create_timer(240.0).timeout.connect(func():
		print("FAIL: timed out")
		quit(1))
	_go.call_deferred()


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a): return not str(a).begins_with("--"))
	var out: String = args[0]
	var pic: String = args[1]
	var file: String = args[2] if args.size() > 2 else "res://saves/tables/beastfolk-preview.json"
	DirAccess.make_dir_recursive_absolute(out)
	change_scene_to_file(MENU)
	await _frames(10)
	for visit in 2:
		change_scene_to_file(TABLE)
		await _frames(10)
		current_scene.load_table(file)
		await _frames(40)
		if visit == 0:
			change_scene_to_file(MENU)
			await _frames(10)
	var table = current_scene
	var mid := Vector3.ZERO
	for id in table.token_nodes:
		mid += (table.token_nodes[id] as Node3D).position
	mid /= maxi(table.token_nodes.size(), 1)
	table.cam_pivot.position = mid + Vector3(0, 0.4, 0)
	table.yaw = 0.6
	table.pitch = 0.45
	table.dist = 9.0
	table._update_camera()
	table.cam.fov = 26.0
	await _frames(40)
	await RenderingServer.frame_post_draw
	var minis := table.find_children("Mini", "", true, false).size()
	print("window %s, %d tokens, %d minis" % [str(root.size), table.token_nodes.size(), minis])
	root.get_texture().get_image().save_png(out.path_join(pic + ".png"))
	print("SHOT ", pic)
	quit(0)

extends SceneTree
## PRIVATE BUILD 2026-12-18 (quit leak; code: Opus). A scripted run of the owner's steps: main menu -> open the
## table -> load a saved table with parts-pack minis -> back to the main menu (as many times as asked) -> Quit.
## Prints the object counters after each visit; the leak lines are in the engine log Godot writes at Quit.
##   godot --headless --path <copy> --script res://tests/quit_leak_run.gd -- <table file> <visits> --no-update-check

const MENU := "res://ui/menu/menu.tscn"
const TABLE := "res://ui/table/table.tscn"


func _initialize() -> void:
	_go.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func counters(what: String) -> void:
	print("COUNT %s: objects %d, nodes %d, orphan nodes %d, resources %d" % [what,
		Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)])


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var file := args[0] if args.size() > 0 else "res://saves/tables/miniature-fitting-room-r17b.json"
	var visits := int(args[1]) if args.size() > 1 else 1
	change_scene_to_file(MENU)
	await _frames(10)
	counters("menu at start")
	for v in visits:
		change_scene_to_file(TABLE)
		await _frames(10)
		current_scene.load_table(file)
		await _frames(30)
		var minis := 0
		for n in current_scene.find_children("Mini", "", true, false):
			minis += 1
		print("VISIT %d: table %s, %d minis" % [v + 1, file.get_file(), minis])
		counters("table %d" % (v + 1))
		change_scene_to_file(MENU)
		await _frames(10)
		counters("menu after visit %d" % (v + 1))
	print("ORPHANS:")
	Node.print_orphan_nodes()
	print("QUIT")
	quit()        # the menu's Quit button calls get_tree().quit()

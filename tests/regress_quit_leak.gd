extends SceneTree
## PRIVATE BUILD 2026-12-18 (quit leak; code: Opus). Opening a saved table with parts-pack minis, going back to the
## main menu and pressing Quit reported hundreds of leaked objects (meshes, materials, skeletons, animations).
## The cause: UserMinis keeps one model per mini as a node outside the tree, and nothing ever freed those nodes.
## Now the cache frees each model when it lets it go (erase, clear, or the end of the program).
## This test plays menu -> table -> menu three times with a table of parts-pack minis and checks:
##   - every token shows its mini on each visit;
##   - nothing grows from visit to visit (objects, nodes, orphan nodes);
##   - letting go of the cache (as the program does at its end) frees every node it held: the orphan nodes
##     return to the starting level and the objects fall back near it (fails on the old code: they stay);
##   - the cache still works after that (the next table makes the models again).
##   godot --headless --path <copy> --script res://tests/regress_quit_leak.gd -- [table file] --no-update-check

const MENU := "res://ui/menu/menu.tscn"
const TABLE := "res://ui/table/table.tscn"
const FIXTURE := "res://saves/tables/miniature-fitting-room-r17b.json"
const VISITS := 3
const OBJECT_SLACK := 600        # scripts, scenes and pictures the table loads once and the engine keeps

var passed := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("QUIT LEAK: %d passed, %d failed" % [passed, failed + 1])
		quit(1))
	_go.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func counts() -> Dictionary:
	return {"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))}


func _user_tokens(file: String) -> int:
	var d = JSON.parse_string(FileAccess.get_file_as_string(file))
	var n := 0
	for t in (d.get("tokens", []) if d is Dictionary else []):
		if str(t.get("mini", "")).begins_with("user:"):
			n += 1
	return n


func _visit(file: String) -> int:
	change_scene_to_file(TABLE)
	await _frames(10)
	current_scene.load_table(file)
	await _frames(30)
	var minis := current_scene.find_children("Mini", "", true, false).size()
	change_scene_to_file(MENU)
	await _frames(10)
	return minis


func _go() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(a): return not str(a).begins_with("--"))
	var file: String = args[0] if args.size() > 0 else FIXTURE
	var want := _user_tokens(file)
	check(want >= 4, "the table file has parts-pack minis (%d)" % want)
	change_scene_to_file(MENU)
	await _frames(10)
	var start := counts()
	print("COUNT menu at start: ", start)
	var after := []
	for v in VISITS:
		var minis: int = await _visit(file)
		check(minis >= want, "visit %d: every parts-pack token shows its mini (%d of %d)" % [v + 1, minis, want])
		after.append(counts())
		print("COUNT menu after visit %d: %s" % [v + 1, after[-1]])
	# (overseer, Claude Fable, 2026-12-18) the engine may make a one-time object on the second visit (seen in main: 2161, 2162, 2162),
	# so growth is measured from the second visit on; a leak per visit still fails
	var base: Dictionary = after[1] if after.size() > 2 else after[0]
	for k in ["objects", "nodes", "orphans"]:
		check(after[-1][k] <= base[k], "no growth from visit to visit: %s %d after visit %d, %d after the last" % [k, base[k], 2 if after.size() > 2 else 1, after[-1][k]])
	check(UserMinis._scenes.size() > 0, "the minis' cache is used (%d models)" % UserMinis._scenes.size())
	check(root.tree_exiting.get_connections().size() > 0, "the cache is let go when the program closes (hooked to the root window leaving the tree)")
	# what the program does at its end: let go of the cache
	UserMinis._scenes.clear()
	await _frames(3)
	var released := counts()
	print("COUNT after letting go of the cache: ", released)
	check(released.orphans <= start.orphans, "letting go of the cache frees every model it held: orphan nodes %d, at start %d" % [released.orphans, start.orphans])
	check(released.objects <= start.objects + OBJECT_SLACK, "the objects fall back near the start: %d, at start %d (+%d allowed)" % [released.objects, start.objects, OBJECT_SLACK])
	# the cache still works after that
	var minis: int = await _visit(file)
	check(minis >= want, "after letting go, the next table still shows every mini (%d of %d)" % [minis, want])
	check(UserMinis._scenes.size() > 0, "after letting go, the cache fills again")
	print("QUIT LEAK: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

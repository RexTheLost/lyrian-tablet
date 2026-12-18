extends SceneTree
## PRIVATE BUILD, step 1 of the 0.28.17 port: one windowed look at the new main copy.
## usage (through check.py, which gives it a real window off the screen):
##   check.py feature <label> shot_step1_window <out_dir> <table.json> --no-update-check
## Opens the ordinary main menu, a sample table with built minis, a token's Mini... picker
## (with the "Build from parts…" button) and the parts builder. Pictures come from the game's
## own viewport. Nothing online is pressed: no Play online, Quick Play, updater, key boxes,
## report send or picture-mini Make. Nothing is saved.

var passed := 0
var failed := 0
var out := ""


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("ok   ", what)
	else:
		failed += 1
		print("FAIL ", what)


func _initialize() -> void:
	_go.call_deferred()


func _shot(name: String, frames := 30) -> void:
	for i in frames:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := out.path_join(name)
	root.get_texture().get_image().save_png(path)
	print("SHOT ", path)


func _go() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("STEP1 WINDOW: %d passed, %d failed" % [passed, failed + 1])
		quit(1))
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var table_file: String = args[1]
	check(args.has("--no-update-check"), "started with --no-update-check")
	DirAccess.make_dir_recursive_absolute(out)
	# the same start as tools/private_play.gd: the live parts pack, then his main scene
	var pack := OS.get_environment("LYRIAN_MINI_PACK")
	check(FileAccess.file_exists(pack.path_join("pack.json")), "the live parts pack is there (%s)" % pack)
	MiniWorkshop.default_pack = pack
	var session = root.get_node_or_null("Session")      # an autoload: not a compile-time name in a --script run
	check(session != null and session.settings.get("auto_update", true) == false, "settings.json has auto_update false")
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	await _shot("1_main_menu.png", 45)
	var menu := current_scene
	check(menu != null and menu.scene_file_path == "res://ui/menu/menu.tscn", "the main menu is open")
	check(menu.get("updater") == null, "no updater was started")
	var mk = menu.find_child("MiniFromPicture", true, false)
	check(mk is Button and (mk as Button).text == "Make a mini", "the menu has our Make a mini button")
	# a sample table with minis
	change_scene_to_file("res://ui/table/table.tscn")
	for i in 10:
		await process_frame
	var table := current_scene
	check(table != null and table.has_method("load_table"), "the table is open")
	table.load_table(ProjectSettings.globalize_path(table_file) if table_file.begins_with("res://") else table_file)
	var toks: Array = table.state.tokens
	check(toks.size() > 0, "the sample table loaded (%d tokens)" % toks.size())
	var users := toks.filter(func(t): return str(t.get("mini", "")).begins_with("user:") and UserMinis.has(UserMinis.hash_of(str(t.mini))))
	check(users.size() == toks.size(), "every token's built mini file is present (%d of %d)" % [users.size(), toks.size()])
	await _shot("2_table_with_minis.png", 90)
	# the token's Mini... picker, with Build from parts…
	table.pick_mini(toks[0])
	await _shot("3_mini_picker.png", 45)
	var pickers := table.find_children("*", "MiniPicker", true, false)
	check(pickers.size() == 1, "the Mini... picker opened")
	var bp: Button = pickers[0].find_child("BuildFromParts", true, false) if pickers.size() == 1 else null
	check(bp != null and bp.text == "Build from parts…" and bp.is_visible_in_tree(), "the picker shows Build from parts…")
	# the parts builder (nothing is saved)
	if bp:
		bp.pressed.emit()
	await _shot("4_parts_builder.png", 60)
	var ws := table.find_children("*", "MiniWorkshop", true, false)
	check(ws.size() == 1, "Build from parts opens the parts builder")
	if ws.size() == 1:
		(ws[0] as MiniWorkshop).closed.emit()
		await process_frame
	check(table.find_children("*", "MiniWorkshop", true, false).filter(func(n): return not n.is_queued_for_deletion()).is_empty(), "closing the builder without saving")
	print("STEP1 WINDOW: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

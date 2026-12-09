extends SceneTree
## Main menu "Make a mini from a picture": the button opens the maker in an overlay that fits the
## screen and survives the picture dialog; a standee is made and saved, the overlay closes and the menu says where it went.
## Run on the hidden desktop (add --phone for the phone layout):
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_menu_minimaker.gd -- [--phone] <out_dir>

var fails := 0
var out_dir := "D:/AI/scratch/tmp/caps/menu_minimaker"


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return a != "--phone")
	if args.size() > 0:
		out_dir = args[0]
	root.size = Vector2i(2340, 1080) if OS.get_cmdline_user_args().has("--phone") else Vector2i(1600, 900)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	await frames(5)
	var sess = root.get_node("Session")
	sess.go("res://ui/menu/menu.tscn")
	await frames(10)
	var menu: Node = current_scene
	var btn: Button = menu.find_child("MiniFromPicture", true, false)
	ok(btn != null and btn.is_visible_in_tree(), "menu: the mini-from-picture button is shown")
	await shot("menu")
	btn.pressed.emit()
	await frames(4)
	var pop: Control = menu.find_child("PictureMaker", true, false)
	ok(pop != null and pop.is_visible_in_tree(), "button opens the maker")
	var panel: PictureMiniPanel = pop.find_children("*", "PictureMiniPanel", true, false)[0]
	var vp := menu.get_viewport().get_visible_rect().size
	var box: Control = pop.find_children("*", "PanelContainer", true, false)[0]
	ok(box.size.x <= vp.x + 1 and box.size.y <= vp.y + 1, "maker fits the screen (%s in %s)" % [box.size, vp])
	# the picture dialog is another window that takes focus: the maker must stay open (0.28.13 bug)
	# the native picture dialog takes focus from the game window, which closes any Popup
	# (0.28.13 bug): the maker must sit in the main window, not in a popup window
	ok(panel.get_window() == root, "maker is in the main window, not a popup (picture dialog can't close it)")
	# the app losing focus is what the native picture dialog does (trick from a player's patch):
	# a PopupPanel host closes on it (the 0.28.13 bug), the in-window overlay must not
	var probe := PopupPanel.new()
	menu.add_child(probe)
	probe.add_child(Label.new())
	probe.popup_centered(Vector2i(200, 100))
	await frames(3)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(4)
	ok(not probe.visible, "a PopupPanel closes when the app loses focus (how the bug happened)")
	probe.queue_free()
	ok(is_instance_valid(pop) and not pop.is_queued_for_deletion() and pop.is_visible_in_tree(), "the maker stays open when the app loses focus (picture dialog)")
	ok(panel.load_picture(ProjectSettings.globalize_path("res://tests/pictures/ranger.jpg")), "picture loaded")
	var i := panel._routes_shown.find("standee")
	panel.route_opt.select(i)
	panel.route_opt.item_selected.emit(i)
	panel._make()
	var t0 := Time.get_ticks_msec()
	while panel.preview == null and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	await frames(6)
	await shot("maker")
	var before := UserMinis.list().size()
	var made := [""]
	panel.made.connect(func(id: String): made[0] = id)
	panel._save()
	await frames(4)
	ok(made[0].begins_with("user:") and UserMinis.list().size() == before + 1, "standee saved to My minis (%s)" % made[0])
	ok(not is_instance_valid(pop) or pop.is_queued_for_deletion(), "maker closed after saving")
	var note: Label = menu.find_child("MiniNote", true, false)
	ok(note != null and note.text.contains("My minis"), "menu says where the mini went")
	await shot("after")
	if made[0].begins_with("user:"):
		UserMinis.delete(made[0])
	# the character creator's mini choice (MiniPicker -> From picture) also in the main window
	sess.go("res://ui/creator/creator.tscn")
	await frames(10)
	var cr: Node = current_scene
	cr._choose_mini()
	await frames(4)
	var pks := cr.find_children("*", "MiniPicker", true, false)
	ok(pks.size() == 1, "creator: mini choice opens the picker")
	if pks.size() == 1:
		var p2: PictureMiniPanel = pks[0].open_picture_panel()
		await frames(3)
		ok(p2.get_window() == root and p2.is_visible_in_tree(), "creator: From picture opens in the main window (picture dialog can't close it)")
		root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		await frames(4)
		ok(is_instance_valid(p2) and p2.is_visible_in_tree(), "creator: maker stays open when the app loses focus")
		await shot("creator_maker")
	print("DONE fails=%d" % fails)
	quit(1 if fails else 0)

extends SceneTree
## PROTOTYPE ONLY. Pictures and checks of the "Make a mini" chooser on his main menu.
## usage: godot --path <proto> --resolution WxH --script res://tests/shot_menu_chooser.gd -- <out_dir> <tag> <pack_dir> --no-update-check
## Writes <tag>_1_menu.png, <tag>_2_chooser.png, <tag>_3_builder.png and prints CHECK lines.
## Nothing goes online: the menu's update check is skipped by --no-update-check.

var passed := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL ", what)


func _initialize() -> void:
	_go.call_deferred()


func _shot(path: String) -> void:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("SHOT ", path)


func _find(n: Node, nm: String) -> Node:
	for c in n.get_children():
		if c.name == nm:
			return c
	return null


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var tag: String = args[1]
	MiniWorkshop.default_pack = args[2]
	var menu: Control = (load("res://ui/menu/menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await _shot(out.path_join(tag + "_1_menu.png"))
	var mk: Button = menu.find_child("MiniFromPicture", true, false)
	check(mk != null and mk.text == "Make a mini", "the menu button reads Make a mini")
	check(mk != null and mk.tooltip_text == "Build a mini from parts, or make one from a picture", "its tooltip")
	# the chooser
	mk.pressed.emit()
	var ch: Control = _find(menu, "MiniChooser")
	check(ch != null, "the button opens the chooser")
	var texts := []
	for b in ch.find_children("*", "Button", true, false):
		texts.append((b as Button).text)
	check(texts == ["Build from parts", "From a picture", "Close"], "two choices and Close (%s)" % [texts])
	var lines := []
	for l in ch.find_children("*", "Label", true, false):
		lines.append((l as Label).text)
	check(lines.has("Pick a body, outfit, hair and gear, then colour it") and lines.has("Turn any picture into a standee or a 3D mini"), "one line under each choice")
	var sc: ScrollContainer = ch.find_children("*", "ScrollContainer", true, false)[0]
	var room := menu.get_viewport_rect().size
	check(sc.custom_minimum_size.x <= room.x and sc.custom_minimum_size.y <= room.y, "the chooser fits the screen (%s in %s)" % [sc.custom_minimum_size, room])
	await _shot(out.path_join(tag + "_2_chooser.png"))
	# Close
	(ch.find_children("*", "Button", true, false)[2] as Button).pressed.emit()
	await process_frame
	check(not is_instance_valid(ch) or ch.is_queued_for_deletion(), "Close shuts the chooser")
	# From a picture: his picture maker, unchanged
	mk.pressed.emit()
	ch = _find(menu, "MiniChooser")
	(ch.find_children("*", "Button", true, false)[1] as Button).pressed.emit()
	await process_frame
	var pm: Node = _find(menu, "PictureMaker")
	check(pm != null and pm.find_children("*", "PictureMiniPanel", true, false).size() == 1, "From a picture opens his picture maker")
	if pm:
		pm.queue_free()
	await process_frame
	# Build from parts: our builder
	mk.pressed.emit()
	ch = _find(menu, "MiniChooser")
	(ch.find_children("*", "Button", true, false)[0] as Button).pressed.emit()
	await process_frame
	var pb: Node = _find(menu, "PartsBuilder")
	var ws: Array = pb.find_children("*", "MiniWorkshop", true, false) if pb else []
	check(ws.size() == 1, "Build from parts opens the parts builder")
	await _shot(out.path_join(tag + "_3_builder.png"))
	# closing without saving: no note; after a save: the same note as the picture maker
	if ws.size() == 1:
		var w: MiniWorkshop = ws[0]
		w.closed.emit()
		await process_frame
		check(menu.update_box.find_child("MiniNote", false, false) == null, "closing without a save leaves no note")
		menu.open_parts_builder()
		await process_frame
		pb = _find(menu, "PartsBuilder")
		w = pb.find_children("*", "MiniWorkshop", true, false)[0]
		w.last_id = "user:test"
		w.closed.emit()
		await process_frame
		var note: Label = menu.update_box.find_child("MiniNote", false, false)
		check(note != null and note.text.begins_with("Saved to My minis."), "after a save, the menu shows the Saved to My minis note")
	print("MENU CHOOSER %s: %d passed, %d failed" % [tag, passed, failed])
	quit(1 if failed > 0 else 0)

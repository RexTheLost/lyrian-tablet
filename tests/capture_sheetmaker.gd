extends SceneTree
## Sheet Maker mode (run with -- --sheetmaker): the menu goes straight to the creator, Quit
## replaces Main menu, and Print writes a PDF for a loaded character and a blank one.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_sheetmaker.gd -- --sheetmaker

var fails := 0
const OUT := "D:/AI/scratch/tmp/at_sheetmaker"


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1400, 900)
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _run() -> void:
	var session = root.get_node("Session")
	session.sheet_maker = true      # as with -- --sheetmaker (the capture runner passes no flags)
	ok(session.sheet_maker, "Sheet Maker mode is on")
	var menu: Control = load("res://ui/menu/menu.tscn").instantiate()
	root.add_child(menu)
	await frames(8)
	var cr: Node = null
	for n in root.get_children():
		if n.get_script() and str(n.get_script().resource_path).ends_with("creator.gd"):
			cr = n
	if cr == null:
		cr = root.find_child("*", true, false)
		for n in root.find_children("*", "Control", true, false):
			if n.get_script() and str(n.get_script().resource_path).ends_with("creator.gd"):
				cr = n
	ok(cr != null and str(cr.get_script().resource_path).ends_with("creator.gd"), "the menu went straight to the creator")
	if cr == null:
		quit()
		return
	ok(cr.menu_btn_ref.text == "Quit", "the side button says Quit")
	ok(cr.find_child("PrintBlank", true, false) != null, "Print a blank sheet button")
	var rb: Button = cr.find_child("ReportBtn", true, false)
	ok(rb != null, "Report a bug / suggest button")
	if rb:
		rb.pressed.emit()
		await frames(3)
		var box: Node = null
		for n in cr.find_children("*", "PanelContainer", true, false):
			if n is ReportBox:
				box = n
		ok(box != null and box.where == "sheet maker", "the report box opens, marked \"sheet maker\"")
		if box:
			root.get_texture().get_image().save_png(OUT + "/report.png")
			box.get_parent().get_parent().queue_free()
			await frames(2)
	cr.load_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	await frames(4)
	ok(cr.find_child("PrintSheet", true, false) != null, "Print sheet button on Review")
	cr.print_opts = {"style": "ink", "long": true, "paper": "letter"}
	var p1 := OUT + "/rhea.pdf"
	var e1: String = await cr.print_pdf(p1, false, false)
	ok(e1 == "" and FileAccess.file_exists(p1) and FileAccess.get_file_as_bytes(p1).size() > 50000, "character PDF saved (%d KB)" % (FileAccess.get_file_as_bytes(p1).size() / 1024))
	var p2 := OUT + "/blank.pdf"
	var e2: String = await cr.print_pdf(p2, true, false)
	ok(e2 == "" and FileAccess.file_exists(p2), "blank PDF saved")
	root.get_texture().get_image().save_png(OUT + "/creator.png")
	# no bundled minis here: the mini row offers "From picture…", which opens the picture panel
	cr._choose_mini()
	await frames(4)
	var panels := cr.find_children("*", "PictureMiniPanel", true, false)
	ok(panels.size() == 1, "Sheet Maker: \"From picture…\" opens the picture panel")
	if panels.size() == 1:
		ok(not ("remote" in panels[0]._routes_shown), "Sheet Maker: no \"PC at the table\" route outside a table")
		# the native picture dialog takes focus from the game window, which closes any Popup
		# (0.28.13 bug): the maker must sit in the main window, not in a popup window
		ok(panels[0].get_window() == root, "maker is in the main window, not a popup (picture dialog can't close it)")
		root.get_texture().get_image().save_png(OUT + "/picture_panel.png")
		panels[0].closed.emit()
	print("sheetmaker capture: %d failed" % fails)
	quit()

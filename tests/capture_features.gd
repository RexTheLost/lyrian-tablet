extends SceneTree
## 0.29 features on screen: the main menu's Rulebook button, the Rulebook window (contents and a
## search), item pictures in the creator, a sheet PDF printed and imported back, and an import from
## VerboseBard's builder with its notes window.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py <project> --script res://tests/capture_features.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/feat_shots"
var fails := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _shot(name: String) -> void:
	for f in 8:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("shot ", name)


func _ok(cond: bool, label: String) -> void:
	print(("ok   " if cond else "FAIL ") + label)
	if not cond:
		fails += 1


func _run() -> void:
	# main menu + rulebook
	var menu: Control = load("res://ui/menu/menu.tscn").instantiate()
	root.add_child(menu)
	await _shot("1_menu")
	_ok(menu.find_child("Rulebook", true, false) != null, "the main menu has a Rulebook button")
	var rb := RulebookView.open(menu)
	await _shot("2_rulebook_contents")
	rb.search("grapple")
	await _shot("3_rulebook_search_grapple")
	_ok(not rb.results.is_empty(), "rulebook search finds grapple")
	rb.search("")
	rb.open_book(2)
	await _shot("4_rulebook_keywords")
	rb.close_view()
	await process_frame
	menu.queue_free()
	await process_frame
	# creator: equipment with pictures, review
	var ui: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	var b: CharacterBuilder = ui.b
	b.name = "Picture Test"
	b.set_race("human")
	b.race_main_choice = "power"
	b.race_sub_choice = "fitness"
	b.main = {"power": 3, "focus": 2, "agility": 2, "toughness": 1}
	b.sub = {"fitness": 2, "cunning": 1, "reason": 1, "awareness": 1, "presence": 0}
	b.items = {"healing-potion": 2, b.rd.find("items", "name", "Armor (Light)").itemId: 1, "adventurer-s-kit": 1}
	ui.item_filter = "potion"
	ui._show_step(ui.STEPS.find("Equipment"))
	await _shot("5_creator_equipment_pictures")
	ui._show_step(ui.STEPS.find("Review"))
	await _shot("6_creator_review_items")
	# print a sheet PDF, then import it back
	var pdf := out_dir.path_join("picture-test.pdf")
	var err: String = await ui.print_pdf(pdf, false, false)
	_ok(err == "" and FileAccess.file_exists(pdf), "the sheet PDF was written")
	var r := PdfReader.open(pdf)
	_ok(str(r.lyrian_sheet().get("name", "")) == "Picture Test", "the PDF carries the character")
	ui.b = CharacterBuilder.new(b.rd)
	ui.load_file(pdf)
	_ok(ui.b.name == "Picture Test" and int(ui.b.items.get("healing-potion", 0)) == 2, "the PDF imports back into the creator")
	_ok(ui.file_path == "", "an imported PDF saves into the characters folder, not over the PDF")
	await _shot("7_creator_pdf_imported")
	# VerboseBard's builder save, with the notes window
	ui.load_file(ProjectSettings.globalize_path("res://tests/fixtures/lyrian-chronicles-builder/catfolk-hunter-archer-mirane.json"))
	_ok(ui.b.subrace_id == "catfolk", "the builder save imports (Catfolk)")
	_ok(ui.find_child("ImportNotes", true, false) != null, "the import notes window opens")
	await _shot("8_creator_import_vb_notes")
	print("%d checks failed" % fails)
	quit(1 if fails else 0)

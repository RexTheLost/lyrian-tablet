extends "res://tests/regress_inventory.gd"
## PRIVATE TOOL (not the author's code), 2026-12-11. Pictures of the inventory: the panel with its
## groups, the sell window, a container with what it holds, and the printed sheet's Equipment box.
## usage (through check.py, which draws off the screen): shot_inventory <folder for the pictures>

var out := ""
const ITEMS := {"healing-potion": 4, "elemental-mixture-flask": 2, "breathing-mask": 1, "fire-robe": 1, "small-shell": 12,
	"fuel-cartridge-pack": 1, "alchemy-rig": 1, "backpack": 1, "minor-item": 1, "gourmet-cooking-stock": 1, "torch": 2,
	"armor--light-": 1, "botany-bag": 1, "pickaxe--one-handed-": 1, "alchemist-s-alembic": 1, "horse": 1}


func run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1600, 900)
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	bag(ITEMS, {"clim": 640, "materials": {"Pine": 300}})
	me.sheet.crafted = [{"item": POTION, "name": "Healing Potion", "mods": ["Distillation"]}]
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))
	out_of_fight()
	inv({"act": "element", "item": "elemental-mixture-flask", "uid": "", "element": "fire", "n": 1})
	inv({"act": "equip", "item": "fire-robe", "uid": ""})
	inv({"act": "equip", "item": "armor--light-", "uid": ""})
	inv({"act": "stow", "item": POTION, "uid": "", "where": "rig"})
	inv({"act": "stow", "item": "minor-item", "uid": "", "where": "pack"})
	inv({"act": "stow", "item": "torch", "uid": "", "where": "pack"})
	var mi: Dictionary = Inventory.records(sheet()).filter(func(e): return str(e.item) == "minor-item")[0]
	inv({"act": "note", "item": "minor-item", "uid": str(mi.uid), "note": "Rope, 50 ft"})
	var sv := Inventory.serve(sheet(), STOCK, 3)
	table.store_sheet(me, sv.sheet)
	table._rebuild_tokens()
	table._select(ME)
	table._show_info()
	table.inv.open(me)
	await shot("01-inventory-panel-groups")
	_scroll_modal_to("Storage")
	await shot("02-container-contents")
	table.inv.sell_dialog(me, POTION, "", 1)
	for pe in table.modal.find_children("*", "LineEdit", true, false):
		if (pe as LineEdit).placeholder_text == "type the price":
			pe.text = "120"
			pe.text_changed.emit("120")
	await shot("03-sell-dialog")
	table._close_modal()
	# the printed sheet: the same things on a character made in the creator
	var keep := sheet().duplicate(true)
	arm(SWORD)
	var b := CharacterBuilder.from_dict(me.sheet.creation, rd)
	for k in ITEMS:
		b.awards.items[k] = int(b.awards.items.get(k, 0)) + int(ITEMS[k])      # as if the GM had given them
	var d := SheetPages.sheet_data(b, {"inventory": keep.get("inventory", {}), "crafted": keep.get("crafted", []), "materials": {"Pine": 300}})
	var host := Node.new()
	root.add_child(host)
	var sp := SheetPages.new("parchment", true, "letter")
	var imgs: Array[Image] = await sp.render(host, d)
	for i in imgs.size():
		var img: Image = imgs[i]
		img.resize(1600, int(img.get_height() * 1600.0 / img.get_width()), Image.INTERPOLATE_LANCZOS)
		img.save_png(out.path_join("04-printed-sheet-page%d.png" % (i + 1)))
	print("printed sheet pages: ", imgs.size())
	print("pictures done")
	quit(0)


func _scroll_modal_to(heading: String) -> void:
	for n in table.modal.find_children("*", "Label", true, false):
		if (n as Label).text == heading:
			var up: Node = n.get_parent()
			while up and not up is ScrollContainer:
				up = up.get_parent()
			if up:
				(up as ScrollContainer).scroll_vertical = int((n as Control).position.y)


func shot(file: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(file + ".png"))
	print("shot ", file)

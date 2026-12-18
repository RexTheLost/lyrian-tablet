extends SceneTree
## PRIVATE TOOL (not the author's code), 2026-12-11. Writes three sheets saved by our inventory build,
## with what our build reads from them, for the stock 0.28.15 to open (tests/inv_stock_open.gd run in a
## scratch copy of the stock source). usage: inv_stock_sheets <folder>

func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var rd := RulesData.open()
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	var sheets := []
	for t in d.tokens:
		if t.has("sheet") and typeof(t.sheet) == TYPE_DICTIONARY and (t.sheet as Dictionary).has("creation"):
			sheets.append(t.sheet)
	# 1: a creator sheet rebuilt with an inventory record, a crafted stack and a stowed potion
	var a: Dictionary = Encounter.adjust_sheet(rd, sheets[0], 0, 0, 0, {"healing-potion": 4, "alchemy-rig": 1, "small-shell": 3})
	a.crafted = [{"item": "healing-potion", "name": "Healing Potion", "mods": ["Distillation"]}]
	a = Inventory.change_one(a, "healing-potion", "", {"in": "rig"}).sheet
	a.inventory.worn = {"cloak": ""}
	# 2: the second creator sheet with a fixed element and a GM shell spent
	var b: Dictionary = Encounter.adjust_sheet(rd, sheets[1 if sheets.size() > 1 else 0], 0, 0, 0, {"elemental-mixture-flask": 2, "fire-robe": 1})
	b = Inventory.add(b, "elemental-mixture-flask", 1, {"element": "fire"}).sheet
	b = Inventory.change_one(b, "fire-robe", "", {"loaded": 0}).sheet
	# 3: a crafted gourmet stock (12 servings) through the real crafting result
	var c: Dictionary = Crafting.craft_result(rd, sheets[0], {"success": true, "item": "gourmet-cooking-stock", "name": "Gourmet Cooking Stock",
		"type": "Culinary", "mods": ["Use Every Last Drop", "Fish Stock"]})
	var n := 0
	for s in [a, b, c]:
		n += 1
		var ch := Character.from_dict(s)
		var expect := {"items": ch.items, "equipped": ch.equipped, "max_hp": ch.max_hp(), "clim": ch.clim,
			"burden": CharacterBuilder.from_dict(ch.to_dict(), rd).burden(), "has_inventory": s.has("inventory")}
		var f := FileAccess.open(out.path_join("sheet%d.json" % n), FileAccess.WRITE)
		f.store_string(JSON.stringify({"sheet": s, "expect": expect}, "\t"))
		f.close()
		print("wrote sheet%d (inventory: %s)" % [n, str(s.has("inventory"))])
	quit(0)

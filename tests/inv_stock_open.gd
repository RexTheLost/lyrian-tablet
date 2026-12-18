extends SceneTree
## PRIVATE TOOL (not the author's code), 2026-12-11. Copied into a scratch copy of the STOCK 0.28.15
## source and run there: does the stock game open the sheets our inventory build saved, and read the
## same items, loadout, HP, Clim and burden? usage: inv_stock_open <folder with sheet*.json>

func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var rd := RulesData.open()
	var passed := 0
	var failed := 0
	for i in range(1, 4):
		var p := dir.path_join("sheet%d.json" % i)
		var d = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(d) != TYPE_DICTIONARY:
			print("FAIL: sheet%d did not load" % i)
			failed += 1
			continue
		var s: Dictionary = d.sheet
		var e: Dictionary = d.expect
		var ch := Character.from_dict(s)
		# (the stock Character has no loadout: `equipped` came with our earlier stages, not the inventory)
		var got := {"items": ch.items, "max_hp": ch.max_hp(), "clim": ch.clim,
			"burden": CharacterBuilder.from_dict(ch.to_dict(), rd).burden()}
		if "equipped" in ch:
			got.equipped = ch.get("equipped")
		for k in got:
			if _same(got[k], e[k]) or str(got[k]) == str(e[k]) or (typeof(got[k]) in [TYPE_INT, TYPE_FLOAT] and int(got[k]) == int(e[k])):
				passed += 1
			else:
				failed += 1
				print("FAIL: sheet%d %s: stock reads %s, our build %s" % [i, k, str(got[k]), str(e[k])])
		if s.has("creation"):
			var b := CharacterBuilder.from_dict(s.creation, rd)
			if b.build() != null:
				passed += 1
			else:
				failed += 1
				print("FAIL: sheet%d: the creator record does not build" % i)
		# and the stock saves it again (the unknown key is simply not kept by its Character)
		var again := Character.from_dict(JSON.parse_string(JSON.stringify(ch.to_dict())))
		if again.items == ch.items:
			passed += 1
		else:
			failed += 1
			print("FAIL: sheet%d: stock re-save changed the items" % i)
		print("sheet%d: inventory key present in the file: %s; stock Character has it: %s" % [i, str(s.has("inventory")), str("inventory" in ch)])
	print("Stock opens our sheets: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## Same value, a JSON number read back as a float counting as the int it was.
static func _same(a, b) -> bool:
	if a is Dictionary and b is Dictionary:
		return a.size() == b.size() and a.keys().all(func(k): return b.has(k) and _same(a[k], b[k]))
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return is_equal_approx(float(a), float(b))
	return a == b

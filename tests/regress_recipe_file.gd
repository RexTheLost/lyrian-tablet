extends SceneTree
## PRIVATE BUILD 2026-12-17 (the mini's recipe in the character file; Claude Opus).
##   A parts mini's character file carries its recipe ("mini_file" -> "recipe", RECIPE-FORMAT.md); on another PC
##   the mini can then be edited, dressed and recoloured; old files without a recipe load exactly as before; a
##   missing, damaged or too new recipe is ignored without an error; a recipe is untrusted input (only known body,
##   slot, part, area and number values, size limits, no paths); no name or path in it.
##   godot --headless --path <copy> --script res://tests/regress_recipe_file.gd -- <pack>
## "Another PC" = the test mini's two files moved out of saves/minis first (to saves/minis/_recipe_test_runs/).

var passed := 0
var failed := 0
var pack := {}
var dir := ""
const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0] if args.size() > 0 and not args[0].begins_with("--") else OS.get_environment("LYRIAN_MINI_PACK").replace("\\", "/")
	MiniWorkshop.default_pack = dir
	pack = MiniAssembler.load_pack(dir)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads")
	var src := _fixture()
	check(src != "", "a saved automatic parts mini to start from")
	if src == "":
		print("RECIPE FILE: %d passed, %d failed" % [passed, failed])
		quit(1)
		return
	test_for_file(src)
	test_clean()
	test_other_pc(src)
	test_old_file(src)
	test_damaged(src)
	print("RECIPE FILE: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## An automatic parts mini among the fixtures (recipe and auto note, every part in the pack).
func _fixture() -> String:
	var d := DirAccess.open(UserMinis.dir())
	if d == null:
		return ""
	var names := d.get_files()
	names.sort()
	for f in names:
		if not f.ends_with(".json"):
			continue
		var h := f.get_basename()
		var m := UserMinis.meta(h)
		if str(m.get("made", "")) == "parts" and m.get("recipe") is Dictionary and m.get("auto") is Dictionary and UserMinis.has(h) \
				and FileAccess.get_file_as_bytes(UserMinis.path(h)).size() <= UserMinis.EMBED_MAX \
				and not MiniRecipeFile.clean(MiniRecipeFile.for_file(m), pack).is_empty():
			return "user:" + h
	return ""


func test_for_file(src: String) -> void:
	var d := {"name": "Test person", "mini": src}
	UserMinis.embed(d)
	check(d.get("mini_file") is Dictionary, "embed: the mini goes in the file")
	var rec = d.mini_file.get("recipe")
	check(rec is Dictionary, "embed: a parts mini's file carries its recipe")
	if not (rec is Dictionary):
		return
	var m := UserMinis.meta(UserMinis.hash_of(src))
	eq(rec.format, MiniRecipeFile.FORMAT, "the recipe says its format")
	eq(rec.body, m.recipe.body, "the body")
	eq(JSON.stringify(rec.parts), JSON.stringify(m.recipe.parts), "the parts")
	eq(JSON.stringify(rec.colours), JSON.stringify(m.recipe.get("colours", {})), "the colours")
	check(rec.has("auto"), "an automatic mini says how it was picked")
	check(not rec.has("name") and not JSON.stringify(rec).contains(str(m.get("name", "@@"))), "no name in the recipe")
	var txt := JSON.stringify(rec)
	for bad in [":/", ":\\\\", "\\\\", "res:", "user:", "saves", ".glb", "Users"]:
		check(not txt.contains(bad), "no path in the recipe (%s)" % bad)
	check(txt.length() <= MiniRecipeFile.MAX_JSON, "the recipe is small (%d characters)" % txt.length())
	# the fixture for the author's-build check (matrix job recipe-author-0.28.18): a real character file with it
	var cf = JSON.parse_string(FileAccess.get_file_as_string("res://saves/characters/preview-performer.json"))
	check(cf is Dictionary and (cf as Dictionary).has("creation"), "a character file to carry it")
	if cf is Dictionary:
		cf["mini"] = src
		UserMinis.embed(cf)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/fixtures"))
		var fo := FileAccess.open("res://tests/fixtures/recipe-character.json", FileAccess.WRITE)
		fo.store_string(JSON.stringify(cf, "\t"))
		fo.close()
		check((cf.mini_file as Dictionary).has("recipe"), "the fixture file has the recipe")
	# a mini not made from parts (a picture, an imported one) gets no recipe
	var plain := {"name": "My mini", "anims": {}}
	check(MiniRecipeFile.for_file(plain).is_empty(), "no recipe for a mini not made from parts")


func _good() -> Dictionary:
	return {"format": 1, "body": "std_f", "parts": {"hair": "hair/hair-bob", "outfit": "outfit/fighter"}, "colours": {"cloth1": "#112233", "outfit:metal": "#aabbcc"}, "paint": "defaults",
		"auto": {"race": "human", "class": "fighter", "figure": "f", "look": 1234}}


func test_clean() -> void:
	var g := _good()
	var c := MiniRecipeFile.clean(g, pack)
	check(not c.is_empty(), "a good recipe passes")
	eq(JSON.stringify(c.parts), JSON.stringify(g.parts), "its parts kept")
	check(not MiniRecipeFile.clean(g, {}).is_empty(), "with no pack known only the form is checked")
	var extra := g.duplicate(true)
	extra["name"] = "Somebody"
	extra["path"] = "C:/x"
	check(not MiniRecipeFile.clean(extra, pack).has("name") and not MiniRecipeFile.clean(extra, pack).has("path"), "unknown keys are dropped")
	# each bad one -> ignored ({})
	var bads := {
		"missing": null, "a list": [1, 2], "a string": "recipe", "no format": _without(g, "format"),
		"too new": _with(g, "format", 2), "format as text": _with(g, "format", "1"), "format 1.5": _with(g, "format", 1.5),
		"no body": _without(g, "body"), "unknown body": _with(g, "body", "dragon_x"), "body with a path": _with(g, "body", "../std_f"),
		"body not text": _with(g, "body", 5),
		"parts not a map": _with(g, "parts", ["hair/hair-bob"]),
		"unknown slot": _with(g, "parts", {"pocket": "hair/hair-bob"}),
		"unknown part": _with(g, "parts", {"hair": "hair/hair-rainbow"}),
		"part with a path": _with(g, "parts", {"hair": "../../hair/hair-bob"}),
		"part as a file path": _with(g, "parts", {"hair": "C:/Users/x/hair.glb"}),
		"part as res path": _with(g, "parts", {"hair": "res://hair/hair-bob"}),
		"part not text": _with(g, "parts", {"hair": 7}),
		"too many parts": _with(g, "parts", _many(30)),
		"colour not #rrggbb": _with(g, "colours", {"cloth1": "red"}),
		"colour too long": _with(g, "colours", {"cloth1": "#1122334"}),
		"unknown area": _with(g, "colours", {"cape": "#112233"}),
		"unknown slot in a colour": _with(g, "colours", {"pocket:metal": "#112233"}),
		"colour key with a path": _with(g, "colours", {"a:b:metal": "#112233"}),
		"too many colours": _with(g, "colours", _many_colours(70)),
		"bad paint": _with(g, "paint", "gold"),
		"auto not a map": _with(g, "auto", "yes"),
		"look below 0": _with(g, "auto", {"race": "human", "class": "fighter", "figure": "f", "look": -1}),
		"look too big": _with(g, "auto", {"race": "human", "class": "fighter", "figure": "f", "look": 1e12}),
		"look a fraction": _with(g, "auto", {"race": "human", "class": "fighter", "figure": "f", "look": 1.5}),
		"bad figure": _with(g, "auto", {"race": "human", "class": "fighter", "figure": "x", "look": 1}),
		"race with a path": _with(g, "auto", {"race": "../../etc", "class": "fighter", "figure": "f", "look": 1}),
		"huge": _with(g, "pad", "x".repeat(9000)),
	}
	for k in bads:
		check(MiniRecipeFile.clean(bads[k], pack).is_empty(), "ignored: " + k)


func _with(d: Dictionary, k: String, v) -> Dictionary:
	var o := d.duplicate(true)
	o[k] = v
	return o


func _without(d: Dictionary, k: String) -> Dictionary:
	var o := d.duplicate(true)
	o.erase(k)
	return o


func _many(n: int) -> Dictionary:
	var o := {}
	for i in n:
		o["slot%d" % i] = "hair/hair-bob"
	return o


func _many_colours(n: int) -> Dictionary:
	var o := {}
	for i in n:
		o["cloth1" if i == 0 else "outfit:cloth%d" % i] = "#112233"
	return o


## Moves the mini's two files out of the minis folder (as if this were another PC); returns where they went.
func _away(h: String) -> String:
	var keep := UserMinis.dir().path_join("_recipe_test_runs").path_join("%d-%s" % [Time.get_ticks_usec(), h])
	DirAccess.make_dir_recursive_absolute(keep)
	for ext in [".glb", ".json"]:
		var p := UserMinis.dir().path_join(h + ext)
		if FileAccess.file_exists(p):
			DirAccess.rename_absolute(p, keep.path_join(h + ext))
	UserMinis._scenes.erase(h)
	return keep


## Puts the original files back (the ones the test made are moved aside next to them).
func _back(h: String, keep: String) -> void:
	for ext in [".glb", ".json"]:
		var p := UserMinis.dir().path_join(h + ext)
		if FileAccess.file_exists(p):
			DirAccess.rename_absolute(p, keep.path_join(h + ext + ".made-by-test"))
		DirAccess.rename_absolute(keep.path_join(h + ext), p)
	UserMinis._scenes.erase(h)


## A file written with the recipe, opened on a PC that does not have the mini: it can be dressed, edited and
## recoloured; an automatic mini stays automatic.
func test_other_pc(src: String) -> void:
	var h := UserMinis.hash_of(src)
	var home := UserMinis.meta(h)
	var d := {"name": "Test person", "mini": src}
	UserMinis.embed(d)
	var text := JSON.stringify(d)
	var keep := _away(h)
	check(not UserMinis.has(h), "another PC: the mini is not there")
	var back = JSON.parse_string(text)
	check(UserMinis.adopt(back), "another PC: the mini in the file is stored")
	var m := UserMinis.meta(h)
	eq(str(m.get("made", "")), "parts", "it is a parts mini there too")
	eq(JSON.stringify(MiniAuto.norm(m.get("recipe", {}).get("parts", {}))), JSON.stringify(MiniAuto.norm(home.recipe.parts)), "the same parts")
	eq(JSON.stringify(m.get("recipe", {}).get("colours", {})), JSON.stringify(home.recipe.get("colours", {})), "the same colours (recolour starts from them)")
	eq(str(m.get("recipe", {}).get("body", "")), str(home.recipe.body), "the same body")
	check(MiniEquip.dressable(src), "it can be dressed in the character's gear")
	var dressed := MiniEquip.dress(pack, m.recipe, {"armor": "armor--heavy-", "main": ""})
	check(str(dressed.get("parts", {}).get("outfit", "")).begins_with("outfit/armour"), "dressed: the armour goes on (%s)" % dressed.get("parts", {}).get("outfit", ""))
	check(not MiniWorkshop.recipe_of(src).is_empty(), "it opens in the parts builder (Edit this mini)")
	check(not CreatorMini._auto_meta(src).is_empty(), "an automatic mini stays automatic")
	eq(float(m.get("body_height", 0)), float(home.get("body_height", 1.0)), "its body height for the table")
	check(str(m.get("name", "")) == str(home.get("name", "")).substr(0, 60), "its name as before (from the file's own name field)")
	# the same file again: nothing changes
	check(not UserMinis.adopt(JSON.parse_string(text)), "opened again: already there")
	# a copy stored before (by an older build) without its recipe gets it
	var bare := {"name": str(m.name), "anims": m.get("anims", {})}
	UserMinis.save_meta(h, bare)
	UserMinis.adopt(JSON.parse_string(text))
	check(UserMinis.meta(h).get("recipe") is Dictionary, "a copy stored before without its recipe gets it")
	# one made here keeps its own recipe
	var own := UserMinis.meta(h)
	own.recipe.colours["cloth1"] = "#010203"
	UserMinis.save_meta(h, own)
	UserMinis.adopt(JSON.parse_string(text))
	eq(str(UserMinis.meta(h).recipe.colours.get("cloth1", "")), "#010203", "a mini already here keeps its own recipe")
	_back(h, keep)
	eq(JSON.stringify(UserMinis.meta(h)), JSON.stringify(home), "the test put the fixture back as it was")


## A file without a recipe (an older build, or a picture mini): stored exactly as before, {name, anims} only.
func test_old_file(src: String) -> void:
	var h := UserMinis.hash_of(src)
	var d := {"name": "Test person", "mini": src}
	UserMinis.embed(d)
	d.mini_file.erase("recipe")
	var text := JSON.stringify(d)
	var keep := _away(h)
	check(UserMinis.adopt(JSON.parse_string(text)), "an old file: the mini is stored")
	var m := UserMinis.meta(h)
	var ks := m.keys()
	ks.sort()
	eq(ks, ["anims", "name"], "an old file: the mini's note is as before")
	check(not MiniEquip.dressable(src), "an old file: not dressable, as before")
	_back(h, keep)


## Damaged or too new recipes: the mini is stored as before, no recipe, no error.
func test_damaged(src: String) -> void:
	var h := UserMinis.hash_of(src)
	var d := {"name": "Test person", "mini": src}
	UserMinis.embed(d)
	var cases := {"too new": _with(d.mini_file.recipe, "format", 99), "damaged": "{{{", "a part from nowhere": _with(d.mini_file.recipe, "parts", {"hair": "hair/does-not-exist"}),
		"a path": _with(d.mini_file.recipe, "parts", {"hair": "C:/evil.glb"}), "empty": {}}
	for k in cases:
		var dd: Dictionary = d.duplicate(true)
		dd.mini_file["recipe"] = cases[k]
		var keep := _away(h)
		check(UserMinis.adopt(JSON.parse_string(JSON.stringify(dd))), "%s: the mini is still stored" % k)
		var ks := UserMinis.meta(h).keys()
		ks.sort()
		eq(ks, ["anims", "name"], "%s: stored as before, without a recipe" % k)
		_back(h, keep)

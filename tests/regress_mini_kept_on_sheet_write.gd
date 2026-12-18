extends SceneTree
## PRIVATE BUILD 2026-12-18 (a character file keeps its own mini when the table writes it; code: Opus).
##   A hero file carries its own mini ("mini_file": the .glb and its recipe). Every later write of the file by the
##   table (an item used, equipment changed, an encounter award, an interlude-style change, a craft) must keep the
##   same mini bytes and recipe; the file must stay about the same size. A file that still names its mini but no
##   longer carries it (written by the old code) loads without "Parse JSON failed" lines and says so once.
##   godot --headless --path <copy> --script res://tests/regress_mini_kept_on_sheet_write.gd
## Uses tests/fixtures/recipe-character.json (copied to user://, the fixture is not changed).

var passed := 0
var failed := 0
var table
var rd: RulesData
var path := ""
var want_glb := ""
var want_recipe := {}
var want_hash := ""
var start_size := 0
var sizes := []

const POTION := "healing-potion"
const SWORD := "light-sword--one-handed-"
var UM = load("res://ui/user_minis.gd")      # (looked up by name so the test also runs against the old code)


func _um_has(m: String) -> bool:
	return (UM as Script).get_script_method_list().any(func(x): return str(x.name) == m)


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("MINI KEPT: %d passed, %d failed" % [passed, failed + 1])
		quit(1))
	rd = RulesData.open()
	var src := FileAccess.get_file_as_string("res://tests/fixtures/recipe-character.json")
	var d = JSON.parse_string(src)
	check(d is Dictionary and d.get("mini_file") is Dictionary and d.mini_file.get("recipe") is Dictionary, "the fixture carries its mini and recipe")
	if not (d is Dictionary and d.get("mini_file") is Dictionary):
		_end()
		return
	want_glb = str(d.mini_file.glb)
	want_recipe = d.mini_file.recipe
	want_hash = str(d.mini_file.hash)
	DirAccess.make_dir_recursive_absolute("user://mini_keep")
	path = ProjectSettings.globalize_path("user://mini_keep/hero-%d.json" % Time.get_ticks_usec())
	_write(path, src)
	start_size = src.length()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	var t: Dictionary = table.add_character_file(path)
	check(not t.is_empty(), "the hero joins the table")
	if t.is_empty():
		_end()
		return
	check(not (t.sheet as Dictionary).has("mini_file"), "the token's own copy of the sheet carries no mini file (as before)")

	# an encounter award (adjust_character -> Encounter.adjust_sheet -> store_sheet), with a potion and a sword to use
	table.adjust_character(t, 10, 1, 0, {POTION: 2, SWORD: 1})
	_kept("encounter award", func(f): return int(f.get("items", {}).get(POTION, 0)) == 4)      # (the fixture has 2)

	# an item used up on the table (the inventory's used(): the potion drunk from the turn panel)
	table.inv.used(t, POTION, "")
	_kept("item use (potion)", func(f): return int(f.get("items", {}).get(POTION, 0)) == 3)

	# equipment changed (the inventory's Equip)
	var r: Dictionary = table.inv.act(t, {"act": "equip", "item": SWORD}, true)
	_kept("equip change (ok=%s %s)" % [r.get("ok"), r.get("why", "")], func(f): return JSON.stringify(f.get("equipped", {})).contains(SWORD))

	# an interlude action as the campaign panel stores it (Train: +25 EXP through Encounter.adjust_sheet)
	table.store_sheet(t, Encounter.adjust_sheet(rd, table.sheet_of(t), 25, 0, 0))
	_kept("interlude action (Train)", func(f): return int(f.get("exp_unspent", -1)) >= 0)

	# a craft (Crafting.craft_result, as the campaign panel's craft does)
	table.store_sheet(t, Crafting.craft_result(rd, table.sheet_of(t), {"success": true, "type": "Alchemy", "item": POTION, "name": "Healing Potion", "mods": []}))
	_kept("craft (3 potions)", func(f): return int(f.get("items", {}).get(POTION, 0)) == 6)

	# a GM's change sent to a player's own file online (table_net keeps that file in step)
	var s2: Dictionary = table.sheet_of(t).duplicate()
	s2.erase("mini_file")
	var old = JSON.parse_string(FileAccess.get_file_as_string(path))
	var w: Dictionary = UM.call("keep_in_file", s2, old) if _um_has("keep_in_file") else s2      # (old code: no such step)
	check(w.get("mini_file") is Dictionary and str(w.mini_file.get("glb", "")) == want_glb and not s2.has("mini_file"),
		"online: the player's own file keeps its mini (and the sheet sent is not changed)")

	_missing_mini()
	print("sizes on disk: start %d, after each write %s" % [start_size, str(sizes)])
	_end()


## After a write: the file still carries the same mini bytes and recipe, is about the same size, and the write happened.
func _kept(what: String, wrote: Callable) -> void:
	var txt := FileAccess.get_file_as_string(path)
	sizes.append(txt.length())
	var f = JSON.parse_string(txt)
	check(f is Dictionary, "%s: the file reads" % what)
	if not (f is Dictionary):
		return
	check(wrote.call(f), "%s: the change is in the file" % what)
	var e = f.get("mini_file")
	check(e is Dictionary, "%s: the file still carries its mini (%d bytes, was %d)" % [what, txt.length(), start_size])
	if not (e is Dictionary):
		return
	check(str(e.get("hash", "")) == want_hash and str(f.get("mini", "")) == "user:" + want_hash, "%s: the same mini" % what)
	check(str(e.get("glb", "")) == want_glb, "%s: the same mini bytes" % what)
	check(e.get("recipe") is Dictionary and JSON.stringify(e.recipe, "", true) == JSON.stringify(want_recipe, "", true), "%s: the same recipe" % what)
	check(abs(txt.length() - start_size) < start_size / 20, "%s: about the same size (%d, was %d)" % [what, txt.length(), start_size])


## A file written by the old code: names its mini, no longer carries it, and the mini is not on this PC.
func _missing_mini() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/recipe-character.json"))
	d.erase("mini_file")
	d.mini = "user:00000000deadbeef"
	d.name = "Lost Mini Hero"
	var p := ProjectSettings.globalize_path("user://mini_keep/lost-%d.json" % Time.get_ticks_usec())
	_write(p, JSON.stringify(d, "\t"))
	var errs := JsonErrors.new()
	OS.add_logger(errs)
	var t: Dictionary = table.add_character_file(p)
	check(not t.is_empty(), "missing mini: the hero still joins the table")
	for i in 5:
		table._token_sig(t)          # every token rebuild reads the mini's note
		table.refresh_minis()
	check(UserMinis.meta("00000000deadbeef").get("name") == "My mini", "missing mini: its note reads as the default")
	var said_once = UM.get("_missing_said")
	check(said_once is Dictionary and said_once.has("00000000deadbeef"), "missing mini: said once in the log")
	OS.remove_logger(errs)
	check(errs.n == 0, "missing mini: no \"Parse JSON failed\" lines (%d)" % errs.n)


## Counts the engine's error lines that name a JSON parse failure (the file log is not flushed while running).
class JsonErrors extends Logger:
	var n := 0
	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if code.contains("Parse JSON failed") or rationale.contains("Parse JSON failed"):
			n += 1


func _write(p: String, txt: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(txt)
	f.close()


func _end() -> void:
	print("MINI KEPT: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

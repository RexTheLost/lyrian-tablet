extends SceneTree
## PRIVATE BUILD 2026-12-18 (which parts pack the game uses; code: Opus).
##   A plain launch must not fall silently to the small stand-in pack. One function picks the folder in this order:
##   LYRIAN_MINI_PACK, the folder saved in the game's settings, a lyrian-mini-pack folder (beside the project, the
##   program, or in the user data), else the stand-in. A wrong folder is refused and changes nothing; a chosen
##   folder is saved and survives a reload; the environment variable still wins; the stand-in is the last resort.
##   The builder and the creator's mini panel say when the stand-in is in use, and a chosen folder is used at once.
##   godot --headless --path <copy> --script res://tests/regress_pack_folder.gd -- <pack>
## Everything this test writes goes under user://pack_folder_test/ (check.py points the user data at its own folder).

var passed := 0
var failed := 0
var F = null
var real := ""
const T := "user://pack_folder_test"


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
	real = args[0] if args.size() > 0 and not args[0].begins_with("--") else OS.get_environment("LYRIAN_MINI_PACK")
	real = real.replace("\\", "/")
	_run.call_deferred()


func _done() -> void:
	print("PACK FOLDER: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _pack(name: String, text: String) -> String:
	var d := ProjectSettings.globalize_path(T.path_join(name))
	DirAccess.make_dir_recursive_absolute(d)
	if text != "":
		var f := FileAccess.open(d.path_join("pack.json"), FileAccess.WRITE)
		f.store_string(text)
		f.close()
	return d


func _run() -> void:
	await process_frame
	if ResourceLoader.exists("res://ui/mini_workshop/mini_pack_folder.gd"):
		F = load("res://ui/mini_workshop/mini_pack_folder.gd")
	check(F != null, "one place decides the pack folder (ui/mini_workshop/mini_pack_folder.gd); without it a plain launch always uses the stand-in")
	if F == null:
		_done()
		return
	check(real != "" and FileAccess.file_exists(real.path_join("pack.json")), "the full pack to test with: " + real)
	var good := '{"pack_version": 2, "pack_name": "test pack", "bodies": {"std_f": {"name": "Standard, female"}}, "parts": {}}'
	var a: String = _pack("good_a", good)
	var b: String = _pack("good_b", good)
	var c: String = _pack("good_c", good)
	var no_json: String = _pack("no_json", "")
	var broken: String = _pack("broken", "{ this is not json")
	var too_new: String = _pack("too_new", '{"pack_version": 99, "bodies": {"x": {}}}')
	var no_bodies: String = _pack("no_bodies", '{"pack_version": 1, "bodies": {}}')
	var missing := ProjectSettings.globalize_path(T.path_join("not_there"))

	# a folder counts only when its pack.json reads and is a version the game reads
	eq(F.check(a), "", "a good folder passes")
	eq(F.check(real), "", "the full pack passes")
	eq(F.check(F.STAND_IN), "", "the stand-in pack passes")
	for bad in [no_json, broken, too_new, no_bodies, missing, ""]:
		check(F.check(bad) != "", "a wrong folder is refused with a reason: '%s'" % bad.get_file())
	check("version" in F.check(too_new), "a too-new pack says which versions are read")

	# the order
	eq(F.pick(a, b, [c]), {"dir": a, "from": "env"}, "the environment variable wins over everything")
	eq(F.pick("", b, [c]), {"dir": b, "from": "saved"}, "no variable: the saved folder")
	eq(F.pick("", "", [no_json, c]), {"dir": c, "from": "beside"}, "nothing saved: the first lyrian-mini-pack folder that is a pack")
	eq(F.pick("", "", [no_json, missing]), {"dir": F.STAND_IN, "from": "stand-in"}, "nothing else: the stand-in, last")
	eq(F.pick("", "", []), {"dir": F.STAND_IN, "from": "stand-in"}, "nothing at all: the stand-in")
	eq(F.pick(no_json, b, [c]), {"dir": b, "from": "saved"}, "a variable naming no pack is passed over")
	eq(F.pick("", too_new, [c]), {"dir": c, "from": "beside"}, "a saved folder that is no longer a good pack is passed over")
	var pl: Array = F.places()
	check(pl.size() == 3 and pl.all(func(p): return str(p).get_file() == F.FOLDER), "three places for a lyrian-mini-pack folder: %s" % [pl.map(func(p): return str(p).get_file())])
	check(str(pl[2]).begins_with(OS.get_user_data_dir()), "the last place is inside the game's user data")
	check(not str(pl[0]).begins_with(ProjectSettings.globalize_path("res://")), "the first place is beside the project, not inside it (no import of the pack)")

	# the saved setting
	var keep_path: String = F.settings_path
	var keep_pack := str(MiniWorkshop.default_pack)
	F.settings_path = T.path_join("mini_pack.cfg")
	eq(F.saved(), "", "nothing saved at first")
	var why: String = F.choose(too_new)
	check(why != "", "choosing a wrong folder gives a plain message")
	eq(F.saved(), "", "a wrong folder saves nothing")
	eq(str(MiniWorkshop.default_pack), keep_pack, "a wrong folder changes nothing")
	eq(F.choose(b + "/"), "", "choosing a good folder works")
	eq(str(MiniWorkshop.default_pack), b, "the chosen folder is the pack in use at once")
	var cf := ConfigFile.new()
	eq(cf.load(F.settings_path), OK, "the setting is written to the game's user data")
	eq(str(cf.get_value("pack", "folder", "")), b, "the setting reads back from the file (survives a reload)")
	eq(F.pick("", F.saved(), F.places()).from, "saved", "a plain launch after choosing uses the saved folder")
	eq(F.pick(real, F.saved(), F.places()), {"dir": real, "from": "env"}, "the environment variable still wins over the saved folder")
	if OS.get_environment("LYRIAN_MINI_PACK") != "":
		eq(F.find().from, "env", "find(): the real environment variable wins")
	eq(F.startup(), F.STAND_IN, "script runs (tests, tools) keep the stand-in as before; they name their pack themselves")

	# the builder: the stand-in says so; a chosen folder is used at once, without a restart
	MiniWorkshop.default_pack = F.STAND_IN
	var ws := MiniWorkshop.new({}, F.STAND_IN)
	root.add_child(ws)
	await process_frame
	var n = ws.find_child("PackNotice", true, false)
	check(n != null, "the builder shows the stand-in notice")
	if n:
		var line_l = n.get_node("PackNoticeText")
		check(str(line_l.text).begins_with("Small stand-in parts pack in use."), "the notice's plain line")
		check(n.get_node_or_null("PackChoose") is Button, "the notice has the folder button")
		check(n.get_node_or_null("PackFolderDialog") is FileDialog, "the button opens a folder picker")
		var stand_bodies: int = ws.pack.get("bodies", {}).size()
		n.get_meta("try_folder").call(no_json)
		await process_frame
		var why_l = n.get_node("PackNoticeText")
		check("no pack.json" in str(why_l.text), "a wrong folder: a plain message in the builder")
		eq(ws.dir, F.STAND_IN, "a wrong folder: the builder keeps its pack")
		n.get_meta("try_folder").call(real)
		await process_frame
		await process_frame
		eq(ws.dir, real, "the chosen pack is used at once")
		check(ws.find_child("PackNotice", true, false) == null, "the notice is gone once the full pack is in use")
		check(ws.pack.get("bodies", {}).size() > stand_bodies, "the full pack has more bodies than the stand-in (%d > %d)" % [ws.pack.get("bodies", {}).size(), stand_bodies])
		check(ws.body_opt != null and ws.body_opt.item_count == ws.pack.get("bodies", {}).size(), "the rebuilt builder lists the full pack's bodies")
		check("Full parts pack in use now" in str(ws.note.text), "the builder says the full pack is in use")
		eq(F.saved(), real, "the folder chosen in the builder is saved")
	ws.queue_free()
	var ws2 := MiniWorkshop.new({}, real)
	root.add_child(ws2)
	await process_frame
	check(ws2.find_child("PackNotice", true, false) == null, "the full pack: no notice")
	ws2.queue_free()

	# the creator's mini panel
	MiniWorkshop.default_pack = F.STAND_IN
	var cm := CreatorMini.new()
	root.add_child(cm)
	await process_frame
	var cn = cm.body_box.get_node_or_null("PackNotice")
	check(cn != null, "the creator's mini panel shows the stand-in notice")
	if cn:
		cn.get_meta("try_folder").call(real)
		await process_frame
		eq(cm.dir, real, "the creator's mini panel uses the chosen pack at once")
		check(cm.body_box.get_node_or_null("PackNotice") == null, "the creator's notice is gone")
	cm.queue_free()

	F.settings_path = keep_path
	MiniWorkshop.default_pack = keep_pack
	await process_frame
	_done()

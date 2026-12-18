extends RefCounted
## PRIVATE BUILD 2026-12-18 (which parts pack the game uses; code: Opus). Not the author's code.
## The one place that decides the parts pack folder. In this order:
##   1. the LYRIAN_MINI_PACK environment variable (the test runners and tools/private_play.gd set it)
##   2. the folder the player chose, saved in the game's own user data (user://mini_pack.cfg)
##   3. a folder named lyrian-mini-pack holding pack.json: beside the project folder, beside the game's
##      program, or inside the game's user-data folder
##   4. else the small stand-in pack bundled with the game (res://assets/mini_parts)
## A folder only counts when its pack.json reads and is a version this game reads (check()).
## Runs started with --script (the tests and tools) keep the stand-in as before; they name their pack themselves.
## The builder and the creator's mini panel show notice() while the stand-in is in use: one plain line and a
## button that opens a folder picker. A good folder is saved and used at once; a wrong one changes nothing.

const STAND_IN := "res://assets/mini_parts"
const ENV := "LYRIAN_MINI_PACK"
const FOLDER := "lyrian-mini-pack"
const MAX_VERSION := 2          # the newest pack_version this game reads
const MESSAGE := "Small stand-in parts pack in use. Choose the full pack folder for every body and part."

static var settings_path := "user://mini_pack.cfg"
static var source := ""         # where the pack in use came from: env, saved, beside, stand-in (or chosen)
static var just_chosen := ""    # set when a folder was just chosen (the rebuilt builder says so once)


## "" when `dir` is a parts pack this game reads, else a plain reason.
static func check(dir: String) -> String:
	if dir.strip_edges() == "":
		return "No folder was given."
	var f := dir.path_join("pack.json")
	if not FileAccess.file_exists(f):
		return "That folder has no pack.json, so it is not a parts pack. Nothing was changed."
	var js := JSON.new()      # (not JSON.parse_string: a broken file is the player's mistake, not an engine error)
	var j = js.data if js.parse(FileAccess.get_file_as_string(f)) == OK else null
	if not (j is Dictionary):
		return "The pack.json in that folder could not be read. Nothing was changed."
	var v = j.get("pack_version", 0)
	if not (v is float or v is int) or int(v) < 0:
		return "The pack.json in that folder has no usable version number. Nothing was changed."
	if int(v) > MAX_VERSION:
		return "That parts pack is version %d; this game reads versions up to %d. Nothing was changed." % [int(v), MAX_VERSION]
	if not (j.get("bodies") is Dictionary) or (j.bodies as Dictionary).is_empty():
		return "The pack.json in that folder lists no bodies. Nothing was changed."
	return ""


## The folder saved in the game's user data ("" if none).
static func saved() -> String:
	var cf := ConfigFile.new()
	if cf.load(settings_path) != OK:
		return ""
	return str(cf.get_value("pack", "folder", ""))


static func save(dir: String) -> bool:
	var cf := ConfigFile.new()
	cf.load(settings_path)          # (keep anything else in the file)
	cf.set_value("pack", "folder", dir)
	return cf.save(settings_path) == OK


## The places a lyrian-mini-pack folder is looked for, in order.
static func places() -> Array:
	var out := []
	var proj := ProjectSettings.globalize_path("res://")
	if proj != "" and not proj.begins_with("res://"):
		out.append(proj.trim_suffix("/").get_base_dir().path_join(FOLDER))
	out.append(OS.get_executable_path().get_base_dir().path_join(FOLDER))
	out.append(OS.get_user_data_dir().path_join(FOLDER))
	return out


## The order, with every input given (the test calls this): {"dir": folder, "from": env/saved/beside/stand-in}.
static func pick(env_value: String, saved_value: String, beside: Array) -> Dictionary:
	if env_value != "" and check(env_value) == "":
		return {"dir": env_value, "from": "env"}
	if saved_value != "" and check(saved_value) == "":
		return {"dir": saved_value, "from": "saved"}
	for p in beside:
		if check(str(p)) == "":
			return {"dir": str(p), "from": "beside"}
	return {"dir": STAND_IN, "from": "stand-in"}


## The pack this game uses, from the real environment, settings and folders.
static func find() -> Dictionary:
	return pick(OS.get_environment(ENV).replace("\\", "/"), saved(), places())


## MiniWorkshop.default_pack's first value. Script runs (tests, tools) keep the stand-in, as before.
static func startup() -> String:
	var args := OS.get_cmdline_args()
	if args.has("--script") or args.has("-s"):
		source = "stand-in"
		return STAND_IN
	var found := find()
	source = str(found.from)
	if found.from == "stand-in":
		print("Parts pack: the small stand-in pack (no full pack folder found).")
	return str(found.dir)


static func is_stand_in(dir: String) -> bool:
	return dir.trim_suffix("/") == STAND_IN


## A chosen folder: checked, saved and made the pack in use. "" when it worked, else the plain reason.
static func choose(dir: String) -> String:
	dir = dir.replace("\\", "/").trim_suffix("/")
	var why := check(dir)
	if why != "":
		return why
	if not save(dir):
		return "The choice could not be saved in the game's settings. Nothing was changed."
	MiniWorkshop.default_pack = dir
	source = "chosen"
	just_chosen = "Full parts pack in use now: %s." % str(MiniAssembler.load_pack(dir).get("pack_name", dir.get_file()))
	return ""


## The stand-in line and its button. `on_chosen(dir)` runs after a good folder was chosen (rebuild with it).
## `on_wood`: light text (the creator's column stands on the wood; the builder on the parchment).
static func notice(on_chosen: Callable, on_wood := false) -> Control:
	var row := HBoxContainer.new()
	row.name = "PackNotice"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.name = "PackNoticeText"
	l.text = MESSAGE
	l.theme_type_variation = "Hint"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 160
	l.add_theme_color_override("font_color", Color("f0d890") if on_wood else Color("7a2a10"))
	row.add_child(l)
	var fd := FileDialog.new()
	fd.name = "PackFolderDialog"
	fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.title = "Choose the parts pack folder (the one holding pack.json)"
	fd.min_size = Vector2i(760, 480)
	row.add_child(fd)
	var on_dir := func(d: String) -> void:
		var err := choose(d)
		if err != "":
			l.text = err
			l.add_theme_color_override("font_color", Color("ff9a80") if on_wood else Color("b01808"))
			return
		on_chosen.call(MiniWorkshop.default_pack)
	fd.dir_selected.connect(on_dir)
	row.set_meta("try_folder", on_dir)      # (the test answers the picker through this)
	var b := UiTheme.button("Choose pack folder...", "", func(): fd.popup_centered())
	b.name = "PackChoose"
	b.tooltip_text = "The full parts pack is a folder holding pack.json. Chosen once, it is remembered."
	row.add_child(b)
	return row

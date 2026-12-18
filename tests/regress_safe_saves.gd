extends "res://tests/regress_weapon_groups.gd"
## PRIVATE BUILD 2026-12-18 (safe saves; code by Claude Opus): Save table and the campaign files are written
## to a temporary file and renamed over the old one, the old one is kept as <name>.bak, a failed save leaves
## the old file as it was and says so, and the 20-second campaign autosave skips files that have not changed.
## Played on the real table. Written so it also runs (and fails check by check) on the game from before,
## which has no rules/safe_file.gd.

var base := ""
var safe = null          # rules/safe_file.gd, or null on the old game


func run() -> void:
	create_timer(240.0).timeout.connect(func():
		print("FAIL: timed out")
		print("Safe saves: %d passed, %d failed" % [passed, failed + 1])
		quit(1))
	if ResourceLoader.exists("res://rules/safe_file.gd"):
		safe = load("res://rules/safe_file.gd")
	check(safe != null, "set-up: rules/safe_file.gd is there")
	base = OS.get_user_data_dir().path_join("safe-saves-%d" % Time.get_unix_time_from_system())
	DirAccess.make_dir_recursive_absolute(base)
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	for t in d.tokens:
		t.erase("character")
	table.apply_state_dict(d)
	for part in [table_saves, table_failures, campaign_saves, autosave_skip, autosave_failure]:
		await part.call()
	root.get_node("/root/Session").campaign = null
	print("Safe saves: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


# ---------------------------------------------------------------- helpers

func put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func text_of(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<missing>"


## Temporary files left in a folder.
func leftovers(folder: String) -> Array:
	return Array(DirAccess.get_files_at(folder)).filter(func(n): return str(n).ends_with(".tmp"))


func log_text() -> String:
	return table.log_label.get_parsed_text()


func tokens_in(path: String) -> int:
	var j = JSON.parse_string(text_of(path))
	return (j.get("tokens", []) as Array).size() if typeof(j) == TYPE_DICTIONARY else -1


## Make the next write fail at `step` (only possible with rules/safe_file.gd).
func fail_next(step: String) -> bool:
	if safe == null:
		return false
	safe.fail_next(step)
	return true


# ---------------------------------------------------------------- 1. Save table

func table_saves() -> void:
	var folder := base.path_join("tables")
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("keep.json")
	put(path, "OLD TABLE")
	var got: String = table.save_table(path)
	check(got == path, "save table: returns the file it saved")
	check(tokens_in(path) == table.state.tokens.size() and tokens_in(path) > 0, "save table: the new file holds this table")
	check(text_of(path + ".bak") == "OLD TABLE", "save table: the previous file is kept as keep.json.bak")
	check(leftovers(folder).is_empty(), "save table: no .tmp file is left behind")
	var first := text_of(path)
	table.state.next_id += 1
	table.save_table(path)
	check(text_of(path + ".bak") == first, "save table again: .bak now holds the save before (one backup, refreshed)")
	check(not FileAccess.file_exists(path + ".bak.bak"), "save table again: still one backup")
	check(leftovers(folder).is_empty(), "save table again: no .tmp file is left behind")


func table_failures() -> void:
	var folder := base.path_join("tables-fail")
	DirAccess.make_dir_recursive_absolute(folder)
	# the file cannot be replaced (read-only): old file stays, log says so
	var locked := folder.path_join("locked.json")
	put(locked, "LOCKED TABLE")
	FileAccess.set_read_only_attribute(locked, true)
	var lines := log_text().count("Could not save table")
	var got: String = table.save_table(locked)
	FileAccess.set_read_only_attribute(locked, false)
	check(got == "", "save table onto a read-only file: reports failure (returns no path)")
	check(text_of(locked) == "LOCKED TABLE", "save table onto a read-only file: the old file is untouched")
	check(log_text().count("Could not save table") == lines + 1, "save table onto a read-only file: one line in the table log")
	check(leftovers(folder).is_empty(), "save table onto a read-only file: no .tmp file is left behind")
	# a short write, a temporary file that cannot be opened, a rename that fails
	for step in ["write", "open", "rename"]:
		var path := folder.path_join("fail-%s.json" % step)
		put(path, "OLD " + step)
		lines = log_text().count("Could not save table")
		var armed := fail_next(step)
		got = table.save_table(path) if armed else path
		check(armed and got == "", "save table, %s fails: reports failure" % step)
		check(text_of(path) == "OLD " + step, "save table, %s fails: the old file is untouched" % step)
		check(armed and log_text().count("Could not save table") == lines + 1, "save table, %s fails: one line in the table log" % step)
		check(leftovers(folder).is_empty(), "save table, %s fails: no .tmp file is left behind" % step)


# ---------------------------------------------------------------- 2. campaign files

func new_campaign(folder: String) -> Campaign:
	var c := Campaign.new()
	c.dir = base.path_join(folder)
	c.id = folder
	c.name = "Safe saves " + folder
	c.scenes = [{"id": "s1", "name": "First"}]
	c.current_scene = "s1"
	DirAccess.make_dir_recursive_absolute(c.dir.path_join("scenes"))
	return c


func campaign_saves() -> void:
	var c := new_campaign("camp")
	var cj := c.dir.path_join("campaign.json")
	put(cj, "OLD CAMPAIGN")
	var r = c.call("save")
	check(typeof(r) == TYPE_INT and r == OK, "campaign save: returns OK")
	check(text_of(cj).contains("Safe saves camp"), "campaign save: the new file holds the campaign")
	check(text_of(cj + ".bak") == "OLD CAMPAIGN", "campaign save: the previous file is kept as campaign.json.bak")
	check(leftovers(c.dir).is_empty(), "campaign save: no .tmp file is left behind")
	var sp := c.scene_path("s1")
	put(sp, "OLD SCENE")
	r = c.call("save_scene", "s1", table.state.to_dict())
	check(typeof(r) == TYPE_INT and r == OK, "scene save: returns OK")
	check(tokens_in(sp) == table.state.tokens.size(), "scene save: the new file holds the table")
	check(text_of(sp + ".bak") == "OLD SCENE", "scene save: the previous file is kept as s1.json.bak")
	check(leftovers(c.dir.path_join("scenes")).is_empty(), "scene save: no .tmp file is left behind")
	# failures: returned as an error, old file untouched
	FileAccess.set_read_only_attribute(cj, true)
	var before := text_of(cj)
	c.name = "Changed"
	r = c.call("save")
	FileAccess.set_read_only_attribute(cj, false)
	check(typeof(r) == TYPE_INT and r != OK, "campaign save onto a read-only file: returns an error (it used to be dropped)")
	check(text_of(cj) == before, "campaign save onto a read-only file: the old file is untouched")
	check(leftovers(c.dir).is_empty(), "campaign save onto a read-only file: no .tmp file is left behind")
	var armed := fail_next("write")
	r = c.call("save_scene", "s1", {"broken": true}) if armed else null
	check(typeof(r) == TYPE_INT and r != OK, "scene save, short write: returns an error")
	check(tokens_in(sp) == table.state.tokens.size(), "scene save, short write: the old file is untouched")
	check(leftovers(c.dir.path_join("scenes")).is_empty(), "scene save, short write: no .tmp file is left behind")


# ---------------------------------------------------------------- 3. the 20-second autosave

func stamp(path: String) -> int:
	return FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else -1


func autosave() -> void:
	table.camp_ui._process(table.camp_ui.AUTOSAVE + 0.5)


func autosave_skip() -> void:
	var c := new_campaign("auto")
	root.get_node("/root/Session").campaign = c
	var cj := c.dir.path_join("campaign.json")
	var sp := c.scene_path("s1")
	autosave()
	check(FileAccess.file_exists(cj) and FileAccess.file_exists(sp), "autosave: writes the campaign and its scene")
	# on its first frames the AI GM helper fills its default settings into the campaign (a real change):
	# let that happen and be saved before timing the unchanged autosave
	for i in 5:
		await process_frame
	autosave()
	var t1 := [stamp(cj), stamp(sp)]
	var n1: int = safe.write_count() if safe else -1
	await create_timer(2.2).timeout       # file times count whole seconds
	autosave()
	check(stamp(cj) == t1[0], "autosave, nothing changed: campaign.json is not written again")
	check(stamp(sp) == t1[1], "autosave, nothing changed: the scene file is not written again")
	check(safe != null and safe.write_count() == n1, "autosave, nothing changed: no file written (write counter)")
	c.notes.append({"id": c.new_id(), "at": 0, "session": 0, "text": "changed"})
	table.state.next_id += 1
	await create_timer(2.2).timeout
	autosave()
	check(stamp(cj) > t1[0] and text_of(cj).contains("changed"), "autosave, campaign changed: campaign.json is written")
	check(stamp(sp) > t1[1], "autosave, table changed: the scene file is written")
	check(safe != null and safe.write_count() == n1 + 2, "autosave, both changed: two files written (write counter)")
	check(leftovers(c.dir).is_empty() and leftovers(c.dir.path_join("scenes")).is_empty(), "autosave: no .tmp file is left behind")


func autosave_failure() -> void:
	var c: Campaign = root.get_node("/root/Session").campaign
	var cj := c.dir.path_join("campaign.json")
	var before := text_of(cj)
	c.name = "Changed again"
	FileAccess.set_read_only_attribute(cj, true)
	var lines := log_text().count("Campaign not saved")
	autosave()
	autosave()
	FileAccess.set_read_only_attribute(cj, false)
	check(text_of(cj) == before, "autosave onto a read-only campaign.json: the old file is untouched")
	check(log_text().count("Campaign not saved") == lines + 1, "autosave failure: one line in the table log (not one every 20 s)")
	autosave()
	check(text_of(cj).contains("Changed again"), "autosave after the file is writable again: saved")

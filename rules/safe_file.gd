extends RefCounted
## PRIVATE BUILD 2026-12-18 (safe saves; code by Claude Opus): one way to save a text file without
## risking the copy already on disk. Used by Save table (ui/table/table.gd save_table) and by the
## campaign (rules/campaign.gd save, save_scene).
##
##   1. the text goes to a temporary file beside the target (<name>.<process>-<time>.tmp);
##   2. it is checked: opened, every byte written, no file error;
##   3. the file on disk now is copied to <name>.bak (one backup, replaced each save);
##   4. the temporary file is renamed over the target.
## Any failure removes the temporary file, leaves the target as it was, and returns the error, with a
## plain reason in last_error. The Creator already saves characters this way (creator.gd _write_character).
##
## only_if_changed: skip the write when the text is the same as the last good save of that file by
## this game (and the file is still there). The campaign autosave uses it.

static var last_error := ""      # why the last write failed ("" after a good one)
static var writes := 0           # files actually replaced so far (the tests count it)
static var fail_step := ""       # tests only: "open", "write" or "rename" makes the NEXT write fail there
static var _saved := {}          # path -> md5 of the text last written there


static func write_text(path: String, text: String, only_if_changed := false) -> Error:
	var sum := text.md5_text()
	if only_if_changed and str(_saved.get(path, "")) == sum and FileAccess.file_exists(path):
		return OK
	var step := fail_step
	fail_step = ""
	last_error = ""
	var pending := "%s.%d-%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var file: FileAccess = null if step == "open" else FileAccess.open(pending, FileAccess.WRITE)
	if file == null:
		var open_err := ERR_FILE_CANT_OPEN if step == "open" else FileAccess.get_open_error()
		return _failed(path, "could not open a temporary file beside it", open_err)
	var stored := file.store_string(text) and step != "write"
	file.flush()
	var err := file.get_error()
	var size := file.get_length()
	file.close()
	if not stored or err != OK or size != text.to_utf8_buffer().size():
		DirAccess.remove_absolute(pending)
		return _failed(path, "not all of it was written", err if err != OK else ERR_FILE_CANT_WRITE)
	if FileAccess.file_exists(path) and DirAccess.copy_absolute(path, path + ".bak") != OK:
		push_warning("Save: could not refresh the backup %s.bak (the save goes on)" % path.get_file())
	err = ERR_FILE_CANT_WRITE if step == "rename" else DirAccess.rename_absolute(pending, path)
	if err != OK:
		DirAccess.remove_absolute(pending)
		return _failed(path, "could not replace the old file", err)
	_saved[path] = sum
	writes += 1
	return OK


## Tests only: make the next write fail at "open", "write" or "rename".
static func fail_next(step: String) -> void:
	fail_step = step


## Tests only: how many files have been replaced so far.
static func write_count() -> int:
	return writes


static func _failed(path: String, why: String, err: Error) -> Error:
	if err == OK:
		err = FAILED
	last_error = "%s: %s (%s)" % [path.get_file(), why, error_string(err)]
	push_warning("Save failed: " + last_error)
	return err

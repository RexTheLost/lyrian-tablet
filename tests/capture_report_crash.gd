extends SceneTree
## The report box after a crash: the log tick box, "Show what's sent", and scrubbed paths.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_report_crash.gd

var fails := 0
const OUT := "D:/AI/scratch/tmp/at_report_crash"


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1200, 800)
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _run() -> void:
	await frames(5)
	var home := OS.get_environment("USERPROFILE").replace(char(92), "/")
	var keep := FileAccess.get_file_as_string(AppLog.crash_path()) if FileAccess.file_exists(AppLog.crash_path()) else ""
	var f := FileAccess.open(AppLog.crash_path(), FileAccess.WRITE)
	f.store_string("[01:00:00] === Lyrian Tablet test\n[01:00:01] ERROR: can't open " + home + "/Pictures/map.png\n[01:00:02] SCRIPT ERROR: boom")
	f.close()
	AppLog.crashed_last_time = true
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var box := ReportBox.open(host, "test")
	await frames(4)
	ok(box.crash_box.is_inside_tree() and box.crash_box.button_pressed, "after a crash the box offers the log, ticked")
	var shown: TextEdit = null
	var peek: Button = null
	for n in box.find_children("*", "", true, false):
		if n is TextEdit and not n.editable:
			shown = n
		if n is Button and n.text == "Show what's sent":
			peek = n
	ok(shown != null and not shown.visible, "the log lines are hidden at first")
	peek.pressed.emit()
	await frames(3)
	ok(shown.visible and shown.text.contains("<home>/Pictures") and not shown.text.contains(home), "Show what's sent shows the scrubbed lines")
	root.get_texture().get_image().save_png(OUT + "/report_crash.png")
	box.crash_box.button_pressed = false
	ok(not box.crash_box.button_pressed, "the player can untick it")
	AppLog.crashed_last_time = false
	if keep != "":
		var k := FileAccess.open(AppLog.crash_path(), FileAccess.WRITE)
		k.store_string(keep)
		k.close()
	print("report crash capture: %d failed" % fails)
	quit()

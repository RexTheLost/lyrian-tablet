extends SceneTree
## Window check for the Start combat window with many tokens (bug fix 2026-12-18; Claude Opus).
## Puts N wolves on a fresh table, opens Start combat and checks that the whole window and its
## "Roll initiative and start" button are on the screen, then presses the button and checks that
## combat started. Run in a real window, e.g.
##   Godot --resolution 1280x720 --path <game> --script res://tests/shot_start_combat_many.gd -- <png or -> 17 40
## Fails on the game from before the fix (the button is below the bottom edge from about 15 tokens).

var passed := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: " + what)


func _initialize() -> void:
	run.call_deferred()


func find_button(n: Node, text: String) -> Button:
	if n is Button and n.text == text and n.is_visible_in_tree():
		return n
	for c in n.get_children():
		var b := find_button(c, text)
		if b:
			return b
	return null


func run() -> void:
	create_timer(240.0).timeout.connect(func():
		print("FAIL: timed out")
		quit(1))
	var args := OS.get_cmdline_user_args()
	var png := args[0] if args.size() > 0 and args[0] != "-" else ""      # "-": no pictures
	var counts := []
	for a in args.slice(1):
		if a.is_valid_int():
			counts.append(int(a))
	if counts.is_empty():
		counts = [17, 40]
	for n in counts:
		var table: Node = load("res://ui/table/table.tscn").instantiate()
		root.add_child(table)
		for i in 8:
			await process_frame
		for i in n:
			table.add_monster("wolf", "enemy")
		check(table.state.tokens.size() == n, "%d tokens on the table (%d)" % [n, table.state.tokens.size()])
		table._start_combat_dialog()
		for i in 6:
			await process_frame
		var screen := root.get_visible_rect()
		var go := find_button(root, "Roll initiative and start")
		var cancel := find_button(root, "Cancel")
		check(go != null, "%d tokens: the Roll initiative button exists" % n)
		if go == null:
			table.queue_free()
			continue
		var panel := go.get_parent()
		while panel and not panel is PanelContainer:
			panel = panel.get_parent()
		var pr: Rect2 = (panel as Control).get_global_rect()
		var gr := go.get_global_rect()
		print("window %s, canvas %s, tokens %d: panel %s, Roll button %s, Cancel %s" % [
			root.size, screen.size, n, pr, gr, cancel.get_global_rect() if cancel else "none"])
		check(screen.encloses(gr), "%d tokens: the Roll initiative button is on the screen (%s in %s)" % [n, gr, screen])
		check(cancel != null and screen.encloses(cancel.get_global_rect()), "%d tokens: Cancel is on the screen" % n)
		check(screen.encloses(pr), "%d tokens: the whole Start combat window is on the screen (%s)" % [n, pr])
		var boxes := []
		_boxes(panel, boxes)
		check(boxes.size() == n, "%d tokens: one surprised box per token (%d)" % [n, boxes.size()])
		var sc := _scroll(panel)
		if n >= 17:
			check(sc != null and sc.get_v_scroll_bar().visible, "%d tokens: the token list scrolls" % n)
		if png != "":
			await process_frame
			var p := png.get_basename() + "_%d.png" % n
			root.get_texture().get_image().save_png(p)
			print("SHOT " + p)
		# the last box can be reached by scrolling and ticked
		if sc:
			sc.ensure_control_visible(boxes[-1])
			for i in 3:
				await process_frame
			check(screen.encloses(boxes[-1].get_global_rect()), "%d tokens: the last box scrolls into view" % n)
		go.pressed.emit()
		for i in 4:
			await process_frame
		check(table.in_combat(), "%d tokens: combat started after Roll initiative" % n)
		root.remove_child(table)
		table.free()
		await process_frame
	print("Start combat window: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _boxes(n: Node, out: Array) -> void:
	if n is CheckBox and str(n.text).ends_with(" surprised"):
		out.append(n)
	for c in n.get_children():
		_boxes(c, out)


func _scroll(n: Node) -> ScrollContainer:
	if n is ScrollContainer:
		return n
	for c in n.get_children():
		var s := _scroll(c)
		if s:
			return s
	return null

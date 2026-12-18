extends SceneTree
## PRIVATE BUILD 2026-12-17 (builder pieces, piece 2; Claude Opus). The live mini in the character creator:
## it stands beside the steps and follows race, class and equipment; it has the builder's view controls (one shared
## piece, MiniPreview); typing and stepping do not rebuild it, only a real change does (measured); the view stays
## through rebuilds; on a short screen it folds away.
##   godot --headless --path <copy> --script res://tests/regress_creator_preview.gd -- <pack>

var passed := 0
var failed := 0
var pack := {}
var dir := ""
var host: Control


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
	pack = MiniAssembler.load_pack(dir)
	MiniWorkshop.default_pack = dir
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads (%s)" % dir)
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	await test_preview_follows()
	await test_short_screen()
	test_aim_outside_tree()
	print("CREATOR PREVIEW: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _wait(s: float) -> void:
	await create_timer(s).timeout


func test_preview_follows() -> void:
	var cr = load("res://ui/creator/creator.tscn").instantiate()
	host.add_child(cr)
	await process_frame
	var p := CreatorMini.of(cr)
	check(p != null, "the creator has the mini column")
	if p == null:
		return
	check(p.is_visible_in_tree() and not p.folded, "on a 1600 x 900 screen the mini stands beside the steps")
	check(p.preview is MiniPreview, "it is the builder's own preview piece (MiniPreview)")
	for b in ["TurnLeft", "TurnRight", "ZoomIn", "ZoomOut", "ViewUp", "ViewDown", "ResetView", "AutoTurn"]:
		check(p.find_child(b, true, false) != null, "the creator preview has %s" % b)
	check(p.find_child("MiniMoves", true, false) != null, "and Try its moves")
	await _wait(0.5)
	check(p.preview.model != null, "a mini shows from the start (the plain race and no class yet)")
	var sheet_x: float = (cr.content as Control).get_global_rect().end.x
	check(p.get_global_rect().position.x >= sheet_x - 2, "it stands right of the steps, not over them")
	# race and class change it
	var built0: int = p.built
	cr.b.set_race("chimera")
	cr.b.subrace_id = "catfolk"
	cr._refresh()
	await _wait(0.5)
	eq(p.built, built0 + 1, "choosing a race rebuilds it once")
	eq(str(p.shown_recipe.parts.get("ears", "")), "ears/ear-cat", "it is a catfolk now")
	var view_was := p.preview.view()
	p.preview.turn_by(1.0)
	p.preview.zoom_by(0.6)
	view_was = p.preview.view()
	cr.b.set_class_steps("pyromancer", 2)
	cr._refresh()
	await _wait(0.5)
	eq(p.built, built0 + 2, "choosing a class rebuilds it once")
	check(str(p.shown_recipe.parts.get("outfit", "")).begins_with("outfit/acolyte"), "a pyromancer wears a robe (%s)" % p.shown_recipe.parts.get("outfit", ""))
	check(p.preview.view()[1] == view_was[1] and p.preview.view()[2] == view_was[2], "the zoom and height stay through the rebuild")
	check(not p.preview.spin, "turned by hand, it stays still through the rebuild")
	# equipment: the table's dressing shows in the preview
	cr.b.items["longsword--one-handed-two-handed-"] = 1
	cr.b.items["shield"] = 1
	cr.b.equipped = {"main": "longsword--one-handed-two-handed-", "off": "", "shield": "shield", "armor": ""}
	cr._refresh()
	await _wait(0.5)
	eq(str(p.shown_recipe.parts.get("hand_r", "")), "hand/sword_long", "equipping a sword puts it in the mini's hand")
	eq(str(p.shown_recipe.parts.get("hand_l", "")), "hand/shield", "and the shield in the other")
	# typing does not rebuild
	var b1: int = p.built
	for i in 20:
		cr.b.name = "Typing test " + "x".repeat(i)
		cr._refresh()
	await _wait(0.5)
	eq(p.built, b1, "typing the name does not rebuild the mini")
	var us := 0.0
	for v in p.sig_us:
		us += v
	us /= maxf(1.0, p.sig_us.size())
	check(us < 3000.0, "checking for a change takes little time per keystroke (%.2f ms on average)" % (us / 1000.0))
	print("creator preview: change check %.3f ms on average over %d calls" % [us / 1000.0, p.sig_us.size()])
	# stepping through several races quickly builds once
	var b2: int = p.built
	for sub in ["dogfolk", "ratfolk", "rabbitfolk", "wolf-folk", "red-pandafolk"]:
		cr.b.subrace_id = sub
		cr._refresh()
		await process_frame
	await _wait(0.6)
	eq(p.built, b2 + 1, "stepping through five sub-races quickly builds the mini once")
	eq(str(p.shown_recipe.parts.get("ears", "")), "ears/ear-redpanda", "the last one shows")
	var ms := 0.0
	for v in p.build_ms:
		ms += v
	print("creator preview: %d builds, %.0f ms on average, %s" % [p.build_ms.size(), ms / maxf(1.0, p.build_ms.size()), str(p.build_ms)])
	# step to step: nothing changes, nothing is built
	var b3: int = p.built
	for i in cr.STEPS.size():
		cr._show_step(i)
		await process_frame
	await _wait(0.5)
	eq(p.built, b3, "going through the steps does not rebuild the mini")
	check(p.preview.model != null, "the mini is still there")
	# fold away and back
	p.set_folded(true)
	check(not p.preview.is_visible_in_tree(), "Hide mini folds it away")
	p.set_folded(false)
	check(p.preview.is_visible_in_tree(), "Show mini brings it back")
	cr.queue_free()
	await process_frame


func test_short_screen() -> void:
	root.content_scale_size = Vector2i(1067, 600)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.size = Vector2i(1067, 600)
	await process_frame
	var cr = load("res://ui/creator/creator.tscn").instantiate()
	host.add_child(cr)
	await process_frame
	var p := CreatorMini.of(cr)
	check(p.small, "a short screen gets the small mini column")
	check(p.folded, "folded away at first (a Show mini button)")
	check(p.get_combined_minimum_size().x <= 220, "folded, it takes little room (%d wide)" % p.get_combined_minimum_size().x)
	p.set_folded(false)
	await _wait(0.5)
	check(p.preview.model != null, "opened, the mini shows")
	check(p.float_panel.get_combined_minimum_size().y <= 600, "and fits the short screen's height (%d)" % p.float_panel.get_combined_minimum_size().y)
	await process_frame
	check(p.get_combined_minimum_size().x <= 230, "shown, it does not widen the column: it floats over the steps' edge (%d wide)" % p.get_combined_minimum_size().x)
	var fr: Rect2 = p.float_panel.get_global_rect() if p.float_panel else Rect2()
	check(p.float_panel != null and Rect2(Vector2.ZERO, root.get_visible_rect().size).encloses(fr), "and the floating mini is wholly on the screen (%s)" % fr)
	check(p.find_child("TurnLeft", true, false).is_visible_in_tree() and p.find_child("ResetView", true, false).is_visible_in_tree(), "with every view button still there")
	cr.queue_free()
	root.content_scale_size = Vector2i(0, 0)
	root.size = Vector2i(1600, 900)
	await process_frame


## (2026-12-17) The preview aims its camera before it is in the tree (when it is built and when a view is set):
## that must work without look_at() (an engine error there: "Node not inside tree"), and point the camera
## at the figure. matrix.py also fails any job whose log shows that error again.
func test_aim_outside_tree() -> void:
	var pv := MiniPreview.new(false, Vector2(200, 200), false)
	check(not pv.is_inside_tree(), "the test preview is outside the tree")
	for z in [0.3, 1.0]:
		pv.zoom = z
		pv.pan = 0.0
		pv._aim()
		var fwd := -pv.cam.transform.basis.z
		var to := (Vector3(0, pv.cam.position.y - 0.18 * z, 0) - pv.cam.position).normalized()
		check(fwd.dot(to) > 0.9999, "zoom %.1f: the camera looks at the figure outside the tree (%.5f)" % [z, fwd.dot(to)])
	pv.free()

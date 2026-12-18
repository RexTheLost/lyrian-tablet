extends SceneTree
const Layout := preload("res://ui/table/token_nameplates.gd")
var passed := 0
var failed := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL ", what)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.size = Vector2i(1600, 900)
	var cam := Camera3D.new()
	cam.fov = 45
	root.add_child(cam)
	var a := Label3D.new()
	var b := Label3D.new()
	for label in [a, b]:
		label.font_size = 26
		label.fixed_size = true
		label.pixel_size = 0.0008
		root.add_child(label)
	a.text = "Preview Performer\n90 / 90 HP"
	b.text = "Practice Target\n50 / 50 HP"
	var layout := Layout.new()
	a.position = cam.project_position(Vector2(770, 400), 5)
	b.position = cam.project_position(Vector2(809, 382), 5)
	var original := [a.position, b.position]
	check(Layout.screen_rect(a, cam).intersects(Layout.screen_rect(b, cam)), "default billboards overlap at adjacent projected anchors")
	layout.arrange(a, b, cam)
	check(not Layout.screen_rect(a, cam).intersects(Layout.screen_rect(b, cam)), "both labels get distinct bounds")
	check(a.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT and b.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT and a.visible and b.visible, "both names point outward from their own minis")
	check(a.position == original[0] and b.position == original[1], "layout never moves projected game pieces or picking coordinates")
	a.position = cam.project_position(Vector2(40, 325), 5)
	b.position = cam.project_position(Vector2(60, 317), 5)
	b.text += "\nBurning; Stagger"
	layout.arrange(a, b, cam)
	var ar := Layout.screen_rect(a, cam)
	var br := Layout.screen_rect(b, cam)
	check(not ar.intersects(br) and ar.position.x > -1 and br.position.x > -1, "edge labels stack within the viewport including multiline conditions")
	layout.arrange(a, null, cam)
	check(a.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and a.offset == Vector2.ZERO and b.offset == Vector2.ZERO, "ending hover restores native centered labels")
	b.position = cam.project_position(Vector2(800, 500), 5)
	layout.arrange(a, b, cam)
	check(a.offset == Vector2.ZERO and b.offset == Vector2.ZERO, "distant labels remain centered")
	b.position = a.position
	layout.arrange(a, b, cam)
	layout.arrange(a, b, null)
	check(a.offset == Vector2.ZERO and b.offset == Vector2.ZERO, "leaving the desktop camera restores native label layout")
	print("TOKEN NAMEPLATES: ", passed, " passed, ", failed, " failed.")
	quit(1 if failed else 0)

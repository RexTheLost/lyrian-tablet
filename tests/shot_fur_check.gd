extends SceneTree
## PROTOTYPE ONLY. Close-ups of saved minis to look for body (fur, skin) showing through clothes:
## front and back at rest, and front and back at the top of each arms-up move the mini carries.
## usage: godot --path <proto> --script res://tests/shot_fur_check.gd -- <out.png> <user:hash> ...

const CW := 300
const CH := 400
const VIEWS := [["idle", 0.0, 35.0], ["idle", 0.0, 215.0], ["attack", 0.45, 35.0], ["attack", 0.45, 215.0], ["cast_area", 0.5, 35.0], ["cast_area", 0.5, 215.0]]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		return _stop("give an output .png and at least one mini: -- <out.png> <user:hash> ...")
	if DisplayServer.get_name() == "headless":
		return _stop("pictures need a window. Run it without --headless (check.py does that for shot_ scripts).")
	for ri in range(1, args.size()):
		if not UserMinis.has(UserMinis.hash_of(args[ri])):
			return _stop("no saved mini %s in %s" % [args[ri], UserMinis.dir()])
	var cells := []
	for ri in range(1, args.size()):
		var id: String = args[ri]
		var info := UserMinis.info(id)
		for vi in VIEWS.size():
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color("30343c")
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color("c0c0c0")
			e.ambient_light_energy = 0.7
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-45, -20, 0)
			vp.add_child(sun)
			var holder := Node3D.new()
			holder.rotation_degrees.y = float(VIEWS[vi][2])
			vp.add_child(holder)
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(UserMinis.instantiate(id), 1, 0.0, info.get("anims", {}))
			var role: String = VIEWS[vi][0]
			var clip := str(tm.clips.get(role, info.get("anims", {}).get(role, "")))
			if tm.anim and clip != "" and tm.anim.has_animation(clip):
				tm.anim.play(clip)
				tm.anim.seek(tm.anim.get_animation(clip).length * float(VIEWS[vi][1]), true)
				tm.anim.pause()
				tm.set_process(false)
			else:
				clip = "(none)"
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.15
			cam.position = Vector3(0, 0.52, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = "%s\n%s %s" % [info.get("name", id) if vi == 0 else "", clip.get_slice("|", clip.get_slice_count("|") - 1), "front" if float(VIEWS[vi][2]) < 90 else "back"]
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 14)
			vp.add_child(lab)
			cells.append([vp, Vector2i(vi * CW, (ri - 1) * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * VIEWS.size(), CH * (args.size() - 1), false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	var err := sheet.save_png(args[0])
	if err != OK:
		return _stop("could not write %s (%s)" % [args[0], error_string(err)])
	print("DONE")
	quit(0)


## Say why, and end with a failing exit code. (A script error alone leaves the engine running.)
func _stop(why: String) -> void:
	printerr("shot_fur_check: ", why)
	quit(2)

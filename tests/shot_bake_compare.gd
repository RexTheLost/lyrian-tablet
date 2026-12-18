extends SceneTree
## PROTOTYPE ONLY. One recipe baked at full weight and baked down to a triangle target, side by
## side: close (front, back) and at table size. Both go through the bake and are read back the way
## the table reads a mini.
## usage: godot --path <proto> --script res://tests/shot_bake_compare.gd -- <pack_dir> <out_png> <out_json> <target> <body> <slot=part> ...

const CW := 420
const CH := 620


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var parts := {}
	for a in args.slice(5):
		parts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var report := {"parts": parts, "body": args[4], "target": int(args[3])}
	var bakes := []
	for target in [0, int(args[3])]:
		var m := MiniAssembler.assemble(pack, dir, {"body": args[4], "parts": parts})
		var st := {}
		var t0 := Time.get_ticks_msec()
		var bytes := MiniAssembler.bake(m, st, 1.0, target)
		st["ms"] = Time.get_ticks_msec() - t0
		st["bytes"] = bytes.size()
		m.free()
		report["full" if target == 0 else "reduced"] = st
		bakes.append([bytes, st])
	var cells := []
	var views := [["front", 15.0, 1.25, 0.56], ["back", 195.0, 1.25, 0.56], ["chest, close", 15.0, 0.5, 0.72], ["table size", 30.0, 5.0, 0.5]]
	for bi in 2:
		for vi in views.size():
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color("23252e") if bi == 0 else Color("292b35")
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color("9aa3b8")
			e.ambient_light_energy = 0.6
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-50, -30, 0)
			vp.add_child(sun)
			var model := PictureMini.glb_to_scene(bakes[bi][0])
			PictureMini.use_vertex_colours(model)
			var holder := Node3D.new()
			holder.rotation_degrees.y = views[vi][1]
			holder.add_child(model)
			vp.add_child(holder)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = views[vi][2]
			cam.position = Vector3(0, views[vi][3], 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			var st: Dictionary = bakes[bi][1]
			lab.text = "%s\n%s" % [("FULL: %d triangles, %.2f MB" if bi == 0 else "REDUCED: %d triangles, %.2f MB") % [st.tris, st.bytes / 1048576.0], views[vi][0]] if vi == 0 else str(views[vi][0])
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 16)
			vp.add_child(lab)
			cells.append([vp, Vector2i(vi * CW, bi * CH)])
	for k in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * views.size(), CH * 2, false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	var f := FileAccess.open(args[2], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("BAKE ", JSON.stringify(report))
	quit(0)

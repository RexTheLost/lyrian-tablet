extends SceneTree
## PROTOTYPE ONLY. Runs the author's "standee" route (PictureMini.cutout -> standee_scene ->
## scene_to_glb) on our own pictures and shows each result from the front, three-quarter and side.
## Fully offline; no download, no key.
## usage: godot --path <proto> --script res://tests/shot_standee.gd -- <out_png> <report.json> <picture> [<picture> ...]

const CW := 300
const CH := 380
const YAWS := [0.0, 40.0, 90.0]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var pics := args.slice(2)
	var cells := []
	var report := []
	for pi in pics.size():
		var src := Image.load_from_file(pics[pi])
		var t0 := Time.get_ticks_msec()
		var pic := PictureMini.cutout(src)
		var sc := PictureMini.standee_scene(pic)
		var bytes := PictureMini.scene_to_glb(sc)
		var took := Time.get_ticks_msec() - t0
		sc.free()
		var tris := 0
		var probe := PictureMini.glb_to_scene(bytes)
		for mi in MiniAssembler._meshes(probe):
			for s in (mi as MeshInstance3D).mesh.get_surface_count():
				var arr := (mi as MeshInstance3D).mesh.surface_get_arrays(s)
				tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if arr[Mesh.ARRAY_INDEX] != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		var rig := AutoRig.rig(probe, "biped")
		report.append({"picture": pics[pi].get_file(), "source_px": [src.get_width(), src.get_height()], "cutout_px": [pic.get_width(), pic.get_height()], "ms": took, "glb_bytes": bytes.size(), "tris": tris, "autorig_returns_model": rig != null})
		probe.free()
		for vi in YAWS.size():
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color(0.15, 0.15, 0.18) if (pi + vi) % 2 == 0 else Color(0.17, 0.17, 0.2)
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color(0.7, 0.7, 0.75)
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-35, 30, 0)
			vp.add_child(sun)
			var m := PictureMini.glb_to_scene(bytes)
			m.rotation_degrees.y = float(YAWS[vi])
			vp.add_child(m)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.25
			cam.position = Vector3(0, 0.5, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = pics[pi].get_file().get_basename().left(26) if vi == 0 else ["", "turned 40", "from the side"][vi]
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 14)
			lab.add_theme_color_override("font_color", Color(0.95, 0.9, 0.75))
			vp.add_child(lab)
			cells.append([vp, Vector2i((pi % 2) * CW * 3 + vi * CW, (pi / 2) * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * 6, CH * ((pics.size() + 1) / 2), false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.1, 0.1, 0.12))
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[0])
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("SHOT ", args[0], " ", JSON.stringify(report))
	quit(0)

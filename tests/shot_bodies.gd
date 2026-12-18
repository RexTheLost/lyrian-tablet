extends SceneTree
## PROTOTYPE ONLY. A row of built figures (front and side), each from a recipe given on the command
## line, with its triangle count and size. For checking new bodies (heavy, long) in the builder's code.
## usage: godot --path <proto> --script res://tests/shot_bodies.gd -- <pack_dir> <out_png> <out_json> <label|body|slot=part,slot=part> ...

const CW := 300
const CH := 420


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var specs := args.slice(3)
	var cells := []
	var report := []
	for i in specs.size():
		var bits := specs[i].replace("~", " ").split("|")
		var parts := {}
		if bits.size() > 2:
			for kv in bits[2].split(",", false):
				parts[kv.get_slice("=", 0)] = kv.get_slice("=", 1)
		var probe := MiniAssembler.assemble(pack, dir, {"body": bits[1], "parts": parts})
		var notes := MiniAssembler.notes.duplicate()
		var tris := 0
		var box := AABB()
		if probe:
			root.add_child(probe)
			box = TokenMini._bounds(probe)
			for mi in MiniAssembler._meshes(probe):
				for s in (mi as MeshInstance3D).mesh.get_surface_count():
					var arr := (mi as MeshInstance3D).mesh.surface_get_arrays(s)
					tris += ((arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if arr[Mesh.ARRAY_INDEX] != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
			root.remove_child(probe)
			probe.free()
		report.append({"label": bits[0], "body": bits[1], "parts": parts, "built": probe != null, "tris": tris, "height": snappedf(box.size.y, 0.001), "wide": snappedf(box.size.x, 0.001), "deep": snappedf(box.size.z, 0.001), "lowest": snappedf(box.position.y, 0.001), "notes": notes})
		for v in 2:
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color("23252e") if i % 2 == 0 else Color("292b35")
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color("9aa3b8")
			e.ambient_light_energy = 0.6
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-50, -30, 0)
			vp.add_child(sun)
			var m := MiniAssembler.assemble(pack, dir, {"body": bits[1], "parts": parts})
			if m:
				var holder := Node3D.new()
				holder.rotation_degrees.y = 20 if v == 0 else 90
				holder.add_child(m)
				vp.add_child(holder)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.45
			cam.position = Vector3(0, 0.56, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = ("%s\n%d triangles, %.2f tall" % [bits[0], tris, box.size.y]) if v == 0 else "side"
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 15)
			vp.add_child(lab)
			cells.append([vp, Vector2i(i * CW, v * CH)])
	for k in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * specs.size(), CH * 2, false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	var f := FileAccess.open(args[2], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	for r in report:
		print("FIG ", JSON.stringify(r))
	quit(0)

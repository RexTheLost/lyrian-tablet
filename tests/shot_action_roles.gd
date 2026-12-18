extends SceneTree
## PROTOTYPE ONLY. Figures saved the way the builder's Save does, then shown through his loader and
## TokenMini: the attack and the fall, frame by frame. One row per figure.
## ACTION ROLES: each row is one figure and one action, named as the table's hook names it
## (a list of roles, most specific first); the mini plays the first it has, else its plain attack.
## usage: godot --path <proto> --script res://tests/shot_action_roles.gd -- <pack_dir> <out_png> <out_json> <moves folder, or - for the pack's own> <label|body|slot=part,...|role+role|fallback> ...
## ("~" in a label stands for a space)

const CW := 250
const CH := 330
const ROLES := [0.0, 0.15, 0.3, 0.42, 0.52, 0.62, 0.75, 0.9]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	if args[3] != "-":
		MiniAssembler.moves_dir = args[3]
	var report := []
	var cells := []
	for ri in range(4, args.size()):
		var bits := args[ri].replace("~", " ").split("|")
		var parts := {}
		for kv in bits[2].split(",", false):
			parts[kv.get_slice("=", 0)] = kv.get_slice("=", 1)
		var res := MiniParts.save_recipe(pack, dir, {"body": bits[1], "parts": parts, "paint": "defaults"}, bits[0], 1.0)
		var row := {"name": bits[0], "saved": not res.has("error")}
		if res.has("error"):
			report.append(row)
			continue
		var st: Dictionary = res.stats
		var ask: Array = Array(bits[3].split("+", false)) if bits.size() > 3 and bits[3] != "-" else []
		var fb: String = ("" if bits[4] == "none" else bits[4]) if bits.size() > 4 else "attack"
		row.merge({"asked": ask, "fallback": fb, "moves_in_file": st.get("moves", []), "moves_file": st.get("moves_file", ""), "anims": UserMinis.info(str(res.id)).get("anims", {}), "clips": st.get("clips", [])})
		row.merge({"rigged": res.skinned, "why_still": res.why, "bytes": res.bytes, "tris_before": st.get("tris_before", 0), "tris": st.get("tris", 0)})
		for ci in ROLES.size():
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color("15161c") if (ri + ci) % 2 == 0 else Color("1a1b22")
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color("9aa3b8")
			e.ambient_light_energy = 0.55
			e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-55, -35, 0)
			sun.light_energy = 1.1
			vp.add_child(sun)
			var holder := Node3D.new()
			holder.rotation_degrees.y = 55
			vp.add_child(holder)
			var base := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.42
			cyl.bottom_radius = 0.44
			cyl.height = 0.08
			base.mesh = cyl
			base.position.y = 0.04
			var bm := StandardMaterial3D.new()
			bm.albedo_color = Color("4f8fe0").darkened(0.25)
			base.material_override = bm
			holder.add_child(base)
			var model := UserMinis.instantiate(str(res.id))
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(model, 1, 0.08, UserMinis.info(str(res.id)).get("anims", {}))
			row["roles_found"] = tm.clips.keys()
			row["height_on_table"] = snappedf(tm.height, 0.001)
			tm.act(ask, fb)
			var role := str(tm.anim.assigned_animation) if tm.anim else ""
			row["played"] = role
			if tm.anim and role != "":
				tm.anim.play(role)
				tm.anim.seek(tm.anim.get_animation(role).length * minf(float(ROLES[ci]), 0.999), true)
				tm.anim.pause()
				tm.set_process(false)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.7
			cam.position = Vector3(0, 0.6, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			var head := "%s\n%s, %d triangles, %.2f MB\n" % [bits[0], "RIGGED" if res.skinned else "STILL (%s)" % res.why, int(st.get("tris", 0)), int(res.bytes) / 1048576.0]
			lab.text = ((head + "asked: %s
" % ", ".join(ask)) if ci == 0 else "") + "%s  %d %%" % [role.get_slice("|", role.get_slice_count("|") - 1), int(float(ROLES[ci]) * 100)]
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 13)
			vp.add_child(lab)
			cells.append([vp, Vector2i(ci * CW, (ri - 4) * CH)])
		report.append(row)
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * ROLES.size(), CH * (args.size() - 4), false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	var f := FileAccess.open(args[2], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("DONE")
	quit(0)

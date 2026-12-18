extends SceneTree
## PROTOTYPE ONLY. Two ways of rigging the same figure, side by side, through the author's real
## path: UserMinis.import_file -> UserMinis.instantiate -> TokenMini.setup (which finds the clips).
##   left  = a mini that arrives already rigged on his skeleton (the parts chat's test file)
##   right = a static mini built from parts, rigged by his AutoRig
## Each clip is shown at three moments, on his base, with the table's light.
## usage: godot --path <proto> --script res://tests/shot_rig_compare.gd -- <rigged.glb> <pack_dir> <out_png> <report.json> <body> [slot=part ...]

const CW := 250
const CH := 330
const MOMENTS := [0.15, 0.5, 0.85]
const ROLES := ["idle", "walk", "attack", "hit", "down"]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var report := {}
	# left: the pre-rigged file, by his import
	var imp := UserMinis.import_file(args[0])
	report["import"] = imp
	var left_id := str(imp.get("id", ""))
	report["left_animations"] = Array(UserMinis.animations(left_id)) if left_id != "" else []
	report["left_meta"] = UserMinis.meta(UserMinis.hash_of(left_id)) if left_id != "" else {}
	report["left_bytes"] = FileAccess.get_file_as_bytes(args[0]).size()
	# right: built static from parts, then his AutoRig, saved the way his picture panel saves
	var dir: String = args[1]
	var pack := MiniAssembler.load_pack(dir)
	var parts := {}
	for a in args.slice(5):
		parts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var m := MiniAssembler.assemble(pack, dir, {"body": args[4], "parts": parts})
	var bytes := MiniAssembler.bake(m, {}, 1.0)
	m.free()
	report["static_bytes"] = bytes.size()
	var st_scene := PictureMini.glb_to_scene(bytes)
	PictureMini.use_vertex_colours(st_scene)
	var rigged := AutoRig.rig(st_scene, "biped")
	st_scene.free()
	var right_id := ""
	if rigged:
		var rb := PictureMini.scene_to_glb(rigged)
		rigged.free()
		report["autorig_bytes"] = rb.size()
		var r := PictureMini.store(rb, "Autorig compare", "built")
		right_id = str(r.get("id", ""))
		report["right_store"] = r
	var cells := []
	var sides := [["ALREADY RIGGED on his skeleton", left_id], ["STATIC + his AutoRig", right_id]]
	for si in sides.size():
		var id: String = sides[si][1]
		for ri in ROLES.size():
			for ci in MOMENTS.size():
				var vp := SubViewport.new()
				vp.size = Vector2i(CW, CH)
				vp.own_world_3d = true
				vp.msaa_3d = Viewport.MSAA_4X
				vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				root.add_child(vp)
				var env := WorldEnvironment.new()
				var e := Environment.new()
				e.background_mode = Environment.BG_COLOR
				e.background_color = Color("15161c") if (ri + ci + si) % 2 == 0 else Color("1a1b22")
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
				holder.rotation_degrees.y = 25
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
				var text := "%s  %d %%" % [ROLES[ri], int(float(MOMENTS[ci]) * 100)]
				var model := UserMinis.instantiate(id) if id != "" else null
				if model:
					var tm := TokenMini.new()
					holder.add_child(tm)
					tm.setup(model, 1, 0.08, {})
					var key := "left" if si == 0 else "right"
					report[key + "_clips_found"] = tm.clips.duplicate()
					report[key + "_height_on_table"] = snappedf(tm.height, 0.001)
					if tm.clips.has(ROLES[ri]) and tm.anim:
						var an := tm.anim.get_animation(tm.clips[ROLES[ri]])
						tm.anim.play(tm.clips[ROLES[ri]])
						tm.anim.seek(an.length * float(MOMENTS[ci]), true)
						tm.anim.pause()
						tm.set_process(false)
					else:
						text += "  (no clip)"
				var cam := Camera3D.new()
				cam.projection = Camera3D.PROJECTION_ORTHOGONAL
				cam.size = 1.5
				cam.position = Vector3(0, 0.55, 4)
				vp.add_child(cam)
				cam.current = true
				var lab := Label.new()
				lab.text = (str(sides[si][0]) + "\n" + text) if ri == 0 and ci == 0 else text
				lab.position = Vector2(6, 4)
				lab.add_theme_font_size_override("font_size", 14)
				lab.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6) if si == 0 else Color(1.0, 0.7, 0.5))
				vp.add_child(lab)
				cells.append([vp, Vector2i(si * (CW * 3 + 12) + ci * CW, ri * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * 6 + 12, CH * ROLES.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.9, 0.85, 0.6))
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[2])
	var f := FileAccess.open(args[3], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("SHOT ", args[2], " ", JSON.stringify(report).left(1500))
	quit(0)

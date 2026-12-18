extends SceneTree
## PROTOTYPE ONLY. Runs the author's own AutoRig.rig(model, "biped") on a baked built mini and shows
## each of the five clips (idle, walk, attack, hit, down) as a strip of four moments.
## usage: godot --path <proto> --script res://tests/shot_autorig.gd -- <pack_dir> <out_png> <report.json> <body> [slot=part ...]

const CW := 330
const CH := 400
const MOMENTS := [0.1, 0.4, 0.7, 0.95]
const ROLES := ["idle", "walk", "attack", "hit", "down"]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var parts := {}
	for a in args.slice(4):
		parts[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var m := MiniAssembler.assemble(pack, dir, {"body": args[3], "parts": parts})
	var st := {}
	var bytes := MiniAssembler.bake(m, st, 1.0)
	m.free()
	var doc := GLTFDocument.new()
	var gs := GLTFState.new()
	doc.append_from_buffer(bytes, "", gs)
	var model := doc.generate_scene(gs) as Node3D
	PictureMini.use_vertex_colours(model)
	var t0 := Time.get_ticks_msec()
	var rigged := AutoRig.rig(model, "biped")
	var took := Time.get_ticks_msec() - t0
	var report := {"body": args[3], "parts": parts, "tris": st.get("tris", 0), "rig_ms": took, "rigged": rigged != null, "clips": {}, "glb_bytes_static": bytes.size()}
	if rigged == null:
		print("AutoRig returned nothing")
		_write(args[2], report)
		quit(0)
		return
	var ap0 := TokenMini._find_player(rigged)
	var names: PackedStringArray = ap0.get_animation_list() if ap0 else PackedStringArray()
	report["all_clips"] = Array(names)
	var skel := AutoRig._find_skeleton(rigged)
	report["bones"] = skel.get_bone_count() if skel else 0
	var rb := PictureMini.scene_to_glb(rigged)
	report["glb_bytes_rigged"] = rb.size()
	var clip_of := {}
	for role in ROLES:
		for w in TokenMini.ROLE_WORDS[role]:
			for nm in names:
				if not clip_of.has(role) and str(nm).to_lower().contains(w):
					clip_of[role] = str(nm)
	var cells := []
	for ri in ROLES.size():
		var role: String = ROLES[ri]
		report.clips[role] = clip_of.get(role, "")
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
			e.background_color = Color(0.15, 0.15, 0.18) if (ri + ci) % 2 == 0 else Color(0.17, 0.17, 0.2)
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color(0.55, 0.55, 0.6)
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-35, 30, 0)
			vp.add_child(sun)
			var copy := rigged.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Node3D      # (not re-made from the template scene file)
			var holder := Node3D.new()
			holder.rotation_degrees.y = 30
			holder.add_child(copy)
			vp.add_child(holder)
			var ap := TokenMini._find_player(copy)
			if ap and clip_of.has(role):
				var an := ap.get_animation(clip_of[role])
				ap.play(clip_of[role])
				ap.seek(an.length * float(MOMENTS[ci]), true)
				ap.pause()
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.45
			cam.position = Vector3(0, 0.5, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = "%s  (%s)  %d %%" % [role.to_upper(), clip_of.get(role, "no clip"), int(float(MOMENTS[ci]) * 100)]
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 15)
			lab.add_theme_color_override("font_color", Color(0.95, 0.9, 0.75))
			vp.add_child(lab)
			cells.append([vp, Vector2i(ci * CW, ri * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * MOMENTS.size(), CH * ROLES.size(), false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	_write(args[2], report)
	print("SHOT ", args[1], " ", sheet.get_size(), " ", JSON.stringify(report))
	quit(0)


func _write(path: String, report: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()

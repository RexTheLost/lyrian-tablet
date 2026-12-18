extends SceneTree
## PROTOTYPE ONLY. The builder's skinned bake, proven through the author's real path.
## A rigged source (many skinned surfaces on his skeleton) -> MiniAssembler.bake_skinned -> one file
## -> PictureMini.store -> UserMinis.instantiate -> TokenMini.setup. The sheet shows each role the
## table uses at three moments: left = the source as it is, right = our baked mini.
## usage: godot --path <proto> --script res://tests/shot_skinned_bake.gd -- <source.glb | res://...> <out_png> <out_json>

const CW := 250
const CH := 330
const MOMENTS := [0.15, 0.5, 0.85]
const ROLES := ["idle", "walk", "attack", "hit", "down"]


func _initialize() -> void:
	_go.call_deferred()


func _read(path: String) -> Node3D:
	if path.begins_with("res://"):
		return (load(path) as PackedScene).instantiate() as Node3D
	return PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(path))


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var report := {"source": args[0].get_file()}
	# several part files ("a.glb;b.glb;...!hidden,pieces"): joined on one skeleton first, and the
	# left side then shows his own stock mini for comparison
	var src: Node3D
	var left_bytes: PackedByteArray
	if args[0].contains(";"):
		var hide := Array(args[0].get_slice("!", 1).split(",", false)) if args[0].contains("!") else []
		var scenes := []
		for f in args[0].get_slice("!", 0).split(";", false):
			scenes.append(_read(f))
		src = MiniAssembler.join_skinned(scenes, hide)
		MiniAssembler.paint(src, {}, Color("#6b6b6e"), {"eye": "#cfcfcf", "iris": "#1d1d22"})
		report["joined_files"] = scenes.size()
		report["hidden"] = hide
		report["join_notes"] = MiniAssembler.notes.duplicate()
		var stock := _read("res://assets/minis/poly/adventurer_a.glb")
		left_bytes = PictureMini.scene_to_glb(stock)
		stock.free()
	else:
		src = _read(args[0])
		left_bytes = PictureMini.scene_to_glb(src) if args[0].begins_with("res://") else FileAccess.get_file_as_bytes(args[0])
	var left_id := str(PictureMini.store(left_bytes, "Skinned source", "built").get("id", ""))
	report["source_bytes"] = left_bytes.size()
	# right: our bake
	var st := {}
	var t0 := Time.get_ticks_msec()
	var bytes := MiniAssembler.bake_skinned(src, st, 1.0)
	st["ms"] = Time.get_ticks_msec() - t0
	st["bytes"] = bytes.size()
	src.free()
	report["bake"] = st
	var right_id := str(PictureMini.store(bytes, "Skinned bake", "built").get("id", "")) if not bytes.is_empty() else ""
	if right_id != "":
		report["anims_in_file"] = Array(UserMinis.animations(right_id))
		var n := UserMinis.instantiate(right_id)
		var meshes := MiniAssembler._meshes(n)
		report["meshes_in_file"] = meshes.size()
		report["skeletons_in_file"] = n.find_children("*", "Skeleton3D", true, false).size()
		n.free()
	var cells := []
	var sides := [["HIS STOCK MINI" if args[0].contains(";") else "SOURCE as it is", left_id], ["OUR SKINNED BAKE (one mesh, his clips)", right_id]]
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
					var key := "source" if si == 0 else "baked"
					report[key + "_roles_found"] = tm.clips.duplicate()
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
	sheet.save_png(args[1])
	var f := FileAccess.open(args[2], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("SKIN ", JSON.stringify(report))
	quit(0)

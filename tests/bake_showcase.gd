extends SceneTree
## PROTOTYPE ONLY. Bakes a set of named, coloured minis the way the builder's Save does, copies each
## .glb + .json pair to <out_dir>, and draws a contact sheet: each mini standing and mid-attack,
## shown through his loader and TokenMini.
## usage: godot --path <proto> --script res://tests/bake_showcase.gd -- <pack_dir> <recipes.json> <out_dir> <sheet.png>

const CW := 240
const CH := 320
const PER_ROW := 4
const FRAMES := [["idle", 0.0], ["attack", 0.45]]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	var out: String = args[2]
	DirAccess.make_dir_recursive_absolute(out)
	var pack := MiniAssembler.load_pack(dir)
	var report := []
	var cells := []
	var n := 0
	for r: Dictionary in rows:
		var recipe := {"body": r.body, "parts": r.parts, "paint": "defaults", "colours": r.get("colours", {})}
		var res := MiniParts.save_recipe(pack, dir, recipe, r.name, 1.0)
		if res.has("error"):
			print("FAIL ", r.name, " ", res.error)
			report.append({"name": r.name, "error": res.error})
			continue
		var id := str(res.id)
		var h := UserMinis.hash_of(id)
		for ext in [".glb", ".json"]:
			DirAccess.copy_absolute(UserMinis.dir().path_join(h + ext), out.path_join(h + ext))
		var info := UserMinis.info(id)
		var st: Dictionary = res.stats
		report.append({"name": r.name, "hash": h, "bytes": res.bytes, "rigged": res.skinned, "why_still": res.why, "tris": st.get("tris", 0), "anims": info.get("anims", {}), "moves": st.get("moves", [])})
		print("BAKED %s  %s  %.2f MB  %s" % [r.name, h, int(res.bytes) / 1048576.0, "rigged" if res.skinned else "STILL " + str(res.why)])
		for fi in FRAMES.size():
			var vp := SubViewport.new()
			vp.size = Vector2i(CW, CH)
			vp.own_world_3d = true
			vp.msaa_3d = Viewport.MSAA_4X
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(vp)
			var env := WorldEnvironment.new()
			var e := Environment.new()
			e.background_mode = Environment.BG_COLOR
			e.background_color = Color("2a2620") if fi == 0 else Color("24211c")
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color("b8b0a0")
			e.ambient_light_energy = 0.6
			e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
			env.environment = e
			vp.add_child(env)
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-50, -30, 0)
			sun.light_energy = 1.1
			vp.add_child(sun)
			var holder := Node3D.new()
			holder.rotation_degrees.y = 35
			vp.add_child(holder)
			var base := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.42
			cyl.bottom_radius = 0.44
			cyl.height = 0.08
			base.mesh = cyl
			base.position.y = 0.04
			var bm := StandardMaterial3D.new()
			bm.albedo_color = Color("5a4a36")
			base.material_override = bm
			holder.add_child(base)
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(UserMinis.instantiate(id), 1, 0.08, info.get("anims", {}))
			var role: String = FRAMES[fi][0]
			var clip := str(tm.clips.get(role, ""))
			if tm.anim and clip != "":
				tm.anim.play(clip)
				tm.anim.seek(tm.anim.get_animation(clip).length * float(FRAMES[fi][1]), true)
				tm.anim.pause()
				tm.set_process(false)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.45
			cam.position = Vector3(0, 0.62, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = r.name if fi == 0 else clip.get_slice("|", clip.get_slice_count("|") - 1)
			lab.position = Vector2(8, 6)
			lab.add_theme_font_size_override("font_size", 17 if fi == 0 else 13)
			vp.add_child(lab)
			cells.append([vp, Vector2i(((n % PER_ROW) * FRAMES.size() + fi) * CW, (n / PER_ROW) * CH)])
		n += 1
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * PER_ROW * FRAMES.size(), CH * ((n + PER_ROW - 1) / PER_ROW), false, Image.FORMAT_RGBA8)
	sheet.fill(Color("1a1814"))
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[3])
	var f := FileAccess.open(out.path_join("showcase_report.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("DONE %d minis" % n)
	quit(0)

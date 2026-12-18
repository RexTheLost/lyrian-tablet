extends SceneTree
## PROTOTYPE ONLY. The optional arm correction of the skinned bake, before and after, in all six clips.
## Rows: his stock mini, then our mini baked with each angle given.
## usage: godot --path <proto> --script res://tests/shot_arm_relax.gd -- <pack_dir> <out_png> <deg,deg,...>

const CW := 250
const CH := 330
const CLIPS := [["Idle", 0.5], ["Walk", 0.5], ["Run", 0.5], ["Sword_Slash", 0.5], ["HitRecieve", 0.5], ["Death", 0.2]]
const RECIPE := {"body": "std_f", "parts": {"outfit": "outfit/rogue", "hair": "hair/hair-bob", "ears": "ears/ear-cat", "cloak": "cloak/cloak-hooded", "backgear": "backgear/backpack", "hand_r": "hand/staff"}}


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var rows := [["HIS STOCK MINI", null]]
	for d in args[2].split(","):
		MiniAssembler.relax_arms_deg = float(d)
		var rc: Dictionary = RECIPE.duplicate(true)
		if args.size() > 3 and args[3] == "nocloak":
			rc.parts.erase("cloak")
			rc.parts.erase("backgear")
		var top := MiniAssembler.assemble_skinned(pack, dir, rc)
		var bytes := MiniAssembler.bake_skinned(top, {}, 1.0, MiniAssembler.target_tris)
		top.free()
		rows.append(["OURS, arms turned in %s deg" % d if float(d) != 0.0 else "OURS, as his clips are", bytes])
	MiniAssembler.relax_arms_deg = 0.0
	var cells := []
	for ri in rows.size():
		for ci in CLIPS.size():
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
			holder.rotation_degrees.y = 12
			vp.add_child(holder)
			var model: Node3D
			if rows[ri][1] == null:
				model = (load(MiniAssembler.RIG_TEMPLATE) as PackedScene).instantiate()
			else:
				model = PictureMini.glb_to_scene(rows[ri][1])
				PictureMini.use_vertex_colours(model)
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(model, 1, 0.08, {})
			if tm.anim:
				for an in tm.anim.get_animation_list():
					if str(an).ends_with(CLIPS[ci][0]):
						tm.anim.play(an)
						tm.anim.seek(tm.anim.get_animation(an).length * float(CLIPS[ci][1]), true)
						tm.anim.pause()
						tm.set_process(false)
			var cam := Camera3D.new()
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = 1.5
			cam.position = Vector3(0, 0.55, 4)
			vp.add_child(cam)
			cam.current = true
			var lab := Label.new()
			lab.text = "%s\n%s" % [rows[ri][0], CLIPS[ci][0]] if ci == 0 else str(CLIPS[ci][0])
			lab.position = Vector2(6, 4)
			lab.add_theme_font_size_override("font_size", 14)
			vp.add_child(lab)
			cells.append([vp, Vector2i(ci * CW, ri * CH)])
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var sheet := Image.create(CW * CLIPS.size(), CH * rows.size(), false, Image.FORMAT_RGBA8)
	for c in cells:
		var img: Image = (c[0] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
	sheet.save_png(args[1])
	print("DONE")
	quit(0)

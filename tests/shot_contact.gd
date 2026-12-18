extends SceneTree
## PROTOTYPE ONLY. A contact sheet of random minis from a pack: 8 across, 3 down.
## usage: godot --path <proto> --script res://tests/shot_contact.gd -- <pack_dir> <out_png> <seed> <yaw_deg> <mode> [legend.json]
## mode: diag = each slot in its own colour (skin tan, outfit blue, cloak green, long hair brown), so
##              skin showing through cloth is easy to see;  grey = plain resin grey.

const COLS := 8
const ROWS := 3
const DIAG := {"body": "d9a37c", "head": "e8b48e", "outfit": "5f7fa8", "cloak": "4f9a5a", "hair": "6b3f22"}


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var out: String = args[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(args[2])
	var yaw := float(args[3])
	var mode: String = args[4]
	var pack := MiniAssembler.load_pack(dir)
	var vp := SubViewport.new()
	vp.size = Vector2i(2400, 1830)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.13, 0.12, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 25, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = ROWS * 1.42
	cam.position = Vector3(0, 0, 6)
	vp.add_child(cam)
	cam.current = true
	var legend := []
	var bodies: Array = pack.bodies.keys()
	for i in COLS * ROWS:
		var bid: String = bodies[i % bodies.size()]
		var r := MiniParts.random_recipe(pack, bid, rng)
		var m := MiniAssembler.assemble(pack, dir, r)
		var col := i % COLS
		var row := i / COLS
		var at := Vector3((col - (COLS - 1) * 0.5) * 0.7, (1 - row) * 1.42 - 0.38, 0)
		if m:
			if mode == "diag":
				for part in m.get_children():
					for mi in MiniAssembler._meshes(part):
						for s in (mi as MeshInstance3D).mesh.get_surface_count():
							var mat := StandardMaterial3D.new()
							mat.roughness = 0.8
							mat.albedo_color = Color(str(DIAG.get(str(part.name), "999999")))
							(mi as MeshInstance3D).set_surface_override_material(s, mat)
			m.position = at
			m.rotation_degrees.y = yaw
			vp.add_child(m)
		var lab := Label3D.new()
		var bits := []
		for slot in ["outfit", "head", "hair", "cloak"]:
			if r.parts.has(slot):
				bits.append("%s: %s" % [slot, str(r.parts[slot]).get_slice("/", 1)])
		lab.text = "%d  %s\n%s" % [i + 1, bid, "\n".join(bits)]
		lab.font_size = 18
		lab.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		lab.pixel_size = 0.0022
		lab.position = at + Vector3(0, -0.03, 0.3)
		lab.modulate = Color(0.95, 0.9, 0.75)
		vp.add_child(lab)
		legend.append({"n": i + 1, "body": bid, "parts": r.parts})
	for k in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png(out)
	if args.size() > 5:
		var f := FileAccess.open(args[5], FileAccess.WRITE)
		f.store_string(JSON.stringify(legend, " "))
		f.close()
	print("SHOT ", out, " ", img.get_size())
	quit(0)

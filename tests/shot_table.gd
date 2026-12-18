extends SceneTree
## PROTOTYPE ONLY. A table-like scene with the table's own light, tone mapping, base, ring and
## default camera (copied from table.gd _build_world / _make_token / _update_camera), to compare
## built minis with his stock minis: how they read and how tall they stand.
## usage: godot --path <proto> --script res://tests/shot_table.gd -- <pack_dir> <out_png> <cam_dist> <measure.json>

const RECIPES := [
	{"body": "std_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-bob"}},
	{"body": "std_m", "parts": {"outfit": "outfit/armour_medium", "cloak": "cloak/cloak-hooded"}},
]
## name, resin colour, shading strength
const LOOKS := [
	["pale flat", "#cfcfcf", 0.0],
	["mid flat", "#6b6b6e", 0.0],
	["mid + shade", "#6b6b6e", 1.0],
	["light + shade", "#9a9aa0", 1.0],
	["slate + shade", "#5a6270", 1.0],
]
const STOCK := ["adventurer_a", "orc", "king", "hooded"]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var dist := float(args[2])
	var pack := MiniAssembler.load_pack(dir)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("15161c")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("9aa3b8")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 20)
	floor_.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = load("res://assets/ground/flagstones.jpg")
	fm.uv1_scale = Vector3(15, 10, 1)
	floor_.material_override = fm
	root.add_child(floor_)
	var measure := []
	var cols := STOCK.size() / 2 + LOOKS.size() + STOCK.size() / 2
	for row in RECIPES.size():
		var x := 0
		for i in cols:
			var label := ""
			var model: Node3D = null
			if i < STOCK.size() / 2 or i >= STOCK.size() / 2 + LOOKS.size():
				var si := (i if i < STOCK.size() / 2 else i - LOOKS.size()) + row * 0
				if row == 1:
					si = (si + 2) % STOCK.size()
				label = "stock: " + STOCK[si]
				model = (load("res://assets/minis/poly/%s.glb" % STOCK[si]) as PackedScene).instantiate()
			else:
				var look: Array = LOOKS[i - STOCK.size() / 2]
				label = str(look[0])
				var p2: Dictionary = pack.duplicate(true)
				p2["resin"] = look[1]
				var m := MiniAssembler.assemble(p2, dir, RECIPES[row])
				var bytes := MiniAssembler.bake(m, {}, float(look[2]))
				m.free()
				var doc := GLTFDocument.new()
				var st := GLTFState.new()
				doc.append_from_buffer(bytes, "", st)
				model = doc.generate_scene(st) as Node3D
				PictureMini.use_vertex_colours(model)
			var holder := Node3D.new()
			holder.position = Vector3((i - (cols - 1) * 0.5) * 1.0, 0, row * 1.6 - 0.8)
			root.add_child(holder)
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
			var tm := TokenMini.new()
			holder.add_child(tm)
			var box := TokenMini._bounds(model)
			tm.setup(model, 1, 0.08, {})
			tm.rotation.y = -0.5       # turned to face the default camera
			measure.append({"row": row, "what": label, "model_size": [box.size.x, box.size.y, box.size.z], "scale": model.scale.x,
				"on_table_height": box.size.y * model.scale.x, "on_table_width": maxf(box.size.x, box.size.z) * model.scale.x})
			var lab := Label3D.new()
			lab.text = label
			lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lab.font_size = 40
			lab.pixel_size = 0.004 * dist / 9.0
			lab.position = Vector3(0, -0.02, 0.62)
			lab.no_depth_test = true
			if dist < 15.0:
				holder.add_child(lab)
			x += 1
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.rotation = Vector3(0, -0.5, 0)
	var cam := Camera3D.new()
	cam.fov = 50
	pivot.add_child(cam)
	cam.position = Vector3(0, sin(0.95) * dist, cos(0.95) * dist)
	cam.look_at(pivot.global_position, Vector3.UP)
	cam.current = true
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(args[1])
	var f := FileAccess.open(args[3], FileAccess.WRITE)
	f.store_string(JSON.stringify(measure, " "))
	f.close()
	print("SHOT ", args[1], " ", img.get_size())
	quit(0)

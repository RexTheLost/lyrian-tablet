extends SceneTree
## PROTOTYPE ONLY. One row of minis on a table-like scene built from the table's own pieces
## (light, tone mapping, base and camera numbers copied from table.gd; sizing by his TokenMini.setup),
## to settle size against his stock mini and to pick the default grey look.
## usage: godot --path <proto> --script res://tests/shot_table_row.gd -- <pack_dir> <out_png> <pitch_rad> <dist> <measure.json> <label=path.glb> ...
## "recipe:<file.json>" saves that recipe through MiniParts.save_recipe and loads it with UserMinis.
## A path of "stock:<name>" loads his bundled mini; "built:<resin hex>:<shade>" builds the fighter from the real pack.

const FIGHTER := {"body": "std_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-bob"}}


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pitch := float(args[2])
	var dist := float(args[3])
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
	var items := args.slice(5)
	var measure := []
	for i in items.size():
		var label := items[i].get_slice("=", 0)
		var what := items[i].substr(label.length() + 1)
		var model: Node3D = null
		var anims := {}
		if what.begins_with("stock:"):
			model = (load("res://assets/minis/poly/%s.glb" % what.substr(6)) as PackedScene).instantiate()
		elif what.begins_with("built:"):
			var p2: Dictionary = pack.duplicate(true)
			p2["resin"] = "#" + what.get_slice(":", 1)
			var m := MiniAssembler.assemble(p2, dir, FIGHTER)
			var bytes := MiniAssembler.bake(m, {}, float(what.get_slice(":", 2)))
			m.free()
			model = PictureMini.glb_to_scene(bytes)
			PictureMini.use_vertex_colours(model)
		elif what.begins_with("recipe:"):
			# a recipe file, saved through the builder's Save and read back by his own loader
			var rec = JSON.parse_string(FileAccess.get_file_as_string(what.substr(7)))
			var res := MiniParts.save_recipe(pack, dir, rec, label, 1.0)
			if not res.has("error"):
				model = UserMinis.instantiate(str(res.id))
				anims = UserMinis.info(str(res.id)).get("anims", {})
				print("SAVED ", label, " rigged=", res.skinned, " bytes=", res.bytes, " ", res.why)
		else:
			model = PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(what))
			if model:
				PictureMini.use_vertex_colours(model)
		if model == null:
			print("COULD NOT LOAD ", what)
			continue
		var holder := Node3D.new()
		holder.position = Vector3((i - (items.size() - 1) * 0.5) * 1.0, 0, 0)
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
		tm.setup(model, 1, 0.08, anims)
		tm.rotation.y = -0.5
		measure.append({"what": label, "model_size": [snappedf(box.size.x, 0.001), snappedf(box.size.y, 0.001), snappedf(box.size.z, 0.001)],
			"on_table_height": snappedf(box.size.y * model.scale.x, 0.001), "on_table_width": snappedf(maxf(box.size.x, box.size.z) * model.scale.x, 0.001)})
		var lab := Label3D.new()
		lab.text = label.replace("_", " ")
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.font_size = 36
		lab.pixel_size = 0.0035 * dist / 9.0
		lab.position = Vector3(0, -0.02, 0.62)
		lab.no_depth_test = true
		holder.add_child(lab)
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.position = Vector3(0, 0.35, 0)
	pivot.rotation = Vector3(0, -0.5, 0)
	var cam := Camera3D.new()
	cam.fov = 50
	pivot.add_child(cam)
	cam.position = Vector3(0, sin(pitch) * dist, cos(pitch) * dist)
	cam.look_at(pivot.global_position, Vector3.UP)
	cam.current = true
	for k in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(args[1])
	var f := FileAccess.open(args[4], FileAccess.WRITE)
	f.store_string(JSON.stringify(measure, " "))
	f.close()
	print("SHOT ", args[1], " ", img.get_size())
	quit(0)

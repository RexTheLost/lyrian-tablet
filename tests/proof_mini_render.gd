extends SceneTree
## PROOF ONLY. Pictures of the baked minis, shown the way the table shows a token mini:
## UserMinis.instantiate + TokenMini.setup on a team-coloured base disc like table.gd _make_token().
## usage: godot --path <proto> --script res://tests/proof_mini_render.gd -- <out_dir> <yaw_deg> <file> <id> [<id> ...]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0]
	var yaw := float(args[1])
	var file: String = args[2]
	var ids := args.slice(3)
	root.size = Vector2i(1280, 720)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.13, 0.1)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	root.add_child(sun)
	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 6)
	floor_.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.35, 0.3, 0.22)
	floor_.material_override = fm
	root.add_child(floor_)
	var n := ids.size()
	for i in n:
		var holder := Node3D.new()
		holder.position.x = (i - (n - 1) * 0.5) * 1.25
		root.add_child(holder)
		var base := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.42
		cyl.bottom_radius = 0.44
		cyl.height = 0.08
		base.mesh = cyl
		base.position.y = 0.04
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color("4f8fe0").darkened(0.25)      # party blue, as _side_color()
		base.material_override = bm
		holder.add_child(base)
		var model := UserMinis.instantiate(ids[i])
		if model == null:
			continue
		var tm := TokenMini.new()
		holder.add_child(tm)
		tm.setup(model, 1, 0.08, {})
		tm.rotation_degrees.y = yaw
	var cam := Camera3D.new()
	cam.fov = 35
	cam.position = Vector3(0, 1.0, 2.6 + 0.55 * n)
	cam.rotation_degrees.x = -10
	root.add_child(cam)
	cam.current = true
	_shoot.call_deferred(out_dir.path_join(file))


func _shoot(path: String) -> void:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_size())
	quit()

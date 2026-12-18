extends SceneTree
## PROTOTYPE ONLY. (1) Triangle counts of his stock minis. (2) Frame time of a table with 20 and 40
## moving minis: his stock mini, and one of ours saved at 12,000 / 16,000 / 20,000 triangles.
## The project's own renderer settings apply (rendering_method in project.godot).
## usage: godot --path <proto> --resolution 1600x900 --script res://tests/perf_table.gd -- <pack_dir> <out_json> <out_png>

const RECIPE := {"body": "std_f", "parts": {"outfit": "outfit/rogue", "hair": "hair/hair-bob", "ears": "ears/ear-fox", "cloak": "cloak/cloak-hooded", "backgear": "backgear/backpack", "wings": "wings/wings-bat", "tail": "tail/tail-fox", "hand_r": "hand/staff"}}


func _initialize() -> void:
	_go.call_deferred()


static func _tris(n: Node) -> int:
	var t := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var m := (n as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var a := m.surface_get_arrays(s)
			t += ((a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if a[Mesh.ARRAY_INDEX] != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	for c in n.get_children():
		t += _tris(c)
	return t


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var report := {"renderer": str(ProjectSettings.get_setting("rendering/renderer/rendering_method")), "video_adapter": RenderingServer.get_video_adapter_name(), "window": str(root.size)}
	# ---- his stock minis
	var counts := []
	var rigged := 0
	var list: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/minis.json"))
	for m in list:
		var ps := load(str(m.file)) as PackedScene
		if ps == null:
			continue
		var n := ps.instantiate()
		counts.append([_tris(n), str(m.id)])
		if TokenMini._find_player(n):
			rigged += 1
		n.free()
	counts.sort_custom(func(a, b): return a[0] < b[0])
	var only := counts.map(func(c): return c[0])
	report["stock_minis"] = {"count": counts.size(), "with_animation": rigged, "min": counts[0], "median": only[only.size() / 2], "p90": only[int(only.size() * 0.9)], "max": counts[-1], "over_6000": only.filter(func(v): return v > 6000).size(), "over_12000": only.filter(func(v): return v > 12000).size()}
	# ---- our mini at three weights
	var pack := MiniAssembler.load_pack(dir)
	var kinds := [["his stock person", null, 0]]
	for target in [12000, 16000, 20000]:
		MiniAssembler.target_tris = target
		var top := MiniAssembler.assemble_skinned(pack, dir, RECIPE)
		var st := {}
		var bytes := MiniAssembler.bake_skinned(top, st, 1.0, target)
		top.free()
		kinds.append(["ours at %d" % target, bytes, int(st.tris)])
		report["ours_before_thinning"] = st.tris_before
	MiniAssembler.target_tris = MiniAssembler.TARGET_TRIS
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("1a1b22")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("9aa3b8")
	e.ambient_light_energy = 0.55
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 10)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("3a3d45")
	floor.material_override = fm
	root.add_child(floor)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 7.5, 7.5)
	cam.rotation_degrees.x = -48
	cam.fov = 50
	root.add_child(cam)
	cam.current = true
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var rows := []
	var shot_done := false
	for kind in kinds:
		for n in [20, 40]:
			var holder := Node3D.new()
			root.add_child(holder)
			for i in n:
				var model: Node3D
				if kind[1] == null:
					model = (load(MiniAssembler.RIG_TEMPLATE) as PackedScene).instantiate()
				else:
					model = PictureMini.glb_to_scene(kind[1])
					PictureMini.use_vertex_colours(model)
				var tm := TokenMini.new()
				holder.add_child(tm)
				tm.position = Vector3((i % 8) * 1.15 - 4.0, 0, (i / 8) * 1.15 - 2.6)
				tm.setup(model, 1, 0.0, {})
				if tm.anim and tm.clips.has("walk"):
					tm.anim.play(tm.clips["walk"])
					tm.anim.seek(float(i) * 0.07, true)
			for k in 40:
				await process_frame
			var frames := 300
			var t0 := Time.get_ticks_usec()
			var cpu := 0.0
			var gpu := 0.0
			for k in frames:
				await process_frame
				cpu += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
			var ms := (Time.get_ticks_usec() - t0) / 1000.0 / frames
			rows.append({"mini": kind[0], "triangles_each": kind[2] if kind[1] != null else _tris(holder.get_child(0)), "minis": n, "frame_ms": snappedf(ms, 0.01), "fps": snappedf(1000.0 / ms, 1), "render_cpu_ms": snappedf(cpu / frames, 0.01), "render_gpu_ms": snappedf(gpu / frames, 0.01), "triangles_drawn": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), "draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)})
			if n == 40 and kind[2] == 16000 or (not shot_done and n == 40 and kind == kinds[-1]):
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(args[2])
				shot_done = true
			root.remove_child(holder)
			holder.queue_free()
			await process_frame
	report["table"] = rows
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("DONE")
	quit(0)

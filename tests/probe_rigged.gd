extends SceneTree
## PROTOTYPE ONLY. Facts about a rigged .glb as the table would see it: its rest-pose box (what
## TokenMini sizes by), where the head bone is during each clip, vertex colours, materials.
## usage: godot --headless --path <proto> --script res://tests/probe_rigged.gd -- <file.glb> [<file.glb> ...]


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	for path in OS.get_cmdline_user_args():
		var m: Node3D
		if path.begins_with("res://"):
			m = (load(path) as PackedScene).instantiate()
		else:
			m = PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(path))
		root.add_child(m)
		var box := TokenMini._bounds(m)
		print("\n", path.get_file())
		print("  rest box size ", box.size.snappedf(0.001), "  min ", box.position.snappedf(0.001))
		var skel := AutoRig._find_skeleton(m)
		var ap := TokenMini._find_player(m)
		var cols := 0
		for mi in MiniAssembler._meshes(m):
			var mesh := (mi as MeshInstance3D).mesh
			for s in mesh.get_surface_count():
				var arr := mesh.surface_get_arrays(s)
				if arr[Mesh.ARRAY_COLOR] != null:
					cols += 1
				var mat := mesh.surface_get_material(s) as BaseMaterial3D
				print("  surface ", mi.name, "/", s, " points ", (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), " vertex colours ", arr[Mesh.ARRAY_COLOR] != null, " material ", mat.albedo_color.to_html(false) if mat else "none")
		if skel and ap:
			var head := skel.find_bone("Head")
			var rootb := skel.find_bone("Root")
			for nm in ap.get_animation_list():
				var an := ap.get_animation(nm)
				var line := "  %s:" % str(nm).get_slice("|", 1)
				for t in [0.0, 0.15, 0.5, 0.85]:
					ap.play(nm)
					ap.seek(an.length * t, true)
					ap.pause()
					await process_frame
					var hp := (skel.global_transform * skel.get_bone_global_pose(head)).origin
					var fwd := (skel.global_transform * skel.get_bone_global_pose(head)).basis.z.normalized()
					line += "  t=%.2f head at %s facing-ish %s" % [t, hp.snappedf(0.01), fwd.snappedf(0.1)]
				print(line)
		m.queue_free()
	quit(0)

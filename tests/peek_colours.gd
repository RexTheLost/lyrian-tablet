extends SceneTree
## PROTOTYPE ONLY. Prints the average and range of the vertex colours stored in .glb files.
## usage: godot --headless --path <proto> --script res://tests/peek_colours.gd -- <file.glb> ...


func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var m := PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(path))
		var n := 0
		var sum := 0.0
		var lo := 9.0
		var hi := -9.0
		var has_mat_colour := ""
		for mi in MiniAssembler._meshes(m):
			var mesh := (mi as MeshInstance3D).mesh
			for s in mesh.get_surface_count():
				var arr := mesh.surface_get_arrays(s)
				var mat := mesh.surface_get_material(s) as BaseMaterial3D
				if mat:
					has_mat_colour = "%s vertex_color_use=%s" % [mat.albedo_color.to_html(false), mat.vertex_color_use_as_albedo]
				if arr[Mesh.ARRAY_COLOR] == null:
					continue
				for c in (arr[Mesh.ARRAY_COLOR] as PackedColorArray):
					n += 1
					sum += c.r
					lo = minf(lo, c.r)
					hi = maxf(hi, c.r)
		print(path.get_file(), ": colour points ", n, "  stored average ", snappedf(sum / maxf(n, 1), 0.001), "  range ", snappedf(lo, 0.001), " to ", snappedf(hi, 0.001), "  shown on screen as about ", snappedf(Color(sum / maxf(n, 1), 0, 0).linear_to_srgb().r, 0.001), "  material: ", has_mat_colour)
		m.free()
	quit(0)

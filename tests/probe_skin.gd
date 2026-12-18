extends SceneTree
## PROTOTYPE ONLY. How each skinned surface of a rigged file is bound: its skin, bone numbering, node transform.
## usage: godot --headless --path <proto> --script res://tests/probe_skin.gd -- <file.glb|res://...> ...


func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var m: Node3D
		if path.begins_with("res://"):
			m = (load(path) as PackedScene).instantiate()
		else:
			m = PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(path))
		var sk := AutoRig._find_skeleton(m)
		print("\n", path.get_file(), " skeleton at ", sk.get_path_to(m) if false else str(m.get_path_to(sk)), " skel to top scale ", AutoRig._to_top(sk, m).basis.get_scale().snappedf(0.001), " origin ", AutoRig._to_top(sk, m).origin.snappedf(0.001))
		for mi_ in MiniAssembler._meshes(m):
			var mi := mi_ as MeshInstance3D
			var tt := AutoRig._to_top(mi, m)
			var line := "  %s parent=%s skeleton_path=%s to-top scale %s origin %s skin=%s" % [mi.name, mi.get_parent().name, mi.skeleton, tt.basis.get_scale().snappedf(0.001), tt.origin.snappedf(0.001), "none" if mi.skin == null else str(mi.skin.get_bind_count())]
			if mi.skin and mi.skin.get_bind_count() > 0:
				var names := []
				for i in mini(4, mi.skin.get_bind_count()):
					names.append("%d:%s/%d" % [i, mi.skin.get_bind_name(i), mi.skin.get_bind_bone(i)])
				line += " binds " + str(names)
				# does bind 0 equal the inverse of that bone's global rest?
				var b := mi.skin.get_bind_bone(0)
				if b < 0:
					b = sk.find_bone(str(mi.skin.get_bind_name(0)))
				line += " bind0*rest0 origin %s scale %s" % [(sk.get_bone_global_rest(b) * mi.skin.get_bind_pose(0)).origin.snappedf(0.001), (sk.get_bone_global_rest(b) * mi.skin.get_bind_pose(0)).basis.get_scale().snappedf(0.001)]
			var arr := mi.mesh.surface_get_arrays(0)
			var nv: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var bones = arr[Mesh.ARRAY_BONES]
			line += " verts %d bones-per-vertex %s" % [nv, "none" if bones == null else str(bones.size() / nv)]
			if bones != null:
				var mx := 0
				for x in bones:
					mx = maxi(mx, x)
				line += " highest bone number %d" % mx
			line += " box %s" % str(mi.mesh.get_aabb().size.snappedf(0.01))
			print(line)
		m.free()
	quit(0)

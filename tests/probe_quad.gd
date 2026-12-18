extends SceneTree
## PROTOTYPE ONLY. Bone names, node chain and clip tracks of rigged files (for the second template).

func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var m: Node3D
		if path.begins_with("res://"):
			m = (load(path) as PackedScene).instantiate()
		else:
			m = PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(path))
		var skel := AutoRig._find_skeleton(m)
		var ap := TokenMini._find_player(m)
		print("\n== ", path.get_file(), " bones ", skel.get_bone_count())
		var cur: Node = skel
		while cur != null:
			if cur is Node3D:
				var t := (cur as Node3D).transform
				print("  node %s: origin %s turn %s scale %s" % [cur.name, t.origin.snappedf(0.001), (t.basis.get_euler() * 57.2958).snappedf(0.1), t.basis.get_scale().snappedf(0.001)])
			cur = cur.get_parent()
		var names := []
		for b in skel.get_bone_count():
			names.append("%s<%d" % [skel.get_bone_name(b), skel.get_bone_parent(b)])
		print("  ", " ".join(names))
		var stack := [m]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				var b0 := Transform3D()
				if mi.skin and mi.skin.get_bind_count() > 0:
					b0 = mi.skin.get_bind_pose(0)
				print("  mesh %s tris %d skin binds %d bind0 scale %s parent %s aabb %s" % [mi.name, mi.mesh.get_faces().size() / 3, mi.skin.get_bind_count() if mi.skin else 0, b0.basis.get_scale().snappedf(0.0001), mi.get_parent().name, mi.get_aabb().size.snappedf(0.001)])
		if ap:
			for an in ap.get_animation_list():
				var a := ap.get_animation(an)
				var pos := []
				for t in a.get_track_count():
					if a.track_get_type(t) == Animation.TYPE_POSITION_3D:
						pos.append(str(a.track_get_path(t).get_concatenated_subnames()))
				print("  clip %s len %.2f tracks %d position tracks: %s" % [an, a.length, a.get_track_count(), ", ".join(pos)])
	quit(0)

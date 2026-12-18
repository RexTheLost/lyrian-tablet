extends SceneTree
## PROTOTYPE ONLY. The skeleton's place in a rigged file and what its clips drive.
## usage: godot --headless --path <proto> --script res://tests/probe_tracks.gd -- <file.glb|res://...> ...


func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var m: Node3D
		if path.begins_with("res://"):
			m = (load(path) as PackedScene).instantiate()
		else:
			m = PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(path))
		var ap := TokenMini._find_player(m)
		var skel := AutoRig._find_skeleton(m)
		print("\n", path.get_file(), "  bones ", skel.get_bone_count() if skel else 0)
		if skel:
			var cur: Node = skel
			while cur != null:
				if cur is Node3D:
					var t := (cur as Node3D).transform
					print("  node %s: origin %s turn(deg) %s scale %s" % [cur.name, t.origin.snappedf(0.001), (t.basis.get_euler() * 57.2958).snappedf(0.1), t.basis.get_scale().snappedf(0.001)])
				cur = cur.get_parent()
			for nm in ["Root", "Body", "Hips", "Head", "Wrist.R", "Wrist_R", "Foot.L", "Foot_L"]:
				var b := skel.find_bone(nm)
				if b >= 0:
					var r := skel.get_bone_rest(b)
					var g := skel.get_bone_global_rest(b)
					print("  bone %s: rest origin %s turn %s | in skeleton space origin %s" % [nm, r.origin.snappedf(0.0001), (r.basis.get_euler() * 57.2958).snappedf(0.1), g.origin.snappedf(0.0001)])
		if ap:
			for nm in ap.get_animation_list():
				if not str(nm).get_slice("|", 1) in ["Idle", "Death"]:
					continue
				var an := ap.get_animation(nm)
				var kinds := {}
				var first := []
				for t in an.get_track_count():
					var p := str(an.track_get_path(t))
					var key := "%s:%d" % ["bone" if p.contains(":") else "NODE " + p, an.track_get_type(t)]
					kinds[key] = int(kinds.get(key, 0)) + 1
					if p.ends_with(":Root") or p.ends_with(":Body") or not p.contains(":"):
						first.append("%s type %d first key %s" % [p, an.track_get_type(t), str(an.track_get_key_value(t, 0))])
				print("  clip %s: %d tracks %s" % [nm, an.get_track_count(), str(kinds)])
				for f in first:
					print("     ", f)
		m.free()
	quit(0)

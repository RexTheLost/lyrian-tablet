extends SceneTree
## PROTOTYPE ONLY. Writes down the skeleton and clips of the author's AutoRig templates:
## bone names, parents, rest pose (global, in the template's own space), clip names, lengths and
## which bones each clip moves.
## usage: godot --headless --path <proto> --script res://tests/dump_skeleton.gd -- <out.json>


func _initialize() -> void:
	var out := {}
	for kind in AutoRig.TEMPLATES:
		var path: String = AutoRig.TEMPLATES[kind]
		var tpl := (load(path) as PackedScene).instantiate() as Node3D
		var skel := AutoRig._find_skeleton(tpl)
		var xf := AutoRig._to_top(skel, tpl)
		var bones := []
		for b in skel.get_bone_count():
			var g := xf * skel.get_bone_global_rest(b)
			var par := skel.get_bone_parent(b)
			bones.append({"i": b, "name": skel.get_bone_name(b), "parent": skel.get_bone_name(par) if par >= 0 else "",
				"head": [snappedf(g.origin.x, 0.001), snappedf(g.origin.y, 0.001), snappedf(g.origin.z, 0.001)],
				"y_axis": [snappedf(g.basis.y.normalized().x, 0.01), snappedf(g.basis.y.normalized().y, 0.01), snappedf(g.basis.y.normalized().z, 0.01)]})
		var box := TokenMini._bounds(tpl)
		var clips := []
		var ap := TokenMini._find_player(tpl)
		if ap:
			for nm in ap.get_animation_list():
				var an := ap.get_animation(nm)
				var moved := {}
				for t in an.get_track_count():
					moved[str(an.track_get_path(t)).get_slice(":", 1)] = true
				clips.append({"name": str(nm), "seconds": snappedf(an.length, 0.01), "loops": an.loop_mode != Animation.LOOP_NONE, "tracks": an.get_track_count(), "bones_moved": moved.size()})
		var meshes := []
		for mi in MiniAssembler._meshes(tpl):
			meshes.append("%s skin=%s" % [mi.name, (mi as MeshInstance3D).skin != null])
		out[kind] = {"template": path, "skeleton_node": str(tpl.get_path_to(skel)), "bone_count": skel.get_bone_count(),
			"model_box": [snappedf(box.size.x, 0.001), snappedf(box.size.y, 0.001), snappedf(box.size.z, 0.001)], "box_min": [snappedf(box.position.x, 0.001), snappedf(box.position.y, 0.001), snappedf(box.position.z, 0.001)],
			"player_node": str(tpl.get_path_to(ap)) if ap else "", "clips": clips, "meshes": meshes, "bones": bones}
		tpl.free()
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("DUMPED")
	quit(0)

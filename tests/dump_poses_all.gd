extends SceneTree
## Clothing sweep (main 0.28.17, 2026-12-13, Opus). Read only. The same pose dump as dump_poses_ranged.gd, but for EVERY clip the
## mini's AnimationPlayer holds (his template clips and every pack move file of that body), so the cloth tear / gap / poke-through
## sweep (our cloth-sweep script, not included) can pose each outfit through the full move list.
## usage: godot --headless --path <proj> --script <this> -- <pack_dir> <out_dir> <body> [<body> ...]
## env FRACS (default "0.2,0.4,0.6,0.8"): moments of each clip, as a share of its length (plus its start and end).

func _initialize() -> void:
	_go.call_deferred()


func _find(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for c in n.get_children():
		var r := _find(c, cls)
		if r:
			return r
	return null


func _t(x: Transform3D) -> Array:
	return [x.basis.x.x, x.basis.y.x, x.basis.z.x, x.origin.x, x.basis.x.y, x.basis.y.y, x.basis.z.y, x.origin.y, x.basis.x.z, x.basis.y.z, x.basis.z.z, x.origin.z]


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var out: String = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	var pack := MiniAssembler.load_pack(dir)
	var fr_s := OS.get_environment("FRACS")
	var fracs: Array = []
	for s in (fr_s if fr_s != "" else "0.2,0.4,0.6,0.8").split(",", false):
		fracs.append(float(s))
	var only := OS.get_environment("CLIPS").split(",", false)      # env CLIPS=a,b : only these clips (2026-12-15)
	var bad := 0
	for bi in range(2, args.size()):
		var body: String = args[bi]
		var data := {"body": body, "bones": [], "binds": {}, "rest": {}, "moves": {}}
		var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": {}, "paint": "defaults"}, "dumpall-" + body, 1.0)
		if res.has("error"):
			print("FAIL: ", body, " ", res.error)
			bad += 1
			continue
		var holder := Node3D.new()
		root.add_child(holder)
		var model := UserMinis.instantiate(str(res.id))
		var tm := TokenMini.new()
		holder.add_child(tm)
		tm.setup(model, 1, 0.0, UserMinis.info(str(res.id)).get("anims", {}))
		tm.set_process(false)
		var skl := _find(model, "Skeleton3D") as Skeleton3D
		if skl == null or tm.anim == null:
			print("FAIL: ", body, " no skeleton or no animation player")
			bad += 1
			holder.queue_free()
			continue
		data["height"] = tm.height
		for i in skl.get_bone_count():
			data.bones.append(skl.get_bone_name(i))
			data.rest[skl.get_bone_name(i)] = _t(skl.get_bone_global_rest(i))
		var stack: Array = [model]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			if n is MeshInstance3D and (n as MeshInstance3D).skin != null and (data.binds as Dictionary).is_empty():
				var sk: Skin = (n as MeshInstance3D).skin
				for j in sk.get_bind_count():
					var bn: String = sk.get_bind_name(j)
					if bn == "" and sk.get_bind_bone(j) >= 0:
						bn = skl.get_bone_name(sk.get_bind_bone(j))
					data.binds[bn] = _t(sk.get_bind_pose(j))
		# every clip of the body's moves files joins the mini's player, keyed the way the assembler keys a picked one
		var ap := tm.anim
		var lib0: AnimationLibrary = null
		var stem := ""
		var prefix := ""
		for ln in ap.get_animation_library_list():
			for an in ap.get_animation_library(ln).get_animation_list():
				if str(an) == "Idle" or str(an).ends_with("|Idle"):
					lib0 = ap.get_animation_library(ln)
					stem = str(an).trim_suffix("Idle")
					var idle2 := lib0.get_animation(an)
					for t in idle2.get_track_count():
						if idle2.track_get_path(t).get_subname_count() > 0:
							prefix = str(idle2.track_get_path(t)).get_slice(":", 0)
							break
		var have := {}
		for ln in ap.get_animation_library_list():
			for an in ap.get_animation_library(ln).get_animation_list():
				have[str(an).get_slice("|", str(an).get_slice_count("|") - 1)] = true
		var quad := body.begins_with("centaur") or body.begins_with("arachne")
		var mv := MiniAssembler.moves_scene(dir, body, quad, {})
		var map := TokenMini._find_player(mv) if mv else null
		var bone_of := {}
		for b in skl.get_bone_count():
			bone_of[skl.get_bone_name(b).replace(".", "_")] = skl.get_bone_name(b)
		var n_added := 0
		if map and lib0 != null and prefix != "":
			for ln in map.get_animation_library_list():
				for an in map.get_animation_library(ln).get_animation_list():
					var sh := str(an).get_slice("|", str(an).get_slice_count("|") - 1)
					if have.has(sh):
						continue
					var mine: Animation = map.get_animation_library(ln).get_animation(an).duplicate(true)
					for t in range(mine.get_track_count() - 1, -1, -1):
						var bn := str(mine.track_get_path(t).get_concatenated_subnames())
						if skl.find_bone(bn) < 0:
							bn = str(bone_of.get(bn.replace(".", "_"), ""))
						if bn == "":
							mine.remove_track(t)
							continue
						mine.track_set_path(t, NodePath(prefix + ":" + bn))
					mine.loop_mode = Animation.LOOP_NONE
					lib0.add_animation(stem + sh, mine)
					have[sh] = true
					n_added += 1
		if mv:
			mv.free()
		var roles := {}
		for r in tm.clips:
			roles[str(tm.clips[r])] = str(r)
		for clip_n in tm.anim.get_animation_list():
			var clip := str(clip_n)
			var short := clip.get_slice("|", clip.get_slice_count("|") - 1)
			if data.moves.has(short):
				short = clip
			if only.size() > 0 and not only.has(short):
				continue
			var ln := tm.anim.get_animation(clip).length
			var times: Array = [[0.0, "start"], [ln * 0.999, "end"]]
			for f in fracs:
				times.append([ln * float(f), "f%.2f" % float(f)])
			var rows := []
			for tt in times:
				tm.anim.play(clip)
				tm.anim.seek(float(tt[0]), true)
				tm.anim.pause()
				skl.force_update_all_bone_transforms()
				var poses := {}
				for i in skl.get_bone_count():
					poses[skl.get_bone_name(i)] = _t(skl.get_bone_global_pose(i))
				rows.append({"t": tt[0], "tag": tt[1], "pose": poses})
			data.moves[short] = {"clip": clip, "length": ln, "frames": rows, "role": roles.get(clip, "")}
		print("DUMP ", body, " clips=", (data.moves as Dictionary).size(), " (moves files added ", n_added, ")")
		holder.queue_free()
		var fj := FileAccess.open(out.path_join("poses_%s.json" % body), FileAccess.WRITE)
		fj.store_string(JSON.stringify(data))
		fj.close()
	print("%d passed, %d failed" % [args.size() - 2 - bad, bad])
	quit(0)

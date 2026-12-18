extends SceneTree
## PROTOTYPE ONLY (body-fix roll-out, 2026-12-12). Measures the knee angle the game really shows: each body is saved bare
## through the builder's Save path (as shot_bare_bodies.gd), the clip is posed at the same picture moments, and the hip,
## knee and shin end are read from the posed skeleton and the mini's own skin binds. 180 = a straight leg.
## Also gives how far the shin's end is from the Foot bone (the ankle seam).
## usage: godot --path <proj> --script <this> -- <pack_dir> <out.json> <body> [<body> ...]

const POSES := [["rest", "", 0.0], ["idle", "idle", 0.3], ["walk", "walk", -0.25], ["punch", "attack", -0.5], ["heavy2h", "Attack_Heavy_2H", 16.0 / 24.0],
	["throw", "Attack_Throw", -0.45], ["cast", "Cast_Bolt", -0.5], ["draw", "Draw_Weapon", -0.5], ["bow", "Attack_Bow_Shot", -0.45]]


func _initialize() -> void:
	_go.call_deferred()


func _clip(anim: AnimationPlayer, want: String) -> String:
	for n in anim.get_animation_list():
		var s := str(n)
		if s == want or s.ends_with("|" + want):
			return s
	return ""


func _find(n: Node, cls: String) -> Node:
	if n.is_class(cls):
		return n
	for c in n.get_children():
		var r := _find(c, cls)
		if r:
			return r
	return null


func _bind(skin: Skin, skl: Skeleton3D, bone: int) -> Transform3D:
	for i in skin.get_bind_count():
		var b := skin.get_bind_bone(i)
		if b < 0:
			b = skl.find_bone(str(skin.get_bind_name(i)))
		if b == bone:
			return skin.get_bind_pose(i)
	return Transform3D()


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var out := {}
	for bi in range(2, args.size()):
		var body: String = args[bi]
		var rows := {}
		for p in POSES:
			var parts := {}
			if p[0] == "heavy2h":
				parts["hand_r"] = "hand/sword_heavy"
			if p[0] == "bow":
				parts["hand_l"] = "hand/bow"
			if p[0] == "draw":
				parts["hand_r"] = "hand/sword"
			var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": parts, "paint": "defaults"}, "knee-" + body + "-" + str(p[0]), 1.0)
			if res.has("error"):
				rows[p[0]] = {"error": res.error}
				continue
			var holder := Node3D.new()
			root.add_child(holder)
			var model := UserMinis.instantiate(str(res.id))
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(model, 1, 0.0, UserMinis.info(str(res.id)).get("anims", {}))
			var clip := ""
			if tm.anim and p[1] != "":
				clip = tm.clips.get(p[1], "") if p[1] in ["idle", "walk", "attack"] else _clip(tm.anim, p[1])
			var row := {"clip": clip}
			if p[0] == "rest":
				if tm.anim:
					tm.anim.stop()
				tm.set_process(false)
				var sk0 := _find(model, "Skeleton3D") as Skeleton3D
				sk0.reset_bone_poses()
			if clip != "" or p[0] == "rest":
				if clip != "":
					tm.anim.play(clip)
					var ln := tm.anim.get_animation(clip).length
					var t: float = p[2]
					tm.anim.seek(minf(ln * -t if t < 0 else t, ln * 0.999), true)
					tm.anim.pause()
					tm.set_process(false)
				var skl := _find(model, "Skeleton3D") as Skeleton3D
				var mi: MeshInstance3D = null
				for c in skl.get_children():
					if c is MeshInstance3D and (c as MeshInstance3D).skin:
						mi = c
				skl.force_update_all_bone_transforms()
				if skl.find_bone("UpperLeg_L") < 0:
					var nm := []
					for b in skl.get_bone_count():
						nm.append(skl.get_bone_name(b))
					print("BONES ", nm, " BINDS ", mi.skin.get_bind_name(0), " ", mi.skin.get_bind_count())
				for s in ["L", "R"]:
					var bu := skl.find_bone("UpperLeg_" + s)
					var bl := skl.find_bone("LowerLeg_" + s)
					var bf := skl.find_bone("Foot_" + s)
					var ku := _bind(mi.skin, skl, bu)
					var kl := _bind(mi.skin, skl, bl)
					var kf := _bind(mi.skin, skl, bf)
					# bind places in the mesh's space
					var p_hip := ku.affine_inverse().origin
					var p_knee := kl.affine_inverse().origin
					var p_ank := kf.affine_inverse().origin
					var hip := skl.get_bone_global_pose(bu) * ku * p_hip
					var knee := skl.get_bone_global_pose(bl) * kl * p_knee
					var ank := skl.get_bone_global_pose(bl) * kl * p_ank
					var foot := skl.get_bone_global_pose(bf) * kf * p_ank
					var thigh := hip.distance_to(skl.get_bone_global_pose(bu) * ku * p_knee)
					row["knee_" + s] = snappedf(rad_to_deg((hip - knee).angle_to(ank - knee)), 0.1)
					row["ankle_gap_" + s] = snappedf(ank.distance_to(foot) / maxf(thigh, 1e-6), 0.001)
					if s == "L":
						row["pts_L"] = [str(hip), str(knee), str(ank), str(foot), "thigh %f" % thigh]
			rows[p[0]] = row
			holder.queue_free()
			await process_frame
		out[body] = rows
		print("KNEES ", body, " ", JSON.stringify(rows))
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("DONE")
	quit(0)

extends SceneTree
## PROTOTYPE ONLY (plate fix round, 2026-12-13). Read only: writes the skeleton's bone poses of each body at several
## moments of the eight picture moves, so the plate-to-arm gap gate (work/fable/gap_gate.py) can skin the plates itself.
## Same path and same clip moments as shot_bare_bodies.gd (MiniParts.save_recipe -> UserMinis -> TokenMini).
## usage: godot --headless --path <proj> --script <this> -- <pack_dir> <out_dir> <body> [<body> ...]
## env FRACS (default "0.1,0.2,0.3,0.4,0.5,0.6,0.7,0.8,0.9"): extra moments of each clip, as a share of its length.

const MOVES := {"idle": "idle", "walk": "walk", "punch": "attack", "heavy2h": "Attack_Heavy_2H", "throw": "Attack_Throw",
	"cast": "Cast_Bolt", "draw": "Draw_Weapon", "bow": "Attack_Bow_Shot"}
const SHEET := {"idle": 0.3, "walk": -0.25, "punch": -0.5, "heavy2h": 16.0 / 24.0, "throw": -0.45, "cast": -0.5, "draw": -0.5, "bow": -0.45}
const ORDER := ["idle", "walk", "punch", "heavy2h", "throw", "cast", "draw", "bow"]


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
	for s in (fr_s if fr_s != "" else "0.1,0.2,0.3,0.4,0.5,0.6,0.7,0.8,0.9").split(",", false):
		fracs.append(float(s))
	for bi in range(2, args.size()):
		var body: String = args[bi]
		var data := {"body": body, "bones": [], "binds": {}, "rest": {}, "moves": {}}
		for mv in ORDER:
			var parts := {}
			if mv == "heavy2h":
				parts["hand_r"] = "hand/sword_heavy"
			if mv == "bow":
				parts["hand_l"] = "hand/bow"
			if mv == "draw":
				parts["hand_r"] = "hand/sword"
			var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": parts, "paint": "defaults"}, "dump-" + body + "-" + mv, 1.0)
			if res.has("error"):
				print("FAIL: ", body, " ", res.error)
				continue
			var holder := Node3D.new()
			root.add_child(holder)
			var model := UserMinis.instantiate(str(res.id))
			var tm := TokenMini.new()
			holder.add_child(tm)
			tm.setup(model, 1, 0.0, UserMinis.info(str(res.id)).get("anims", {}))
			tm.set_process(false)
			var skl := _find(model, "Skeleton3D") as Skeleton3D
			data["height"] = tm.height
			if (data.bones as Array).is_empty():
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
			var want: String = MOVES[mv]
			var clip: String = tm.clips.get(want, "") if want in ["idle", "walk", "attack"] else _clip(tm.anim, want)
			if clip == "":
				print("FAIL: ", body, " no clip for ", mv)
				holder.queue_free()
				continue
			var ln := tm.anim.get_animation(clip).length
			var st: float = SHEET[mv]
			var times: Array = [[minf(ln * -st if st < 0 else st, ln * 0.999), "sheet"]]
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
			data.moves[mv] = {"clip": clip, "length": ln, "frames": rows}
			print("DUMP ", body, " ", mv, " clip=", clip, " len=", ln)
			holder.queue_free()
		var fj := FileAccess.open(out.path_join("poses_%s.json" % body), FileAccess.WRITE)
		fj.store_string(JSON.stringify(data))
		fj.close()
	print("1 passed, 0 failed")
	quit(0)

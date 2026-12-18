extends SceneTree
## Guard-in-reactions round (main 0.28.17, 2026-12-13). Read only. The same pose dump as dump_poses.gd, but for the SWORD moves
## of the live pack: every sword hold, attack, draw, block and hit reaction, each with the item(s) that make the mini pick it.
## Feeds the plate gap gate (our measuring script, not included). Same path as dump_poses.gd.
## usage: godot --headless --path <proj> --script <this> -- <pack_dir> <out_dir> <body> [<body> ...]
## env FRACS (default "0.1,0.2,0.3,0.4,0.5,0.6,0.7,0.8,0.9"): moments of each clip, as a share of its length (plus its start and end).

const SW := {"hand_r": "hand/sword"}
const HV := {"hand_r": "hand/sword_heavy"}
const DU := {"hand_r": "hand/sword", "hand_l": "hand/sword_light"}
const SH := {"hand_r": "hand/sword", "hand_l": "hand/shield"}
## name: [parts, role]
const MOVES := {"s_idle": [SW, "idle"], "s_walk": [SW, "walk"], "s_attack": [SW, "attack"], "s_attack_b": [SW, "attack_b"], "s_draw": [SW, "draw"],
	"s_block": [SW, "block"], "s_hit": [SW, "hit"], "sh_block": [SH, "block"], "sh_attack": [SH, "attack"],
	"h_idle": [HV, "idle"], "h_walk": [HV, "walk"], "h_attack": [HV, "attack"], "h_draw": [HV, "draw"], "h_throw": [HV, "attack_throw"],
	"h_block": [HV, "block"], "h_hit": [HV, "hit"],
	"d_idle": [DU, "idle"], "d_walk": [DU, "walk"], "d_attack": [DU, "attack"], "d_offhand": [DU, "attack_offhand"], "d_block": [DU, "block"], "d_hit": [DU, "hit"]}
const ORDER := ["s_idle", "s_walk", "s_attack", "s_attack_b", "s_draw", "s_block", "s_hit", "sh_block", "sh_attack",
	"h_idle", "h_walk", "h_attack", "h_draw", "h_throw", "h_block", "h_hit", "d_idle", "d_walk", "d_attack", "d_offhand", "d_block", "d_hit"]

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
			var parts: Dictionary = (MOVES[mv][0] as Dictionary).duplicate()
			var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": parts, "paint": "defaults"}, "dumpsw-" + body + "-" + mv, 1.0)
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
			var want: String = MOVES[mv][1]
			var clip: String = str(tm.clips.get(want, ""))
			if clip == "":
				print("FAIL: ", body, " no clip for ", mv)
				holder.queue_free()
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
			data.moves[mv] = {"clip": clip, "length": ln, "frames": rows}
			print("DUMP ", body, " ", mv, " clip=", clip, " len=", ln)
			holder.queue_free()
		var fj := FileAccess.open(out.path_join("poses_%s.json" % body), FileAccess.WRITE)
		fj.store_string(JSON.stringify(data))
		fj.close()
	print("1 passed, 0 failed")
	quit(0)

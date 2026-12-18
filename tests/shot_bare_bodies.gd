extends SceneTree
## PROTOTYPE ONLY (bare-body check, 2026-12-12). Each body saved with NO outfit through the builder's Save
## (MiniParts.save_recipe -> UserMinis -> TokenMini, the table's own path), posed at a clip moment and shown
## in four views (front, three-quarter, side, back), close-up row on top, table-size row below.
## Female bodies get a plain chest wrap (the skin's own chest band pushed out a little; picture only; nothing in the pack changes).
## usage: godot --path <proj> --script <this> -- <pack_dir> <out_dir> <body> [<body> ...]
## env OUTFIT: an outfit part to wear (regression pictures; no chest wrap then).
## env POSES (default "idle,walk,punch,heavy2h"): idle = Idle 0.3 s, walk = Walk 25 %, punch = the bare attack 50 %,
##   heavy2h = Attack_Heavy_2H frame 16 with a heavy sword in the right hand (the deep two-handed attack),
##   throw = Attack_Throw 45 %, cast = Cast_Bolt 50 %, bow = Attack_Bow_Shot 45 % with a bow in the left hand, draw = Draw_Weapon 50 % with a sword (asked for only).

const CW := 420
const CH := 520
const VIEWS := [["front", 0.0], ["q3", 45.0], ["side", 90.0], ["back", 180.0]]
const FEMALE := ["std_f", "heavy_f"]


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


## A plain chest wrap for the picture: the body's own chest surface, cut cleanly along a band of the spine height
## and where the arm weight reaches one half,
## pushed out along their normals and hung on the same skin, so the wrap follows the body in every pose.
## env WRAP_LO / WRAP_HI: the band as a share of the Hips-to-Neck height (default 0.50 .. 0.86).
func _wrap(model: Node3D) -> void:
	var sk := _find(model, "Skeleton3D") as Skeleton3D
	var mis: Array = []
	var stack: Array = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).skin != null:
			mis.append(n)
	if sk == null or mis.is_empty():
		print("WRAP: no skin")
		return
	var skip := ["UpperArm", "LowerArm", "Wrist", "Index", "Middle", "Ring", "Pinky", "Thumb", "Head"]
	var lo_s := OS.get_environment("WRAP_LO")
	var hi_s := OS.get_environment("WRAP_HI")
	var f_lo := float(lo_s) if lo_s != "" else 0.50
	var f_hi := float(hi_s) if hi_s != "" else 0.86
	for mi in mis:
		var bname := {}
		for j2 in mi.skin.get_bind_count():
			var bn: String = mi.skin.get_bind_name(j2)
			if bn == "" and mi.skin.get_bind_bone(j2) >= 0:
				bn = sk.get_bone_name(mi.skin.get_bind_bone(j2))
			bname[j2] = bn
		# height along the spine, in the skin's bind space: Hips (0) to Neck (1)
		var hb := -1
		var nb := -1
		for j2 in bname:
			if bname[j2] == "Hips":
				hb = j2
			if bname[j2] == "Neck":
				nb = j2
		if hb < 0 or nb < 0:
			print("WRAP: no Hips/Neck")
			continue
		var p0: Vector3 = mi.skin.get_bind_pose(hb).affine_inverse().origin
		var p1: Vector3 = mi.skin.get_bind_pose(nb).affine_inverse().origin
		var ax := p1 - p0
		var h := ax.length()
		ax = ax / h
		# side cut: a plane on each side, just inside the UpperArm joints (bind space), so the sleeve edge is a straight line
		var ul := -1
		var ur := -1
		for j2 in bname:
			if bname[j2] == "UpperArm.L" or bname[j2] == "UpperArm_L":
				ul = j2
			if bname[j2] == "UpperArm.R" or bname[j2] == "UpperArm_R":
				ur = j2
		var side := Vector3.RIGHT
		var half := 1.0e9
		if ul >= 0 and ur >= 0:
			var pl: Vector3 = mi.skin.get_bind_pose(ul).affine_inverse().origin
			var pr: Vector3 = mi.skin.get_bind_pose(ur).affine_inverse().origin
			side = (pl - pr).normalized()
			half = (pl - pr).length() * 0.5 * float(OS.get_environment("WRAP_SIDE") if OS.get_environment("WRAP_SIDE") != "" else "0.78")
		var mid := p0 + ax * ((p1 - p0).dot(ax))
		var a := f_lo
		var b := f_hi
		var push := h * 0.03
		var V := PackedVector3Array()
		var N := PackedVector3Array()
		var BO := PackedInt32Array()
		var WE := PackedFloat32Array()
		var kk := 4
		for s2 in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s2)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nn = arr[Mesh.ARRAY_NORMAL]
			var bo = arr[Mesh.ARRAY_BONES]
			var we = arr[Mesh.ARRAY_WEIGHTS]
			var ix = arr[Mesh.ARRAY_INDEX]
			if bo == null or we == null or nn == null or nn.size() != v.size():
				continue
			var k: int = bo.size() / maxi(v.size(), 1)
			kk = k
			# three scalar fields per point; the band is where all three are >= 0, cut exactly along the zero lines
			# (straight top and bottom edges, a clean edge where the arm weight reaches one half)
			var F := []
			for i in v.size():
				var aw := 0.0
				for q in k:
					var nm := str(bname.get(bo[i * k + q], ""))
					for t in skip:
						if nm.begins_with(t):
							aw += we[i * k + q]
				var tt := (v[i] - p0).dot(ax) / h
				var lat := absf((v[i] - p0).dot(side) - (((p1 + p0) * 0.5 - p0).dot(side)))
				F.append([tt - a, b - tt, minf(half - lat, 0.4 - aw)])
			var tri := PackedInt32Array()
			if ix == null or ix.size() == 0:
				for i in v.size():
					tri.append(i)
			else:
				tri = ix
			for t3 in range(0, tri.size() - 2, 3):
				# polygon of [position, normal, source point, fields]
				var poly := []
				for e in 3:
					var vi: int = tri[t3 + e]
					poly.append([v[vi], nn[vi], vi, F[vi]])
				for c in 3:
					var np := []
					for e in poly.size():
						var P = poly[e]
						var Q = poly[(e + 1) % poly.size()]
						var fp: float = P[3][c]
						var fq: float = Q[3][c]
						if fp >= 0.0:
							np.append(P)
						if (fp >= 0.0) != (fq >= 0.0):
							var u := fp / (fp - fq)
							var fl := []
							for c2 in 3:
								fl.append(lerpf(P[3][c2], Q[3][c2], u))
							np.append([P[0].lerp(Q[0], u), P[1].lerp(Q[1], u), P[2] if fp >= 0.0 else Q[2], fl])
					poly = np
					if poly.size() < 3:
						break
				if poly.size() < 3:
					continue
				for e in range(1, poly.size() - 1):
					for P in [poly[0], poly[e], poly[e + 1]]:
						var src: int = P[2]
						V.append(P[0] + (P[1] as Vector3).normalized() * push)
						N.append(P[1])
						for q in k:
							BO.append(bo[src * k + q])
							WE.append(we[src * k + q])
		if V.size() < 30:
			continue
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = V
		out[Mesh.ARRAY_NORMAL] = N
		out[Mesh.ARRAY_BONES] = BO
		out[Mesh.ARRAY_WEIGHTS] = WE
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if kk == 8 else 0)
		var band := MeshInstance3D.new()
		band.mesh = am
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("8a7a60")
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		band.material_override = m
		mi.get_parent().add_child(band)
		band.transform = mi.transform
		band.skin = mi.skin
		band.skeleton = band.get_path_to(sk)
		print("WRAP ok tris=", V.size() / 3, " from ", mi.name)


func _go() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var out: String = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	var pack := MiniAssembler.load_pack(dir)
	var poses := OS.get_environment("POSES").split(",", false) if OS.get_environment("POSES") != "" else PackedStringArray(["idle", "walk", "punch", "heavy2h"])
	var report := []
	for bi in range(2, args.size()):
		var body: String = args[bi]
		for pose in poses:
			var parts := {}
			if pose == "heavy2h":
				parts["hand_r"] = "hand/sword_heavy"
			if pose == "bow":
				parts["hand_l"] = "hand/bow"
			if pose == "draw":
				parts["hand_r"] = "hand/sword"
			if OS.get_environment("OUTFIT") != "":
				parts["outfit"] = OS.get_environment("OUTFIT")
			var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": parts, "paint": "defaults"}, "bare-" + body + "-" + pose, 1.0)
			if res.has("error"):
				report.append({"body": body, "pose": pose, "error": res.error})
				continue
			var cells := []
			var row := {"body": body, "pose": pose, "rigged": res.skinned, "tris": res.stats.get("tris", 0)}
			for vi in VIEWS.size():
				for sz in 2:
					var vp := SubViewport.new()
					vp.size = Vector2i(CW, CH)
					vp.own_world_3d = true
					vp.msaa_3d = Viewport.MSAA_4X
					vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
					root.add_child(vp)
					var env := WorldEnvironment.new()
					var e := Environment.new()
					e.background_mode = Environment.BG_COLOR
					e.background_color = Color("d8dade")
					e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
					e.ambient_light_color = Color("b0b6c4")
					e.ambient_light_energy = 0.6
					env.environment = e
					vp.add_child(env)
					var sun := DirectionalLight3D.new()
					sun.rotation_degrees = Vector3(-40, -25, 0)
					sun.light_energy = 1.0
					vp.add_child(sun)
					var holder := Node3D.new()
					holder.rotation_degrees.y = float(VIEWS[vi][1])
					vp.add_child(holder)
					var model := UserMinis.instantiate(str(res.id))
					var tm := TokenMini.new()
					holder.add_child(tm)
					tm.setup(model, 1, 0.0, UserMinis.info(str(res.id)).get("anims", {}))
					if body in FEMALE and OS.get_environment("OUTFIT") == "":
						_wrap(model)
					var clip := ""
					var t := 0.0
					if tm.anim:
						match pose:
							"idle":
								clip = tm.clips.get("idle", "")
								t = 0.3
							"walk":
								clip = tm.clips.get("walk", "")
								t = -0.25
							"punch":
								clip = tm.clips.get("attack", "")
								t = -0.5
							"heavy2h":
								clip = _clip(tm.anim, "Attack_Heavy_2H")
								t = 16.0 / 24.0
							"throw":
								clip = _clip(tm.anim, "Attack_Throw")
								t = -0.45
							"bow":
								clip = _clip(tm.anim, "Attack_Bow_Shot")
								t = -0.45
							"draw":
								clip = _clip(tm.anim, "Draw_Weapon")
								t = -0.5
							"cast":
								clip = _clip(tm.anim, "Cast_Bolt")
								t = -0.5
						if clip != "":
							tm.anim.play(clip)
							var ln := tm.anim.get_animation(clip).length
							tm.anim.seek(minf(ln * -t if t < 0 else t, ln * 0.999), true)
							tm.anim.pause()
							tm.set_process(false)
					row["clip"] = clip
					row["all_clips"] = tm.anim.get_animation_list() if tm.anim else []
					var cam := Camera3D.new()
					cam.projection = Camera3D.PROJECTION_ORTHOGONAL
					var ctr := Vector3(0, tm.height * 0.70, 0)
					var skl := _find(model, "Skeleton3D") as Skeleton3D
					if skl and skl.find_bone("Chest") >= 0:
						skl.force_update_all_bone_transforms()
						ctr = skl.global_transform * skl.get_bone_global_pose(skl.find_bone("Chest")).origin
					if sz == 0:
						cam.size = 0.62
						cam.position = Vector3(ctr.x, ctr.y - 0.02, 4)
					else:
						cam.size = 1.25
						cam.position = Vector3(ctr.x * 0.5, tm.height * 0.5, 4)
					vp.add_child(cam)
					cam.current = true
					var lab := Label.new()
					lab.text = "%s  %s  %s  %s" % [body, pose, VIEWS[vi][0], "close" if sz == 0 else "table"]
					lab.position = Vector2(6, 4)
					lab.add_theme_color_override("font_color", Color.BLACK)
					lab.add_theme_font_size_override("font_size", 14)
					vp.add_child(lab)
					cells.append([vp, Vector2i(vi * CW, sz * CH)])
			for k in 12:
				await process_frame
			await RenderingServer.frame_post_draw
			var sheet := Image.create(CW * 4, CH * 2, false, Image.FORMAT_RGBA8)
			for c in cells:
				var img: Image = (c[0] as SubViewport).get_texture().get_image()
				img.convert(Image.FORMAT_RGBA8)
				sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
				(c[0] as SubViewport).queue_free()
			var f := out.path_join("%s_%s.png" % [body, pose])
			sheet.save_png(f)
			row["png"] = f
			report.append(row)
			print("SHOT ", body, " ", pose, " clip=", row.get("clip", ""))
	var fj := FileAccess.open(out.path_join("shots.json"), FileAccess.WRITE)
	fj.store_string(JSON.stringify(report, " "))
	fj.close()
	print("DONE")
	quit(0)

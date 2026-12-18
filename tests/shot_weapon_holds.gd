extends SceneTree
## PROTOTYPE ONLY (weapon-holds audit, 2026-12-13). Each case is saved through the builder's Save path
## (MiniParts.save_recipe -> UserMinis -> TokenMini, the table's own path), posed at named moments of the moves the
## loadout really gets, and drawn in three views (front, three-quarter, side), close row on top, table row below.
## It also measures each pose from the posed skin: where each held item points, how long it is, how far its axis
## runs from the fist, where the second hand sits on it, and the elbow bends.
## usage: godot --path <proj> --script <this> -- <pack_dir> <out_dir> <spec.json>
## spec: {"cases": [{"name", "body", "parts": {slot: part}, "roles": [role, ...], "extra": [[label, clip, t], ...]}],
##        "times": {clip base name: [[label, t], ...], "*": [[label, t], ...]}}
##   a role resolves through the mini's own role table (tm.clips); "t" < 0 = a share of the clip length, else seconds.
##   env NOSHOT=1: measure only (no pictures). env CHESTWRAP is not needed: the cases are male bodies or wear an outfit.

const CW := 360
const CH := 440
const VIEWS := [["front", 0.0], ["q3", 45.0], ["side", 90.0]]
## fix round against the standard (2026-12-13, Fable): six cells per pose instead of three views x two sizes.
##   row 0: front, three-quarter, side (whole figure and weapon in frame: the camera fits the posed bones and held items)
##   row 1: top (straight down, the figure's forward = down the picture), table A and table B (the table's own "Angled view":
##          54 degrees down, 29 degrees round, mini at table size on a base, seen from the front-left and from behind-right)
## Lighting: key + fill + rim and a brighter ambient, so dark hands on dark weapons can be told apart.
## env OLDCELLS=1 gives the old sheet (three views, close row over table row).
const CELLS := [["front", 0.0, "close", Vector2i(0, 0)], ["q3", 45.0, "close", Vector2i(1, 0)], ["side", 90.0, "close", Vector2i(2, 0)],
	["top", 0.0, "top", Vector2i(0, 1)], ["tableA", -29.0, "table", Vector2i(1, 1)], ["tableB", 151.0, "table", Vector2i(2, 1)]]
## env BODYCELLS=1 (boar / gun height round, 2026-12-14, Fable): six close views all round the figure, for lumps and stretched skin
const BODY_CELLS := [["front", 0.0, "close", Vector2i(0, 0)], ["q3", 45.0, "close", Vector2i(1, 0)], ["side", 90.0, "close", Vector2i(2, 0)],
	["back", 180.0, "close", Vector2i(0, 1)], ["q3 left", -45.0, "close", Vector2i(1, 1)], ["side left", -90.0, "close", Vector2i(2, 1)]]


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


func _short(clip: String) -> String:
	return clip.get_slice("|", clip.get_slice_count("|") - 1)


## posed points of the surfaces whose material starts with `want`, in the holder's space
func _held_points(model: Node3D, sk: Skeleton3D, want: String, holder: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var m := mi.mesh as ArrayMesh
		if m == null or mi.skin == null:
			continue
		var bind_bone := {}
		for j in mi.skin.get_bind_count():
			var b := mi.skin.get_bind_bone(j)
			if b < 0:
				b = sk.find_bone(str(mi.skin.get_bind_name(j)))
			bind_bone[j] = b
		var to_h := holder.global_transform.affine_inverse() * sk.global_transform
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s)
			if mat == null or not str(mat.resource_name).begins_with(want):
				continue
			var arr := m.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bo = arr[Mesh.ARRAY_BONES]
			var we = arr[Mesh.ARRAY_WEIGHTS]
			if bo == null or we == null:
				continue
			var k: int = bo.size() / maxi(v.size(), 1)
			for i in v.size():
				var p := Vector3.ZERO
				var ws := 0.0
				for q in k:
					var w: float = we[i * k + q]
					if w <= 0.0:
						continue
					var j2: int = bo[i * k + q]
					var b2: int = bind_bone.get(j2, -1)
					if b2 < 0:
						continue
					p += (sk.get_bone_global_pose(b2) * mi.skin.get_bind_pose(j2) * v[i]) * w
					ws += w
				if ws > 0.0:
					out.append(to_h * (p / ws))
	return out


func _bone(sk: Skeleton3D, holder: Node3D, names: Array) -> Vector3:
	for n in names:
		var b := sk.find_bone(str(n))
		if b >= 0:
			return holder.global_transform.affine_inverse() * sk.global_transform * sk.get_bone_global_pose(b).origin
	return Vector3(INF, INF, INF)


func _r3(v: Vector3) -> Array:
	# figure directions: left (+X), forward (+Z), up (+Y); the figure faces +Z in the holder
	return [snappedf(v.x, 0.001), snappedf(v.z, 0.001), snappedf(v.y, 0.001)]


func _measure(model: Node3D, sk: Skeleton3D, holder: Node3D, held: Array) -> Dictionary:
	sk.force_update_all_bone_transforms()
	var d := {}
	var J := {}
	for s in ["L", "R"]:
		J["sh" + s] = _bone(sk, holder, ["UpperArm_" + s, "UpperArm." + s])
		J["el" + s] = _bone(sk, holder, ["LowerArm_" + s, "LowerArm." + s])
		J["wr" + s] = _bone(sk, holder, ["Wrist_" + s, "Wrist." + s])
		J["mid" + s] = _bone(sk, holder, ["Middle1_" + s, "Middle1." + s, "Middle2_" + s])
		d["elbow_bend_" + s] = snappedf(180.0 - rad_to_deg(((J["sh" + s] as Vector3) - J["el" + s]).angle_to((J["wr" + s] as Vector3) - J["el" + s])), 1)
		d["wrist_" + s] = _r3(J["wr" + s])
	for s in ["L", "R"]:
		d["hip_" + s] = _r3(_bone(sk, holder, ["UpperLeg_" + s, "UpperLeg." + s]))
		d["knee_" + s] = _r3(_bone(sk, holder, ["LowerLeg_" + s, "LowerLeg." + s]))
		d["foot_" + s] = _r3(_bone(sk, holder, ["Foot_" + s, "Foot." + s]))
		d["shoulder_" + s] = _r3(J["sh" + s])
		d["elbow_" + s] = _r3(J["el" + s])
	var head := _bone(sk, holder, ["Head"])
	var neck := _bone(sk, holder, ["Neck"])
	d["neck"] = _r3(neck)
	d["head"] = _r3(head)
	d["shoulder_mid"] = _r3((J["shL"] + J["shR"]) * 0.5)
	var arm: float = (J["shR"] as Vector3).distance_to(J["elR"]) + (J["elR"] as Vector3).distance_to(J["wrR"])
	d["arm_len"] = snappedf(arm, 0.001)
	for s in held:
		var P := _held_points(model, sk, "built_mini_held_" + str(s).to_lower(), holder)
		if P.size() < 4:
			d["item_" + s] = {"error": "no held points"}
			continue
		var c := Vector3.ZERO
		for p in P:
			c += p
		c /= P.size()
		# principal axis by power iteration on the covariance
		var xx := 0.0
		var xy := 0.0
		var xz := 0.0
		var yy := 0.0
		var yz := 0.0
		var zz := 0.0
		for p in P:
			var q := p - c
			xx += q.x * q.x
			xy += q.x * q.y
			xz += q.x * q.z
			yy += q.y * q.y
			yz += q.y * q.z
			zz += q.z * q.z
		var u := Vector3(1, 1, 1).normalized()
		for it in 60:
			u = Vector3(xx * u.x + xy * u.y + xz * u.z, xy * u.x + yy * u.y + yz * u.z, xz * u.x + yz * u.y + zz * u.z).normalized()
		var wr: Vector3 = J["wr" + s]
		var mid: Vector3 = J["mid" + s] if (J["mid" + s] as Vector3).x != INF else wr
		var g := (wr + mid) * 0.5                  # the fist: between the wrist and the middle knuckle
		var tg := (g - c).dot(u)
		var t0 := INF
		var t1 := -INF
		for p in P:
			var t := (p - c).dot(u)
			t0 = minf(t0, t)
			t1 = maxf(t1, t)
		var lo := tg - t0
		var hi := t1 - tg
		var dirv := u if hi >= lo else -u          # toward the long end (the blade / head / barrel)
		var tip := c + u * (t1 if hi >= lo else t0)
		var butt := c + u * (t0 if hi >= lo else t1)
		var axis_pt := c + u * tg
		var e := {}
		e["length"] = snappedf(t1 - t0, 0.001)
		e["length_vs_arm"] = snappedf((t1 - t0) / maxf(arm, 1e-6), 0.01)
		e["long_end_from_fist"] = snappedf(maxf(lo, hi), 0.001)
		e["short_end_from_fist"] = snappedf(minf(lo, hi), 0.001)
		e["dir_long_end"] = _r3(dirv)
		e["tip"] = _r3(tip)
		e["butt"] = _r3(butt)
		e["fist_off_axis"] = snappedf(g.distance_to(axis_pt), 0.001)
		var fa: Vector3 = (wr - (J["el" + s] as Vector3)).normalized()
		e["angle_to_forearm_deg"] = snappedf(rad_to_deg(fa.angle_to(dirv)), 1)
		# the other hand on the same item
		var o := "L" if s == "R" else "R"
		var go: Vector3 = ((J["wr" + o] as Vector3) + ((J["mid" + o] as Vector3) if (J["mid" + o] as Vector3).x != INF else (J["wr" + o] as Vector3))) * 0.5
		var to := (go - c).dot(u)
		e["other_fist_off_axis"] = snappedf(go.distance_to(c + u * to), 0.001)
		e["other_fist_along_from_fist"] = snappedf((to - tg) * (1.0 if hi >= lo else -1.0), 0.001)   # + = toward the long end
		# nearest the item's long half comes to the head/neck line
		var hn := 1e9
		for i in 11:
			var p2 := axis_pt + dirv * (maxf(lo, hi) * i / 10.0)
			var ab := head - neck
			var uu := clampf((p2 - neck).dot(ab) / maxf(ab.dot(ab), 1e-9), 0.0, 1.6)
			hn = minf(hn, p2.distance_to(neck + ab * uu))
		e["long_half_to_head"] = snappedf(hn, 0.001)
		e["fist_vs_shoulder_up"] = snappedf((g - (J["sh" + s] as Vector3)).y, 0.001)
		e["fist_vs_head_up"] = snappedf((g - head).y, 0.001)
		e["fist_fwd_of_shoulder"] = snappedf((g - (J["sh" + s] as Vector3)).z, 0.001)
		# the eye against the top of the gun (2026-12-15, Fable): eye centres by side, the highest point of the item (sights and lock
		# included), the rear end (the last 6 % of its length) as the butt
		var top := -INF
		var top_at := Vector3.ZERO
		var rear := Vector3.ZERO
		var rear_hi := -INF
		var rear_lo := INF
		var rn := 0
		for p in P:
			if p.y > top:
				top = p.y
				top_at = p
			var tt := (p - butt).dot(dirv)
			if tt < (t1 - t0) * 0.06:
				rear += p
				rn += 1
				rear_hi = maxf(rear_hi, p.y)
				rear_lo = minf(rear_lo, p.y)
		e["top"] = _r3(top_at)
		# the barrel alone (a gun's stock drops, so the long axis is not the barrel): the highest point near the muzzle and at mid length
		var bar := [[0.50, 0.66, -INF, 0.0], [0.80, 0.90, -INF, 0.0]]
		for p in P:
			var tn := (p - butt).dot(dirv) / maxf(t1 - t0, 1e-6)
			for q in bar:
				if tn >= q[0] and tn <= q[1] and p.y > q[2]:
					q[2] = p.y
					q[3] = p.z
		e["barrel_tops"] = [[snappedf(bar[0][3], 0.001), snappedf(bar[0][2], 0.001)], [snappedf(bar[1][3], 0.001), snappedf(bar[1][2], 0.001)]]
		e["rear"] = _r3(rear / maxi(rn, 1))
		e["rear_hi_lo"] = [snappedf(rear_hi, 0.001), snappedf(rear_lo, 0.001)]
		d["item_" + s] = e
	# the head's bind-to-posed transform (holder space), so the eyes can be placed from the body file
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null or d.has("head_xf"):
			continue
		for j in mi.skin.get_bind_count():
			var nm := str(mi.skin.get_bind_name(j))
			var b := mi.skin.get_bind_bone(j)
			if b < 0:
				b = sk.find_bone(nm)
			if b >= 0 and sk.get_bone_name(b) == "Head":
				var x := holder.global_transform.affine_inverse() * sk.global_transform * sk.get_bone_global_pose(b) * mi.skin.get_bind_pose(j)
				d["head_xf"] = [x.basis.x.x, x.basis.y.x, x.basis.z.x, x.origin.x, x.basis.x.y, x.basis.y.y, x.basis.z.y, x.origin.y, x.basis.x.z, x.basis.y.z, x.basis.z.z, x.origin.z]
	return d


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
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[2]))
	DirAccess.make_dir_recursive_absolute(out)
	var pack := MiniAssembler.load_pack(dir)
	if OS.get_environment("ARMSUP") != "":          # env ARMSUP=1: pictures of outfits in the moves their no_arms_up flag keeps from them
		for k in pack.parts:
			(pack.parts[k] as Dictionary).erase("no_arms_up")
	var times: Dictionary = spec.get("times", {})
	var noshot := OS.get_environment("NOSHOT") != ""
	var report := []
	for case in spec.cases:
		var body: String = case.body
		var parts: Dictionary = case.get("parts", {})
		var res := MiniParts.save_recipe(pack, dir, {"body": body, "parts": parts, "paint": "defaults"}, "wh-" + str(case.name), 1.0)
		if res.has("error"):
			report.append({"case": case.name, "error": res.error})
			print("CASEERR ", case.name, " ", res.error)
			continue
		var anims: Dictionary = UserMinis.info(str(res.id)).get("anims", {})
		var held := []
		if parts.has("hand_r") and not str(parts.hand_r).ends_with("shield") and not str(parts.hand_r).ends_with("buckler"):
			held.append("R")
		if parts.has("hand_l") and not str(parts.hand_l).ends_with("shield") and not str(parts.hand_l).ends_with("buckler"):
			held.append("L")
		# the poses: [label, clip spec, t]
		var probe := TokenMini.new()
		var pm := UserMinis.instantiate(str(res.id))
		probe.setup(pm, 1, 0.0, anims)
		var poses := []
		for role in case.get("roles", []):
			var cl := str(probe.clips.get(role, ""))
			if cl == "":
				report.append({"case": case.name, "role": role, "error": "no clip for this role"})
				continue
			var base := _short(cl)
			var tl: Array = times.get(base, times.get(base.trim_suffix("_L"), times.get("*", [["mid", -0.5]])))
			for lt in tl:
				poses.append([str(role) + ":" + str(lt[0]), cl, float(lt[1])])
		for ex in case.get("extra", []):
			var cl2 := _clip(probe.anim, str(ex[1])) if probe.anim else ""
			if cl2 != "":
				poses.append([str(ex[0]), cl2, float(ex[2])])
		var roles_seen := probe.clips.duplicate()
		probe.free()
		for pz in poses:
			var cells := []
			var row := {"case": case.name, "body": body, "parts": parts, "pose": pz[0], "clip": _short(str(pz[1])), "t": pz[2], "roles": roles_seen}
			var old_cells := OS.get_environment("OLDCELLS") != ""
			var cell_list := []
			if old_cells:
				for vi0 in (1 if noshot else VIEWS.size()):
					for sz0 in (1 if noshot else 2):
						cell_list.append([VIEWS[vi0][0], VIEWS[vi0][1], "close" if sz0 == 0 else "oldtable", Vector2i(vi0, sz0)])
			else:
				cell_list = [CELLS[0]] if noshot else (BODY_CELLS if OS.get_environment("BODYCELLS") != "" else CELLS)
			var first := true
			for cell in cell_list:
				var kind: String = cell[2]
				var vp := SubViewport.new()
				vp.size = Vector2i(CW, CH)
				vp.own_world_3d = true
				vp.msaa_3d = Viewport.MSAA_4X
				vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				root.add_child(vp)
				var env := WorldEnvironment.new()
				var e := Environment.new()
				e.background_mode = Environment.BG_COLOR
				e.background_color = Color("d8dade") if old_cells else Color("8f9aad")
				e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
				e.ambient_light_color = Color("b0b6c4") if old_cells else Color("dfe3ea")
				e.ambient_light_energy = 0.6 if old_cells else 0.95
				env.environment = e
				vp.add_child(env)
				var sun := DirectionalLight3D.new()
				sun.rotation_degrees = Vector3(-40, -25, 0)
				vp.add_child(sun)
				if not old_cells:
					sun.light_energy = 0.9
					var fill := DirectionalLight3D.new()          # from the camera's lower right: opens the shadow side
					fill.rotation_degrees = Vector3(10, 35, 0)
					fill.light_energy = 0.45
					vp.add_child(fill)
					var rim := DirectionalLight3D.new()           # from behind and above: a light edge round dark shapes
					rim.rotation_degrees = Vector3(-35, 160, 0)
					rim.light_energy = 0.8
					vp.add_child(rim)
				var holder := Node3D.new()
				holder.rotation_degrees.y = float(cell[1])
				vp.add_child(holder)
				var model := UserMinis.instantiate(str(res.id))
				var tm := TokenMini.new()
				holder.add_child(tm)
				tm.setup(model, 1, 0.0, anims)
				if body in ["std_f", "heavy_f", "lamia_f", "spider_f"] and not (OS.get_environment("DRESSEDNOWRAP") == "1" and str(parts.get("outfit", "")) != ""):      # DRESSEDNOWRAP=1: an outfit is worn, show it whole. female bodies: the plain chest wrap (picture only)
					_wrap(model)
				var clip: String = pz[1]
				if tm.anim and clip != "":
					tm.anim.play(clip)
					var ln := tm.anim.get_animation(clip).length
					var t: float = pz[2]
					tm.anim.seek(minf(ln * -t if t < 0 else t, ln * 0.999), true)
					tm.anim.pause()
					tm.set_process(false)
					row["clip_len"] = snappedf(ln, 0.001)
				var skl := _find(model, "Skeleton3D") as Skeleton3D
				if tm.bow_gear and skl:
					skl.force_update_all_bone_transforms()
					tm.bow_gear.refresh()      # fix round 2: the string and arrow at this moment of the clip
				if first and skl:
					row["m"] = _measure(model, skl, holder, held)
				first = false
				if tm.anim and clip != "" and TokenMini.draw_hides(clip, tm.anim.current_animation_position):
					tm.hide_held(TokenMini.draw_side(clip), 9999.0)      # as the table plays it: no blade before it clears the hip
					row["hidden"] = TokenMini.draw_side(clip)
				var cam := Camera3D.new()
				cam.projection = Camera3D.PROJECTION_ORTHOGONAL
				var ctr := Vector3(0, tm.height * 0.70, 0)
				if skl and skl.find_bone("Chest") >= 0:
					skl.force_update_all_bone_transforms()
					ctr = skl.global_transform * skl.get_bone_global_pose(skl.find_bone("Chest")).origin
				# the posed figure's box (bones + held items), in the viewport's own space
				var box := AABB(Vector3(0, tm.height * 0.5, 0), Vector3.ZERO)
				if skl and not old_cells:
					for bi in skl.get_bone_count():
						box = box.expand(skl.global_transform * skl.get_bone_global_pose(bi).origin)
					for hp in _held_points(model, skl, "built_mini_held_", holder):
						box = box.expand(holder.global_transform * hp)
					box = box.grow(tm.height * 0.10)
					box = box.expand(Vector3(box.position.x, 0.0, box.position.z))
				var zb := OS.get_environment("ZOOMBONE")
				if zb != "" and skl and skl.find_bone(zb) >= 0 and kind == "close":
					# a close look at one bone (the fist): env ZOOMBONE, ZOOMSIZE
					var zp := skl.global_transform * skl.get_bone_global_pose(skl.find_bone(zb)).origin
					cam.size = float(OS.get_environment("ZOOMSIZE")) if OS.get_environment("ZOOMSIZE") != "" else 0.28
					cam.position = Vector3(zp.x, zp.y, 4)
				elif old_cells and kind == "close":
					cam.size = 0.95
					cam.position = Vector3(ctr.x, ctr.y + 0.02, 4)
				elif old_cells:
					cam.size = 1.45
					cam.position = Vector3(ctr.x * 0.5, tm.height * 0.55, 4)
				elif kind == "close":
					var bc := box.get_center()
					cam.size = maxf(tm.height * 1.18, maxf(box.size.y * 1.04, box.size.x * 1.04 * float(CH) / float(CW)))
					cam.position = Vector3(bc.x, bc.y, 6)
				elif kind == "top":
					var bc2 := box.get_center()
					cam.size = maxf(tm.height * 1.18, maxf(box.size.z * 1.04, box.size.x * 1.04 * float(CH) / float(CW)))
					cam.position = Vector3(bc2.x, 8, bc2.z)
					cam.rotation_degrees = Vector3(-90, 0, 0)     # looking straight down; the figure's forward (+Z) runs down the picture
				else:
					# the table's "Angled view": pitch 0.95 rad; the mini about a quarter of the cell tall, on a base, on a map-coloured floor
					cam.size = tm.height * 3.0
					var pr := 0.95
					cam.position = Vector3(0, tm.height * 0.45, 0) + Vector3(0, sin(pr), cos(pr)) * 8.0
					cam.rotation = Vector3(-pr, 0, 0)
					var floor_mi := MeshInstance3D.new()
					var pm2 := PlaneMesh.new()
					pm2.size = Vector2(12, 12)
					floor_mi.mesh = pm2
					var fm := StandardMaterial3D.new()
					fm.albedo_color = Color("6f7a55")
					floor_mi.material_override = fm
					floor_mi.position.y = -0.012
					vp.add_child(floor_mi)
					var disc := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 0.46
					cm.bottom_radius = 0.46
					cm.height = 0.01
					disc.mesh = cm
					var dm := StandardMaterial3D.new()
					dm.albedo_color = Color("2b2b30")
					disc.material_override = dm
					disc.position.y = -0.006
					vp.add_child(disc)
				vp.add_child(cam)
				cam.current = true
				var lab := Label.new()
				lab.text = "%s  %s  %s" % [case.name, pz[0], cell[0]]
				lab.position = Vector2(6, 4)
				lab.add_theme_color_override("font_color", Color.BLACK)
				lab.add_theme_font_size_override("font_size", 13)
				vp.add_child(lab)
				cells.append([vp, Vector2i((cell[3] as Vector2i).x * CW, (cell[3] as Vector2i).y * CH)])
			for k in 10:
				await process_frame
			if not noshot:
				await RenderingServer.frame_post_draw
				var sheet := Image.create(CW * 3, CH * 2, false, Image.FORMAT_RGBA8)
				for c in cells:
					var img: Image = (c[0] as SubViewport).get_texture().get_image()
					img.convert(Image.FORMAT_RGBA8)
					sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), c[1])
				var f := out.path_join("%s__%s.png" % [case.name, str(pz[0]).replace(":", "-")])
				sheet.save_png(f)
				row["png"] = f
			for c in cells:
				(c[0] as SubViewport).queue_free()
			report.append(row)
			print("POSE ", case.name, " ", pz[0], " ", _short(str(pz[1])))
		await process_frame
	var fj := FileAccess.open(out.path_join("holds.json"), FileAccess.WRITE)
	fj.store_string(JSON.stringify(report, " "))
	fj.close()
	print("DONE ", report.size())
	quit(0)

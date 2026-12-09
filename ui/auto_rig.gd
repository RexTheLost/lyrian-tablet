class_name AutoRig
extends RefCounted
## Bones and clips for a model made from a picture (DESIGN.txt "TOKEN MINIS FROM A PICTURE").
## A bundled CC0 Quaternius mini is the template: its whole scene (armature, skeleton, animations)
## is copied, its own meshes are dropped, its bones are moved to fit the new model (per-axis fit of
## the two shapes), and the new model is skinned with weights copied from the template's nearest
## surface points. The template's clips then play on the new model.
##   rig(model, "biped" | "quad") -> Node3D (or null)
##   orient_quad(model) - turns a sideways animal so its head points +Z, like the templates

const TEMPLATES := {
	"biped": "res://assets/rig/person.glb",
	"quad": "res://assets/rig/animal.glb",
}
## Clips kept (by the end of their name); the rest are dropped to keep the file small.
const KEEP := {
	"biped": ["Idle", "Walk", "Run", "Sword_Slash", "HitRecieve", "Death"],
	"quad": ["Idle", "Walk", "Gallop", "Attack", "Idle_HitReact_Left", "Death"],
}


const SMOOTH_STEPS := 6     # weight smoothing passes over the model's surface


class Surf:
	var arrays: Array          # Mesh arrays, positions already in the model's root space
	var material: Material


## Every mesh surface of `top` with its vertices (and normals) moved into `top`'s space.
static func _surfaces(top: Node3D) -> Array:
	var out := []
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if not (n is MeshInstance3D) or (n as MeshInstance3D).mesh == null:
			continue
		var mi := n as MeshInstance3D
		var xf := _to_top(mi, top)
		for i in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var a := mi.mesh.surface_get_arrays(i)
			var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			for j in p.size():
				p[j] = xf * p[j]
			a[Mesh.ARRAY_VERTEX] = p
			if a[Mesh.ARRAY_NORMAL] != null:
				var nr: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
				var b := xf.basis.inverse().transposed()
				for j in nr.size():
					nr[j] = (b * nr[j]).normalized()
				a[Mesh.ARRAY_NORMAL] = nr
			a[Mesh.ARRAY_BONES] = null
			a[Mesh.ARRAY_WEIGHTS] = null
			a[Mesh.ARRAY_TANGENT] = null
			var s := Surf.new()
			s.arrays = a
			var mat := mi.get_active_material(i)
			s.material = mat
			out.append(s)
	return out


static func _to_top(n: Node, top: Node) -> Transform3D:
	var xf := Transform3D()
	var cur := n
	while cur != null and cur != top:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s:
			return s
	return null


## Robust box of a point set: 2nd-98th percentile on each axis (a held bow or a tail tip doesn't
## stretch the fit).
static func _box(pts: PackedVector3Array) -> AABB:
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	for ax in 3:
		var vals := PackedFloat32Array()
		vals.resize(pts.size())
		for i in pts.size():
			vals[i] = pts[i][ax]
		vals.sort()
		lo[ax] = vals[int(vals.size() * 0.02)]
		hi[ax] = vals[mini(vals.size() - 1, int(vals.size() * 0.98))]
	return AABB(lo, hi - lo)


## Template rest-pose vertices (skinning applied) in the template root's space, with each vertex's
## 4 skeleton bone indices and weights.
static func _template_points(tpl: Node3D, skel: Skeleton3D) -> Dictionary:
	var pos := PackedVector3Array()
	var bones := PackedInt32Array()
	var wts := PackedFloat32Array()
	var skel_xf := _to_top(skel, tpl)
	var stack: Array = [tpl]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if not (n is MeshInstance3D) or (n as MeshInstance3D).mesh == null:
			continue
		var mi := n as MeshInstance3D
		var skin := mi.skin
		if skin == null:
			continue
		var bind_bone := PackedInt32Array()
		var bind_pose := []
		for b in skin.get_bind_count():
			var bi := skin.get_bind_bone(b)
			if bi < 0:
				bi = skel.find_bone(skin.get_bind_name(b))
			bind_bone.append(bi)
			bind_pose.append(skin.get_bind_pose(b))
		for i in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(i)
			if a[Mesh.ARRAY_BONES] == null or a[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var bo = a[Mesh.ARRAY_BONES]
			var we = a[Mesh.ARRAY_WEIGHTS]
			var per := int(we.size() / maxi(1, p.size()))
			for j in p.size():
				var v := Vector3.ZERO
				var best := []
				for k in per:
					var w: float = we[j * per + k]
					var b: int = bo[j * per + k]
					if w <= 0.0 or b >= bind_bone.size() or bind_bone[b] < 0:
						continue
					v += (skel.get_bone_global_rest(bind_bone[b]) * (bind_pose[b] as Transform3D) * p[j]) * w
					best.append([w, bind_bone[b]])
				if best.is_empty():
					continue
				best.sort_custom(func(x, y): return x[0] > y[0])
				var sw := 0.0
				for k in mini(4, best.size()):
					sw += best[k][0]
				pos.append(skel_xf * v)
				for k in 4:
					if k < best.size():
						bones.append(best[k][1])
						wts.append(best[k][0] / sw)
					else:
						bones.append(0)
						wts.append(0.0)
	return {"pos": pos, "bones": bones, "wts": wts}


## The template in its BIND pose (the pose its mesh was skinned in: a clean T-pose for the
## Quaternius person, while its rest pose is mid-stride with the arms down). Returns the raw
## vertices (template root space) with 4 bones + weights each, and every bone's bind-pose global
## transform in root space ("glob"; bones the skin doesn't list follow their parent's rest offset).
static func _bind_reference(tpl: Node3D, skel: Skeleton3D) -> Dictionary:
	var skel_xf := _to_top(skel, tpl)
	var n := skel.get_bone_count()
	var bind_g := {}            # bone -> skeleton-space bind global
	var pos := PackedVector3Array()
	var bones := PackedInt32Array()
	var wts := PackedFloat32Array()
	for mi in tpl.find_children("*", "MeshInstance3D", true, false):
		var skin: Skin = (mi as MeshInstance3D).skin
		if skin == null or (mi as MeshInstance3D).mesh == null:
			continue
		var bind_bone := PackedInt32Array()
		for b in skin.get_bind_count():
			var bi := skin.get_bind_bone(b)
			if bi < 0:
				bi = skel.find_bone(skin.get_bind_name(b))
			bind_bone.append(bi)
			if bi >= 0 and not bind_g.has(bi):
				bind_g[bi] = skin.get_bind_pose(b).affine_inverse()
		# the mesh's own transform under the skeleton is applied by skinning; raw vertices are in
		# the bind (skeleton) space already
		var m: Mesh = (mi as MeshInstance3D).mesh
		# a prop hung on ONE bone (the Adventurer's backpack) keeps its vertices in that bone's own
		# space, not the bind space: leave it out of the body shape
		var one_bone := -2
		for i in m.get_surface_count():
			var a0 := m.surface_get_arrays(i)
			if a0[Mesh.ARRAY_BONES] == null:
				continue
			var bo0 = a0[Mesh.ARRAY_BONES]
			var we0 = a0[Mesh.ARRAY_WEIGHTS]
			var per0 := int(we0.size() / maxi(1, (a0[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()))
			for j in range(0, we0.size(), per0):
				var top: int = bo0[j]
				if one_bone == -2:
					one_bone = top
				elif top != one_bone:
					one_bone = -1
					break
		if one_bone >= 0:
			continue
		for i in m.get_surface_count():
			var a := m.surface_get_arrays(i)
			if a[Mesh.ARRAY_BONES] == null or a[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var p: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var bo = a[Mesh.ARRAY_BONES]
			var we = a[Mesh.ARRAY_WEIGHTS]
			var per := int(we.size() / maxi(1, p.size()))
			for j in p.size():
				var best := []
				for k in per:
					var w: float = we[j * per + k]
					var b: int = bo[j * per + k]
					if w > 0.0 and b < bind_bone.size() and bind_bone[b] >= 0:
						best.append([w, bind_bone[b]])
				if best.is_empty():
					continue
				best.sort_custom(func(x, y): return x[0] > y[0])
				var sw := 0.0
				for k in mini(4, best.size()):
					sw += best[k][0]
				pos.append(skel_xf * p[j])
				for k in 4:
					bones.append(best[k][1] if k < best.size() else 0)
					wts.append(best[k][0] / sw if k < best.size() else 0.0)
	var glob := []
	glob.resize(n)
	for b in n:
		var g: Transform3D
		if bind_g.has(b):
			g = bind_g[b]
		else:
			var par := skel.get_bone_parent(b)
			g = skel.get_bone_rest(b) if par < 0 else (glob[par] as Transform3D) * skel.get_bone_rest(b)
			glob[b] = g          # skeleton space for now; converted below
			continue
		glob[b] = g
	for b in n:
		glob[b] = skel_xf * (glob[b] as Transform3D)
	return {"pos": pos, "bones": bones, "wts": wts, "glob": glob}


## Measures how the model holds its arms and legs (front view, model space, Y up): the arm angle
## below horizontal per side (0 = T-pose, ~45 = A-pose, ~80 = arms at the sides) and the leg
## spread per side, from where the hands and feet are. `ref` is the template bind reference.
static func _measure_pose(pts: PackedVector3Array, ref: Dictionary, skel: Skeleton3D) -> Dictionary:
	var mb := _box(pts)
	var rb := _box(ref.pos)
	var s := mb.size.y / maxf(rb.size.y, 1e-4)          # height ratio: proportions assumed human
	var glob: Array = ref.glob
	var to_m := func(p: Vector3) -> Vector3: return Vector3((p.x - rb.get_center().x) * s + mb.get_center().x, (p.y - rb.position.y) * s + mb.position.y, (p.z - rb.get_center().z) * s + mb.get_center().z)
	var out := {}
	for side in ["L", "R"]:
		var sg := 1.0 if side == "L" else -1.0
		var ua := skel.find_bone("UpperArm." + side)
		var ul := skel.find_bone("UpperLeg." + side)
		var chest := skel.find_bone("Chest")
		if ua < 0 or ul < 0:
			continue
		var sh: Vector3 = to_m.call((glob[ua] as Transform3D).origin)
		var hip: Vector3 = to_m.call((glob[ul] as Transform3D).origin)
		var torso_half := absf(sh.x - mb.get_center().x) * 1.6     # shoulder width + a sleeve: past it is arm
		var hip_y := hip.y
		# arm: the point farthest from the shoulder among points outside the torso, above the hips
		var hand := Vector3.ZERO
		var best := -1.0
		var feet := Vector3.ZERO
		var nf := 0
		for p in pts:
			var dx := (p.x - mb.get_center().x) * sg
			if dx > torso_half and p.y > hip_y - 0.05 * mb.size.y:
				var d := p.distance_to(sh)
				if d > best:
					best = d
					hand = p
			if dx > 0.0 and p.y < mb.position.y + 0.06 * mb.size.y:
				feet += p
				nf += 1
		var arm := 80.0
		if best > 0.15 * mb.size.y:
			var v := hand - sh
			arm = clampf(rad_to_deg(atan2(-v.y, absf(v.x))), -10.0, 85.0)
		var leg := 0.0
		if nf > 0:
			feet /= nf
			leg = clampf(rad_to_deg(atan2((feet.x - hip.x) * sg, hip.y - feet.y)), -10.0, 35.0)
		out[side] = {"arm": arm, "leg": leg}
	return out


## Bends the bind reference's arm and leg chains to the measured pose: each chain turns about its
## root joint around the forward axis; vertices follow by their weights.
static func _pose_reference(ref: Dictionary, skel: Skeleton3D, pose: Dictionary) -> void:
	var n := skel.get_bone_count()
	var delta := []
	delta.resize(n)
	for b in n:
		delta[b] = Transform3D()
	var glob: Array = ref.glob
	var chain := func(root: int) -> Array:
		var out := [root]
		var i := 0
		while i < out.size():
			for c in skel.get_bone_children(out[i]):
				out.append(c)
			i += 1
		return out
	for side in pose:
		var sg := 1.0 if side == "L" else -1.0
		var turns := [["UpperArm." + side, -float(pose[side].arm) * sg, []],
				["UpperLeg." + side, float(pose[side].leg) * sg, ["Foot." + side]]]
		for t in turns:
			var root := skel.find_bone(t[0])
			if root < 0 or is_zero_approx(t[1]):
				continue
			var piv: Vector3 = (glob[root] as Transform3D).origin
			var r := Transform3D(Basis(Vector3(0, 0, 1), deg_to_rad(t[1])), Vector3.ZERO)
			var d := Transform3D(Basis(), piv) * r * Transform3D(Basis(), -piv)
			var members: Array = chain.call(root)
			for extra in t[2]:
				var eb := skel.find_bone(extra)
				if eb >= 0:
					members.append_array(chain.call(eb))
			for b in members:
				delta[b] = d
	for b in n:
		glob[b] = (delta[b] as Transform3D) * (glob[b] as Transform3D)
	var p: PackedVector3Array = ref.pos
	for i in p.size():
		var v := Vector3.ZERO
		for q in 4:
			var w: float = ref.wts[i * 4 + q]
			if w > 0.0:
				v += ((delta[ref.bones[i * 4 + q]] as Transform3D) * p[i]) * w
		p[i] = v
	ref.pos = p


## A uniform grid over points for nearest-neighbour lookups.
class Grid:
	var cell: float
	var cells := {}
	var pts: PackedVector3Array

	func _init(p: PackedVector3Array, c: float) -> void:
		pts = p
		cell = c
		for i in p.size():
			var k := Vector3i((p[i] / cell).floor())
			if not cells.has(k):
				cells[k] = PackedInt32Array()
			cells[k].append(i)

	## Up to n nearest point indices with their distances: [[i, d], ...].
	func nearest(q: Vector3, n: int) -> Array:
		var c := Vector3i((q / cell).floor())
		var r := 1
		var found := []
		while true:
			found.clear()
			for x in range(c.x - r, c.x + r + 1):
				for y in range(c.y - r, c.y + r + 1):
					for z in range(c.z - r, c.z + r + 1):
						var lst = cells.get(Vector3i(x, y, z))
						if lst == null:
							continue
						for i in lst:
							found.append([i, q.distance_to(pts[i])])
			if found.size() >= n or r > 12:
				break
			r += 1
		found.sort_custom(func(a, b): return a[1] < b[1])
		return found.slice(0, n)


## Turns an animal so its long side runs along Z with the head at +Z (the templates face +Z).
## The head end is the end whose top is higher (heads and ears stand above the rump; most tails
## don't). The dialog's Turn button fixes a wrong guess.
static func orient_quad(model: Node3D) -> float:
	var pts := PackedVector3Array()
	for s in _surfaces(model):
		pts.append_array(s.arrays[Mesh.ARRAY_VERTEX])
	if pts.size() < 10:
		return 0.0
	var box := _box(pts)
	var yaw := 0.0
	var along_x := box.size.x > box.size.z
	var lo: float = box.position.x if along_x else box.position.z
	var len: float = box.size.x if along_x else box.size.z
	var top_lo := -1e9
	var top_hi := -1e9
	for p in pts:
		var t: float = ((p.x if along_x else p.z) - lo) / maxf(len, 0.001)
		if t < 0.25:
			top_lo = maxf(top_lo, p.y)
		elif t > 0.75:
			top_hi = maxf(top_hi, p.y)
	var head_high := top_hi >= top_lo        # head at +X (or +Z)
	if along_x:
		yaw = -90.0 if head_high else 90.0   # +X -> +Z is a -90 turn about Y
	else:
		yaw = 0.0 if head_high else 180.0
	return yaw


## The model wrapped in a node turned `yaw_deg` about Y (a static mini keeps the turn this way).
static func turned(model: Node3D, yaw_deg: float) -> Node3D:
	if is_zero_approx(fmod(yaw_deg, 360.0)):
		return model
	var root := Node3D.new()
	root.name = "Mini"
	var pivot := Node3D.new()
	pivot.name = "Turn"
	pivot.rotation_degrees.y = yaw_deg
	root.add_child(pivot)
	pivot.add_child(model)
	return root


## The rigged model, or null if the template or model can't be read. `model` is not changed.
static func rig(model: Node3D, kind: String, yaw_deg := 0.0) -> Node3D:
	var path: String = TEMPLATES.get(kind, "")
	if path == "" or not ResourceLoader.exists(path):
		return null
	var tpl := (load(path) as PackedScene).instantiate() as Node3D
	var skel := _find_skeleton(tpl)
	if skel == null:
		tpl.free()
		return null
	# people: the template's bind T-pose, bent to the model's own arm and leg pose, so the clips
	# (whole poses, not offsets) bring a T- or A-posed model's arms down to its sides
	var biped := kind == "biped"
	var ref := {}
	if biped:
		ref = _bind_reference(tpl, skel)
		biped = (ref.pos as PackedVector3Array).size() >= 10
	var tp: Dictionary = ref if biped else _template_points(tpl, skel)
	var surfs := _surfaces(model)
	var turn := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var tgt := PackedVector3Array()
	for s in surfs:
		var p: PackedVector3Array = s.arrays[Mesh.ARRAY_VERTEX]
		for j in p.size():
			p[j] = turn * p[j]
		s.arrays[Mesh.ARRAY_VERTEX] = p
		if s.arrays[Mesh.ARRAY_NORMAL] != null:
			var nr: PackedVector3Array = s.arrays[Mesh.ARRAY_NORMAL]
			for j in nr.size():
				nr[j] = turn * nr[j]
			s.arrays[Mesh.ARRAY_NORMAL] = nr
		tgt.append_array(p)
	if tgt.size() < 10 or tp.pos.size() < 10:
		tpl.free()
		return null
	var skel_xf := _to_top(skel, tpl)
	var inv_skel := skel_xf.affine_inverse()
	var n := skel.get_bone_count()
	var straight := []         # people: bind globals before bending (root space), for the clips
	if biped:
		straight = (ref.glob as Array).duplicate()
		_pose_reference(ref, skel, _measure_pose(tgt, ref, skel))
	# the fit: template root space -> model space, per axis, on the robust boxes
	var tb := _box(tp.pos)
	var mb := _box(tgt)
	var sc := Vector3(mb.size.x / maxf(tb.size.x, 1e-4), mb.size.y / maxf(tb.size.y, 1e-4), mb.size.z / maxf(tb.size.z, 1e-4))
	var tc := tb.get_center()
	var mc := mb.get_center()
	var fit := func(p: Vector3) -> Vector3: return (p - tc) * sc + mc
	var unfit := func(p: Vector3) -> Vector3: return (p - mc) / sc + tc
	var k := (sc.x + sc.y + sc.z) / 3.0

	# move the bones. Animals: template rest orientations, new places. People: the bent bind pose
	# (orientations included), new places.
	var old_global := []
	var new_global := []
	var old_local := []        # what the clips' position keys are relative to
	var clip_local := []       # where those keys land now
	for b in n:
		old_global.append(skel.get_bone_global_rest(b))
		old_local.append(skel.get_bone_rest(b))
	for b in n:
		var g: Transform3D
		if biped:
			var gr: Transform3D = ref.glob[b]
			g = inv_skel * Transform3D(gr.basis, fit.call(gr.origin))
		else:
			g = old_global[b]
			g.origin = inv_skel * fit.call(skel_xf * g.origin)
		new_global.append(g)
	var local_of := func(globs: Array, b: int) -> Transform3D:
		var par := skel.get_bone_parent(b)
		return globs[b] if par < 0 else (globs[par] as Transform3D).affine_inverse() * (globs[b] as Transform3D)
	if biped:
		var str_skel := []
		var str_fit := []
		for b in n:
			var gr: Transform3D = straight[b]
			str_skel.append(inv_skel * gr)
			str_fit.append(inv_skel * Transform3D(gr.basis, fit.call(gr.origin)))
		for b in n:
			old_local[b] = local_of.call(str_skel, b)
			clip_local.append(local_of.call(str_fit, b))
	for b in n:
		var local: Transform3D = local_of.call(new_global, b)
		if not biped:
			local.basis = (old_local[b] as Transform3D).basis
			clip_local.append(local)
		skel.set_bone_rest(b, local)
	skel.reset_bone_poses()
	# the skin binds: the bones' rest globals as now set
	var binds := []
	for b in n:
		binds.append(skel.get_bone_global_rest(b))

	# drop the template's own meshes
	var stack: Array = [tpl]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		if nd is MeshInstance3D:
			nd.get_parent().remove_child(nd)
			nd.free()

	# skin the model: weights from the template's nearest points (in the template's space), then
	# smoothed over the model's own surface so a part far from every template point (a long tail,
	# a fur ruff) blends with its neighbours instead of snapping to one bone
	var grid := Grid.new(tp.pos, maxf(tb.size.length() / 40.0, 1e-3))
	var mesh := ArrayMesh.new()
	var all_w := []            # per surface: Array of {bone: weight}
	var keys := {}             # welded position -> [[surface, vertex], ...]
	for si in surfs.size():
		var p: PackedVector3Array = surfs[si].arrays[Mesh.ARRAY_VERTEX]
		var ws := []
		ws.resize(p.size())
		for j in p.size():
			var near := grid.nearest(unfit.call(p[j]), 4)
			var acc := {}
			var tot := 0.0
			for e in near:
				var wv := 1.0 / maxf(e[1], 1e-5)
				for q in 4:
					var w: float = tp.wts[e[0] * 4 + q]
					if w > 0.0:
						var bb: int = tp.bones[e[0] * 4 + q]
						acc[bb] = acc.get(bb, 0.0) + w * wv
						tot += w * wv
			for bb in acc:
				acc[bb] /= maxf(tot, 1e-9)
			ws[j] = acc
			var key := Vector3i((p[j] * 2000.0).round())
			if not keys.has(key):
				keys[key] = []
			keys[key].append([si, j])
		all_w.append(ws)
	# neighbours by welded position (meshes from services split vertices at texture seams)
	var weld := {}             # [si, j] packed as si * 1000000 + j -> welded id
	var wid := 0
	for key in keys:
		for e in keys[key]:
			weld[e[0] * 1000000 + e[1]] = wid
		wid += 1
	var nbr := []
	nbr.resize(wid)
	for i in wid:
		nbr[i] = {}
	for si in surfs.size():
		var idx = surfs[si].arrays[Mesh.ARRAY_INDEX]
		var cnt: int = idx.size() if idx != null else (surfs[si].arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for t in range(0, cnt - 2, 3):
			var v := [weld[si * 1000000 + (idx[t] if idx != null else t)], weld[si * 1000000 + (idx[t + 1] if idx != null else t + 1)], weld[si * 1000000 + (idx[t + 2] if idx != null else t + 2)]]
			for x in 3:
				for y in 3:
					if x != y:
						nbr[v[x]][v[y]] = true
	var wv_w := []             # welded id -> weights
	wv_w.resize(wid)
	for key in keys:
		var e = keys[key][0]
		wv_w[weld[e[0] * 1000000 + e[1]]] = all_w[e[0]][e[1]]
	for it in SMOOTH_STEPS:
		var nxt := []
		nxt.resize(wid)
		for i in wid:
			var acc := {}
			var own: Dictionary = wv_w[i]
			for bb in own:
				acc[bb] = own[bb] * 0.5
			var nn: Dictionary = nbr[i]
			if nn.is_empty():
				nxt[i] = own
				continue
			var share := 0.5 / nn.size()
			for o in nn:
				var ow: Dictionary = wv_w[o]
				for bb in ow:
					acc[bb] = acc.get(bb, 0.0) + ow[bb] * share
			nxt[i] = acc
		wv_w = nxt
	for si in surfs.size():
		var s: Surf = surfs[si]
		var p: PackedVector3Array = s.arrays[Mesh.ARRAY_VERTEX]
		var bo := PackedInt32Array()
		var we := PackedFloat32Array()
		bo.resize(p.size() * 4)
		we.resize(p.size() * 4)
		for j in p.size():
			var acc: Dictionary = wv_w[weld[si * 1000000 + j]]
			var pairs := []
			for bb in acc:
				pairs.append([acc[bb], bb])
			pairs.sort_custom(func(x, y): return x[0] > y[0])
			var sw := 0.0
			for q in mini(4, pairs.size()):
				sw += pairs[q][0]
			for q in 4:
				if q < pairs.size():
					bo[j * 4 + q] = pairs[q][1]
					we[j * 4 + q] = pairs[q][0] / maxf(sw, 1e-9)
				else:
					bo[j * 4 + q] = 0
					we[j * 4 + q] = 0.0
			p[j] = inv_skel * p[j]
		var a: Array = s.arrays
		a[Mesh.ARRAY_VERTEX] = p
		if a[Mesh.ARRAY_NORMAL] != null:
			var nr: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			for j in nr.size():
				nr[j] = (inv_skel.basis.inverse().transposed() * nr[j]).normalized()
			a[Mesh.ARRAY_NORMAL] = nr
		a[Mesh.ARRAY_BONES] = bo
		a[Mesh.ARRAY_WEIGHTS] = we
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(mesh.get_surface_count() - 1, s.material)
	var skin := Skin.new()
	for b in n:
		skin.add_named_bind(skel.get_bone_name(b), (binds[b] as Transform3D).affine_inverse())
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	mi.skin = skin
	skel.add_child(mi)
	mi.owner = tpl
	mi.skeleton = NodePath("..")

	# clips: keep the few the table uses, position keys scaled to the new size
	var ap := TokenMini._find_player(tpl)
	if ap:
		var keep: Array = KEEP.get(kind, [])
		var seen := {}
		for lib_name in ap.get_animation_library_list():
			var lib := ap.get_animation_library(lib_name)
			for an in lib.get_animation_list():
				var short := str(an).get_slice("|", str(an).get_slice_count("|") - 1)
				if not short in keep or seen.has(short):
					lib.remove_animation(an)
					continue
				seen[short] = true
				var anim := lib.get_animation(an)
				for t in anim.get_track_count():
					if anim.track_get_type(t) != Animation.TYPE_POSITION_3D:
						continue
					var bone := skel.find_bone(str(anim.track_get_path(t).get_concatenated_subnames()))
					if bone < 0:
						continue
					var old_rest: Vector3 = (old_local[bone] as Transform3D).origin
					var new_rest: Vector3 = (clip_local[bone] as Transform3D).origin
					for key in anim.track_get_key_count(t):
						var v: Vector3 = anim.track_get_key_value(t, key)
						anim.track_set_key_value(t, key, new_rest + (v - old_rest) * k)
	return tpl

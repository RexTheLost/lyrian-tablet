extends Node3D
## The bow's string and arrow on a table mini (fix round 2, 2026-12-14, Fable). Our own code, beside TokenMini.
##
## The bow part carries a straight string that is welded to the bow hand, so in a draw it stayed straight and the
## string hand pulled on nothing. This node
##   1. finds the bow in the mini's held-item surface (material "built_mini_held_l" / "_r") and takes the straight
##      string's triangles out of it (once, at set-up),
##   2. draws the string itself every frame as two thin strands: tip -> nock point -> tip. At rest the nock point is
##      the middle of the tip-to-tip line, so the string is straight; during Attack_Bow_Draw it is the string hand's
##      finger hook from the nock (0.21 s) to the loose (0.875 s), then it snaps back,
##   3. draws an arrow from the nock point past the stave beside the bow hand, from the nock to the loose (the table's
##      own flying arrow leaves at the loose).
## Cheap: one ImmediateMesh of about 60 triangles, rebuilt only while a bow clip plays or the pose changes.

const NOCK_AT := 0.21
const LOOSE_AT := 0.875
const SNAP := 0.035            # seconds for the string to come back after the loose

var mini: Node3D               # the TokenMini
var skel: Skeleton3D
var side := "L"                # the bow hand
var _wrist := -1
var _hook: Array = []          # finger bones of the string hand
var _tip_a := Vector3.ZERO     # in the bow hand's wrist space
var _tip_b := Vector3.ZERO
var _grip := Vector3.ZERO      # the stave beside the hand, in wrist space
var _len := 1.0
var _arrow_len := 0.4
var _mi: MeshInstance3D
var _im: ImmediateMesh
var _last := ""


## Called by TokenMini.setup: adds the gear when the mini's clips say it holds a bow. Returns the gear or null.
static func attach(tm: Node3D) -> Node3D:
	var clips: Dictionary = tm.get("clips")
	var bow_side := ""
	for role in clips:
		var c := str(clips[role])
		c = c.get_slice("|", c.get_slice_count("|") - 1)
		if c.begins_with("Attack_Bow_Draw") or c.begins_with("Idle_Bow"):
			bow_side = "R" if c.ends_with("_L") else "L"       # the plain clip holds the bow in the LEFT hand
			break
	if bow_side == "":
		return null
	var gear: Node3D = load("res://ui/table/bow_gear.gd").new()
	gear.name = "BowGear"
	if not gear._build(tm, bow_side):
		gear.free()
		return null
	return gear


func _build(tm: Node3D, bow_side: String) -> bool:
	mini = tm
	side = bow_side
	var model: Node3D = tm.get("model")
	if model == null:
		return false
	var want := "built_mini_held_" + side.to_lower()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var m := mi.mesh as ArrayMesh
		if m == null or mi.skin == null:
			continue
		var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		if sk == null:
			continue
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s)
			if mat == null or not str(mat.resource_name).begins_with(want):
				continue
			if _take_string(mi, m, s, sk):
				skel = sk
				_mi = MeshInstance3D.new()
				_im = ImmediateMesh.new()
				_mi.mesh = _im
				var sm := StandardMaterial3D.new()
				sm.vertex_color_use_as_albedo = true
				sm.cull_mode = BaseMaterial3D.CULL_DISABLED
				sm.roughness = 0.8
				_mi.material_override = sm
				skel.add_child(self)
				add_child(_mi)
				_hook.clear()
				var other := "R" if side == "L" else "L"
				for b in ["Index2", "Middle2", "Ring2"]:
					var i := _bone(skel, b, other)
					if i >= 0:
						_hook.append(i)
				refresh()
				return true
	return false


## Finds the bow's tips and its straight string in one surface, and rebuilds the mesh without the string.
func _take_string(mi: MeshInstance3D, m: ArrayMesh, s: int, sk: Skeleton3D) -> bool:
	var arr := m.surface_get_arrays(s)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx := PackedInt32Array()
	if arr[Mesh.ARRAY_INDEX] != null:
		idx = arr[Mesh.ARRAY_INDEX]
	if idx.is_empty():                                 # a mesh without an index list: every three corners are a triangle
		idx.resize(v.size())
		for i in v.size():
			idx[i] = i
	if v.size() < 30 or m.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
		return false
	var c := Vector3.ZERO
	for p in v:
		c += p
	c /= v.size()
	var a := v[0]
	for p in v:
		if p.distance_squared_to(c) > a.distance_squared_to(c):
			a = p
	var b := a
	for p in v:
		if p.distance_squared_to(a) > b.distance_squared_to(a):
			b = p
	var ln := a.distance_to(b)
	if ln < 0.0001:
		return false
	var d := (b - a) / ln
	var tol := ln * 0.010
	var on_line := PackedByteArray()
	on_line.resize(v.size())
	var belly := Vector3.ZERO
	var far := 0.0
	var mid := Vector3.ZERO
	var mid_n := 0
	for i in v.size():
		var r := (v[i] - a) - d * (v[i] - a).dot(d)
		var off := r.length()
		on_line[i] = 1 if off < tol else 0
		far = maxf(far, off)
	if far < ln * 0.08 or far > ln * 0.5:
		return false                                   # not bow-shaped (a staff, a crossbow)
	for i in v.size():
		var t := (v[i] - a).dot(d) / ln
		var r := (v[i] - a) - d * (v[i] - a).dot(d)
		if absf(t - 0.5) < 0.06 and r.length() > far * 0.6:
			mid += v[i]
			mid_n += 1
			belly += r
	if mid_n == 0:
		return false
	mid /= mid_n
	# the string: triangles whose three corners all lie on the tip-to-tip line
	var keep := PackedInt32Array()
	var cut := 0
	for t in range(0, idx.size(), 3):
		if on_line[idx[t]] == 1 and on_line[idx[t + 1]] == 1 and on_line[idx[t + 2]] == 1:
			cut += 1
		else:
			keep.append(idx[t]); keep.append(idx[t + 1]); keep.append(idx[t + 2])
	if cut < 4:
		return false                                   # no straight string in it: leave the part as it is
	var wrist := _bone(sk, "Wrist", side)
	if wrist < 0:
		return false
	var bind := Transform3D.IDENTITY
	var found := false
	for i in mi.skin.get_bind_count():
		var bn := mi.skin.get_bind_bone(i)
		if bn == wrist or str(mi.skin.get_bind_name(i)) == sk.get_bone_name(wrist):
			bind = mi.skin.get_bind_pose(i)
			found = true
			break
	if not found:
		return false
	_wrist = wrist
	_tip_a = bind * a
	_tip_b = bind * b
	_grip = bind * mid
	_len = _tip_a.distance_to(_tip_b)
	_arrow_len = ((_tip_a + _tip_b) * 0.5).distance_to(_grip) + _len * 0.30
	var out := ArrayMesh.new()
	for k in m.get_surface_count():
		var arrs := m.surface_get_arrays(k)
		if k == s:
			arrs[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(m.surface_get_primitive_type(k), arrs, [], {}, m.surface_get_format(k) & ~Mesh.ARRAY_FORMAT_VERTEX)
		out.surface_set_material(out.get_surface_count() - 1, m.surface_get_material(k))
	mi.mesh = out
	return true


## A bone by its name and side: the engine's importer writes "Wrist_L" for the file's "Wrist.L".
static func _bone(sk: Skeleton3D, bone: String, sd: String) -> int:
	var i := sk.find_bone(bone + "_" + sd)
	return i if i >= 0 else sk.find_bone(bone + "." + sd)


func _process(_delta: float) -> void:
	refresh()


## Where the string is pulled to and whether the arrow shows, from the clip that is playing.
func _state() -> Array:
	var ap: AnimationPlayer = mini.get("anim") if is_instance_valid(mini) else null
	var pull := 0.0
	var arrow := false
	if ap and (str(ap.current_animation) != "" or str(ap.assigned_animation) != ""):
		var c := str(ap.current_animation) if str(ap.current_animation) != "" else str(ap.assigned_animation)      # a paused player keeps only the assigned name
		c = c.get_slice("|", c.get_slice_count("|") - 1)
		if c.begins_with("Attack_Bow_Draw"):
			var t := ap.current_animation_position
			if t >= NOCK_AT - 0.04 and t < LOOSE_AT:
				pull = smoothstep(NOCK_AT - 0.04, NOCK_AT, t)
				arrow = t >= NOCK_AT - 0.02
			elif t >= LOOSE_AT:
				pull = 1.0 - smoothstep(LOOSE_AT, LOOSE_AT + SNAP, t)
	return [pull, arrow]


## Is the bow's own surface showing? (false while a thrown / hidden held item is left out)
func _bow_showing() -> bool:
	return not is_instance_valid(mini) or not mini.has_method("held_showing") or mini.held_showing(side)


func refresh() -> void:
	if skel == null or _im == null:
		return
	var st := _state()
	var w := skel.get_bone_global_pose(_wrist)
	var a := w * _tip_a
	var b := w * _tip_b
	var rest := (a + b) * 0.5
	var nock := rest
	if st[0] > 0.0 and not _hook.is_empty():
		var h := Vector3.ZERO
		for i in _hook:
			h += skel.get_bone_global_pose(i).origin
		nock = rest.lerp(h / _hook.size(), st[0])
	var show := _bow_showing()
	var key := "%s|%s|%s|%s|%s" % [a.snapped(Vector3.ONE * 0.0005), b.snapped(Vector3.ONE * 0.0005), nock.snapped(Vector3.ONE * 0.0005), st[1], show]
	if key == _last:
		return
	_last = key
	_im.clear_surfaces()
	if not show:
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var string_col := Color(0.86, 0.83, 0.74)
	var r := _len * 0.0013
	_rod(a, nock, r, string_col)
	_rod(nock, b, r, string_col)
	if st[1]:
		var grip := w * _grip
		var dir := (grip - nock)
		if dir.length() > 0.001:
			dir = dir.normalized()
			var tip := nock + dir * _arrow_len
			var shaft_r := _len * 0.0050
			_rod(nock, tip, shaft_r, Color(0.78, 0.66, 0.44))
			# the head: a small four-sided point
			var side_v := dir.cross((b - a).normalized())
			if side_v.length() < 0.01:
				side_v = dir.cross(Vector3.UP)
			side_v = side_v.normalized()
			var up_v := dir.cross(side_v).normalized()
			var hb := tip - dir * _len * 0.045
			var hw := _len * 0.013
			var steel := Color(0.72, 0.74, 0.78)
			var ring := [hb + side_v * hw, hb + up_v * hw, hb - side_v * hw, hb - up_v * hw]
			for i in 4:
				_tri(ring[i], ring[(i + 1) % 4], tip + dir * _len * 0.012, steel)
			# the fletching: two crossed vanes just ahead of the nock
			var f0 := nock + dir * _len * 0.015
			var f1 := nock + dir * _len * 0.085
			var fw := _len * 0.016
			var red := Color(0.74, 0.20, 0.16)
			for ax in [side_v, up_v]:
				_tri(f0 + ax * fw, f1 + ax * fw * 0.3, f1 - ax * fw * 0.3, red)
				_tri(f0 + ax * fw, f1 - ax * fw * 0.3, f0 - ax * fw, red)
	_im.surface_end()


func _tri(p: Vector3, q: Vector3, s: Vector3, col: Color) -> void:
	var n := (q - p).cross(s - p)
	n = n.normalized() if n.length() > 0.0 else Vector3.UP
	for x in [p, q, s]:
		_im.surface_set_normal(n)
		_im.surface_set_color(col)
		_im.surface_add_vertex(x)


## A thin three-sided rod from p to q.
func _rod(p: Vector3, q: Vector3, r: float, col: Color) -> void:
	var d := q - p
	if d.length() < 0.0001:
		return
	d = d.normalized()
	var u := d.cross(Vector3.UP)
	if u.length() < 0.05:
		u = d.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := d.cross(u).normalized()
	var ring := [u, (u * -0.5 + v * 0.866), (u * -0.5 - v * 0.866)]
	for i in 3:
		var e0: Vector3 = ring[i] * r
		var e1: Vector3 = ring[(i + 1) % 3] * r
		_tri(p + e0, p + e1, q + e1, col)
		_tri(p + e0, q + e1, q + e0, col)

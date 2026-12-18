extends SceneTree
## PROTOTYPE ONLY. The ALIGNMENT CHECK: numbers for how well snapped-together parts sit.
## For each test figure it measures (lengths are shown in cm on a 1.75 m person; 1 unit = body height):
##   a) head on neck   - head centred over the body's neck, head top and nose where the body's are,
##                       head the same size, and no open hole around the neck from any side
##   b) hand item      - the item's grip point inside the hand, the hand's surface touching the
##                       shaft, fingers around it
##   c) feet           - lowest point of each foot on the base
##   d) cloak / cape   - resting on the shoulders, nothing of the outfit poking through its back
##   e) hair           - seated on the skull, covering the scalp, not coming through the throat
##   f) seams          - no open holes at neck (dressed) or anywhere on the bare body
## usage: godot --headless --path <proto> --script res://tests/alignment_check.gd -- <pack_dir> <out.json>

const CM := 175.0
const CASES := {
	"std_f": {"outfits": ["outfit/rogue", "outfit/eastern", "outfit/crafter"], "heads": ["", "ears/cat-ears"], "cloak": "cloak/cloak-hooded", "hair": "hair/hair-bob"},
	"std_m": {"outfits": ["outfit/armour_medium", "outfit/acolyte", "outfit/rogue"], "heads": ["", "head/hair-short"], "cloak": "cloak/cape-fur", "hair": "hair/hair-tied"},
}
## what counts as aligned
const LIMIT := {
	"neck_offset_cm": 1.0, "head_top_cm": 1.5, "nose_side_cm": 0.7, "nose_depth_cm": 1.5, "head_size_pct": 6.0,
	"neck_hole_pct": 2.0, "body_hole_pct": 1.0, "feet_cm": 0.5,
	"grip_to_hand_cm": 2.0, "palm_gap_cm": 0.5, "wrap_pct_min": 50.0, "wrist_gap_cm": 1.0,
	"cloak_gap_cm": 5.0, "cloak_poke_pct": 1.0,
	"hair_gap_cm": 0.7, "scalp_cover_pct_min": 85.0, "hair_in_throat_pct": 0.0,
}

var rows: Array = []
var fails := 0
var passes := 0


# ------------------------------------------------------------------ geometry helpers

class Geo:
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var c := PackedVector3Array()
	var n := PackedVector3Array()      # the triangle's facing, from its vertex normals
	var part := PackedInt32Array()
	var names: Array = []
	var verts := {}                    # part name -> PackedVector3Array
	var buckets := {}                  # axis -> {Vector2i: PackedInt32Array}
	const CELL := 0.01

	func add(root: Node3D) -> void:
		for child in root.get_children():
			var pname := str(child.name)
			for mi_ in MiniAssembler._meshes(child):
				var mi := mi_ as MeshInstance3D
				var key := pname
				if pname == "body":
					key = "body:" + str(mi.name)
				var xf := Transform3D()
				var cur: Node = mi
				while cur != null and cur != root:
					if cur is Node3D:
						xf = (cur as Node3D).transform * xf
					cur = cur.get_parent()
				var nb := xf.basis.inverse().transposed()
				if not names.has(key):
					names.append(key)
					verts[key] = PackedVector3Array()
				var pi := names.find(key)
				for s in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(s)
					var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					var ns = arr[Mesh.ARRAY_NORMAL]
					var idx = arr[Mesh.ARRAY_INDEX]
					var world := PackedVector3Array()
					for v in vs:
						world.append(xf * v)
					var have: PackedVector3Array = verts[key]
					have.append_array(world)
					verts[key] = have
					var count: int = idx.size() if idx != null and idx.size() > 0 else vs.size()
					for t in range(0, count, 3):
						var i0: int = idx[t] if idx != null and idx.size() > 0 else t
						var i1: int = idx[t + 1] if idx != null and idx.size() > 0 else t + 1
						var i2: int = idx[t + 2] if idx != null and idx.size() > 0 else t + 2
						a.append(world[i0])
						b.append(world[i1])
						c.append(world[i2])
						var nn := Vector3.ZERO
						if ns != null and (ns as PackedVector3Array).size() == vs.size():
							nn = (nb * (ns[i0] + ns[i1] + ns[i2])).normalized()
						n.append(nn)
						part.append(pi)

	func of(prefix: String) -> PackedVector3Array:
		var out := PackedVector3Array()
		for k in verts:
			if str(k) == prefix or str(k).begins_with(prefix + ":"):
				out.append_array(verts[k])
		return out

	func all_but(prefixes: Array) -> PackedVector3Array:
		var out := PackedVector3Array()
		for k in verts:
			var skip := false
			for p in prefixes:
				if str(k) == p or str(k).begins_with(str(p) + ":"):
					skip = true
			if not skip:
				out.append_array(verts[k])
		return out

	func _plane(p: Vector3, axis: int) -> Vector2:
		if axis == 2:
			return Vector2(p.x, p.y)
		if axis == 0:
			return Vector2(p.z, p.y)
		return Vector2(p.x, p.z)

	func _bucket(axis: int) -> Dictionary:
		if buckets.has(axis):
			return buckets[axis]
		var d := {}
		for t in a.size():
			var pa := _plane(a[t], axis)
			var pb := _plane(b[t], axis)
			var pc := _plane(c[t], axis)
			var lo := (Vector2(minf(pa.x, minf(pb.x, pc.x)), minf(pa.y, minf(pb.y, pc.y))) / CELL).floor()
			var hi := (Vector2(maxf(pa.x, maxf(pb.x, pc.x)), maxf(pa.y, maxf(pb.y, pc.y))) / CELL).floor()
			for x in range(int(lo.x), int(hi.x) + 1):
				for y in range(int(lo.y), int(hi.y) + 1):
					var k := Vector2i(x, y)
					if not d.has(k):
						d[k] = []
					(d[k] as Array).append(t)
		buckets[axis] = d
		return d

	## First triangle a ray meets. dir is +/- one axis. Returns [part name, facing_front, distance] or [].
	func first_hit(from: Vector3, dir: Vector3) -> Array:
		var axis := 2 if absf(dir.z) > 0.5 else (0 if absf(dir.x) > 0.5 else 1)
		var cell := Vector2i((_plane(from, axis) / CELL).floor())
		var tris = _bucket(axis).get(cell)
		if tris == null:
			return []
		var best := INF
		var bt := -1
		for t in tris:
			var hit = Geometry3D.ray_intersects_triangle(from, dir, a[t], b[t], c[t])
			if hit != null:
				var dd: float = (hit as Vector3).distance_to(from)
				if dd < best:
					best = dd
					bt = t
		if bt < 0:
			return []
		return [str(names[part[bt]]), n[bt].dot(dir) < 0.0, best]


class Near:
	var cells := {}
	const CELL := 0.02

	func _init(pts: PackedVector3Array) -> void:
		for p in pts:
			var k := Vector3i((p / CELL).floor())
			if not cells.has(k):
				cells[k] = []
			(cells[k] as Array).append(p)

	## Distance to the nearest point (capped at 6 cm of model space = far).
	func dist(q: Vector3) -> float:
		var k := Vector3i((q / CELL).floor())
		var best := 0.06
		for x in range(-3, 4):
			for y in range(-3, 4):
				for z in range(-3, 4):
					var pts = cells.get(k + Vector3i(x, y, z))
					if pts == null:
						continue
					for p in pts:
						best = minf(best, q.distance_to(p))
		return best


static func centroid(pts: PackedVector3Array) -> Vector3:
	var s := Vector3.ZERO
	for p in pts:
		s += p
	return s / maxf(pts.size(), 1)


static func band(pts: PackedVector3Array, y0: float, y1: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in pts:
		if p.y >= y0 and p.y <= y1:
			out.append(p)
	return out


static func box(pts: PackedVector3Array) -> AABB:
	if pts.is_empty():
		return AABB()
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	return AABB(lo, hi - lo)


static func pct(sorted: Array, q: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(int(q * (sorted.size() - 1)), 0, sorted.size() - 1)]


## Share of rays (in %) over a rectangle that meet the INSIDE of a surface first: an open hole.
func holes(g: Geo, dir: Vector3, lo: Vector2, hi: Vector2, step := 0.01) -> float:
	var hit := 0
	var bad := 0
	var u := lo.x
	while u <= hi.x:
		var v := lo.y
		while v <= hi.y:
			var from := Vector3.ZERO
			if absf(dir.z) > 0.5:
				from = Vector3(u, v, -dir.z * 2.0)
			else:
				from = Vector3(-dir.x * 2.0, v, u)
			var h := g.first_hit(from, dir)
			if not h.is_empty():
				hit += 1
				if not h[1]:
					bad += 1
			v += step
		u += step
	return 100.0 * bad / maxf(hit, 1)


# ------------------------------------------------------------------ the checks

func judge(row: Dictionary, key: String, value: float, limit_key := "", at_least := false) -> void:
	var lk := limit_key if limit_key != "" else key
	var lim: float = LIMIT[lk]
	var good := value >= lim if at_least else absf(value) <= lim
	row[key] = snappedf(value, 0.01)
	row[key + "_ok"] = good
	if good:
		passes += 1
	else:
		fails += 1
		print("  MISALIGNED %s: %s = %.2f (limit %s %.1f)" % [row.name, key, value, "at least" if at_least else "within", lim])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	for bid in CASES:
		if not pack.bodies.has(bid):
			continue
		var spec: Dictionary = CASES[bid]
		# the body alone is the reference for where the neck, the head top, the nose and the hands are
		var bare := MiniAssembler.assemble(pack, dir, {"body": bid, "parts": {}})
		var gb := Geo.new()
		gb.add(bare)
		var ref_head := gb.of("body:head")
		var ref_box := box(ref_head)
		var neck_y := ref_box.position.y
		var ref_neck := box(band(ref_head, neck_y + 0.035, neck_y + 0.075)).get_center()
		var ref_nose := Vector3.ZERO
		for p in ref_head:
			if p.z > ref_nose.z:
				ref_nose = p
		var ref_width := box(band(ref_head, neck_y + 0.06, 2.0)).size.x
		# f) the bare body: holes anywhere, feet on the base
		var row := {"name": "%s bare body" % bid, "body": bid, "parts": {}}
		var allb := box(gb.all_but([]))
		var hole := 0.0
		for d in [Vector3(0, 0, -1), Vector3(0, 0, 1)]:
			hole = maxf(hole, holes(gb, d, Vector2(allb.position.x, 0.0), Vector2(allb.end.x, 1.0)))
		judge(row, "body_hole_pct", hole)
		_feet(row, gb)
		rows.append(row)
		bare.free()
		var k := 0
		for oi in spec.outfits.size():
			for hi in spec.heads.size():
				var parts := {"outfit": spec.outfits[oi], "hand_r": "hand/staff"}
				if str(spec.heads[hi]).begins_with("head/") and pack.parts.has(spec.heads[hi]):
					parts["head"] = spec.heads[hi]
				elif str(spec.heads[hi]).begins_with("ears/") and pack.parts.has(spec.heads[hi]):
					parts["ears"] = spec.heads[hi]
				if hi == 0:
					parts["cloak"] = spec.cloak
				if hi == 0 and oi == 0:
					parts["hair"] = spec.hair
					if bid == "std_f" and pack.parts.has("ears/cat-ears"):
						parts["ears"] = "ears/cat-ears"      # figure 1 = the picture shown to the owner
				if not pack.parts.has("hand/staff"):
					parts.erase("hand_r")
				k += 1
				row = {"name": "%s %d" % [bid, k], "body": bid, "parts": parts}
				var m := MiniAssembler.assemble(pack, dir, {"body": bid, "parts": parts})
				var g := Geo.new()
				g.add(m)
				# a) head on neck
				var head := g.of("head") if parts.has("head") else g.of("body:head")
				var hb := box(head)
				var ring := band(head, neck_y + 0.035, neck_y + 0.075)        # the neck column, below the chin
				var cn := box(ring).get_center()      # the middle of the neck's outline (not of its points: they are uneven)
				judge(row, "neck_offset_cm", Vector2(cn.x - ref_neck.x, cn.z - ref_neck.z).length() * CM)
				judge(row, "head_top_cm", (hb.end.y - ref_box.end.y) * CM)
				var nose := Vector3.ZERO
				for p in head:
					if p.z > nose.z:
						nose = p
				judge(row, "nose_side_cm", (nose.x - ref_nose.x) * CM)
				judge(row, "nose_depth_cm", (nose.z - ref_nose.z) * CM)
				judge(row, "head_size_pct", 100.0 * (box(band(head, neck_y + 0.06, 2.0)).size.x / ref_width - 1.0))
				row["head_bottom_vs_neck_cut_cm"] = snappedf((hb.position.y - neck_y) * CM, 0.01)
				row["outfit_top_vs_neck_cut_cm"] = snappedf((box(g.of("outfit")).end.y - neck_y) * CM, 0.01)
				# f) the neck seam from four sides (the staff, cloak and hair are left out of this one)
				var gn := Geo.new()
				var m2 := MiniAssembler.assemble(pack, dir, {"body": bid, "parts": {"outfit": parts.outfit, "head": parts.get("head", "")} if parts.has("head") else {"outfit": parts.outfit}})
				gn.add(m2)
				var nh := 0.0
				var sides := {}
				for d in [["front", Vector3(0, 0, -1)], ["back", Vector3(0, 0, 1)], ["left", Vector3(-1, 0, 0)], ["right", Vector3(1, 0, 0)]]:
					var v := holes(gn, d[1], Vector2(-0.07, neck_y - 0.09), Vector2(0.07, neck_y + 0.03), 0.005)
					sides[d[0]] = snappedf(v, 0.1)
					nh = maxf(nh, v)
				row["neck_hole_by_side_pct"] = sides
				judge(row, "neck_hole_pct", nh)
				m2.free()
				# c) feet
				_feet(row, g)
				# b) the held item
				if parts.has("hand_r"):
					_grip(row, g, pack, bid)
				# d) cloak
				if parts.has("cloak"):
					_cloak(row, g)
				# e) hair
				if parts.has("hair"):
					_hair(row, g, head, neck_y)
				rows.append(row)
				m.free()
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify({"limits": LIMIT, "cm_per_unit": CM, "rows": rows, "passed": passes, "failed": fails}, " "))
	f.close()
	print("alignment: %d measurements in limits, %d out" % [passes, fails])
	quit(0)


func _feet(row: Dictionary, g: Geo) -> void:
	var worst := 0.0
	for side in [-1.0, 1.0]:
		var low := INF
		for k in g.verts:
			if str(k) in ["hand_r", "hand_l", "cloak"]:
				continue
			for p in g.verts[k]:
				if p.x * side > 0.01 and p.y < low:
					low = p.y
		if absf(low) > absf(worst):
			worst = low
	judge(row, "feet_cm", worst * CM)


func _grip(row: Dictionary, g: Geo, pack: Dictionary, bid: String) -> void:
	var grip := MiniAssembler.point_frame(pack.bodies[bid].attach.get("hand_r")).origin
	var figure := g.all_but(["hand_r", "hand_l", "cloak", "hair"])
	var hand := PackedVector3Array()
	var swapped := g.of("grip_hand_r")
	if not swapped.is_empty():
		hand = swapped              # the hand made for holding, swapped in by the builder
	else:
		for p in figure:
			if p.distance_to(grip) < 0.06:
				hand.append(p)
	var staff := g.of("hand_r")
	# the shaft: the item's points near grip height
	var axis_xz := Vector2.ZERO
	var radius := 0.0
	var sb := box(staff)
	var near_grip := band(staff, sb.position.y, sb.position.y + 0.02)      # the shaft's foot ring (a plain shaft has no points mid-way)
	var cs := centroid(near_grip)
	axis_xz = Vector2(cs.x, cs.z)
	for p in near_grip:
		radius = maxf(radius, Vector2(p.x, p.z).distance_to(axis_xz))
	var hc := centroid(hand)
	judge(row, "grip_to_hand_cm", Vector2(hc.x - axis_xz.x, hc.z - axis_xz.y).length() * CM)
	# how far the hand's surface is from the shaft's surface (0 = touching, + = air between)
	var gap := INF
	var around := {}
	# the shaft's thickness where it is held: the item's points level with the fist (a staff may have a wider foot)
	var mid := band(staff, grip.y - 0.05, grip.y + 0.09)
	var r_mid := 0.0
	for p in mid:
		r_mid = maxf(r_mid, Vector2(p.x, p.z).distance_to(axis_xz))
	if not mid.is_empty() and r_mid < radius:
		radius = r_mid
	var fist_y := grip.y
	if not swapped.is_empty():
		var gp = (pack.parts.get(MiniAssembler.hand_for(pack, bid, "hand_r", "grip"), {}).get("points", {}) as Dictionary).get(bid, {}).get("grip")
		if gp != null:
			fist_y = MiniAssembler.point_frame(gp).origin.y
	for p in hand:
		if not swapped.is_empty() and absf(p.y - fist_y) > 0.02:
			continue           # only the fist itself: the wrist above it leans over the shaft
		var d := Vector2(p.x, p.z).distance_to(axis_xz) - radius
		gap = minf(gap, d)
		if d < 0.012:
			around[int(floor((Vector2(p.x, p.z) - axis_xz).angle() / (TAU / 12.0)))] = true
	# negative = the shaft passes THROUGH the hand; positive = air between hand and shaft
	judge(row, "palm_gap_cm", gap * CM)
	row["hand_points_around_shaft_pct"] = snappedf(100.0 * around.size() / 12.0, 0.1)      # (an open hand that is run through also scores high: not a pass on its own)
	row["grip_hand_swapped_in"] = not swapped.is_empty()
	if not swapped.is_empty():
		judge(row, "wrap_pct", 100.0 * around.size() / 12.0, "wrap_pct_min", true)      # fingers and palm right round the shaft
		# the wrist: the grip hand's top ring against the sleeve / forearm above it
		var hb := box(swapped)
		var near := Near.new(g.all_but(["grip_hand_r", "hand_r", "cloak", "hair"]))
		var ds := []
		for p in band(swapped, hb.end.y - 0.012, hb.end.y):
			ds.append(near.dist(p))
		ds.sort()
		if not ds.is_empty():
			judge(row, "wrist_gap_cm", pct(ds, 0.5) * CM)
	# a held item needs a hand made to hold it: the item says which ("needs_hand"), the pack must have it
	var need := str(pack.parts.get("hand/staff", {}).get("needs_hand", ""))
	var have := false
	for id in pack.parts:
		if str(pack.parts[id].get("slot", "")) == "hand_shape" and str(pack.parts[id].get("tags", "")).contains(need):
			have = true
	row["grip_hand"] = "present" if have else "none in the library: the hand is open"
	row["grip_hand_ok"] = have
	if have:
		passes += 1
	else:
		fails += 1
	row["shaft_radius_cm"] = snappedf(radius * CM, 0.01)


func _cloak(row: Dictionary, g: Geo) -> void:
	var cloak := g.of("cloak")
	var cb := box(cloak)
	var near := Near.new(g.all_but(["cloak", "hand_r", "hand_l"]))
	var top := band(cloak, cb.end.y - cb.size.y * 0.2, cb.end.y)
	var ds := []
	for i in range(0, top.size(), maxi(1, top.size() / 300)):
		ds.append(near.dist(top[i]))
	ds.sort()
	judge(row, "cloak_gap_cm", pct(ds, 0.5) * CM)
	# from behind, over the cloak: is anything else in front of it?
	var hit := 0
	var poke := 0
	var x := cb.position.x
	while x <= cb.end.x:
		var y := cb.position.y
		while y <= cb.end.y:
			var h := g.first_hit(Vector3(x, y, -2.0), Vector3(0, 0, 1))
			if not h.is_empty():
				# only where the cloak is there at all
				var behind := g.first_hit(Vector3(x, y, -2.0), Vector3(0, 0, 1))
				if str(h[0]) == "cloak":
					hit += 1
				elif _cloak_on_ray(g, x, y):
					hit += 1
					if not str(h[0]) in ["hair", "head", "body:head", "hand_r", "hand_l"]:
						poke += 1
			y += 0.012
		x += 0.012
	judge(row, "cloak_poke_pct", 100.0 * poke / maxf(hit, 1))


func _cloak_on_ray(g: Geo, x: float, y: float) -> bool:
	var tris = g._bucket(2).get(Vector2i((Vector2(x, y) / Geo.CELL).floor()))
	if tris == null:
		return false
	var ci := g.names.find("cloak")
	for t in tris:
		if g.part[t] == ci and Geometry3D.ray_intersects_triangle(Vector3(x, y, -2.0), Vector3(0, 0, 1), g.a[t], g.b[t], g.c[t]) != null:
			return true
	return false


func _hair(row: Dictionary, g: Geo, head: PackedVector3Array, neck_y: float) -> void:
	var hair := g.of("hair")
	var near := Near.new(head)
	var ds := []
	for i in range(0, hair.size(), maxi(1, hair.size() / 300)):
		ds.append(near.dist(hair[i]))
	ds.sort()
	judge(row, "hair_gap_cm", pct(ds, 0.1) * CM)      # the hair's inner side: its nearest tenth must touch the skull
	# from above: how much of the top of the skull does the hair cover?
	var hb := box(band(head, neck_y + 0.06, 2.0))
	var seen := 0
	var covered := 0
	var x := hb.position.x + hb.size.x * 0.2
	while x <= hb.end.x - hb.size.x * 0.2:
		var z := hb.position.z + hb.size.z * 0.2
		while z <= hb.end.z - hb.size.z * 0.35:        # not the face
			var h := g.first_hit(Vector3(x, 2.0, z), Vector3(0, -1, 0))
			if not h.is_empty():
				seen += 1
				if str(h[0]) == "hair":
					covered += 1
			z += 0.006
		x += 0.006
	judge(row, "scalp_cover_pct", 100.0 * covered / maxf(seen, 1), "scalp_cover_pct_min", true)
	# from the front, at the throat: hair should not be what you see
	var thr := 0
	var tot := 0
	x = -0.03
	while x <= 0.03:
		var y := neck_y - 0.03
		while y <= neck_y + 0.03:
			var h2 := g.first_hit(Vector3(x, y, 2.0), Vector3(0, 0, -1))
			if not h2.is_empty():
				tot += 1
				if str(h2[0]) == "hair":
					thr += 1
			y += 0.006
		x += 0.006
	judge(row, "hair_in_throat_pct", 100.0 * thr / maxf(tot, 1))

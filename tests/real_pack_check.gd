extends SceneTree
## PROTOTYPE ONLY. Checks a converted parts pack against the builder's rules and runs random recipes.
## usage: godot --headless --path <proto> --script res://tests/real_pack_check.gd -- <pack_dir> <out.json> [n_random]

const BUDGET := {"head": 2500, "outfit": 6000, "hair": 1200, "cloak": 1500}
const AREAS := ["skin", "hair", "fur", "eyes", "cloth1", "cloth2", "cloth3", "leather", "metal", "metal2", "wood", "bone", "gem", "glow"]

var problems: Array = []
var passed := 0


func bad(what: String) -> void:
	problems.append(what)
	print("PROBLEM: ", what)


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		bad(what)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var n_random := int(args[2]) if args.size() > 2 else 200
	var pack := MiniAssembler.load_pack(dir)
	ok(not pack.is_empty(), "pack.json reads")
	var out := {"bodies": {}, "parts": {}, "random": {}}
	# ---- bodies
	for bid in pack.bodies:
		var b: Dictionary = pack.bodies[bid]
		var scene := MiniAssembler.part_scene(dir, str(b.file))
		ok(scene != null, "body %s loads" % bid)
		if scene == null:
			continue
		var names := {}
		var tris := 0
		var box := AABB()
		var first := true
		for mi in MiniAssembler._meshes(scene):
			names[str(mi.name)] = _tris(mi)
			tris += _tris(mi)
			var bb: AABB = (mi as MeshInstance3D).transform * (mi as MeshInstance3D).mesh.get_aabb()
			box = bb if first else box.merge(bb)
			first = false
			for s in (mi as MeshInstance3D).mesh.get_surface_count():
				ok(AREAS.has(MiniAssembler.region_of(mi, s)), "body %s piece %s uses a known colour area" % [bid, mi.name])
		for piece in b.pieces:
			ok(names.has(piece), "body %s has the piece '%s'" % [bid, piece])
		for want in ["head_top", "forehead", "hair", "upper_back", "tailbone", "shoulder_l", "shoulder_r", "hand_l", "hand_r", "forearm_l", "forearm_r", "waist"]:
			ok(b.attach.has(want), "body %s has the attach point '%s'" % [bid, want])
		ok(absf(box.position.y) < 0.005, "body %s stands on height 0 (lowest %.4f)" % [bid, box.position.y])
		ok(absf(box.end.y - 1.0) < 0.005, "body %s is 1 unit tall (%.4f)" % [bid, box.end.y])
		ok(int(names.get("head", 0)) <= 2500, "body %s head is within the 2,500 head share (%d)" % [bid, int(names.get("head", 0))])
		ok(tris <= 5500, "body %s is within head 2,500 + rest 3,000 (%d)" % [bid, tris])
		out.bodies[bid] = {"tris": tris, "pieces": names, "top": box.end.y}
		scene.free()
	# ---- every part, on every body it fits
	for id in pack.parts:
		var e: Dictionary = pack.parts[id]
		var slot := str(e.slot)
		for bid in e.fits:
			for which in ["file", "wide"]:
				if not (e.get(which) is Dictionary) or not e[which].has(bid):
					continue
				var rel := str(e[which][bid])
				var scene := MiniAssembler.part_scene(dir, rel)
				ok(scene != null, "%s loads" % rel)
				if scene == null:
					continue
				var tris := 0
				var areas := {}
				for mi in MiniAssembler._meshes(scene):
					tris += _tris(mi)
					for s in (mi as MeshInstance3D).mesh.get_surface_count():
						var m := (mi as MeshInstance3D).mesh.surface_get_material(s)
						var nm := str(m.resource_name) if m else "(none)"
						areas[nm] = true
						ok(AREAS.has(MiniAssembler.region_of(mi, s)), "%s: '%s' is a known colour area" % [rel, nm])
						ok(not nm.contains("."), "%s: area name '%s' has no number tail" % [rel, nm])
				ok(tris <= int(BUDGET.get(slot, 600)), "%s is within the %s budget of %d (%d)" % [rel, slot, int(BUDGET.get(slot, 600)), tris])
				if slot == "head":
					ok(areas.has("rg_hair") or str(e.tags).contains("bald"), "%s: a head with hair has an rg_hair area" % rel)
				if slot == "hair":
					ok(areas.has("rg_hair"), "%s: hair uses rg_hair (has %s)" % [rel, ", ".join(areas.keys())])
				out.parts[rel] = {"tris": tris, "areas": areas.keys()}
				scene.free()
		ok(e.fits.size() == pack.bodies.size(), "%s exists for every body (has %s)" % [id, ", ".join(e.fits)])
		var has_thumb := false
		for bid in e.fits:
			if MiniParts.thumb(pack, dir, id, bid) != null:
				has_thumb = true
		ok(has_thumb, "%s has a thumbnail" % id)
	# ---- random recipes
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261209
	for bid in pack.bodies:
		var worst := 0
		var worst_bytes := 0
		var tall := 0.0
		var fails := 0
		for i in n_random:
			var r := MiniParts.random_recipe(pack, bid, rng)
			var m := MiniAssembler.assemble(pack, dir, r)
			if m == null:
				fails += 1
				continue
			var st := {}
			var bytes := MiniAssembler.bake(m, st)
			if bytes.is_empty():
				fails += 1
			worst = maxi(worst, int(st.get("tris", 0)))
			worst_bytes = maxi(worst_bytes, bytes.size())
			for mi in MiniAssembler._meshes(m):
				tall = maxf(tall, ((mi as MeshInstance3D).transform * (mi as MeshInstance3D).mesh.get_aabb()).end.y)
			m.free()
		ok(fails == 0, "%s: all %d random recipes build and bake (%d failed)" % [bid, n_random, fails])
		ok(worst <= 12000, "%s: heaviest random mini is within 12,000 (%d)" % [bid, worst])
		ok(worst_bytes < 1048576, "%s: biggest random mini is under 1 MB (%d bytes)" % [bid, worst_bytes])
		ok(tall <= 1.02, "%s: nothing stands above the head (tallest %.3f)" % [bid, tall])
		out.random[bid] = {"n": n_random, "failed": fails, "max_tris": worst, "max_bytes": worst_bytes, "tallest": tall}
	out["passed"] = passed
	out["problems"] = problems
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("%d passed, %d problems" % [passed, problems.size()])
	quit(0)


func _tris(mi: MeshInstance3D) -> int:
	var t := 0
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var idx = arr[Mesh.ARRAY_INDEX]
		t += (idx.size() if idx != null and idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return t

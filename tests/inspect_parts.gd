extends SceneTree
## PROTOTYPE ONLY. Reads every .glb under a folder and writes what is in it (mesh nodes, material
## slot names, triangles, bounds, other nodes) as JSON, for checking real parts against the rules.
## usage: godot --headless --path <proto> --script res://tests/inspect_parts.gd -- <folder> <out.json>

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out := {}
	_walk(args[0], "", out)
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("inspected ", out.size())
	quit(0)


func _walk(base: String, rel: String, out: Dictionary) -> void:
	var d := DirAccess.open(base.path_join(rel))
	if d == null:
		return
	for sub in d.get_directories():
		_walk(base, rel.path_join(sub), out)
	for fn in d.get_files():
		if fn.ends_with(".glb"):
			out[rel.path_join(fn)] = _one(base.path_join(rel).path_join(fn))


func _one(path: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(path, st) != OK:
		return {"error": "does not load"}
	var scene := doc.generate_scene(st) as Node3D
	var info := {"meshes": [], "others": [], "tris": 0, "areas": {}, "textures": st.get_textures().size(), "bytes": FileAccess.get_file_as_bytes(path).size()}
	var box := AABB()
	var first := true
	var stack: Array = [[scene, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var it: Array = stack.pop_back()
		var n: Node = it[0]
		var xf: Transform3D = it[1]
		if n is Node3D:
			xf = xf * (n as Node3D).transform
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var tris := 0
			var mats := []
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				var idx = arr[Mesh.ARRAY_INDEX]
				var t: int = (idx.size() if idx != null and idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
				tris += t
				var m := mi.mesh.surface_get_material(s)
				var mn := str(m.resource_name) if m else "(none)"
				mats.append(mn)
				info.areas[mn] = int(info.areas.get(mn, 0)) + t
			var b := xf * mi.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
			info.tris += tris
			info.meshes.append({"name": str(mi.name), "tris": tris, "areas": mats, "min": _v(b.position), "max": _v(b.end)})
		elif n != scene and n is Node3D and n.get_child_count() == 0:
			info.others.append({"name": str(n.name), "at": _v(xf.origin)})
		for c in n.get_children():
			stack.append([c, xf])
	info["min"] = _v(box.position)
	info["max"] = _v(box.end)
	scene.free()
	return info


func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]

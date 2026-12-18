extends SceneTree
## PROTOTYPE ONLY. Gate for the colour data: for every part and body file in a pack (still and
## skinned), the colour areas its surfaces are really named for (material "rg_<area>") against what
## the pack says (`regions`, `default_colours`, the fixed `areas` list).
## usage: godot --headless --path <proto> --script res://tests/colour_data_check.gd -- <pack_dir> <out_json>


func _areas_in(dir: String, rel: String) -> Array:
	var out := []
	var n := MiniAssembler.part_scene(dir, rel)
	if n == null:
		return ["<unreadable>"]
	for mi in MiniAssembler._meshes(n):
		for s in (mi as MeshInstance3D).mesh.get_surface_count():
			var m := (mi as MeshInstance3D).mesh.surface_get_material(s)
			var nm := str(m.resource_name) if m else ""
			var a := MiniAssembler.region_of(mi, s)
			if a == "":
				a = "<no area: %s>" % nm
			if not out.has(a):
				out.append(a)
	n.free()
	out.sort()
	return out


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var fixed := []
	for a in pack.get("areas", []):
		fixed.append(str(a[0]))
	var rep := {"files": 0, "ok": 0, "problems": [], "by_kind": {}, "areas_seen": {}}
	var note := func(kind: String, what: String):
		rep.problems.append("%s: %s" % [kind, what])
		rep.by_kind[kind] = int(rep.by_kind.get(kind, 0)) + 1
	var entries := []          # [id, entry, is_body]
	for id in pack.bodies:
		entries.append(["body " + str(id), pack.bodies[id], true])
	for id in pack.parts:
		entries.append([str(id), pack.parts[id], false])
	for en in entries:
		var e: Dictionary = en[1]
		var listed: Array = e.get("regions", [])
		var files := {}
		if en[2]:
			files[str(e.get("file", ""))] = true
			if str(e.get("skinned", "")) != "":
				files[str(e.skinned)] = true
		else:
			for key in ["file", "bald", "wide", "skinned", "skinned_bald", "skinned_wide"]:
				if e.get(key) is Dictionary:
					for b in e[key]:
						files[str(e[key][b])] = true
			if e.get("skinned_side") is Dictionary:
				for b in e.skinned_side:
					for sd in e.skinned_side[b]:
						files[str(e.skinned_side[b][sd])] = true
		for a in listed:
			if not fixed.has(str(a)):
				note.call("listed area not in the fixed list", "%s lists \"%s\"" % [en[0], a])
		if e.get("default_colours") is Dictionary:
			for a in e.default_colours:
				if not listed.is_empty() and not listed.has(a):
					note.call("default colour for an area the part does not list", "%s: %s" % [en[0], a])
		for rel in files:
			if rel == "":
				continue
			rep.files += 1
			var real := _areas_in(dir, rel)
			var bad := false
			for a in real:
				rep.areas_seen[a] = int(rep.areas_seen.get(a, 0)) + 1
				if str(a).begins_with("<"):
					note.call("surface with no area name", "%s  %s  %s" % [en[0], rel, a])
					bad = true
				elif not fixed.has(a):
					note.call("surface area not in the fixed list", "%s  %s  rg_%s" % [en[0], rel, a])
					bad = true
				elif not en[2] and not listed.has(a):
					note.call("surface area the .json does not list", "%s  %s  has rg_%s, lists %s" % [en[0], rel, a, listed])
					bad = true
			if not en[2]:
				for a in listed:
					if not real.has(str(a)):
						note.call("listed area with no surface", "%s  %s  lists %s, has %s" % [en[0], rel, a, real])
						bad = true
			if not bad:
				rep.ok += 1
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(rep, " "))
	f.close()
	print("files %d, clean %d, problems %d" % [rep.files, rep.ok, rep.problems.size()])
	for k in rep.by_kind:
		print("  %d  %s" % [rep.by_kind[k], k])
	quit(0)

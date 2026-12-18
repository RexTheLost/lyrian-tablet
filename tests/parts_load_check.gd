extends SceneTree
## PRIVATE CHECK (not the author's code). Loads every file a parts pack names, with the game's own
## loader: each body (still and rigged), and each part on each body it lists (still, rigged, side,
## bald and wide variants). Then the named round 17c checks: the Arachne bodies, the round shield,
## the lizard tail piece, and Eastern hiding that tail. Reads only; writes the JSON report.
## usage: godot --headless --path <copy> --script res://tests/parts_load_check.gd -- [<pack_dir> [<out_json>]]
## Without a pack folder it checks the one in LYRIAN_MINI_PACK (check.py sets that to the live pack).

var passed := 0
var failed := 0
var problems: Array = []


func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		problems.append(what)
		print("FAIL: ", what)


func _meshes(dir: String, rel: String) -> Dictionary:
	var scene := MiniAssembler.part_scene(dir, rel)
	if scene == null:
		return {"loaded": false}
	var names := {}
	for mi in MiniAssembler._meshes(scene):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		var tris := 0
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var idx = arr[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		names[str(mi.name).get_slice(".", 0)] = tris
	scene.free()
	return {"loaded": true, "pieces": names}


func _files_of(value) -> Array:
	if value is Dictionary:
		var out := []
		for v in value.values():
			out.append_array(_files_of(v))
		return out
	return [str(value)]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0] if args.size() > 0 else OS.get_environment("LYRIAN_MINI_PACK")
	var out_path: String = args[1] if args.size() > 1 else ""
	if not FileAccess.file_exists(dir.path_join("pack.json")):
		# without this stop, the script error below left the engine running for ever
		printerr("parts_load_check: no pack.json in '%s'. Give a pack folder or set LYRIAN_MINI_PACK." % dir)
		quit(2)
		return
	var pack := MiniAssembler.load_pack(dir)
	ok(not pack.is_empty(), "pack.json reads")
	var report := {"pack": dir, "pack_name": pack.get("pack_name", ""), "bodies": {}, "files_loaded": 0}
	var seen := {}
	for bid in pack.get("bodies", {}):
		var b: Dictionary = pack.bodies[bid]
		var still := _meshes(dir, str(b.file))
		ok(still.loaded, "body %s still file loads (%s)" % [bid, b.file])
		var row := {"still": still}
		if b.has("skinned"):
			var rig := _meshes(dir, str(b.skinned))
			ok(rig.loaded, "body %s rigged file loads (%s)" % [bid, b.skinned])
			row["rigged"] = rig
		if still.loaded:
			for piece in b.get("pieces", []):
				ok(still.pieces.has(piece), "body %s still file has piece %s" % [bid, piece])
		report.bodies[bid] = row
	for id in pack.get("parts", {}):
		var e: Dictionary = pack.parts[id]
		for field in ["file", "wide", "skinned", "skinned_side", "skinned_bald", "skinned_wide"]:
			if not (e.get(field) is Dictionary):
				continue
			for key in e[field]:
				for rel in _files_of(e[field][key]):
					if seen.has(rel):
						continue
					seen[rel] = true
					var scene := MiniAssembler.part_scene(dir, rel)
					ok(scene != null, "%s %s[%s] loads (%s)" % [id, field, key, rel])
					if scene:
						scene.free()
	report.files_loaded = seen.size()
	# Named checks for this pack.
	for bid in ["arachne_f", "arachne_m"]:
		ok(pack.bodies.has(bid), "Arachne body %s present" % bid)
		if pack.bodies.has(bid):
			# long-body round (2026-12-13): the real collapse and the planted cut first, the round 17c clips as the fallback
			ok(pack.bodies[bid].get("move_roles", {}).get("down", []) == ["Death_Collapse", "Death_Settle"], "%s down role is Death_Collapse (then Death_Settle)" % bid)
			ok(pack.bodies[bid].get("move_roles", {}).get("attack", []) == ["Attack_Upper_Cut", "Attack_Rear_Strike"], "%s attack role is Attack_Upper_Cut (then Attack_Rear_Strike)" % bid)
	var shield: Dictionary = pack.parts.get("hand/shield", {})
	ok(not shield.is_empty(), "round shield part present")
	report["shield_fits"] = shield.get("fits", [])
	for bid in shield.get("fits", []):
		var sides: Dictionary = shield.get("skinned_side", {}).get(bid, {})
		ok(sides.has("hand_l") and sides.has("hand_r"), "shield has both hands fitted on %s" % bid)
	var liz: Dictionary = report.bodies.get("lizard_m", {})
	ok(pack.bodies.get("lizard_m", {}).get("pieces", []).has("tail"), "lizard lists a tail piece")
	ok(liz.get("still", {}).get("pieces", {}).get("tail", 0) > 0, "lizard still body has tail triangles")
	ok(liz.get("rigged", {}).get("pieces", {}).get("tail", 0) > 0, "lizard rigged body has tail triangles")
	report["lizard_tail_tris"] = {"still": liz.get("still", {}).get("pieces", {}).get("tail", 0),
		"rigged": liz.get("rigged", {}).get("pieces", {}).get("tail", 0)}
	ok(pack.parts.get("outfit/eastern", {}).get("hides_on", {}).get("lizard_m", []).has("tail"), "Eastern hides the lizard tail")
	report["passed"] = passed
	report["failed"] = failed
	report["problems"] = problems
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			ok(false, "report file can be written: %s" % out_path)
		else:
			f.store_string(JSON.stringify(report, " "))
			f.close()
	print("parts load check: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)

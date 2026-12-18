extends SceneTree
## PROTOTYPE ONLY. Which parts save RIGGED on which bodies. For every body and every part that fits
## it, the part is put on (with what it needs to be a fair try) and baked the way Save does.
## usage: godot --headless --path <proto> --script res://tests/skinned_coverage.gd -- <pack_dir> <out_json>


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var out := {"bodies": {}, "parts": {}}
	for body in pack.bodies:
		var why := [""]
		var top := MiniAssembler.assemble_skinned(pack, dir, {"body": body, "parts": {}}, why)
		out.bodies[body] = "rigged" if top else "still: " + str(why[0])
		if top:
			top.free()
	for pid in pack.parts:
		var e: Dictionary = pack.parts[pid]
		var slot := str(e.slot)
		if slot == "hand_shape":
			continue               # not a choice: the builder swaps it in with an item
		var row := {}
		for body in pack.bodies:
			if not MiniAssembler.fits(pack, e, body):
				continue
			if not str(out.bodies[body]).begins_with("rigged"):
				row[body] = "still: body"
				continue
			var tries := {}        # label -> parts
			if slot == "hand":
				tries["right"] = {"hand_r": pid}
				tries["left"] = {"hand_l": pid}
			elif e.has("bald"):
				tries["no hair"] = {slot: pid}
				var hair := ""
				for h in pack.parts:
					if str(pack.parts[h].slot) == "hair" and MiniAssembler.fits(pack, pack.parts[h], body):
						hair = h
						break
				if hair != "":
					tries["with hair"] = {slot: pid, "hair": hair}
			elif slot == "cloak":
				tries["alone"] = {slot: pid}
				for o in pack.parts:
					if str(pack.parts[o].slot) == "outfit" and str(pack.parts[o].get("kind", "full")) == "full" and (pack.parts[o].get("skinned", {}) as Dictionary).has(body):
						tries["over an outfit"] = {slot: pid, "outfit": o}
						break
			else:
				tries["alone"] = {slot: pid}
			var res := {}
			for label in tries:
				var why := [""]
				var top := MiniAssembler.assemble_skinned(pack, dir, {"body": body, "parts": tries[label]}, why)
				if top == null:
					res[label] = "still: " + str(why[0])
					continue
				var st := {}
				var bytes := MiniAssembler.bake_skinned(top, st, 0.0, MiniAssembler.target_tris)
				top.free()
				res[label] = "rigged" if not bytes.is_empty() and (st.get("clips", []) as Array).size() == 6 and (st.get("bones_missing_in_source", []) as Array).is_empty() else "still: bake failed (%s)" % str(st.get("bones_missing_in_source", []))
			row[body] = res
		out.parts[pid] = row
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, " "))
	f.close()
	print("DONE")
	quit(0)

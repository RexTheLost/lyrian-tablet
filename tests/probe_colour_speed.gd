extends SceneTree
## PRIVATE PROTOTYPE. How long one colour change takes if the whole figure is baked again.
## usage: godot --headless --path <copy> --script res://tests/probe_colour_speed.gd -- <pack>

func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var pack := MiniAssembler.load_pack(dir)
	for body in ["std_f", "heavy_bull_m", "centaur_f", "lamia_f", "arachne_f"]:
		var r := {"v": 1, "body": body, "paint": "defaults", "colours": {}, "parts": {}}
		for slot in ["outfit", "hair", "cloak", "hand_r"]:
			var ids := MiniParts.for_slot(pack, slot, body)
			if not ids.is_empty():
				r.parts[slot] = ids[0]
		r = MiniAssembler.resolve(pack, r)
		var t := []
		for i in 3:
			r.colours["cloth1"] = ["#aa2222", "#22aa22", "#2222aa"][i]
			var t0 := Time.get_ticks_msec()
			var b := MiniAssembler.bake_recipe(pack, dir, r, 1.0)
			var t1 := Time.get_ticks_msec()
			var sc := PictureMini.glb_to_scene(b.bytes)
			var tm := TokenMini.new()
			tm.setup(sc, 1, 0.08, MiniParts.animation_roles(pack, r, b))
			var t2 := Time.get_ticks_msec()
			t.append([t1 - t0, t2 - t1])
			tm.free()
		print("SPEED ", body, " ", r.parts.values(), " bake+import ms: ", t)
	quit(0)

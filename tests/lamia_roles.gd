extends SceneTree
func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var pack := MiniAssembler.load_pack(dir)
	for b in ["lamia_f", "lamia_m", "std_f"]:
		var r := MiniAssembler.bake_recipe(pack, dir, {"body": b, "parts": {}}, 1.0)
		var w := MiniParts.save_recipe(pack, dir, {"body": b, "parts": {}}, "roles check " + b, 1.0)
		var tm := TokenMini.new()
		root.add_child(tm)
		tm.setup(UserMinis.instantiate(str(w.id)), 1, 0.08, UserMinis.info(str(w.id)).get("anims", {}))
		print(b, " clips_from_body=", r.stats.get("clips_from_body"), " down=", tm.clips.get("down", "(simple motion)"), " roles=", tm.clips.size())
	quit(0)

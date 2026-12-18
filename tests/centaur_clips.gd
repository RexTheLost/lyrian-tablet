extends SceneTree
func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var pack := MiniAssembler.load_pack(dir)
	var w := MiniParts.save_recipe(pack, dir, {"body": "centaur_f", "parts": {"outfit": "outfit/fighter_upper", "hair": "hair/hair-bob", "cloak": "cloak/cloak-hooded-short", "hand_r": "hand/sword"}, "paint": "defaults"}, "centaur clip check", 1.0)
	print("rigged=", w.get("skinned"), " bytes=", w.get("bytes"), " ", w.get("why", ""), w.get("error", ""))
	var model := UserMinis.instantiate(str(w.id))
	var tm := TokenMini.new()
	root.add_child(tm)
	tm.setup(model, 1, 0.08, UserMinis.info(str(w.id)).get("anims", {}))
	print("roles ", tm.clips)
	quit(0)

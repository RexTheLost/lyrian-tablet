extends SceneTree
## PROOF ONLY (private prototype). Reads the parts pack, builds minis from recipes, bakes each to one
## .glb, then sends that .glb down the author's own mini path: UserMinis.import_file (the picker's
## "Import .glb..." button), UserMinis.instantiate, TokenMini.setup, UserMinis.embed / adopt.
## usage: godot --headless --path <proto> --script res://tests/proof_mini_parts.gd -- <out_dir> [pack_dir]

const RECIPES := {
	"A_ranger": {"body": "std_m", "parts": {"outfit": "outfit/traveller", "hair": "hair/tied", "cloak": "cloak/hooded", "hand_r": "hand/staff"},
		"colours": {"skin": "#c89f7e", "hair": "#6e2a1a", "leather": "#6b4a2c", "cloth2": "#2f4a36", "wood": "#7a5a34", "gem": "#3aa0d8"}},
	"B_mage_grey": {"body": "std_m", "parts": {"outfit": "outfit/robe", "cloak": "cloak/fur_cape", "ears": "ears/cat", "hand_r": "hand/staff"}, "colours": {}},
	"C_bare": {"body": "std_m", "parts": {"hair": "hair/tied", "ears": "ears/cat"}, "colours": {"skin": "#c89f7e", "hair": "#2a2a30", "fur": "#2a2a30"}},
	"D_clash": {"body": "std_m", "parts": {"outfit": "outfit/traveller", "cloak": "cloak/hooded", "ears": "ears/cat"}, "colours": {}},
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "res://saves/proof"
	var pack_dir: String = args[1] if args.size() > 1 else "res://assets/mini_parts"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var res := {"pack_dir": pack_dir, "template": OS.has_feature("template"), "editor": OS.has_feature("editor"), "minis_dir": UserMinis.dir(), "minis": {}}
	var pack := MiniAssembler.load_pack(pack_dir)
	res["pack_parts"] = pack.get("parts", {}).size()
	if pack.is_empty():
		res["error"] = "pack.json not read"
		_done(out_dir, res)
		return
	for name in RECIPES:
		var r := {}
		var how := [""]
		var t0 := Time.get_ticks_msec()
		var model := MiniAssembler.assemble(pack, pack_dir, RECIPES[name], how)
		r["read_with"] = how[0]
		r["notes"] = MiniAssembler.notes.duplicate()
		if model == null:
			r["error"] = "assemble failed"
			res.minis[name] = r
			continue
		var stats := {}
		var bytes := MiniAssembler.bake(model, stats)
		model.free()
		r["build_ms"] = Time.get_ticks_msec() - t0
		r["tris"] = stats.get("tris", 0)
		r["surfaces_merged"] = stats.get("surfaces", 0)
		r["bytes"] = bytes.size()
		r["fits_10mb"] = bytes.size() <= UserMinis.MAX_BYTES
		r["fits_3mb_embed"] = bytes.size() <= UserMinis.EMBED_MAX
		var file := out_dir.path_join(name + ".glb")
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
		# --- the author's path, step 1: the "Import .glb..." function
		var imp := UserMinis.import_file(file)
		r["import"] = imp
		if not imp.has("id"):
			res.minis[name] = r
			continue
		var id := str(imp.id)
		# the recipe rides in the mini's own .json (his save_meta keeps extra keys)
		var meta := UserMinis.meta(UserMinis.hash_of(id))
		meta["made"] = "parts"
		meta["recipe"] = RECIPES[name]
		UserMinis.save_meta(UserMinis.hash_of(id), meta)
		r["recipe_kept_in_meta"] = UserMinis.meta(UserMinis.hash_of(id)).has("recipe")
		r["in_my_minis_list"] = UserMinis.list().any(func(e): return str(e.id) == id)
		# --- step 2: what the table does (_make_mini): instantiate + TokenMini.setup
		var inst := UserMinis.instantiate(id)
		r["instantiate"] = inst != null
		if inst:
			var vc := false
			var has_col := false
			for mi in MiniAssembler._meshes(inst):
				for s in (mi as MeshInstance3D).mesh.get_surface_count():
					has_col = has_col or ((mi as MeshInstance3D).mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_COLOR) != 0
					var m := (mi as MeshInstance3D).mesh.surface_get_material(s) as BaseMaterial3D
					vc = vc or (m != null and m.vertex_color_use_as_albedo)
			r["vertex_colours_in_file"] = has_col
			r["vertex_colours_switched_on_by_his_loader"] = vc
			var tm := TokenMini.new()
			root.add_child(tm)
			tm.setup(inst, 1, 0.08, {})
			r["token_height_squares"] = snappedf(tm.height, 0.001)
			r["token_scale"] = snappedf(tm.model.scale.x, 0.001)
			r["has_animations"] = tm.anim != null
			tm.queue_free()
		# --- step 3: travel inside a character file (embed on save, adopt on another PC)
		var sheet := {"name": "Proof hero", "mini": id}
		UserMinis.embed(sheet)
		r["embedded_in_character"] = sheet.has("mini_file")
		r["character_json_kb"] = JSON.stringify(sheet).length() / 1024
		var h := UserMinis.hash_of(id)
		var keep_meta := UserMinis.meta(h)
		DirAccess.remove_absolute(UserMinis.path(h))          # pretend this is another PC (proof copy only)
		UserMinis._scenes.erase(h)
		r["adopted_back"] = UserMinis.adopt(sheet) and UserMinis.has(h)
		UserMinis.save_meta(h, keep_meta)
		res.minis[name] = r
	_done(out_dir, res)


func _done(out_dir: String, res: Dictionary) -> void:
	var f := FileAccess.open(out_dir.path_join("proof_result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(res, "  "))
	f.close()
	print("PROOF ", JSON.stringify(res))
	quit()

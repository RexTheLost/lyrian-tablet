extends SceneTree
## PROTOTYPE ONLY. One rigged, coloured mini per rig template, each taken the whole way:
##   builder's Save -> his "My minis" files -> embed in a character file -> gone from "My minis" ->
##   adopt (the second player) -> his loader -> his TokenMini finds the five roles.
## usage: godot --headless --path <copy> --script res://tests/e2e_templates.gd -- <pack_dir> <out_json>

var passed := 0
var failed := 0
var fails := []


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		fails.append(what)
		print("FAIL ", what)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var rows := [
		["person", "Person template: fighter", {"body": "std_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-bob", "cloak": "cloak/cape-fur", "hand_r": "hand/sword"}, "paint": "defaults", "colours": {"cloth1": "#2f5fae"}}, "CharacterArmature|Death", []],
		["quad", "Quad template: centaur", {"body": "centaur_m", "parts": {"outfit": "outfit/armour_medium_upper", "cloak": "cloak/cloak-hooded-short", "hand_l": "hand/staff"}, "paint": "defaults"}, "AnimalArmature|Death", []],
		["lamia", "Lamia with its own Death", {"body": "lamia_f", "parts": {"outfit": "outfit/fighter_upper", "hair": "hair/hair-bob", "cloak": "cloak/cloak-hooded-short", "hand_r": "hand/sword"}, "paint": "defaults"}, "CharacterArmature|Death", ["Death"]],
	]
	var report := {"rows": []}
	for r in rows:
		var tag: String = r[0]
		var recipe: Dictionary = r[2]
		var res := MiniParts.save_recipe(pack, dir, recipe, r[1], 1.0)
		check(not res.has("error"), "%s: saves" % tag)
		if res.has("error"):
			continue
		var id := str(res.id)
		var h := UserMinis.hash_of(id)
		check(bool(res.skinned), "%s: saved rigged (%s)" % [tag, res.why])
		check(int(res.bytes) <= UserMinis.EMBED_MAX, "%s: small enough to travel (%d bytes)" % [tag, res.bytes])
		check(Array(res.stats.get("clips_from_body", [])) == r[4], "%s: clips taken from the body = %s" % [tag, r[4]])
		var meta := UserMinis.meta(h)
		check(str(meta.get("recipe", {}).get("paint", "")) == "defaults", "%s: the .json keeps the colour choice" % tag)
		check(float(meta.get("body_height", 0.0)) > 0.0, "%s: the .json has body_height" % tag)
		# colours really are in the mesh: more than a handful of distinct vertex colours
		var scene := PictureMini.glb_to_scene(FileAccess.get_file_as_bytes(UserMinis.dir().path_join(h + ".glb")))
		var seen := {}
		for mi in MiniAssembler._meshes(scene):
			var cols = (mi as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			if cols != null:
				for c: Color in cols:
					if absf(c.r - c.g) > 0.04 or absf(c.g - c.b) > 0.04:
						seen["%d %d %d" % [roundi(c.r * 40), roundi(c.g * 40), roundi(c.b * 40)]] = true
		scene.free()
		check(seen.size() > 20, "%s: the saved mesh is coloured (%d non-grey shades)" % [tag, seen.size()])
		# ---- into a character file, and out again on a "second player"
		var d := {"name": "Test character", "mini": id}
		UserMinis.embed(d)
		check(d.has("mini_file"), "%s: embedded in the character file" % tag)
		var text := JSON.stringify(d)
		var aside := UserMinis.dir().path_join("../minis_first_player_%s_%d" % [tag, Time.get_unix_time_from_system()]).simplify_path()
		DirAccess.make_dir_recursive_absolute(aside)
		for ext in [".glb", ".json"]:
			DirAccess.rename_absolute(UserMinis.dir().path_join(h + ext), aside.path_join(h + ext))
		UserMinis._scenes.clear()
		check(not UserMinis.has(h), "%s: gone from My minis before the adopt" % tag)
		var d2: Dictionary = JSON.parse_string(text)
		UserMinis.adopt(d2)
		check(UserMinis.has(h), "%s: adopted with the same hash" % tag)
		var model := UserMinis.instantiate(str(d2.mini))
		check(model != null, "%s: his loader reads the adopted mini" % tag)
		if model == null:
			continue
		var tm := TokenMini.new()
		root.add_child(tm)
		tm.setup(model, 1, 0.08, UserMinis.info(str(d2.mini)).get("anims", {}))
		check(["idle", "walk", "attack", "hit", "down"].all(func(r): return tm.clips.has(r)), "%s: TokenMini finds his five roles (%s)" % [tag, tm.clips.keys()])
		check(str(tm.clips.get("down", "")) == r[3], "%s: down = %s" % [tag, r[3]])
		report.rows.append({"template": tag, "name": r[1], "bytes": res.bytes, "character_file_bytes": text.length(), "roles": tm.clips, "clips_from_body": res.stats.get("clips_from_body", []), "tris": res.stats.get("tris", 0)})
		print("%s: %d bytes, character file %d bytes, roles %d" % [tag, res.bytes, text.length(), tm.clips.size()])
	report["passed"] = passed
	report["failed"] = failed
	report["fails"] = fails
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("%d passed, %d failed" % [passed, failed])
	quit(0)

extends SceneTree
## PRIVATE PROTOTYPE (equip on mini). Bakes the dressed minis to look at, the same way the table does
## (MiniEquip.dress + MiniAssembler.bake_recipe), and writes them with a list for the picture script.
##   godot --headless --path <proto> --script res://tests/equip_pictures.gd -- <pack_dir> <out_dir>

const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")

const NONE := {"main": "", "off": "", "shield": "", "armor": ""}


func g(main := "", off := "", shield := "", armor := "") -> Dictionary:
	return {"main": main, "off": off, "shield": shield, "armor": armor}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var out: String = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	var pack := MiniAssembler.load_pack(dir)
	var colours := {"cloth1": "#7a2a2a", "cloth2": "#c9a646", "cloth3": "#e0d8c0", "leather": "#5a3a22", "hair": "#3a2a1a", "skin": "#d9a27e", "iris": "#3b6ea5"}
	var base := {
		"std_m": {"outfit": "outfit/rogue", "head": ""}, "std_f": {"outfit": "outfit/fighter"},
		"heavy_m": {"outfit": "outfit/martial"}, "heavy_f": {"outfit": "outfit/fighter"},
	}
	var rows := []
	# [name, body, gear, cloak, pose clip ("" = idle), frame]
	var jobs := [
		# equip / unequip out of a fight (standard male): as built, then each change
		["eq1_as_built", "std_m", {}, "", "", 0],
		["eq2_sword_shield_light", "std_m", g("light-sword--one-handed-", "", "shield", "armor--light-"), "", "", 0],
		["eq3_axe_medium_cloak", "std_m", g("axe--one-handed-", "", "", "armor--medium-"), "cloak", "", 0],
		["eq4_unequip_all", "std_m", NONE, "", "", 0],
	]
	for body in ["std_f", "std_m", "heavy_f", "heavy_m"]:
		for a in ["armor--clothing-", "armor--light-", "armor--medium-", "armor--heavy-"]:
			jobs.append(["armour_%s_%s" % [body, a.get_slice("--", 1).trim_suffix("-")], body, g("", "", "", a), "", "", 0])
	for body in ["std_f", "heavy_m"]:
		jobs.append(["hold_%s_axe_tower" % body, body, g("axe--one-handed-", "", "shield--great-", ""), "", "Attack_Axe_Chop", 12])
		jobs.append(["hold_%s_crossbow" % body, body, g("crossbow--two-handed-"), "", "Attack_Gun_Shot", 12])
		jobs.append(["hold_%s_bow" % body, body, g("bow--two-handed-"), "", "Attack_Bow_Shot", 12])
		jobs.append(["hold_%s_spear" % body, body, g("polearm--two-handed-"), "", "Attack_Staff_Strike", 12])
		jobs.append(["hold_%s_dagger_buckler" % body, body, g("small-weapons--one-handed-", "", "shield"), "", "Attack_Stab_1H", 10])
		jobs.append(["hold_%s_musket" % body, body, g("musket--two-handed-"), "", "Attack_Gun_Shot", 12])
	# a draw and a swap in a fight (standard female in heavy armour): sword drawn, swapped for the axe, the axe swings
	jobs.append(["fight1_sword", "std_f", g("light-sword--one-handed-", "", "", "armor--heavy-"), "", "", 0])
	jobs.append(["fight2_swapped_axe", "std_f", g("axe--one-handed-", "", "", "armor--heavy-"), "", "", 0])
	jobs.append(["fight3_axe_swing", "std_f", g("axe--one-handed-", "", "", "armor--heavy-"), "", "Attack_Axe_Chop", 12])
	jobs.append(["fight4_disarmed", "std_f", g("", "", "", "armor--heavy-"), "", "", 0])
	for j in jobs:
		var body: String = j[1]
		var parts: Dictionary = base[body].duplicate()
		parts.erase("head")
		if body == "std_m":
			parts["hand_r"] = "hand/staff"      # the builder's own pick: shown only while there is no loadout
		var recipe := MiniAssembler.resolve(pack, {"v": 1, "body": body, "parts": parts, "colours": colours, "paint": "defaults"})
		var view := MiniEquip.dress(pack, recipe, j[2], j[3])
		var r := MiniAssembler.bake_recipe(pack, dir, view, 1.0)
		var f := out.path_join(str(j[0]) + ".glb")
		var fa := FileAccess.open(f, FileAccess.WRITE)
		fa.store_buffer(r.bytes)
		fa.close()
		var clip := ""
		if str(j[4]) != "":
			for role in r.stats.get("roles", {}):
				if str(r.stats.roles[role]).ends_with(str(j[4])) or str(r.stats.roles[role]).ends_with(str(j[4]) + "_L"):
					clip = str(r.stats.roles[role])
		rows.append({"name": j[0], "file": f, "body": body, "parts": view.parts, "skinned": r.skinned, "tris": r.stats.get("tris", 0), "bytes": (r.bytes as PackedByteArray).size(),
			"pose": clip, "frame": j[5], "roles": r.stats.get("roles", {})})
		print("BAKED ", j[0], " skinned=", r.skinned, " tris=", r.stats.get("tris", 0), " pose=", clip)
	var fj := FileAccess.open(out.path_join("list.json"), FileAccess.WRITE)
	fj.store_string(JSON.stringify(rows, "\t"))
	fj.close()
	print("%d passed, %d failed" % [rows.filter(func(x): return x.skinned).size(), rows.filter(func(x): return not x.skinned).size()])
	quit()

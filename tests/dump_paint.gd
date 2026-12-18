extends SceneTree
func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var pack := MiniAssembler.load_pack(dir)
	pack.bodies["std_f"]["default_colours"] = {"skin": "#c89f7e", "iris": "#2a4a7a"}
	var why := [""]
	var top := MiniAssembler.assemble_skinned(pack, dir, {"body": "std_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-bob"}, "paint": "defaults"}, why)
	for mi in MiniAssembler._meshes(top):
		var row := []
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(s)
			row.append("%s=%s->%s" % [m.resource_name if m else "none", MiniAssembler.region_of(mi, s), (mi.get_surface_override_material(s) as StandardMaterial3D).albedo_color.to_html(false)])
		print(mi.name, " slot=", mi.get_meta("slot", "?"), " defaults=", mi.get_meta("defaults", {}), " ", row)
	quit(0)

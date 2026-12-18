extends SceneTree
func _initialize() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var pack := MiniAssembler.load_pack(dir)
	var e: Dictionary = pack.parts["cloak/cloak-hooded-up"]
	var legal := []
	for b in pack.bodies:
		if MiniAssembler.fits(pack, e, b):
			legal.append(b)
	print("legal on ", legal)
	var r := MiniAssembler.resolve(pack, {"body": "std_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-ponytail", "ears": "ears/ear-fox", "headgear": "headgear/hat-wide", "cloak": "cloak/cloak-hooded-up"}})
	print("kept ", r.parts)
	var w := MiniParts.save_recipe(pack, dir, {"body": "lamia_f", "parts": {"outfit": "outfit/fighter", "hair": "hair/hair-ponytail", "cloak": "cloak/cloak-hooded-up"}}, "hood rule check", 1.0)
	print("lamia save rigged=", w.get("skinned"), " ", w.get("why", ""), w.get("error", ""))
	quit(0)

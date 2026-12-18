extends SceneTree
## Run with the private round-16b equipment pack as the first user argument.

var passed := 0
var failed := 0


func check(matches: bool, detail: String) -> void:
	if matches:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", detail)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var directory: String = args[0] if args.size() > 0 else OS.get_environment("LYRIAN_MINI_PACK")
	if not FileAccess.file_exists(directory.path_join("pack.json")):
		printerr("test_shield_fits: no pack.json in '%s'. Give a pack folder or set LYRIAN_MINI_PACK." % directory)
		quit(2)      # (without this stop, the script error below left the engine running for ever)
		return
	var pack := MiniAssembler.load_pack(directory)
	# 0.28.17 step 3: the equip prototype pack (Gemini job 2, 2026-12-13) fits the round shield on every body
	var fitted := ["std_m", "std_f", "heavy_m", "heavy_f", "arachne_m", "arachne_f",
		"heavy_bull_m", "heavy_bear_m", "heavy_boar_m", "lizard_m", "lamia_f", "lamia_m", "spider_f", "centaur_f", "centaur_m"]
	for body in pack.bodies:
		for side in ["hand_l", "hand_r"]:
			var offered := MiniParts.for_slot(pack, side, body).has("hand/shield")
			check(offered == fitted.has(body), "%s %s fitting" % [body, side])
			if not fitted.has(body):
				continue
			var holding_left: bool = side == "hand_l"
			var other := "hand_r" if holding_left else "hand_l"
			var quad := str(pack.bodies[body].get("template", "")) == "quad"
			var parts := {"outfit": "outfit/martial_upper" if quad else "outfit/martial"}
			parts[side] = "hand/shield"
			parts[other] = "hand/rapier"
			var baked := MiniAssembler.bake_recipe(pack, directory, {"body": body, "parts": parts}, 1.0)
			check(baked.skinned and not baked.bytes.is_empty(), "%s %s rig" % [body, side])
			var roles: Dictionary = baked.stats.get("roles", {})
			if quad:
				check(not roles.has("block"), "%s uses its own quadruped clips" % body)
				continue
			# guard in the reactions (2026-12-13): a sword (the rapier here) beside the shield blocks with Block_Sword: the shield
			# arm comes up exactly as in Block_Shield and the sword stays in its low guard. Block_Shield stays the fallback for
			# packs without the new clip.
			check(str(roles.get("block", "")).get_slice("|", 1) == ("Block_Sword" if holding_left else "Block_Sword_L"), "%s %s guard" % [body, side])
			# fix round against the standard (2026-12-13): the shield is presented in the hold (and in the walk made from it)
			check(str(roles.get("idle", "")).get_slice("|", 1) == ("Idle_Shield" if holding_left else "Idle_Shield_L"), "%s %s shield hold" % [body, side])
			var chain: Array = MiniAssembler.pick_moves(parts).get("block", [])
			check(chain == (["Block_Sword", "Block_Sword", "Block_Shield"] if holding_left else ["Block_Sword_L", "Block_Sword_L", "Block_Shield_L"]), "%s %s guard fallback" % [body, side])
			# 0.28.17 step 3: an outfit flagged no_arms_up on this body (martial on the bear and boar) keeps
			# his own slash as the attack (pick_moves no_up): no thrust clip is asked for
			var low := MiniAssembler.worn_no_arms_up(pack, parts, body)
			check(str(roles.get("attack", "")).get_slice("|", 1) == ("" if low else ("Attack_Stab_1H_Sh" if holding_left else "Attack_Stab_1H_Sh_L")), "%s %s thrust%s" % [body, side, " (arms stay low)" if low else ""])
	for side in ["hand_l", "hand_r"]:
		var held := {}
		held[side] = "hand/shield"
		var moves := MiniAssembler.pick_moves(held)
		var left: bool = side == "hand_l"
		check(moves.attack == (["Attack_Punch"] if left else ["Attack_Punch_L"]), "punch with the free hand")
		check(moves.block == (["Block_Guard_Shield", "Block_Shield"] if left else ["Block_Guard_Shield_L", "Block_Shield_L"]), "shield-only guard (fix round against the standard: from the presented shield; older packs: Block_Shield)")
		check(moves.cast_area == (["Cast_Bolt"] if left else ["Cast_Bolt_L"]), "shield-only casting hand")
		var other := "hand_r" if left else "hand_l"
		for weapon in ["staff", "sword_heavy", "sword"]:
			held[other] = "hand/" + weapon
			# fix round against the standard (2026-12-13): a sword beside the shield cuts over its edge (the backhand stays the fallback)
			var swing := ["Attack_Light_B"] if weapon == "staff" else ["Attack_Cut_1H_Sh", "Attack_Light_B"]
			check(MiniAssembler.pick_moves(held).attack == (swing if left else swing.map(func(n): return str(n) + "_L")), "single-hand swing beside shield")
	check(MiniAssembler.pick_moves({"hand_l":"hand/shield", "hand_r":"hand/shield"}).attack == ["Attack_Kick"], "both hands occupied")
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

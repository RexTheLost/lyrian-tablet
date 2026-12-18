extends SceneTree
## Checks for our own moves in the builder's bake: which moves a figure gets from what its hands
## hold, which file serves which body, that the clips land in the saved mini and play through his
## loader and TokenMini, and that nothing changes when there is no moves library.
## usage: godot --headless --path <copy> --script res://tests/moves_bake.gd -- <pack_dir> <out_json>

var passed := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func eq(a, b, what: String) -> void:
	check(a == b, "%s (got %s, want %s)" % [what, str(a), str(b)])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var pack := MiniAssembler.load_pack(dir)
	var pm := func(r: String, l: String) -> Dictionary:
		var p := {}
		if r != "":
			p["hand_r"] = "hand/" + r
		if l != "":
			p["hand_l"] = "hand/" + l
		return MiniAssembler.pick_moves(p)
	# ---- the rules
	eq(pm.call("sword_heavy", "").attack, ["Attack_Heavy_2H"], "a heavy sword and a free hand: two-handed")
	eq(pm.call("sword_long", "").attack, ["Attack_Heavy_2H"], "a long sword")
	eq(pm.call("katana", "").attack, ["Attack_Heavy_2H"], "a katana")
	eq(pm.call("", "katana").attack, ["Attack_Heavy_2H_L"], "a katana in the left hand: mirrored")
	eq(pm.call("rapier", "").attack, ["Attack_Stab_1H"], "a rapier stabs")
	eq(pm.call("sword_light", "").attack, ["Attack_Stab_1H"], "a light sword stabs")
	eq(pm.call("", "rapier").attack, ["Attack_Stab_1H_L"], "a left-hand rapier: mirrored")
	# weapon-holds 7b (2026-12-13): his Sword_Slash held the blade at the mouth, so the plain sword (and anything else one-handed)
	# now has our own forehand cut; the torch pushes its flame; the whip lashes; the scythe reaps; a pole readies instead of drawing
	eq(pm.call("sword", "").attack, ["Attack_Cut_1H"], "the plain sword: our own one-hand cut (7b)")
	eq(pm.call("", "sword").attack, ["Attack_Cut_1H_L", "Attack_Axe_Chop_L"], "a left-hand plain sword: the cut, mirrored (older packs: the chop from the left)")
	eq(pm.call("lantern", "").attack, ["Attack_Cut_1H"], "a lantern: the one-hand cut (7b)")
	eq(pm.call("torch", "").attack, ["Attack_Torch_Jab", "Attack_Cut_1H"], "a torch: the flame jab (7b)")
	eq(pm.call("whip", "").attack, ["Attack_Whip_Lash", "Attack_Stab_1H"], "a whip: the lash (7b)")
	eq(pm.call("scythe", "").attack, ["Attack_Scythe_Reap", "Attack_Staff_Strike"], "a scythe: the reap (7b)")
	eq(pm.call("spear", "").draw, ["Ready_Pole", "Draw_Weapon"], "a pole: the ready guard for the draw (7b)")
	eq(pm.call("sword", "").draw, ["Draw_Weapon"], "a sword: the draw from the hip")
	# idle hold fix (2026-12-13): a sword in hand is held in a low guard, never hanging down along the leg
	eq(pm.call("sword", "").get("idle"), ["Idle_Sword"], "a one-hand sword: the low-guard idle")
	eq(pm.call("", "rapier").get("idle"), ["Idle_Sword_L"], "a one-hand sword in the left hand: the low-guard idle, mirrored")
	eq(pm.call("sword_heavy", "").get("idle"), ["Idle_2H"], "a two-hand blade: the two-hand low guard")
	eq(pm.call("sword", "sword_light").get("idle"), ["Idle_Dual"], "a sword in each hand: both in the low guard")
	eq(pm.call("axe", "").get("idle"), null, "an axe keeps his Idle")
	eq(pm.call("sword_heavy", "sword").get("idle"), ["Idle_Dual"], "a heavy blade with a second sword: both in the low guard (it attacks as dual)")
	eq(pm.call("sword", "rapier").attack, ["Attack_Dual"], "a blade in each hand")
	eq(pm.call("sword_heavy", "sword").attack, ["Attack_Dual"], "a heavy blade with a second blade is not two-handed")
	eq(pm.call("staff", "").attack, ["Attack_Staff_Strike"], "a staff")
	eq(pm.call("", "staff").attack, ["Attack_Staff_Strike_L"], "a staff in the left hand: mirrored")
	eq(pm.call("twinblade", "").attack, ["Attack_Staff_Strike"], "a twinblade")
	eq(pm.call("rapier", "staff").attack, ["Attack_Stab_1H"], "a blade in the right hand and a staff in the left: the blade attacks")
	eq(pm.call("staff", "rapier").attack, ["Attack_Stab_1H_L"], "a staff in the right hand and a blade in the left: the blade attacks, mirrored")
	eq(pm.call("sword", "staff").attack, ["Attack_Cut_1H"], "a plain sword with a staff in the other hand: our one-hand cut (7b; was his slash)")
	eq(pm.call("", "").attack, ["Attack_Punch"], "empty hands punch")
	eq(pm.call("rapier", "").cast, ["Cast_Bolt_L"], "the free left hand casts")
	eq(pm.call("", "staff").cast, ["Cast_Bolt"], "the free right hand casts")
	eq(pm.call("", "").cast, ["Cast_Bolt"], "empty hands: the right hand casts")
	eq(pm.call("", "staff").block, ["Block_Shield_L"], "a left-hand weapon: guard with the right arm")
	# guard in the reactions (2026-12-13): a held sword keeps its guard in the block and the hit reaction (older packs: as before)
	eq(pm.call("sword", "").block, ["Block_Blade", "Block_Shield"], "a one-hand sword alone: the blade blocks")
	eq(pm.call("sword", "buckler").block, ["Block_Sword_Bk", "Block_Sword", "Block_Shield"], "a sword and a buckler: the buckler is punched at the blow, the sword stays in guard (fix round against the standard)")
	eq(pm.call("sword", "shield").block, ["Block_Sword", "Block_Sword", "Block_Shield"], "a sword and a shield: the shield blocks, the sword stays in guard")
	# fix round against the standard (2026-12-13): one shield is presented in the hold and stays in front in the sword clips
	eq([pm.call("sword", "shield").get("idle"), pm.call("sword", "buckler").get("idle"), pm.call("shield", "rapier").get("idle")],
		[["Idle_Shield", "Idle_Sword"], ["Idle_Buckler", "Idle_Sword"], ["Idle_Shield_L", "Idle_Sword_L"]], "a sword beside a shield: the shield hold")
	eq([pm.call("sword", "shield").attack, pm.call("sword", "shield").get("attack_b")], [["Attack_Cut_1H_Sh", "Attack_Light_B"], ["Attack_Stab_1H_Sh"]], "a plain sword beside a shield: the cut, then the thrust, shield kept in front")
	eq([pm.call("shield", "rapier").attack, pm.call("shield", "rapier").get("attack_b")], [["Attack_Stab_1H_Sh_L", "Attack_Stab_1H_L"], ["Attack_Cut_1H_Sh_L", "Attack_Light_B_L"]], "a rapier beside a shield: the thrust first, mirrored")
	eq([pm.call("sword", "shield").get("hit"), pm.call("sword", "shield").miss, pm.call("sword", "shield").draw],
		[["Hit_Sword_Sh", "Hit_Sword"], ["React_Miss_Sword_Sh", "React_Miss_Sword", "React_Miss"], ["Draw_Weapon_Sh", "Draw_Weapon"]], "the hit, the flinch and the draw beside a shield keep it in front")
	eq([pm.call("axe", "shield").get("idle"), pm.call("axe", "shield").block, pm.call("buckler", "").get("idle"), pm.call("buckler", "").block],
		[["Guard_Shield"], ["Block_Guard_Shield", "Block_Shield"], ["Guard_Buckler_L"], ["Block_Guard_Buckler_L", "Block_Shield_L"]], "a shield beside anything but a sword, or alone: the shield guard")
	eq(pm.call("buckler", "rapier").block, ["Block_Sword_Bk_L", "Block_Sword_L", "Block_Shield_L"], "a buckler and a left-hand blade: mirrored")
	eq(pm.call("sword_heavy", "").block, ["Block_2H", "Block_Shield"], "a two-hand blade: the two-hand guard block")
	eq(pm.call("sword", "sword_light").block, ["Block_Dual", "Block_Shield"], "a blade in each hand: both blades block")
	eq([pm.call("sword", "").get("hit"), pm.call("", "rapier").get("hit"), pm.call("sword_heavy", "").get("hit"), pm.call("sword", "sword_light").get("hit")],
		[["Hit_Sword"], ["Hit_Sword_L"], ["Hit_2H"], ["Hit_Dual"]], "the hit reaction keeps the sword in its low guard")
	check(not pm.call("axe", "").has("hit") and not pm.call("", "").has("hit"), "no own hit reaction without a held sword (his HitRecieve)")
	eq([pm.call("sword_heavy", "buckler").get("idle"), pm.call("sword_heavy", "buckler").draw], [["Idle_Buckler", "Idle_Sword"], ["Draw_Weapon_Bk", "Draw_Weapon"]], "a two-hand blade beside a shield is held and drawn one-handed")
	eq(pm.call("", "").channel, ["Cast_Channel"], "the channel role")
	eq(pm.call("sword", "").get("attack_b"), ["Attack_Light_B"], "plain sword: a second light attack")
	eq(pm.call("", "rapier").get("attack_b"), ["Attack_Light_B_L"], "left-hand rapier: the mirrored second attack")
	check(not pm.call("sword", "rapier").has("attack_b") and not pm.call("", "").has("attack_b") and not pm.call("staff", "").has("attack_b"), "no second light attack for dual, staff or empty hands")
	# 2hsword (2026-12-17): a two-hand blade takes turns with the level cut and the thrust; its free hand casts with the blade at the hip
	eq([pm.call("sword_heavy", "").get("attack_b"), pm.call("sword_heavy", "").get("attack_c")], [["Attack_Sweep_2H"], ["Attack_Thrust_Sword_2H"]], "two-hand blade: the level cut and the thrust as attack_b and attack_c")
	eq(str((pm.call("sword_heavy", "").cast as Array)[0]), "Cast_Bolt_2HB", "two-hand blade: the free hand casts, blade at the hip (Cast_Bolt_2HB first)")
	# reactions round 2 (2026-12-13): with a sword held in its low guard the flinch keeps the guard; older packs: React_Miss
	eq(pm.call("", "sword").miss, ["React_Miss_Sword_L", "React_Miss_L"], "the miss flinch, mirrored for a left-hand weapon (sword kept in the guard)")
	eq(pm.call("sword_heavy", "").miss, ["React_Miss_2H", "React_Miss"], "the miss flinch with a two-hand blade keeps both hands on it")
	eq(pm.call("sword", "rapier").miss, ["React_Miss_Dual", "React_Miss"], "the miss flinch with two blades keeps both in the guard")
	eq(pm.call("", "staff").miss, ["React_Miss_L"], "neighbour: no sword hold, the plain flinch")
	var nu2 := MiniAssembler.pick_moves({}, false, true)
	eq([nu2.cast, nu2.cast_area, nu2.cast_self, nu2.channel], [["Cast_Bolt"], ["Cast_Bolt_2H"], ["Cast_Bolt_2H"], ["Cast_Bolt"]], "no_arms_up, empty hands: the two-hand push for area and self")
	check(not MiniAssembler.pick_moves({"hand_r": "hand/sword"}, false, true).has("attack_b"), "no_arms_up: no second light attack")
	# round 9: the empty hand casts; a blade never gets the two-arm casts
	eq(pm.call("sword", "rapier").cast, ["Cast_Bolt_L"], "two blades: the off hand casts")
	eq(pm.call("staff", "").cast, ["Cast_Bolt"], "a staff is the casting tool")
	eq(pm.call("staff", "sword").cast, ["Cast_Bolt"], "staff right, blade left: the staff casts")
	eq(pm.call("sword", "staff").cast, ["Cast_Bolt_L"], "blade right, staff left: the staff casts")
	var bl: Dictionary = pm.call("rapier", "")
	eq([bl.cast_area, bl.cast_self, bl.channel], [["Cast_Bolt_L"], ["Cast_Bolt_L"], ["Cast_Bolt_L"]], "a blade: every cast key is the bolt")
	eq(pm.call("sword", "staff").cast_area, ["Cast_Bolt_L"], "a blade beside a staff: still no two-arm cast")
	eq(pm.call("", "staff").cast_area, ["Cast_Area"], "a staff alone keeps the two-arm casts")
	var nu := MiniAssembler.pick_moves({"hand_l": "hand/staff"}, false, true)
	check(not nu.has("attack") and not nu.has("cheer"), "no_arms_up: his slash, no cheer (%s)" % [nu.keys()])
	eq([nu.cast, nu.cast_area, nu.cast_self, nu.channel], [["Cast_Bolt"], ["Cast_Bolt"], ["Cast_Bolt"], ["Cast_Bolt"]], "no_arms_up: the bolt for every cast")
	eq(MiniAssembler.worn_no_arms_up({"parts": {"a": {"no_arms_up": true}, "b": {"no_arms_up": ["std_m"]}, "c": {}}}, {"x": "c"}, "std_f"), false, "no flag: not held back")
	eq(MiniAssembler.worn_no_arms_up({"parts": {"a": {"no_arms_up": true}}}, {"x": "a"}, "std_f"), true, "flag true: held back")
	eq(MiniAssembler.worn_no_arms_up({"parts": {"b": {"no_arms_up": ["std_m"]}}}, {"x": "b"}, "std_f"), false, "flag for another body: not held back")
	eq(MiniAssembler.worn_no_arms_up({"parts": {"b": {"no_arms_up": {"std_f": true}}}}, {"x": "b"}, "std_f"), true, "flag for this body: held back")
	eq(MiniAssembler.pick_moves({"hand_r": "hand/sword"}, true), {"attack": ["Attack_Upper_Cut", "Attack_Rear_Strike"], "cast": ["Cast_Rear"], "attack_throw": ["Attack_Rear_Throw", "Attack_Rear_Strike"],
		"throw_lob": ["Attack_Rear_Throw"], "throw_under": ["Attack_Rear_Throw"]}, "a centaur: the two quad moves and the whole-body throw (throws round)")

	# ---- no moves library: exactly as before
	MiniAssembler.moves_dir = "-"
	var plain := MiniAssembler.bake_recipe(pack, dir, {"body": "std_f", "parts": {"outfit": "outfit/fighter", "hand_r": "hand/rapier"}})
	check(plain.skinned, "bakes rigged without a moves library")
	eq((plain.stats.clips as Array).size(), 6, "six clips without a moves library")
	check((plain.stats.roles as Dictionary).is_empty(), "no extra roles without a moves library")
	var plain_bytes: int = (plain.bytes as PackedByteArray).size()

	# ---- with the library in the pack
	MiniAssembler.moves_dir = ""
	var all7 := ["cast", "cast_area", "cast_self", "channel", "block", "dodge", "cheer"]
	var cases := [
		["standard, two-hand heavy sword", "std_f", {"outfit": "outfit/armour_medium", "hand_r": "hand/sword_heavy"}, "Attack_Heavy_2H", "moves_person.glb", "Cast_Bolt_L"],
		["standard male, two blades", "std_m", {"outfit": "outfit/rogue", "hand_r": "hand/sword", "hand_l": "hand/rapier"}, "Attack_Dual", "moves_person.glb", "Cast_Bolt_L"],
		["standard, staff caster (left hand), unflagged eastern robe", "std_f", {"outfit": "outfit/eastern", "hand_l": "hand/staff"}, "Attack_Staff_Strike_L", "moves_person.glb", "Cast_Bolt"],
		["standard, plain sword", "std_f", {"outfit": "outfit/fighter", "hand_r": "hand/sword"}, "Attack_Cut_1H", "moves_person.glb", "Cast_Bolt_L"],      # 7b: was his Sword_Slash
		["standard, empty hands", "std_f", {"outfit": "outfit/martial"}, "Attack_Punch", "moves_person.glb", "Cast_Bolt"],
		["heavy male, two-hand long sword", "heavy_m", {"hand_r": "hand/sword_long"}, "Attack_Heavy_2H", "moves_heavy_m.glb", "Cast_Bolt_2HB"],
		["bear, two-hand heavy sword", "heavy_bear_m", {"hand_r": "hand/sword_heavy"}, "Attack_Heavy_2H", "moves_heavy_bear_m.glb", "Cast_Bolt_2HB"],
		["lizard, katana", "lizard_m", {"hand_r": "hand/katana"}, "Attack_Heavy_2H", "moves_lizard_m.glb", "Cast_Bolt_L"],
		["lamia, rapier", "lamia_f", {"outfit": "outfit/fighter_upper", "hand_r": "hand/rapier"}, "Attack_Stab_1H", "moves_lamia_f.glb", "Cast_Bolt_L"],
		["spider, staff", "spider_f", {"hand_r": "hand/staff"}, "Attack_Staff_Strike", "moves_person.glb", "Cast_Bolt"],
		["centaur, sword", "centaur_f", {"hand_r": "hand/sword"}, "Attack_Upper_Cut", "moves_centaur_f.glb", "Cast_Rear"],      # long-body round 2026-12-13: the planted cut
		["FLAGGED acolyte robe (man), staff", "std_m", {"outfit": "outfit/acolyte", "hand_l": "hand/staff"}, "Sword_Slash", "moves_person.glb", "Cast_Bolt"],
		["acolyte robe (woman, flag cleared), staff", "std_f", {"outfit": "outfit/acolyte", "hand_l": "hand/staff"}, "Attack_Staff_Strike_L", "moves_person.glb", "Cast_Bolt"],
		["FLAGGED heavy man, eastern robe, two-hand long sword", "heavy_m", {"outfit": "outfit/eastern", "hand_r": "hand/sword_long"}, "Sword_Slash", "moves_heavy_m.glb", "Cast_Bolt_2HB"],
		["FLAGGED heavy man, butler (2hsword round 2: the low two-hand attacks)", "heavy_m", {"outfit": "outfit/butler", "hand_r": "hand/sword_long"}, "Attack_Thrust_Sword_2H", "moves_heavy_m.glb", "Cast_Bolt_2HB"],
		["FLAGGED lamia man, eastern top (flag by body list), empty hands", "lamia_m", {"outfit": "outfit/eastern_upper"}, "Sword_Slash", "moves_lamia_m.glb", "Cast_Bolt"],
		["lamia woman, acolyte top (flag is for the man only), empty hands", "lamia_f", {"outfit": "outfit/acolyte_upper"}, "Attack_Punch", "moves_lamia_f.glb", "Cast_Bolt"],
		# ranged holds (2026-12-13)
		["standard, bow (left hand)", "std_m", {"outfit": "outfit/fighter", "hand_l": "hand/bow"}, "Attack_Bow_Draw", "moves_person.glb", "Cast_Bolt"],
		["bear, bow (left hand)", "heavy_bear_m", {"hand_l": "hand/bow"}, "Attack_Bow_Draw", "moves_heavy_bear_m.glb", "Cast_Bolt"],
		["standard woman, musket", "std_f", {"outfit": "outfit/fighter", "hand_r": "hand/musket"}, "Attack_Rifle_Shot", "moves_person.glb", "Cast_Bolt_L"],
		["bull, pistol", "heavy_bull_m", {"hand_r": "hand/pistol"}, "Attack_Pistol_Shot", "moves_heavy_bull_m.glb", "Cast_Bolt_L"],
		["lamia, crossbow", "lamia_f", {"outfit": "outfit/fighter_upper", "hand_r": "hand/crossbow"}, "Attack_Rifle_Shot", "moves_lamia_f.glb", "Cast_Bolt_L"],
	]
	var report := []
	for c in cases:
		var quad := str(c[1]).begins_with("centaur")
		var flagged := MiniAssembler.worn_no_arms_up(pack, c[2], str(c[1]))
		eq(flagged, str(c[0]).begins_with("FLAGGED"), "%s: the pack's own no_arms_up flag" % c[0])
		var blade := false
		for hs in ["hand_r", "hand_l"]:
			if c[2].has(hs) and str(c[2][hs]) != "hand/staff":
				blade = true
		var stem := "AnimalArmature|" if quad else "CharacterArmature|"
		var res := MiniParts.save_recipe(pack, dir, {"body": c[1], "parts": c[2]}, "moves test " + str(c[0]), 1.0)
		check(not res.has("error") and bool(res.get("skinned", false)), "%s: saved rigged (%s)" % [c[0], str(res.get("why", res.get("error", "")))])
		if res.has("error") or not res.skinned:
			continue
		var info: Dictionary = UserMinis.info(str(res.id))
		eq(str(res.stats.moves_file), str(c[4]), "%s: the moves file for this body" % c[0])
		eq(str(info.anims.get("attack", "")), stem + str(c[3]), "%s: the attack written in the mini" % c[0])
		eq(str(info.anims.get("cast", "")), stem + str(c[5]), "%s: the cast written in the mini" % c[0])
		var n_moves: int = (res.stats.moves as Array).size()
		if quad:
			eq(n_moves, 3, "%s: three moves inside (the strike, the cast, the throws round's whole-body throw)" % c[0])
		else:
			var used := {}
			for role in all7 + ["attack"]:
				if role == "cheer" and flagged:
					check(not info.anims.has("cheer"), "%s: no cheer written" % c[0])
					continue
				check(str(info.anims.get(role, "")).begins_with(stem), "%s: role %s written" % [c[0], role])
				if not str(info.anims.get(role, "")).ends_with("Sword_Slash"):
					used[str(info.anims.get(role, ""))] = true
			# reactions round 2 (2026-12-13): with a sword in its low guard, the flinch keeps the guard (React_Miss_Sword / _2H / _Dual)
			var idle_clip := str(info.anims.get("idle", "")).get_slice("|", 1).trim_suffix("_L")
			var want_miss := str({"Idle_2H": "React_Miss_2H", "Idle_Dual": "React_Miss_Dual", "Idle_Sword": "React_Miss_Sword", "Idle_Shield": "React_Miss_Sword_Sh", "Idle_Buckler": "React_Miss_Sword_Bk"}.get(idle_clip, "React_Miss"))
			eq(str(info.anims.get("miss", "")).get_slice("|", 1).trim_suffix("_L"), want_miss, "%s: the miss flinch written" % c[0])
			# ranged holds (2026-12-13): the shot's own hold is the idle
			var want_idle := str({"Attack_Bow_Draw": "Idle_Bow", "Attack_Rifle_Shot": "Idle_Rifle", "Attack_Pistol_Shot": "Idle_Pistol"}.get(str(c[3]), ""))
			if want_idle != "":
				eq(idle_clip, want_idle, "%s: the ranged hold is the idle" % c[0])
			for role in ["attack_b", "attack_c", "miss", "attack_throw", "draw", "attack_offhand", "throw_lob", "throw_under", "idle", "hit"]:      # (priority 4: the throw, draw and off-hand clips are baked in too; throws round: the lob and the underhand toss; idle hold fix 2026-12-13: a sword's low-guard idle)
				if info.anims.has(role) and not (role == "idle" and not str(info.anims[role]).contains("Idle_")) and not (role == "hit" and not str(info.anims[role]).contains("Hit_")):      # (his own Idle and HitRecieve are not our moves)
					used[str(info.anims[role])] = true
			var one_hand: bool = not flagged and str(c[3]) in ["Sword_Slash", "Attack_Cut_1H", "Attack_Cut_1H_L", "Attack_Stab_1H", "Attack_Stab_1H_L", "Attack_Axe_Chop_L"]
			# 2hsword: the big bodies' files carry the level cut and the thrust for a two-hand blade (older files: none)
			var two_blade: bool = not flagged and str(c[3]) == "Attack_Heavy_2H" and str(c[1]) in ["heavy_m", "heavy_f", "heavy_bull_m", "heavy_bear_m", "heavy_boar_m"]
			# 2hsword round 2: a two-hand blade in an outfit flagged no_arms_up keeps its low attacks (the thrust, then the rising cut)
			var two_low: bool = flagged and str(c[3]) == "Attack_Thrust_Sword_2H" and str(c[1]) in ["heavy_m", "heavy_f", "heavy_bull_m", "heavy_bear_m", "heavy_boar_m"]
			if two_low:
				eq(str(info.anims.get("attack_b", "")), stem + "Attack_Rising_2H", "%s: flagged two-hand blade: the second attack is the rising cut" % c[0])
			eq(info.anims.has("attack_b"), one_hand or two_blade or two_low, "%s: a second attack only for a one-hand weapon or a two-hand blade" % c[0])
			eq(info.anims.has("attack_c"), two_blade, "%s: a third attack (the thrust) only for a two-hand blade" % c[0])
			if flagged and not c[2].has("hand_r") and not c[2].has("hand_l"):
				eq([str(info.anims.cast_area), str(info.anims.cast_self), str(info.anims.channel)], [stem + "Cast_Bolt_2H", stem + "Cast_Bolt_2H", stem + "Cast_Bolt"], "%s: flagged, empty hands: the two-hand push" % c[0])
			# 2hsword round 2: a two-hand blade walks with our own clip Walk_Guard_2H, baked in like the other moves
			if str(info.anims.get("walk", "")).contains("Walk_Guard_2H"):
				used[str(info.anims.walk)] = true
			eq(n_moves, used.size(), "%s: only the moves its roles use are inside (%d)" % [c[0], n_moves])
			var asm := MiniAssembler.assemble_skinned(pack, dir, {"body": c[1], "parts": c[2]})
			var grips := 0
			for node in asm.find_children("*", "", true, false):
				if str(node.name).to_lower().contains("grip"):
					grips += 1
			if not c[2].has("hand_r") and not c[2].has("hand_l"):
				eq(grips, 0, "%s: empty hands stay the open hands (no grip hand swapped in)" % c[0])
			asm.free()
		# through his loader and TokenMini
		var model := UserMinis.instantiate(str(res.id))
		var tm := TokenMini.new()
		root.add_child(tm)
		tm.setup(model, 1, 0.08, info.get("anims", {}))
		eq(str(tm.clips.get("attack", "")), stem + str(c[3]), "%s: his TokenMini takes that attack" % c[0])
		check(tm.clips.has("idle") and tm.clips.has("walk") and tm.clips.has("hit") and (tm.clips.has("down") or str(info.anims.get("down", "")) == "-"), "%s: his roles are all still found" % c[0])
		var sk := AutoRig._find_skeleton(model)
		var bad := 0
		var thin := 0
		for role in info.anims:
			if not tm.clips.has(role):
				continue
			var a := tm.anim.get_animation(tm.clips[role])
			if a.get_track_count() < 20:
				thin += 1
			for t in a.get_track_count():
				if sk.find_bone(str(a.track_get_path(t).get_concatenated_subnames())) < 0:
					bad += 1
		eq(bad, 0, "%s: every track of every role names a bone of the saved mini" % c[0])
		eq(thin, 0, "%s: no role clip came out empty" % c[0])
		if tm.clips.has("channel"):
			# (a saved mini file cannot carry a loop mark, and the hook plays extra roles once: the
			# channel plays one cycle. Looping it is a later change on the table's side.)
			eq(tm.anim.get_animation(tm.clips.channel).loop_mode, Animation.LOOP_NONE, "%s: the channel plays once" % c[0])
		tm.act(["cast_area", "cast"])
		check(str(tm.anim.assigned_animation) == stem + ("Cast_Rear" if quad else (("Cast_Bolt_2H" if (flagged and c[2].size() == (1 if c[2].has("outfit") else 0)) else str(c[5])) if (blade or flagged) else "Cast_Area")), "%s: an area spell plays %s" % [c[0], str(tm.anim.assigned_animation)])
		check(int(res.bytes) < 3 * 1024 * 1024, "%s: under the 3 MB line (%d)" % [c[0], int(res.bytes)])
		report.append({"figure": c[0], "body": c[1], "bytes": int(res.bytes), "moves": res.stats.moves, "moves_file": res.stats.moves_file, "anims": info.anims, "tris": res.stats.get("tris", 0)})
		tm.queue_free()
	report.append({"figure": "standard, rapier, NO moves library", "bytes": plain_bytes})
	if args.size() > 1:
		var f := FileAccess.open(args[1], FileAccess.WRITE)
		f.store_string(JSON.stringify(report, " "))
		f.close()
	print("MOVES BAKE: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

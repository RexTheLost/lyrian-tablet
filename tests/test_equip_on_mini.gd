extends "res://tests/regress_hands.gd"
## PRIVATE PROTOTYPE (equip on mini, 2026-12-11). The mini shows what the character has equipped.
##   godot --headless --path <proto> --script res://tests/test_equip_on_mini.gd -- <pack_dir>
## (without the argument: LYRIAN_MINI_PACK). Played on the real table, like the hands suite.
## 1. minis stay standalone: building, saving and using a mini is unchanged;
## 2. the items map to hand parts that exist; the view recipe (hands, armour, cloak) is right;
## 3. the dressed bake is skinned, gets the moves of what it holds, and is cached;
## 4. on the table: equip / unequip out of a fight, draw, swap, sheathe, drop, pick up and Disarm in one.

const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")
const CROSSBOW := "crossbow--two-handed-"
const BOW := "bow--two-handed-"
const HEAVY := "armor--heavy-"
const LIGHT := "armor--light-"
const MEDIUM := "armor--medium-"
const CLOTHES := "armor--clothing-"

var pack := {}
var pdir := ""
var base_id := ""
var base_recipe := {}


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func run() -> void:
	create_timer(900.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	var args := OS.get_cmdline_user_args()
	pdir = args[0] if not args.is_empty() else OS.get_environment("LYRIAN_MINI_PACK")
	pack = MiniAssembler.load_pack(pdir)
	check(not pack.is_empty(), "the parts pack reads: " + pdir)
	if pack.is_empty():
		print("%d passed, %d failed" % [passed, failed])
		quit(1)
		return
	MiniWorkshop.default_pack = pdir
	rd = RulesData.open()
	items_have_parts()
	parts_complete()
	view_recipes()
	moves_for_new_items()
	standalone_minis()
	dressed_bakes()
	armour_tiers()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [on_table_out_of_fight, on_table_in_fight, on_table_drop_and_disarm, plain_minis_on_table]:
		await part.call()
	print("bake ms: ", MiniEquip.bake_ms)
	print("Equip on mini: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


# ---------------------------------------------------------------- the data

func items_have_parts() -> void:
	var missing := []
	for it in _all_items():
		var id := str(it.get("itemId", ""))
		if Combat.is_weapon(it) or Slots_accepts_shield(it):
			if not MiniEquip.ITEM_PART.has(id):
				missing.append(id)
	eq(missing, [], "every weapon and shield in the rules has a hand part (or says it shows nothing)")
	var bad := []
	for id in MiniEquip.ITEM_PART:
		var p := str(MiniEquip.ITEM_PART[id])
		if p != "" and str((pack.parts.get("hand/" + p, {}) as Dictionary).get("slot", "")) != "hand":
			bad.append(p)
	eq(bad, [], "every hand part named is in the pack")
	for id in MiniEquip.ARMOR_LOOK:
		check(not rd.find("items", "itemId", id).is_empty(), "the armour item exists: " + id)
	check(MiniEquip.ARMOR_LOOK.size() == 4, "clothing, light, medium and heavy armour each have a look")


func _all_items() -> Array:
	var j = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules/0.13.3/items.json"))
	return j if j is Array else []


func Slots_accepts_shield(it: Dictionary) -> bool:
	return str(it.get("itemId", "")) in ["shield", "shield--great-"]


## Every hand part: a still, a left still when it has one, and rigged copies for both hands on every body it fits.
func parts_complete() -> void:
	var gaps := []
	for id in pack.parts:
		var e: Dictionary = pack.parts[id]
		if str(e.get("slot", "")) != "hand":
			continue
		if not FileAccess.file_exists(pdir.path_join(MiniAssembler._file_of(e, "std_m"))):
			gaps.append(id + " still")
		if e.has("file_l") and not FileAccess.file_exists(pdir.path_join(MiniAssembler._file_of({"file": e.file_l}, "std_m"))):
			gaps.append(id + " left still")
		for b in pack.bodies:
			if not MiniAssembler.fits(pack, e, b) or str(pack.bodies[b].get("skinned", "")) == "":
				continue
			var sk := str(pack.bodies[b].get("skinned_parts_from", b))
			for side in ["hand_r", "hand_l"]:
				var f := str((e.get("skinned_side", {}) as Dictionary).get(sk, {}).get(side, ""))
				if f == "" or not FileAccess.file_exists(pdir.path_join(f)):
					gaps.append("%s %s %s" % [id, b, side])
	eq(gaps, [], "every hand part has its files on every body it fits")
	var heavy: Dictionary = pack.parts.get("outfit/armour_heavy", {})
	check(not heavy.is_empty() and (heavy.fits as Array).has("std_f") and (heavy.fits as Array).has("std_m"), "the heavy armour outfit is in the pack for both standard bodies")
	for b in ["std_f", "std_m"]:
		check(FileAccess.file_exists(pdir.path_join(str(heavy.get("skinned", {}).get(b, "-")))), "heavy armour rigged on " + b)
	var plate: Dictionary = pack.parts.get("outfit/armour_plate", {})
	for b in ["heavy_bull_m", "heavy_bear_m", "heavy_boar_m", "heavy_m", "heavy_f"]:
		check(FileAccess.file_exists(pdir.path_join(str(plate.get("skinned", {}).get(b, "-")))), "plate kit rigged on " + b)


# ---------------------------------------------------------------- the view recipe

func _recipe(body := "std_m", outfit := "outfit/fighter") -> Dictionary:
	var parts := {"outfit": outfit}
	if body.begins_with("std"):
		parts["hand_r"] = "hand/staff"
	return MiniAssembler.resolve(pack, {"v": 1, "body": body, "parts": parts, "colours": {"cloth1": "#802020", "cloth2": "#d0a030", "metal": "#c9a646"}, "paint": "resin"})


func view_recipes() -> void:
	var r := _recipe()
	var keep := JSON.stringify(r)
	eq(MiniEquip.dress(pack, r, {}), r, "no loadout: the mini as built")
	var v := MiniEquip.dress(pack, r, {"main": "axe--one-handed-", "off": "", "shield": "shield", "armor": ""})
	eq(v.parts.get("hand_r"), "hand/axe", "the main weapon goes to the right hand")
	eq(v.parts.get("hand_l"), "hand/shield", "the shield to the left")
	eq(v.parts.get("outfit"), "outfit/fighter", "no armour: the character's own clothes stay")
	v = MiniEquip.dress(pack, r, {"main": "", "off": "", "shield": "", "armor": ""})
	check(not v.parts.has("hand_r") and not v.parts.has("hand_l"), "nothing equipped: empty hands (the builder's staff is not shown)")
	v = MiniEquip.dress(pack, r, {"main": "light-sword--one-handed-", "off": "small-weapons--one-handed-", "shield": "", "armor": ""})
	eq([v.parts.get("hand_r"), v.parts.get("hand_l")], ["hand/sword_light", "hand/dagger"], "a weapon in each hand")
	v = MiniEquip.dress(pack, r, {"main": CROSSBOW, "off": "", "shield": "", "armor": ""})
	check(v.parts.get("hand_r") == "hand/crossbow" and not v.parts.has("hand_l"), "a two-handed crossbow: right hand, the left free")
	v = MiniEquip.dress(pack, r, {"main": "bow--two-handed-", "off": "", "shield": "", "armor": ""})
	check(v.parts.get("hand_l") == "hand/bow" and not v.parts.has("hand_r"), "a bow goes to the left hand")
	v = MiniEquip.dress(pack, r, {"main": "", "off": "", "shield": "shield--great-", "armor": ""})
	eq(v.parts.get("hand_l"), "hand/tower_shield", "a great shield alone: left hand")
	v = MiniEquip.dress(pack, r, {"main": "gauntlets--one-handed-", "off": "", "shield": "", "armor": ""})
	check(not v.parts.has("hand_r"), "gauntlets: nothing held is shown")
	for pair in [[LIGHT, "outfit/armour_light"], [MEDIUM, "outfit/armour_medium"], [HEAVY, "outfit/armour_heavy"], [CLOTHES, "outfit/fighter"]]:
		v = MiniEquip.dress(pack, r, {"main": "", "off": "", "shield": "", "armor": pair[0]})
		eq(v.parts.get("outfit"), pair[1], "armour %s on the standard male" % pair[0])
	v = MiniEquip.dress(pack, r, {"main": "", "off": "", "shield": "", "armor": HEAVY})
	eq([v.colours.get("cloth1"), v.colours.get("outfit:metal")], ["#802020", "#9ea4ac"], "armour keeps the character's cloth colour; its metal is steel")
	eq(JSON.stringify(r), keep, "dressing never changes the recipe it was given")
	# heavy and beast bodies: the plate kit on the five bulky bodies (0.28.17 step 3; passed review 2026-12-13),
	# the medium stand-in (no open helmet fits) on the lizard; long bodies: the heavy upper cut
	var hm := _recipe("heavy_m", "outfit/fighter")
	v = MiniEquip.dress(pack, hm, {"main": "", "off": "", "shield": "", "armor": HEAVY})
	eq([v.parts.get("outfit"), v.parts.get("headgear", "")], ["outfit/armour_plate", ""], "heavy body: the plate kit")
	for b in ["heavy_f", "heavy_bear_m", "heavy_boar_m", "heavy_bull_m"]:
		v = MiniEquip.dress(pack, _recipe(b, "outfit/fighter"), {"main": "", "off": "", "shield": "", "armor": HEAVY})
		eq([v.parts.get("outfit"), v.parts.get("headgear", "")], ["outfit/armour_plate", ""], "heavy armour on " + b + ": the plate kit")
		eq(v.colours.get("outfit:metal"), "#9ea4ac", "plate on " + b + ": steel metal")
	v = MiniEquip.dress(pack, _recipe("lizard_m", "outfit/fighter"), {"main": "", "off": "", "shield": "", "armor": HEAVY})
	eq([v.parts.get("outfit"), v.parts.get("headgear", "")], ["outfit/armour_medium", ""], "heavy armour on lizard_m: medium stand-in")
	var lam := _recipe("lamia_f", "outfit/fighter_upper")
	v = MiniEquip.dress(pack, lam, {"main": "", "off": "", "shield": "", "armor": LIGHT})
	eq(v.parts.get("outfit"), "outfit/armour_light_upper", "lamia: the upper cut of light armour")
	v = MiniEquip.dress(pack, lam, {"main": "", "off": "", "shield": "", "armor": HEAVY})
	eq(v.parts.get("outfit"), "outfit/armour_heavy_upper", "lamia: the upper cut of heavy armour")
	for b in ["lamia_m", "centaur_f", "centaur_m", "arachne_f", "arachne_m"]:
		v = MiniEquip.dress(pack, _recipe(b, "outfit/fighter_upper"), {"main": "", "off": "", "shield": "", "armor": HEAVY})
		eq(v.parts.get("outfit"), "outfit/armour_heavy_upper", "heavy upper cut on " + b)
	v = MiniEquip.dress(pack, r, {"main": "", "off": "", "shield": "", "armor": ""}, "fire-robe")
	eq([v.parts.get("cloak"), v.colours.get("cloak:cloth1")], ["cloak/cloak-hooded", "#b2361c"], "a worn Fire Robe: a red hooded cloak")
	v = MiniEquip.dress(pack, hm, {"main": "", "off": "", "shield": "shield", "armor": ""})
	eq(v.parts.get("hand_l"), "hand/shield", "the round shield on a heavy body")
	for b in ["heavy_bull_m", "heavy_bear_m", "heavy_boar_m", "lizard_m", "spider_f"]:
		v = MiniEquip.dress(pack, _recipe(b, "outfit/fighter"), {"main": "", "off": "", "shield": "shield", "armor": ""})
		eq(v.parts.get("hand_l"), "hand/shield", "the round shield fits " + b)
	for b in ["lamia_f", "lamia_m", "centaur_f", "centaur_m"]:
		v = MiniEquip.dress(pack, _recipe(b, "outfit/fighter_upper"), {"main": "", "off": "", "shield": "shield", "armor": ""})
		eq(v.parts.get("hand_l"), "hand/shield", "the round shield fits " + b)


func moves_for_new_items() -> void:
	var pm := func(r: String, l := "") -> Array:
		var p := {}
		if r != "":
			p["hand_r"] = "hand/" + r
		if l != "":
			p["hand_l"] = "hand/" + l
		return MiniAssembler.pick_moves(p).get("attack", [])
	for pair in [["axe", "Attack_Axe_Chop"], ["mace", "Attack_Axe_Chop"], ["hammer", "Attack_Axe_Chop"], ["pickaxe", "Attack_Axe_Chop"],
			["sickle", "Attack_Axe_Chop"], ["great_axe", "Attack_Heavy_2H"],
			["chainsaw", "Attack_Heavy_2H"], ["giant_scissors", "Attack_Heavy_2H"],
			["wand", "Attack_Gun_Shot"], ["dagger", "Attack_Stab_1H"]]:
		eq(pm.call(pair[0]), [pair[1]], "moves: " + str(pair[0]))
	# weapon-holds 7b: the scythe and the whip have their own moves (older packs: the old clip next)
	eq(pm.call("scythe"), ["Attack_Scythe_Reap", "Attack_Staff_Strike"], "moves: scythe (7b)")
	eq(pm.call("whip"), ["Attack_Whip_Lash", "Attack_Stab_1H"], "moves: whip (7b)")
	# priority 4: the spear thrusts head first, two-handed guns shoot from the shoulder (older packs: the old clip next)
	eq(pm.call("spear"), ["Attack_Thrust_2H", "Attack_Staff_Strike"], "moves: spear (P4)")
	# ranged holds (2026-12-13): the shouldered shot, the one-hand pistol shot and the real bow draw; older packs: the old clips next
	for g in ["crossbow", "musket", "cannon"]:
		eq(pm.call(g), ["Attack_Rifle_Shot", "Attack_Shot_2H", "Attack_Gun_Shot"], "moves: %s (ranged holds)" % g)
	for g in ["pistol", "hand_crossbow"]:
		eq(pm.call(g), ["Attack_Pistol_Shot", "Attack_Gun_Shot"], "moves: %s (ranged holds)" % g)
	eq(pm.call("", "axe"), ["Attack_Axe_Chop_L"], "moves: an axe in the left hand, mirrored")
	eq(pm.call("", "bow"), ["Attack_Bow_Draw", "Attack_Bow_Shot"], "moves: a bow in the left hand (as his clip holds it)")
	eq(pm.call("bow"), ["Attack_Bow_Draw_L", "Attack_Bow_Shot_L"], "moves: a bow in the right hand, mirrored")
	eq(pm.call("axe", "tower_shield"), ["Attack_Axe_Chop"], "moves: axe and great shield")
	eq(pm.call("dagger", "buckler"), ["Attack_Stab_1H"], "moves: dagger and buckler")
	eq(MiniAssembler.pick_moves({"hand_l": "hand/tower_shield"}).get("block"), ["Block_Guard_Shield", "Block_Shield"], "a great shield blocks like the round one (fix round against the standard: from the presented shield)")
	# the old items keep their moves
	eq(pm.call("katana"), ["Attack_Heavy_2H"], "old: katana")
	eq(MiniAssembler.pick_moves({"hand_r": "hand/sword"}).get("attack"), ["Attack_Cut_1H"], "the plain sword: our own one-hand cut (7b; his Sword_Slash held the blade at the mouth)")


# ---------------------------------------------------------------- minis stay standalone

func standalone_minis() -> void:
	base_recipe = _recipe("std_m", "outfit/rogue")
	base_recipe["name"] = "test-equip-base"
	var saved := MiniParts.save_recipe(pack, pdir, base_recipe, "test-equip-base")
	check(not saved.has("error") and bool(saved.get("skinned", false)), "the builder still saves a parts mini, rigged")
	base_id = str(saved.get("id", ""))
	var m := UserMinis.meta(UserMinis.hash_of(base_id))
	eq(str(m.get("made", "")), "parts", "saved as a parts mini")
	eq(JSON.stringify(m.get("recipe", {}).get("parts", {})), JSON.stringify(MiniAssembler.resolve(pack, base_recipe).parts), "the saved recipe is what was built")
	var inst := UserMinis.instantiate(base_id)
	check(inst != null, "the saved mini opens")
	if inst:
		inst.free()
	check(MiniEquip.dressable(base_id), "a parts mini can be dressed")
	check(not MiniEquip.dressable("poly/adventurer_a"), "a catalog mini is left as it is")
	eq(MiniEquip.dressed_id(pack, pdir, base_id, {}), base_id, "no loadout: the mini itself")
	# the same gear as built (the builder's staff in the right hand, own outfit): no copy is made
	eq(MiniEquip.dressed_id(pack, pdir, base_id, {"main": "staff--one-handed-", "off": "", "shield": "", "armor": ""}), base_id, "gear that matches the build: the mini itself, no bake")


func dressed_bakes() -> void:
	MiniEquip._save_index({})       # (a fresh start: earlier runs of this suite left their copies listed)
	MiniEquip._cache.clear()
	var n0: int = MiniEquip.bake_ms.size()
	var g := {"main": "axe--one-handed-", "off": "", "shield": "shield", "armor": ""}
	var id := MiniEquip.dressed_id(pack, pdir, base_id, g)
	check(id != base_id and id.begins_with("user:"), "an axe and a shield: a dressed copy")
	var m := UserMinis.meta(UserMinis.hash_of(id))
	eq(m.get("dressed_of"), base_id, "the copy says whose it is")
	eq(m.get("rig"), "skinned", "the dressed copy is rigged (it moves on the table)")
	check(str(m.get("anims", {}).get("attack", "")).trim_suffix("_G").ends_with("Attack_Axe_Chop"), "its attack is the axe chop: " + str(m.get("anims", {}).get("attack", "")))
	check(str(m.get("anims", {}).get("block", "")).ends_with("Block_Shield_L") or str(m.get("anims", {}).get("block", "")).ends_with("Block_Shield") or str(m.get("anims", {}).get("block", "")).contains("Block_Guard_Shield"), "it blocks with the shield")
	eq(MiniEquip.bake_ms.size(), n0 + 1, "one bake")
	eq(MiniEquip.dressed_id(pack, pdir, base_id, g), id, "asked again: the same copy")
	eq(MiniEquip.bake_ms.size(), n0 + 1, "no second bake")
	MiniEquip._cache.clear()
	eq(MiniEquip.dressed_id(pack, pdir, base_id, g), id, "after a restart (cache cleared): found in the index, not baked again")
	eq(MiniEquip.bake_ms.size(), n0 + 1, "still one bake")
	var listed := UserMinis.list().map(func(e): return str(e.id))
	check(listed.has(base_id) and not listed.has(id), "My minis lists the mini, not its dressed copies")
	eq(UserMinis.meta(UserMinis.hash_of(base_id)).get("recipe", {}).get("parts", {}).get("hand_r"), "hand/staff", "the mini's own recipe is untouched")
	var inst := UserMinis.instantiate(id)
	var tm := TokenMini.new()
	if inst:
		tm.setup(inst, 1, 0.08, UserMinis.info(id).anims)
		check(str(tm.clips.get("attack", "")).trim_suffix("_G").ends_with("Attack_Axe_Chop"), "TokenMini plays the axe chop as its attack")
	tm.free()


func armour_tiers() -> void:
	for body in ["std_f", "std_m"]:
		var r := _recipe(body, "outfit/rogue")
		for a in [LIGHT, MEDIUM, HEAVY]:
			var v := MiniEquip.dress(pack, r, {"main": "", "off": "", "shield": "", "armor": a})
			var res := MiniAssembler.bake_recipe(pack, pdir, v, 1.0)
			check(bool(res.skinned) and not (res.bytes as PackedByteArray).is_empty(), "%s on %s bakes rigged (%s)" % [a, body, res.why])
			check(int(res.stats.get("tris", 0)) <= MiniAssembler.HARD_TRIS, "%s on %s: %d tris, within the budget" % [a, body, int(res.stats.get("tris", 0))])


# ---------------------------------------------------------------- on the table

func node() -> Node3D:
	return table.token_nodes.get(ME)


func shown_attack() -> String:
	var n := node()
	var mini = n.get_node_or_null("Mini") if n else null
	return str(mini.clips.get("attack", "")) if mini else "(no mini)"


func look() -> Dictionary:
	var id: String = table._dressed_mini(me, base_id)
	return UserMinis.meta(UserMinis.hash_of(id)).get("recipe", {}).get("parts", {}) if id != base_id else UserMinis.meta(UserMinis.hash_of(base_id)).recipe.parts


func put_mini() -> void:
	me.mini = base_id
	table.refresh_minis()


func on_table_out_of_fight() -> void:
	gear("light-sword--one-handed-", ["axe--one-handed-"], {"armor": HEAVY})
	table.state.combat.active = false
	put_mini()
	eq([look().get("hand_r"), look().get("outfit")], ["hand/sword_light", "outfit/armour_heavy"], "out of a fight: the loadout's sword and heavy armour")
	check(str(node().get_meta("sig", "")).contains("light-sword"), "the token's signature carries the look")
	var before := node()
	# equip an axe through the sheet (as the inventory panel does)
	var sheet: Dictionary = table.sheet_of(me).duplicate(true)
	sheet.equipped = {"main": "axe--one-handed-", "off": "", "shield": "", "armor": ""}
	if sheet.get("creation") is Dictionary and (sheet.creation as Dictionary).has("equipped"):
		sheet.creation.equipped = sheet.equipped
	table.store_sheet(me, sheet)
	check(node() != before, "equipping remakes the mini")
	eq([look().get("hand_r"), look().get("outfit")], ["hand/axe", "outfit/rogue"], "the axe in hand; armour off: the character's own outfit is back")
	check(shown_attack().ends_with("Attack_Axe_Chop"), "and it attacks with the axe chop: " + shown_attack())
	eq(UserMinis.meta(UserMinis.hash_of(base_id)).recipe.parts.get("outfit"), "outfit/rogue", "the chosen outfit is kept in the mini's save")
	table.state.combat.active = true


func on_table_in_fight() -> void:
	gear("light-sword--one-handed-", ["axe--one-handed-", CROSSBOW])
	put_mini()
	eq(look().get("hand_r"), "hand/sword_light", "in a fight: the sword drawn at the start")
	var before := node()
	await want("axe--one-handed-")
	eq(held("main"), "axe--one-handed-", "swap: the rules took it")
	check(node() != before, "swap remakes the mini")
	eq(look().get("hand_r"), "hand/axe", "swap: the axe in hand")
	var drew := (table.played as Array).filter(func(p): return int(p.id) == ME and (p.roles as Array).has("draw"))
	check(not drew.is_empty(), "the table asks the new mini for its draw move")
	await want("", "")
	check(not look().has("hand_r") and not look().has("hand_l"), "sheathe: empty hands")
	me.ap = 4
	await want(CROSSBOW)
	eq([look().get("hand_r"), look().has("hand_l")], ["hand/crossbow", false], "draw the crossbow: both hands on it")
	check(shown_attack().ends_with("Attack_Rifle_Shot"), "and it shoots from the shoulder (ranged holds): " + shown_attack())


func on_table_drop_and_disarm() -> void:
	gear("light-sword--one-handed-", ["axe--one-handed-"], {"shield": "shield"})
	put_mini()
	eq([look().get("hand_r"), look().get("hand_l")], ["hand/sword_light", "hand/shield"], "sword and shield")
	await act({"drop": "light-sword--one-handed-"})
	check(not look().has("hand_r") and look().get("hand_l") == "hand/shield", "drop: the sword leaves the hand, the shield stays")
	await act({"pick": 0})
	eq(look().get("hand_r"), "hand/sword_light", "pick up: back in hand")
	var c = table.cmb()
	c.add_condition(me, "disarmed", 0, {"when": "start", "who": FOE, "count": 1}, FOE)
	for l in Combat.Hands.disarm(c, me):
		pass
	table._after_combat_change()
	check(not look().has("hand_r") and look().get("hand_l") == "hand/shield", "Disarm: the weapon is gone from the mini, the shield stays")


## A token with a catalog mini, or a character without a loadout, is shown as before.
func plain_minis_on_table() -> void:
	gear("light-sword--one-handed-", [], {"loose": true})
	put_mini()
	eq(table._dressed_mini(me, base_id), base_id, "an older sheet without a loadout: the mini as built")
	me.mini = "poly/adventurer_a"
	table.refresh_minis()
	eq(table._dress_key(me, "poly/adventurer_a"), "", "a catalog mini: not dressed")
	check(node() != null, "the token still stands")

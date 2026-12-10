extends SceneTree

var passed := 0
var failed := 0
var rd := RulesData.open("0.13.3")


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func character(id: String, steps: int) -> CharacterBuilder:
	var b := CharacterBuilder.new(rd)
	b.set_class_steps(id, steps)
	b.class_entry(id).req_ok = true
	return b


func _initialize() -> void:
	var priest := character("priest", 1)
	check(priest.build().skills.get("Religion", 0) == 5, "Priest gets Religion without a Negotiation pick")
	check(priest.key_skill_grant(priest.class_data("priest")).allowed.is_empty(), "Followers do not grant Negotiation")

	var scribe := character("onmyoji-", 1)
	var sc := scribe.build()
	check(sc.skills.get("Art", 0) == 0, "Onmyoji does not gain generic Art ranks")
	check(sc.expertise_bonus("Art", "Art: Calligraphy") == 5, "Calligraphy gives exactly five")
	scribe.free_expertises = {"Art: Calligraphy": {"skill": "Art", "points": 2}}
	var from_sheet := Character.from_dict(scribe.build().to_dict())
	check(from_sheet.expertise_bonus("Art", "Art: Calligraphy") == 9, "Earned ranks and flat grant survive round trip")

	var hydro := character("hydromancer", 3)
	var hg := CharacterBuilder.class_skill_grant(hydro.class_data("hydromancer"))
	var expected := RulesConst.SKILLS.keys().filter(func(s): return RulesConst.SKILLS[s] in ["reason", "awareness", "presence"])
	check(hg.allowed.size() == expected.size() and expected.all(func(s): return hg.allowed.has(s)), "Hydromancer offers exactly the three category lists")
	hydro.class_entry("hydromancer").skills = {"Magic": 5}
	check(CharacterBuilder.from_dict(hydro.to_dict(), rd).build().skills.get("Magic", 0) == 5, "Hydromancer saved Magic allocation survives")

	var trans := character("transmuter", 3)
	trans.class_entry("transmuter").discipline = "Alchemy"
	trans.set_class_steps("alkahest", 3)
	trans.class_entry("alkahest").req_ok = true
	trans.class_entry("alkahest").discipline = "Carpentry"
	var trans_sheet := trans.build().to_dict()
	check(trans_sheet.get("transmuter_points", {}) == {"Alchemy": 10, "Carpentry": 10}, "Alkahest adds five to original and ten to a second discipline")
	check(trans.build().skills.get("Alchemy", 0) == 0 and Crafting.craft_bonus(trans_sheet, "Alchemy") == 0, "Transmuter points do not add to normal craft checks")
	check(trans.class_errors().is_empty(), "Transmuter steps can finish without fictitious skills")
	trans.class_entry("alkahest").discipline = "Alchemy"
	check(not trans.class_errors().is_empty() and trans.build().to_dict().get("transmuter_points", {}) == {"Alchemy": 5}, "Alkahest must have a different discipline")

	var mime := character("mime", 3)
	var e := mime.class_entry("mime")
	e.skills = {"Art": 3}
	e.expertises = {"Art: Dance": {"skill": "Art", "points": 2}}
	check(mime.build().skills.get("Art", 0) == 8 and mime.build().expertise_bonus("Art", "Art: Dance") == 4, "Legacy class conversion replaces ranks without a second grant")
	e.key_expertises = {"Art: Mime": {"skill": "Art", "points": 5}}
	var saved_mime := CharacterBuilder.from_dict(mime.to_dict(), rd)
	check(saved_mime.build().skills.get("Art", 0) == 3 and saved_mime.build().expertise_bonus("Art", "Art: Mime") == 10, "Single-skill key exchanges persist")
	check(saved_mime.class_errors().is_empty(), "Converted rank budgets validate independently")

	var ranger := character("ranger", 1)
	var re := ranger.class_entry("ranger")
	re.key_skills = {"Magic": 5}
	check(not ranger.class_errors().is_empty() and ranger.build().skills.get("Magic", 0) == 0, "Off-list key skill is rejected")
	re.key_skills = {"Stealth": -5, "Survival": 10}
	check(not ranger.class_errors().is_empty() and ranger.build().skills.get("Stealth", 0) == 0 and ranger.build().skills.get("Survival", 0) == 0, "Negative and over-budget allocations cannot change the sheet")
	re.key_skills = {"Survival": 5}
	check(ranger.class_errors().is_empty() and ranger.build().skills.get("Survival", 0) == 5, "Valid key pick retains full credit")

	var gear := CharacterBuilder.new(rd)
	gear.items = {"shielding-potion": 1}
	check(not gear.build().has_shield, "Shielding Potion is never a shield")
	gear.items = {"shield": 1}
	check(gear.build().shield_block == 3, "Untrained ordinary shield retains +3")
	gear.items = {"shield--great-": 1, "shield": 1}
	var first := gear.build().block_guard()
	gear.items = {"shield": 1, "shield--great-": 1}
	check(gear.build().block_guard() == first and gear.build().shield_block == 7, "Greatshield Block is independent of inventory order")

	test_old_sheets()
	print("character patch: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)



func test_old_sheets() -> void:
	var b := character("gunslinger", 1)
	b.race_id = "fae"
	b.subrace_id = "pixie"
	b.items = {"shield--great-": 1}
	var current := b.build().to_dict()
	var legacy := current.duplicate(true)
	legacy.extra.v = 2
	legacy.stat_bonus.agility -= 2
	legacy.stat_bonus.toughness += 2
	legacy.extra.initiative -= 1
	legacy.has_shield = false
	legacy.shield_block = 4
	legacy.materials = {"iron": 17}
	legacy.injuries = ["injured"]
	legacy.skills.Medicine = 12
	var restored := Character.from_dict(legacy)
	check(restored.stat_bonus == current.stat_bonus, "Legacy Pixie restores both derived stat adjustments")
	check(restored.extra.initiative == current.extra.initiative, "Legacy Gunslinger restores initiative")
	check(restored.has_shield and restored.shield_block == 7, "Legacy Greatshield restores Block")
	check(restored.injuries == ["injured"] and restored.materials == {"iron": 17} and restored.skills.Medicine == 12, "Migration preserves campaign and player data")
	var again := Character.from_dict(restored.to_dict())
	check(again.stat_bonus == restored.stat_bonus and again.extra == restored.extra and again.shield_block == restored.shield_block, "Legacy migration is idempotent")
	check(not legacy.extra.has("derived_02815") and not legacy.has_shield and legacy.stat_bonus != restored.stat_bonus, "Migration does not write into source sheet")
	var custom := legacy.duplicate(true)
	custom.stat_bonus.agility = 13
	custom.extra.initiative = 41
	custom.has_shield = true
	custom.shield_block = 11
	var kept := Character.from_dict(custom)
	check(kept.stat_bonus.agility == 13 and kept.extra.initiative == 41 and kept.shield_block == 11, "GM overrides survive a legacy load")
	var modern := current.duplicate(true)
	modern.stat_bonus.agility = 0
	check(Character.from_dict(modern).stat_bonus.agility == 0, "Current sheets are not migrated")

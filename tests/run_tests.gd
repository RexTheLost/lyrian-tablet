extends SceneTree
## Headless rules tests. Run:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path D:/AI/lyrian-tablet --script res://tests/run_tests.gd
## Expected numbers are worked out by hand from rulebook 0.13.3.

var passed := 0
var failed := 0


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _initialize() -> void:
	var only := OS.get_environment("TEST_ONLY")      # run just the tests whose name contains this
	for m in get_method_list():
		if m.name.begins_with("test_") and (only == "" or str(m.name).contains(only)):
			call(m.name)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## Power 5, Focus 4, Agility 4, Toughness 3 / Fitness 5, Cunning 4, Reason 3, Awareness 2, Presence 1.
func sample() -> Character:
	var c := Character.new()
	c.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	c.sub = {"fitness": 5, "cunning": 4, "reason": 3, "awareness": 2, "presence": 1}
	c.skills = {"Survival": 3}
	c.expertises = {"Survival: Forests": {"skill": "Survival", "points": 2},
		"Survival: Snow": {"skill": "Survival", "points": 1}}
	c.armor_guard = 2
	return c


func test_derived_stats() -> void:
	var c := sample()
	eq(c.max_hp(), 50, "HP = 20 + 10 x Toughness")
	eq(c.max_mana(), 11, "Mana = 6 + Power")
	eq(c.max_rp(), 6, "RP = 2 + Agility")
	eq(c.max_ap(), 4, "AP = 4")
	eq(c.evasion(), 11, "Evasion = 7 + Agility")
	eq(c.potency(), 15, "Potency = 11 + Focus")
	eq(c.save_bonus(), 3, "Save bonus = Toughness")
	eq(c.initiative(), 4, "Initiative = Agility")
	eq(c.speed(), 20, "Speed 20")
	eq(c.guard(), 5, "Guard = armour + Toughness")
	eq(c.block_guard(), 6, "Block Guard = 2 x Toughness + armour block")
	c.has_shield = true
	eq(c.block_guard(), 10, "shield +4 while Blocking")
	eq(c.guard(), 5, "shield gives nothing when not Blocking")
	c.stat_bonus = {"toughness": 1}
	eq(c.max_hp(), 60, "stat bonus feeds derived stats")


func test_grunt() -> void:
	var c := sample()
	c.is_grunt = true
	eq(c.max_ap(), 2, "grunt AP 2")
	eq(c.max_rp(), 1, "grunt RP 1")


func test_skills() -> void:
	var c := sample()
	eq(c.skill_total("Survival"), 9, "Awareness 2 + Survival 3 + best expertise (2 pts = +4)")
	eq(c.skill_total("Survival", "Survival: Snow"), 7, "named expertise: 2 + 3 + 2")
	eq(c.skill_total("Athletics"), 5, "untrained skill = sub stat")
	eq(c.skill_total("Perception"), 2, "expertise in another skill doesn't apply")
	c.skill_bonus = {"Survival": 5}
	eq(c.skill_total("Survival"), 14, "uncapped bonus added")


func test_skill_caps() -> void:
	var c := sample()
	eq(c.skill_cap(), 15, "cap 15")
	c.spirit_core = 5000
	eq(c.skill_cap(), 20, "cap 20 at 5k spirit core")
	c.spirit_core = 10000
	check(c.skill_cap() > 1000, "no cap at Skybound")


func test_creation_validation() -> void:
	var c := sample()
	eq(c.creation_errors().size(), 0, "valid sample has no errors")
	c.main.power = 4
	check(c.creation_errors().size() == 1, "main stats off-array caught")
	c = sample()
	c.sub = {"fitness": 5, "cunning": 5, "reason": 3, "awareness": 2, "presence": 1}
	check(c.creation_errors().size() == 1, "sub stats off-array caught")
	c = sample()
	c.skills = {"Survival": 16}
	check(c.creation_errors().size() == 1, "skill over cap 15 caught")
	c = sample()
	c.skills = {"Sword Juggling": 1}
	check(not c.creation_errors().is_empty(), "unknown skill caught")


func test_save_and_load_sheet() -> void:
	var c := sample()
	var back := Character.from_dict(JSON.parse_string(JSON.stringify(c.to_dict())))
	eq(back.max_hp(), 50, "sheet survives JSON round trip")
	eq(back.skill_total("Survival"), 9, "skills survive JSON round trip")


func test_dice_parse() -> void:
	var p := Dice.parse("2d4+3")
	eq(p.terms.size(), 1, "2d4+3 one dice term")
	eq(p.flat, 3, "2d4+3 flat 3")
	eq(Dice.parse("4d6 + 6").terms[0].sides, 6, "spaces allowed")
	eq(Dice.parse("d8").terms[0].count, 1, "d8 = 1d8")
	eq(Dice.parse("2d4-1").flat, -1, "negative flat")
	eq(Dice.parse("1d4+1d12+2").terms.size(), 2, "two dice terms")
	check(Dice.parse("abc").is_empty(), "garbage rejected")
	check(Dice.parse("2d4+").is_empty(), "dangling + rejected")
	eq(Dice.max_expr("2d4+5"), 13, "max of 2d4+5")
	eq(Dice.max_expr("5d6+10"), 40, "max of 5d6+10")


func test_dice_rolls() -> void:
	var a := Dice.new(42)
	var b := Dice.new(42)
	var same := true
	for i in 50:
		if a.d20() != b.d20():
			same = false
	check(same, "same seed gives same rolls")
	var d := Dice.new(7)
	var lo := 99
	var hi := 0
	var sum := 0
	for i in 20000:
		var r := d.roll_expr("2d10")
		lo = mini(lo, r.total)
		hi = maxi(hi, r.total)
		sum += r.total
	eq(lo, 2, "2d10 min 2")
	eq(hi, 20, "2d10 max 20")
	check(absf(sum / 20000.0 - 11.0) < 0.15, "2d10 average ~11")
	var r2 := d.roll_expr("2d4+3")
	eq(r2.rolls.size(), 2, "roll log keeps each die")
	eq(r2.total, r2.rolls[0] + r2.rolls[1] + 3, "total = dice + flat")


func test_difficulty_names() -> void:
	eq(Checks.difficulty_name(10), "Initiate", "10 Initiate")
	eq(Checks.difficulty_name(17), "Professional", "17 Professional")
	eq(Checks.difficulty_name(30), "Master", "30 Master")
	eq(Checks.difficulty_name(5), "", "below 10 unnamed")


func test_skill_check_and_save() -> void:
	var c := sample()
	var d := Dice.new(3)
	for i in 300:
		var r := Checks.skill_check(d, c, "Survival", 15)
		check(r.total == r.d20 + 9 and r.success == (r.total >= 15), "skill check math")
		var s := Checks.save(d, c, 15)
		check(s.total == s.rolls[0] + s.rolls[1] + 3 and s.success == (s.total >= 15), "save math")
		var p := Checks.pressured_task_roll(d, c, "Survival", 40)
		check(p.hp_after == maxi(0, 40 - p.total), "pressured task subtracts total")
		var ini := Checks.initiative_roll(d, c, true)
		check(ini.total == ini.d4 + 4 + 1 and ini.d4 >= 1 and ini.d4 <= 4, "initiative 1d4 + Agility + 1")
	var slow := sample()
	slow.stat_bonus = {"agility": -9}
	eq(Checks.initiative_roll(d, slow).total, 0, "initiative never below 0")


func test_guard() -> void:
	eq(Checks.apply_guard(10, 5), 5, "guard subtracts")
	eq(Checks.apply_guard(3, 5), 1, "minimum 1 without Block")
	eq(Checks.apply_guard(3, 6, {"blocked": true}), 0, "Block can reduce to 0")
	eq(Checks.apply_guard(10, 5, {"full_pierce": true}), 10, "full pierce ignores guard")
	eq(Checks.apply_guard(10, 5, {"half_pierce": true}), 10, "half pierce ignores guard")
	eq(Checks.apply_guard(10, 5, {"half_pierce": true, "dodged": true}), 5, "half pierce vs Dodge")
	eq(Checks.apply_guard(10, 5, {"half_pierce": true, "blocked": true}), 5, "half pierce vs Block")
	eq(Checks.apply_guard(10, 5, {"pinpoint": 4}), 9, "pinpoint ignores guard = Focus")
	eq(Checks.apply_guard(10, 5, {"pinpoint": 7}), 10, "pinpoint can't push guard below 0")
	eq(Checks.apply_guard(3, 5, {"reduction": 3}), 0, "reduction after guard can reach 0")
	eq(Checks.apply_guard(7, 50, {"true_damage": true}), 7, "true damage ignores guard")


func test_temp_hp() -> void:
	eq(Checks.take_damage(50, 5, 8), {"hp": 47, "temp_hp": 0, "downed": false}, "temp HP first")
	eq(Checks.take_damage(50, 5, 8, true), {"hp": 42, "temp_hp": 5, "downed": false}, "true damage skips temp HP")
	eq(Checks.take_damage(5, 0, 5).downed, true, "0 HP = downed")


func test_attacks() -> void:
	var atk := sample()     # Focus 4, Power 5
	var dfn := sample()     # Evasion 11, Guard 5, Block Guard 6
	eq(Checks.basic_damage_expr(atk, Checks.LIGHT), "2d4+5", "light 2d4 + Power")
	eq(Checks.basic_damage_expr(atk, Checks.HEAVY), "4d6+10", "heavy 4d6 + 2 x Power")
	eq(Checks.basic_damage_expr(atk, Checks.HEAVY, true), "5d6+10", "two-handed heavy 5d6")
	eq(Checks.basic_damage_expr(atk, Checks.PRECISE), "2d4+5", "precise 2d4 + Power")

	var r := Checks.resolve_attack(atk, dfn, Checks.PRECISE, 3, 9, "2d4+5")
	eq(r.accuracy, 11, "precise = d20 + 2 x Focus")
	check(r.hit, "meeting Evasion hits")
	eq(r.damage, 8, "precise Pinpoint 4 vs Guard 5: 9 - 1")
	r = Checks.resolve_attack(atk, dfn, Checks.PRECISE, 2, 9, "2d4+5")
	check(not r.hit and r.damage == 0, "below Evasion misses")

	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 6, 9, "2d4+5", "none", "low")
	eq(r.evasion, 15, "low cover +4 Evasion")
	check(not r.hit, "10 vs 15 misses")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 15, 9, "2d4+5", "none", "high")
	eq([r.evasion, r.guard], [17, 6], "high cover +6 Evasion, +1 Guard")

	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 20, 6, "2d4+5", "dodge")
	eq(r.evasion, 24, "Dodge = Evasion + 13")
	check(r.hit and r.crit, "natural 20 that hits is a crit")
	eq(r.raw_damage, 13, "crit = max damage")
	eq(r.damage, 8, "crit half-pierce doesn't ignore Guard vs Dodge")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 19, 6, "2d4+5", "dodge")
	check(not r.hit, "23 vs Dodge 24 misses")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 20, 6, "2d4+5")
	eq(r.damage, 13, "crit with no reaction ignores Guard")

	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 1, 5, "2d4+5", "block")
	check(r.hit and not r.crit, "Block always hits, no crit")
	eq(r.damage, 0, "Block Guard 6 vs 5 -> 0")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 20, 5, "2d4+5", "block")
	check(not r.crit and r.damage == 0, "natural 20 against Block is not a crit")


func test_rules_data() -> void:
	var rd := RulesData.open()
	eq(rd.version, "0.13.3", "latest imported version")
	eq(rd.get_list("classes").filter(func(x): return not x.get("homebrew", false)).size(), 188, "188 classes (plus homebrew)")
	eq(rd.get_list("abilities").filter(func(a): return not a.get("homebrew", false)).size(), 973, "973 imported abilities")
	var abj := rd.find("classes", "classId", "abjurer")
	check(not abj.is_empty(), "find Abjurer")
	var key := rd.by_index(abj.keyAbility)
	check(key.get("name", "") != "", "Abjurer key ability resolves: %s" % key.get("name", "?"))
	var acolyte := rd.find("monsters", "monsterId", "acolyte")
	eq(str(acolyte.get("hp")), "30", "Acolyte HP 30")
	var actions := rd.by_index(acolyte.activeActions)
	check(not actions.is_empty(), "Acolyte action list resolves")
	eq(rd.get_list("keywords").size(), 92, "92 keywords")


# ---------------------------------------------------------------- character builder

func demon() -> CharacterBuilder:
	var b := CharacterBuilder.new()
	b.name = "Test Demon"
	b.set_race("demon")
	b.clan = "un"          # Maids and Butlers: Maid class unlocked free
	b.race_skill = "Magic"
	b.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	b.sub = {"fitness": 1, "cunning": 2, "reason": 5, "awareness": 4, "presence": 3}
	return b


func test_builder_race() -> void:
	var b := demon()
	eq(b.race_errors().size(), 0, "demon with clan + skill is valid")
	eq(b.race_stat_bonus(), {"power": 1, "reason": 1}, "Demon +1 Power +1 Reason")
	check(b.race_skill_options().has("Magic") and not b.race_skill_options().has("Stealth"),
		"Demon racial skill list")
	var maid := b.free_class_id()
	eq(b.class_data(maid).get("name", ""), "Maid", "Un clan unlocks Maid")
	var ch := b.build()
	eq(ch.stat("power"), 6, "race bonus applied to built sheet")
	eq(ch.skills.get("Magic", 0), 5, "racial +5 Magic")
	eq(ch.abilities.size(), 3, "2 racial abilities + clan ability")
	b.clan = ""
	check(not b.race_errors().is_empty(), "demon without clan caught")

	var h := CharacterBuilder.new()
	h.set_race("human")
	h.race_skill = "Stealth"
	check(h.race_errors().size() == 1, "human must pick +1 stats")
	h.race_main_choice = "agility"
	h.race_sub_choice = "cunning"
	eq(h.race_errors().size(), 0, "human with choices valid")
	eq(h.race_stat_bonus(), {"agility": 1, "cunning": 1}, "human chosen +1s")
	eq(h.race_skill_options().size(), RulesConst.SKILLS.size(), "human racial skill: any")

	var f := CharacterBuilder.new()
	f.set_race("fae")
	f.race_skill = "Magic"
	check(not f.race_errors().is_empty(), "fae needs a sub-race")
	f.subrace_id = f.subraces_for("Fae")[0].ancestryId
	eq(f.race_errors().size(), 0, "fae with sub-race valid")
	var ntr := ["trait1", "trait2", "trait3"].filter(func(k): return str(f.subrace().get(k, "")) != "").size()
	check(ntr >= 2, "sub-races have Traits II/III now (imported from the sub-race pages)")
	eq(f.build().abilities.size(), 1 + ntr, "fae: 1 racial ability (Faerie Flash) + every sub-race trait")


func test_builder_classes() -> void:
	var b := demon()
	var maid := b.free_class_id()
	eq(b.class_cost("adventurer", 1), {"exp": 100, "ip": 1}, "tier 1 unlock = 100 EXP + 1 IP")
	eq(b.class_cost("adventurer", 8), {"exp": 800, "ip": 1}, "mastered tier 1 = 800 EXP")
	eq(b.class_cost("abjurer", 1), {"exp": 200, "ip": 1}, "tier 2 unlock = 200 EXP")
	eq(b.class_cost(maid, 1), {"exp": 0, "ip": 0}, "clan class unlock is free")
	eq(b.class_cost(maid, 3), {"exp": 200, "ip": 0}, "clan class later steps cost EXP")

	b.set_class_steps("adventurer", 3)
	b.class_entry("adventurer").req_ok = true
	check(b.class_errors().size() == 1, "skills step needs its 5 points spent")
	b.class_entry("adventurer").skills = {"Stealth": 3}
	b.class_entry("adventurer").expertises = {"Stealth: Urban": {"skill": "Stealth", "points": 2}}
	eq(b.class_errors().size(), 0, "5 class points spent")
	eq(b.class_exp_left(), 700, "1000 - 300")
	eq(b.ip_left(), 2, "one IP used")
	eq(b.spirit_core(), 300, "spirit core = EXP spent")
	var ch := b.build()
	eq(ch.skills.get("Stealth", 0), 3, "class skill points on sheet")
	eq(ch.skill_total("Stealth"), 2 + 3 + 4, "Cunning 2 + 3 + expertise 2 pts")

	b.set_class_steps("adventurer", 7)
	check(b.class_errors().size() == 2, "heart and soul must be chosen")
	b.class_entry("adventurer").heart = "fitness"
	b.class_entry("adventurer").soul = "toughness"
	eq(b.class_errors().size(), 0, "heart + soul chosen")
	ch = b.build()
	eq([ch.stat("fitness"), ch.stat("toughness")], [2, 4], "heart +1 sub, soul +1 main")
	eq(ch.max_hp(), 60, "soul Toughness raises HP")
	b.set_class_steps("adventurer", 2)
	check(b.class_entry("adventurer").skills.is_empty() and b.class_entry("adventurer").heart == "",
		"dropping steps clears their choices")

	b.set_class_steps("abjurer", 8)
	b.class_entry("abjurer").req_ok = true
	b.set_class_steps("acolyte", 8)
	b.class_entry("acolyte").req_ok = true
	check(b.class_exp_left() < 0, "over 1000 EXP")
	check(b.class_errors().any(func(e): return "EXP" in e), "EXP overspend reported")
	b.set_class_steps("abjurer", 0)
	b.set_class_steps("acolyte", 0)
	b.set_class_steps("aeromancer", 1)
	b.set_class_steps("agrarian", 1)
	b.set_class_steps("alchemist", 1)
	check(b.ip_left() < 0, "four unlocks need 4 IP")
	b.set_class_steps("aeromancer", 0)
	b.set_class_steps("agrarian", 0)
	b.set_class_steps("alchemist", 0)

	b.set_class_steps(maid, 2)
	# racial 2 + clan 1 + adventurer key + ability 1 + maid key + ability 1
	eq(b.build().abilities.size(), 3 + 2 + 2, "abilities from race, clan and bought class steps")


func test_builder_human_ambition() -> void:
	var h := CharacterBuilder.new()
	h.set_race("human")
	eq(h.ambition_exp(), 100, "Human ambition 100 EXP")
	eq(h.class_exp_budget(), 1100, "class budget 1100")
	eq(h.spirit_core(), 100, "ambition counts in spirit core unspent")
	h.set_class_steps("adventurer", 5)
	eq(h.spirit_core(), 600, "500 spent + 100 ambition")
	h.set_class_steps("acolyte", 6)
	eq(h.class_exp_spent(), 1100, "all 1100 spent")
	eq(h.spirit_core(), 1100, "ambition not counted twice")


func test_builder_breakthroughs_and_items() -> void:
	var b := demon()
	var bts: Array = b.rd.get_list("breakthroughs").filter(
		func(x): return CharacterBuilder.leading_int(x.cost) == 100 			and b.requirement_status(x.breakthroughId).status == "ok" 			and not ["main", "sub", "skill_points", "language"].any(func(k): return b.bt_effects(x.breakthroughId).has(k)))
	b.breakthroughs = [bts[0].breakthroughId, bts[1].breakthroughId, bts[2].breakthroughId]
	eq(b.breakthrough_exp_left(), 0, "three 100 EXP breakthroughs")
	eq(b.breakthrough_errors().size(), 0, "exactly 300 ok")
	b.breakthroughs.append(bts[3].breakthroughId)
	eq(b.breakthrough_errors().size(), 1, "over 300 caught")
	eq(b.build().spirit_core, 0, "breakthrough EXP not in spirit core")
	b.breakthroughs = [b.rd.find("breakthroughs", "name", "8 Eyes (Spiderfolk)").breakthroughId]
	check(b.breakthrough_errors().any(func(e): return "Spiderfolk" in e), "Spiderfolk-only breakthrough flagged for a Demon")
	var spider := CharacterBuilder.new(b.rd)
	spider.set_race("chimera")
	spider.subrace_id = spider.rd.find("ancestries", "name", "Spiderfolk").get("ancestryId", "")
	spider.breakthroughs = b.breakthroughs
	eq(spider.breakthrough_errors().size(), 0, "Spiderfolk can take it")

	var light: String = b.rd.find("items", "name", "Armor (Light)").itemId
	var heavy: String = b.rd.find("items", "name", "Armor (Heavy)").itemId
	b.items = {light: 1}
	eq(b.clim_left(), 2500, "light armour 500 Clim")
	var ch := b.build()
	eq(ch.guard(), 0 + 3, "light armour without proficiency: Guard +1 -1")
	eq(ch.evasion(), 11 - 2 - 1, "light armour without proficiency: Evasion -2 -1")
	check(b.equipment_warnings().any(func(w): return "Light Armor" in w), "unskilled armour warned")
	b.manual_profs = ["Light Armor"]
	ch = b.build()
	check(b.equipment_warnings().is_empty(), "no warning once proficient")
	eq(ch.guard(), 1 + 3, "light armour +1 Guard")
	eq(ch.block_guard(), 2 * 3 + 4, "light armour Block value 4")
	eq(ch.evasion(), 11 - 2, "light armour -2 Evasion")
	eq(ch.initiative(), 4 - 1, "light armour -1 Initiative")
	eq(Checks.defence(ch, "dodge").evasion, 20 + 4 - 2, "armour penalty applies to Dodge")
	b.items[heavy] = 1
	check(b.equipment_errors().any(func(e): return "armour" in e), "two armours caught")
	b.items = {heavy: 2}
	check(b.equipment_errors().any(func(e): return "Clim" in e), "over 3000 Clim caught")


func test_builder_save_load() -> void:
	var b := demon()
	b.set_class_steps("adventurer", 3)
	b.class_entry("adventurer").req_ok = true
	b.class_entry("adventurer").skills = {"Stealth": 5}
	b.free_skills = {"Perception": 4}
	b.free_expertises = {"Magic: Dispel": {"skill": "Magic", "points": 3}}
	var ch := b.build()
	var back := Character.from_dict(JSON.parse_string(JSON.stringify(ch.to_dict())))
	eq(back.max_hp(), ch.max_hp(), "built sheet HP survives save")
	eq(back.skill_total("Magic"), ch.skill_total("Magic"), "skills survive save")
	eq(back.abilities, ch.abilities, "abilities survive save")
	var b2 := CharacterBuilder.from_dict(back.creation)
	eq(b2.class_exp_left(), b.class_exp_left(), "builder reopens with same budgets")
	eq(b2.build().skill_total("Stealth"), ch.skill_total("Stealth"), "reopened builder builds same sheet")
	var b3 := CharacterBuilder.from_dict(JSON.parse_string(JSON.stringify(b.to_dict())))
	eq(JSON.stringify(b3.build().to_dict()), JSON.stringify(b.build().to_dict()), "JSON round trip gives an identical sheet")
	eq(b.free_skill_points_spent(), 7, "4 + 3 free points")
	b.free_skills = {"Perception": 8}
	check(b.skill_errors().any(func(e): return "10" in e), "over 10 free points caught")


# ---------------------------------------------------------------- proficiencies, languages, size, prices

func test_weapon_groups_from_rulebook() -> void:
	var rd := RulesData.open()
	var g := Proficiency.groups(rd)
	eq(g.common_melee.size(), 10, "10 common melee groups")
	eq(g.common_ranged.size(), 6, "6 common ranged groups")
	check(g.specialized.has("Pistol") and g.channeling.has("Wand") and g.artisan.has("Scythe"), "special groups read")


func test_proficiency_parse() -> void:
	var rd := RulesData.open()
	var p := Proficiency.parse(rd, "You gain proficiency in light armor, shields and a single common group of weapons.")
	eq(p.fixed, ["Light Armor", "Shields"], "fixed armour + shields")
	eq(p.picks.size(), 1, "one weapon pick")
	eq(p.picks[0].options.size(), 16, "pick from 16 common groups")
	p = Proficiency.parse(rd, "You gain proficiency in pistols, muskets or crossbows.")
	eq(p.picks[0].options, ["Pistol", "Musket", "Crossbow"], "or-list is a choice")
	eq(p.fixed.size(), 0, "or-list grants nothing fixed")
	p = Proficiency.parse(rd, "You gain proficiency in 1 armor category of your choosing. Alternatively, you may pick the shield or greatshield.")
	eq(p.picks[0].options, ["Light Armor", "Medium Armor", "Heavy Armor", "Shields", "Greatshields"], "Alternatively joins the armour pick")
	p = Proficiency.parse(rd, "You gain proficiency in 5 common weapons groups.")
	eq(p.picks[0].count, 5, "5 picks")
	p = Proficiency.parse(rd, "You gain proficiency in light and medium armor.")
	eq(p.fixed, ["Light Armor", "Medium Armor"], "light and medium armor")
	p = Proficiency.parse(rd, "You may also use it as a Bludgeoning weapon in which you are proficient.")
	eq(p.fixed.size(), 0, "tool used as a weapon grants nothing")
	p = Proficiency.parse(rd, "This magical armor does not require proficiency of any sort.")
	check(p.fixed.is_empty() and p.picks.is_empty() and p.notes.is_empty(), "non-grant ignored")
	p = Proficiency.parse(rd, "You gain proficiency in the Channeling weapon group's weapons and gain Arcane Mastery.")
	eq(p.fixed, ["Wand", "Magic Staff"], "channeling group")
	p = Proficiency.parse(rd, "You gain proficiency in the musket and the Artificer's Multitool.")
	check(p.fixed.has("Musket") and p.fixed.has("Artificer's Multitool"), "group + named gear")
	var axe := rd.find("items", "name", "Axe (Two-Handed)")
	eq(Proficiency.needed_for_item(rd, axe), "Axes", "Axe item needs Axes")
	eq(Proficiency.needed_for_item(rd, rd.find("items", "name", "Armor (Clothing)")), "", "clothing needs nothing")


func test_builder_proficiency_picks() -> void:
	var h := CharacterBuilder.new()
	h.set_race("human")
	var g: Array = h.prof_grants()
	eq(g.size(), 1, "human race grants one pick source")
	check(h.proficiency_errors().any(func(e): return "weapon" in e), "human weapon pick required")
	h.set_prof_choice("race", 0, ["Axes"])
	check(h.is_proficient("Axes"), "picked Axes")
	h.set_prof_choice("race", 0, ["Axes", "Bow"])
	check(h.proficiency_errors().any(func(e): return "2 chosen" in e), "too many picks caught")
	h.set_prof_choice("race", 0, ["Axes"])
	var axe: String = h.rd.find("items", "name", "Axe (Two-Handed)").itemId
	var bow: String = h.rd.find("items", "name", "Bow (Two-Handed)").itemId
	h.items = {axe: 1, bow: 1}
	var w := h.equipment_warnings()
	eq(w.size(), 1, "only the bow is unskilled")
	check(w[0].contains("Bow") and w[0].contains("improvised"), "bow counts as improvised")
	h.set_class_steps("adventurer", 1)    # Adventurer Essentials: 1 common, 1 common/spec, 1 armour
	eq(h.prof_grants().size(), 2, "class key ability adds a source")
	var key := "ab:" + str(h.class_data("adventurer").keyAbility)
	h.set_prof_choice(key, 0, ["Bow"])
	h.set_prof_choice(key, 1, ["Pistol"])
	h.set_prof_choice(key, 2, ["Shields"])
	check(h.is_proficient("Bow") and h.is_proficient("Pistol") and h.is_proficient("Shields"), "class picks count")
	h.extra_languages = ["Sylvan"]
	eq(h.proficiency_errors().size(), 0, "all picks made")
	var shield: String = h.rd.find("items", "name", "Shield").get("itemId", "")
	if shield != "":
		h.items = {shield: 1}
		eq(h.build().block_guard(), 2 * 0 + 4, "proficient shield +4 on Block")
		h.set_prof_choice(key, 2, ["Light Armor"])
		eq(h.build().block_guard(), 3, "unskilled shield +3 on Block")


func test_builder_demon_bonus_and_languages() -> void:
	var b := demon()
	check(b.proficiency_errors().any(func(e): return "Demon" in e), "demon must pick its bonus")
	b.demon_bonus = "skill"
	b.demon_bonus_skill = "History"
	eq(b.prof_grants().filter(func(x): return x.key == "race").size(), 0, "skill option removes the weapon pick")
	eq(b.build().skills.get("History", 0), 5, "+5 History from the clan bonus")
	b.demon_bonus = "weapon"
	eq(b.prof_grants().filter(func(x): return x.key == "race").size(), 1, "weapon option adds the pick")
	eq(b.languages(), ["Common", "Sorthen"], "Demon languages")
	var h := CharacterBuilder.new(b.rd)
	h.set_race("human")
	eq(h.language_info().slots, 1, "Human: one language of choice")
	check(h.proficiency_errors().any(func(e): return "language" in e), "missing language caught")
	h.extra_languages = ["Kiraran"]
	eq(h.languages(), ["Common", "Kiraran"], "typed language added")
	var c := CharacterBuilder.new(b.rd)
	c.set_race("chimera")
	c.subrace_id = c.rd.find("ancestries", "name", "Spiderfolk").ancestryId
	check(c.languages().has("Spiderfolk dialect"), "Chimera speaks the sub-race dialect")


func test_builder_size_and_burden() -> void:
	var c := CharacterBuilder.new()
	c.set_race("chimera")
	c.subrace_id = c.rd.find("ancestries", "name", "Spiderfolk").ancestryId
	eq(c.size(), "Medium", "Spiderfolk are Medium")
	eq(c.burden_limit(), 10, "base burden 10")
	c.breakthroughs = [c.rd.find("breakthroughs", "name", "Arachne (Spiderfolk)").breakthroughId]
	eq(c.size(), "Large", "Arachne makes you Large")
	eq(c.burden_limit(), 12, "Arachne +2 burden")
	eq(c.build().burden_limit, 12, "burden limit on the sheet")
	var small := c.rd.get_list("ancestries").filter(func(a): return "Size: Small" in CharacterBuilder.text_of(a, "description"))
	if not small.is_empty():
		var s := CharacterBuilder.new(c.rd)
		s.set_race(str(small[0].primaryRace).to_lower())
		s.subrace_id = small[0].ancestryId
		eq(s.size(), "Small", "small sub-race")


func test_builder_special_prices() -> void:
	var b := demon()
	var refr: String = b.rd.find("items", "name", "Refractor Gun").itemId
	var musket: String = b.rd.find("items", "name", "Musket (Two-Handed)").itemId
	eq(b.price_kind(refr), "base", "Refractor Gun is built on a weapon")
	b.items = {refr: 1}
	check(b.equipment_errors().any(func(e): return "built on" in e), "needs its base weapon")
	b.item_meta[refr] = {"base": musket}
	eq(b.item_price(refr), 1000 + 1000, "musket 1000 + 1000")
	eq(b.clim_left(), 1000, "Clim after the Refractor Gun")
	var bubble: String = b.rd.find("items", "name", "Memory Bubble").itemId
	eq(b.price_kind(bubble), "variant", "Memory Bubble has three prices")
	b.items = {bubble: 1}
	eq(b.item_price(bubble), 2000, "first variant by default")
	b.item_meta[bubble] = {"variant": 1}
	eq(b.item_price(bubble), 4000, "second variant")
	var custom: String = b.rd.find("items", "name", "Aerial Staff (Custom Model)").itemId
	eq(b.price_kind(custom), "gm", "no price: GM sets it")
	b.items = {custom: 1}
	check(b.equipment_errors().any(func(e): return "GM" in e), "needs a GM price")
	b.item_meta[custom] = {"price": 1500}
	eq(b.clim_left(), 1500, "GM price used")
	var back := CharacterBuilder.from_dict(JSON.parse_string(JSON.stringify(b.to_dict())), b.rd)
	eq(back.item_price(custom), 1500, "GM price survives save")


# ---------------------------------------------------------------- battle map

func test_map_movement() -> void:
	var m := BattleMap.new(10, 10)
	var r := m.reachable(Vector2i(5, 5), 20)
	check(r.has(Vector2i(9, 5)) and not r.has(Vector2i(0, 5)), "20 ft = 4 squares straight")
	eq(r[Vector2i(8, 8)].cost, 15, "diagonal steps cost 5 ft")
	m.set_terrain(Vector2i(6, 5), BattleMap.T.DIFFICULT)
	r = m.reachable(Vector2i(5, 5), 20)
	eq(r[Vector2i(6, 5)].cost, 10, "difficult terrain costs double")
	eq(r[Vector2i(7, 5)].cost, 10, "...but you can go round it diagonally")
	m.set_terrain(Vector2i(6, 5), BattleMap.T.WALL)
	m.set_terrain(Vector2i(5, 6), BattleMap.T.WALL)
	r = m.reachable(Vector2i(5, 5), 40)
	check(not r.has(Vector2i(6, 5)), "walls can't be entered")
	check(r.has(Vector2i(6, 6)) and r[Vector2i(6, 6)].cost > 5, "no cutting the corner between two walls")
	r = m.reachable(Vector2i(5, 5), 20)
	m.set_terrain(Vector2i(6, 4), BattleMap.T.LOW_COVER)
	r = m.reachable(Vector2i(5, 5), 20)
	eq(r[Vector2i(6, 4)].cost, 15, "low cover climbable: 5 ft round the wall corner + 10 ft (difficult)")
	eq(BattleMap.move_actions(25, 20), 2, "25 ft at speed 20 = 2 Move actions")
	eq(BattleMap.move_actions(0, 20), 0, "no move, no AP")


## Rulebook Size: a bigger creature can squeeze into a space one size smaller, as difficult terrain
## (an Arachne / Large creature through a 5 ft corridor; user's report 2026-12-03, "words").
func test_map_squeeze() -> void:
	var m := BattleMap.new(20, 10)
	for x in range(6, 12):
		for y in range(2, 8):
			if y != 4:
				m.set_terrain(Vector2i(x, y), BattleMap.T.WALL)
	var r := m.reachable(Vector2i(2, 4), 200, 2)
	check(r.has(Vector2i(8, 4)), "a Large creature squeezes into a 5 ft corridor")
	check(r.has(Vector2i(12, 4)), "...and through it to the other side")
	eq(int(r[Vector2i(9, 4)].cost) - int(r[Vector2i(8, 4)].cost), 10, "squeezing costs double (difficult terrain)")
	check(m.check_path(Vector2i(4, 4), [Vector2i(5, 4), Vector2i(6, 4)], 2).ok, "a hand-drawn path may squeeze too")
	check(not m.passable(Vector2i(8, 2), 2), "no squeezing into solid wall")
	check(not m.squeezes(Vector2i(2, 4), 2), "an open space is no squeeze")
	check(not m.passable(Vector2i(8, 4), 1) or m.fits(Vector2i(8, 4), 1), "Medium creatures just fit")


## Edge cases from the 15 combo characters (2026-12-03): the official text, specific over general.
func test_edge_case_rulings() -> void:
	var rd := RulesData.open()
	# Traits II/III reach the character (Centaur: Charge, Horse Body, Own Mount)
	var b := CharacterBuilder.new(rd)
	b.set_race("chimera")
	b.subrace_id = "centaur"
	check(b.has_true_ability("horse-body") and b.has_true_ability("own-mount"), "Centaur gets Horse Body and Own Mount")
	# Arachne: "You lose your extra arms racial ability."
	b.subrace_id = "spiderfolk"
	check(b.has_true_ability("extra-arms"), "a Spiderfolk has Extra Arms")
	b.add_breakthrough("arachne--spiderfolk-")
	check(not b.has_true_ability("extra-arms") and b.has_true_ability("spider-climb"), "an Arachne loses Extra Arms, keeps Spider Climb")
	# an old sheet (Trait I only) gains Traits II/III on load; an Arachne's still lacks Extra Arms
	var old := b.build().to_dict()
	var ex := str(rd.find("ancestries", "ancestryId", "spiderfolk").get("trait2", ""))
	old.abilities = (old.abilities as Array).filter(func(x): return x != ex)
	check(not Character.from_dict(old).abilities.has(ex), "Arachne sheet: Extra Arms not added back on load")
	var sp := CharacterBuilder.new(rd)
	sp.set_race("chimera")
	sp.subrace_id = "spiderfolk"
	var old2 := sp.build().to_dict()
	old2.abilities = (old2.abilities as Array).filter(func(x): return x != ex)
	check(Character.from_dict(old2).abilities.has(ex), "old Spiderfolk sheet gains Extra Arms on load")
	# Human-Chimera Hybrid: a Chimera sub-race, human base, no ambition EXP, no Human Adaptability
	var h := CharacterBuilder.new(rd)
	h.set_race("human")
	eq(h.ambition_exp(), 100, "a human gets 100 ambition EXP")
	h.add_breakthrough("human-chimera-hybrid--race-")
	check(h.needs_subrace() and h.subraces_for("Human").any(func(a): return a.ancestryId == "harpy"), "Human-Chimera Hybrid picks a Chimera sub-race")
	h.subrace_id = "harpy"
	eq(h.ambition_exp(), 0, "...without the 100 extra EXP")
	check(not h.abilities().any(func(i): return str(rd.by_index(str(i)).get("name", "")) == "Human Adaptability"), "...or Human Adaptability")
	check(h.abilities().any(func(i): return str(rd.by_index(str(i)).get("name", "")) == "Divine Providence"), "...but keeps Divine Providence")
	# Curse of Vampirism: free Vampire class step; race requirements see a Vampire
	var v := CharacterBuilder.new(rd)
	v.set_race("human")
	eq(v.class_requirement_status("acolyte").status, "ok", "a human may take Acolyte")
	v.add_breakthrough("curse-of-vampirism")
	check(v.is_free_class("vampire"), "Curse of Vampirism: the Vampire class comes unlocked")
	eq(int(v.class_cost("vampire", 1).exp), 0, "...its first step free")
	eq(v.class_requirement_status("acolyte").status, "no", "a vampire isn't 'human' for Acolyte ('Your race changes to Vampire')")
	v.add_breakthrough("divine-s-chosen")
	v.bt_choice(v.breakthroughs.size() - 1).divine = "Kari"
	eq(v.class_requirement_status("acolyte").status, "ok", "...Divine's Chosen still opens it")
	check(v.race_requirement_mismatch("Must be a Human.") != "", "human-only breakthroughs see a Vampire")
	# Lightning Weapon Expert: the class name has a trailing space on the site
	var r := CharacterBuilder.new(rd)
	r.set_race("youkai")
	r.subrace_id = "raijin"
	check(r.is_free_class("flash-star-blade-style-"), "Raijin: Flash Star Blade Style unlocked")
	check(r.element_masteries().has("lightning"), "Raijin: Elemental Mastery: Lightning (Trait III)")
	# Ryujin's Mastery: an element chosen in the creator
	var y := CharacterBuilder.new(rd)
	y.set_race("youkai")
	y.subrace_id = "ryujin"
	y.race_skill = y.race_skill_options()[0]
	check(y.race_errors().any(func(e): return "Ryujin" in e), "Ryujin must choose the Mastery element")
	y.ryujin = "water"
	eq(y.race_errors().size(), 0, "...then it's valid")
	check(y.element_masteries().has("water"), "...and counts as mastered (Spellblade, Hydromancer...)")
	eq(y.build().ryujin, "water", "...and the table knows it")
	# Kit Expert: one kit's Burden -2
	var k := CharacterBuilder.new(rd)
	k.items = {"adventurer-s-kit": 1}
	var bw := k.burden()
	k.add_breakthrough("kit-expert")
	eq(k.burden(), maxi(0, bw - mini(2, k.item_burden("adventurer-s-kit"))), "Kit Expert: the kit weighs 2 less")


## Vampire, Cat Form and Hover on the table.
func test_edge_case_combat() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(12, 8)
	var mk := func(race: String, sub: String, bts: Array) -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race(race)
		b.subrace_id = sub
		for x in bts:
			b.add_breakthrough(x)
		return b.build()
	var vamp := s.add_token({"name": "Vamp", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 50, "max_hp": 50})
	var cat := s.add_token({"name": "Cat", "kind": "pc", "side": "party", "cell": [2, 4], "hp": 50, "max_hp": 50})
	var kit := s.add_token({"name": "Kitty", "kind": "pc", "side": "party", "cell": [2, 6], "hp": 50, "max_hp": 50})
	var pix := s.add_token({"name": "Pix", "kind": "pc", "side": "party", "cell": [5, 2], "hp": 50, "max_hp": 50})
	var foe := s.add_token({"name": "Acolyte", "kind": "monster", "side": "enemy", "cell": [3, 4], "hp": 30, "max_hp": 30, "monster": "acolyte"})
	var c := Combat.new(s, Dice.new(7), rd, {int(vamp.id): mk.call("human", "", ["curse-of-vampirism"]),
		int(cat.id): mk.call("fae", "cait-sith", []), int(kit.id): mk.call("fae", "cait-sith", ["combat-kitty--cait-sith-"]),
		int(pix.id): mk.call("fae", "pixie", [])})
	check(c.is_vampire(vamp) and c.darkvision_ft(vamp) == 60, "a vampire has 60 ft Darkvision")
	c.apply_damage(vamp, 60, false, "physical")
	eq(int(vamp.get("downed_safe", 0)), 1, "downed by physical damage: no Wound for a vampire")
	vamp.hp = 10
	vamp.erase("downed")
	vamp.downed_count = 0
	vamp.downed_safe = 0
	c.apply_damage(vamp, 60, false, "holy")
	eq(int(vamp.get("downed_safe", 0)), 0, "downed by holy damage: a vampire is Wounded")
	# sunlight: "10 true damage and your maximum HP is lowered by 10 ... until you finish a rest";
	# a parasol in one hand protects
	vamp.erase("downed")
	vamp.max_hp = 50
	vamp.hp = 50
	s.sun = true
	check(c.in_sunlight(vamp), "outdoors in the sun, no parasol")
	c._begin_turn(vamp)
	eq(int(vamp.hp), 40, "the sun: 10 true damage")
	eq(int(vamp.max_hp), 40, "and max HP -10")
	vamp.parasol = true
	c._begin_turn(vamp)
	eq(int(vamp.hp), 40, "an open parasol: no burn")
	var greatsword := {"name": "Greatsword", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": true}
	vamp.cell = [2, 3]
	check(str(c.attack_check(vamp, foe, "heavy", greatsword).why).contains("parasol"), "parasol open: no two-handed weapon")
	vamp.erase("parasol")
	check(not str(c.attack_check(vamp, foe, "heavy", greatsword).why).contains("parasol"), "parasol closed: two hands free")
	s.sun = false
	c._begin_turn(vamp)
	eq(int(vamp.hp), 40, "no sunlight: no burn")
	eq(Combat.rest_sun(vamp), 10, "a rest gives back the lost max HP")
	eq(int(vamp.max_hp), 50, "max HP back to 50")
	vamp.cell = [2, 2]
	check(not c.in_sunlight(cat), "only the sun setting matters (no sun now)")
	var s2 := TableState.from_dict(s.to_dict())
	s.sun = true
	check(TableState.from_dict(s.to_dict()).sun and not s2.sun, "the Sunlight setting is saved with the table")
	s.sun = false
	# Cat Form: Guard 0, +3 Evasion / +6 Dodge, only Light melee; damage ends it unless Combat Kitty
	var ev0 := int(c.profile(cat).evasion)
	cat.effects = [{"id": "cat-form", "kind": "transformation", "name": "Cat Form"}]
	eq(int(c.profile(cat).guard), 0, "Cat Form: Guard 0")
	eq(int(c.profile(cat).evasion), ev0 + 3, "Cat Form: +3 Evasion")
	var unarmed := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	check(not bool(c.attack_check(cat, foe, "heavy", unarmed).ok), "Cat Form: no Heavy attacks")
	check(str(c.attack_check(cat, foe, "light", unarmed).why) != "in Cat Form: only Light melee attacks", "Cat Form: Light melee is fine")
	c.apply_damage(cat, 5)
	check(not c.in_cat_form(cat), "damage ends Cat Form")
	kit.effects = [{"id": "cat-form", "kind": "transformation", "name": "Cat Form"}]
	c.apply_damage(kit, 5)
	check(c.in_cat_form(kit), "Combat Kitty: the form doesn't break on damage")
	# Pixie: Tiny Pixie walks 5 ft, but its passive Hover (Trait II) means it isn't walking
	check(c.has_flag(pix, "hover") and c.has_flag(pix, "tiny_walk"), "a pixie has Tiny Pixie and Hover")
	check(c.speed_of(pix) > 5, "a hovering pixie moves at its normal speed")
	# Tiny "doesn't occupy any space and can share the same space as an ally or enemy",
	# "No more than 4 tiny character can share the same space."
	pix.size = "Tiny"
	var hero := s.add_token({"name": "Hero", "kind": "pc", "side": "party", "cell": [6, 2], "hp": 50, "max_hp": 50})
	var gob := s.add_token({"name": "Gob", "kind": "monster", "side": "enemy", "cell": [7, 2], "hp": 30, "max_hp": 30, "size": "Medium", "monster": "acolyte"})
	var pr := s.reach_for(pix, 30)
	check(pr.has(Vector2i(7, 2)) and not bool(pr[Vector2i(7, 2)].get("pass_only", false)), "a Tiny creature can stop in an enemy's square")
	check(pr.has(Vector2i(6, 2)) and not bool(pr[Vector2i(6, 2)].get("pass_only", false)), "a Tiny creature can stop in an ally's square")
	pix.cell = [7, 2]
	var gb := s.blockers_for(gob)
	check(not gb.enemies.has(Vector2i(7, 2)), "a Tiny enemy doesn't block anyone")
	gob.cell = [8, 2]
	var hb := s.blockers_for(hero)
	check(not hb.others.has(Vector2i(7, 2)), "anyone may stop on a Tiny creature's square")
	eq(s.tokens_at(Vector2i(7, 2)).size(), 1, "tokens_at lists who is on a square")
	gob.cell = [7, 2]
	eq(s.tokens_at(Vector2i(7, 2)).size(), 2, "a Tiny and a Medium share a square")
	check(c.attack_check(gob, pix, "light", unarmed).ok, "melee works against a Tiny in your own square")
	check(c.attack_check(pix, gob, "light", unarmed).ok, "and from it")
	s.combat["active"] = true
	check(c.opportunity_attackers(pix, Vector2i(7, 2), Vector2i(6, 2)).is_empty(), "stepping out next to them provokes nothing")
	check(c.opportunity_attackers(pix, Vector2i(7, 2), Vector2i(5, 2)).has(int(gob.id)), "stepping 2 squares away does")
	for i in 3:
		s.add_token({"name": "Sprite%d" % i, "kind": "pc", "side": "party", "cell": [4, 6], "hp": 5, "max_hp": 5, "size": "Tiny"})
	var full := s.add_token({"name": "Sprite4", "kind": "pc", "side": "party", "cell": [5, 6], "hp": 5, "max_hp": 5, "size": "Tiny"})
	var fr := s.blockers_for(full)
	check(not fr.others.has(Vector2i(4, 6)), "3 Tiny on a square: a 4th may join")
	s.add_token({"name": "Sprite3", "kind": "pc", "side": "party", "cell": [4, 6], "hp": 5, "max_hp": 5, "size": "Tiny"})
	fr = s.blockers_for(full)
	check(fr.others.has(Vector2i(4, 6)) and not fr.enemies.has(Vector2i(4, 6)), "4 Tiny on a square: a 5th may pass but not stop")


## Edge cases round 2 (2026-12-03): forms, sunlight sources, eye slots, sizes, free classes.
func test_edge_case_round2() -> void:
	var rd := RulesData.open()
	var bld := func(race: String, sub: String, bts: Array) -> CharacterBuilder:
		var b := CharacterBuilder.new(rd)
		b.set_race(race)
		b.subrace_id = sub
		for x in bts:
			b.add_breakthrough(x)
		return b
	eq(bld.call("chimera", "cowfolk", ["small-specimen--cowfolk-"]).size(), "Small", "Small Specimen: 'Your size is Small instead of Medium'")
	eq(bld.call("chimera", "spiderfolk", ["8-eyes--spiderfolk-", "third-eye"]).mystic_eye_slots(), 8, "8 Eyes + Third Eye: 8 slots, not 9")
	eq(bld.call("chimera", "spiderfolk", ["third-eye"]).mystic_eye_slots(), 3, "Third Eye alone: 3")
	eq(int(bld.call("fae", "selkie", []).free_classes().get("hydromancer", 0)), 2, "Blue Soul: Hydromancer unlocked at level 2")
	check(bld.call("chimera", "pigfolk", []).is_free_class("merchant"), "Mercantile: Merchant unlocked")
	check(bld.call("fae", "gnome", []).is_free_class("miner"), "Mining Expertise: Miner unlocked")
	var sh: CharacterBuilder = bld.call("chimera", "sheepfolk", [])
	eq(sh.class_requirement_status("aetherie").status, "ok", "Highly Sensitive to Magic: Aetherie without its requirement")
	eq(int(sh.class_cost("aetherie", 1).exp), 100, "and 100 EXP cheaper (tier 2 unlock 200 -> 100)")

	var s := TableState.new()
	s.map = BattleMap.new(14, 10)
	var mk := func(name: String, cell: Array, side := "party") -> Dictionary:
		return s.add_token({"name": name, "kind": "pc", "side": side, "cell": cell, "hp": 50, "max_hp": 50})
	var dog: Dictionary = mk.call("Dog", [1, 1])
	var small: Dictionary = mk.call("Small dog", [1, 3])
	var seal: Dictionary = mk.call("Seal", [1, 5])
	var navy: Dictionary = mk.call("Navy", [1, 7])
	var cat: Dictionary = mk.call("Cat", [5, 1])
	var horse: Dictionary = mk.call("Horse", [5, 5])
	var sun: Dictionary = mk.call("Sun", [9, 1])
	var rat: Dictionary = mk.call("Rat", [9, 3])
	var nio: Dictionary = mk.call("Nio", [9, 5])
	var hop: Dictionary = mk.call("Hopper", [9, 7])
	var foe := s.add_token({"name": "Acolyte", "kind": "monster", "side": "enemy", "cell": [6, 1], "hp": 30, "max_hp": 30, "monster": "acolyte"})
	var ally: Dictionary = mk.call("Ally", [4, 1])
	var chars := {int(dog.id): bld.call("fae", "cu-sith", ["combat-doggy--cu-sith-"]).build(),
		int(small.id): bld.call("fae", "cu-sith", ["small-doggy--cu-sith-"]).build(),
		int(seal.id): bld.call("fae", "selkie", []).build(), int(navy.id): bld.call("fae", "selkie", ["navy-seal--selkie-"]).build(),
		int(cat.id): bld.call("fae", "cait-sith", []).build(), int(horse.id): bld.call("chimera", "horse-folk", []).build(),
		int(sun.id): bld.call("youkai", "suryan", ["curse-of-vampirism"]).build(), int(rat.id): bld.call("chimera", "ratfolk", ["curse-of-vampirism"]).build(),
		int(nio.id): bld.call("youkai", "nio", []).build(), int(hop.id): bld.call("youkai", "jiangshi", ["curse-of-vampirism", "flesheater--jiangshi-"]).build()}
	var c := Combat.new(s, Dice.new(3), rd, chars)
	var unarmed := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	var sword := {"name": "Sword", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	var great := {"name": "Greatsword", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": true}
	# Dog Form / Small Doggy / Combat Doggy
	var g0 := int(c.profile(small).guard)
	var b0 := int(c.profile(small).block)
	var e0 := int(c.profile(small).evasion)
	small.effects = [{"id": "dog-form", "kind": "transformation"}]
	eq(int(c.profile(small).guard), maxi(0, g0 - 4), "Small Doggy: -4 Guard instead of -2")
	eq(int(c.profile(small).block), maxi(0, b0 - 8), "Small Doggy: -8 Block")
	eq(int(c.profile(small).evasion), e0 + 2, "Small Doggy: +2 Evasion")
	small.cell = [5, 2]
	foe.cell = [6, 2]
	check(c.attack_check(small, foe, "heavy", unarmed).ok, "Dog Form: any melee unarmed attack (Heavy too)")
	check(not c.attack_check(small, foe, "light", sword).ok, "Dog Form: no weapons without Combat Doggy")
	c.apply_damage(small, 3)
	check(Combat.beast_form(small) == "", "Dog Form ends on damage")
	dog.effects = [{"id": "dog-form", "kind": "transformation"}]
	dog.cell = [7, 2]
	check(c.attack_check(dog, foe, "light", sword).ok, "Combat Doggy: One-Handed weapons")
	check(not c.attack_check(dog, foe, "light", great).ok, "Combat Doggy: not two-handed ones")
	c.apply_damage(dog, 3)
	check(Combat.beast_form(dog) == "dog-form", "Combat Doggy: the form doesn't break on damage")
	# Seal Form / Navy Seal
	seal.effects = [{"id": "seal-cloak", "kind": "transformation"}]
	navy.effects = [{"id": "seal-cloak", "kind": "transformation"}]
	eq(c.speed_of(seal), 5, "Seal Form: land speed 5")
	var abl := Abilities.new(c)
	var cards: Array = abl.list_for(navy).filter(func(cd): return str(cd.id) == "seal-cloak")
	check(not cards.is_empty(), "a Selkie has the Seal Cloak card")
	var other: Array = abl.list_for(navy).filter(func(cd): return str(cd.kind) not in ["passive", "interlude"] and str(cd.id) != "seal-cloak")
	check(not other.is_empty(), "and another usable card to test with")
	if not other.is_empty():
		check(str(abl.check(seal, other[0]).why).contains("Seal Form"), "Seal Form: only basic actions (no abilities)")
		check(not str(abl.check(navy, other[0]).why).contains("Seal Form"), "Navy Seal: abilities as normal")
	c.apply_damage(seal, 3)
	check(Combat.beast_form(seal) == "seal-cloak", "Seal Form doesn't end on damage (no such line)")
	# Cat Form: Tiny, shares with allies only
	cat.effects = [{"id": "cat-form", "kind": "transformation"}]
	foe.cell = [6, 1]
	var cb := s.blockers_for(cat)
	check(not cb.others.has(Vector2i(4, 1)), "Cat Form: may stop in an ally's square")
	check(cb.enemies.has(Vector2i(6, 1)), "Cat Form: not in an enemy's square (unlike a pixie)")
	check(not s.blockers_for(ally).others.has(Vector2i(5, 1)), "an ally may stand on the cat's square")
	check(s.blockers_for(foe).enemies.has(Vector2i(5, 1)), "an enemy can't")
	# Horse Step: +30 ft, Line Movement
	var sp0 := c.speed_of(horse)
	c.add_condition(horse, "horse_step")
	eq(c.speed_of(horse), sp0 + 30, "Horse Step: +30 ft")
	var hr := s.reach_for(horse, 30)
	check(hr.has(Vector2i(5, 8)) and not hr.has(Vector2i(6, 8)), "Horse Step: straight lines only")
	# Suryan vampire: her own Solar Radiance counts as sunlight, halved
	eq(c.sun_damage(sun), 5, "a Suryan vampire burns in her own light: halved (5)")
	eq(c.sun_damage(rat), 5, "another vampire in her 60 ft light: 5")
	sun.solar_radius = 5
	eq(c.sun_damage(rat), 0, "radiance lowered to 5 ft: out of it")
	s.sun = true
	eq(c.sun_damage(sun), 10, "real sun: the full 10")
	s.sun = false
	# Ratfolk vampire: the tail holds the parasol
	rat.parasol = true
	rat.cell = [7, 1]
	check(not str(c.attack_check(rat, foe, "heavy", great).why).contains("parasol"), "Prehensile Tail holds the parasol: two hands free")
	# Nio: Stoneskin vs petrification
	c.add_condition(nio, "petrified")
	check(not c.has_cond(nio, "petrified"), "Stoneskin: immune to Petrification")
	c.add_condition(nio, "calcification", 1)
	check(not c.has_cond(nio, "calcification"), "and to Calcification (partial petrification)")
	# Jiangshi vampire: Flesheater gives no ration mana
	hop.mana = 0
	abl.flesheater(hop)
	eq(int(hop.mana), 0, "Flesheater + vampire: no mana from the meal")


## Text to speech (ui/speech.gd): which log lines count as chat / story, and the spoken words.
func test_speech_lines() -> void:
	check(Speech.is_chat("[b]Mira[/b]: hello"), "a chat line")
	check(Speech.is_chat("[color=#6a3fa0][b]GM:[/b][/color] The door creaks."), "the GM's story")
	check(Speech.is_chat("[color=#6a3fa0][AI GM][/color] [b]Words[/b]: I climb the wall"), "a declared action")
	check(Speech.is_chat("[color=#6a3fa0][whisper from Ana] psst[/color]"), "a whisper")
	check(not Speech.is_chat("[b]Mira[/b] rolled 2d4+3: [3, 1] = [b]7[/b]"), "a roll isn't chat")
	eq(Speech.plain("[color=#6a3fa0][b]GM:[/b][/color] The door [i]creaks[/i]."), "GM: The door creaks .", "tags stripped")


## Class requirements from the official text (data/class_requirements.json) and race-tied
## breakthroughs ("Must be a Lamia" = the Lamiafolk sub-race; user's report 2026-12-03).
func test_class_requirements() -> void:
	var b := CharacterBuilder.new()
	b.set_race("human")
	eq(b.class_requirement_status("rogue").status, "ok", "a tier 1 class with no requirement")
	eq(b.class_requirement_status("acolyte").status, "ok", "Acolyte: humans qualify")
	eq(b.class_requirement_status("sword-paladin").status, "ok", "Sword Paladin: Human")
	eq(b.class_requirement_status("ninja").status, "no", "Ninja needs Rogue mastered")
	b.set_class_steps("rogue", 8)
	eq(b.class_requirement_status("ninja").status, "ok", "...and gets it with Rogue at 8 steps")
	eq(b.class_requirement_status("berserker").status, "ok", "any class mastered")
	eq(b.class_requirement_status("trickster").status, "no", "Trickster: two mastered, one tier 2")
	eq(b.class_requirement_status("fae-knight").status, "no", "Fae Knight: Fae only")
	eq(b.class_requirement_status("vampire").status, "no", "Vampire needs the Curse of Vampirism")
	eq(b.class_requirement_status("iai-style").status, "no", "Iai: proficient with Katana")
	var e := CharacterBuilder.new()
	e.set_race("fae")
	eq(e.class_requirement_status("acolyte").status, "no", "Acolyte: a fae without Divine's Chosen doesn't")
	e.set_class_steps("mage", 8)
	check(e.element_masteries().has("arcane"), "a Mage has Arcane Mastery")
	eq(e.class_requirement_status("fae-knight").status, "ok", "Fae Knight: a fae with a class mastered")
	eq(e.class_requirement_status("windbringer").status, "ok", "Windbringer: Mage mastered")
	e.set_class_steps("acolyte", 1)
	check(e.class_errors().any(func(x): return "requirement not met" in x), "an unmet class is an error...")
	e.class_entry("acolyte").req_ok = true
	check(not e.class_errors().any(func(x): return "Acolyte: requirement" in x), "...unless the GM allows it")
	var r := CharacterBuilder.new()
	r.set_race("chimera")
	r.subrace_id = "rabbitfolk"
	eq(r.class_requirement_status("thief").status, "ok", "Thief: be a rabbitfolk")
	eq(r.requirement_status("drag-along--lamia-").status, "no", "Drag along needs a Lamia: a rabbitfolk can't")
	r.subrace_id = "lamiafolk"
	eq(r.requirement_status("drag-along--lamia-").status, "ok", "...a Lamiafolk can")
	var h := CharacterBuilder.new()
	h.set_race("human")
	eq(h.requirement_status("drag-along--lamia-").status, "no", "...a human can't")
	h.add_breakthrough("drag-along--lamia-")
	check(h.breakthrough_errors().any(func(x): return "Drag" in x), "taking it anyway is an error...")
	h.bt_choice(0).gm_ok = true
	check(not h.breakthrough_errors().any(func(x): return "Drag" in x), "...unless the GM allows it")


## Breakthroughs that bend other rules (edge-case pass 2026-12-03; specific text wins).
func test_rule_bending_breakthroughs() -> void:
	var b := CharacterBuilder.new()
	b.set_race("human")
	eq(b.class_requirement_status("berserker").status, "no", "Berserker needs a class mastered")
	b.add_breakthrough("early-ascension")
	eq(b.class_requirement_status("berserker").status, "ok", "Early Ascension: counts as one class mastered for 'any class'")
	eq(b.class_requirement_status("ninja").status, "no", "...not for a specific class (Ninja: Rogue mastered)")
	eq(b.class_requirement_status("iai-style").status, "no", "...and not for its weapon proficiency")
	eq(b.class_requirement_status("trickster").status, "no", "...and not for a tier 3 class")
	var s := CharacterBuilder.new()
	s.awards.exp = 300
	eq(s.earned_exp(), 300, "300 EXP awarded = 300")
	s.add_breakthrough("slow-starter")
	eq(s.earned_exp(), 600, "Slow Starter doubles it")
	s.awards.exp = 800
	eq(s.earned_exp(), 1300, "...only the first 500 (1000 when doubled)")
	eq(s.class_exp_budget(), 800, "...and 200 less class EXP at creation")
	var h := CharacterBuilder.new()
	h.set_race("chimera")
	check(not h.subraces_for("Chimera").any(func(a): return a.ancestryId == "pixie"), "a Chimera can't pick a Fae sub-race...")
	h.add_breakthrough("faerie-chimera-hybrid--race-")
	check(h.subraces_for("Chimera").any(func(a): return a.ancestryId == "pixie"), "...unless Faerie-Chimera Hybrid")
	h.subrace_id = "pixie"
	check(not h.race_errors().any(func(x): return "sub-race" in x), "a hybrid's Fae sub-race is fine")
	check(h.language_info().known.has("Common") and not h.language_info().known.has("Pixie dialect"), "...no 'Pixie dialect'; the Fae language instead")
	eq(h.requirement_status("mystic-eyes-of-faerie-light--fae-").status, "no", "...but it isn't 'a Fae' (keeps its main race)")
	h.remove_breakthrough("faerie-chimera-hybrid--race-")
	check(h.race_errors().any(func(x): return "sub-race" in x), "without the breakthrough that sub-race is an error")
	var d := CharacterBuilder.new()
	d.set_race("fae")
	d.add_breakthrough("divine-s-chosen")
	check(d.breakthrough_errors().any(func(x): return "choose your divine" in x), "Divine's Chosen needs a divine")
	d.bt_choice(0).divine = "Ayuzi Kirara"
	eq(d.divine_type(), "fire", "Ayuzi Kirara = Fire")
	eq(d.class_requirement_status("acolyte").status, "ok", "Divine's Chosen opens the Acolyte for a fae")
	d.set_class_steps("acolyte", 8)
	check(d.element_masteries().has("fire") and not d.element_masteries().has("holy"), "a mastered Acolyte: the divine's element, not Holy")
	var e := CharacterBuilder.new()
	e.set_race("human")
	e.add_breakthrough("elemental-affinity")
	e.bt_choice(0).element = "Wind"
	check(e.element_masteries().has("wind"), "Elemental Affinity: the chosen element")
	eq(e.class_requirement_status("aeromancer").status, "ok", "...opens Aeromancer (Wind mastered)")


func test_map_tokens_block() -> void:
	var s := TableState.new()
	s.map = BattleMap.new(10, 3)
	var hero := s.add_token({"name": "Hero", "side": "party", "cell": [0, 1], "speed": 20})
	s.add_token({"name": "Ally", "side": "party", "cell": [1, 1]})
	var orc := s.add_token({"name": "Orc", "side": "enemy", "cell": [3, 1]})
	var r := s.reach_for(hero, 20)
	check(r.has(Vector2i(2, 1)), "can pass through an ally")
	check(r[Vector2i(1, 1)].get("pass_only", false), "can't stop on the ally")
	eq(BattleMap.path_to(r, Vector2i(1, 1)).size(), 0, "no path that ends on the ally")
	check(not r.has(Vector2i(3, 1)), "can't enter the enemy's square")
	eq(r[Vector2i(4, 1)].cost, 20, "go round the enemy: 4 squares via a diagonal")
	var p := BattleMap.path_to(r, Vector2i(4, 1))
	eq(p[0], Vector2i(0, 1), "path starts on the token")
	eq(p[-1], Vector2i(4, 1), "path ends on the goal")
	eq(s.token_at(Vector2i(3, 1)).name, "Orc", "token_at finds the orc")
	s.remove_token(int(orc.id))
	check(s.token_at(Vector2i(3, 1)).is_empty(), "removed")


func test_map_large_tokens() -> void:
	var s := TableState.new()
	s.map = BattleMap.new(8, 8)
	s.map.set_terrain(Vector2i(4, 3), BattleMap.T.WALL)
	var ogre := s.add_token({"name": "Ogre", "side": "enemy", "cell": [1, 1], "size": "Large"})
	eq(s.cells_of(ogre).size(), 4, "Large covers 2x2")
	eq(s.token_at(Vector2i(2, 2)).name, "Ogre", "any of its squares finds it")
	var r := s.reach_for(ogre, 20)
	check(not s.map.fits(Vector2i(3, 3), 2), "a 2x2 body doesn't fit over the wall at (4,3)")
	eq(int(r[Vector2i(3, 3)].cost), 15, "...it squeezes there: a 5 ft step, then 10 ft (difficult terrain)")
	check(r.has(Vector2i(5, 1)), "it can go round the wall")
	eq(s.free_cell_near(Vector2i(1, 1)), Vector2i(0, 0), "new token placed next to it, not on it")


func test_table_save_load() -> void:
	var s := TableState.new()
	s.add_token({"name": "Hero", "side": "party", "cell": [3, 3], "hp": 50, "max_hp": 50, "speed": 20})
	s.map.set_terrain(Vector2i(2, 2), BattleMap.T.HIGH_COVER)
	s.add_log("[b]Hero[/b] rolled 2d4+3 = 8")
	var back := TableState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	eq(back.map.terrain(Vector2i(2, 2)), BattleMap.T.HIGH_COVER, "terrain survives save")
	eq(back.tokens[0].hp, 50, "token HP survives save")
	eq(BattleMap.from_dict(back.map.to_dict()).name, "Courtyard", "map name")
	eq(back.roll_log.size(), 1, "log survives save")
	eq(back.add_token({"name": "x", "cell": [1, 1]}).id, 2, "ids keep counting after load")


func test_token_resize() -> void:
	var s := TableState.new()
	s.map = BattleMap.new(8, 8)
	var a := s.add_token({"name": "A", "side": "enemy", "cell": [3, 3]})
	s.add_token({"name": "B", "side": "enemy", "cell": [4, 3]})
	check(s.set_size(a, "Large"), "room found for the Large token")
	var cells := s.cells_of(a)
	check(not cells.has(Vector2i(4, 3)), "Large token moved off B's square")
	eq(cells.size(), 4, "2x2 after resize")
	check(s.can_place(int(a.id), TableState.cell_of(a), 2), "its new spot is valid")
	var tiny := TableState.new()
	tiny.map = BattleMap.new(1, 1)
	var t := tiny.add_token({"name": "T", "cell": [0, 0]})
	check(not tiny.set_size(t, "Huge"), "no room for Huge on a 1x1 map")
	eq(t.size, "Medium", "size unchanged when it doesn't fit")


func test_breakthrough_effects() -> void:
	var b := demon()
	var id := func(n: String) -> String: return b.rd.find("breakthroughs", "name", n).breakthroughId
	b.add_breakthrough(id.call("Rich Parents"))
	eq(b.clim_budget(), 6000, "Rich Parents: +3000 Clim at creation")
	eq(b.build().clim, 6000, "sheet keeps the extra Clim")
	b.add_breakthrough(id.call("Slow Starter"))
	eq(b.class_exp_budget(), 800, "Slow Starter: 200 less class EXP")
	b.breakthroughs.clear()
	b.bt_choices.clear()
	var base_mana := b.build().max_mana()
	b.add_breakthrough(id.call("Wide Circuits I"))
	b.add_breakthrough(id.call("On the draw"))
	b.add_breakthrough(id.call("Organized Inventory"))
	var ch := b.build()
	eq(ch.max_mana(), base_mana + 1, "Wide Circuits: +1 Mana")
	eq(ch.initiative(), 4 + 1, "On the draw: +1 initiative")
	eq(b.burden_limit(), 11, "Organized Inventory: +1 burden")
	eq(b.breakthrough_errors().filter(func(e): return not "EXP" in e).size(), 0, "no choice errors for simple effects (350 EXP is over budget, which is reported)")


func test_breakthrough_choices_and_repeats() -> void:
	var b := demon()
	var id := func(n: String) -> String: return b.rd.find("breakthroughs", "name", n).breakthroughId
	var pst: String = id.call("Primary Stat Training")
	b.add_breakthrough(pst)
	check(b.breakthrough_errors().any(func(e): return "main stat" in e), "stat training needs a choice")
	b.bt_choice(0).main = "agility"
	eq(b.build().stat("agility"), 5, "+1 Agility from Primary Stat Training")
	check(b.can_repeat(pst), "Primary Stat Training can repeat")
	check(not b.can_repeat(id.call("Rich Parents")), "Rich Parents can't repeat")
	b.breakthroughs.clear()
	b.bt_choices.clear()
	var st: String = id.call("Skill Training")
	b.add_breakthrough(st)
	b.add_breakthrough(st)
	b.bt_choice(0).skills = {"Stealth": 1}
	b.bt_choice(1).expertises = {"Stealth: Urban": {"skill": "Stealth", "points": 1}}
	eq(b.breakthrough_errors().size(), 0, "two Skill Trainings, both spent")
	eq(b.build().skill_total("Stealth"), 2 + 1 + 2, "Cunning 2 + 1 point + expertise 2")
	b.add_breakthrough(id.call("Language Training"))
	check(b.breakthrough_errors().any(func(e): return "language" in e), "Language Training needs a name")
	b.bt_choice(2).language = "Sylvan"
	check(b.languages().has("Sylvan"), "learned language listed")
	b.remove_breakthrough_at(0)
	eq(b.bt_choices.size(), b.breakthroughs.size(), "choices stay in step with breakthroughs")
	var back := CharacterBuilder.from_dict(JSON.parse_string(JSON.stringify(b.to_dict())), b.rd)
	eq(back.build().skill_total("Stealth"), b.build().skill_total("Stealth"), "choices survive save")


func test_breakthrough_requirements() -> void:
	var b := demon()
	var id := func(n: String) -> String: return b.rd.find("breakthroughs", "name", n).breakthroughId
	eq(b.requirement_status(id.call("Bully")).status, "ok", "no requirement")
	eq(b.requirement_status(id.call("Rich Parents")).status, "ok", "creation-only is fine at creation")
	eq(b.requirement_status(id.call("Small Specimen (Cowfolk)")).status, "no", "Cowfolk only")
	eq(b.requirement_status(id.call("Improved Demonic Divine Release (Demon)")).status, "ok", "Demon-only for a Demon")
	eq(b.requirement_status(id.call("Elixir Addict")).status, "no", "play-only event")
	eq(b.requirement_status(id.call("Wide Circuits II")).status, "no", "needs Wide Circuits I first")
	b.add_breakthrough(id.call("Wide Circuits I"))
	eq(b.requirement_status(id.call("Wide Circuits II")).status, "ok", "chain met")
	eq(b.requirement_status(id.call("Medium Armor Training")).status, "no", "needs Light Armor proficiency")
	b.add_breakthrough(id.call("Light Armor Training"))
	eq(b.requirement_status(id.call("Medium Armor Training")).status, "ok", "Light Armor Training gives it")
	eq(b.requirement_status(id.call("Deep Connection")).status, "no", "needs Cavalier mastered")
	b.add_breakthrough(id.call("8 Eyes (Spiderfolk)"))
	check(b.breakthrough_errors().any(func(e): return "Spiderfolk" in e), "taken but not met = error")


# ================================================================ combat engine (step 5)

## A small open map with the sample character (P5 F4 A4 T3, armour Guard 2) at (2, 2) and an
## Acolyte (grunt: Evasion 7 / 20, Guard 5 / 16, light +2 2d4+3, heavy +2 4d6+6, 30 HP) at (3, 2).
func combat_setup() -> Combat:
	var s := TableState.new()
	s.map = BattleMap.new(12, 8)
	var pc := s.add_token({"name": "Hero", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 50, "max_hp": 50, "speed": 20})
	s.add_token({"name": "Acolyte", "kind": "monster", "side": "enemy", "cell": [3, 2], "hp": 30, "max_hp": 30, "speed": 20, "monster": "acolyte"})
	return Combat.new(s, Dice.new(7), RulesData.open(), {int(pc.id): sample()})


func make_current(c: Combat, t: Dictionary) -> void:
	c.state.combat.turn = (c.state.combat.order as Array).find(int(t.id))
	t.ap = int(c.profile(t).max_ap)


func roll_of(kind: String, d20: int, acc_bonus: int, expr: String, dmg: int, pinpoint := 0) -> Dictionary:
	return {"kind": kind, "weapon": "", "d20": d20, "acc_bonus": acc_bonus, "accuracy": d20 + acc_bonus,
		"expr": expr, "damage": dmg, "dice": [], "sure_hit": false, "full_pierce": false, "pinpoint": pinpoint}


func test_combat_profiles() -> void:
	var c := combat_setup()
	var ac := c.profile(c.state.tokens[1])
	eq(ac.rank, "grunt", "Acolyte is a grunt")
	eq([ac.evasion, ac.dodge, ac.guard, ac.block], [7, 20, 5, 16], "Acolyte Evasion / Dodge / Guard / Block from the stat block")
	eq([ac.light.acc, ac.light.dmg, ac.heavy.dmg], [2, "2d4+3", "4d6+6"], "Acolyte attacks")
	eq([ac.max_ap, ac.max_rp, ac.init_bonus], [2, 1, 1], "Acolyte AP / RP / initiative")
	var pc := c.profile(c.state.tokens[0])
	eq([pc.evasion, pc.dodge, pc.guard, pc.block], [11, 24, 5, 6], "PC defences (Dodge = Evasion + 13)")
	eq([pc.light.acc, pc.heavy.dmg, pc.heavy_2h_dmg], [4, "4d6+10", "5d6+10"], "PC attacks")
	var rd := RulesData.open()
	var bow := Combat.weapon_info(rd.find("items", "name", "Bow (Two-Handed)"))
	eq([bow.ranged, bow.range], [true, 240], "Bow range 240 ft")
	var pole := Combat.weapon_info(rd.find("items", "name", "Polearm (Two-Handed)"))
	eq([pole.ranged, pole.reach, pole.two_handed], [false, 10, true], "Polearm reach 10 ft, two-handed")
	eq(Combat.weapon_info(rd.find("items", "name", "Longsword (One-Handed/Two-Handed)")).two_handed, true, "Longsword can be two-handed")
	eq(Combat.weapon_info(rd.find("items", "name", "Light Sword (One-Handed)")).two_handed, false, "Light Sword one-handed")
	eq(Combat.weapon_info(rd.find("items", "name", "Thrown (One-Handed)")).ranged, false, "Thrown weapons use the Thrown Attack")
	var boss := Combat.monster_profile({"type": "Boss Humanoid", "evasion": "10 / 23 (20/43 when underground)", "guard": "8 / 24", "lightAttack": "+3, 2d4+5", "heavyAttack": "None", "ap": "6", "rp": "8", "initiative": "+3 (+6 During a Storm)"})
	eq([boss.rank, boss.evasion, boss.dodge, boss.light.acc, boss.light.dmg, boss.heavy.none, boss.init_bonus], ["boss", 10, 23, 3, "2d4+5", true, 3], "messy stat blocks parse")


func test_combat_start_and_turns() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start([], int(ac.id))
	eq(c.state.combat.order[0], int(ac.id), "first shot goes to the top of the order")
	eq(c.current_id(), int(ac.id), "first shot acts first")
	eq([int(pc.ap), int(pc.rp), int(ac.ap), int(ac.rp)], [4, 6, 2, 1], "AP / RP filled at the start")
	check(int(pc.initiative) >= 5 and int(pc.initiative) <= 8, "PC initiative 1d4 + 4")
	c.end_turn()
	eq(c.current_id(), int(pc.id), "next turn")
	pc.ap = 0
	c.end_turn()
	eq(int(c.state.combat.round), 2, "round 2 after everyone acted")
	c.end_turn()
	eq(int(pc.ap), 4, "AP back to max at the start of the turn")
	eq(int(pc.rp), 6, "RP is not refilled each turn")
	# surprise: the surprised side has 0 RP until its first turn or it is attacked; others +1
	var c2 := combat_setup()
	var ac2: Dictionary = c2.state.tokens[1]
	c2.start([int(ac2.id)])
	check(c2.flag(ac2, "surprised") and c2.rp_now(ac2) == 0, "surprised: 0 RP")
	check(int(c2.state.tokens[0].initiative) >= 6, "not surprised: +1 initiative")
	var pc2: Dictionary = c2.state.tokens[0]
	make_current(c2, pc2)
	c2.resolve(pc2, ac2, roll_of("light", 1, 4, "2d4+5", 7), "none", "none")
	check(not c2.flag(ac2, "surprised") and c2.rp_now(ac2) == 1, "being attacked ends surprise")


func test_combat_attack_math() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	var heavy := roll_of("heavy", 10, 4, "4d6+10", 24)
	eq(c.preview(pc, ac, heavy, "none", "none").damage, 19, "hit 14 vs Evasion 7: 24 - Guard 5")
	eq(c.preview(pc, ac, heavy, "dodge", "none").hit, false, "Dodge: 14 vs 20 misses")
	eq(c.preview(pc, ac, heavy, "block", "none").damage, 8, "Block: always hit, 24 - Guard 16")
	eq(c.preview(pc, ac, heavy, "none", "low").evasion, 11, "low cover +4 Evasion")
	eq(c.preview(pc, ac, heavy, "none", "high").guard, 6, "high cover +1 Guard")
	var crit := roll_of("heavy", 20, 4, "4d6+10", 15)
	var r := c.preview(pc, ac, crit, "none", "none")
	eq([r.crit, r.damage], [true, 34], "crit: max 34, half-pierce ignores Guard")
	eq(c.preview(pc, ac, crit, "dodge", "none").damage, 29, "crit through a Dodge: Guard applies again")
	var b := c.preview(pc, ac, crit, "block", "none")
	eq([b.crit, b.nat20, b.damage], [false, true, 0], "Block can't be crit (natural 20 still recorded); 15 - 16 -> 0")
	eq(c.preview(pc, ac, roll_of("precise", 5, 8, "2d4+5", 9, 4), "none", "none").damage, 8, "Precise: Pinpoint 4 vs Guard 5")
	eq(c.preview(ac, pc, roll_of("opp_light", 15, 2, "2d4+3", 3), "none", "none").damage, 3, "opportunity attack: at least Power (3)")
	eq(c.preview(pc, ac, roll_of("opp_light", 15, 4, "2d4+5", 4), "none", "none").damage, 5, "opportunity attack: 4 - 5 Guard -> min Power 5")
	eq(c.preview(pc, ac, roll_of("opp_light", 15, 4, "2d4+5", 4), "block", "none").damage, 0, "...unless blocked")


func test_combat_resolve_and_downed() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	make_current(c, pc)
	var chk := c.attack_check(pc, ac, "heavy", c.profile(pc).weapons[-1])
	check(chk.ok, "heavy attack on an adjacent enemy is allowed (%s)" % chk.why)
	c.resolve(pc, ac, roll_of("heavy", 10, 4, "4d6+10", 24), "none", "none")
	eq([int(ac.hp), int(pc.ap)], [11, 2], "19 damage, 2 AP spent")
	c.resolve(pc, ac, roll_of("heavy", 10, 4, "4d6+10", 24), "none", "none")
	check(c.flag(ac, "dead"), "a grunt at 0 HP dies")
	eq(c.attack_check(pc, ac, "light", c.profile(pc).weapons[-1]).ok, false, "can't attack the dead")
	c.apply_damage(pc, 55)
	check(c.flag(pc, "downed") and c.flag(pc, "prone") and int(pc.downed_count) == 1, "PC at -5 is downed and prone")
	var re := c.reactions_for(pc)
	check(re[1].ok == false and re[2].ok == false, "downed characters can't Dodge or Block")
	var v := c.preview(ac, pc, roll_of("light", 2, 2, "2d4+3", 5), "none", "none")
	check(v.hit and v.damage == 5, "attacks on the downed: sure hit, full pierce")
	c.apply_damage(pc, 45)
	check(c.flag(pc, "mortal"), "at -50 (negative max HP) mortally wounded")
	c.heal(pc, 60)
	check(not c.flag(pc, "mortal") and not c.flag(pc, "downed") and c.flag(pc, "prone"), "healing above 0: no longer downed, still prone")


func test_combat_monster_kinds() -> void:
	var p := Combat.monster_profile({"type": "Heroic Beast", "hp": "40"})
	check(p.rank == "heroic" and not p.humanoid, "heroic beast profile")
	var h := Combat.monster_profile({"type": "Heroic Humanoid"})
	check(h.rank == "heroic" and h.humanoid, "heroic humanoid profile")


func test_combat_opportunity_attacks() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	c.start()
	eq(c.opportunity_attackers(pc, Vector2i(2, 2), Vector2i(1, 2)), [int(c.state.tokens[1].id)], "stepping away provokes")
	eq(c.opportunity_attackers(pc, Vector2i(2, 2), Vector2i(2, 3)), [], "staying adjacent (diagonal) doesn't")
	pc.disengage = true
	eq(c.opportunity_attackers(pc, Vector2i(2, 2), Vector2i(1, 2)), [], "Disengage stops it")


func test_combat_cover() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	ac.cell = [8, 2]
	eq(c.cover_between(pc, ac), "none", "open ground")
	c.state.map.set_terrain(Vector2i(7, 2), BattleMap.T.LOW_COVER)
	eq(c.cover_between(pc, ac), "low", "crate next to the target: low cover")
	ac.hunker = true
	eq(c.cover_between(pc, ac), "high", "Hunker Down: low counts as high")
	ac.erase("hunker")
	c.state.map.set_terrain(Vector2i(7, 2), BattleMap.T.FLOOR)
	c.state.map.set_terrain(Vector2i(3, 2), BattleMap.T.LOW_COVER)
	eq(c.cover_between(pc, ac), "none", "the attacker's own cover doesn't count (peeking)")
	c.state.map.set_terrain(Vector2i(5, 2), BattleMap.T.WALL)
	eq(c.cover_between(pc, ac), "full", "a wall in between: no line of sight")
	c.start()
	make_current(c, pc)
	var bow := {"name": "Bow", "ranged": true, "range": 240, "reach": 5, "reach_min": 5, "two_handed": true}
	eq(c.attack_check(pc, ac, "light", bow).ok, false, "can't shoot through a wall")
	c.state.map.set_terrain(Vector2i(5, 2), BattleMap.T.FLOOR)
	eq(c.attack_check(pc, ac, "light", bow).ok, true, "bow at 30 ft")
	eq(c.attack_check(pc, ac, "light", c.profile(pc).weapons[-1]).ok, false, "unarmed can't reach 30 ft")
	eq(c.attack_check(pc, ac, "thrown_light", bow).ok, false, "thrown only 15 ft")


func test_combat_actions_and_movement() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	make_current(c, pc)
	eq(c.move_budget(pc), 80, "4 AP x 20 ft")
	eq(c.pay_move(pc, 25), 2, "25 ft = 2 Move actions")
	eq(c.move_budget(pc), 40, "2 AP left = 40 ft")
	pc.prone = true
	eq([c.move_budget(pc), c.move_budget(pc, "crawl")], [0, 5], "prone: no Move, Crawl 5 ft")
	check(c.do_action(pc, "stand").ok and not c.flag(pc, "prone") and int(pc.ap) == 1, "Stand: 1 AP")
	pc.ap = 4
	check(c.do_action(pc, "defend").ok and c.flag(pc, "defend") and int(pc.ap) == 1, "Defend: 3 AP")
	eq(c.reactions_for(pc)[1].rp, 0, "Defend: next Dodge costs 0 RP")
	make_current(c, ac)
	c.resolve(ac, pc, roll_of("light", 5, 2, "2d4+3", 6), "dodge", "none")
	check(int(pc.rp) == 6 and not c.flag(pc, "defend"), "the free Dodge used Defend, not RP")
	c.resolve(ac, pc, roll_of("opp_light", 5, 2, "2d4+3", 6), "block", "none")
	eq(int(pc.rp), 5, "a normal Block costs 1 RP")
	make_current(c, pc)
	var r := c.push(pc, ac, false)
	check(r.ok and r.moved and TableState.cell_of(ac) == Vector2i(4, 2), "Push moves the target 5 ft away")
	make_current(c, pc)
	ac.cell = [3, 2]
	ac.rp = 1
	r = c.push(pc, ac, true)
	check(r.ok and not r.moved and int(ac.rp) == 0, "the target can spend 1 RP to resist a Push")
	eq(c.do_action(pc, "hunker").ok, false, "Hunker Down needs low cover next to you")


func test_combat_conclusion_and_save() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	c.start()
	c.apply_damage(pc, 52)
	var copy := TableState.from_dict(JSON.parse_string(JSON.stringify(c.state.to_dict())))
	eq(copy.combat.order, c.state.combat.order, "combat order survives save / load")
	check(bool(copy.token(int(pc.id)).downed) and int(copy.token(int(pc.id)).hp) == -2, "downed state survives save / load")
	c.begin_conclusion()
	eq(c.current_id(), -1, "no turns during the conclusion")
	eq(c.can_conclude(pc), false, "downed characters can't take conclusion actions")
	c.finish_conclusion()
	check(int(pc.hp) == 1 and not c.flag(pc, "downed"), "downed -> 1 HP at the end")
	eq((pc.injuries as Array).size(), 1, "one injury roll for being downed")
	check(Combat.INJURIES.has(pc.injuries[0]), "injury from the table")
	check(c.state.combat.is_empty() and not pc.has("ap"), "fight state cleared")


# ================================================================ abilities and keywords (step 6)

func ab_id(rd: RulesData, true_id: String) -> String:
	return str(rd.find("abilities", "trueAbilityId", true_id).get("indexId", ""))


## The combat setup with the Hero knowing some tier-1 abilities.
func ability_setup(ids: Array) -> Abilities:
	var c := combat_setup()
	var ch: Character = c.characters.values()[0]
	ch.abilities = ids.map(func(i): return ab_id(c.rd, i))
	return Abilities.new(c)


func card_of(a: Abilities, t: Dictionary, true_id: String) -> Dictionary:
	for cd in a.list_for(t):
		if cd.id == true_id:
			return cd
	return {}


func test_ability_cards() -> void:
	var rd := RulesData.open()
	var mm := Abilities.card(rd.find("abilities", "trueAbilityId", "magic-missile"))
	eq([mm.mana, mm.ap, mm.range_ft, mm.kind], [1, 1, 60, "action"], "Magic Missile: 1 mana, 1 AP, 60 ft")
	check(mm.keywords.has("Lock On") and mm.keywords.has("Rapid"), "Magic Missile keywords")
	var vd := Abilities.card(rd.find("abilities", "trueAbilityId", "vital-drive"))
	check(vd.x_mana and vd.ap == 0 and vd.has_ap, "Vital Drive: X mana, 0 AP")
	eq(Abilities.card(rd.find("abilities", "trueAbilityId", "angel-s-embrace")).kind, "reaction", "Angel's Embrace is a reaction")
	eq(Abilities.card(rd.find("abilities", "trueAbilityId", "light-s-care")).kind, "conclusion", "Light's Care: Encounter Conclusion")
	eq(Abilities.card(rd.find("abilities", "trueAbilityId", "repair-armor")).kind, "interlude", "Repair Armor: interlude")
	eq(Abilities.card(rd.find("abilities", "trueAbilityId", "rider---mount-as-one")).kind, "passive", "Rider & Mount As One: passive")
	eq(Abilities.range_ft("Melee Weapon Range"), Abilities.R_WEAPON_MELEE, "melee weapon range code")
	eq(Abilities.range_ft("5ft radius centered on self"), 0, "radius on self = self")
	eq(Abilities.parse_upkeep("Upkeep: 1 AP, 2 Mana. When you pay"), {"ap": 1, "mana": 2}, "upkeep 1 AP, 2 Mana")
	eq(Abilities.parse_upkeep("unless you pay Upkeep (1 Mana)."), {"mana": 1}, "upkeep (1 Mana)")
	# every hand-written effect points at a real ability
	var missing := []
	for k in Abilities.effects_table():
		var kk := str(k).trim_prefix("m:")
		if not k.begins_with("_") and rd.find("abilities", "trueAbilityId", kk).is_empty() and rd.find("key_abilities", "trueAbilityId", kk).is_empty() and rd.find("monster_actions", "monsterActiveActionsId", kk).is_empty():
			missing.append(k)
	eq(missing, [], "ability_effects.json ids all exist in the rules (class abilities and monster actions)")
	# monsters get their actions as cards
	var c := combat_setup()
	var a := Abilities.new(c)
	var mon := a.list_for(c.state.tokens[1])
	check(not mon.is_empty(), "the Acolyte has action / ability cards (%d)" % mon.size())


func test_ability_costs_and_limits() -> void:
	var a := ability_setup(["magic-missile", "arcane-blast", "mana-razor", "imaginary-weapon", "vital-drive", "leg-sweep"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	c.start()
	make_current(c, pc)
	pc.mana = 11
	var ab := card_of(a, pc, "arcane-blast")
	eq(a.check(pc, ab).mana, 2, "Circuit: first use 1 mana cheaper (3 -> 2)")
	a.pay(pc, ab)
	eq([int(pc.mana), int(pc.ap)], [9, 3], "paid 2 mana, 1 AP")
	eq(a.check(pc, ab).ok, false, "once per round without Rapid")
	var mm := card_of(a, pc, "magic-missile")
	a.pay(pc, mm)
	check(a.check(pc, mm).ok, "Rapid: Magic Missile again")
	pc.ap = 4
	var mr := card_of(a, pc, "mana-razor")
	var iw := card_of(a, pc, "imaginary-weapon")
	eq(a.check(pc, mr).ap, 0, "Mana Razor 0 AP")
	a.pay(pc, mr)
	eq(a.check(pc, iw).ap, 1, "Quick: the second Quick ability costs +1 AP")
	var vd := card_of(a, pc, "vital-drive")
	eq(a.check(pc, vd).ok, false, "X cost needs an X")
	eq(a.check(pc, vd, {"x": 3}).mana, 3, "X = 3 mana")
	pc.prone = true
	eq(a.check(pc, card_of(a, pc, "leg-sweep")).ap, 3, "prone: attacks without the Prone keyword +1 AP")
	pc.erase("prone")
	make_current(c, c.state.tokens[1])
	eq(a.check(pc, mm).ok, false, "actions only on your own turn")
	make_current(c, pc)
	pc.downed = true
	eq(a.check(pc, mm).ok, false, "downed: only Downed abilities")


func test_ability_effects() -> void:
	var a := ability_setup(["cure-touch", "crippling-attack", "slam", "vampire-bite", "steel-aura", "guided-aim"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	eq(a.eval_expr("11+power*2", pc).value, 21, "11 + Power x 2 with Power 5")
	eq(a.eval_expr("focus*x", pc, {"x": 3}).value, 12, "Focus x X")
	var r := a.eval_expr("2d6+focus", pc)
	check(int(r.value) >= 6 and int(r.value) <= 16 and r.rolls.size() == 2, "dice in expressions")
	c.start()
	make_current(c, pc)
	pc.hp = 20
	a.apply_effects(pc, pc, a.spec(card_of(a, pc, "cure-touch")).effects)
	eq(int(pc.hp), 41, "Cure Touch heals 21")
	a.apply_effects(pc, ac, a.spec(card_of(a, pc, "crippling-attack")).on_damage)
	check(c.has_cond(ac, "slow") and c.speed_of(ac) == 10, "Slow halves speed")
	c.end_turn()   # the acolyte's turn starts
	check(c.has_cond(ac, "slow"), "Slow lasts through the target's next turn")
	c.end_turn()
	check(not c.has_cond(ac, "slow"), "...and ends when that turn ends")
	make_current(c, pc)
	a.apply_effects(pc, ac, [{"push": 5}])
	eq(TableState.cell_of(ac), Vector2i(4, 2), "Slam knocks back 5 ft")
	ac.mana = 2
	pc.mana = 0
	a.apply_effects(pc, ac, [{"drain_mana": 1}])
	check(int(ac.mana) == 1 and int(pc.mana) == 1, "Vampire Bite drains 1 mana")
	pc.hp = 10
	a.apply_effects(pc, ac, [{"heal_self": "5"}])
	eq(int(pc.hp), 15, "heal_self heals the user (Blood Drain)")
	var pc_hp := int(pc.hp)
	a.apply_effects(ac, pc, [{"grunt_ko": true}])
	check(int(pc.hp) == pc_hp and not pc.get("dead", false), "grunt_ko leaves heroes alone")
	var gr := {"id": 999, "name": "Grunt", "hp": 12, "max_hp": 12}
	gr.merge(ac)
	gr.hp = 12
	if c.profile(gr).rank == "grunt":
		a.apply_effects(pc, gr, [{"grunt_ko": true}])
		check(int(gr.hp) <= 0 and gr.get("dead", false), "Knockout Punch drops a grunt")
	ac.temp_hp = 0
	c.add_condition(ac, "regrowth", 5)
	a.apply_effects(pc, ac, a.spec({"id": "full-bloom"}).effects)
	check(not c.has_cond(ac, "regrowth"), "Full Bloom consumes Regrowth")
	# every effect list in the table runs without a script error, and every expression evaluates
	var ran := 0
	var bad: Array[String] = []
	for id in a.effects_table():
		if not (a.effects_table()[id] is Dictionary):
			continue
		var sp: Dictionary = a.effects_table()[id]
		for key in ["effects", "self", "on_hit", "on_damage"]:
			if sp.has(key):
				var u := pc.duplicate(true)
				var tg := ac.duplicate(true)
				a.apply_effects(u, tg, sp[key], {"x": 1, "damage": 6})
				ran += 1
		if sp.has("save") and sp.save.has("on_fail"):
			a.apply_effects(pc.duplicate(true), ac.duplicate(true), sp.save.on_fail, {"x": 1, "damage": 6})
			ran += 1
		if sp.has("move") and not str(sp.move.get("feet", "0")).is_valid_int():
			var mv := a.eval_expr(str(sp.move.feet), pc, {"x": 1})
			if int(mv.value) <= 0:
				bad.append(str(id))
	check(ran > 150 and bad.is_empty(), "every effect list runs (%d), move expressions valid %s" % [ran, str(bad)])
	a.apply_effects(pc, pc, a.spec(card_of(a, pc, "steel-aura")).self)
	eq(c.guard_of(pc), 8, "Steel Aura: Guard 5 + 3")
	eq(c.reactions_for(pc)[1].ok, false, "Steel Aura: no Dodge")
	a.apply_effects(pc, pc, a.spec(card_of(a, pc, "guided-aim")).self, {"x": 2})
	var roll := c.roll_attack(pc, "precise", {"reach": 5})
	eq(int(roll.acc_bonus), 8 + 4, "Guided Aim 2 doubled on a Precise attack (+8 base)")
	check(not c.has_cond(pc, "aim"), "aim used up")


func test_conditions_rules() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	c.add_condition(ac, "stagger", 3)
	c.add_condition(ac, "sunder", 2)
	eq([c.evasion_of(ac), c.dodge_of(ac), c.guard_of(ac), c.block_of(ac)], [4, 17, 3, 14], "Stagger 3 / Sunder 2")
	c.remove_condition(ac, "stagger")
	c.add_condition(ac, "root")
	eq(c.dodge_of(ac), 15, "Root: Dodge = 13 + Agility 2")
	c.add_condition(ac, "expose", 1)
	var r := c.preview(pc, ac, roll_of("light", 19, 4, "2d4+5", 9), "none", "none")
	check(r.crit, "Expose 1: a 19 crits")
	c.add_condition(ac, "illumination", 4)
	r = c.preview(pc, ac, roll_of("light", 1, 0, "2d4+5", 9), "dodge", "none")
	eq(int(r.accuracy), 5, "Illumination +4 accuracy")
	c.resolve(pc, ac, roll_of("light", 1, 0, "2d4+5", 9), "none", "none")
	check(not c.has_cond(ac, "illumination"), "Illumination is used up even on a miss")
	var tr := roll_of("heavy", 5, 4, "4d6+10", 20)
	tr.trick = true
	eq(c.reactions_for(pc, tr)[1].rp, 2, "Trick Attack: reacting costs 2 RP")
	var lo := roll_of("precise", 10, 8, "2d4+5", 8)
	lo.lock_on = true
	c.remove_condition(ac, "root")
	eq(c.preview(pc, ac, lo, "dodge", "none").evasion, 7, "Lock On ignores the Dodge bonus")
	var bc := roll_of("heavy", 10, 4, "4d6+10", 24)
	bc.block_crush = true
	eq(c.preview(pc, ac, bc, "block", "none").guard, 3, "Block Crush ignores Block's Guard")
	# burning at the end of the turn, stun
	make_current(c, ac)
	c.add_condition(ac, "burning", 3)
	var hp := int(ac.hp)
	c.end_turn()
	eq(int(ac.hp), hp - 3, "Burning 3 at the end of its turn")
	c.add_condition(pc, "stun", 0, c.until_end_of_next(int(pc.id)))
	eq([int(pc.ap), c.rp_now(pc)], [0, 0], "Stun: 0 AP and RP")
	# barrier and shields
	c.remove_condition(ac, "sunder")
	c.add_condition(ac, "barrier", 10)
	var b := c.resolve(pc, ac, roll_of("heavy", 15, 4, "4d6+10", 24), "none", "none")
	check(int(b.absorbed) == 10 and int(b.damage) == 14 and not c.has_cond(ac, "barrier"), "Barrier absorbs 10, the rest goes through")
	eq(c.preview(pc, ac, roll_of("heavy", 15, 4, "4d6+10", 24), "none", "none", {"shield": 9}).damage, 10, "a shield blocks 9 after Guard (19 -> 10)")
	eq(c.preview(pc, ac, roll_of("heavy", 15, 4, "4d6+10", 24), "none", "none", {"auto_miss": true}).hit, false, "Cloak of Bats: auto miss")


func test_songs_and_upkeep() -> void:
	var a := ability_setup(["one-beat--one-heart", "stay-here-with-me-"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ally := c.state.add_token({"name": "Ally", "kind": "npc", "side": "party", "cell": [2, 4], "hp": 30, "max_hp": 30})
	c.start()
	make_current(c, pc)
	var song := card_of(a, pc, "one-beat--one-heart")
	a.pay(pc, song)
	a.start_effect(pc, song)
	eq(c.aura_bonus(ally, "accuracy"), 1, "One Beat, One Heart: +1 accuracy to allies in 30 ft")
	eq(c.aura_bonus(c.state.tokens[1], "accuracy"), 0, "not to enemies")
	var heal := card_of(a, pc, "stay-here-with-me-")
	a.start_effect(pc, heal)
	eq((pc.effects as Array).size(), 1, "one Song at a time: the new one replaces the old")
	eq(a.upkeep_due(pc).size(), 1, "the song needs upkeep")
	pc.ap = 4
	pc.mana = 5
	ally.hp = 10
	a.pay_upkeep(pc, a.upkeep_due(pc)[0])
	check(int(pc.ap) == 3 and int(pc.mana) == 3 and int(ally.hp) == 18, "upkeep paid: 1 AP, 2 mana, allies heal 8")
	c.apply_damage(pc, 80)
	eq((pc.get("effects", []) as Array).size(), 0, "downed: upkeep effects end")


func test_encounter_start_phase() -> void:
	var a := ability_setup(["pie-toss", "magic-missile"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	c.start([], -1, true)
	eq(c.phase(), "start", "Encounter Start phase first")
	eq(c.current_id(), -1, "no turns yet")
	var pie := card_of(a, pc, "pie-toss")
	check(a.check(pc, pie).ok and a.check(pc, pie).ap == 0, "Pie Toss as Encounter Start, no AP")
	eq(a.check(pc, card_of(a, pc, "magic-missile")).ok, false, "normal abilities wait for the turns")
	a.pay(pc, pie)
	eq(a.check(pc, pie).ok, false, "one Encounter Start ability each")
	c.begin_turns()
	check(c.phase() == "turns" and c.current_id() >= 0, "round 1 begins")


func test_combat_actions_rulebook() -> void:
	# falling
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	c.begin_turns()
	var hp0 := int(pc.hp)
	c.fall_damage(pc, 30)
	check(int(pc.hp) < hp0 and int(pc.hp) >= hp0 - 18 and bool(pc.get("prone", false)), "falling 30 ft: 3d6 true damage and prone")
	pc.erase("prone")
	eq(c.fall_damage(pc, 30, true).size(), 0, "jumping down 30 ft on purpose: no damage")
	hp0 = int(pc.hp)
	c.fall_damage(pc, 20)
	check(int(pc.hp) < hp0 and not bool(pc.get("prone", false)), "falling 20 ft: damage, no prone")
	# knockback into a wall: fall damage for the distance it couldn't move
	var a := Abilities.new(c)
	make_current(c, pc)
	ac.cell = [11, 2]
	pc.cell = [10, 2]
	var hpa := int(ac.hp)
	var kl := a._knockback(pc, ac, 20)
	check(int(ac.hp) < hpa and "\n".join(kl).contains("fall damage"), "knocked into the map edge: fall damage")
	# hide / search / overwatch
	c = combat_setup()
	pc = c.state.tokens[0]
	ac = c.state.tokens[1]
	c.start()
	c.begin_turns()
	make_current(c, pc)
	eq(c.can_hide(pc).ok, false, "can't hide without cover from the enemy")
	ac.cell = [6, 2]
	c.state.map.set_terrain(Vector2i(4, 2), BattleMap.T.WALL)
	check(c.can_hide(pc).ok, "behind a wall it can hide")
	pc.attacked_recently = true
	eq(c.can_hide(pc).ok, false, "can't hide after being attacked since its last turn")
	pc.erase("attacked_recently")
	c.add_condition(pc, "hiding")
	check(c.is_hidden_from(pc, ac) and not c.attack_check(ac, pc, "light", {"reach": 60, "reach_min": 0}).ok, "hidden: enemies can't target it")
	c.search(ac)
	check(not c.has_cond(pc, "hiding"), "Search reveals it within range")
	c.add_condition(pc, "hiding")
	ac.overwatch = [-1, 0]
	check(c.watches(ac, TableState.cell_of(pc)), "Overwatch cone covers the square in front")
	c.check_overwatch(pc)
	check(not c.has_cond(pc, "hiding"), "a hidden mover in the cone is spotted")
	ac.erase("overwatch")
	c.add_condition(pc, "hiding")
	check(c.attacks_from_stealth(pc, true), "attacking from hiding = Trick Attack")
	c.after_move(pc, "move")
	check(not c.has_cond(pc, "hiding"), "a normal move ends hiding")
	# grapple
	c = combat_setup()
	pc = c.state.tokens[0]
	ac = c.state.tokens[1]
	c.start()
	c.begin_turns()
	make_current(c, pc)
	pc.ap = 4
	var g := c.do_target_action(pc, ac, "grapple")
	check(g.ok and ac.has("grappled_by") and c.has_cond(ac, "root") and c.has_cond(pc, "root"), "Grapple (4 AP): both rooted")
	eq(c.attack_check(ac, pc, "light", {"reach": 5, "reach_min": 0}).why, "grappled: can't attack", "the grappled target can't attack")
	eq(int(c.grapple_redirect(ac).id), int(pc.id), "attacks on the grappled target hit the grappler")
	ac.rp = 1
	var e1 := c.escape_grapple(ac, true)
	check(e1.ok and ac.has("grappled_by"), "one escape attempt adds its Power")
	c.conds(ac).grappled.value = 7
	ac.rp = 1
	c.escape_grapple(ac, true)
	check(not ac.has("grappled_by") and not pc.has("grappling") and not c.has_cond(ac, "root"), "escape power 8: free")
	# grab ally + drag
	c = combat_setup()
	pc = c.state.tokens[0]
	var al := c.state.add_token({"name": "Friend", "kind": "pc", "side": "party", "cell": [1, 2], "hp": -3, "max_hp": 30, "speed": 20, "downed": true, "prone": true})
	c.start()
	c.begin_turns()
	al.downed = true
	al.prone = true
	make_current(c, pc)
	var sp0 := c.speed_of(pc)
	var gr := c.do_target_action(pc, al, "grab_ally")
	check(gr.ok and c.speed_of(pc) == sp0 / 2, "Grab Ally: half speed %s %d %d" % [gr.get("why", ""), sp0, c.speed_of(pc)])
	var from := TableState.cell_of(pc)
	pc.cell = [2, 5]
	c.drag_ally(pc, from)
	check(c.distance_ft(pc, al) <= 5, "the held ally comes along")
	# prepare + interrupt
	c = combat_setup()
	pc = c.state.tokens[0]
	ac = c.state.tokens[1]
	c.start()
	c.begin_turns()
	make_current(c, pc)
	var pr := c.prepare(pc, 2, "attack whoever opens the door")
	check(pr.ok and pc.has("prepared") and c.current_id() != int(pc.id), "Prepare spends the AP and ends the turn")
	c.trigger_prepared(pc)
	check(c.current_id() == int(pc.id) and int(pc.ap) == 2, "the trigger lets it act out of turn with the prepared AP")
	c.end_turn()
	check(c.current_id() != int(pc.id) and int(pc.ap) == 0, "ending it returns to the turn order")
	# delay
	c = combat_setup()
	pc = c.state.tokens[0]
	ac = c.state.tokens[1]
	c.start([], -1, true)
	pc.initiative = 5
	ac.initiative = 3
	c.state.combat.order = [int(pc.id), int(ac.id)]
	c.delay(pc, 1)
	eq(c.state.combat.order, [int(ac.id), int(pc.id)], "Delay: lower initiative moves it later in the order")
	# aurasense (0 AP, on its turn)
	c.begin_turns()
	make_current(c, ac)
	var au := c.do_target_action(ac, pc, "aurasense")
	check("\n".join(au.lines).contains("Heroic"), "Aurasense tells a heroic unit")


func test_damage_types() -> void:
	eq(DamageTypes.of_text("You hurl a Fireball, making a Light Attack that deals Fire Damage against all units."), "fire", "type from an ability's text")
	eq(DamageTypes.of_text("dealing Holy(Light) damage"), "holy", "Holy(Light) is Holy")
	eq(DamageTypes.main_of("Earth(Acid)"), "earth", "a subtype belongs to its main type")
	var em := DamageTypes.mods_from_text("You take half damage from Earth and Lightning attacks or damage, but you take 50% more from Wind type attacks and damage. You also take half damage from physical attacks")
	eq([em.get("earth"), em.get("lightning"), em.get("wind"), em.get("physical")], [0.5, 0.5, 1.5, 0.5], "Earth Type II parsed from its text")
	eq(DamageTypes.mods_from_text("You take double damage from Holy damage.").get("holy"), 2.0, "double damage (weakness)")
	var rd := RulesData.open()
	var fs := DamageTypes.monster_info(rd, "fire-slime")
	check(float(fs.mods.get("fire", 1.0)) == 0.5 and float(fs.mods.get("water", 1.0)) == 1.5 and int(fs.dr.get("physical", 0)) == 10, "Fire Slime: Fire II and Slime Type 10 DR vs physical")
	check((DamageTypes.monster_info(rd, "ghoul").pierce as Array).has("holy"), "Ghoul: Holy damage is Full Pierce")
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	c.add_condition(ac, "fire_type")
	eq(c.type_mult(ac, "fire"), 0.5, "Flame Infusion: half Fire damage")
	eq(c.type_mult(ac, "water"), 1.5, "...and 50% more from Water")
	c.add_condition(ac, "burning", 4)
	check(not c.has_cond(ac, "burning"), "Fire II is immune to Burning")
	c.add_condition(ac, "gloom")
	check(c.has_cond(ac, "gloom") and not c.has_cond(ac, "fire_type"), "only one type at a time")
	var r := roll_of("light", 15, 0, "10", 20)
	r.dtype = "holy"
	var pv := c.preview(pc, ac, r, "none", "none")
	var r2 := roll_of("light", 15, 0, "10", 20)
	r2.dtype = "physical"
	var pv2 := c.preview(pc, ac, r2, "none", "none")
	eq(int(pv.damage), int(floor(int(pv2.damage) * 1.5)), "Dark II takes 50% more Holy damage in an attack")
	var a := ability_setup(["fireball", "magic-missile"])
	var p2: Dictionary = a.c.state.tokens[0]
	eq(a.damage_type(card_of(a, p2, "fireball")), "fire", "Fireball deals Fire damage")
	eq(a.damage_type(card_of(a, p2, "magic-missile")), "arcane", "Magic Missile deals Arcane damage")
	var sword := Combat.weapon_info(rd.find("items", "name", "Light Sword (One-Handed)"))
	eq(str(sword.dtype), "physical", "weapons deal Physical damage")


func test_area_templates() -> void:
	var a := ability_setup(["fireball", "crowd-control", "incendiary-ray", "eclipse-breaker"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	var fb := a.area_of(card_of(a, pc, "fireball"))
	eq([fb.shape, fb.size, fb.who], ["square", 15, "all"], "Fireball: a 15x15 ft area, everyone in it")
	eq(a.area_cells(pc, fb, Vector2i(6, 4)).size(), 9, "a 15x15 area is 3x3 squares")
	var cc := a.area_of(card_of(a, pc, "crowd-control"))
	eq([cc.shape, cc.angle, cc.length, cc.who], ["cone", 60, 30, "enemies"], "Crowd Control: a 60 degree cone up to its 30 ft range, enemies only")
	var ir := a.area_of(card_of(a, pc, "incendiary-ray"))
	eq([ir.shape, ir.width, ir.length], ["line", 10, 40], "Incendiary Ray: a 10 ft wide line up to 40 ft")
	var eb := a.area_of(card_of(a, pc, "eclipse-breaker"))
	eq([eb.shape, eb.width, eb.length], ["line", 15, 15], "Eclipse Breaker: a 15x15 ft line")
	# hits: pc at (2,2), acolyte at (3,2)
	var hits := a.area_hits(pc, card_of(a, pc, "fireball"), fb, Vector2i(3, 2))
	check(hits.size() == 1 and int(hits[0].id) == int(ac.id), "the area picks the token inside it (not the caster)")
	var cone_hits := a.area_hits(pc, card_of(a, pc, "crowd-control"), cc, Vector2i(6, 2))
	check(cone_hits.size() == 1, "a cone toward the enemy hits it")
	eq(a.area_hits(pc, card_of(a, pc, "crowd-control"), cc, Vector2i(0, 2)).size(), 0, "a cone the other way misses it")


func test_facility_effects() -> void:
	var rd := RulesData.open()
	var root := ProjectSettings.globalize_path("res://saves/test-campaigns")
	DirAccess.make_dir_recursive_absolute(root)
	var c := Campaign.create("Facility Test", root)
	var b := CharacterBuilder.new(rd)
	var sheet := b.build().to_dict()
	sheet.creation = b.to_dict()
	sheet.name = "Rhea"
	var h := Housing.new_house("1", "Home", "k:Rhea", "Rhea", "Middle of Nowhere", "Medium")
	h.finished = true
	(h.facilities as Array).append({"name": "Appraiser's Workshop", "level": 2, "building": false, "need": {}, "done": {}})
	(h.facilities as Array).append({"name": "Dojo", "level": 1, "building": false, "need": {}, "done": {}})
	c.houses = [h]
	var dice := Dice.new(3)
	Interlude.start(c, 3, [{"key": "k:Rhea", "name": "Rhea"}])
	var r := Interlude.resolve(rd, c, "k:Rhea", "appraise", sheet, {"items": "a ring"}, dice, "approve")
	var req: Dictionary = (c.interlude.requests as Array).back()
	check(str(req.roll).contains("+ 20 workshop"), "Appraiser's Workshop level 2: +20 to Appraise (%s)" % req.roll)
	check(Interlude.can(c, "k:Rhea", "appraise_ws", sheet, rd).ok, "the workshop's errand: appraise one item")
	sheet.mastered = ["fighter"] if not sheet.has("mastered") else sheet.mastered
	var m := Interlude.resolve(rd, c, "k:Rhea", "mentor", sheet, {"student": "Ana, Bo, Cy"}, dice, "auto")
	check(str(m.text).contains("Ana, Bo") and str(m.text).contains("only 2 at once"), "Dojo level 1: one extra student (%s)" % m.text)
	eq(m.get("students", []), ["Ana", "Bo"], "resolve hands back the students the Dojo allows")
	# party students each spend an errand point and gain the IP that unlocks the class
	Interlude.start(c, 2, [{"key": "k:Rhea", "name": "Rhea"}, {"key": "k:Ana", "name": "Ana"}])
	var ana := CharacterBuilder.new(rd).build().to_dict()
	ana.name = "Ana"
	var aip := int(ana.get("ip", 0))
	var tr := Interlude.teach(rd, c, "k:Ana", ana)
	check(bool(tr.ok), "a party student learns from the mentor (%s)" % tr.why)
	eq(int(tr.sheet.get("ip", 0)) - aip, 1, "the student gains 1 IP to unlock the class")
	eq(int(c.interlude.chars["k:Ana"].ep), 1, "the student spent an errand point")
	Interlude.teach(rd, c, "k:Ana", tr.sheet)
	check(not bool(Interlude.teach(rd, c, "k:Ana", tr.sheet).ok), "a student with no errand points left can't learn")
	check(not bool(Interlude.teach(rd, c, "k:Bo", ana).ok), "someone not in the interlude can't learn this way")
	# the workshop's errand needs an errand point
	c.interlude.chars["k:Rhea"].ep = 0
	check(not Interlude.can(c, "k:Rhea", "appraise_ws", sheet, rd).ok, "the workshop's errand needs an errand point")
	# no Dojo: one student only
	h.facilities = []
	Interlude.start(c, 2, [{"key": "k:Rhea", "name": "Rhea"}])
	var m2 := Interlude.resolve(rd, c, "k:Rhea", "mentor", sheet, {"student": "Ana, Bo"}, dice, "auto")
	eq(m2.get("students", []), ["Ana"], "without a Dojo, one student at a time")


func test_language_later() -> void:
	# learning a language later: the Language Training breakthrough (100 EXP) in level-up mode
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	var sheet := b.build().to_dict()
	sheet.creation = b.to_dict()
	var nb := CharacterBuilder.from_dict(sheet.creation, rd)
	nb.awards.exp = 500
	sheet.creation = nb.to_dict()
	nb = CharacterBuilder.from_dict(sheet.creation, rd)
	var lt := rd.find("breakthroughs", "name", "Language Training")
	nb.breakthroughs.append(str(lt.breakthroughId))
	nb.bt_choice(nb.breakthroughs.size() - 1)
	nb.bt_choices[nb.breakthroughs.size() - 1] = {"language": "Old Westrian"}
	var r: Dictionary = LevelUp.apply(rd, sheet, nb.to_dict(), false)
	check(r.ok and (Character.from_dict(r.sheet).languages as Array).has("Old Westrian"), "a language learned later (Language Training) is on the sheet: %s" % str(r.get("why", "")))


func test_weapon_attachments() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	var ch: Character = c.characters[int(pc.id)]
	var mel := ""
	for w in c.profile(pc).weapons:
		if not w.ranged and str(w.name) != "Unarmed":
			mel = str(w.name)
	if mel == "":
		ch.items["light-sword--one-handed-"] = 1
		mel = "Light Sword (One-Handed)"
	ch.items["blaster-weapon"] = 1
	ch.attachments = {mel: {"item": "blaster-weapon", "element": "fire"}}
	c.start()
	make_current(c, pc)
	var acts := c.attachment_actions(pc)
	check(acts.any(func(a): return a.id == "blaster"), "a Blaster on the sword offers Blaster mode")
	c.use_attachment(pc, "blaster", mel)
	var bw: Array = c.profile(pc).weapons.filter(func(w): return str(w.name).begins_with(mel))
	check(not bw.is_empty() and bw[0].ranged and int(bw[0].range) == 80 and str(bw[0].dtype) == "fire", "Blaster mode: an 80 ft ranged Fire weapon (1 AP)")
	ch.attachments = {mel: {"item": "buster-weapon"}}
	pc.ap = 4
	var w0: Dictionary = c.profile(pc).weapons.filter(func(w): return str(w.name) == mel)[0]
	var plain := c.roll_attack(pc, "light", w0)
	c.use_attachment(pc, "buster", mel)
	var boosted := c.roll_attack(pc, "light", w0)
	eq(int(boosted.acc_bonus) - int(plain.acc_bonus), 3, "Buster: +3 accuracy on the melee attack")
	check(not c.has_cond(pc, "buster"), "and it's spent")
	var r := roll_of("light", 10, 0, "5", 5)
	r.ranged = true
	ac.flying = true
	var a0 := int(c.preview(pc, ac, r, "none", "none").accuracy)
	c.add_condition(pc, "anti_air", 4)
	eq(int(c.preview(pc, ac, r, "none", "none").accuracy) - a0, 4, "Anti-Air sight: +4 against a flying target")


func test_more_automation() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	make_current(c, pc)
	# a Dodge-with-bonus reaction: free Dodge, bonus added, Lock On removed when it says so
	var r := roll_of("light", 15, 5, "10", 10)
	r.lock_on = true
	var base := c.preview(ac, pc, r, "dodge", "none")
	var boosted := c.preview(ac, pc, r, "dodge", "none", {"dodge_bonus": 5, "no_lock_on": true})
	check(int(boosted.evasion) > int(base.evasion), "Dodge +5 and no Lock On (Aerial Loop / Predict)")
	pc.rp = 0
	var res := c.resolve(ac, pc, roll_of("light", 15, 5, "10", 10), "dodge", "none", {"free_reaction": "dodge", "dodge_bonus": 0})
	eq(str(res.reaction), "dodge", "the reaction ability pays for the Dodge (0 RP left, still dodges)")
	# typed shield: DR 100 Fire only stops Fire
	var rf := roll_of("light", 15, 5, "20", 20)
	rf.dtype = "fire"
	eq(int(c.preview(ac, pc, rf, "none", "none", {"shield": 100, "shield_type": "fire"}).damage), 0, "Consume Fire stops Fire damage")
	var rp := roll_of("light", 15, 5, "20", 20)
	rp.dtype = "physical"
	check(int(c.preview(ac, pc, rp, "none", "none", {"shield": 100, "shield_type": "fire"}).damage) > 0, "...but not Physical")
	# AP effect and next-attack damage
	var a := Abilities.new(c)
	pc.ap = 1
	a.apply_effects(pc, pc, [{"ap": "2"}])
	eq(int(pc.ap), 3, "Haste: +2 AP now")
	a.apply_effects(pc, pc, [{"next_damage": "3"}])
	var w := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	var r1 := c.roll_attack(pc, "light", w)
	check(int(r1.get("dmg_bonus", 0)) >= 3 and not c.has_cond(pc, "next_damage"), "the next attack gets +3 damage, once")
	# teleport: any free square within range you can see, through gaps but not past walls
	c.state.map.set_terrain(Vector2i(4, 4), BattleMap.T.WALL)
	var tr := c.state.teleport_reach(pc, 20)
	check(tr.has(Vector2i(6, 2)) and not tr.has(Vector2i(3, 2)) and not tr.has(Vector2i(7, 2)), "teleport: free squares within 20 ft (not occupied, not beyond range)")


func test_passive_abilities() -> void:
	var a0 := ability_setup([])
	var base: Dictionary = a0.c.profile(a0.c.state.tokens[0])
	var a := ability_setup(["stoneskin", "fast_runner", "loyalty", "headless", "demonblood-regeneration"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var p := c.profile(pc)
	eq([int(p.guard) - int(base.guard), int(p.block) - int(base.block), int(p.evasion) - int(base.evasion)], [1, 4, -2], "Stoneskin: +1 Guard, +4 Block, -2 Evasion")
	eq(c.speed_of(pc) - a0.c.speed_of(a0.c.state.tokens[0]), 5, "Fast Runner: +5 ft speed")
	var ally := c.state.add_token({"name": "Pal", "kind": "pc", "side": "party", "cell": [2, 3], "hp": 30, "max_hp": 30, "speed": 20})
	eq(int(c.profile(pc).guard) - int(p.guard), 1, "Loyalty: +1 Guard next to a heroic ally")
	ally.cell = [8, 6]
	check(c.has_flag(pc, "headless") and c.has_flag(pc, "demonblood"), "rule flags from passives")
	c.start()
	make_current(c, pc)
	pc.hp = -2
	pc.downed = true
	pc.ap = 4
	c.do_action(pc, "grit")
	eq(int(pc.hp), 4, "Demonblood Regeneration: Grit heals 6")
	pc.erase("downed")
	pc.hp = 40
	var r := roll_of("light", 20, 10, "2d4+3", 7)
	var pv := c.preview(c.state.tokens[1], pc, r, "none", "none")
	check(not bool(pv.crit), "Headless: a natural 20 isn't a critical hit against it")


func test_more_automation_2() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var a := Abilities.new(c)
	ac.cell = [8, 2]
	a.apply_effects(pc, ac, [{"pull": 120}])
	eq(c.distance_ft(pc, ac), 5, "Arcane Pull: pulled next to the caster")
	pc.rp = 0
	a.apply_effects(pc, pc, [{"rp": "1"}])
	eq(int(pc.rp), 1, "Refreshing Stream: +1 RP")
	c.add_condition(pc, "imbue_fire")
	var w := {"name": "Sword", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false, "dtype": "physical"}
	eq(str(c.roll_attack(pc, "light", w).dtype), "fire", "Flame Weapon: melee attacks deal Fire")


func test_more_automation_3() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var a := Abilities.new(c)
	ac.hp = 10
	a.apply_effects(pc, ac, [{"temp_hp": "t_missing"}])
	eq(int(ac.temp_hp), int(ac.max_hp) - 10, "Lifesaver: temporary HP = its missing HP")
	pc.temp_hp = 0
	a.apply_effects(pc, pc, [{"dmg": "6", "true": true}, {"temp_hp": "last_dmg*2"}])
	eq(int(pc.temp_hp), 12, "Dark Barrier: double the damage taken as temporary HP")
	var i0 := int(pc.initiative)
	a.apply_effects(pc, pc, [{"initiative": "4"}])
	eq(int(pc.initiative), i0 + 4, "Accelerando: +4 initiative")
	eq(int((c.state.combat.order as Array)[0]), int(pc.id), "and it moves up the order")


func test_escape_battle() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	pc.cell = [0, 4]
	ac.cell = [8, 4]
	c.start()
	make_current(c, pc)
	c._begin_turn(pc)
	check(c.can_flee(pc).ok, "on the map edge at the start of the turn: it may escape")
	var r := c.flee(pc)
	check(r.ok and pc.get("escaped", false) and not (c.state.combat.order as Array).has(int(pc.id)), "escaping spends all AP and leaves the turn order")
	check(not c.can_conclude(pc), "no Encounter Conclusion action after escaping")
	var c2 := combat_setup()
	var p2: Dictionary = c2.state.tokens[0]
	c2.start()
	make_current(c2, p2)
	c2._begin_turn(p2)
	eq(c2.can_flee(p2).ok, false, "not from the middle of the map")


func test_more_automation_4() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	var guard := c.state.add_token({"name": "Guard", "kind": "monster", "side": "party", "cell": [2, 3], "hp": 40, "max_hp": 40, "speed": 20, "monster": "acolyte"})
	c.start()
	var r := roll_of("light", 15, 5, "8", 8)
	var hp_pc := int(pc.hp)
	var hp_g := int(guard.hp)
	var res := c.resolve(ac, pc, r, "none", "none", {"redirect_to": int(guard.id)})
	check(int(pc.hp) == hp_pc and int(guard.hp) < hp_g, "a guard's redirect: the attack hits the guard instead")
	check("
".join(res.lines).contains("steps in"), "and the log says so")
	var a := Abilities.new(c)
	c.add_condition(pc, "sanctify", 4)
	pc.hp = 20
	a.apply_effects(pc, pc, [{"heal": "c_sanctify"}, {"remove": "sanctify"}])
	check(int(pc.hp) == 24 and not c.has_cond(pc, "sanctify"), "Call to Grace heals by the Sanctify stacks")
	c.add_condition(pc, "fear")
	c.add_condition(pc, "burning", 5)
	eq(c.harmful_conds(pc, "mind"), ["fear"], "cleanse: Paragon of Virtue only sees non-physical effects")
	c.add_condition(pc, "next_max")
	var w := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	var rr := c.roll_attack(pc, "light", w)
	eq(int(rr.damage) - int(rr.get("dmg_bonus", 0)), Dice.max_expr(str(rr.expr)), "Forged Knowledge II: maximised weapon dice")


func test_zones() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	# a placed zone (Ixith Swarm): damage to whoever ends a turn inside
	c.add_zone({"name": "Swarm", "owner": int(pc.id), "cells": [[3, 2], [4, 2]], "trigger": "end", "who": "all", "effects": [{"dmg": "5", "true": true}]})
	var hp0 := int(ac.hp)
	c._end_of_turn(ac)
	eq(int(ac.hp), hp0 - 5, "a zone hurts someone ending its turn inside")
	# a following zone (Static Field): around its owner, enemies only
	c.add_zone({"name": "Static Field", "owner": int(pc.id), "follow": true, "radius": 5, "trigger": "end", "who": "enemies", "effects": [{"cond": "static", "value": "4"}]})
	c._end_of_turn(ac)
	check(c.has_cond(ac, "static"), "a following zone reaches the adjacent enemy")
	c._end_of_turn(pc)
	check(not c.has_cond(pc, "static"), "not its owner")
	# entering (Oil Slick): only when it wasn't inside before
	c.add_zone({"name": "Oil", "owner": int(pc.id), "cells": [[6, 2]], "trigger": "enter", "who": "all", "effects": [{"prone": true}], "expire": "owner_start"})
	ac.cell = [6, 2]
	c.zone_enter(ac, Vector2i(5, 2))
	check(bool(ac.get("prone", false)), "entering the slick knocks it prone")
	var n0 := c.state.zones.size()
	c._begin_turn(pc)
	eq(c.state.zones.size(), n0 - 1, "a zone lasting until the owner's next turn ends then")
	check(TableState.from_dict(JSON.parse_string(JSON.stringify(c.state.to_dict()))).zones.size() == c.state.zones.size(), "zones are saved with the table")


func test_delayed_zone() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	c.add_zone({"name": "Meteor", "owner": int(pc.id), "cells": [[3, 2]], "trigger": "owner_next", "who": "all", "effects": [{"dmg": "9", "true": true}]})
	var hp0 := int(ac.hp)
	c._end_of_turn(ac)
	eq(int(ac.hp), hp0, "the meteor hasn't landed yet")
	c._begin_turn(pc)
	check(int(ac.hp) == hp0 - 9 and c.state.zones.is_empty(), "it lands at the start of the caster's next turn, then it's gone")


func test_more_automation_5() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var a := Abilities.new(c)
	var pcell := TableState.cell_of(pc)
	var acell := TableState.cell_of(ac)
	a.apply_effects(pc, ac, [{"swap": true}])
	check(TableState.cell_of(pc) == acell and TableState.cell_of(ac) == pcell, "Swap: the two trade places")
	ac.cell = [10, 6]
	a.apply_effects(pc, ac, [{"bring": true}])
	eq(c.distance_ft(pc, ac), 5, "Rescue: the target appears next to you")
	a.apply_effects(pc, pc, [{"defend": true}])
	check(bool(pc.get("defend", false)), "Raise Shield: next Block / Dodge costs 0 RP")
	c.add_condition(pc, "ap_next", 1)
	c._begin_turn(pc)
	eq(int(pc.ap), int(c.profile(pc).max_ap) + 1, "Store Time: +1 AP this turn")
	c.add_condition(pc, "next_lock_on")
	var w := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	check(bool(c.roll_attack(pc, "light", w).lock_on) and not bool(c.roll_attack(pc, "light", w).lock_on), "Study Target: Lock On on the next attack only")


func test_more_automation_6() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var a := Abilities.new(c)
	c.add_condition(ac, "hiding")
	a.apply_effects(pc, pc, [{"reveal": "40"}])
	check(not c.has_cond(ac, "hiding"), "Ki Sense / Revealing Light: hidden enemies in range are found")
	var r := roll_of("light", 10, 5, "8", 8)
	var acc0 := int(c.preview(ac, pc, r, "none", "none").accuracy)
	eq(int(c.preview(ac, pc, r, "none", "none", {"acc_penalty": 3}).accuracy), acc0 - 3, "Dust Kick: -3 accuracy for the attack")
	pc.hp = 5
	pc.temp_hp = 0
	var big := roll_of("light", 15, 5, "50", 50)
	eq(int(c.preview(ac, pc, big, "none", "none", {"survive": true}).damage), 4, "Undying Justice: left at 1 HP")
	c.add_zone({"name": "Bear Trap", "owner": int(pc.id), "cells": [[6, 2]], "trigger": "enter", "who": "enemies", "once": true, "effects": [{"cond": "root", "until": ""}]})
	ac.cell = [6, 2]
	c.zone_enter(ac, Vector2i(7, 2))
	check(c.has_cond(ac, "root") and c.state.zones.is_empty(), "a bear trap springs once and is gone")
	c.add_zone({"name": "Charge", "owner": int(pc.id), "cells": [[6, 2]], "trigger": "owner_next", "wait": 1, "who": "all", "effects": [{"dmg": "3", "true": true}]})
	var hp0 := int(ac.hp)
	c._begin_turn(pc)
	eq(int(ac.hp), hp0, "a delayed charge waits")
	c._begin_turn(pc)
	eq(int(ac.hp), hp0 - 3, "then goes off")


func test_elements() -> void:
	var a := ability_setup(["elemental-mastery--fire", "elemental-bolt"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	eq(c.masteries(pc), ["fire"], "Elemental Mastery: Fire")
	c.add_condition(pc, "mastery_frost")
	check(c.masteries(pc).has("frost"), "Draw Elements: a temporary mastery")
	var fx := Abilities.element_effects("bolt", "fire", pc)
	eq(str(fx[0].cond), "burning", "Elemental Bolt / Fire: Burning")
	eq(Abilities.element_effects("strike", "holy", pc)[0].get("to_self", false), true, "Elemental Strike / Holy: temporary HP for you")
	var rd := RulesData.open()
	var ka := rd.find("key_abilities", "name", "Controlled Blaze")
	if not ka.is_empty():
		c.characters[int(pc.id)].abilities.append(str(ka.indexId))
		check(c.masteries(pc).has("fire"), "a key ability's 'You gain Fire Mastery'")


func test_dice_tricks() -> void:
	var a := ability_setup(["empty-body", "artery-cut", "cut-away", "discipline", "secret-art--gate-of-fate", "channel-eidolon--draw-luck", "foretell"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	pc.mana = 10
	var dos: Array = a.trick_options("save", pc).map(func(o): return str(o.do))
	check(dos.has("reroll_fail") and dos.has("precise_vs_potency"), "Empty Body / Cut Away offered on a save")
	check(a.trick_options("check", pc).any(func(o): return str(o.do) == "take10"), "Discipline: take 10 on a check")
	check(a.trick_options("attack", pc, ac).any(func(o): return str(o.do) == "nat1_to_20"), "Gate of Fate on your own roll")
	check(a.trick_options("attack", ac, pc).any(func(o): return str(o.do) == "to1"), "Draw Luck: an attack on you becomes a 1")
	eq(a.trick_options("attack", ac, pc).any(func(o): return str(o.do) == "nat1_to_20"), false, "Gate of Fate not on an enemy's roll")
	pc.mana = 0
	eq(a.trick_options("save", pc).any(func(o): return str(o.do) == "reroll_fail"), false, "Empty Body needs its 2 mana")
	var roll := {"d20": 1, "acc_bonus": 3, "accuracy": 4}
	c.set_attack_d20(roll, 20)
	eq([roll.d20, roll.accuracy], [20, 23], "a 1 made a 20 changes the accuracy too")
	var r2 := {"d20": 15, "acc_bonus": 0, "accuracy": 15, "kind": "light", "expr": "1d6", "damage": 3, "dice": [3], "sure_hit": false, "pinpoint": 0, "full_pierce": false, "force_crit": true}
	check(c.preview(pc, ac, r2, "none", "none").get("crit", false) or not c.preview(pc, ac, r2, "none", "none").hit, "Artery Cut: a hit becomes a critical hit")
	a.apply_effects(pc, pc, [{"foretell": true}], {})
	check(int(pc.get("foretell", 0)) >= 1 and int(pc.foretell) <= 20, "Foretell stores a d20")


func test_spell_modifiers() -> void:
	var a := ability_setup(["magic-missile", "presence-of-mind", "increased-reach", "dispel-magic"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var w := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	var mm := card_of(a, pc, "magic-missile")
	var base_ap := int(a.check(pc, mm).ap)
	c.add_condition(pc, "spell_lengthen")
	eq(int(a.check(pc, mm).ap), base_ap + 2, "Lengthened Incantation: the next Spell costs 2 AP more")
	c.remove_condition(pc, "spell_lengthen")
	c.add_condition(pc, "spell_ap_minus", 2)
	eq(int(a.check(pc, mm).ap), maxi(0, base_ap - 2), "Presence of Mind: 2 AP less")
	c.remove_condition(pc, "spell_ap_minus")
	var r0 := a.range_for(pc, mm, w)
	c.add_condition(pc, "spell_reach2")
	eq(a.range_for(pc, mm, w), r0 * 2, "Increased Reach doubles a Spell's range")
	a.apply_effects(pc, ac, [{"cond": "stagger", "value": "2", "until": "caster_start"}], {"src_kw": ["Spell"]})
	a.apply_effects(pc, ac, [{"cond": "sunder", "value": "2", "until": "caster_start"}], {"src_kw": ["Secret Art", "Spell"]})
	eq(c.magic_effects(ac).size(), 1, "a Spell's temporary condition is a magic effect (not a Secret Art's)")
	a.apply_effects(pc, ac, [{"dispel": "magic"}], {})
	check(not c.has_cond(ac, "stagger") and c.has_cond(ac, "sunder"), "Dispel Magic removes it, not the Secret Art's")
	a.apply_effects(pc, ac, [{"cond": "blinded", "value": "2", "until": "caster_start"}], {"persistent": true})
	eq(int(c.conds(ac).blinded.until.count), 2, "Persistent Spell: lasts 1 turn longer")


func test_items() -> void:
	var rd := RulesData.open()
	var hp := Abilities.item_card(rd.find("items", "itemId", "healing-potion"))
	eq([hp.ap, hp.mana, hp.id], [0, 2, "item:healing-potion"], "Healing Potion: 0 AP, 2 Mana")
	var cf := Abilities.item_card(rd.find("items", "itemId", "corrosive-flask"))
	eq([cf.ap, cf.range_ft], [1, 40], "Corrosive Flask: 1 AP, thrown 40 ft")
	var missing := []
	for id in Abilities.item_table():
		if rd.find("items", "itemId", str(id)).is_empty():
			missing.append(id)
	eq(missing, [], "every item effect is a real item")
	var a := ability_setup([])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	c.add_condition(pc, "dr_fire", 5)
	eq(c.type_dr(pc, "fire"), 5, "Elemental Resistance: 5 less Fire damage")
	c.add_condition(pc, "immune_neg", 1)
	c.add_condition(pc, "blinded", 2)
	check(not c.has_cond(pc, "blinded") and not c.has_cond(pc, "immune_neg"), "Immunity Elixir negates a negative effect")
	pc.injuries = ["Head Injury"]
	var ap0 := c.max_ap_now(pc)
	c.add_condition(pc, "ignore_injury")
	eq(c.max_ap_now(pc), ap0 + 1, "Demonblood Potion ignores the injury's penalty")


func test_interlude_abilities() -> void:
	var rd := RulesData.open()
	var c := Campaign.new()
	var sheet := {"name": "Test", "abilities": [str(rd.find("abilities", "trueAbilityId", "craft-pemmican").get("indexId", "")),
		str(rd.find("abilities", "trueAbilityId", "good-fortune").get("indexId", ""))], "materials": {"Food": 900}}
	Interlude.start(c, 2, [{"key": "k", "name": "Test"}])
	check(Interlude.can(c, "k", "pemmican", sheet, rd).ok, "Craft Pemmican: an errand for those who have it")
	eq(Interlude.can(c, "k", "milk", sheet, rd).ok, false, "Provide Milk needs the ability")
	var out := Interlude.resolve(rd, c, "k", "pemmican", sheet, {}, Dice.new(), "auto")
	eq(int(out.sheet.materials.get("Pemmican Bars", 0)), 22, "900 Food -> 22 Pemmican Bars")
	var s := {"kind": "craft", "dice": 5, "points": 3, "hp": 50, "bonus": 0, "used": [], "log": [], "rolls": [3]}
	Crafting.class_craft(s, "Reverse Polarity", {"dice": 0, "invert_last": true}, Dice.new())
	eq([int(s.points), int(s.rolls[-1])], [8, 8], "Reverse Polarity: a 3 becomes an 8")


func test_monster_override_spec() -> void:
	var rd := RulesData.open()
	var a := ability_setup([])
	var pc_card := Abilities.card(rd.find("abilities", "trueAbilityId", "weight-of-the-world"))
	var m_card := Abilities.card(rd.find("monster_actions", "monsterActiveActionsId", "weight-of-the-world"))
	check(a.spec(pc_card).get("effects", [{}])[0].has("elev_drop"), "Weight of the World (class): the 40 ft gravity slam")
	check(a.spec(m_card).get("effects", [{}])[0].has("kill_if"), "Weight of the World (monster): kills grunts and summons")


func test_light_and_vision() -> void:
	var a := ability_setup(["darkvision--passive-"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	ac.cell = [9, 2]
	check(c.can_see(ac, pc), "bright: everyone sees")
	c.state.light = "dark"
	check(not c.can_see(ac, pc), "dark: an ordinary creature sees nothing unlit")
	check(c.can_see(pc, ac), "darkvision sees 35 ft in the dark")
	ac.cell = [11, 7]
	c.state.map = BattleMap.new(30, 8)
	ac.cell = [20, 2]
	check(not c.can_see(pc, ac), "...but not beyond 60 ft")
	c.add_condition(ac, "glowing", 30)
	check(c.can_see(pc, ac), "a light source shows it")
	check(c.state.hidden_from_players(ac) == false or not c.state.vision.is_valid(), "a lit enemy can be shown")
	c.state.light = "dim"
	c.remove_condition(ac, "glowing")
	ac.cell = [7, 2]
	check(c.can_see(ac, pc), "dim: ordinary eyes see 25 ft")
	c.state.light = "bright"
	var z := {"name": "Darkness", "owner": int(pc.id), "cells": [[4, 2]], "dark": true}
	c.state.zones.append(z)
	ac.cell = [6, 2]
	eq(c.cover_between(ac, pc), "full", "magical darkness blocks line of sight")
	c.state.zones.clear()


func test_rest_and_vendor() -> void:
	eq(Rest.rest_hp(4, "camp", false, false, false), 8, "a camp: Toughness x 2")
	eq(Rest.rest_hp(4, "floor", true, false, false), 8, "Tireless Undead: counts as rested")
	eq(Rest.rest_hp(4, "luxury", false, true, true), 16, "Hibernate at night: + Toughness")
	eq(Rest.day_end(false, 0, 0, false), {"starvation": 1, "hungry_days": 1}, "a day without food: starvation 1")
	eq(Rest.day_end(false, 0, 0, true).starvation, 0, "Ruminant Metabolism: the first day is free")
	eq(Rest.buy_price(100, 5, true, false), 450, "Bulk Orders: 5 for -10%")
	eq(Rest.buy_price(100, 1, true, true), 95, "Overcharge and Discount: -5%")
	eq(Rest.sell_price(100, 1, true), 55, "...and sells for 10% more")
	var ch := Character.new()
	ch.main.toughness = 4
	ch.starvation = 1
	eq(ch.stat("toughness"), 3, "starvation lowers stats")


func test_ability_unlocks() -> void:
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	var free := b.free_classes()
	check(free is Dictionary, "free classes from abilities")
	var re := RegEx.create_from_string("(?i)start with the (.+?) class unlocked(?: and at level (\\d))?")
	var m := re.search("You start with the Hydromancer class unlocked and at level 2.")
	eq([m.get_string(1), m.get_string(2)], ["Hydromancer", "2"], "Blue Soul's text: Hydromancer at level 2")


func test_ability_audit_fixes() -> void:
	var a := ability_setup(["point-of-death", "petrify", "consistent-shot", "full-power-swing", "brilliance", "dark-healing"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var w := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	check(int(a.eval_expr("light", pc).value) > 0 and int(a.eval_expr("heavy", pc).value) > 0, "light / heavy in formulas roll the basic damage")
	var ph: Dictionary = c.profile(pc)
	var m := a.attack_mods(pc, card_of(a, pc, "full-power-swing"), w)
	eq(str(m.get("expr", "")), "%s+%s" % [ph.heavy.dmg, ph.heavy.dmg], "Full Power Swing rolls double Heavy damage")
	m = a.attack_mods(pc, card_of(a, pc, "consistent-shot"), w)
	eq(str(m.get("expr", "")), str(ph.heavy.dmg), "Consistent Shot: Precise accuracy, Heavy damage")
	m = a.attack_mods(pc, card_of(a, pc, "point-of-death"), w)
	check(m.get("max_dmg", false), "Point of Death maximises its damage")
	ac.hp = int(ac.max_hp)
	eq(a.valid_target(pc, ac, card_of(a, pc, "point-of-death"), w).ok, false, "Point of Death needs the target below half HP")
	ac.hp = int(ac.max_hp) / 2 - 1
	check(a.valid_target(pc, ac, card_of(a, pc, "point-of-death"), w).ok, "...and works below half")
	ac.hp = 999
	eq(a.valid_target(pc, ac, card_of(a, pc, "petrify"), w).ok, false, "Petrify needs HP below Focus x 2")
	ac.hp = 1
	check(a.valid_target(pc, ac, card_of(a, pc, "petrify"), w).ok, "...and works on a nearly dead target")
	var u: Dictionary = a._until("caster_end_next", pc, ac)
	check(str(u.get("when", "")) == "end" and int(u.get("who", -1)) == int(pc.id), "until the end of your next turn")
	u = a._until("target_start", pc, ac)
	check(str(u.get("when", "")) == "start" and int(u.get("who", -1)) == int(ac.id), "until the start of their next turn")


func test_ability_targets_and_reactions() -> void:
	var a := ability_setup(["magic-missile", "cure-touch", "arcane-barrier", "devastating-strike"])
	var c := a.c
	var pc: Dictionary = c.state.tokens[0]
	var ac: Dictionary = c.state.tokens[1]
	c.start()
	var w := {"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	check(a.valid_target(pc, ac, card_of(a, pc, "magic-missile"), w).ok, "Magic Missile on an enemy")
	eq(a.valid_target(pc, pc, card_of(a, pc, "magic-missile"), w).ok, false, "not on yourself")
	check(a.valid_target(pc, pc, card_of(a, pc, "cure-touch"), w).ok, "Cure Touch on yourself")
	eq(a.valid_target(pc, ac, card_of(a, pc, "cure-touch"), w).ok, false, "Cure Touch not on enemies")
	eq(a.valid_target(pc, ac, card_of(a, pc, "devastating-strike"), w).ok, false, "Devastating Strike needs 0 RP")
	ac.rp = 0
	check(a.valid_target(pc, ac, card_of(a, pc, "devastating-strike"), w).ok, "...and works at 0 RP")
	var mods := a.attack_mods(pc, card_of(a, pc, "devastating-strike"), w)
	check(mods.sure_hit and mods.full_pierce and mods.free, "Sure Hit + Full Pierce from the keywords")
	var opts := a.reaction_options(pc, false)
	check(opts.any(func(o): return o.ab.id == "arcane-barrier" and o.kind == "barrier"), "Arcane Barrier offered when attacked")
	check(a.provokes(card_of(a, pc, "magic-missile"), pc, w), "spells provoke")


# ================================================================ GM tools (step 7)

func test_skill_encounter_events() -> void:
	var c := combat_setup()
	var pc: Dictionary = c.state.tokens[0]
	var ev := c.add_event({"name": "Cave Collapse", "hp": 2, "hazard": 2, "dc": 5, "initiative": 99,
		"on_turn": "A rock falls.", "fail": "Everyone takes an injury.", "crit_fail": "Reduce the Hazard Counter by 1."})
	c.start([], -1, false, "skill")
	eq(c.mode(), "skill", "skill encounter mode")
	eq(c.current_id(), c.event_order_id(ev), "the event (initiative 99) goes first")
	check(not c.current_event().is_empty(), "current_event() during its turn")
	c.end_turn()
	eq(int(ev.hazard), 1, "hazard counter drops at the end of the event's turn")
	make_current(c, pc)
	var r := c.skill_check_event(pc, ev, "Survival")
	check(r.ok, "skill check against the event")
	eq(c.skill_check_event(pc, ev, "Survival").ok, false, "one action per turn in a skill encounter")
	pc.erase("acted")
	eq(c.skill_check_event(pc, ev, "Survival").why.contains("already used"), true, "the skill is exhausted against that event")
	# force outcomes
	var ev2 := c.add_event({"name": "Door", "hp": 1, "hazard": 3, "dc": 1})
	pc.erase("acted")
	c.skill_check_event(pc, ev2, "Athletics")
	check(ev2.cleared or ev2.hazard < 3, "DC 1: cleared (or a natural 1 crit fail)")
	c.change_hazard(ev, -5)
	check(ev.failed, "hazard 0: the event fails")
	# combat: Skill Engage costs 2 AP
	var c2 := combat_setup()
	var pc2: Dictionary = c2.state.tokens[0]
	var ev3 := c2.add_event({"name": "Lever", "hp": 3, "hazard": 5, "dc": 10})
	c2.start()
	make_current(c2, pc2)
	c2.skill_check_event(pc2, ev3, "Athletics")
	eq(int(pc2.ap), 2, "Skill Engage in combat: 2 AP")
	eq(c2.skill_bonus(c2.state.tokens[1], "Religion"), 3, "monsters use the stat block's sub stat (Acolyte Reason 3)")
	var copy := TableState.from_dict(JSON.parse_string(JSON.stringify(c2.state.to_dict())))
	eq(copy.events.size(), 1, "events survive save / load")
	eq(int(copy.events[0].hp), int(ev3.hp), "event HP survives save / load")


func test_encounter_rating_and_enemies() -> void:
	eq(Encounter.danger_for(1500), "F", "SC 1500: danger F")
	eq(Encounter.danger_for(3500), "D", "SC 3500: danger D")
	var players := [{"sc": 700}, {"sc": 900}, {"sc": 800}, {"sc": 800}]
	var r := Encounter.rate(players, [{"rank": "heroic", "count": 2}, {"rank": "grunt", "count": 8}])
	check(is_equal_approx(r.weight, 4.0) and r.label.begins_with("challenging"), "4 players vs 2 heroics + 8 grunts = even (%s)" % r.label)
	eq(Encounter.rate(players, [{"rank": "boss", "count": 2}]).label, "deadly", "2 bosses vs 4 players")
	var g := Encounter.make_enemy("Thug", "grunt", 2, 800)
	var p := Combat.monster_profile(g)
	eq(p.rank, "grunt", "made a grunt")
	eq(int(p.power) + int(p.focus) + int(p.agility) + int(p.toughness), 13, "grunt main stats total 13")
	eq([int(p.max_ap), int(p.max_rp)], [2, 1], "grunts: 2 AP, 1 RP")
	eq(CharacterBuilder.leading_int(g.hp), 25, "average grunt HP 25")
	var h := Combat.monster_profile(Encounter.make_enemy("Knight", "heroic", 2, 2400, "Tank (Toughness)"))
	eq(int(h.power) + int(h.focus) + int(h.agility) + int(h.toughness), 20, "heroic vs SC 2400: 18 + 2")
	check(int(h.toughness) >= int(h.power), "tank style puts points into Toughness")
	var b := Combat.monster_profile(Encounter.make_enemy("Ogre King", "boss", 4, 800))
	eq([b.rank, int(b.max_ap)], ["boss", 6], "boss: 6 AP")
	# a custom enemy token uses its own stat block
	var c := combat_setup()
	var t := c.state.add_token({"name": "Thug", "kind": "monster", "side": "enemy", "cell": [6, 6], "hp": 25, "max_hp": 25, "custom": g})
	eq(c.profile(t).rank, "grunt", "custom token profile from its stat block")


func test_awards() -> void:
	var rd := RulesData.open()
	var b := demon()
	b.name = "Award Test"
	var path := ProjectSettings.globalize_path("res://saves/award-test.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(b.build().to_dict()))
	f.close()
	var before := b.build()
	var potion: String = rd.find("items", "name", "Shielding Potion").itemId
	var out := Encounter.award(rd, path, 200, 1, 500, {potion: 2})
	var ch := Character.from_dict(out)
	eq([ch.exp_unspent, ch.ip, ch.clim], [before.exp_unspent + 200, before.ip + 1, before.clim + 500], "EXP / IP / Clim added")
	eq(int(ch.items.get(potion, 0)), 2, "items added")
	var reopened := CharacterBuilder.from_dict(ch.creation, rd).build()
	eq(reopened.exp_unspent, ch.exp_unspent, "reopening in the wizard keeps the awards")
	DirAccess.remove_absolute(path)


# ================================================================ trades, updates

func test_trades() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	var a := s.add_token({"name": "A", "kind": "pc", "side": "party", "cell": [1, 1]})
	var b := s.add_token({"name": "B", "kind": "pc", "side": "party", "cell": [2, 1]})
	var sword: String = rd.find("items", "name", "Light Sword (One-Handed)").itemId
	var potion: String = rd.find("items", "name", "Shielding Potion").itemId
	var ca := Character.new()
	ca.name = "A"
	ca.clim = 500
	ca.items = {sword: 1}
	var cb := Character.new()
	cb.name = "B"
	cb.clim = 100
	cb.items = {potion: 3}
	var chars := {int(a.id): ca, int(b.id): cb}
	var tr := Trade.open(s, int(a.id), int(b.id))
	eq(Trade.open(s, int(b.id), int(a.id)).id, tr.id, "one trade per pair")
	Trade.set_offer(tr, int(a.id), 900, {sword: 5}, ca)
	eq([int(tr.give[str(int(a.id))].clim), int(tr.give[str(int(a.id))].items[sword])], [500, 1], "offers are clamped to what you have")
	Trade.set_offer(tr, int(b.id), 0, {potion: 2}, cb)
	eq(Trade.accept(tr, int(a.id)), false, "one side accepted")
	Trade.set_offer(tr, int(b.id), 50, {potion: 2}, cb)
	eq(bool(tr.ok[str(int(a.id))]), false, "a changed offer clears acceptances")
	Trade.accept(tr, int(a.id))
	eq(Trade.accept(tr, int(b.id)), true, "both accepted")
	eq(Trade.problem(tr, chars), "", "the trade can go through")
	var dl := Trade.deltas(tr)
	eq([int(dl[int(a.id)].clim), int(dl[int(a.id)].items[sword]), int(dl[int(a.id)].items[potion])], [-450, -1, 2], "A: -500 +50 Clim, -sword, +2 potions")
	eq([int(dl[int(b.id)].clim), int(dl[int(b.id)].items[potion])], [450, -2], "B: +450 Clim, -2 potions")
	# applied to a real sheet (creation data keeps it)
	var bld := demon()
	var sheet := bld.build().to_dict()
	var before := Character.from_dict(sheet)
	var have: String = before.items.keys()[0] if not before.items.is_empty() else ""
	var out := Encounter.adjust_sheet(rd, sheet, 0, 0, -100, {potion: 2})
	var after := Character.from_dict(out)
	eq([after.clim, int(after.items.get(potion, 0))], [before.clim - 100, 2], "adjust_sheet: Clim and items")
	if have != "":
		var gone := Character.from_dict(Encounter.adjust_sheet(rd, sheet, 0, 0, 0, {have: -int(before.items[have])}))
		check(not gone.items.has(have), "an item traded away completely leaves the sheet")
	var copy := TableState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	eq(copy.trades.size(), 1, "open trades survive save / load")


func test_update_versions() -> void:
	check(Updater.newer("0.10.0", "0.9.9"), "0.10.0 > 0.9.9")
	check(not Updater.newer("0.9.0", "0.9.0"), "same version isn't newer")
	check(Updater.newer("1.0", "0.9.5"), "1.0 > 0.9.5")
	check(not Updater.newer("0.9", "0.9.1"), "0.9 < 0.9.1")
	check(NetLink.is_code("k7m2qx") and not NetLink.is_code("K7M2Q0"), "room codes")


# ---------------------------------------------------------------- campaign (step 9)

func test_campaign_files() -> void:
	var root := ProjectSettings.globalize_path("res://saves/test-campaigns")
	DirAccess.make_dir_recursive_absolute(root)
	var c := Campaign.create("The Mirane Road", root)
	eq(c.id, "the-mirane-road", "campaign folder name from its title")
	eq(c.scenes.size(), 1, "a new campaign has one scene")
	check(FileAccess.file_exists(c.scene_path(c.current_scene)), "the first scene file is written")
	var c2 := Campaign.create("The Mirane Road", root)
	eq(c2.id, "the-mirane-road-2", "a second campaign with the same name gets its own folder")
	var sid := c.add_scene("Road ambush")
	c.rename_scene(sid, "Ambush at the ford")
	c.start_session()
	c.add_quest("Find the missing caravan")
	var q: Dictionary = c.quests[0]
	c.set_quest_done(str(q.id), true)
	var e := c.add_journal("Rhea", "k1", "We camped by the river.")
	check(not c.edit_journal(str(e.id), "hacked", "k2", false), "a player can't edit someone else's journal entry")
	check(c.edit_journal(str(e.id), "We camped by the ford.", "k1", false), "authors edit their own entry")
	c.add_note("The caravan master is lying.")
	c.end_session("The party reached the ford.")
	c.save()
	var o := Campaign.open(c.dir)
	eq(o.name, "The Mirane Road", "campaign reopens")
	eq(o.scenes.size(), 2, "scenes survive a reload")
	eq(str(o.scene(sid).name), "Ambush at the ford", "renamed scene")
	eq(o.session, 1, "session number survives")
	check(bool(o.quests[0].done), "quest done survives")
	eq(str(o.journal[0].text), "We camped by the ford.", "journal survives")
	eq(o.notes.size(), 1, "GM notes survive")
	check(not o.public_view().has("notes"), "players' view leaves out the GM notes")
	check(o.log.any(func(l): return "Quest done" in str(l.text)), "the log records the quest")
	check(o.remove_scene(sid) and o.scenes.size() == 1, "a scene can be removed")
	check(not o.remove_scene(str(o.scenes[0].id)), "the last scene can't be removed")
	for d in [c.dir, c2.dir]:
		for f in DirAccess.get_files_at(d.path_join("scenes")):
			DirAccess.remove_absolute(d.path_join("scenes").path_join(f))
		DirAccess.remove_absolute(d.path_join("scenes"))
		DirAccess.remove_absolute(d.path_join("campaign.json"))
		DirAccess.remove_absolute(d.path_join("campaign.json.bak"))      # PRIVATE BUILD 2026-12-18 (safe saves; Claude Opus): the save's one backup
		DirAccess.remove_absolute(d)


func test_campaign_sheet_diff() -> void:
	var a := {"name": "Rhea", "exp_unspent": 100, "ip": 1, "clim": 500, "items": {"healing-potion": 2}, "injuries": []}
	var b := a.duplicate(true)
	eq(Campaign.sheet_diff(a, b).size(), 0, "same sheet: no differences")
	b.exp_unspent = 400
	b.items = {"healing-potion": 3}
	var d := Campaign.sheet_diff(a, b)
	eq(d.map(func(x): return x.what), ["EXP unspent", "Items"], "differences list what changed")


func test_campaign_keys_survive_awards() -> void:
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	var sheet := b.build().to_dict()
	sheet.creation = b.to_dict()
	sheet.injuries = [{"roll": 3, "name": "Broken Hand"}]
	sheet.materials = {"Iron": 300}
	var out := Encounter.adjust_sheet(rd, sheet, 100, 1, 50)
	eq(out.get("injuries", []).size(), 1, "injuries survive an award rebuild")
	eq(int(out.get("materials", {}).get("Iron", 0)), 300, "materials survive an award rebuild")
	var ch := Character.from_dict(out)
	eq(int(ch.materials.Iron), 300, "Character reads materials")


func test_interlude() -> void:
	var rd := RulesData.open()
	var root := ProjectSettings.globalize_path("res://saves/test-campaigns")
	DirAccess.make_dir_recursive_absolute(root)
	var c := Campaign.create("Interlude Test", root)
	var b := CharacterBuilder.new(rd)
	var sheet := b.build().to_dict()
	sheet.creation = b.to_dict()
	sheet.name = "Rhea"
	sheet.injuries = ["Leg Injury", "Head Injury"]
	var dice := Dice.new(7)
	Interlude.start(c, 2, [{"key": "k:Rhea", "name": "Rhea"}])
	eq(int(c.interlude.chars["k:Rhea"].ip), 2, "interlude gives IP")
	eq(int(c.interlude.chars["k:Rhea"].ep), 2, "and as many errand points")
	var clim0 := int(sheet.get("clim", 0))
	var r := Interlude.resolve(rd, c, "k:Rhea", "job", sheet, {}, dice, "auto")
	eq(int(r.sheet.clim) - clim0, 300, "Job pays 300 Clim")
	sheet = r.sheet
	check(Interlude.can(c, "k:Rhea", "recover", sheet, rd).ok, "Recover allowed with an injury")
	r = Interlude.resolve(rd, c, "k:Rhea", "recover", sheet, {"injury": "Head Injury"}, dice, "auto")
	eq(r.sheet.injuries, ["Leg Injury"], "Recover removes the chosen injury")
	sheet = r.sheet
	check(not Interlude.can(c, "k:Rhea", "train", sheet, rd).ok, "no IP left after two actions")
	check(Interlude.can(c, "k:Rhea", "mentor_errand", sheet, rd).ok, "errands still possible with errand points")
	var ip0 := int(sheet.get("ip", 0))
	r = Interlude.resolve(rd, c, "k:Rhea", "mentor_errand", sheet, {}, dice, "auto")
	eq(int(r.sheet.ip) - ip0, 1, "learning from a mentor gives the IP that unlocks a class")
	eq(int(c.interlude.chars["k:Rhea"].ep), 1, "errand used an errand point")
	# approve mode: judgment actions become requests
	Interlude.start(c, 3, [{"key": "k:Rhea", "name": "Rhea"}])
	r = Interlude.resolve(rd, c, "k:Rhea", "research", sheet, {"topic": "Red Halo", "skill": "History"}, dice, "approve")
	check(r.request and c.interlude.requests.size() == 1, "approve mode: Research goes to the GM")
	var req: Dictionary = Interlude.answer(c, str(c.interlude.requests[0].id), "They meet under the old bridge.")
	eq(str(req.status), "answered", "the GM answers the request")
	r = Interlude.resolve(rd, c, "k:Rhea", "gather", sheet, {"material": "Iron"}, dice, "auto")
	eq(int(r.sheet.materials.Iron), 600, "Gather: 600 units")
	r = Interlude.resolve(rd, c, "k:Rhea", "train", r.sheet, {}, dice, "tracking")
	check(r.sheet.is_empty() and int(c.interlude.chars["k:Rhea"].ip) == 0, "tracking mode spends IP and changes nothing")
	r = Interlude.resolve(rd, c, "k:Rhea", "rest", sheet, {}, dice, "auto") if Interlude.can(c, "k:Rhea", "rest", sheet, rd).ok else {}
	check(r.is_empty(), "no IP: Rest refused")
	Interlude.finish(c)
	check(not bool(c.interlude.active), "interlude ends")
	for f in DirAccess.get_files_at(c.dir.path_join("scenes")):
		DirAccess.remove_absolute(c.dir.path_join("scenes").path_join(f))
	DirAccess.remove_absolute(c.dir.path_join("scenes"))
	DirAccess.remove_absolute(c.dir.path_join("campaign.json"))
	DirAccess.remove_absolute(c.dir)


## Campaign spending: EXP the GM awarded pays for class steps and breakthroughs past the creation
## budgets; awarded IP unlocks a new class.
func test_levelup_budgets() -> void:
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	var t1: Array = rd.get_list("classes").filter(func(c): return str(c.tier) == "1")
	b.set_class_steps(str(t1[0].classId), 8)      # 100 + 700 = 800 of the 1000 creation EXP
	eq(b.class_exp_left(), 200, "creation class EXP left")
	b.set_class_steps(str(t1[1].classId), 3)      # 100 + 200 = 300: 100 over the budget
	check(b.class_errors().any(func(e): return "EXP" in e), "over budget without awards: an error")
	b.awards.exp = 150
	check(not b.class_errors().any(func(e): return "EXP" in e), "awarded EXP covers the extra steps")
	eq(b.earned_exp_left(), 50, "50 awarded EXP still unspent")
	eq(b.build().exp_unspent, 50, "the sheet shows 50 EXP unspent")
	b.set_class_steps(str(t1[2].classId), 1)
	b.set_class_steps(str(t1[3].classId), 1)      # a 4th class: 4 IP needed, 3 at creation
	check(b.class_errors().any(func(e): return "Interlude" in e), "a 4th class needs another IP")
	b.awards.ip = 1
	b.awards.exp = 350
	check(not b.class_errors().any(func(e): return "Interlude" in e), "awarded IP unlocks it")


func test_levelup_apply() -> void:
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	var t1: Array = rd.get_list("classes").filter(func(c): return str(c.tier) == "1")
	var cid := str(t1[0].classId)
	b.set_class_steps(cid, 2)
	b.class_entry(cid).req_ok = true
	b.awards.exp = 300
	var sheet := b.build().to_dict()
	sheet.injuries = ["Leg Injury"]
	var nb := CharacterBuilder.from_dict(sheet.creation, rd)
	nb.set_class_steps(cid, 1)
	var r := LevelUp.apply(rd, sheet, nb.to_dict(), true)
	check(not r.ok and "undone" in str(r.why), "can't lower a class's steps")
	nb = CharacterBuilder.from_dict(sheet.creation, rd)
	nb.awards.exp = 99999      # a player's game claiming more EXP: ignored (awards come from the GM's sheet)
	nb.set_class_steps(cid, 2)
	var t2 := str(t1[1].classId)
	nb.set_class_steps(t2, 1)
	nb.class_entry(t2).req_ok = true
	r = LevelUp.apply(rd, sheet, nb.to_dict(), false)
	check(not r.ok and "interlude" in str(r.why), "new classes only during an interlude")
	r = LevelUp.apply(rd, sheet, nb.to_dict(), true)
	check(r.ok, "a new class in an interlude (%s)" % r.why)
	eq(int(r.sheet.creation.awards.exp), 300, "the GM's awards are kept, not the player's")
	eq(r.sheet.get("injuries", []), ["Leg Injury"], "campaign state kept")
	check("(new class)" in LevelUp.describe(rd, sheet, r.sheet), "described for the log")


func test_crafting() -> void:
	var rd := RulesData.open()
	var items := Crafting.craftable(rd)
	check(items.size() > 100, "craftable items from the data (%d)" % items.size())
	var bow: Dictionary = items.filter(func(i): return i.name == "Bow (Two-Handed)")[0]
	eq([bow.type, bow.hp], ["Carpentry", 30], "a bow: Carpentry, 30 crafting HP")
	var sheet := {"name": "John", "skills": {"Carpentry": 5}, "materials": {"Pine": 300}}
	var s := Crafting.start_craft(bow, sheet)
	eq(int(s.bonus), 5, "crafting bonus = the artisan skill")
	var dice := Dice.new(3)
	Crafting.craft_action(s, "steady", dice)
	eq(int(s.points), 10, "Steady Craft: 5 + 5")
	check(not Crafting.can_craft(s, "steady").ok, "Steady Craft once per craft")
	Crafting.craft_action(s, "basic", dice)
	Crafting.craft_action(s, "basic", dice)
	check(int(s.points) >= 22 and int(s.dice) == 2, "Basic Craft is Rapid (two used, 2 dice left)")
	Crafting.ability(s, "Carpenter's Modification A", 0, 0, false)
	var p := int(s.points)
	Crafting.add_mod(s, "Recurve", 5)
	eq(int(s.points), p - 5, "a mod spends points")
	check(not Crafting.can_craft(s, "finish").ok, "Standard Finish not on a modified item")
	s.points = 31
	Crafting.end_craft(s)
	check(s.success, "31 / 30: crafted")
	var out := Crafting.craft_result(rd, sheet, s)
	eq(int(out.items.get(bow.itemId, 0)), 1, "the bow goes into the inventory")
	eq(out.crafted[0].mods, ["Recurve"], "with its mod noted")
	var paid := Crafting.pay_material(sheet, "Pine", 200)
	eq(int(paid.materials.Pine), 100, "materials paid")
	check(Crafting.pay_material(sheet, "Pine", 500).is_empty(), "can't pay more than you carry")
	var s2 := Crafting.start_craft(bow, sheet)
	s2.points = 20
	Crafting.end_craft(s2)
	check(not s2.success, "20 / 30: the craft fails")


func test_gathering() -> void:
	var dice := Dice.new(11)
	var o := Crafting.make_outcrop(dice, "Iron outcrop", 1, "Standard", "Mining", "Iron", "Dark Iron")
	check(int(o.np) >= 45 and int(o.np) <= 50 and int(o.lp) >= 10 and int(o.lp) <= 15, "tier 1 Standard: NP 45-50, LP 10-15")
	check(int(o.hp) >= 2 and int(o.hp) <= 4, "outcrop HP 2-4")
	o.variation = "Normal"
	o.yield = 750
	o.lucky_yield = 250
	var s := Crafting.start_gather(o, {"skills": {"Mining": 5}})
	eq([int(s.dice), int(s.bonus)], [5, 5], "5 strike dice, Mining bonus")
	check(not Crafting.can_gather(s, "lucky").ok, "Lucky Strike needs 10 NP")
	Crafting.gather_action(s, "basic", dice)
	Crafting.gather_action(s, "basic", dice)
	var np := int(s.np)
	Crafting.gather_action(s, "lucky", dice)
	eq(int(s.np), np - 10, "Lucky Strike pays 10 NP")
	check(int(s.lp) >= 16, "and adds check + 10 to LP")
	s.np = 60
	var res := Crafting.end_gather(s, o)
	eq(int(res.materials.get("Iron", 0)), 750, "NP cleared: the yield")
	eq(int(res.materials.get("Dark Iron", 0)), 250 if int(s.lp) >= int(s.need_lp) else 0, "LP cleared: the lucky yield")
	var sheet := Crafting.add_materials({"materials": {"Iron": 600}}, res.materials)
	eq(int(sheet.materials.Iron), 1000, "carrying limit: 1000 of the same material")
	var o2 := o.duplicate(true)
	o2.variation = "Exposed Rich"
	eq(int(Crafting.start_gather(o2, {}).dice), 6, "Exposed: +1 die")


func test_ai_gm_parse() -> void:
	var p := AiGm.parse('Sure! {"narration": "Wolves howl.", "actions": [{"type": "check", "who": "Rhea", "skill": "perception", "dc": 15}]} hope that helps')
	eq(p.narration, "Wolves howl.", "narration read from JSON with text around it")
	eq(p.actions.size(), 1, "one action")
	eq(AiGm.find_skill("perception"), "Perception", "skill names match case-insensitively")
	check(AiGm.parse("no json here").error != "", "no JSON: an error to ask again with")
	eq(AiGm.describe({"type": "spawn", "monster": "acolyte", "count": 2}), "2 x acolyte appear", "action described")
	check(not AiGm.needs_confirm({"type": "note", "text": "x"}) and AiGm.needs_confirm({"type": "award", "exp": 50}), "co-GM confirms rules effects, not notes")
	var o := AiGm.parse_option('{"option": 2, "narration": "It lunges."}', 3)
	eq([o.index, o.narration], [1, "It lunges."], "enemy option picked (1-based in the answer)")
	eq(AiGm.parse_option('{"option": 9}', 3).index, -1, "an option out of range is refused")
	var rd := RulesData.open()
	check(AiGm.monster_menu(rd).size() > 10 and AiGm.monster_menu(rd).size() <= AiGm.MAX_MONSTERS, "a monster menu for the prompt")
	check(not AiGm.find_monster(rd, "Acolyte").is_empty(), "monsters found by name too")
	check("Perception" in AiGm.system_prompt(rd, "full", "grim", AiGm.monster_menu(rd)), "the system prompt lists the skills")


func test_campaign_view_has_no_secrets() -> void:
	var c := Campaign.new()
	c.settings.room = {"code": "ABC123", "key": "secret-host-key"}
	c.settings.ai = {"provider": "openai", "model": "x"}
	var v := JSON.stringify(c.public_view())
	check(not "secret-host-key" in v and not "openai" in v, "players never get the room key or AI settings")


func test_mounts() -> void:
	var rd := RulesData.open()
	var all := Mounts.all(rd)
	eq(all.size(), 7, "7 mounts with combat stats (the cart has none)")
	var horse: Dictionary = all.filter(func(m): return m.name == "Horse")[0]
	eq([horse.hp, horse.speed, horse.size, horse.line, horse.flying], [30, 50, "Large", true, false], "Horse: 30 HP, 50 ft, Large, straight lines")
	var peg: Dictionary = all.filter(func(m): return m.name == "Pegasus")[0]
	check(peg.flying, "Pegasus flies")
	var mt := {"custom": Mounts.custom_block(peg)}
	eq(Mounts.speed_of(mt), 20, "a flying mount on the ground walks at 20 ft")
	check(not Mounts.line_only(mt), "and may turn on the ground")
	mt.flying = true
	eq(Mounts.speed_of(mt), 60, "flying: 60 ft")
	check(Mounts.line_only(mt), "flying: straight lines")
	var fly: Dictionary = all.filter(func(m): return m.name == "Giant Dragonfly")[0]
	var df := {"custom": Mounts.custom_block(fly)}
	eq(Mounts.speed_of(df), 5, "the Giant Dragonfly walks at 5 ft on the ground (its item text)")
	df.flying = true
	check(not Mounts.line_only(df), "and flies without the straight-line rule")
	var mule: Array = all.filter(func(m): return m.name == "Mule")
	check(not mule.is_empty() and not mule[0].can_fight, "a mule can't be ridden in combat")
	# straight lines on an empty map
	var map := BattleMap.new(12, 12)
	var r := map.reachable(Vector2i(5, 5), 50, 1)
	var sl := map.straight_lines(Vector2i(5, 5), r, 1, 50)
	check(sl.has(Vector2i(9, 5)) and sl.has(Vector2i(8, 8)) and not sl.has(Vector2i(7, 6)), "line movement: straight and diagonal lines only")
	eq(BattleMap.path_to(sl, Vector2i(9, 5)), [Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 5)] as Array[Vector2i], "the path is the straight line")


func test_housing() -> void:
	var rd := RulesData.open()
	eq(Housing.plot_cost("Frontier Town", "Small"), 15000, "plot: a small one in a frontier town")
	var h := Housing.new_house("1", "Home", "k:Rhea", "Rhea", "Middle of Nowhere", "Tiny")
	eq([h.need.points, h.need.Lumber, h.need.Metal, h.need.Alchemy], [180, 8000, 2700, 2700], "a tiny house: 180 points, 8000 lumber, 2700 metal and alchemy")
	eq(Housing.contribute(h, "points", 500), 179, "points can't finish before the materials are in (179 / 180)")
	Housing.contribute(h, "Lumber", 9000)
	Housing.contribute(h, "Metal", 2700)
	Housing.contribute(h, "Alchemy", 2700)
	check(not h.finished, "not finished: one crafting point left")
	Housing.contribute(h, "points", 10)
	check(h.finished, "finished when everything is in")
	eq(int(h.done.Lumber), 8000, "extra materials aren't used")
	var u := Housing.upgrade_cost(h)
	eq([u.size, u.plot, u.need.points, u.need.Lumber], ["Small", 4000, 225, 10000], "upgrade tiny -> small: plot 4000, (360-180) x 1.25 points, (16000-8000) x 1.25 lumber")
	var costs := Housing.facility_costs(rd)
	check(costs.size() >= 13, "facility costs read from the item text (%d)" % costs.size())
	eq([costs["Stable"][0].points, costs["Stable"][0].Lumber], [120, 3840], "Stable level 1: 120 labor, 3840 lumber")
	eq(int(costs["Blacksmithing Workshop"][0].Metal), 10800, "iron units count as metal")
	check(Housing.start_facility(rd, h, "Stable"), "a tiny house takes one facility")
	check(not Housing.can_build_facility(rd, h, "Shop").ok, "and no second one")
	var st := Housing.facility(h, "Stable")
	for k in st.need:
		if k != "points":
			Housing.contribute(st, k, int(st.need[k]))
	Housing.contribute(st, "points", int(st.need.points))
	eq(int(st.level), 1, "the stable is built (level 1)")
	check(not Housing.can_build_facility(rd, h, "Stable").ok, "level 2 needs at least a small house")
	var found := Housing.find_facility([h], "Stable")
	eq(int(found.get("left", 0)), 2, "a level 1 stable has 2 slots")
	var a := Housing.new_animal("a1", "Sky", "Pegasus foal", "pegasus")
	eq(Housing.next_step(a), "hatch", "an egg hatches first")


func test_airships() -> void:
	var rd := RulesData.open()
	var cat := Airships.catalogue(rd)
	eq(cat.models.keys().size(), 4, "4 Aerial Staff models (Falcon, Egret, Kestrel, Sparrow)")
	eq(cat.parts.size(), 14, "14 parts from the official item text")
	var parts := ["Sorthern Arc Buster Cannon", "Blaze Rifle", "Magic Rocket Pods", "Sorthen Shield Projector", "Afterburner", "Stock Model Engine"]
	eq(Airships.fits(cat, "Falcon Model", parts), "", "a Falcon takes 1 main, 2 sub, 2 utility, 1 engine")
	check(Airships.fits(cat, "Kestrel Model", parts) != "", "a Kestrel doesn't (no utility slots)")
	var s := Airships.staff(cat, "Falcon Model", parts)
	eq([s.speed, s.turn, s.line, s.shield, s.weapons.size()], [65, 10, true, 25, 3], "Stock engine 65 ft / turn 10 / line, shield projector 25, 3 weapons")
	var sp := Airships.staff(cat, "Sparrow Model", [], ["Jury Rigged Shield", "Sorthen Shield Generator", "Upgraded Airship Engine"])
	eq([sp.speed, sp.line, sp.shield], [50, true, 30], "Sparrow with mods: 50 ft line, 15 + 15 shield")
	var buster: Dictionary = s.weapons.filter(func(w): return w.name == "Sorthern Arc Buster Cannon")[0]
	eq(str(buster.attack), "heavy", "the Buster Cannon makes a heavy attack")
	check(not Airships.can_fire(buster, Vector2(0, 0), Vector2(1, 0), Vector2(8, 0), 30, true, 2).ok, "fixed + Strafe 50: not with 30 Strafe")
	check(not Airships.can_fire(buster, Vector2(0, 0), Vector2(1, 0), Vector2(8, 0), 50, false, 2).ok, "fixed: only at the Strafe target")
	check(Airships.can_fire(buster, Vector2(0, 0), Vector2(1, 0), Vector2(8, 0), 50, true, 2).ok, "fixed: Strafe 50 at the target in range")
	check(not Airships.can_fire(buster, Vector2(0, 0), Vector2(1, 0), Vector2(20, 0), 50, true, 2).ok, "60 ft range")
	var rifle: Dictionary = s.weapons.filter(func(w): return w.name == "Blaze Rifle")[0]
	check(not Airships.can_fire(rifle, Vector2(5, 5), Vector2(1, 0), Vector2(1, 5), 10, false, 1).ok, "gimballed: not behind the last move")
	eq(Airships.turn_speed(Vector2(1, 0), Vector2(-1, 0), 65, 10), 10, "turning back: the turn rating")
	eq(Airships.strafe_gain(Vector2(0, 0), Vector2(4, 0), Vector2(10, 0)), 20, "4 squares toward the target: Strafe 20")
	var d := Airships.damage(20, 50, 30)
	eq([d.shield, d.hp, d.crashed], [0, 40, false], "an airship's shield takes damage first")
	check(Airships.damage(0, 10, 15).crashed, "at 0 HP it crashes")


func test_tier1_ability_batch() -> void:
	var rd := RulesData.open()
	var eff := Abilities.effects_table()
	var tier1 := 0
	var covered := 0
	for c in rd.get_list("classes"):
		if str(c.tier) != "1":
			continue
		for f in ["keyAbility", "ability1", "ability2", "ability3", "heart", "soul", "ultimateAbility"]:
			var a := rd.find("abilities", "indexId", str(c.get(f, "")))
			if not a.is_empty():
				tier1 += 1
				if eff.has(str(a.trueAbilityId)):
					covered += 1
	eq(covered, tier1, "every tier 1 class ability has an entry (%d)" % tier1)
	# crafting abilities run themselves
	var s := {"kind": "craft", "name": "Sword", "type": "Blacksmithing", "hp": 30, "bonus": 5, "dice": 5, "points": 0, "used": [], "mods": [], "log": [], "ended": false}
	var dice := Dice.new(5)
	Crafting.class_craft(s, "Steady Craft II", eff["steady-craft-ii"].craft, dice)
	eq(int(s.points), 12, "Steady Craft II: 7 + 5")
	check(Crafting.class_craft(s, "Steady Craft II", eff["steady-craft-ii"].craft, dice).begins_with("!"), "once per craft")
	var before := int(s.points)
	Crafting.class_craft(s, "In The Zone", eff["in-the-zone"].craft, dice)
	var gained := int(s.points) - before
	check(gained >= 1 + 5 + 2 and gained <= 10 + 5 + 2, "In The Zone: d10 + 5 + 2 dice spent (%d)" % gained)
	var lw := {"kind": "craft", "name": "Potion", "type": "Alchemy", "hp": 30, "bonus": 0, "dice": 5, "points": 0, "used": ["basic"], "mods": [], "log": [], "ended": false}
	check(Crafting.class_craft(lw, "Light Work", eff["light-work"].craft, dice).begins_with("!"), "Light Work only as the first action")
	check(Crafting.class_craft(lw, "Overclock", eff["overclock"].craft, dice).begins_with("!"), "Overclock not for alchemy")
	# gathering abilities
	var g := {"kind": "gather", "dice": 5, "np": 30, "lp": 0, "need_np": 35, "need_lp": 15, "bonus": 4, "focus": 0, "die": 10, "used": [], "log": [], "ended": false}
	Crafting.class_gather(g, "Efficient Strike", eff["efficient-strike"].gather, dice)
	check(int(g.np) == 35 and int(g.lp) > 0, "Efficient Strike: NP topped up, the rest spills into LP (LP %d)" % int(g.lp))
	Crafting.class_gather(g, "Verdant Instinct", eff["verdant-instinct"].gather, dice)
	check((g.preroll as Array).size() == 2 and int(g.preroll[1]) >= 5 or int(g.preroll[0]) >= 5, "Verdant Instinct pre-rolls the next 2 strike dice (one at least 5)")


## Spirit Core = all EXP spent (rulebook), including EXP earned after creation; AutoBuilder makes
## complete characters for every role, at creation and as established characters.
func test_auto_builder_and_earned_spirit_core() -> void:
	var rd := RulesData.open()
	for role in AutoBuilder.ROLES:
		var b := AutoBuilder.make(rd, role, 11, "", "", {})
		check(b.is_complete(), "auto-built %s is complete" % role)
	var e := AutoBuilder.make(rd, "fighter", 3, "demon", "", {"exp": 2000, "ip": 2, "clim": 4000})
	check(e.is_complete(), "established auto-built fighter is complete")
	eq(e.spirit_core(), e.class_exp_spent() + mini(e.breakthrough_overspend(), maxi(0, 2000 - e.class_overspend())), "earned EXP spent counts in spirit core")
	check(e.spirit_core() > 2000, "established spirit core above a new character's")
	eq(e.clim_budget(), RulesConst.START_CLIM + int(e.bt_totals().clim) + 4000, "earned Clim counts for gear")



## Found by AI-vs-AI Quick Play runs (0.26.1): staffs / wands / guns are weapons at the table,
## generated fights leave out freak-HP monsters, random party names don't repeat.
func test_weapon_kinds_typical_monsters_unique_names() -> void:
	var rd := RulesData.open()
	for id in ["staff--two-handed-", "wand--one-handed-", "heavy-blade--two-handed-"]:
		check(Combat.is_weapon(rd.find("items", "itemId", id)), "%s is a weapon" % id)
	var b := AutoBuilder.make(rd, "mage", 5)
	var ws: Array = Combat.weapons_for(b.build(), rd).map(func(w): return str(w.name))
	check(ws.size() >= 2 and ws[0] != "Unarmed", "an auto-built mage has its staff to attack with: %s" % [ws])
	var mons := Encounter.typical(rd.get_list("monsters"))
	check(not mons.any(func(m): return str(m.name) == "Giant Prismatic Slime"), "the 250 HP Heroic F slime isn't a typical Heroic F")
	check(mons.size() > rd.get_list("monsters").size() * 0.8, "most monsters stay (%d)" % mons.size())
	check(not AiGm.monster_menu(rd).any(func(m): return str(m.name) == "Giant Prismatic Slime"), "the AI GM's spawn list leaves it out too")
	var taken := ["Nox Coldiron"]
	check(AutoBuilder.name_not_in(taken, 7) != "Nox Coldiron", "a second random hero gets another name")
## Scripted GM (no model): walks a Quick Play plan scene by scene - the hook with a social check,
## an obstacle's checks, the planned fight, its aftermath with an award, then the ending.
func test_scripted_gm_walks_a_run() -> void:
	var q := {"title": "T", "hook": "h", "premise": "rescue", "place": "Ashford", "seed": 4,
		"opts": {"difficulty": "easy", "tone": "grim", "wipe": "mercy"},
		"scenes": [{"name": "A", "kind": "village", "purpose": "talk", "enemies": [], "fought": false},
			{"name": "B", "kind": "forest", "purpose": "explore", "enemies": [], "fought": false},
			{"name": "C", "kind": "cave", "purpose": "boss", "enemies": [{"monster": "acolyte", "count": 2, "rank": "grunt"}], "fought": false}]}
	var names := ["Kael", "Lira"]
	var r := ScriptedGm.step(q, "A", names, {}, [], "Begin")
	check(str(r.narration).length() > 40, "scripted: an opening narration")
	eq(r.actions.size(), 1, "scripted: the hook asks one check")
	eq(str(r.actions[0].type), "check", "scripted: a check")
	eq(int(r.actions[0].dc), 10, "scripted: easy runs use DC 10")
	check(ScriptedGm.SOCIAL.has(str(r.actions[0].skill)), "scripted: a social skill")
	var again := ScriptedGm.step(q, "A", names, {}, [], "")
	eq(again.actions.size(), 0, "scripted: no new actions until the check is rolled")
	r = ScriptedGm.step(q, "A", names, {"Kael": "I ask about the tracks"}, ["Kael Insight: 14 vs DC 10, success"], "")
	check("Kael" in str(r.narration), "scripted: a player's line is answered")
	var types: Array = r.actions.map(func(x): return str(x.type))
	eq(types.slice(0, 1), ["scene"], "scripted: then on to the next scene")
	eq(types.filter(func(x): return x == "check").size(), 2, "scripted: the obstacle asks two checks")
	r = ScriptedGm.step(q, "B", names, {}, ["Kael Survival: 5 vs DC 10, failure", "Lira Perception: 4 vs DC 10, failure"], "")
	types = r.actions.map(func(x): return str(x.type))
	eq(types, ["scene", "fight"], "scripted: on to the boss, and the fight starts")
	q.scenes[2].fought = true
	r = ScriptedGm.step(q, "C", names, {}, [], "The fight is over. Describe the aftermath.")
	types = r.actions.map(func(x): return str(x.type))
	eq(types, ["award", "award", "finish"], "scripted: aftermath award, ending award, finish")
	eq(int(r.actions[0].exp), ScriptedGm.EXP_BOSS, "scripted: boss fights pay more")
	var r2 := ScriptedGm.step(q, "C", names, {}, [], "")
	var r3 := ScriptedGm.step(q, "C", names, {}, [], "")
	eq(str(r2.narration), str(r3.narration), "scripted: the same run reads the same (seeded)")


func test_model_presets_streaming_hybrid_text() -> void:
	# presets: older settings map to the new picker; each preset sets provider / address / key
	eq(ModelSetup.preset_of({"provider": "openai", "url": "https://api.groq.com/openai/v1"}), "fast", "a Groq address is the free fast API preset")
	eq(ModelSetup.preset_of({"provider": "openai", "url": "https://api.openai.com/v1"}), "best", "OpenAI is the best-story preset")
	eq(ModelSetup.preset_of({"provider": "openai", "url": "http://127.0.0.1:1234/v1"}), "custom", "LM Studio is Other")
	eq(ModelSetup.preset_of({"provider": "anthropic"}), "best", "Anthropic is the best-story preset")
	eq(ModelSetup.preset_of({"provider": "ollama"}), "ollama", "Ollama stays Ollama")
	var cf := {}
	ModelSetup.apply_preset(cf, "fast", "openrouter")
	check(cf.provider == "openai" and "openrouter.ai" in str(cf.url) and cf.key_name == "openrouter", "OpenRouter: OpenAI-style API, own key slot")
	ModelSetup.apply_preset(cf, "best")
	check(cf.provider == "anthropic" and cf.key_name == "anthropic", "best story defaults to Claude")
	eq(ModelSetup.key_name({"provider": "openai"}), "openai", "older settings keep their key")
	ModelSetup.apply_preset(cf, "builtin")
	check(cf.provider == "builtin" and BuiltinModel.MODELS.has(str(cf.model)), "built-in picks the quick model")
	var d := {}
	ModelSetup.defaults(d)
	check(d.split == "hybrid" and d.enemy_ai == "game", "new setups: Hybrid, the game plays enemy turns")
	# streaming lines from each kind of server
	eq(LlmClient.stream_piece("ollama", '{"message":{"content":"Hel"},"done":false}'), "Hel", "Ollama stream line")
	eq(LlmClient.stream_piece("openai", 'data: {"choices":[{"delta":{"content":"lo"}}]}'), "lo", "OpenAI stream line")
	eq(LlmClient.stream_piece("builtin", "data: [DONE]"), "", "end of an OpenAI stream")
	eq(LlmClient.stream_piece("anthropic", 'data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"!"}}'), "!", "Anthropic stream line")
	eq(LlmClient.stream_piece("anthropic", 'event: ping'), "", "Anthropic events are skipped")
	eq(LlmClient.split_url("https://api.groq.com/openai/v1/chat/completions"), {"host": "api.groq.com", "port": 443, "path": "/openai/v1/chat/completions", "tls": true}, "https address split")
	eq(LlmClient.split_url("http://127.0.0.1:39271/v1/chat/completions").port, 39271, "local port")
	eq(LlmClient.strip_think("<think>hmm</think> Hello"), "Hello", "reasoning dropped")
	eq(LlmClient.strip_think("Hi <think>still go"), "Hi", "unfinished reasoning dropped while streaming")
	# the narration of a JSON answer while it is still arriving
	eq(AiGm.partial_narration('{"narration": "The door cre'), "The door cre", "partial narration")
	eq(AiGm.partial_narration('{"narration": "A \\"word\\" here", "actions": ['), "A \"word\" here", "escapes in narration")
	eq(AiGm.partial_narration('{"actions": []'), "", "no narration yet")
	# Hybrid narration clean-up
	eq(AiGm.clean_narration("GM: The rain falls on the old road."), "The rain falls on the old road.", "label removed")
	eq(AiGm.clean_narration('{"narration": "Torches gutter in the hall.", "actions": []}'), "Torches gutter in the hall.", "JSON wrapper read")
	eq(AiGm.clean_narration("ok"), "", "too short to use")
	eq(AiGm.clean_narration("A drink, *the elixir of the crossroads*."), "A drink, the elixir of the crossroads.", "markdown emphasis removed")
	var txt := AiGm.narrate_text({"title": "The Taken", "hook": "Get them back."}, "Village", ["Ana"], {"Ana": "I ask around"}, ["Ana Insight: 17 vs DC 15, success"], "", "The elder sighs.", [{"type": "check", "who": "Ana", "skill": "Perception", "dc": 15}], [])
	check("The elder sighs." in txt and "Ana makes a Perception check" in txt and "17 vs DC 15" in txt, "the narrator gets the draft, the roll and the next check")
	# built-in model files
	check(BuiltinModel.MODELS["qwen3-1.7b"].size > 1000000000 and str(BuiltinModel.ENGINE.url).ends_with("vulkan-x64.zip"), "built-in model + engine pinned")
	eq(BuiltinModel.gb(1107409472), "1.0 GB", "sizes shown in GB")


func test_quick_play_part2_endless_adaptive_sizing() -> void:
	var rd := RulesData.open()
	var pc := AutoBuilder.sheet(Pregens.make(rd, 0))
	var q := QuickRun.plan(rd, [pc, pc], {"difficulty": "adaptive", "focus": "mix", "wipe": "mercy", "tone": "heroic", "length": "endless"}, 11)
	eq(QuickRun.ratio(q), 1.0, "adaptive starts at Normal")
	check(q.scenes.all(func(s): return int(s.arc) == 0), "the first adventure is arc 0")
	# adaptive: harder after an easy win, softer after a near wipe / a wipe, within limits
	check("harder" in QuickRun.adapt(q, 0.9, 0.0, false), "an easy win makes the next fights harder")
	check(QuickRun.ratio(q) > 1.1, "ratio went up (%.2f)" % QuickRun.ratio(q))
	var up := QuickRun.ratio(q)
	check("easier" in QuickRun.adapt(q, 0.2, 0.5, false), "a near wipe makes them easier")
	check(QuickRun.ratio(q) < up, "ratio went down")
	for i in 20:
		QuickRun.adapt(q, 0.0, 1.0, true)
	eq(QuickRun.ratio(q), QuickRun.ADAPT_MIN, "never below the floor")
	eq(QuickRun.adapt(q, 0.5, 0.25, false), "", "a middling fight changes nothing")
	var fixed := QuickRun.plan(rd, [pc], {"difficulty": "hard", "focus": "mix", "wipe": "mercy", "tone": "heroic"}, 3)
	eq(QuickRun.adapt(fixed, 1.0, 0.0, false), "", "fixed difficulty doesn't adapt")
	# fights sized to the party that's there: a friend drops in -> a bigger fight
	q.adapt = 1.0
	var fight: Dictionary = q.scenes.filter(func(s): return str(s.purpose) == "fight")[0]
	var n_before: int = fight.enemies.reduce(func(acc, e): return acc + int(e.count), 0)
	check(not QuickRun.size_fight(rd, q, fight, 2, QuickRun.party_sc([pc, pc])), "same party: the planned fight stays")
	check(QuickRun.size_fight(rd, q, fight, 4, QuickRun.party_sc([pc, pc])), "two friends joined: the fight is rebuilt")
	var n_after: int = fight.enemies.reduce(func(acc, e): return acc + int(e.count), 0)
	check(n_after > n_before, "more enemies for 4 heroes (%d -> %d)" % [n_before, n_after])
	fight.fought = true
	check(not QuickRun.size_fight(rd, q, fight, 6, 1000), "a fought fight is never rebuilt")
	# endless: the next adventure
	var names_before: Array = q.scenes.map(func(s): return str(s.name))
	var first_premise := str(q.premise)
	var fresh := QuickRun.next_arc(rd, q, [pc, pc], 99)
	check(fresh.size() >= 3 and int(q.arc) == 1 and fresh.all(func(s): return int(s.arc) == 1), "a new adventure: arc 1 with its own scenes")
	check(str(q.premise) != first_premise, "a different premise (%s after %s)" % [q.premise, first_premise])
	check(fresh.all(func(s): return not str(s.name) in names_before), "scene names stay unique")
	eq(QuickRun.arc_scenes(q).size(), fresh.size(), "the current adventure's scenes")
	var pt := QuickRun.plan_text(q, str(fresh[0].name))
	check("adventure 2" in pt and not str(names_before[0]) in pt and "downtime" in pt, "the GM sees only the current adventure, and that downtime follows")
	# the scripted GM ends the adventure with "finish" (the director turns it into downtime)
	var last: Dictionary = fresh[fresh.size() - 1]
	q.script = {str(q.scenes.size() - 1): "fighting"}
	last.fought = true
	var out := ScriptedGm.step(q, str(last.name), ["Ana"], {}, [], "The fight is over.")
	check(out.actions.any(func(a): return str(a.type) == "finish"), "the last scene of an adventure finishes it")
	check(QuickRun.endless(q) and not QuickRun.endless(fixed), "endless runs are told apart")


## Water, depth and flight (user's choices 2026-12-03): shallow = difficult, deep = swim (depth in
## ft), dive / climb in 5 ft steps, 3D distance, breath 3 + Toughness rounds then 10 a round,
## non-swimmers sink 5 ft on a failed Athletics check, flyers drop 20 ft when hit.
func test_water_and_air() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(12, 8)
	for x in range(4, 9):
		for y in range(0, 8):
			s.map.set_terrain(Vector2i(x, y), BattleMap.T.WATER)
	s.map.set_depth(Vector2i(6, 2), 30)
	s.map.set_terrain(Vector2i(3, 2), BattleMap.T.SHALLOW)
	eq(s.map.depth_at(Vector2i(5, 2)), 10, "deep water is 10 ft by default")
	eq(s.map.depth_at(Vector2i(6, 2)), 30, "a painted depth")
	eq(s.map.depth_at(Vector2i(3, 2)), 0, "shallow water has no depth")
	check(BattleMap.T.SHALLOW in BattleMap.COSTLY, "shallow water is difficult terrain")
	var m2 := BattleMap.from_dict(s.map.to_dict())
	eq(m2.depth_at(Vector2i(6, 2)), 30, "depth is saved with the map")
	var mk := func(race: String, sub: String, bts: Array) -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race(race)
		b.subrace_id = sub
		for x in bts:
			b.add_breakthrough(x)
		return b.build()
	var hum := s.add_token({"name": "Hum", "kind": "pc", "side": "party", "cell": [6, 2], "hp": 50, "max_hp": 50})
	var fish := s.add_token({"name": "Fish", "kind": "pc", "side": "party", "cell": [5, 4], "hp": 50, "max_hp": 50})
	var bird := s.add_token({"name": "Bird", "kind": "pc", "side": "party", "cell": [1, 1], "hp": 50, "max_hp": 50, "flying": true})
	var foe := s.add_token({"name": "Acolyte", "kind": "monster", "side": "enemy", "cell": [1, 2], "hp": 30, "max_hp": 30, "monster": "acolyte"})
	var c := Combat.new(s, Dice.new(7), rd, {int(hum.id): mk.call("human", "", []), int(fish.id): mk.call("human", "", []),
		int(bird.id): mk.call("human", "", [])})
	fish.conditions = {"fins": {"value": 20, "until": -1}}
	check(c.in_deep_water(hum), "a human in deep water")
	eq(c.swim_speed(hum), 0, "a plain human can't swim")
	eq(c.swim_speed(fish), 20, "Current Fins: swim speed 20")
	eq(c.speed_of(fish), 20, "in deep water the swim speed replaces walking speed")
	check(c.needs_swim_check(hum), "a non-swimmer in deep water makes an Athletics check")
	check(not c.needs_swim_check(fish), "a swimmer doesn't")
	eq(c.height_cost(hum, -5), 10, "a non-swimmer pays double to dive")
	eq(c.height_cost(fish, -5), 5, "a swimmer pays 5 ft per 5 ft")
	# diving: the bottom is one body-height above the floor (30 ft deep, Medium: 25 ft)
	eq(c.max_depth(hum), 25, "30 ft water: a Medium creature can go 25 ft down")
	c.change_height(hum, -20)
	eq(int(hum.get("depth", 0)), 20, "dived 20 ft")
	check(not c.height_check(hum, -10).ok, "can't dive past the bottom")
	check(not c.height_check(fish, 5).ok, "already at the surface")
	c.sink(hum)
	eq(int(hum.depth), 25, "sinking 5 ft")
	c.sink(hum)
	eq(int(hum.depth), 25, "can't sink past the bottom")
	check(not c.needs_swim_check(hum), "on the bottom: nothing more to sink")
	# 3D distance: 25 ft under vs a fish at the surface 2 squares away
	eq(c.distance_ft(hum, fish), 25, "distance counts depth (max of the gaps)")
	# breath: 3 + Toughness rounds, then 10 true damage a round
	var lim := c.breath_limit(hum)
	check(lim >= 3, "hold your breath for at least 3 rounds")
	for i in lim:
		c.breath_tick(hum)
	eq(int(hum.hp), 50, "holding breath: no damage yet")
	c.breath_tick(hum)
	eq(int(hum.hp), 40, "out of breath: 10 true damage")
	# moving into shallower water lifts you; leaving the water puts you at the surface
	hum.cell = [5, 2]
	c.settle_depth(hum)
	eq(int(hum.get("depth", 0)), 5, "into 10 ft water: rises to 5 ft under")
	hum.cell = [2, 2]
	c.settle_depth(hum)
	eq(int(hum.get("depth", 0)), 0, "out of the water: at the surface")
	check(not hum.has("breath"), "breathing again resets the count")
	c.breath_tick(hum)
	eq(int(hum.hp), 40, "out of the water: no drowning")
	# amphibious / Water II breathe
	fish.conditions["water_type"] = {"value": 0, "until": -1}
	check(c.water_breather(fish), "Water II type breathes under water")
	eq(c.swim_speed(fish), 40, "Water II type swims at twice their speed")
	# flying: 5 ft steps, 3D distance, a hit drops you 20 ft
	check(c.is_flying(bird), "flying flag")
	check(not c.height_check(bird, -5).ok, "can't fly below the ground")
	c.change_height(bird, 30)
	eq(int(bird.elev), 30, "flew 30 ft up")
	eq(c.distance_ft(bird, foe), 30, "30 ft up over an adjacent foe: 30 ft away")
	c.dmg_source = foe
	c.flight_drop(bird)
	eq(int(bird.elev), 10, "hit by a ground creature: drops 20 ft")
	c.dmg_source = {}
	c.flight_drop(bird)
	check(not bird.has("elev") and not c.is_flying(bird), "knocked to the ground: no longer flying")
	check(c.has_cond(bird, "root"), "knocked down: rooted")
	bird.flying = true
	bird.erase("conditions")
	bird.elev = 40
	var hawk := s.add_token({"name": "Hawk", "kind": "monster", "side": "enemy", "cell": [2, 1], "hp": 30, "max_hp": 30, "monster": "acolyte", "flying": true})
	c.dmg_source = hawk
	c.flight_drop(bird)
	eq(int(bird.elev), 40, "hit by a flying creature: no drop")
	c.dmg_source = {}
	check(not c.in_deep_water(bird), "a flyer over water isn't in it")
	bird.cell = [6, 2]
	check(not c.in_deep_water(bird), "flying over deep water")


## Edge cases round 3 (2026-12-03): water, depth and flight combos (rulings 36+ in the report).
func test_edge_case_round3() -> void:
	var rd := RulesData.open()
	var bld := func(race: String, sub: String, bts: Array) -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race(race)
		b.subrace_id = sub
		for x in bts:
			b.add_breakthrough(x)
		return b.build()
	var s := TableState.new()
	s.map = BattleMap.new(16, 12)
	for x in range(8, 16):
		for y in range(0, 12):
			s.map.set_terrain(Vector2i(x, y), BattleMap.T.WATER)
			s.map.set_depth(Vector2i(x, y), 30)
	var mk := func(name: String, cell: Array, side := "party") -> Dictionary:
		return s.add_token({"name": name, "kind": "pc", "side": side, "cell": cell, "hp": 60, "max_hp": 60, "mana": 9})
	var harpy: Dictionary = mk.call("Zephyr", [1, 1])
	var plain_harpy: Dictionary = mk.call("Harpy", [1, 3])
	var pixie: Dictionary = mk.call("Flit", [1, 5])
	var liz: Dictionary = mk.call("Scales", [9, 1])
	var webb: Dictionary = mk.call("Webb", [9, 4])
	var tide: Dictionary = mk.call("Tide", [9, 7])
	var brine: Dictionary = mk.call("Brine", [12, 7])
	var ryu: Dictionary = mk.call("Ryu", [1, 9])
	var lance: Dictionary = mk.call("Lance", [4, 5])
	var foe := s.add_token({"name": "Acolyte", "kind": "monster", "side": "enemy", "cell": [4, 6], "hp": 40, "max_hp": 40, "monster": "acolyte"})
	var high := s.add_token({"name": "High", "kind": "monster", "side": "enemy", "cell": [3, 9], "hp": 40, "max_hp": 40, "monster": "acolyte", "flying": true, "elev": 40})
	var low := s.add_token({"name": "Low", "kind": "monster", "side": "enemy", "cell": [3, 10], "hp": 40, "max_hp": 40, "monster": "acolyte", "flying": true, "elev": 20})
	var c := Combat.new(s, Dice.new(5), rd, {int(harpy.id): bld.call("chimera", "harpy", ["skilled-flier"]),
		int(plain_harpy.id): bld.call("chimera", "harpy", []), int(pixie.id): bld.call("fae", "pixie", []),
		int(liz.id): bld.call("chimera", "lizardfolk", ["racial-flight"]), int(webb.id): bld.call("chimera", "spiderfolk", ["arachne--spiderfolk-"]),
		int(tide.id): bld.call("fae", "selkie", []), int(brine.id): bld.call("human", "", []),
		int(ryu.id): bld.call("youkai", "ryujin", ["celestial-dragon--ryujin-"]), int(lance.id): bld.call("human", "", [])})
	var abl := Abilities.new(c)
	var card := func(id: String) -> Dictionary:
		return abl.card(rd.find("abilities", "trueAbilityId", id))
	# 36 Skilled Flier: 3 mana instead of the 20 ft drop, until the start of their next turn
	for t in [harpy, plain_harpy]:
		c.add_condition(t, "fly", 0)
		t.elev = 30
	c.flight_drop(harpy)
	eq(int(harpy.elev), 30, "Skilled Flier: no height lost")
	eq(int(harpy.mana), 6, "Skilled Flier: costs 3 mana")
	c.flight_drop(harpy)
	check(int(harpy.elev) == 30 and int(harpy.mana) == 6, "Skilled Flier: lasts until their next turn (no second payment)")
	c.flight_drop(plain_harpy)
	eq(int(plain_harpy.elev), 10, "a plain Harpy drops 20 ft")
	# 37 Flight ends within 5 ft of the ground; hoverers stay up
	plain_harpy.elev = 5
	c.end_low_flight(plain_harpy)
	check(not c.has_cond(plain_harpy, "fly") and not plain_harpy.has("elev"), "Flight: ending a move within 5 ft of the ground lands you")
	c.add_condition(pixie, "fly", 1)
	pixie.elev = 5
	c.end_low_flight(pixie)
	check(c.has_cond(pixie, "fly"), "Pixie Flight hovers: it doesn't end near the ground")
	# 38 hovering isn't flying: no drop, not a Downburst / Weight of the World target
	c.flight_drop(pixie)
	eq(int(pixie.elev), 5, "hovering (5 ft): damage doesn't drop you")
	var down: Dictionary = card.call("downburst")
	check(not abl.valid_target(foe, pixie, down, {}).ok, "Downburst can't target a hovering pixie")
	pixie.elev = 25
	check(abl.valid_target(foe, pixie, down, {}).ok, "Downburst can target her flying at 25 ft")
	pixie.elev = 5
	check(not abl.valid_target(foe, pixie, card.call("weight-of-the-world"), {}).ok, "Weight of the World can't target a hoverer")
	# 39 Downburst's fall can't be negated (Glide doesn't help)
	plain_harpy.elev = 40
	c.add_condition(plain_harpy, "fly", 0)
	c.add_condition(plain_harpy, "glide", 0)
	var hp0 := int(plain_harpy.hp)
	abl.apply_effects(foe, plain_harpy, [{"plummet": true}], {})
	check(not plain_harpy.has("elev") and not c.is_flying(plain_harpy), "Downburst: plummets to the ground")
	check(int(plain_harpy.hp) < hp0 and c.has_cond(plain_harpy, "glide"), "Downburst: fall damage even with Glide (not used up)")
	# 40 the Fly spell doubles speed while flying
	var sp0 := c.speed_of(ryu)
	c.add_condition(ryu, "fly", 2)
	eq(c.speed_of(ryu), sp0 * 2, "Fly: movement speed doubled")
	c.remove_condition(ryu, "fly")
	# 41 a flyer over water dives in, swims, surfaces and takes off again
	c.add_condition(liz, "fly", 0)
	check(c.in_deep_water(liz), "a flyer at 0 ft over deep water is in it")
	check(c.height_check(liz, -10).ok, "and may dive")
	c.change_height(liz, -10)
	eq(int(liz.get("depth", 0)), 10, "Amphibious lizardfolk dived 10 ft")
	check(c.water_breather(liz) and c.swim_speed(liz) > 0, "Amphibious: swims and breathes")
	check(not c.height_check(liz, 20).ok, "can't fly straight out from 10 ft under")
	c.change_height(liz, 10)
	c.change_height(liz, 15)
	eq(int(liz.get("elev", 0)), 15, "surfaced, then flew 15 ft up")
	check(not c.needs_swim_check(liz), "flying: no swim check")
	# 42 Arachne: -10 swimming checks, Large (the bottom is 10 ft higher), not a flying mount
	eq(c.swim_check_mod(webb), -10, "Arachne: -10 to swimming checks")
	webb.size = "Large"
	eq(c.max_depth(webb), 20, "Large in 30 ft water: down to 20 ft")
	check(c.counts_mounted(webb), "Arachne counts as mounted")
	webb.elev = 30
	check(str(abl.check(webb, card.call("aerial-crashdown")).why).contains("flying mount"), "but Aerial Crashdown needs a flying mount")
	webb.erase("elev")
	# 43 Selkie: swim speeds don't add - the best one counts
	var land := int(c.profile(tide).get("speed", 20))
	eq(c.swim_speed(tide), maxi(30, land), "Aquatic Fae: swim 30")
	c.add_condition(tide, "shark", 0)
	eq(c.swim_speed(tide), maxi(30, land), "Shark Elixir on top: still the best one, not the sum")
	tide.effects = [{"id": "seal-cloak", "name": "Seal Cloak", "kind": "form"}]
	eq(c.swim_speed(tide), 80, "Seal Form: swim 80")
	tide.cell = [2, 7]
	eq(c.speed_of(tide), 5, "Seal Form on land: 5 ft")
	tide.flying = true
	check(c.speed_of(tide) > 5, "Falcon Elixir in Seal Form flies at the normal speed")
	tide.erase("flying")
	# 44 Breathing Mask: air under water, still sinks
	c.add_condition(brine, "air_supply", 0)
	check(c.water_breather(brine), "Breathing Mask: breathes under water")
	check(c.needs_swim_check(brine), "but a non-swimmer still makes the swim check")
	brine.depth = 20
	c.breath_tick(brine)
	check(not brine.has("breath"), "no breath counted with the mask")
	# 45 a cone reaches as high as it is long
	var cone := {"shape": "cone", "length": 30, "angle": 60}
	var hits: Array = abl.area_hits(ryu, card.call("dragon-s-breath"), cone, Vector2i(5, 9))
	check(not hits.has(high), "Dragon's Breath (30 ft cone): a flyer 40 ft up is out of it")
	low.cell = [3, 9]
	high.cell = [2, 10]
	hits = abl.area_hits(ryu, card.call("dragon-s-breath"), cone, Vector2i(5, 9))
	check(hits.has(low), "a flyer 20 ft up inside the cone is hit")
	# 46 Skydive: must be airborne; enemy below within 5 ft sideways; Power Jump lifts you 60 ft
	var dive: Dictionary = card.call("skydive")
	check(str(abl.check(lance, dive).why).contains("airborne"), "Skydive on the ground: must be airborne")
	abl.apply_effects(lance, lance, [{"elev": 60}, {"cond": "jumping", "until": ""}], {})
	eq(int(lance.get("elev", 0)), 60, "Power Jump: 60 ft up")
	check(abl.valid_target(lance, foe, dive, {}).ok, "Skydive: the enemy 60 ft below, 5 ft sideways, is in range")
	check(not abl.valid_target(lance, foe, card.call("cloud-piercing-claw"), {}).ok, "a 5 ft melee ability can't reach 60 ft down")


## Edge cases round 4 (2026-12-03): forced movement off ledges / into pits / into water, riders and
## mounts in the air and water, Aerial Staffs and airships as flyers.
func test_forced_mounts_air_round4() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(16, 10)
	for x in range(2, 6):
		for y in range(0, 4):
			s.heights["%d,%d" % [x, y]] = 20          # a 20 ft ledge
	s.heights["9,5"] = -30                            # a 30 ft pit
	for x in range(11, 16):
		for y in range(0, 10):
			s.map.set_terrain(Vector2i(x, y), BattleMap.T.WATER)
	var mk := func() -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race("human")
		return b.build()
	var pc := func(nm: String, cell: Array) -> Dictionary:
		return s.add_token({"name": nm, "kind": "pc", "side": "party", "cell": cell, "hp": 60, "max_hp": 60})
	var foe := func(nm: String, cell: Array) -> Dictionary:
		return s.add_token({"name": nm, "kind": "monster", "side": "enemy", "cell": cell, "hp": 300, "max_hp": 300, "monster": "acolyte"})
	var hero: Dictionary = pc.call("Hero", [4, 2])
	var rider: Dictionary = pc.call("Rider", [7, 8])
	var flier: Dictionary = pc.call("Flier", [1, 8])
	var chars := {int(hero.id): mk.call(), int(rider.id): mk.call(), int(flier.id): mk.call()}
	var c := Combat.new(s, Dice.new(11), rd, chars)
	var abl := Abilities.new(c)
	# 1. Push off the ledge: knocked off, not jumping = the full 20 ft
	var a1: Dictionary = foe.call("Ledge", [5, 2])
	var r1 := c.push(hero, a1, false)
	check(bool(r1.moved), "Push: moved off the ledge")
	eq(TableState.cell_of(a1), Vector2i(6, 2), "Push: one square away from the pusher")
	check(int(a1.hp) < 300, "knocked off a 20 ft ledge: fall damage (got %d HP)" % int(a1.hp))
	check(not bool(a1.get("prone", false)), "a 20 ft fall doesn't knock prone")
	check(" ".join(r1.lines).contains("20 ft drop"), "the log names the drop")
	# 2. Knockback into a cliff face (a 20 ft rise) stops like a wall: fall damage for the rest
	var a2: Dictionary = foe.call("Cliff", [7, 1])
	var u2: Dictionary = foe.call("Shover", [8, 1])
	var l2 := abl._knockback(u2, a2, 20)
	eq(TableState.cell_of(a2), Vector2i(6, 1), "knocked back 5 ft, then the 20 ft rise blocks it")
	check(" ".join(l2).contains("blocked"), "the cliff face counts as blocked")
	check(int(a2.hp) < 300, "blocked: fall damage for the 15 ft it couldn't move")
	# 3. Knocked into a 30 ft pit: fall damage and prone
	var a3: Dictionary = foe.call("Pit", [8, 5])
	var u3: Dictionary = foe.call("Pusher3", [7, 5])
	abl._knockback(u3, a3, 5)
	eq(TableState.cell_of(a3), Vector2i(9, 5), "knocked into the pit square")
	check(int(a3.hp) < 300 and bool(a3.get("prone", false)), "a 30 ft fall: damage and prone")
	# 4. Pushed into deep water: at the surface, a non-swimmer must check at the end of its turn
	var a4: Dictionary = pc.call("Splash", [10, 7])
	chars[int(a4.id)] = mk.call()
	var u4: Dictionary = foe.call("Pusher4", [9, 7])
	var l4 := abl._knockback(u4, a4, 5)
	eq(TableState.cell_of(a4), Vector2i(11, 7), "knocked into the lake")
	check(c.in_deep_water(a4) and int(a4.get("depth", 0)) == 0, "in deep water, at the surface")
	check(c.needs_swim_check(a4), "a non-swimmer knocked in must make the swim check")
	check(" ".join(l4).contains("deep water"), "the log says so")
	eq(int(a4.hp), 60, "water at ground level: no fall")
	# a diver knocked into shallower water is lifted to the new bottom
	a4.depth = 5
	var u4b: Dictionary = foe.call("Pusher4b", [12, 7])
	abl._knockback(u4b, a4, 5)
	eq(TableState.cell_of(a4), Vector2i(10, 7), "knocked out of the lake")
	eq(int(a4.get("depth", 0)), 0, "out of the water: no depth left")
	# 5. A flyer knocked toward the ledge flies over it: no cliff face in the air
	var a5: Dictionary = foe.call("Bird", [7, 3])
	a5.flying = true
	a5.elev = 30
	var u5: Dictionary = foe.call("Pusher5", [8, 3])
	abl._knockback(u5, a5, 10)
	eq(TableState.cell_of(a5), Vector2i(5, 3), "a flyer 30 ft up isn't stopped by a 20 ft rise")
	eq(int(a5.hp), 300, "no fall for a flyer")
	# 6. Riders: a forced move on the rider alone throws them from the saddle
	var horse := s.add_token({"name": "Horse", "kind": "mount", "side": "party", "cell": [6, 7], "size": "Large", "hp": 30, "max_hp": 30,
		"custom": Mounts.custom_block(Mounts.stats(rd.find("items", "name", "Horse"))), "owner_token": int(rider.id)})
	rider.cell = [6, 7]
	rider.mount = int(horse.id)
	horse.rider = int(rider.id)
	var u6: Dictionary = foe.call("Pusher6", [5, 7])
	abl._knockback(u6, rider, 5)
	check(not rider.has("mount") and not horse.has("rider"), "knocked back alone: off the horse")
	check(not s.cells_of(horse).has(TableState.cell_of(rider)), "the rider ends on a free square, not on the horse")
	eq(TableState.cell_of(horse), Vector2i(6, 7), "the horse stays put")
	# 7. A forced move on the mount carries the rider with it
	rider.cell = [6, 7]
	rider.mount = int(horse.id)
	horse.rider = int(rider.id)
	abl._knockback(u6, horse, 5)
	eq(TableState.cell_of(horse), Vector2i(7, 7), "the horse is knocked back")
	eq(TableState.cell_of(rider), TableState.cell_of(horse), "the rider moves along")
	check(rider.has("mount"), "still riding")
	# 8. Thrown from a flying mount 30 ft up: the rider falls, the mount stays in the air
	var peg := s.add_token({"name": "Pegasus", "kind": "mount", "side": "party", "cell": [1, 6], "size": "Large", "hp": 45, "max_hp": 45,
		"custom": Mounts.custom_block(Mounts.stats(rd.find("items", "name", "Pegasus"))), "flying": true, "elev": 30, "owner_token": int(flier.id)})
	flier.cell = [1, 6]
	flier.mount = int(peg.id)
	peg.rider = int(flier.id)
	check(c.is_flying(flier) and c.z_of(flier) == 30, "the rider is flying 30 ft up on the pegasus")
	# (the height row: a rider flies its mount down)
	check(c.height_check(flier, -10).ok, "a rider on a flying mount can fly it down")
	var u8: Dictionary = foe.call("Pusher8", [0, 6])
	abl._knockback(u8, flier, 5)
	check(not flier.has("mount"), "knocked off the pegasus")
	check(int(flier.hp) < 60 and bool(flier.get("prone", false)), "fell 30 ft: damage and prone")
	check(bool(peg.get("flying", false)) and int(peg.get("elev", 0)) == 30, "the pegasus stays up (mounts take no actions of their own)")
	# 9. Grapple pulled apart: the grapple ends
	var g1: Dictionary = foe.call("Grappler", [13, 3])
	var g2: Dictionary = foe.call("Held", [14, 3])
	g1.grappling = int(g2.id)
	g2.grappled_by = int(g1.id)
	var u9: Dictionary = foe.call("Pusher9", [13, 2])
	abl._knockback(u9, g1, 10)
	check(not g1.has("grappling") and not g2.has("grappled_by"), "pulled apart: the grapple ends")
	# 10. A flying mount slain in the air: the rider falls its height (and is prone)
	flier.erase("prone")
	flier.hp = 60
	flier.cell = [1, 6]
	flier.mount = int(peg.id)
	peg.rider = int(flier.id)
	c.apply_damage(peg, 500, true)
	check(bool(peg.get("dead", false)), "the pegasus is slain")
	check(not flier.has("mount") and int(flier.hp) < 60 and bool(flier.get("prone", false)), "its rider falls 30 ft and is prone")
	eq(TableState.cell_of(flier), Vector2i(1, 6), "slain mount: the rider lands in their square")
	check(int(peg.get("elev", 0)) == 0, "the body falls too")
	# 11. Downed in the air: the flyer falls out of the sky
	var hb := s.add_token({"name": "Hawk", "kind": "pc", "side": "party", "cell": [8, 9], "hp": 10, "max_hp": 60, "elev": 40})
	chars[int(hb.id)] = mk.call()
	hb.conditions = {"fly": {"value": 0, "until": -1}}
	c.apply_damage(hb, 15, true)
	check(bool(hb.get("downed", false)), "Hawk is downed")
	check(int(hb.get("elev", 0)) == 0 and not c.is_flying(hb), "downed: falls to the ground")
	check(int(hb.hp) < -5, "and takes fall damage (40 ft, minus the 20 ft the hit already dropped it)")
	# 12. A downed rider falls from the saddle
	rider.cell = TableState.cell_of(horse)
	rider.mount = int(horse.id)
	horse.rider = int(rider.id)
	rider.hp = 5
	c.apply_damage(rider, 10, true)
	check(not rider.has("mount") and not horse.has("rider"), "a downed rider falls from the saddle")
	# 13. A ridden mount in deep water: it stays at the surface; treads water on its rider's turn
	s.map.set_depth(Vector2i(12, 1), 30)
	var boat := s.add_token({"name": "Swimmer", "kind": "pc", "side": "party", "cell": [12, 1], "hp": 60, "max_hp": 60})
	chars[int(boat.id)] = mk.call()
	var h2 := s.add_token({"name": "Horse2", "kind": "mount", "side": "party", "cell": [12, 1], "size": "Large", "hp": 30, "max_hp": 30,
		"custom": Mounts.custom_block(Mounts.stats(rd.find("items", "name", "Horse"))), "owner_token": int(boat.id)})
	boat.mount = int(h2.id)
	h2.rider = int(boat.id)
	check(c.needs_swim_check(h2), "a ridden horse in deep water makes the swim check")
	check(not c.needs_swim_check(boat), "its rider doesn't")
	check(str(c.height_check(boat, -5).why).contains("surface"), "a ridden mount can't dive")
	# a mount under water uses its breath on its rider's turn
	h2.depth = 5
	c.breath_tick(h2)
	eq(int(h2.get("breath", 0)), 1, "a sunken mount holds its breath")
	c.throw_rider(boat, "the mount goes under")
	check(not boat.has("mount") and c.in_deep_water(boat), "the mount goes under: its rider is in the water beside it")
	# 14. Aerial Staff riders fly; no Flight-trait drop; brought down = the staff is stowed
	var st := s.add_token({"name": "Staffer", "kind": "pc", "side": "party", "cell": [8, 0], "hp": 60, "max_hp": 60, "elev": 30,
		"staff": {"mode": "aerial", "shield_left": 0}})
	chars[int(st.id)] = mk.call()
	check(c.is_flying(st), "an Aerial Staff rider is flying")
	c.dmg_source = {}
	eq(c.flight_drop(st).size(), 0, "a staff doesn't drop 20 ft when hit (airship rules, no written drop)")
	c.ground(st)
	check(not st.has("staff") and not c.is_flying(st), "brought to the ground: the staff lands")
	# 15. Airships fly; a Gargantuan ship covers 20x20 ft
	var ship := s.add_token({"name": "Ship", "kind": "airship", "side": "enemy", "cell": [0, 0], "size": "Gargantuan", "hp": 50, "max_hp": 50, "shield": 0})
	check(c.is_flying(ship), "an airship is flying")
	eq(s.cells_of(ship).size(), 16, "Gargantuan: 4x4 squares")
	c.apply_damage(ship, 60)
	check(not c.is_flying(ship), "a crashed airship no longer flies")


## Edge cases round 4 rulings 47-60 with the round 4 characters' abilities (Slam, Wind Blast,
## Downburst) on mounts, staffs and ledges.
func test_edge_case_round4() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(16, 10)
	for x in range(0, 4):
		for y in range(0, 10):
			s.heights["%d,%d" % [x, y]] = 30
	var mkc := func() -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race("human")
		return b.build()
	var mk := func(name: String, cell: Array) -> Dictionary:
		return s.add_token({"name": name, "kind": "pc", "side": "party", "cell": cell, "hp": 60, "max_hp": 60, "mana": 9})
	var bram: Dictionary = mk.call("Bram", [2, 1])
	var aurelia: Dictionary = mk.call("Aurelia", [8, 4])
	var wren: Dictionary = mk.call("Wren", [12, 7])
	var drake: Dictionary = mk.call("Drake", [12, 2])
	var c := Combat.new(s, Dice.new(9), rd, {int(bram.id): mkc.call(), int(aurelia.id): mkc.call(), int(wren.id): mkc.call(), int(drake.id): mkc.call()})
	var abl := Abilities.new(c)
	var card := func(id: String) -> Dictionary:
		return abl.card(rd.find("abilities", "trueAbilityId", id))
	var foe := func(nm: String, cell: Array) -> Dictionary:
		return s.add_token({"name": nm, "kind": "monster", "side": "enemy", "cell": cell, "hp": 300, "max_hp": 300, "monster": "acolyte"})
	# 47: Slam off a 30 ft ledge: knocked off = the full 30 ft (damage + prone), not a jump
	var f1: Dictionary = foe.call("Edge", [3, 1])
	abl.apply_effects(bram, f1, [{"push": 5}], {})
	eq(TableState.cell_of(f1), Vector2i(4, 1), "Slam: off the ledge")
	check(int(f1.hp) < 300 and bool(f1.get("prone", false)), "47: knocked off 30 ft: the full fall, prone")
	# 48: a cliff face blocks a knockback toward it; the rest is fall damage
	var f2: Dictionary = foe.call("Wall", [5, 5])
	var shover: Dictionary = foe.call("Shover", [6, 5])
	var l2 := abl.apply_effects(shover, f2, [{"push": 20}], {})
	eq(TableState.cell_of(f2), Vector2i(4, 5), "48: one square, then the 30 ft rise stops it")
	check(" ".join(l2).contains("blocked") and int(f2.hp) < 300, "48: blocked = fall damage for the rest")
	# 51: Wind Blast a pegasus rider 30 ft up out of the saddle; the pegasus stays up
	var peg := s.add_token({"name": "Pegasus", "kind": "mount", "side": "party", "cell": [8, 4], "size": "Large", "hp": 45, "max_hp": 45,
		"custom": Mounts.custom_block(Mounts.stats(rd.find("items", "name", "Pegasus"))), "flying": true, "elev": 30, "owner_token": int(aurelia.id)})
	aurelia.mount = int(peg.id)
	peg.rider = int(aurelia.id)
	var tempest: Dictionary = foe.call("Tempest", [7, 4])
	abl.apply_effects(tempest, aurelia, [{"push": 20}], {})
	check(not aurelia.has("mount") and int(aurelia.hp) < 60, "51: blown out of the saddle: falls 30 ft")
	check(int(peg.get("elev", 0)) == 30 and bool(peg.get("flying", false)), "51: the pegasus stays in the air")
	# 55: jumping off in the air counts the fall 30 ft lower
	aurelia.hp = 60
	aurelia.erase("prone")
	aurelia.cell = (peg.cell as Array).duplicate()
	aurelia.mount = int(peg.id)
	peg.rider = int(aurelia.id)
	c.throw_rider(aurelia, "jumps off", false, false, true)
	eq(int(aurelia.hp), 60, "55: jumping off from 30 ft: counts as 0 ft, no damage")
	# the pegasus hit by a ground attacker loses 20 ft (In flight vulnerability) and carries its rider
	aurelia.cell = (peg.cell as Array).duplicate()
	aurelia.mount = int(peg.id)
	peg.rider = int(aurelia.id)
	c.dmg_source = foe.call("Archer", [9, 9])
	c.apply_damage(peg, 5)
	eq(int(peg.get("elev", 0)), 10, "In flight vulnerability: the pegasus drops 20 ft")
	eq(c.z_of(aurelia), 10, "its rider goes down with it")
	c.apply_damage(peg, 5)
	check(not bool(peg.get("flying", false)) and c.has_cond(peg, "root"), "at the ground: rooted, can't fly")
	check(aurelia.has("mount"), "the rider stays in the saddle (the mount landed, it wasn't slain)")
	c.dmg_source = {}
	# 57: Wren on an Aerial Staff 30 ft up: flying for Downburst, no 20 ft drop; brought down = staff stowed
	wren.staff = {"mode": "aerial", "shield_left": 0}
	wren.elev = 30
	var dbc: Dictionary = card.call("downburst")
	check(c.flying_target(wren), "57: a staff rider is a flying target")
	check(not str(abl.valid_target(tempest, wren, dbc, {}).why).contains("flying"), "57: Downburst may target a staff rider")
	c.dmg_source = tempest
	c.apply_damage(wren, 5)
	eq(int(wren.get("elev", 0)), 30, "57: no 20 ft drop on a staff")
	c.dmg_source = {}
	abl.apply_effects(tempest, wren, [{"plummet": true}], {})
	check(not wren.has("staff") and int(wren.get("elev", 0)) == 0 and int(wren.hp) < 55, "57: Downburst brings the staff rider down (staff stowed, fall damage)")
	# 54: Drake downed 40 ft up on the wyvern: off the saddle and down
	var wyv := s.add_token({"name": "Wyvern", "kind": "mount", "side": "party", "cell": [12, 2], "size": "Large", "hp": 75, "max_hp": 75,
		"custom": Mounts.custom_block(Mounts.stats(rd.find("items", "name", "Wyvern"))), "flying": true, "elev": 40, "owner_token": int(drake.id)})
	drake.mount = int(wyv.id)
	wyv.rider = int(drake.id)
	drake.hp = 5
	c.apply_damage(drake, 10, true)
	check(bool(drake.get("downed", false)) and not drake.has("mount"), "54: downed: falls from the saddle")
	check(int(drake.hp) < -5, "54: and takes the 40 ft fall")
	check(int(wyv.get("elev", 0)) == 40, "54: the wyvern stays up")


## Airship decks (user's design 2026-12-03): boarding within 5 ft of the deck height, levels that
## don't block each other, walking off = a jump, knocked off = the full fall, flying off, the
## pilot steering from the helm (own speed, straight line, turn rating, 1 AP), crashing.
func test_airship_decks() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(20, 12)
	var mkc := func() -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race("human")
		return b.build()
	var ship := s.add_token({"name": "Gull", "kind": "airship", "side": "party", "cell": [8, 4], "size": "Gargantuan", "hp": 50, "max_hp": 50,
		"shield": 0, "speed": 30, "turn": 10, "helm": [1, 1], "elev": 5})
	var pilot := s.add_token({"name": "Pilot", "kind": "pc", "side": "party", "cell": [7, 5], "hp": 60, "max_hp": 60})
	var deckhand := s.add_token({"name": "Deckhand", "kind": "pc", "side": "party", "cell": [7, 6], "hp": 60, "max_hp": 60})
	var ground := s.add_token({"name": "Below", "kind": "monster", "side": "enemy", "cell": [10, 6], "hp": 300, "max_hp": 300, "monster": "acolyte"})
	var c := Combat.new(s, Dice.new(21), rd, {int(pilot.id): mkc.call(), int(deckhand.id): mkc.call()})
	var abl := Abilities.new(c)
	check(c.is_flying(ship), "the airship flies")
	# docked at 5 ft: walk on
	pilot.cell = [9, 5]
	c.deck_check(pilot)
	eq(TableState.deck_of(pilot), int(ship.id), "docked 5 ft up: the pilot steps aboard")
	eq(c.z_of(pilot), 5, "on deck: the deck's height")
	deckhand.cell = [8, 6]
	c.deck_check(deckhand)
	check(TableState.deck_of(deckhand) == int(ship.id), "the deckhand boards too")
	# levels: the ground creature under the deck doesn't block the deck and vice versa
	check(s.can_place(int(deckhand.id), Vector2i(10, 6)), "on deck you can stand above a creature on the ground")
	check(not s.can_place(int(deckhand.id), Vector2i(9, 5)), "but not on another deck token")
	check(s.can_place(int(ground.id), Vector2i(9, 5)), "a ground creature can stand under the pilot")
	# steering: helm at (9,5); the ship's own speed, 1 AP a move in a fight; everyone aboard moves
	check(not c.steer_check(deckhand, Vector2i(1, 0), 10, 0).ok, "only the one at the helm steers")
	var r1 := c.steer_check(pilot, Vector2i(1, 0), 40, 0)
	check(not r1.ok and str(r1.why).contains("30"), "the ship's speed (30 ft) is the limit")
	c.steer(pilot, Vector2i(1, 0), 20, 25)
	eq(TableState.cell_of(ship), Vector2i(12, 4), "steered 20 ft east")
	eq(int(ship.elev), 30, "and climbed 25 ft (30 ft up)")
	eq(TableState.cell_of(pilot), Vector2i(13, 5), "the pilot moved with the ship")
	eq(TableState.cell_of(deckhand), Vector2i(12, 6), "the deckhand too")
	eq(c.z_of(deckhand), 30, "the deck is 30 ft up now")
	eq(TableState.cell_of(ground), Vector2i(10, 6), "the creature below stays")
	var r2 := c.steer_check(pilot, Vector2i(-1, 0), 20, 0)
	check(not r2.ok and int(r2.limit) == 10, "turning back: the turn rating (10 ft) for that move")
	check(c.steer_check(pilot, Vector2i(0, 1), 20, 0).ok, "a turn of 90 degrees keeps full speed")
	check(not c.steer_check(pilot, Vector2i(1, 0), 10, -40).ok, "can't steer below the ground")
	# range from the deck counts the height
	eq(c.distance_ft(deckhand, ground), 30, "deck 30 ft up vs the ground 10 ft over: 30 ft")
	# walking off is a jump (30 ft counts as 0); knocked off is the full 30 ft
	deckhand.cell = [11, 6]
	var l3 := c.deck_check(deckhand, true)
	check(TableState.deck_of(deckhand) < 0 and int(deckhand.hp) == 60, "stepping off 30 ft up: a jump, the fall counts 0 ft")
	check(" ".join(l3).contains("steps off"), "the log says so")
	deckhand.cell = [12, 6]
	deckhand.aboard = int(ship.id)
	var pusher := s.add_token({"name": "Brute", "kind": "monster", "side": "enemy", "cell": [13, 6], "hp": 300, "max_hp": 300, "monster": "acolyte", "aboard": int(ship.id)})
	abl._knockback(pusher, deckhand, 10)
	check(TableState.deck_of(deckhand) < 0 and int(deckhand.hp) < 60, "knocked off the deck: the full 30 ft fall")
	# a flyer flies off at the deck's height and can land back on it
	var bird := s.add_token({"name": "Bird", "kind": "monster", "side": "party", "cell": [14, 6], "hp": 300, "max_hp": 300, "monster": "acolyte",
		"flying": true, "aboard": int(ship.id)})
	bird.cell = [16, 6]
	c.deck_check(bird)
	check(TableState.deck_of(bird) < 0 and int(bird.get("elev", 0)) == 30, "a flyer flies off at the deck's height")
	bird.cell = [14, 7]
	c.deck_check(bird)
	check(TableState.deck_of(bird) == int(ship.id) and int(bird.get("elev", 0)) == 0, "and lands back on the deck")
	# a walker under a ship 30 ft up doesn't board
	var walker := s.add_token({"name": "Walker", "kind": "monster", "side": "enemy", "cell": [13, 7], "hp": 300, "max_hp": 300, "monster": "acolyte"})
	c.deck_check(walker)
	check(TableState.deck_of(walker) < 0, "30 ft below the deck: just under the ship")
	# crash: everyone aboard falls the full height; anyone over a ground creature is shunted
	walker.cell = (pilot.cell as Array).duplicate()
	var php := int(pilot.hp)
	c.apply_damage(ship, 100)
	check(bool(ship.get("dead", false)) and int(ship.get("elev", 0)) == 0, "the ship crashes to the ground")
	check(TableState.deck_of(pilot) < 0 and int(pilot.hp) < php, "the pilot falls 30 ft with the wreck")
	check(TableState.cell_of(pilot) != TableState.cell_of(walker), "and is shunted off the creature it landed on")


## Glide as written (2026-12-03): "You slow down your falling speed to 15ft per round and you are
## able to move horizontally as if normally moving. If you hit the ground while Glide is active,
## you do not take any falling damage and this effect ends."
func test_glide_as_written() -> void:
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(14, 8)
	var mkc := func() -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race("human")
		return b.build()
	var g := s.add_token({"name": "Glider", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 60, "max_hp": 60})
	var foe := s.add_token({"name": "Foe", "kind": "monster", "side": "enemy", "cell": [10, 5], "hp": 300, "max_hp": 300, "monster": "acolyte"})
	var c := Combat.new(s, Dice.new(3), rd, {int(g.id): mkc.call()})
	# out of a fight there are no rounds: it simply lands safely
	c.add_condition(g, "glide", 0)
	c.fall_damage(g, 40)
	check(int(g.hp) == 60 and not c.has_cond(g, "glide") and int(g.get("elev", 0)) == 0, "out of a fight: glides down safely, Glide ends")
	# in a fight: a 40 ft fall becomes a slow descent from 40 ft
	c.start()
	c.add_condition(g, "glide", 0)
	var l := c.fall_damage(g, 40)
	eq(int(g.get("elev", 0)), 40, "Glide: still 40 ft up, falling slowly")
	check(bool(g.get("gliding", false)) and int(g.hp) == 60, "no damage yet")
	check(" ".join(l).contains("15 ft a round"), "the log explains the glide")
	eq(c.distance_ft(g, {"cell": [2, 3], "size": "Medium"}), 40, "height counts while gliding")
	c._end_of_turn(g)
	eq(int(g.get("elev", 0)), 25, "end of its turn: 15 ft lower")
	c._end_of_turn(g)
	eq(int(g.get("elev", 0)), 10, "and again")
	c._end_of_turn(g)
	check(int(g.get("elev", 0)) == 0 and not bool(g.get("gliding", false)), "it reaches the ground")
	check(int(g.hp) == 60 and not c.has_cond(g, "glide"), "no fall damage, and Glide ends")
	# a fall of 15 ft or less lands at once
	c.add_condition(g, "glide", 0)
	c.fall_damage(g, 15)
	check(int(g.get("elev", 0)) == 0 and not c.has_cond(g, "glide") and int(g.hp) == 60, "a short fall: lands at once, safely")
	# the encounter ending lands anyone still gliding
	c.add_condition(g, "glide", 0)
	c.fall_damage(g, 60)
	c.begin_conclusion()
	check(int(g.get("elev", 0)) == 0 and int(g.hp) == 60, "the fight ends: it drifts down safely")
	# a knockback into a wall is an impact, not a landing: Glide doesn't soften it
	var abl := Abilities.new(c)
	var wallee := s.add_token({"name": "Wallee", "kind": "monster", "side": "enemy", "cell": [13, 5], "hp": 300, "max_hp": 300, "monster": "acolyte"})
	c.add_condition(wallee, "glide", 0)
	abl._knockback(foe, wallee, 20)
	check(int(wallee.hp) < 300 and c.has_cond(wallee, "glide"), "knocked into the map edge: impact damage, Glide not used")


func test_edge_case_round5() -> void:
	# round 5 (2026-12-03): hiding and unseen, summons and terrain, conditions stacking, dying
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(16, 10)
	var mkc := func() -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race("human")
		return b.build()
	var mk := func(name: String, cell: Array) -> Dictionary:
		return s.add_token({"name": name, "kind": "pc", "side": "party", "cell": cell, "hp": 60, "max_hp": 60, "mana": 9, "ap": 6})
	var shade: Dictionary = mk.call("Shade", [2, 2])
	var sage: Dictionary = mk.call("Sage", [6, 6])
	var c := Combat.new(s, Dice.new(5), rd, {int(shade.id): mkc.call(), int(sage.id): mkc.call()})
	var abl := Abilities.new(c)
	var card := func(id: String) -> Dictionary:
		return abl.card(rd.find("abilities", "trueAbilityId", id))
	var foe := func(nm: String, cell: Array) -> Dictionary:
		return s.add_token({"name": nm, "kind": "monster", "side": "enemy", "cell": cell, "hp": 300, "max_hp": 300, "monster": "acolyte"})
	# 63: an area covers squares: a hidden enemy inside it is hit; a single-target ability still can't pick it
	var lurker: Dictionary = foe.call("Lurker", [8, 6])
	c.add_condition(lurker, "hiding")
	check(c.is_hidden_from(lurker, sage), "the lurker is hidden from Sage")
	var hits := abl.area_hits(sage, {}, {"shape": "radius", "r": 10, "self": true}, Vector2i(6, 6))
	check(hits.any(func(o): return int(o.id) == int(lurker.id)), "63: a 10 ft burst around Sage hits the hidden lurker")
	var scare: Dictionary = card.call("scarecrow-s-gaze")
	check(abl.area_targets(sage, scare, {}).any(func(o): return int(o.id) == int(lurker.id)), "63: 'every enemy within range' includes hidden ones")
	check(not abl.valid_target(sage, lurker, card.call("partial-petrification"), {}).ok, "63: a single target still can't be a hidden creature")
	# 64: Hidden Attacker: Trick Attack only for attacks of 2 AP or less
	c.add_condition(shade, "hiding")
	var w := {"name": "Dagger", "dmg": "1d4", "ranged": false}
	check(bool(c.roll_attack(shade, "heavy", w, {"ap_cost": 2}).get("trick", false)), "64: a 2 AP attack from hiding is a Trick Attack")
	check(not bool(c.roll_attack(shade, "heavy", w, {"ap_cost": 3}).get("trick", false)), "64: a 3 AP attack from hiding is not")
	# 65: a Stealth ability keeps Hiding only with cover afterwards
	var watcher: Dictionary = foe.call("Watcher", [3, 2])
	abl.pay(shade, card.call("fast-hands"))
	check(not c.has_cond(shade, "hiding"), "65: Fast Hands (Stealth) with no cover from the watcher: Hiding ends")
	s.remove_token(int(watcher.id))
	# 66: same name: only the highest value counts; a weaker one changes nothing
	abl.apply_effects(sage, lurker, [{"cond": "burning", "value": "15"}], {})
	abl.apply_effects(sage, lurker, [{"cond": "burning", "value": "6"}], {})
	eq(c.cond_value(lurker, "burning"), 15, "66: Burning 6 on Burning 15 stays 15")
	abl.apply_effects(sage, lurker, [{"cond": "burning", "value": "20"}], {})
	eq(c.cond_value(lurker, "burning"), 20, "66: Burning 20 replaces it")
	# 67: Stacking keyword: stacks of one kind at a time
	c.add_condition(shade, "windflow", 3, {}, int(shade.id))
	c.add_condition(shade, "theorem", 1, {}, int(shade.id))
	check(not c.has_cond(shade, "windflow") and c.has_cond(shade, "theorem"), "67: Theorem stacks replace Windflow stacks")
	# 68: two summons at most (Summon keyword); Quick Revive is not a new one
	var wolf1 := s.add_token({"name": "Wolf", "kind": "monster", "side": "party", "cell": [5, 6], "hp": 20, "max_hp": 20, "monster": "wolf", "summoned_by": int(sage.id), "summon_kw": true})
	check(abl.check(sage, card.call("summon-animal")).ok, "68: one summon: Summon Animal still allowed")
	var wolf2 := s.add_token({"name": "Wolf 2", "kind": "monster", "side": "party", "cell": [5, 7], "hp": 20, "max_hp": 20, "monster": "wolf", "summoned_by": int(sage.id), "summon_kw": true})
	var ck := abl.check(sage, card.call("summon-animal"))
	check(not ck.ok and str(ck.why).contains("2 summons"), "68: two summons: a third is refused (%s)" % ck.why)
	s.add_token({"name": "Pawn", "kind": "monster", "side": "party", "cell": [7, 7], "hp": 1, "max_hp": 1, "summoned_by": int(sage.id)})
	eq(abl.summon_count(sage), 2, "68: a puppet (no Summon keyword) doesn't count")
	# 69: a summon is not a willing ally
	check(not abl.valid_target(sage, wolf1, card.call("swap"), {}).ok, "69: Swap can't pick a summon (willing ally)")
	# 70: a mortal wound: at the start of their turn their effects vanish - not their summons
	c.add_condition(sage, "haste", 0, {}, int(sage.id))
	sage.effects = [{"name": "Darkness", "kind": "concentration"}]
	c.add_condition(lurker, "root", 0, {}, int(sage.id))
	s.zones.append({"id": 9, "name": "Sage's Fog", "owner": int(sage.id), "cells": [[9, 9]], "kw": []})
	s.map.set_terrain(Vector2i(10, 1), BattleMap.T.WALL)
	s.placed.append({"name": "Earth Wall", "owner": int(sage.id), "cells": [[10, 1, BattleMap.T.FLOOR]]})
	sage.hp = -70
	sage.mortal = true
	sage.downed = true
	c._begin_turn(sage)
	check(c.conds(sage).is_empty() and (sage.effects as Array).is_empty(), "70: Sage's own effects vanish")
	check(not c.has_cond(lurker, "root") and c.has_cond(lurker, "hiding"), "70: the Root Sage put on the lurker vanishes (others' effects stay)")
	check(s.zones.is_empty() and s.placed.is_empty() and s.map.terrain(Vector2i(10, 1)) == BattleMap.T.FLOOR, "70: Sage's zone and wall vanish")
	check(c.alive(wolf1) and c.alive(wolf2), "70: the summons stay")
	# 71: injuries from being downed: prevented ones don't count; none left = no injury roll
	var hurt: Dictionary = shade      # (a player character with a sheet: may take conclusion actions)
	hurt.downed_count = 2
	abl.apply_effects(shade, hurt, [{"prevent_injury": true}], {})
	eq(c.downed_injuries(hurt), 1, "71: Phoenix Tears prevents one of two injuries")
	c.add_condition(hurt, "first_aid", 0, {}, int(shade.id))
	s.combat = {"phase": "conclusion", "concluded": [], "order": [], "round": 1}
	c.conclusion_action(hurt, "first_aid")
	eq(c.downed_injuries(hurt), 0, "71: First Aid prevents the other")
	var fin := " ".join(c.finish_conclusion())
	# 63 (log): a hidden creature caught by an area is "someone unseen" in the players' copy of the log
	s.add_log("   Lurker saves vs Potency 14.", ["Lurker"])
	s.add_log("Briar's gaze reaches Lurker.", ["Lurker"])
	eq(str(TableState.player_line(s.roll_log[-2]).text), "   Someone unseen saves vs Potency 14.", "63: players read 'Someone unseen' at the start of a line")
	eq(str(TableState.player_line(s.roll_log[-1]).text), "Briar's gaze reaches someone unseen.", "63: and 'someone unseen' inside it")
	eq(str(s.roll_log[-1].text), "Briar's gaze reaches Lurker.", "63: the GM's log keeps the name")
	check(fin.contains("Shade[/b] suffers no injury (prevented)") and (hurt.get("injuries", []) as Array).is_empty(), "71: no injury roll (%s)" % fin)


func test_edge_case_round6() -> void:
	# round 6 (2026-12-03): reactions and timing, mounted abilities, transformations, items
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(16, 10)
	var mkc := func(items: Array, profs: Array) -> Character:
		var b := CharacterBuilder.new(rd)
		b.set_race("human")
		var ch := b.build()
		ch.items = {}
		for id in items:
			ch.items[id] = 1
		ch.proficiencies = profs
		return ch
	var duel := s.add_token({"name": "Duelist", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 60, "max_hp": 60, "mana": 9, "ap": 4})
	var brute := s.add_token({"name": "Brute", "kind": "pc", "side": "party", "cell": [2, 5], "hp": 60, "max_hp": 60, "mana": 9, "ap": 4})
	var novice := s.add_token({"name": "Novice", "kind": "pc", "side": "party", "cell": [2, 8], "hp": 60, "max_hp": 60, "mana": 9, "ap": 4})
	var axe_need := Proficiency.needed_for_item(rd, rd.find("items", "itemId", "axe--one-handed-"))
	var sword_need := Proficiency.needed_for_item(rd, rd.find("items", "itemId", "light-sword--one-handed-"))
	var great_need := Proficiency.needed_for_item(rd, rd.find("items", "itemId", "heavy-blade--two-handed-"))
	var c := Combat.new(s, Dice.new(6), rd, {
		int(duel.id): mkc.call(["axe--one-handed-", "light-sword--one-handed-"], [axe_need, sword_need]),
		int(brute.id): mkc.call(["heavy-blade--two-handed-", "axe--one-handed-"], [great_need, axe_need]),
		int(novice.id): mkc.call(["polearm--two-handed-"], ["Shields"])})
	var abl := Abilities.new(c)
	s.combat = {"active": true, "phase": "turns", "order": [int(duel.id), int(brute.id), int(novice.id)], "turn": 0, "round": 1}
	# 73: dual wield - after a basic Light attack with a One-Handed weapon, a second Light attack with
	# the other One-Handed weapon for 0 AP, once per turn
	var ws: Array = c.profile(duel).weapons
	var di := c.dual_wield_index(duel, ws[0], "light")
	check(di == 1, "73: axe then light sword: the second weapon can follow up (index %d, weapons %s)" % [di, ws.map(func(w): return w.name)])
	eq(c.dual_wield_index(duel, ws[0], "heavy"), -1, "73: only after a Light attack")
	duel.dual_used = true
	eq(c.dual_wield_index(duel, ws[0], "light"), -1, "73: once per turn")
	duel.erase("dual_used")
	eq(c.dual_wield_index(duel, ws[ws.size() - 1], "light"), -1, "73: not with unarmed attacks")
	s.combat.turn = 1
	var bws: Array = c.profile(brute).weapons
	eq(c.dual_wield_index(brute, bws[0], "light"), -1, "73: not after a Two-Handed weapon (%s)" % bws[0].name)
	# 74: a weapon you aren't proficient with counts as improvised (no group bonuses: polearm reach 5)
	var nws: Array = c.profile(novice).weapons
	check(bool(nws[0].get("improvised", false)) and int(nws[0].reach) == 5, "74: an unproficient polearm is improvised, reach 5 (%s)" % nws[0])
	check(not bool(ws[0].get("improvised", false)), "74: a proficient axe isn't")
	# 75: a transformation's own buffs end with it (Statue Form's +5 Guard)
	var statue: Dictionary = abl.card(rd.find("abilities", "trueAbilityId", "statue-form"))
	abl.apply_effects(brute, brute, abl.spec(statue).self, {})
	abl.start_effect(brute, statue)
	eq(c.cond_value(brute, "guard_up"), 5, "75: Statue Form: +5 Guard")
	abl.drop_effect(brute, (brute.effects as Array)[0])
	check(not c.has_cond(brute, "guard_up"), "75: leaving Statue Form ends the +5 Guard")
	abl.apply_effects(brute, brute, abl.spec(statue).self, {})
	abl.start_effect(brute, statue)
	abl.start_effect(brute, abl.card(rd.find("abilities", "trueAbilityId", "secret-art--manifest")))
	check(not c.has_cond(brute, "guard_up"), "75: another transformation replaces Statue Form and its Guard")
	# Trample reach: a Medium mount rides only into Small or smaller enemies; a boar (Boar Charge)
	# also into Medium ones; Large ones always block
	var rider := s.add_token({"name": "Rider", "kind": "pc", "side": "party", "cell": [10, 2], "size": "Small", "hp": 60, "max_hp": 60, "ap": 4})
	var hog := s.add_token({"name": "Hog", "kind": "mount", "side": "party", "cell": [10, 2], "size": "Medium", "hp": 30, "max_hp": 30, "custom": {"mount": {"item": "horse"}}})
	rider.mount = int(hog.id)
	hog.rider = int(rider.id)
	var mid := s.add_token({"name": "Mid", "kind": "monster", "side": "enemy", "cell": [12, 2], "size": "Medium", "hp": 30, "max_hp": 30})
	var huge := s.add_token({"name": "Big", "kind": "monster", "side": "enemy", "cell": [12, 5], "size": "Large", "hp": 30, "max_hp": 30})
	rider.conditions = {"trample": {"value": 0}}
	check(s.blockers_for(hog).enemies.has(Vector2i(12, 2)), "trample: a Medium horse can't ride into a Medium enemy")
	hog.custom.mount.item = "boar"
	check(not s.blockers_for(hog).enemies.has(Vector2i(12, 2)), "Boar Charge: the boar rides into a Medium enemy")
	check(s.blockers_for(hog).enemies.has(TableState.cell_of(huge)), "Boar Charge: a Large enemy still blocks")
	rider.conditions = {}
	check(s.blockers_for(hog).enemies.has(Vector2i(12, 2)), "no trample: enemies block")
	# Breath Weapon: the cone picks the targets, so its attacks skip the mount's melee range
	var far := c.attack_check(hog, mid, "light", {"name": "Bite", "reach": 5}, {"free": true, "range_ft": 999, "ranged": false})
	check(not str(far.why).contains("out of range"), "breath: a cone target 10 ft away isn't out of range (%s)" % far.why)
	# 73: monsters' stat-block attacks aren't wielded weapons: no dual wield
	s.combat.order.append(int(mid.id))
	s.combat.turn = s.combat.order.size() - 1
	var mws: Array = c.profile(mid).weapons
	if mws.size() > 0:
		eq(c.dual_wield_index(mid, mws[0], "light"), -1, "73: a monster doesn't dual wield")


func test_burden_on_table() -> void:
	# rulebook Burden: "If your burden goes over your limit, you become Rooted" - on the table too
	var rd := RulesData.open()
	var s := TableState.new()
	s.map = BattleMap.new(10, 10)
	var b := CharacterBuilder.new(rd)
	b.set_race("human")
	var ch := b.build()
	ch.items = {"heavy-blade--two-handed-": 4}      # 4 x 2 = 8 of 10
	ch.burden_limit = 10
	var hero := s.add_token({"name": "Packer", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 60, "max_hp": 60, "ap": 4})
	var c := Combat.new(s, Dice.new(3), rd, {int(hero.id): ch})
	eq(int(c.burden_of(hero).carried), 8, "burden: four Two-Handed weapons = 8")
	check(c.check_burden(hero).is_empty() and not c.has_cond(hero, "root"), "burden: 8 of 10 isn't Rooted")
	ch.items["heavy-blade--two-handed-"] = 6       # traded for two more: 12 of 10
	var l := c.check_burden(hero)
	check(c.has_cond(hero, "root") and l.size() == 1 and str(l[0]).contains("12"), "burden: 12 of 10 is Rooted (%s)" % [l])
	check(c.check_burden(hero).is_empty(), "burden: the Root isn't added twice")
	ch.items["heavy-blade--two-handed-"] = 5
	c.check_burden(hero)
	check(not c.has_cond(hero, "root"), "burden: back to 10 of 10, the Root goes")
	# starvation lowers the limit by 5
	ch.starvation = 1
	c.check_burden(hero)
	check(c.has_cond(hero, "root"), "burden: a level of starvation (limit 5) roots 10 Burden")
	ch.starvation = 0
	c.check_burden(hero)
	check(not c.has_cond(hero, "root"), "burden: fed again, free")
	# a Root from something else stays when the burden is fixed
	ch.items["heavy-blade--two-handed-"] = 6
	c.check_burden(hero)
	c.add_condition(hero, "root", 0, c.until_end_of_next(int(hero.id)), -1)
	ch.items["heavy-blade--two-handed-"] = 1
	c.check_burden(hero)
	check(c.has_cond(hero, "root"), "burden: another effect's Root stays")
	c.remove_condition(hero, "root")
	# Weight of the World's "burdened" stacks add Burden
	ch.items["heavy-blade--two-handed-"] = 4
	hero.erase("burden_root")
	c.add_condition(hero, "burdened", 3, {}, -1)
	c.check_burden(hero)
	check(c.has_cond(hero, "root"), "burden: 8 + 3 burdened = 11 of 10 is Rooted")


func test_sweep_every_race_and_class() -> void:
	# The Sheet Maker / creator with the current rules: a complete character for every race,
	# sub-race and clan, and for every first-tier class anyone can take; each one valid, every
	# ability it lists exists, and the table can read its numbers.
	var rd := RulesData.open()
	var bad: Array = []
	var built := 0
	var check_one := func(label: String, b: CharacterBuilder) -> void:
		var errs := b.all_errors()
		var msgs: Array = []
		for k in errs:
			for e in errs[k]:
				msgs.append("%s: %s" % [k, e])
		var ch := b.build()
		for id in ch.abilities:
			if rd.by_index(str(id)).is_empty():
				msgs.append("missing ability %s" % id)
		var s := TableState.new()
		s.map = BattleMap.new(8, 8)
		var tk := s.add_token({"name": ch.name, "kind": "pc", "side": "party", "cell": [1, 1], "hp": ch.max_hp(), "max_hp": ch.max_hp()})
		var c := Combat.new(s, Dice.new(1), rd, {int(tk.id): ch})
		var p := c.profile(tk)
		if int(p.get("evasion", 0)) <= 0 or (p.get("weapons", []) as Array).is_empty() or ch.max_hp() <= 0:
			msgs.append("odd numbers: HP %d, evasion %s, %d weapons" % [ch.max_hp(), p.get("evasion"), (p.get("weapons", []) as Array).size()])
		if not msgs.is_empty():
			bad.append("%s -> %s" % [label, "; ".join(msgs)])
	var roles := AutoBuilder.ROLES.keys()
	var n := 0
	for race in AutoBuilder.RACES:
		var probe := CharacterBuilder.new(rd)
		probe.set_race(race)
		var subs: Array = [""]
		if probe.needs_subrace():
			subs = probe.subraces_for(str(probe.race().get("name", ""))).map(func(x): return str(x.ancestryId))
		var clans: Array = [""]
		if probe.is_demon():
			clans = CharacterBuilder.CLAN_KEYS.filter(func(k): return probe.race().has(k) and k != "none")
		for sub in subs:
			for clan in clans:
				var ex := {"exp": 1000}
				if sub != "":
					ex.sub = sub
				if clan != "":
					ex.clan = clan
				var b := AutoBuilder.make(rd, str(roles[n % roles.size()]), 100 + n, race, "Sweep %d" % n, ex)
				n += 1
				check_one.call("%s/%s/%s" % [race, sub, clan], b)
				built += 1
	var races_built := built
	# every first-tier class with no requirement (or one that's free), on a human
	var skipped: Array = []
	for cd in rd.get_list("classes"):
		if str(cd.get("tier", "1")) != "1":
			continue
		var id := str(cd.get("classId", ""))
		var b := AutoBuilder.make(rd, "fighter", 500 + built, "human", "Class %s" % id, {"exp": 3000, "classes": [id]})
		if int(b.class_entry(id).get("steps", 0)) <= 0:
			skipped.append(id)
			continue
		check_one.call("class " + id, b)
		built += 1
	print("   sweep: %d race/sub-race/clan builds, %d class builds; %d tier-1 classes need a requirement first: %s" % [races_built, built - races_built, skipped.size(), ", ".join(skipped)])
	check(bad.is_empty(), "sweep: every build is complete and readable (%d problems)\n      %s" % [bad.size(), "\n      ".join(bad)])


func test_sweep_higher_tier_classes() -> void:
	# Tier 2 and 3 classes: master a class the requirement asks for, then take the class to rank 8;
	# each one must be reachable (or need the GM / a breakthrough) and leave a valid character.
	var rd := RulesData.open()
	var mastered := {}     # classId -> builder dict with that class at 8
	for cd in rd.get_list("classes"):
		if str(cd.get("tier", "1")) != "1":
			continue
		var id := str(cd.classId)
		var b := AutoBuilder.make(rd, "fighter", 900, "human", "Base %s" % id, {"exp": 30000, "ip": 30, "clim": 0, "classes": [id]})
		if int(b.class_entry(id).get("steps", 0)) == 8:
			mastered[id] = b.to_dict()
	var bad: Array = []
	var gm: Array = []
	var unreached: Array = []
	var done := {}
	for pass_n in 3:
		for cd in rd.get_list("classes"):
			var id := str(cd.classId)
			if str(cd.get("tier", "1")) == "1" or done.has(id):
				continue
			var hit := false
			for base in mastered.keys():
				var b := CharacterBuilder.from_dict(mastered[base], rd)
				var st := b.class_requirement_status(id)
				if str(st.status) == "no":
					continue
				if str(st.status) == "gm":
					if not gm.has(id):
						gm.append(id)
					continue
				hit = true
				for s in range(1, 9):
					b.set_class_steps(id, s)
					var e := b.class_entry(id)
					e.req_ok = true
					var kg := b.key_skill_grant(b.class_data(id))
					if int(kg.points) > 0 and (e.get("key_skills", {}) as Dictionary).is_empty():
						e["key_skills"] = {str(kg.allowed[0]): int(kg.points)}
					if s >= 3 and e.skills.is_empty():
						var ab := AutoBuilder.new()
						ab.rd = rd
						ab.b = b
						ab.role = AutoBuilder.ROLES.fighter
						ab._class_skills(id, e)
					if s >= 5 and str(e.heart) == "":
						var hs := CharacterBuilder.stats_in(CharacterBuilder.text_of(b.class_data(id), "heart"))
						e.heart = str(hs[0]) if not hs.is_empty() else ""
					if s >= 7 and str(e.soul) == "":
						var ss := CharacterBuilder.stats_in(CharacterBuilder.text_of(b.class_data(id), "soul"))
						e.soul = str(ss[0]) if not ss.is_empty() else ""
				var errs: Array = b.class_errors()
				if not errs.is_empty():
					bad.append("%s (on %s): %s" % [id, base, "; ".join(errs)])
				else:
					var ch := b.build()
					for aid in ch.abilities:
						if rd.by_index(str(aid)).is_empty():
							bad.append("%s: missing ability %s" % [id, aid])
					mastered[id] = b.to_dict()
				done[id] = true
				break
			if not hit and pass_n == 2 and not gm.has(id):
				unreached.append(id)
	print("   higher tiers: %d built, %d need the GM, %d no route from a mastered class: %s" % [done.size(), gm.size(), unreached.size(), ", ".join(unreached)])
	check(bad.is_empty(), "higher-tier sweep: every reachable class builds cleanly (%d problems)\n      %s" % [bad.size(), "\n      ".join(bad)])


## Online: a shared update (NetDiff.diff_view) applied on the player's copy gives exactly the new view,
## through token moves / adds / removes / reorders, log scrolling, sheets, keys added and removed.
func test_net_diff() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var view := {"state": {"map": {"w": 30}, "fog": [1, 2], "round": 1, "tokens": [], "log": []}, "sheets": {}, "players": [], "people": [{"id": 1, "name": "GM"}]}
	for i in 12:
		view.state.tokens.append({"id": i, "cell": [i, 0], "hp": 10, "name": "T%d" % i})
		view.sheets[str(i)] = {"name": "T%d" % i, "hp": 10}
	var copy: Dictionary = view.duplicate(true)
	var next_id := 12
	var line := 0
	var bad := 0
	for step in 300:
		var b: Dictionary = view.duplicate(true)
		match rng.randi() % 8:
			0:
				var t: Dictionary = b.state.tokens[rng.randi() % b.state.tokens.size()]
				t.cell = [rng.randi() % 30, rng.randi() % 20]
			1:
				b.state.tokens.append({"id": next_id, "cell": [0, 0], "hp": 5, "name": "N%d" % next_id})
				b.sheets[str(next_id)] = {"name": "N%d" % next_id}
				next_id += 1
			2:
				if b.state.tokens.size() > 2:
					var gone: Dictionary = b.state.tokens.pop_at(rng.randi() % b.state.tokens.size())
					b.sheets.erase(str(int(gone.id)))
			3:
				b.state.tokens.reverse()
			4:
				for k in rng.randi() % 5 + 1:
					b.state.log.append("line %d" % line)
					line += 1
				b.state.log = b.state.log.slice(maxi(0, b.state.log.size() - 150))
			5:
				if b.state.has("combat"):
					b.state.erase("combat")
				else:
					b.state.combat = {"round": step}
				b.state.fog = [step]
			6:
				var k: String = b.sheets.keys()[rng.randi() % b.sheets.size()]
				b.sheets[k].hp = step
			7:
				b.players = ["P%d" % (step % 16)]
				b.people = [{"id": 1, "name": "GM"}, {"id": 2 + step % 15, "name": "P"}]
		var d := NetDiff.diff_view(view, b)
		NetDiff.apply_diff(copy, d.duplicate(true))
		if copy != b:
			bad += 1
		view = b
	eq(bad, 0, "online: every shared update rebuilds the player's copy exactly")
	eq(NetDiff.diff_view(view, view.duplicate(true)), {}, "online: nothing changed -> no update")
	# one moved token is a small update, not the table
	var moved: Dictionary = view.duplicate(true)
	moved.state.tokens[0].cell = [5, 5]
	var d1 := NetDiff.diff_view(view, moved)
	check(d1.size() == 1 and d1.has("tokens") and (d1.tokens.upd as Array).size() == 1 and not d1.tokens.has("order"), "online: a moved token sends only that token %s" % JSON.stringify(d1))
	check(JSON.stringify(d1).length() * 4 < JSON.stringify(moved).length(), "online: a move is far smaller than the whole table")


## Online: names of creatures hidden from players never reach their log (whole names only).
func test_hidden_names_in_log() -> void:
	check(TableState.mentions("[b]Acolyte 2[/b] initiative", "Acolyte 2"), "a whole name is found")
	check(not TableState.mentions("[b]Acolyte 2[/b] initiative", "Acolyte"), "'Acolyte' is not in 'Acolyte 2'")
	check(not TableState.mentions("the Acolytes run", "Acolyte"), "nor in 'Acolytes'")
	check(TableState.mentions("Hit (Mr. X)!", "Mr. X"), "names with dots and spaces work")
	var s := TableState.new()
	s.add_log("[b]Combat starts.[/b] Order: Hero 1, Acolyte 2, Acolyte, Hero 2", ["Acolyte 2"])
	s.add_log("[b]Acolyte 2[/b] initiative: 1d4 [3] +1 = [b]4[/b]", ["Acolyte 2"], true)
	s.add_log("— [b]Acolyte 2[/b]'s turn: 4 AP, 6 RP.", ["Acolyte 2"], true)
	s.add_log("[b]Acolyte 2[/b] attacks [b]Hero 1[/b]; Acolyte watches.", ["Acolyte 2"])
	eq(str(TableState.player_line(s.roll_log[0]).text), "[b]Combat starts.[/b] Order: Hero 1, Acolyte, Hero 2", "the order line leaves the hidden one out")
	check(TableState.player_line(s.roll_log[1]).is_empty() and TableState.player_line(s.roll_log[2]).is_empty(), "its initiative and turn lines are left out")
	eq(str(TableState.player_line(s.roll_log[3]).text), "[b]Someone unseen[/b] attacks [b]Hero 1[/b]; Acolyte watches.", "its actions read 'Someone unseen' (the visible Acolyte keeps its name)")
	eq(str(s.roll_log[3].text), "[b]Acolyte 2[/b] attacks [b]Hero 1[/b]; Acolyte watches.", "the GM's log keeps the name")
	# hidden after the lines were written: still hidden from players while it stays hidden
	var e := {"text": "[b]Lurker[/b] (Grunt Humanoid, danger F) placed."}
	check(TableState.player_line_now(e, ["Lurker"]).is_empty(), "placed, then hidden: the placing line is left out")
	eq(str(TableState.player_line_now({"text": "Hero 1 spots Lurker."}, ["Lurker"]).text), "Hero 1 spots someone unseen.", "older lines hide it too")
	eq(str(TableState.player_line_now(e, []).text), str(e.text), "once revealed, its older lines read normally")


## Always-on numbers in class key abilities / race traits reach the sheet (they used to be dropped).
func test_passive_ability_bonuses() -> void:
	var f := CharacterBuilder.new()
	f.set_race("human")
	f.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	var base := f.build().max_hp()
	f.set_class_steps("fighter", 1)
	eq(f.build().max_hp(), base + 5, "Fighter's Journey: +5 HP")
	var m := CharacterBuilder.new()
	m.set_race("human")
	eq(m.burden_limit(), 10, "no Merchant: burden 10")
	m.set_class_steps("merchant", 1)
	eq(m.burden_limit(), 11, "Peddler of Wares: in-combat burden capacity increases by 1")
	var a := CharacterBuilder.new()
	a.set_race("human")
	a.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	var mana := a.build().max_mana()
	a.set_class_steps("arcanist", 1)
	eq(a.build().max_mana(), mana + 2, "Expanded Circuits: +2 maximum mana")
	var n := CharacterBuilder.new()
	n.set_race("youkai")
	n.subrace_id = "nio"
	n.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	var nc := n.build()
	var plain := Character.new()
	plain.main = n.main.duplicate()
	plain.stat_bonus = nc.stat_bonus.duplicate()
	eq(nc.guard() - plain.guard(), 1, "Stoneskin: +1 guard")
	eq(nc.block_guard() - plain.block_guard(), 4, "Stoneskin: +4 block")
	eq(nc.evasion() - plain.evasion(), -2, "Stoneskin: -2 evasion")
	# paid abilities are switched on, not always-on: Steadfast Earth Stance etc. add nothing
	var pas := CharacterBuilder.passive_bonuses(f.rd, ["e0e19be7-0e99-4566-9bb7-169dfb1157ee"])
	eq(pas.hp, 5, "Fighter's Journey read as +5 HP")
	# a sheet saved before the fix gets the numbers when it is loaded
	f.set_class_steps("merchant", 1)
	var d := f.build().to_dict()
	var hp := Character.from_dict(d).max_hp()
	var lim := Character.from_dict(d).burden_limit
	d.extra = {"mana": 0, "initiative": 0, "speed": 0}
	d.burden_limit = lim - 1
	var old := Character.from_dict(d)
	eq(old.max_hp(), hp, "an old Fighter sheet loads with the +5 HP")
	eq(old.burden_limit, lim, "an old Merchant sheet loads with the +1 burden")
	eq(Character.from_dict(old.to_dict()).max_hp(), hp, "and it isn't added twice on the next load")


## Crash log privacy (testers' audit D, 2026-12-10): folders and the account name are hidden.
func test_app_log_privacy() -> void:
	AppLog._build_scrub()
	var home := OS.get_environment("USERPROFILE")
	if home == "":
		home = OS.get_environment("HOME")
	var user := OS.get_environment("USERNAME")
	if home != "":
		var s := AppLog.scrub("open " + home + "\\Downloads\\map.png and " + home.replace("\\", "/") + "/x.json")
		check(not s.contains(home) and not s.contains(home.replace("\\", "/")), "home folder hidden in both slash styles: " + s)
		check(s.contains("<home>"), "home folder becomes <home>")
	if user.length() >= 2:
		check(not AppLog.scrub("D:/games/" + user + "/lt.exe").contains(user), "account name hidden in a path")
	eq(AppLog.scrub("max_hp " + user.to_lower() + "_count"), "max_hp " + user.to_lower() + "_count", "ordinary words are left alone")
	var app := ProjectSettings.globalize_path("res://").trim_suffix("/")
	eq(AppLog.scrub(app + "/rules/combat.gd"), "<app>/rules/combat.gd", "the program folder becomes <app>")
	check(AppLog._slot_free(99), "a slot with no .pid file is free")
	var pf := FileAccess.open(AppLog.pid_path(7), FileAccess.WRITE)
	pf.store_string("999999")
	pf.close()
	check(not AppLog._slot_free(7), "a fresh .pid file of another copy holds the slot")
	DirAccess.remove_absolute(AppLog.pid_path(7))


## The third-party bug list for 0.28.11 (docs: LT-01 ... LT-35): one check per fixed entry.
func test_bug_list_lt() -> void:
	var rd := RulesData.open()
	var nb := func(race: String, sub := "") -> CharacterBuilder:
		var b := CharacterBuilder.new(rd)
		b.set_race(race)
		b.subrace_id = sub
		b.main = {"power": 4, "focus": 3, "agility": 4, "toughness": 7}
		return b
	# LT-07 Greatshield: Block 2 x 7 + 8 (medium) + 8 (greatshield)
	var g: CharacterBuilder = nb.call("human")
	g.items = {rd.find("items", "name", "Armor (Medium)").itemId: 1, "shield--great-": 1}
	g.prof_choices = {}
	var gc := g.build()
	eq(gc.block_guard() - (2 * gc.stat("toughness") + 8), 8 if gc.guard_bonus == 1 else 7, "LT-07 Greatshield gives 8 while Blocking (7 unskilled)")
	# LT-08 Gunslinger's Agility: +1 Initiative
	var gs: CharacterBuilder = nb.call("human")
	var init0 := gs.build().initiative()
	gs.set_class_steps("gunslinger", 1)
	gs.class_entry("gunslinger").req_ok = true
	eq(gs.build().initiative(), init0 + 1, "LT-08 Gunslinger's Agility: +1 Initiative")
	# LT-09 Acolyte's Journey: channeling weapons are offered in its weapon pick
	var ac := Proficiency.parse(rd, "You gain proficiency in light armor, shields and a single common group of weapons. This group may include Channeling Weapons, even though they aren't consider common weapons.")
	check(not ac.picks.is_empty() and Proficiency.groups(rd).channeling.all(func(n): return ac.picks[0].options.has(n)), "LT-09 Acolyte's weapon pick offers channeling weapons")
	# LT-10 / LT-11 skill grants
	var al := CharacterBuilder.skill_grant("You gain +5 skill points in Alchemy. You also gain 5 skill points to spend in Medicine, Magic or Common Knowledge. You can exchange any skill point for 2 expertise points, but must spend them in these skills.")
	eq(int(al.fixed.get("Alchemy", 0)), 5, "LT-11 Alchemist: +5 Alchemy given outright")
	eq(int(al.points), 5, "LT-11 Alchemist: 5 more to spend")
	var alw: Array = al.allowed.duplicate()
	alw.sort()
	eq(alw, ["Common Knowledge", "Magic", "Medicine"], "LT-11 ... in Medicine, Magic or Common Knowledge")
	var ro := CharacterBuilder.skill_grant("You gain +5 skill points in Roguecraft and +5 skill points to spend in Athletics, Stealth, Deception, Perception, Insight, Negotiation, Intimidation or a relevant Expert Knowledge skill (By DM Approval).")
	eq(int(ro.fixed.get("Roguecraft", 0)), 5, "LT-10 Rogue's Journey: +5 Roguecraft")
	eq(int(ro.points), 5, "LT-10 Rogue's Journey: and 5 to spend")
	var ra := CharacterBuilder.skill_grant("You gain 5 points in one of the following: Appraise, Athletics, Stealth, Medicine, Perception, Survival, Animal Husbandry or Common Knowledge.")
	eq(int(ra.points), 5, "LT-10 Ranger's Journey: 5 points to spend")
	check(ra.fixed.is_empty() and ra.allowed.has("Animal Husbandry"), "LT-10 Ranger's Journey: a choice, not a grant")
	check(not CharacterBuilder.skills_in("Appraise, Medicine, Artifice").has("Art"), "LT-10 Art isn't read inside Artifice")
	var alc: CharacterBuilder = nb.call("human")
	alc.set_class_steps("alchemist", 3)
	alc.class_entry("alchemist").skills = {"Medicine": 5}
	var alch := alc.build()
	eq(int(alch.skills.get("Alchemy", 0)), 5, "LT-11 an Alchemist past step 3 has Alchemy 5")
	eq(Crafting.craft_bonus(alch.to_dict(), "Alchemy") >= 5, true, "LT-11 ... and crafts with it")
	check(not alc.class_errors().any(func(e): return "class skill points" in e), "LT-11 the Alchemist's 5 choice points are all it asks for")
	var rog: CharacterBuilder = nb.call("human")
	rog.set_class_steps("rogue", 1)
	check(rog.class_errors().any(func(e): return "key ability" in e), "LT-10 Rogue's Journey asks for its 5 points")
	rog.class_entry("rogue").key_skills = {"Stealth": 5}
	check(not rog.class_errors().any(func(e): return "key ability" in e), "LT-10 ... and is happy once they're spent")
	var rc := rog.build()
	eq(int(rc.skills.get("Roguecraft", 0)), 5, "LT-10 Rogue: Roguecraft 5")
	eq(int(rc.skills.get("Stealth", 0)), 5, "LT-10 Rogue: the chosen Stealth 5")
	var back := CharacterBuilder.from_dict(rog.to_dict(), rd)
	eq(int(back.build().skills.get("Stealth", 0)), 5, "LT-10 the key-ability pick is saved")
	# LT-04 / LT-05 / LT-32c: an interlude action keeps crafting skills, the craft record, `complete`
	var sheet := alch.to_dict()
	sheet.creation = alc.to_dict()
	sheet.skills["Mining"] = 10
	sheet.crafted = [{"item": "x", "name": "Potion", "mods": ["Concentrated"]}]
	var after := Encounter.adjust_sheet(rd, sheet, 10, 0, 0)
	eq(int(after.skills.get("Mining", 0)), 10, "LT-04 a hand-added Mining 10 survives the rebuild")
	eq(int(after.skills.get("Alchemy", 0)), 5, "LT-04 Alchemy survives the rebuild")
	eq((after.get("crafted", []) as Array).size(), 1, "LT-05 the craft's mod record survives")
	check(after.has("complete"), "LT-32 the complete flag is worked out again")
	# LT-12 Tiny Pixie: Agility +2 / Toughness -2 everywhere
	var px: CharacterBuilder = nb.call("fae", "pixie")
	var pc := px.build()
	eq(pc.stat("agility"), 6 + int(px.race_stat_bonus().get("agility", 0)), "LT-12 Pixie Agility +2 in the stats")
	eq(pc.max_hp(), 20 + 10 * pc.stat("toughness"), "LT-12 HP from the lowered Toughness")
	eq(pc.stat("toughness"), 5 + int(px.race_stat_bonus().get("toughness", 0)), "LT-12 Pixie Toughness -2 in the stats")
	# LT-20 Catfolk: the label says 25 ft
	var cf: CharacterBuilder = nb.call("chimera", "catfolk")
	eq(cf.build().speed(), 25, "LT-20 Catfolk speed 25 ft on the sheet")
	# LT-13 Novice's Perseverance keeps Iron Focus's +5
	var gsn := Crafting.start_gather({"id": "o", "name": "Rock", "variation": "Normal", "np": 50, "lp": 10, "skill": "Mining"}, {})
	gsn.focus = 5
	var before_lp := int(gsn.lp)
	Crafting.gather_action(gsn, "novice", Dice.new(3), "lp")
	check(int(gsn.lp) - before_lp >= 6, "LT-13 Novice's Perseverance adds Iron Focus's +5 (got %d)" % (int(gsn.lp) - before_lp))
	# LT-14 Leg / Muscle Injury, LT-17 the stronger condition stays, LT-06 mana before a fight
	var c := combat_setup()
	var hero: Dictionary = c.state.tokens[0]
	var rp0 := int(c.profile(hero).max_rp)
	var sp0 := c.speed_of(hero)
	hero.injuries = ["Leg Injury", "Muscle Injury"]
	eq(int(c.profile(hero).max_rp), rp0 - 2, "LT-14 Muscle Injury: 2 less RP")
	eq(c.speed_of(hero), sp0 - 10, "LT-14 Leg Injury: speed -10")
	hero.injuries = []
	c.add_condition(hero, "burning", 3)
	c.add_condition(hero, "burning", 1)
	eq(c.cond_value(hero, "burning"), 3, "LT-17 Burning 1 doesn't replace Burning 3")
	c.add_condition(hero, "burning", 1, {}, -1, true)
	eq(c.cond_value(hero, "burning"), 1, "LT-17 ... unless set outright (the GM, Adapt)")
	# LT-16 Block against burning (user, 2026-12-09: offer it, as the rulebook allows)
	hero.conditions.erase("burning")
	c.add_condition(hero, "burning", 20)
	hero.rp = 3
	var bo := c.burn_block_option(hero)
	check(bool(bo.ok) and int(bo.blocked) == maxi(0, 20 - c.block_of(hero)), "LT-16 burning can be Blocked")
	var hp_b := int(hero.hp)
	c.take_burn_block(hero)
	eq(int(hero.rp), 2, "LT-16 the Block costs 1 RP")
	c._end_of_turn(hero)
	eq(hp_b - int(hero.hp), maxi(0, 20 - c.block_of(hero)), "LT-16 a Blocked burn loses Block's Guard")
	hp_b = int(hero.hp)
	c._end_of_turn(hero)
	eq(hp_b - int(hero.hp), 20, "LT-16 without a Block it burns in full")
	# LT-18 "until removed" set by the GM outlasts Finish encounter
	c.add_condition(hero, "slow", 2)
	hero.conditions["slow"]["keep"] = true
	c.add_condition(hero, "fear", 1)
	c.finish_conclusion()
	check(c.has_cond(hero, "slow") and not c.has_cond(hero, "fear"), "LT-18 an until-removed condition stays after the encounter; the others end")
	# LT-24 / LT-26: the map picture keeps its squares when the map grows, and PNG keeps alpha
	var ts := TableState.new()
	ts.bg_rect = [1, 2, 10, 8]
	eq(TableState.from_dict(ts.to_dict()).bg_rect, [1, 2, 10, 8], "LT-24 the picture's place is saved with the table")


## Minis from a picture (DESIGN.txt "TOKEN MINIS FROM A PICTURE"): the cut-out, the standee, the
## shrink's vertex compaction, and the auto-rig on a static copy of a bundled mini.
func test_picture_minis() -> void:
	# a red figure with a white hole (like the gap inside a bow) on a white background
	var img := Image.create(120, 160, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	img.fill_rect(Rect2i(30, 20, 60, 120), Color(0.8, 0.1, 0.1))
	img.fill_rect(Rect2i(45, 50, 30, 30), Color.WHITE)        # enclosed background, big: removed
	img.fill_rect(Rect2i(40, 25, 3, 3), Color.WHITE)          # eye white, tiny: kept
	var cut := PictureMini.cutout(img)
	check(cut.get_width() < 80 and cut.get_height() < 140, "cut-out is cropped to the figure (%s)" % cut.get_size())
	var corner := cut.get_pixel(0, 0)
	check(corner.a < 0.5 or cut.get_pixel(cut.get_width() / 2, 2).a > 0.5, "outside of the figure is see-through or cropped away")
	var mid := cut.get_pixel(cut.get_width() / 2, int(cut.get_height() * 0.3))
	check(mid.a < 0.1, "big patch of background shut inside the figure is removed")
	var red := cut.get_pixel(cut.get_width() / 2, int(cut.get_height() * 0.8))
	check(red.a > 0.9 and red.r > 0.6, "the figure itself stays")
	var opaque := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	opaque.fill(Color(0, 0, 0, 0))
	opaque.fill_rect(Rect2i(10, 5, 20, 30), Color(0.2, 0.6, 0.2))
	check(PictureMini._has_alpha(opaque) and not PictureMini._has_alpha(img), "a picture with transparency keeps its own alpha")
	# online services get a 1024 square with the figure centred (Hunyuan refused narrow cut-outs)
	var sq := Image.new()
	sq.load_png_from_buffer(PictureMini.service_png(cut))
	check(sq.get_size() == Vector2i(PictureMini.SERVICE_SIDE, PictureMini.SERVICE_SIDE), "service picture is a %d px square (%s)" % [PictureMini.SERVICE_SIDE, sq.get_size()])
	check(sq.get_pixel(2, 2).a < 0.1 and sq.get_pixel(512, int(1024 * 0.8)).a > 0.9, "service picture: see-through margin, figure in the middle")
	# Sorceress: several 3D makers to pick from (one can be down), Hunyuan first
	var sm: Array = ModelJob.SORCERESS_MODELS
	check(sm.size() >= 3 and sm[0].id == "hunyuan3d-3.1" and sm.any(func(m): return m.id == "tripo-v3.1"), "Sorceress model choice: Hunyuan, Tripo, Meshy")
	var spanel := PictureMiniPanel.new()
	root.add_child(spanel)
	spanel.route = "sorceress"
	spanel._update()
	check(spanel.sorc_opt.visible and spanel.note.text.contains("credits with"), "Sorceress route shows the model choice and its price")
	spanel.route = "tripo"
	spanel._update()
	check(not spanel.sorc_opt.visible, "other routes hide the Sorceress model choice")
	spanel.free()
	# a picture whose background removal leaves nothing is still shrunk and RGBA8
	var flat_bg := Image.create(3000, 200, false, Image.FORMAT_RGB8)
	flat_bg.fill(Color.WHITE)
	var pc := PictureMini.cutout(flat_bg)
	check(maxi(pc.get_width(), pc.get_height()) <= PictureMini.MAX_SIDE and pc.get_format() == Image.FORMAT_RGBA8, "all-background picture: kept whole but shrunk to %d px (%s)" % [PictureMini.MAX_SIDE, pc.get_size()])
	check(maxi(PictureMini.cutout(img, 1024).get_width(), 1) >= cut.get_width(), "cut-out can be asked for at a bigger size")
	# standee: a .glb that loads back with a textured card on a base
	var sc := PictureMini.standee_scene(cut)
	var bytes := PictureMini.scene_to_glb(sc)
	sc.free()
	check(bytes.size() > 500 and bytes.size() < UserMinis.MAX_BYTES, "standee .glb made (%d bytes)" % bytes.size())
	var back := PictureMini.glb_to_scene(bytes)
	check(back != null and TokenMini._bounds(back).size.y > 0.9, "standee loads back about 1 unit tall")
	if back:
		back.free()
	# compaction keeps only used vertices, renumbered
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(9, 9, 9), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(9, 9), Vector2(1, 0), Vector2(0, 1)])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 3])
	var c := ModelJob._compact(a)
	eq((c[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 3, "compaction drops the unused vertex")
	eq(c[Mesh.ARRAY_INDEX], PackedInt32Array([0, 1, 2]), "compaction renumbers the triangle")
	eq((c[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[1], Vector2(1, 0), "compaction keeps each vertex's own UV")
	# service replies: values found wherever they sit
	eq(ModelJob._find({"data": {"output": {"model_url": "u"}}}, ["model_url"]), "u", "nested reply value found")
	# auto-rig: a bundled person's mesh, stripped of its bones, gets bones and clips again
	var src := (load("res://assets/minis/poly/sam.glb") as PackedScene).instantiate() as Node3D
	var plain := Node3D.new()
	var surfs := AutoRig._surfaces(src)
	var m := ArrayMesh.new()
	for s in surfs:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	plain.add_child(mi)
	src.free()
	var rigged := AutoRig.rig(plain, "biped")
	check(rigged != null, "auto-rig makes a rigged model")
	if rigged:
		var sk := AutoRig._find_skeleton(rigged)
		var ap := TokenMini._find_player(rigged)
		check(sk != null and sk.get_bone_count() > 20, "it has the template's skeleton")
		var names: Array = Array(ap.get_animation_list()) if ap else []
		check(names.size() == AutoRig.KEEP.biped.size(), "only the clips the table uses are kept (%d)" % names.size())
		var glb := PictureMini.scene_to_glb(rigged)
		var again := PictureMini.glb_to_scene(glb)
		check(again != null and TokenMini._find_player(again) != null and AutoRig._find_skeleton(again) != null, "rigged model survives a .glb round trip with bones and clips")
		if again:
			again.free()
		rigged.free()
	plain.free()
	# a sideways animal is turned head-first (+Z): the head end is the higher end
	var quad := Node3D.new()
	var qm := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.0, 0.6, 0.5)                   # long along X
	var head := BoxMesh.new()
	head.size = Vector3(0.4, 0.5, 0.4)
	var st := SurfaceTool.new()
	st.append_from(box, 0, Transform3D(Basis(), Vector3(0, 0.6, 0)))
	st.append_from(head, 0, Transform3D(Basis(), Vector3(-0.9, 1.1, 0)))    # head at -X, up high
	qm.mesh = st.commit()
	quad.add_child(qm)
	eq(AutoRig.orient_quad(quad), 90.0, "an animal facing -X is turned a quarter to face +Z")
	quad.free()
	# a character file carries its own mini to another PC / app
	var made := PictureMini.store(bytes, "Embed test", "standee")
	check(made.has("id"), "standee stored as a mini")
	if made.has("id"):
		var sheet := {"mini": made.id}
		UserMinis.embed(sheet)
		check(sheet.has("mini_file"), "saving a character puts its mini in the file")
		UserMinis.delete(made.id)
		check(UserMinis.adopt(sheet) and UserMinis.has(UserMinis.hash_of(made.id)), "opening it on a PC without the mini stores it")
		eq(str(UserMinis.meta(UserMinis.hash_of(made.id)).get("name", "")), "Embed test", "with its name")
		check(not UserMinis.adopt(sheet), "a second open doesn't store it again")
		var bad := {"mini_file": {"hash": "zz", "glb": "AAAA"}}
		check(not UserMinis.adopt(bad), "a broken mini_file is ignored")
		UserMinis.delete(made.id)


## Homebrew Scorpionfolk (data/homebrew/): loads with the rules, Girtablilu works like Arachne.
func test_homebrew_scorpionfolk() -> void:
	var rd := RulesData.open()
	var sc := rd.find("ancestries", "ancestryId", "scorpionfolk")
	eq(str(sc.get("primaryRace", "")), "Chimera", "Scorpionfolk loads as a Chimera sub-race")
	check(not rd.find("abilities", "trueAbilityId", "tremorsense").is_empty(), "the official Tremorsense is untouched")
	var b := CharacterBuilder.new(rd)
	b.set_race("chimera")
	b.subrace_id = "scorpionfolk"
	check(b.has_true_ability("venom-stinger") and b.has_true_ability("ground-sense") and b.has_true_ability("sand-ambush"), "Scorpionfolk gets its three traits")
	eq(b.size(), "Medium", "Scorpionfolk is Medium")
	var base_burden := b.burden_limit()
	b.add_breakthrough("girtablilu--scorpionfolk-")
	eq(b.breakthrough_errors().size(), 0, "a Scorpionfolk can take Girtablilu")
	check(not b.has_true_ability("sand-ambush") and b.has_true_ability("venom-stinger"), "Girtablilu loses Sand Ambush, keeps the stinger")
	eq(b.size(), "Large", "Girtablilu is Large")
	eq(b.burden_limit(), base_burden + 2, "Girtablilu: max burden +2")
	eq(b.race_requirement_mismatch("Must be a Centaur or Arachne Spiderfolk."), "", "house rule: Girtablilu qualifies for Fast Movement")
	var old := b.build().to_dict()
	var sand := str(sc.get("trait3", ""))
	check(not Character.from_dict(old).abilities.has(sand), "Girtablilu sheet: Sand Ambush not added back on load")
	var spider := CharacterBuilder.new(rd)
	spider.set_race("chimera")
	spider.subrace_id = "scorpionfolk"
	spider.add_breakthrough("arachne--spiderfolk-")
	check(spider.breakthrough_errors().size() > 0, "Arachne stays Spiderfolk-only")
	# combat: venom, Paralytic Venom, reach, grip, mounted
	var s := TableState.new()
	s.map = BattleMap.new(12, 8)
	var big := s.add_token({"name": "Girta", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 60, "max_hp": 60, "mana": 9})
	var small := s.add_token({"name": "Sting", "kind": "pc", "side": "party", "cell": [2, 5], "hp": 60, "max_hp": 60, "mana": 9})
	var foe := s.add_token({"name": "Acolyte", "kind": "monster", "side": "enemy", "cell": [5, 2], "hp": 40, "max_hp": 40, "monster": "acolyte"})
	var para := CharacterBuilder.new(rd)
	para.set_race("chimera")
	para.subrace_id = "scorpionfolk"
	para.add_breakthrough("paralytic-venom--scorpionfolk-")
	var c := Combat.new(s, Dice.new(3), rd, {int(big.id): b.build(), int(small.id): para.build()})
	var abl := Abilities.new(c)
	var sting := abl.card(rd.find("abilities", "trueAbilityId", "venom-stinger"))
	eq(abl.range_for(big, sting, {}), 10, "Girtablilu: Venom Stinger reaches 10 ft")
	eq(abl.range_for(small, sting, {}), 5, "Scorpionfolk: Venom Stinger reaches 5 ft")
	check(c.counts_mounted(big) and not c.counts_mounted(small), "Girtablilu counts as mounted")
	eq(c.swim_check_mod(big), -10, "Girtablilu: -10 to swimming")
	eq(c.grapple_escape_for(big), 10, "Girtablilu pincers: escape power 10")
	eq(c.grapple_escape_for(small), 8, "others: escape power 8")
	var on_dmg: Array = abl.spec(sting).on_damage
	abl.apply_effects(big, foe, on_dmg)
	check(c.has_cond(foe, "scorpion_venom") and not c.has_cond(foe, "daze"), "the sting poisons; no Daze without Paralytic Venom")
	abl.apply_effects(small, foe, on_dmg)
	check(c.has_cond(foe, "daze"), "Paralytic Venom: a second sting on a poisoned target Dazes")
	var hp0 := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) < hp0 and int(foe.hp) >= hp0 - 8, "Scorpion Venom: 1d8 at the end of its turn")
	check(not c.has_cond(foe, "scorpion_venom"), "Scorpion Venom wears off after it hits")
	var hp1 := int(foe.hp)
	c._end_of_turn(foe)
	eq(int(foe.hp), hp1, "...and only once")

# ---------------------------------------------------------------- item pictures, rulebook, PDF + import (0.29)

func test_item_art_and_rulebook() -> void:
	check(ItemArt.texture("healing-potion") != null, "item pictures: the Healing Potion has its official picture")
	check(ItemArt.texture("healing-potion", true) != null, "item pictures: and a large one")
	check(ItemArt.texture("no-such-item") == null, "item pictures: an item without one gets none")
	var ver := RulesData.open().version
	check(RulebookView.load_book(ver, 0).size() > 20, "rulebook: the rulebook splits into sections")
	check(RulebookView.load_book(ver, 1).size() > 5, "rulebook: the setting guide loads")
	check(RulebookView.load_book(ver, 2).size() > 50, "rulebook: the keywords load")
	var r := RulebookView.find_all(ver, "grapple")
	check(not r.is_empty() and r.any(func(x): return "Grapple" in str(x.snippet) or "grapple" in str(x.snippet)), "rulebook: search finds Grapple with a snippet")
	eq(RulebookView.highlight("[b]Burn[/b] burning", "burn"), "[b][bgcolor=#f2c75c]Burn[/bgcolor][/b] [bgcolor=#f2c75c]burn[/bgcolor]ing", "rulebook: matches are marked outside tags only")
	var bb := RulebookView.html_to_bb("<p>A [x] &amp; <strong>b</strong></p><table><tbody><tr><td>1</td><td>2</td></tr></tbody></table>")
	check("[lb]x[rb]" in bb and "[b]b[/b]" in bb and "[table=2]" in bb and "&" in bb, "rulebook: HTML becomes safe BBCode (brackets, bold, tables)")


func _import_sample() -> CharacterBuilder:
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	b.name = "Pdf Roundtrip"
	b.set_race("human")
	b.main = {"power": 3, "focus": 2, "agility": 2, "toughness": 1}
	b.sub = {"fitness": 2, "cunning": 1, "reason": 1, "awareness": 1, "presence": 0}
	b.set_class_steps("fighter", 2)
	b.items["healing-potion"] = 2
	return b


func test_pdf_attachment_roundtrip() -> void:
	var b := _import_sample()
	var sheet := b.build().to_dict()
	var pdf := PdfWriter.new()
	var img := Image.create(40, 50, false, Image.FORMAT_RGB8)
	img.fill(Color.WHITE)
	pdf.add_image_page(img, PdfWriter.LETTER)
	pdf.attach_file("pdf-roundtrip.json", JSON.stringify(sheet).to_utf8_buffer(), "application/json", "Lyrian Tablet character", true)
	var bytes := pdf.to_bytes()
	check("/EmbeddedFiles" in bytes.get_string_from_ascii(), "PDF: the character rides along as an attachment")
	var r := PdfReader.from_bytes(bytes)
	check(r.is_pdf(), "PDF reader: sees a PDF")
	var back := r.lyrian_sheet()
	eq(str(back.get("name", "")), "Pdf Roundtrip", "PDF: our sheet comes back out of the PDF")
	var res := CharImport.read_pdf(r, RulesData.open())
	check(res.ok and res.kind == CharImport.KIND_OURS_PDF and res.sheet.has("creation"), "import: our sheet PDF imports as our character")
	var plain := PdfWriter.new()
	plain.add_image_page(img, PdfWriter.LETTER)
	var res2 := CharImport.read_pdf(PdfReader.from_bytes(plain.to_bytes()), RulesData.open())
	check(not res2.ok and "no character data" in str(res2.error), "import: a PDF without a character says so")


func test_import_aschar() -> void:
	var rd := RulesData.open()
	var file := {"format": "angelssword-character", "version": 1, "character": {
		"name": "Official Ana", "gameMode": "lyrian",
		"race": {"primaryRaceId": "human", "primaryRaceName": "Human"},
		"raceBonuses": {"mainStat": "Power", "subStat": "Fitness", "mainVal": 1, "subVal": 1},
		"mainStats": {"power": 3, "focus": 2, "agility": 2, "toughness": 1},
		"subStats": {"fitness": 2, "cunning": 1, "reason": 1, "awareness": 1, "presence": 0},
		"classes": [{"classId": "fighter", "name": "Fighter", "tier": 1, "levels": 2}, {"classId": "nope-class", "name": "Made Up", "levels": 1}],
		"breakthroughs": [{"breakthroughId": "skill-training::Athletics", "name": "Skill Training", "choice": ""}],
		"skills": {"Athletics": {"points": 4, "expertise": [{"name": "Climbing", "points": 1}]}},
		"equipment": [{"itemId": "healing-potion", "name": "Healing Potion", "qty": 3}, {"name": "Homemade Thing", "qty": 1}],
		"resources": {"clim": 0}}}
	var res := CharImport.read_dict(file, rd)
	check(res.ok and res.has("builder"), "import .aschar: it reads")
	var b: CharacterBuilder = res.builder
	eq(b.name, "Official Ana", "import .aschar: name")
	eq(b.race_id, "human", "import .aschar: race by id")
	eq(b.race_main_choice, "power", "import .aschar: the human's +1 main stat pick")
	eq(int(b.main.power), 3, "import .aschar: stats")
	eq(int(b.class_entry("fighter").get("steps", 0)), 2, "import .aschar: class with its steps")
	check(b.breakthroughs.has("skill-training"), "import .aschar: a repeatable breakthrough's ::choice suffix is dropped")
	eq(int(b.items.get("healing-potion", 0)), 3, "import .aschar: items with quantities")
	eq(int(b.free_skills.get("Athletics", 0)), 4, "import .aschar: skill points")
	check(b.free_expertises.has("Athletics: Climbing"), "import .aschar: expertises")
	var notes := "\n".join(res.notes)
	check("Made Up" in notes and "Homemade Thing" in notes, "import .aschar: unknown class and item are listed, not dropped silently")
	var bare := CharImport.read_dict(file.character, rd)
	check(bare.ok and (bare.builder as CharacterBuilder).name == "Official Ana", "import .aschar: a bare official character model reads too")
	check(not CharImport.read_dict({"hello": 1}, rd).ok, "import: other JSON is refused")


func _vb_state() -> Dictionary:
	return {"ui": {"gameVersion": "0.13.3"},
		"fields": {"Name": "Verbose Vex", "Power": "3", "Focus": "2", "Agility": "2", "Toughness": "1",
			"Fitness": "2", "Cunning": "1", "Reason": "1", "Awareness": "1", "Presence": "0", "SkillPoint1": "3", "SkillPoint17": "2"},
		"builder": {"startMode": "standard", "selectedRaceId": "chimera", "selectedAncestryId": "bearfolk",
			"selectedClassIds": ["rogue"], "classAbilityProgress": {"rogue": 3},
			"selectedBreakthroughIds": [], "selectedItemIds": ["healing-potion"], "itemQuantities": {"healing-potion": 2}},
		"play": {"inventoryItems": [], "playerNotes": "Likes honey."}}


func test_import_vb_json() -> void:
	var rd := RulesData.open()
	var st := _vb_state()
	st["vttSummary"] = {"hp": 30}
	var res := CharImport.read_dict(st, rd)
	check(res.ok and res.kind == CharImport.KIND_VB, "import builder JSON: it reads")
	var b: CharacterBuilder = res.builder
	eq(b.name, "Verbose Vex", "import builder JSON: name")
	eq([b.race_id, b.subrace_id], ["chimera", "bearfolk"], "import builder JSON: race and sub-race")
	eq(int(b.sub.fitness), 2, "import builder JSON: stats from the sheet fields")
	eq(int(b.class_entry("rogue").get("steps", 0)), 3, "import builder JSON: class progress = steps")
	eq(int(b.free_skills.get("Athletics", 0)), 3, "import builder JSON: SkillPoint1 is Athletics")
	eq(int(b.free_skills.get("Perception", 0)), 2, "import builder JSON: SkillPoint17 is Perception")
	eq(int(b.items.get("healing-potion", 0)), 2, "import builder JSON: cart items with quantities")
	eq(b.notes, "Likes honey.", "import builder JSON: player notes")


## A PDF the way pdf-lib writes the builder's hidden fields: inside a compressed object stream,
## values as UTF-16 hex strings, the state gzip+base64 in chunks.
func _vb_pdf(state: Dictionary, chunk := 40) -> PackedByteArray:
	var b64 := Marshalls.raw_to_base64(JSON.stringify(state).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP))
	var chunks := []
	var i := 0
	while i < b64.length():
		chunks.append(b64.substr(i, chunk))
		i += chunk
	var hexs := func(t: String) -> String:
		var h := "FEFF"
		for ch in t:
			h += "%04X" % ch.unicode_at(0)
		return "<" + h + ">"
	var man := JSON.stringify({"format": "LYRIAN_STATE_V2", "encoding": "gzip-base64", "chunkCount": chunks.size(), "chunkSize": chunk, "originalLength": 0})
	var objs := "<< /FT /Tx /Ff 1 /T (_LyrianStateManifest) /V %s /Kids [] >>\n" % hexs.call(man)
	for k in chunks.size():
		objs += "<< /V (%s) /T (_LyrianStateChunk_%04d) /FT /Tx >>\n" % [chunks[k], k + 1]
	var data := objs.to_ascii_buffer().compress(FileAccess.COMPRESSION_DEFLATE)
	var out := "%PDF-1.7\n1 0 obj\n<< /Type /Catalog >>\nendobj\n2 0 obj\n<< /Type /ObjStm /N 9 /First 0 /Filter /FlateDecode /Length ".to_ascii_buffer()
	out.append_array(("%d >>\nstream\n" % data.size()).to_ascii_buffer())
	out.append_array(data)
	out.append_array("\nendstream\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n".to_ascii_buffer())
	return out


func test_import_vb_pdf() -> void:
	var rd := RulesData.open()
	var r := PdfReader.from_bytes(_vb_pdf(_vb_state()))
	var st := r.vb_state()
	eq(str(st.get("fields", {}).get("Name", "")), "Verbose Vex", "builder PDF: the hidden state comes out of the form fields")
	var res := CharImport.read_pdf(r, rd)
	check(res.ok and res.kind == CharImport.KIND_VB_PDF and (res.builder as CharacterBuilder).subrace_id == "bearfolk", "import builder PDF: it becomes a character")
	eq(PdfReader.read_string("(a\\(b\\) \\101)", 0)[0], "a(b) A", "PDF strings: escapes and octal")
	eq(PdfReader.read_string("<FEFF00480069>", 0)[0], "Hi", "PDF strings: UTF-16 hex")

## Real saves from VerboseBard's builder (tests/fixtures/lyrian-chronicles-builder): race, classes and the
## skill totals his site showed. Known differences: the Fighter's Heart (+1 Fitness by the class text) and
## points left over the cap after trimming the free ones.
func test_import_vb_fixtures() -> void:
	var rd := RulesData.open()
	var dir := "res://tests/fixtures/lyrian-chronicles-builder/"
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "expected.json")).files
	var want_race := {"catfolk-hunter-archer-mirane.json": ["chimera", "catfolk", ""], "demon-sneak-thief-standard.json": ["demon", "", "wi"],
		"human-control-wizard-mirane.json": ["human", "", ""], "human-shield-warrior-standard.json": ["human", "", ""],
		"human-sneak-thief-standard-used.json": ["human", "", ""]}
	var allowed_diffs := {"human-shield-warrior-standard.json": 2, "human-control-wizard-mirane.json": 1}
	for f in expected:
		var res := CharImport.read(ProjectSettings.globalize_path(dir + f), rd)
		check(res.ok and res.kind == CharImport.KIND_VB, "builder save %s imports" % f)
		if not res.ok:
			continue
		var b: CharacterBuilder = res.builder
		eq([b.race_id, b.subrace_id, b.clan], want_race.get(f, []), "builder save %s: race, sub-race, demon house" % f)
		eq(b.name, str(expected[f].name), "builder save %s: name" % f)
		var ch := b.build()
		var diffs := []
		for s in expected[f].skills:
			if RulesConst.SKILLS.has(s) and ch.skill_total(s) != int(str(expected[f].skills[s])):
				diffs.append("%s %d/%s" % [s, ch.skill_total(s), expected[f].skills[s]])
		check(diffs.size() <= int(allowed_diffs.get(f, 0)), "builder save %s: skill totals match the builder (%s)" % [f, ", ".join(diffs)])
	var demon := CharImport.read(ProjectSettings.globalize_path(dir + "demon-sneak-thief-standard.json"), rd)
	var db: CharacterBuilder = demon.builder
	eq(int(db.class_entry("saboteur").get("steps", 0)), 1, "builder save: the demon house's free class is kept")
	eq(str(db.class_entry("rogue").get("heart", "")), "cunning", "builder save: a one-stat Heart is set")
	eq(str(db.class_entry("rogue").get("soul", "")), "focus", "builder save: the Soul pick comes over")
	check(db.bt_choices.any(func(c): return c.get("skills", {}).has("Roguecraft")), "builder save: Skill Training targets come over")
	var wiz := CharImport.read(ProjectSettings.globalize_path(dir + "human-control-wizard-mirane.json"), rd)
	check((wiz.notes as Array).any(func(n): return "Elementalist" in str(n)), "builder save: a class only planned there is listed, not added")
	eq((wiz.builder as CharacterBuilder).race_main_choice, "focus", "builder save: the human's stat pick")


extends SceneTree

var passed := 0
var failed := 0

func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)

func _initialize() -> void:
	var rd := RulesData.open()
	var builder := CharacterBuilder.new(rd)
	builder.name = "Attack options test"
	builder.set_race("human")
	builder.main = {"power": 3, "focus": 2, "agility": 1, "toughness": 1}
	builder.items = {"polearm--two-handed-": 1, "bow--two-handed-": 1}
	var ch := builder.build()
	ch.proficiencies = [Proficiency.UNARMED, "Polearms", "Bow"]
	var state := TableState.new()
	state.map = BattleMap.new(24, 8)
	var pc := state.add_token({"name": "Test attacker", "side": "party", "cell": [1, 1], "hp": 50, "ap": 4})
	var dst := state.add_token({"name": "Test defender", "side": "enemy", "cell": [3, 1], "hp": 50})
	var dice := Dice.new(200)
	var c := Combat.new(state, dice, rd, {int(pc.id): ch})
	var p := c.profile(pc)
	var w: Dictionary = p.weapons[0]
	for kind in ["light", "heavy", "precise", "thrown_light", "thrown_heavy"]:
		pc.conditions = {"aim": {"value": 2}, "next_damage": {"value": 3}, "unbalanced": {"value": 1}}
		var old_state: Dictionary = pc.duplicate(true)
		var seed_state := dice.rng.state
		var card := c.attack_option(pc, kind, w, p)
		check(pc == old_state and dice.rng.state == seed_state, "%s preview preserves dice and token" % kind)
		var target := c.attack_check(pc, dst, kind, w)
		var roll := c.roll_attack(pc, kind, w)
		check(card.accuracy == roll.acc_bonus and card.damage == roll.expr and card.bonus == roll.dmg_bonus,
			"%s preview matches rolled modifiers" % kind)
		check(target.cost_ap == card.ap and card.ap == Combat.AP_COST[kind] + 1, "%s matches cost with Unbalanced" % kind)
		check(not c.has_cond(pc, "aim") and not c.has_cond(pc, "next_damage"), "%s resolution spends modifiers" % kind)
	pc.conditions = {}
	var profile := c.profile(pc)
	# Load after the Session autoload is registered by the engine.
	var fixture = load("res://tests/attack_card_fixture.gd")
	if fixture == null or not fixture.can_instantiate():
		print("FAIL: table controls could not be loaded")
		quit(1)
		return
	var t = fixture.new()
	t.state = state
	t.combat = c
	t.info_box = VBoxContainer.new()
	t.add_child(t.info_box)
	t.selected = int(pc.id)
	t._weapon_cards(pc, profile)
	var polearm_card: Button
	var heavy: Button
	var bow_card: Button
	for control in t.info_box.get_children():
		if control is Button:
			if control.text == "Polearm (Two-Handed)":
				polearm_card = control
			elif control.text.begins_with("Heavy "):
				heavy = control
			elif control.text == "Bow (Two-Handed)":
				bow_card = control
	check(polearm_card != null and bow_card != null and heavy != null, "table weapon cards: %s" % str(profile.weapons))
	if heavy:
		check("5d6" in heavy.text and "10 ft" in heavy.text and "to hit" in heavy.text, "Heavy button: %s" % heavy.text)
		heavy.pressed.emit()
		check(t.target_mode == "heavy" and t._weapon_of(pc).item_id == "polearm--two-handed-", "button targets with the shown weapon")
	if bow_card:
		bow_card.pressed.emit()
		check(t._weapon_of(pc).item_id == "bow--two-handed-" and t.target_mode == "", "changing weapon updates ability and attack selection")
		var bow_profile: Dictionary = t._weapon_of(pc)
		check(c.attack_option(pc, "light", bow_profile, profile).range_ft > 100, "bow card reports ranged distance")
	var printed := SheetPages.sheet_data(builder)
	var printed_profile := Combat.character_profile(builder.build(), rd)
	check(printed.attacks.size() == printed_profile.weapons.size(), "sheet includes all legacy candidates")
	for i in printed.attacks.size():
		var row: Dictionary = printed.attacks[i]
		for kind in ["light", "heavy", "precise", "thrown_light", "thrown_heavy"]:
			check(row[kind] == Combat.base_attack_numbers(printed_profile, kind, printed_profile.weapons[i]), "%s %s uses combat numbers on paper" % [row.name, kind])
	check(SheetPages.sheet_data(null).attacks.is_empty(), "blank paper sheet stays blank")
	var pistol := "pistol--one-handed-"
	var dagger := "light-sword--one-handed-"
	ch.items = {pistol: 2, dagger: 1, "shield": 1, "polearm--two-handed-": 1}
	var gun_key := rd.find("key_abilities", "abilityId", "gun-martial-arts")
	var extra := rd.find("abilities", "trueAbilityId", "extra-arms")
	ch.abilities = []
	ch.equipped = {"main": "polearm--two-handed-"}
	check(not has_fist(ch, rd), "two handed weapon occupies both hands")
	ch.equipped = {"main": pistol}
	check(has_fist(ch, rd), "pistol and an empty hand allow Unarmed")
	ch.equipped = {"main": pistol, "off": pistol}
	check(not has_fist(ch, rd), "ordinary dual-pistol user has no free hand")
	ch.abilities = [gun_key.indexId]
	check(has_fist(ch, rd), "Gun Martial Arts allows two pistols")
	ch.equipped = {"main": pistol, "off": dagger}
	check(not has_fist(ch, rd), "Gun Martial Arts excludes a different off-hand weapon")
	ch.equipped = {"main": pistol, "shield": "shield"}
	check(not has_fist(ch, rd), "pistol and shield occupy two hands")
	ch.abilities = [extra.indexId]
	check(has_fist(ch, rd), "a character with Extra Arms can still use unarmed")
	ch.abilities = []
	ch.equipped = {}
	check(has_fist(ch, rd), "legacy carried-only gear retains Unarmed")
	ch.items = {"polearm--two-handed-": 1, "bow--two-handed-": 1}
	ch.proficiencies = ["Polearms", "Bow"]
	t.rd = rd
	t.characters = {int(pc.id): ch}
	pc.rp = 2
	dst.cell = [3, 1]
	t.weapon_choice[int(pc.id)] = 1 # legacy carried bow selected; only the polearm threatens at 10 ft
	await t._opportunity(pc, dst, "moves away")
	check(t.last_roll.get("weapon", "") == "Polearm (Two-Handed)" and "5d6" in str(t.last_roll.get("expr", "")), "real opportunity handler rolls with the threatening two-handed weapon")
	check(t.last_roles.has("heavy_polearms"), "opportunity animation uses the same weapon as the roll")
	var fist: Dictionary = c.profile(pc).weapons.back()
	check(not c.attack_check(pc, dst, "opp_light", fist).ok, "unarmed cannot borrow the polearm's reach")
	dst.cell = [2, 1]
	t.weapon_choice[int(pc.id)] = 2  # explicitly selected Unarmed on a legacy loadout
	await t._opportunity(pc, dst, "moves away")
	check(t.last_roll.get("expr", "") == "1" and t.last_roll.get("weapon", "") == "Unarmed", "selected untrained fist rolls its own damage at 5 ft")
	ch.equipped = {"main": "bow--two-handed-"}
	t.last_roll = {}
	await t._opportunity(pc, dst, "moves away")
	check(t.last_roll.is_empty(), "archer with occupied hands has no basic melee opportunity attack")
	var generic := state.add_token({"name": "Stat block", "side": "enemy", "cell": [3, 1], "hp": 50, "custom": {"lightAttack": "+2 Accuracy, 2d4+3"}})
	var monster: Dictionary = c.opportunity_weapon(generic, dst, c.profile(generic).weapons.back())
	check(not monster.is_empty() and not monster.ranged and c.roll_attack(generic, "opp_light", monster).expr == "2d4+3", "stat-block creature keeps its own melee attack")
	t.free()
	print("Attack options: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

func has_fist(ch: Character, rd: RulesData) -> bool:
	return Combat.weapons_for(ch, rd).any(func(w): return w.name == "Unarmed")

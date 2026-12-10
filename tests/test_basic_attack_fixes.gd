extends SceneTree
## Synthetic offline fixtures. Run on stock and patched builds for a before/after comparison.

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
	var state := TableState.new()
	state.map = BattleMap.new(24, 8)
	var pc := state.add_token({"name": "Test attacker", "side": "party", "cell": [1, 1], "hp": 50})
	var foe := state.add_token({"name": "Test defender", "side": "enemy", "cell": [7, 1], "hp": 50})
	var ch := Character.new()
	ch.main.focus = 2
	ch.main.power = 3
	ch.proficiencies = ["Light Armor"]
	var c := Combat.new(state, Dice.new(7), rd, {int(pc.id): ch})
	var fist: Dictionary = Combat.weapons_for(ch, rd).back()
	for kind in ["light", "heavy", "precise", "opp_light"]:
		check(c.roll_attack(pc, kind, fist).expr == "1", "untrained unarmed %s deals 1" % kind)
	ch.proficiencies = [Proficiency.UNARMED]
	fist = Combat.weapons_for(ch, rd).back()
	check(c.roll_attack(pc, "light", fist).expr == c.profile(pc).light.dmg, "trained unarmed uses one-handed formula")
	for pair in [["scythe--two-handed-", 5], ["shock-stick", 5], ["lance--one-handed-", 10], ["polearm--two-handed-", 10]]:
		var weapon := Combat.weapon_info(rd.find("items", "itemId", pair[0]))
		check(weapon.reach == pair[1], "%s base reach %d" % pair)
	for pair in [["thrown--one-handed-", 30], ["thrown--two-handed-", 60], ["set-of-missiles--one-handed-", 30]]:
		var item := rd.find("items", "itemId", pair[0])
		ch.items = {pair[0]: 1}
		ch.proficiencies = [Proficiency.needed_for_item(rd, item)]
		var modes := Combat.weapons_for(ch, rd)
		var ranged: Dictionary = {}
		var melee: Dictionary = {}
		for w in modes:
			if w.name == item.name:
				if w.ranged:
					ranged = w
				else:
					melee = w
		check(not ranged.is_empty(), "%s has a native ranged mode" % item.name)
		if not ranged.is_empty():
			for kind in ["light", "heavy", "precise"]:
				foe.cell = [1 + int(pair[1]) / 5, 1]
				var normal := c.attack_check(pc, foe, kind, ranged)
				check(normal.ok and normal.ranged, "%s ordinary %s reaches %d ft" % [item.name, kind, pair[1]])
				foe.cell[0] += 1
				check(not c.attack_check(pc, foe, kind, ranged).ok, "%s %s ends at printed range" % [item.name, kind])
			var heavy := c.roll_attack(pc, "heavy", ranged)
			check(heavy.expr == c.profile(pc).heavy.dmg, "ranged Heavy uses ranged damage")
		for mode in modes:
			if mode.name == "Unarmed":
				continue
			foe.cell = [4, 1]
			check(c.attack_check(pc, foe, "thrown_light", mode).ok, "generic throw reaches 15 ft")
			foe.cell = [5, 1]
			check(not c.attack_check(pc, foe, "thrown_heavy", mode).ok, "generic throw stops at 15 ft")
		if str(pair[0]).begins_with("thrown--"):
			check(not melee.is_empty(), "Switch Hit retains its ordinary melee mode")
			if not melee.is_empty():
				foe.cell = [2, 1]
				var adjacent := c.attack_check(pc, foe, "heavy", melee)
				check(adjacent.ok and not adjacent.ranged, "adjacent Heavy is melee")
				if melee.two_handed:
					check(c.roll_attack(pc, "heavy", melee).expr == c.profile(pc).heavy_2h_dmg, "melee Heavy keeps 5d6")
		else:
			check(melee.is_empty(), "Set of Missiles has only a ranged profile")
	var bow := Combat.weapon_info(rd.find("items", "itemId", "bow--two-handed-"))
	var crossbow := Combat.weapon_info(rd.find("items", "itemId", "crossbow--two-handed-"))
	check(bow.get("high_ground", false), "Bow has High Ground")
	check(not crossbow.get("high_ground", false), "Crossbow has its own property")
	foe.cell = [5, 1]
	check(not c.attack_check(pc, foe, "thrown_heavy", bow).ok, "throwing a bow still stops at 15 ft")
	ch.items = {"thrown--one-handed-": 1}
	ch.proficiencies = ["Thrown", "Bow"]
	state.combat = {"active": true, "phase": "turns", "order": [pc.id], "turn": 0}
	for mode in c.profile(pc).weapons:
		if mode.name != "Unarmed":
			check(c.dual_wield_index(pc, mode, "light") == -1, "two Switch Hit modes are one weapon")
	ch.items["light-sword--one-handed-"] = 1
	ch.proficiencies.append("Light Swords")
	for mode in c.profile(pc).weapons:
		if str(mode.name).begins_with("Thrown"):
			var second := c.dual_wield_index(pc, mode, "light")
			check(second >= 0 and str(c.profile(pc).weapons[second].name).begins_with("Light Sword"), "a real second weapon still qualifies")
	print("Basic attack fixes: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

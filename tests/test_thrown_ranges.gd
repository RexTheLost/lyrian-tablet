extends SceneTree
## Throw distances: the generic Thrown Attack (15 ft), Thread Daggers (30 ft), a one-handed
## Thrown weapon (30 ft), a two-handed Thrown weapon (60 ft) and a Set of Missiles (30 ft).
## Synthetic offline fixtures.

var passed := 0
var failed := 0
var rd := RulesData.open("0.13.3")
var state: TableState
var pc: Dictionary
var foe: Dictionary
var ch: Character
var c: Combat


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


## The attacker stands on square 1; put the target `feet` away on the same row.
func at(feet: int) -> void:
	foe.cell = [1 + feet / 5, 1]


## Give the character one weapon (with its proficiency) and return its attack modes by kind.
func modes_of(item_id: String) -> Dictionary:
	var item := rd.find("items", "itemId", item_id)
	ch.items = {item_id: 1}
	ch.proficiencies = [Proficiency.needed_for_item(rd, item)]
	var out := {"name": str(item.get("name", "")), "melee": {}, "ranged": {}}
	for w in Combat.weapons_for(ch, rd):
		if w.name == out.name:
			out["ranged" if w.ranged else "melee"] = w
	return out


func reaches_exactly(weapon: Dictionary, feet: int, label: String) -> void:
	for kind in ["light", "heavy", "precise"]:
		at(feet)
		var hit := c.attack_check(pc, foe, kind, weapon)
		check(hit.ok and hit.ranged, "%s: %s reaches %d ft" % [label, kind, feet])
		at(feet + 5)
		check(not c.attack_check(pc, foe, kind, weapon).ok, "%s: %s stops after %d ft" % [label, kind, feet])


func _initialize() -> void:
	state = TableState.new()
	state.map = BattleMap.new(24, 8)
	pc = state.add_token({"name": "Test thrower", "side": "party", "cell": [1, 1], "hp": 50})
	foe = state.add_token({"name": "Test target", "side": "enemy", "cell": [7, 1], "hp": 50})
	ch = Character.new()
	ch.main.focus = 2
	ch.main.power = 3
	c = Combat.new(state, Dice.new(11), rd, {int(pc.id): ch})

	# ---- the generic Thrown Attack: any weapon, 15 ft
	var sword := modes_of("light-sword--one-handed-")
	check(not sword.melee.is_empty() and sword.ranged.is_empty(), "A Light Sword has no ranged mode of its own")
	for kind in ["thrown_light", "thrown_heavy"]:
		at(15)
		check(c.attack_check(pc, foe, kind, sword.melee).ok, "Plain throw (%s) reaches 15 ft" % kind)
		at(20)
		check(not c.attack_check(pc, foe, kind, sword.melee).ok, "Plain throw (%s) stops after 15 ft" % kind)
	check(Combat.THROWN_RANGE == 15, "The generic Thrown Attack range is still 15 ft")

	# ---- Saboteur Thread Daggers: "throw this weapon up to 30ft as if it was a throwing weapon"
	var daggers := modes_of("saboteur-thread-daggers--one-handed-")
	check(not daggers.ranged.is_empty(), "Thread Daggers have a throw mode")
	check(not daggers.melee.is_empty(), "Thread Daggers keep their melee mode")
	if not daggers.ranged.is_empty():
		check(int(daggers.ranged.range) == 30, "Thread Daggers throw mode is 30 ft")
		reaches_exactly(daggers.ranged, 30, "Thread Daggers")
		check(c.roll_attack(pc, "light", daggers.ranged).expr == c.profile(pc).light.dmg, "A thrown Thread Dagger deals ordinary Light damage")
	if not daggers.melee.is_empty():
		at(5)
		var close := c.attack_check(pc, foe, "light", daggers.melee)
		check(close.ok and not close.ranged, "Thread Daggers adjacent attack is melee")
		at(10)
		check(not c.attack_check(pc, foe, "light", daggers.melee).ok, "Thread Daggers melee mode does not reach 10 ft")
		check(int(daggers.melee.reach) == 5, "Thread Daggers melee reach stays 5 ft")

	# ---- native throwing weapons: the range printed on the item
	var one_hand := modes_of("thrown--one-handed-")
	check(not one_hand.ranged.is_empty() and int(one_hand.ranged.get("range", 0)) == 30, "One-handed Thrown weapon: 30 ft mode")
	if not one_hand.ranged.is_empty():
		reaches_exactly(one_hand.ranged, 30, "Thrown (One-Handed)")
	check(not one_hand.melee.is_empty(), "One-handed Thrown weapon keeps its melee mode")

	var two_hand := modes_of("thrown--two-handed-")
	check(not two_hand.ranged.is_empty() and int(two_hand.ranged.get("range", 0)) == 60, "Two-handed Thrown weapon: 60 ft mode")
	if not two_hand.ranged.is_empty():
		reaches_exactly(two_hand.ranged, 60, "Thrown (Two-Handed)")
	check(not two_hand.melee.is_empty(), "Two-handed Thrown weapon keeps its melee mode")

	var missiles := modes_of("set-of-missiles--one-handed-")
	check(not missiles.ranged.is_empty() and int(missiles.ranged.get("range", 0)) == 30, "Set of Missiles: 30 ft")
	if not missiles.ranged.is_empty():
		reaches_exactly(missiles.ranged, 30, "Set of Missiles")
	check(missiles.melee.is_empty(), "Set of Missiles is ranged only")

	# ---- the generic throw is not lengthened by a weapon's own range
	for pack in [daggers, one_hand, two_hand]:
		if pack.melee.is_empty():
			continue
		at(15)
		check(c.attack_check(pc, foe, "thrown_light", pack.melee).ok, "%s: generic Thrown Attack reaches 15 ft" % pack.name)
		at(20)
		check(not c.attack_check(pc, foe, "thrown_light", pack.melee).ok, "%s: generic Thrown Attack stops after 15 ft" % pack.name)

	# ---- Thread Daggers still pair with a second weapon; their two modes are one weapon
	ch.items = {"saboteur-thread-daggers--one-handed-": 1}
	ch.proficiencies = [Proficiency.needed_for_item(rd, rd.find("items", "itemId", "saboteur-thread-daggers--one-handed-"))]
	state.combat = {"active": true, "phase": "turns", "order": [pc.id], "turn": 0}
	for mode in c.profile(pc).weapons:
		if mode.name != "Unarmed":
			check(c.dual_wield_index(pc, mode, "light") == -1, "The two Thread Dagger modes are one weapon for dual wield")

	print("Thrown ranges: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

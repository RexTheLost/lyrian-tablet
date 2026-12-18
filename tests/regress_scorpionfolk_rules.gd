extends SceneTree
## Homebrew Scorpionfolk (homebrew/Scorpionfolk.txt) against its own text, on the real table:
## the Girtablilu's 10 ft Venom Stinger is a melee tail strike (no opportunity attack, Physical strike,
## the venom is Poison), the venom's timing and "does not stack", the climbing penalty, Sand Ambush
## (ends on a move or another action, not usable next to an enemy, its next attack can't be Dodged)
## and the stinger card's range. Private build, step 2 of the 0.28.17 port (2026-12-13).

class RiggedDice extends Dice:
	var next_d20: Array = []
	func d20() -> int:
		return int(next_d20.pop_front()) if not next_d20.is_empty() else super()

const GIRTA := "girtablilu--scorpionfolk-"

var passed := 0
var failed := 0
var table
var rd: RulesData
var dice := RiggedDice.new(17)
var me: Dictionary       # the Scorpionfolk (a Girtablilu or not)
var foe: Dictionary
var foe2: Dictionary


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func _initialize() -> void:
	run.call_deferred()


## A clear 100 x 24 map on me's turn. me is a Scorpionfolk (Large Girtablilu if girta), fists only.
## foe next to me unless placed, foe2 10 ft away.
func setup(girta: bool, cells := {}, foe_rp := 0) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	d.map = BattleMap.new(100, 24).to_dict()
	var by := {}
	for t in d.tokens:
		by[str(t.name)] = t
	var m: Dictionary = by["Preview Gadgeteer"]
	for t in [m, by["Preview Performer"]]:
		t.erase("character")      # the sheet on the token, not the one in the file
	m.sheet.creation.race_id = "chimera"
	m.sheet.creation.subrace_id = "scorpionfolk"
	m.sheet.creation.breakthroughs = [GIRTA] if girta else []
	m.sheet.abilities = []        # filled from the sub-race on load (Character.from_dict)
	m.sheet.proficiencies = [Proficiency.UNARMED]
	m.sheet.equipped = {}
	m.sheet.items = {}
	m.size = "Large" if girta else "Medium"
	m.mana = 9
	m.ap = 6
	by["Preview Performer"].sheet.abilities = []
	var f: Dictionary = by["Practice Target"]
	f.custom = {"evasion": "10 / 30", "guard": "4 / 30", "rp": str(foe_rp), "ap": "4", "power": "3", "focus": "2", "lightAttack": "+30 Accuracy, 2d4+3", "heavyAttack": "+30 Accuracy, 4d6+6"}
	f.hp = 400
	f.max_hp = 400
	f.rp = foe_rp
	var f2: Dictionary = f.duplicate(true)
	f2.id = 4
	f2.name = "Second Target"
	f2.rp = 0
	f2.custom.rp = "0"
	d.tokens.append(f2)
	d.next_id = 20
	var at := {"me": [10, 10], "pal": [10, 20], "foe": [12, 10] if girta else [11, 10], "foe2": [13, 10] if girta else [12, 10]}
	at.merge(cells, true)
	m.cell = at.me
	by["Preview Performer"].cell = at.pal
	f.cell = at.foe
	f2.cell = at.foe2
	d.combat = {"active": true, "phase": "turns", "mode": "combat", "round": 1, "order": [2, 1, 3, 4], "turn": 0, "concluded": []}
	d.zones = []
	table.target_mode = ""
	table.busy = false
	table.apply_state_dict(d)
	me = table.state.token(2)
	foe = table.state.token(3)
	foe2 = table.state.token(4)
	table.rolls = []
	table.manual = []
	table.answers = {}
	table.asked = []
	dice.next_d20 = []


func card(id: String) -> Dictionary:
	for cd in table.abl().list_for(me):
		if str(cd.id) == id:
			return cd
	return {}


func use(id: String, targets: Array) -> void:
	await table._execute_ability(me, card(id), targets, 0)


## Save the table to text and load it back, as a save file does.
func reload() -> void:
	table.apply_state_dict(JSON.parse_string(JSON.stringify(table.state.to_dict())))
	me = table.state.token(2)
	foe = table.state.token(3)
	foe2 = table.state.token(4)


func cond(t: Dictionary, n: String) -> bool:
	return table.cmb().has_cond(t, n)


func rolls_by(t: Dictionary) -> Array:
	return table.rolls.filter(func(r): return int(r.att) == int(t.id))


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/class_ability_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [reach_melee, strike_type, venom_timing, climbing, sand_ambush, card_range]:
		await part.call()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## Girtablilu: "Your Venom Stinger has a range of 10 ft instead of 5 ft" - a tail strike (Unarmed
## Strike), so a reach melee attack: rulebook "any ability with a range bigger than 5ft ... [is]
## considered ranged ... unless that ability is made using a melee weapon".
func reach_melee() -> void:
	setup(true, {}, 2)
	var c: Combat = table.cmb()
	var a: Abilities = table.abl()
	var sting := card("venom-stinger")
	var w: Dictionary = table._weapon_of(me)
	check(not sting.is_empty(), "setup: the Girtablilu has its Venom Stinger")
	check(c.distance_ft(me, foe) == 5 and c.distance_ft(me, foe2) == 10, "setup: foe next to it, foe2 10 ft away (got %d / %d)" % [c.distance_ft(me, foe), c.distance_ft(me, foe2)])
	check(a.range_for(me, sting, w) == 10, "Girtablilu: the stinger still reaches 10 ft")
	check(not bool(a.attack_mods(me, sting, w).get("ranged", true)), "the 10 ft sting is a melee attack, not a ranged one")
	check(not a.provokes(sting, me, w), "the 10 ft sting does not provoke an opportunity attack")
	# on the table: sting foe2 (10 ft) with foe right beside the Girtablilu
	dice.next_d20 = [15, 15, 15, 15]
	var rp0 := int(foe.rp)
	await use("venom-stinger", [foe2])
	check(rolls_by(foe).is_empty(), "no opportunity attack from the enemy next to it (rolls by foe: %d)" % rolls_by(foe).size())
	check(int(foe.rp) == rp0, "the adjacent enemy spent no RP")
	check(cond(foe2, "scorpion_venom"), "the 10 ft sting hit and poisoned foe2")
	var mine := rolls_by(me)
	check(not mine.is_empty() and not bool(mine[0].roll.get("ranged", true)), "the sting's roll is a melee roll")
	# the sting next to its target as well (no RP: it can't Dodge, but a Light opportunity attack is 0 RP)
	setup(true)
	dice.next_d20 = [15, 15, 15, 15]
	await use("venom-stinger", [foe])
	check(rolls_by(foe).is_empty(), "an adjacent sting does not provoke either")
	check(cond(foe, "scorpion_venom"), "the adjacent sting poisons")
	# neighbours: a real ranged ability still provokes, a plain Scorpionfolk sting stays 5 ft melee
	var bolt := a.card(rd.find("abilities", "trueAbilityId", "magic-missile"))
	if bolt.is_empty():
		bolt = a.card(rd.find("abilities", "trueAbilityId", "fire-bolt"))
	check(not bolt.is_empty() and a.provokes(bolt, me, w), "neighbour: a ranged spell still provokes")
	setup(false)
	check(a.range_for(me, card("venom-stinger"), table._weapon_of(me)) == 5, "plain Scorpionfolk: 5 ft")
	check(not a.provokes(card("venom-stinger"), me, table._weapon_of(me)), "plain Scorpionfolk: the sting does not provoke")


## The strike is a Light unarmed attack (Physical); only the venom is "Poison damage".
func strike_type() -> void:
	setup(true)
	var c: Combat = table.cmb()
	var a: Abilities = table.abl()
	var sting := card("venom-stinger")
	check(str(a.attack_mods(me, sting, table._weapon_of(me)).get("dtype", "")) == "physical", "the tail strike is Physical, not Poison (got '%s')" % str(a.attack_mods(me, sting, table._weapon_of(me)).get("dtype", "")))
	# a target with Poison damage reduction 100: the strike still lands, the venom does nothing
	c.add_condition(foe, "dr_poison", 100)
	dice.next_d20 = [15, 15, 15]
	var hp0 := int(foe.hp)
	await use("venom-stinger", [foe])
	check(int(foe.hp) < hp0, "Poison resistance does not stop the strike itself (%d -> %d)" % [hp0, int(foe.hp)])
	check(cond(foe, "scorpion_venom"), "the strike's damage poisons")
	var hp1 := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) == hp1, "the venom is Poison damage: DR 100 against Poison stops it (%d -> %d)" % [hp1, int(foe.hp)])
	check(not cond(foe, "scorpion_venom"), "the venom is used up after its one tick")
	# the venom alone (put on directly) against Poison DR 100: nothing
	setup(true)
	c = table.cmb()
	c.add_condition(foe, "dr_poison", 100)
	table.abl().apply_effects(me, foe, table.abl().spec(card("venom-stinger")).on_damage)
	var hpv := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) == hpv and not cond(foe, "scorpion_venom"), "Scorpion Venom is Poison damage: Poison DR 100 takes it all (%d -> %d)" % [hpv, int(foe.hp)])
	# no resistance: 1d8, once
	setup(true)
	c = table.cmb()
	table.abl().apply_effects(me, foe, table.abl().spec(card("venom-stinger")).on_damage)
	var hp2 := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) < hp2 and int(foe.hp) >= hp2 - 8, "without resistance the venom deals 1d8")


## "at the end of its next turn"; "Scorpion Venom does not stack".
func venom_timing() -> void:
	setup(true)
	var c: Combat = table.cmb()
	var fx: Array = table.abl().spec(card("venom-stinger")).on_damage
	# stung on the Girtablilu's turn: hits at the end of foe's next turn (the normal case)
	table.abl().apply_effects(me, foe, fx)
	var hp0 := int(foe.hp)
	c.state.combat.turn = 2          # foe's turn now
	c._end_of_turn(foe)
	check(int(foe.hp) < hp0, "stung on another turn: the venom hits at the end of the target's next turn")
	# stung during the target's own turn (a reaction or opportunity sting): not the end of this turn
	setup(true)
	c = table.cmb()
	c.state.combat.turn = 2
	check(c.current_id() == int(foe.id), "setup: it is foe's turn")
	table.abl().apply_effects(me, foe, fx)
	var hp1 := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) == hp1 and cond(foe, "scorpion_venom"), "stung during its own turn: nothing at the end of that turn")
	reload()      # the waiting venom survives a save and load
	c = table.cmb()
	c._end_of_turn(foe)
	check(int(foe.hp) < hp1 and not cond(foe, "scorpion_venom"), "...it hits at the end of its next turn")
	# doesn't stack: a second sting during its own turn keeps the first one's timing
	setup(true)
	c = table.cmb()
	table.abl().apply_effects(me, foe, fx)
	c.state.combat.turn = 2
	table.abl().apply_effects(me, foe, fx)
	var hp2 := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) < hp2 and not cond(foe, "scorpion_venom"), "a second sting doesn't stack or delay the first venom")
	var hp3 := int(foe.hp)
	c._end_of_turn(foe)
	check(int(foe.hp) == hp3, "...and it still hits only once")


## Girtablilu: "You suffer a -10 penalty to swimming and climbing checks."
func climbing() -> void:
	setup(true)
	var c: Combat = table.cmb()
	check(c.has_method("climb_check_mod") and int(c.call("climb_check_mod", me)) == -10, "Girtablilu: -10 to climbing checks")
	check(c.swim_check_mod(me) == -10, "Girtablilu: -10 to swimming checks (unchanged)")
	setup(false)
	c = table.cmb()
	check(c.has_method("climb_check_mod") and int(c.call("climb_check_mod", me)) == 0, "plain Scorpionfolk: no climbing penalty")


## Sand Ambush: "you dig in and become hidden until you move or take an action other than Sand Ambush.
## Your next attack while hidden this way cannot be Dodged. You cannot use this while engaged in melee."
func sand_ambush() -> void:
	# not with an enemy right next to it
	setup(false)
	var a: Abilities = table.abl()
	var amb := card("sand-ambush")
	check(not amb.is_empty(), "setup: a plain Scorpionfolk has Sand Ambush")
	var r: Dictionary = a.check(me, amb)
	check(not bool(r.ok), "Sand Ambush can't be used next to an enemy (got ok=%s, %s)" % [str(r.ok), str(r.why)])
	# away from enemies: hidden
	setup(false, {"foe": [30, 10], "foe2": [40, 10]})
	var c: Combat = table.cmb()
	check(bool(table.abl().check(me, card("sand-ambush")).ok), "Sand Ambush works with no enemy next to it")
	await use("sand-ambush", [me])
	check(cond(me, "hiding"), "Sand Ambush hides")
	# moving ends it, even a sneak that keeps full cover (a wall between it and every enemy)
	for y in 24:
		table.state.map.set_terrain(Vector2i(20, y), BattleMap.T.WALL)
	check(c.cover_between(foe, me) != "none" and c.cover_between(foe2, me) != "none", "setup: a wall hides it from both enemies")
	for l in c.after_move(me, "sneak"):
		pass
	check(not cond(me, "hiding"), "moving (even sneaking behind a wall) ends the Sand Ambush")
	# neighbour: plain Hiding behind the wall survives a sneak
	c.add_condition(me, "hiding")
	for l in c.after_move(me, "sneak"):
		pass
	check(cond(me, "hiding"), "neighbour: plain Hiding survives a sneak behind cover")
	# another action ends it
	setup(false, {"foe": [30, 10], "foe2": [40, 10]})
	c = table.cmb()
	await use("sand-ambush", [me])
	me.ap = 6
	var res: Dictionary = c.do_action(me, "search")
	check(bool(res.ok) and not cond(me, "hiding"), "another action (Search) ends the Sand Ambush")
	# neighbour: plain Hiding is not ended by Search
	setup(false, {"foe": [30, 10], "foe2": [40, 10]})
	c = table.cmb()
	c.add_condition(me, "hiding")
	me.ap = 6
	c.do_action(me, "search")
	check(cond(me, "hiding"), "neighbour: plain Hiding survives a Search")
	# the next attack while hidden this way can't be Dodged (a basic attack)
	setup(false, {"foe": [30, 10], "foe2": [40, 10]})
	c = table.cmb()
	await use("sand-ambush", [me])
	foe.cell = [11, 10]           # the enemy walked up to it
	var roll: Dictionary = c.roll_attack(me, "light", table._weapon_of(me))
	check(bool(roll.get("no_dodge", false)), "the basic attack from the Sand Ambush can't be Dodged")
	var opts: Array = c.reactions_for(foe, roll)
	var dodge: Array = opts.filter(func(o): return str(o.id) == "dodge")
	var block: Array = opts.filter(func(o): return str(o.id) == "block")
	check(not dodge.is_empty() and not bool(dodge[0].ok), "the defender is not offered a Dodge")
	check(not block.is_empty() and (bool(block[0].ok) or str(block[0].why) == "no RP left"), "Block is still allowed (only RP limits it)")
	c.remove_condition(me, "hiding")
	var roll2: Dictionary = c.roll_attack(me, "light", table._weapon_of(me))
	check(not bool(roll2.get("no_dodge", false)), "only the next attack: the one after can be Dodged")
	# the next attack is an ability (the Venom Stinger): still no Dodge
	setup(false, {"foe": [30, 10], "foe2": [40, 10]}, 3)
	c = table.cmb()
	await use("sand-ambush", [me])
	foe.cell = [11, 10]
	me.ap = 6
	dice.next_d20 = [15, 15, 15]
	await use("venom-stinger", [foe])
	var mine := rolls_by(me)
	check(not mine.is_empty() and bool(mine[0].roll.get("no_dodge", false)), "a Venom Stinger from the Sand Ambush can't be Dodged")
	check(mine.is_empty() or str(mine[0].reaction) != "dodge", "...and the defender did not Dodge it")
	# neighbour: an ordinary hidden attacker can still be Dodged
	setup(false, {"foe": [11, 10], "foe2": [40, 10]})
	c = table.cmb()
	c.add_condition(me, "hiding")
	var roll3: Dictionary = c.roll_attack(me, "light", table._weapon_of(me))
	check(not bool(roll3.get("no_dodge", false)), "neighbour: a plain hidden attack can still be Dodged")


## The card shows the range this character has.
func card_range() -> void:
	setup(true)
	check(str(card("venom-stinger").range_text).replace(" ", "") == "10ft", "Girtablilu: the stinger card shows 10 ft (got '%s')" % str(card("venom-stinger").range_text))
	setup(false)
	check(str(card("venom-stinger").range_text).replace(" ", "") == "5ft", "plain Scorpionfolk: the card shows 5 ft")

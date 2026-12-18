extends SceneTree
## RULES BUGS 2026-12-18 (code: Opus), on the real table:
## 1. Laceration Injury (rulebook): "If you use all of your available AP in a turn you immediately receive
##    1d6 true damage." It opens when a paid action spends the last AP, once per turn; not at the end of the
##    turn, not when AP reached 0 through Daze, not for a free action, not for a reaction (RP only).
## 2. Sickened (keyword): "When making a roll that uses Focus, Power, Agility or Toughness, they are treated
##    as 1 lower." Accuracy, damage, saves and ability formulas with dice; HP, Evasion, Guard, mana, RP,
##    Initiative and Potency stay as they are.
##   godot --headless --path <copy> --script res://tests/regress_rules_bugs_1218.gd
## Fails check by check on the game from before the fix.

class RiggedDice extends Dice:
	var next_d20: Array = []
	func d20() -> int:
		return int(next_d20.pop_front()) if not next_d20.is_empty() else super()

var passed := 0
var failed := 0
var table
var dice := RiggedDice.new(23)
var c: Combat
var me: Dictionary       # a player character (the preview Gadgeteer)
var foe: Dictionary      # a custom monster next to it


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func _initialize() -> void:
	run.call_deferred()


## A clear map, combat on me's turn, foe right beside me. Both with plenty of HP.
func setup() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	d.map = BattleMap.new(40, 24).to_dict()
	var by := {}
	for t in d.tokens:
		by[str(t.name)] = t
	var m: Dictionary = by["Preview Gadgeteer"]
	m.erase("character")
	m.cell = [10, 10]
	m.ap = 4
	m.rp = 3
	var f: Dictionary = by["Practice Target"]
	f.custom = {"evasion": "10 / 30", "guard": "0 / 30", "rp": "0", "ap": "4", "power": "3", "focus": "2", "lightAttack": "+3 Accuracy, 2d4+3", "heavyAttack": "+3 Accuracy, 4d6+6"}
	f.hp = 400
	f.max_hp = 400
	f.rp = 0
	f.cell = [11, 10]
	by["Preview Performer"].cell = [10, 20]
	d.combat = {"active": true, "phase": "turns", "mode": "combat", "round": 1, "order": [2, 1, 3], "turn": 0, "concluded": []}
	d.zones = []
	table.target_mode = ""
	table.busy = false
	table.apply_state_dict(d)
	me = table.state.token(2)
	foe = table.state.token(3)
	me.max_hp = 500
	me.hp = 500
	table.rolls = []
	table.manual = []
	table.answers = {}
	table.asked = []
	dice.next_d20 = []
	c = table.cmb()


func lacerate() -> void:
	me.injuries = ["Laceration Injury"]


func log_has(text: String, from: int) -> bool:
	for i in range(from, table.state.roll_log.size()):
		if text in str(table.state.roll_log[i].text):
			return true
	return false


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/class_ability_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [laceration, sickened, armour_probe]:
		await part.call()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func laceration() -> void:
	# spending the last AP on a paid action: the damage comes at once, and is logged
	setup()
	lacerate()
	me.ap = 2
	var n0: int = table.state.roll_log.size()
	check(c.spend_ap(me, 2), "setup: 2 AP paid")
	check(int(me.hp) < 500 and int(me.hp) >= 494, "Laceration: 1d6 true damage the moment the last AP is spent (hp %d)" % int(me.hp))
	check(log_has("Laceration Injury opens", n0), "Laceration: the line is in the table's log")
	# only once in a turn, and not again at the end of the turn
	var hp1 := int(me.hp)
	me.ap = 1        # (AP from somewhere, e.g. Store Time)
	c.spend_ap(me, 1)
	check(int(me.hp) == hp1, "Laceration twice in one turn: no second 1d6")
	c._end_of_turn(me)
	check(int(me.hp) == hp1, "Laceration: nothing more at the end of the turn")
	# next turn it can open again
	table.state.combat.turn = -1
	c.next_turn()
	if int(table.state.combat.order[int(table.state.combat.turn)]) == int(me.id):
		me.ap = 1
		var hp2 := int(me.hp)
		c.spend_ap(me, 1)
		check(int(me.hp) < hp2, "Laceration: opens again on a later turn")
	else:
		check(false, "setup: me's next turn")

	# AP left over: no damage
	setup()
	lacerate()
	me.ap = 4
	c.spend_ap(me, 2)
	c._end_of_turn(me)
	check(int(me.hp) == 500, "Laceration: AP left at the end of the turn, no damage")

	# AP 0 through Daze: not "used"; nothing then, nothing at the end of the turn
	setup()
	lacerate()
	me.ap = 1
	c.add_condition(me, "daze", 0, c.until_end_of_next(int(me.id)))
	check(int(me.ap) == 0, "setup: Daze took the last AP (ap %d)" % int(me.ap))
	check(int(me.hp) == 500, "Laceration: AP 0 through Daze, no damage at once")
	c._end_of_turn(me)
	check(int(me.hp) == 500, "Laceration: AP 0 through Daze, no damage at the end of the turn")

	# a free action at 0 AP, and a free action with AP left
	setup()
	lacerate()
	me.ap = 0
	c.spend_ap(me, 0)
	check(int(me.hp) == 500, "Laceration: a free action (0 AP) at 0 AP, no damage")
	me.ap = 2
	c.spend_ap(me, 0)
	check(int(me.hp) == 500, "Laceration: a free action with AP left, no damage")

	# a reaction (rulebook: "Any ability that only uses RP is a reaction"): spends no AP, no damage
	setup()
	lacerate()
	me.ap = 0
	c.state.combat.turn = 2     # the foe's turn
	dice.next_d20 = [2]
	var roll: Dictionary = c.roll_attack(foe, "light", table._weapon_of(foe))
	c.resolve(foe, me, roll, "dodge", "none")
	check(int(me.rp) == 2, "setup: me Dodged for 1 RP (rp %d)" % int(me.rp))
	check(int(me.hp) == 500, "Laceration: a reaction (Dodge, RP only) at 0 AP, no damage (hp %d)" % int(me.hp))

	# the last AP on a basic attack on the table: opens, through the attack's own AP payment
	setup()
	lacerate()
	me.ap = 1
	dice.next_d20 = [2]
	var r2: Dictionary = c.roll_attack(me, "light", table._weapon_of(me))
	c.resolve(me, foe, r2, "none", "none")
	check(int(me.ap) == 0, "setup: the Light attack took the last AP")
	check(int(me.hp) < 500, "Laceration: a Light attack with the last AP opens it")

	# outside a fight: nothing
	setup()
	lacerate()
	table.state.combat.active = false
	me.ap = 2
	c.spend_ap(me, 2)
	check(int(me.hp) == 500, "Laceration: outside a fight, no damage")

	# no injury: nothing
	setup()
	me.ap = 2
	c.spend_ap(me, 2)
	check(int(me.hp) == 500, "no Laceration Injury: no damage")


func sickened() -> void:
	setup()
	var w: Dictionary = table._weapon_of(me)
	var p0: Dictionary = c.profile(me).duplicate(true)
	var base := {}
	for kind in ["light", "heavy", "precise"]:
		dice.next_d20 = [10]
		base[kind] = c.roll_attack(me, kind, w)
	dice.next_d20 = []
	var sv0: Dictionary = c.save_roll(me, 15)
	var ev0: Dictionary = table.abl().eval_expr("1d1+power+focus", me)
	var fixed0: Dictionary = table.abl().eval_expr("11+power*2", me)
	var hp0 := int(me.hp)
	var mana0 := int(me.get("mana", 0))
	var ch: Character = table.characters.get(int(me.id))
	var init0 := ch.initiative()

	c.add_condition(me, "sickened", 0, {})
	check(c.has_cond(me, "sickened"), "setup: me is Sickened")
	var sick := {}
	for kind in ["light", "heavy", "precise"]:
		dice.next_d20 = [10]
		sick[kind] = c.roll_attack(me, kind, w)
	dice.next_d20 = []
	check(int(base.light.acc_bonus) - int(sick.light.acc_bonus) == 1, "Sickened: Light accuracy roll 1 lower (%d -> %d)" % [int(base.light.acc_bonus), int(sick.light.acc_bonus)])
	check(int(base.heavy.acc_bonus) - int(sick.heavy.acc_bonus) == 1, "Sickened: Heavy accuracy roll 1 lower")
	check(int(base.precise.acc_bonus) - int(sick.precise.acc_bonus) == 2, "Sickened: Precise accuracy roll 2 lower (Focus x 2)")
	check(int(base.light.dmg_bonus) - int(sick.light.dmg_bonus) == 1, "Sickened: Light damage roll 1 lower (Power)")
	check(int(base.heavy.dmg_bonus) - int(sick.heavy.dmg_bonus) == 2, "Sickened: Heavy damage roll 2 lower (2 x Power)")
	var sv1: Dictionary = c.save_roll(me, 15)
	check(int(sv0.bonus) - int(sv1.bonus) == 1, "Sickened: save roll 1 lower (Toughness) (%d -> %d)" % [int(sv0.bonus), int(sv1.bonus)])
	var ev1: Dictionary = table.abl().eval_expr("1d1+power+focus", me)
	check(int(ev0.value) - int(ev1.value) == 2, "Sickened: an ability roll with Power and Focus, each 1 lower (%d -> %d)" % [int(ev0.value), int(ev1.value)])
	check(int(table.abl().eval_expr("11+power*2", me).value) == int(fixed0.value), "Sickened: a formula with no dice (not a roll) unchanged")
	# the GM's Roll save button
	dice.next_d20 = []
	var gs: Dictionary = await table.do_check(me, "save", "", 15)
	c.remove_condition(me, "sickened")
	var gs0: Dictionary = await table.do_check(me, "save", "", 15)
	check(int(gs0.bonus) - int(gs.bonus) == 1, "Sickened: the GM's Roll save 1 lower (%d -> %d)" % [int(gs0.bonus), int(gs.bonus)])
	c.add_condition(me, "sickened", 0, {})
	# what is not a roll stays
	var p1: Dictionary = c.profile(me)
	for k in ["evasion", "dodge", "guard", "block", "max_mana", "max_rp", "focus", "power", "agility", "toughness"]:
		check(int(p1.get(k, 0)) == int(p0.get(k, 0)), "Sickened: %s unchanged (%d / %d)" % [k, int(p0.get(k, 0)), int(p1.get(k, 0))])
	check(int(me.hp) == hp0 and int(me.get("mana", 0)) == mana0, "Sickened: HP and mana unchanged")
	check(ch.initiative() == init0, "Sickened: Initiative unchanged")
	check(c.potency_of(me) == RulesConst.BASE_POTENCY + int(p0.focus), "Sickened: Potency (not a roll) unchanged")
	# a monster's attack too
	dice.next_d20 = [10]
	var fa: Dictionary = c.roll_attack(foe, "light", table._weapon_of(foe))
	c.add_condition(foe, "sickened", 0, {})
	dice.next_d20 = [10]
	var fb: Dictionary = c.roll_attack(foe, "light", table._weapon_of(foe))
	check(int(fa.acc_bonus) - int(fb.acc_bonus) == 1 and int(fa.dmg_bonus) - int(fb.dmg_bonus) == 1, "Sickened: a monster's Light attack 1 lower to hit and in damage")


## Report only (no check): comparison section 4 row 1, two armours owned on a sheet with no loadout
## chosen. Prints the initiative / Evasion penalties the builder gives (one Light + one Heavy armour).
func armour_probe() -> void:
	var b := CharacterBuilder.new(RulesData.open())
	b.set_race("human")
	var light: String = b.rd.find("items", "name", "Armor (Light)").itemId
	var heavy: String = b.rd.find("items", "name", "Armor (Heavy)").itemId
	b.manual_profs = ["Light Armor", "Heavy Armor"]
	b.items = {light: 1, heavy: 1}
	var ch := b.build()
	print("INFO two armours, no loadout: equipped=%s armor_penalty=%s armor_guard=%d errors=%s" % [str(ch.equipped), str(ch.armor_penalty), ch.armor_guard, str(b.equipment_errors())])
	b.equipped = {"armor": heavy}
	ch = b.build()
	print("INFO two armours, Heavy worn: armor_penalty=%s armor_guard=%d" % [str(ch.armor_penalty), ch.armor_guard])

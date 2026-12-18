extends SceneTree
## Stage 6: what each weapon group does (0.13.3 "Weapon Groups"), played on the real table: attacks,
## reactions, turns, abilities, saving and the update a joined player gets. Every property has at
## least one check that fails without it and one attack that must stay as it was.

class RiggedDice extends Dice:
	var next_d20: Array = []
	var face := 0          # every damage die shows this (its own maximum if smaller)
	func d20() -> int:
		return int(next_d20.pop_front()) if not next_d20.is_empty() else super()
	func roll(count: int, sides: int) -> Dictionary:
		if face <= 0:
			return super(count, sides)
		var rolls: Array[int] = []
		for i in count:
			rolls.append(mini(face, sides))
		return {"rolls": rolls, "total": count * mini(face, sides)}

const ME := 2
const FOE := 3
const FOE2 := 4

var passed := 0
var failed := 0
var table
var rd: RulesData
var dice := RiggedDice.new(11)
var me: Dictionary
var pal: Dictionary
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


## me holds `main` (and more.off / shield / armor), knows every group unless more.profs says otherwise.
func arm(main: String, more := {}, cells := {}, abilities := []) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	d.map = BattleMap.new(100, 24).to_dict()
	var by := {}
	for t in d.tokens:
		by[str(t.name)] = t
	var m: Dictionary = by["Preview Gadgeteer"]
	for t in [m, by["Preview Performer"]]:
		t.erase("character")
	m.sheet.abilities = abilities.map(func(i):
		var ab: Dictionary = rd.find("abilities", "trueAbilityId", i)
		return str((ab if not ab.is_empty() else rd.find("key_abilities", "abilityId", i)).indexId))
	m.sheet.proficiencies = more.get("profs", Proficiency.all_names(rd))
	m.sheet.equipped = {"main": main, "off": more.get("off", ""), "shield": more.get("shield", ""), "armor": more.get("armor", "")}
	m.sheet.items = {}
	for k in m.sheet.equipped:
		var id := str(m.sheet.equipped[k])
		if id != "":
			m.sheet.items[id] = int(m.sheet.items.get(id, 0)) + 1
	if more.get("loose", false):
		m.sheet.equipped = {}      # an older sheet: carried gear, hands not known
	m.sheet.creation.breakthroughs = more.get("breakthroughs", [])
	m.sheet.skills = more.get("skills", {})
	m.mana = 9
	by["Preview Performer"].sheet.abilities = (more.get("pal", []) as Array).map(func(i): return str(rd.find("abilities", "trueAbilityId", i).indexId))
	var f: Dictionary = by["Practice Target"]
	f.custom = {"evasion": "10 / 30", "guard": "4 / 6", "rp": "3", "ap": "4", "power": "3", "focus": "2", "lightAttack": "+30 Accuracy, 2d4+3", "heavyAttack": "+30 Accuracy, 4d6+6"}
	f.hp = 400
	f.max_hp = 400
	f.rp = 0
	var f2: Dictionary = f.duplicate(true)
	f2.id = FOE2
	f2.name = "Second Target"
	d.tokens.append(f2)
	d.next_id = 20
	var at := {"me": [10, 10], "pal": [10, 20], "foe": [11, 10], "foe2": [95, 20]}
	at.merge(cells, true)
	m.cell = at.me
	by["Preview Performer"].cell = at.pal
	f.cell = at.foe
	f2.cell = at.foe2
	d.combat = {"active": true, "phase": "turns", "mode": "combat", "round": 1, "order": [2, 1, 3, 4], "turn": 0, "concluded": []}
	d.zones = []
	restore(d)
	table.manual = []
	table.answers = {}
	table.asked = []
	table.weapon_choice = {}
	dice.next_d20 = []
	dice.face = 9
	me.ap = 4


func restore(d: Dictionary) -> void:
	table.target_mode = ""
	table.busy = false
	table.apply_state_dict(d)
	me = table.state.token(ME)
	pal = table.state.token(1)
	foe = table.state.token(FOE)
	foe2 = table.state.token(FOE2)
	table.rolls = []


func save_and_load() -> void:
	restore(JSON.parse_string(JSON.stringify(table.state.to_dict())))


## What a joined player's table holds after one update that brings `key` on me's token.
func synced(key: String) -> Variant:
	var now := {"state": table.state.to_dict().duplicate(true), "sheets": {}, "players": [], "people": []}
	var old: Dictionary = now.duplicate(true)
	for t in old.state.tokens:
		t.erase(key)
	NetDiff.apply_diff(old, JSON.parse_string(JSON.stringify(NetDiff.diff_view(old, now))))
	for t in old.state.tokens:
		if int(t.id) == ME:
			return t.get(key)
	return null


func turn_of(t: Dictionary) -> void:
	for i in 5:
		await table._end_turn()
		if int(table.cmb().current_id()) == int(t.id):
			return


func card(id: String) -> Dictionary:
	for cd in table.abl().list_for(me):
		if str(cd.id) == id:
			return cd
	return {}


func use(id: String, targets: Array) -> void:
	await table._execute_ability(me, card(id), targets, 0)


## One attack with this d20; returns what it took off the target.
func hit(d20: int, kind := "light", on := {}, mods := {}) -> int:
	var tgt: Dictionary = on if not on.is_empty() else foe
	dice.next_d20 = [d20]
	var before := int(tgt.hp)
	await table.attack(me, tgt, kind, mods)
	return before - int(tgt.hp)


func last_roll(by := ME) -> Dictionary:
	for i in range(table.rolls.size() - 1, -1, -1):
		if int(table.rolls[i].att) == by:
			return table.rolls[i].roll
	return {"damage": -99, "acc_bonus": -99, "trick": false, "kind": ""}


func rolls_by(id: int) -> int:
	return table.rolls.filter(func(r): return int(r.att) == id).size()


func log_has(s: String) -> bool:
	return table.state.roll_log.any(func(e): return s in str(e.text))


func top(expr: String) -> int:
	return Dice.max_expr(expr)


func step(to: Vector2i, mode := "move") -> void:
	var rch: Dictionary = table.state.reach_for(me, 200)
	await table._move_token(me, BattleMap.path_to(rch, to), rch, mode, false)


func weapon() -> Dictionary:
	return table.cmb().profile(me).weapons[0]


func run() -> void:
	create_timer(300.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [keen, wild_swing, wild_swing_saved, hollow_blow, overpower, point_blank, shearing, two_handed_grip, whip_crack, nimble,
			stealthy_throwing, snipe, versatile, versatile_play, sweeping_arc, giant_killer, staff_push, dueling, dueling_void,
			hidden_weapon, charger, plain, shown, printed, conjured, enemy]:
		await part.call()
	print("Weapon groups: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func keen() -> void:
	for id in ["katana--one-handed-", "katana--two-handed-"]:
		arm(id)
		var full := top(str(table.cmb().profile(me).light.dmg))
		dice.face = 1
		check(await hit(19) == full, "Keen (%s): a 19 is a critical" % id)
		check(await hit(18) < full - 4, "Keen (%s): an 18 is not" % id)
	arm("light-sword--one-handed-")
	dice.face = 1
	var full1 := top(str(table.cmb().profile(me).light.dmg))
	check(await hit(19) < full1 - 4, "a light sword still needs a 20")
	arm("katana--one-handed-", {"profs": [Proficiency.UNARMED]})
	dice.face = 1
	check(await hit(19) < 4, "Keen: not for someone who isn't proficient")
	arm("katana--one-handed-", {}, {"foe": [12, 10]})
	dice.face = 1
	check(await hit(19, "thrown_light") < full1 - 4, "Keen: not on a thrown katana")
	arm("katana--one-handed-", {}, {}, ["staggering-slice"])
	dice.face = 1
	dice.next_d20 = [19]
	await use("staggering-slice", [foe])
	check(400 - int(foe.hp) == full1, "Keen: also for an ability made with the katana")
	arm("katana--one-handed-")
	dice.face = 1
	table.cmb().add_condition(me, "keen", 0, {}, ME)
	check(await hit(18) == full1, "Keen and Weapon Maintenance add up (18, as its text says)")


func wild_swing() -> void:
	for id in ["axe--one-handed-", "axe--two-handed-", "pickaxe--one-handed-", "sickle"]:
		arm(id)
		foe.custom.guard = "1 / 6"
		check(await hit(1) == 3, "Wild Swing (%s): a missed Light still deals 4, less 1 Guard" % id)
		check(await hit(1, "heavy") == 7, "Wild Swing (%s): a missed Heavy still deals 8, less 1 Guard" % id)
	arm("axe--one-handed-")
	check(await hit(1) == 1, "Wild Swing: Guard can't bring it below 1")
	foe.custom.evasion = "20 / 30"
	check(await hit(1, "precise") == 4, "Wild Swing: Precise 8 less all 4 Guard (no Pinpoint on a miss)")
	arm("axe--one-handed-")
	me.weapon_poison = {"name": "Test poison", "hits": 1, "on_damage": [{"cond": "slow"}]}
	check(await hit(1) > 0 and me.has("weapon_poison") and not table.cmb().has_cond(foe, "slow"), "Wild Swing: on-damage effects don't trigger")
	check(log_has("the miss still deals"), "Wild Swing: the log says so")
	arm("axe--one-handed-")
	check(await hit(15) == top(str(table.cmb().profile(me).light.dmg)) - 4, "an axe that hits deals its normal damage")
	arm("axe--one-handed-", {}, {"foe": [12, 10]})
	check(await hit(1, "thrown_light") == 0, "Wild Swing: not on a thrown axe")
	arm("axe--one-handed-", {"profs": [Proficiency.UNARMED]})
	check(await hit(1) == 0, "Wild Swing: not when improvised")
	arm("light-sword--one-handed-")
	check(await hit(1) == 0, "a missed sword deals nothing")


func wild_swing_saved() -> void:
	# the defender sees it before choosing
	arm("axe--one-handed-")
	var c = table.cmb()
	dice.next_d20 = [1]
	var roll: Dictionary = c.roll_attack(me, "heavy", weapon())
	check(int(c.preview(me, foe, roll, "none", "none").get("miss_damage", 0)) == 4
		and int(c.preview(me, foe, roll, "none", "low").get("miss_damage", 0)) == maxi(1, 4 - int(RulesConst.COVER.low.guard)), "Wild Swing: the preview shows it, cover's Guard included")
	c.add_condition(foe, "barrier", 20, {}, FOE)
	check(await hit(1, "heavy") == 0 and c.cond_value(foe, "barrier") == 12, "Wild Swing: a barrier takes it, once")
	# a miss an ally saves (Offbeat Recovery): the saved attack's damage only
	arm("axe--one-handed-", {"pal": ["offbeat-recovery"]}, {"pal": [10, 12]})
	pal.rp = 3
	foe.rp = 3
	table.manual = [1, FOE]
	table.answers = {"Practice Target is attacked": "dodge"}      # (only a dodged attack can be saved)
	dice.next_d20 = [10]
	await table.attack(me, foe, "light")
	check(table.asked.has("Missed") and int(foe.hp) == 399, "Wild Swing: a miss an ally leaves alone lands once")
	# dodged, then saved (the Dodge becomes a Block, Guard 2; minimum damage 5): the hit only, not the miss as well
	arm("axe--one-handed-", {"pal": ["offbeat-recovery"]}, {"pal": [10, 12]})
	pal.rp = 3
	foe.rp = 3
	foe.custom.guard = "1 / 2"
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "dodge"}
	check(await hit(10) == 3 and int(pal.rp) == 2, "Wild Swing: a miss an ally saves deals the hit's damage only")


func hollow_blow() -> void:
	for id in ["bludgeoning-weapon--one-handed-", "bludgeoning-weapon--two-handed-", "smith-s-hammer--one-handed-"]:
		arm(id)
		foe.rp = 3
		table.manual = [FOE]
		table.answers = {"Practice Target is attacked": "block"}
		check(await hit(15) == int(last_roll().damage) + 2 - 6, "Hollow Blow (%s): +2 on a Blocked Light" % id)
		check(await hit(15, "heavy") == int(last_roll().damage) + 4 - 6, "Hollow Blow (%s): +4 on a Blocked Heavy" % id)
	arm("bludgeoning-weapon--one-handed-")
	check(await hit(15) == int(last_roll().damage) - 4, "Hollow Blow: nothing extra without a Block")
	foe.rp = 3
	table.manual = [FOE]
	table.answers = {"Practice Target is attacked": "dodge"}
	check(await hit(15) == 0, "Hollow Blow: nothing on a Dodge that works")
	arm("light-sword--one-handed-")
	foe.rp = 3
	table.manual = [FOE]
	table.answers = {"Practice Target is attacked": "block"}
	check(await hit(15) == int(last_roll().damage) - 6, "a sword against a Block is unchanged")


func overpower() -> void:
	arm("heavy-blade--two-handed-")
	var c = table.cmb()
	dice.face = 2
	var light := top(str(c.profile(me).light.dmg))
	var heavy := top(str(c.profile(me).heavy_2h_dmg))
	check(await hit(20) == light + 2, "Overpower: a Light critical adds a rolled 1d4")
	check(await hit(20, "heavy") == heavy + 2, "Overpower: a Heavy critical adds its die, rolled, not maximised")
	me.ap = 4
	dice.face = 9
	check(await hit(20, "heavy") == heavy + 9, "Overpower: the Heavy die is a d12")
	check(await hit(19, "light") == int(last_roll().damage) - 4, "Overpower: no critical, no die")
	arm("heavy-blade--two-handed-")
	foe.rp = 3
	table.manual = [FOE]
	table.answers = {"Practice Target is attacked": "block"}
	check(await hit(20, "heavy") == int(last_roll().damage) + 9 - 6, "Overpower: kept when the critical is Blocked")
	check(await hit(19, "light") == int(last_roll().damage) - 6, "Overpower: a Blocked 19 adds nothing")
	arm("polearm--two-handed-")
	check(await hit(20, "heavy") == heavy, "a polearm critical is unchanged")


func point_blank() -> void:
	for id in ["shotgun--one-handed-", "shotgun--two-handed-"]:
		arm(id)
		await hit(15)
		check(rolls_by(FOE) == 0 and rolls_by(ME) == 1, "Point Blank (%s): firing next to an enemy draws no opportunity attack" % id)
	arm("shotgun--two-handed-", {}, {}, ["consistent-shot"])
	await use("consistent-shot", [foe])
	check(rolls_by(FOE) == 0 and rolls_by(ME) == 1, "Point Blank: nor does a shooting ability with the shotgun")
	arm("shotgun--two-handed-", {}, {"foe2": [12, 10]})
	await hit(15, "thrown_light", foe2)
	check(rolls_by(FOE) == 1, "Point Blank: throwing the shotgun still provokes")
	arm("pistol--one-handed-")
	await hit(15)
	check(rolls_by(FOE) == 1, "a pistol still provokes")


func shearing() -> void:
	arm("giant-scissors--two-handed-")
	table.answers = {"Shearing": "no"}
	check(await hit(15) == int(last_roll().damage) + 1 - 4, "Shearing: +1 against an unarmored target")
	await hit(15, "heavy")
	check(table.asked.count("Shearing") == 1, "Shearing: the GM is asked once per target and fight")
	arm("giant-scissors--two-handed-")
	table.answers = {"Shearing": "yes"}
	check(await hit(15) == int(last_roll().damage) - 4, "Shearing: nothing against armor")
	arm("heavy-blade--two-handed-")
	await hit(15)
	check(not table.asked.has("Shearing"), "other weapons never ask about armor")
	for a in [["", true], ["armor--clothing-", true], ["armor--light-", false], ["armor--heavy-", false]]:
		arm("giant-scissors--two-handed-", {"armor": a[0]})
		check(table.cmb().unarmored(me) == a[1] and not table.cmb().armor_unknown(me), "Shearing: a character's own sheet answers (%s)" % a[0])


func two_handed_grip() -> void:
	var far := {"foe": [14, 10]}
	arm("pistol--one-handed-", {}, far)
	var c = table.cmb()
	var base := int(c.profile(me).light.acc)
	var focus := int(c.profile(me).focus)
	await hit(15)
	check(int(last_roll().acc_bonus) == base + 1, "Two-Handed Grip: +1 to hit with a Light attack")
	await hit(15, "precise")
	check(int(last_roll().acc_bonus) == base + focus + 2, "Two-Handed Grip: +2 to hit with a Precise attack")
	check(int(c.attack_option(me, "light", weapon(), c.profile(me)).accuracy) == base + 1, "Two-Handed Grip: the attack card shows the same number")
	arm("pistol--one-handed-", {}, far)
	await hit(15, "heavy")
	check(int(last_roll().acc_bonus) == int(table.cmb().profile(me).heavy.acc) + 1, "Two-Handed Grip: +1 to hit with a Heavy attack")
	for other in [{"off": "small-weapons--one-handed-"}, {"shield": "shield"}, {"loose": true}]:
		arm("pistol--one-handed-", other, far)
		await hit(15)
		check(int(last_roll().acc_bonus) == base, "Two-Handed Grip: nothing when the other hand is busy or unknown %s" % [other.keys()])
	arm("pistol--one-handed-", {}, {"foe": [12, 10]})
	await hit(15, "thrown_light")
	check(int(last_roll().acc_bonus) == base, "Two-Handed Grip: not when the pistol is thrown")


func whip_crack() -> void:
	arm("whip--one-handed-", {}, {"foe": [12, 10]})
	check(await hit(15) == int(last_roll().damage) + 1 - 4, "Whip Crack: +1 damage at exactly 10 ft")
	var full := top(str(table.cmb().profile(me).light.dmg))
	check(await hit(20) == full + 1, "Whip Crack: also on a critical")
	foe.cell = [11, 10]
	check(await hit(15) == int(last_roll().damage) - 4, "Whip Crack: nothing at 5 ft")
	check(int(table.cmb().profile(me).reach) == 5 and int(weapon().reach) == 10, "Whip: reaches 10 ft, threatens 5 ft")
	arm("polearm--one-handed-", {}, {"foe": [12, 10]})
	check(await hit(15) == int(last_roll().damage) - 4, "a polearm at 10 ft is unchanged")


func nimble() -> void:
	arm("light-sword--one-handed-")
	var c = table.cmb()
	await hit(15)
	check(int(c.move_budget(me, "free")) == 5, "Nimble: a free 5 ft step after a Light attack")
	var ap := int(me.ap)
	await step(Vector2i(10, 11), "free")
	check(TableState.cell_of(me) == Vector2i(10, 11) and int(me.ap) == ap and rolls_by(FOE) == 0, "Nimble: the step costs nothing and provokes nothing next to the target")
	check(not me.has("free_move"), "Nimble: one step per attack")
	await hit(15)
	save_and_load()
	check(int(table.cmb().move_budget(me, "free")) == 5, "Nimble: the step survives saving")
	check(synced("free_move") is Dictionary and synced("free_move").has("nimble"), "Nimble: a joined player gets the step")
	await step(Vector2i(9, 12), "free")
	check(rolls_by(FOE) == 1, "Nimble: stepping out of the target's reach provokes")
	arm("light-sword--one-handed-")
	await hit(15, "heavy")
	check(not me.has("free_move"), "Nimble: not after a Heavy attack")
	arm("light-sword--one-handed-")
	await hit(15)
	await hit(15, "heavy")
	check(not me.has("free_move"), "Nimble: the step is gone once another attack starts")
	arm("light-sword--one-handed-")
	table.cmb().add_condition(me, "root", 0, {}, FOE)
	await hit(15)
	check(not me.has("free_move"), "Nimble: not while Rooted")
	arm("light-sword--one-handed-", {}, {}, ["staggering-slice"])
	await use("staggering-slice", [foe])
	check(int(table.cmb().move_budget(me, "free")) == 5, "Nimble: also after an ability's Light attack")
	arm("polaris-pair")
	await hit(15)
	check(me.has("free_move"), "Nimble: the Polaris Pair are light swords")
	arm("dueling-weapon--one-handed-", {}, {}, ["fancy-footwork"])
	await hit(15)
	check(me.has("free_move"), "Nimble: Fancy Footwork gives it to a dueling weapon")
	for id in ["dueling-weapon--one-handed-", "katana--one-handed-"]:
		arm(id)
		await hit(15)
		check(not me.has("free_move"), "no step with %s" % id)


func stealthy_throwing() -> void:
	arm("set-of-missiles--one-handed-", {}, {"foe": [14, 10]})
	var c = table.cmb()
	c.add_condition(me, "hiding", 0, {}, ME)
	await hit(15)
	check(c.has_cond(me, "hiding"), "Set of Missiles: attacking doesn't reveal you")
	check(bool(last_roll().trick), "Set of Missiles: the first attack from hiding is a Trick Attack")
	save_and_load()
	await hit(15)
	check(table.cmb().has_cond(me, "hiding") and not bool(last_roll().trick), "Set of Missiles: the second one is not, also after saving")
	arm("set-of-missiles--one-handed-", {}, {"foe": [13, 10]}, ["fan-of-knives"])
	table.cmb().add_condition(me, "hiding", 0, {}, ME)
	await use("fan-of-knives", [foe])
	check(table.cmb().has_cond(me, "hiding"), "Set of Missiles: nor does an ability that attacks with it")
	arm("set-of-missiles--one-handed-", {}, {"foe": [11, 10]})
	table.cmb().add_condition(me, "hiding", 0, {}, ME)
	await hit(15, "thrown_light")
	check(not table.cmb().has_cond(me, "hiding"), "Set of Missiles: a generic throw does reveal you")
	arm("shepherd-s-sling--one-handed-", {}, {"foe": [14, 10]})
	table.cmb().add_condition(me, "hiding", 0, {}, ME)
	await hit(15)
	check(not table.cmb().has_cond(me, "hiding"), "a sling shot still ends Hiding")


func snipe() -> void:
	var seen := func() -> bool:
		table.cmb().add_condition(foe2, "hiding", 0, {}, FOE2)
		table.cmb().search(me)
		return not table.cmb().has_cond(foe2, "hiding")
	arm("sniper-rifle--two-handed-", {"skills": {"Perception": 10}}, {"foe2": [25, 10]})
	check(seen.call(), "Snipe: Search through the scope finds someone 75 ft away")
	foe2.cell = [40, 10]
	check(not seen.call(), "Snipe: not at 150 ft")
	arm("bow--two-handed-", {"skills": {"Perception": 10}}, {"foe2": [25, 10]})
	check(not seen.call(), "Search without a scope keeps its range")
	arm("sniper-rifle--two-handed-")
	table.manual = [ME]
	table.answers = {"Skill check": "yes"}
	var plain_bonus: int = table.characters[ME].skill_total("Perception")
	var r: Dictionary = await table.do_check(me, "skill", "Perception", 15)
	check(int(r.bonus) == plain_bonus + 10, "Snipe: +10 on a Perception check past 60 ft")
	table.answers = {"Skill check": "no"}
	r = await table.do_check(me, "skill", "Perception", 15)
	check(int(r.bonus) == plain_bonus, "Snipe: no bonus up close")
	table.asked = []
	await table.do_check(me, "skill", "Stealth", 15)
	check(not table.asked.has("Skill check"), "Snipe: other skills don't ask")


func versatile() -> void:
	arm("longsword--one-handed-two-handed-")
	dice.face = 2
	var c = table.cmb()
	var full := top(str(c.profile(me).light.dmg))
	check(await hit(20) == full + 2, "Versatile: in two hands a critical adds a rolled 1d4")
	arm("longsword--one-handed-two-handed-", {"shield": "shield"})
	dice.face = 2
	check(await hit(20) == full, "Versatile: no extra die beside a shield")


func versatile_play() -> void:
	arm("longsword--one-handed-two-handed-")
	var c = table.cmb()
	var block := int(c.block_of(me))
	var guard := int(c.guard_of(me))
	var intent := func(g: String) -> void:
		table.state.seats["k"] = {"tokens": [ME], "name": "Player"}
		await table.remote_intent(0, "k", {"what": "grip", "id": ME, "grip": g})
	await intent.call("one")
	check(int(c.block_of(me)) == block + 4 and int(c.guard_of(me)) == guard, "Versatile: one-handed and alone, +4 Block only (chosen by a joined player)")
	check(not weapon().two_handed and int(c.roll_attack(me, "heavy", weapon()).dice.size()) == 4, "Versatile: one-handed, Heavy rolls 4d6")
	save_and_load()
	check(not weapon().two_handed and str(synced("grip")) == "one", "Versatile: the grip survives saving and reaches a joined player")
	dice.face = 2
	check(await hit(20) == top(str(table.cmb().profile(me).light.dmg)), "Versatile: one-handed, no extra die")
	await intent.call("two")
	check(not weapon().two_handed, "Versatile: too late after the turn's first attack")
	await turn_of(me)
	await intent.call("two")
	check(weapon().two_handed and int(table.cmb().block_of(me)) == block, "Versatile: free to choose again next turn")
	await turn_of(foe)
	await intent.call("one")
	check(weapon().two_handed, "Versatile: not on someone else's turn")
	arm("longsword--one-handed-two-handed-", {"shield": "shield"})
	var with_shield := int(table.cmb().block_of(me))
	me.grip = "one"
	check(int(table.cmb().block_of(me)) == with_shield, "Versatile: no +4 on top of a real shield")
	arm("longsword--one-handed-two-handed-", {"profs": [Proficiency.UNARMED]})
	me.grip = "one"
	check(int(table.cmb().block_of(me)) == block, "Versatile: not without proficiency")


func sweeping_arc() -> void:
	var two := {"foe2": [11, 11]}
	arm("scythe--two-handed-", {}, two)
	table.manual = [ME]
	table.answers = {"Sweeping Arc": "4"}
	dice.next_d20 = [15, 15]
	await table.attack(me, foe, "heavy")
	check(int(foe2.hp) < 400 and int(me.ap) == 2 and str(last_roll().kind) == "light", "Sweeping Arc: a Heavy attack gives a free Light on a different enemy")
	var hp2 := int(foe2.hp)
	save_and_load()
	await table.attack(me, foe, "heavy")
	check(int(foe2.hp) == hp2, "Sweeping Arc: once, also after saving")
	await turn_of(me)
	dice.next_d20 = [15, 15]
	await table.attack(me, foe, "heavy")
	check(int(foe2.hp) < hp2, "Sweeping Arc: again on the next turn")
	arm("scythe--two-handed-", {}, two)
	table.manual = [ME]
	await table.attack(me, foe, "heavy")
	check(table.asked.has("Sweeping Arc") and int(foe2.hp) == 400 and not me.has("arc_used"), "Sweeping Arc: it may be declined")
	arm("scythe--two-handed-", {}, two, ["full-power-swing"])
	me.ap = 6
	table.manual = [ME]
	table.answers = {"Sweeping Arc": "4"}
	dice.next_d20 = [15, 15]
	await use("full-power-swing", [foe])
	check(int(foe2.hp) < 400, "Sweeping Arc: also after an ability's Heavy attack")
	arm("scythe--two-handed-", {}, two)
	await table.attack(me, foe, "light")
	check(int(foe2.hp) == 400, "Sweeping Arc: not after a Light attack")
	arm("scythe--two-handed-")
	table.manual = [ME]
	await table.attack(me, foe, "heavy")
	check(not table.asked.has("Sweeping Arc"), "Sweeping Arc: no question with nobody else in reach")
	arm("polearm--two-handed-", {}, two)
	await table.attack(me, foe, "heavy")
	check(int(foe2.hp) == 400, "a polearm's Heavy hits one enemy")


func giant_killer() -> void:
	var sling := "shepherd-s-sling--one-handed-"
	var far := {"foe": [14, 10]}
	arm(sling, {}, far)
	table.manual = [ME]
	table.answers = {"Giant Killer": "yes"}
	var normal := top(str(table.cmb().profile(me).heavy.dmg))
	check(await hit(15, "heavy") == normal + 9 - 4 and int(me.ap) == 1, "Giant Killer: 1 AP more, 9 damage more")
	arm(sling, {}, far)
	table.manual = [ME]
	check(await hit(15, "heavy") == normal - 4 and int(me.ap) == 2 and table.asked.has("Giant Killer"), "Giant Killer: never spent without a yes")
	arm(sling, {}, far)
	check(await hit(15, "heavy") == normal - 4 and int(me.ap) == 2, "Giant Killer: an automatic party member keeps its AP")
	arm(sling, {}, far)
	me.ap = 2
	table.manual = [ME]
	table.answers = {"Giant Killer": "yes"}
	await hit(15, "heavy")
	check(not table.asked.has("Giant Killer"), "Giant Killer: not offered without the AP")
	arm(sling, {}, far)
	table.manual = [ME]
	await hit(15)
	check(not table.asked.has("Giant Killer"), "Giant Killer: only for Heavy attacks")
	arm(sling, {"off": sling}, far)
	check(table.cmb().dual_wield_index(me, weapon(), "light") == -1, "Giant Killer: two slings can't dual wield")
	arm(sling, {"off": "small-weapons--one-handed-"}, far)
	check(table.cmb().dual_wield_index(me, weapon(), "light") == 1, "a sling and a dagger still can")


func staff_push() -> void:
	for id in ["staff--one-handed-", "staff--two-handed-"]:
		arm(id)
		table.manual = [ME]
		table.answers = {"Magic Staff": "yes"}
		await hit(15)
		check(TableState.cell_of(foe) == Vector2i(12, 10) and int(me.mana) == 8, "Magic Staff (%s): 1 Mana pushes the target 5 ft" % id)
	arm("staff--two-handed-")
	table.manual = [ME]
	await hit(15)
	check(table.asked.has("Magic Staff") and TableState.cell_of(foe) == Vector2i(11, 10) and int(me.mana) == 9, "Magic Staff: no Mana without a yes")
	table.asked = []
	await hit(1)
	check(not table.asked.has("Magic Staff"), "Magic Staff: only on damage")
	me.mana = 0
	me.ap = 4
	await hit(15)
	check(not table.asked.has("Magic Staff"), "Magic Staff: not without Mana")
	arm("staff--two-handed-")
	await hit(15)
	check(int(me.mana) == 9, "Magic Staff: an automatic party member keeps its Mana")


## What a Block against `by` would cost me now.
func block_rp(by: int) -> int:
	for o in table.cmb().reactions_for(me, {"by": by}):
		if str(o.id) == "block":
			return int(o.rp)
	return -1


func dueling() -> void:
	arm("dueling-weapon--one-handed-")
	for i in 3:
		await hit(15)
	check(block_rp(FOE) == 0 and block_rp(FOE2) == 1, "Dueling: after 3 attacks a Block against that enemy costs 0 RP, against others 1")
	save_and_load()
	check(block_rp(FOE) == 0 and synced("duel") is Dictionary, "Dueling: it survives saving and reaches a joined player")
	await turn_of(foe)
	var rp := int(me.rp)
	table.manual = [ME]
	table.answers = {"Preview Gadgeteer is attacked": "block"}
	dice.next_d20 = [10]
	await table.attack(foe, me, "light")
	check(str(table.rolls[-1].reaction) == "block" and int(me.rp) == rp, "Dueling: the Block is free when it comes")
	dice.next_d20 = [10]
	await table.attack(foe, me, "light")
	check(int(me.rp) == rp - 1, "Dueling: only the next one")
	arm("dueling-weapon--one-handed-")
	for i in 2:
		await hit(15)
	check(block_rp(FOE) == 1, "Dueling: not after 2 attacks")
	arm("dueling-weapon--one-handed-")
	for i in 3:
		await hit(15)
	await turn_of(me)
	check(block_rp(FOE) == 1, "Dueling: gone at the start of your next turn")
	arm("light-sword--one-handed-")
	for i in 3:
		await hit(15)
	check(block_rp(FOE) == 1, "three light sword attacks give nothing")


func dueling_void() -> void:
	arm("dueling-weapon--one-handed-", {}, {"foe2": [11, 11]})
	await hit(15, "light", foe2)
	for i in 3:
		await hit(15)
	check(block_rp(FOE) == 1, "Dueling: not if you target another enemy that turn")
	arm("dueling-weapon--one-handed-")
	me.ap = 9
	for i in 3:
		await hit(15)
	await hit(15, "heavy")
	check(block_rp(FOE) == 1, "Dueling: not if you spend AP on a Heavy attack against the target")
	arm("dueling-weapon--one-handed-", {}, {}, ["precise-thrust"])
	me.ap = 9
	for i in 2:
		await hit(15)
	await use("precise-thrust", [foe])
	check(block_rp(FOE) == 0, "Dueling: Precise Thrust counts and does not disable it")
	arm("dueling-weapon--one-handed-", {"off": "dueling-weapon--one-handed-"})
	await hit(15)
	check(rolls_by(ME) == 2 and int(me.get("duel", {}).get("count", 0)) == 1, "Dueling: the off-hand attack is the other weapon's")


## Sheathe everything and draw this again (the AP isn't the point here: tests/regress_hands.gd).
func draw_again(id: String) -> void:
	me.ap = 9
	await table._hands_act(me, {"want": []})
	await table._hands_act(me, {"want": [id]})


func hidden_weapon() -> void:
	for id in ["small-weapons--one-handed-", "hori"]:
		arm(id)
		table.manual = [ME]
		await draw_again(id)
		await hit(15)
		check(bool(last_roll().trick), "Hidden Weapon (%s): drawn for the attack, Trick Attack" % id)
		save_and_load()
		await draw_again(id)
		await hit(15)
		check(not bool(last_roll().trick) and not table.asked.has("Hidden Weapon"), "Hidden Weapon (%s): once per combat, also after saving" % id)
	arm("small-weapons--one-handed-", {"off": "hori"})
	table.manual = [ME]
	await draw_again("small-weapons--one-handed-")
	await hit(15, "heavy")
	var first := bool(last_roll().trick)
	await draw_again("hori")
	await hit(15, "heavy")
	check(first and "Hori" in str(last_roll().weapon) and not bool(last_roll().trick), "Hidden Weapon: not again with a different one")
	arm("small-weapons--one-handed-")
	table.manual = [ME]
	await hit(15)
	check(not bool(last_roll().trick) and not table.asked.has("Hidden Weapon"), "Hidden Weapon: already in hand, no trick and no question")
	table.cmb().finish_conclusion()
	check(not me.has("drawn_weapons") and not me.has("hidden_used"), "Hidden Weapon: ready again after the fight")
	arm("saboteur-thread-daggers--one-handed-")
	table.manual = [ME]
	await hit(15)
	check(not table.asked.has("Hidden Weapon"), "thread daggers have their own property")


func charger() -> void:
	arm("lance--one-handed-", {}, {"foe": [12, 10]})
	var c = table.cmb()
	check(not c.attack_check(me, foe, "light", weapon()).ok, "Charger: a lance can't be used on foot")
	check(int(c.profile(me).reach) == 5 and not "Lance" in str(c.opportunity_weapon(me, foe, weapon()).get("name", "")), "Charger: nor does it threaten on foot")
	var rider := {"breakthroughs": ["arachne--spiderfolk-"]}
	arm("lance--one-handed-", rider, {"foe": [20, 10]})
	c = table.cmb()
	me.ap = 9
	dice.face = 1
	await step(Vector2i(18, 10))
	var full := top(str(c.profile(me).heavy.dmg))
	check(int(c.profile(me).reach) == 10 and c.attack_check(me, foe, "light", weapon()).ok, "Charger: mounted, a lance reaches 10 ft like a polearm")
	check(int(me.moved_ft) == 40 and str(c.attack_option(me, "heavy", weapon(), c.profile(me)).damage) == str(full) and not me.has("charge_used"), "Charger: the card shows the maximum damage before the attack")
	save_and_load()
	dice.face = 1
	check(await hit(10, "heavy") == full - 4, "Charger: maximum damage after moving 20 ft")
	check(await hit(10, "heavy") < full - 4, "Charger: the next attack rolls")
	arm("lance--one-handed-", rider, {"foe": [15, 10]})
	me.ap = 9
	dice.face = 1
	await step(Vector2i(13, 10))
	var short := await hit(10, "heavy")
	check(short > 0 and short < full - 4, "Charger: 15 ft isn't enough")
	arm("polearm--one-handed-", rider, {"foe": [20, 10]})
	me.ap = 9
	dice.face = 1
	await step(Vector2i(18, 10))
	var plain_hit := await hit(10, "heavy")
	check(plain_hit > 0 and plain_hit < full - 4, "a polearm after a charge still rolls")


## Weapons whose group changes nothing here, stat blocks and weaponless attacks.
func plain() -> void:
	for id in ["polearm--one-handed-", "gauntlets--one-handed-", "thrown--one-handed-"]:
		arm(id)
		check((weapon().get("props", {}) as Dictionary).is_empty(), "%s: no extra property" % id)
	arm("katana--one-handed-")
	var c = table.cmb()
	check(c.profile(foe).weapons.all(func(w): return not w.has("props")), "a stat block has no group properties")
	check((c.roll_attack(me, "light", {"two_handed": false}).get("props", {}) as Dictionary).is_empty(), "an attack without the weapon has none")


func card_text() -> String:
	var old: VBoxContainer = table.info_box
	table.info_box = VBoxContainer.new()
	table.add_child(table.info_box)
	table._weapon_cards(me, table.cmb().profile(me))
	var out := ""
	for n in table.info_box.get_children():
		if n is RichTextLabel or n is Button:
			out += n.text + "\n"
	table.info_box.queue_free()
	table.info_box = old
	return out


func shown() -> void:
	for e in [["katana--one-handed-", "Keen: critical hit on 19 or 20"], ["axe--one-handed-", "Wild Swing"], ["whip--one-handed-", "Whip Crack: +1 damage at exactly 10 ft"],
			["musket--two-handed-", "Armor Pierce: ignores 1 Guard"], ["twinblade--two-handed-", "Twin Strike"], ["wand--one-handed-", "Magic Blast"], ["longsword--one-handed-two-handed-", "take it in one hand"]]:
		arm(e[0])
		check(str(e[1]) in card_text(), "the attack card of %s shows \"%s\"" % e)
	arm("katana--one-handed-", {"profs": [Proficiency.UNARMED]})
	check(not "Keen" in card_text(), "the card shows no property without proficiency")
	arm("lance--one-handed-")
	check("only be used while mounted" in card_text(), "the card says a lance needs a mount")


## The printed sheet names the same property and the same numbers as the card.
func printed() -> void:
	var b := CharacterBuilder.from_dict(JSON.parse_string(FileAccess.get_file_as_string("res://saves/characters/preview-gadgeteer.json")).creation, rd)
	b.items = {"small-weapons--one-handed-": 1, "musket--two-handed-": 1}
	for e in [["small-weapons--one-handed-", "Hidden Weapon"], ["musket--two-handed-", "Armor Pierce"]]:
		b.equipped = {"main": e[0], "off": "", "shield": "", "armor": ""}
		var row: Dictionary = SheetPages.sheet_data(b).attacks[0]
		check(str(e[1]) in str(row.get("props", "")), "the printed sheet names %s" % e[1])
	arm("pistol--one-handed-")
	var p: Dictionary = table.cmb().profile(me)
	var printed_acc := int(Combat.base_attack_numbers(p, "light", p.weapons[0]).accuracy)
	check(printed_acc == int(p.light.acc) + 1 and printed_acc == int(table.cmb().attack_option(me, "light", p.weapons[0], p).accuracy), "the printed sheet and the card use one number for the pistol")


## Imaginary Weapon "works exactly like a normal weapon": its group property comes with it.
func conjured() -> void:
	arm("")
	me.extra_weapons = [table.cmb().conjured_weapon(me, rd.find("items", "itemId", "axe--one-handed-"))]
	save_and_load()
	check(await hit(1) == 1, "an imaginary axe has Wild Swing")


## An enemy with a character sheet has the properties too: the GM is asked for it, and an automatic
## enemy does spend AP and Mana.
func enemy() -> void:
	for gm in [true, false]:
		var who := "the GM is asked" if gm else "automatic"
		arm("staff--two-handed-")
		me.side = "enemy"
		foe.side = "party"
		table.manual = [ME] if gm else []
		table.answers = {"Magic Staff": "yes", "Giant Killer": "yes"}
		await hit(15)
		check(int(me.mana) == 8 and TableState.cell_of(foe) == Vector2i(12, 10) and table.asked.has("Magic Staff") == gm, "an enemy's Magic Staff (%s)" % who)
		arm("shepherd-s-sling--one-handed-", {}, {"foe": [14, 10]})
		me.side = "enemy"
		foe.side = "party"
		table.manual = [ME] if gm else []
		table.answers = {"Giant Killer": "yes"}
		await hit(15, "heavy")
		check(int(me.ap) == 1 and table.asked.has("Giant Killer") == gm, "an enemy's Giant Killer (%s)" % who)

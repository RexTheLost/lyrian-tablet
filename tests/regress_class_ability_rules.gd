extends SceneTree
## Stage 8: fourteen class abilities against their 0.13.3 text, played on the real table (targeting,
## payment, reactions, turns), plus the neighbours that share their code.

class RiggedDice extends Dice:
	var next_d20: Array = []
	func d20() -> int:
		return int(next_d20.pop_front()) if not next_d20.is_empty() else super()

var passed := 0
var failed := 0
var table
var rd: RulesData
var dice := RiggedDice.new(11)
var me: Dictionary       # the character with the abilities
var pal: Dictionary      # an ally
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


## A clear 100 x 24 map, me's turn; foes far off unless placed, without RP (no reactions).
func setup(ids: Array, cells := {}) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://saves/tables/combat-preview.json"))
	d.map = BattleMap.new(100, 24).to_dict()
	var by := {}
	for t in d.tokens:
		by[str(t.name)] = t
	var m: Dictionary = by["Preview Gadgeteer"]
	for t in [m, by["Preview Performer"]]:
		t.erase("character")      # the sheet on the token, not the one in the file
	m.sheet.abilities = ids.map(func(i): return str(rd.find("abilities", "trueAbilityId", i).indexId))
	m.sheet.proficiencies = [Proficiency.UNARMED]      # 2d4+Power / 4d6+2xPower with the fists
	m.sheet.equipped = {}
	m.sheet.items = {}
	m.mana = 9
	by["Preview Performer"].sheet.abilities = []
	var f: Dictionary = by["Practice Target"]
	f.custom = {"evasion": "10 / 30", "guard": "4 / 30", "rp": "0", "ap": "4", "power": "3", "focus": "2", "lightAttack": "+30 Accuracy, 2d4+3", "heavyAttack": "+30 Accuracy, 4d6+6"}
	f.hp = 400
	f.max_hp = 400
	f.rp = 0
	var f2: Dictionary = f.duplicate(true)
	f2.id = 4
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
	dice.next_d20 = []


func restore(d: Dictionary) -> void:
	table.target_mode = ""
	table.busy = false
	table.apply_state_dict(d)
	me = table.state.token(2)
	pal = table.state.token(1)
	foe = table.state.token(3)
	foe2 = table.state.token(4)
	table.rolls = []


## Save the table to text and load it back, as a save file does.
func save_and_load() -> void:
	restore(JSON.parse_string(JSON.stringify(table.state.to_dict())))


func card(id: String) -> Dictionary:
	for cd in table.abl().list_for(me):
		if str(cd.id) == id:
			return cd
	return {}


func use(id: String, targets: Array) -> void:
	await table._execute_ability(me, card(id), targets, 0)


func turn_of(t: Dictionary) -> void:
	for i in 5:
		await table._end_turn()
		if int(table.cmb().current_id()) == int(t.id):
			return


func cond(t: Dictionary, n: String) -> bool:
	return table.cmb().has_cond(t, n)


func walk(t: Dictionary, to: Vector2i, gm := false) -> void:
	var rch: Dictionary = table.state.reach_for(t, 200)
	await table._move_token(t, BattleMap.path_to(rch, to), rch, "move", gm)


func log_has(s: String) -> bool:
	return table.state.roll_log.any(func(e): return s in str(e.text))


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
	for part in [summon_animal, delayed_hit, ki_sense, devils_blow, thread_of_triumph, purification_circle, radiant_halo,
			full_power_swing, call_to_grace, molten_domain, starfall, unmoving_mountain, tsubame_gaeshi, lightning_lariat, neighbours]:
		await part.call()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func summon_animal() -> void:
	setup(["summon-animal"])
	var kinds := {}
	for i in 30:
		table._summon(me, table.abl().spec(card("summon-animal")).summon, {"src_kw": ["Summon"], "ab_id": "summon-animal"})
		var t: Dictionary = table.state.tokens[-1]
		kinds[str(t.get("monster", ""))] = true
		table.state.tokens.erase(t)
		(table.state.combat.order as Array).erase(int(t.id))
	var names := kinds.keys()
	names.sort()
	check(names == ["boar", "giant-spider", "wolf"], "Summon Animal: wolf, boar or giant spider only (%s)" % str(names))
	await use("summon-animal", [me])
	var pet: Dictionary = table.state.tokens[-1]
	me.used = {}
	me.ap = 4
	check(table.abl().check(me, card("summon-animal")).ok, "Summon Animal: usable again while the animal lives")
	table.cmb().apply_damage(pet, 999)
	check(not table.abl().check(me, card("summon-animal")).ok, "Summon Animal: not again this encounter once the animal has died")
	save_and_load()
	check(not table.abl().check(me, card("summon-animal")).ok, "Summon Animal: the saved table remembers it")
	table.cmb().start()
	table.state.combat.turn = (table.state.combat.order as Array).find(2)
	me.ap = 4
	check(table.abl().check(me, card("summon-animal")).ok, "Summon Animal: back in the next encounter")


func delayed_hit() -> void:
	setup(["delayed-hit", "devastating-strike"])
	dice.next_d20 = [15]
	await use("delayed-hit", [foe])
	check(int(foe.hp) == 400, "Delayed Hit: no damage when it hits")
	var dmg := int(table.rolls[-1].roll.damage)
	foe.custom.guard = "9 / 30"
	save_and_load()
	await turn_of(foe)
	check(int(foe.hp) == 400, "Delayed Hit: still nothing on the target's own turn")
	await turn_of(me)
	check(int(foe.hp) == 400 - (dmg - 9), "Delayed Hit: lands at the start of the user's next turn, against the Guard it has then, after a save and load")
	await turn_of(me)
	check(int(foe.hp) == 400 - (dmg - 9), "Delayed Hit: only once")
	setup(["delayed-hit"])
	foe.rp = 2
	foe.custom.rp = "2"
	table.manual = [3]
	table.answers = {"Practice Target is attacked": "block"}
	dice.next_d20 = [15]
	await use("delayed-hit", [foe])
	dmg = int(table.rolls[-1].roll.damage)
	check(str(table.rolls[-1].reaction) == "block" and int(foe.hp) == 400, "Delayed Hit: a Block doesn't take damage either")
	await turn_of(me)
	check(int(foe.hp) == 400 - (dmg - 4), "Delayed Hit: it still lands after a Block, against plain Guard")
	setup(["delayed-hit"])
	dice.next_d20 = [2]
	foe.custom.evasion = "40 / 50"
	await use("delayed-hit", [foe])
	await turn_of(me)
	check(int(foe.hp) == 400, "Delayed Hit: a miss lands nothing")
	setup(["delayed-hit"])
	dice.next_d20 = [15]
	await use("delayed-hit", [foe])
	me.hp = -999
	me.downed = true
	me.mortal = true
	await turn_of(me)
	check(int(foe.hp) == 400 and not foe.has("delayed"), "Delayed Hit: gone with a mortally wounded user, like their other effects")


func ki_sense() -> void:
	setup(["ki-sense"], {"foe": [15, 10], "foe2": [14, 14]})
	table.cmb().add_condition(foe, "hiding")
	table.cmb().add_condition(foe2, "hiding")
	table.cmb().add_condition(foe2, "presence_concealment")
	await use("ki-sense", [me])
	check(cond(foe, "hiding"), "Ki Sense: what it senses stays in Hiding")
	var w := {"name": "", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	save_and_load()
	var c: Combat = table.cmb()
	var r := c.roll_attack(foe, "light", w)
	check(bool(r.trick) and int(c.reactions_for(me, r)[1].rp) == 1, "Ki Sense: an attack from hiding by a creature it sensed is no Trick Attack against you")
	check(int(c.reactions_for(pal, r)[1].rp) == 2, "Ki Sense: it still is one against someone else")
	check(int(c.reactions_for(me, c.roll_attack(foe2, "light", w))[1].rp) == 2, "Ki Sense: Presence Concealment isn't sensed")
	c.add_condition(foe, "shadow_pierce")
	r = c.roll_attack(foe, "light", w, {"sure_hit": true})
	check(bool(r.full_pierce) and int(c.preview(foe, me, r, "none", "none").damage) == maxi(1, int(r.damage) - c.guard_of(me)), "Ki Sense: no piercing bonus out of the shadows either")
	check(log_has("senses someone unseen") and not log_has("senses Practice"), "Ki Sense: the log gives a rough place, not a name")
	await turn_of(me)
	c = table.cmb()
	c.add_condition(foe, "hiding")
	check(int(c.reactions_for(me, c.roll_attack(foe, "light", w))[1].rp) == 2, "Ki Sense: over at the start of your next turn")


func devils_blow() -> void:
	setup(["devil-s-blow"])
	dice.next_d20 = [15]
	await use("devil-s-blow", [foe])
	var r: Dictionary = table.rolls[-1].roll
	check(not bool(r.full_pierce) and int(foe.hp) == 400 - (int(r.damage) - 4), "Devil's Blow: Guard counts, it has no Full Pierce")
	check(int(me.mana) == 8, "Devil's Blow: costs 1 mana")
	setup(["devil-s-blow"])
	var hp := int(me.hp)
	dice.next_d20 = [1]
	await use("devil-s-blow", [foe])
	r = table.rolls[-1].roll
	check(int(me.hp) == hp - int(r.damage), "Devil's Blow: on a 1 the user takes the damage roll, past their Guard")
	check(int(me.mana) == 9, "Devil's Blow: on a 1 the mana comes back")


func thread_of_triumph() -> void:
	setup(["thread-of-triumph"], {"pal": [12, 10], "foe": [13, 10]})
	table.manual = [2]
	table.answers = {"Thread of Triumph": "yes"}
	await use("thread-of-triumph", [pal])
	check(cond(pal, "thread_triumph"), "Thread of Triumph: tied to the ally")
	await turn_of(pal)
	dice.next_d20 = [15]
	await table.attack(pal, foe, "light")
	check(cond(pal, "thread_triumph"), "Thread of Triumph: an ordinary hit leaves it")
	save_and_load()
	var ap := int(pal.ap)
	var rp := int(me.rp)
	var hp := int(foe.hp)
	dice.next_d20 = [19]
	await table.attack(pal, foe, "light")
	var r: Dictionary = table.rolls[-1].roll
	check(hp - int(foe.hp) >= Dice.max_expr(str(r.expr)), "Thread of Triumph: a 19 is a critical")
	check(not cond(pal, "thread_triumph"), "Thread of Triumph: gone after the critical")
	check(cond(pal, "haste") and int(pal.ap) == ap - 1 + 2 and int(me.rp) == rp - 1, "Thread of Triumph: 1 RP from its giver gives the ally Haste, +2 AP")
	hp = int(foe.hp)
	dice.next_d20 = [19]
	await table.attack(pal, foe, "light")
	check(hp - int(foe.hp) <= Dice.max_expr(str(r.expr)) - 4 + 1, "Thread of Triumph: the next 19 is an ordinary hit")
	setup(["thread-of-triumph"], {"pal": [12, 10], "foe": [13, 10]})
	table.manual = [2]
	table.answers = {"Thread of Triumph": "no"}
	await use("thread-of-triumph", [pal])
	await turn_of(pal)
	rp = int(me.rp)
	dice.next_d20 = [20]
	await table.attack(pal, foe, "light")
	check(table.asked.has("Thread of Triumph") and not cond(pal, "haste") and int(me.rp) == rp, "Thread of Triumph: the Haste is the giver's choice")


## Aim an area ability the way a player does: button, click on the map, Confirm.
func place(id: String, at: Vector2i) -> void:
	await table._use_ability(int(me.id), card(id))
	await table._target_click(at)
	await table._confirm_multi()


func purification_circle() -> void:
	setup(["purification-circle"], {"pal": [30, 10], "foe": [31, 10]})
	for t in [me, pal, foe]:
		table.cmb().add_condition(t, "burning", 6)
	await place("purification-circle", Vector2i(28, 10))
	check(not cond(pal, "burning"), "Purification Circle: an ally within 20 ft of the point loses the debuff")
	check(cond(me, "burning"), "Purification Circle: an ally in range but outside the circle keeps theirs")
	check(cond(foe, "burning") and int(me.mana) == 7, "Purification Circle: not for enemies; 2 mana")
	setup(["purification-circle"], {"pal": [12, 10]})
	for t in [me, pal]:
		table.cmb().add_condition(t, "burning", 6)
	await place("purification-circle", Vector2i(11, 10))
	check(not cond(me, "burning") and not cond(pal, "burning"), "Purification Circle: the caster counts when inside")
	setup(["purification-circle"], {"pal": [40, 10]})
	await place("purification-circle", Vector2i(37, 10))
	check(int(me.mana) == 9, "Purification Circle: a point 135 ft away is out of range, nothing is spent")


func radiant_halo() -> void:
	setup(["radiant-halo"], {"pal": [30, 10], "foe": [30, 11]})
	var heal := 11 + 2 * int(table.cmb().profile(me).power)
	me.hp = 10
	pal.hp = 10
	foe.hp = 10
	await place("radiant-halo", Vector2i(28, 10))
	check(int(pal.hp) == 10 + heal and int(me.hp) == 10, "Radiant Halo: heals allies within 15 ft of the point, nobody else in range")
	check(int(foe.hp) == 10 and int(me.mana) == 3 and int(me.ap) == 2, "Radiant Halo: no enemies; 6 mana and 2 AP")
	setup(["radiant-halo"], {"pal": [30, 10]})
	pal.hp = 10
	await place("radiant-halo", Vector2i(26, 10))
	check(int(pal.hp) == 10, "Radiant Halo: 20 ft from the point is outside")
	setup(["radiant-halo"], {"pal": [12, 10]})
	me.hp = 10
	pal.hp = 10
	await turn_of(foe)
	var rp := int(me.rp)
	await use("radiant-halo", [pal])
	check(int(pal.hp) == 10 + heal and int(me.hp) == 10 + heal and int(me.rp) == rp - 1 and int(me.mana) == 3, "Radiant Halo: 1 RP off your turn")
	setup(["radiant-halo"], {"pal": [12, 10]})
	table.manual = [2]
	table.answers = {"Radiant Halo": "rp"}
	rp = int(me.rp)
	pal.hp = 10
	await use("radiant-halo", [pal])
	check(int(pal.hp) == 10 + heal and int(me.ap) == 4 and int(me.rp) == rp - 1, "Radiant Halo: on your turn you may pay the RP instead of the AP")


func full_power_swing() -> void:
	setup(["full-power-swing", "killshot", "secret-art--pyroblast", "consistent-shot"])
	var p: Dictionary = table.cmb().profile(me)
	var a: Abilities = table.abl()
	var two := {"name": "Greatsword", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": true}
	var gun := {"name": "Rifle", "ranged": true, "range": 120, "reach": 5, "reach_min": 5, "two_handed": true}
	check(str(p.heavy_2h_dmg) != str(p.heavy.dmg), "a two-handed Heavy has its own damage")
	check(str(a.attack_mods(me, card("full-power-swing"), two).expr) == "%s+%s" % [p.heavy_2h_dmg, p.heavy_2h_dmg], "Full Power Swing: double the two-handed Heavy damage")
	check(str(a.attack_mods(me, card("killshot"), gun).expr) == "%s+%s" % [p.heavy.dmg, p.heavy.dmg], "neighbour: Killshot's double Heavy is unchanged")
	check(str(a.attack_mods(me, card("consistent-shot"), gun).expr) == str(p.heavy.dmg), "neighbour: Consistent Shot's Heavy damage is unchanged")
	check(str(a.attack_mods(me, card("secret-art--pyroblast"), two).expr) == "%s+%s" % [p.heavy.dmg, p.heavy.dmg], "neighbour: a Spell doesn't borrow the two-handed weapon")


func call_to_grace() -> void:
	setup(["call-to-grace"], {"pal": [12, 10], "foe": [13, 10]})
	table.cmb().add_condition(foe, "sanctify", 2, {}, 2)
	await turn_of(foe)
	pal.hp = 20
	foe.custom.evasion = "10 / 30"
	await table.attack(foe, pal, "light")
	var heal := 3 + int(table.cmb().profile(me).focus)
	check(log_has("uses [color=#8a5a1e]Call to Grace"), "Call to Grace: offered when a Sanctified enemy attacks an ally")
	check(table.cmb().cond_value(foe, "sanctify") == 1, "Call to Grace: the attacker loses one stack of Sanctify")
	var took := 0
	if not table.rolls.is_empty():
		took = int(table.cmb().preview(foe, pal, table.rolls[-1].roll, str(table.rolls[-1].reaction), "none").damage)
	check(int(pal.hp) == 20 + heal - took, "Call to Grace: the one attacked is healed 3 + Focus")
	setup(["call-to-grace"], {"pal": [12, 10], "foe": [13, 10]})
	table.cmb().add_condition(pal, "sanctify", 3, {}, 2)
	await turn_of(foe)
	pal.hp = 20
	await table.attack(foe, pal, "light")
	check(not log_has("uses [color=#8a5a1e]Call to Grace"), "Call to Grace: not against an attacker without Sanctify")
	setup(["call-to-grace"], {"pal": [12, 10]})
	pal.hp = 20
	table.cmb().add_condition(pal, "sanctify", 3, {}, 2)
	await use("call-to-grace", [pal])
	check(int(pal.hp) == 20 and table.cmb().cond_value(pal, "sanctify") == 3, "Call to Grace: does nothing outside an attack")


func molten_domain() -> void:
	setup(["molten-domain"])
	var x := 3 * int(table.cmb().profile(me).focus)
	await use("molten-domain", [me])
	await turn_of(foe)
	await table._end_turn()
	check(not cond(foe, "burning"), "Molten Domain: standing in it at the end of the turn does nothing")
	setup(["molten-domain"])
	await use("molten-domain", [me])
	save_and_load()
	await turn_of(foe)
	await walk(foe, Vector2i(14, 10))
	check(table.cmb().cond_value(foe, "burning") == x and x > 0, "Molten Domain: walking out sets Burning Focus x 3")
	setup(["molten-domain"], {"foe": [14, 10]})
	await use("molten-domain", [me])
	await turn_of(foe)
	await walk(foe, Vector2i(11, 10))
	check(not cond(foe, "burning"), "Molten Domain: entering it does nothing")
	await walk(foe, Vector2i(11, 11))
	check(cond(foe, "burning"), "Molten Domain: moving on inside it does")
	setup(["molten-domain"], {"foe": [8, 9]})
	await use("molten-domain", [me])
	await turn_of(foe)
	var rch: Dictionary = {Vector2i(8, 9): {"cost": 0, "from": Vector2i(8, 9)}}
	for i in range(9, 13):
		rch[Vector2i(i, 9)] = {"cost": (i - 8) * 5, "from": Vector2i(i - 1, 9)}
	await table._move_token(foe, BattleMap.path_to(rch, Vector2i(12, 9)), rch, "move", false)
	check(cond(foe, "burning"), "Molten Domain: so does passing straight through")
	setup(["molten-domain"])
	await use("molten-domain", [me])
	table.abl()._knockback(me, foe, 10)
	check(not cond(foe, "burning") and int(foe.cell[0]) > 11, "Molten Domain: being pushed out isn't willing")
	await turn_of(foe)
	foe.cell = [11, 10]
	await walk(foe, Vector2i(14, 10), true)
	check(not cond(foe, "burning"), "Molten Domain: nor is the GM placing the token")
	setup(["molten-domain"], {"pal": [9, 11]})
	await use("molten-domain", [me])
	table.cmb().add_zone({"name": "Poison Spore", "owner": 1, "cells": [], "follow": true, "radius": 30, "trigger": "end", "who": "enemies", "effects": [{"dmg": "5", "true": true}]})
	await turn_of(foe)
	await table._end_turn()
	check(int(foe.hp) == 400, "Molten Domain: Poison Spore doesn't trigger on a turn ended inside it")
	foe2.cell = [13, 12]
	await table._end_turn()
	check(int(foe2.hp) == 395, "neighbour: it still triggers outside the domain")
	check(not table.state.zones.any(func(z): return str(z.name) == "Molten Domain"), "Molten Domain: over at the start of your next turn")


func starfall() -> void:
	setup(["starfall"], {"foe": [60, 20], "foe2": [61, 20]})
	await place("starfall", Vector2i(40, 10))
	check(int(me.ap) == 2 and table.rolls.is_empty(), "Starfall: 2 AP, no attack yet, even on an empty square")
	foe.cell = [39, 9]
	foe2.cell = [42, 12]
	save_and_load()
	var before := {"state": table.state.to_dict().duplicate(true), "sheets": {}, "players": [], "people": []}
	var bare: Dictionary = before.duplicate(true)
	bare.state.zones = []
	var wire: Dictionary = JSON.parse_string(JSON.stringify(NetDiff.diff_view(bare, before)))
	NetDiff.apply_diff(bare, wire)
	check((bare.state.zones as Array).any(func(z): return int(z.get("stars", {}).get("count", 0)) == 4), "Starfall: a joined player gets the pending stars")
	await turn_of(me)
	var on := func(t: Dictionary) -> int: return table.rolls.filter(func(r): return int(r.def) == int(t.id) and int(r.att) == 2).size()
	check(on.call(foe) == 2 and on.call(foe2) == 2, "Starfall: 4 Light attacks at the start of your next turn, 2 on each of 2 enemies there (%d, %d)" % [on.call(foe), on.call(foe2)])
	check(table.rolls.all(func(r): return str(r.roll.dtype) == "arcane" and str(r.roll.kind) == "light"), "Starfall: Light attacks, Arcane damage")
	await turn_of(me)
	check(table.rolls.filter(func(r): return int(r.att) == 2).size() == 4 and table.state.zones.is_empty(), "Starfall: only once")
	setup(["starfall"], {"foe": [39, 9], "foe2": [42, 12]})
	await place("starfall", Vector2i(40, 10))
	foe2.cell = [50, 12]
	await table._end_turn()
	await table._end_turn()
	await table._end_turn()
	foe.ap = 4
	table.state.combat.turn = 3
	var seat := {"tokens": [4], "name": "Player"}
	table.state.seats["k"] = seat
	foe2.ap = 4
	await table.remote_intent(0, "k", {"what": "prepare", "id": 4, "ap": 1, "text": "wait"})
	check(on.call(foe) == 4 and on.call(foe2) == 0, "Starfall: all 4 on the only enemy left inside, also when the turn before ended by preparing")
	setup(["starfall", "dualcast"], {"foe": [60, 20]})
	await place("starfall", Vector2i(40, 10))
	foe.cell = [39, 9]
	me.ap = 4
	await use("dualcast", [me])
	check(table.state.zones.filter(func(z): return z.has("stars")).size() == 2, "Starfall: Dualcast repeats it on the same spot")
	foe2.cell = [99, 23]
	await turn_of(foe2)
	await table._basic_action_for(foe2, "flee")
	check(on.call(foe) == 8, "Starfall: it also falls when the turn before ended by fleeing")
	setup(["starfall"])
	await place("starfall", Vector2i(85, 10))
	check(int(me.ap) == 4 and table.state.zones.is_empty(), "Starfall: 375 ft is out of range")


func unmoving_mountain() -> void:
	for stance in [true, false]:
		setup(["unmoving-mountain", "steadfast-earth-stance"])
		if stance:
			await use("steadfast-earth-stance", [me])
		await turn_of(foe)
		foe.custom.lightAttack = "+30 Accuracy, 1d1"
		table.manual = [2]
		table.answers = {"Preview Gadgeteer is attacked": "0"}
		var hp := int(me.hp)
		await table.attack(foe, me, "light")
		if stance:
			check(int(me.hp) == hp, "Unmoving Mountain: in Earth Stance enough Guard takes the damage to 0")
			check(cond(foe, "mandate") and log_has("Unmoving Mountain"), "Unmoving Mountain: no damage, so the attacker gets Mandate")
		else:
			check(not cond(foe, "mandate") and int(me.hp) < hp, "Unmoving Mountain: not without Earth Stance")
	setup(["unmoving-mountain", "steadfast-earth-stance"])
	await use("steadfast-earth-stance", [me])
	await turn_of(foe)
	table.manual = [2]
	table.answers = {"Preview Gadgeteer is attacked": "0"}
	foe.custom.heavyAttack = "+30 Accuracy, 1d1+39"
	var hp2 := int(me.hp)
	await table.attack(foe, me, "heavy")
	check(int(me.hp) == hp2 - (40 - table.cmb().guard_of(me)) and not cond(foe, "mandate"), "Unmoving Mountain: no extra Guard, and no Mandate when it hurts")
	# an ability's attack, not only a basic one
	setup(["unmoving-mountain", "steadfast-earth-stance"])
	await use("steadfast-earth-stance", [me])
	await turn_of(foe)
	foe.custom.heavyAttack = "+30 Accuracy, 1d1"
	table.manual = [2]
	table.answers = {"Preview Gadgeteer is attacked": "0"}
	await table._execute_ability(foe, Abilities.card(rd.find("abilities", "trueAbilityId", "delayed-hit")), [me], 0)
	check(cond(foe, "mandate"), "Unmoving Mountain: works against an ability's attack too")


func tsubame_gaeshi() -> void:
	var gains := func() -> Array: return table.rolls.map(func(r): return [bool(r.roll.lock_on), bool(r.roll.sure_hit)])
	setup(["secret-art--tsubame-gaeshi"])
	foe.custom.evasion = "60 / 70"
	dice.next_d20 = [5, 5, 5]
	await katana_use()
	check(gains.call() == [[false, false], [true, false], [true, true]], "Tsubame Gaeshi: plain, then Lock On after a miss, then Sure Hit after two (%s)" % str(gains.call()))
	check(int(foe.hp) < 400, "Tsubame Gaeshi: the Sure Hit lands")
	setup(["secret-art--tsubame-gaeshi"])
	dice.next_d20 = [15, 15, 15]
	await katana_use()
	check(gains.call() == [[false, false], [false, false], [false, false]], "Tsubame Gaeshi: three hits gain nothing (%s)" % str(gains.call()))


func katana_use() -> void:
	await use("secret-art--tsubame-gaeshi", [foe])


func lightning_lariat() -> void:
	setup(["lightning-lariat", "heavenly-lightning-stance"], {"foe": [14, 10]})
	me.speed = 20
	await use("lightning-lariat", [foe])
	check(table.rolls.size() == 1 and TableState.cell_of(me) == Vector2i(13, 10), "Lightning Lariat: runs up to the target, then attacks")
	check(table.rolls.size() == 1 and not bool(table.rolls[0].roll.trick) and int(me.mana) == 8, "Lightning Lariat: 15 ft is no Trick Attack; 1 mana")
	check(not me.has("free_move"), "Lightning Lariat: no extra move afterwards")
	var speed: int = table.cmb().speed_of(me)
	for far in [[60, false], [65, true]]:
		setup(["lightning-lariat"], {"foe": [10 + int(far[0]) / 5 + 1, 10]})
		await use("lightning-lariat", [foe])
		var x := ceili((int(far[0]) - speed) / float(2 * speed))
		check(table.rolls.size() == 1 and bool(table.rolls[0].roll.trick) == far[1], "Lightning Lariat: %d ft moved, Trick Attack %s" % [far[0], far[1]])
		check(int(me.mana) == 9 - 1 - x, "Lightning Lariat: Overcharge costs %d mana for that length" % x)
	setup(["lightning-lariat"], {"foe": [17, 13]})
	check(not table.abl().valid_target(me, foe, card("lightning-lariat"), table._weapon_of(me)).ok, "Lightning Lariat: only in a straight line")
	setup(["lightning-lariat"], {"foe": [20, 10]})
	for y in 24:
		table.state.map.set_terrain(Vector2i(15, y), BattleMap.T.WALL)
	check(not table.abl().valid_target(me, foe, card("lightning-lariat"), table._weapon_of(me)).ok, "Lightning Lariat: not through a wall")
	setup(["lightning-lariat"], {"foe": [80, 10]})
	me.mana = 2
	check(not table.abl().valid_target(me, foe, card("lightning-lariat"), table._weapon_of(me)).ok, "Lightning Lariat: not farther than the mana allows")
	setup(["lightning-lariat", "heavenly-lightning-stance"], {"foe": [14, 10]})
	await use("heavenly-lightning-stance", [me])
	var m := int(me.mana)
	await use("lightning-lariat", [foe])
	check(int(me.mana) == m and table.rolls.size() == 1, "Lightning Lariat: Combo, 1 mana less right after the stance")
	setup(["lightning-lariat", "heavenly-lightning-stance"], {"foe": [15, 10]})
	await use("heavenly-lightning-stance", [me])
	await walk(me, Vector2i(11, 10))
	m = int(me.mana)
	await use("lightning-lariat", [foe])
	check(int(me.mana) == m - 1, "Lightning Lariat: no Combo once AP went on something else")


func neighbours() -> void:
	setup(["devastating-strike", "magic-missile", "revealing-light"])
	var a: Abilities = table.abl()
	var w: Dictionary = table._weapon_of(me)
	var ds := a.attack_mods(me, card("devastating-strike"), w)
	check(ds.sure_hit and ds.full_pierce, "neighbour: Devastating Strike keeps Sure Hit and Full Pierce")
	check(a.attack_mods(me, card("magic-missile"), w).lock_on, "neighbour: Magic Missile keeps Lock On")
	dice.next_d20 = [15]
	await use("devastating-strike", [foe])
	check(int(foe.hp) == 400 - int(table.rolls[-1].roll.damage), "neighbour: an ordinary Heavy ability still does its damage at once")
	table.cmb().add_condition(foe, "hiding")
	await use("revealing-light", [me])
	check(not cond(foe, "hiding"), "neighbour: Revealing Light still reveals")
	table.cmb().add_zone({"name": "Trap", "owner": 2, "cells": [[12, 10]], "trigger": "enter", "who": "enemies", "effects": [{"dmg": "5", "true": true}]})
	foe.cell = [13, 10]
	var hp := int(foe.hp)
	await turn_of(foe)
	await walk(foe, Vector2i(12, 10))
	check(int(foe.hp) == hp - 5, "neighbour: a zone that triggers on entering still does")
	var guard := {"guard": 30}
	check(Checks.apply_guard(10, guard.guard) == 1 and Checks.apply_guard(10, guard.guard, {"blocked": true}) == 0, "neighbour: an ordinary hit still does at least 1, a Block can reach 0")

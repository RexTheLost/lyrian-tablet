extends "res://tests/regress_weapon_groups.gd"
## Seven class abilities whose card names a keyword the attack only has on a condition (0.13.3 text),
## each with the condition off and on, and Offbeat Recovery offered only when it can save the miss.
## Played on the real table, like the weapon groups' suite.

const SWORD := "light-sword--one-handed-"
const PISTOL := "pistol--one-handed-"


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
	for part in [vengeance, deckbreaker, deckbreaker_mana, divine_smite, monster_smite, divine_judgement, beaver, dark_bolt, flushing_shot,
			flushing_stay, flushing_stuck, offbeat, unchanged]:
		await part.call()
	print("Conditional cards: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func has(n: String) -> bool:
	return bool(last_roll().get(n, false))


func vengeance() -> void:
	arm(SWORD, {}, {}, ["vengeance"])
	await use("vengeance", [foe])
	check(str(last_roll().kind) == "heavy" and not has("lock_on") and not has("block_crush"), "Vengeance: a plain Heavy attack while nobody is down")
	arm(SWORD, {}, {}, ["vengeance"])
	me.vips = [1]
	await use("vengeance", [foe])
	check(not has("lock_on") and not has("block_crush"), "Vengeance: nothing extra while the VIP stands")
	arm(SWORD, {}, {}, ["vengeance"])
	me.vips = [1]
	pal.hp = 0
	pal.downed = true
	table.manual = [ME]
	await use("vengeance", [foe])
	check(has("lock_on") and has("block_crush") and not table.asked.has("Vengeance"), "Vengeance: Lock On and Block Crush with the named VIP at 0 HP")
	arm(SWORD, {}, {}, ["vengeance"])
	pal.hp = -3
	pal.downed = true
	table.manual = [ME]
	table.answers = {"Vengeance": "yes"}
	await use("vengeance", [foe])
	check(table.asked.has("Vengeance") and has("lock_on") and has("block_crush"), "Vengeance: no VIP named on the table: the player says the fallen ally is it")
	arm(SWORD, {}, {}, ["vengeance"])
	pal.hp = 0
	pal.downed = true
	table.manual = [ME]
	table.answers = {"Vengeance": "no"}
	await use("vengeance", [foe])
	check(table.asked.has("Vengeance") and not has("lock_on") and not has("block_crush"), "Vengeance: the fallen ally isn't the VIP")


func deckbreaker() -> void:
	arm(SWORD, {}, {}, ["deckbreaker"])
	dice.next_d20 = [15]
	await use("deckbreaker", [foe])
	check(str(last_roll().kind) == "light" and not has("lock_on"), "Deckbreaker: no Lock On without Exposing Edge")
	check(table.cmb().has_cond(foe, "offstep"), "Deckbreaker: still Offstep on damage")
	arm(SWORD, {}, {}, ["deckbreaker"])
	table.cmb().add_condition(me, "exposing_edge")
	await use("deckbreaker", [foe])
	check(has("lock_on"), "Deckbreaker: Lock On under Exposing Edge")


func deckbreaker_mana() -> void:
	arm(SWORD, {}, {}, ["deckbreaker"])
	await use("deckbreaker", [foe])
	check(int(me.mana) == 7, "Deckbreaker: 2 mana")
	arm(SWORD, {}, {"foe2": [10, 11]}, ["deckbreaker"])
	table.cmb().add_condition(foe, "stagger", 2)
	await use("deckbreaker", [foe])
	check(int(me.mana) == 8, "Deckbreaker: 1 mana against a Staggered target")
	me.mana = 1
	me.used = {}
	var a: Abilities = table.abl()
	var w: Dictionary = table._weapon_of(me)
	check(a.check(me, card("deckbreaker")).ok and a.valid_target(me, foe, card("deckbreaker"), w).ok, "Deckbreaker: 1 mana is enough for the Staggered one")
	check(not a.valid_target(me, foe2, card("deckbreaker"), w).ok, "Deckbreaker: but not for the other")


## The largest basic Heavy damage, the number the two cards compare with.
func heavy_top() -> int:
	return top(str(table.cmb().profile(me).heavy.dmg))


func smite(id: String, hp: int, bonus := 0) -> void:
	arm(SWORD, {}, {}, [id])
	dice.face = 1
	foe.hp = hp
	if bonus > 0:
		table.cmb().add_condition(me, "next_damage", bonus)
	table.cmb().add_condition(foe, "mark_justice", 0, {}, ME)
	dice.next_d20 = [15]
	await use(id, [foe])


func divine_smite() -> void:
	arm(SWORD, {}, {}, ["divine-smite"])
	check(not table.abl().valid_target(me, foe, card("divine-smite"), weapon()).ok, "Divine Smite: needs your Mark of Justice on the target")
	var most := heavy_top()
	await smite("divine-smite", most)
	check(not has("full_pierce") and int(last_roll().damage) < most, "Divine Smite: HP equal to the maximum is not lower: an ordinary Heavy attack")
	check(str(last_roll().dtype).to_lower().contains("holy") and not has("sure_hit"), "Divine Smite: Holy damage, no Sure Hit")
	await smite("divine-smite", most - 1)
	check(has("full_pierce") and int(last_roll().damage) == most and int(foe.hp) <= 0, "Divine Smite: HP below the maximum: Full Pierce and maximum damage")
	await smite("divine-smite", most + 2, 5)
	check(not has("full_pierce"), "Divine Smite: extra damage doesn't count for the comparison")
	await smite("divine-smite", most - 1, 5)
	check(int(last_roll().damage) == most + 5, "Divine Smite: extra damage is added, not maximised")


## The monster action with the same id has its own text (Demons in Divine Release).
func monster_smite() -> void:
	arm(SWORD)
	var cd := Abilities.card(rd.find("monster_actions", "monsterActiveActionsId", "divine-smite"))
	cd.from_monster = true
	check(table.abl().valid_target(me, foe, cd, weapon()).ok, "a monster's Divine Smite needs no Mark")
	foe.hp = 2
	dice.face = 1
	await table._execute_ability(me, cd, [foe], 0)
	check(not has("full_pierce") and int(last_roll().damage) < heavy_top(), "a monster's Divine Smite doesn't finish off the weak")


func divine_judgement() -> void:
	arm(SWORD, {}, {}, ["secret-art--divine-judgement"])
	var most := heavy_top()
	await smite("secret-art--divine-judgement", 400)
	check(has("sure_hit") and not has("full_pierce") and int(foe.hp) > 0 and not foe.get("dead", false), "Divine Judgement: always Sure Hit; no Full Pierce on a healthy target")
	arm(SWORD, {}, {}, ["secret-art--divine-judgement"])
	pal.side = "enemy"      # a character: goes down at 0 HP instead of dying
	pal.cell = [10, 11]
	pal.hp = most - 1
	pal.rp = 0
	table.cmb().add_condition(pal, "mark_justice", 0, {}, ME)
	dice.face = 1
	await use("secret-art--divine-judgement", [pal])
	check(has("full_pierce") and int(last_roll().damage) == most, "Divine Judgement: Full Pierce and maximum damage below the maximum")
	check(int(pal.hp) <= 0 and pal.get("dead", false), "Divine Judgement: at 0 HP it is killed, not downed")


func beaver() -> void:
	arm(SWORD, {}, {}, ["secret-art--beaver-timber-fang"])
	dice.next_d20 = [1, 1]
	await use("secret-art--beaver-timber-fang", [foe])
	var mine: Array = table.rolls.filter(func(r): return int(r.att) == ME)
	check(mine.size() == 2 and str(mine[0].roll.kind) == "heavy" and not mine[0].roll.sure_hit, "Beaver Timber Fang: first a normal Heavy attack, which can miss")
	check(mine.size() == 2 and str(mine[1].roll.kind) == "light" and mine[1].roll.sure_hit, "Beaver Timber Fang: then a Light attack with Sure Hit")
	check(foe.get("prone", false) and int(foe.hp) < 400 and 400 - int(foe.hp) <= top(str(table.cmb().profile(me).light.dmg)), "Beaver Timber Fang: only the Light attack's damage, and Prone")
	check(int(me.ap) == 2 and int(me.mana) == 6, "Beaver Timber Fang: 2 AP and 3 mana for both")
	arm(SWORD, {}, {}, ["secret-art--beaver-timber-fang"])
	foe.custom.guard = "90 / 90"
	foe.rp = 3
	table.manual = [FOE]
	table.answers = {"Practice Target is attacked": "block"}
	dice.next_d20 = [1, 1]
	await use("secret-art--beaver-timber-fang", [foe])
	check(int(foe.hp) == 400 and foe.get("prone", false), "Beaver Timber Fang: Prone even when the damage is 0")


func dark_bolt() -> void:
	arm(SWORD, {}, {"foe": [14, 10]}, ["dark-bolt"])
	var hp := int(me.hp)
	await use("dark-bolt", [foe])
	check(has("half_pierce") and not has("full_pierce") and int(me.hp) == hp, "Dark Bolt: Half Pierce only, when nothing is paid")
	arm(SWORD, {}, {"foe": [14, 10]}, ["dark-bolt"])
	table.manual = [ME]
	table.answers = {"Dark Bolt": "no"}
	await use("dark-bolt", [foe])
	check(table.asked.has("Dark Bolt") and not has("full_pierce") and int(me.hp) == hp, "Dark Bolt: the caster is asked and may refuse")
	arm(SWORD, {}, {"foe": [14, 10]}, ["dark-bolt"])
	me.temp_hp = 4
	table.manual = [ME]
	table.answers = {"Dark Bolt": "yes"}
	await use("dark-bolt", [foe])
	check(has("full_pierce") and int(me.hp) == hp - int(table.cmb().profile(me).power) - 3 and int(me.temp_hp) == 4, "Dark Bolt: Full Pierce for Power + 3 true damage to the caster")


## me at 10,10 with a pistol; the target at 16,10 behind a low wall at 15,10.
func behind(more_cover := []) -> void:
	arm(PISTOL, {}, {"foe": [16, 10]}, ["flushing-shot"])
	for p in [[15, 10]] + more_cover:
		table.state.map.set_terrain(Vector2i(p[0], p[1]), BattleMap.T.LOW_COVER)


func flushing_shot() -> void:
	arm(PISTOL, {}, {"foe": [16, 10]}, ["flushing-shot"])
	check(not table.abl().valid_target(me, foe, card("flushing-shot"), weapon()).ok, "Flushing Shot: not at a target in the open")
	behind()
	check(table.abl().valid_target(me, foe, card("flushing-shot"), weapon()).ok, "Flushing Shot: at a target in low cover")
	table.manual = [FOE]
	table.answers = {"Flushing Shot": "step"}
	await use("flushing-shot", [foe])
	check(table.asked.has("Flushing Shot") and rolls_by(ME) == 0 and int(foe.hp) == 400, "Flushing Shot: sidestepping out of cover avoids it")
	check(TableState.cell_of(foe) != Vector2i(16, 10) and table.cmb().distance_ft(foe, {"cell": [16, 10], "size": foe.size}) == 5 \
		and table.cmb().cover_between(me, foe) == "none", "Flushing Shot: the target now stands 5 ft away, out of cover")
	check(int(me.ap) == 2, "Flushing Shot: the 2 AP are spent")
	behind()
	await use("flushing-shot", [foe])
	check(rolls_by(ME) == 0 and TableState.cell_of(foe) != Vector2i(16, 10), "Flushing Shot: an automatic target sidesteps when it can")


func flushing_stay() -> void:
	behind()
	table.manual = [FOE]
	table.answers = {"Flushing Shot": "stay"}
	dice.next_d20 = [1]
	await use("flushing-shot", [foe])
	check(table.asked.has("Flushing Shot") and has("sure_hit") and int(foe.hp) < 400 and TableState.cell_of(foe) == Vector2i(16, 10), "Flushing Shot: whoever stays is hit (Sure Hit)")


func flushing_stuck() -> void:
	behind()
	table.cmb().add_condition(foe, "root")
	table.manual = [FOE]
	table.answers = {"Flushing Shot": "step"}
	await use("flushing-shot", [foe])
	check(not table.asked.has("Flushing Shot") and has("sure_hit") and TableState.cell_of(foe) == Vector2i(16, 10), "Flushing Shot: a rooted target can't sidestep")


## The target has 10 Evasion, 30 with Dodge. `d20` is me's Light attack's die.
func miss(d20: int, dodge: bool) -> void:
	arm(SWORD, {"pal": ["offbeat-recovery"]}, {"pal": [10, 12]})
	pal.rp = 3
	foe.rp = 1
	foe.custom.guard = "0 / 0"      # (the Dodge becomes a free Block: no Guard, so the damage shows)
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "dodge" if dodge else "none"}
	await hit(d20)


func offbeat() -> void:
	await miss(15, true)
	check(table.asked.has("Missed") and int(pal.rp) == 2 and int(foe.hp) < 400, "Offbeat Recovery: offered when only the Dodge made it miss, and it saves the attack")
	var need: int = 10 - int(last_roll().acc_bonus)      # the lowest die that meets 10 Evasion
	check(need > 2, "(the test's attacker can miss 10 Evasion)")
	await miss(need - 1, false)
	check(not table.asked.has("Missed") and int(pal.rp) == 3 and int(foe.hp) == 400, "Offbeat Recovery: not offered after a plain miss (Lock On changes nothing)")
	await miss(need - 1, true)
	check(not table.asked.has("Missed") and int(pal.rp) == 3, "Offbeat Recovery: not offered when the roll missed even without the Dodge")
	await miss(need, true)
	check(table.asked.has("Missed") and int(pal.rp) == 2 and int(foe.hp) < 400, "Offbeat Recovery: offered when the roll just meets the Evasion")
	# an automatic enemy's ally doesn't waste its RP either
	arm(SWORD, {"pal": ["offbeat-recovery"]}, {"pal": [10, 12]})
	pal.rp = 3
	pal.side = "enemy"
	me.side = "enemy"
	foe.side = "party"
	await hit(need - 1)
	check(int(pal.rp) == 3, "Offbeat Recovery: an automatic enemy doesn't spend its RP on a plain miss")


## Cards beside these that must stay as they were.
func unchanged() -> void:
	arm(SWORD, {}, {}, ["devastating-strike", "magic-missile"])
	var a: Abilities = table.abl()
	var ds := a.attack_mods(me, card("devastating-strike"), weapon())
	check(ds.sure_hit and ds.full_pierce, "neighbour: Devastating Strike keeps Sure Hit and Full Pierce")
	check(a.attack_mods(me, card("magic-missile"), weapon()).lock_on, "neighbour: Magic Missile keeps Lock On")
	dice.next_d20 = [15]
	await use("devastating-strike", [foe])
	check(rolls_by(ME) == 1 and int(me.ap) == 4 - int(card("devastating-strike").ap), "neighbour: an ordinary ability still makes one attack at its price")

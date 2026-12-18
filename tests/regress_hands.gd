extends "res://tests/regress_weapon_groups.gd"
## Stages 5 and 9: what is in hand during a fight (draw, sheathe, swap, drop, pick up, disarm, the 0 AP
## draws, Hidden Weapon's real draw), the `draw` and `attack_offhand` roles, and two AP faults (a saved
## miss paid twice, Unbalanced never paid). Played on the real table, like the weapon groups' suite.

const SWORD := "light-sword--one-handed-"
const DAGGER := "small-weapons--one-handed-"
const PISTOL := "pistol--one-handed-"
const GREAT := "heavy-blade--two-handed-"
const SPEAR := "polearm--two-handed-"
const AXE := "axe--one-handed-"
const SHIELD := "shield"
const GREATSHIELD := "shield--great-"
const MISSILES := "set-of-missiles--one-handed-"
const KATANA := "katana--one-handed-"
const LONG := "longsword--one-handed-two-handed-"


## arm(), and `carry` = more items on the sheet (not in the loadout).
func gear(main: String, carry := [], more := {}, cells := {}, abilities := []) -> void:
	arm(main, more, cells, abilities)
	for id in carry:
		me.sheet.items[id] = int(me.sheet.items.get(id, 0)) + 1
	rebuild()


func rebuild() -> void:
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))


## A hands action the way the panel asks for it (nothing happens on a table without them).
func act(a: Dictionary) -> void:
	if table.has_method("_hands_act"):
		await table._hands_act(me, a)


func want(a := "", b := "") -> void:
	await act({"want": [a, b]})


func weapons() -> Array:
	return table.cmb().profile(me).weapons


func has_weapon(id: String) -> bool:
	return weapons().any(func(w): return str(w.get("item_id", "")) == id)


func pick(id: String) -> void:
	for i in weapons().size():
		if str(weapons()[i].get("item_id", "")) == id:
			table.weapon_choice[ME] = i


func held(slot: String) -> String:
	return str((me.get("hands", {}) as Dictionary).get(slot, "-"))


func drawn() -> Array:
	return (me.get("drawn", {}) as Dictionary).keys()


func count_log(s: String) -> int:
	return table.state.roll_log.filter(func(e): return s in str(e.text)).size()


func panel_text() -> String:
	var old: VBoxContainer = table.info_box
	table.info_box = VBoxContainer.new()
	table.add_child(table.info_box)
	table._combat_tools(me)
	var out := ""
	for n in table.info_box.find_children("*", "", true, false):
		if n is RichTextLabel or n is Button or n is Label:
			out += n.text + "\n"
	table.info_box.queue_free()
	table.info_box = old
	return out


func run() -> void:
	create_timer(400.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/hands_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [draw_costs, refusals, sheet_untouched, reach_and_grip, shields, dual, ability_gear, drop_and_pick, free_draws, missile_draw,
			hidden_draw, disarmed, fight_start, older_sheet, stat_blocks, enemy_with_sheet, joined_player, panel, calls, ability_draws, snatched,
			roles, offhand_clip, saved_miss, unbalanced, neighbours]:
		await part.call()
	print("Hands: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func draw_costs() -> void:
	gear(SWORD, [GREAT, AXE])
	check(has_weapon(SWORD) and not has_weapon(GREAT), "the loadout is in hand, the rest is not")
	await want(GREAT)
	check(int(me.ap) == 3 and has_weapon(GREAT) and not has_weapon(SWORD), "Interact: sheathe one and draw one for 1 AP together")
	var full := await hit(15, "heavy")
	check(full > 0 and "Heavy Blade" in str(last_roll().weapon), "the attack uses the weapon drawn")
	gear(SWORD, [GREAT, AXE])
	await want()
	check(int(me.ap) == 3 and weapons().size() == 1 and str(weapons()[0].name) == "Unarmed", "sheathing alone is 1 AP and leaves bare hands")
	await want(SWORD, AXE)
	check(int(me.ap) == 2 and has_weapon(SWORD) and has_weapon(AXE), "two weapons drawn with one action, 1 AP")
	await want()
	check(int(me.ap) == 0 and not has_weapon(SWORD), "sheathing two weapons is two actions, 2 AP")
	await want(AXE)
	check(int(me.ap) == 0 and not has_weapon(AXE), "no AP left: nothing is drawn")
	gear("", [SWORD, SHIELD])
	await want(SWORD, SHIELD)
	check(int(me.ap) == 3 and has_weapon(SWORD) and held("shield") == SHIELD, "a weapon and a shield with one action, 1 AP")
	gear(SWORD, [GREAT])
	table.cmb().add_condition(me, "interact_minus", 1, {}, ME)
	await want(GREAT)
	check(int(me.ap) == 4 and has_weapon(GREAT) and not table.cmb().has_cond(me, "interact_minus"), "Fast Hands takes its 1 AP off the draw, once")
	await want(SWORD)
	check(int(me.ap) == 3 and has_weapon(SWORD), "the next swap costs 1 AP again")


func refusals() -> void:
	gear(SWORD, [GREAT, AXE, SHIELD, "backpack"])
	for bad in [[GREAT, AXE], [GREAT, SHIELD], [SWORD, SWORD], ["backpack", ""], ["not-an-item", ""]]:
		await act({"want": bad})
	await act({})
	await act({"drop": GREAT})
	await act({"pick": 0})
	check(table.has_method("_hands_act") and not me.has("hands") and int(me.ap) == 4 and has_weapon(SWORD), "impossible requests change nothing")
	table.state.combat.turn = 1
	await want(GREAT)
	check(table.has_method("_hands_act") and not me.has("hands"), "not on somebody else's turn")
	table.state.combat.turn = 0
	table.busy = true
	await want(GREAT)
	table.busy = false
	check(table.has_method("_hands_act") and not me.has("hands"), "not while an attack is being resolved")
	me.downed = true
	await want(GREAT)
	check(table.has_method("_hands_act") and not me.has("hands"), "not while downed")


func sheet_untouched() -> void:
	gear(SWORD, [GREAT])
	var before := JSON.stringify(me.sheet)
	var built := JSON.stringify(table.characters[ME].to_dict())
	await want(GREAT)
	await act({"drop": GREAT})
	check(held("main") == "" and JSON.stringify(me.sheet) == before and JSON.stringify(table.characters[ME].to_dict()) == built,
		"drawing and dropping is kept on the token: the character sheet stays as it was")
	await want(SWORD)
	save_and_load()
	check(has_weapon(SWORD) and not has_weapon(GREAT) and held("main") == SWORD and (me.get("dropped", []) as Array).size() == 1, "what is held and what lies on the ground survive saving and loading")
	table.cmb().finish_conclusion()
	check(not me.has("hands") and not me.has("dropped") and not me.has("drawn") and not me.has("free_draws") and has_weapon(SWORD), "after the fight the sheet's loadout counts again")
	check(log_has("drops Heavy Blade") and int(table.characters[ME].items[GREAT]) == 1, "a dropped weapon stays on the sheet")


func reach_and_grip() -> void:
	gear(SPEAR, [SWORD], {}, {"foe": [12, 10]})
	var c = table.cmb()
	check(int(c.profile(me).reach) == 10 and not c.opportunity_weapon(me, foe, weapon()).is_empty(), "a polearm threatens 10 ft")
	await want(SWORD)
	check(int(c.profile(me).reach) == 5 and c.opportunity_weapon(me, foe, weapon()).is_empty(), "threat reach follows the sword drawn in its place")
	check(not c.attack_check(me, foe, "light", weapon()).ok, "and so does the attack's reach")
	gear(PISTOL, [], {"off": SWORD}, {"foe": [14, 10]})
	c = table.cmb()
	var acc := int(c.attack_option(me, "light", weapon(), c.profile(me)).accuracy)
	await want(PISTOL)
	check(int(c.attack_option(me, "light", weapon(), c.profile(me)).accuracy) == acc + 1, "Two-Handed Grip: +1 once the other hand is empty")
	gear(LONG, [], {"shield": SHIELD})
	check(not weapon().two_handed, "a longsword beside a shield is one-handed")
	await want(LONG)
	check(weapon().two_handed and "take it in one hand" in card_text(), "without the shield the longsword's grip can be chosen")
	gear(LONG, [SWORD])
	await hit(15)
	await want(SWORD)
	await want(LONG)
	check(held("main") == LONG and int(me.ap) == 1 and not table.cmb().grip_check(me).ok, "swapping away and back doesn't reopen the longsword's grip after an attack")


## Guard, Block, Evasion and Dodge with each shield are what a sheet that has it shows.
func shields() -> void:
	var keys := ["guard", "block", "evasion", "dodge"]
	for trained in [true, false]:
		var expected := {}
		var sheets := {}
		for s in ["", SHIELD, GREATSHIELD]:
			var b := CharacterBuilder.from_dict(JSON.parse_string(FileAccess.get_file_as_string("res://saves/characters/preview-gadgeteer.json")).creation, rd)
			b.items = {SWORD: 1, SHIELD: 1, GREATSHIELD: 1}
			b.equipped = {"main": SWORD, "off": "", "shield": s, "armor": ""}
			var ch := skill(b.build(), s, trained)
			sheets[s] = ch.to_dict()
			var p := Combat.character_profile(ch, rd)
			expected[s] = keys.map(func(k): return int(p[k]))
		for from in sheets:
			for to in sheets:
				if from == to:
					continue
				arm(SWORD)
				me.sheet = sheets[from].duplicate(true)
				rebuild()
				await want(SWORD, to)
				var p2: Dictionary = table.cmb().profile(me)
				var got := keys.map(func(k): return int(p2[k]))
				check(got == expected[to] and expected[to] != expected[from], "%s proficiency: from '%s' to '%s' gives the numbers of a sheet with it (%s, want %s)" % ["with" if trained else "without", from, to, got, expected[to]])


## The same character with or without shield proficiency, numbers as CharacterBuilder.build() writes them.
func skill(ch: Character, s: String, trained: bool) -> Character:
	var was := ch.proficiencies.has("Greatshields" if s == GREATSHIELD else "Shields")
	for g in ["Shields", "Greatshields"]:
		ch.proficiencies.erase(g)
		if trained:
			ch.proficiencies.append(g)
	if s == "" or was == trained:
		return ch
	if s == SHIELD:
		ch.shield_block = 4 if trained else 3
	else:
		ch.guard_bonus += 1 if trained else -1
	ch.armor_penalty.evasion = int(ch.armor_penalty.get("evasion", 0)) + (-1 if trained else 1)
	return ch


func dual() -> void:
	gear(SWORD, [AXE])
	await hit(15)
	check(rolls_by(ME) == 1, "one weapon in hand: no off-hand attack")
	gear(SWORD, [AXE])
	await want(SWORD, AXE)
	await hit(15)
	check(rolls_by(ME) == 2 and "Axe" in str(last_roll().weapon) and int(me.ap) == 2, "a second weapon drawn in the fight makes the off-hand attack for 0 AP")
	gear(SWORD, [], {"off": AXE})
	await act({"drop": AXE})
	await hit(15)
	check(rolls_by(ME) == 1, "after dropping the second weapon there is no off-hand attack")
	gear("", ["twinblade--two-handed-"])
	await want("twinblade--two-handed-")
	await hit(15)
	check(rolls_by(ME) == 2, "Twin Strike works with a twinblade drawn in the fight")


func ability_gear() -> void:
	gear(SWORD, [SHIELD, GREAT], {}, {}, ["secret-art--shield-wall", "full-power-swing"])
	var a = table.abl()
	check(not a.check(me, card("secret-art--shield-wall")).ok and not a.check(me, card("full-power-swing")).ok, "no shield and no two-handed weapon in hand: those abilities are closed")
	await want(SWORD, SHIELD)
	check(a.check(me, card("secret-art--shield-wall")).ok, "a shield drawn in the fight opens Shield Wall")
	me.ap = 4
	await want(GREAT)
	me.ap = 4
	check(a.check(me, card("full-power-swing")).ok and not a.check(me, card("secret-art--shield-wall")).ok, "a two-handed weapon drawn opens Full Power Swing and the shield's ability closes")


func drop_and_pick() -> void:
	gear(SWORD, [AXE])
	await act({"drop": SWORD})
	check(int(me.ap) == 4 and not has_weapon(SWORD) and log_has("drops Light Sword"), "Drop Object: 0 AP and it can't be used any more")
	await want(SWORD)
	check(not has_weapon(SWORD) and int(me.ap) == 4, "what lies on the ground can't be drawn")
	await act({"pick": 0})
	check(has_weapon(SWORD) and int(me.ap) == 3 and held("main") == SWORD and not me.has("dropped"), "picking it up again: 1 AP")
	await act({"drop": SWORD})
	me.cell = [12, 12]
	await act({"pick": 0})
	check(not has_weapon(SWORD) and int(me.ap) == 3, "not from 10 ft away")
	me.cell = [11, 11]
	await act({"pick": 0})
	check(has_weapon(SWORD) and int(me.ap) == 2 and held("main") == SWORD, "from the next square it works")
	gear(SWORD, [AXE, GREAT])
	await act({"drop": SWORD})
	await want(GREAT)
	await act({"pick": 0})
	check(has_weapon(GREAT) and not has_weapon(SWORD), "picking up needs a free hand")
	await act({"drop": GREAT})
	save_and_load()
	await act({"pick": 0})
	check(has_weapon(SWORD) and (me.get("dropped", []) as Array).size() == 1, "two things on the ground after loading: the chosen one is picked up")
	var lines: Array = table.cmb().finish_conclusion()
	check(lines.any(func(l): return "Left on the ground by" in l and "Heavy Blade" in l) and not me.has("dropped"), "the end of the fight says what was left lying")


func free_draws() -> void:
	gear(PISTOL, [SWORD])
	await want()
	check(int(me.ap) == 4 and not has_weapon(PISTOL), "Pistol: sheathed for 0 AP")
	await want(PISTOL)
	check(int(me.ap) == 3 and has_weapon(PISTOL), "Pistol: 0 AP only once per turn")
	save_and_load()
	await want()
	check(int(me.ap) == 2, "Pistol: still used up after saving")
	await turn_of(me)
	me.ap = 4
	await want(PISTOL)
	check(int(me.ap) == 4 and has_weapon(PISTOL), "Pistol: free again next turn")
	gear("", [PISTOL, PISTOL])
	await want(PISTOL, PISTOL)
	check(int(me.ap) == 4 and weapons().filter(func(w): return str(w.get("item_id", "")) == PISTOL).size() == 2, "two pistols: each has its own free draw")
	gear(SWORD, [PISTOL])
	await want(PISTOL)
	check(int(me.ap) == 3 and has_weapon(PISTOL) and not me.has("free_draws"), "a swap costs 1 AP for the sword anyway, so the pistol's free draw is kept")
	await want()
	check(int(me.ap) == 3 and held("main") == "", "and can still be used that turn")
	gear("", [PISTOL], {"profs": [Proficiency.UNARMED]})
	await want(PISTOL)
	check(int(me.ap) == 3, "without proficiency a pistol has no free draw")
	for id in [DAGGER, "hori"]:
		gear("", [id, id, SWORD])
		await want(id, id)
		check(int(me.ap) == 4 and weapons().filter(func(w): return str(w.get("item_id", "")) == id).size() == 2, "%s: always drawn for 0 AP" % id)
		await want(id)
		check(int(me.ap) == 3, "%s: sheathing it costs 1 AP" % id)
		await want(id, id)
		check(int(me.ap) == 3 and held("off") == id, "%s: and again for 0 AP in the same turn" % id)
	var threads := "saboteur-thread-daggers--one-handed-"
	gear("", [threads])
	await want(threads)
	check(int(me.ap) == 4 and has_weapon(threads) and held("main") == threads, "Thread Daggers: 0 AP once per turn")
	await want()
	check(int(me.ap) == 3, "Thread Daggers: the second time costs 1 AP")
	gear("", [KATANA], {}, {}, ["iaijutsu"])
	await want(KATANA)
	check(int(me.ap) == 4 and held("main") == KATANA, "Iaijutsu: a katana for 0 AP once per turn")
	gear("", [KATANA])
	await want(KATANA)
	check(int(me.ap) == 3 and has_weapon(KATANA), "a katana without Iaijutsu costs 1 AP")
	gear("polaris-pair", ["polaris-pair"])
	await want("polaris-pair", "polaris-pair")
	check(int(me.ap) == 4 and held("off") == "polaris-pair", "Polaris Pair: with one in hand the other comes at no cost")


func missile_draw() -> void:
	gear(SWORD, [MISSILES], {}, {"foe": [14, 10]})
	pick(MISSILES)
	check(has_weapon(MISSILES) and "Drawn as part of the attack" in card_text(), "Set of Missiles: ready with a free hand")
	check(await hit(15) > 0 and "Missiles" in str(last_roll().weapon) and int(me.ap) == 3, "Set of Missiles: drawn with the attack, no extra AP")
	check(has_weapon(SWORD), "Set of Missiles: the sword stays in hand")
	gear(SWORD, [MISSILES, AXE])
	await want(SWORD, AXE)
	check(has_weapon(AXE) and not has_weapon(MISSILES), "Set of Missiles: not with both hands full")
	gear(SWORD, [MISSILES])
	await hit(15)
	check(rolls_by(ME) == 1, "a sheathed Set of Missiles is not a second weapon for dual wield")


func hidden_draw() -> void:
	gear(DAGGER, [SWORD])
	await hit(15)
	check(not bool(last_roll().trick) and table.asked.is_empty(), "Hidden Weapon: no draw this round, no Trick Attack and no question")
	await want()
	await want(DAGGER)
	save_and_load()
	check(drawn() == [DAGGER], "Hidden Weapon: the draw is remembered in the save")
	await hit(15)
	check(bool(last_roll().trick) and table.asked.is_empty(), "Hidden Weapon: drawn this round, the next attack is a Trick Attack")
	me.ap = 4
	await want()
	await want(DAGGER)
	await hit(15)
	check(held("main") == DAGGER and not bool(last_roll().trick), "Hidden Weapon: once per combat")
	gear("", [DAGGER, SWORD])
	await want(DAGGER, SWORD)
	pick(SWORD)
	me.dual_used = true
	await hit(15)
	pick(DAGGER)
	await hit(15)
	check(rolls_by(ME) == 2 and held("main") == DAGGER and not bool(last_roll().trick), "Hidden Weapon: only the next attack; one with another weapon uses it up")
	gear("", [DAGGER])
	await want(DAGGER)
	await turn_of(me)
	await hit(15)
	check(held("main") == DAGGER and not bool(last_roll().trick), "Hidden Weapon: only in the round of the draw")


func disarmed() -> void:
	gear(SWORD, [AXE], {"shield": SHIELD})
	var c = table.cmb()
	c.add_condition(me, "disarmed", 0, {"when": "start", "who": FOE, "count": 1}, FOE)
	check(not has_weapon(SWORD) and held("shield") == SHIELD, "Disarm: the weapon held can't attack, the shield stays")
	check(str(weapons()[0].name) == "Unarmed" and c.attack_check(me, foe, "light", weapons()[0]).ok, "Disarm: unarmed attacks are unaffected")
	await want(SWORD, SHIELD)
	check(not has_weapon(SWORD) and int(me.ap) == 4, "Disarm: it can't be drawn while the Disarm lasts")
	await want(AXE, SHIELD)
	check(has_weapon(AXE) and int(me.ap) == 3, "Disarm: another weapon can")
	c.remove_condition(me, "disarmed")
	check(not c.has_cond(me, "disarmed") and not has_weapon(SWORD), "Disarm over: the sword isn't back by itself")
	await want(SWORD, SHIELD)
	check(has_weapon(SWORD) and int(me.ap) == 2, "Disarm over: drawn again at the usual cost")


func fight_start() -> void:
	gear(DAGGER, [SWORD, AXE])
	me.hands = {"main": AXE, "off": "", "shield": ""}
	me.dropped = [{"item": SWORD, "cell": [10, 10]}]
	table.cmb().finish_conclusion()
	await table.start_combat()
	var c = table.cmb()
	check(c.phase() == "start" and has_weapon(DAGGER) and not me.has("dropped"), "a fight starts with the sheet's loadout in hand, nothing left from before")
	check(drawn() == [DAGGER], "Unsheathe at Encounter Start counts as the draw")
	var ap := int(me.ap)
	await want(SWORD, AXE)
	check(has_weapon(SWORD) and has_weapon(AXE) and int(me.ap) == ap, "Encounter Start: up to two other items instead, no AP")
	await want(DAGGER)
	for l in c.begin_turns():
		table._log(l)
	var guard := 0
	while int(c.current_id()) != ME and guard < 8:
		guard += 1
		for l in c.next_turn():
			table._log(l)
	check(int(table.state.combat.round) == 1 and held("main") == DAGGER, "what was drawn at Encounter Start is in hand in round 1")
	foe.cell = [int(me.cell[0]) + 1, int(me.cell[1])]
	await hit(15)
	check(bool(last_roll().trick) and table.asked.is_empty(), "Hidden Weapon: drawn at Encounter Start, Trick Attack in round 1")


## A sheet without a loadout (older, or never chosen): nothing is taken away from it.
func older_sheet() -> void:
	gear(SWORD, [GREAT, DAGGER, SHIELD], {"loose": true})
	check(not me.has("hands") and has_weapon(SWORD) and has_weapon(GREAT) and has_weapon(DAGGER), "older sheet: every carried weapon can attack")
	pick(GREAT)
	check(await hit(15) > 0, "older sheet: and does")
	pick(DAGGER)
	me.dual_used = true      # (only the dagger's own attacks)
	await hit(15)
	check(bool(last_roll().trick) and table.asked.is_empty(), "older sheet: its first attack with a small weapon draws it (Hidden Weapon), no question")
	await hit(15)
	check(not bool(last_roll().trick), "older sheet: Hidden Weapon once")
	var ap := int(me.ap)
	await want(SWORD)
	check(int(me.ap) == ap and has_weapon(SWORD) and not has_weapon(GREAT), "older sheet: its player says what is in hand, no AP")
	me.ap = 4
	await want(GREAT)
	check(int(me.ap) == 3 and has_weapon(GREAT), "older sheet: from then on the usual costs")
	table.cmb().finish_conclusion()
	check(has_weapon(SWORD) and has_weapon(GREAT), "older sheet: after the fight as before")
	gear(SWORD, [], {"loose": true})
	table.cmb().add_condition(me, "disarmed", 0, {}, FOE)
	check(has_weapon(SWORD), "older sheet: a Disarm is shown, the GM rules on it")


func stat_blocks() -> void:
	gear(SWORD)
	var c = table.cmb()
	var before := JSON.stringify(c.profile(foe).weapons)
	c.add_condition(foe, "disarmed", 0, {}, ME)
	if table.has_method("_hands_act"):
		await table._hands_act(foe, {"want": [SWORD, ""]})
	check(JSON.stringify(c.profile(foe).weapons) == before and not foe.has("hands"), "a stat block has no hands: its attacks stay, the GM rules")


func enemy_with_sheet() -> void:
	gear(SWORD, [GREAT])
	me.side = "enemy"
	foe.side = "party"
	await want(GREAT)
	check(int(me.ap) == 3 and has_weapon(GREAT), "the GM draws for an enemy with a sheet, same cost")
	check(await hit(15, "heavy") > 0 and "Heavy Blade" in str(last_roll().weapon), "and it attacks with it")


func joined_player() -> void:
	gear(SWORD, [GREAT])
	table.state.seats["k"] = {"tokens": [ME], "name": "Player"}
	await table.remote_intent(0, "k", {"what": "hands", "id": ME, "act": {"want": [GREAT, ""]}})
	check(int(me.ap) == 3 and has_weapon(GREAT), "a joined player draws through the host")
	var got = synced("hands")
	check(got is Dictionary and str(got.get("main", "")) == GREAT, "the players' tables get what is in hand")
	var told = load("res://tests/hands_told.gd").new(table)
	table.net = told
	await table.remote_intent(0, "k", {"what": "hands", "id": ME, "act": {"want": [GREAT, SWORD]}})
	await table.remote_intent(0, "k", {"what": "hands", "id": ME, "act": "nonsense"})
	await table.remote_intent(0, "k", {"what": "hands", "id": ME})
	table.net = null
	check(int(me.ap) == 3 and has_weapon(GREAT) and not has_weapon(SWORD), "the host refuses what the rules refuse")
	check(told.said.size() == 3 and "needs both hands" in str(told.said[0]), "and tells the player why")
	await table.remote_intent(0, "k", {"what": "hands", "id": ME, "act": {"drop": GREAT}})
	check(synced("dropped") is Array and (synced("dropped") as Array).size() == 1, "and what lies on the ground")
	table.net = told
	await table.remote_intent(0, "other", {"what": "hands", "id": ME, "act": {"pick": 0}})
	table.net = null
	told.free()
	check((me.get("dropped", []) as Array).size() == 1, "nobody else's character")


func panel() -> void:
	gear(SWORD, [AXE])
	var txt := panel_text()
	check("In hand" in txt and "Sheathed: Axe" in txt and "Draw / sheathe / swap" in txt and "Drop Light Sword" in txt, "the panel shows what is held, what is sheathed and the actions")
	await act({"drop": SWORD})
	var after := panel_text()
	check("Pick up Light Sword" in after and "(1 AP)" in after, "and what can be picked up, with its cost")
	if not table.has_method("_hands_dialog"):
		check(false, "the dialog exists")
		return
	table._hands_dialog(me)
	var picks: Array = table.modal.find_children("*", "OptionButton", true, false)
	check(picks.size() == 2 and int(picks[0].item_count) == 2, "the dialog offers each hand what can be drawn")
	var names: Array = table.modal.find_children("*", "RichTextLabel", true, false).map(func(n): return n.text)
	check(names.has("Main hand") and names.has("Off hand"), "and says which hand is which")
	picks[0].select(1)
	picks[0].item_selected.emit(1)
	var said: Array = table.modal.find_children("*", "RichTextLabel", true, false).map(func(n): return n.text)
	check(said.any(func(s): return "Cost: 1 AP" in s), "the dialog shows the cost before it is paid")
	for b in table.modal.find_children("*", "Button", true, false):
		if b.text == "Do it":
			b.pressed.emit()
			break
	check(has_weapon(AXE) and int(me.ap) == 3, "and does it")


## Fast Dimensional Equip: a weapon comes to hand without AP, sheet unchanged.
func calls() -> void:
	gear(SWORD, [], {}, {}, ["fast-dimensional-equip"])
	me.sheet.armory = {GREAT: 1}
	rebuild()
	var before := JSON.stringify(me.sheet)
	await table._swap_weapon(me, "Fast Dimensional Equip")
	check(has_weapon(GREAT) and int(me.ap) == 4 and JSON.stringify(me.sheet) == before, "Dimensional Equip brings a weapon from the armory into the hands")


func ability_draws() -> void:
	gear(SWORD, [PISTOL], {}, {"foe": [14, 10]}, ["quickdraw"])
	var a = table.abl()
	check(str(a.weapon_for(me, card("quickdraw"), weapon()).get("item_id", "")) == PISTOL, "Quickdraw shoots the pistol, not the sword in hand")
	table.state.combat.phase = "start"
	dice.next_d20 = [15]
	await use("quickdraw", [foe])
	check(int(foe.hp) < 400 and "Pistol" in str(last_roll().get("weapon", "")) and has_weapon(PISTOL) and has_weapon(SWORD), "Quickdraw draws it and it stays in hand")
	gear(SWORD, [KATANA], {}, {}, ["flash-cut", "iaijutsu"])
	table.cmb().add_condition(me, "sheathed", 0, {}, ME)
	await use("flash-cut", [foe])
	check("Katana" in str(last_roll().get("weapon", "")) and has_weapon(SWORD) and not has_weapon(KATANA) and log_has("resheathes Katana"), "Flash Cut draws the katana and resheathes it")


## Snatch answers an Interact With Object: the weapon being drawn is the object.
func snatched() -> void:
	gear("", [SWORD, AXE], {}, {"pal": [10, 11]})
	me.sheet.creation.items = {SWORD: 1, AXE: 1}
	rebuild()
	pal.side = "enemy"
	pal.sheet.abilities = [str(rd.find("abilities", "trueAbilityId", "snatch").indexId)]
	table.characters[1] = Character.from_dict(pal.sheet.duplicate(true))
	pal.rp = 3
	await want(AXE)
	check(not has_weapon(AXE) and int(table.characters[ME].items.get(SWORD, 0)) == 1 and int(table.characters[1].items.get(AXE, 0)) >= 1, "Snatch takes the weapon being drawn, and it leaves the hand")


func roles() -> void:
	gear(SWORD, [AXE])
	table.played = []
	await want(SWORD, AXE)
	check(table.played.any(func(p): return p.roles == ["draw"] and p.fallback == ""), "drawing asks the mini for `draw`, with nothing as the fallback")
	table.played = []
	await hit(15)
	var mine: Array = table.played.filter(func(p): return int(p.id) == ME)
	check(mine.size() == 2 and not mine[0].roles.has("attack_offhand") and mine[1].roles[0] == "attack_offhand" and mine[1].roles.size() > 1 and mine[1].fallback == "attack",
		"the off-hand attack asks for `attack_offhand`, then its usual attack")


func mk_mini(clip_names: Array, overrides: Dictionary) -> TokenMini:
	var src := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	src.add_child(mi)
	var ap := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for n in clip_names:
		var a := Animation.new()
		a.length = 0.5
		lib.add_animation(n, a)
	ap.add_animation_library("", lib)
	src.add_child(ap)
	var m := TokenMini.new()
	root.add_child(m)
	m.setup(src, 1, 0.08, overrides)
	return m


## The second swing follows the first one instead of cutting it off.
func offhand_clip() -> void:
	var basic := ["Idle", "Walk", "Sword_Slash", "HitRecieve", "Death"]
	var m := mk_mini(basic, {})
	m.act(["attack_light_swords"])
	m.anim.advance(0.3)
	m.act(["attack_offhand", "attack_light_swords"])
	check(m.anim.current_animation == "Sword_Slash" and m.anim.current_animation_position > 0.2, "the first swing is not started over by the off-hand one")
	m._on_finished(&"Sword_Slash")
	check(m.anim.assigned_animation == "Sword_Slash" and m._busy, "the off-hand swing plays after it")
	m._on_finished(&"Sword_Slash")
	check(m.anim.assigned_animation == "Idle" and not m._busy, "then back to idle: two swings, no more")
	m.act(["attack_offhand", "attack_light_swords"])
	check(m.anim.assigned_animation == "Sword_Slash", "with nothing playing it swings at once")
	m._on_finished(&"Sword_Slash")
	m.act(["draw"], "")
	check(m.anim.assigned_animation == "Idle" and not m._busy, "a mini without a draw clip does nothing")
	var rich := mk_mini(basic + ["Cut_Left", "Draw_Blade"], {"attack": "Sword_Slash", "attack_offhand": "Cut_Left", "draw": "Draw_Blade"})
	rich.act(["attack_light_swords"])
	rich.act(["attack_offhand", "attack_light_swords"])
	rich._on_finished(&"Sword_Slash")
	check(rich.anim.assigned_animation == "Cut_Left", "a mini with an off-hand clip plays it")
	rich._on_finished(&"Cut_Left")
	rich.act(["draw"], "")
	check(rich.anim.assigned_animation == "Draw_Blade", "a mini with a draw clip plays it")
	rich.act(["attack_light_swords"])
	rich.act(["attack_offhand"])
	rich.set_down(true)
	rich._on_finished(&"Death")
	check(rich.anim.assigned_animation == "Death", "a downed mini forgets the waiting swing")
	m.queue_free()
	rich.queue_free()


## An ally's (or one's own) ability saves a miss: one attack, paid once, logged once.
func saved_miss() -> void:
	var offbeat := {"pal": ["offbeat-recovery"]}
	for e in [["light", 3], ["heavy", 2]]:
		gear(SWORD, [], offbeat, {"pal": [10, 12]})
		pal.rp = 3
		foe.rp = 1
		table.manual = [1, FOE]
		table.answers = {"Missed": "0", "Practice Target is attacked": "dodge"}      # (only a dodged attack can be saved)
		await hit(10, e[0])
		check(int(pal.rp) == 2 and int(me.ap) == e[1], "Offbeat Recovery: the saved %s attack costs its AP once" % e[0])
		check(count_log(": %s Attack" % str(e[0]).capitalize()) == 1 and count_log("The same attack, now with Lock On") == 1, "Offbeat Recovery: one %s attack in the log, then its new result" % e[0])
	gear(SWORD, [], offbeat, {"pal": [10, 12]})
	pal.rp = 3
	foe.rp = 1
	table.manual = [1, FOE]
	table.answers = {"Missed": "0", "Practice Target is attacked": "dodge"}
	await hit(10)
	check(int(foe.rp) == 0 and int(pal.rp) == 2 and int(me.ap) == 3, "Offbeat Recovery: the Dodge becomes a free Block, everyone pays once")
	gear(SWORD, [], offbeat, {"pal": [10, 12]})
	pal.rp = 3
	me.rp = 3
	foe.rp = 1
	table.manual = [1, ME, FOE]
	table.answers = {"Missed": "0", "Attack of opportunity": "opp_heavy", "Practice Target is attacked": "dodge"}
	dice.next_d20 = [10]
	await table._opportunity(me, foe, "moves away")
	check(rolls_by(ME) == 1 and int(me.rp) == 2 and int(me.ap) == 4 and int(pal.rp) == 2, "a saved opportunity attack costs its 1 RP once")
	gear(PISTOL, [], {}, {"foe": [14, 10]}, ["rapid-correction"])
	me.rp = 3
	table.manual = [ME]
	table.answers = {"Missed": "0"}
	await hit(1)
	check(int(me.ap) == 3 and int(me.rp) == 2 and log_has("The same attack, now a Precise Attack"), "Rapid Correction: the Light attack's 1 AP and 1 RP, nothing more")
	gear(SWORD)
	await hit(2)
	check(int(me.ap) == 3 and int(foe.hp) == 400, "a plain miss costs the same as before")


func unbalanced() -> void:
	var c = table.cmb()
	for e in [["light", 2], ["heavy", 3], ["precise", 3]]:
		gear(SWORD)
		c = table.cmb()
		c.add_condition(me, "unbalanced", 0, {}, FOE)
		check(int(c.attack_option(me, e[0], weapon(), c.profile(me)).ap) == e[1], "Unbalanced: the card shows %d AP for a %s attack" % [e[1], e[0]])
		await hit(15, e[0])
		check(int(me.ap) == 4 - int(e[1]) and not c.has_cond(me, "unbalanced"), "Unbalanced: the %s attack costs that and ends it" % e[0])
	gear(SWORD)
	c = table.cmb()
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	await hit(15)
	await hit(15)
	check(int(me.ap) == 1, "Unbalanced: only the next attack (2 AP, then 1 AP)")
	gear(SWORD)
	c = table.cmb()
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	me.ap = 1
	check(not c.attack_check(me, foe, "light", weapon()).ok, "Unbalanced: not without the extra AP")
	# 0 AP attacks count too
	gear(SWORD, [], {"off": AXE})
	c = table.cmb()
	me.ap = 3
	var both := {"free": true, "zero_ap": true, "offhand": true}
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	check(int(c.attack_cost(me, "light", both).cost_ap) == 1, "Unbalanced: a 0 AP off-hand attack costs 1")
	await table.attack(me, foe, "light", both)
	check(int(me.ap) == 2 and not c.has_cond(me, "unbalanced"), "Unbalanced: and is paid")
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	me.ap = 0
	check(not c.attack_check(me, foe, "light", weapon(), both).ok, "Unbalanced: a 0 AP attack is closed with no AP left")
	# opportunity attacks cost RP
	gear(SWORD)
	c = table.cmb()
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	me.rp = 3
	dice.next_d20 = [15]
	await table.attack(me, foe, "opp_light", {"free": true})
	check(int(me.ap) == 4 and rolls_by(ME) == 1 and c.has_cond(me, "unbalanced"), "Unbalanced: an opportunity attack costs no AP and leaves it")
	# attack abilities
	gear(GREAT, [], {}, {}, ["disarming-attack"])
	c = table.cmb()
	var usual := int(table.abl().check(me, card("disarming-attack")).ap)
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	check(int(table.abl().check(me, card("disarming-attack")).ap) == usual + 1, "Unbalanced: an attack ability shows 1 more AP")
	await use("disarming-attack", [foe])
	check(int(me.ap) == 4 - usual - 1 and not c.has_cond(me, "unbalanced"), "Unbalanced: and is paid")
	gear(SWORD)
	c = table.cmb()
	c.add_condition(me, "unbalanced", 0, {}, FOE)
	await want()
	save_and_load()
	check(int(me.ap) == 3 and table.cmb().has_cond(me, "unbalanced"), "Unbalanced: sheathing a weapon isn't an attack; it waits, also after saving")


func neighbours() -> void:
	gear(SWORD, [], {"off": AXE})
	var c = table.cmb()
	check(weapons().map(func(w): return str(w.name)) == Combat.weapons_for(table.characters[ME], rd).map(func(w): return str(w.name)), "a fight where nobody touches a weapon lists what the sheet lists")
	check(c.actions_for(me).any(func(a): return a.id == "interact" and int(a.cost) == 1), "Interact for doors and other objects is unchanged")
	await hit(15)
	check(rolls_by(ME) == 2 and int(me.ap) == 3 and not me.has("hands"), "the loadout's dual wield is unchanged: 1 AP and 0 AP")
	var ch: Character = table.characters[ME]
	table.cmb().finish_conclusion()
	check(ch.equipped.main == SWORD and int(Combat.character_profile(ch, rd).reach) == 5, "the printed sheet goes by the loadout")

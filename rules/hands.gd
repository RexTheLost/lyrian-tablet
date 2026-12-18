extends RefCounted
## What a character holds during a fight: draw, sheathe, swap, drop and pick up (0.13.3 "Interact With
## Object", "Drop Object", "Unsheathe", "Disarm" and the weapon texts).
##
## The sheet's loadout (Character.equipped) says what a character wears into a fight. What is in hand
## from then on is on the token, so a fight never rewrites a sheet, and a saved or shared table carries it:
##   t.hands = {"main", "off", "shield"} item ids ("" = empty); missing = the sheet's loadout
##   t.drawn = {item id: round it was drawn in} (Hidden Weapon), gone after the next attack
##   t.free_draws = {item id: free draws or sheathes used this turn} (Pistol)
##   t.dropped = [{"item", "cell"}] on the ground, t.disarmed_of = [item ids] knocked from its hands
## An older sheet without a loadout doesn't say what is held: every carried weapon stays usable until
## its player says what is in hand. Stat blocks have no hands here: the GM rules on them.

const SLOTS := ["main", "off", "shield"]
const EMPTY := {"main": "", "off": "", "shield": ""}
const Groups := preload("res://rules/weapon_groups.gd")
const Slots := preload("res://rules/equipment_slots.gd")


static func rules() -> Dictionary:
	return Groups.table().draw


static func item(c: Combat, id: String) -> Dictionary:
	return c.rd.find("items", "itemId", id) if id != "" else {}


static func label(c: Combat, id: String) -> String:
	return str(item(c, id).get("name", id))


## Is it known what this token holds? ({} from held() = not known)
static func known(c: Combat, t: Dictionary) -> bool:
	return not held(c, t).is_empty()


## The token's own record, once a fight has changed something ({} = go by the sheet).
static func changed(c: Combat, t: Dictionary) -> Dictionary:
	var ch: Character = c.characters.get(int(t.get("id", -1)))
	if ch == null or not c.active() or not t.has("hands"):
		return {}
	return _fit(c, ch, t.hands)


static func held(c: Combat, t: Dictionary) -> Dictionary:
	var ch: Character = c.characters.get(int(t.get("id", -1)))
	if ch == null or c.rd == null:
		return {}
	var now := changed(c, t)
	if not now.is_empty():
		return now
	return {} if ch.equipped.is_empty() else _fit(c, ch, ch.equipped)


## Only what it still owns (an item traded away or stolen leaves the hand) and can hold at once.
static func _fit(c: Combat, ch: Character, hands: Dictionary) -> Dictionary:
	var own := ch.items.duplicate()
	for id in ch.armory:
		own[id] = int(own.get(id, 0)) + int(ch.armory[id])
	var out := Slots.resolve({"main": hands.get("main", ""), "off": hands.get("off", ""), "shield": hands.get("shield", ""), "armor": ""}, own, c.rd)
	out.erase("armor")
	return out


static func ids(hands: Dictionary) -> Array:
	return SLOTS.map(func(s): return str(hands.get(s, ""))).filter(func(id): return id != "")


static func _can_hold(c: Combat, id: String) -> bool:
	var it := item(c, id)
	return not it.is_empty() and (Slots.accepts("main", it) or Slots.accepts("shield", it))


## How many of this item are carried but not in hand, not on the ground and not out of reach (Disarm).
static func stowed_count(c: Combat, t: Dictionary, id: String) -> int:
	var ch: Character = c.characters.get(int(t.get("id", -1)))
	if ch == null:
		return 0
	var n := int(ch.items.get(id, 0)) - ids(held(c, t)).count(id)
	n -= Inventory.count_in(ch, id, "pack")      # PRIVATE BUILD: in the backpack, take it out first (4 AP)
	n -= (t.get("dropped", []) as Array).filter(func(d): return str(d.item) == id).size()
	if c.has_cond(t, "disarmed"):
		n -= (t.get("disarmed_of", []) as Array).count(id)
	return maxi(0, n)


## Weapons and shields it could draw.
static func stowed(c: Combat, t: Dictionary) -> Array:
	var ch: Character = c.characters.get(int(t.get("id", -1)))
	return [] if ch == null else ch.items.keys().filter(func(id): return _can_hold(c, str(id)) and stowed_count(c, t, str(id)) > 0)


## Where a list of items goes: {"hands"} or {"why"}. A two-handed weapon takes both hands.
static func place(c: Combat, want: Array) -> Dictionary:
	var out := EMPTY.duplicate()
	var weapons := []
	for id in want:
		if str(id) == "":
			continue
		if not _can_hold(c, str(id)):
			return {"why": "%s isn't a weapon or shield" % label(c, str(id))}
		if Slots.accepts("shield", item(c, str(id))):
			if out.shield != "":
				return {"why": "only one shield at a time"}
			out.shield = str(id)
		else:
			weapons.append(str(id))
	if weapons.size() + (1 if out.shield != "" else 0) > 2:
		return {"why": "only two hands"}
	for id in weapons:
		if Slots.two_hands(item(c, id)) and weapons.size() + (1 if out.shield != "" else 0) > 1:
			return {"why": "%s needs both hands" % label(c, id)}
	if weapons.size() > 0:
		out.main = weapons[0]
	if weapons.size() > 1:
		out.off = weapons[1]
	return {"hands": out}


static func _minus(a: Array, b: Array) -> Array:
	var out := a.duplicate()
	for x in b:
		out.erase(x)
	return out


static func _interact_cost(c: Combat, t: Dictionary, actions: int) -> int:
	if actions <= 0:
		return 0
	return maxi(0, actions * int(Combat.AP_COST.interact) - c.cond_value(t, "interact_minus"))      # Extra Arms, Fast Hands


## "When drawing a weapon or shield, you may draw two weapons or shields with the same action or stow
## and draw a weapon at the same time." Sheathing two weapons takes two actions.
static func actions_needed(stows: int, draws: int) -> int:
	return maxi(stows, ceili((stows + draws) / 2.0))


## "always" (0 AP every time it is drawn), "once" (drawn or sheathed for 0 AP once per turn) or "".
static func free_kind(c: Combat, t: Dictionary, id: String) -> String:
	var ch: Character = c.characters.get(int(t.get("id", -1)))
	var group := Proficiency.needed_for_item(c.rd, item(c, id))
	if ch == null or (group != "" and not Combat._proficient(ch, group, c.rd)):
		return ""      # "negates any weapon group bonuses"
	var r := rules()
	if (r.always as Array).has(str(Groups.table().treated_as.get(group, group))):
		return "always"
	if (r.while_holding_one as Array).has(id) and ids(held(c, t)).has(id):
		return "always"      # Polaris Pair: one in hand summons the other
	if (r.once_per_turn as Array).has(group):
		return "once"
	for index in ch.abilities:
		if str(r.key_abilities.get(str(c.rd.by_index(str(index)).get("abilityId", "")), "-")) == group:
			return "once"      # Iaijutsu: katanas
	return ""


static func _free_left(c: Combat, t: Dictionary, id: String) -> int:
	var ch: Character = c.characters.get(int(t.id))
	return maxi(0, int(ch.items.get(id, 0)) - int((t.get("free_draws", {}) as Dictionary).get(id, 0)))


## {"ap", "free": [ids whose once-per-turn draw is used]} for sheathing `out` and drawing `in_`.
static func price(c: Combat, t: Dictionary, out: Array, in_: Array) -> Dictionary:
	var draws := 0
	for id in in_:
		if free_kind(c, t, id) != "always":
			draws += 1
	var plain := actions_needed(out.size(), draws)
	var free := []
	var paid := [0, 0]
	for side in 2:
		for id in [out, in_][side]:
			var kind := free_kind(c, t, id)
			if side == 1 and kind == "always":
				continue
			if kind == "once" and free.count(id) < _free_left(c, t, id):
				free.append(id)
			else:
				paid[side] += 1
	var least := actions_needed(paid[0], paid[1])
	if least == plain:
		return {"ap": _interact_cost(c, t, plain), "free": []}      # it would save nothing: keep it for later
	return {"ap": _interact_cost(c, t, least), "free": free}


## Can it do this now? act = {"want": [up to two item ids]} (sheathe and draw until it holds these),
## {"drop": item id} or {"pick": index in t.dropped}.
## {ok, why, ap, hands, draws, stows, free, declare}
static func check(c: Combat, t: Dictionary, act: Dictionary) -> Dictionary:
	var r := {"ok": false, "why": "", "ap": 0, "hands": {}, "draws": [], "stows": [], "free": [], "declare": false}
	if not c.active():
		r.why = "hands are tracked during a fight (the sheet's loadout counts before it)"
		return r
	if c.characters.get(int(t.get("id", -1))) == null:
		r.why = "no character sheet: the GM rules on what it holds"
		return r
	var opening := c.phase() == "start"
	if opening:
		if not c.alive(t):
			r.why = "%s can't act" % t.name
			return r
	elif c.phase() != "turns" or not c.is_current(t):
		r.why = "not %s's turn" % t.name
		return r
	elif not c.can_act(t) or c.flag(t, "mortal") or c.flag(t, "downed"):
		r.why = "%s can't act" % t.name
		return r
	var now := held(c, t)
	r.declare = now.is_empty()
	if act.get("want") is Array:
		var put := place(c, act.want)
		if put.has("why"):
			r.why = put.why
			return r
		var have := ids(now)
		var target := ids(put.hands)
		r.draws = _minus(target, have)
		r.stows = _minus(have, target)
		for id in r.draws:
			if (r.draws as Array).count(id) > stowed_count(c, t, id):
				r.why = "%s is not there to draw%s" % [label(c, id), " until the Disarm ends" if c.has_cond(t, "disarmed") and (t.get("disarmed_of", []) as Array).has(id) else ""]
				return r
		r.hands = put.hands
		if not r.declare and (r.draws as Array).is_empty() and (r.stows as Array).is_empty() and put.hands == now:
			r.why = "Already in hand: pick something else"
			return r
		if not opening and not r.declare:
			var cost := price(c, t, r.stows, r.draws)
			r.ap = cost.ap
			r.free = cost.free
	elif r.declare:
		r.why = "say first what %s has in hand" % t.name
		return r
	elif act.has("drop"):
		var slot := ""
		for s in SLOTS:
			if slot == "" and str(now[s]) != "" and str(now[s]) == str(act.drop):
				slot = s
		if slot == "":
			r.why = "not in hand"
			return r
		r.hands = now.duplicate()
		r.hands[slot] = ""
		if slot == "main" and r.hands.off != "":
			r.hands.main = r.hands.off
			r.hands.off = ""
	elif act.has("pick"):
		var i := int(act.pick)
		var ground: Array = t.get("dropped", [])
		if i < 0 or i >= ground.size():
			r.why = "nothing there"
			return r
		if not near(c, t, ground[i]):
			r.why = "must be next to it"
			return r
		var put2 := place(c, ids(now) + [str(ground[i].item)])
		if put2.has("why"):
			r.why = "no free hand (%s)" % put2.why
			return r
		r.hands = put2.hands
		r.ap = 0 if opening else _interact_cost(c, t, 1)
	else:
		r.why = "no such action"
		return r
	if int(t.get("ap", 0)) < int(r.ap) and not opening:
		r.why = "needs %d AP (has %d)" % [int(r.ap), int(t.get("ap", 0))]
		return r
	r.ok = true
	return r


static func near(c: Combat, t: Dictionary, lying: Dictionary) -> bool:
	var at := Vector2i(int(lying.cell[0]), int(lying.cell[1]))
	return c.state.cells_of(t).any(func(f): return maxi(absi(f.x - at.x), absi(f.y - at.y)) <= 1)


## Do it: {ok, why, lines, handled: [item ids of a paid Interact With Object]}.
static func do(c: Combat, t: Dictionary, act: Dictionary) -> Dictionary:
	var r := check(c, t, act)
	var lines: Array[String] = []
	if not r.ok:
		return {"ok": false, "why": r.why, "lines": lines, "handled": []}
	var cost := "%d AP" % int(r.ap)
	if c.phase() == "start":
		cost = "Encounter Start"
	var handled := []
	if act.has("drop"):
		var cell := TableState.cell_of(t)
		t.dropped = (t.get("dropped", []) as Array) + [{"item": str(act.drop), "cell": [cell.x, cell.y]}]
		(t.get("drawn", {}) as Dictionary).erase(str(act.drop))
		lines.append("[b]%s[/b] drops %s (0 AP)." % [t.name, label(c, str(act.drop))])
	elif act.has("pick"):
		var ground: Array = t.dropped
		handled = [str(ground[int(act.pick)].item)]
		ground.remove_at(int(act.pick))
		if ground.is_empty():
			t.erase("dropped")
		lines.append("[b]%s[/b] picks up %s (%s)." % [t.name, label(c, handled[0]), cost])
	elif r.declare:
		lines.append("[b]%s[/b] has in hand: %s." % [t.name, describe(c, r.hands)])
		if c.phase() == "start":
			note_drawn(c, t, ids(r.hands))
	else:
		var said := []
		if not (r.stows as Array).is_empty():
			said.append("sheathes " + " and ".join(r.stows.map(func(id): return label(c, id))))
		if not (r.draws as Array).is_empty():
			said.append("draws " + " and ".join(r.draws.map(func(id): return label(c, id))))
		if said.is_empty():
			said.append("changes hands")
		lines.append("[b]%s[/b] %s (%s)." % [t.name, ", ".join(said), cost])
		note_drawn(c, t, r.draws)
		for id in r.stows:
			(t.get("drawn", {}) as Dictionary).erase(id)
		var used: Dictionary = t.get("free_draws", {})
		for id in r.free:
			used[id] = int(used.get(id, 0)) + 1
		if not used.is_empty():
			t.free_draws = used
		handled = r.stows + r.draws
	t.hands = r.hands
	if int(r.ap) > 0:
		c.spend_ap(t, int(r.ap))
		t.acted = true
	if c.phase() == "turns" and (act.has("pick") or _is_interact(c, t, r)):
		c.remove_condition(t, "interact_minus")
	else:
		handled = []
	return {"ok": true, "why": "", "lines": lines, "handled": handled}


## Did the draw need an Interact With Object (even one made free by Fast Hands)?
static func _is_interact(c: Combat, t: Dictionary, r: Dictionary) -> bool:
	if int(r.ap) > 0:
		return true
	var paid := _minus(r.stows, r.free) + _minus((r.draws as Array).filter(func(id): return free_kind(c, t, id) != "always"), r.free)
	return not paid.is_empty()


static func describe(c: Combat, hands: Dictionary) -> String:
	var list := ids(hands)
	return "nothing" if list.is_empty() else " and ".join(list.map(func(id): return label(c, id)))


static func note_drawn(c: Combat, t: Dictionary, list: Array) -> void:
	var d: Dictionary = t.get("drawn", {})
	for id in list:
		d[str(id)] = int(c.state.combat.get("round", 1))
	if not d.is_empty():
		t.drawn = d


## The fight starts: "Unsheathe: You may draw up to two weapons, shields and/or other items", so the
## sheet's loadout is in hand, drawn just now.
static func begin_fight(c: Combat, t: Dictionary) -> void:
	note_drawn(c, t, ids(held(c, t)))


## Hidden Weapon: "after you draw the weapon if the next attack you make that round is using this
## weapon and is a basic Light, Precise or Heavy attack". Where the sheet doesn't say what is in hand,
## the first attack with it draws it (0 AP).
static func hidden_ready(c: Combat, t: Dictionary, w: Dictionary) -> bool:
	if not c.active() or not c.is_current(t) or c.flag(t, "hidden_used") or not (w.get("props", {}) as Dictionary).has("hidden_weapon"):
		return false
	if not known(c, t):
		return c.characters.has(int(t.id)) and not (t.get("drawn_weapons", []) as Array).has(str(w.name))
	return int((t.get("drawn", {}) as Dictionary).get(str(w.get("item_id", "")), -1)) == int(c.state.combat.get("round", 0))


## Disarm: "you cannot make weapon attacks with the weapon you were wielding when you got disarmed. You
## must draw the weapon again to use it when the Disarm ends."
static func disarm(c: Combat, t: Dictionary) -> Array[String]:
	var now := held(c, t)
	if now.is_empty() or not c.active():
		return []
	var lost := ids({"main": now.main, "off": now.off})
	if lost.is_empty():
		return []
	t.hands = {"main": "", "off": "", "shield": now.shield}
	t.disarmed_of = ((t.get("disarmed_of", []) as Array) if c.has_cond(t, "disarmed") else []) + lost
	t.erase("drawn")
	return ["   %s loses %s: no attacks with it until the Disarm ends, then it must be drawn again." % [t.name, " and ".join(lost.map(func(id): return label(c, id)))]]


## Throwing missiles that aren't in hand: "You draw one instance of this weapon at the start of making
## an attack (the rest remain on your equipment)". Needs a free hand.
static func missiles(c: Combat, t: Dictionary) -> Array:
	var ch: Character = c.characters.get(int(t.id))
	if ch == null or not rules().with_the_attack.any(func(id): return int(ch.items.get(id, 0)) > 0):
		return []
	var now := held(c, t)
	if now.is_empty() or ids(now).size() > 1 or Slots.two_hands(item(c, now.main)):
		return []
	var out := []
	for id in rules().with_the_attack:
		if ids(now).has(id) or stowed_count(c, t, id) <= 0:
			continue
		for w in Combat.weapons_for(ch, c.rd, {"main": id, "off": "", "shield": ""}):
			if str(w.get("item_id", "")) == str(id):
				w.draws_itself = true
				w.both_hands = false
				out.append(w)
	return out


## An ability that draws its own weapon (Quickdraw a pistol; Iai Strike and Flash Cut a katana): the
## selected one if it fits, else one in hand, else a sheathed one if a hand is free (w.from_sheath).
static func ability_weapon(c: Combat, t: Dictionary, ability_id: String, selected: Dictionary) -> Dictionary:
	var group := str(rules().abilities.get(ability_id, ""))
	if group == "" or not known(c, t) or str(selected.get("group", "")) == group:
		return selected
	for w in c.profile(t).weapons:
		if str(w.get("group", "")) == group:
			return w
	for id in stowed(c, t):
		if Proficiency.needed_for_item(c.rd, item(c, id)) != group:
			continue
		var put := place(c, ids(held(c, t)) + [id])
		if put.has("why"):
			continue
		for w in Combat.weapons_for(c.characters[int(t.id)], c.rd, put.hands):
			if str(w.get("item_id", "")) == str(id):
				w.from_sheath = put.hands
				return w
	return selected


## The ability's draw really happens (no AP: it is part of the ability).
static func draw_for_ability(c: Combat, t: Dictionary, w: Dictionary) -> Array[String]:
	if not w.has("from_sheath"):
		return []
	t.hands = w.from_sheath
	note_drawn(c, t, [w.item_id])
	return ["   %s draws %s." % [t.name, label(c, str(w.item_id))]]


## What a shield adds to the sheet's numbers (the same ones CharacterBuilder writes on a sheet).
static func shield_numbers(c: Combat, ch: Character, id: String) -> Dictionary:
	if id == "":
		return {"guard": 0, "block": 0, "evasion": 0}
	var need := Proficiency.needed_for_item(c.rd, item(c, id))
	var off := 0 if ch.proficiencies.is_empty() or ch.proficiencies.has(need) else 1
	if need == "Greatshields":
		return {"guard": 1 - off, "block": 8 - off, "evasion": 2 + off}
	return {"guard": 0, "block": RulesConst.SHIELD_BLOCK_BONUS - off, "evasion": off}


## The profile's Guard, Block, Evasion and Dodge with the shield held now instead of the sheet's.
static func fit_shield(c: Combat, t: Dictionary, p: Dictionary) -> void:
	var now := changed(c, t)
	if now.is_empty():
		return
	var ch: Character = c.characters[int(t.id)]
	var on_sheet := ["shield", "shield--great-"].filter(func(id): return int(ch.items.get(id, 0)) > 0) if ch.equipped.is_empty() \
		else ids({"shield": _fit(c, ch, ch.equipped).shield})
	if on_sheet == ids({"shield": now.shield}):
		return
	var add := shield_numbers(c, ch, now.shield)
	if ch.has_shield:
		add.guard -= ch.guard_bonus
		add.block -= ch.guard_bonus + ch.shield_block
		for id in on_sheet:
			add.evasion -= int(shield_numbers(c, ch, id).evasion)
	p.guard = int(p.guard) + int(add.guard)
	p.block = int(p.block) + int(add.block)
	p.evasion = int(p.evasion) - int(add.evasion)
	p.dodge = int(p.dodge) - int(add.evasion)

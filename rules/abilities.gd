class_name Abilities
extends RefCounted
## Abilities and keywords (step 6). Works on top of Combat.
##
## Every ability a token has becomes a "card" (name, costs, keywords, range, requirement, text).
## Costs and keyword limits are enforced for all of them: AP / RP / mana, X costs, when it can be
## used (own turn, reaction, Encounter Start, Encounter Conclusion, while downed), once per round
## unless Rapid, Opener, Quick, Circuit, Miracle / Secret Art once per encounter, one
## Concentration / Song / Stance / Transformation at a time, Upkeep.
## What an ability *does* comes from data/ability_effects.json (hand-written per ability id);
## abilities without an entry are shown as cards and the GM resolves the text.

const EFFECTS_PATH := "res://data/ability_effects.json"
const EquipmentRequirement := preload("res://rules/ability_equipment.gd")
const ONE_AT_A_TIME := ["Concentration", "Song", "Stance", "Transformation", "Domain"]
## range_ft codes for non-numeric ranges
const R_WEAPON_MELEE := -1
const R_WEAPON := -2
const R_WEAPON_RANGED := -3
const R_SIGHT := 999

static var _effects := {}
const ITEMS_PATH := "res://data/item_effects.json"
static var _items := {}

var c: Combat


func _init(combat: Combat) -> void:
	c = combat


static func effects_table() -> Dictionary:
	if _effects.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(EFFECTS_PATH))
		_effects = d if typeof(d) == TYPE_DICTIONARY else {"_none": {}}
	return _effects


# ================================================================ cards

## A normalised card from an abilities / monster_actions / monster_abilities entry.
static func card(e: Dictionary) -> Dictionary:
	var id := str(e.get("trueAbilityId", e.get("monsterActiveActionsId", e.get("monsterAbilityId", e.get("abilityId", "")))))
	var kws := []
	for k in str(e.get("keywords", "")).split(","):
		var kk := k.strip_edges()
		if kk != "" and kk != "-" and kk != "–":
			kws.append(kk)
	var text := str(e.get("description_text", e.get("descriptions_text", "")))
	if text == "" and e.has("description"):
		text = RegEx.create_from_string("<[^>]+>").sub(str(e.description), " ", true).strip_edges()
	var req := str(e.get("requirement_text", e.get("requirements_text", e.get("requirements", "")))).strip_edges()
	var cd := {"id": id, "index": str(e.get("indexId", "")), "name": str(e.get("name", id)),
		"keywords": kws, "range_text": str(e.get("range", "")).strip_edges(), "requirement": req, "text": text,
		"monster_passive": e.has("monsterAbilityId"), "from_monster": e.has("monsterActiveActionsId")}
	for k in ["mana", "ap", "rp"]:
		var raw := str(e.get(k + "Cost", "")).strip_edges()
		cd["has_" + k] = raw != ""
		if raw == "-1" or raw.to_upper() == "X":
			cd[k] = 0
			cd["x_" + k] = true
		else:
			cd[k] = maxi(0, CharacterBuilder.leading_int(raw)) if raw != "" else 0
			cd["x_" + k] = false
	cd.range_ft = range_ft(cd.range_text)
	cd.kind = _kind(cd)
	return cd


static func range_ft(s: String) -> int:
	var l := s.to_lower()
	if l == "" or l.begins_with("self"):
		return 0
	if "ranged weapon" in l:
		return R_WEAPON_RANGED
	if "melee weapon" in l:
		return R_WEAPON_MELEE
	if "weapon range" in l:
		return R_WEAPON
	if "touch" in l:
		return 5
	if "sight" in l:
		return R_SIGHT
	var m := RegEx.create_from_string("(\\d+)\\s*ft").search(l)
	if m:
		if "radius centered on self" in l or "radius centred on self" in l:
			return 0
		return int(m.get_string(1))
	return 0


## action | reaction | start | conclusion | interlude | passive
static func _kind(cd: Dictionary) -> String:
	var k: Array = cd.keywords
	if cd.monster_passive:
		return "passive"
	if k.has("Interlude") or k.has("Errand"):
		return "interlude"
	if cd.has_ap:
		return "action"
	if cd.has_rp:
		return "reaction"
	if k.has("Encounter Conclusion"):
		return "conclusion"
	if k.has("Encounter Start"):
		return "start"
	if cd.has_mana:
		return "action"
	return "passive"


## Summon keyword: "You can only have 2 summons active at the same time." Only summons from
## Summon-keyword abilities count (ruling 2026-12-03; puppets, blades and towers don't).
const MAX_SUMMONS := 2


func summon_count(t: Dictionary) -> int:
	return c.state.tokens.filter(func(o): return int(o.get("summoned_by", -1)) == int(t.id) and bool(o.get("summon_kw", false)) and c.alive(o)).size()


func has_kw(ab: Dictionary, k: String) -> bool:
	return (ab.keywords as Array).has(k)


func spec(ab: Dictionary) -> Dictionary:
	if ab.has("item_spec"):
		return ab.item_spec
	if ab.get("from_monster", false) and effects_table().has("m:" + str(ab.id)):
		return effects_table()["m:" + str(ab.id)]      # a monster action that shares its id with a class ability
	return effects_table().get(str(ab.id), {})


## What each alchemy item does (data/item_effects.json, from the items' official text).
static func item_table() -> Dictionary:
	if _items.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(ITEMS_PATH))
		_items = d if typeof(d) == TYPE_DICTIONARY else {"_none": {}}
	return _items


## A usable card for an item ("0 AP, 2 Mana" activation): used like an ability on the table.
static func item_card(it: Dictionary) -> Dictionary:
	var id := str(it.get("itemId", ""))
	var sp: Dictionary = item_table().get(id, {})
	var act := str(it.get("activationCost", "")).to_lower()
	var ap := 0
	var mana := 0
	var m := RegEx.create_from_string("(\\d+)\\s*ap").search(act)
	if m:
		ap = int(m.get_string(1))
	elif act.strip_edges().is_valid_int():
		ap = int(act)
	m = RegEx.create_from_string("(\\d+)\\s*mana").search(act)
	if m:
		mana = int(m.get_string(1))
	var kws := ["Item", str(it.get("subType", "")), "Rapid"]     # (items aren't once-per-round abilities)
	if sp.get("downed_ok", false):
		kws.append("Downed")
	return {"id": "item:" + id, "item": id, "index": str(it.get("indexId", "")), "name": str(it.get("name", id)), "keywords": kws,
		"range_text": "%d ft" % int(sp.get("range", 0)), "requirement": "", "text": str(it.get("description_text", "")).get_slice("Crafting:", 0).strip_edges(),
		"monster_passive": false, "ap": ap, "rp": 0, "mana": mana, "has_ap": true, "has_rp": false, "has_mana": mana > 0,
		"x_ap": false, "x_rp": false, "x_mana": false, "range_ft": int(sp.get("range", 0)), "kind": "action", "item_spec": sp,
		"cost_clim": CharacterBuilder.leading_int(str(it.get("cost", "0"))), "sub": str(it.get("subType", ""))}


## The element's on-damage effect for Elemental Bolt (Focus-based), Strike / Sweep (Power-based),
## from their official text. Entries with to_self apply to the user (Holy: temporary HP).
static func element_effects(kind: String, el: String, _user := {}) -> Array:
	match kind:
		"bolt":
			return {"arcane": [{"mana": "-1"}], "fire": [{"cond": "burning", "value": "focus*3"}],
				"water": [{"cond": "soaked", "value": "focus", "until": ""}], "lightning": [{"cond": "static", "value": "focus*3"}],
				"frost": [{"cond": "slow", "until": "caster_start"}], "earth": [{"cond": "sunder", "value": "focus", "until": ""}],
				"wind": [{"push": 10}], "holy": [{"cond": "illumination", "value": "focus/2", "until": "target_end_next"}],
				"dark": [{"cond": "blinded", "value": "focus", "until": "target_end_next"}]}.get(el, [])
		"strike":
			return {"arcane": [{"mana": "-1"}], "fire": [{"cond": "burning", "value": "power*3"}],
				"water": [{"cond": "soaked", "value": "power/2", "until": ""}], "lightning": [{"cond": "static", "value": "power*3"}],
				"frost": [{"cond": "slow", "until": "caster_start"}], "earth": [{"cond": "sunder", "value": "power", "until": ""}],
				"wind": [{"push": 10}], "holy": [{"temp_hp": "power+3", "to_self": true}],
				"dark": [{"cond": "blinded", "value": "5", "until": "target_end_next"}]}.get(el, [])
		"sweep":
			return {"arcane": [{"mana": "-1"}], "fire": [{"cond": "burning", "value": "power*3"}],
				"water": [{"cond": "soaked", "value": "power/2", "until": ""}], "lightning": [{"cond": "static", "value": "power*3"}],
				"frost": [{"cond": "slow", "until": "caster_start"}], "earth": [{"cond": "slow", "until": "caster_start"}],
				"wind": [{"push": 10}], "holy": [{"temp_hp": "power+5", "to_self": true}],
				"dark": [{"cond": "blinded", "value": "5", "until": "target_end_next"}]}.get(el, [])
	return []


## The ability's damage type: the spec's attack.type, else the first type its official text names
## ("deals Fire Damage", "Holy(Light) damage"), else an element keyword; "" = the weapon's type.
func damage_type(ab: Dictionary, user := {}) -> String:
	# Divine's Chosen: "Any abilities with the Divine keyword deal your chosen divine's damage
	# instead of their listed type" (specific text beats the listed type)
	if has_kw(ab, "Divine") and not user.is_empty() and c != null:
		var dv := c.divine_type(user)
		if dv != "":
			return "" if dv == "physical" else dv
	var sp := spec(ab)
	var t := str(sp.get("attack", {}).get("type", ""))
	if t != "":
		return DamageTypes.main_of(t)
	t = DamageTypes.of_text(str(ab.get("text", "")))
	if t != "":
		return t
	for k in ab.get("keywords", []):
		var kt := DamageTypes.main_of(str(k))
		if kt != "" and kt != "physical":
			return kt
	if has_kw(ab, "Divine"):
		return "holy"
	return ""


## Does the app do this ability's effect itself (not just check its costs)? Notes alone don't count;
## crafting / gathering abilities count (their sessions run them), and so do table passives.
func automated(ab: Dictionary) -> bool:
	var sp := spec(ab)
	for k in sp:
		# a target / range / plain aura radius alone doesn't do anything by itself
		if not (k in ["note", "target", "range", "aura"]):
			return true
	return false


## Every ability card a token has: a character's race / class / breakthrough abilities (key
## abilities give their associated ability), or a monster's active actions and passive abilities.
func list_for(t: Dictionary) -> Array:
	var out := _list_for_base(t)
	if t.has("clone_of"):
		# a body double: its maker's Ninjutsu abilities only
		var o := c.state.token(int(t.clone_of))
		if not o.is_empty():
			out = _list_for_base(o).filter(func(cd): return has_kw(cd, "Ninjutsu"))
	for id in t.get("temp_abilities", []):
		var e := c.rd.find("abilities", "trueAbilityId", str(id)) if c.rd else {}
		if e.is_empty() and c.rd:
			e = c.rd.find("monster_actions", "monsterActiveActionsId", str(id))
		if not e.is_empty() and not out.any(func(cd): return str(cd.id) == str(id)):
			var cd := card(e)
			cd.keywords = (cd.keywords as Array) + ["Illusion"] if t.has("golden") else cd.keywords
			out.append(cd)
	return out


## Read-only class features belong beside usable abilities. Keeping their list separate
## prevents a key benefit from becoming a castable action, reaction or copyable spell.
func key_cards_for(t: Dictionary) -> Array:
	var out := []
	var ch: Character = c.characters.get(int(t.id))
	if ch == null or c.rd == null or t.has("clone_of"):
		return out
	var seen := {}
	for idx in ch.abilities:
		var e := c.rd.by_index(str(idx))
		if not e.has("benefit1") or seen.has(idx):
			continue
		var lines := PackedStringArray()
		for field in ["benefit1", "benefit2", "benefit3", "benefit4"]:
			var line := CharacterBuilder.text_of(e, field)
			if line != "" and line != "<null>":
				lines.append(line)
		var cd := card(e)
		cd.text = "\n\n".join(lines)
		cd.kind = "passive"
		cd.id = "key:" + str(idx)
		out.append(cd)
		seen[idx] = true
	return out


func _list_for_base(t: Dictionary) -> Array:
	var out := []
	var seen := {}
	var ch: Character = c.characters.get(int(t.id))
	var entries := []
	if ch != null:
		for idx in ch.abilities:
			var e := c.rd.by_index(str(idx))
			if e.has("associatedAbility"):
				e = c.rd.by_index(str(e.associatedAbility))
			if not e.is_empty():
				entries.append(e)
	else:
		var m := c.rd.find("monsters", "monsterId", str(t.get("monster", ""))) if c.rd else {}
		if not m.is_empty():
			for pair in [["activeActions", "action"], ["abilities", "ability"]]:
				var lst := c.rd.by_index(str(m.get(pair[0], "")))
				for i in range(1, 7):
					var ref := str(lst.get("%s%d" % [pair[1], i], ""))
					if ref != "":
						var e2 := c.rd.by_index(ref)
						if not e2.is_empty():
							entries.append(e2)
	for e in entries:
		var cd := card(e)
		if cd.id == "" or seen.has(cd.id):
			continue
		seen[cd.id] = true
		var rbt: Dictionary = spec(cd).get("range_bt", {})
		if not rbt.is_empty() and c.has_breakthrough(t, str(rbt.id)):
			cd.range_text = "%d ft" % int(rbt.range)      # the card shows the range this user has (Girtablilu: 10 ft)
		out.append(cd)
	return out


# ================================================================ can it be used?

## Is `ab` usable by `t` right now? ctx: {x: int (X cost)}.
## Returns {ok, why, ap, rp, mana} (the costs that would be paid).
func check(t: Dictionary, ab: Dictionary, ctx := {}) -> Dictionary:
	var r := {"ok": false, "why": "", "ap": 0, "rp": 0, "mana": 0}
	var x := int(ctx.get("x", 0))
	var kind := "action" if spec(ab).has("as_action") else str(ab.kind)     # (Spellstrike: costs come from the Spell)
	if kind in ["passive", "interlude"]:
		r.why = "passive" if kind == "passive" else "interlude / errand only"
		return r
	var ph := c.phase() if c.active() else ""
	var sp := spec(ab)
	var character: Character = c.characters.get(int(t.id))
	var held := Combat.Hands.held(c, t) if character != null else {}
	var need := EquipmentRequirement.requirement(character, ab, held)
	if need != "":
		var has_gear: bool
		if EquipmentRequirement.worn_requirement(need):
			has_gear = EquipmentRequirement.worn(character, c.rd, need, held)
		else:
			has_gear = not EquipmentRequirement.choose(c.profile(t).weapons, need).is_empty()
		if not has_gear:
			r.why = "requires equipped %s" % need
			return r
	if has_kw(ab, "Summon") and summon_count(t) >= MAX_SUMMONS and not sp.has("revive_summon"):
		r.why = "already %d summons (the most you can have)" % MAX_SUMMONS
		return r
	var form := Combat.beast_form(t)
	if form != "" and not c.form_freed(t) and str(ab.get("id", "")) != form and str(ab.get("item", "")) == "":
		# (Combat Kitty / Combat Doggy / Navy Seal: "You may use abilities like normal while in <form>" -
		# without it you can't; Seal Form says it outright: "you can only take basic actions")
		r.why = "in %s (%s lets you use abilities)" % [Combat.FORM_NAMES[form], {"cat-form": "Combat Kitty", "dog-form": "Combat Doggy", "seal-cloak": "Navy Seal"}[form]]
		return r
	if sp.get("not_engaged", false) and c.next_to_enemy(t):
		# Sand Ambush: "You cannot use this while engaged in melee" (an enemy right next to you)
		r.why = "engaged in melee"
		return r
	# AP / RP / mana
	r.ap = x if ab.x_ap else int(ab.ap)
	r.rp = x if ab.x_rp else int(ab.rp)
	r.mana = x if ab.x_mana else int(ab.mana)
	if has_kw(ab, "Circuit") and not c.flag(t, "circuit_used"):
		r.mana = maxi(0, r.mana - 1)
	if int(t.get("mana_discount", 0)) > 0 and not has_kw(ab, "Healing") and r.mana > 0:
		r.mana = maxi(0, r.mana - int(t.mana_discount))
	if sp.has("combo"):
		# Combo: "valid until you spend AP on a different ability or action" (combo = what it follows)
		var cb: Dictionary = t.get("combo", {})
		if (sp.combo as Array).has(str(cb.get("id", ""))) and int(cb.round) == int(c.state.combat.get("round", 0)) and int(t.get("ap", 0)) >= int(cb.ap):
			r.mana = maxi(0, r.mana - 1)
	if sp.has("cheaper_vs") and _cheaper_vs(t, str(sp.cheaper_vs), ctx):
		r.mana = maxi(0, r.mana - 1)
	if has_kw(ab, "Quick") and c.flag(t, "quick_used") and ab.has_ap:
		r.ap += 1
	if has_kw(ab, "Spell") and ab.has_ap:
		# next-Spell modifiers: Lengthened Incantation (+2), Presence of Mind (-2), Mounted Casting (free)
		if c.has_cond(t, "spell_lengthen"):
			r.ap += 2
		if c.has_cond(t, "spell_ap_minus"):
			r.ap = maxi(0, r.ap - c.cond_value(t, "spell_ap_minus"))
		if c.has_cond(t, "spell_free_ap2") and int(ab.ap) <= 2:
			r.ap = 0
	if str(ab.name).begins_with("True Divine Release I") and not str(ab.name).begins_with("True Divine Release II") and c.has_flag(t, "gods_blessing"):
		r.ap = maxi(0, r.ap - 4)       # God's Blessing
	if str(ab.id) == "receive-oracle" and c.has_cond(t, "oracle_used"):
		r.why = "used; it comes back after a rest"
		return r
	if sp.get("requires", {}).has("self_cond") and not c.has_cond(t, str(sp.requires.self_cond)):
		r.why = "needs %s" % Combat.cond_label(str(sp.requires.self_cond), 0).get_slice(" (", 0)
		return r
	if sp.get("requires", {}).get("killed", false) and int(t.get("killed_round", -1)) != int(c.state.combat.get("round", -2)):
		r.why = "needs a killing blow this round"
		return r
	if "must be night" in str(ab.get("requirement", "")).to_lower() and not c.has_cond(t, "night") and not bool(c.state.combat.get("night", false)):
		r.why = "only at night"
		return r
	if "must be day" in str(ab.get("requirement", "")).to_lower() and (c.has_cond(t, "night") or bool(c.state.combat.get("night", false))):
		r.why = "only by day"
		return r
	if c.has_cond(t, "hugged") and not sp.get("attack", {}).is_empty():
		r.why = "can't attack while held"
		return r
	if sp.get("requires", {}).get("moved", 0) and int(t.get("moved_ft", 0)) < int(sp.requires.moved):
		r.why = "move at least %d ft first" % int(sp.requires.moved)
		return r
	if sp.get("requires", {}).get("mounted", false) and not c.counts_mounted(t):
		r.why = "must be mounted"
		return r
	var rq: Dictionary = sp.get("requires", {})
	if rq.get("flying_mount", false) and not bool(c.state.mount_of(t).get("flying", false)):
		r.why = "must be mounted on a flying mount"      # Arachne 'counts as mounted' but isn't on one
		return r
	if rq.get("self_flying", false) and not c.is_flying(t):
		r.why = "only while flying"
		return r
	if rq.get("not_flying", false) and c.is_flying(t) and c.z_of(t) > 0:
		r.why = "can't be used while flying"
		return r
	if rq.get("self_air", false) and c.z_of(t) <= 0:
		r.why = "must be airborne (flying or jumping)"
		return r
	if has_kw(ab, "Ninjutsu") and c.has_cond(t, "ninjutsu_ap_minus") and ab.has_ap:
		r.ap = maxi(0, r.ap - 1)       # Kage Bunshin: Kyomei
	if has_kw(ab, "Idol") and c.has_cond(t, "mashup") and ab.has_ap:
		r.ap = maxi(0, r.ap - 2)       # Mashup
	if int(r.mana) > int(t.get("mana", 0)) and has_kw(ab, "Idol") and c.has_flag(t, "voice_breaks"):
		r.hp_for_mana = int(r.mana) - int(t.get("mana", 0))     # Until My Voice Breaks: 8 HP (and max HP) per mana
		r.mana = int(t.get("mana", 0))
	if sp.has("rp_if_own_rp") and bool(t.get("rp_own_turn", false)) and ab.has_rp:
		r.rp = int(r.rp) + int(sp.rp_if_own_rp)      # dearer after spending RP on your own turn (homebrew balance variant)
	if has_kw(ab, "Artifice") and c.has_cond(t, "no_artifice"):
		r.why = "artifices can't be used (Entropic Magic Pulse)"
		return r
	if not sp.get("attack", {}).is_empty() and c.flag(t, "prone") and not has_kw(ab, "Prone") and ab.has_ap:
		r.ap += 1
	if kind == "action" and not sp.get("attack", {}).is_empty() and ab.has_ap and c.has_cond(t, "unbalanced"):
		r.ap += 1                      # Unbalanced: "Your next attack that costs AP (even 0 AP) costs 1 extra AP"
		r.unbalanced = true
	if (ab.x_ap or ab.x_mana or ab.x_rp) and x <= 0:
		r.why = "choose X first"
		return r
	if sp.has("alt_rp") and not ab.has("copied") and ph == "turns" and (ctx.get("alt", false) or not c.is_current(t) or r.ap > int(t.get("ap", 0))):
		# Radiant Halo: "You may use 1 RP instead of 2 AP ... even when it is not your turn"
		r.ap = 0
		r.rp = int(sp.alt_rp)
		r.erase("unbalanced")
		kind = "reaction"
	if ph != "turns":
		r.erase("unbalanced")      # no AP is paid now
	if not c.active():
		# out of combat: only mana matters
		r.ap = 0
		r.rp = 0
	else:
		if not c.can_act(t):
			r.why = "%s can't act" % t.name
			return r
		if c.flag(t, "downed") and not has_kw(ab, "Downed"):
			r.why = "downed: only abilities with the Downed keyword"
			return r
		if ph == "start":
			if not has_kw(ab, "Encounter Start"):
				r.why = "Encounter Start: only Encounter Start abilities"
				return r
			if (t.get("enc_used", []) as Array).has("start"):
				r.why = "already used an Encounter Start ability"
				return r
			r.ap = 0
			r.rp = 0
		elif ph == "conclusion":
			if not has_kw(ab, "Encounter Conclusion"):
				r.why = "only Encounter Conclusion abilities now"
				return r
			if (c.state.combat.get("concluded", []) as Array).has(int(t.id)):
				r.why = "already used their conclusion action"
				return r
			r.ap = 0
			r.rp = 0
		else:
			if kind == "start" or kind == "conclusion":
				r.why = "only at the %s of the encounter" % ("start" if kind == "start" else "end")
				return r
			if kind == "action" and not c.is_current(t):
				r.why = "only on %s's turn" % t.name
				return r
			if r.ap > int(t.get("ap", 0)):
				r.why = "needs %d AP" % r.ap
				return r
			if r.rp > c.rp_now(t):
				r.why = "needs %d RP" % r.rp
				return r
			if has_kw(ab, "Opener") and c.flag(t, "acted"):
				r.why = "Opener: must be the first action of the turn"
				return r
			var used: Dictionary = t.get("used", {})
			if not has_kw(ab, "Rapid") and not has_kw(ab, "Half Rapid") and int(used.get(ab.id, -1)) == int(c.state.combat.round):
				r.why = "once per round (not Rapid)"
				return r
		var enc: Array = t.get("enc_used", [])
		if enc.has("lost:" + str(ab.id)):
			r.why = "what it summoned died: not again this encounter"
			return r
		if has_kw(ab, "Miracle") and enc.has("miracle"):
			r.why = "one Miracle per encounter"
			return r
		if ab.has("talisman") and has_kw(ab, "Secret Art"):
			if not list_for(t).any(func(cd): return str(cd.id) == "secret-talisman"):
				r.why = "a Secret Art talisman needs Secret Talisman"
				return r
			if enc.has("secret_talisman"):
				r.why = "one Secret Talisman per encounter"
				return r
		elif (has_kw(ab, "Secret Art") or has_kw(ab, "Esoteric Art")) and enc.has("secret"):
			r.why = "one Secret / Esoteric Art per encounter"
			return r
	if r.mana > 0 and c.has_cond(t, "presence_concealment"):
		r.why = "can't use mana abilities in Presence Concealment"
		return r
	if r.mana > int(t.get("mana", 0)) and t.has("mana"):
		r.why = "needs %d mana (has %d)" % [r.mana, int(t.mana)]
		return r
	r.ok = true
	return r


## Deckbreaker: "If the target is inflicted with Stagger, the mana cost of this is reduced by 1."
## Before a target is picked, one such enemy is enough (valid_target asks again for the one picked).
func _cheaper_vs(t: Dictionary, cond: String, ctx: Dictionary) -> bool:
	if ctx.has("target"):
		return c.has_cond(ctx.target, cond)
	return c.state.tokens.any(func(o): return Combat.hostile(t, o) and c.alive(o) and c.has_cond(o, cond))


## Pay for an ability and record its use. Call after check() said ok.
## Dice tricks (spec "trick"): reactions that change a roll after it's made — rerolls, a 1 made a
## 20, an attack on you made a 1, a hit made a critical, take 10, a Precise attack instead of a save.
##   on: "attack" | "save" | "check" | "hit" (a list is fine); side: "roller" (default) or "target"
##   (the one attacked); who: "self" | "ally" (you or an ally) | "any"; range (ft, default 5).
## Only cards the user could pay for right now are offered.
func trick_options(on: String, roller: Dictionary, target := {}) -> Array:
	var out := []
	for u in c.state.tokens:
		if not c.alive(u) or c.flag(u, "downed"):
			continue
		for ab in list_for(u):
			var tl = spec(ab).get("trick", [])
			for ts in (tl if tl is Array else [tl]):
				var o := _trick_option(on, u, ab, ts, roller, target)
				if not o.is_empty():
					out.append(o)
	return out


func _trick_option(on: String, u: Dictionary, ab: Dictionary, ts: Dictionary, roller: Dictionary, target: Dictionary) -> Dictionary:
	var ons = ts.get("on", ["attack"])
	if ons is String:
		ons = [ons]
	if not (ons as Array).has(on):
		return {}
	var subj: Dictionary = roller if str(ts.get("side", "roller")) == "roller" else target
	if subj.is_empty():
		return {}
	var who := str(ts.get("who", "self"))
	var mine := int(u.id) == int(subj.id)
	if who == "self" and not mine:
		return {}
	if who == "ally" and not mine and Combat.hostile(u, subj):
		return {}
	if not mine and c.distance_ft(u, subj) > trick_range(u, ts):
		return {}
	if ts.has("in_effect") and not (u.get("effects", []) as Array).any(func(e): return str(e.get("id", "")) == str(ts.in_effect)):
		return {}      # e.g. Redirected Force: only in the Serene Water stance
	if not check(u, ab).ok:
		return {}
	return {"ab": ab, "user": u, "do": str(ts.get("do", "reroll")), "ts": ts, "subj": subj}


## How far a trick reaches (ft). "range": "idol_song" (Offbeat Recovery, 0.13.3: "An ally within your Idol Song's range
## misses a basic attack") is the range of the user's own Idol Songs (the longest one it knows; every Idol Song in 0.13.3
## is 30 ft, so 30 when it knows none). Fix 2026-12-13: it was a flat 60 ft.
func trick_range(u: Dictionary, ts: Dictionary) -> int:
	var r = ts.get("range", 5)
	if str(r) != "idol_song":
		return int(r)
	return idol_song_range(u)


func idol_song_range(u: Dictionary) -> int:
	var best := 0
	for ab in list_for(u):
		if has_kw(ab, "Idol") and has_kw(ab, "Song"):
			best = maxi(best, int(ab.get("range_ft", 0)))
	return best if best > 0 else 30


func pay(t: Dictionary, ab: Dictionary, ctx := {}) -> Array[String]:
	var r := check(t, ab, ctx)
	var lines: Array[String] = []
	if not r.ok:
		return lines
	if c.sand_hidden(t) and str(ab.get("id", "")) != "sand-ambush" and spec(ab).has("attack"):
		t.sand_strike = true      # Sand Ambush: "Your next attack while hidden this way cannot be Dodged"
	if ctx.get("keep_hidden", false):
		pass      # an attack with a Set of Missiles "does not break your stealth"
	elif not has_kw(ab, "Stealth"):
		lines.append_array(c.reveal(t, ab.name))   # abilities without the Stealth keyword end Hiding
	elif c.has_cond(t, "hiding") and not c.has_cond(t, "shadow_cloak"):
		# Stealth: "You must still be in low cover or concealment after using this ability to remain in Hiding."
		for e in c.state.tokens:
			if Combat.hostile(e, t) and c.alive(e) and c.cover_between(e, t) == "none":
				lines.append_array(c.reveal(t, "no cover from %s" % e.name))
				break
	if c.has_cond(t, "burrowed") and str(ab.id) != "gnome-claws":
		c.remove_condition(t, "burrowed")      # Gnome Claws: any action but moving / defending ends it
		lines.append("   %s comes up out of the ground." % t.name)
	if int(r.get("hp_for_mana", 0)) > 0:
		var hpm := 8 * int(r.hp_for_mana)
		t.max_hp = maxi(1, int(t.get("max_hp", 1)) - hpm)
		t.hp = mini(int(t.max_hp), int(t.get("hp", 0)) - hpm)
		lines.append("   %s pays %d HP and max HP instead of %d mana." % [t.name, hpm, int(r.hp_for_mana)])
	if has_kw(ab, "Ninjutsu") and c.has_cond(t, "ninjutsu_ap_minus"):
		c.remove_condition(t, "ninjutsu_ap_minus")
	if has_kw(ab, "Idol") and c.has_cond(t, "mashup") and str(spec(ab).get("effect", {}).get("kind", "")) == "song":
		t.mashup_now = true
		c.remove_condition(t, "mashup")
	if int(r.rp) > 0 and c.active():
		lines.append_array(c.rp_spent(t))
		if c.is_current(t):
			t.rp_own_turn = true      # spent RP on its own turn (cleared at its next turn start)
	if int(r.mana) > 0 and c.has_cond(t, "mana_crash"):
		# Mage's Blood: the next time they use mana, 4d6+8 damage
		c.remove_condition(t, "mana_crash")
		var mc := c.dice.roll(4, 6)
		lines.append("   %s's circuits crash: 4d6 %s + 8 damage." % [t.name, str(mc.rolls)])
		lines.append_array(c.apply_damage(t, int(mc.total) + 8))
	if c.active():
		if int(r.ap) > 0:
			# Combo: valid until AP goes to a different action (Combat.spend_ap clears the chain)
			t.combo_now = bool(t.get("combo_chain", false))
			t.combo_chain = true
		if r.get("unbalanced", false):
			c.remove_condition(t, "unbalanced")
		t.ap = int(t.get("ap", 0)) - int(r.ap)
		lines.append_array(c.laceration_spent(t, int(t.ap) + int(r.ap)))     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus)
		t.rp = int(t.get("rp", 0)) - int(r.rp)
		var used: Dictionary = t.get("used", {})
		used[ab.id] = int(c.state.combat.get("round", 0))
		t.used = used
		if int(r.ap) > 0:
			t.acted = true
		if spec(ab).get("combo_start", false):
			t.combo = {"id": str(ab.id), "ap": int(t.ap), "round": int(c.state.combat.get("round", 0))}
		if has_kw(ab, "Quick"):
			t.quick_used = true
		var enc: Array = t.get("enc_used", [])
		if has_kw(ab, "Miracle"):
			enc.append("miracle")
		if has_kw(ab, "Secret Art") or has_kw(ab, "Esoteric Art"):
			enc.append("secret")
		if c.phase() == "start":
			enc.append("start")
		t.enc_used = enc
		if c.phase() == "conclusion":
			(c.state.combat.concluded as Array).append(int(t.id))
	if has_kw(ab, "Circuit") and not c.flag(t, "circuit_used"):
		t.circuit_used = true
	if int(r.mana) > 0 or (int(t.get("mana_discount", 0)) > 0 and not has_kw(ab, "Healing") and int(ab.mana) > 0):
		t.erase("mana_discount")
	if int(r.mana) > 0 or t.has("mana"):
		if not t.has("mana"):
			t.mana = int(c.profile(t).max_mana)      # before the first fight: start from full, then pay
		t.mana = int(t.mana) - int(r.mana)
	if str(ab.get("id", "")) == "spiritual-sync" and int(r.mana) > 0:
		t.sync_temp = 8 * int(r.mana)      # leftover goes back as mana at the encounter conclusion
	var costs := []
	if int(r.ap) > 0:
		costs.append("%d AP%s" % [r.ap, " (1 for Unbalanced)" if r.get("unbalanced", false) else ""])
	if int(r.rp) > 0:
		costs.append("%d RP" % r.rp)
	if int(r.mana) > 0:
		costs.append("%d mana" % r.mana)
	var xs := (" (X = %d)" % int(ctx.get("x", 0))) if (ab.x_ap or ab.x_mana or ab.x_rp) else ""
	lines.append("[b]%s[/b] uses [color=#8a5a1e]%s[/color]%s%s." % [t.name, ab.name, xs,
		(" — " + ", ".join(costs)) if not costs.is_empty() else ""])
	return lines


# ================================================================ targets

func target_kind(ab: Dictionary) -> String:
	var sp := spec(ab)
	if sp.has("target"):
		return str(sp.target)
	if int(ab.range_ft) == 0:
		return "self"
	if has_kw(ab, "Aid"):
		return "ally"
	return "any"


## Range in feet for this user (weapon-based ranges use the chosen weapon).
func range_for(t: Dictionary, ab: Dictionary, w: Dictionary) -> int:
	var r := _range_base(t, ab, _required_weapon(t, ab, w))
	if r > 5 and has_kw(ab, "Spell") and c.has_cond(t, "spell_reach2"):
		r *= 2      # Increased Reach: the next Spell's range is doubled
	return r


func _range_base(t: Dictionary, ab: Dictionary, w: Dictionary) -> int:
	var sp := spec(ab)
	if sp.has("range_bt") and c.has_breakthrough(t, str(sp.range_bt.id)):
		return int(sp.range_bt.range)      # Girtablilu: Venom Stinger reaches 10 ft
	if sp.has("range"):
		return int(sp.range)
	var atk: Dictionary = sp.get("attack", {})
	if atk.has("range"):
		return int(atk.range)
	if sp.has("charge"):
		return BattleMap.FEET      # Lightning Lariat: the run brings you next to them (charge_to)
	match int(ab.range_ft):
		R_WEAPON_MELEE:
			return int(w.get("reach", 5)) if not w.get("ranged", false) else 5
		R_WEAPON:
			return int(w.range) if w.get("ranged", false) else int(w.get("reach", 5))
		R_WEAPON_RANGED:
			return int(w.range) if w.get("ranged", false) else 0
	return int(ab.range_ft)


func valid_target(t: Dictionary, target: Dictionary, ab: Dictionary, w: Dictionary, area := false) -> Dictionary:
	var kind := target_kind(ab)
	var sp := spec(ab)
	var req: Dictionary = sp.get("requires", {})
	if req.get("dead", false):
		return {"ok": bool(target.get("dead", false)) or int(target.get("hp", 1)) <= 0, "why": "needs a fallen target"}
	if target.get("untargetable", false):
		return {"ok": false, "why": "can't be targeted"}
	if kind == "allies_in_area":
		# a circle on a point: what counts is being inside it (area_hits), not sight or cover from the caster
		if Combat.hostile(t, target) or not c.alive(target):
			return {"ok": false, "why": "needs an ally"}
		var far := range_for(t, ab, w) + (int(area_of(ab).get("r", 0)) if area else 0)
		return {"ok": c.distance_ft(t, target) <= far, "why": "out of range (range %d ft)" % range_for(t, ab, w)}
	if int(t.id) != int(target.id) and not c.can_see(t, target) and str(spec(ab).get("target", "")) != "self":
		return {"ok": false, "why": "can't see it (darkness)"}
	if not c.alive(target):
		return {"ok": false, "why": "dead"}
	if not sp.get("attack", {}).is_empty() and uses_weapon(ab):
		var unusable := str(weapon_for(t, ab, w).get("unusable", ""))
		if unusable != "":
			return {"ok": false, "why": unusable}      # a lance on foot
	var same := int(t.id) == int(target.id)
	match kind:
		"self":
			if not same:
				return {"ok": false, "why": "only on yourself"}
		"enemy", "enemies_in_range":
			if same or not Combat.hostile(t, target):
				return {"ok": false, "why": "needs an enemy"}
		"ally":
			if same or Combat.hostile(t, target):
				return {"ok": false, "why": "needs an ally"}
		"ally_or_self", "allies_in_range":
			if Combat.hostile(t, target):
				return {"ok": false, "why": "needs an ally"}
	if not same and not area and c.is_hidden_from(target, t):
		return {"ok": false, "why": "%s is hidden" % target.name}
	if not same and bool(target.get("summon_kw", false)) and str(ab.get("text", "")).to_lower().contains("willing"):
		# Summon keyword: "A summon does not count as a valid target for abilities that require a
		# 'willing' ally."
		return {"ok": false, "why": "a summon isn't a willing ally"}
	if not same and sp.has("charge"):
		var run := charge_to(t, target, ab)
		if run.has("why"):
			return {"ok": false, "why": run.why}
	elif not same:
		var rng := range_for(t, ab, w)
		var d := c.distance_ft(t, target)
		if req.get("flat_range", false):
			d = c.distance_ft(t, target, null, true)      # Skydive: "no more than 5ft away from you horizontally"
		if rng <= 0:
			return {"ok": false, "why": "needs a ranged weapon" if int(ab.range_ft) == R_WEAPON_RANGED else "self only"}
		if d > rng and c.has_flag(t, "conduit") and int(ab.range_ft) > 0:
			# Conduit: cast it through a creature in your Mind Connection (it becomes the origin)
			for o in c.state.tokens:
				if c.has_cond(o, "mind_link") and int(c.conds(o).mind_link.get("source", -1)) == int(t.id) and c.distance_ft(o, target) <= rng:
					d = c.distance_ft(o, target)
					break
		if d > rng:
			return {"ok": false, "why": "out of range (%d ft, range %d ft)" % [d, rng]}
		if c.cover_between(t, target) == "full":
			return {"ok": false, "why": "no line of sight"}
	if sp.has("cheaper_vs") and t.has("mana"):
		var need_mana := int(check(t, ab, {"target": target}).mana)
		if need_mana > int(t.mana):
			return {"ok": false, "why": "needs %d mana against this target (has %d)" % [need_mana, int(t.mana)]}
	if req.get("in_cover", false) and not c.cover_between(t, target) in ["low", "high"]:
		return {"ok": false, "why": "target must be in Low or High cover"}
	if req.get("prone", false) and not c.flag(target, "prone"):
		return {"ok": false, "why": "target must be prone"}
	if req.get("summon_of_user", false) and int(target.get("summoned_by", -1)) != int(t.id):
		return {"ok": false, "why": "only your own summon"}
	if req.get("rp0", false) and c.rp_now(target) > 0:
		return {"ok": false, "why": "target must have 0 RP"}
	if req.get("grunt", false) and c.profile(target).rank != "grunt":
		return {"ok": false, "why": "only works on grunts"}
	if req.get("target_flying", false) and not c.flying_target(target):
		return {"ok": false, "why": "target must be flying (hovering doesn't count)"}
	if req.get("target_air", false) and not (c.flying_target(target) or c.has_cond(target, "jumping")):
		return {"ok": false, "why": "target must be flying or jumping"}
	if req.has("target_below") and c.z_of(t) - c.z_of(target) < int(req.target_below):
		return {"ok": false, "why": "target must be at least %d ft below you" % int(req.target_below)}
	if req.has("cond") and not c.has_cond(target, str(req.cond)):
		return {"ok": false, "why": "target needs %s" % str(req.cond).capitalize()}
	if req.get("half_hp", false) and int(target.get("hp", 0)) * 2 >= int(target.get("max_hp", 0)):
		return {"ok": false, "why": "target must be below half HP"}
	if req.has("hp_below") and int(target.get("hp", 0)) >= int(eval_expr(str(req.hp_below), t).value):
		return {"ok": false, "why": "target needs less than %d HP" % int(eval_expr(str(req.hp_below), t).value)}
	if req.get("grunt_or_slower", false) and c.profile(target).rank != "grunt" \
			and int(c.profile(target).agility) >= int(c.profile(t).agility):
		return {"ok": false, "why": "only on a grunt or someone with lower Agility"}
	if has_kw(ab, "Half Rapid"):
		var uo: Dictionary = t.get("used_on", {})
		if int(uo.get("%s:%d" % [ab.id, int(target.id)], -1)) == int(c.state.combat.get("round", -9)):
			return {"ok": false, "why": "Half Rapid: once per target per round"}
	return {"ok": true, "why": ""}


## Lightning Lariat: "move up to your speed in a direct line", the shortest of the eight straight lines
## that ends next to `target`, at `speed` + `speed` x 2 per mana of Overcharge.
## {path (the starting square first), x (the mana that length needs)} or {why}.
func charge_to(t: Dictionary, target: Dictionary, ab: Dictionary) -> Dictionary:
	var here := TableState.cell_of(t)
	if c.distance_ft(t, target) <= BattleMap.FEET:
		return {"path": [here] as Array[Vector2i], "x": 0}
	if c.flag(t, "prone") or c.has_cond(t, "root") or t.has("grappled_by"):
		return {"why": "can't move there (%s)" % ("prone" if c.flag(t, "prone") else "rooted")}
	var m := c.state.map
	var n := BattleMap.size_cells(t.size)
	var speed := maxi(1, c.speed_of(t))
	var most := maxi(0, int(t.get("mana", 0)) - int(check(t, ab).mana))
	var bl := c.state.blockers_for(t)
	var best := {}
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var path: Array[Vector2i] = [here]
		while c.distance_ft(t, target, path[-1]) > BattleMap.FEET and m.in_bounds(path[-1] + d) \
				and c.distance_ft(t, target, path[-1] + d) <= c.distance_ft(t, target, path[-1]) \
				and (c.is_flying(t) or c.state.height_at(path[-1] + d) - c.state.height_at(path[-1]) < 10):
			path.append(path[-1] + d)
		if c.distance_ft(t, target, path[-1]) > BattleMap.FEET:
			continue
		var ck := m.check_path(here, path.slice(1), n, bl.enemies, bl.others, c.state._ignore(t))
		var x := ceili(maxi(0, int(ck.cost) - speed) / float(speed * 2))
		if ck.ok and x <= most and (best.is_empty() or path.size() < (best.path as Array).size()):
			best = {"path": path, "x": x}
	return best if not best.is_empty() else {"why": "no clear straight run to it (speed %d ft, %d with all your mana)" % [speed, speed * (1 + 2 * most)]}


## Targets for area abilities that hit everyone of a side in range (hidden ones too: "every enemy
## within range" is an area around you, it doesn't target - ruling 2026-12-03).
func area_targets(t: Dictionary, ab: Dictionary, w: Dictionary) -> Array:
	var out := []
	for o in c.state.tokens:
		if valid_target(t, o, ab, w, true).ok:
			out.append(o)
	return out


# ================================================================ area templates

## The area an ability covers, read from its official text:
##   {"shape": "square", "size": ft} ("15x15ft area", "25x25 square", "15ft cube")
##   {"shape": "cone", "length": ft, "angle": deg} ("60 degree cone up to range", "30ft cone")
##   {"shape": "line", "length": ft, "width": ft} ("10ft wide line up to the range", "60ft line")
##   {"shape": "radius", "r": ft, "self": bool} ("5ft radius", "within 10ft of you")
## plus "who": "enemies" | "all". {} if the text names no area (targets are picked by hand).
func area_of(ab: Dictionary) -> Dictionary:
	var t := str(ab.get("text", "")).to_lower().replace("’", "'")
	var rng := maxi(5, int(ab.range_ft)) if int(ab.range_ft) > 0 else 30
	var out := {}
	var m: RegExMatch
	m = RegEx.create_from_string("(\\d+)\\s*(?:ft)?\\s*(?:,\\s*(\\d+)\\s*ft)?\\s*(?:degree|°)\\s*cone").search(t)
	if m:
		var a := int(m.get_string(2)) if m.get_string(2) != "" else int(m.get_string(1))
		var ln := int(m.get_string(1)) if m.get_string(2) != "" else rng
		var lm := RegEx.create_from_string("cone up to (\\d+)\\s*ft").search(t)
		if lm:
			ln = int(lm.get_string(1))
		out = {"shape": "cone", "length": ln, "angle": clampi(a, 15, 180)}
	if out.is_empty():
		m = RegEx.create_from_string("(\\d+)\\s*ft\\s*(?:wide,\\s*(\\d+)\\s*ft\\s*long\\s*)?cone").search(t)
		if m:
			out = {"shape": "cone", "length": int(m.get_string(2)) if m.get_string(2) != "" else int(m.get_string(1)), "angle": 90 if m.get_string(2) == "" else 60}
	if out.is_empty():
		m = RegEx.create_from_string("(\\d+)\\s*x\\s*(\\d+)\\s*(?:ft)?\\s*line").search(t)   # "a 15x15ft line"
		if m:
			out = {"shape": "line", "width": int(m.get_string(1)), "length": int(m.get_string(2))}
	if out.is_empty():
		m = RegEx.create_from_string("(\\d+)\\s*ft\\s*wide(?:,\\s*(\\d+)\\s*ft\\s*long)?\\s*(?:line|box)").search(t)
		if m:
			out = {"shape": "line", "width": int(m.get_string(1)), "length": int(m.get_string(2)) if m.get_string(2) != "" else rng}
	if out.is_empty():
		m = RegEx.create_from_string("(?:in a|a|straight)\\s*(?:straight )?line(?: up to (\\d+)\\s*ft)?").search(t)
		var m2 := RegEx.create_from_string("(\\d+)\\s*ft\\s*(?:long\\s*)?line").search(t)
		if m2:
			out = {"shape": "line", "width": 5, "length": int(m2.get_string(1))}
		elif m and "line" in t:
			out = {"shape": "line", "width": 5, "length": int(m.get_string(1)) if m.get_string(1) != "" else rng}
	if out.is_empty():
		m = RegEx.create_from_string("(\\d+)\\s*x\\s*(\\d+)\\s*(?:ft)?").search(t)
		if m:
			out = {"shape": "square", "size": maxi(int(m.get_string(1)), int(m.get_string(2)))}
	if out.is_empty():
		m = RegEx.create_from_string("(\\d+)\\s*ft\\s*cube").search(t)
		if m:
			out = {"shape": "square", "size": int(m.get_string(1))}
	if out.is_empty():
		m = RegEx.create_from_string("(\\d+)\\s*ft\\s*radius").search(t)
		if m:
			out = {"shape": "radius", "r": int(m.get_string(1)), "self": "around you" in t or "around yourself" in t}
	if out.is_empty():
		return {}
	if target_kind(ab) == "allies_in_area":
		out.who = "allies"
		return out
	out.who = "enemies" if RegEx.create_from_string("all (?:other )?enemies|every enemy|enemies (?:in|within|caught)").search(t) else "all"
	return out


## Squares inside the area, aimed at `aim` (a square's / radius's centre; a line's or cone's direction).
func area_cells(user: Dictionary, area: Dictionary, aim: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var m := c.state.map
	var n := BattleMap.size_cells(user.size)
	var from := Vector2(TableState.cell_of(user)) + Vector2.ONE * n * 0.5
	var to := Vector2(aim) + Vector2(0.5, 0.5)
	var dir := (to - from).normalized() if (to - from).length() > 0.01 else Vector2.RIGHT
	match str(area.get("shape", "")):
		"square":
			var k := maxi(1, int(area.size) / BattleMap.FEET)
			var x0 := aim.x - (k - 1) / 2
			var y0 := aim.y - (k - 1) / 2
			for x in range(x0, x0 + k):
				for y in range(y0, y0 + k):
					out.append(Vector2i(x, y))
		"radius":
			var r := float(int(area.r)) / BattleMap.FEET
			var ctr := from if bool(area.get("self", false)) else to
			var ri := ceili(r) + n
			for x in range(int(ctr.x) - ri, int(ctr.x) + ri + 1):
				for y in range(int(ctr.y) - ri, int(ctr.y) + ri + 1):
					if (Vector2(x, y) + Vector2(0.5, 0.5)).distance_to(ctr) <= r + 0.5 * (n if bool(area.get("self", false)) else 1):
						out.append(Vector2i(x, y))
		"line", "cone":
			var ln := float(int(area.length)) / BattleMap.FEET
			var half_w := maxf(0.5, float(int(area.get("width", 5))) / BattleMap.FEET * 0.5)
			var half_a := deg_to_rad(float(int(area.get("angle", 90))) * 0.5)
			var ri := ceili(ln) + n + 1
			for x in range(int(from.x) - ri, int(from.x) + ri + 1):
				for y in range(int(from.y) - ri, int(from.y) + ri + 1):
					var v := Vector2(x, y) + Vector2(0.5, 0.5) - from
					var along := v.dot(dir)
					if along <= 0.0 or along > ln + 0.01:
						continue
					if str(area.shape) == "line":
						if absf(v.cross(dir)) <= half_w + 0.01:
							out.append(Vector2i(x, y))
					elif absf(v.angle_to(dir)) <= half_a + 0.01:
						out.append(Vector2i(x, y))
	return out.filter(func(cc): return m.in_bounds(cc))


## Spec "point": the template is put on a point that has to be within range (cones, lines and the like
## only use the click as a direction).
func aim_ok(user: Dictionary, ab: Dictionary, w: Dictionary, aim: Vector2i) -> bool:
	return not spec(ab).get("point", false) or c.distance_ft(user, {"cell": [aim.x, aim.y], "size": "Medium"}) <= range_for(user, ab, w)


## The point for a template when only its targets are known (the AI's pick, a copied Spell): on
## whichever of them it catches the most from.
func aim_for(user: Dictionary, ab: Dictionary, targets: Array) -> Vector2i:
	var best := TableState.cell_of(targets[0])
	var most := 0
	for o in targets:
		var hits := area_hits(user, ab, area_of(ab), TableState.cell_of(o)).filter(func(h): return targets.has(h)).size()
		if hits > most:
			most = hits
			best = TableState.cell_of(o)
	return best


## Tokens inside the area that the ability may affect (not the user, but "allies" areas do count them; "enemies" areas skip allies;
## hidden creatures in it are hit too: an area doesn't target).
func area_hits(user: Dictionary, ab: Dictionary, area: Dictionary, aim: Vector2i) -> Array:
	var cells := area_cells(user, area, aim)
	var out := []
	for o in c.state.tokens:
		# ruling 2026-12-03: an area covers squares, it doesn't target, so hidden creatures in it are hit
		if (int(o.id) == int(user.id) and str(area.get("who", "all")) != "allies") or not c.alive(o):
			continue
		if str(area.get("who", "all")) == "enemies" and not Combat.hostile(user, o):
			continue
		if str(area.get("who", "all")) == "allies" and (Combat.hostile(user, o) or o.get("untargetable", false)):
			continue
		# height (2026-12-03): a cone or line reaches as far up / down as it is long, from the user;
		# a placed area or radius reaches its own size above the ground (around you: from you)
		var reach := int(area.get("length", area.get("size", area.get("r", 0))))
		var base := c.z_of(user) if str(area.get("shape", "")) in ["cone", "line"] or bool(area.get("self", false)) else 0
		if reach > 0 and absi(c.z_of(o) - base) > reach:
			continue
		for oc in c.state.cells_of(o):
			if cells.has(oc):
				out.append(o)
				break
	return out


# ================================================================ effects

## Evaluate "11+power*2", "focus*x", "2d6+focus" for `user`. Returns {value, rolls}.
func eval_expr(expr: String, user: Dictionary, vars := {}) -> Dictionary:
	var p := c.profile(user)
	var s := expr.to_lower().replace(" ", "")
	# "light" / "heavy" = the user's basic Light / Heavy damage roll
	var sick := c.sick_less(user)     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Sickened, see Combat.sick_less
	for kind in ["light", "heavy"]:
		var kre := RegEx.create_from_string("\\b%s\\b" % kind)
		if kre.search(s):
			var de := str(p.get(kind, {}).get("dmg", "0")).to_lower().replace(" ", "")
			if sick > 0 and "+" in de:
				de += "-%d" % (2 if kind == "heavy" else 1)      # the basic roll's Power (Heavy: 2 x Power)
			s = kre.sub(s, "(%s)" % (de if de != "" else "0"), true)
	var rolls := []
	var dre := RegEx.create_from_string("(\\d+)d(\\d+)")
	var m := dre.search(s)
	while m:
		var r := c.dice.roll(int(m.get_string(1)), int(m.get_string(2)))
		rolls.append_array(r.rolls)
		s = s.substr(0, m.get_start()) + str(r.total) + s.substr(m.get_end())
		m = dre.search(s)
	sick = sick if not rolls.is_empty() else 0     # only a formula with dice is a roll
	var names := {"power": int(p.power) - sick, "focus": int(p.focus) - sick, "agility": int(p.agility) - sick,
		"toughness": int(p.toughness) - sick, "speed": c.speed_of(user), "x": int(vars.get("x", 0)),
		"armor": int((c.characters.get(int(user.id)) as Character).armor_guard) if c.characters.get(int(user.id)) != null else 0,
		"damage": int(vars.get("damage", 0)), "hp": int(user.get("hp", 0)), "max_hp": int(user.get("max_hp", 0))}
	var chu: Character = c.characters.get(int(user.id))
	names["armor_block"] = int(chu.armor_block) if chu != null else 0   # the armour's Block value
	# target-dependent and running values from apply_effects / the table: t_missing, t_temp, hp0, last_dmg...
	for k in vars:
		if not names.has(k) and (vars[k] is int or vars[k] is float):
			names[k] = int(vars[k])
	for n in names:
		s = RegEx.create_from_string("\\b%s\\b" % n).sub(s, str(names[n]), true)
	var e := Expression.new()
	if e.parse(s) != OK:
		return {"value": 0, "rolls": rolls}
	var v = e.execute()
	return {"value": int(floor(float(v))) if v != null else 0, "rolls": rolls}


func _until(code: String, user: Dictionary, target: Dictionary) -> Dictionary:
	match code:
		"caster_start":
			return c.until_start_of(int(user.id))
		"target_end_next":
			return c.until_end_of_next(int(target.id))
		"caster_end_next":   # "until the end of your next turn"
			return c.until_end_of_next(int(user.id))
		"target_start":      # "until the start of their next turn"
			return c.until_start_of(int(target.id))
		"target_end_this":   # "until the end of their turn" (reactions during their turn)
			return c.until_end_of_this(int(target.id))
		"this_turn":
			return c.until_end_of_this(int(user.id))
		"target_start_6":    # "for 1 minute (6 rounds)"
			var u6 := c.until_start_of(int(target.id))
			u6.count = 6
			return u6
		"caster_start_3":    # "lasts for 3 rounds"
			var u3 := c.until_start_of(int(user.id))
			u3.count = 3
			return u3
	return {}


## Apply a list of effects from `user` onto `target`. vars: {x, damage}.
## Flesheater (Jiangshi): "When using Consume Enemy, you may consider that your food for the day and
## regain mana equal to a normal ration" (a ration = 2 mana, rules/rest.gd). A vampire eats it too,
## but the Curse of Vampirism says "You no longer regenerate mana from eating": no ration mana
## (Consume Enemy's own 1 mana is the ability's effect, taken from a creature, so it stays).
const RATION_MANA := 2


func flesheater(user: Dictionary) -> Array[String]:
	if c.is_vampire(user):
		return ["   Flesheater: the body counts as today's food, but a vampire regains no mana from eating."] as Array[String]
	var mx := int(c.profile(user).max_mana)
	user.mana = clampi(int(user.get("mana", mx)) + RATION_MANA, 0, maxi(0, mx))
	return ["   Flesheater: the body counts as today's food: +%d mana (%d / %d). No more mana from food until a rest." % [RATION_MANA, int(user.mana), mx]] as Array[String]


func apply_effects(user: Dictionary, target: Dictionary, effects: Array, vars_in := {}) -> Array[String]:
	var lines: Array[String] = []
	var vars := vars_in.duplicate()
	vars.t_missing = maxi(0, int(target.get("max_hp", 0)) - int(target.get("hp", 0)))
	vars.t_temp = int(target.get("temp_hp", 0))
	if not vars.has("hp0"):
		vars.hp0 = int(user.get("hp", 0))
	for cn in c.conds(target):        # c_sanctify, c_burning ...: a condition's value on the target
		vars["c_" + str(cn)] = c.cond_value(target, str(cn))
	for ef in effects:
		if ef.has("if_cond") and not c.has_cond(target, str(ef.if_cond)):
			continue      # only if the target has this condition (Bestial Command + Independent Action)
		if ef.has("if_bt") and not c.has_breakthrough(user, str(ef.if_bt)):
			continue      # only if the user took this breakthrough (homebrew Paralytic Venom)
		if ef.has("unless_target") and (c.flag(target, str(ef.unless_target)) or c.has_cond(target, str(ef.unless_target))):
			continue      # not if the target is already e.g. prone (homebrew Slapstick / Topsy-Turvy variants)
		if ef.get("if_combo", false) and not bool(user.get("combo_now", false)):
			continue      # Combo: only when used directly after another ability (homebrew Slapstick)
		if ef.has("once_round"):
			var okey := "once_" + str(ef.once_round)
			var rnd := int(c.state.combat.get("round", 0))
			if int(user.get(okey, -1)) == rnd:
				continue  # once per round (homebrew Pratfall Flip's heal)
			user[okey] = rnd
		if ef.has("save_or"):
			# the target saves vs the user's Potency or takes these effects (homebrew Topsy-Turvy, Final Curtain)
			var sv := c.save_roll(target, c.potency_of(user))
			lines.append(str(sv.text))
			if not sv.success:
				lines.append_array(apply_effects(user, target, ef.save_or, vars))
			continue
		if ef.has("hp_cost_div"):
			# pay HP = max HP / N; this can down you (homebrew Final Curtain)
			var cost := int(user.get("max_hp", 0)) / int(ef.hp_cost_div)
			lines.append("   %s pays %d HP." % [user.name, cost])
			lines.append_array(c.apply_damage(user, cost, true))
		if ef.get("on_user", false) and int(target.id) != int(user.id):
			var e1: Dictionary = ef.duplicate()
			e1.erase("on_user")
			e1.erase("if_cond")
			lines.append_array(apply_effects(user, user, [e1], vars))
			continue
		if ef.has("elev_drop"):
			# Weight of the World (gravity): 40 ft lower; reaching the ground slams it down (fall damage, prone)
			var el := int(target.get("elev", 0))
			if el > 0:
				var drop := mini(el, int(ef.elev_drop))
				target.elev = el - drop
				lines.append("   %s is dragged down %d ft." % [target.name, drop])
				if int(target.elev) <= 0:
					c.ground(target)
					lines.append_array(c.fall_damage(target, int(ef.elev_drop)))
					lines.append_array(c.add_condition(target, "prone"))
			else:
				lines.append("   %s is already on the ground." % target.name)
		if ef.get("plummet", false):
			# Downburst: "immediately plummets to the ground and takes falling damage. This falling
			# damage cannot be negated through the use of abilities that would normally negate it."
			var fall := maxi(0, c.z_of(target))
			if fall > 0:
				c.ground(target)
				lines.append("   %s plummets %d ft to the ground." % [target.name, fall])
				lines.append_array(c.fall_damage(target, fall, false, true))
		if ef.has("act_now") and c.active():
			# the target acts now, out of turn, with these AP (Bestial Command, Shock & Awe...)
			var apn := int(c.max_ap_now(target)) if str(ef.act_now) == "max" else int(eval_expr(str(ef.act_now), user, vars).value)
			if int(target.id) == int(user.id):
				target.ap = int(target.get("ap", 0)) + apn
				lines.append("   %s gains %d AP to spend now." % [target.name, apn])
			else:
				lines.append_array(c.queue_act(target, apn, {}, str(vars.get("ab_name", "ability"))))
		if ef.has("grant_move") and c.active():
			# the target moves now (Order: Retreat, Reposition, Anvil Tactics, Feigned Retreat...)
			var gm: Dictionary = ef.grant_move
			var mv := {"feet": int(eval_expr(str(gm.get("feet", "speed")), target, vars).value), "sidestep": bool(gm.get("sidestep", false))}
			if gm.get("toward", false):
				mv.toward = int(user.id)
			if gm.has("then"):
				mv.then = str(gm.then)
				mv.by = int(user.id)
			lines.append_array(c.queue_act(target, 0, mv, str(vars.get("ab_name", "ability"))))
		if ef.has("max_hp_add"):
			# Blood Elixir: current and maximum HP change together
			var mh := int(eval_expr(str(ef.max_hp_add), user, vars).value)
			target.max_hp = maxi(1, int(target.get("max_hp", 1)) + mh)
			target.hp = mini(int(target.max_hp), int(target.get("hp", 0)) + mh)
			lines.append("   %s: max HP %+d (%d / %d)." % [target.name, mh, int(target.hp), int(target.max_hp)])
		if ef.get("flying", false):
			target.flying = true
			lines.append("   %s can fly." % target.name)
		if ef.has("random_teleport"):
			# Displacement Potion: 40 ft in a random direction (1d8: 1 north, clockwise); blocked = wasted
			var dirs := [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]
			var d8 := int(c.dice.roll(1, 8).total)
			var to: Vector2i = TableState.cell_of(target) + dirs[d8 - 1] * (int(ef.random_teleport) / BattleMap.FEET)
			if c.state.map.in_bounds(to) and c.state.map.fits(to, BattleMap.size_cells(target.size)) and c.state.token_at(to).is_empty():
				target.cell = [to.x, to.y]
				lines.append("   %s teleports 40 ft (d8: %d)." % [target.name, d8])
			else:
				lines.append("   %s's teleport fails (d8: %d, blocked) — the potion is wasted." % [target.name, d8])
		if ef.has("elev"):
			# Spirit Jump: straight up (you and your mount); lands at the end of the turn
			target.elev = int(ef.elev)
			var mt := c.state.mount_of(target)
			if not mt.is_empty():
				mt.elev = int(ef.elev)
			lines.append("   %s leaps %d ft into the air." % [target.name, int(ef.elev)])
		if ef.get("airheart", false):
			target.elev = maxi(0, int(target.get("elev", 0)) - 25)     # Airheart Gravity Turn
			if target.has("staff"):
				target.staff.last_dir = [0, 0]       # free to turn
			lines.append("   %s drops 25 ft and turns." % target.name)
		if ef.get("jump_back", false) and target.has("prev_cell"):
			var pc_ := Vector2i(int(target.prev_cell[0]), int(target.prev_cell[1]))
			if c.state.can_place(int(target.id), pc_, BattleMap.size_cells(target.size)):
				target.cell = [pc_.x, pc_.y]
				lines.append("   %s jumps back to where they were." % target.name)
		if ef.has("kill_if"):
			# Weight of the World: grunts and summons die outright
			if c.profile(target).rank == "grunt" or target.has("summoned_by"):
				target.hp = mini(0, int(target.get("hp", 0)))
				target.dead = true
				lines.append("   [color=#9c2a1c][b]%s is crushed.[/b][/color]" % target.name)
				continue
		if ef.get("prevent_injury", false):
			lines.append_array(c.prevent_injury(target))
		if ef.has("cond_stack"):
			var cur := c.cond_value(target, str(ef.cond_stack))
			lines.append_array(c.add_condition(target, str(ef.cond_stack), cur + 1, {}, int(user.id)))
		if ef.has("pull_center") and vars.has("center"):
			var ctr: Vector2i = vars.center
			lines.append_array(_pull({"id": -1, "name": "the centre", "cell": [ctr.x, ctr.y], "size": "Medium"}, target, int(ef.pull_center)))
		if ef.get("rescue", false):
			if user.has("rescuing"):
				var ra := c.state.token(int(user.rescuing))
				user.erase("rescuing")
				if not ra.is_empty():
					c.remove_condition(ra, "rescued")
					lines.append("   %s sets %s down." % [user.name, ra.name])
			elif int(target.id) != int(user.id):
				user.rescuing = int(target.id)
				lines.append_array(c.add_condition(target, "rescued", 0, {}, int(user.id)))
				lines.append("   %s pulls %s up onto the mount." % [user.name, target.name])
		if ef.get("end_concentration", false):
			# Distracting Swarm: its Concentration effects end
			for e2 in (target.get("effects", []) as Array).duplicate():
				if str(e2.get("kind", "")) == "concentration":
					(target.effects as Array).erase(e2)
					lines.append("   %s loses %s." % [target.name, e2.get("name", "concentration")])
		if ef.get("convert", false):
			# Vampiric Domination: it serves you now
			target.side = str(user.side)
			target.summoned_by = int(user.id)
			lines.append("   %s now serves %s." % [target.name, user.name])
		if ef.has("raise_dead"):
			# Corpse Domination / Puppetry: the fallen rise on your side
			target.erase("dead")
			target.erase("downed")
			target.erase("prone")
			target.conditions = {}
			target.side = str(user.side)
			target.summoned_by = int(user.id)
			target.summon_kw = (vars.get("src_kw", []) as Array).has("Summon")
			target.hp = maxi(1, int(target.get("max_hp", 2)) / 2) if str(ef.raise_dead) == "half" else 1
			if str(ef.raise_dead) == "puppet":
				c.add_condition(target, "puppet_corpse", 0, {}, int(user.id))
			if c.active() and not (c.state.combat.order as Array).has(int(target.id)):
				lines.append_array(c.add_to_order(target, 0))
			lines.append("   %s rises under %s's command (%d HP)." % [target.name, user.name, int(target.hp)])
		if ef.get("call_toward", false):
			# Faerie Eyes: Calling — it walks its speed toward you (if your Focus is higher; grunts always)
			if c.profile(target).rank == "grunt" or int(c.profile(user).focus) > int(c.profile(target).focus):
				lines.append_array(_pull(user, target, c.speed_of(target)))
			else:
				lines.append("   %s resists the call." % target.name)
		if ef.has("reveal_area"):
			for o in c.state.tokens:
				if c.has_cond(o, "hiding") and Combat.hostile(o, user) and c.distance_ft(target, o) <= int(ef.reveal_area) and c.cover_between(user, o) != "full":
					lines.append_array(c.reveal(o, "found by %s" % user.name))
		if ef.has("astra"):
			c.state.combat.astra = int(c.state.combat.get("astra", 0)) + int(ef.astra)
			lines.append("   The astra level rises to %d (Astra Poisoning rules)." % int(c.state.combat.astra))
		if ef.has("mark_self"):
			# Vital Flurry: the user remembers this target
			lines.append_array(c.add_condition(user, str(ef.mark_self), int(target.id), {}, int(user.id), true))
		if ef.has("cond_add"):
			# a stacking modifier (Focused Gaze: -1 Agility each time)
			var add := int(eval_expr(str(ef.get("value", "1")), user, vars).value)
			lines.append_array(c.add_condition(target, str(ef.cond_add), c.cond_value(target, str(ef.cond_add)) + add, {}, int(user.id)))
		if ef.get("share_armor", false):
			lines.append_array(c.add_condition(target, "armor_shared", 0, c.until_end_of_next(int(target.id)), int(user.id)))
		if ef.get("rewind_pos", false) and user.has("turn_start_cell"):
			var rc := Vector2i(int(user.turn_start_cell[0]), int(user.turn_start_cell[1]))
			if c.state.can_place(int(user.id), rc, BattleMap.size_cells(user.size)):
				user.cell = [rc.x, rc.y]
				lines.append("   %s snaps back to where they started their last turn." % user.name)
		if ef.get("delay_conds", false):
			# Delay Time: negative effects with a duration trigger a turn later
			for n in c.harmful_conds(target):
				var u: Dictionary = c.conds(target)[n].get("until", {})
				if not u.is_empty() and not c.conds(target)[n].get("delayed", false):
					u.count = int(u.get("count", 1)) + 1
					c.conds(target)[n].delayed = true
			lines.append("   %s's afflictions are delayed a turn." % target.name)
		if ef.get("assess", false):
			lines.append_array(c.add_condition(target, "assessed", 0, {}, int(user.id)))
			var pr := c.profile(target)
			lines.append("   %s: %d%% HP, %d / %d RP%s." % [target.name, int(100.0 * int(target.get("hp", 0)) / maxf(1.0, int(target.get("max_hp", 1)))),
				c.rp_now(target), int(pr.max_rp), ("; mana %d%%" % int(100.0 * int(target.get("mana", 0)) / maxf(1.0, int(pr.max_mana)))) if int(pr.max_mana) > 0 else ""])
		if ef.get("weak_info", false):
			var ti := c._monster_type_info(target)
			lines.append("   %s's damage types: %s." % [target.name, str(ti.get("mods", {})) if not (ti.get("mods", {}) as Dictionary).is_empty() else "nothing special"])
		if ef.has("save_bonus_next"):
			lines.append_array(c.add_condition(target, "save_bonus_next", int(eval_expr(str(ef.save_bonus_next), user, vars).value), {}, int(user.id)))
		if ef.has("foretell"):
			# Foretell: roll a d20 and keep it to replace a d20 roll later (one at a time)
			target.foretell = c.dice.d20()
			if c.active():
				target.foretell_turns = 2 if c.is_current(target) else 1
			lines.append("   %s foretells a [b]%d[/b] (can replace a d20 roll by them or an ally)." % [target.name, int(target.foretell)])
		if ef.has("initiative"):
			lines.append_array(c.change_initiative(target, int(eval_expr(str(ef.initiative), user, vars).value)))
		if ef.has("temp_hp_set"):
			target.temp_hp = int(eval_expr(str(ef.temp_hp_set), user, vars).value)
		if ef.has("temp_hp_add"):
			var ta := int(eval_expr(str(ef.temp_hp_add), user, vars).value)
			target.temp_hp = int(target.get("temp_hp", 0)) + ta
			lines.append("   %s gains %d more temporary HP (%d)." % [target.name, ta, int(target.temp_hp)])
		if ef.has("heal"):
			var v := eval_expr(str(ef.heal), user, vars)
			var hv := int(v.value)
			if c.has_flag(user, "crimson") and int(user.get("hp", 0)) * 2 <= int(user.get("max_hp", 0)):
				hv = int(hv * 1.5)       # Crimson Enmity: at half HP or less, heals x1.5
			lines.append_array(c.heal(target, hv))
		if ef.has("temp_hp"):
			var v := eval_expr(str(ef.temp_hp), user, vars)
			# temporary HP doesn't stack: the higher number counts
			target.temp_hp = maxi(int(target.get("temp_hp", 0)), int(v.value))
			lines.append("   %s has %d temporary HP." % [target.name, int(target.temp_hp)])
		if str(ef.get("cond", "")) == "scorpion_venom" and c.has_cond(target, "scorpion_venom"):
			# homebrew Venom Stinger: "Scorpion Venom does not stack" (the first one keeps its timing)
			lines.append("   %s is already poisoned with Scorpion Venom (it doesn't stack)." % target.name)
		elif ef.has("cond") and c.has_cond(target, str(ef.cond)) 				and absi(int(eval_expr(str(ef.get("value", "0")), user, vars).value)) < absi(c.cond_value(target, str(ef.cond))):
			# "Any effects with the same name do not stack, only apply the highest value": a weaker
			# one changes nothing (ruling 2026-12-03: the stronger one keeps its duration)
			lines.append("   %s already has a stronger %s (only the highest counts)." % [target.name, Combat.cond_label(str(ef.cond), c.cond_value(target, str(ef.cond)))])
		elif ef.has("cond"):
			var val := int(eval_expr(str(ef.get("value", "0")), user, vars).value)
			var und := _until(str(ef.get("until", "")), user, target)
			if vars.get("persistent", false) and not und.is_empty():
				und.count = int(und.get("count", 1)) + 1      # Persistent Spell: lasts 1 turn longer
			lines.append_array(c.add_condition(target, str(ef.cond), val, und, int(user.id)))
			if ef.has("mark") and c.conds(target).has(str(ef.cond)):
				c.conds(target)[str(ef.cond)][str(ef.mark)] = true      # Sand Ambush: hidden "this way"
			if str(ef.cond) == "scorpion_venom" and c.conds(target).has("scorpion_venom") and c.current_id() == int(target.id):
				# "at the end of its next turn": stung during its own turn, so not the end of this one
				c.conds(target).scorpion_venom.skip_end = true
			if c.has_flag(user, "resistant_venom") and str(ef.cond) in ["toxic", "poisoned", "wyvern_poison"] and c.conds(target).has(str(ef.cond)):
				c.conds(target)[str(ef.cond)].persist = 1       # Resistant Venom: Persist 1
			if vars.has("src_kw") and c.conds(target).has(str(ef.cond)):
				c.conds(target)[str(ef.cond)].kw = vars.src_kw      # what made it (Dispel Magic, Genjutsu Kai)
		if ef.has("dispel"):
			lines.append_array(c.dispel(target, str(ef.dispel)))
			if str(ef.dispel) == "magic":
				lines.append_array(c.dispel_zones_at(target, int(ef.get("radius", 0))))
		if ef.has("dispel_all"):
			# Entropic Magic Pulse: every temporary magic effect within range
			for o in c.state.tokens:
				if c.distance_ft(target, o) <= int(ef.dispel_all):
					lines.append_array(c.dispel(o))
					if int(o.id) != int(user.id) and ef.get("lock_artifice", false):
						c.add_condition(o, "no_artifice", 0, c.until_end_of_next(int(user.id)), int(user.id))
			lines.append_array(c.dispel_zones_at(target, int(ef.dispel_all)))
		if ef.has("remove"):
			for n in (ef.remove if ef.remove is Array else [ef.remove]):
				if c.has_cond(target, str(n)):
					c.remove_condition(target, str(n))
					lines.append("   %s: %s removed." % [target.name, str(n).capitalize()])
		if ef.has("mana") and bool(vars.get("from_item", false)) and c.is_vampire(target) and int(eval_expr(str(ef.mana), user, vars).value) > 0:
			lines.append("   %s regains no mana from it (a vampire's cracked spirit core: no mana from potions)." % target.name)
		elif ef.has("mana"):
			var mx := int(c.profile(target).max_mana)
			var v := int(eval_expr(str(ef.mana), user, vars).value)
			target.mana = clampi(int(target.get("mana", mx)) + v, 0, maxi(0, mx))
			lines.append("   %s regains %d mana (%d / %d)." % [target.name, v, int(target.mana), mx])
		if ef.get("prone", false):
			lines.append_array(c.add_condition(target, "prone"))
		if ef.has("ap"):
			# Haste and the like: AP to spend now (this turn)
			var apv := int(eval_expr(str(ef.ap), user, vars).value)
			target.ap = int(target.get("ap", 0)) + apv
			lines.append("   %s gains %d AP (now %d)." % [target.name, apv, int(target.ap)])
		if ef.has("next_damage"):
			lines.append_array(c.add_condition(target, "next_damage", int(eval_expr(str(ef.next_damage), user, vars).value)))
		if ef.has("heal_self"):
			var hs := eval_expr(str(ef.heal_self), user, vars)
			lines.append_array(c.heal(user, maxi(int(ef.get("min", 0)), int(hs.value))))
		if ef.get("grunt_ko", false) and c.profile(target).rank == "grunt":
			target.hp = mini(0, int(target.get("hp", 0)))
			target.dead = true
			target.prone = true
			lines.append("   [color=#9c2a1c][b]%s drops to 0 HP, unconscious.[/b][/color]" % target.name)
		if ef.has("dmg"):
			# direct damage: "light" / "heavy" = the user's basic damage, or an expression ("2d6+focus")
			var what := str(ef.dmg)
			var expr := str(c.profile(user).get(what, {}).get("dmg", "")) if what in ["light", "heavy"] else what
			var r := eval_expr(expr, user, vars)
			lines.append("   %s takes %s damage %s = %d." % [target.name, what, str(r.rolls), int(r.value)])
			var dv := int(r.value)
			var dtp := str(ef.get("type", vars.get("dtype", "")))
			if not bool(ef.get("true", false)) and dtp != "":
				var tm := c.type_mult(target, dtp)
				if tm != 1.0:
					dv = int(floor(dv * tm))
					lines.append("   (%s damage x%s against %s)" % [dtp.capitalize(), str(tm), target.name])
			if dtp != "" and c.type_dr(target, dtp) > 0:
				dv = maxi(0, dv - c.type_dr(target, dtp))
				lines.append("   (%s resists %d)" % [target.name, c.type_dr(target, dtp)])
			vars.last_dmg = dv      # e.g. Dark Barrier: temporary HP = double the damage taken
			lines.append_array(c.apply_damage(target, dv, bool(ef.get("true", false)) or bool(vars.get("true_dmg", false))))
		if ef.has("push") and not (ef.get("resist", false) and vars.get("push_resisted", false)) \
				and not (ef.get("not_bigger", false) and BattleMap.size_cells(target.size) > BattleMap.size_cells(user.size)):
			lines.append_array(_knockback(user, target, int(ef.push)))
		if ef.has("step_away"):
			# the user springs straight away from the target, Sidestep (homebrew Slapstick, Pratfall Flip)
			var ft := int(ef.step_away)
			if ef.has("bigger") and BattleMap.size_cells(target.size) > BattleMap.size_cells(user.size):
				ft = int(ef.bigger)
			lines.append_array(_step_away(user, target, ft))
		if ef.has("pull"):
			lines.append_array(_pull(user, target, int(ef.pull)))
		if ef.get("swap", false) and int(target.id) != int(user.id):
			# swap places (Swap, Tag Rotation, Castling...): only if each fits in the other's square
			var uc := TableState.cell_of(user)
			var tc := TableState.cell_of(target)
			if BattleMap.size_cells(user.size) == BattleMap.size_cells(target.size):
				user.cell = [tc.x, tc.y]
				target.cell = [uc.x, uc.y]
				lines.append("   %s and %s swap places." % [user.name, target.name])
		if ef.get("bring", false) and int(target.id) != int(user.id):
			# teleport the target to an empty square next to the user (Rescue, Leashing)
			var nc := c.state.free_cell_near(TableState.cell_of(user), BattleMap.size_cells(target.size))
			target.cell = [nc.x, nc.y]
			lines.append("   %s appears next to %s." % [target.name, user.name])
		if ef.has("ki_sense"):
			lines.append_array(_ki_sense(user, int(ef.ki_sense)))
		if ef.has("actor_lose"):
			# Call to Grace: a stack goes from the attacker being answered (Sanctify: "reduced by 1")
			var foe := c.state.token(int(vars.get("actor", -1)))
			if c.has_cond(foe, str(ef.actor_lose)):
				var left := c.cond_value(foe, str(ef.actor_lose)) - 1
				if left <= 0:
					c.remove_condition(foe, str(ef.actor_lose))
				else:
					c.conds(foe)[str(ef.actor_lose)].value = left
				lines.append("   %s: %s." % [foe.name, Combat.cond_label(str(ef.actor_lose), maxi(0, left))])
		if ef.has("reveal"):
			# Revealing Light / Tremorsense: hidden enemies within range are found
			var rr := int(eval_expr(str(ef.reveal), user, vars).value)
			var found := 0
			for o in c.state.tokens:
				if c.is_hidden_from(o, user) and c.distance_ft(user, o) <= rr and not c.has_cond(o, "presence_concealment"):
					lines.append_array(c.reveal(o, "found by %s" % user.name))
					found += 1
			if found == 0:
				lines.append("   No hidden enemies within %d ft." % rr)
		if ef.get("defend", false):
			target.defend = true
			lines.append("   %s's next Dodge or Block costs 0 RP." % target.name)
		if ef.get("break_grapple", false) and target.has("grappled_by"):
			var g := c.state.token(int(target.grappled_by))
			if g.is_empty():
				target.erase("grappled_by")
			else:
				lines.append_array(c.release_grapple(g, "%s slipped free" % target.name))
		if ef.has("rp"):
			var rpv := int(eval_expr(str(ef.rp), user, vars).value)
			target.rp = clampi(int(target.get("rp", 0)) + rpv, 0, int(c.profile(target).max_rp))
			lines.append("   %s gains %d RP (now %d)." % [target.name, rpv, int(target.rp)])
		if ef.get("kill", false):
			target.hp = mini(0, int(target.get("hp", 0)))
			target.dead = true
			target.prone = true
			lines.append("   [color=#9c2a1c][b]%s is killed.[/b][/color]" % target.name)
		if ef.has("drain_mana"):
			if int(target.get("mana", 0)) > 0:
				target.mana = int(target.mana) - 1
				var mx2 := int(c.profile(user).max_mana)
				user.mana = mini(mx2, int(user.get("mana", 0)) + 1)
				lines.append("   %s drains 1 mana from %s." % [user.name, target.name])
			else:
				var r := c.dice.roll_expr(str(c.profile(user).light.dmg))
				lines.append("   %s has no mana: an extra Light damage %s = %d." % [target.name, str(r.rolls), r.total])
				lines.append_array(c.apply_damage(target, int(r.total)))
		if ef.has("mana_discount"):
			target.mana_discount = int(ef.mana_discount)
			lines.append("   %s's next non-healing ability costs %d less mana." % [target.name, int(ef.mana_discount)])
		if ef.get("reset_circuits", false):
			target.erase("circuit_used")
			lines.append("   %s's Circuits are reset." % target.name)
	return lines


## `who` moves up to `feet` straight away from `from_t`, square by square (a Sidestep: no
## opportunity attacks, no fall damage when blocked).
func _step_away(who: Dictionary, from_t: Dictionary, feet: int) -> Array[String]:
	var ac := Vector2(TableState.cell_of(from_t)) + Vector2.ONE * BattleMap.size_cells(from_t.size) * 0.5
	var dc := Vector2(TableState.cell_of(who)) + Vector2.ONE * BattleMap.size_cells(who.size) * 0.5
	var dir := dc - ac
	var step := Vector2i(signi(roundi(dir.x * 10)), signi(roundi(dir.y * 10)))
	if absf(dir.x) > absf(dir.y) * 2.0:
		step.y = 0
	elif absf(dir.y) > absf(dir.x) * 2.0:
		step.x = 0
	var moved := 0
	for i in feet / BattleMap.FEET:
		var nxt := TableState.cell_of(who) + step
		if step == Vector2i.ZERO or not c.forced_step_ok(who, nxt):
			break
		who.cell = [nxt.x, nxt.y]
		moved += BattleMap.FEET
	return ["   %s springs back %d ft (Sidestep)." % [who.name, moved]] as Array[String]


## Knockback straight away from `user`, square by square; stops at walls and creatures.
## Pull the target up to `feet` toward the user, stopping next to it (no opportunity attacks).
func _pull(user: Dictionary, target: Dictionary, feet: int) -> Array[String]:
	var moved := 0
	var from := TableState.cell_of(target)
	for i in feet / BattleMap.FEET:
		if c.distance_ft(user, target, null, true) <= 5:
			break
		var a := TableState.cell_of(target)
		var b := TableState.cell_of(user)
		var step := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
		var nxt := a + step
		if not c.forced_step_ok(target, nxt):
			break
		target.cell = [nxt.x, nxt.y]
		moved += BattleMap.FEET
	var lines: Array[String] = ["   %s is pulled %d ft toward %s." % [target.name, moved, user.name]]
	lines.append_array(c.forced_moved(target, from, "pulled"))
	return lines


func _knockback(user: Dictionary, target: Dictionary, feet: int) -> Array[String]:
	var lines: Array[String] = []
	if c.has_flag(target, "dense_frame"):
		feet = maxi(0, feet - 5)      # Dense Frame: pushed 5 ft less
	var ac := Vector2(TableState.cell_of(user)) + Vector2.ONE * BattleMap.size_cells(user.size) * 0.5
	var dc := Vector2(TableState.cell_of(target)) + Vector2.ONE * BattleMap.size_cells(target.size) * 0.5
	var dir := dc - ac
	var step := Vector2i(signi(roundi(dir.x * 10)), signi(roundi(dir.y * 10)))
	if absf(dir.x) > absf(dir.y) * 2.0:
		step.y = 0
	elif absf(dir.y) > absf(dir.x) * 2.0:
		step.x = 0
	var moved := 0
	var from := TableState.cell_of(target)
	for i in feet / BattleMap.FEET:
		var nxt := TableState.cell_of(target) + step
		if not c.forced_step_ok(target, nxt):
			break
		target.cell = [nxt.x, nxt.y]
		moved += BattleMap.FEET
	lines.append("   %s is knocked back %d ft%s." % [target.name, moved, "" if moved == feet else " (blocked)"])
	if moved < feet:
		# rulebook: unable to move back the full distance = fall damage for the distance it couldn't move
		# (an impact, not a landing: Glide and Graceful Landing don't soften it)
		lines.append_array(c.fall_damage(target, feet - moved, false, true))
	lines.append_array(c.forced_moved(target, from, "knocked back"))
	return lines


## Start a lasting effect (song, concentration...). One of each kind at a time.
func start_effect(user: Dictionary, ab: Dictionary, vars := {}) -> Array[String]:
	var lines: Array[String] = []
	var sp := spec(ab)
	var ef: Dictionary = sp.get("effect", {}).duplicate(true)
	var kind := str(ef.get("kind", ""))
	if kind == "":
		for k in ONE_AT_A_TIME:
			if has_kw(ab, k):
				kind = k.to_lower()
	if kind == "" and not has_kw(ab, "Upkeep"):
		return lines
	var effects: Array = user.get("effects", [])
	var mash := bool(user.get("mashup_now", false)) and kind == "song"
	user.erase("mashup_now")
	# the lasting effect's own buffs on its user (Statue Form's +5 Guard...) end with it
	ef.self_conds = (sp.get("self", []) as Array).filter(func(e): return e.has("cond") and str(e.get("until", "")) == "").map(func(e): return str(e.cond))
	for old in effects.duplicate():
		if mash:
			break         # Mashup: past the song limit
		if kind != "" and str(old.kind) == kind:
			effects.erase(old)
			lines.append("   %s's %s ends (one %s at a time)." % [user.name, old.name, kind])
			var gone: Dictionary = old.duplicate()
			gone.self_conds = (old.get("self_conds", []) as Array).filter(func(n): return not (ef.self_conds as Array).has(n))
			lines.append_array(c.end_effect_conds(user, gone))
	ef.id = ab.id
	ef.name = ab.name
	ef.kind = kind
	ef.kw = (ab.get("keywords", []) as Array).duplicate()
	if str(ab.name).begins_with("True Divine Release I") and not str(ab.name).begins_with("True Divine Release II") and c.has_flag(user, "gods_blessing"):
		ef.upkeep = {}       # God's Blessing: no mana upkeep
	if not ef.has("upkeep") and has_kw(ab, "Upkeep"):
		ef.upkeep = parse_upkeep(str(ab.text))
	effects.append(ef)
	user.effects = effects
	var up := upkeep_text(ef)
	lines.append("   %s's %s is active%s." % [user.name, ab.name, (" (upkeep %s)" % up) if up != "" else ""])
	return lines


## "Upkeep: 1 AP, 2 Mana" / "Upkeep (1 Mana)" -> {ap, mana}
static func parse_upkeep(text: String) -> Dictionary:
	var out := {}
	var m := RegEx.create_from_string("(?i)upkeep[^.\\n]{0,4}?(\\d+)\\s*(ap|mana|rp)(?:\\s*,\\s*(\\d+)\\s*(ap|mana|rp))?").search(text)
	if m:
		out[m.get_string(2).to_lower()] = int(m.get_string(1))
		if m.get_string(3) != "":
			out[m.get_string(4).to_lower()] = int(m.get_string(3))
	return out


static func upkeep_text(ef: Dictionary) -> String:
	var parts := []
	var up: Dictionary = ef.get("upkeep", {})
	for k in ["ap", "mana", "rp"]:
		if int(up.get(k, 0)) > 0:
			parts.append("%d %s" % [int(up[k]), k.to_upper() if k != "mana" else "mana"])
	return ", ".join(parts)


## Effects of `t` that need upkeep paid at the start of its turn.
func upkeep_due(t: Dictionary) -> Array:
	return (t.get("effects", []) as Array).filter(func(e): return not (e.get("upkeep", {}) as Dictionary).is_empty())


func can_pay_upkeep(t: Dictionary, ef: Dictionary) -> bool:
	var up: Dictionary = ef.get("upkeep", {})
	return not c.flag(t, "downed") and int(t.get("ap", 0)) >= int(up.get("ap", 0)) \
		and int(t.get("mana", 0)) >= int(up.get("mana", 0)) and c.rp_now(t) >= int(up.get("rp", 0))


func pay_upkeep(t: Dictionary, ef: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if not can_pay_upkeep(t, ef):
		return drop_effect(t, ef)
	var up: Dictionary = ef.get("upkeep", {})
	t.ap = int(t.get("ap", 0)) - int(up.get("ap", 0))
	t.mana = int(t.get("mana", 0)) - int(up.get("mana", 0))
	t.rp = int(t.get("rp", 0)) - int(up.get("rp", 0))
	lines.append("[b]%s[/b] keeps %s going (upkeep %s)." % [t.name, ef.name, upkeep_text(ef)])
	if ef.has("upkeep_heal"):
		for o in c.state.tokens:
			if c.alive(o) and o.side == t.side and c.distance_ft(t, o) <= int(ef.get("radius", 30)):
				lines.append_array(c.heal(o, int(eval_expr(str(ef.upkeep_heal), t).value)))
	return lines


## Ki Sense: aware of every creature within `ft` without Presence Concealment (a rough direction, they
## stay hidden); until your next turn those get no Trick Attack or stealth bonus against you.
func _ki_sense(user: Dictionary, ft: int) -> Array[String]:
	var ids := []
	var lines: Array[String] = []
	for o in c.state.tokens:
		if int(o.id) == int(user.id) or not c.alive(o) or c.distance_ft(user, o) > ft or c.has_cond(o, "presence_concealment"):
			continue
		ids.append(int(o.id))
		if c.is_hidden_from(o, user) or (str(user.get("side", "")) == "party" and c.state.hidden_from_players(o)):
			# (no name: they aren't found, only felt)
			var d := Vector2(TableState.cell_of(o) - TableState.cell_of(user))
			var dir: String = "right here" if d.length() < 0.01 else ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"][posmod(roundi(d.angle() / (PI / 4.0)), 8)]
			lines.append("   %s senses someone unseen, roughly %d ft %s." % [user.name, ceili(c.distance_ft(user, o) / 10.0) * 10, dir])
	if lines.is_empty():
		lines.append("   %s senses no one hidden within %d ft." % [user.name, ft])
	lines.append_array(c.add_condition(user, "ki_sense", 0, c.until_start_of(int(user.id)), int(user.id)))
	if c.has_cond(user, "ki_sense"):
		c.conds(user).ki_sense.ids = ids
	return lines


func drop_effect(t: Dictionary, ef: Dictionary) -> Array[String]:
	var effects: Array = t.get("effects", [])
	effects.erase(ef)
	t.effects = effects
	var out: Array[String] = ["[b]%s[/b]'s %s ends." % [t.name, ef.name]]
	out.append_array(c.end_effect_conds(t, ef))
	if str(ef.get("id", "")) == "grapple":
		out.append_array(c.release_grapple(t, "let go"))
	return out


## Concentration ends when its owner is downed.
func on_downed(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for ef in (t.get("effects", []) as Array).duplicate():
		if str(ef.kind) == "concentration" or not (ef.get("upkeep", {}) as Dictionary).is_empty():
			lines.append_array(drop_effect(t, ef))
	return lines


# ================================================================ attacks from abilities

## Attack modifiers for Combat.roll_attack / attack_check from the ability's keywords and spec.
func attack_mods(user: Dictionary, ab: Dictionary, w: Dictionary) -> Dictionary:
	var sp := spec(ab)
	var atk: Dictionary = sp.get("attack", {})
	# a card lists every keyword its text mentions; "no_keywords" are the ones the attack doesn't start
	# with (denied by the text, or only gained on a condition: on_miss, charge, gains, pay_pierce, then)
	var no: Array = atk.get("no_keywords", [])
	var kw := func(k: String) -> bool: return has_kw(ab, k) and not no.has(k)
	var m := {"name": ab.name, "free": true, "prone_ok": has_kw(ab, "Prone"), "downed_ok": has_kw(ab, "Downed"),
		"sure_hit": kw.call("Sure Hit"), "full_pierce": kw.call("Full Pierce"),
		"half_pierce": has_kw(ab, "Half Pierce"), "lock_on": kw.call("Lock On"),
		"block_crush": kw.call("Block Crush"), "crushing": has_kw(ab, "Crushing"),
		"trick": kw.call("Trick Attack"), "artillery": has_kw(ab, "Artillery"), "ap_cost": int(ab.get("ap", 0)),
		"ability": str(ab.get("id", "")), "no_props": not uses_weapon(ab),
		"no_pinpoint": atk.get("no_pinpoint", false), "no_focus": atk.get("no_focus", false), "delayed": atk.get("delayed", false)}
	if atk.get("lock_on", false):
		m.lock_on = true
	if atk.has("expr"):
		# "heavy" / "light" stand for the user's basic damage ("heavy+heavy" = double Heavy damage)
		var ex := str(atk.expr)
		var pr := c.profile(user)
		var wp := weapon_for(user, ab, w)
		if int(ab.range_ft) == R_WEAPON_MELEE and wp.get("two_handed", false) and not wp.get("ranged", false):
			ex = ex.replace("heavy", str(pr.heavy_2h_dmg))      # a melee weapon swung in two hands (Full Power Swing)
		for kind in ["heavy", "light"]:
			ex = ex.replace(kind, str(pr.get(kind, {}).get("dmg", "0")))
		for stat in ["focus", "power"]:
			ex = ex.replace(stat, str(int(pr.get(stat, 0))))
		m.expr = ex
	if atk.get("max", false):
		m.max_dmg = true
	var dt := damage_type(ab, user)
	if dt != "":
		m.dtype = dt
	var rng := range_for(user, ab, w)
	if rng > 0:
		m.range_ft = rng
		m.ranged = not reach_melee(ab) and (rng > 5 or str(atk.get("weapon", "")) == "ranged")
	return m


## A melee strike with a longer reach (spec attack.melee): rulebook "any ability with a range bigger
## than 5ft ... [is] considered ranged ... unless that ability is made using a melee weapon". The homebrew
## Girtablilu's Venom Stinger is a tail strike (an unarmed attack) with "a range of 10 ft": still melee.
func reach_melee(ab: Dictionary) -> bool:
	return bool(spec(ab).get("attack", {}).get("melee", false))


## Divine Smite, Divine Judgement: "If your target's HP is lower than the max damage your attack would
## deal"; "only ... your base damage (Base weapon damage + the power)".
func hp_under_max(user: Dictionary, target: Dictionary, kind: String, w: Dictionary) -> bool:
	var base := Combat.base_attack_numbers(c.profile(user), kind, w)
	return int(target.get("hp", 0)) < Dice.max_expr(str(base.damage))


## Is the attack made with the wielded weapon (so its group properties count)?
func uses_weapon(ab: Dictionary) -> bool:
	return str(spec(ab).get("attack", {}).get("weapon", "")) != "none" and not ab.get("from_monster", false) \
		and not (Combat.WeaponGroups.table().abilities_without_weapon as Array).has(str(ab.get("id", "")))


## The group properties an attack ability gets from the weapon it would use.
func attack_props(user: Dictionary, ab: Dictionary, w: Dictionary) -> Dictionary:
	if spec(ab).get("attack", {}).is_empty() or not uses_weapon(ab):
		return {}
	return weapon_for(user, ab, w).get("props", {})


## Spells and ranged attacks provoke opportunity attacks unless Safe.
func provokes(ab: Dictionary, user: Dictionary, w: Dictionary) -> bool:
	if has_kw(ab, "Safe"):
		return false
	if has_kw(ab, "Spell"):
		return true
	var sp := spec(ab)
	if attack_props(user, ab, w).has("point_blank"):
		return false      # Shotgun: "can be fired in melee range without provoking"
	return not sp.get("attack", {}).is_empty() and range_for(user, ab, w) > 5 and not reach_melee(ab)


## The weapon an ability attack uses: "none" = no weapon (spells: basic damage, not two-handed).
func weapon_for(user: Dictionary, ab: Dictionary, w: Dictionary) -> Dictionary:
	var atk: Dictionary = spec(ab).get("attack", {})
	if str(atk.get("weapon", "")) == "none":
		return {"name": "", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}
	return _required_weapon(user, ab, w)


func _required_weapon(user: Dictionary, ab: Dictionary, selected: Dictionary) -> Dictionary:
	selected = Combat.Hands.ability_weapon(c, user, str(ab.get("id", "")), selected)
	var need := EquipmentRequirement.requirement(c.characters.get(int(user.id)), ab, Combat.Hands.held(c, user))
	if need == "" or EquipmentRequirement.worn_requirement(need):
		return selected
	return EquipmentRequirement.choose(c.profile(user).weapons, need, selected)


## Reaction abilities that could answer an attack on `def`: [{ab, user, kind, value_expr}].
## kinds: shield (blocks damage for this attack), barrier (absorbs until it breaks), auto_miss,
## per_x (shield per mana spent).
func reaction_options(def: Dictionary, ranged: bool) -> Array:
	var out := []
	for u in c.state.tokens:
		if not c.alive(u) or c.flag(u, "downed") or Combat.hostile(u, def):
			continue
		for ab in list_for(u):
			var rs: Dictionary = spec(ab).get("reaction", {})
			if rs.is_empty() or str(rs.get("trigger", "")) == "manual":
				continue
			if str(rs.get("trigger", "")) == "ranged" and not ranged:
				continue
			if rs.has("in_effect") and not (u.get("effects", []) as Array).any(func(e): return str(e.get("id", "")) == str(rs.in_effect)):
				continue      # e.g. Unmoving Mountain: only in Earth Stance
			var mine := int(u.id) == int(def.id)
			if str(rs.for) == "self" and not mine:
				continue
			if str(rs.for) == "ally" and mine and not has_kw(ab, "Aid") and str(ab.id) == "angel-s-embrace":
				continue   # "a creature other than you is attacked"
			var rr := maxi(int(ab.range_ft), 5)
			if rs.has("range"):
				rr = int(eval_expr(str(rs.range), u).value)     # e.g. Intercept: your movement speed
			if not mine and c.distance_ft(u, def) > rr:
				continue
			if rs.has("redirect") and mine:
				continue     # guards step in for someone else
			if str(ab.id) in ["shelter", "vip-protection", "intercept"] and not (u.get("vips", []) as Array).is_empty() and not (u.vips as Array).has(int(def.id)):
				continue     # only for your VIP(s) once you've named them
			var kind := ""
			var val := ""
			for k in ["shield", "barrier", "per_x", "dodge_bonus", "block_bonus", "redirect", "acc_penalty", "survive", "cover"]:
				if rs.has(k):
					kind = k
					val = str(rs[k])
			if rs.get("auto_miss", false):
				kind = "auto_miss"
			var chk := check(u, ab, {"x": 1} if ab.x_mana else {})
			out.append({"ab": ab, "user": u, "kind": kind, "value": val, "ok": chk.ok, "why": chk.why, "rs": rs})
	return out

extends RefCounted
## Weapon group properties (0.13.3 "Weapon Groups"), read from data/weapon_groups.json.
## Combat.weapons_for puts the ones a wielder really has on each weapon (w.props); an attack made
## with that weapon carries the ones that apply (roll.props). Nothing else looks at group names.
##
## Not proficient = improvised = no properties. A thrown attack: "Any weapon group abilities do not
## trigger". Stat-block attacks and weaponless abilities have no weapon, so no properties.

const PATH := "res://data/weapon_groups.json"

static var _table := {}


static func table() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _table


## The properties of one item, whoever holds it. `group` = its proficiency group ("" = none).
static func of_item(item_id: String, group: String) -> Dictionary:
	var tb := table()
	var g := str(tb.treated_as.get(group, group))
	var out: Dictionary = tb.groups.get(g, {}).duplicate(true)
	out.merge(tb.items.get(item_id, {}).duplicate(true), true)
	return out


## The properties `ch` has with it. `proficient` = may use group (name) -> bool.
static func for_wielder(item_id: String, group: String, ch: Character, data: RulesData, proficient: Callable) -> Dictionary:
	var out := of_item(item_id, group)
	var tb := table()
	var other := str(tb.items_treated_as.get(item_id, ""))
	if other != "" and proficient.call(other):
		out.merge(of_item("", other))
	if ch != null and data != null:
		for index in ch.abilities:
			var gain: Dictionary = tb.key_abilities.get(str(data.by_index(str(index)).get("abilityId", "")), {})
			if not gain.is_empty() and str(gain.with) == group:
				out[gain.gain] = tb.groups[gain.from][gain.gain].duplicate(true)
	return out


## "Can only be used while mounted" belongs to the weapon itself, proficient or not.
static func mounted_only(group: String) -> bool:
	return (table().mounted_only as Array).has(group)


## The properties that count for this attack.
static func active(w: Dictionary, kind: String, mods := {}) -> Dictionary:
	if kind.begins_with("thrown") or kind == "rock" or w.get("improvised", false) or mods.get("no_props", false):
		return {}
	var out: Dictionary = w.get("props", {}).duplicate()
	if out.has("versatile") and not w.get("two_handed", false):
		out.erase("versatile")      # the extra critical die is the Two-Handed use
	if out.has("two_handed_grip") and not w.get("both_hands", false):
		out.erase("two_handed_grip")
	return out


## A per-attack value: {"light", "heavy", "precise"} by kind ("opp_heavy" counts as heavy).
static func by_kind(prop: Dictionary, kind: String) -> Variant:
	return prop.get(kind.trim_prefix("opp_").trim_prefix("thrown_"), prop.get("light", 0))


## The extra dice a critical hit with this attack adds ("" = none).
static func crit_die(props: Dictionary, kind: String) -> String:
	for p in props.values():
		if p is Dictionary and p.has("crit_die"):
			return str(by_kind(p.crit_die, kind))
	return ""


static func title(id: String) -> String:
	return str(table().titles.get(id, id.capitalize()))


## One line per property, for the attack card, the printed sheet and tooltips.
static func lines(w: Dictionary) -> Array:
	var out := []
	var props: Dictionary = w.get("props", {})
	for id in props:
		var note := str(table().notes.get(id, ""))
		match str(id):
			"armor_pierce":
				var far := int(w.get("range", 0)) > int(props[id].range_ft)
				note = "ignores %d Guard%s" % [int(props[id].points), " within %d ft" % int(props[id].range_ft) if far else ""]
			"two_handed_grip":
				note = "+1 to hit (Precise +2) with both hands: " + ("in use" if w.get("both_hands", false) else "the other hand is not known to be free")
			"versatile":
				if w.get("two_handed", false):
					note = "Two-Handed: 5d6 Heavy, a critical adds 1d4 even if it was Blocked"
				else:
					note = "One-Handed" + (": +4 Block" if w.get("both_hands", false) else "")
		out.append("%s: %s" % [title(str(id)), note])
	return out


static func summary(w: Dictionary) -> String:
	return "  ·  ".join(lines(w))

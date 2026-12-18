extends RefCounted
## Verified equipment clauses from data/rules/0.13.3/abilities.json, keyed by trueAbilityId.
## Other trigger, target, cost, and timing checks remain with the ability engine.
const NEEDS := {
	"armor-up": "armor or shield", "spiked-armor": "armor or shield",
	"share-armor": "armor", "secret-art--shield-wall": "shield",
	"full-power-swing": "two-handed weapon", "shieldcrusher": "two-handed weapon",
	"sweeping-stance": "two-handed weapon", "cleave": "two-handed weapon",
	"double-slam": "two-handed weapon", "overpower": "two-handed weapon",
	"meteor-cleave": "two-handed melee weapon", "mighty-leap": "two-handed melee weapon",
	"deckbreaker": "one-handed weapon", "staggering-slice": "one-handed weapon",
	"pinning-shot": "bow or crossbow", "penetrating-shot": "sniper rifle",
	"point-blank-shot": "pistol", "ricochet": "pistol", "slide---shoot": "pistol",
	"warning-shot": "pistol", "pistol-whip": "pistol",
	"burst-fire": "pistol, musket or crossbow", "fast-cartridge": "pistol, musket or crossbow",
	"maximum-firerate": "pistol, musket or crossbow", "suppressive-fire": "pistol, musket or crossbow",
}
const GROUPS := {
	"bow or crossbow": ["Bow", "Crossbow"], "sniper rifle": ["Sniper Rifle"], "pistol": ["Pistol"],
	"pistol, musket or crossbow": ["Pistol", "Musket", "Crossbow"]
}

## `held`: what is in hand now (rules/hands.gd; {} = not known, so nothing is required of it).
static func requirement(ch: Character, ab: Dictionary, held := {}) -> String:
	if ch == null or held.is_empty() or ab.get("from_monster", false) or ab.get("monster_passive", false):
		return ""
	return str(NEEDS.get(ab.get("id", ""), ""))

static func worn_requirement(need: String) -> bool:
	return need in ["armor or shield", "armor", "shield"]

static func worn(ch: Character, rd: RulesData, need: String, held := {}) -> bool:
	var slots := CharacterBuilder.EquipmentSlots.resolve(ch.equipped, ch.items, rd)
	var suits := ["armor--light-", "armor--medium-", "armor--heavy-"]
	var armor: bool = suits.any(func(id): return int(ch.items.get(id, 0)) > 0) if slots.is_empty() else slots.armor in suits
	var shield: bool = str(held.get("shield", "")) != ""
	return armor if need == "armor" else (shield if need == "shield" else armor or shield)

static func matches(weapon: Dictionary, need: String) -> bool:
	if weapon.is_empty() or weapon.get("name", "") in ["", "Unarmed"] or str(weapon.get("unusable", "")) != "":
		return false
	match need:
		"one-handed weapon":
			return not bool(weapon.get("two_handed", false))
		"two-handed weapon":
			return bool(weapon.get("two_handed", false))
		"two-handed melee weapon":
			return bool(weapon.get("two_handed", false)) and not weapon.get("ranged", false)
	return weapon.get("group", "") in GROUPS.get(need, [])

## Keep a matching current selection. Otherwise use the first matching weapon actually available.
static func choose(weapons: Array, need: String, preferred := {}) -> Dictionary:
	var first := {}
	for weapon in weapons:
		if matches(weapon, need):
			if weapon == preferred:
				return weapon
			if first.is_empty():
				first = weapon
	return first

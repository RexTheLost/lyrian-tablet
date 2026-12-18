class_name Character
extends RefCounted
## A character sheet. Stats and skill points are stored; everything derived is computed here and
## never stored, so a rules patch or an equipment change can't leave stale numbers behind.

var name := ""
var ruleset := ""
var main := {"power": 0, "focus": 0, "agility": 0, "toughness": 0}
var sub := {"fitness": 0, "cunning": 0, "reason": 0, "awareness": 0, "presence": 0}
## Flat bonuses from race, class passives (Heart/Soul), items. {"power": 1, ...}
var stat_bonus := {}
## Points put into main skills: {"Survival": 3}
var skills := {}
## Points put into expertises: {"Survival: Forests": {"skill": "Survival", "points": 2}}
var expertises := {}
## Bonuses to skills that ignore the cap (race grants, items): {"Magic": 5}
var skill_bonus := {}
## Optional bonus only when a Transmuter ability is used in a craft of this discipline.
var transmuter_points := {}
var spirit_core := 0          # total EXP spent
var armor_guard := 0          # Equipment value added to Guard
var armor_block := 0          # Armour block value used by Block
var has_shield := false       # normal shield: +4 Guard only while Blocking
var shield_block := RulesConst.SHIELD_BLOCK_BONUS   # 3 if not proficient with shields
var guard_bonus := 0          # greatshields and other always-on Guard
var proficiencies: Array = [] # weapon groups, armour types, shields, gear (Proficiency names)
var languages: Array = []
var size := "Medium"
var burden_limit := 10
var is_grunt := false
## Armour / greatshield penalties: {"initiative": n, "evasion": n} (Evasion penalty applies to Dodge)
var armor_penalty := {}
var abilities: Array = []     # indexIds of every ability (race, clan, sub-race, classes, breakthroughs)
var race_name := ""
var subrace_name := ""
var clan_name := ""
var class_steps := {}         # classId -> steps bought (1-8)
var items := {}               # itemId -> quantity
var equipped := {}            # main, off, shield, armor; {} uses the legacy inventory
var clim := 0
var exp_unspent := 0
var ip := 0
var mini := ""                # the 3D mini picked for this character ("" = match the race)
var creation := {}            # CharacterBuilder.to_dict(), so the wizard can reopen it
## Flat extras from breakthroughs etc.: {"mana": n, "initiative": n, "speed": n}
var extra := {}
static var _rules_cache := {}     # ruleset -> RulesData, for upgrading old sheets in from_dict
# campaign state (step 9): kept on the sheet across rebuilds (CAMPAIGN_KEYS)
var injuries: Array = []      # [{"roll": 1-10, "name", "text"}] until Recover / Heal Injury
var materials := {}           # material name -> units (max 1000 of the same material)
var temp_hp := 0              # Rest interlude action: +20% at the next adventure
var temp_mana := 0
var class_credits := 0        # Learn Class / mentor errands taken: new classes you may buy in Spend
var animals: Array = []       # raised animals (rules/housing.gd new_animal): egg -> young -> grown -> trained
var staffs := {}              # Aerial Staff set-ups: item id -> {model, parts, mods}
var attachments := {}         # weapon attachments: weapon name -> {item: attachment item id, element}
var ryujin := ""              # Ryujin's Mastery: the element chosen
var talismans: Array = []     # Create Talisman: ability ids of the Spells inscribed (used up when used)
var procurement := {}         # Procurement: {item, points}
var respec_credits := 0       # Human Adaptability: one earlier purchase may be undone in level-up mode
var genes: Array = []         # Biohacking: chimera genes kept in your DNA (ability ids)
var glove := {}               # Artificer's Glove: {type: gamma | sigma | delta, skill}
var farm := {}                # Spiritual Ground: {plots, seeds: [{name, units, material, difficulty, qi, bountiful}]}
var food_bonus := {}          # gourmet meal buffs until the next rest: {stat: n}
var starvation := 0           # levels of starvation (rulebook Food and Rest)
var ate := true               # ate today (40 food units or a ration)
var hungry_days := 0          # (Ruminant Metabolism: the first day without food is free)
var armory := {}              # Dimensional Armory: itemId -> count (no burden)
var soulmate := ""            # Soulmate (Lifesense, Faithful Shield): their name
var crafted: Array = []       # crafts with their mods [{item, name, mods}] (alchemy cores, stock flavours)
var inventory := {}           # PRIVATE BUILD: copies that differ, containers, cloak/accessory (rules/inventory.gd)
const CAMPAIGN_KEYS := ["mini", "injuries", "materials", "temp_hp", "temp_mana", "class_credits", "animals", "staffs", "attachments", "ryujin", "talismans", "procurement",
	"respec_credits", "genes", "glove", "farm", "food_bonus", "starvation", "ate", "hungry_days", "armory", "soulmate", "crafted", "inventory"]


func stat(n: String) -> int:
	var base: int = main.get(n, sub.get(n, 0))
	# food buffs (gourmet meals) and starvation (-1 to every stat per level)
	return base + int(stat_bonus.get(n, 0)) + int(food_bonus.get(n, 0)) - starvation


# ---- derived stats ----
func max_hp() -> int:
	return RulesConst.BASE_HP + RulesConst.HP_PER_TOUGHNESS * stat("toughness") + int(extra.get("hp", 0))

func max_mana() -> int:
	return RulesConst.BASE_MANA + stat("power") + int(extra.get("mana", 0))

func max_rp() -> int:
	return RulesConst.GRUNT_RP if is_grunt else RulesConst.BASE_RP + stat("agility")

func max_ap() -> int:
	return RulesConst.GRUNT_AP if is_grunt else RulesConst.MAX_AP

func evasion() -> int:
	return RulesConst.BASE_EVASION + stat("agility") - int(armor_penalty.get("evasion", 0)) + int(extra.get("evasion", 0))

func guard() -> int:
	return armor_guard + guard_bonus + stat("toughness") + int(extra.get("guard", 0))

func block_guard() -> int:
	return 2 * stat("toughness") + armor_block + guard_bonus + int(extra.get("block", 0)) \
		+ (shield_block if has_shield else 0)

## Initiative bonus (Agility; armour penalties can make it negative). The rolled initiative is
## clamped at 0 in Checks.initiative_roll, as the rulebook says initiative can't go below 0.
func initiative() -> int:
	return stat("agility") - int(armor_penalty.get("initiative", 0)) + int(extra.get("initiative", 0))

func potency() -> int:
	return RulesConst.BASE_POTENCY + stat("focus")

func save_bonus() -> int:
	return stat("toughness")

func speed() -> int:
	return RulesConst.BASE_SPEED + int(extra.get("speed", 0))


# ---- skills ----
func skill_cap() -> int:
	if spirit_core >= RulesConst.SKYBOUND_AT:
		return 1 << 30
	if spirit_core >= RulesConst.SKILL_CAP_RAISE_AT:
		return RulesConst.SKILL_CAP + RulesConst.SKILL_CAP_RAISE
	return RulesConst.SKILL_CAP


static func expertise_value(entry: Dictionary) -> int:
	return int(entry.points) * RulesConst.EXPERTISE_MULT + int(entry.get("flat", 0))


## Best expertise bonus that applies to a roll with `skill`. If `expertise` is given, only that
## one is considered (the player says which specialty they are using).
func expertise_bonus(skill: String, expertise := "") -> int:
	var best := 0
	for key in expertises:
		var e: Dictionary = expertises[key]
		if e.skill != skill or (expertise != "" and key != expertise):
			continue
		best = maxi(best, expertise_value(e))
	return best


## d20 is added by the caller: sub stat + main skill + best expertise + uncapped bonuses.
func skill_total(skill: String, expertise := "") -> int:
	assert(RulesConst.SKILLS.has(skill), "unknown skill: %s" % skill)
	return stat(RulesConst.SKILLS[skill]) + int(skills.get(skill, 0)) \
		+ expertise_bonus(skill, expertise) + int(skill_bonus.get(skill, 0))


# ---- validation ----
static func is_array_assignment(values: Array, required: Array) -> bool:
	var a := values.duplicate()
	var b := required.duplicate()
	a.sort()
	b.sort()
	return a == b


## Problems with the stat arrays and skill caps. Budgets (10 free points, EXP, Clim) are checked
## by CharacterBuilder, because racial and class skill points also land in `skills`.
func creation_errors() -> Array[String]:
	var errs: Array[String] = []
	if not is_array_assignment(RulesConst.MAIN_STATS.map(func(k): return main.get(k, 0)),
			RulesConst.MAIN_ARRAY):
		errs.append("main stats must use the array 5, 4, 4, 3")
	if not is_array_assignment(RulesConst.SUB_STATS.map(func(k): return sub.get(k, 0)),
			RulesConst.SUB_ARRAY):
		errs.append("sub stats must use the array 5, 4, 3, 2, 1")
	for s in skills:
		if not RulesConst.SKILLS.has(s) and not CharacterBuilder.craft_skill_names().has(s):      # Alchemy, Mining... count too
			errs.append("unknown skill: %s" % s)
		if int(skills[s]) > skill_cap():
			errs.append("%s is over the skill cap" % s)
	for key in expertises:
		var e: Dictionary = expertises[key]
		if not RulesConst.SKILLS.has(e.skill):
			errs.append("expertise %s has unknown skill %s" % [key, e.skill])
		if expertise_value(e) > skill_cap():
			errs.append("expertise %s is over the cap" % key)
	return errs


func to_dict() -> Dictionary:
	var d := {"name": name, "ruleset": ruleset, "main": main, "sub": sub, "stat_bonus": stat_bonus,
		"skills": skills, "expertises": expertises, "skill_bonus": skill_bonus, "transmuter_points": transmuter_points,
		"spirit_core": spirit_core, "armor_guard": armor_guard, "armor_block": armor_block,
		"has_shield": has_shield, "guard_bonus": guard_bonus, "is_grunt": is_grunt,
		"armor_penalty": armor_penalty, "abilities": abilities, "race_name": race_name,
		"subrace_name": subrace_name, "clan_name": clan_name, "class_steps": class_steps,
		"items": items, "equipped": equipped.duplicate(), "clim": clim, "exp_unspent": exp_unspent, "ip": ip, "creation": creation,
		"shield_block": shield_block, "proficiencies": proficiencies, "languages": languages,
		"size": size, "burden_limit": burden_limit, "extra": extra,
		"injuries": injuries, "materials": materials, "temp_hp": temp_hp, "temp_mana": temp_mana, "class_credits": class_credits, "animals": animals, "staffs": staffs, "attachments": attachments, "ryujin": ryujin, "talismans": talismans, "procurement": procurement,
		"respec_credits": respec_credits, "genes": genes, "glove": glove, "farm": farm, "food_bonus": food_bonus, "starvation": starvation,
		"ate": ate, "hungry_days": hungry_days, "armory": armory, "soulmate": soulmate, "crafted": crafted, "mini": mini}
	if not inventory.is_empty():
		d.inventory = inventory      # PRIVATE BUILD: only when something differs, so old sheets stay byte-identical
	return d


static func from_dict(d: Dictionary) -> Character:
	var c := Character.new()
	for k in d:
		if k in c:
			c.set(k, d[k])
	# JSON numbers come back as floats
	for dict_name in ["main", "sub", "stat_bonus", "skills", "skill_bonus", "transmuter_points", "armor_penalty", "extra",
			"class_steps", "items", "materials"]:
		var dd: Dictionary = c.get(dict_name)
		for k in dd:
			dd[k] = int(dd[k])
	for k in c.expertises:
		c.expertises[k].points = int(c.expertises[k].points)
	for f in ["spirit_core", "armor_guard", "armor_block", "guard_bonus", "clim", "exp_unspent", "ip",
			"shield_block", "burden_limit", "temp_hp", "temp_mana", "class_credits", "respec_credits", "starvation", "hungry_days"]:
		c.set(f, int(c.get(f)))
	# Sheets saved before 0.28.1 only had the sub-race's Trait I: add Traits II and III (Horse Body,
	# Own Mount, Extra Arms, Flight...) so old characters get them without a re-save.
	var sid := str((c.creation if typeof(c.creation) == TYPE_DICTIONARY else {}).get("subrace_id", ""))
	if sid != "":
		var lost := lost_trait(c.creation.get("breakthroughs", []), sid)
		for idx in subrace_traits(sid):
			if not c.abilities.has(idx) and idx != lost:
				c.abilities.append(idx)      # (Arachne loses Extra Arms, Girtablilu loses Sand Ambush)
	# Sheets saved before 0.28.11 missed always-on ability numbers (Fighter's +5 HP, Expanded
	# Circuits' +2 mana, Stoneskin) and Merchant's +1 burden: add them without a re-save.
	if not c.extra.has("v") and not c.abilities.is_empty():
		if not _rules_cache.has(c.ruleset):
			_rules_cache[c.ruleset] = RulesData.open(c.ruleset)
		var rd: RulesData = _rules_cache[c.ruleset]
		var pas := CharacterBuilder.passive_bonuses(rd, c.abilities)
		c.extra["mana"] = int(c.extra.get("mana", 0)) + int(pas.mana)
		for k in ["hp", "guard", "block", "evasion"]:
			c.extra[k] = int(pas[k])
		c.extra["v"] = 2
		for id in c.abilities:
			if "in-combat burden capacity increases by" in CharacterBuilder.ability_text(rd.by_index(str(id))).to_lower():
				c.burden_limit += 1
	if int(d.get("extra", {}).get("v", 0)) == 2 and not c.extra.has("derived_02815"):
		c._migrate_v2_derived()
	return c


## Only replace fields that still equal the old builder's value for the saved choices.
## Keep v2 so combat continues to apply its legacy movement-speed adjustment.
func _migrate_v2_derived() -> void:
	if not creation.has("race_id") or ruleset == "" or not FileAccess.file_exists("res://data/rules/%s/manifest.json" % ruleset):
		return
	var is_pixie := str(creation.get("subrace_id", "")) == "pixie"
	var has_gunslinger := class_steps.has("gunslinger")
	var greatshield := "shield--great-"
	var has_great := int(creation.get("items", {}).get(greatshield, 0)) > 0 and int(items.get(greatshield, 0)) > 0
	if not (is_pixie or has_gunslinger or has_great):
		return
	if not _rules_cache.has(ruleset):
		_rules_cache[ruleset] = RulesData.open(ruleset)
	var b := CharacterBuilder.from_dict(creation, _rules_cache[ruleset])
	var fresh := b.build()
	extra = extra.duplicate()
	if is_pixie and b.has_true_ability("tiny-pixie"):
		stat_bonus = stat_bonus.duplicate()
		for pair in [["agility", 2], ["toughness", -2]]:
			var stat_name: String = pair[0]
			var target := int(fresh.stat_bonus.get(stat_name, 0))
			if int(stat_bonus.get(stat_name, 0)) == target - int(pair[1]):
				stat_bonus[stat_name] = target
	if has_gunslinger and int(extra.get("initiative", 0)) == int(b.bt_totals().initiative):
		extra.initiative = fresh.extra.initiative
	if has_great:
		# Old Greatshields contributed neither has_shield nor shield_block. An ordinary
		# shield (or the old Shielding Potion prefix match) could set those independently.
		var old_has_shield := false
		var old_block := RulesConst.SHIELD_BLOCK_BONUS
		for item_id in b.items:
			var it := b.item(item_id)
			var nm := str(it.get("name", ""))
			if not Proficiency.is_greatshield(nm) and nm.to_lower().begins_with("shield"):
				old_has_shield = true
				if Proficiency.needed_for_item(b.rd, it) == "Shields" and not proficiencies.has("Shields"):
					old_block = RulesConst.SHIELD_BLOCK_BONUS - 1
		if has_shield == old_has_shield and shield_block == old_block:
			has_shield = fresh.has_shield
			shield_block = fresh.shield_block
	extra.derived_02815 = 1


static var _traits := {}

## Breakthroughs taken at creation that give a sub-race a Large second body, swapping out one
## racial trait (by its trait slot): Arachne (Spiderfolk) and the homebrew Girtablilu (Scorpionfolk).
## Both count as mounted and take -10 to swimming.
const BIG_FORMS := {
	"arachne--spiderfolk-": {"subrace": "spiderfolk", "loses": "trait2"},
	"girtablilu--scorpionfolk-": {"subrace": "scorpionfolk", "loses": "trait3"},
}


static func has_big_form(ch: Character) -> bool:
	return ch != null and (ch.creation.get("breakthroughs", []) as Array).any(func(b): return BIG_FORMS.has(str(b)))


## The trait id a big-form breakthrough takes away from this sub-race, or "".
static func lost_trait(bts: Array, subrace_id: String) -> String:
	for b in bts:
		var f: Dictionary = BIG_FORMS.get(str(b), {})
		if not f.is_empty() and f.subrace == subrace_id:
			var ids := subrace_traits(subrace_id)
			var slot := int(str(f.loses).trim_prefix("trait")) - 1
			return str(ids[slot]) if slot < ids.size() else ""
	return ""


## A sub-race's trait ability ids (Traits I-III) from the newest imported rules.
static func subrace_traits(ancestry_id: String) -> Array:
	if _traits.is_empty():
		_traits["_loaded"] = []
		var v := RulesData.latest_version()
		var list = RulesData.open(v).get_list("ancestries") if v != "" else null
		if typeof(list) == TYPE_ARRAY:
			for a in list:
				var ids := []
				for k in ["trait1", "trait2", "trait3"]:
					if str(a.get(k, "")) != "":
						ids.append(str(a[k]))
				_traits[str(a.get("ancestryId", ""))] = ids
	return _traits.get(ancestry_id, [])

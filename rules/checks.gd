class_name Checks
extends RefCounted
## Pure rule resolution. Every function takes the dice to use and returns a result dictionary
## with the numbers needed for the shared roll log. Nothing here changes a character.


## Skill check: d20 + sub stat + main skill + best expertise, against a challenge rating.
## Meeting the number succeeds.
static func skill_check(dice: Dice, c: Character, skill: String, dc: int, expertise := "",
		extra := 0) -> Dictionary:
	var d := dice.d20()
	var bonus := c.skill_total(skill, expertise) + extra
	var total := d + bonus
	return {"kind": "skill", "skill": skill, "expertise": expertise, "d20": d, "bonus": bonus,
		"total": total, "dc": dc, "success": total >= dc, "rank": difficulty_name(dc)}


static func difficulty_name(dc: int) -> String:
	var best := ""
	for v in RulesConst.DIFFICULTY:
		if dc >= v:
			best = RulesConst.DIFFICULTY[v]
	return best


## Pressured task: each check's total comes off the task's Challenge HP. Cleared at 0.
static func pressured_task_roll(dice: Dice, c: Character, skill: String, challenge_hp: int,
		expertise := "") -> Dictionary:
	var r := skill_check(dice, c, skill, 0, expertise)
	var left := maxi(0, challenge_hp - int(r.total))
	return {"kind": "pressured", "skill": skill, "d20": r.d20, "bonus": r.bonus, "total": r.total,
		"hp_before": challenge_hp, "hp_after": left, "cleared": left == 0}


## Save: 2d10 + Toughness against the effect's Potency (11 + caster Focus).
## ASSUMPTION: meeting the Potency passes (the rulebook does not say; every other check in the
## game succeeds on a tie).
static func save(dice: Dice, c: Character, potency: int, extra := 0) -> Dictionary:
	var r := dice.roll(2, 10)
	var bonus := c.save_bonus() + extra
	var total: int = r.total + bonus
	return {"kind": "save", "rolls": r.rolls, "bonus": bonus, "total": total, "potency": potency,
		"success": total >= potency}


## Initiative: 1d4 + initiative bonus (+1 if not surprised when someone is surprised).
## Never below 0. Ordering and tie rules live in the combat engine.
static func initiative_roll(dice: Dice, c: Character, unsurprised_bonus := false) -> Dictionary:
	var r := dice.roll(1, 4)
	var total := maxi(0, int(r.total) + c.initiative() + (1 if unsurprised_bonus else 0))
	return {"kind": "initiative", "d4": r.total, "bonus": c.initiative(), "total": total}


# ---------------------------------------------------------------- attacks

const LIGHT := "light"
const HEAVY := "heavy"
const PRECISE := "precise"


## Accuracy: light/heavy d20 + Focus, precise d20 + 2 x Focus.
static func accuracy_bonus(attacker: Character, attack_type: String) -> int:
	var f := attacker.stat("focus")
	return f * 2 if attack_type == PRECISE else f


## Basic attack damage expression for an attacker.
## Light 2d4 + Power, Heavy 4d6 + 2 x Power (5d6 with a two-handed melee weapon),
## Precise 2d4 + Power.
static func basic_damage_expr(attacker: Character, attack_type: String, two_handed_melee := false) -> String:
	var p := attacker.stat("power")
	match attack_type:
		HEAVY:
			return "%dd6+%d" % [5 if two_handed_melee else 4, p * 2]
		_:
			return "2d4+%d" % p


## Defender's numbers for one reaction choice: "none", "dodge" or "block".
static func defence(defender: Character, reaction: String, cover := "none") -> Dictionary:
	var cv: Dictionary = RulesConst.COVER.get(cover, RulesConst.COVER.none)
	var ev: int = defender.evasion() + cv.evasion
	var gd: int = defender.guard() + cv.guard
	if reaction == "dodge":
		ev += RulesConst.DODGE_EVASION_BONUS
	elif reaction == "block":
		gd = defender.block_guard() + cv.guard
	return {"evasion": ev, "guard": gd, "reaction": reaction}


## Damage after Guard and reductions.
## opts: blocked, dodged, pinpoint (int, ignores that much Guard, not below 0), half_pierce,
## full_pierce, true_damage, reduction (flat, applied after Guard, may reach 0), no_floor (Guard alone
## may bring an unblocked hit to 0: Unmoving Mountain).
static func apply_guard(raw: int, guard: int, opts := {}) -> int:
	if opts.get("true_damage", false):
		return maxi(0, raw)
	var g := guard
	var reacted: bool = opts.get("blocked", false) or opts.get("dodged", false)
	if opts.get("full_pierce", false) or (opts.get("half_pierce", false) and not reacted):
		g = 0
	g = maxi(0, g - int(opts.get("pinpoint", 0)))
	var dmg := raw - g
	if opts.get("blocked", false) or opts.get("no_floor", false):
		dmg = maxi(0, dmg)
	else:
		dmg = maxi(1, dmg)
	return maxi(0, dmg - int(opts.get("reduction", 0)))


## Take damage: temporary HP goes first unless the damage is true damage.
## Returns {"hp", "temp_hp", "downed"}.
static func take_damage(hp: int, temp_hp: int, dmg: int, true_damage := false) -> Dictionary:
	var t := temp_hp
	var d := dmg
	if not true_damage and t > 0:
		var used := mini(t, d)
		t -= used
		d -= used
	var h := hp - d
	return {"hp": h, "temp_hp": t, "downed": h <= 0}


## Resolve one attack once the defender has chosen a reaction (after seeing the damage roll).
## `acc_roll` = the natural d20 already rolled, `damage_roll` = the rolled damage total,
## `damage_expr` lets a crit use maximum damage.
## Block: always hits, can't be a crit, Guard becomes the Block value and damage can reach 0.
## Crit: natural 20 that hits -> maximum damage + half-pierce.
static func resolve_attack(attacker: Character, defender: Character, attack_type: String,
		acc_roll: int, damage_roll: int, damage_expr: String, reaction := "none", cover := "none",
		opts := {}) -> Dictionary:
	var acc := acc_roll + accuracy_bonus(attacker, attack_type) + int(opts.get("accuracy_bonus", 0))
	var dfn := defence(defender, reaction, cover)
	var blocked := reaction == "block"
	var hit := blocked or acc >= int(dfn.evasion)
	var crit := hit and not blocked and acc_roll == 20
	var raw := Dice.max_expr(damage_expr) if crit else damage_roll
	var g_opts := opts.duplicate()
	g_opts["blocked"] = blocked
	g_opts["dodged"] = reaction == "dodge"
	if crit:
		g_opts["half_pierce"] = true
	if attack_type == PRECISE:
		g_opts["pinpoint"] = maxi(int(g_opts.get("pinpoint", 0)), attacker.stat("focus"))
	var dmg := apply_guard(raw, int(dfn.guard), g_opts) if hit else 0
	return {"kind": "attack", "type": attack_type, "d20": acc_roll, "accuracy": acc,
		"evasion": dfn.evasion, "guard": dfn.guard, "reaction": reaction, "cover": cover,
		"hit": hit, "crit": crit, "raw_damage": raw, "damage": dmg}

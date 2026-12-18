class_name Combat
extends RefCounted
## Combat engine (step 5): initiative, turns, AP / RP, basic actions, attacks with Dodge / Block,
## cover, attacks of opportunity, downed / mortally wounded, and the Encounter Conclusion phase.
##
## Pure rules on top of TableState. It never asks anyone anything: the table UI (or a test, or
## later the network host / AI GM) chooses reactions and passes them in. Everything a token needs
## during a fight is stored on the token dictionary, so a saved table resumes mid-fight.
##
## Token fields used here (all optional until combat starts):
##   ap, rp, mana, temp_hp, initiative, prone, downed, mortal, dead, surprised, defend,
##   disengage, retreat, hunker, play_dead, stride_used, retreat_used, downed_count, injuries[]
## state.combat = {"active", "phase": "turns"|"conclusion", "round", "order": [ids], "turn",
##   "concluded": [ids that used their conclusion action]}

const AP_COST := {"light": 1, "heavy": 2, "precise": 2, "thrown_light": 1, "thrown_heavy": 2,
	"rock": 2, "push": 2, "stand": 1, "defend": 3, "disengage": 2, "hunker": 2, "grit": 2,
	"play_dead": 4, "interact": 1, "extinguish": 1, "retreat": 1, "crawl": 2, "stride": 1,
	"hide": 3, "search": 2, "overwatch": 2, "grapple": 4, "grab_ally": 1, "aurasense": 0, "escape": 1,
	"sneak": 2, "let_go": 0, "release": 0, "prepare": 0}
const ATTACK_NAMES := {"light": "Light Attack", "heavy": "Heavy Attack", "precise": "Precise Attack",
	"thrown_light": "Thrown Attack (light)", "thrown_heavy": "Thrown Attack (heavy)",
	"rock": "Throw Rock", "opp_light": "Opportunity Attack (light)",
	"opp_heavy": "Opportunity Attack (heavy)", "opp_precise": "Opportunity Attack (precise)"}
const OPP_RP := {"opp_light": 0, "opp_heavy": 1, "opp_precise": 1}
const SIZE_ORDER := ["Tiny", "Small", "Medium", "Large", "Huge"]
const THROWN_RANGE := 15
const ROCK_RANGE := 40
## What each weapon group does (Keen, Wild Swing, Armor Pierce...): data/weapon_groups.json.
const WeaponGroups := preload("res://rules/weapon_groups.gd")
## What is in hand during a fight: draw, sheathe, swap, drop, pick up, disarm.
const Hands := preload("res://rules/hands.gd")
const ARMOR_ITEMS := ["armor--light-", "armor--medium-", "armor--heavy-"]     # (Clothing isn't armor)
const INJURIES := ["Main Hand Injury", "Muscle Injury", "Spirit Circuit Injury", "Off Hand Injury",
	"Leg Injury", "Head Injury", "Wound Injury", "Eye Injury", "Laceration Injury", "Foot Injury"]
const INJURY_TEXT := {
	"Main Hand Injury": "main hand broken: drops what it holds after acting with it",
	"Muscle Injury": "2 less RP",
	"Spirit Circuit Injury": "no mana from food",
	"Off Hand Injury": "off hand broken: drops what it holds after acting with it",
	"Leg Injury": "speed -10 ft",
	"Head Injury": "1 less AP each turn",
	"Wound Injury": "+1 damage taken each time, Evasion -2",
	"Eye Injury": "sight checks -10, accuracy -3",
	"Laceration Injury": "1d6 true damage when it spends all its AP in a turn",
	"Foot Injury": "speed -5 ft"}
const RUNTIME_KEYS := ["ap", "rp", "initiative", "prone", "downed", "mortal", "surprised", "defend",
	"disengage", "retreat", "hunker", "play_dead", "stride_used", "retreat_used", "downed_count", "downed_safe", "injury_prevented", "moved_ft", "trampled", "elev", "rescuing", "piece_check",
	"temp_hp", "conditions", "used", "used_on", "enc_used", "circuit_used", "quick_used", "acted",
	"effects", "free_move", "mana_discount", "daze_next", "attacked_recently", "stealth_attack",
	"overwatch", "prepared", "grappling", "grappled_by", "grabbing", "turn_start_edge", "escaped", "instinct_used", "dual_used", "mount_specials",
	"delayed", "triumph_by", "combo", "attacked_turn", "arc_used", "charge_used", "duel", "hidden_used", "drawn_weapons", "armor_worn",
	"hands", "drawn", "free_draws", "dropped", "disarmed_of"]

## Conditions with rules effects in code (X = the condition's value). Others are labels the GM
## rules on (charm, fear, challenge...).
const CONDITIONS := {
	"darkvision": "Darkvision (60 ft)", "mind_link": "Mind Connection", "glowing": "Glowing (light X ft)", "interact_minus": "Next Interact: -X AP",
	"oracle_used": "Oracle used (until a rest)", "tracking": "Following tracks",
	"keen": "Keen weapon (crit range +1)", "focused_power": "Focused Power (next shadow damage maximised)", "sheathed": "Sheathed (Iai)",
	"iai_pierce": "Next Iai Strike: Full Pierce", "chase": "Chasing the Horizon", "squadsight": "Squadsight (uses an ally's Perception)",
	"forward_momentum": "Forward Momentum (push and follow)", "in_shadow": "Inside a shadow", "faithful": "Faithful Shield (X free Shelters)",
	"barrage_mark": "Marked for a barrage", "drill_mark": "Marked by Claw Drill", "theorem": "Theorem level X", "theorem_prep": "Preparing the Final Theorem",
	"ice_cage": "Encased in Mirane ice", "night": "Night (for your abilities)", "travelers_end": "Traveler's End (Mist Potency +3)",
	"healing_seed": "Healing Seed (Regrowth also cleanses)", "max_toxic": "Next Toxic damage maximised", "goring": "Goring Charge",
	"hugged": "In a hug (can't attack)", "puppet_corpse": "Puppeted corpse (no attacks)", "astra_up": "Astra level +X",
	"check_bonus": "+X to the next skill check", "reason_bonus": "+X to the next Reason check", "armor_shared": "Wearing an ally's armour",
	"max_one_die": "Next attack: one damage die maximised", "wotm": "Weight of the Mountain (next 2H attack: Focus to damage)",
	"windflow": "Windflow X (+5 ft speed each)", "all_out": "All Out (Guard / Block 0, +2 AP)", "pack_mark": "Pack Tactics target",
	"vital_flurry": "Vital Flurry (strikes back when attacked)", "in_pot": "In the pitcher (Heavy damage each turn)",
	"next_sure_pierce": "Next shot: Sure Hit, Full Pierce", "spear_charge": "Spear Charge (+1 damage per 10 ft)",
	"living_lightning": "Living Lightning (damages what it passes)", "blood_frenzy": "Blood Frenzy (unarmed, heals half)",
	"shatter_time": "Shatter Time (acts between turns)", "mashup": "Mashup (next Idol song -2 AP, past the limit)",
	"ninjutsu_ap_minus": "Next Ninjutsu -1 AP", "assessed": "Assessed (HP shown)", "save_bonus_next": "+X to the next save",
	"trample": "Trample (ride into smaller enemies)", "cavalry": "Cavalry Charge (+1 trample damage per 10 ft)", "glide": "Glide (no fall damage)", "graceful": "Graceful Landing (falls 50 ft shorter)",
	"burrowed": "Burrowed (+10 Evasion, +20 Dodge)", "climbing": "Climbing (walls, cliffs)", "burdened": "+X Burden", "jumping": "Jumping (lands at the end of the turn)",
	"rescued": "Rescued (on a mount)", "darting_mirage": "Darting Mirage (attacks miss unless crit / Sure Hit)",
	"agility_up": "+X Agility", "toughness_up": "+X Toughness", "speed_up": "+X ft speed", "rp_max_up": "+X max RP",
	"regen": "Regenerating X HP a turn", "crystal_stasis": "Crystal stasis (no actions, -200 damage)", "horse_legs": "Horse Elixir (speed 50 ft)",
	"immune_neg": "Immunity (negates the next X negative effects)", "ignore_injury": "Ignoring an injury's penalties",
	"no_injuries": "Wolverine Elixir (no injuries)", "mana_crash": "Circuit Crash (next mana use: 4d6+8 damage)",
	"weapon_poison": "Poisoned weapon (X hits)", "wyvern_poison": "Wyvern poison (next full move: 3d6)", "silvered": "Silvered",
	"phase_through": "Phase Through", "see_invisible": "Sees invisible creatures", "blood_elixir": "Blood Elixir (-15 max HP)",
	"dr_arcane": "Arcane resistance X", "dr_fire": "Fire resistance X", "dr_water": "Water resistance X", "dr_frost": "Frost resistance X",
	"dr_lightning": "Lightning resistance X", "dr_wind": "Wind resistance X", "dr_earth": "Earth resistance X", "dr_holy": "Holy resistance X", "dr_dark": "Dark resistance X",
	"poison_used": "Poisoned once (this fight)",
	"x_attack": "X-Attack (+1 Focus, +1 Power)", "bestial_wrath": "Bestial Wrath (+2 Focus / Power, stays at 1 HP)",
	"empowered": "Empowered (+X max AP)", "independent": "Independent Action", "ap_less_next": "-X AP next turn",
	"feigned": "Feigned Retreat (attacks the first enemy to close in)", "power_up": "+X Power", "focus_up": "+X Focus",
	"spell_ap_minus": "Presence of Mind (next Spell -X AP)", "spell_lengthen": "Lengthened Incantation (next Spell +2 AP, +Light damage)",
	"spell_true": "Ultimate Spell (next Spell under 5 AP: true damage)", "spell_reach2": "Increased Reach (next Spell range x2)",
	"selective": "Selective Casting (next Spell skips allies)", "persistent": "Persistent Spell (next Spell's effect +1 turn)",
	"potency_plus": "Dense Mana (next ability +X Potency)", "spell_free_ap2": "Mounted Casting (next Spell of 2 AP or less: no AP)",
	"no_artifice": "Entropic Pulse (no artifices)", "distracted": "Distracting Swarm (-5 Perception, no Concentration)",
	"stagger": "Stagger X (Evasion -X)", "sunder": "Sunder X (Guard -X)",
	"blinded": "Blinded X (accuracy -X)", "slow": "Slow (speed halved)",
	"root": "Root (can't move; Dodge = 13 + Agility)",
	"burning": "Burning X (X damage at the end of its turn; 1 AP removes it)",
	"bleeding": "Bleeding (1d6 true damage at the start of its turn)",
	"toxic": "Toxic (1d6 full-pierce damage at the start of its turn)",
	"scorpion_venom": "Scorpion Venom (1d8 full-pierce Poison at the end of its turn; doesn't stack)",
	"regrowth": "Regrowth X (heals X at the start of its turn)",
	"stun": "Stun (AP, AP recovery and RP are 0)", "weakened": "Weakened (max 2 AP, 1 RP)",
	"shaken": "Shaken (max AP -1)", "daze": "Dazed (immune to Daze)",
	"illumination": "Illumination X (next attack against it gets +X accuracy)",
	"expose": "Expose X (crits against it on 20 - X)", "unbalanced": "Unbalanced (next attack +1 AP)",
	"guard_up": "Guard +X", "evasion_up": "Evasion +X",
	"aim": "Aim X (next accuracy +X, doubled on Precise)",
	"barrier": "Barrier X (absorbs X damage)", "soaked": "Soaked X (+X Lightning damage)",
	"challenge": "Challenged", "charm": "Charmed", "fear": "Feared", "mandate": "Mandate",
	"hiding": "Hiding", "presence_concealment": "Presence Concealment",
	"feinted": "Feinted (no attacks of opportunity against the feinter)",
	"mana_razor": "Mana Razor (basic melee attacks +X ft range, ranged)",
	"no_power": "Sapped (no Power on its next attack's damage)",
	"airborne": "Airborne", "steady_flight": "Steady flight (Skilled Flier: no height lost)", "air_supply": "Air supply (breathes under water)", "sickened": "Sickened", "steel_aura": "Steel Aura (only Block / Rage reactions)",
	"circuit_crash": "Spirit Circuit Crash (no Secret Arts, mana abilities or mana upkeep)",
	"anti_shield": "Anti-Shield (no Shield abilities on it)", "arcane_power": "Arcane Power +X (Arcane damage)",
	"dirge": "Dirge of Despair (-1d4 to one roll)", "battle_cast": "Battle Cast (next spell safe)",
	"disarmed": "Disarmed", "rage": "Rage (melee +2 AP; only opportunity / Rage reactions)",
	"ki_sense": "Ki Sense (no Trick Attacks from those it sensed)",
	"static": "Static", "haste": "Haste (+2 AP this turn)", "gloom": "Gloom (Dark II type)",
	"silenced": "Silenced (no Spells)", "spirit_stigma": "Spirit Stigma", "thread_defiance": "Thread of Defiance (+2 saves)", "thread_deliverance": "Thread of Deliverance (+2 Dodge, +4 Block)", "thread_triumph": "Thread of Triumph (crit range +1)",
	"fire_type": "Fire II type", "immovable": "Immovable", "earth_type": "Earth II type", "water_type": "Water II type", "focus_fire": "Focus Fire target (+1 Power for its grunts)", "gluttony": "Gluttony (engulfed)",
	"anathema": "Anathema (next damage + Heavy damage)", "disengaged": "Disengaged (no opportunity attacks)",
	"envenomed": "Envenomed weapon (+1 Poison)", "holy_order": "Holy Order", "horse_step": "Horse Step (+30 ft, straight lines)",
	"skill_stolen": "Skill stolen", "spore_symbiote": "Spore Symbiote host", "thread_reprieve": "Thread of Reprieve", "tipsy": "Tipsy X", "buster": "Buster primed (+X accuracy / damage)", "next_damage": "Next attack +X damage", "next_max": "Next attack maximised", "next_lock_on": "Next attack has Lock On", "next_trick": "Next attack is a Trick Attack", "ap_next": "+X AP next turn", "shadow_cloak": "Shadow Cloak (hide without cover)", "lunge": "Lunge (next melee attack double reach)", "max_melee": "Melee attacks maximised this turn", "imbue_fire": "Fire weapon (+1 Power)", "imbue_holy": "Holy weapon (+1 Power)", "imbue_arcane": "Arcane weapon", "mastery_arcane": "Mastered: Arcane", "imbue_water": "Water weapon", "mastery_water": "Mastered: Water", "imbue_earth": "Earth weapon", "mastery_earth": "Mastered: Earth", "imbue_wind": "Wind weapon", "mastery_wind": "Mastered: Wind", "imbue_lightning": "Lightning weapon", "mastery_lightning": "Mastered: Lightning", "imbue_frost": "Frost weapon", "mastery_frost": "Mastered: Frost", "imbue_dark": "Dark weapon", "mastery_dark": "Mastered: Dark", "mastery_fire": "Mastered: Fire", "mastery_holy": "Mastered: Holy", "mastery_all": "Every element mastered", "double_element": "Double Elements (next Strike / Sweep)", "anti_air": "Anti-air sight (+X vs flyers)", "spiked": "Spiked Armor (melee hits take 4)", "sanctify": "Sanctify X",
	"holy_shield": "Holy Shield (+X Guard on next Block)", "steadfast": "Steadfast Earth (+2 Guard, +6 Block)", "hardening": "Hardening Fist (+2 Guard, +8 Block, -4 evasion)",
	"offstep": "Offstep (next attack on it)", "exposing_edge": "Exposing Edge", "mark_justice": "Mark of Justice (speed 20 ft)", "detail": "Attack in Detail (+1 damage vs it)", "time_stolen": "Time Stolen (-1 initiative)", "wave_palm": "Wave Palm X (+X mana cost)", "fly": "Fly (double speed flying)", "wind_type": "Wind II type",
	"death_mark": "Death Mark", "unholy_strength": "Unholy Strength (+2 Power, Focus)", "divine_shield": "Divine Shield (DR 1000, half damage)", "fury_target": "Single-Minded Fury target", "walking_church": "Walking Church (DR 1000)",
	"doom": "Doom (+Light on next damage)", "decree": "Decree", "forbid": "Forbid", "petrified": "Petrified", "calcification": "Calcification X", "bullet_magnet": "Bullet Magnet", "wall_formation": "Wall Formation (+1 Guard, +4 Block next to an ally)", "stasis": "Stasis (untouchable, no actions)", "lightning_release": "Lightning Release",
	"first_aid": "First Aid X", "play_dead": "Playing dead", "free_opp": "Scorching Reprisal (next basic opportunity attack on its source: 0 RP)"}

var state: TableState
var dice: Dice
var rd: RulesData
var characters: Dictionary   # token id -> Character (player characters)
var log_line := Callable()   # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): the table's log, for lines from spend_ap (Laceration)


func _init(s: TableState, d: Dice, r: RulesData, chars: Dictionary) -> void:
	state = s
	dice = d
	rd = r
	characters = chars


# ================================================================ profiles

## Combat numbers for a token, from its character sheet or bestiary entry.
## {rank: pc|grunt|heroic|boss, humanoid, max_ap, max_rp, init_bonus, focus, power, agility,
##  toughness, evasion, dodge, guard, block, max_mana, weapons: [...], reach, reach_min,
##  light: {acc, dmg}, heavy: {acc, dmg}, heavy_2h_dmg}
func profile(t: Dictionary) -> Dictionary:
	if t.has("clone_of") and state.token(int(t.clone_of)).size() > 0:
		return profile(state.token(int(t.clone_of)))      # a body double has its maker's stats
	var p := _profile_base(t)
	if t.has("extra_weapons") and p.has("weapons"):
		p.weapons = (t.extra_weapons as Array) + (p.weapons as Array)     # Imaginary Weapon, a grabbed chair, Shooting Form
	if characters.has(int(t.id)):
		_fit_weapons(t, p)
	var fb := stat_bonus(t, "focus")
	var pb := stat_bonus(t, "power")
	if fb != 0:
		p.focus = int(p.get("focus", 0)) + fb
	if pb != 0:
		p.power = int(p.get("power", 0)) + pb
	for st in ["agility", "toughness"]:
		var sb := cond_value(t, st + "_up")       # Cat / Turtle Elixir
		if sb != 0:
			p[st] = int(p.get(st, 0)) + sb
			if st == "agility":
				p.evasion = int(p.get("evasion", 0)) + sb
				p.dodge = int(p.get("dodge", 0)) + sb
	if has_cond(t, "rp_max_up"):
		p.max_rp = int(p.get("max_rp", 0)) + cond_value(t, "rp_max_up")     # Bear Elixir
	if injured(t, "Muscle Injury"):
		p.max_rp = maxi(0, int(p.get("max_rp", 0)) - 2)      # "You have 2 less RP."
	if in_cat_form(t):
		# Cat Form: "reducing your Guard to 0 but increasing your Evasion by +3 and Dodge by +6"
		p.guard = 0
		p.evasion = int(p.get("evasion", 0)) + 3
		p.dodge = int(p.get("dodge", 0)) + 6
	elif beast_form(t) == "dog-form":
		# Dog Form: "You lose 2 guard and 4 block, but gain a +1 Size bonus to Evasion and Dodge."
		# Small Doggy: "Instead of the usual bonuses and penalties, you instead lose 4 guard and 8 Block
		# but gain a +2 Size bonus to Evasion and Dodge."
		var small := has_bt(t, "small-doggy--cu-sith-")
		p.guard = maxi(0, int(p.get("guard", 0)) - (4 if small else 2))
		p.block = maxi(0, int(p.get("block", 0)) - (8 if small else 4))
		p.evasion = int(p.get("evasion", 0)) + (2 if small else 1)
		p.dodge = int(p.get("dodge", 0)) + (2 if small else 1)
	# wards and Mind Connection held up lower the caster's max mana (Alarm 1, Explosive 2, link 1)
	var held := 0
	for z in state.zones:
		if int(z.get("owner", -1)) == int(t.id):
			held += 1 if bool(z.get("alarm", false)) else (2 if int(z.get("burst", 0)) > 0 else 0)
	for o in state.tokens:
		if has_cond(o, "mind_link") and int(conds(o).mind_link.get("source", -1)) == int(t.id):
			held += 1
			break
	if held > 0 and p.has("max_mana"):
		p.max_mana = maxi(0, int(p.max_mana) - held)
	return p


## What depends on the wielder right now: the longsword's grip, the lance's mount.
func _fit_weapons(t: Dictionary, p: Dictionary) -> void:
	var ws: Array = p.weapons
	ws.append_array(Hands.missiles(self, t))
	var out_of_use := false
	for i in ws.size():
		var w: Dictionary = ws[i]
		if (w.get("props", {}) as Dictionary).has("versatile") and w.get("both_hands", false) and str(t.get("grip", "")) == "one":
			# Versatile: "as a One-Handed weapon and no other weapon or shield, you gain +4 Block"
			w = w.duplicate()
			w.two_handed = false
			ws[i] = w
			p.block = int(p.get("block", 0)) + int(w.props.versatile.block)
		if w.get("mounted_only", false) and not (t.has("mount") or (p.get("flags", []) as Array).has("own_mount") or is_arachne(characters.get(int(t.id)))):
			w = w.duplicate()
			w.unusable = "%s can only be used while mounted" % str(w.name)
			ws[i] = w
			out_of_use = true
	if out_of_use:
		_set_reach(p)      # an unusable weapon threatens nobody


## Versatile: "At the start of your turn, before you make any attacks you may choose".
func grip_check(t: Dictionary) -> Dictionary:
	if not active():
		return {"ok": true, "why": ""}
	if not is_current(t):
		return {"ok": false, "why": "choose the grip at the start of your turn"}
	if flag(t, "attacked_turn"):
		return {"ok": false, "why": "already attacked this turn"}
	return {"ok": true, "why": ""}


func set_grip(t: Dictionary, grip: String) -> Array[String]:
	var chk := grip_check(t)
	if not chk.ok or not grip in ["one", "two"]:
		return ["[color=#9c2a1c]%s: %s.[/color]" % [t.name, chk.why if not chk.ok else "no such grip"]] as Array[String]
	t.grip = grip
	return ["[b]%s[/b] takes the longsword in %s (Versatile)." % [t.name, "one hand: +4 Block" if grip == "one" else "two hands: 5d6 Heavy, criticals +1d4"]] as Array[String]


## A sniper scope in hand: its bonus to Perception past 60 ft ({} = none).
func scope_of(t: Dictionary) -> Dictionary:
	if characters.has(int(t.id)):
		for w in profile(t).weapons:
			if (w.get("props", {}) as Dictionary).has("snipe"):
				return w.props.snipe
	return {}


## Does it wear no armor (Shearing)? A stat block doesn't say: the GM is asked once per fight.
func unarmored(t: Dictionary) -> bool:
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return str(t.get("armor_worn", "")) == "no"
	var worn: Array = ch.items.keys().filter(func(id): return int(ch.items[id]) > 0) if ch.equipped.is_empty() else [ch.equipped.get("armor", "")]
	return not worn.any(func(id): return ARMOR_ITEMS.has(str(id)))


func armor_unknown(t: Dictionary) -> bool:
	return not characters.has(int(t.id)) and not t.has("armor_worn")


## Dueling (one turn's record): {"target", "count", "void", "used"}. "This property cannot be used if
## you target any other enemy during your turn or if you spend AP making a Heavy attack against the target."
func note_target(t: Dictionary, target: Dictionary) -> void:
	if not active() or not is_current(t) or not characters.has(int(t.id)) or not hostile(t, target):
		return
	var d: Dictionary = t.get("duel", {"target": int(target.id), "count": 0, "void": false, "used": false})
	if int(d.target) != int(target.id):
		d.void = true
	t.duel = d


func _note_duel(att: Dictionary, target: Dictionary, roll: Dictionary) -> Array[String]:
	var seen: Array = roll.get("duel_seen", [])
	if is_opportunity(str(roll.kind)) or int(roll.get("by", -1)) != int(att.id) or seen.has(int(target.id)):
		return []      # (a missed attack saved by a trick is resolved again: still one attack)
	note_target(att, target)
	if not att.has("duel") or not is_current(att) or not hostile(att, target):
		return []
	seen.append(int(target.id))
	roll.duel_seen = seen
	var dueling: Dictionary = roll.get("props", {}).get("dueling", {})
	var exempt: Array = WeaponGroups.table().groups["Dueling Weapons"].dueling.heavy_exempt
	if str(roll.kind).ends_with("heavy") and roll.get("paid_ap", false) and not exempt.has(str(roll.get("ability", ""))):
		att.duel.void = true
	if dueling.is_empty() or roll.get("offhand", false):
		return []
	att.duel.count = int(att.duel.count) + 1
	if int(att.duel.count) == int(dueling.attacks) and not att.duel.void:
		return ["   Dueling: %s's next Dodge or Block against %s costs 0 RP (until their next turn starts)." % [att.name, target.name]]
	return []


func duel_ready(def: Dictionary, roll: Dictionary) -> bool:
	var d: Dictionary = def.get("duel", {})
	if d.is_empty() or d.void or d.used or int(d.target) != int(roll.get("by", -1)):
		return false
	return int(d.count) >= int(WeaponGroups.table().groups["Dueling Weapons"].dueling.attacks)


## An injury's penalties count unless a Demonblood Potion is ignoring it (the first one).
func injured(t: Dictionary, inj: String) -> bool:
	var list: Array = t.get("injuries", [])
	if not list.has(inj):
		return false
	return not (has_cond(t, "ignore_injury") and str(list[0]) == inj)


## Temporary Focus / Power from conditions (X-Attack, Bestial Wrath, a Fire / Holy weapon...).
func stat_bonus(t: Dictionary, stat: String) -> int:
	var b := cond_value(t, stat + "_up")
	if has_cond(t, "x_attack"):
		b += 1
	if has_cond(t, "bestial_wrath"):
		b += 2
	if stat == "power" and (has_cond(t, "imbue_fire") or has_cond(t, "imbue_holy")):
		b += 1
	return b


## PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Sickened (keyword): "When making a roll that uses Focus, Power,
## Agility or Toughness, they are treated as 1 lower." Only rolls take it (attack accuracy and damage,
## saves, ability formulas with dice); profile() and every number that is not a roll (HP, mana, RP,
## Evasion, Guard, Initiative, Potency) stay as they are.
func sick_less(t: Dictionary) -> int:
	return 1 if has_cond(t, "sickened") else 0


func _profile_base(t: Dictionary) -> Dictionary:
	var ch: Character = characters.get(int(t.id))
	if ch != null:
		var p := character_profile(ch, rd, Hands.changed(self, t))
		Hands.fit_shield(self, t, p)
		_apply_attachments(t, ch, p)
		if not (p.near_ally as Dictionary).is_empty() and _heroic_ally_near(t):
			for k in p.near_ally:      # Loyalty: within 5 ft of a heroic ally
				p[k] = int(p.get(k, 0)) + int(p.near_ally[k])
		return p
	if t.has("custom"):
		return monster_profile(t.custom)
	var m := rd.find("monsters", "monsterId", str(t.get("monster", ""))) if rd else {}
	if not m.is_empty():
		return monster_profile(m)
	return generic_profile()


## `hands`: what is held now, if a fight changed it ({} = the sheet's loadout).
static func character_profile(ch: Character, data: RulesData, hands := {}) -> Dictionary:
	var p := {"rank": "grunt" if ch.is_grunt else "pc", "humanoid": true,
		"max_ap": ch.max_ap(), "max_rp": ch.max_rp(), "init_bonus": ch.initiative(),
		"focus": ch.stat("focus"), "power": ch.stat("power"), "agility": ch.stat("agility"),
		"toughness": ch.stat("toughness"), "evasion": ch.evasion(),
		"dodge": ch.evasion() + RulesConst.DODGE_EVASION_BONUS, "guard": ch.guard(),
		"block": ch.block_guard(), "max_mana": ch.max_mana(), "speed": ch.speed()}
	p.light = {"acc": Checks.accuracy_bonus(ch, Checks.LIGHT), "dmg": Checks.basic_damage_expr(ch, Checks.LIGHT)}
	p.heavy = {"acc": Checks.accuracy_bonus(ch, Checks.HEAVY), "dmg": Checks.basic_damage_expr(ch, Checks.HEAVY)}
	p.heavy_2h_dmg = Checks.basic_damage_expr(ch, Checks.HEAVY, true)
	p.weapons = weapons_for(ch, data, hands)
	_set_reach(p)
	_apply_passives(ch, data, p)
	return p


## Passive abilities with numbers (spec "stats": {guard, block, evasion, dodge, speed}) or rule
## flags (spec "flags": ["headless", "demonblood", "dense_frame", "last_rites", ...]).
static func _apply_passives(ch: Character, data: RulesData, p: Dictionary) -> void:
	p.flags = []
	p.near_ally = {}
	if data == null:
		return
	var table := Abilities.effects_table()
	for idx in ch.abilities:
		var e := data.by_index(str(idx))
		if e.has("associatedAbility"):
			e = data.by_index(str(e.associatedAbility))
		var sp: Dictionary = table.get(str(e.get("trueAbilityId", "")), {})
		for k in (sp.get("stats", {}) as Dictionary):
			p[k] = int(p.get(k, 0)) + int(sp.stats[k])
			if k == "speed":
				p.speed_bonus = int(p.get("speed_bonus", 0)) + int(sp.stats[k])
		(p.flags as Array).append_array(sp.get("flags", []))
		for k in (sp.get("near_ally", {}) as Dictionary):
			p.near_ally[k] = int(p.near_ally.get(k, 0)) + int(sp.near_ally[k])


static func monster_profile(m: Dictionary) -> Dictionary:
	var type := str(m.get("type", ""))
	var rank := "heroic"
	if type.begins_with("Grunt"):
		rank = "grunt"
	elif type.begins_with("Boss") or "Boss" in type:
		rank = "boss"
	var ev := _ints(str(m.get("evasion", "")))
	var gd := _ints(str(m.get("guard", "")))
	var tough := CharacterBuilder.leading_int(str(m.get("toughness", "0")))
	var p := {"rank": rank, "humanoid": "Humanoid" in type,
		"max_ap": maxi(1, CharacterBuilder.leading_int(str(m.get("ap", "4")))),
		"max_rp": maxi(0, CharacterBuilder.leading_int(str(m.get("rp", "0")))),
		"init_bonus": _ints(str(m.get("initiative", "0")))[0] if not _ints(str(m.get("initiative", "0"))).is_empty() else 0,
		"focus": CharacterBuilder.leading_int(str(m.get("focus", "0"))),
		"power": CharacterBuilder.leading_int(str(m.get("power", "0"))),
		"agility": CharacterBuilder.leading_int(str(m.get("agility", "0"))),
		"toughness": tough,
		"max_mana": CharacterBuilder.leading_int(str(m.get("mana", "0"))),
		"speed": maxi(5, CharacterBuilder.leading_int(str(m.get("movementSpeed", "20"))))}
	p.evasion = ev[0] if ev.size() > 0 else RulesConst.BASE_EVASION + int(p.agility)
	p.dodge = ev[1] if ev.size() > 1 else int(p.evasion) + RulesConst.DODGE_EVASION_BONUS
	p.guard = gd[0] if gd.size() > 0 else tough
	p.block = gd[1] if gd.size() > 1 else 2 * tough
	p.light = _monster_attack(str(m.get("lightAttack", "")), int(p.focus), "2d4+%d" % int(p.power))
	p.heavy = _monster_attack(str(m.get("heavyAttack", "")), int(p.focus), "4d6+%d" % (2 * int(p.power)))
	p.heavy_2h_dmg = p.heavy.dmg
	p.weapons = [{"name": "Stat-block attacks (melee)", "ranged": false, "range": 5, "reach": 5,
			"reach_min": 5, "two_handed": false},
		{"name": "Stat-block attacks (ranged, 60 ft)", "ranged": true, "range": 60, "reach": 5,
			"reach_min": 5, "two_handed": false}]
	_set_reach(p)
	return p


static func generic_profile() -> Dictionary:
	var p := {"rank": "heroic", "humanoid": true, "max_ap": 4, "max_rp": 2, "init_bonus": 0,
		"focus": 0, "power": 0, "agility": 0, "toughness": 0, "evasion": RulesConst.BASE_EVASION,
		"dodge": RulesConst.BASE_EVASION + RulesConst.DODGE_EVASION_BONUS, "guard": 0, "block": 0,
		"max_mana": 0, "speed": 20, "light": {"acc": 0, "dmg": "2d4"}, "heavy": {"acc": 0, "dmg": "4d6"},
		"heavy_2h_dmg": "5d6"}
	p.weapons = [{"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5, "two_handed": false}]
	_set_reach(p)
	return p


## Melee threat range = the longest melee reach among the token's weapons (Polearm 5-10 ft).
static func _set_reach(p: Dictionary) -> void:
	var r := 5
	var rmin := 5
	for w in p.weapons:
		if str(w.get("unusable", "")) == "" and not w.ranged and int(w.get("threat_reach", w.reach)) > r:
			r = int(w.get("threat_reach", w.reach))
			rmin = int(w.get("reach_min", 5))
	p.reach = r
	p.reach_min = rmin


## Signed integers in a stat-block string: "7 / 20" -> [7, 20], "+3 (+6 ...)" -> [3, 6].
static func _ints(s: String) -> Array:
	var out := []
	var re := RegEx.create_from_string("[+-]?\\d+")
	for mt in re.search_all(s):
		out.append(int(mt.get_string()))
	return out


## "+2 Accuracy, 2d4+3" -> {acc: 2, dmg: "2d4+3"}; "None" or unreadable -> fallback.
static func _monster_attack(s: String, focus: int, fallback_dmg: String) -> Dictionary:
	var acc := focus
	var am := RegEx.create_from_string("^\\s*([+-]\\d+)").search(s)
	if am:
		acc = int(am.get_string(1))
	var dm := RegEx.create_from_string("(\\d+d\\d+)\\s*(\\+\\s*\\d+)?").search(s)
	var dmg := fallback_dmg
	if dm:
		dmg = dm.get_string(1) + dm.get_string(2).replace(" ", "")
	return {"acc": acc, "dmg": dmg, "none": s.strip_edges() == "None"}


## The weapons a character carries, as attack options. Unarmed is always there.
## Ranged weapons read "Range: 120ft" from the item text; Polearm-style text ("+5ft range on your
## weapon attacks and your threatened range becomes 5-10ft") gives 10 ft reach.
const WandProperty := preload("res://rules/wand_property.gd")


static func weapons_for(ch: Character, data: RulesData, hands := {}) -> Array:
	var out := []
	var slots: Dictionary = hands
	if slots.is_empty() and data:
		slots = CharacterBuilder.EquipmentSlots.resolve(ch.equipped, ch.items, data)
	if data:
		var held: Array = ch.items.keys() if slots.is_empty() else [slots.main, slots.off]
		for slot_index in held.size():
			var id: String = str(held[slot_index])
			if id == "" or (hands.is_empty() and int(ch.items.get(id, 0)) <= 0):
				continue
			var it := data.find("items", "itemId", str(id))
			if it.is_empty() or not is_weapon(it):
				continue
			var w := weapon_info(it)
			w.item_id = str(id)
			if not slots.is_empty() and not CharacterBuilder.EquipmentSlots.two_hands(it) and (slots.off != "" or slots.shield != ""):
				w.two_handed = false
			var need := Proficiency.needed_for_item(data, it)
			w.group = need
			if need != "" and not _proficient(ch, need, data):
				# "Using a weapon in which you aren't proficient negates any weapon group bonuses and
				# you treat the weapon as an improvised weapon."
				w.improvised = true
				w.reach = 5
				w.reach_min = 5
				w.name = "%s (not proficient: improvised)" % w.name
			w.mounted_only = WeaponGroups.mounted_only(need)
			# the hand this weapon leaves free is really free (older sheets don't say: not known)
			w.both_hands = not slots.is_empty() and slots.shield == "" and (slots.main == "" or slots.off == "")
			w.props = {} if w.get("improvised", false) else WeaponGroups.for_wielder(str(id), need, ch, data, func(g): return _proficient(ch, g, data))
			if id in WandProperty.IDS:
				var count := maxi(1, int(ch.items.get(id, 0)))
				var meta: Dictionary = ch.creation.get("item_meta", {}).get(id, {})
				var copies: Array
				if slots.is_empty():
					copies = WandProperty.inventory_copies(meta, count)
				else:
					var slot := "main" if slot_index == 0 else "off"
					copies = [WandProperty.held_copy(meta, count, slot, slots.main == slots.off)]
				for copy in copies:
					var wand := w.duplicate()
					wand.wand_key = "%s/%d" % [id, copy]
					wand.wand_name = WandProperty.copy_title(w.name, copy, count)
					wand.built_in = WandProperty.built_ins(meta, copy)
					out.append(wand)
				continue
			if w.has("switch_range"):
				# Two ordinary attack modes, one physical weapon. A generic Thrown Attack is separate.
				w.switch_slot = out.size()
				var missile := w.duplicate()
				missile.ranged = true
				missile.range = w.switch_range
				out.append(w)
				out.append(missile)
			else:
				out.append(w)
	if not _can_attack_unarmed(ch, slots, data):
		return out
	# Older hand-authored sheets without a proficiency list retain their original damage.
	var untrained := not ch.proficiencies.has(Proficiency.UNARMED) and (not ch.creation.is_empty() or not ch.proficiencies.is_empty())
	out.append({"name": "Unarmed", "ranged": false, "range": 5, "reach": 5, "reach_min": 5,
		"two_handed": false, "untrained_unarmed": untrained})
	return out

## Unknown loadouts retain the historical fallback. When both hands are known to be occupied,
## extra hands or Gun Martial Arts (pistols in both hands) can still allow normal unarmed attacks.
static func _can_attack_unarmed(ch: Character, slots: Dictionary, data: RulesData) -> bool:
	if slots.is_empty():
		return true
	var main := data.find("items", "itemId", str(slots.main))
	var both_hands: bool = CharacterBuilder.EquipmentSlots.two_hands(main) or (slots.main != "" and (slots.off != "" or slots.shield != ""))
	if not both_hands:
		return true
	var dual_pistols: bool = slots.shield == "" and str(slots.main).begins_with("pistol--") and str(slots.off).begins_with("pistol--")
	for index in ch.abilities:
		var ability := data.by_index(str(index))
		if ability.get("trueAbilityId", "") == "extra-arms":
			return true
		if dual_pistols and ability.get("abilityId", "") == "gun-martial-arts":
			return true
	return false


static func _proficient(ch: Character, need: String, data: RulesData) -> bool:
	var p: Array = ch.proficiencies
	if p.is_empty():
		return true       # (no proficiency list on the sheet: an old save or a hand-made character)
	if p.has(need) or (need == "Gauntlets" and p.has(Proficiency.UNARMED)):
		return true
	return p.has(Proficiency.ALL_MELEE) and Proficiency.groups(data).common_melee.has(need)


## A weapon made by an ability (Imaginary Weapon, Transmute Weapon): "works exactly like a normal
## weapon", so it keeps its group's properties if its maker is proficient.
func conjured_weapon(t: Dictionary, it: Dictionary) -> Dictionary:
	var w := weapon_info(it)
	var ch: Character = characters.get(int(t.id))
	w.item_id = str(it.get("itemId", ""))
	w.group = Proficiency.needed_for_item(rd, it)
	w.mounted_only = WeaponGroups.mounted_only(w.group)
	if ch != null and (w.group == "" or _proficient(ch, w.group, rd)):
		w.props = WeaponGroups.for_wielder(w.item_id, w.group, ch, rd, func(g): return _proficient(ch, g, rd))
	return w


## Any weapon item: plain, Channeling (staffs, wands), Specialized (guns, whips, lances) and
## Artisan (scythes, pickaxes...); not weapon attachments. (Before 0.26.1 only plain "Weapon"
## counted, so a mage with a staff fought unarmed.)
static func is_weapon(it: Dictionary) -> bool:
	var st := str(it.get("subType", ""))
	return "Weapon" in st and not "Attachment" in st


static func weapon_info(it: Dictionary) -> Dictionary:
	var nm := str(it.name)
	# Mods are optional purchases. Their text is not part of the base weapon's range.
	var txt := str(it.get("description_text", "")).get_slice("\nMods", 0)
	var w := {"name": nm, "ranged": false, "range": 5, "reach": 5, "reach_min": 5,
		"two_handed": ("two-handed" in nm.to_lower() and not ("one-handed" in nm.to_lower())) or ("/two-handed" in nm.to_lower())}
	var rm := RegEx.create_from_string("(?i)range(?::| of)\\s*(\\d+)\\s*ft").search(txt)
	w.high_ground = txt.begins_with("High Ground:")
	var wired := RegEx.create_from_string("(?i)throw this weapon up to\\s*(\\d+)\\s*ft").search(txt)
	if rm and nm.begins_with("Thrown"):
		# Switch Hit leaves the normal attacks available in melee.
		w.switch_range = int(rm.get_string(1))
	elif rm:
		w.ranged = true
		w.range = int(rm.get_string(1))
	elif wired:
		# Wired Weapon (Saboteur Thread Daggers): "You may throw this weapon up to 30ft as if it
		# was a throwing weapon." The melee attacks stay; the throw is a second, ranged mode.
		w.switch_range = int(wired.get_string(1))
	elif "Refractor" in nm:
		w.ranged = true
		w.range = 60
	if not w.ranged:
		if "counts as a polearm" in txt.to_lower() or RegEx.create_from_string("(?i)\\+5\\s*ft range on your weapon attacks").search(txt) \
				or RegEx.create_from_string("(?i)threatened range becomes (5-)?10\\s*ft").search(txt):
			w.reach = 10
			w.reach_min = 5
	if "threatened range is still 5ft" in txt.to_lower():
		w.threat_reach = 5
	# damage type: weapons are Physical; a wand fires an element (Arcane unless changed)
	w.dtype = "arcane" if "wand" in nm.to_lower() else "physical"
	# PRIVATE BUILD (inventory, fault 9): artifice guns say their damage type in their text ("Attacks
	# with this weapon deal Arcane damage", the Stun Gun's "does normal Lightning damage"); the Shock
	# Stick's Lightning only once activated, so it stays with the GM
	if "attacks with this weapon deal arcane damage" in txt.to_lower():
		w.dtype = "arcane"
	elif "does normal lightning damage" in txt.to_lower() and not "until it is activated" in txt.to_lower():
		w.dtype = "lightning"
	return w


## Dual wield (rulebook "One-Handed Weapons"): "Once on your turn when making a basic light attack
## with a One-Handed weapon, you may immediately make another light attack with the second weapon
## for 0 AP." Unarmed attacks "cannot be used to make dual wield attacks". Returns the index of the
## second weapon in the profile's list, or -1.
func dual_wield_index(t: Dictionary, used: Dictionary, kind: String) -> int:
	if kind != "light" or flag(t, "dual_used") or not active() or not is_current(t):
		return -1
	if not characters.has(int(t.id)):
		return -1       # wielded One-Handed weapons: characters only (stat-block attacks aren't weapons)
	if str(used.get("name", "")) == "Unarmed" or bool(used.get("improvised", false)):
		return -1
	var props: Dictionary = used.get("props", {})
	var ws: Array = profile(t).weapons
	if bool(used.get("two_handed", false)):
		# Twin Strike: an equipped twinblade counts as both weapons for a dual wield attack.
		return ws.find(used) if props.has("twin_strike") and Hands.known(self, t) else -1
	var seen_used := false
	for i in ws.size():
		var w: Dictionary = ws[i]
		if bool(w.get("two_handed", false)) or str(w.get("name", "")) == "Unarmed" or bool(w.get("improvised", false)) or w.get("draws_itself", false):
			continue
		if used.has("switch_slot") and w.get("switch_slot", -1) == used.switch_slot:
			continue      # melee/ranged modes belong to the same item
		if not seen_used and w == used:
			seen_used = true       # the weapon that just attacked (a second copy of it still counts)
			continue
		if str(w.get("unusable", "")) != "":
			continue
		if props.has("giant_killer") and (w.get("props", {}) as Dictionary).has("giant_killer"):
			continue      # Sling: "Cannot be dual wielded with another sling"
		return i
	return -1


# ================================================================ state helpers

func _heroic_ally_near(t: Dictionary) -> bool:
	for o in state.tokens:
		if int(o.id) != int(t.id) and str(o.get("side", "")) == str(t.get("side", "")) and alive(o) \
				and distance_ft(t, o) <= 5 and (o.get("kind", "") == "pc" or str(profile_rank(o)) in ["heroic", "boss"]):
			return true
	return false


func profile_rank(t: Dictionary) -> String:
	if characters.has(int(t.id)):
		return "pc"
	var m: Dictionary = t.get("custom", {}) if t.has("custom") else (rd.find("monsters", "monsterId", str(t.get("monster", ""))) if rd else {})
	var ty := str(m.get("type", "")).to_lower()
	return "boss" if "boss" in ty else ("grunt" if "grunt" in ty else "heroic")


func has_flag(t: Dictionary, f: String) -> bool:
	var ch: Character = characters.get(int(t.id))
	return ch != null and (profile(t).get("flags", []) as Array).has(f)


## Divine's Chosen: the damage type of the token's chosen divine ("" = none chosen).
func divine_type(t: Dictionary) -> String:
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return ""
	var bts: Array = ch.creation.get("breakthroughs", [])
	var i := bts.find("divine-s-chosen")
	var choices: Array = ch.creation.get("bt_choices", [])
	if i < 0 or i >= choices.size():
		return ""
	return str(CharacterBuilder.DIVINES.get(str(choices[i].get("divine", "")), ""))


## Mounted for abilities that need it: riding a mount, an own-mount ability, or the Arachne
## breakthrough ("you count as mounted for the purposes of abilities that require you to be
## mounted"; user's report 2026-12-03: "words", an Arachne Cavalier).
func counts_mounted(t: Dictionary) -> bool:
	if t.has("mount") or has_flag(t, "own_mount"):
		return true
	return is_arachne(characters.get(int(t.id)))


## Cait Sith Cat Form active (its lasting effect).
func in_cat_form(t: Dictionary) -> bool:
	return beast_form(t) == "cat-form"


## Animal forms and the breakthrough that frees each one ("You may use abilities like normal while
## in <form> and may use One-Handed weapon ... no longer breaks on damage"):
##   cat-form (Cait Sith) - Combat Kitty; dog-form (Cu Sith) - Combat Doggy; seal-cloak (Selkie) - Navy Seal.
const BEAST_FORMS := {"cat-form": "combat-kitty--cait-sith-", "dog-form": "combat-doggy--cu-sith-", "seal-cloak": "navy-seal--selkie-"}
const FORM_NAMES := {"cat-form": "Cat Form", "dog-form": "Dog Form", "seal-cloak": "Seal Form"}


## The animal form the token is in ("" = none).
static func beast_form(t: Dictionary) -> String:
	for e in t.get("effects", []):
		if BEAST_FORMS.has(str(e.get("id", ""))):
			return str(e.id)
	return ""


## Its breakthrough (Combat Kitty / Combat Doggy / Navy Seal) is owned.
func form_freed(t: Dictionary) -> bool:
	var f := beast_form(t)
	var ch: Character = characters.get(int(t.id))
	return f != "" and ch != null and (ch.creation.get("breakthroughs", []) as Array).has(BEAST_FORMS[f])


func has_bt(t: Dictionary, id: String) -> bool:
	var ch: Character = characters.get(int(t.id))
	return ch != null and (ch.creation.get("breakthroughs", []) as Array).has(id)


func end_form(t: Dictionary) -> void:
	var effs: Array = t.get("effects", [])
	t.effects = effs.filter(func(e): return not BEAST_FORMS.has(str(e.get("id", ""))))


## Combat Kitty: "You may use abilities like normal while in cat form and may use One-Handed weapon
## ... Your cat form no longer breaks on damage."
func combat_kitty(t: Dictionary) -> bool:
	return has_bt(t, "combat-kitty--cait-sith-")


func end_cat_form(t: Dictionary) -> void:
	end_form(t)


## Curse of Vampirism taken (a vampire PC).
func is_vampire(t: Dictionary) -> bool:
	var ch: Character = characters.get(int(t.id))
	return ch != null and (ch.creation.get("breakthroughs", []) as Array).has("curse-of-vampirism")


func active() -> bool:
	return bool(state.combat.get("active", false))


func phase() -> String:
	return str(state.combat.get("phase", ""))


func current_id() -> int:
	if not active() or phase() != "turns":
		return -1
	if int(state.combat.get("interrupt", -1)) >= 0:
		return int(state.combat.interrupt)       # a prepared action acting out of turn
	var order: Array = state.combat.order
	var i := int(state.combat.turn)
	return int(order[i]) if i >= 0 and i < order.size() else -1


func is_current(t: Dictionary) -> bool:
	return int(t.id) == current_id() or (t.has("clone_of") and int(t.clone_of) == current_id())     # a body double acts on its maker's turn


static func flag(t: Dictionary, k: String) -> bool:
	return bool(t.get(k, false))


func alive(t: Dictionary) -> bool:
	return not flag(t, "dead")


## Can act on its own turn (downed characters still can, with downed actions).
func can_act(t: Dictionary) -> bool:
	return alive(t) and not flag(t, "mortal") and not has_cond(t, "crystal_stasis") and not has_cond(t, "ice_cage")


## RP usable now: a surprised character has 0 RP until its first turn or it is attacked.
func rp_now(t: Dictionary) -> int:
	if flag(t, "surprised") or has_cond(t, "stun"):
		return 0
	if has_cond(t, "weakened"):
		return mini(1, int(t.get("rp", 0)))
	return int(t.get("rp", 0))


static func hostile(a: Dictionary, b: Dictionary) -> bool:
	return (a.side == "party" and b.side == "enemy") or (a.side == "enemy" and b.side == "party")


func speed_of(t: Dictionary) -> int:
	var s := int(t.get("speed", profile(t).get("speed", 20)))
	if characters.has(int(t.id)) and str(t.get("kind", "")) == "pc":
		var ch: Character = characters[int(t.id)]
		s = ch.speed()      # the sheet as it is now (a level-up changes it; the token's copy is from when it joined)
		if int(ch.extra.get("v", 0)) < 3:
			s += int(profile(t).get("speed_bonus", 0))    # passive speed (Fast Runner) - older sheets; v3 has it in ch.speed()
	var m := state.mount_of(t)
	if not m.is_empty():
		s = Mounts.speed_of(m)      # riding: the mount's speed, with your AP
	elif t.has("staff"):
		s = Airships.HOVER_SPEED if str(t.staff.get("mode", "aerial")) == "hover" else int(t.staff.get("speed", 20))
	if m.is_empty() and not t.has("staff"):      # on foot: "movement speed is reduced by 10" / "by 5"
		s = maxi(0, s - (10 if injured(t, "Leg Injury") else 0) - (5 if injured(t, "Foot Injury") else 0))
	if t.has("grabbing"):
		s /= 2      # Grab Ally: half speed while holding a downed ally
	if (flag(t, "disengage") or has_cond(t, "feinted_by_me")) and has_flag(t, "scurry"):
		s += 10     # Scurry Away: +10 ft after Disengage
	if has_cond(t, "horse_legs"):
		s = maxi(s, 50)      # Horse Elixir: your speed becomes 50 ft
	if has_flag(t, "tiny_walk") and not is_flying(t) and state.mount_of(t).is_empty() and not has_flag(t, "hover"):
		s = mini(s, 5)       # Tiny Pixie: "When walking (and not hovering or flying)" speed 5 ft - a pixie's
		                     # passive Hover (Trait II) means it isn't walking
	if in_deep_water(t) and swim_speed(t, s) > 0:
		s = swim_speed(t, s)     # swimming: the swim speed replaces the walking speed
	elif beast_form(t) == "seal-cloak" and state.mount_of(t).is_empty() and not is_flying(t):
		s = mini(s, 5)       # Seal Form: "your land speed is reduced to 5"
	if has_cond(t, "fly") and cond_value(t, "fly") == 2 and state.mount_of(t).is_empty():
		s *= 2               # Fly (spell): "their movement speed is doubled while flying"
	if has_cond(t, "horse_step"):
		s += 30              # Horse Step Acceleration: "+30 movement speed"; its Line Movement is in TableState.reach_for
	s += cond_value(t, "speed_up")      # Speed Potion, Rabbit Elixir
	s += 5 * cond_value(t, "windflow")  # Plume Treading Art
	return s / 2 if has_cond(t, "slow") else s


## Feet between two tokens' nearest squares (adjacent = 5 ft, same square = 0).
func distance_ft(a: Dictionary, b: Dictionary, a_cell = null, flat := false) -> int:
	var ac: Vector2i = a_cell if a_cell != null else TableState.cell_of(a)
	var an := BattleMap.size_cells(a.size)
	var bc := TableState.cell_of(b)
	var bn := BattleMap.size_cells(b.size)
	var gx := maxi(0, maxi(bc.x - (ac.x + an - 1), ac.x - (bc.x + bn - 1)))
	var gy := maxi(0, maxi(bc.y - (ac.y + an - 1), ac.y - (bc.y + bn - 1)))
	# height (user's choice 2026-12-03): flying altitude and depth under water count, in 5 ft steps
	var az := z_of(a) / BattleMap.FEET
	var bz := z_of(b) / BattleMap.FEET
	var gz := 0 if flat else maxi(0, maxi(bz - (az + an - 1), az - (bz + bn - 1)))
	return maxi(maxi(gx, gy), gz) * BattleMap.FEET


# ================================================================ conditions

func conds(t: Dictionary) -> Dictionary:
	return t.get("conditions", {})


func has_cond(t: Dictionary, n: String) -> bool:
	return conds(t).has(n)


func cond_value(t: Dictionary, n: String) -> int:
	return int(conds(t).get(n, {}).get("value", 0))


static func cond_label(n: String, value: int) -> String:
	var l: String = CONDITIONS.get(n, n.capitalize())
	return l.replace("X", str(value))


## Durations. {} = until removed or the end of the encounter.
func until_start_of(id: int) -> Dictionary:
	return {"when": "start", "who": id, "count": 1}


func until_end_of_this(id: int) -> Dictionary:
	return {"when": "end", "who": id, "count": 1}


## "until the end of the target's next turn": if it is the target's turn now, that's two ends away.
func until_end_of_next(id: int) -> Dictionary:
	return {"when": "end", "who": id, "count": 2 if current_id() == id else 1}


func until_text(u: Dictionary) -> String:
	if u.is_empty():
		return ""
	var who := str(state.token(int(u.who)).get("name", "?"))
	var nxt: bool = int(u.count) > 1 or u.when == "start" or int(u.who) != current_id()
	return " until the %s of %s's %sturn" % [u.when, who, "next " if nxt else ""]


func add_condition(t: Dictionary, n: String, value := 0, until := {}, source := -1, replace := false, inherit_keep := true) -> Array[String]:
	var lines: Array[String] = []
	var c: Dictionary = t.get("conditions", {})
	if not replace and c.has(n) and absi(int(c[n].get("value", 0))) > absi(value) and not STACKING_CONDS.has(n):
		lines.append("   %s keeps the stronger %s." % [t.name, cond_label(n, int(c[n].value))])
		return lines      # a weaker copy doesn't replace a stronger one (Burning 3 then Burning 1 stays 3)
	for tc in DamageTypes.TYPE_IMMUNE:
		if c.has(tc) and n in DamageTypes.TYPE_IMMUNE[tc]:
			lines.append("   %s is immune to %s (%s)." % [t.name, n.capitalize(), cond_label(tc, 0)])
			return lines
	if n in ["petrified", "calcification"] and has_flag(t, "petrify_immune"):
		# Stoneskin: "You are immune to Petrification" (Calcification is "partial petrification").
		# Statue Form still works: it is the Nio's own transformation, not a petrifying effect.
		lines.append("   %s is immune to petrification (Stoneskin)." % t.name)
		return lines
	if n in ["stun", "root", "fear"] and source >= 0 and hostile(state.token(int(source)), t) and t.has("hp"):
		if (t.get("rage_immune", []) as Array).has(n) and has_cond(t, "rage"):
			lines.append("   %s is immune to %s while raging (Break Free)." % [t.name, n.capitalize()])
			return lines
		if not has_cond(t, "rage") and Abilities.new(self).list_for(t).any(func(cd): return str(cd.id) == "break-free"):
			# Break Free: into Rage Stance for free, immune to this for the Rage
			c["rage"] = {"value": 0, "until": {}, "source": int(t.id)}
			var ri: Array = t.get("rage_immune", [])
			ri.append(n)
			t.rage_immune = ri
			lines.append("   %s Breaks Free: enters Rage Stance, immune to %s." % [t.name, n.capitalize()])
			return lines
	if has_cond(t, "immune_neg") and (MIND_CONDS.has(n) or PHYSICAL_CONDS.has(n)):
		var left := cond_value(t, "immune_neg") - 1     # Immunity Elixir: the next 3 negative effects
		if left <= 0:
			c.erase("immune_neg")
		else:
			c.immune_neg.value = left
		lines.append("   %s's Immunity Elixir negates %s." % [t.name, n.capitalize()])
		return lines
	if STACKING_CONDS.has(n):
		for other in STACKING_CONDS:   # the "Stacking" keyword: stacks of one thing at a time
			if other != n and c.has(other):
				c.erase(other)
				lines.append("   %s loses their %s stacks (Stacking: one kind at a time)." % [t.name, str(other).capitalize()])
	if DamageTypes.TYPE_CONDS.has(n):
		for other in DamageTypes.TYPE_CONDS:   # the "Type" keyword: one type at a time
			if other != n and c.has(other):
				c.erase(other)
				lines.append("   %s's %s is replaced." % [t.name, cond_label(other, 0)])
	if n == "daze" and has_flag(t, "thick_skull") and source >= 0 and int(source) != int(t.id):
		var src := state.token(int(source))
		var sv := save_roll(t, potency_of(src if not src.is_empty() else t))
		lines.append(sv.text)
		if sv.success:
			lines.append("   %s's thick skull shrugs off the Daze." % t.name)
			return lines
	if n == "daze":
		if c.has("daze"):
			lines.append("   %s is immune to Daze right now." % t.name)
			return lines
		if int(t.get("ap", 0)) > 0:
			t.ap = int(t.ap) - 1
			lines.append("   %s is Dazed and loses 1 AP." % t.name)
		else:
			t.daze_next = true
			lines.append("   %s is Dazed: 1 less AP at the start of their next turn." % t.name)
		if until.is_empty():
			until = until_end_of_next(int(t.id))
	if n == "stun":
		t.ap = 0
	if n == "prone":
		t.prone = true
		lines.append("   %s falls prone." % t.name)
		return lines
	if n == "play_dead":
		t.play_dead = true
	if n == "disarmed":
		lines.append_array(Hands.disarm(self, t))
	var keep := inherit_keep and bool(c.get(n, {}).get("keep", false))
	if keep:
		until = {}
	c[n] = {"value": value, "until": until, "source": source}
	if keep:
		c[n].keep = true
	t.conditions = c
	if n != "daze":
		lines.append("   %s: %s%s." % [t.name, cond_label(n, value), until_text(until)])
	return lines


func remove_condition(t: Dictionary, n: String) -> void:
	var c: Dictionary = t.get("conditions", {})
	c.erase(n)
	if n == "play_dead":
		t.erase("play_dead")
	t.conditions = c


## Count down durations tied to the start / end of token `id`'s turn.
func _tick(id: int, when: String) -> Array[String]:
	var lines: Array[String] = []
	for t in state.tokens:
		var c: Dictionary = t.get("conditions", {})
		for n in c.keys():
			var u: Dictionary = c[n].get("until", {})
			if u.is_empty() or int(u.who) != id or str(u.when) != when:
				continue
			u.count = int(u.count) - 1
			if int(u.count) <= 0:
				var label := cond_label(n, int(c[n].get("value", 0))).get_slice(" (", 0)
				remove_condition(t, n)
				lines.append("   [color=#7a6446]%s: %s ends.[/color]" % [t.name, label])
	return lines


## Song / aura bonuses reaching `t` from active effects on its side (the singer included).
func aura_bonus(t: Dictionary, stat: String) -> int:
	var total := 0
	for a in state.tokens:
		if not alive(a) or flag(a, "downed") or a.side != t.side:
			continue
		for e in a.get("effects", []):
			var au: Dictionary = e.get("aura", {})
			if au.get("stat", "") == stat and distance_ft(a, t) <= int(au.get("radius", 0)):
				total += int(au.get("value", 0))
	return total


func evasion_of(t: Dictionary) -> int:
	var sd := _shared_defender(t)
	if not sd.is_empty():
		return evasion_of(sd)      # Shared Defense: the mount uses its rider's defenses
	var p := profile(t)
	var w := (2 if injured(t, "Wound Injury") else 0) - (10 if has_cond(t, "burrowed") else 0)
	return int(p.evasion) - cond_value(t, "stagger") + cond_value(t, "evasion_up") + aura_bonus(t, "evasion") - w


func dodge_of(t: Dictionary) -> int:
	var p := profile(t)
	if has_cond(t, "root"):
		return 13 + int(p.agility) - cond_value(t, "stagger")
	var sd := _shared_defender(t)
	if not sd.is_empty():
		return dodge_of(sd)
	return evasion_of(t) + int(p.dodge) - int(p.evasion) + (10 if has_cond(t, "burrowed") else 0)


## Shared Defense: a mount within 120 ft of its rider (who has the ability) defends with the rider's numbers.
func _shared_defender(t: Dictionary) -> Dictionary:
	if str(t.get("kind", "")) != "mount":
		return {}
	var r := state.token(int(t.get("rider", t.get("last_rider", -1))))
	if r.is_empty() or not has_flag(r, "shared_defense") or distance_ft(r, t) > 120:
		return {}
	return r


func guard_of(t: Dictionary) -> int:
	if has_cond(t, "all_out"):
		return 0          # Esoteric Art: All Out
	var lender := state.token(int(conds(t).get("armor_shared", {}).get("source", -1)))
	if not lender.is_empty() and int(lender.id) != int(t.id):
		return maxi(guard_of_base(t), guard_of(lender))      # Share Armor: your ally's armour
	var sd := _shared_defender(t)
	if not sd.is_empty():
		return guard_of(sd)
	return maxi(0, int(profile(t).guard) - cond_value(t, "sunder") + cond_value(t, "guard_up"))


func guard_of_base(t: Dictionary) -> int:
	return maxi(0, int(profile(t).guard) - cond_value(t, "sunder") + cond_value(t, "guard_up"))


func block_of(t: Dictionary) -> int:
	if has_cond(t, "all_out"):
		return 0
	if has_cond(t, "block_up"):
		return block_of_plain(t) + cond_value(t, "block_up")
	return block_of_plain(t)


func block_of_plain(t: Dictionary) -> int:
	if has_cond(t, "all_out"):
		return 0
	var lender := state.token(int(conds(t).get("armor_shared", {}).get("source", -1)))
	if not lender.is_empty() and int(lender.id) != int(t.id):
		return maxi(int(profile(t).block), block_of(lender))
	var sd := _shared_defender(t)
	if not sd.is_empty():
		return block_of(sd)
	return maxi(0, int(profile(t).block) - cond_value(t, "sunder") + cond_value(t, "guard_up"))


func max_ap_now(t: Dictionary) -> int:
	var m := int(profile(t).max_ap) - (1 if injured(t, "Head Injury") else 0)
	if has_cond(t, "stun"):
		return 0
	if has_cond(t, "weakened"):
		m = mini(m, 2)
	if has_cond(t, "shaken"):
		m -= 1
	m += cond_value(t, "empowered")       # Empower Beast: +2 max AP and AP recovery
	if has_cond(t, "all_out"):
		m += 2
	return maxi(0, m)


## Save: 2d10 + Toughness against a Potency (ties pass, as Checks.save).
# ================================================================ light and vision
## The scene's light (state.light): bright = everyone sees; dim (weak light, a moon) = ordinary
## eyes see 30 ft; dark = only lit squares. Light sources: glowing tokens (Hearthlight 30 ft, Solar
## Radiance 60 ft sunlight, a lit torch...). Magical Darkness zones (dark: true) put out light and
## blind those inside without darkvision. Darkvision sees 60 ft in the dark; Nightvision 120 ft with
## any weak light; Thermal Vision 120 ft of warm bodies, even hiding ones (not magical concealment).

func light_radius(t: Dictionary) -> int:
	var r := cond_value(t, "glowing")
	if has_flag(t, "solar"):
		r = maxi(r, int(t.get("solar_radius", 60)))
	return r


func _los_zone(c: Vector2i) -> bool:
	for z in state.zones:
		if (bool(z.get("dark", false)) or bool(z.get("blocks_los", false))) and zone_cells(z).has(c):
			return true
	return false


func in_magic_dark(c: Vector2i) -> bool:
	for z in state.zones:
		if bool(z.get("dark", false)) and zone_cells(z).has(c):
			return true
	return false


func lit(c: Vector2i) -> bool:
	if in_magic_dark(c):
		return false
	if state.light == "bright":
		return true
	for o in state.tokens:
		var r := light_radius(o)
		if r > 0 and alive(o) and distance_ft(o, {"cell": [c.x, c.y], "size": "Medium"}) <= r and not in_magic_dark(TableState.cell_of(o)):
			return true
	return false


## Enduring Warmth (30 ft around its owner) and Warm Together (a hug) keep the cold off.
# ================================================================ water and the air
## User's design 2026-12-03 (the rulebook only has swim speeds from abilities, Flight's 20 ft drop
## and "drowning" as true damage): shallow water = difficult terrain; deep water has a depth (map
## depth_at); a creature in it swims at its swim speed, or at half speed without one (deep water
## costs double) and makes an Athletics (Swimming) check at the end of its turn or sinks 5 ft.
## t.depth = feet under the surface, t.elev = feet in the air; both count in distance_ft (5 ft
## steps), and each 5 ft up or down costs 5 ft of movement (change_height). Under water you hold
## your breath for 3 + Toughness rounds, then take 10 true damage a round.
const BREATH_BASE := 3
const DROWN_DAMAGE := 10
const GLIDE_RATE := 15
const FLIGHT_DROP := 20


## Flying: a flag (Falcon Elixir, flying mount), the Fly condition (Flight trait, Fly spell), riding
## an Aerial Staff, or an airship that hasn't crashed (edge cases round 4: the staff "is considered an
## airship", and airships are "large floating ships").
func is_flying(t: Dictionary) -> bool:
	if bool(t.get("flying", false)) or has_cond(t, "fly") or t.has("staff"):
		return true
	if str(t.get("kind", "")) == "airship" and not bool(t.get("dead", false)):
		return true
	var m := state.mount_of(t)
	return not m.is_empty() and bool(m.get("flying", false))


## Height relative to the ground under it: + in the air, - under water (a rider: its mount's).
func z_of(t: Dictionary) -> int:
	var m := state.mount_of(t)
	var src: Dictionary = m if not m.is_empty() else t
	return int(src.get("elev", 0)) - int(src.get("depth", 0)) + state.deck_elev(src)


## Hover (passive trait, Pixie Flight, the Fly spell): up to 5 ft up you're hovering, not flying.
func hovers(t: Dictionary) -> bool:
	return has_flag(t, "hover") or (has_cond(t, "fly") and cond_value(t, "fly") >= 1)


## A valid "target must be Flying" target: flying above the 5 ft a hoverer floats at (Hover: "While
## hovering, you are not an eligible target for abilities that require a target to be flying").
func flying_target(t: Dictionary) -> bool:
	return is_flying(t) and not (hovers(t) and z_of(t) <= BattleMap.FEET)


## Brought down to the ground: no altitude, flight over (Falcon Elixir flag, Flight / Fly condition;
## an Aerial Staff lands and is stowed).
func ground(t: Dictionary) -> void:
	t.erase("elev")
	t.erase("gliding")
	t.erase("flying")
	t.erase("staff")
	remove_condition(t, "fly")
	remove_condition(t, "jumping")


## Glide: 15 ft lower each round; at the ground it lands with no fall damage and Glide ends.
func glide_down(t: Dictionary, all_the_way := false) -> Array[String]:
	var lines: Array[String] = []
	if not bool(t.get("gliding", false)):
		return lines
	t.elev = 0 if all_the_way else int(t.get("elev", 0)) - GLIDE_RATE
	if int(t.elev) > 0 and has_cond(t, "glide"):
		lines.append("   %s glides down to %d ft." % [t.name, int(t.elev)])
		return lines
	t.erase("elev")
	t.erase("gliding")
	remove_condition(t, "glide")
	lines.append("   %s glides to the ground: no fall damage (Glide ends)." % t.name)
	settle_depth(t)
	return lines


## Out of the air (downed, thrown from a flying mount): down to the ground under it, with fall damage
## for the height (rulebook: falling "naturally or through being targeted by an ability"; Glide and
## Graceful Landing still soften it). `feet` < 0: its own altitude.
func fall_from_air(t: Dictionary, feet := -1, jumped := false) -> Array[String]:
	var lines: Array[String] = []
	var h := feet if feet >= 0 else int(t.get("elev", 0))
	ground(t)
	if h > 0:
		lines.append("   %s falls %d ft%s." % [t.name, h, " (jumping off: counts 30 ft lower)" if jumped else ""])
		lines.append_array(fall_damage(t, h, jumped))
	settle_depth(t)
	return lines


## Off the mount: "forcefully dismounted" (a forced move on the rider alone, a slain mount, a downed
## rider) or jumping off in the air. `stay`: on its own square (a slain mount: "knocked prone in their
## square"); else the nearest free square. From a flying mount in the air the rider falls its height;
## the mount stays up where it is (it takes no actions of its own).
func throw_rider(r: Dictionary, why: String, stay := false, prone := false, jumped := false) -> Array[String]:
	var lines: Array[String] = []
	var m := state.mount_of(r)
	if m.is_empty():
		return lines
	var h := int(m.get("elev", 0))
	r.erase("mount")
	m.erase("rider")
	if not stay:
		var spot := state.free_cell_near(TableState.cell_of(m), BattleMap.size_cells(str(r.size)))
		r.cell = [spot.x, spot.y]
	lines.append("   %s comes off %s (%s)." % [r.name, m.name, why])
	if h > 0:
		lines.append_array(fall_from_air(r, h, jumped))
	if prone and not flag(r, "prone"):
		r.prone = true
		lines.append("   %s falls prone." % r.name)
	return lines


## Ground under a square for falls: raised / sunken ground and wall tops.
func floor_at(c: Vector2i) -> int:
	return state.height_at(c)


## Forced movement (knockbacks, pulls, Push): may `t` be moved one square on to `nxt`? Something in
## the way blocks it; so does a rise of 10 ft or more (a cliff face, like a wall) for anyone not in
## the air. A rider moves alone (it is thrown from the saddle when the move ends).
func forced_step_ok(t: Dictionary, nxt: Vector2i) -> bool:
	var n := BattleMap.size_cells(str(t.size))
	var m := state.mount_of(t)
	if not state.can_place(int(t.id), nxt, n):
		return false
	var rise := floor_at(nxt) - floor_at(TableState.cell_of(t))
	if rise >= 10 and z_of(t) < rise and not (is_flying(t) and m.is_empty()) and TableState.deck_of(t) < 0:
		return false
	return true


## After a forced move from `from_cell`: a rider moved alone is thrown from the saddle; a moved mount
## carries its rider; off a ledge / into a pit = fall damage for the drop (knocked off, not jumping:
## the full distance); into deep water = at the surface (or clamped to the new bottom); a grapple
## ends when the two are pulled more than 5 ft apart.
func forced_moved(t: Dictionary, from_cell: Vector2i, why := "forced movement") -> Array[String]:
	var lines: Array[String] = []
	if TableState.cell_of(t) == from_cell:
		return lines
	if TableState.deck_of(t) >= 0 or not state.airship_at(TableState.cell_of(t)).is_empty():
		var rd_ := state.rider_of(t)
		if not rd_.is_empty():
			rd_.cell = (t.cell as Array).duplicate()
		lines.append_array(deck_check(t, false))      # on / off an airship's deck
		lines.append_array(_grapple_apart(t))
		return lines
	var drop := floor_at(from_cell) - floor_at(TableState.cell_of(t))
	if not state.mount_of(t).is_empty():
		var m := state.mount_of(t)
		var h := int(m.get("elev", 0))
		var at := TableState.cell_of(t)
		r_off(t)
		lines.append("   %s is forced off %s (%s)." % [t.name, m.name, why])
		if state.cells_of(m).has(at):
			at = state.free_cell_near(at, BattleMap.size_cells(str(t.size)))      # still over the mount: the nearest free square
		t.cell = [at.x, at.y]
		drop = floor_at(from_cell) - floor_at(at) + h
	var rider := state.rider_of(t)
	if not rider.is_empty():
		rider.cell = (t.cell as Array).duplicate()
	var air := is_flying(t) and state.mount_of(t).is_empty() and int(t.get("elev", 0)) > 0
	if drop >= 10 and not air and not (is_flying(t) and hovers(t)):
		lines.append("   %s is knocked off a %d ft drop." % [t.name, drop])
		for who in ([t, rider] if not rider.is_empty() else [t]):
			lines.append_array(fall_damage(who, drop))
	settle_depth(t)
	if in_deep_water(t) and not is_flying(t) and int(t.get("depth", 0)) == 0:
		lines.append("   %s is in deep water." % t.name)
	lines.append_array(_grapple_apart(t))
	return lines


func _grapple_apart(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for key in ["grappled_by", "grappling"]:
		var g := state.token(int(t.get(key, -1))) if t.has(key) else {}
		if not g.is_empty() and distance_ft(t, g) > BattleMap.FEET:
			lines.append_array(release_grapple(g if key == "grappled_by" else t, "pulled apart"))
	return lines


# ================================================================ airship decks
## User's design 2026-12-03. Tokens stand on a deck (aboard = ship id) and go where it goes; the
## deck is the ship's height. Step on from within 5 ft of the deck's height; walking off is a jump
## (rulebook: the fall counts 30 ft lower), being knocked off is the full fall; a flyer just flies
## off at that height. At 0 HP the ship crashes and everyone aboard falls the full height with it.
## A pilot at the helm steers it: the ship's own speed (the pilot's buffs don't apply: "an Aerial
## Staff is considered an airship ... does not benefit from things such as movement speed buffs on
## yourself"), one movement action (1 AP) per move, straight lines, the turn rating for a move more
## than 180 degrees from the last (the Aerial Staff rules: no written rules for big ships yet).

func _pair_of(t: Dictionary) -> Array:
	var out := [t]
	for o in [state.mount_of(t), state.rider_of(t)]:
		if not (o as Dictionary).is_empty():
			out.append(o)
	return out


## After any move (voluntary: walking off is a jump; false = knocked off, the full fall).
func deck_check(t: Dictionary, voluntary := true) -> Array[String]:
	var lines: Array[String] = []
	if str(t.get("kind", "")) == "airship" or bool(t.get("dead", false)) or not t.has("cell"):
		return lines
	var pair := _pair_of(t)
	var m := state.mount_of(t)
	var body: Dictionary = m if not m.is_empty() else t      # the one whose height counts
	var cur := TableState.deck_of(body)
	var ship := state.airship_at(TableState.cell_of(body))
	if cur >= 0:
		if not ship.is_empty() and int(ship.id) == cur:
			return lines
		var old := state.token(cur)
		var h := int(old.get("elev", 0))
		for p in pair:
			p.erase("aboard")
		if is_flying(t):
			body.elev = int(body.get("elev", 0)) + h
			lines.append("   %s flies off %s's deck (%d ft up)." % [t.name, old.get("name", "the airship"), int(body.elev)])
			return lines
		lines.append("   %s %s %s's deck." % [t.name, "steps off" if voluntary else "is knocked off", old.get("name", "the airship")])
		if h > 0:
			for p in pair:
				lines.append_array(fall_damage(p, h, voluntary))
		settle_depth(body)
		return lines
	if ship.is_empty() or absi(z_of(body) - int(ship.get("elev", 0))) > BattleMap.FEET:
		return lines      # under the ship, or too far above / below its deck
	var keep_elev := int(body.get("elev", 0))
	for p in pair:
		p.aboard = int(ship.id)
	body.erase("elev")
	body.erase("depth")
	var n := BattleMap.size_cells(str(body.size))
	if not state.can_place(int(body.id), TableState.cell_of(body), n):
		var fc := state.deck_free_cell(ship, TableState.cell_of(body), n, int(body.id))
		if fc == Vector2i(-1, -1):
			for p in pair:
				p.erase("aboard")
			if keep_elev > 0:
				body.elev = keep_elev
			lines.append("   No room on %s's deck." % ship.name)
			return lines
		for p in pair:
			p.cell = [fc.x, fc.y]
	lines.append("   %s boards %s (deck %d ft up)." % [t.name, ship.name, int(ship.get("elev", 0))])
	return lines


## At 0 HP: "the airship can no longer fly and crashes onto the ground". Everyone aboard falls
## the full height with it (user's design); anyone left overlapping a creature on the ground is
## shunted to the closest free space (rulebook Creature Sizes).
func crash_ship(ship: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var h := int(ship.get("elev", 0))
	ship.erase("elev")
	var crew := state.aboard(ship)
	for p in crew:
		p.erase("aboard")
	for p in crew:
		if h > 0 and alive(p):
			lines.append("   %s falls %d ft with the wreck." % [p.name, h])
			lines.append_array(fall_damage(p, h))
		if not state.mount_of(p).is_empty():
			continue      # a rider stays on its mount
		var n := BattleMap.size_cells(str(p.size))
		if not state.can_place(int(p.id), TableState.cell_of(p), n):
			var at := _nearest_place(p)
			p.cell = [at.x, at.y]
			var rd_ := state.rider_of(p)
			if not rd_.is_empty():
				rd_.cell = (p.cell as Array).duplicate()
			lines.append("   %s is shunted to the nearest free space." % p.name)
	return lines


func _nearest_place(t: Dictionary) -> Vector2i:
	var c := TableState.cell_of(t)
	var n := BattleMap.size_cells(str(t.size))
	for r in range(1, maxi(state.map.width, state.map.height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and state.can_place(int(t.id), c + Vector2i(dx, dy), n):
					return c + Vector2i(dx, dy)
	return c


func helm_cell(ship: Dictionary) -> Vector2i:
	var h: Array = ship.get("helm", [0, 0])
	return TableState.cell_of(ship) + Vector2i(int(h[0]), int(h[1]))


## The ship this token can steer (standing on its helm square), or {}.
func piloting(t: Dictionary) -> Dictionary:
	var ship := state.token(TableState.deck_of(t)) if TableState.deck_of(t) >= 0 else {}
	if ship.is_empty() or bool(ship.get("dead", false)) or TableState.cell_of(t) != helm_cell(ship):
		return {}
	return ship


## Steer: `dir` one of the 8 directions, `dist` ft along it, `dz` ft up (+) / down (-).
## {ok, why, ap, limit}
func steer_check(t: Dictionary, dir: Vector2i, dist: int, dz: int) -> Dictionary:
	var r := {"ok": false, "why": "", "ap": 0, "limit": 0}
	var ship := piloting(t)
	if ship.is_empty():
		r.why = "stand at the helm to steer"
		return r
	var speed := int(ship.get("speed", 0))
	if speed <= 0:
		r.why = "the GM hasn't given this ship a speed"
		return r
	var limit := speed
	var ld: Array = ship.get("last_dir", [0, 0])
	var last := Vector2(float(ld[0]), float(ld[1]))
	if int(ship.get("turn", 0)) > 0 and dist > 0:
		limit = Airships.turn_speed(last, Vector2(dir), speed, int(ship.turn))
	r.limit = limit
	var feet := maxi(dist, absi(dz))
	if feet <= 0:
		r.why = "no move"
		return r
	if feet > limit:
		r.why = "too far: %d ft this move%s" % [limit, " (turning back: the turn rating)" if limit < speed else ""]
		return r
	if int(ship.get("elev", 0)) + dz < 0:
		r.why = "that's below the ground"
		return r
	var dest := TableState.cell_of(ship) + dir * (dist / BattleMap.FEET)
	for f in state.map.footprint(dest, BattleMap.size_cells(str(ship.size))):
		if not state.map.in_bounds(f):
			r.why = "off the map"
			return r
	if active():
		if not is_current(t):
			r.why = "not their turn"
			return r
		if int(t.get("ap", 0)) < 1:
			r.why = "needs 1 AP (a movement action)"
			return r
		r.ap = 1
	r.ok = true
	return r


func steer(t: Dictionary, dir: Vector2i, dist: int, dz: int) -> Array[String]:
	var lines: Array[String] = []
	var ck := steer_check(t, dir, dist, dz)
	if not ck.ok:
		lines.append("   %s can't steer: %s." % [t.name, ck.why])
		return lines
	var ship := piloting(t)
	if int(ck.ap) > 0:
		spend_ap(t, int(ck.ap))
	var step := dir * (dist / BattleMap.FEET)
	for p in [ship] + state.aboard(ship):
		var c := TableState.cell_of(p) + step
		p.cell = [c.x, c.y]
	ship.elev = int(ship.get("elev", 0)) + dz
	if int(ship.elev) <= 0:
		ship.erase("elev")
	if dist > 0:
		ship.last_dir = [dir.x, dir.y]
	lines.append("[b]%s[/b] steers %s %d ft%s (now %d ft up%s)." % [t.name, ship.name, dist,
		(", %s %d ft" % ["up" if dz > 0 else "down", absi(dz)]) if dz != 0 else "", int(ship.get("elev", 0)),
		", 1 AP" if int(ck.ap) > 0 else ""])
	return lines


func r_off(r: Dictionary) -> void:
	var m := state.mount_of(r)
	r.erase("mount")
	if not m.is_empty():
		m.erase("rider")


## Flight: "When you end any movement within 5ft of the ground, Flight ends" - the Flight trait's
## Fly condition only; hovering flyers (Pixie Flight, the Fly spell) and the Falcon Elixir stay up.
func end_low_flight(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if has_cond(t, "fly") and cond_value(t, "fly") == 0 and not hovers(t) and int(t.get("elev", 0)) <= BattleMap.FEET:
		remove_condition(t, "fly")
		t.erase("elev")
		lines.append("   %s lands (Flight ends within 5 ft of the ground)." % t.name)
	return lines


## Whether this token's character took a breakthrough (by breakthroughId).
func has_breakthrough(t: Dictionary, id: String) -> bool:
	var ch: Character = characters.get(int(t.get("id", -1)))
	return ch != null and (ch.creation.get("breakthroughs", []) as Array).has(id)


## Escape power needed to break this grappler's hold: 8, or 10 against a Girtablilu's pincers.
func grapple_escape_for(grappler: Dictionary) -> int:
	return 10 if not grappler.is_empty() and has_breakthrough(grappler, "girtablilu--scorpionfolk-") else GRAPPLE_ESCAPE


## Arachne or Girtablilu: a Large second body that counts as mounted (Character.BIG_FORMS).
static func is_arachne(ch: Character) -> bool:
	return Character.has_big_form(ch)


func in_deep_water(t: Dictionary) -> bool:
	if int(t.get("elev", 0)) > 0 or not state.mount_of(t).is_empty() or not t.has("cell") or TableState.deck_of(t) >= 0:
		return false
	return state.map.depth_at(TableState.cell_of(t)) > 0


## Swim speed (0 = none): Seal Form 80; Aquatic Fae 30; Water II type twice your speed; Amphibious,
## Shark Elixir and Horse Fins your speed; Current Fins 20 (25 with Powerful Fins).
func swim_speed(t: Dictionary, land := -1) -> int:
	if land < 0:
		land = int(t.get("speed", profile(t).get("speed", 20)))
	var sw := 0
	if beast_form(t) == "seal-cloak":
		sw = maxi(sw, 80)
	if has_cond(t, "water_type"):
		sw = maxi(sw, land * 2)
	if has_flag(t, "aquatic_30"):
		sw = maxi(sw, 30)
	if has_flag(t, "swimmer") or has_cond(t, "shark") or "aquatic" in str(_type_of(t)).to_lower():
		sw = maxi(sw, land)
	if has_cond(t, "fins"):
		sw = maxi(sw, cond_value(t, "fins"))
	return sw


## Breathes (or holds its breath for hours) under water: Water II type, Shark Elixir, Amphibious
## ("up to an hour"), Seal Form ("up to 2 hours"), no need to breathe (Mana Eater), aquatic monsters.
func water_breather(t: Dictionary) -> bool:
	return has_cond(t, "water_type") or has_cond(t, "shark") or has_cond(t, "air_supply") or has_flag(t, "long_breath") or has_flag(t, "mana_eater") \
		or beast_form(t) == "seal-cloak" or "aquatic" in str(_type_of(t)).to_lower()


func breath_limit(t: Dictionary) -> int:
	return BREATH_BASE + maxi(0, int(profile(t).get("toughness", 0)))


## Start of a turn: under water you use a round of breath; past the limit you drown.
func breath_tick(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if int(t.get("depth", 0)) <= 0 or not alive(t):
		t.erase("breath")
		return lines
	if water_breather(t):
		return lines
	t.breath = int(t.get("breath", 0)) + 1
	var lim := breath_limit(t)
	if int(t.breath) > lim:
		lines.append("   %s is drowning (%d ft under, out of breath):" % [t.name, int(t.depth)])
		lines.append_array(apply_damage(t, DROWN_DAMAGE, true, "true"))
	else:
		lines.append("   %s holds their breath (%d / %d rounds, %d ft under)." % [t.name, int(t.breath), lim, int(t.depth)])
	return lines


## How deep this creature can go here (the bottom is one body-height above the floor).
func max_depth(t: Dictionary) -> int:
	return maxi(0, state.map.depth_at(TableState.cell_of(t)) - BattleMap.FEET * BattleMap.size_cells(t.size))


## Feet of movement a height change costs: 5 per 5 ft, double for a non-swimmer in water.
func height_cost(t: Dictionary, delta: int) -> int:
	var ft := absi(delta)
	if not is_flying(t) and in_deep_water(t) and swim_speed(t) <= 0:
		ft *= 2
	return ft


## Can this creature go `delta` feet up (+) or down (-) now? {ok, why, ap}
func height_check(t: Dictionary, delta: int) -> Dictionary:
	var r := {"ok": false, "why": "", "ap": 0}
	if delta == 0:
		r.why = "no change"
		return r
	var wet := in_deep_water(t) and (int(t.get("depth", 0)) > 0 or (delta < 0 and int(t.get("elev", 0)) <= 0))
	var mt := state.mount_of(t)
	var air_src: Dictionary = mt if not mt.is_empty() else t      # a rider flies its mount up and down
	if not mt.is_empty() and not is_flying(t) and in_deep_water(mt):
		r.why = "a ridden mount stays at the surface (dismount to dive)"
		return r
	if is_flying(t) and not wet:
		if delta < 0 and int(air_src.get("elev", 0)) + delta < 0:
			r.why = "that's below the ground"
			return r
	elif in_deep_water(t):
		var nd := int(t.get("depth", 0)) - delta
		if nd < 0 and is_flying(t) and int(t.get("depth", 0)) == 0:
			pass      # a flyer resting on the water takes off
		elif nd < 0:
			r.why = "already at the surface (fly to go higher)" if not is_flying(t) else "surface first (%d ft under)" % int(t.get("depth", 0))
			return r
		if nd > max_depth(t):
			r.why = "the bottom is %d ft down here" % max_depth(t)
			return r
	else:
		r.why = "only flying or swimming creatures change height"
		return r
	if active():
		if not is_current(t):
			r.why = "not their turn"
			return r
		if has_cond(t, "root"):
			r.why = "rooted"
			return r
		r.ap = BattleMap.move_actions(height_cost(t, delta), speed_of(t))
		if r.ap > int(t.get("ap", 0)):
			r.why = "needs %d AP" % r.ap
			return r
	r.ok = true
	return r


func change_height(t: Dictionary, delta: int) -> Array[String]:
	var lines: Array[String] = []
	var ck := height_check(t, delta)
	if not ck.ok:
		lines.append("   %s can't: %s." % [t.name, ck.why])
		return lines
	if active() and int(ck.ap) > 0:
		spend_ap(t, int(ck.ap))
	var under := int(t.get("depth", 0)) > 0 or (delta < 0 and int(t.get("elev", 0)) <= 0 and in_deep_water(t))
	if is_flying(t) and not under:
		var m := state.mount_of(t)
		var who: Dictionary = m if not m.is_empty() else t
		who.elev = int(who.get("elev", 0)) + delta
		if int(who.elev) <= 0:
			who.erase("elev")
		lines.append("   %s flies %s %d ft (now %d ft up%s)." % [t.name, "up" if delta > 0 else "down", absi(delta), int(who.get("elev", 0)), (", %d AP" % int(ck.ap)) if active() else ""])
	else:
		t.depth = int(t.get("depth", 0)) - delta
		if int(t.depth) <= 0:
			t.erase("depth")
			t.erase("breath")
		lines.append("   %s %s %d ft (%s%s)." % [t.name, "swims up" if delta > 0 else "dives", absi(delta),
			("%d ft under" % int(t.depth)) if int(t.get("depth", 0)) > 0 else "at the surface", (", %d AP" % int(ck.ap)) if active() else ""])
	return lines


## After a move: out of deep water you are at the surface; in shallower water you rise to fit.
func settle_depth(t: Dictionary) -> void:
	if int(t.get("depth", 0)) <= 0:
		return
	var md := max_depth(t) if in_deep_water(t) else 0
	if int(t.depth) > md:
		t.depth = md
	if int(t.depth) <= 0:
		t.erase("depth")
		t.erase("breath")


## A non-swimmer ending its turn in deep water sinks 5 ft on a failed Athletics (Swimming) check.
func needs_swim_check(t: Dictionary) -> bool:
	# sinking is about swimming, not breathing: a Breathing Mask or Mana Eater still sinks
	return alive(t) and in_deep_water(t) and not is_flying(t) and swim_speed(t) <= 0 and max_depth(t) > int(t.get("depth", 0))


## Athletics (Swimming) modifier: Arachne "suffer a -10 penalty to swimming checks".
func swim_check_mod(t: Dictionary) -> int:
	return -10 if is_arachne(characters.get(int(t.id))) else 0


func sink(t: Dictionary, ft := BattleMap.FEET) -> Array[String]:
	t.depth = mini(max_depth(t), int(t.get("depth", 0)) + ft)
	return ["   %s sinks to %d ft under." % [t.name, int(t.depth)]] as Array[String]


## Flight: "If you take damage while flying, your altitude drops by 20ft. If this would reduce your
## altitude to the point where you touch the ground, you become rooted and cannot fly again until
## the end of your next turn. If the attack that reduced your HP came from a flying creature other
## than yourself, you do not lose altitude."
var dmg_source := {}


func flight_drop(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if not is_flying(t) or int(t.get("elev", 0)) <= 0 or not state.mount_of(t).is_empty():
		return lines
	if t.has("staff") or str(t.get("kind", "")) == "airship":
		return lines      # airships have shields, not the Flight trait's drop (no written altitude loss)
	if not dmg_source.is_empty() and int(dmg_source.get("id", -1)) != int(t.id) and is_flying(dmg_source):
		return lines
	if hovers(t) and int(t.elev) <= BattleMap.FEET:
		return lines      # Fly: "If they take damage while flying (not hovering)"
	if has_cond(t, "steady_flight"):
		return lines
	if has_bt(t, "skilled-flier") and int(t.get("mana", 0)) >= 3:
		# Skilled Flier: "you may instead spend 3 Mana to negate losing height from the flight
		# mechanic until the start of your next turn" (used automatically when the mana is there)
		t.mana = int(t.mana) - 3
		lines.append("   %s spends 3 mana (Skilled Flier): no height lost until their next turn." % t.name)
		lines.append_array(add_condition(t, "steady_flight", 0, until_start_of(int(t.id)), int(t.id)))
		return lines
	t.elev = int(t.elev) - FLIGHT_DROP
	if int(t.elev) > 0:
		lines.append("   %s drops %d ft (now %d ft up)." % [t.name, FLIGHT_DROP, int(t.elev)])
		return lines
	t.erase("elev")
	t.erase("flying")
	remove_condition(t, "fly")
	lines.append("   %s is knocked to the ground: rooted, can't fly until the end of their next turn." % t.name)
	lines.append_array(add_condition(t, "root", 0, until_end_of_next(int(t.id)), -1))
	return lines


## Curse of Vampirism: "Every round you spend in sunlight without proper protection you take 10
## true damage and your maximum HP is lowered by 10. Your maximum HP remains lowered until you
## finish a rest. You may carry a parasol or similar object in one hand..." Sunlight is the GM's
## scene setting (state.sun); magical darkness shades a square; an open parasol protects.
const SUN_DAMAGE := 10


func in_sunlight(t: Dictionary) -> bool:
	return sun_damage(t) > 0


## What the sun does to this vampire each round: 10 (the sun), 5 (only a Suryan's Solar Radiance:
## "This light counts as sunlight, though any negative effects a creature suffers from it are
## halved" - her own light included) or 0 (shade, magical darkness or an open parasol).
func sun_damage(t: Dictionary) -> int:
	if bool(t.get("parasol", false)) or in_magic_dark(TableState.cell_of(t)):
		return 0
	if state.sun:
		return SUN_DAMAGE
	for o in state.tokens:
		if has_flag(o, "solar") and alive(o) and distance_ft(o, t) <= int(o.get("solar_radius", 60)):
			return SUN_DAMAGE / 2
	return 0


func sun_burn(t: Dictionary) -> Array[String]:
	var n := sun_damage(t)
	var lines: Array[String] = ["   The %s burns %s (vampire): %d true damage, max HP -%d until a rest." % ["sun" if n >= SUN_DAMAGE else "solar radiance (halved)", t.name, n, n]]
	lines.append_array(apply_damage(t, n, true, "true"))
	var cut := mini(n, int(t.get("max_hp", 1)) - 1)
	t.max_hp = int(t.get("max_hp", 1)) - cut
	t.sun_lost = int(t.get("sun_lost", 0)) + cut
	t.hp = mini(int(t.hp), int(t.max_hp))
	return lines


## A rest gives back the max HP the sun took.
static func rest_sun(t: Dictionary) -> int:
	var back := int(t.get("sun_lost", 0))
	if back > 0:
		t.max_hp = int(t.get("max_hp", 1)) + back
		t.erase("sun_lost")
	return back


func _kept_warm(t: Dictionary) -> bool:
	if "frost" in str(_type_of(t)).to_lower() or "fire" in str(_type_of(t)).to_lower():
		return true
	for o in state.tokens:
		if has_flag(o, "warmth") and alive(o) and distance_ft(o, t) <= 30 and not bool(o.get("warmth_off", false)):
			return true
	if has_flag(t, "warm_together") and t.has("grappling") and bool(t.get("hugging", false)):
		return true
	if t.has("grappled_by"):
		var g := state.token(int(t.grappled_by))
		if not g.is_empty() and has_flag(g, "warm_together") and bool(g.get("hugging", false)):
			return true
	return false


## Can anyone on `side` see this square (light, darkvision, dim-light eyes, nightvision)? For drawing
## the dark on the map.
func cell_seen_by(side: String, c: Vector2i) -> bool:
	var spot := {"id": -99, "cell": [c.x, c.y], "size": "Medium"}
	var dark := in_magic_dark(c)
	if not dark and lit(c):
		return true
	for o in state.tokens:
		if str(o.get("side", "")) != side or not alive(o):
			continue
		var d := distance_ft(o, spot)
		if darkvision_ft(o) >= d:
			return true
		if not dark and state.light == "dim" and (d <= 30 or (has_flag(o, "nightvision") and d <= 120)):
			return true
	return false


func darkvision_ft(t: Dictionary) -> int:
	if has_flag(t, "darkvision") or has_cond(t, "darkvision") or is_vampire(t):     # vampires: 60 ft Darkvision
		return 60
	return 0


func can_see(viewer: Dictionary, target: Dictionary) -> bool:
	if int(viewer.id) == int(target.id):
		return true
	var d := distance_ft(viewer, target)
	var tc := TableState.cell_of(target)
	if has_flag(viewer, "thermal") and d <= 120 and not has_cond(target, "presence_concealment") and not has_cond(target, "shadow_cloak") \
			and not "undead" in str(_type_of(target)).to_lower() and not "construct" in str(_type_of(target)).to_lower():
		return true       # warm bodies (not frozen ones or magical concealment)
	if in_magic_dark(tc) or in_magic_dark(TableState.cell_of(viewer)):
		return darkvision_ft(viewer) >= d
	if lit(tc):
		return true
	if darkvision_ft(viewer) >= d:
		return true
	if state.light == "dim":
		if has_flag(viewer, "nightvision") and d <= 120:
			return true
		return d <= 30
	return false


## Hallowed Ground: allies in the blessed area regain HP equal to their Toughness when they spend RP.
func rp_spent(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for z in state.zones:
		if bool(z.get("hallowed", false)) and in_zone(z, t) and not hostile(state.token(int(z.owner)), t):
			lines.append("   Hallowed Ground:")
			lines.append_array(heal(t, int(profile(t).toughness)))
			break
	return lines


## Damage reduction against one damage type (Elemental Resistance / Immunity Elixir).
func type_dr(t: Dictionary, dtype: String) -> int:
	var main := DamageTypes.main_of(dtype)
	return cond_value(t, "dr_" + main) if main != "" else 0


## Changes an attack roll's d20 (a reroll, a 1 made a 20...) and its accuracy with it.
func set_attack_d20(roll: Dictionary, d20: int, rerolled := false) -> void:
	roll.d20 = d20
	roll.accuracy = d20 + int(roll.acc_bonus)
	if rerolled:
		roll.rerolled = true


func save_roll(t: Dictionary, potency: int) -> Dictionary:
	var r := dice.roll(2, 10)
	var bonus := int(profile(t).toughness) - sick_less(t)     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Sickened
	if has_cond(t, "save_bonus_next"):
		bonus += cond_value(t, "save_bonus_next")      # Thread of Defiance cut (Atropos)
		remove_condition(t, "save_bonus_next")
	var total: int = int(r.total) + bonus
	var ok := total >= potency
	return {"rolls": r.rolls, "bonus": bonus, "total": total, "potency": potency, "success": ok,
		"text": "   %s saves vs Potency %d: 2d10 %s %+d = [b]%d[/b] %s" % [t.name, potency, str(r.rolls), bonus, total,
			"[color=#2f6b2a]passes[/color]" if ok else "[color=#9c2a1c]fails[/color]"]}


func potency_of(t: Dictionary) -> int:
	return RulesConst.BASE_POTENCY + int(profile(t).focus)


# ================================================================ encounter start

## Start an encounter. Everyone on the map rolls 1d4 + initiative (never below 0); unsurprised
## characters get +1 if anyone is surprised; `first_shot` goes to the top of the order.
## Ties: player characters act before grunts / heroics / bosses; other ties roll a d20.
## mode: "combat" or "skill" (a skill encounter: one action per turn, events take turns).
func start(surprised: Array = [], first_shot := -1, start_phase := false, mode := "combat") -> Array[String]:
	var lines: Array[String] = []
	var any_surprised := not surprised.is_empty()
	var entries := []
	for t in state.tokens:
		if not alive(t) or str(t.get("kind", "")) == "mount":
			continue      # mounts never take turns: their rider moves and commands them
		var p := profile(t)
		for k in RUNTIME_KEYS:
			if k != "prone" and k != "conditions":
				t.erase(k)
		t.ap = int(p.max_ap)
		t.rp = int(p.max_rp)
		if not t.has("mana"):
			t.mana = int(p.max_mana)
		# Rest (interlude action): +20% HP / Mana as temporary at the next adventure's first fight
		if t.has("rest_temp_hp"):
			t.temp_hp = int(t.rest_temp_hp)
			t.erase("rest_temp_hp")
		if t.has("rest_temp_mana"):
			t.mana = int(t.mana) + int(t.rest_temp_mana)
			t.erase("rest_temp_mana")
		t.downed_count = 0
		t.erase("injury_prevented")
		var is_surprised := surprised.has(int(t.id))
		if is_surprised:
			t.surprised = true
		var d4 := dice.roll(1, 4)
		var bonus := int(p.init_bonus) + (1 if any_surprised and not is_surprised else 0)
		var total := maxi(0, int(d4.total) + bonus)
		t.initiative = total
		var tie := dice.d20()
		entries.append({"id": int(t.id), "init": total, "pc": p.rank == "pc", "tie": tie,
			"first": int(t.id) == first_shot})
		lines.append("[b]%s[/b] initiative: 1d4 [%d] %+d = [b]%d[/b]%s" % [t.name, d4.total, bonus, total,
			"  (surprised)" if is_surprised else ""])
	for ev in state.events:
		if ev.get("cleared", false) or ev.get("failed", false):
			continue
		entries.append({"id": event_order_id(ev), "init": int(ev.get("initiative", 0)), "pc": false,
			"tie": dice.d20(), "first": false})
		lines.append("Event [b]%s[/b] initiative %d." % [ev.name, int(ev.get("initiative", 0))])
	entries.sort_custom(func(a, b):
		if a.first != b.first:
			return a.first
		if a.init != b.init:
			return a.init > b.init
		if a.pc != b.pc:
			return a.pc
		return a.tie > b.tie)
	state.combat = {"active": true, "phase": "start" if start_phase else "turns", "round": 1,
		"order": entries.map(func(e): return e.id), "turn": -1, "concluded": [], "mode": mode}
	for e in entries:
		if int(e.id) > EVENT_ID_BASE:
			Hands.begin_fight(self, state.token(int(e.id)))
	lines.append("[b]%s starts.[/b] Order: " % ("Skill encounter" if mode == "skill" else "Combat") + ", ".join(entries.map(func(e): return order_name(int(e.id)))))
	if start_phase:
		lines.append("Encounter Start: each character may use one Encounter Start ability, then begin round 1.")
	else:
		lines.append_array(next_turn())
	return lines


## Leave the Encounter Start phase and give the first character its turn.
func begin_turns() -> Array[String]:
	if phase() != "start":
		return []
	state.combat.phase = "turns"
	state.combat.turn = -1
	return next_turn()


# ================================================================ turns

## Advance to the next living character and start its turn. Wraps into a new round.
func next_turn() -> Array[String]:
	var lines: Array[String] = []
	var order: Array = state.combat.order
	if order.is_empty():
		return lines
	var cur := current_id()
	if cur >= 0:
		lines.append_array(_end_of_turn(state.token(cur)))
	elif cur <= EVENT_ID_BASE:
		lines.append_array(_end_event_turn(event_by_order_id(cur)))
	for _i in order.size() + 1:
		var nxt := int(state.combat.turn) + 1
		if nxt >= order.size():
			nxt = 0
			state.combat.round = int(state.combat.round) + 1
			lines.append("[b]Round %d[/b]" % int(state.combat.round))
		state.combat.turn = nxt
		if int(order[nxt]) <= EVENT_ID_BASE:
			var ev := event_by_order_id(int(order[nxt]))
			if ev.is_empty() or ev.get("cleared", false) or ev.get("failed", false):
				continue
			lines.append_array(_begin_event_turn(ev))
			return lines
		var t := state.token(int(order[nxt]))
		if t.is_empty() or not alive(t):
			continue
		lines.append_array(_begin_turn(t))
		return lines
	return lines


func _end_of_turn(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if t.is_empty():
		return lines
	lines.append_array(zone_trigger(t, "end"))
	t.erase("sand_strike")      # a Sand Ambush attack that never came
	if has_cond(t, "scorpion_venom") and alive(t) and conds(t).scorpion_venom.get("skip_end", false):
		conds(t).scorpion_venom.erase("skip_end")      # stung during this turn: it hits at the end of the next one
	elif has_cond(t, "scorpion_venom") and alive(t):
		# homebrew Scorpionfolk Venom Stinger: once, at the end of the poisoned creature's next turn,
		# "1d8 full pierce Poison damage" (Poison resistance and weakness count; rulebook "Damage Types")
		remove_condition(t, "scorpion_venom")
		var r := dice.roll(1, 8)
		var vd := int(r.total)
		var vm := type_mult(t, "poison")
		if vm != 1.0:
			vd = int(floor(vd * vm))
		var vdr := int((_monster_type_info(t).get("dr", {}) as Dictionary).get("poison", 0)) + type_dr(t, "poison")
		vd = maxi(0, vd - vdr)
		lines.append("   %s takes 1d8 %s Scorpion Venom Poison damage (full pierce)%s." % [t.name, str(r.rolls),
			(": %d after Poison resistance" % vd) if vd != int(r.total) else ""])
		lines.append_array(apply_damage(t, vd, false, "poison"))
	if has_cond(t, "burning") and alive(t):
		var b := cond_value(t, "burning")
		if bool(t.get("burn_block", false)):
			# Block against non-attack damage (rulebook: "you may use the Block reaction in general when
			# taking damage even if the damage didn't come from an attack"): Block's Guard comes off,
			# and a Block can bring it to 0
			var bg := block_of(t)
			lines.append("   %s Blocks the flames (Guard %d): %d of %d burning damage." % [t.name, bg, maxi(0, b - bg), b])
			b = maxi(0, b - bg)
		else:
			lines.append("   %s burns for %d." % [t.name, b])
		t.erase("burn_block")
		lines.append_array(apply_damage(t, b, true))
	# PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): the Laceration Injury no longer waits for the end of the turn; it opens
	# the moment the last AP is spent (laceration_spent, from spend_ap and ability costs)
	lines.append_array(_tick(int(t.id), "end"))
	if t.has("foretell_turns"):
		t.foretell_turns = int(t.foretell_turns) - 1     # Foretell: "until the end of your next turn"
		if int(t.foretell_turns) <= 0:
			t.erase("foretell")
			t.erase("foretell_turns")
	t.erase("attacked_recently")   # Hide: "since the end of your last turn"
	if has_cond(t, "windflow") and int(t.get("moved_ft", 0)) <= 0:
		remove_condition(t, "windflow")      # Windflow ends if you end a turn without moving
	if bool(t.get("gliding", false)):
		lines.append_array(glide_down(t))
	if has_cond(t, "jumping"):
		remove_condition(t, "jumping")      # Spirit Jump: lands straight down, no fall damage
		t.erase("elev")
		var mt := state.mount_of(t)
		if not mt.is_empty():
			mt.erase("elev")
		lines.append("   %s lands." % t.name)
	t.erase("stealth_attack")
	return lines


## Burden on the table (rulebook Burden: "If your burden goes over your limit, you become Rooted"):
## the character's carried burden (the creator's count: kits, Field Medic, Preparedness, Kit
## Expert) plus any "burdened" condition (Weight of the World), against their limit minus 5 per
## level of starvation. Cached by what it depends on, so checking often is cheap.
var _burden_cache := {}


func burden_of(t: Dictionary) -> Dictionary:
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return {}
	# PRIVATE BUILD (inventory): containers (Fuel Cartridge Pack, Adventurer's Kit, empty bags) take their
	# burden off; the key also follows what is stowed and the materials held
	var key := "%s|%d|%d|%s|%s" % [str(ch.items), ch.abilities.size(), ch.burden_limit, str(ch.inventory), str(ch.materials)]
	var hit: Dictionary = _burden_cache.get(int(t.id), {})
	if str(hit.get("key", "")) != key:
		var b := CharacterBuilder.from_dict(ch.to_dict(), rd)
		hit = {"key": key, "carried": maxi(0, b.burden() - int(Inventory.burden_relief(ch, rd, ch.materials).relief))}
		_burden_cache[int(t.id)] = hit
	return {"carried": int(hit.carried) + cond_value(t, "burdened"),
		"limit": ch.burden_limit - 5 * ch.starvation}


## Root / unroot a character for over-burden. Only the burden's own Root is taken away again
## (t.burden_root); a Root from anything else stays.
func check_burden(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var bd := burden_of(t)
	if bd.is_empty():
		return lines
	var over := int(bd.carried) > int(bd.limit)
	if over and not bool(t.get("burden_root", false)):
		t.burden_root = true
		if not has_cond(t, "root"):
			var c: Dictionary = t.get("conditions", {})
			c["root"] = {"value": 0, "until": {}, "source": -1}
			t.conditions = c
		lines.append("   %s carries Burden %d, over their limit of %d: Rooted." % [t.name, int(bd.carried), int(bd.limit)])
	elif not over and bool(t.get("burden_root", false)):
		t.erase("burden_root")
		var r: Dictionary = conds(t).get("root", {})
		if not r.is_empty() and int(r.get("source", -1)) == -1 and (r.get("until", {}) as Dictionary).is_empty():
			remove_condition(t, "root")
		lines.append("   %s is back within their Burden limit (%d / %d): no longer Rooted." % [t.name, int(bd.carried), int(bd.limit)])
	return lines


func _begin_turn(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	lines.append_array(check_burden(t))
	lines.append_array(_tick(int(t.id), "start"))
	lines.append_array(expire_zones(int(t.id)))
	if not flag(t, "mortal"):
		lines.append_array(land_delayed(t))
	lines.append_array(zone_trigger(t, "start"))
	if has_cond(t, "in_pot") and alive(t):
		# Drop in Pot: Heavy full-pierce damage at the start of its turn
		var src := state.token(int(conds(t).in_pot.get("source", -1)))
		if not src.is_empty() and alive(src):
			var hr := dice.roll_expr(str(profile(src).heavy.dmg))
			lines.append("   %s is digested: %d." % [t.name, int(hr.total)])
			lines.append_array(apply_damage(t, int(hr.total), true))
		else:
			remove_condition(t, "in_pot")
			remove_condition(t, "stun")
	if has_cond(t, "blood_frenzy"):
		t.mana = int(t.get("mana", 0)) - 2      # Blood Frenzy: 2 mana each turn; it ends when mana runs out
		if int(t.mana) <= 0:
			t.mana = maxi(0, int(t.mana))
			remove_condition(t, "blood_frenzy")
			lines.append("   %s's Blood Frenzy ends (no mana)." % t.name)
	t.turn_start_cell = [TableState.cell_of(t).x, TableState.cell_of(t).y]
	if state.cold > 0 and alive(t) and not _kept_warm(t):
		lines.append("   The cold bites %s:" % t.name)        # extreme cold (the GM's environment)
		lines.append_array(apply_damage(t, state.cold))
	if alive(t) and is_vampire(t) and in_sunlight(t):
		lines.append_array(sun_burn(t))
	lines.append_array(breath_tick(t))
	for m in state.tokens:
		# mounts take no turns: one under water uses its breath on its rider's (or owner's) turn
		if str(m.get("kind", "")) == "mount" and int(m.get("depth", 0)) > 0 and 				(int(m.get("rider", -1)) == int(t.id) or (not m.has("rider") and int(m.get("owner_token", -1)) == int(t.id))):
			lines.append_array(breath_tick(m))
	if in_magic_dark(TableState.cell_of(t)) and darkvision_ft(t) <= 0 and alive(t):
		lines.append_array(add_condition(t, "blinded", 5, until_end_of_this(int(t.id)), -1))     # inside magical darkness
	if has_cond(t, "regen") and alive(t) and not has_cond(t, "silvered"):
		lines.append("   %s regenerates." % t.name)      # Axolotl Elixir: Toughness HP each turn
		lines.append_array(heal(t, cond_value(t, "regen")))
	t.ap = max_ap_now(t)
	t.combo_chain = false
	t.rp_own_turn = false
	t.moved_ft = 0
	t.erase("trampled")
	for cl in state.tokens:
		if int(cl.get("clone_of", -1)) == int(t.id):
			cl.ap = int(t.ap)     # the body double shares the AP
	if t.has("temp_abilities") and t.has("gene_until") and int(t.gene_until) <= int(state.combat.get("round", 0)):
		t.erase("temp_abilities")
	if t.has("piece_check"):
		var pz := state.token(int(t.piece_check))      # Check: the piece moves again, free
		t.erase("piece_check")
		if not pz.is_empty() and alive(pz):
			lines.append_array(queue_act(pz, 0, {"feet": 40, "sidestep": true, "piece": str(pz.get("piece", "pawn"))}, "Check"))
	if has_cond(t, "ap_less_next"):
		t.ap = maxi(0, int(t.ap) - cond_value(t, "ap_less_next"))     # Shock & Awe: 1 less AP
		remove_condition(t, "ap_less_next")
	if has_cond(t, "ap_next"):
		t.ap = int(t.ap) + cond_value(t, "ap_next")     # Store Time: extra AP this turn
		remove_condition(t, "ap_next")
	t.turn_start_edge = on_map_edge(t)
	if flag(t, "daze_next"):
		t.ap = maxi(0, int(t.ap) - 1)
		t.erase("daze_next")
	# effects that last "until the start of your next turn"
	for k in ["attacked_turn", "arc_used", "charge_used", "duel",
			"defend", "disengage", "hunker", "retreat", "surprised", "stride_used", "retreat_used",
			"quick_used", "acted", "free_move", "overwatch", "prepared", "dual_used", "mount_specials", "free_draws",
			"lacerated"]:      # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Laceration once per turn
		t.erase(k)
	if alive(t):
		if has_cond(t, "bleeding"):
			var r := dice.roll(1, 6)
			lines.append("   %s bleeds: 1d6 %s true damage." % [t.name, str(r.rolls)])
			lines.append_array(apply_damage(t, int(r.total), true))
		if has_cond(t, "toxic"):
			var r := dice.roll(1, 6)
			if has_cond(t, "max_toxic"):
				r = {"rolls": [6], "total": 6}      # Maximum Dose
				remove_condition(t, "max_toxic")
			lines.append("   %s takes 1d6 %s toxic damage (full pierce)." % [t.name, str(r.rolls)])
			lines.append_array(apply_damage(t, int(r.total)))
		if has_cond(t, "regrowth"):
			lines.append_array(heal(t, cond_value(t, "regrowth")))
			if has_cond(t, "healing_seed"):
				remove_condition(t, "healing_seed")       # Healing Seed: the Regrowth also lifts a debuff
				var hc := harmful_conds(t)
				if not hc.is_empty():
					remove_condition(t, str(hc[0]))
					lines.append("   %s's %s is cleansed." % [t.name, str(hc[0]).capitalize()])
	if flag(t, "mortal"):
		lines.append("[b]%s[/b] is mortally wounded and can't act; their effects end." % t.name)
		t.ap = 0
		lines.append_array(mortal_vanish(t))
	else:
		var extra := ""
		if flag(t, "downed"):
			extra = "  [color=#9c2a1c](downed: only Crawl, Grit, Play Dead, Throw Rock)[/color]"
		elif flag(t, "prone"):
			extra = "  (prone: Stand for 1 AP, or Crawl)"
		lines.append("— [b]%s[/b]'s turn: %d AP, %d RP.%s" % [t.name, int(t.ap), rp_now(t), extra])
	return lines


## Can `t` Block the burning that lands at the end of its turn? {ok, rp, damage, blocked}
func burn_block_option(t: Dictionary) -> Dictionary:
	if not has_cond(t, "burning") or not alive(t) or flag(t, "downed") or flag(t, "mortal") or has_cond(t, "stun"):
		return {"ok": false}
	var cost := 0 if flag(t, "defend") else 1
	var b := cond_value(t, "burning")
	var blocked := maxi(0, b - block_of(t))
	return {"ok": rp_now(t) >= cost and blocked < b, "rp": cost, "damage": b, "blocked": blocked}


## Pays for a Block against end-of-turn burning (Defend makes it free); _end_of_turn applies it.
func take_burn_block(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if flag(t, "defend"):
		t.erase("defend")
	else:
		t.rp = int(t.get("rp", 0)) - 1
		lines.append_array(rp_spent(t))
	t.burn_block = true
	return lines


func end_turn() -> Array[String]:
	if interrupting() >= 0:
		return end_interrupt()
	if current_id() == -1:
		return []
	return next_turn()


func mode() -> String:
	return str(state.combat.get("mode", "combat"))


func order_name(id: int) -> String:
	if id <= EVENT_ID_BASE:
		return "⚑ " + str(event_by_order_id(id).get("name", "event"))
	return str(state.token(id).get("name", "?"))


# ================================================================ skill encounters

## Event ids in the initiative order are EVENT_ID_BASE - event id (never clash with tokens or -1).
const EVENT_ID_BASE := -1000


func event_order_id(ev: Dictionary) -> int:
	return EVENT_ID_BASE - int(ev.id)


func event_by_order_id(oid: int) -> Dictionary:
	return event(EVENT_ID_BASE - oid)


func event(id: int) -> Dictionary:
	for ev in state.events:
		if int(ev.id) == id:
			return ev
	return {}


func current_event() -> Dictionary:
	var cur := current_id()
	return event_by_order_id(cur) if cur <= EVENT_ID_BASE else {}


## A new event: {name, hp, hazard, dc, initiative, on_turn, fail, crit_fail, description,
## auto_hazard (the counter drops by 1 at the end of each of its turns)}.
func add_event(d: Dictionary) -> Dictionary:
	var ev := d.duplicate(true)
	ev.id = int(state.next_event_id)
	state.next_event_id = int(state.next_event_id) + 1
	ev.hp = int(ev.get("hp", 3))
	ev.max_hp = int(ev.get("max_hp", ev.hp))
	ev.hazard = int(ev.get("hazard", 3))
	ev.max_hazard = int(ev.get("max_hazard", ev.hazard))
	ev.dc = int(ev.get("dc", 15))
	ev.initiative = int(ev.get("initiative", 0))
	ev.auto_hazard = bool(ev.get("auto_hazard", true))
	ev.exhausted = ev.get("exhausted", {})
	ev.cleared = false
	ev.failed = false
	state.events.append(ev)
	# joining a running encounter: it takes its place in the order
	if active():
		var order: Array = state.combat.order
		var cur := current_id()
		var pos := order.size()
		for i in order.size():
			var o := int(order[i])
			var ini := int(event_by_order_id(o).get("initiative", 0)) if o <= EVENT_ID_BASE else int(state.token(o).get("initiative", 0))
			if ev.initiative > ini:
				pos = i
				break
		order.insert(pos, event_order_id(ev))
		state.combat.turn = order.find(cur)
	return ev


func _begin_event_turn(ev: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	lines.append("— Event [b]%s[/b]'s turn (HP %d / %d, hazard %d / %d)." % [ev.name, int(ev.hp), int(ev.max_hp), int(ev.hazard), int(ev.max_hazard)])
	if str(ev.get("on_turn", "")) != "":
		lines.append("   [color=#9a6a10]On turn: %s[/color]" % ev.on_turn)
	return lines


func _end_event_turn(ev: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	if ev.is_empty() or ev.cleared or ev.failed:
		return lines
	if ev.auto_hazard:
		lines.append_array(change_hazard(ev, -1))
	return lines


func change_hazard(ev: Dictionary, delta: int) -> Array[String]:
	var lines: Array[String] = []
	ev.hazard = maxi(0, int(ev.hazard) + delta)
	lines.append("   %s: hazard counter %d / %d." % [ev.name, int(ev.hazard), int(ev.max_hazard)])
	if int(ev.hazard) <= 0 and not ev.failed and not ev.cleared:
		ev.failed = true
		lines.append("   [color=#9c2a1c][b]%s fails![/b] %s[/color]" % [ev.name, str(ev.get("fail", ""))])
	return lines


func damage_event(ev: Dictionary, n := 1) -> Array[String]:
	var lines: Array[String] = []
	if ev.cleared or ev.failed:
		return lines
	ev.hp = maxi(0, int(ev.hp) - n)
	lines.append("   %s takes %d: %d / %d left." % [ev.name, n, int(ev.hp), int(ev.max_hp)])
	if int(ev.hp) <= 0:
		ev.cleared = true
		lines.append("   [color=#2f6b2a][b]%s is cleared![/b][/color]" % ev.name)
	return lines


## Skill bonus for anyone: a character's sheet, else the stat block's sub stat for that skill.
func skill_bonus(t: Dictionary, skill: String) -> int:
	var ch: Character = characters.get(int(t.id))
	if ch != null:
		return ch.skill_total(skill)
	var sub: String = RulesConst.SKILLS.get(skill, "")
	var m: Dictionary = t.get("custom", {})
	if m.is_empty() and rd:
		m = rd.find("monsters", "monsterId", str(t.get("monster", "")))
	return CharacterBuilder.leading_int(str(m.get(sub, "0"))) if not m.is_empty() else 0


func skill_used_on(t: Dictionary, ev: Dictionary, skill: String) -> bool:
	return (ev.exhausted.get(str(int(t.id)), []) as Array).has(skill)


## Skill Check (skill encounter, the turn's action) or Skill Engage (combat, 2 AP) against an event.
## Meeting the DC deals 1 damage; the skill is exhausted against that event; a natural 1 is a crit
## fail (the event's "On Player Crit Fail" happens; "reduce the hazard counter" is applied).
func skill_check_event(t: Dictionary, ev: Dictionary, skill: String) -> Dictionary:
	var out := {"ok": false, "why": "", "lines": []}
	if ev.is_empty() or ev.cleared or ev.failed:
		out.why = "that event is over"
		return out
	if skill_used_on(t, ev, skill):
		out.why = "%s already used %s on %s" % [t.name, skill, ev.name]
		return out
	var in_combat := active() and mode() == "combat"
	if active():
		if not is_current(t):
			out.why = "only on %s's turn" % t.name
			return out
		if in_combat:
			if int(t.get("ap", 0)) < 2:
				out.why = "Skill Engage needs 2 AP"
				return out
			spend_ap(t, 2)
			t.acted = true
		else:
			if flag(t, "acted"):
				out.why = "one action per turn in a skill encounter"
				return out
			t.acted = true
	var ex: Array = ev.exhausted.get(str(int(t.id)), [])
	ex.append(skill)
	ev.exhausted[str(int(t.id))] = ex
	var d := dice.d20()
	var b := skill_bonus(t, skill)
	var total := d + b
	var ok := total >= int(ev.dc)
	var lines: Array[String] = []
	lines.append("[b]%s[/b] %s %s with %s (DC %d): d20 [%d] %+d = [b]%d[/b] %s" % [t.name,
		"Skill Engages" if in_combat else "uses", ev.name, skill, int(ev.dc), d, b, total,
		"[color=#2f6b2a]✓[/color]" if ok else "[color=#9c2a1c]✗[/color]"])
	if ok:
		lines.append_array(damage_event(ev, 1))
	if d == 1:
		var cf := str(ev.get("crit_fail", ""))
		lines.append("   [color=#9c2a1c]Critical fail![/color] %s" % cf)
		if "hazard" in cf.to_lower() and "reduce" in cf.to_lower():
			lines.append_array(change_hazard(ev, -1))
	out.ok = true
	out.success = ok
	out.lines = lines
	return out


## Mana spent outside an ability (the Magic Staff's push).
func spend_mana(t: Dictionary, n: int) -> Array[String]:
	var lines: Array[String] = []
	t.mana = maxi(0, int(t.get("mana", 0)) - n)
	if has_cond(t, "mana_crash"):
		remove_condition(t, "mana_crash")      # Mage's Blood: the next time they use mana, 4d6+8 damage
		var mc := dice.roll(4, 6)
		lines.append("   %s's circuits crash: 4d6 %s + 8 damage." % [t.name, str(mc.rolls)])
		lines.append_array(apply_damage(t, int(mc.total) + 8))
	return lines


func spend_ap(t: Dictionary, n: int) -> bool:
	if t.has("clone_of"):
		var o := state.token(int(t.clone_of))      # a body double spends its maker's AP
		if not o.is_empty():
			t.ap = int(o.get("ap", 0))
			if int(o.ap) < n:
				return false
			o.ap = int(o.ap) - n
			t.ap = int(o.ap)
			_log_lines(laceration_spent(o, int(o.ap) + n))     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus)
			return true
	if int(t.get("ap", 0)) < n:
		return false
	t.ap = int(t.ap) - n
	t.combo_chain = false      # AP spent on a basic action breaks a Combo chain
	for cl in state.tokens:
		if int(cl.get("clone_of", -1)) == int(t.id):
			cl.ap = int(t.ap)
	_log_lines(laceration_spent(t, int(t.ap) + n))     # PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus)
	return true


## PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus). Laceration Injury (rulebook): "If you use all of your available AP in a
## turn you immediately receive 1d6 true damage." It opens at the moment a paid action spends the last
## AP (`before`: the AP just before paying), once per turn, only in a fight. AP lost to an effect (Daze,
## Stun, Shock & Awe) is not "used", and a free action or a reaction (RP only) spends no AP.
## Ruling: an upkeep paid at the start of the turn is not an action and does not open it.
func laceration_spent(t: Dictionary, before: int) -> Array[String]:
	var lines: Array[String] = []
	if before <= 0 or int(t.get("ap", 0)) > 0 or not active() or flag(t, "lacerated"):
		return lines
	if not injured(t, "Laceration Injury") or not alive(t):
		return lines
	t.lacerated = true
	var ld := int(dice.roll(1, 6).total)
	lines.append("   %s's Laceration Injury opens: %d true damage." % [t.name, ld])
	lines.append_array(apply_damage(t, ld, true))
	return lines


func _log_lines(lines: Array[String]) -> void:
	for l in lines:
		if log_line.is_valid():
			log_line.call(l)
		else:
			state.add_log(l)


# ================================================================ movement

## Feet a token may move with this kind of movement right now, and what it costs.
## mode: "move" (AP x speed, 1 AP per speed), "crawl" (5 ft, 2 AP, prone or downed),
## "stride" (grunts, once per turn: 1 AP for double speed).
func move_budget(t: Dictionary, mode := "move") -> int:
	if not active():
		return speed_of(t) * RulesConst.MAX_AP
	if not is_current(t) or not can_act(t):
		return 0
	if mode == "free":
		return int(t.get("free_move", {}).get("feet", 0))
	if has_cond(t, "root"):
		return 0
	var ap := int(t.get("ap", 0))
	match mode:
		"crawl":
			return BattleMap.FEET if ap >= AP_COST.crawl and (flag(t, "prone") or flag(t, "downed")) else 0
		"sneak":
			return speed_of(t) if has_cond(t, "hiding") and ap >= AP_COST.sneak and not flag(t, "prone") and not flag(t, "downed") else 0
		"stride":
			return speed_of(t) * 2 if profile(t).rank == "grunt" and not flag(t, "stride_used") and ap >= 1 and not flag(t, "prone") and not flag(t, "downed") else 0
		_:
			if flag(t, "prone") or flag(t, "downed"):
				return 0
			return speed_of(t) * ap


func move_cost_ap(t: Dictionary, feet: int, mode := "move") -> int:
	match mode:
		"free":
			return 0
		"crawl":
			return AP_COST.crawl
		"stride":
			return AP_COST.stride
		"sneak":
			return AP_COST.sneak
		_:
			return BattleMap.move_actions(feet, speed_of(t))


## Use the chosen melee weapon when it threatens the target. If the chosen weapon can't
## threaten, use another held melee weapon (including an available unarmed attack).
func opportunity_weapon(att: Dictionary, def: Dictionary, preferred: Dictionary) -> Dictionary:
	var weapons: Array = profile(att).weapons
	var distance := distance_ft(att, def)
	var eligible: Array = weapons.filter(func(w):
		return str(w.get("unusable", "")) == "" and not w.get("ranged", false) and distance <= int(w.get("threat_reach", w.get("reach", 5))) \
			and maxi(distance, 5) >= int(w.get("reach_min", 5)))
	if eligible.has(preferred):
		return preferred
	return {} if eligible.is_empty() else eligible[0]


## Enemies whose melee threat range `mover` leaves when stepping from `from` to `to`.
## Disengage and the grunt Retreat action stop these; downed / dead / mortal enemies can't attack.
func opportunity_attackers(mover: Dictionary, from: Vector2i, to: Vector2i) -> Array:
	var out := []
	if not active() or flag(mover, "disengage") or flag(mover, "retreat") or has_cond(mover, "disengaged"):
		return out
	for e in state.tokens:
		if int(e.id) == int(mover.id) or not hostile(e, mover) or not can_act(e) or flag(e, "downed"):
			continue
		if has_cond(e, "feinted") and int(conds(e).feinted.get("source", -1)) == int(mover.id):
			continue
		var p := profile(e)
		if p.light.get("none", false) and p.heavy.get("none", false):
			continue
		var d_from := distance_ft(mover, e, from)
		var d_to := distance_ft(mover, e, to)
		var threat_from: bool = maxi(d_from, 5) >= int(p.reach_min) and d_from <= int(p.reach)    # sharing a square (Tiny) = adjacent
		var threat_to: bool = maxi(d_to, 5) >= int(p.reach_min) and d_to <= int(p.reach)
		if threat_from and not threat_to:
			out.append(int(e.id))
	return out


## Pay for a finished movement (the UI walks the path and stops early if the mover goes down).
func pay_move(t: Dictionary, feet: int, mode := "move") -> int:
	if not active():
		return 0
	var cost := move_cost_ap(t, feet, mode)
	spend_ap(t, cost)
	if mode == "stride":
		t.stride_used = true
	if mode == "free":
		t.erase("free_move")
	return cost


# ================================================================ cover and line of sight

## Cover the defender has against the attacker: "none", "low", "high" or "full" (no line of sight).
## A line is traced between the two tokens' centres. Squares next to the attacker are ignored
## (it shoots past its own cover, the peeking rule). Walls anywhere else block the shot; high
## cover blocks unless it sits next to the defender (then it is high cover); low cover next to the
## defender is low cover (high cover if the defender is Hunkered Down).
func cover_between(att: Dictionary, def: Dictionary) -> String:
	var m := state.map
	var an := BattleMap.size_cells(att.size)
	var dn := BattleMap.size_cells(def.size)
	var a := Vector2(TableState.cell_of(att)) + Vector2(an, an) * 0.5
	var b := Vector2(TableState.cell_of(def)) + Vector2(dn, dn) * 0.5
	var att_cells := state.cells_of(att)
	var def_cells := state.cells_of(def)
	var best := "none"
	var steps := int(ceil(a.distance_to(b) * 8.0))
	var seen := {}
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		var c := Vector2i(floori(p.x), floori(p.y))
		if seen.has(c) or att_cells.has(c) or def_cells.has(c):
			continue
		seen[c] = true
		if _touches(c, att_cells):
			continue
		var tt := m.terrain(c)
		var by_def := _touches(c, def_cells)
		if _los_zone(c):
			return "full"      # Darkness, Glittershards, smoke: no line of sight through
		if tt == BattleMap.T.WALL or tt == BattleMap.T.DOOR:
			return "full"
		if tt == BattleMap.T.HIGH_COVER:
			if not by_def:
				return "full"
			best = "high"
		elif tt == BattleMap.T.LOW_COVER and by_def:
			if flag(def, "hunker"):
				best = "high"
			elif best == "none":
				best = "low"
		if by_def and best == "none" and _grazes_wall(p, c, def_cells):
			best = "low"      # "peeking around the corner" (rulebook: low cover)
	return best


## The shot passes right by the corner of a wall standing next to the defender.
func _grazes_wall(p: Vector2, c: Vector2i, def_cells: Array) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var n := c + Vector2i(dx, dy)
			if not state.map.in_bounds(n):
				continue      # the map's edge isn't a wall to hide behind
			var tt := state.map.terrain(n)
			if (tt != BattleMap.T.WALL and tt != BattleMap.T.DOOR) or not _touches(n, def_cells):
				continue
			var ex := maxf(maxf(n.x - p.x, 0.0), p.x - (n.x + 1))
			var ey := maxf(maxf(n.y - p.y, 0.0), p.y - (n.y + 1))
			if ex * ex + ey * ey < 0.3 * 0.3:
				return true
	return false


static func _touches(c: Vector2i, cells: Array) -> bool:
	for f in cells:
		if absi(f.x - c.x) <= 1 and absi(f.y - c.y) <= 1:
			return true
	return false


func has_low_cover_nearby(t: Dictionary) -> bool:
	for c in state.cells_of(t):
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var n := c + Vector2i(dx, dy)
				if state.map.in_bounds(n) and state.map.terrain(n) == BattleMap.T.LOW_COVER:
					return true
	return false


# ================================================================ attacks

func is_opportunity(kind: String) -> bool:
	return kind.begins_with("opp_")


func attack_cost(att: Dictionary, kind: String, mods := {}) -> Dictionary:
	var r := {"cost_ap": 0 if mods.get("free", false) else int(AP_COST.get(kind, 0)), "cost_rp": int(OPP_RP.get(kind, 0))}
	if flag(att, "prone") and not mods.get("prone_ok", false) and kind != "rock":
		# "All attacks without the Prone keyword cost +1 AP and RP while prone"
		if is_opportunity(kind):
			r.cost_rp += 1
		elif not mods.get("free", false):
			r.cost_ap += 1
	if has_cond(att, "unbalanced") and not is_opportunity(kind) and (not mods.get("free", false) or mods.get("zero_ap", false)):
		r.cost_ap += 1      # "Your next attack that costs AP (even 0 AP) costs 1 extra AP."
	if not mods.get("free", false):
		r.cost_ap += int(mods.get("extra_ap", 0))      # Giant Killer's overcharge
	return r


## Can `att` make this attack on `def` with weapon `w` right now?
## Returns {ok, why, cover, distance, ranged, cost_ap, cost_rp}.
## mods (from abilities): free (the ability already paid), range_ft, ranged, prone_ok, downed_ok,
## artillery.
func attack_check(att: Dictionary, def: Dictionary, kind: String, w: Dictionary, mods := {}) -> Dictionary:
	var r := attack_cost(att, kind, mods)
	r.merge({"ok": false, "why": "", "cover": "none", "distance": 0, "ranged": false})
	if is_opportunity(kind) and w.get("ranged", false):
		r.why = "opportunity attacks need a melee weapon"
		return r
	if str(w.get("unusable", "")) != "" and kind != "rock":
		r.why = str(w.unusable)
		return r
	var p := profile(att)
	if att.has("staff") and str(att.staff.get("mode", "aerial")) == "aerial" and not flag(att, "airship_fire") \
			and kind in ["light", "heavy", "precise", "thrown_light", "thrown_heavy"]:
		r.why = "in Aerial Mode only airship weapons (switch to Hover Mode for normal attacks)"
		return r
	if int(att.id) == int(def.id):
		r.why = "can't attack itself"
		return r
	if bool(att.get("parasol", false)) and bool(w.get("two_handed", false)) and not "ornamental" in str(w).to_lower() and not has_flag(att, "tail"):
		# (Prehensile Tail: "carry objects with your tail ... must not require physical strength and you
		# cannot wield weapons with your tail" - a parasol is an object, not a weapon: the tail holds it)
		# the parasol is held "in one hand" (an Ornamental weapon mod may be the parasol itself)
		r.why = "one hand holds the parasol: no two-handed weapon"
		return r
	if in_cat_form(att) and not (kind == "light" and not bool(w.get("ranged", false))) and not is_opportunity(kind):
		# Cat Form: "the only attack you can make is Light Melee Attack" (Combat Kitty adds One-Handed
		# weapons and abilities, not other basic attacks)
		r.why = "in Cat Form: only Light melee attacks"
		return r
	var form := beast_form(att)
	if form in ["dog-form", "seal-cloak"] and bool(w.get("ranged", false)) and not is_opportunity(kind) and not kind.begins_with("thrown") and kind != "rock":
		r.why = "in %s: melee attacks only" % FORM_NAMES[form]      # Dog Form: "only melee unarmed attacks"; Seal Form: melee without weapons
		return r
	if form in ["dog-form", "seal-cloak"] and (kind.begins_with("thrown") or kind == "rock") and not form_freed(att):
		r.why = "in %s: melee attacks only" % FORM_NAMES[form]
		return r
	if form != "" and not form_freed(att) and str(w.get("name", "Unarmed")) != "Unarmed" and not is_opportunity(kind):
		r.why = "in %s: no weapons (%s allows One-Handed ones)" % [FORM_NAMES[form], {"cat-form": "Combat Kitty", "dog-form": "Combat Doggy", "seal-cloak": "Navy Seal"}[form]]
		return r
	if form != "" and form_freed(att) and bool(w.get("two_handed", false)):
		r.why = "in %s: One-Handed weapons only" % FORM_NAMES[form]
		return r
	if att.has("grappled_by"):
		r.why = "grappled: can't attack"
		return r
	if is_hidden_from(def, att):
		r.why = "%s is hidden" % def.name
		return r
	if not alive(def):
		r.why = "%s is already dead" % def.name
		return r
	if active():
		if is_opportunity(kind):
			if rp_now(att) < r.cost_rp:
				r.why = "needs %d RP" % r.cost_rp
				return r
		elif not mods.get("free", false):
			if not is_current(att):
				r.why = "not %s's turn" % att.name
				return r
			if int(att.get("ap", 0)) < r.cost_ap:
				r.why = "needs %d AP (has %d)" % [r.cost_ap, int(att.get("ap", 0))]
				return r
		elif int(att.get("ap", 0)) < r.cost_ap:
			r.why = "Unbalanced: needs %d AP" % r.cost_ap      # a 0 AP attack
			return r
		if flag(att, "mortal") or not can_act(att):
			r.why = "%s can't act" % att.name
			return r
		if flag(att, "downed") and kind != "rock" and not mods.get("downed_ok", false):
			r.why = "downed: only Throw Rock"
			return r
		if kind == "rock" and not flag(att, "downed"):
			r.why = "Throw Rock is only for downed characters"
			return r
	if (kind in ["light", "thrown_light", "opp_light"] and p.light.get("none", false)) \
			or (kind in ["heavy", "thrown_heavy", "opp_heavy"] and p.heavy.get("none", false)):
		r.why = "no such attack in its stat block"
		return r
	var d := distance_ft(att, def)
	r.distance = d
	var limits := attack_range(att, kind, w, p, d, mods)
	var max_range := int(limits.max_ft)
	var min_range := int(limits.min_ft)
	r.ranged = limits.ranged
	if d > max_range or d < min_range:
		r.why = "out of range (%d ft, range %d ft)" % [d, max_range]
		return r
	r.cover = cover_between(att, def)
	if mods.get("artillery", false) and r.cover != "none":
		r.cover = "none"
	if r.cover == "full":
		r.why = "no line of sight (full cover)"
		return r
	r.ok = true
	return r


## Effective reach/range before checking cover or a particular target.
func attack_range(att: Dictionary, kind: String, w: Dictionary, p: Dictionary, d: int, mods := {}) -> Dictionary:
	var ranged := false
	var max_range := int(w.get("reach", 5))
	var min_range := int(w.get("reach_min", 5))
	if mods.has("range_ft"):
		max_range = int(mods.range_ft)
		min_range = 0
		ranged = bool(mods.get("ranged", max_range > 5 and d > 5))
	elif kind == "rock":
		max_range = ROCK_RANGE
		min_range = 0
		ranged = true
	elif kind.begins_with("thrown"):
		max_range = THROWN_RANGE
		min_range = 0
		ranged = d > 5
	elif w.get("ranged", false) and not is_opportunity(kind):
		max_range = int(w.range)
		min_range = 0
		ranged = true
	elif is_opportunity(kind):
		max_range = int(w.get("threat_reach", w.get("reach", p.reach)))
		min_range = 0
	else:
		min_range = 0
		if has_cond(att, "lunge") and kind in ["light", "heavy", "precise"]:
			max_range *= 2
		if has_cond(att, "mana_razor") and kind in ["light", "heavy", "precise"]:
			max_range += cond_value(att, "mana_razor")
			ranged = d > int(w.get("reach", 5))
	return {"min_ft": min_range, "max_ft": max_range, "ranged": ranged}


## Roll accuracy and damage up front (the rulebook's recommended order; the defender sees both
## before choosing a reaction). The natural 20 is kept even if Block later cancels the crit.
## mods (from abilities): name, acc_mod, no_focus, expr (damage override), dmg_bonus, sure_hit,
## full_pierce, half_pierce, lock_on, block_crush, crushing, trick, no_pinpoint, free, prone_ok.
func roll_attack(att: Dictionary, kind: String, w: Dictionary, mods := {}) -> Dictionary:
	var r := _prepare_or_roll(att, kind, w, mods, profile(att), false)
	if sand_hidden(att) or att.get("sand_strike", false):
		r.no_dodge = true      # Sand Ambush: "Your next attack while hidden this way cannot be Dodged"
	att.erase("sand_strike")
	return r


# ================================================================ homebrew Scorpionfolk (data/homebrew)

## Hidden by Sand Ambush ("you dig in and become hidden until you move or take an action other than
## Sand Ambush").
func sand_hidden(t: Dictionary) -> bool:
	return has_cond(t, "hiding") and bool(conds(t).hiding.get("sand", false))


## Moving or any other action ends a Sand Ambush (plain Hiding keeps its own rules).
func end_sand_ambush(t: Dictionary, why: String) -> Array[String]:
	if not sand_hidden(t):
		return [] as Array[String]
	return reveal(t, why + ", which ends its Sand Ambush")


## Sand Ambush "You cannot use this while engaged in melee": read as an able enemy right next to it.
func next_to_enemy(t: Dictionary) -> bool:
	for e in state.tokens:
		if hostile(e, t) and alive(e) and not flag(e, "downed") and e.has("cell") and distance_ft(t, e) <= BattleMap.FEET:
			return true
	return false


## Girtablilu: "You suffer a -10 penalty to swimming and climbing checks."
func climb_check_mod(t: Dictionary) -> int:
	return -10 if has_breakthrough(t, "girtablilu--scorpionfolk-") else 0


## Unmodified sheet values. The live table also applies current conditions.
static func base_attack_numbers(p: Dictionary, kind: String, w: Dictionary) -> Dictionary:
	var base := kind.trim_prefix("opp_").trim_prefix("thrown_")
	var acc_bonus := 0
	var expr := ""
	match base:
		"heavy":
			acc_bonus = int(p.heavy.acc)
			var two_h: bool = w.get("two_handed", false) and not w.get("ranged", false) and not kind.begins_with("thrown")
			expr = str(p.heavy_2h_dmg) if two_h else str(p.heavy.dmg)
		"precise":
			acc_bonus = int(p.light.acc) + int(p.focus)   # Focus doubled for the accuracy check
			expr = str(p.light.dmg)
		"rock":
			expr = "2"
		_:
			acc_bonus = int(p.light.acc)
			expr = str(p.light.dmg)
	if w.get("improvised", false) and base in ["heavy", "light", "precise"]:
		# improvised weapons: Heavy 2d6+Power, Light 2d4 (no Power)
		expr = ("2d6+%d" % int(p.power)) if base == "heavy" else "2d4"
	var grip: Dictionary = WeaponGroups.active(w, kind).get("two_handed_grip", {})
	if not grip.is_empty():
		acc_bonus += int(WeaponGroups.by_kind(grip, kind))      # a pistol steadied with both hands
	if w.get("untrained_unarmed", false) and base in ["light", "heavy", "precise"]:
		expr = "1"
	return {"accuracy": acc_bonus, "damage": expr}


## Evaluate one-use effects on a token copy so a preview never spends them or rolls the dice.
func attack_option(att: Dictionary, kind: String, w: Dictionary, p: Dictionary) -> Dictionary:
	var option := _prepare_or_roll(att.duplicate(true), kind, w, {}, p, true)
	option.kind = kind
	option.ap = attack_cost(att, kind).cost_ap
	option.range_ft = attack_range(att, kind, w, p, 0).max_ft
	return option


func _prepare_or_roll(att: Dictionary, kind: String, w: Dictionary, mods: Dictionary, p: Dictionary, preview: bool) -> Dictionary:
	var base := kind.trim_prefix("opp_").trim_prefix("thrown_")
	var props := WeaponGroups.active(w, kind, mods)
	if mods.get("no_props", false) and w.has("props"):
		w = w.duplicate()
		w.erase("props")      # an attack the weapon has no part in
	var numbers := base_attack_numbers(p, kind, w)
	var acc_bonus := int(numbers.accuracy)
	var expr := str(numbers.damage)
	if injured(att, "Eye Injury"):
		acc_bonus -= 3
	if mods.get("no_focus", false):
		acc_bonus -= int(p.focus) * (2 if base == "precise" else 1)
	acc_bonus += int(mods.get("acc_mod", 0)) - cond_value(att, "blinded")
	acc_bonus += aura_bonus(att, "accuracy") * (2 if base == "precise" else 1)
	if has_cond(att, "aim"):
		acc_bonus += cond_value(att, "aim") * (2 if base == "precise" else 1)
		remove_condition(att, "aim")
	var buster := 0
	if has_cond(att, "buster") and not w.get("ranged", false) and not kind.begins_with("thrown") and kind != "rock":
		buster = cond_value(att, "buster")    # Buster Weapon: +3 accuracy, +3 damage on this melee attack
		acc_bonus += buster
		remove_condition(att, "buster")
	var dmg_bonus := int(mods.get("dmg_bonus", 0)) + aura_bonus(att, "damage") * (2 if base == "heavy" else 1) + buster
	if has_cond(att, "burrowed"):
		remove_condition(att, "burrowed")      # Gnome Claws ends; bursting out to attack: +2 accuracy
		if not w.get("ranged", false):
			acc_bonus += 2
	var pwr := stat_bonus(att, "power")
	if pwr != 0:
		dmg_bonus += pwr * (2 if base == "heavy" else 1)      # +Power: +1 Light / +2 Heavy damage per point
	# PRIVATE BUILD 2026-12-18 (rules bugs; code: Opus): Sickened, Focus 1 lower on the accuracy roll (Precise: Focus x 2,
	# so 2 lower) and Power 1 lower on the damage roll where the roll has Power in it (Heavy: 2 x Power;
	# not unarmed without training "1", an improvised Light "2d4", a thrown rock or an ability's own dice)
	if sick_less(att) > 0 and base in ["light", "heavy", "precise"]:
		if not mods.get("no_focus", false):
			acc_bonus -= 2 if base == "precise" else 1
		if not w.get("untrained_unarmed", false) and not mods.has("expr") and not has_cond(att, "no_power") \
				and not (w.get("improvised", false) and base != "heavy"):
			dmg_bonus -= 2 if base == "heavy" and not w.get("improvised", false) else 1
	if has_flag(att, "bravado") and has_cond(att, "tipsy"):
		dmg_bonus += 2 if base == "heavy" else 1      # Spirited Bravado: +1 Power while Tipsy
	if has_cond(att, "next_damage") and not is_opportunity(kind):
		dmg_bonus += cond_value(att, "next_damage")    # "+X damage on your next attack"
		remove_condition(att, "next_damage")
	if has_cond(att, "no_power"):
		dmg_bonus -= int(p.power) * (2 if base == "heavy" else 1)
		remove_condition(att, "no_power")
	if mods.has("expr"):
		expr = str(mods.expr)
	var maxed: bool = mods.get("max_dmg", false)
	if has_cond(att, "next_max") and not is_opportunity(kind):
		maxed = true                      # Forged Knowledge II: this attack's weapon dice maximised
		remove_condition(att, "next_max")
	if has_cond(att, "max_melee") and not w.get("ranged", false) and not kind.begins_with("thrown"):
		maxed = true                      # Victory or Death: melee weapon attacks this turn
	if props.has("charger") and active() and is_current(att) and not flag(att, "charge_used") and int(att.get("moved_ft", 0)) >= int(props.charger.moved_ft):
		maxed = true                      # Lance: the first attack after moving 20 ft this turn
		att.charge_used = true
	if maxed:
		expr = str(Dice.max_expr(expr))   # "the dice are maximised instead of rolling"
	var unbalanced := 0
	if has_cond(att, "unbalanced") and not is_opportunity(kind) and (not mods.get("free", false) or mods.get("zero_ap", false)):
		unbalanced = 1      # paid with the attack (resolve)
		remove_condition(att, "unbalanced")
	var next_lock := false
	var next_trick := false
	if not is_opportunity(kind):
		if has_cond(att, "next_lock_on"):
			next_lock = true                 # Study Target / Deus Vult: the next attack gains Lock On
			remove_condition(att, "next_lock_on")
		if has_cond(att, "next_trick"):
			next_trick = true                # Warning Shot: the next attack gains Trick Attack
			remove_condition(att, "next_trick")
	if has_cond(att, "wotm") and w.get("two_handed", false) and not w.get("ranged", false):
		# Weight of the Mountain: no Focus to accuracy, no Lock On / Sure Hit; the lost accuracy is damage
		remove_condition(att, "wotm")
		var lost := int(p.focus) * (2 if base == "precise" else 1)
		acc_bonus -= lost
		dmg_bonus += lost * (2 if base in ["heavy", "precise"] else 1)
		mods = mods.duplicate()
		mods.lock_on = false
		mods.sure_hit = false
		next_lock = false
	if has_cond(att, "spear_charge"):
		dmg_bonus += mini(10, int(att.get("moved_ft", 0)) / 10)      # Spear Charge: +1 per 10 ft moved
		remove_condition(att, "spear_charge")
	if att.has("next_dtype"):
		mods = mods.duplicate()
		mods.dtype = str(att.next_dtype)      # Unconventional Weapon
		att.erase("next_dtype")
	var stealth_pierce := false
	if has_cond(att, "shadow_pierce"):
		stealth_pierce = not mods.get("full_pierce", false)
		mods = mods.duplicate()
		mods.full_pierce = true               # out of the shadow (Hide in Shadows)
		remove_condition(att, "shadow_pierce")
	var sure_pierce := has_cond(att, "next_sure_pierce")
	if sure_pierce:
		remove_condition(att, "next_sure_pierce")      # Heaven's Fall Dive
	if preview:
		return {"accuracy": acc_bonus, "damage": expr, "bonus": dmg_bonus,
			"max_one_die": has_cond(att, "max_one_die") and "d" in expr}
	var d20 := dice.d20()
	var dmg := dice.roll_expr(expr)
	if has_cond(att, "max_one_die") and not (dmg.rolls as Array).is_empty():
		# Forged Knowledge: one damage die maximised
		remove_condition(att, "max_one_die")
		var dm := RegEx.create_from_string("d(\\d+)").search(expr)
		if dm:
			var lo: int = (dmg.rolls as Array).min()
			dmg_bonus += int(dm.get_string(1)) - lo
	if sure_pierce:
		mods = mods.duplicate()
		mods.sure_hit = true
		mods.full_pierce = true
	var armor_pierce: Dictionary = props.get("armor_pierce", {}) if kind in ["light", "heavy", "precise"] and w.get("ranged", false) else {}
	return {"kind": kind, "by": int(att.get("id", -1)), "stealth_pierce": stealth_pierce, "weapon": str(w.get("name", "")), "d20": d20, "acc_bonus": acc_bonus,
		"armor_pierce": armor_pierce, "props": props, "ability": str(mods.get("ability", "")), "offhand": mods.get("offhand", false), "hidden_draw": mods.get("hidden_draw", false),
		"unbalanced_ap": unbalanced, "extra_ap": int(mods.get("extra_ap", 0)), "paid_ap": not mods.get("free", false) or int(mods.get("ap_cost", 0)) > 0,
		"accuracy": d20 + acc_bonus, "expr": expr, "damage": maxi(0, int(dmg.total) + dmg_bonus), "dice": dmg.rolls,
		"dmg_bonus": dmg_bonus, "name": str(mods.get("name", "")),
		"sure_hit": kind == "rock" or mods.get("sure_hit", false),
		"full_pierce": kind == "rock" or mods.get("full_pierce", false),
		"half_pierce": mods.get("half_pierce", false), "lock_on": mods.get("lock_on", false) or next_lock,
		"block_crush": mods.get("block_crush", false), "crushing": mods.get("crushing", false),
		"dtype": _attack_type(att, w, mods, kind), "ranged": bool(w.get("ranged", false)) or kind.begins_with("thrown") or kind == "rock",
		# Hidden Attacker: "This only applies to attacks with an AP cost of 2 or less."
		"trick": mods.get("trick", false) or next_trick or (int(mods.get("ap_cost", 0)) <= 2 and attacks_from_stealth(att, not bool(w.get("ranged", false)) and not kind.begins_with("thrown") and kind != "rock")),
		"free": mods.get("free", false),
		"prone_ok": mods.get("prone_ok", false), "delayed": mods.get("delayed", false),
		"pinpoint": int(p.focus) if base == "precise" and not mods.get("no_pinpoint", false) else 0}


## Ki Sense: `def` sensed whoever made this roll, so it gets no stealth or surprise bonus against them.
func sensed(def: Dictionary, roll: Dictionary) -> bool:
	return roll.has("by") and (conds(def).get("ki_sense", {}).get("ids", []) as Array).any(func(i): return int(i) == int(roll.by))


## Is this roll a Trick Attack against `def`?
func tricked(def: Dictionary, roll: Dictionary) -> bool:
	return roll.get("trick", false) and not sensed(def, roll)


## What the defender may do: [{id: "none"|"dodge"|"block", rp, ok, why}].
## Downed defenders can't react (sure hit, full pierce). Defend makes the next one cost 0 RP.
func reactions_for(def: Dictionary, roll := {}) -> Array:
	var cost := 0 if flag(def, "defend") or duel_ready(def, roll) else 1
	if tricked(def, roll) and not (has_flag(def, "instinct") and not flag(def, "instinct_used")):
		cost *= 2   # Trick Attack: double RP to react
	var out := [{"id": "none", "rp": 0, "ok": true, "why": ""}]
	var can := alive(def) and not flag(def, "downed") and not flag(def, "mortal")
	for id in ["dodge", "block"]:
		var ok := can and (not active() or rp_now(def) >= cost)
		var undodgeable: bool = id == "dodge" and bool(roll.get("no_dodge", false))
		if id == "dodge" and has_cond(def, "steel_aura") or undodgeable:
			ok = false
		out.append({"id": id, "rp": cost, "ok": ok,
			"why": "" if ok else ("downed" if not can else ("can't be Dodged" if undodgeable else "no RP left"))})
	return out


## Work out an attack for one reaction without changing anything (used for the reaction prompt
## previews and by resolve()).
## extra (reaction abilities): shield (damage blocked after Guard, this attack only),
## auto_miss (the attack misses).
func preview(att: Dictionary, def: Dictionary, roll: Dictionary, reaction: String, cover: String, extra := {}) -> Dictionary:
	var pa := profile(att)
	var cv: Dictionary = RulesConst.COVER.get(cover, RulesConst.COVER.none)
	var downed := flag(def, "downed")
	var evasion := evasion_of(def) + int(cv.evasion)
	var guard := guard_of(def) + int(cv.guard)
	var wound := injured(def, "Wound Injury")
	var lock_on: bool = roll.get("lock_on", false) and not extra.get("no_lock_on", false)
	if reaction == "dodge" and not lock_on:
		evasion = dodge_of(def) + int(cv.evasion) + int(extra.get("dodge_bonus", 0))   # Lock On ignores the Dodge bonus
	elif reaction == "block" and not roll.get("block_crush", false):
		guard = block_of(def) + int(cv.guard) + int(extra.get("guard_bonus", 0))       # Block Crush ignores Block's extra Guard
	# Resolve against the actual defender, including redirections and shared rolls. Guard is
	# attack-local; Pinpoint and damage-type effects still run in their usual order.
	var pierce: Dictionary = roll.get("armor_pierce", {})
	var guard_ignored := 0
	if guard > 0 and not pierce.is_empty() and distance_ft(att, def) <= int(pierce.range_ft):
		guard_ignored = mini(guard, int(pierce.points))
		guard -= guard_ignored
	var accuracy := int(roll.accuracy) + cond_value(def, "illumination") - int(extra.get("acc_penalty", 0))
	if has_flag(def, "empty_sky") and is_flying(def) and bool(roll.get("ranged", false)):
		evasion += 2     # Master of the Empty Sky: +2 cover bonus against ranged attacks while flying
	if has_cond(att, "anti_air") and bool(roll.get("ranged", false)) and is_flying(def):
		accuracy += cond_value(att, "anti_air")    # Anti-Air Weapon Sight
	var blocked := reaction == "block"
	var sure: bool = roll.sure_hit or downed
	var hit: bool = blocked or sure or accuracy >= evasion
	if extra.get("auto_miss", false):
		hit = false
	if has_cond(def, "pack_mark") and int(conds(def).pack_mark.get("source", -1)) == int(att.id) and not bool(roll.get("ranged", false)):
		for o in state.tokens:
			if int(o.id) != int(att.id) and not hostile(o, att) and alive(o) and distance_ft(o, def) <= 5:
				accuracy += 2      # Pack Tactics: an ally next to the target
				break
	if has_flag(att, "unerring") and bool(roll.get("ranged", false)) and ("structure" in str(_type_of(def)).to_lower() or "object" in str(_type_of(def)).to_lower()):
		hit = true      # Unerring Aim: an unattended object always gets hit
	if has_cond(def, "darting_mirage") and not roll.sure_hit and int(roll.d20) < 20 - cond_value(def, "expose"):
		hit = false     # Darting Mirage: only critical hits and Sure Hit attacks land
	if extra.get("auto_hit", false):
		hit = true      # VIP Protection: "this attack automatically hits you"
	var props: Dictionary = roll.get("props", {})
	var crit_on := 20 - cond_value(def, "expose") - int(props.get("keen", {}).get("crit_range", 0)) - (1 if has_cond(att, "keen") else 0) - (1 if has_cond(att, "thread_triumph") or roll.get("triumph", false) else 0)
	# would it have been a critical without the Block? (Overpower and Versatile keep their extra die)
	var would_crit: bool = hit and (not blocked or sure or extra.get("auto_hit", false) or accuracy >= evasion) \
		and ((int(roll.d20) >= crit_on and not roll.sure_hit) or roll.get("force_crit", false)) and not has_flag(def, "headless")
	var crit: bool = would_crit and not blocked
	var raw: int = Dice.max_expr(roll.expr) + int(roll.get("dmg_bonus", 0)) if crit else int(roll.damage)
	var group_notes := []
	if hit:
		if (would_crit or roll.get("keep_crit_die", false)) and roll.has("crit_extra"):
			raw += int(roll.crit_extra.total)
			group_notes.append("%s +%d (%s)" % [roll.crit_extra.name, int(roll.crit_extra.total), roll.crit_extra.expr])
		if blocked and props.has("hollow_blow"):
			var hb := int(WeaponGroups.by_kind(props.hollow_blow, str(roll.kind)))
			raw += hb
			group_notes.append("Hollow Blow +%d" % hb)
		if props.has("whip_crack") and distance_ft(att, def) == int(props.whip_crack.at_ft):
			raw += int(props.whip_crack.damage)
			group_notes.append("Whip Crack +%d" % int(props.whip_crack.damage))
		if props.has("shearing") and unarmored(def):
			raw += int(props.shearing.damage)
			group_notes.append("Shearing +%d" % int(props.shearing.damage))
	if has_flag(att, "last_rites") and "undead" in str(_type_of(def)).to_lower():
		raw += 2 if str(roll.kind).ends_with("heavy") else 1
	var dti := _monster_type_info(def)
	var dmain := DamageTypes.main_of(str(roll.get("dtype", "")))
	var opts := {"blocked": blocked, "dodged": reaction == "dodge", "pinpoint": int(roll.pinpoint),
		"half_pierce": crit or roll.get("half_pierce", false),
		"no_floor": int(extra.get("after_no_damage", 0)) > 0,
		"full_pierce": (roll.full_pierce and not (roll.get("stealth_pierce", false) and sensed(def, roll))) or downed or (dmain != "" and (dti.get("pierce", []) as Array).has(dmain))}
	var dmg := 0
	var absorbed := 0
	# Wild Swing: a miss "still deals 4 (Light) or 8 (Heavy/Precise)... reduced by guard (to a minimum of 1)"
	var wild: bool = not hit and props.has("wild_swing") and not roll.get("delayed", false)
	if wild:
		raw = int(WeaponGroups.by_kind(props.wild_swing, str(roll.kind)))
		opts = {"dodged": reaction == "dodge"}
	var lands: bool = hit or wild
	if lands:
		var barrier := cond_value(def, "barrier")
		if barrier > 0:
			# ASSUMPTION: a barrier (Guard 0) takes the raw damage; what's left goes straight to HP
			absorbed = mini(barrier, raw)
			dmg = raw - absorbed
		else:
			dmg = Checks.apply_guard(raw, guard, opts)
	# Opportunity attacks and Crushing deal at least Power on an unblocked hit.
	if hit and (is_opportunity(str(roll.kind)) or roll.get("crushing", false)) and not blocked and absorbed == 0:
		dmg = maxi(dmg, int(pa.power))
	var shield := int(extra.get("shield", 0))
	if str(extra.get("shield_type", "")) != "" and DamageTypes.main_of(str(roll.get("dtype", ""))) != str(extra.shield_type):
		shield = 0     # "DR 100 against Fire damage": only that type
	if lands and shield > 0:
		dmg = maxi(0, dmg - shield)
	# damage resistance / weakness by type (after Guard; rulebook "Damage Types")
	var tmult := type_mult(def, str(roll.get("dtype", "")))
	if lands and dmg > 0 and tmult != 1.0:
		dmg = int(floor(dmg * tmult))
	var tdr := int((dti.get("dr", {}) as Dictionary).get(dmain, 0)) + type_dr(def, str(roll.get("dtype", "")))
	if lands and dmg > 0 and tdr > 0:
		dmg = maxi(0, dmg - tdr)
	if lands and dmg > 0 and wound:
		dmg += 1
	if extra.get("survive", false) and dmg >= int(def.get("hp", 0)) + int(def.get("temp_hp", 0)):
		dmg = maxi(0, int(def.get("hp", 0)) + int(def.get("temp_hp", 0)) - 1)   # Undying Justice: left at 1 HP
	if roll.get("delayed", false):
		dmg = 0      # Delayed Hit: nothing now, the damage lands at the start of the attacker's next turn
		absorbed = 0
	var miss_damage := dmg if wild else 0
	if wild:
		dmg = 0      # still a miss: "On damage effects do not trigger from this damage"
	return {"hit": hit, "crit": crit, "nat20": int(roll.d20) == 20, "evasion": evasion,
		"would_crit": would_crit, "group_notes": group_notes, "miss_damage": miss_damage,
		"guard": guard, "guard_ignored_by_weapon": guard_ignored, "raw": raw, "damage": dmg, "reaction": reaction, "cover": cover,
		"sure_hit": sure, "downed_target": downed, "absorbed": absorbed, "shield": shield,
		"accuracy": accuracy, "dtype": str(roll.get("dtype", "")), "type_mult": tmult}


## Overpower / Versatile: the extra die of a critical (also one that is Blocked), rolled once, only
## when the d20 is good enough; the defender sees it before choosing.
func roll_crit_die(att: Dictionary, def: Dictionary, roll: Dictionary, reaction := "none", cover := "none", extra := {}) -> void:
	var expr := WeaponGroups.crit_die(roll.get("props", {}), str(roll.kind))
	if expr == "" or roll.has("crit_extra") or not preview(att, def, roll, reaction, cover, extra).would_crit:
		return
	roll.crit_extra = {"expr": expr, "total": int(dice.roll_expr(expr).total),
		"name": WeaponGroups.title("overpower" if roll.props.has("overpower") else "versatile")}


## Wild Swing's damage from a miss lands (after anything that could still save the miss).
func land_miss(att: Dictionary, res: Dictionary) -> Array[String]:
	var def := state.token(int(res.get("target_id", -1)))
	if def.is_empty() or res.get("hit", false):
		return []
	var lines: Array[String] = []
	if not res.get("miss_counted", false):
		res.miss_counted = true      # (a final miss: Rapid Correction / Offbeat Recovery had their chance)
		lines.append_array(ally_missed(att, res))
	if res.get("miss_landed", false) or (int(res.get("miss_damage", 0)) <= 0 and int(res.get("absorbed", 0)) <= 0):
		return lines
	res.miss_landed = true
	lines.append("   Wild Swing: the miss still deals %d damage (after Guard %d)." % [int(res.miss_damage), int(res.guard)])
	_wear_barrier(def, int(res.absorbed))
	dmg_source = att
	lines.append_array(apply_damage(def, int(res.miss_damage), false, str(res.get("dtype", ""))))
	dmg_source = {}
	return lines


## Songs whose bonus drops after an ally's miss (spec effect "after_ally_miss": the new aura value).
## Secret Art: Full Combo (0.13.3): "If an ally misses an attack, this bonus is reduced to +1." An
## ally is another creature on the singer's side; the text names no range and no end, so any ally's
## miss counts and the song keeps +1 until it ends (singing it again starts at +4). Offbeat Recovery
## used on that miss (res.combo_kept: the singers it protects) "make[s] it not count as a miss".
## PRIVATE BUILD 2026-12-13.
func ally_missed(att: Dictionary, res: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for a in state.tokens:
		if int(a.id) == int(att.id) or str(a.get("side", "")) != str(att.get("side", "")):
			continue
		if (res.get("combo_kept", []) as Array).has(int(a.id)):
			continue
		for e in a.get("effects", []):
			if not e.has("after_ally_miss") or (e.get("aura", {}) as Dictionary).is_empty():
				continue
			var low := int(e.after_ally_miss)
			if int(e.aura.get("value", 0)) > low:
				e.aura.value = low
				lines.append("   %s: %s missed, so %s's song bonus drops to +%d." % [e.get("name", "Song"), att.name, a.name, low])
	return lines


## The song effects `singer` has whose bonus an ally's miss would still lower (Full Combo at +4).
func miss_sensitive_songs(singer: Dictionary) -> Array:
	return (singer.get("effects", []) as Array).filter(func(e): return e.has("after_ally_miss") \
		and int((e.get("aura", {}) as Dictionary).get("value", 0)) > int(e.after_ally_miss))


## Resolve an attack once the defender has chosen. Pays the attacker's AP / RP and the
## defender's RP, applies the damage, and returns the result plus log lines.
## roll.again: the same attack once more, after something saved its miss (Rapid Correction, Offbeat
## Recovery). Both sides have paid for it, and it is logged as the same attack.
func resolve(att: Dictionary, def_in: Dictionary, roll: Dictionary, reaction: String, cover: String, extra := {}) -> Dictionary:
	var kind := str(roll.kind)
	# Grapple: attacks directed at the grappled target hit the grappler, who can't defend
	var def := grapple_redirect(def_in)
	var redirected := int(def.id) != int(def_in.id)
	if redirected:
		reaction = "block" if bool(def.get("hugging", false)) else "none"      # Just a Hug: it Blocks for them
		extra = {}
	var guard_in := {}
	if not redirected and int(extra.get("redirect_to", -1)) >= 0:
		# a guard's reaction (Intercept, Guard Dog, VIP Protection...): the attack hits the guard
		var g := state.token(int(extra.redirect_to))
		if not g.is_empty() and alive(g):
			guard_in = def_in
			def = g
	def.attacked_recently = true     # no Hide until the end of its next turn
	if tricked(def, roll) and has_flag(def, "instinct"):
		def.instinct_used = true     # Instinct: only the first stealth attack each encounter loses its Trick Attack
	if not is_opportunity(kind):
		remove_condition(att, "lunge")
	att.erase("stealth_attack")
	var props: Dictionary = roll.get("props", {})
	var group_lines := _note_duel(att, def_in, roll)
	if active() and is_current(att) and not is_opportunity(kind):
		att.attacked_turn = true
	if int(roll.get("by", -1)) == int(att.id):
		att.erase("drawn")      # Hidden Weapon: only "the next attack you make"
	var again: bool = roll.get("again", false)
	if props.has("hidden_weapon") and active():
		if roll.get("hidden_draw", false):
			att.hidden_used = true
		var drawn: Array = att.get("drawn_weapons", [])
		if not drawn.has(str(roll.weapon)):
			att.drawn_weapons = drawn + [str(roll.weapon)]      # in hand now: no longer hidden this fight
	if has_cond(att, "hiding") and props.has("stealthy_throwing"):
		# "Making an attack while stealthed with this weapon does not break your stealth"; only "the first
		# attack the hidden attacker makes gains the Trick Attack keyword"
		conds(att).hiding.trick_spent = true
	elif has_cond(att, "hiding"):
		remove_condition(att, "hiding")  # attacking ends Hiding (the attack itself was from stealth)
	if active() and not again:
		var prone_extra := 1 if flag(att, "prone") and kind != "rock" and not roll.get("prone_ok", false) else 0
		if is_opportunity(kind):
			att.rp = int(att.get("rp", 0)) - int(OPP_RP.get(kind, 0)) - prone_extra
		elif not roll.get("free", false):
			spend_ap(att, int(AP_COST.get(kind, 0)) + prone_extra + int(roll.get("extra_ap", 0)))
			att.acted = true
		if int(roll.get("unbalanced_ap", 0)) > 0:
			spend_ap(att, int(roll.unbalanced_ap))
			group_lines.append("   Unbalanced: this attack cost %s 1 extra AP." % att.name)
	var react := reaction
	var opts_ok := false
	var react_cost := 0
	for o in reactions_for(def, roll):
		if o.id == react and o.ok:
			opts_ok = true
			react_cost = int(o.rp)
	if str(extra.get("free_reaction", "")) != "" and react == str(extra.free_reaction):
		opts_ok = true      # a reaction ability already paid for this Dodge / Block
		react_cost = 0
	if again and str(roll.get("reacted", "none")) != "none":
		opts_ok = true      # paid the first time (a Dodge turned into a Block is free)
	if not opts_ok:
		react = "none"
	if not again:
		roll.reacted = react
	var hallow_lines: Array[String] = []
	if react != "none" and active() and not again:
		if duel_ready(def, roll) and str(extra.get("free_reaction", "")) == "":
			def.duel.used = true
			group_lines.append("   Dueling: %s's %s costs 0 RP." % [def.name, react.capitalize()])
		elif flag(def, "defend"):
			def.erase("defend")
		else:
			def.rp = int(def.get("rp", 0)) - react_cost
			hallow_lines = rp_spent(def)
	roll_crit_die(att, def, roll, react, cover, extra)
	var res := preview(att, def, roll, react, cover, extra)
	res.target_id = int(def.id)
	if has_cond(def, "illumination"):
		remove_condition(def, "illumination")   # consumed even on a miss
	if res.hit:
		_wear_barrier(def, int(res.absorbed))
	if res.crit and has_cond(def, "expose"):
		remove_condition(def, "expose")
	if res.crit and has_cond(att, "thread_triumph"):
		# Thread of Triumph: gone once its bearer scores a critical; its giver may then spend 1 RP on Haste
		att.triumph_by = int(conds(att).thread_triumph.get("source", -1))
		remove_condition(att, "thread_triumph")
		roll.triumph = true      # (one roll against several targets keeps its crit range)
	def.erase("surprised")   # "until they take their first turn or are attacked once"
	def.erase("play_dead")
	var lines: Array[String] = []
	lines.append_array(hallow_lines)
	if redirected:
		lines.append("   %s is grappled: the attack hits %s instead (no defence)." % [def_in.name, def.name])
	if not guard_in.is_empty():
		lines.append("   %s steps in: the attack on %s hits %s instead." % [def.name, guard_in.name, def.name])
	var wname := ("" if str(roll.weapon) == "" or kind == "rock" else " (%s)" % roll.weapon)
	var aname: String = ATTACK_NAMES.get(kind, kind)
	if str(roll.get("name", "")) != "":
		aname = "%s (%s)" % [roll.name, aname]
	var head := "[b]%s[/b] → [b]%s[/b]: %s%s" % [att.name, def.name, aname, wname]
	var acc_txt := "accuracy d20 [%d] %+d = [b]%d[/b]" % [roll.d20, roll.acc_bonus, roll.accuracy]
	if roll.sure_hit:
		acc_txt = "sure hit"
	var react_txt: String = {"none": "takes it", "dodge": "Dodges (Evasion %d)" % res.evasion,
		"block": "Blocks (Guard %d)" % res.guard}[react]
	if res.downed_target and not roll.sure_hit:
		react_txt = "is downed (sure hit, full pierce)"
	if again:
		head = "   The same attack, now %s" % ("a Precise Attack" if kind.ends_with("precise") else "with Lock On")
	lines.append("%s — %s vs Evasion %d, damage %s %s = %d; %s %s." % [head, acc_txt, res.evasion,
		roll.expr, str(roll.dice), roll.damage, def.name, react_txt])
	if not res.hit:
		lines.append("   [color=#7a6446]Miss.[/color]")
		if not roll.get("hold_miss", false):
			lines.append_array(land_miss(att, res))
	else:
		var crit_txt := "  [color=#8a5a1e]CRITICAL — max damage %d, half-pierce[/color]" % res.raw if res.crit else ""
		if res.nat20 and react == "block":
			crit_txt = "  [color=#8a5a1e](natural 20, blocked: no crit)[/color]"
		var notes := ""
		if not (res.group_notes as Array).is_empty():
			notes += ", " + ", ".join(res.group_notes)
		if int(res.guard_ignored_by_weapon) > 0:
			notes += ", weapon ignores %d Guard" % int(res.guard_ignored_by_weapon)
		if int(res.absorbed) > 0:
			notes += ", barrier absorbs %d" % res.absorbed
		if int(res.shield) > 0:
			notes += ", shield blocks up to %d" % res.shield
		if float(res.get("type_mult", 1.0)) != 1.0:
			notes += ", %s damage x%s" % [str(res.dtype).capitalize(), str(res.type_mult)]
		lines.append("   Hit%s: %d damage after Guard %d%s." % [crit_txt, res.damage, res.guard, notes])
		dmg_source = att
		lines.append_array(apply_damage(def, res.damage, false, str(res.get("dtype", ""))))
		dmg_source = {}
		if has_flag(att, "true_death") and int(res.damage) > 0 and not bool(roll.get("ranged", false)) and str(roll.get("weapon", "")) != "":
			def.max_hp = maxi(1, int(def.get("max_hp", 1)) - int(res.damage))   # True Death: max HP lowered too
			lines.append("   %s's max HP drops to %d (True Death)." % [def.name, int(def.max_hp)])
		if roll.get("delayed", false):
			roll.keep_crit_die = bool(res.would_crit)
			lines.append_array(hold_damage(att, def, roll, bool(res.crit)))
	lines.append_array(group_lines)
	if int(extra.get("after_no_damage", 0)) > 0 and int(res.damage) + int(res.miss_damage) <= 0:
		lines.append_array(add_condition(att, "mandate", 0, until_start_of(int(def.id)), int(def.id)))     # Unmoving Mountain
	res.lines = lines
	res.roll = roll
	return res


## A barrier loses what it absorbed.
func _wear_barrier(def: Dictionary, absorbed: int) -> void:
	if absorbed <= 0:
		return
	var left := cond_value(def, "barrier") - absorbed
	if left <= 0:
		remove_condition(def, "barrier")
	else:
		conds(def).barrier.value = left


## An attack's damage roll landing outside the attack itself (Delayed Hit, Devil's Blow): no accuracy
## and no reaction, but barrier, Guard, piercing, damage type and wounds as they are now.
func take_roll(att: Dictionary, def: Dictionary, roll: Dictionary, why: String) -> Array[String]:
	var r := roll.duplicate()
	r.sure_hit = true
	r.delayed = false
	var res := preview(att, def, r, "none", "none")
	_wear_barrier(def, int(res.absorbed))
	var lines: Array[String] = ["   %s: %s takes %d (damage roll %d, Guard %d)." % [why, def.name, int(res.damage), int(res.raw), int(res.guard)]] as Array[String]
	dmg_source = att
	lines.append_array(apply_damage(def, int(res.damage), false, str(res.dtype)))
	dmg_source = {}
	return lines


## Delayed Hit: token.delayed = [{by, roll}], what will land on it and whose turn start that waits for.
func hold_damage(att: Dictionary, def: Dictionary, roll: Dictionary, crit: bool) -> Array[String]:
	var r := roll.duplicate(true)
	r.force_crit = crit
	if not active():
		return take_roll(att, def, r, "Delayed Hit")      # no turns to wait for
	var held: Array = def.get("delayed", [])
	held.append({"by": int(att.id), "roll": r})
	def.delayed = held
	return ["   No damage yet: it lands at the start of %s's next turn, against %s's Guard then." % [att.name, def.name]] as Array[String]


func land_delayed(att: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for def in state.tokens.duplicate():
		for d in (def.get("delayed", []) as Array).duplicate():
			if int(d.by) != int(att.id):
				continue
			_drop_delayed(def, d)
			if alive(def):
				lines.append_array(take_roll(att, def, d.roll, "The delayed hit lands"))
	return lines


func _drop_delayed(def: Dictionary, d: Dictionary) -> void:
	(def.delayed as Array).erase(d)
	if (def.delayed as Array).is_empty():
		def.erase("delayed")


## Take damage: temporary HP first, then HP. Handles downed, mortally wounded and death.
func apply_damage(t: Dictionary, dmg: int, true_damage := false, dtype := "") -> Array[String]:
	var lines: Array[String] = []
	if dmg <= 0 or not t.has("hp"):
		return lines
	# airships (and a rider on an Aerial Staff): the shield takes the damage first
	if str(t.get("kind", "")) == "airship":
		var a := Airships.damage(int(t.get("shield", 0)), int(t.hp), dmg)
		t.shield = int(a.shield)
		t.hp = int(a.hp)
		lines.append("   %s: shield %d, %d / %d HP." % [t.name, int(t.shield), int(t.hp), int(t.get("max_hp", t.hp))])
		if bool(a.crashed):
			t.dead = true
			lines.append("   [color=#9c2a1c][b]%s can't fly any more and crashes![/b][/color]" % t.name)
			lines.append_array(crash_ship(t))
		return lines
	if t.has("staff") and int(t.staff.get("shield_left", 0)) > 0:
		var soak := mini(int(t.staff.shield_left), dmg)
		t.staff.shield_left = int(t.staff.shield_left) - soak
		dmg -= soak
		lines.append("   %s's staff shield takes %d (%d left)." % [t.name, soak, int(t.staff.shield_left)])
		if dmg <= 0:
			return lines
	if t.has("clone_of"):
		# a Bunshin clone shares its maker's HP
		var orig := state.token(int(t.clone_of))
		if not orig.is_empty() and alive(orig):
			lines.append("   (the clone's damage goes to %s)" % orig.name)
			lines.append_array(apply_damage(orig, dmg, true_damage, dtype))
			t.hp = int(orig.hp)
			if not alive(orig) or flag(orig, "downed"):
				t.dead = true
			return lines
	if has_cond(t, "crystal_stasis"):
		dmg = maxi(0, dmg - 200)      # Diamondize Potion: all damage reduced by 200
		lines.append("   %s's crystal stasis absorbs the blow." % t.name)
		if dmg <= 0:
			return lines
	var r := Checks.take_damage(int(t.hp), int(t.get("temp_hp", 0)), dmg, true_damage)
	var was_downed := flag(t, "downed")
	if has_cond(t, "bestial_wrath") and int(r.hp) <= 1:
		r.hp = 1        # Bestial Wrath: can't drop below 1 HP; it ends at 1 HP
		remove_condition(t, "bestial_wrath")
		lines.append("   %s's Bestial Wrath holds it at 1 HP (and ends)." % t.name)
	t.hp = int(r.hp)
	t.temp_hp = int(r.temp_hp)
	var p := profile(t)
	var max_hp := int(t.get("max_hp", t.hp))
	lines.append("   %s: %d / %d HP%s." % [t.name, int(t.hp), max_hp,
		(" (%d temp)" % int(t.temp_hp)) if int(t.temp_hp) > 0 else ""])
	lines.append_array(flight_drop(t))
	if beast_form(t) in ["cat-form", "dog-form"] and not form_freed(t):
		# "If you take damage in Cat (Dog) Form, you immediately return to your normal form." (Seal Form has no such line)
		lines.append("   %s is knocked out of %s." % [t.name, FORM_NAMES[beast_form(t)]])
		end_form(t)
	if int(t.hp) > 0:
		return lines
	# Grunts die at 0; player characters and heroic / boss humanoids go down; other heroic
	# creatures die (the GM can change this by healing them back up).
	var can_be_downed: bool = p.rank == "pc" or (p.rank != "grunt" and p.humanoid)
	if not can_be_downed:
		t.dead = true
		t.prone = true
		lines.append("   [color=#9c2a1c][b]%s dies.[/b][/color]" % t.name)
		if t.has("rescuing"):
			t.erase("rescuing")
		if t.has("summoned_by"):
			var sb := state.token(int(t.summoned_by))
			if not sb.is_empty():
				var lost: Array = sb.get("lost_summons", [])
				lost.append(int(t.id))       # Quick Revive brings back the most recent one
				sb.lost_summons = lost
				if active() and str(t.get("lost_ends", "")) != "":
					# Summon Animal: "When an animal summoned through this ability dies, you cannot use
					# this ability again until the end of the encounter"
					sb.enc_used = (sb.get("enc_used", []) as Array) + ["lost:" + str(t.lost_ends)]
		if str(t.get("kind", "")) == "mount" and t.has("rider"):
			# a slain mount throws its rider: "forcefully dismounted and knocked prone in their square";
			# from a flying mount "he begins to fall to the ground and takes falling damage as normal"
			var rider := state.rider_of(t)
			if not rider.is_empty():
				lines.append_array(throw_rider(rider, "its mount is slain", true, true))
			t.erase("rider")
		if is_flying(t) or int(t.get("elev", 0)) > 0:
			ground(t)        # the body falls out of the sky
		return lines
	if not was_downed:
		t.downed = true
		t.prone = true
		t.downed_count = int(t.get("downed_count", 0)) + 1
		# Curse of Vampirism: "you no longer receive Wounds unless the damage that reduced your HP
		# to 0 was fire, holy or true damage" - this down doesn't count for the injury roll
		if is_vampire(t) and not true_damage and not DamageTypes.main_of(dtype) in ["fire", "holy"]:
			t.downed_safe = int(t.get("downed_safe", 0)) + 1
		if has_flag(t, "feign_death") and not flag(t, "feigned"):
			t.feigned = true
			t.play_dead = true       # Feign Death: Play Dead for free (+10)
			lines.append("   %s plays dead (Feign Death, +10)." % t.name)
		lines.append("   [color=#9c2a1c][b]%s is downed[/b] and falls prone.[/color]" % t.name)
		# "they fall prone": a downed rider falls from the saddle; a downed flyer falls out of the air
		if not state.mount_of(t).is_empty():
			lines.append_array(throw_rider(t, "downed", false, false))
		elif int(t.get("elev", 0)) > 0:
			lines.append_array(fall_from_air(t))
		elif is_flying(t):
			ground(t)
		# Concentration ends when downed, and upkeep can't be paid while downed
		for ef in (t.get("effects", []) as Array).duplicate():
			if str(ef.get("kind", "")) == "concentration" or not (ef.get("upkeep", {}) as Dictionary).is_empty():
				(t.effects as Array).erase(ef)
				lines.append("   %s's %s ends." % [t.name, ef.get("name", "effect")])
				lines.append_array(end_effect_conds(t, ef))
	if int(t.hp) <= -max_hp and not flag(t, "mortal"):
		t.mortal = true
		lines.append("   [color=#9c2a1c][b]%s is mortally wounded[/b] — dies at the end of the encounter unless healed.[/color]" % t.name)
	return lines


## Mortal wound (rulebook "Downed"): "If they are still mortally wounded at the start of their
## turn, any effects they have active or applied automatically vanish." Ruling 2026-12-03: their
## own conditions and effects, the conditions they put on others, their zones and ability terrain;
## their summons stay.
func mortal_vanish(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var tid := int(t.id)
	var own: Dictionary = t.get("conditions", {})
	if not own.is_empty():
		lines.append("   %s's own effects vanish (%s)." % [t.name, ", ".join(own.keys().map(func(n): return str(n).capitalize()))])
		t.conditions = {}
	for ef in (t.get("effects", []) as Array).duplicate():
		lines.append("   %s's %s vanishes." % [t.name, ef.get("name", "effect")])
	t.effects = []
	for o in state.tokens:
		if int(o.id) == tid:
			continue
		var oc: Dictionary = o.get("conditions", {})
		for n in oc.keys():
			if int((oc[n] as Dictionary).get("source", -1)) == tid and str(n) != "prone":
				remove_condition(o, str(n))
				lines.append("   %s's %s (from %s) vanishes." % [o.name, str(n).capitalize(), t.name])
		for d in (o.get("delayed", []) as Array).duplicate():
			if int(d.by) == tid:
				_drop_delayed(o, d)
	for z in state.zones.duplicate():
		if int(z.get("owner", -1)) == tid:
			state.zones.erase(z)
			lines.append("   %s vanishes." % z.name)
	for p in state.placed.duplicate():
		if int(p.get("owner", -1)) == tid:
			for cc in p.cells:
				state.map.set_terrain(Vector2i(int(cc[0]), int(cc[1])), int(cc[2]))
			state.placed.erase(p)
			state.terrain_dirty = true
			lines.append("   %s vanishes from the map." % p.name)
	return lines


## Injuries from being downed this fight that still count (prevented ones and a vampire's safe
## downs taken off). The rulebook rolls once if any are left.
func downed_injuries(t: Dictionary) -> int:
	return int(t.get("downed_count", 0)) - int(t.get("downed_safe", 0)) - int(t.get("injury_prevented", 0))


## "Prevent one injury" (Phoenix Tears, Consume Enemy, First Aid): one fewer injury from being
## downed this fight.
func prevent_injury(t: Dictionary) -> Array[String]:
	if int(t.get("downed_count", 0)) - int(t.get("downed_safe", 0)) - int(t.get("injury_prevented", 0)) <= 0:
		return ["   %s has no injury to prevent." % t.name] as Array[String]
	t.injury_prevented = int(t.get("injury_prevented", 0)) + 1
	var left := downed_injuries(t)
	return ["   One of %s's injuries is prevented (%d left from being downed)." % [t.name, left]] as Array[String]


func heal(t: Dictionary, n: int) -> Array[String]:
	var lines: Array[String] = []
	if not t.has("hp") or flag(t, "dead"):
		return lines
	var max_hp := int(t.get("max_hp", t.hp))
	t.hp = mini(max_hp, int(t.hp) + n)
	lines.append("   %s heals %d: %d / %d HP." % [t.name, n, int(t.hp), max_hp])
	if int(t.hp) > -max_hp and flag(t, "mortal"):
		t.erase("mortal")
		lines.append("   %s is no longer mortally wounded." % t.name)
	if int(t.hp) > 0 and flag(t, "downed"):
		t.erase("downed")
		lines.append("   %s is no longer downed (still prone)." % t.name)
	return lines


# ================================================================ basic actions

## Basic actions available to a token right now: [{id, name, cost, ok, why, target: bool}].
func actions_for(t: Dictionary) -> Array:
	var out := []
	var p := profile(t)
	var downed := flag(t, "downed")
	var mine := active() and is_current(t) and can_act(t)
	var add := func(id: String, nm: String, ok: bool, why: String, target := false):
		var cost := hide_cost(t) if id == "hide" else int(AP_COST.get(id, 0))
		if id == "interact":
			cost = maxi(0, cost - cond_value(t, "interact_minus"))      # Extra Arms, Fast Hands
		if ok and mine and int(t.get("ap", 0)) < cost:
			ok = false
			why = "needs %d AP" % cost
		out.append({"id": id, "name": nm, "cost": cost, "ok": ok and mine, "why": why if mine else "not their turn", "target": target})
	if downed:
		add.call("grit", "Grit (heal 4)", true, "")
		add.call("play_dead", "Play Dead", not flag(t, "play_dead"), "already playing dead")
		return out
	add.call("stand", "Stand", flag(t, "prone"), "not prone")
	add.call("defend", "Defend", not flag(t, "defend"), "already defending")
	add.call("disengage", "Disengage", not flag(t, "disengage"), "already disengaged")
	add.call("hunker", "Hunker Down", has_low_cover_nearby(t) and not flag(t, "hunker"), "no low cover next to it")
	add.call("push", "Push 5 ft", not flag(t, "prone"), "prone", true)
	add.call("interact", "Interact (1 AP)", true, "")
	var hc := can_hide(t)
	add.call("hide", "Hide (%d AP)" % hide_cost(t), hc.ok and (not mine or int(t.get("ap", 0)) >= hide_cost(t)), hc.why if not hc.ok else "needs %d AP" % hide_cost(t))
	add.call("search", "Search (%d ft)" % search_range(t), true, "")
	add.call("overwatch", "Overwatch", not t.has("overwatch"), "already watching", true)
	add.call("aurasense", "Aurasense (0 AP)", true, "", true)
	if t.has("grappling"):
		add.call("release", "Let go of the grapple (0 AP)", true, "")
	else:
		add.call("grapple", "Grapple", not t.has("grappled_by"), "grappled", true)
	if t.has("grappled_by"):
		add.call("escape", "Escape the grapple (1 AP)", true, "")
	if t.has("grabbing"):
		add.call("let_go", "Let go of the ally (0 AP)", true, "")
	else:
		add.call("grab_ally", "Grab a downed ally", true, "", true)
	add.call("prepare", "Prepare an action…", int(t.get("ap", 0)) >= 1, "needs 1 AP")
	var fc := can_flee(t)
	if fc.ok or fc.why == "spend all AP as the first action of the turn":
		add.call("flee", "Escape the battle (all AP)", fc.ok, fc.why)
	if has_cond(t, "burning"):
		add.call("extinguish", "Put out Burning", true, "")
	if p.rank == "grunt":
		add.call("retreat", "Retreat (no opportunity attacks)", not flag(t, "retreat_used"), "once per turn")
	return out


## The door next to a token (closed first), or (-1, -1).
func _door_next_to(t: Dictionary) -> Vector2i:
	var best := Vector2i(-1, -1)
	for f in state.cells_of(t):
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var c: Vector2i = f + d
			if state.map.in_bounds(c) and state.map.terrain(c) in [BattleMap.T.DOOR, BattleMap.T.DOOR_OPEN]:
				if state.map.terrain(c) == BattleMap.T.DOOR:
					return c
				best = c
	return best


## Do a basic action that has no target. Returns {ok, lines}.
func do_action(t: Dictionary, id: String) -> Dictionary:
	var act := {}
	for a in actions_for(t):
		if a.id == id:
			act = a
	if act.is_empty() or not act.ok or act.target:
		return {"ok": false, "lines": [], "why": act.get("why", "not available")}
	var sand := end_sand_ambush(t, str(act.get("name", id)))
	if id == "escape" or id == "flee":
		var er: Dictionary = escape_grapple(t, false) if id == "escape" else flee(t)
		var el: Array = sand.duplicate()
		el.append_array(er.get("lines", []))
		er.lines = el
		return er
	spend_ap(t, int(act.cost))
	var lines: Array[String] = sand
	match id:
		"hide":
			add_condition(t, "hiding")
			lines.append("[b]%s[/b] hides (%d AP): enemies can't see or target them until they move, attack or use an ability without the Stealth keyword." % [t.name, int(act.cost)])
		"search":
			lines.append("[b]%s[/b] searches (2 AP, %d ft):" % [t.name, search_range(t)])
			lines.append_array(search(t))
		"release":
			for ef in (t.get("effects", []) as Array).duplicate():
				if str(ef.get("id", "")) == "grapple":
					(t.effects as Array).erase(ef)
			lines.append_array(release_grapple(t, "let go"))
		"let_go":
			var a := state.token(int(t.get("grabbing", -1)))
			t.erase("grabbing")
			lines.append("[b]%s[/b] lets go of %s." % [t.name, a.get("name", "the ally")])
		"stand":
			t.erase("prone")
			lines.append("[b]%s[/b] stands up (1 AP)." % t.name)
		"defend":
			t.defend = true
			lines.append("[b]%s[/b] Defends (3 AP): the next Dodge or Block before their next turn costs 0 RP." % t.name)
		"disengage":
			t.disengage = true
			lines.append("[b]%s[/b] Disengages (2 AP): no attacks of opportunity until their next turn." % t.name)
		"hunker":
			t.hunker = true
			lines.append("[b]%s[/b] Hunkers Down (2 AP): low cover next to them counts as high cover until their next turn." % t.name)
		"interact":
			remove_condition(t, "interact_minus")
			var door := _door_next_to(t)
			if door.x >= 0:
				var was := state.map.terrain(door)
				state.map.set_terrain(door, BattleMap.T.DOOR_OPEN if was == BattleMap.T.DOOR else BattleMap.T.DOOR)
				lines.append("[b]%s[/b] %s the door (%d AP)." % [t.name, "opens" if was == BattleMap.T.DOOR else "closes", int(act.cost)])
				t.door_changed = true
			else:
				lines.append("[b]%s[/b] interacts with an object (%d AP)." % [t.name, int(act.cost)])
		"extinguish":
			remove_condition(t, "burning")
			lines.append("[b]%s[/b] puts out the flames (1 AP)." % t.name)
		"retreat":
			t.retreat = true
			t.retreat_used = true
			lines.append("[b]%s[/b] Retreats (1 AP): can't be targeted by attacks of opportunity this turn." % t.name)
		"grit":
			lines.append("[b]%s[/b] uses Grit (2 AP)." % t.name)
			lines.append_array(heal(t, 6 if has_flag(t, "demonblood") else 4))
		"play_dead":
			t.play_dead = true
			lines.append("[b]%s[/b] plays dead (4 AP). The GM may call for a Deception check." % t.name)
	return {"ok": true, "lines": lines}


## Fall damage (rulebook "Jumping & Falling"): 1d6 true damage per 10 ft fallen; 30 ft or more of
## fall damage also knocks prone. Jumping down on purpose counts the fall as 30 ft lower. A knockback
## that can't move the full distance deals fall damage for the distance it couldn't move.
func fall_damage(t: Dictionary, feet: int, jumped := false, sure := false) -> Array[String]:
	var lines: Array[String] = []
	if has_cond(t, "glide") and feet > 0 and not sure:
		# Glide: "You slow down your falling speed to 15ft per round and you are able to move
		# horizontally as if normally moving. If you hit the ground while Glide is active, you do
		# not take any falling damage and this effect ends." In a fight it floats down 15 ft at the
		# end of each of its turns; out of a fight (no rounds) it simply lands.
		if active() and t.has("cell") and feet > GLIDE_RATE:
			t.elev = feet
			t.gliding = true
			return ["   %s glides: falling 15 ft a round from %d ft, free to move sideways; no fall damage on landing." % [t.name, feet]] as Array[String]
		remove_condition(t, "glide")
		return ["   %s glides down safely." % t.name] as Array[String]
	if has_cond(t, "graceful") and not sure:
		feet -= 50                        # Graceful Landing: falls count 50 ft lower
	var ft := maxi(0, feet - (30 if jumped else 0))
	var n := ft / 10
	if n <= 0 or not alive(t):
		return lines
	var r := dice.roll(n, 6)
	lines.append("   %s takes fall damage for %d ft: %s = %d true damage." % [t.name, ft, str(r.rolls), int(r.total)])
	lines.append_array(apply_damage(t, int(r.total), true))
	if ft >= 30 and alive(t) and not flag(t, "prone"):
		lines.append_array(add_condition(t, "prone"))
	return lines


## Push: 2 AP, 5 ft, a target the same size or smaller, straight away from the pusher.
## The target may spend 1 RP to resist. Returns {ok, why, lines, moved}.
func push(att: Dictionary, def: Dictionary, resist: bool) -> Dictionary:
	var out := {"ok": false, "why": "", "lines": [], "moved": false}
	if active() and (not is_current(att) or int(att.get("ap", 0)) < AP_COST.push):
		out.why = "needs 2 AP on its own turn"
		return out
	if distance_ft(att, def) > 5 or int(att.id) == int(def.id) or not alive(def):
		out.why = "target must be next to it"
		return out
	if BattleMap.size_cells(def.size) > BattleMap.size_cells(att.size) or \
			(def.size == "Medium" and att.size in ["Small", "Tiny"]) or (def.size == "Small" and att.size == "Tiny"):
		out.why = "target is bigger"
		return out
	spend_ap(att, AP_COST.push)
	out.ok = true
	var lines: Array[String] = []
	if resist and rp_now(def) >= 1 and not flag(def, "downed"):
		def.rp = int(def.rp) - 1
		lines.append("[b]%s[/b] pushes [b]%s[/b] (2 AP) — %s spends 1 RP and holds their ground." % [att.name, def.name, def.name])
		out.lines = lines
		return out
	var ac := Vector2(TableState.cell_of(att)) + Vector2.ONE * BattleMap.size_cells(att.size) * 0.5
	var dc := Vector2(TableState.cell_of(def)) + Vector2.ONE * BattleMap.size_cells(def.size) * 0.5
	var dir := dc - ac
	var step := Vector2i(signi(roundi(dir.x * 10)), signi(roundi(dir.y * 10)))
	if absf(dir.x) > absf(dir.y) * 2.0:
		step.y = 0
	elif absf(dir.y) > absf(dir.x) * 2.0:
		step.x = 0
	var dest := TableState.cell_of(def) + step
	if forced_step_ok(def, dest):
		var was := TableState.cell_of(def)
		def.cell = [dest.x, dest.y]
		out.moved = true
		lines.append("[b]%s[/b] pushes [b]%s[/b] 5 ft (2 AP)." % [att.name, def.name])
		lines.append_array(forced_moved(def, was, "pushed"))
	else:
		lines.append("[b]%s[/b] pushes [b]%s[/b] (2 AP), but there's no room behind them." % [att.name, def.name])
	out.lines = lines
	return out


# ================================================================ dispelling magic
## Conditions and active effects carry the keywords of the ability that made them ("kw"). A
## temporary magic effect: made by a Spell or Enchantment, with a duration (not permanent), not a
## Secret Art or Bounded Field. Illusions: made by an Illusion ability.

static func _magic_kw(kw: Array, kind: String) -> bool:
	if kind == "illusion":
		return kw.has("Illusion")
	return (kw.has("Spell") or kw.has("Enchantment")) and not kw.has("Secret Art") and not kw.has("Bounded Field")


## The dispellable effects on `t`: [{"cond": name} | {"effect": ef}] (kind "magic" or "illusion").
func magic_effects(t: Dictionary, kind := "magic") -> Array:
	var out := []
	for n in conds(t):
		var e: Dictionary = conds(t)[n]
		if _magic_kw(e.get("kw", []), kind) and (kind == "illusion" or not (e.get("until", {}) as Dictionary).is_empty()):
			out.append({"cond": n, "src": int(e.get("source", -1)), "label": cond_label(n, int(e.get("value", 0))).get_slice(" (", 0)})
	for ef in t.get("effects", []):
		if _magic_kw(ef.get("kw", []), kind):
			out.append({"effect": ef, "src": int(t.id), "label": str(ef.name)})
	return out


func remove_magic(t: Dictionary, m: Dictionary) -> Array[String]:
	if m.has("cond"):
		remove_condition(t, str(m.cond))
	else:
		(t.effects as Array).erase(m.effect)
		var out: Array[String] = ["   %s: %s is dispelled." % [t.name, m.label]]
		out.append_array(end_effect_conds(t, m.effect))
		return out
	return ["   %s: %s is dispelled." % [t.name, m.label]] as Array[String]


## The buffs a lasting effect put on its user (spec "self" conditions with no duration, kept in
## ef.self_conds) end with it: Statue Form's +5 Guard goes when Statue Form ends.
func end_effect_conds(t: Dictionary, ef: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for n in ef.get("self_conds", []):
		if has_cond(t, str(n)):
			remove_condition(t, str(n))
			out.append("   %s: %s ends with %s." % [t.name, cond_label(str(n), 0).get_slice(" (", 0).replace(" +X", "").replace(" X", ""), ef.get("name", "it")])
	return out


func dispel(t: Dictionary, kind := "magic") -> Array[String]:
	var lines: Array[String] = []
	for m in magic_effects(t, kind):
		lines.append_array(remove_magic(t, m))
	return lines


## Spell / Enchantment zones touching `t`'s square (Dispel Magic on an area).
func dispel_zones_at(t: Dictionary, radius := 0) -> Array[String]:
	var lines: Array[String] = []
	for z in state.zones.duplicate():
		if not _magic_kw(z.get("kw", []), "magic"):
			continue
		var near := in_zone(z, t)
		if not near and radius > 0:
			for cl in zone_cells(z):
				if distance_ft(t, {"cell": [cl.x, cl.y], "size": "Medium"}) <= radius:
					near = true
					break
		if near:
			state.zones.erase(z)
			lines.append("   %s is dispelled." % z.name)
	return lines


# ================================================================ elemental masteries
## A character's mastered elements: passives with spec "mastery" (Elemental Mastery: X, Chilling
## Cold), Ryujin's Mastery (one chosen, kept on the sheet), and temporary ones (mastery_<el>
## conditions from Draw Elements / Elemental Convergence, mastery_all from Spectrum Blade).

const ELEMENTS := ["arcane", "fire", "water", "earth", "wind", "lightning", "frost", "holy", "dark"]


func masteries(t: Dictionary) -> Array:
	var out: Array = []
	var ch: Character = characters.get(int(t.id))
	if ch != null and rd != null:
		var table := Abilities.effects_table()
		for idx in ch.abilities:
			var e := rd.by_index(str(idx))
			# key abilities: "You gain Fire Mastery" / "Elemental Mastery: Holy" in their benefits
			for i in range(1, 5):
				var bt := str(e.get("benefit%d" % i, ""))
				for mm in RegEx.create_from_string("(?i)(?:elemental mastery:\\s*([a-z]+)|([a-z]+) (?:elemental )?mastery(?!:))").search_all(bt):
					var el := (mm.get_string(1) + mm.get_string(2)).to_lower()
					if el == "ice":
						el = "frost"
					if ELEMENTS.has(el) and not out.has(el):
						out.append(el)
			if e.has("associatedAbility"):
				e = rd.by_index(str(e.associatedAbility))
			var sp: Dictionary = table.get(str(e.get("trueAbilityId", "")), {})
			for m in sp.get("mastery", []):
				if not out.has(m):
					out.append(m)
		if str(ch.ryujin) != "" and not out.has(ch.ryujin):
			out.append(ch.ryujin)
		# from creation choices: Elemental Affinity's element, and a mastered Acolyte's Divine element
		# ("Elemental Mastery in your chosen Divine's element (or Holy if just human)")
		var bts: Array = ch.creation.get("breakthroughs", [])
		var chs: Array = ch.creation.get("bt_choices", [])
		for i in bts.size():
			if str(bts[i]) == "elemental-affinity" and i < chs.size():
				var el := str(chs[i].get("element", "")).to_lower()
				if el == "ice":
					el = "frost"
				if ELEMENTS.has(el) and not out.has(el):
					out.append(el)
		if int(ch.class_steps.get("acolyte", 0)) >= 8:
			var dv := divine_type(t)
			var ael := dv if dv != "" and dv != "physical" else "holy"
			if not out.has(ael):
				out.append(ael)
	if has_cond(t, "mastery_all"):
		return ELEMENTS.duplicate()
	for el in ELEMENTS:
		if has_cond(t, "mastery_" + el) and not out.has(el):
			out.append(el)
	return out


func ryujin_options(t: Dictionary) -> Array:
	var ch: Character = characters.get(int(t.id))
	if ch != null and str(ch.ryujin) != "":
		return [ch.ryujin]
	return ["fire", "water", "frost", "wind", "lightning", "earth"]


# ================================================================ weapon attachments
## Rulebook "Artifice Attachments" + the official Weapon Attachment items: one attachment per
## regularly crafted weapon, set on the sheet (ch.attachments: weapon name -> {item, element}).
##   Blaster Weapon: activated (1 AP, a shell), the melee weapon fires elemental blasts to 80 ft.
##   Elemental Weapon Artifice: activated (1 AP, a shell), the weapon deals its element for a minute.
##   Buster Weapon: 0 RP when making a melee attack: +3 accuracy and +3 damage (a shell).
##   Anti-Air Weapon Sight: 0 AP (a shell): +4 accuracy with ranged attacks vs flying targets until
##   the start of your next turn.   Silencer / Transforming Weapon: noted only.

## PRIVATE BUILD (inventory): rulebook "Reload Artifice (Small Shell): 2 AP. You reload an artifice item with a
## small shell in your possession." (his table charged 1 AP and took no shell)
const RELOAD_AP := 2

const ATTACHMENTS := ["blaster-weapon", "elemental-weapon-artifice", "buster-weapon", "anti-air-weapon-sight", "silencer", "transforming-weapon"]


func _apply_attachments(t: Dictionary, ch: Character, p: Dictionary) -> void:
	var on: Dictionary = t.get("artifice_on", {})
	for w in p.weapons:
		var a: Dictionary = ch.attachments.get(str(w.name), {})
		if a.is_empty():
			continue
		w.attachment = str(a.get("item", ""))
		var el := str(a.get("element", "arcane"))
		match w.attachment:
			"blaster-weapon":
				if bool(on.get(str(w.name), false)):
					w.artifice_damage_override = true
					w.ranged = true
					w.range = 80
					w.reach_min = 0
					w.dtype = el
					w.name = str(w.name) + " (blaster)"
					w.props = {}      # an elemental blast, not a blow with the weapon
			"elemental-weapon-artifice":
				if bool(on.get(str(w.name), false)):
					w.artifice_damage_override = true
					w.dtype = el


## Attachment actions a token can take now: [{id, name, cost, weapon}].
func attachment_actions(t: Dictionary) -> Array:
	var out := []
	var ch: Character = characters.get(int(t.id))
	if ch == null:
		return out
	var on: Dictionary = t.get("artifice_on", {})
	var spent: Dictionary = t.get("shell_spent", {})
	for wn in ch.attachments:
		var a: Dictionary = ch.attachments[wn]
		if spent.get(wn, false) and not on.get(wn, false):
			out.append({"id": "reload", "weapon": wn, "cost": RELOAD_AP, "name": "%s: reload a Small Shell (%d AP)" % [wn, RELOAD_AP]})
			continue
		match str(a.get("item", "")):
			"blaster-weapon":
				out.append({"id": "blaster", "weapon": wn, "cost": 1, "name": "%s: %s" % [wn, "back to melee" if on.get(wn, false) else "Blaster mode"]})
			"elemental-weapon-artifice":
				if not on.get(wn, false):
					out.append({"id": "elemental", "weapon": wn, "cost": 1, "name": "%s: %s edge" % [wn, str(a.get("element", "arcane")).capitalize()]})
			"buster-weapon":
				if not has_cond(t, "buster"):
					out.append({"id": "buster", "weapon": wn, "cost": 0, "name": "%s: prime the Buster (+3 / +3)" % wn})
			"anti-air-weapon-sight":
				if not has_cond(t, "anti_air"):
					out.append({"id": "anti_air", "weapon": wn, "cost": 0, "name": "%s: anti-air sight" % wn})
	return out


func use_attachment(t: Dictionary, id: String, weapon: String) -> Array[String]:
	var act := {}
	for a in attachment_actions(t):
		if str(a.id) == id and str(a.weapon) == weapon:
			act = a
	if act.is_empty():
		return []
	if active() and (not is_current(t) or int(t.get("ap", 0)) < int(act.cost)):
		return ["[color=#9c2a1c]%s needs %d AP on its turn.[/color]" % [act.name, int(act.cost)]] as Array[String]
	var spent: Dictionary = t.get("shell_spent", {})
	if id == "reload":
		var rch: Character = characters.get(int(t.id))
		var owned := int(rch.items.get("small-shell", 0)) - int(t.get("shell_taken", 0)) if rch != null else 0
		if owned <= 0:
			return ["[color=#9c2a1c]%s has no Small Shell to reload with.[/color]" % t.name] as Array[String]
		spend_ap(t, int(act.cost))
		t.shell_taken = int(t.get("shell_taken", 0)) + 1      # the table takes it off the sheet (take_reload_shells)
		spent.erase(weapon)
		t.shell_spent = spent
		return ["[b]%s[/b] reloads a shell into the %s (%d AP)." % [t.name, weapon, int(act.cost)]] as Array[String]
	spend_ap(t, int(act.cost))
	if id in ["elemental", "buster", "anti_air"] or (id == "blaster" and not bool(t.get("artifice_on", {}).get(weapon, false))):
		spent[weapon] = true       # the loaded shell is used: reload before the next use
		t.shell_spent = spent
	var on: Dictionary = t.get("artifice_on", {})
	var lines: Array[String] = []
	match id:
		"blaster":
			on[weapon] = not bool(on.get(weapon, false))
			lines.append("[b]%s[/b] switches the %s to %s (%d AP)%s." % [t.name, weapon, "Blaster mode: elemental blasts to 80 ft" if on[weapon] else "melee", int(act.cost), "" if on[weapon] else "; the shell is spent"])
		"elemental":
			on[weapon] = true
			lines.append("[b]%s[/b] activates the %s's elemental artifice (1 AP, a shell): its damage is %s for a minute." % [t.name, weapon, str(characters[int(t.id)].attachments[weapon].get("element", "arcane")).capitalize()])
		"buster":
			add_condition(t, "buster", 3)
			lines.append("[b]%s[/b] primes the Buster (a shell): the next melee attack gets +3 accuracy and +3 damage." % t.name)
		"anti_air":
			add_condition(t, "anti_air", 4, until_start_of(int(t.id)))
			lines.append("[b]%s[/b] switches on the anti-air sight (a shell): +4 accuracy with ranged attacks against flying targets until their next turn." % t.name)
	t.artifice_on = on
	return lines


# ================================================================ damage types

var _monster_types := {}


func _type_of(t: Dictionary) -> String:
	if t.has("custom"):
		return str(t.custom.get("type", ""))
	return str(rd.find("monsters", "monsterId", str(t.get("monster", ""))).get("type", "")) if rd else ""


func _monster_type_info(t: Dictionary) -> Dictionary:
	var mid := str(t.get("monster", ""))
	if mid == "" or rd == null:
		return {"mods": {}, "attack_type": "", "dr": {}, "pierce": []}
	if not _monster_types.has(mid):
		_monster_types[mid] = DamageTypes.monster_info(rd, mid)
	return _monster_types[mid]


## Damage multiplier for `t` taking `dtype` damage: its type condition and its passives.
func type_mult(t: Dictionary, dtype: String) -> float:
	var main := DamageTypes.main_of(dtype)
	if main == "":
		return 1.0
	var mult := 1.0
	for cn in DamageTypes.TYPE_CONDS:
		if has_cond(t, cn):
			mult *= float(DamageTypes.TYPE_CONDS[cn].get(main, 1.0))
	var mi := _monster_type_info(t)
	mult *= float((mi.mods as Dictionary).get(main, 1.0))
	return mult


## Firing a proficient wand offers its built-ins and the wielder's current masteries.
func wand_choices(t: Dictionary, w: Dictionary) -> Array:
	if not w.has("wand_key") or not WeaponGroups.active(w, "light").has("magic_blast") or w.get("artifice_damage_override", false):
		return []
	var choices: Array = w.built_in.duplicate()
	for element in masteries(t):
		if ELEMENTS.has(element) and not choices.has(element):
			choices.append(element)
	return choices


func wand_element(t: Dictionary, w: Dictionary, choices: Array) -> String:
	var selected := str(WandProperty.dictionary(t.get("wand_firing")).get(w.wand_key, ""))
	return selected if choices.has(selected) else str(choices[0])


## An explicit ability type, melee imbue or monster attack type takes precedence over the weapon.
func _attack_type(att: Dictionary, w: Dictionary, mods: Dictionary, kind: String) -> String:
	if str(mods.get("dtype", "")) != "":
		return str(mods.dtype)
	if not w.get("ranged", false):
		for el in DamageTypes.MAIN:
			if has_cond(att, "imbue_" + el):
				return el      # Flame Weapon / Sacrament: the weapon deals that element
	var mt := str(_monster_type_info(att).get("attack_type", ""))
	if mt != "":
		return mt
	if w.has("wand_key") and not w.get("artifice_damage_override", false):
		if kind not in ["light", "heavy", "precise"] or w.get("improvised", false):
			return "physical"  # a generic throw or an improvised attack does not fire Magic Blast
		var choices := wand_choices(att, w)
		return wand_element(att, w, choices)
	return str(w.get("dtype", "physical"))


# ================================================================ stealth, grapple, prepare...
## Rulebook 0.13.3 "Actions in combat" and "Stealth". Hiding is the "hiding" condition (hidden from
## the other side: they can't target it). Moving (except Sneak), attacking, or using an ability
## without the Stealth keyword ends it; moving next to an enemy keeps one melee attack in stealth.

## Harmful conditions a cleanse can remove ("mind" = non-physical effects like fear and charm).
const MIND_CONDS := ["fear", "charm", "shaken", "daze", "decree", "forbid", "dirge", "spirit_stigma", "doom", "anathema"]
const PHYSICAL_CONDS := ["bleeding", "burning", "toxic", "scorpion_venom", "slow", "root", "stagger", "sunder", "blinded", "unbalanced",
	"weakened", "soaked", "static", "illumination", "expose", "calcification", "disarmed", "silenced", "circuit_crash", "anti_shield", "stun"]


func harmful_conds(t: Dictionary, kind := "any") -> Array:
	if kind == "buff":      # Secret Art: Void: a buff, not a harmful effect
		return conds(t).keys().filter(func(n): return not (MIND_CONDS + PHYSICAL_CONDS).has(str(n)) and not str(n) in ["prone", "hiding"])
	var pool: Array = MIND_CONDS if kind == "mind" else (PHYSICAL_CONDS if kind == "physical" else MIND_CONDS + PHYSICAL_CONDS)
	return conds(t).keys().filter(func(n): return pool.has(str(n)))


## Stacks from abilities with the Stacking keyword: "You can only gain stacks of 1 thing with this
## keyword at the same time. Upon gaining a stack of a different kind, your original stacks are lost."
## (Plume Treading Art's Windflow, the Final Calculation's Theorem levels.)
const STACKING_CONDS := ["windflow", "theorem"]
const OVERWATCH_FT := 90
const GRAPPLE_ESCAPE := 8


func is_hidden_from(t: Dictionary, viewer: Dictionary) -> bool:
	if hostile(t, viewer) and not can_see(viewer, t):
		return true       # in the dark, out of sight
	if has_cond(t, "hiding") and hostile(t, viewer) and has_flag(viewer, "thermal") and distance_ft(t, viewer) <= 120 \
			and not has_cond(t, "presence_concealment") and not has_cond(t, "shadow_cloak"):
		return false      # Thermal Vision finds hiding creatures by their heat
	return has_cond(t, "hiding") and hostile(t, viewer)


func reveal(t: Dictionary, why: String) -> Array[String]:
	if not has_cond(t, "hiding"):
		return []
	remove_condition(t, "hiding")
	return ["   %s is no longer hidden (%s)." % [t.name, why]] as Array[String]


func hide_cost(t: Dictionary) -> int:
	return 2 if skill_bonus(t, "Stealth") >= 10 else 3


## Hide needs cover from the enemies and no attack on it since the end of its last turn.
func can_hide(t: Dictionary) -> Dictionary:
	if has_cond(t, "hiding"):
		return {"ok": false, "why": "already hidden"}
	if flag(t, "attacked_recently"):
		return {"ok": false, "why": "attacked since its last turn"}
	var foes := 0
	for e in state.tokens:
		if hostile(e, t) and alive(e) and not flag(e, "downed"):
			foes += 1
			if cover_between(e, t) == "none" and not has_cond(t, "shadow_cloak"):
				return {"ok": false, "why": "no cover from %s" % e.name}
	return {"ok": true, "why": ""}


func search_range(t: Dictionary, bonus := 0) -> int:
	return 30 + 10 * (maxi(0, skill_bonus(t, "Perception") + bonus) / 5)


## Search (2 AP): reveals hidden enemies in a 20x20 ft area within range (here: around the searcher,
## out to the range plus the area's 10 ft half-width).
func search(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var rng := search_range(t)
	var scope := scope_of(t)
	var far := search_range(t, int(scope.get("perception", 0)))      # Snipe: through the scope, past 60 ft
	for e in state.tokens:
		var d := distance_ft(t, e)
		if is_hidden_from(e, t) and (d <= rng + 10 or (not scope.is_empty() and d > int(scope.beyond_ft) and d <= far + 10)):
			lines.append_array(reveal(e, "found by %s's Search%s" % [t.name, "" if d <= rng + 10 else " through the scope"]))
	if lines.is_empty():
		lines.append("   Nothing hidden found within %d ft." % rng)
	return lines


## Overwatch (2 AP): a 90 degree, 90 ft cone toward a point until the start of its next turn.
func watches(w: Dictionary, cell: Vector2i) -> bool:
	if not w.has("overwatch") or not alive(w) or flag(w, "downed"):
		return false
	var dir := Vector2(w.overwatch[0], w.overwatch[1])
	var from := Vector2(TableState.cell_of(w)) + Vector2.ONE * BattleMap.size_cells(w.size) * 0.5
	var v := (Vector2(cell) + Vector2(0.5, 0.5)) - from
	if v.length() * BattleMap.FEET > OVERWATCH_FT or dir.length() < 0.01:
		return false
	return v.length() < 0.01 or absf(rad_to_deg(v.angle_to(dir))) <= 45.0


func watched_by(t: Dictionary) -> Dictionary:
	for w in state.tokens:
		if hostile(w, t) and watches(w, TableState.cell_of(t)):
			return w
	return {}


## Call after a token moves: a hidden mover crossing an enemy's Overwatch is revealed.
func check_overwatch(mover: Dictionary) -> Array[String]:
	if not has_cond(mover, "hiding"):
		return []
	var w := watched_by(mover)
	if w.is_empty():
		return []
	return reveal(mover, "spotted by %s's Overwatch" % w.name)


## Is this attack made from stealth (Trick Attack)? Hidden, or the one melee attack after moving
## next to the target, and not inside an enemy Overwatch.
func attacks_from_stealth(att: Dictionary, melee: bool) -> bool:
	if not ((has_cond(att, "hiding") and not conds(att).hiding.get("trick_spent", false)) or (melee and flag(att, "stealth_attack"))):
		return false
	return watched_by(att).is_empty()


## After a normal move: hiding ends, but ending next to an enemy keeps one melee stealth attack.
func after_move(t: Dictionary, mode: String) -> Array[String]:
	var lines: Array[String] = []
	if mode == "sneak" and sand_hidden(t):
		lines.append_array(end_sand_ambush(t, "moved"))      # Sand Ambush: hidden "until you move"
	elif mode == "sneak":
		for e in state.tokens:
			if hostile(e, t) and alive(e) and cover_between(e, t) == "none":
				lines.append_array(reveal(t, "no cover from %s after sneaking" % e.name))
				break
	elif has_cond(t, "hiding") and mode != "gm" and mode != "sneak":
		var adj := false
		for e in state.tokens:
			if hostile(e, t) and alive(e) and distance_ft(t, e) <= 5:
				adj = true
		lines.append_array(reveal(t, "moved"))
		if adj:
			t.stealth_attack = true
			lines.append("   (its next melee attack this turn still counts as from stealth)")
	lines.append_array(check_overwatch(t))
	return lines


## Targeted basic actions: grapple, grab_ally, aurasense, overwatch, escape is untargeted.
func target_action_check(t: Dictionary, tg: Dictionary, id: String) -> Dictionary:
	if tg.is_empty() or int(tg.id) == int(t.id):
		return {"ok": false, "why": "pick someone else"}
	match id:
		"grapple":
			if not hostile(t, tg) or not alive(tg):
				return {"ok": false, "why": "needs an enemy"}
			if distance_ft(t, tg) > 5:
				return {"ok": false, "why": "not next to it"}
			if SIZE_ORDER.find(str(tg.size)) > SIZE_ORDER.find(str(t.size)):
				return {"ok": false, "why": "larger than %s" % t.name}
			if profile(tg).rank == "boss":
				return {"ok": false, "why": "doesn't work on bosses"}
			if t.has("grappling"):
				return {"ok": false, "why": "already grappling"}
		"grab_ally":
			if hostile(t, tg) or not flag(tg, "downed") or not alive(tg):
				return {"ok": false, "why": "only a downed ally"}
			if distance_ft(t, tg) > 5:
				return {"ok": false, "why": "not next to it"}
			if t.has("grabbing"):
				return {"ok": false, "why": "already holding someone"}
		"aurasense":
			if distance_ft(t, tg) > 120:
				return {"ok": false, "why": "farther than 120 ft"}
		"overwatch":
			pass
	return {"ok": true, "why": ""}


func do_target_action(t: Dictionary, tg: Dictionary, id: String) -> Dictionary:
	var chk := target_action_check(t, tg, id)
	if not chk.ok:
		return {"ok": false, "why": chk.why, "lines": []}
	var cost := int(AP_COST.get(id, 0))
	if active() and (not is_current(t) or int(t.get("ap", 0)) < cost):
		return {"ok": false, "why": "needs %d AP on its turn" % cost, "lines": []}
	spend_ap(t, cost)
	var lines: Array[String] = end_sand_ambush(t, id.capitalize())
	match id:
		"grapple":
			tg.grappled_by = int(t.id)
			t.grappling = int(tg.id)
			for x in [t, tg]:
				add_condition(x, "root", 0, {}, int(t.id))
			add_condition(tg, "grappled", 0, {}, int(t.id))
			# ends at the start of the grappler's next turn unless it pays the 4 AP upkeep
			var effs: Array = t.get("effects", [])
			effs.append({"id": "grapple", "name": "Grapple", "kind": "upkeep", "upkeep": {"ap": 4}})
			t.effects = effs
			lines.append("[b]%s[/b] grapples [b]%s[/b] (4 AP): both are rooted, %s can't attack, and attacks on %s hit %s instead (no defence). Escape: 1 AP or 1 RP adds its Power; %d frees it. Upkeep 4 AP at %s's turn." % [t.name, tg.name, tg.name, tg.name, t.name, grapple_escape_for(t), t.name])
		"grab_ally":
			t.grabbing = int(tg.id)
			lines.append("[b]%s[/b] grabs [b]%s[/b] (1 AP) and drags them along at half speed. Letting go is free." % [t.name, tg.name])
		"aurasense":
			var rank := str(profile(tg).rank)
			var what := "a Boss" if rank == "boss" else ("a Grunt (non-heroic)" if rank == "grunt" else "a Heroic unit")
			if has_cond(tg, "presence_concealment"):
				what = "non-heroic"
			lines.append("[b]%s[/b] senses %s's aura (0 AP): %s." % [t.name, tg.name, what])
		"overwatch":
			var a := Vector2(TableState.cell_of(t))
			var b := Vector2(TableState.cell_of(tg))
			t.overwatch = [b.x - a.x, b.y - a.y]
			lines.append("[b]%s[/b] keeps Overwatch toward %s (2 AP): a 90 ft cone until their next turn; hidden enemies moving through it are spotted, and stealth attacks from it get no Trick Attack." % [t.name, tg.name])
			for e in state.tokens:
				if is_hidden_from(e, t) and watches(t, TableState.cell_of(e)):
					lines.append_array(reveal(e, "spotted by %s's Overwatch" % t.name))
	return {"ok": true, "lines": lines}


## Grapple ends: by the grappler (0 RP, unpaid upkeep, downed) or an escape.
func release_grapple(t: Dictionary, why: String) -> Array[String]:
	var lines: Array[String] = []
	if not t.has("grappling"):
		return lines
	var tg := state.token(int(t.grappling))
	t.erase("grappling")
	remove_condition(t, "root")
	if not tg.is_empty():
		tg.erase("grappled_by")
		remove_condition(tg, "root")
		remove_condition(tg, "grappled")
		lines.append("   %s's grapple on %s ends (%s)." % [t.name, tg.name, why])
	return lines


## Escape attempt: 1 AP (its turn) or 1 RP; escape power += Power; at 8 it's free.
func escape_grapple(t: Dictionary, use_rp: bool) -> Dictionary:
	if not t.has("grappled_by"):
		return {"ok": false, "why": "not grappled", "lines": []}
	if use_rp:
		if rp_now(t) < 1:
			return {"ok": false, "why": "no RP", "lines": []}
		t.rp = int(t.rp) - 1
	else:
		if active() and (not is_current(t) or int(t.get("ap", 0)) < 1):
			return {"ok": false, "why": "needs 1 AP on its turn", "lines": []}
		spend_ap(t, 1)
	var c: Dictionary = conds(t).get("grappled", {})
	var power := int(c.get("value", 0)) + maxi(1, int(profile(t).power))
	c.value = power
	var g := state.token(int(t.grappled_by))
	var need := grapple_escape_for(g)
	var lines: Array[String] = ["[b]%s[/b] struggles (%s): escape power %d / %d." % [t.name, "1 RP" if use_rp else "1 AP", power, need]] as Array[String]
	if power >= need:
		if g.is_empty():
			t.erase("grappled_by")
			remove_condition(t, "grappled")
			remove_condition(t, "root")
		else:
			lines.append_array(release_grapple(g, "%s broke free" % t.name))
	return {"ok": true, "lines": lines}


## Who an attack on `def` really hits: a grappled target's attacks go to its grappler.
func grapple_redirect(def: Dictionary) -> Dictionary:
	if not def.has("grappled_by"):
		return def
	var g := state.token(int(def.grappled_by))
	return g if not g.is_empty() and alive(g) else def


## Grab Ally: after the holder moves, the held ally is put next to it (on the square it left, or
## the nearest free one).
func drag_ally(t: Dictionary, from: Vector2i) -> Array[String]:
	if t.has("rescuing"):
		# Rescue: the ally rides along on the mount (kept on the square next to it)
		var ra := state.token(int(t.rescuing))
		if not ra.is_empty():
			for cell in [from] + range(-1, 3).map(func(dx): return TableState.cell_of(t) + Vector2i(dx, -1)) + range(-1, 3).map(func(dx): return TableState.cell_of(t) + Vector2i(dx, 2)):
				if distance_ft(ra, t, cell) <= 5 and state.can_place(int(ra.id), cell, BattleMap.size_cells(ra.size)):
					ra.cell = [cell.x, cell.y]
					break
		return []
	if not t.has("grabbing"):
		return []
	var a := state.token(int(t.grabbing))
	if a.is_empty() or not flag(a, "downed"):
		t.erase("grabbing")
		return []
	var n := BattleMap.size_cells(a.size)
	var cands: Array[Vector2i] = [from]
	var here := TableState.cell_of(t)
	for dx in range(-n, BattleMap.size_cells(t.size) + 1):
		for dy in range(-n, BattleMap.size_cells(t.size) + 1):
			cands.append(here + Vector2i(dx, dy))
	for cell in cands:
		if distance_ft(a, t, cell) <= 5 and state.can_place(int(a.id), cell, n):
			a.cell = [cell.x, cell.y]
			return ["   %s drags %s along." % [t.name, a.name]] as Array[String]
	return ["   %s couldn't bring %s along (no room)." % [t.name, a.name]] as Array[String]


## Prepare (X AP, 1-2): consume the AP, state the trigger and action, end the turn. When it
## triggers before its next turn the GM lets it act right then with X AP.
func prepare(t: Dictionary, ap: int, text: String) -> Dictionary:
	if not active() or not is_current(t):
		return {"ok": false, "why": "only on its turn", "lines": []}
	ap = clampi(ap, 1, 2)
	if int(t.get("ap", 0)) < ap:
		return {"ok": false, "why": "needs %d AP" % ap, "lines": []}
	t.ap = 0
	t.prepared = {"ap": ap, "text": text}
	var lines: Array[String] = end_sand_ambush(t, "Prepare")
	lines.append("[b]%s[/b] prepares (%d AP): %s" % [t.name, ap, text])
	lines.append_array(next_turn())
	return {"ok": true, "lines": lines}


## The prepared trigger happened: it acts now, out of turn, with the prepared AP.
func trigger_prepared(t: Dictionary) -> Array[String]:
	if not t.has("prepared") or not active() or phase() != "turns":
		return []
	var ap := int(t.prepared.ap)
	var txt := str(t.prepared.text)
	t.erase("prepared")
	state.combat.interrupt = int(t.id)
	t.ap = ap
	return ["[b]%s[/b]'s prepared action triggers (%d AP): %s" % [t.name, ap, txt]] as Array[String]


func interrupting() -> int:
	return int(state.combat.get("interrupt", -1))


## An ally acts now, out of turn (Bestial Command, Shock & Awe, Order: Retreat, Reposition...):
## with `ap` AP to spend and / or a free move {feet, sidestep, toward: id}. One at a time: the
## others wait in a queue; the turn returns to whoever's turn it is when they're done.
func queue_act(t: Dictionary, ap: int, move := {}, why := "") -> Array[String]:
	var q: Array = state.combat.get("act_queue", [])
	q.append({"id": int(t.id), "ap": ap, "move": move, "why": why})
	state.combat.act_queue = q
	if interrupting() < 0:
		return _next_act()
	return ["   %s will act next (%s)." % [t.name, why]] as Array[String]


func _next_act() -> Array[String]:
	var q: Array = state.combat.get("act_queue", [])
	while not q.is_empty():
		var e: Dictionary = q.pop_front()
		var t := state.token(int(e.id))
		if t.is_empty() or not alive(t) or flag(t, "downed"):
			continue
		state.combat.interrupt = int(t.id)
		t.interrupt_ap0 = int(t.get("ap", 0))
		t.ap = int(e.ap)
		t.acting_out = str(e.why)
		if not (e.move as Dictionary).is_empty():
			var mv: Dictionary = (e.move as Dictionary).duplicate()
			if mv.has("toward"):
				var tw := state.token(int(mv.toward))
				mv.toward_from = distance_ft(t, tw) if not tw.is_empty() else 0
			t.free_move = mv
		return ["   [b]%s[/b] acts now (%s): %d AP%s." % [t.name, e.why, int(e.ap), (", move up to %d ft" % int(e.move.feet)) if not (e.move as Dictionary).is_empty() else ""]] as Array[String]
	return []


func end_interrupt() -> Array[String]:
	var id := interrupting()
	if id < 0:
		return []
	state.combat.erase("interrupt")
	var t := state.token(id)
	var lines: Array[String] = []
	if not t.is_empty():
		if t.has("acting_out"):
			lines.append("   %s is done (%s)." % [t.name, str(t.acting_out)])
			var keep_spent := str(t.acting_out) == "Shatter Time"     # those AP were really spent
			t.erase("acting_out")
			t.erase("free_move")
			if not keep_spent:
				t.ap = int(t.get("interrupt_ap0", 0))
			t.erase("interrupt_ap0")
		else:
			t.ap = 0
			lines.append("   %s's prepared action is done." % t.name)
	lines.append_array(_next_act())
	return lines


# ---------------------------------------------------------------- zones
## Lasting areas from abilities (Flame Wall, Spike Field, Ixith Swarm, Oil Slick, Static Field...):
## state.zones = [{id, name, owner, cells: [[x, y]] or follow + radius (around the owner),
##   trigger: "start" | "end" | "enter" | "leave" | "stars", who: "enemies" | "allies" | "all", effects: [...],
##   save: bool (effects only on a failed save), expire: "owner_start" | ""}].

func zone_cells(z: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if bool(z.get("follow", false)):
		var o := state.token(int(z.owner))
		if o.is_empty():
			return out
		var k := int(z.get("radius", 5)) / BattleMap.FEET
		var n := BattleMap.size_cells(o.size)
		var c0 := TableState.cell_of(o)
		for x in range(c0.x - k, c0.x + n + k):
			for y in range(c0.y - k, c0.y + n + k):
				out.append(Vector2i(x, y))
		return out
	for c in z.get("cells", []):
		out.append(Vector2i(int(c[0]), int(c[1])))
	return out


func in_zone(z: Dictionary, t: Dictionary, at = null) -> bool:
	var owner := state.token(int(z.owner))
	var who := str(z.get("who", "all"))
	if not owner.is_empty():
		if int(owner.id) == int(t.id) and bool(z.get("follow", false)):
			return false
		if who == "enemies" and not hostile(owner, t):
			return false
		if who == "allies" and hostile(owner, t):
			return false
	var zc := zone_cells(z)
	var cells: Array[Vector2i] = state.cells_of(t)
	if at != null:
		cells = [at] as Array[Vector2i]
	for c in cells:
		if zc.has(c):
			return true
	return false


func zone_trigger(t: Dictionary, trig: String) -> Array[String]:
	var lines: Array[String] = []
	if not alive(t):
		return lines
	if trig == "end" and _in_domain(t):
		return lines      # Molten Domain: what triggers on ending a turn here (Poison Spore...) doesn't
	for z in state.zones.duplicate():
		if trig == "end" and z.has("end_effects") and in_zone(z, t):
			# a second trigger on the same area (Web Flask: Slowed walking in, Rooted ending a turn there)
			var ow := state.token(int(z.owner))
			lines.append_array(Abilities.new(self).apply_effects(ow if not ow.is_empty() else t, t, z.end_effects, {}))
		if str(z.get("trigger", "")) != trig or not in_zone(z, t):
			continue
		lines.append_array(_zone_apply(z, t))
	return lines


## A token ending a move: zones it entered (it wasn't in them where it started).
func zone_enter(t: Dictionary, from_cell: Vector2i) -> Array[String]:
	var lines: Array[String] = []
	for z in state.zones.duplicate():
		if str(z.get("trigger", "")) == "enter" and in_zone(z, t) and not in_zone(z, t, from_cell):
			lines.append_array(_zone_apply(z, t))
	return lines


## A willing move out of or through a zone (Molten Domain): some step began inside it. The step that
## enters doesn't count; once per move. `walked` = every square stood on, the starting one first.
func zone_leave(t: Dictionary, walked: Array) -> Array[String]:
	var lines: Array[String] = []
	var n := BattleMap.size_cells(t.size)
	for z in state.zones.duplicate():
		if str(z.get("trigger", "")) != "leave" or not alive(t):
			continue
		var o := state.token(int(z.owner))
		if not o.is_empty() and absi(z_of(t) - z_of(o)) > int(z.get("radius", 5)):
			continue      # passing high over (or under) the burning ground
		for i in walked.size() - 1:
			if state.map.footprint(walked[i], n).any(func(cc): return in_zone(z, t, cc)):
				lines.append_array(_zone_apply(z, t))
				break
	return lines


## On the ground of a domain that burns other areas' end-of-turn effects away (whoever it belongs to).
func _in_domain(t: Dictionary) -> bool:
	for z in state.zones:
		if bool(z.get("smother", false)):
			var zc := zone_cells(z)
			if state.cells_of(t).any(func(cc): return zc.has(cc)):
				return true
	return false


func _zone_apply(z: Dictionary, t: Dictionary) -> Array[String]:
	if bool(z.get("once", false)):
		state.zones.erase(z)          # a trap: springs once
	var owner := state.token(int(z.owner))
	var src := owner if not owner.is_empty() else t
	var lines: Array[String] = ["   %s is in %s:" % [t.name, z.name]] as Array[String]
	if bool(z.get("alarm", false)):
		lines.append("   [color=#9c2a1c][b]The Alarm Ward rings out[/b] — %s passed through it.[/color]" % t.name)
		z.hidden_ward = false
		return lines
	if int(z.get("burst", 0)) > 0:
		# Explosive Ward: everyone within the burst takes it
		z.hidden_ward = false
		lines.append("   [color=#9c2a1c]The ward explodes![/color]")
		for o in state.tokens.duplicate():
			if alive(o) and distance_ft(o, t) <= int(z.burst):
				lines.append_array(Abilities.new(self).apply_effects(src, o, z.get("effects", []), {}))
		return lines
	if bool(z.get("save", false)):
		var s := save_roll(t, potency_of(src))
		lines.append(s.text)
		if s.success:
			return lines
	lines.append_array(Abilities.new(self).apply_effects(src, t, z.get("effects", []), {}))
	return lines


func add_zone(z: Dictionary) -> Array[String]:
	z.id = int(state.combat.get("next_zone", 1)) if active() else state.zones.size() + 1
	if active():
		state.combat.next_zone = int(z.id) + 1
	state.zones.append(z)
	return ["   %s now covers %s." % [z.name, ("the area around %s" % state.token(int(z.owner)).get("name", "?")) if z.get("follow", false) else "%d squares" % (z.cells as Array).size()]] as Array[String]


func expire_zones(owner_id: int) -> Array[String]:
	var lines: Array[String] = []
	# delayed blasts (Meteor): everyone inside is hit at the start of the owner's next turn, then it's gone
	for z in state.zones.duplicate():
		if int(z.owner) == owner_id and str(z.get("trigger", "")) == "owner_next":
			if int(z.get("wait", 0)) > 0:
				z.wait = int(z.wait) - 1      # Chemical Explosive: goes off after a minute
				continue
			lines.append("   %s goes off!" % z.name)
			for t in state.tokens.duplicate():
				if alive(t) and in_zone(z, t):
					lines.append_array(_zone_apply(z, t))
			state.zones.erase(z)
	for z in state.zones.duplicate():
		if int(z.owner) == owner_id and str(z.get("expire", "")) == "owner_start":
			state.zones.erase(z)
			lines.append("   %s ends." % z.name)
	for z in state.zones:
		if int(z.owner) == owner_id and z.has("stars"):
			z.due = true      # Starfall: the attacks need reactions, so the table makes them (_stars_fall)
	return lines


func remove_zone(i: int) -> void:
	if i >= 0 and i < state.zones.size():
		state.zones.remove_at(i)


# ---------------------------------------------------------------- escaping the battle
## Rulebook "Escaping the battle": start your turn on an edge of the map, then spend all your AP
## to escape as your first action (standing, not rooted). Leaving enemies' reach still allows
## opportunity attacks, unless you are faster than that enemy. A grabbed ally leaves with you.
## Escaped characters take no Encounter Conclusion action.

func on_map_edge(t: Dictionary) -> bool:
	for c in state.cells_of(t):
		if c.x == 0 or c.y == 0 or c.x == state.map.width - 1 or c.y == state.map.height - 1:
			return true
	return false


func can_flee(t: Dictionary) -> Dictionary:
	if not active() or not is_current(t):
		return {"ok": false, "why": "only on its turn"}
	if not t.get("turn_start_edge", false):
		return {"ok": false, "why": "must start the turn on the map's edge"}
	if flag(t, "acted") or int(t.get("ap", 0)) < max_ap_now(t) or int(t.get("ap", 0)) <= 0:
		return {"ok": false, "why": "spend all AP as the first action of the turn"}
	if flag(t, "prone") or flag(t, "downed") or has_cond(t, "root") or t.has("grappled_by"):
		return {"ok": false, "why": "must be standing and able to move"}
	return {"ok": true, "why": ""}


## Who may take an opportunity attack on the escape: enemies whose reach it is in, unless it is faster.
func flee_attackers(t: Dictionary) -> Array:
	var out := []
	for e in state.tokens:
		if not hostile(e, t) or not can_act(e) or flag(e, "downed"):
			continue
		var p := profile(e)
		var d := distance_ft(t, e)
		if maxi(d, 5) >= int(p.reach_min) and d <= int(p.reach) and speed_of(t) <= speed_of(e):
			out.append(e)
	return out


func flee(t: Dictionary) -> Dictionary:
	var chk := can_flee(t)
	if not chk.ok:
		return {"ok": false, "why": chk.why, "lines": []}
	var lines: Array[String] = ["[b]%s[/b] escapes the battle (all %d AP)." % [t.name, int(t.ap)]] as Array[String]
	var atk := flee_attackers(t)
	if not atk.is_empty():
		lines.append("   %s may make an opportunity attack first (not faster than %s): resolve it before removing the token." % [", ".join(atk.map(func(e): return str(e.name))), t.name])
	t.ap = 0
	var gone := [t]
	if t.has("grabbing"):
		var a := state.token(int(t.grabbing))
		if not a.is_empty():
			gone.append(a)
			lines.append("   %s is carried out too." % a.name)
	var order: Array = state.combat.order
	var cur_i := int(state.combat.turn)
	for g in gone:
		g.escaped = true
		var i := order.find(int(g.id))
		if i >= 0:
			order.erase(int(g.id))
			if i <= cur_i:
				cur_i -= 1
	state.combat.turn = cur_i
	lines.append_array(next_turn())
	return {"ok": true, "lines": lines}


## A token joining a fight in progress (a summon): placed in the order by its initiative
## (summons act at initiative 0, after everyone else).
func add_to_order(t: Dictionary, init: int) -> Array[String]:
	if not active():
		return []
	var order: Array = state.combat.order
	if order.has(int(t.id)):
		return []
	t.initiative = init
	t.ap = int(profile(t).max_ap)
	t.rp = int(profile(t).max_rp)
	var at := order.size()
	for i in order.size():
		var o := int(order[i])
		var oi := int(event_by_order_id(o).get("initiative", 0)) if o <= EVENT_ID_BASE else int(state.token(o).get("initiative", 0))
		if oi < init:
			at = i
			break
	order.insert(at, int(t.id))
	if at <= int(state.combat.get("turn", -1)):
		state.combat.turn = int(state.combat.turn) + 1   # keep the current turn on the same token
	return ["   %s joins the fight at initiative %d." % [t.name, init]] as Array[String]


## +/- initiative (Accelerando, Tailwind...): the token moves in the order (before it acts).
func change_initiative(t: Dictionary, delta: int) -> Array[String]:
	t.initiative = maxi(0, int(t.get("initiative", 0)) + delta)
	if not active():
		return ["   %s's initiative %+d." % [t.name, delta]] as Array[String]
	var order: Array = state.combat.order
	var cur := current_id()
	order.erase(int(t.id))
	var at := order.size()
	for i in order.size():
		var o := int(order[i])
		var oi := int(event_by_order_id(o).get("initiative", 0)) if o <= EVENT_ID_BASE else int(state.token(o).get("initiative", 0))
		if oi < int(t.initiative):
			at = i
			break
	order.insert(at, int(t.id))
	if cur >= 0:
		state.combat.turn = order.find(cur)
	return ["   %s's initiative %+d (now %d)." % [t.name, delta, int(t.initiative)]] as Array[String]


## Delay (Encounter Start): lower its initiative to any number from 0 to its current one.
func delay(t: Dictionary, init: int) -> Array[String]:
	if phase() != "start":
		return []
	init = clampi(init, 0, int(t.get("initiative", 0)))
	t.initiative = init
	var order: Array = state.combat.order
	order.erase(int(t.id))
	var at := order.size()
	for i in order.size():
		var o := int(order[i])
		var oi := int(event_by_order_id(o).get("initiative", 0)) if o <= EVENT_ID_BASE else int(state.token(o).get("initiative", 0))
		if oi < init:
			at = i
			break
	order.insert(at, int(t.id))
	return ["[b]%s[/b] delays to initiative %d. Order: %s" % [t.name, init, ", ".join(order.map(func(id): return order_name(int(id))))]] as Array[String]


# ================================================================ encounter conclusion

## Stop taking turns and open the Encounter Conclusion phase (each player character may use
## one conclusion action, then finish_conclusion() resolves deaths, downed and injuries).
func begin_conclusion() -> Array[String]:
	if not active():
		return []
	state.combat.phase = "conclusion"
	state.combat.concluded = []
	var out: Array[String] = ["[b]Encounter Conclusion.[/b] Each player character may use one conclusion action (Second Wind or Draw Mana), then finish."]
	for t in state.tokens:
		out.append_array(glide_down(t, true))      # anyone still gliding drifts down safely
	return out


func can_conclude(t: Dictionary) -> bool:
	if flag(t, "escaped"):
		return false     # "After escaping a battle, you cannot take encounter conclusion actions."
	return phase() == "conclusion" and profile(t).rank == "pc" and alive(t) and not flag(t, "downed") \
		and not flag(t, "mortal") and (not (state.combat.concluded as Array).has(int(t.id)) or int(t.get("extra_conclusion", 0)) > 0)


func conclusion_action(t: Dictionary, id: String) -> Array[String]:
	var lines: Array[String] = []
	if not can_conclude(t):
		return lines
	if id == "draw_mana" and is_vampire(t):
		lines.append("[b]%s[/b] can't Draw Mana: a vampire's spirit core is cracked (Curse of Vampirism)." % t.name)
		return lines
	if (state.combat.concluded as Array).has(int(t.id)):
		t.extra_conclusion = int(t.extra_conclusion) - 1     # Graceful Service's extra action
	(state.combat.concluded as Array).append(int(t.id))
	match id:
		"second_wind":
			var r := dice.roll(4, 4)
			var dbr := 3 if has_flag(t, "demonblood") else 0    # Demonblood Regeneration
			lines.append("[b]%s[/b] Second Wind: 4d4 %s%s = %d." % [t.name, str(r.rolls), " +3" if dbr > 0 else "", int(r.total) + dbr])
			lines.append_array(heal(t, int(r.total) + dbr))
		"first_aid":
			# Light's Care: "First Aid: The target can expend an Encounter Conclusion Action to
			# prevent one injury to themself."
			remove_condition(t, "first_aid")
			lines.append("[b]%s[/b] uses First Aid." % t.name)
			lines.append_array(prevent_injury(t))
		"draw_mana":
			var mx := int(profile(t).max_mana)
			t.mana = mini(mx, int(t.get("mana", mx)) + 1)
			lines.append("[b]%s[/b] Draws Mana: %d / %d mana." % [t.name, int(t.mana), mx])
	return lines


## Deaths, recovery from downed, injuries (one roll per character downed at least once), then
## the fight's temporary state is cleared. Returns log lines.
func finish_conclusion() -> Array[String]:
	var lines: Array[String] = []
	for t in state.tokens:
		if not alive(t):
			continue
		if flag(t, "mortal"):
			t.dead = true
			lines.append("[color=#9c2a1c][b]%s dies[/b] of their mortal wound.[/color]" % t.name)
			continue
		if flag(t, "downed"):
			t.hp = 1
			t.erase("downed")
			lines.append("[b]%s[/b] recovers from downed with 1 HP." % t.name)
		var wounding := downed_injuries(t)
		if int(t.get("downed_count", 0)) > 0 and wounding <= 0 and int(t.get("injury_prevented", 0)) > 0:
			lines.append("[b]%s[/b] suffers no injury (prevented)." % t.name)
		elif int(t.get("downed_count", 0)) > 0 and wounding <= 0:
			lines.append("[b]%s[/b] suffers no injury (a vampire is only wounded by fire, holy or true damage)." % t.name)
		elif int(t.get("downed_count", 0)) > 0 and has_cond(t, "no_injuries"):
			lines.append("[b]%s[/b] suffers no injury (Wolverine Elixir)." % t.name)
		elif int(t.get("downed_count", 0)) > 0:
			var r := dice.roll(1, 10)
			var inj: String = INJURIES[int(r.total) - 1]
			var list: Array = t.get("injuries", [])
			list.append(inj)
			t.injuries = list
			lines.append("[b]%s[/b] was downed %d time%s: injury roll 1d10 [%d] → [b]%s[/b] (%s)." % [
				t.name, int(t.downed_count), "" if int(t.downed_count) == 1 else "s", r.total, inj,
				INJURY_TEXT[inj]])
	for t in state.tokens:
		if t.has("sync_temp"):
			# Spiritual Sync: "Any Temporary HP from this ability remaining after the encounter conclusion
			# phase is turned back into mana at a ratio of 8 Temporary HP to 1 mana."
			var back := mini(int(t.get("temp_hp", 0)), int(t.sync_temp)) / 8
			if back > 0 and t.has("mana"):
				var mx := int(profile(t).get("max_mana", int(t.mana) + back))
				t.mana = mini(mx, int(t.mana) + back)
				lines.append("[b]%s[/b]: Spiritual Sync turns leftover temporary HP into %d mana (%d)." % [t.name, back, int(t.mana)])
			t.erase("sync_temp")
		var kept := {}      # conditions the GM set "until removed" outlast the encounter
		var cs: Dictionary = t.get("conditions", {})
		for n in cs:
			if bool(cs[n].get("keep", false)):
				kept[n] = cs[n]
		if t.has("dropped"):
			lines.append("   Left on the ground by %s: %s (still on the sheet: the GM rules if it can't be picked up)." % [t.name,
				", ".join((t.dropped as Array).map(func(d): return Hands.label(self, str(d.item))))])
		for k in RUNTIME_KEYS:
			if k != "prone":
				t.erase(k)
		if not kept.is_empty():
			t.conditions = kept
	state.combat = {}
	lines.append("[b]Combat over.[/b]")
	return lines

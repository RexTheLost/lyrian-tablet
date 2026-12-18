class_name CharacterBuilder
extends RefCounted
## Holds every choice made while creating a character, checks the budgets, and builds the
## finished Character. All of it is saved with the character (Character.creation) so the
## wizard can reopen it.
##
## Interpretations (the rulebook doesn't spell these out):
## - Class step 1 (unlock) = 1 IP + 100 EXP x tier and gives the key ability; steps 2-8 are the
##   7 more purchases at 100 EXP each: ability 1, skills, ability 2, heart, ability 3, soul,
##   ultimate. ("steps 2, 4 and 6 are passives")
## - Demon clans that "start with the X class unlocked and at level 1" get that class's unlock
##   (step 1) free: no IP, no EXP.
## - Human Ambition: +100 EXP, counted in Spirit Core whether spent or not. The normal 1000 is
##   assumed to be spent first.
## - Racial and class skill points are skill points (count toward the 15 cap); the free 10 are
##   tracked separately for the budget.

const STEP_KEYS := ["keyAbility", "ability1", "skills", "ability2", "heart", "ability3", "soul",
	"ultimateAbility"]
const STEP_NAMES := ["Unlock (key ability)", "Ability 1", "Skills", "Ability 2", "Heart",
	"Ability 3", "Soul", "Ultimate"]
const CLAN_KEYS := ["wi", "lir", "d", "ar", "lu", "ni", "un", "vi", "none"]
const SUBRACE_RACES := ["Chimera", "Fae", "Youkai"]
const ARMOR := {
	# guard, block value, initiative penalty, evasion penalty (also applies to Dodge)
	"Armor (Clothing)": {"guard": 0, "block": 0, "init": 0, "evasion": 0},
	"Armor (Light)": {"guard": 1, "block": 4, "init": 1, "evasion": 2},
	"Armor (Medium)": {"guard": 2, "block": 8, "init": 2, "evasion": 4},
	"Armor (Heavy)": {"guard": 3, "block": 12, "init": 3, "evasion": 6},
}
const BURDEN_LIMIT := 10

var rd: RulesData
var name := ""
var race_id := ""          # primaryRaceId
var subrace_id := ""       # ancestryId (Chimera / Fae / Youkai)
var clan := ""             # demon clan key: wi, lir, d, ...
var race_main_choice := "" # Human: +1 main stat of choice
var race_sub_choice := ""  # Human: +1 sub stat of choice
var race_skill := ""       # the skill that gets the racial +5
var ryujin := ""           # Ryujin's Mastery (Trait II): the element chosen (fire, water, frost, wind, lightning, earth)
const RYUJIN_ELEMENTS := ["fire", "water", "frost", "wind", "lightning", "earth"]
var main := {"power": 0, "focus": 0, "agility": 0, "toughness": 0}
var sub := {"fitness": 0, "cunning": 0, "reason": 0, "awareness": 0, "presence": 0}
var breakthroughs: Array = []   # breakthroughId
## [{"id": classId, "steps": 1..8, "req_ok": bool, "skills": {skill: pts},
##   "expertises": {"Skill: Name": {"skill", "points"}}, "heart": stat, "soul": stat}]
var classes: Array = []
var free_skills := {}
var free_expertises := {}
var items := {}                 # itemId -> quantity
var equipped := {}
const EquipmentSlots := preload("res://rules/equipment_slots.gd")
## Per item: {"price": GM-set price} | {"base": itemId of the weapon it is built on} |
## {"variant": index into "2000/4000/10000"-style prices}
var item_meta := {}
## Demon racial bonus: "weapon" (1 common weapon proficiency) or "skill" (+5 in a clan skill)
var demon_bonus := ""
var demon_bonus_skill := ""
## Proficiency picks: source key -> [[names chosen for pick 0], [pick 1], ...]
var prof_choices := {}
## Proficiencies added by hand (for grants the reader can't parse); GM confirms
var manual_profs: Array = []
## Languages typed in for "a language of your choice"
var extra_languages: Array = []
## Choices for each taken breakthrough, same order as `breakthroughs`:
## {"main": stat, "sub": stat, "skills": {skill: pts}, "expertises": {...}, "language": name}
var bt_choices: Array = []
var notes := ""
## Given by the GM after creation (step 7 awards): kept apart from the creation budgets so
## reopening the character in the wizard never loses them.
var awards := {"exp": 0, "ip": 0, "clim": 0, "items": {}}


func _init(rules: RulesData = null) -> void:
	rd = rules if rules else RulesData.open()


# ================================================================ parsing helpers

static func stats_in(text: String) -> Array:
	var out := []
	var low := text.to_lower()
	for s in RulesConst.MAIN_STATS + RulesConst.SUB_STATS:
		if RegEx.create_from_string("\\b%s\\b" % s).search(low):
			out.append(s)
	return out


static func skills_in(text: String) -> Array:
	var low := text.to_lower()
	if "any non" in low or "of your choice" in low:
		return RulesConst.SKILLS.keys()
	var out := []
	for s in RulesConst.SKILLS:
		if RegEx.create_from_string("\\b%s\\b" % s.to_lower()).search(low):      # whole words: "Art" isn't in "Artifice"
			out.append(s)
	# "Expert Knowledge" is the old name of Common Knowledge
	if "expert knowledge" in low and not out.has("Common Knowledge"):
		out.append("Common Knowledge")
	return out


## Crafting and gathering skills (not among the 21 main skills): Alchemy, Mining, ...
static func craft_skill_names() -> Array:
	return Crafting.CRAFT_TYPES + Crafting.GATHER_SKILLS


## What a skill text grants ("You gain +5 skill points in Alchemy. You also gain 5 skill points to
## spend in Medicine, Magic or Common Knowledge", "You gain +5 skill points in Roguecraft and +5
## skill points to spend in Athletics, Stealth ...", "You gain 5 points in one of the following: ...").
## {"fixed": {skill: n}, "points": n to spend, "allowed": [skills for them], "found": any grant read}
static func skill_grant(text: String) -> Dictionary:
	var out := {"fixed": {}, "points": 0, "allowed": [], "found": false, "exchange_skill": "",
		"allows_expertise": "exchange any skill point" in text.to_lower(), "flat_expertises": {}}
	var low := text.to_lower().replace("expert knowledge", "common knowledge")
	var all := RulesConst.SKILLS.keys() + craft_skill_names()
	var re := RegEx.create_from_string("\\+?(\\d+) (?:skill )?points? (?:in|to spend (?:in|on)|on)\\b|\\+(\\d+) to (?=[a-z])")
	var hits := re.search_all(low)
	for i in hits.size():
		var m: RegExMatch = hits[i]
		var stop := hits[i + 1].get_start() if i + 1 < hits.size() else low.length()
		var rest := low.substr(m.get_end(), stop - m.get_end())
		rest = rest.get_slice("\n", 0).get_slice(".", 0)
		var n := int(m.get_string(1) + m.get_string(2))
		if rest.strip_edges() == "art: calligraphy expertise skill" and "not doubled" in low:
			out.flat_expertises["Art: Calligraphy"] = {"skill": "Art", "points": 0, "flat": n}
			out.found = true
			continue
		var named := []
		for s in all:
			if RegEx.create_from_string("\\b%s\\b" % s.to_lower()).search(rest):
				named.append(s)
		if "category skill" in rest:
			var categories := stats_in(rest)
			for skill in RulesConst.SKILLS:
				if RulesConst.SKILLS[skill] in categories and not named.has(skill):
					named.append(skill)
		if named.is_empty():
			continue
		out.found = true
		if named.size() == 1 and not "one of the following" in rest:
			out.fixed[named[0]] = int(out.fixed.get(named[0], 0)) + n
		else:
			out.points += n
			for s in named:
				if not out.allowed.has(s):
					out.allowed.append(s)
	if out.allows_expertise and out.points == 0 and out.fixed.size() == 1:
		out.exchange_skill = out.fixed.keys()[0]
	return out


## A class's Skills step grant (its "skills" text).
static func class_skill_grant(cd: Dictionary) -> Dictionary:
	var rule := text_of(cd, "skills")
	var g := skill_grant(rule)
	# These points only apply when using a Transmuter ability in a craft.
	var transmutation := RegEx.create_from_string("You gain (\\d+) Transmuter points").search(rule)
	if transmutation:
		g.discipline_points = int(transmutation.get_string(1))
		g.found = true
	if not g.found:      # unreadable text: the old reading, 5 points in the skills it names
		g.points = 5
		g.allowed = skills_in(text_of(cd, "skills"))
	# Points a player spends by hand in the Skills step may go to an expertise of an allowed skill
	# (rules: "Instead of choosing a main skill, a player may instead opt to expertise"; Saboteur's
	# text names "Stealth Expertise"). A fixed single-skill grant still needs the exchange sentence.
	if int(g.points) > 0:
		g.allows_expertise = true
	return g


## A class's key ability's skill grant (Rogue's Journey: +5 Roguecraft and +5 to spend ...).
func key_skill_grant(cd: Dictionary) -> Dictionary:
	var ka := rd.by_index(str(cd.get("keyAbility", "")))
	return skill_grant(ability_text(ka))


## Read the same allocation for both the sheet and its validation. A single named skill
## defaults to the whole grant, less points exchanged for a specialty of that skill.
static func resolve_skill_grant(g: Dictionary, picks: Dictionary, specialties: Dictionary) -> Dictionary:
	var skills: Dictionary = g.fixed.duplicate()
	var exps: Dictionary = g.flat_expertises.duplicate(true)
	var exchange: String = g.exchange_skill
	var budget: int = int(g.fixed[exchange]) if exchange != "" else int(g.points)
	var invested := 0
	var chosen := {}
	var earned := {}
	var problem := ""
	for skill in picks:
		var n := int(picks[skill])
		if n == 0:
			continue
		if g.fixed.has(skill) and n > 0 and n <= int(g.fixed[skill]):
			continue  # Older saves explicitly assigned the already granted skill.
		if not g.allowed.has(skill) or n < 0 or n > budget:
			problem = "Invalid skill allocation for %s." % skill
			continue
		chosen[skill] = n
		invested += n
	for key in specialties:
		var e: Dictionary = specialties[key]
		var skill := str(e.get("skill", ""))
		var n := int(e.get("points", 0))
		if not g.allows_expertise or (skill != exchange and not g.allowed.has(skill)) or n <= 0 or n > budget:
			problem = "Invalid expertise allocation for %s." % key
			continue
		earned[key] = {"skill": skill, "points": n}
		invested += n
	if invested > budget:
		problem = "Allocated more than the %d granted points." % budget
	else:
		if exchange != "":
			skills[exchange] -= invested
		skills.merge(chosen)
		exps.merge(earned)
	return {"skills": skills, "expertises": exps, "spent": invested, "problem": problem}


func discipline_options(id: String) -> Array:
	var options := Crafting.CRAFT_TYPES.duplicate()
	if id == "alkahest":
		options.erase(str(class_entry("transmuter").get("discipline", "")))
	return options


static func leading_int(v) -> int:
	var m := RegEx.create_from_string("^\\s*(\\d[\\d,]*)").search(str(v))
	return int(m.get_string(1).replace(",", "")) if m else -1


static func text_of(entry: Dictionary, field: String) -> String:
	return str(entry.get(field + "_text", entry.get(field, "")))


# ================================================================ lookups

func race() -> Dictionary:
	return rd.find("primary_races", "primaryRaceId", race_id)

func subrace() -> Dictionary:
	return rd.find("ancestries", "ancestryId", subrace_id)

func subraces_for(race_name: String) -> Array:
	# Faerie-Chimera Hybrid: "If your main race is Chimera, you may choose a Fae subrace instead ...
	# If your main race is Fae, you may choose a Chimera subrace"
	var also := ""
	if breakthroughs.has("faerie-chimera-hybrid--race-"):
		also = {"Chimera": "Fae", "Fae": "Chimera"}.get(race_name, "")
	# Human-Chimera Hybrid: "Choose one Chimera Subrace and gain all of its features"
	if race_name == "Human" and human_chimera():
		also = "Chimera"
	return rd.get_list("ancestries").filter(func(a): return a.primaryRace == race_name or (also != "" and a.primaryRace == also))


## Human-Chimera Hybrid: a human with a Chimera sub-race's features, keeping the human base traits,
## "You do not get the 100 extra exp that humans normally get or human adaptability."
func human_chimera() -> bool:
	return is_human() and breakthroughs.has("human-chimera-hybrid--race-")

func class_data(id: String) -> Dictionary:
	return rd.find("classes", "classId", id)

func breakthrough(id: String) -> Dictionary:
	return rd.find("breakthroughs", "breakthroughId", id)

func item(id: String) -> Dictionary:
	return rd.find("items", "itemId", id)

func class_entry(id: String) -> Dictionary:
	for c in classes:
		if c.id == id:
			return c
	return {}


func needs_subrace() -> bool:
	return race().get("name", "") in SUBRACE_RACES or human_chimera()

func is_demon() -> bool:
	return race_id == "demon"

func is_human() -> bool:
	return race_id == "human"


## Fixed +1 stats from the race, or [] if the race lets you choose (Human).
func race_fixed_stats() -> Array:
	var t := text_of(race(), "attributes")
	return [] if "choice" in t.to_lower() else stats_in(t)


func race_stat_bonus() -> Dictionary:
	var out := {}
	if is_human():
		if race_main_choice != "":
			out[race_main_choice] = 1
		if race_sub_choice != "":
			out[race_sub_choice] = int(out.get(race_sub_choice, 0)) + 1
	else:
		for s in race_fixed_stats():
			out[s] = int(out.get(s, 0)) + 1
	return out


func race_skill_options() -> Array:
	return skills_in(text_of(race(), "skills"))


func ambition_exp() -> int:
	if human_chimera():
		return 0
	var t := text_of(race(), "ambition")
	var m := RegEx.create_from_string("(\\d+)\\s*exp").search(t.to_lower())
	return int(m.get_string(1)) if m else 0


func clan_entry() -> Dictionary:
	return race().get(clan, {}) if is_demon() and clan != "" else {}


## Class unlocked for free by the demon clan ("start with the Maid class unlocked").
func free_class_id() -> String:
	var t := str(clan_entry().get("text", ""))
	var m := RegEx.create_from_string("start with the (.+?) class unlocked").search(t)
	if not m:
		return ""
	var want := m.get_string(1).to_lower()
	for c in rd.get_list("classes"):
		if c.name.to_lower() == want:
			return c.classId
	return ""


## Classes a race / breakthrough ability starts unlocked: {classId: free levels} (Blue Soul and
## Hydromancer: Hydromancer at level 2; Mercantile: Merchant; Mining Expertise: Miner; Lightning
## Weapon Expert: Flash Star Blade Style), plus the clan's free class.
func free_classes() -> Dictionary:
	var out := {}
	if free_class_id() != "":
		out[free_class_id()] = 1
	# Curse of Vampirism: "immediately gain the Vampire racial style class and its key ability"
	if breakthroughs.has("curse-of-vampirism"):
		out["vampire"] = 1
	var re := RegEx.create_from_string("(?i)start with the (.+?) class unlocked(?: and at level (\\d))?")
	for t in owned_texts():
		for m in re.search_all(str(t)):
			var want := m.get_string(1).to_lower()
			for c in rd.get_list("classes"):
				if str(c.name).strip_edges().to_lower() == want.strip_edges():   # ("Flash Star Blade Style " has a trailing space)
					out[str(c.classId)] = maxi(int(out.get(str(c.classId), 0)), int(m.get_string(2)) if m.get_string(2) != "" else 1)
	return out


func is_free_class(id: String) -> bool:
	return free_classes().has(id)


## Ability ids (trueAbilityId) the character has.
func has_true_ability(true_id: String) -> bool:
	for id in abilities():
		var e := rd.by_index(str(id))
		if str(e.get("trueAbilityId", "")) == true_id:
			return true
		if e.has("associatedAbility") and str(rd.by_index(str(e.associatedAbility)).get("trueAbilityId", "")) == true_id:
			return true      # a sub-race trait entry pointing at its ability
	return false


# ================================================================ budgets

func breakthrough_exp_spent() -> int:
	var t := 0
	for id in breakthroughs:
		t += maxi(0, leading_int(breakthrough(id).get("cost", "0")))
	return t

func breakthrough_exp_left() -> int:
	return RulesConst.START_BREAKTHROUGH_EXP - breakthrough_exp_spent()


## After creation, EXP the GM awarded pays for more breakthroughs and class steps (campaign).
func breakthrough_overspend() -> int:
	return maxi(0, -breakthrough_exp_left())

func class_overspend() -> int:
	return maxi(0, -class_exp_left())

## EXP earned since creation. Slow Starter: "Every time you get EXP after character creation, you get
## twice as much ... until you've received a total of 500 (1000 when doubled)" - the first 500
## awarded count double.
func earned_exp() -> int:
	var raw := int(awards.get("exp", 0))
	if breakthroughs.has("slow-starter"):
		raw += clampi(raw, 0, 500)
	return raw


## Awarded EXP not yet spent on anything past the creation budgets.
func earned_exp_left() -> int:
	return earned_exp() - class_overspend() - breakthrough_overspend()


func class_cost(id: String, steps: int) -> Dictionary:
	if steps <= 0:
		return {"exp": 0, "ip": 0}
	var tier := int(class_data(id).get("tier", "1"))
	var fc := free_classes()
	var free_unlock := fc.has(id)
	var free_levels := int(fc.get(id, 0))
	var exp := (0 if free_unlock else RulesConst.CLASS_EXP_PER_TIER * tier) \
		+ maxi(0, steps - maxi(1, free_levels)) * RulesConst.CLASS_STEP_EXP
	if id == "aetherie" and has_true_ability("highly-sensitive-to-magic"):
		exp = maxi(0, exp - 100)      # Highly Sensitive to Magic: 100 EXP less
	return {"exp": exp, "ip": 0 if free_unlock else RulesConst.CLASS_UNLOCK_IP}


func class_exp_budget() -> int:
	return RulesConst.START_CLASS_EXP + ambition_exp() + int(bt_totals().class_exp)   # Slow Starter: -200

func class_exp_spent() -> int:
	var t := 0
	for c in classes:
		t += int(class_cost(c.id, int(c.steps)).exp)
	return t

func class_exp_left() -> int:
	return class_exp_budget() - class_exp_spent()

func ip_left() -> int:
	var used := 0
	for c in classes:
		used += int(class_cost(c.id, int(c.steps)).ip)
	return RulesConst.START_IP - used


## Rulebook: Spirit Core = total EXP spent. The creation-only 300 breakthrough EXP doesn't count;
## EXP earned later (awards) does, on classes and on breakthroughs past the 300. Ambition EXP counts
## once: unspent it still adds, spent on classes it's already in the class total.
func spirit_core() -> int:
	var spent := class_exp_spent()
	var amb := ambition_exp()
	var bt_earned := mini(breakthrough_overspend(), maxi(0, earned_exp() - class_overspend()))
	return spent + bt_earned + maxi(0, amb - maxi(0, spent - RulesConst.START_CLASS_EXP))


func free_skill_points_spent() -> int:
	var t := 0
	for s in free_skills:
		t += int(free_skills[s])
	for e in free_expertises.values():
		t += int(e.points)
	return t


## Skill points a class's Skills step gives ("You gain +5 skill points in ...").
static func class_skill_points(cd: Dictionary) -> int:
	return int(class_skill_grant(cd).points)      # the fixed "+5 in Alchemy" part isn't spent by hand


func class_skill_points_spent(c: Dictionary) -> int:
	var t := 0
	for s in c.get("skills", {}):
		t += int(c.skills[s])
	for e in c.get("expertises", {}).values():
		t += int(e.points)
	return t


## How an item's price is set: "fixed", "base" ("Original Weapon + 3000": built on a weapon you
## pick), "variant" ("2000/4000/10000 Clim": pick one) or "gm" (no price in the rules).
func price_kind(id: String) -> String:
	var cost := str(item(id).get("cost", "")).to_lower()
	if cost.contains("original weapon"):
		return "base"
	if RegEx.create_from_string("^\\s*\\d+(/\\d+)+").search(cost):
		return "variant"
	return "fixed" if leading_int(cost) >= 0 else "gm"


func price_variants(id: String) -> Array:
	var m := RegEx.create_from_string("^\\s*(\\d+(?:/\\d+)+)").search(str(item(id).get("cost", "")))
	return Array(m.get_string(1).split("/")).map(func(x): return int(x)) if m else []


## Price of one of this item, or -1 if it still needs a choice (base weapon / GM price).
func item_price(id: String) -> int:
	var meta: Dictionary = item_meta.get(id, {})
	match price_kind(id):
		"base":
			var base := str(meta.get("base", ""))
			if base == "" or base == id:
				return -1
			var m := RegEx.create_from_string("\\+\\s*(\\d+)").search(str(item(id).get("cost", "")))
			var bp := item_price(base)
			return -1 if bp < 0 else bp + (int(m.get_string(1)) if m else 0)
		"variant":
			var v := price_variants(id)
			return v[clampi(int(meta.get("variant", 0)), 0, v.size() - 1)]
		"gm":
			return int(meta.get("price", -1))
	return leading_int(item(id).get("cost", ""))


func clim_spent() -> int:
	var t := 0
	for id in items:
		t += maxi(0, item_price(id)) * int(items[id])
	return t

## 3000, plus breakthroughs like Rich Parents (+3000), plus Clim earned since (awards: an
## established character spends it on gear here; what's left stays on the sheet).
func clim_budget() -> int:
	return RulesConst.START_CLIM + int(bt_totals().clim) + int(awards.get("clim", 0))

func clim_left() -> int:
	return clim_budget() - clim_spent()

func item_burden(id: String) -> int:
	var bv := str(item(id).get("burden", ""))
	if bv.to_lower().contains("original weapon"):   # built on a weapon: that weapon's burden
		var base := str(item_meta.get(id, {}).get("base", ""))
		return item_burden(base) if base != "" and base != id else 0
	return maxi(0, leading_int(bv))


func burden() -> int:
	var t := 0
	var free_paper := 3 if has_true_ability("preparedness") else 0     # Preparedness: 3 talismans / scrolls
	var medic := has_true_ability("field-medic")
	var heaviest_kit := 0
	for id in items:
		var b := item_burden(id)
		if medic and ("medical-kit" in str(id) or "surgery-kit" in str(id) or "medical kit" in str(item(id).get("name", "")).to_lower()):
			b = maxi(0, b - 1)          # Field Medic
		var n := int(items[id])
		if free_paper > 0 and ("talisman" in str(id) or "scroll" in str(id)):
			var f := mini(free_paper, n)
			free_paper -= f
			n -= f
		t += b * n
		if n > 0 and " kit" in (" " + str(item(id).get("name", "")).to_lower()):
			heaviest_kit = maxi(heaviest_kit, b)
	if breakthroughs.has("kit-expert"):
		t -= mini(2, heaviest_kit)      # Kit Expert: "reduce the Burden cost of a single kit ... by 2" (the heaviest)
	return t


## Texts of everything the character has that can change size / burden / proficiency:
## every owned ability plus every breakthrough's own description.
func owned_texts() -> Array:
	var out := []
	for id in abilities():
		out.append(ability_text(rd.by_index(id)))
	for id in breakthroughs:
		out.append(text_of(breakthrough(id), "description"))
	return out


static func ability_text(a: Dictionary) -> String:
	var t := text_of(a, "description")
	for k in ["benefit1", "benefit2", "benefit3", "benefit4"]:
		if text_of(a, k) != "":
			t += "\n" + text_of(a, k)
	return t


## Burden limit: 10, raised by abilities/breakthroughs ("your max burden is increased by 2").
func burden_limit() -> int:
	var lim := BURDEN_LIMIT
	# "your max burden is increased by 2", "Increases your in-combat burden capacity by 1",
	# "Your in-combat Burden capacity is increased by 1", Peddler of Wares (Merchant): "Your
	# in-combat burden capacity increases by 1"
	var re := RegEx.create_from_string("(?i)(?:max(?:imum)? burden|burden capacity)(?: limit)? (?:is increased|increases) by (\\d+)|increases your (?:in-combat )?burden capacity by (\\d+)")
	var re_art := RegEx.create_from_string("(?i)\\+(\\d+) burden that must be spent on an artifice")
	var artifice_slot := 0
	for t in owned_texts():
		for m in re.search_all(t):
			lim += int(m.get_string(1) + m.get_string(2))
		for m in re_art.search_all(t):      # Advanced Artificing: "+1 Burden that must be spent on an artifice"
			artifice_slot += int(m.get_string(1))
	if artifice_slot > 0:
		var art := 0
		for id in items:
			if str(item(id).get("type", "")) == "Artifice":
				art += item_burden(id) * int(items[id])
		lim += mini(artifice_slot, art)
	return lim


## Creature size: the sub-race's (or race's) "Size:" line, changed by breakthroughs like
## "you become Large size" / "your size becomes Large".
func size() -> String:
	var sz := "Medium"
	var re := RegEx.create_from_string("Size:\\s*([A-Za-z]+)")
	for src in [race(), subrace()]:
		var m := re.search(text_of(src, "description"))
		if m:
			sz = m.get_string(1)
	sz = {"T": "Tiny", "S": "Small", "M": "Medium", "L": "Large", "H": "Huge"}.get(sz, sz).capitalize()
	# ("Your size is Small instead of Medium" - Small Specimen)
	var ch := RegEx.create_from_string("(?i)(?:become (tiny|small|medium|large|huge) size|size becomes (tiny|small|medium|large|huge)|size is (tiny|small|medium|large|huge) instead)")
	for id in breakthroughs:
		var m := ch.search(text_of(breakthrough(id), "description"))
		if m:
			sz = (m.get_string(1) + m.get_string(2) + m.get_string(3)).capitalize()
	return sz


# ================================================================ languages

## {"known": [names], "slots": n languages of your choice} from the race's proficiency text.
func language_info() -> Dictionary:
	var out := _language_info_of(race())
	# Faerie-Chimera Hybrid: "you do get the language from the other race (or a dialect of choosing a
	# chimera subrace)"; a Fae sub-race isn't a Chimera dialect
	if not subrace().is_empty() and str(subrace().get("primaryRace", "")) != str(race().get("name", "")):
		var other := rd.find("primary_races", "name", str(subrace().primaryRace))
		var known: Array = out.known.filter(func(w): return not (str(subrace().primaryRace) == "Fae" and str(w).ends_with(" dialect")))
		for w in _language_info_of(other).known:
			if not known.has(w):
				known.append(w)
		out.known = known
	return out


func _language_info_of(rc: Dictionary) -> Dictionary:
	var t := text_of(rc, "proficiencies")
	var m := RegEx.create_from_string("(?i)write (.+?)\\.").search(t)
	var known := []
	var slots := 0
	if m:
		var clause := m.get_string(1).replace(" as well as ", ",").replace(" and ", ",")
		for tok in clause.split(","):
			var w := tok.strip_edges()
			if w == "":
				continue
			if w.to_lower().contains("dialect"):
				known.append((str(subrace().get("name", "Sub-race")) + " dialect"))
			elif w.to_lower().contains("of your choice"):
				slots += 1
			elif w[0] == w[0].to_upper():
				known.append(w)
	return {"known": known, "slots": slots}


func languages() -> Array:
	var info := language_info()
	var out: Array = info.known.duplicate()
	var typed: Array = extra_languages.duplicate()
	for i in breakthroughs.size():   # Language Training
		if bt_effects(breakthroughs[i]).has("language"):
			typed.append(str(bt_choice(i).get("language", "")))
	for l in typed:
		if str(l).strip_edges() != "" and not out.has(str(l).strip_edges()):
			out.append(str(l).strip_edges())
	return out


# ================================================================ proficiencies

## Every place a proficiency can come from: [{"key", "label", "text"}].
func prof_sources() -> Array:
	var out := []
	var r := race()
	if not r.is_empty():
		var t := text_of(r, "proficiencies")
		if is_demon() and demon_bonus != "weapon":
			t = RegEx.create_from_string("(?i)you also gain proficiency[^.]*\\.").sub(t, "")
		out.append({"key": "race", "label": "%s (race)" % r.name, "text": t})
	if not clan_entry().is_empty():
		out.append({"key": "clan", "label": "Clan %s" % str(clan_entry().text).split(" - ")[0], "text": str(clan_entry().text)})
	for id in abilities():
		var a := rd.by_index(id)
		out.append({"key": "ab:" + str(id), "label": str(a.get("name", id)), "text": ability_text(a)})
	for id in breakthroughs:
		out.append({"key": "bt:" + str(id), "label": "%s (breakthrough)" % breakthrough(id).get("name", id),
			"text": text_of(breakthrough(id), "description")})
	return out.filter(func(s): return "proficien" in s.text.to_lower())


## [{"key", "label", "fixed", "picks", "notes"}] for every source that grants anything.
func prof_grants() -> Array:
	var out := []
	for s in prof_sources():
		var p := Proficiency.parse(rd, s.text)
		if p.fixed.is_empty() and p.picks.is_empty() and p.notes.is_empty():
			continue
		out.append({"key": s.key, "label": s.label, "fixed": p.fixed, "picks": p.picks, "notes": p.notes})
	return out


func prof_choice(key: String, pick: int) -> Array:
	var c: Array = prof_choices.get(key, [])
	return c[pick] if pick < c.size() else []


func set_prof_choice(key: String, pick: int, names: Array) -> void:
	var c: Array = prof_choices.get(key, [])
	while c.size() <= pick:
		c.append([])
	c[pick] = names
	prof_choices[key] = c


func proficiencies() -> Array:
	var out := []
	for g in prof_grants():
		for n in g.fixed:
			if not out.has(n):
				out.append(n)
		for i in g.picks.size():
			for n in prof_choice(g.key, i):
				if g.picks[i].options.has(n) and not out.has(n):
					out.append(n)
	for n in manual_profs:
		if not out.has(n):
			out.append(n)
	return out


func is_proficient(name_: String) -> bool:
	var p := proficiencies()
	if p.has(name_):
		return true
	if name_ == "Gauntlets" and p.has(Proficiency.UNARMED):
		return true   # rulebook: proficient in unarmed attacks = proficient with gauntlets
	return p.has(Proficiency.ALL_MELEE) and Proficiency.groups(rd).common_melee.has(name_)


# ================================================================ edits used by the UI

func set_class_steps(id: String, steps: int) -> void:
	var e := class_entry(id)
	if steps <= 0:
		classes = classes.filter(func(c): return c.id != id)
		return
	if e.is_empty():
		e = {"id": id, "steps": 0, "req_ok": false, "skills": {}, "key_skills": {}, "expertises": {}, "key_expertises": {},
			"heart": "", "soul": ""}
		classes.append(e)
	e.steps = clampi(steps, 1, 8)
	if e.steps < 3:
		e.skills = {}
		e.expertises = {}
		e.erase("discipline")
	if e.steps < 5:
		e.heart = ""
	if e.steps < 7:
		e.soul = ""


func set_race(id: String) -> void:
	if id == race_id:
		return
	race_id = id
	subrace_id = ""
	clan = ""
	race_main_choice = ""
	race_sub_choice = ""
	race_skill = ""
	demon_bonus = ""
	demon_bonus_skill = ""
	extra_languages = []
	prof_choices.erase("race")
	prof_choices.erase("clan")
	var free := free_class_id()
	classes = classes.filter(func(c): return c.id != free or free == "")


# ================================================================ validation

func race_errors() -> Array[String]:
	var e: Array[String] = []
	if race().is_empty():
		e.append("Choose a race.")
		return e
	if needs_subrace() and subrace().is_empty():
		e.append("Choose a sub-race.")
	elif not subrace().is_empty() and not subraces_for(str(race().get("name", ""))).has(subrace()):
		e.append("%s is a %s sub-race (only a hybrid breakthrough allows that)." % [subrace().name, subrace().primaryRace])
	if is_demon() and clan == "":
		e.append("Choose a demon clan.")
	if is_human() and (race_main_choice == "" or race_sub_choice == ""):
		e.append("Choose the +1 main stat and +1 sub stat.")
	if race_skill == "" or not race_skill_options().has(race_skill):
		e.append("Choose the skill for your racial +5 skill points.")
	if has_true_ability("ryujin-s-mastery") and not RYUJIN_ELEMENTS.has(ryujin):
		e.append("Ryujin's Mastery: choose your element.")
	return e


func stat_errors() -> Array[String]:
	var e: Array[String] = []
	if not Character.is_array_assignment(RulesConst.MAIN_STATS.map(func(k): return main[k]),
			RulesConst.MAIN_ARRAY):
		e.append("Main stats must use 5, 4, 4, 3 once each.")
	if not Character.is_array_assignment(RulesConst.SUB_STATS.map(func(k): return sub[k]),
			RulesConst.SUB_ARRAY):
		e.append("Sub stats must use 5, 4, 3, 2, 1 once each.")
	return e


func breakthrough_errors() -> Array[String]:
	var e: Array[String] = []
	if breakthrough_exp_left() < 0 and earned_exp_left() < 0:
		e.append("Breakthroughs cost %d EXP; only %d available." % [breakthrough_exp_spent(),
			RulesConst.START_BREAKTHROUGH_EXP + maxi(0, earned_exp() - class_overspend())])
	var seen := {}
	for i in breakthroughs.size():
		var id: String = breakthroughs[i]
		var bt := breakthrough(id)
		var nm := str(bt.get("name", id))
		if seen.has(id) and not can_repeat(id):
			e.append("%s can only be taken once." % nm)
		seen[id] = true
		var ch: Dictionary = bt_choice(i)
		var req := requirement_status(id, i)
		if req.status == "no" and not bool(ch.get("gm_ok", false)):
			e.append("%s: %s (your GM can allow it)" % [nm, req.why])
		var fx := bt_effects(id)
		if fx.has("main") and str(ch.get("main", "")) == "":
			e.append("%s: choose the main stat." % nm)
		if fx.has("sub") and str(ch.get("sub", "")) == "":
			e.append("%s: choose the sub stat." % nm)
		if fx.has("skill_points"):
			var spent := 0
			for s in ch.get("skills", {}):
				spent += int(ch.skills[s])
			for x in ch.get("expertises", {}).values():
				spent += int(x.points)
			if spent != int(fx.skill_points):
				e.append("%s: spend %d skill point%s (%d spent)." % [nm, fx.skill_points, "" if fx.skill_points == 1 else "s", spent])
		if fx.has("language") and str(ch.get("language", "")).strip_edges() == "":
			e.append("%s: name the language." % nm)
		if id == "divine-s-chosen" and str(ch.get("divine", "")) == "":
			e.append("Divine's Chosen: choose your divine.")
		if id == "elemental-affinity" and str(ch.get("element", "")) == "":
			e.append("Elemental Affinity: choose the element.")
	return e


# ================================================================ breakthrough requirements

## Can this breakthrough be taken more than once ("may take/select this ... multiple times")?
func can_repeat(id: String) -> bool:
	return "multiple times" in text_of(breakthrough(id), "description").to_lower()


## Choices made for the breakthrough at position i of `breakthroughs` (stat, skills, language).
func bt_choice(i: int) -> Dictionary:
	while bt_choices.size() < breakthroughs.size():
		bt_choices.append({})
	return bt_choices[i] if i < bt_choices.size() else {}


func add_breakthrough(id: String) -> void:
	bt_choice(0)   # pad the parallel array
	breakthroughs.append(id)
	bt_choices.append({})


func remove_breakthrough_at(i: int) -> void:
	bt_choice(0)
	breakthroughs.remove_at(i)
	if i < bt_choices.size():
		bt_choices.remove_at(i)


func remove_breakthrough(id: String) -> void:
	var i := breakthroughs.rfind(id)
	if i >= 0:
		remove_breakthrough_at(i)


## Names of every ability the character has (race, clan, sub-race, classes, breakthroughs).
func owned_ability_names() -> Array:
	return abilities().map(func(x): return str(rd.by_index(x).get("name", "")).to_lower())


## {"status": "ok" | "no" | "gm", "why": text}. "ok" = met, "no" = not met (yet),
## "gm" = can't be checked automatically, the GM decides. `index` = the breakthrough's own
## position when it's already taken (so it doesn't count itself).
func requirement_status(id: String, index := -1) -> Dictionary:
	var req := text_of(breakthrough(id), "requirements").replace("�", "'").strip_edges()
	if req == "" or req == "-" or req.to_lower() == "none":
		return {"status": "ok", "why": ""}
	var result := {"status": "ok", "why": ""}
	for raw in RegEx.create_from_string("[^.]+").search_all(req):
		var s := raw.get_string().strip_edges()
		if s == "":
			continue
		var r := _requirement_clause(s, id, index)
		if r.status == "no":
			return r
		if r.status == "gm":
			result = r
	return result


func _requirement_clause(s: String, own_id: String, own_index: int) -> Dictionary:
	var low := s.to_lower()
	if low.contains("character creation"):
		return {"status": "ok", "why": ""}   # we are in character creation
	if low.contains("gm approval"):
		return {"status": "gm", "why": "needs GM approval"}
	if low.contains("only") and low.contains("human") and race_id == "human":
		return {"status": "ok", "why": ""}
	# play-only events ("used at least 3 elixirs", "visited the eidolon", "killed by")
	for p in ["used at least", "visited", "killed by", "dropped below"]:
		if low.contains(p):
			return {"status": "no", "why": "happens during play (%s)" % s}
	# proficiency
	if low.contains("proficient with"):
		var missing := []
		for n in Proficiency.all_names(rd):
			for p in Proficiency.patterns(n):
				if RegEx.create_from_string("\\b%s\\b" % p).search(Proficiency._normalize(s)) and not is_proficient(n) and not missing.has(n):
					missing.append(n)
		return {"status": "no", "why": "needs proficiency with " + ", ".join(missing)} if not missing.is_empty() else {"status": "ok", "why": ""}
	# mastered classes
	if low.contains("mastered") or low.contains("maxed"):
		var named := []
		for cd in rd.get_list("classes"):
			if RegEx.create_from_string("\\b%s\\b" % str(cd.name).to_lower()).search(low):
				named.append(cd)
		# "Animal Summoner" also contains "Summoner": keep only the longest names
		named = named.filter(func(cd): return not named.any(func(o): return o != cd and str(o.name).to_lower().contains(str(cd.name).to_lower())))
		if not named.is_empty():
			var any_of := low.contains("at least 1") or low.contains(" or ")
			var have := named.filter(func(cd): return int(class_entry(cd.classId).get("steps", 0)) >= 8)
			var met := (not have.is_empty()) if any_of else have.size() == named.size()
			return {"status": "ok", "why": ""} if met else {"status": "no", "why": "needs %s mastered" % (" or " if any_of else " and ").join(named.map(func(cd): return cd.name))}
	# spirit core
	var sc := RegEx.create_from_string("(\\d+)\\+?\\s*spirit core").search(low)
	if sc:
		return {"status": "ok", "why": ""} if spirit_core() >= int(sc.get_string(1)) else {"status": "no", "why": "needs %s+ Spirit Core" % sc.get_string(1)}
	# race / sub-race
	var who := race_requirement_mismatch(s)
	if who != "":
		return {"status": "no", "why": "needs %s" % who}
	if _names_a_race(s):
		return {"status": "gm", "why": s} if low.contains("male") else {"status": "ok", "why": ""}
	# another breakthrough or an ability
	if low.contains("have"):
		var found := false
		var met := false
		var best := ""
		for b in rd.get_list("breakthroughs"):
			var bn := str(b.name).to_lower().split(" (")[0]
			# "the Wide Circuits breakthrough" means "Wide Circuits I"
			for cand in [bn, bn.trim_suffix(" i")]:
				var at := low.find(cand)
				var ends_word: bool = at >= 0 and (at + cand.length() >= low.length() or not low[at + cand.length()].is_valid_identifier())
				if cand.length() > 3 and ends_word and cand.length() > best.length():
					best = cand
		if best != "":
			found = true
			for i in breakthroughs.size():
				if i != own_index and str(breakthrough(breakthroughs[i]).get("name", "")).to_lower().split(" (")[0].begins_with(best):
					met = true
		var owned := owned_ability_names()
		for a in owned:
			if a.length() > 3 and low.contains(a):
				found = true
				met = true
		if not found:
			for a in rd.get_list("abilities"):
				var an := str(a.name).to_lower()
				if an.length() > 4 and low.contains(an):
					found = true
		if found:
			return {"status": "ok", "why": ""} if met else {"status": "no", "why": "needs " + s.trim_prefix("Must have ").trim_prefix("must have ")}
	if low.contains("summoner"):
		var summ := classes.any(func(c): return str(class_data(c.id).get("name", "")).to_lower().contains("summoner"))
		return {"status": "ok", "why": ""} if summ else {"status": "no", "why": "needs a summoner class"}
	return {"status": "gm", "why": s}


func _names_a_race(s: String) -> bool:
	var low := s.to_lower()
	for r in rd.get_list("primary_races"):
		if RegEx.create_from_string("\\b%s" % str(r.name).to_lower()).search(low):
			return true
	for a in rd.get_list("ancestries"):
		if _mentions_subrace(low, a):
			return true
	return false


## Does requirement text `low` name sub-race `a`? Its full name ("Lamiafolk") or the short form
## the rules also use ("Must be a Lamia", "a Wolf"): the name without "folk", as a whole word.
static func _mentions_subrace(low: String, a: Dictionary) -> bool:
	var n := str(a.name).to_lower()
	if low.contains(n):
		return true
	var short := n.trim_suffix("folk").trim_suffix("-").strip_edges()
	return short != n and short.length() >= 3 and RegEx.create_from_string("\\b%s\\b" % short).search(low) != null


# ================================================================ breakthrough effects

## What a breakthrough changes at creation, read from its description:
## {"clim": n, "class_exp": -n, "mana": n, "initiative": n, "speed": n, "main": [stats],
##  "sub": [stats], "skill_points": n, "language": true}
func bt_effects(id: String) -> Dictionary:
	var t := text_of(breakthrough(id), "description")
	var low := t.to_lower()
	var fx := {}
	var m := RegEx.create_from_string("additional (\\d[\\d,]*) clim").search(low)
	if m:
		fx.clim = int(m.get_string(1).replace(",", ""))
	m = RegEx.create_from_string("receive (\\d+) less exp at character creation").search(low)
	if m:
		fx.class_exp = -int(m.get_string(1))
	m = RegEx.create_from_string("maximum mana (?:increases|is increased) by (\\d+)").search(low)
	if m:
		fx.mana = int(m.get_string(1))
	m = RegEx.create_from_string("\\+(\\d+) to your initiative").search(low)
	if m:
		fx.initiative = int(m.get_string(1))
	m = RegEx.create_from_string("base movement speed increases by (\\d+) ?ft").search(low)
	if m:
		fx.speed = int(m.get_string(1))
	if low.contains("+1 to any primary stat") or RegEx.create_from_string("\\+1 bonus to (focus|power|agility|toughness)").search(low):
		fx.main = RulesConst.MAIN_STATS.duplicate()
	if low.contains("+1 to any secondary stat") or RegEx.create_from_string("\\+1 bonus to (fitness|cunning|reason|awareness|presence)").search(low):
		fx.sub = RulesConst.SUB_STATS.duplicate()
	m = RegEx.create_from_string("(\\d+|a single) skill points?").search(low)
	if m:
		fx.skill_points = 1 if m.get_string(1) == "a single" else int(m.get_string(1))
	if low.contains("learn a language"):
		fx.language = true
	return fx


## Always-on numbers from owned abilities that cost nothing to use (class key abilities, race
## traits): Fighter's Journey "+5 HP", Expanded Circuits "+2 maximum mana", Stoneskin "+1 guard and
## +4 block, but also -2 evasion". Abilities paid with AP / RP / mana are switched on, not counted.
static func passive_bonuses(rules: RulesData, ability_ids: Array) -> Dictionary:
	var tot := {"hp": 0, "mana": 0, "guard": 0, "block": 0, "evasion": 0, "initiative": 0}
	# Gunslinger's Agility: "You gain +1 Gunslinger bonus to Initiative." (only the owner's own
	# bonus: Tailwind / Stratagem give initiative to allies in play and are handled there)
	var re_init := RegEx.create_from_string("(?i)\\byou gain \\+(\\d+) (?:[a-z']+ )?bonus to initiative")
	var re_hp := RegEx.create_from_string("(?i)\\+(\\d+) (?:max(?:imum)? )?hp\\b|max(?:imum)? hp (?:is increased|increases) by (\\d+)")
	var re_mana := RegEx.create_from_string("(?i)\\+(\\d+) max(?:imum)? mana|max(?:imum)? mana (?:is increased|increases) by (\\d+)")
	var re_gb := RegEx.create_from_string("(?i)grants \\+(\\d+) guard and \\+(\\d+) block(?:, but also -(\\d+) evasion)?")
	for id in ability_ids:
		var a := rules.by_index(str(id))
		if a.is_empty():
			continue
		var paid := false
		for k in ["apCost", "rpCost", "manaCost"]:
			if str(a.get(k, "")).strip_edges() != "":
				paid = true
		if paid:
			continue
		var t := ability_text(a)
		for m in re_hp.search_all(t):
			tot.hp += int(m.get_string(1) + m.get_string(2))
		for m in re_mana.search_all(t):
			tot.mana += int(m.get_string(1) + m.get_string(2))
		for m in re_init.search_all(t):
			tot.initiative += int(m.get_string(1))
		for m in re_gb.search_all(t):
			tot.guard += int(m.get_string(1))
			tot.block += int(m.get_string(2))
			if m.get_string(3) != "":
				tot.evasion -= int(m.get_string(3))
	return tot


## Always-on speed from owned abilities (Fast Runner: "Your base movement speed is 25ft instead of
## 20ft"), from the effects table. In ch.speed() since v3 sheets, so labels and play agree.
func passive_speed() -> int:
	var table := Abilities.effects_table()
	var s := 0
	for idx in abilities():
		var e := rd.by_index(str(idx))
		if e.has("associatedAbility"):
			e = rd.by_index(str(e.associatedAbility))
		var sp: Dictionary = table.get(str(e.get("trueAbilityId", "")), {})
		s += int((sp.get("stats", {}) as Dictionary).get("speed", 0))
	return s


## Sum of all taken breakthroughs' numeric effects.
func bt_totals() -> Dictionary:
	var tot := {"clim": 0, "class_exp": 0, "mana": 0, "initiative": 0, "speed": 0}
	for id in breakthroughs:
		var fx := bt_effects(id)
		for k in tot:
			tot[k] += int(fx.get(k, 0))
	return tot


## If a requirement says "must be a <race or sub-race>" and this character is none of the ones
## named, returns the names ("a Spiderfolk"); otherwise "". Other requirements are left to the GM.
func race_requirement_mismatch(req: String) -> String:
	# any race named in the requirement counts ("Must be a Lamia", "Cowfolk only",
	# "Must choose Human race"); if a sub-race is named, that exact sub-race is needed
	# ("Must be a Raijin Youkai" needs a Raijin, not just any Youkai)
	var low := req.to_lower()
	var subs := []
	for a in rd.get_list("ancestries"):
		if _mentions_subrace(low, a):
			subs.append(str(a.name))
	var prims := []
	for r in rd.get_list("primary_races"):
		if RegEx.create_from_string("\\b%s" % str(r.name).to_lower()).search(low):
			prims.append(str(r.name))
	if not subs.is_empty():
		var mine_sub := str(subrace().get("name", "")).to_lower()
		for n in subs:
			if n.to_lower() == mine_sub:
				# "Arachne Spiderfolk": a Spiderfolk who took the Arachne breakthrough
				if mine_sub == "spiderfolk" and low.contains("arachne") and not breakthroughs.has("arachne--spiderfolk-"):
					continue
				return ""
			# house rule (homebrew Scorpionfolk): a Girtablilu qualifies wherever an Arachne does
			if n == "Spiderfolk" and low.contains("arachne") and breakthroughs.has("girtablilu--scorpionfolk-"):
				return ""
		return "a " + " or ".join(subs.map(func(n): return "Arachne Spiderfolk" if n == "Spiderfolk" and low.contains("arachne") else n))
	if not prims.is_empty():
		var mine_race := str(race().get("name", "")).to_lower()
		if breakthroughs.has("curse-of-vampirism"):
			mine_race = "vampire"     # Curse of Vampirism: the race is Vampire now
		for n in prims:
			if n.to_lower() == mine_race:
				return ""
		return "a " + " or ".join(prims)
	return ""


# ================================================================ class requirements

static var _class_reqs := {}


## The structured class requirements (data/class_requirements.json, made from the official text).
static func class_req_rule(id: String) -> Dictionary:
	if _class_reqs.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/class_requirements.json"))
		_class_reqs = d if typeof(d) == TYPE_DICTIONARY else {"_": {}}
	return _class_reqs.get(id, {})


## {"status": "ok" | "no" | "gm", "why"}: does the character meet class `id`'s written requirement?
## Free classes (clan, Highly Sensitive to Magic for Aetherie) always do.
func class_requirement_status(id: String) -> Dictionary:
	if is_free_class(id) or (id == "aetherie" and has_true_ability("highly-sensitive-to-magic")):
		return {"status": "ok", "why": ""}
	var r: Dictionary = class_req_rule(id).get("rule", {})
	if r.is_empty():
		return {"status": "ok", "why": ""}
	return _req_eval(r, id)


func _req_eval(r: Dictionary, own: String) -> Dictionary:
	var ok := {"status": "ok", "why": ""}
	if r.has("all"):
		var gm := {}
		for x in r.all:
			var v := _req_eval(x, own)
			if v.status == "no":
				return v
			if v.status == "gm":
				gm = v
		return gm if not gm.is_empty() else ok
	if r.has("any"):
		var whys := []
		var gm := {}
		for x in r.any:
			var v := _req_eval(x, own)
			if v.status == "ok":
				return ok
			if v.status == "gm":
				gm = v
			whys.append(v.why)
		return gm if not gm.is_empty() else {"status": "no", "why": " or ".join(whys)}
	if r.has("gm"):
		return {"status": "gm", "why": str(r.gm)}
	if r.has("mastered"):
		for cid in r.mastered:
			if int(class_entry(cid).get("steps", 0)) >= 8:
				return ok
		return {"status": "no", "why": "%s mastered" % " or ".join(r.mastered.map(func(c): return str(class_data(c).get("name", c))))}
	if r.has("mastered_any"):
		var tier := int(r.mastered_any)
		# Early Ascension: "treated as having 1 class mastered for the purposes of selecting a tier 2
		# class that has 'Any class mastered' or similar requirement" (not a specific class)
		if tier == 0 and breakthroughs.has("early-ascension") and int(class_data(own).get("tier", "1")) == 2:
			return ok
		for c in classes:
			if c.id != own and int(c.steps) >= 8 and int(class_data(c.id).get("tier", "1")) >= maxi(1, tier):
				return ok
		return {"status": "no", "why": "a tier %d class mastered" % tier if tier >= 2 else "another class mastered"}
	if r.has("mastered_count"):
		var n := 0
		var t2 := 0
		for c in classes:
			if c.id != own and int(c.steps) >= 8:
				n += 1
				if int(class_data(c.id).get("tier", "1")) >= 2:
					t2 += 1
		return ok if n >= int(r.mastered_count) and t2 >= int(r.get("tier2_min", 0)) else {"status": "no", "why": "%d classes mastered (%d of them tier 2)" % [int(r.mastered_count), int(r.get("tier2_min", 0))]}
	if r.has("race"):
		# Curse of Vampirism: "Your race changes to 'Vampire', but you keep the benefits of your
		# previous race" - race requirements see a Vampire (the benefits are the racial traits)
		return ok if (r.race as Array).has(race_id) and not breakthroughs.has("curse-of-vampirism") else {"status": "no", "why": "be %s" % " or ".join(r.race.map(func(x): return str(rd.find("primary_races", "primaryRaceId", x).get("name", x))))}
	if r.has("subrace"):
		return ok if (r.subrace as Array).has(subrace_id) else {"status": "no", "why": "be %s" % " or ".join(r.subrace.map(func(x): return str(rd.find("ancestries", "ancestryId", x).get("name", x))))}
	if r.has("bt"):
		for x in r.bt:
			if breakthroughs.has(x):
				return ok
		return {"status": "no", "why": "the %s breakthrough" % " or ".join(r.bt.map(func(x): return str(breakthrough(x).get("name", x))))}
	if r.has("prof_any"):
		for n in r.prof_any:
			if is_proficient(n):
				return ok
		return {"status": "no", "why": "proficiency with %s" % " or ".join(r.prof_any)}
	if r.has("prof_kind"):
		return ok if _has_weapon_prof(str(r.prof_kind)) else {"status": "no", "why": "proficiency with %s weapon" % ("a" if r.prof_kind == "any" else "a " + str(r.prof_kind))}
	if r.has("skill"):
		var have := int(build().skills.get(r.skill, 0))
		return ok if have >= int(r.min) else {"status": "no", "why": "%d points in %s" % [int(r.min), r.skill]}
	if r.has("expertise"):
		var best := 0
		var ex := build().expertises
		for k in ex:
			if str(ex[k].get("skill", "")) == r.expertise:
				for n in r.names:
					if str(k).to_lower().contains(str(n).to_lower()):
						best = maxi(best, int(ex[k].points))
		return ok if best >= int(r.min) else {"status": "no", "why": "%d points in an %s (%s) expertise" % [int(r.min), r.expertise, "/".join(r.names)]}
	if r.has("ability"):
		return ok if owned_ability_names().has(str(r.ability).to_lower()) else {"status": "no", "why": "the %s ability" % r.ability}
	if r.has("spell") or r.has("damage_spell"):
		for idx in abilities():
			var a := rd.by_index(idx)
			if "spell" in str(a.get("keywords", "")).to_lower() and (not r.has("damage_spell") or "damage" in text_of(a, "description").to_lower()):
				return ok
		return {"status": "no", "why": "a spell that deals damage" if r.has("damage_spell") else "at least 1 spell"}
	if r.has("steps_in"):
		return ok if int(class_entry(r.steps_in).get("steps", 0)) >= 1 else {"status": "no", "why": "points in %s" % class_data(r.steps_in).get("name", r.steps_in)}
	if r.has("element"):
		var els := element_masteries()
		var want := str(r.element)
		return ok if (els.size() > 0 if want == "any" else els.has(want)) else {"status": "no", "why": "%s mastery" % ("an element's" if want == "any" else want.capitalize())}
	if r.has("eye_slot"):
		return ok if mystic_eyes_used(own) < mystic_eye_slots() else {"status": "no", "why": "a free mystic eye slot"}
	return {"status": "gm", "why": str(r)}


## Elements the character has mastery of ("Fire Mastery", "Elemental Mastery: Holy", Arcane...), read
## from what it owns. A mastered Acolyte gets its Divine's element (Holy when just human).
func element_masteries() -> Array:
	var out := []
	var re := RegEx.create_from_string("(?i)(?:elemental mastery:?\\s*(\\w+)|(\\w+)\\s+(?:elemental\\s+)?mastery(?!:))")   # (not "gain Elemental Mastery: X")
	for t in owned_texts():
		for m in re.search_all(str(t)):
			var el := (m.get_string(1) if m.get_string(1) != "" else m.get_string(2)).to_lower()
			if el in ["fire", "wind", "earth", "water", "frost", "ice", "lightning", "dark", "holy", "arcane"] and not out.has(el):
				out.append("frost" if el == "ice" else el)
	if ryujin != "" and has_true_ability("ryujin-s-mastery") and not out.has(ryujin):
		out.append(ryujin)
	for i in breakthroughs.size():
		if breakthroughs[i] == "elemental-affinity":
			var el := str(bt_choice(i).get("element", "")).to_lower()
			if el != "" and not out.has(el):
				out.append(el)
	if int(class_entry("acolyte").get("steps", 0)) >= 8:
		# "Upon Mastery of the class, you gain Elemental Mastery in your chosen Divine's element (or
		# Holy if just human)"
		var dv := divine_type()
		var el := dv if dv != "" and dv != "physical" else "holy"
		if not out.has(el):
			out.append(el)
	return out


## Divine's Chosen: the divine picked (bt_choices "divine"), as "Name" -> its damage type.
const DIVINES := {"Kari": "holy", "Heira": "astra", "Pandora": "arcane", "Makai": "water",
	"Ayuzi Kirara": "fire", "Eisen": "physical", "Athena": "lightning", "Clio": "arcane"}


func divine() -> String:
	var i := breakthroughs.find("divine-s-chosen")
	return str(bt_choice(i).get("divine", "")) if i >= 0 else ""


func divine_type() -> String:
	return str(DIVINES.get(divine(), ""))


func mystic_eye_slots() -> int:
	# 8 Eyes: "up to 8 Mystic Eyes instead of the regular 2"; Third Eye: "up to 3 ... instead of the
	# regular 2". Both replace the regular 2, so together it is the larger one (8), not 9.
	if breakthroughs.has("8-eyes--spiderfolk-"):
		return 8
	return 3 if breakthroughs.has("third-eye") else 2


## Mystic eyes taken: Mystic Eyes breakthroughs and eye classes (not counting class `except`).
func mystic_eyes_used(except := "") -> int:
	var n := 0
	for id in breakthroughs:
		if str(id).begins_with("mystic-eyes"):
			n += 1
	for c in classes:
		if c.id != except and ("eye" in str(c.id)):
			n += 1
	return n


func _has_weapon_prof(kind: String) -> bool:
	var g := Proficiency.groups(rd)
	var melee: Array = g.common_melee
	for p in proficiencies():
		if kind == "any" and (g.common_melee.has(p) or g.common_ranged.has(p) or g.specialized.has(p) or g.channeling.has(p)):
			return true
		if kind == "melee" and melee.has(p):
			return true
		if kind == "two-handed melee" and melee.has(p):
			for it in rd.get_list("items"):
				if "two-handed" in str(it.itemId) and item_needs(str(it.itemId)) == p:
					return true
	return kind == "melee" and (is_proficient("Gauntlets") or is_proficient("Whip") or is_proficient("Scythe") or is_proficient("Lance"))


func class_errors() -> Array[String]:
	var e: Array[String] = []
	if class_exp_left() < 0 and earned_exp_left() < 0:
		e.append("Classes cost %d EXP; only %d available." % [class_exp_spent(),
			class_exp_budget() + maxi(0, earned_exp() - breakthrough_overspend())])
	if ip_left() + int(awards.get("ip", 0)) < 0:
		e.append("Unlocking %d classes needs more than 3 Interlude Points." % classes.size())
	for c in classes:
		var cd := class_data(c.id)
		if not c.req_ok:
			var st := class_requirement_status(c.id)
			if st.status == "no":
				e.append("%s: requirement not met (needs %s). Your GM can allow it." % [cd.name, st.why])
			elif st.status == "gm":
				e.append("%s: your GM must confirm its requirement (%s)." % [cd.name, st.why])
		var kg := key_skill_grant(cd)
		var key := resolve_skill_grant(kg, c.get("key_skills", {}), c.get("key_expertises", {}))
		if c.steps >= 1:
			if key.problem != "":
				e.append("%s: %s" % [cd.name, key.problem])
			if int(kg.points) > 0 and key.spent != kg.points:
				e.append("%s: spend the key ability's %d skill points (%d spent)." % [cd.name, kg.points, key.spent])
		if c.steps >= 3:
			var cg := class_skill_grant(cd)
			var choice := resolve_skill_grant(cg, c.get("skills", {}), c.get("expertises", {}))
			if choice.problem != "":
				e.append("%s: %s" % [cd.name, choice.problem])
			if int(cg.points) > 0 and choice.spent != cg.points:
				e.append("%s: spend all %d class skill points (%d spent)." % [cd.name, cg.points, choice.spent])
			if cg.has("discipline_points") and not discipline_options(c.id).has(c.get("discipline", "")):
				e.append("%s: choose a crafting discipline for Transmuter points." % cd.name)
		if c.steps >= 5 and c.heart == "":
			e.append("%s: choose the Heart stat." % cd.name)
		if c.steps >= 7 and c.soul == "":
			e.append("%s: choose the Soul stat." % cd.name)
	return e


func skill_errors() -> Array[String]:
	var e: Array[String] = []
	var spent := free_skill_points_spent()
	if spent > RulesConst.START_SKILL_POINTS:
		e.append("%d skill points spent; only 10 available." % spent)
	var c := build()
	for s in c.skills:
		if int(c.skills[s]) > c.skill_cap():
			e.append("%s has %d points; the cap is %d." % [s, c.skills[s], c.skill_cap()])
	for k in c.expertises:
		if Character.expertise_value(c.expertises[k]) > c.skill_cap():
			e.append("Expertise %s is over the cap." % k)
	for k in free_expertises:
		if str(k).split(":")[0].strip_edges() == "" or not ":" in str(k):
			e.append("Expertise names look like \"Survival: Forests\".")
	return e


func proficiency_errors() -> Array[String]:
	var e: Array[String] = []
	if is_demon() and demon_bonus == "":
		e.append("Demon: choose a weapon proficiency or +5 skill points in a clan skill.")
	if is_demon() and demon_bonus == "skill" and not RulesConst.SKILLS.has(demon_bonus_skill):
		e.append("Demon: choose the skill for the +5 clan skill points.")
	for g in prof_grants():
		for i in g.picks.size():
			var p: Dictionary = g.picks[i]
			var got := prof_choice(g.key, i).filter(func(n): return p.options.has(n)).size()
			if got != int(p.count):
				e.append("%s: choose %d %s (%d chosen)." % [g.label, p.count, p.label if p.label != "choice" else "option", got])
	var info := language_info()
	var typed := extra_languages.filter(func(l): return str(l).strip_edges() != "").size()
	if typed < int(info.slots):
		e.append("Choose %d more language%s." % [info.slots - typed, "" if info.slots - typed == 1 else "s"])
	return e


func equipment_errors() -> Array[String]:
	var e: Array[String] = []
	if clim_left() < 0:
		e.append("Items cost %d Clim; only %d available." % [clim_spent(), clim_budget()])
	if burden() > burden_limit():
		e.append("Burden %d is over your limit of %d (you'd be Rooted)." % [burden(), burden_limit()])
	var armors := items.keys().filter(func(i): return ARMOR.has(item(i).get("name", "")))
	if equipped.is_empty() and armors.size() > 1:
		e.append("Only one armour can be worn.")
	for id in items:
		if item_price(id) < 0:
			var why := "pick the weapon it's built on" if price_kind(id) == "base" else "enter the price your GM sets"
			e.append("%s: %s." % [item(id).get("name", id), why])
	return e


## The proficiency an owned item needs; an item built on a weapon needs that weapon's.
func item_needs(id: String) -> String:
	if price_kind(id) == "base":
		var base := str(item_meta.get(id, {}).get("base", ""))
		return Proficiency.needed_for_item(rd, item(base)) if base != "" else ""
	return Proficiency.needed_for_item(rd, item(id))


## Things that are allowed but worth knowing (shown in amber, don't block saving as complete).
func equipment_warnings() -> Array[String]:
	var w: Array[String] = []
	for id in items:
		var need := item_needs(id)
		if need == "" or is_proficient(need):
			continue
		if need in Proficiency.ARMOR:
			w.append("Not proficient with %s: 1 less Guard and 1 more Evasion penalty." % need)
		else:
			w.append("Not proficient with %s: %s counts as an improvised weapon." % [need, item(id).get("name", id)])
	return w


func all_errors() -> Dictionary:
	return {"race": race_errors(), "stats": stat_errors(), "breakthroughs": breakthrough_errors(),
		"classes": class_errors(), "proficiencies": proficiency_errors(), "skills": skill_errors(),
		"equipment": equipment_errors(),
		"review": ([] as Array[String]) if name.strip_edges() != "" else (["Give your character a name."] as Array[String])}


func is_complete() -> bool:
	for v in all_errors().values():
		if not v.is_empty():
			return false
	return true


# ================================================================ build

## Index ids of every ability the character has.
func abilities() -> Array:
	var out := []
	var r := race()
	for k in ["ability1", "ability2"]:
		if str(r.get(k, "")) != "":
			if human_chimera() and str(rd.by_index(str(r[k])).get("name", "")) == "Human Adaptability":
				continue
			out.append(r[k])
	if str(clan_entry().get("ability", "")) != "":
		out.append(clan_entry().ability)
	for k in ["trait1", "trait2", "trait3"]:   # Traits I-III (the site's sub-race page lists all three)
		if str(subrace().get(k, "")) != "":
			# Arachne: "You lose your extra arms racial ability." (Girtablilu: Sand Ambush)
			if str(subrace()[k]) == Character.lost_trait(breakthroughs, str(subrace().get("ancestryId", ""))):
				continue
			out.append(subrace()[k])
	for id in breakthroughs:
		var a := str(breakthrough(id).get("ability", ""))
		if a != "":
			out.append(a)
	for c in classes:
		var cd := class_data(c.id)
		for i in int(c.steps):
			var key: String = STEP_KEYS[i]
			if key in ["keyAbility", "ability1", "ability2", "ability3", "ultimateAbility"] \
					and str(cd.get(key, "")) != "":
				out.append(cd[key])
	return out


func build() -> Character:
	var ch := Character.new()
	ch.name = name
	ch.ruleset = rd.version
	ch.main = main.duplicate()
	ch.sub = sub.duplicate()
	var bonus := race_stat_bonus()
	for c in classes:
		for k in ["heart", "soul"]:
			if str(c.get(k, "")) != "":
				bonus[c[k]] = int(bonus.get(c[k], 0)) + 1
	for i in breakthroughs.size():   # Primary / Secondary / Universal Training
		var bc: Dictionary = bt_choice(i)
		for k in ["main", "sub"]:
			if str(bc.get(k, "")) != "":
				bonus[bc[k]] = int(bonus.get(bc[k], 0)) + 1
	if has_true_ability("tiny-pixie"):      # "Your Toughness is reduced by 2 and your Agility is increased by 2"
		bonus["agility"] = int(bonus.get("agility", 0)) + 2      # in the stats themselves: HP, Guard, Block,
		bonus["toughness"] = int(bonus.get("toughness", 0)) - 2  # RP, Initiative and Evasion all follow
	ch.stat_bonus = bonus
	var tot := bt_totals()
	var pas := passive_bonuses(rd, abilities())
	ch.extra = {"mana": tot.mana + pas.mana, "initiative": tot.initiative + pas.initiative, "speed": tot.speed + passive_speed(),
		"hp": pas.hp, "guard": pas.guard, "block": pas.block, "evasion": pas.evasion, "v": 3}
	var skills := free_skills.duplicate()
	for i in breakthroughs.size():   # Skill Training / Universal Training points
		var bc: Dictionary = bt_choice(i)
		for s in bc.get("skills", {}):
			skills[s] = int(skills.get(s, 0)) + int(bc.skills[s])
	if race_skill != "":
		skills[race_skill] = int(skills.get(race_skill, 0)) + 5
	if is_demon() and demon_bonus == "skill" and RulesConst.SKILLS.has(demon_bonus_skill):
		skills[demon_bonus_skill] = int(skills.get(demon_bonus_skill, 0)) + 5
	var exps := {}
	for k in free_expertises:
		exps[k] = free_expertises[k].duplicate()
	for i in breakthroughs.size():
		var bce: Dictionary = bt_choice(i).get("expertises", {})
		for k in bce:
			if exps.has(k):
				exps[k].points = int(exps[k].points) + int(bce[k].points)
			else:
				exps[k] = bce[k].duplicate()
	for c in classes:
		var cd := class_data(c.id)
		var grants := []
		if int(c.steps) >= 1:
			grants.append(resolve_skill_grant(key_skill_grant(cd), c.get("key_skills", {}), c.get("key_expertises", {})))
		if int(c.steps) >= 3:
			var cg := class_skill_grant(cd)
			grants.append(resolve_skill_grant(cg, c.get("skills", {}), c.get("expertises", {})))
			var discipline := str(c.get("discipline", ""))
			if cg.has("discipline_points") and discipline_options(c.id).has(discipline):
				ch.transmuter_points[discipline] = int(ch.transmuter_points.get(discipline, 0)) + int(cg.discipline_points)
				var original := class_entry("transmuter")
				if c.id == "alkahest" and int(original.get("steps", 0)) >= 3 and Crafting.CRAFT_TYPES.has(original.get("discipline", "")):
					var first: String = original.discipline
					ch.transmuter_points[first] = int(ch.transmuter_points.get(first, 0)) + 5
		for grant in grants:
			for skill in grant.skills:
				skills[skill] = int(skills.get(skill, 0)) + int(grant.skills[skill])
			for k in grant.expertises:
				var entry: Dictionary = grant.expertises[k]
				if not exps.has(k):
					exps[k] = entry.duplicate()
				else:
					exps[k].points = int(exps[k].points) + int(entry.points)
					if entry.has("flat"):
						exps[k].flat = int(exps[k].get("flat", 0)) + int(entry.flat)
	for s in skills.keys():
		if int(skills[s]) == 0:
			skills.erase(s)
	ch.skills = skills
	ch.expertises = exps
	ch.spirit_core = spirit_core()
	var profs := proficiencies()
	var has_all_melee := profs.has(Proficiency.ALL_MELEE)
	var owned := owned_equipment()
	ch.equipped = EquipmentSlots.resolve(equipped, owned, rd)
	# Not proficient with armour / shield: 1 less Guard, 1 more Evasion penalty (rulebook).
	for id in (items.keys() if ch.equipped.is_empty() else [ch.equipped.armor, ch.equipped.shield]):
		if id == "":
			continue
		var nm := str(item(id).get("name", ""))
		var need := Proficiency.needed_for_item(rd, item(id))
		var unskilled := need != "" and not profs.has(need)
		if ARMOR.has(nm):
			var a: Dictionary = ARMOR[nm]
			ch.armor_guard = maxi(0, a.guard - (1 if unskilled else 0))
			ch.armor_block = a.block
			ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)) + a.init,
				"evasion": int(ch.armor_penalty.get("evasion", 0)) + a.evasion + (1 if unskilled else 0)}
		elif Proficiency.is_greatshield(nm):
			# "+1 Shield bonus to your guard ... When taking the Block action, this Shield bonus is
			# increased to 8": +1 always, +7 more while Blocking (one less of each when unskilled)
			ch.guard_bonus = 0 if unskilled else 1
			ch.has_shield = true
			ch.shield_block = 7
			ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)) + 1,
				"evasion": int(ch.armor_penalty.get("evasion", 0)) + 2 + (1 if unskilled else 0)}
		elif need == "Shields":
			var block := RulesConst.SHIELD_BLOCK_BONUS - (1 if unskilled else 0)
			ch.shield_block = maxi(ch.shield_block, block) if ch.has_shield else block
			ch.has_shield = true
			if unskilled:
				ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)),
					"evasion": int(ch.armor_penalty.get("evasion", 0)) + 1}
	ch.proficiencies = profs
	ch.languages = languages()
	ch.size = size()
	ch.burden_limit = burden_limit()
	ch.abilities = abilities()
	ch.race_name = race().get("name", "")
	ch.subrace_name = subrace().get("name", "")
	ch.clan_name = str(clan_entry().get("text", "")).split(" - ")[0]
	ch.class_steps = {}
	for c in classes:
		ch.class_steps[c.id] = int(c.steps)
	for fid in free_classes():
		# a class an ability starts at level N (Blue Soul: Hydromancer 2) counts even if not bought
		if int(ch.class_steps.get(fid, 0)) < int(free_classes()[fid]) and fid != free_class_id():
			ch.class_steps[fid] = int(free_classes()[fid])
	# Expertise Study: 5 expertise points in its crafts
	for st in [["expertise-study--blacksmithing-", "Blacksmithing", 3], ["expertise-study--artificing-", "Artificing", 3],
			["expertise-study--armorsmithing-", "Armorsmithing", 2], ["expertise-study--carpentry-", "Carpentry", 3]]:
		if has_true_ability(str(st[0])):
			for i in int(st[2]):
				ch.expertises["%s: Expertise Study %d" % [st[1], i + 1]] = {"skill": st[1], "points": 5}
	ch.items = owned
	ch.clim = clim_left()             # awarded Clim is in the budget already
	ch.exp_unspent = class_exp_left() + earned_exp() - breakthrough_overspend()
	ch.ip = ip_left() + int(awards.get("ip", 0))
	if ryujin != "" and has_true_ability("ryujin-s-mastery"):
		ch.ryujin = ryujin
	ch.creation = to_dict()
	return ch


func owned_equipment() -> Dictionary:
	var owned := items.duplicate()
	for k in awards.get("items", {}):
		owned[k] = int(owned.get(k, 0)) + int(awards.items[k])
		if int(owned[k]) <= 0:
			owned.erase(k)
	return owned


func to_dict() -> Dictionary:
	return {"name": name, "race_id": race_id, "subrace_id": subrace_id, "clan": clan,
		"race_main_choice": race_main_choice, "race_sub_choice": race_sub_choice,
		"race_skill": race_skill, "ryujin": ryujin, "main": main, "sub": sub, "breakthroughs": breakthroughs,
		"classes": classes, "free_skills": free_skills, "free_expertises": free_expertises,
		"items": items, "item_meta": item_meta, "equipped": EquipmentSlots.resolve(equipped, owned_equipment(), rd), "demon_bonus": demon_bonus,
		"demon_bonus_skill": demon_bonus_skill, "prof_choices": prof_choices,
		"manual_profs": manual_profs, "extra_languages": extra_languages, "bt_choices": bt_choices,
		"notes": notes, "awards": awards, "ruleset": rd.version}


static func from_dict(src: Dictionary, rules: RulesData = null) -> CharacterBuilder:
	var b := CharacterBuilder.new(rules)
	var d := src.duplicate(true)      # never share lists with the sheet it came from
	for k in d:
		if k != "ruleset" and k in b:
			b.set(k, d[k])
	# JSON turns ints into floats; put them back
	for k in b.items:
		b.items[k] = int(b.items[k])
	for bc in b.bt_choices:
		for k in bc.get("skills", {}):
			bc.skills[k] = int(bc.skills[k])
		for k in bc.get("expertises", {}):
			bc.expertises[k].points = int(bc.expertises[k].points)
	for k in b.item_meta:
		for f in ["price", "variant"]:
			if b.item_meta[k].has(f):
				b.item_meta[k][f] = int(b.item_meta[k][f])
	for c in b.classes:
		c.steps = int(c.steps)
		for k in c.get("skills", {}):
			c.skills[k] = int(c.skills[k])
		if not c.has("key_skills") or typeof(c.key_skills) != TYPE_DICTIONARY:
			c["key_skills"] = {}
		for k in c.key_skills:
			c.key_skills[k] = int(c.key_skills[k])
		if not c.has("key_expertises"):
			c.key_expertises = {}
		for k in c.key_expertises:
			c.key_expertises[k].points = int(c.key_expertises[k].points)
		for k in c.get("expertises", {}):
			c.expertises[k].points = int(c.expertises[k].points)
	for k in ["exp", "ip", "clim"]:
		b.awards[k] = int(b.awards.get(k, 0))
	var ai: Dictionary = b.awards.get("items", {})
	for k in ai:
		ai[k] = int(ai[k])
	b.awards.items = ai
	for k in b.free_skills:
		b.free_skills[k] = int(b.free_skills[k])
	for k in b.free_expertises:
		b.free_expertises[k].points = int(b.free_expertises[k].points)
	for k in b.main:
		b.main[k] = int(b.main[k])
	for k in b.sub:
		b.sub[k] = int(b.sub[k])
	return b

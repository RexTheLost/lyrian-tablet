class_name AutoBuilder
extends RefCounted
## Builds a complete, rules-valid character in one go (Quick Play pregens, "Random character" in
## the creator). A role (fighter, rogue, ranger, mage, healer, brawler, face) steers stats, classes,
## skills and gear; the seed makes it repeatable. Extra EXP / IP / Clim (an established character)
## go in as awards and are spent on more class steps, more classes and breakthroughs.
## Every choice is checked with CharacterBuilder's own validation; a choice that breaks a rule is
## undone and the next one is tried.

const ROLES := {
	"fighter": {"label": "Fighter", "classes": ["fighter", "cavalier", "martial-artist", "adventurer"],
		"main": ["power", "toughness", "agility", "focus"], "sub": ["fitness", "awareness", "cunning", "presence", "reason"],
		"skills": ["Athletics", "Intimidation", "Perception", "Riding", "Survival"],
		"weapons": ["longsword--one-handed-two-handed-", "heavy-blade--two-handed-", "polearm--two-handed-", "axe--two-handed-", "bludgeoning-weapon--two-handed-", "katana--one-handed-"],
		"armor": ["armor--heavy-", "armor--medium-", "armor--light-"], "groups": ["Heavy Blades", "Polearms", "Axes"]},
	"rogue": {"label": "Rogue", "classes": ["rogue", "ranger", "adventurer", "idol"],
		"main": ["agility", "power", "toughness", "focus"], "sub": ["cunning", "awareness", "fitness", "presence", "reason"],
		"skills": ["Stealth", "Roguecraft", "Deception", "Perception", "Athletics"],
		"weapons": ["small-weapons--one-handed-", "dueling-weapon--one-handed-", "light-sword--one-handed-", "crossbow--one-handed-", "thrown--one-handed-"],
		"armor": ["armor--light-", "armor--clothing-"], "groups": ["Small Weapons", "Dueling Weapons", "Light Swords"]},
	"ranger": {"label": "Ranger", "classes": ["ranger", "adventurer", "forager", "rogue"],
		"main": ["agility", "focus", "toughness", "power"], "sub": ["awareness", "fitness", "cunning", "reason", "presence"],
		"skills": ["Perception", "Survival", "Stealth", "Athletics", "Animal Husbandry"],
		"weapons": ["bow--two-handed-", "crossbow--two-handed-", "musket--two-handed-", "set-of-missiles--one-handed-", "shepherd-s-sling--one-handed-"],
		"armor": ["armor--light-", "armor--clothing-"], "groups": ["Bows", "Crossbows", "Missiles"]},
	"mage": {"label": "Mage", "classes": ["mage", "sorcerer", "manifestor", "alchemist"],
		"main": ["focus", "agility", "toughness", "power"], "sub": ["reason", "awareness", "cunning", "presence", "fitness"],
		"skills": ["Magic", "History", "Common Knowledge", "Religion", "Perception"],
		"weapons": ["staff--two-handed-", "wand--one-handed-", "staff--one-handed-", "wand--two-handed-"],
		"armor": ["armor--clothing-", "armor--light-"], "groups": ["Staffs", "Wands"]},
	"healer": {"label": "Healer", "classes": ["medic", "acolyte", "mage", "cultivator"],
		"main": ["focus", "toughness", "agility", "power"], "sub": ["awareness", "reason", "presence", "fitness", "cunning"],
		"skills": ["Medicine", "Religion", "Insight", "Magic", "Perception"],
		"weapons": ["staff--one-handed-", "wand--one-handed-", "bludgeoning-weapon--one-handed-", "staff--two-handed-"],
		"armor": ["armor--light-", "armor--clothing-", "armor--medium-"], "groups": ["Staffs", "Bludgeoning Weapons"]},
	"brawler": {"label": "Brawler", "classes": ["martial-artist", "manifestor", "fighter", "cultivator"],
		"main": ["power", "agility", "toughness", "focus"], "sub": ["fitness", "awareness", "cunning", "presence", "reason"],
		"skills": ["Athletics", "Perception", "Insight", "Intimidation", "Medicine"],
		"weapons": ["gauntlets--one-handed-", "small-weapons--one-handed-", "bludgeoning-weapon--one-handed-"],
		"armor": ["armor--light-", "armor--clothing-"], "groups": ["Gauntlets", "Unarmed"]},
	"face": {"label": "Bard / face", "classes": ["idol", "merchant", "adventurer", "rogue"],
		"main": ["agility", "focus", "toughness", "power"], "sub": ["presence", "cunning", "awareness", "reason", "fitness"],
		"skills": ["Negotiation", "Deception", "Insight", "Art", "Linguistics"],
		"weapons": ["dueling-weapon--one-handed-", "light-sword--one-handed-", "pistol--one-handed-", "small-weapons--one-handed-"],
		"armor": ["armor--clothing-", "armor--light-"], "groups": ["Dueling Weapons", "Light Swords", "Pistols"]},
}
const RACES := ["human", "demon", "fae", "chimera", "youkai"]
const LANGS := ["Sylvan", "Kiraran", "Sorthen", "Draconic", "Dwarvish", "Celestial"]
const FIRST := ["Arin", "Bel", "Cora", "Dain", "Elia", "Fen", "Garo", "Hessa", "Ilo", "Juno", "Kael", "Lira",
	"Mako", "Nessa", "Oren", "Pell", "Quill", "Rhea", "Soren", "Tamsin", "Ulric", "Vera", "Wren", "Yori", "Zeph",
	"Asha", "Brann", "Cyra", "Dorian", "Esme", "Isk", "Mira", "Nox", "Rook", "Sable", "Talia", "Vex"]
const LAST := ["Ashdown", "Brightwater", "Coldiron", "Dunmore", "Emberly", "Fairwind", "Greythorn", "Hollow",
	"Ironvale", "Larkspur", "Mossfeld", "Nightbloom", "Oakhart", "Quickwater", "Ravensong", "Stormcrest",
	"Thistle", "Underbough", "Vale", "Whitlock"]

var rd: RulesData
var rng := RandomNumberGenerator.new()
var role: Dictionary
var b: CharacterBuilder
var force := {}      # tests: {"sub": ancestryId, "clan": key, "classes": [ids]}


## A finished builder. race_id "" = random; name "" = random. extra = {"exp", "ip", "clim"} on top of
## the creation budgets (an established character).
static func make(rules: RulesData, role_key: String, seed_value: int, race_id := "", char_name := "", extra := {}) -> CharacterBuilder:
	var a := AutoBuilder.new()
	a.rd = rules
	a.rng.seed = seed_value
	a.role = ROLES.get(role_key, ROLES.fighter)
	a.force = extra
	if extra.has("classes"):
		a.role = a.role.duplicate()
		a.role.classes = extra.classes
	a.b = CharacterBuilder.new(rules)
	a.b.awards = {"exp": int(extra.get("exp", 0)), "ip": int(extra.get("ip", 0)), "clim": int(extra.get("clim", 0)), "items": {}}
	a._race(race_id if race_id != "" else RACES[a.rng.randi() % RACES.size()])
	a._stats()
	a._profs()
	a._breakthroughs(false)
	a._classes()
	a._profs()
	a._free_skills()
	a._breakthroughs(true)        # awarded EXP left over after classes
	a._late_subrace()
	a._gear()
	a.b.name = char_name if char_name != "" else a.random_name()
	return a.b


## The sheet the table and the save files use (Character dict + "complete").
static func sheet(b: CharacterBuilder) -> Dictionary:
	var d := b.build().to_dict()
	d["complete"] = b.is_complete()
	return d


## A random name nobody in `taken` has (two random heroes in one party never share a name).
static func name_not_in(taken: Array, seed_value: int) -> String:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	var nm := ""
	for i in 60:
		nm = "%s %s" % [FIRST[r.randi() % FIRST.size()], LAST[r.randi() % LAST.size()]]
		if not taken.has(nm):
			break
	return nm


func random_name() -> String:
	return "%s %s" % [FIRST[rng.randi() % FIRST.size()], LAST[rng.randi() % LAST.size()]]


func _pick(a: Array):
	return a[rng.randi() % a.size()] if not a.is_empty() else null


# ---------------------------------------------------------------- race and stats

func _race(id: String) -> void:
	b.set_race(id)
	if b.needs_subrace():
		var subs := b.subraces_for(str(b.race().get("name", "")))
		# the plain-sized sub-races first: a Huge pregen doesn't fit every map
		var medium := subs.filter(func(s): return not RegEx.create_from_string("Size:\\s*(L|H|Large|Huge)").search(CharacterBuilder.text_of(s, "description")))
		var s = _pick(medium if not medium.is_empty() else subs)
		if s:
			b.subrace_id = str(s.ancestryId)
		if force.has("sub"):
			b.subrace_id = str(force.sub)
		if b.has_true_ability("ryujin-s-mastery"):
			b.ryujin = str(_pick(CharacterBuilder.RYUJIN_ELEMENTS))
	if b.is_demon():
		var clans := CharacterBuilder.CLAN_KEYS.filter(func(k): return b.race().has(k) and k != "none")
		b.clan = str(_pick(clans)) if not clans.is_empty() else "none"
		if force.has("clan"):
			b.clan = str(force.clan)
	if b.is_human():
		b.race_main_choice = role.main[0]
		b.race_sub_choice = role.sub[0]
	var opts := b.race_skill_options()
	var fit := opts.filter(func(s): return role.skills.has(s))
	b.race_skill = str(fit[0] if not fit.is_empty() else (opts[0] if not opts.is_empty() else ""))


## A breakthrough bought later can call for a sub-race (Human-Chimera Hybrid: "Choose one Chimera
## Subrace"): pick one then, so the character is complete.
func _late_subrace() -> void:
	if not b.needs_subrace() or not b.subrace().is_empty():
		return
	var subs := b.subraces_for(str(b.race().get("name", ""))).filter(func(x): return str(x.primaryRace) != str(b.race().get("name", "")))
	var medium := subs.filter(func(x): return not RegEx.create_from_string("Size:\\s*(L|H|Large|Huge)").search(CharacterBuilder.text_of(x, "description")))
	var s = _pick(medium if not medium.is_empty() else subs)
	if s:
		b.subrace_id = str(s.ancestryId)


func _stats() -> void:
	var ma := RulesConst.MAIN_ARRAY.duplicate()
	ma.sort()
	ma.reverse()
	for i in role.main.size():
		b.main[role.main[i]] = ma[i]
	var sa := RulesConst.SUB_ARRAY.duplicate()
	sa.sort()
	sa.reverse()
	for i in role.sub.size():
		b.sub[role.sub[i]] = sa[i]


# ---------------------------------------------------------------- classes

func _class_ok(id: String) -> bool:
	var cd := b.class_data(id)
	if cd.is_empty() or str(cd.get("tier", "1")) != "1":
		return false
	var req := CharacterBuilder.text_of(cd, "requirements").strip_edges().trim_suffix(".").to_lower()
	if req in ["", "none", "-"] or b.is_free_class(id):
		return true
	return id == "acolyte" and b.is_human()       # "Divine's Chosen breakthrough or be human"


func _valid(keys: Array) -> bool:
	var errs := b.all_errors()
	for k in keys:
		if not errs[k].is_empty():
			return false
	return true


## Classes: the role's main class as far as the EXP goes, then the next ones (one IP each).
func _classes() -> void:
	var order: Array = role.classes.filter(func(id): return _class_ok(id))
	var free := b.free_classes().keys().filter(func(id): return _class_ok(id))
	for id in free:                      # a clan's free class (Maid, Medic) comes first: it costs no IP
		order.erase(id)
		order.push_front(id)
	for id in order:
		var e: Dictionary
		var step := 0
		for s in range(1, 9):
			var before := b.classes.duplicate(true)
			b.set_class_steps(id, s)
			e = b.class_entry(id)
			e.req_ok = true
			if s >= 1 and (e.get("key_skills", {}) as Dictionary).is_empty():
				var kg := b.key_skill_grant(b.class_data(id))
				if int(kg.points) > 0:
					e["key_skills"] = {}
					var pref: Array = role.skills.filter(func(x): return kg.allowed.has(x))
					for x in kg.allowed:
						if not pref.has(x):
							pref.append(x)
					_spread(e.key_skills, pref, int(kg.points), 5, false)
			if s >= 3 and e.skills.is_empty():
				_class_skills(id, e)
			if s >= 5 and str(e.heart) == "":
				e.heart = _best_stat(CharacterBuilder.stats_in(CharacterBuilder.text_of(b.class_data(id), "heart")))
			if s >= 7 and str(e.soul) == "":
				e.soul = _best_stat(CharacterBuilder.stats_in(CharacterBuilder.text_of(b.class_data(id), "soul")))
			if not _valid(["classes", "skills"]):
				b.classes = before
				break
			step = s
		if step == 0:
			b.set_class_steps(id, 0)


func _best_stat(opts: Array) -> String:
	for s in role.main + role.sub:
		if opts.has(s):
			return s
	return str(opts[0]) if not opts.is_empty() else ""


## The class's Skills step: its points into the role's skills it allows (5 per skill at most).
func _class_skills(id: String, e: Dictionary) -> void:
	var cd := b.class_data(id)
	var grant := CharacterBuilder.class_skill_grant(cd)
	if grant.has("discipline_points"):
		var opts := b.discipline_options(id)
		if not opts.is_empty():
			e.discipline = opts[0]
		return
	var cap: int = grant.points
	var allowed: Array = grant.allowed
	if cap <= 0:
		return
	var pref: Array = role.skills.filter(func(s): return allowed.has(s))
	for s in allowed:
		if not pref.has(s):
			pref.append(s)
	_spread(e.skills, pref, cap, 5, false)
	if not _valid(["skills"]):         # over the skill cap: spread thinner
		e.skills = {}
		_spread(e.skills, pref, cap, 2, false)


## Puts `points` into `into` over `skills`, at most `each` per skill per pass, never past the skill
## cap counting what the character already has there (race, class, breakthroughs).
func _spread(into: Dictionary, skills: Array, points: int, each: int, any_overflow := true) -> void:
	var ch := b.build()
	var cap := ch.skill_cap()
	var left := points
	while left > 0 and not skills.is_empty():
		var moved := false
		for s in skills:
			if left <= 0:
				break
			var room := cap - int(ch.skills.get(s, 0))
			var n := mini(mini(each, left), room)
			if n <= 0:
				continue
			into[s] = int(into.get(s, 0)) + n
			ch.skills[s] = int(ch.skills.get(s, 0)) + n
			left -= n
			moved = true
		if not moved:
			if not any_overflow:
				break
			# every preferred skill is full: any other skill with room
			for s in RulesConst.SKILLS:
				if left <= 0:
					break
				var room := cap - int(ch.skills.get(s, 0))
				var n := mini(mini(each, left), room)
				if n > 0 and not skills.has(s):
					into[s] = int(into.get(s, 0)) + n
					ch.skills[s] = int(ch.skills.get(s, 0)) + n
					left -= n
					moved = true
			break


# ---------------------------------------------------------------- proficiencies, skills

func _profs() -> void:
	if b.is_demon():
		b.demon_bonus = "weapon"
	for _pass in 2:                      # a pick can unlock another source's text
		for g in b.prof_grants():
			for i in g.picks.size():
				var p: Dictionary = g.picks[i]
				var opts: Array = p.options.duplicate()
				var pref: Array = role.groups.filter(func(x): return opts.has(x))
				for o in opts:
					if not pref.has(o):
						pref.append(o)
				b.set_prof_choice(g.key, i, pref.slice(0, int(p.count)))
	var info := b.language_info()
	var known: Array = info.known
	var extra := LANGS.filter(func(l): return not known.has(l))
	b.extra_languages = extra.slice(0, int(info.slots))


func _free_skills() -> void:
	b.free_skills = {}
	_spread(b.free_skills, role.skills, RulesConst.START_SKILL_POINTS, 5)
	if not _valid(["skills"]):
		b.free_skills = {}
		_spread(b.free_skills, role.skills, RulesConst.START_SKILL_POINTS, 2)


# ---------------------------------------------------------------- breakthroughs

## Breakthroughs with no rule trouble: requirement met, nothing the GM must rule on, and choices
## the builder can make (a stat or skill points). overspend: also with awarded EXP.
func _breakthroughs(overspend: bool) -> void:
	var all: Array = rd.get_list("breakthroughs").duplicate()
	all.sort_custom(func(x, y): return str(x.breakthroughId) < str(y.breakthroughId))
	for i in range(all.size() - 1, 0, -1):           # seeded shuffle
		var j := rng.randi() % (i + 1)
		var t = all[i]
		all[i] = all[j]
		all[j] = t
	for bt in all:
		var id := str(bt.breakthroughId)
		var cost := CharacterBuilder.leading_int(bt.get("cost", "0"))
		if cost <= 0 or b.breakthroughs.has(id):
			continue
		var nm := str(bt.get("name", "")).to_lower()
		if "curse" in nm or "slow starter" in nm:
			continue
		if not overspend and cost > b.breakthrough_exp_left():
			continue
		if b.requirement_status(id).status != "ok":
			continue
		var fx := b.bt_effects(id)
		if fx.has("language") or fx.has("class_exp"):
			continue
		b.add_breakthrough(id)
		var ch: Dictionary = b.bt_choice(b.breakthroughs.size() - 1)
		if fx.has("main"):
			ch.main = role.main[0]
		if fx.has("sub"):
			ch.sub = role.sub[0]
		if fx.has("skill_points"):
			ch.skills = {}
			_spread(ch.skills, role.skills, int(fx.skill_points), 1)
		_profs()                       # a breakthrough can grant a proficiency to pick
		if not _valid(["breakthroughs", "classes", "skills", "proficiencies"]):
			b.remove_breakthrough_at(b.breakthroughs.size() - 1)
			_profs()
		if not overspend and b.breakthrough_exp_left() <= 0:
			return
		if overspend and b.earned_exp_left() <= 0:
			return


# ---------------------------------------------------------------- gear

func _buy(id: String, n := 1) -> bool:
	if b.item(id).is_empty():
		return false
	b.items[id] = int(b.items.get(id, 0)) + n
	if not b.equipment_errors().is_empty():
		b.items[id] = int(b.items[id]) - n
		if int(b.items[id]) <= 0:
			b.items.erase(id)
		return false
	return true


func _gear() -> void:
	# a weapon the character is proficient with (the role's favourites first), else the first one
	var bought := false
	for id in role.weapons:
		var need := b.item_needs(id)
		if (need == "" or b.is_proficient(need)) and _buy(id):
			bought = true
			break
	if not bought:
		for id in role.weapons:
			if _buy(id):
				break
	for id in role.armor:
		var need := b.item_needs(id)
		if (need == "" or b.is_proficient(need)) and _buy(id):
			break
	_buy("adventurer-s-kit")
	if role == ROLES.healer:
		_buy("medical-kit")
	for i in 3:
		_buy("healing-potion")

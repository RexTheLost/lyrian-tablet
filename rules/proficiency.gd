class_name Proficiency
extends RefCounted
## Reads weapon/armour proficiency grants out of rules text.
##
## Rulebook: you must be proficient to use a weapon or armour. A weapon you aren't proficient with
## loses its group bonus and counts as improvised; armour or a shield you aren't proficient with
## gives 1 less Guard and 1 more Evasion penalty. Proficiency in a group covers both its One- and
## Two-Handed versions.
##
## parse(text) returns {"fixed": [names], "picks": [{"count", "options", "label"}], "notes": [..]}.
## Sentences it can't read go to notes, so the player can add the proficiency by hand (flagged
## for the GM).

const ARMOR := ["Light Armor", "Medium Armor", "Heavy Armor", "Shields", "Greatshields"]
const UNARMED := "Unarmed"
const ALL_MELEE := "All melee weapons"
const NUM := "(\\d+|one|a single|a|an|another|two|three)(?: other)?"
## Proficiency in specific gear (items), as the rules name it.
const GEAR := {"Artifice Chainsaw": ["artifice chainsaws?", "chainsaw artifices?"], "Cannon": ["cannons?"],
	"Aetherie Sensory Station": ["aetherie sensory stations?"], "Artificer's Multitool": ["artificer's multitools?"],
	"Alchemist's Alembic": ["alchemist's alembics?"]}
## Carpenter weapons (rulebook: bows, crossbows, staves, wands, slings, whips).
const CARPENTRY := ["Bow", "Crossbow", "Magic Staff", "Wand", "Sling", "Whip"]
## Sentences that mention proficiency without granting any.
const NOT_GRANTS := ["not proficient", "aren't proficient", "never proficient", "even if not",
	"does not count", "does not require proficiency", "doesn't automatically qualify",
	"only you have proficiency", "it is proficient"]

static var _groups := {}


## Weapon groups from the rulebook's "Weapon Groups" section:
## {"common_melee", "common_ranged", "specialized", "channeling", "artisan"} -> [names]
static func groups(rd: RulesData) -> Dictionary:
	if _groups.has(rd.version):
		return _groups[rd.version]
	var out := {"common_melee": [], "common_ranged": [], "specialized": [], "channeling": [],
		"artisan": []}
	var txt := rd.text("rulebook")
	var start := txt.find("\nWeapon Groups")
	var section := ""
	var item_re := RegEx.create_from_string("^- ([^(:]+?)\\s*(\\(|:)")
	for line in txt.substr(start).split("\n").slice(1):
		var l := line.strip_edges()
		if l == "Armor":
			break
		match l:
			"Melee Weapons":
				section = "common_melee"
			"Ranged Weapons":
				section = "common_ranged"
			"Specialized Weapons":
				section = "specialized"
			"Channeling Weapons":
				section = "channeling"
			"Artisan Weapons":
				section = "artisan"
		var m := item_re.search(l)
		if m and section != "":
			var n := m.get_string(1).strip_edges()
			if not out[section].has(n):
				out[section].append(n)
	_groups[rd.version] = out
	return out


static func common(rd: RulesData) -> Array:
	var g := groups(rd)
	return g.common_melee + g.common_ranged


static func specialized_all(rd: RulesData) -> Array:
	var g := groups(rd)
	return g.specialized + g.channeling + g.artisan


static func all_names(rd: RulesData) -> Array:
	return common(rd) + specialized_all(rd) + ARMOR + [UNARMED]


## Regex alternatives that mean this name in running text.
static func patterns(n: String) -> Array:
	var low := n.to_lower()
	match low:
		"magic staff":
			return ["magic staff", "staff", "staves"]
		"set of missiles":
			return ["sets? of missiles"]
		"light swords":
			return ["light swords?", "light blades?"]
		"shields":
			return ["(?<!great)shields?"]
		"greatshields":
			return ["greatshields?"]
		"unarmed":
			return ["unarmed attacks?", "unarmed"]
		"light armor", "medium armor", "heavy armor":
			return [low.replace("armor", "armou?r")]
	var stem := low
	if stem.ends_with("s") and not stem.ends_with("ss"):
		stem = stem.substr(0, stem.length() - 1)   # axes -> axe, polearms -> polearm
	stem = stem.replace("'", "['’]?")
	return [stem + "(?:e?s)?"]


static func _num(word: String) -> int:
	match word.strip_edges():
		"", "a", "an", "one", "a single", "another":
			return 1
		"two":
			return 2
		"three":
			return 3
	return maxi(1, int(word))


static func _normalize(s: String) -> String:
	var t := " " + s.to_lower().replace("’", "'") + " "
	t = t.replace("light, medium and heavy armor", "light armor, medium armor and heavy armor")
	t = t.replace("light and medium armor", "light armor and medium armor")
	t = t.replace("medium and heavy armor", "medium armor and heavy armor")
	t = t.replace("all light armor", "light armor")
	t = t.replace("normal shields", "shields")
	return t


## The item list calls it "Shield (Great)"; ability text says "greatshield".
static func is_greatshield(item_name: String) -> bool:
	var n := item_name.to_lower()
	return n.contains("greatshield") or n.begins_with("shield (great")


## Which proficiency name an item needs (by its name), or "" if none is needed / unknown.
static func needed_for_item(rd: RulesData, item: Dictionary) -> String:
	var name := str(item.get("name", "")).to_lower()
	var sub := str(item.get("subType", ""))
	if name.begins_with("armor ("):
		var kind := name.trim_prefix("armor (").trim_suffix(")")
		return "" if kind == "clothing" else kind.capitalize() + " Armor"
	if is_greatshield(name):
		return "Greatshields"
	if name == "shield" or name.begins_with("shield ("):
		return "Shields"
	if not "Weapon" in sub or "Attachment" in sub:
		return ""
	var base := name.split(" (")[0]
	for gear in GEAR:
		for p in GEAR[gear]:
			if RegEx.create_from_string("^%s$" % p.replace("'", "['’]?")).search(base):
				return gear
	# whole name, or a name ending in the group ("Shepherd's Sling" -> Sling)
	for n in common(rd) + specialized_all(rd):
		for p in patterns(n):
			if RegEx.create_from_string("^(?:.+ )?%s$" % p).search(base):
				return n
	return ""


static func parse(rd: RulesData, text: String) -> Dictionary:
	var out := {"fixed": [], "picks": [], "notes": []}
	var names := all_names(rd)
	for raw in RegEx.create_from_string("[^.\\n]+").search_all(text.replace("e.g.", "eg")):
		var sentence := raw.get_string().strip_edges()
		var s := _normalize(sentence)
		if s.begins_with(" alternatively") and not out.picks.is_empty() and not "proficien" in s:
			for n in names:
				for p in patterns(n):
					if RegEx.create_from_string("\\b%s\\b" % p).search(s) and not out.picks[-1].options.has(n):
						out.picks[-1].options.append(n)
			continue
		# Acolyte's Journey: "... a single common group of weapons. This group may include Channeling
		# Weapons, even though they aren't consider common weapons."
		if s.contains("may include channeling weapon") and not out.picks.is_empty():
			for n in groups(rd).channeling:
				if not out.picks[-1].options.has(n):
					out.picks[-1].options.append(n)
			continue
		if not "proficien" in s:
			continue
		if NOT_GRANTS.any(func(x): return s.contains(x)):
			continue
		if s.contains("every melee weapon"):
			out.fixed.append(ALL_MELEE)
			continue
		var found_any := false
		var t := s
		if t.contains("channeling weapon"):
			for n in groups(rd).channeling:
				if not out.fixed.has(n):
					out.fixed.append(n)
			t = t.replace("channeling weapon", " ")
			found_any = true
		var carp := RegEx.create_from_string("%s carpentry weapons?(?: of your choice)?(?: \\(including specialized ones\\))?( or artifice chainsaws?)?" % NUM).search(t)
		if carp:
			var opts := CARPENTRY.duplicate()
			if carp.get_string(2) != "":
				opts.append("Artifice Chainsaw")
			out.picks.append({"count": _num(carp.get_string(1)), "options": opts, "label": "carpentry weapon"})
			t = t.replace(carp.get_string(), " ")
			found_any = true
		for gear in GEAR:
			for p in GEAR[gear]:
				var gm := RegEx.create_from_string("\\b%s\\b" % p.replace("'", "['’]?")).search(t)
				if gm:
					if not out.fixed.has(gear):
						out.fixed.append(gear)
					t = t.replace(gm.get_string(), " ")
					found_any = true
		var generic := [
			["%s common or specialized weapons?(?: groups?)?" % NUM, common(rd) + specialized_all(rd), "common or specialized weapon group"],
			["%s common melee weapons?(?: groups?)?" % NUM, groups(rd).common_melee, "common melee weapon group"],
			["%s common ranged weapons?(?: groups?)?" % NUM, groups(rd).common_ranged, "common ranged weapon group"],
			["%s basic melee weapons?" % NUM, groups(rd).common_melee, "common melee weapon group"],
			["%s smithing (?:melee )?weapons?(?: of your choice)?" % NUM, groups(rd).common_melee, "smithing weapon (melee group)"],
			["%s basic weapons?(?: types?)?" % NUM, common(rd), "common weapon group"],
			["%s (?:speciality|specialty) weapons?(?: groups?)?" % NUM, specialized_all(rd), "specialized weapon group"],
			["%s (?:single )?common (?:weapons? )?groups?(?: of weapons)?(?: of your choice)?" % NUM, common(rd), "common weapon group"],
			["%s common weapons?(?: groups?)?" % NUM, common(rd), "common weapon group"],
			["another weapon of your choice", common(rd), "common weapon group"],
			["%s specialized weapons?(?: groups?)?" % NUM, specialized_all(rd), "specialized weapon group"],
			["%s weapon groups?" % NUM, common(rd), "common weapon group"],
			["(?<!light |medium |heavy )%s armou?r(?: category)?(?: of your choosing)?" % NUM, ARMOR.slice(0, 3), "armour category"],
		]
		# "N common and N specialized weapon(s)": two separate picks
		var both := RegEx.create_from_string("%s common and %s specialized weapons?(?: groups?)?" % [NUM, NUM]).search(t)
		if both:
			out.picks.append({"count": _num(both.get_string(1)), "options": common(rd), "label": "common weapon group"})
			out.picks.append({"count": _num(both.get_string(2)), "options": specialized_all(rd), "label": "specialized weapon group"})
			t = t.replace(both.get_string(), " ")
			found_any = true
		for g in generic:
			var re := RegEx.create_from_string(g[0])
			var m := re.search(t)
			while m:
				var opts: Array = g[1].duplicate()
				var shield_m := RegEx.create_from_string("or (in )?the shield\\b").search(t)
				if g[2] == "armour category" and shield_m:
					opts.append("Shields")
					t = t.substr(0, shield_m.get_start()) + " ".repeat(shield_m.get_end() - shield_m.get_start()) + t.substr(shield_m.get_end())
				var word := m.get_string(1) if m.get_group_count() >= 1 else ""
				out.picks.append({"count": _num(word), "options": opts, "label": g[2]})
				t = t.substr(0, m.get_start()) + " ".repeat(m.get_end() - m.get_start()) + t.substr(m.get_end())
				found_any = true
				m = re.search(t)
		# named groups, in text order
		var hits := []
		for n in names:
			for p in patterns(n):
				for m in RegEx.create_from_string("\\b%s\\b" % p).search_all(t):
					var overlap := false
					for h in hits:
						if m.get_start() < h.end and h.start < m.get_end():
							overlap = true
					# "use it as a Bludgeoning weapon": the tool counts as that weapon, no grant
					var lead := t.substr(maxi(0, m.get_start() - 12), mini(12, m.get_start()))
					if RegEx.create_from_string("as an? (light )?$").search(lead):
						overlap = true
					if not overlap:
						hits.append({"name": n, "start": m.get_start(), "end": m.get_end()})
		hits.sort_custom(func(a, b): return a.start < b.start)
		if s.begins_with(" alternatively") and not out.picks.is_empty():
			for h in hits:
				if not out.picks[-1].options.has(h.name):
					out.picks[-1].options.append(h.name)
			continue
		# group runs joined by "," / "and" / "or"; a run containing "or" is a choice
		var i := 0
		while i < hits.size():
			var run := [hits[i]]
			var has_or := false
			var j := i + 1
			while j < hits.size():
				var gap := t.substr(hits[j - 1].end, hits[j].start - hits[j - 1].end)
				if not RegEx.create_from_string("^\\s*(,|and|or|, and|, or|between)?\\s*$").search(gap):
					break
				if "or" in gap.split(" ") or gap.strip_edges().ends_with("or"):
					has_or = true
				run.append(hits[j])
				j += 1
			var before := t.substr(maxi(0, run[0].start - 20), mini(20, run[0].start))
			if before.contains("either") or before.contains("choice between"):
				has_or = has_or or run.size() > 1
			# "one of the following weapon groups: A, B, C and D" (Rogue): a choice, not all four
			var before40 := t.substr(maxi(0, run[0].start - 45), mini(45, run[0].start))
			if before40.contains("one of the following") or before40.contains("one of these"):
				has_or = has_or or run.size() > 1
			if has_or and run.size() > 1:
				out.picks.append({"count": 1, "options": run.map(func(h): return h.name), "label": "choice"})
			else:
				for h in run:
					if not out.fixed.has(h.name):
						out.fixed.append(h.name)
			found_any = true
			i = j
		if not found_any:
			out.notes.append(sentence)
	return out

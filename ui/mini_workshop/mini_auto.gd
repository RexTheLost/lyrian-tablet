class_name MiniAuto
extends RefCounted
## PRIVATE PROTOTYPE (not the author's code; Claude Opus, 2026-12-17). The automatic starting mini: a parts recipe
## made from the character (race and sub-race, the figure, the class it has most steps in) through ONE table,
## mini_auto.json beside this file (written by tools/make_mini_auto.py; no race or class is named in this code).
##   The same inputs and the same look number always give the same recipe. "Different look" is the next number.
##   The PERSON (body, skin, hair style and colour, eyes, ears, horns, tail, wings) comes only from the race, the
##   figure and the look number: choosing a class or gear changes the clothes, hat, worn items and their colours,
##   never the person. The character's name is never used.
##   What the character holds and wears (weapons, armour, a worn cloak) is not in the recipe: the table dresses a
##   parts mini in the sheet's gear (mini_equip.gd), and the creator's preview shows it the same way.

const TABLE := "res://ui/mini_workshop/mini_auto.json"
const NOTE_SLOTS := ["ears", "horns", "tail", "wings"]
const PERSON_AREAS := ["skin", "hair", "iris", "fur", "body2"]      # colours that belong to the person
const HEAD_SLOTS := ["headgear", "cloak"]                         # clothing that can sit on or over the head

static var _table := {}


static func table() -> Dictionary:
	if _table.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
		_table = j if j is Dictionary else {}
	return _table


## What the mini is made from, read off a character being made (CharacterBuilder). `figure` "f"/"m" ("" = let the
## look number choose), `look` = the look number.
static func inputs_of(b: CharacterBuilder, figure := "", look := 0) -> Dictionary:
	var ins := {"race": race_key(str(b.race_id), str(b.subrace_id)), "class": top_class(b), "figure": figure, "look": look}
	# (bug fix 2026-12-18) a breakthrough that changes the body (the Arachne's spider half), by the race's "breakthrough" table
	var forms: Dictionary = table().get("races", {}).get(str(ins.race), {}).get("breakthrough", {})
	var bts := b.breakthroughs.filter(func(id): return forms.has(str(id)))
	if not bts.is_empty():
		ins["breakthroughs"] = bts
	return ins


## The table's race entry key: the sub-race (ancestry) when it has one, else the main race.
static func race_key(race_id: String, subrace_id: String) -> String:
	var races: Dictionary = table().get("races", {})
	if subrace_id != "" and races.has(subrace_id):
		return subrace_id
	return race_id if races.has(race_id) else "human"


## The class the character has most steps in (the first of them on a tie); "" with no class.
static func top_class(b: CharacterBuilder) -> String:
	var best := ""
	var most := -1
	for c in b.classes:
		if int(c.get("steps", 0)) > most:
			most = int(c.get("steps", 0))
			best = str(c.get("id", ""))
	return best


## The look a class wears (by the table; a class the table does not list goes by its role, then the default).
static func look_of(class_id: String, rd: RulesData = null) -> String:
	var t := table()
	if class_id == "":
		return str(t.get("default_look", "plain"))
	var cl: Dictionary = t.get("classes", {})
	if cl.has(class_id):
		return str(cl[class_id])
	if rd:
		var role := str(rd.find("classes", "classId", class_id).get("role1", ""))
		if (t.get("role_looks", {}) as Dictionary).has(role):
			return str(t.role_looks[role])
	return str(t.get("default_look", "plain"))


## The figure the look number gives when the player has not chosen one (a race may have only one).
static func figure_of(inputs: Dictionary) -> String:
	var r: Dictionary = table().get("races", {}).get(str(inputs.get("race", "")), {})
	if str(r.get("only", "")) != "":
		return str(r.only)
	if str(inputs.get("figure", "")) in ["f", "m"]:
		return str(inputs.figure)
	return "f" if _person_rng(inputs, "figure").randi() % 2 == 0 else "m"


## -> {"recipe", "nearest": [what stands in for a missing part], "avoided": [outfits left out by the verdicts]}
static func recipe(pack: Dictionary, inputs: Dictionary, rd: RulesData = null) -> Dictionary:
	var t := table()
	var races: Dictionary = t.get("races", {})
	var rkey := str(inputs.get("race", ""))
	if not races.has(rkey):
		rkey = "human"
	var r: Dictionary = races.get(rkey, {})
	var fig := figure_of(inputs)
	var bodies: Dictionary = pack.get("bodies", {})
	var form := r              # (bug fix 2026-12-18) the body list of a body-changing breakthrough, else the race's own
	for bt in inputs.get("breakthroughs", []):
		if (r.get("breakthrough", {}) as Dictionary).has(str(bt)):
			form = r.breakthrough[str(bt)]
	var body := ""
	for b in form.get(fig, []) + (["std_f"] if fig == "f" else ["std_m"]):
		if bodies.has(str(b)):
			body = str(b)
			break
	if body == "" and not bodies.is_empty():
		body = str(bodies.keys()[0])
	var rng := _person_rng(inputs, "person")         # the person: race, figure and look number only
	var wear := _rng(inputs, "clothes")              # the clothes: these and the class
	var parts := {}
	var nearest := []
	if str(r.get("note", "")) != "":
		nearest.append(str(r.note))
	if form == r and str(r.get("note_" + fig, "")) != "":
		nearest.append(str(r["note_" + fig]))      # (a body still being worked on for this figure)
	# the race's own pieces: ears, horns, tail, wings
	for slot in NOTE_SLOTS:
		var opts: Array = r.get(slot, [])
		if opts.is_empty():
			continue
		var id := str(opts[rng.randi() % opts.size()])
		if MiniAssembler.fits(pack, pack.get("parts", {}).get(id, {}), body):
			parts[slot] = id
		else:
			nearest.append("%s: %s does not fit the %s body, left off" % [slot, id, body])
	# hair (the bodies with hair parts)
	var hairs: Array = (t.get("hair", {}) as Dictionary).get(fig, [])
	var fit_hair := hairs.filter(func(h): return MiniAssembler.fits(pack, pack.get("parts", {}).get(str(h), {}), body))
	if not fit_hair.is_empty():
		var h := str(fit_hair[rng.randi() % fit_hair.size()])
		parts[str(pack.parts[h].get("slot", "hair"))] = h
	# the outfit: the look's list, each also in its top-only cut; the verdicts' REJECT pairs are passed over
	var look_name := look_of(str(inputs.get("class", "")), rd)
	var look: Dictionary = t.get("looks", {}).get(look_name, t.get("looks", {}).get(str(t.get("default_look", "plain")), {}))
	var avoid: Array = t.get("avoid", [])
	var avoided := []
	var outfit := ""
	var first_fit := ""
	for o in look.get("outfit", []) + t.get("fallback_outfits", []):
		for id in ["outfit/" + str(o), "outfit/%s_upper" % str(o)]:
			if not MiniAssembler.fits(pack, pack.get("parts", {}).get(id, {}), body):
				continue
			if first_fit == "":
				first_fit = id
			if avoid.has("%s %s" % [body, str(o)]):
				if not avoided.has(str(o)):
					avoided.append(str(o))
				continue
			outfit = id
			break
		if outfit != "":
			break
	if outfit == "":
		outfit = first_fit           # every fitting outfit is on the avoid list: the look's first one stands
	if outfit != "":
		parts["outfit"] = outfit
	# the look's extras (a hat, a cloak, a quiver...), each on about half the look numbers
	for ex in look.get("extra", []):
		var slot := str(ex[0])
		var id := str(ex[1])
		if parts.has(slot):
			continue
		if wear.randf() < 0.5 and MiniAssembler.fits(pack, pack.get("parts", {}).get(id, {}), body):
			parts[slot] = id
			# an extra never takes a race's own ears, horns or wings off (a closed hat over cat ears): the extra goes
			var kept: Dictionary = MiniAssembler.resolve(pack, {"body": body, "parts": parts}, slot).parts
			for own in parts.keys():
				if own != slot and not kept.has(own):
					parts.erase(slot)
					break
			# nor hides them (a closed hat hides cat ears and horns without taking them off)
			var hides: Array = (pack.get("parts", {}).get(id, {}) as Dictionary).get("hides_areas", [])
			if parts.has(slot) and not hides.is_empty() and (parts.has("ears") or parts.has("horns")):
				parts.erase(slot)
			# no hat at all over a race's own ears or horns (an open band leaves the ears standing loose above
			# it), and none the table lists as sitting badly on this hair
			if parts.has(slot) and slot == "headgear" and (parts.has("ears") or parts.has("horns")):
				parts.erase(slot)
			if parts.has(slot) and slot == "headgear" and (t.get("hat_bad_hair", []) as Array).has("%s %s" % [id, _hair_of(parts)]):
				parts.erase(slot)
			if parts.has(slot) and slot == "headgear" and t.has("hats_allowed") and not (t.hats_allowed as Array).has(id):
				parts.erase(slot)          # a hat not yet fitted to the heads in the pack
	# colours: the look's colour set for cloth, leather and metal; skin, hair and eyes from the race
	var colours := {}
	var sets: Array = look.get("sets", [])
	if not sets.is_empty():
		var set_name := str(sets[wear.randi() % sets.size()])
		for s in MiniColours.SETS:
			if str(s[0]) == set_name:
				colours.merge(s[1], true)
	for area in PERSON_AREAS:
		colours.erase(area)                        # a colour set never paints the person
	for area in PERSON_AREAS:
		var pal: Array = r.get(area, [])
		if not pal.is_empty():
			colours[area] = str(pal[rng.randi() % pal.size()])
	var rec := {"v": 1, "pack": int(pack.get("pack_version", 0)), "body": body, "parts": parts, "colours": colours, "paint": "defaults"}
	rec = MiniAssembler.resolve(pack, rec)
	rec.parts = (rec.parts as Dictionary).duplicate()
	# the person never loses a part to the clothes: if resolving took one away, the hat or cloak goes instead
	for own in parts:
		if not (rec.parts as Dictionary).has(own) and not HEAD_SLOTS.has(own) and own != "outfit":
			for hs in HEAD_SLOTS:
				parts.erase(hs)
			rec.parts = parts.duplicate()
			rec = MiniAssembler.resolve(pack, rec)
			rec.parts = (rec.parts as Dictionary).duplicate()
			break
	return {"recipe": rec, "race": rkey, "look": look_name, "figure": fig, "nearest": nearest, "avoided": avoided}


## The same inputs give the same numbers; a new look number gives new ones.
## A recipe as it reads back from a saved .json (numbers come back as floats): for comparing.
static func norm(d: Dictionary) -> String:
	return JSON.stringify(JSON.parse_string(JSON.stringify(d)))


## The hair part in a recipe's parts ("" for none).
static func _hair_of(parts: Dictionary) -> String:
	for sl in ["hair", "head"]:
		if parts.has(sl):
			return str(parts[sl])
	return ""


## The person's numbers: the race, the figure as asked ("" = the look number chooses) and the look number only.
static func _person_rng(inputs: Dictionary, what: String) -> RandomNumberGenerator:
	var g := RandomNumberGenerator.new()
	g.seed = hash([str(inputs.get("race", "")), str(inputs.get("figure", "")), int(inputs.get("look", 0)), what])
	return g


## The clothes' numbers: these and the class.
static func _rng(inputs: Dictionary, what: String) -> RandomNumberGenerator:
	var g := RandomNumberGenerator.new()
	g.seed = hash([str(inputs.get("race", "")), str(inputs.get("class", "")), str(inputs.get("figure", "")), int(inputs.get("look", 0)), what])
	return g

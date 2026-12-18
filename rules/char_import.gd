class_name CharImport
extends RefCounted
## Brings characters in from files, for the creator's "Open / import" button:
## - Lyrian Tablet character files (.json) and our own sheet PDFs (the .json rides inside).
## - The official builder's character trading format (.aschar.json:
##   {format: "angelssword-character", version: 1, character: {...}}, or a bare official model).
## - VerboseBard's Lyrian Chronicles builder: its "Character JSON" export and its PDFs (the
##   builder state is hidden in the PDF's form fields; PdfReader.vb_state).
## Other builders' characters are turned into a CharacterBuilder (the creator's choices), so
## the creator re-checks everything; what couldn't be carried over is listed in `notes`.
##
## read(path, rd) -> {ok, kind, sheet (our file data) | builder (CharacterBuilder), notes, error}

const KIND_OURS := "Lyrian Tablet character"
const KIND_OURS_PDF := "Lyrian Tablet sheet PDF"
const KIND_ASCHAR := "official builder character (.aschar)"
const KIND_VB := "Lyrian Chronicles builder character"
const KIND_VB_PDF := "Lyrian Chronicles builder PDF"

const MAIN_KEYS := ["power", "focus", "agility", "toughness"]
const SUB_KEYS := ["fitness", "cunning", "reason", "awareness", "presence"]
## VerboseBard's builder: skill rows SkillPoint1..N follow this order (its SKILL_DEFINITIONS).
const VB_SKILLS := ["Athletics", "Riding", "Deception", "Roguecraft", "Stealth", "Artifice", "Appraise",
	"Common Knowledge", "Flight", "History", "Linguistics", "Magic", "Medicine", "Religion",
	"Animal Husbandry", "Insight", "Perception", "Survival", "Art", "Intimidation", "Negotiation",
	"Alchemy", "Armorsmithing", "Art Magic", "Blacksmith", "Carpentry", "Culinary", "Expert Knowledge",
	"Farming", "Foraging", "Magic Perception", "Mining", "Artificer", "Herbalism", "Fishing", "Hunting",
	"Logging"]


static func read(path: String, rd: RulesData) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _fail("That file doesn't exist.")
	if path.to_lower().ends_with(".pdf"):
		return read_pdf(PdfReader.open(path), rd)
	var text := FileAccess.get_file_as_string(path)
	var d = JSON.parse_string(text)
	if not d is Dictionary:
		var r := PdfReader.open(path)        # a PDF saved without the .pdf ending
		if r.is_pdf():
			return read_pdf(r, rd)
		return _fail("That file isn't a character: it isn't JSON or a PDF.")
	return read_dict(d, rd)


static func read_pdf(r: PdfReader, rd: RulesData) -> Dictionary:
	if not r.is_pdf():
		return _fail("That file isn't a PDF.")
	var ours := r.lyrian_sheet()
	if ours.has("creation"):
		return {"ok": true, "kind": KIND_OURS_PDF, "sheet": ours, "notes": []}
	var st := r.vb_state()
	if not st.is_empty():
		var res := from_vb_state(st, rd)
		res.kind = KIND_VB_PDF
		return res
	return _fail("This PDF has no character data inside. Sheets printed by Lyrian Tablet 0.29 or later, and PDFs exported by the Lyrian Chronicles builder, can be imported.")


static func read_dict(d: Dictionary, rd: RulesData) -> Dictionary:
	if d.has("creation") and d.creation is Dictionary:
		return {"ok": true, "kind": KIND_OURS, "sheet": d, "notes": []}
	if str(d.get("format", "")) == "angelssword-character" and d.get("character") is Dictionary:
		return from_aschar(d.character, rd)
	if d.get("builder") is Dictionary and d.has("fields"):
		var res := from_vb_state(d, rd)
		res.kind = KIND_VB
		return res
	if d.get("race") is Dictionary and d.get("mainStats") is Dictionary:
		return from_aschar(d, rd)     # a bare official character model
	return _fail("That JSON isn't a character from Lyrian Tablet, the official builder or the Lyrian Chronicles builder.")


static func _fail(why: String) -> Dictionary:
	return {"ok": false, "error": why, "notes": []}


# ---------------------------------------------------------------- matching ids

## The record in `collection` whose id field, Mongo id, index id or name matches `id` / `nm`.
static func match(rd: RulesData, collection: String, id_field: String, id: String, nm := "") -> Dictionary:
	id = id.strip_edges()
	nm = nm.strip_edges()
	if id != "":
		for f in [id_field, "id", "indexId", "trueAbilityId"]:
			var hit := rd.find(collection, f, id)
			if not hit.is_empty():
				return hit
	var want := _key(nm if nm != "" else id)
	if want == "":
		return {}
	for e in rd.get_list(collection):
		if _key(str(e.get("name", ""))) == want or _key(str(e.get(id_field, ""))) == want:
			return e
	return {}


static func _key(t: String) -> String:
	var out := ""
	for ch in t.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out


static func _int(v, fallback := 0) -> int:
	if v is int or v is float:
		return int(v)
	var s := str(v).strip_edges()
	if s.is_valid_float():
		return int(float(s))
	var m := RegEx.create_from_string("-?\\d+").search(s)
	return int(m.get_string()) if m else fallback


# ---------------------------------------------------------------- the official model (.aschar)

## {name, race {primaryRaceId, primaryRaceName, ancestryId, ancestryName, demonHouseName,
##  elementalMastery}, raceBonuses {mainStat, subStat}, mainStats, subStats, classes [{classId,
##  name, levels}], breakthroughs [{breakthroughId, name, choice}], skills {name: {points,
##  expertise [{name, points, racial}]}}, equipment [{itemId, name, qty}], resources {clim}}
static func from_aschar(c: Dictionary, rd: RulesData) -> Dictionary:
	var notes: Array = []
	var b := CharacterBuilder.new(rd)
	b.name = str(c.get("name", "")).strip_edges()
	var race: Dictionary = c.get("race", {}) if c.get("race") is Dictionary else {}
	_set_race(b, rd, str(race.get("primaryRaceId", "")), str(race.get("primaryRaceName", "")),
		str(race.get("ancestryId", "")), str(race.get("ancestryName", "")), str(race.get("demonHouseName", "")), notes)
	var el := str(race.get("elementalMastery", "")).strip_edges().to_lower()
	if el != "":
		b.ryujin = el
	var rb: Dictionary = c.get("raceBonuses", {}) if c.get("raceBonuses") is Dictionary else {}
	if b.is_human():
		b.race_main_choice = str(rb.get("mainStat", "")).to_lower() if rb.get("mainStat") != null else ""
		b.race_sub_choice = str(rb.get("subStat", "")).to_lower() if rb.get("subStat") != null else ""
	_set_stats(b, c.get("mainStats", {}), c.get("subStats", {}))
	var classes: Array = c.get("classes", []) if c.get("classes") is Array else []
	for cl in classes:
		var e := _add_class(b, rd, str(cl.get("classId", "")), str(cl.get("name", "")), _int(cl.get("levels", 1), 1), notes)
		if not e.is_empty() and ((int(e.steps) >= 5 and str(e.heart) == "") or (int(e.steps) >= 7 and str(e.soul) == "")):
			notes.append("%s: pick its Heart / Soul stat on the Classes step." % b.class_data(e.id).name)
	var bts: Array = c.get("breakthroughs", []) if c.get("breakthroughs") is Array else []
	for bt in bts:
		var bid := str(bt.get("breakthroughId", "")).split("::")[0]
		_add_breakthrough(b, rd, bid, str(bt.get("name", "")), str(bt.get("choice", "")), notes)
	var sk: Dictionary = c.get("skills", {}) if c.get("skills") is Dictionary else {}
	var pts := {}
	var exps := {}
	for s in sk:
		var e = sk[s]
		if e is Dictionary:
			pts[str(s)] = _int(e.get("points", 0))
			for x in (e.get("expertise", []) if e.get("expertise") is Array else []):
				if x is Dictionary and not bool(x.get("racial", false)) and _int(x.get("points", 0)) > 0:
					exps["%s: %s" % [s, x.get("name", "")]] = {"skill": str(s), "points": _int(x.get("points", 0))}
	_set_skills(b, pts, exps, true, notes)
	var eq: Array = c.get("equipment", []) if c.get("equipment") is Array else []
	for it in eq:
		_add_item(b, rd, str(it.get("itemId", "")), str(it.get("baseName", it.get("name", ""))), _int(it.get("qty", 1), 1), notes)
		if it.get("mods") is Array and not (it.mods as Array).is_empty():
			notes.append("%s had mods (%s): add them in a craft or ask the GM." % [it.get("name", "An item"), ", ".join(it.mods)])
	var res: Dictionary = c.get("resources", {}) if c.get("resources") is Dictionary else {}
	_awards_from(b, res, notes)
	if c.get("portraitData"):
		notes.append("The portrait picture wasn't brought over: pick a mini on the Review step.")
	return _done(b, KIND_ASCHAR, notes)


# ---------------------------------------------------------------- VerboseBard's builder

## His builder's saved state: fields {Name, Power.., SkillPointN}, builder {selectedRaceId,
## selectedAncestryId, selectedClassIds, classAbilityProgress, selectedBreakthroughIds,
## selectedItemIds, itemQuantities, skillExpertiseEntries}, play {inventoryItems}.
static func from_vb_state(st: Dictionary, rd: RulesData) -> Dictionary:
	var notes: Array = []
	var b := CharacterBuilder.new(rd)
	var f: Dictionary = st.get("fields", {}) if st.get("fields") is Dictionary else {}
	var bl: Dictionary = st.get("builder", {}) if st.get("builder") is Dictionary else {}
	var cs: Dictionary = bl.get("choiceSelections", {}) if bl.get("choiceSelections") is Dictionary else {}
	b.name = str(f.get("Name", f.get("CharacterName", ""))).strip_edges()
	# Demon houses are its "sub-races": demon-clan-wi -> clan wi
	var anc := str(bl.get("selectedAncestryId", ""))
	var house := ""
	if anc.begins_with("demon-clan-"):
		house = anc.trim_prefix("demon-clan-")
		anc = ""
	_set_race(b, rd, str(bl.get("selectedRaceId", "")), str(f.get("Primary Race", "")),
		anc, str(f.get("Sub Race", "")) if anc != "" else "", house, notes)
	var main := {}
	var sub := {}
	for k in MAIN_KEYS:
		main[k] = f.get(k.capitalize(), 0)
	for k in SUB_KEYS:
		sub[k] = f.get(k.capitalize(), 0)
	_set_stats(b, main, sub)
	if bool(bl.get("importedFinalStats", false)):
		notes.append("Its stats were typed in as final numbers: check the Stats step (racial bonuses may be counted twice).")
	# race choices
	var rn := str(bl.get("selectedRaceId", ""))
	if b.is_human():
		b.race_main_choice = str(cs.get("race-human-main-stat", "")).to_lower()
		b.race_sub_choice = str(cs.get("race-human-secondary-stat", "")).to_lower()
	var lang := str(cs.get("race-%s-language" % rn, "")).strip_edges()
	if lang != "":
		b.extra_languages.append(lang)
	if b.is_demon():
		var mode := str(cs.get("race-demon-bonus-mode", ""))
		if mode in ["skill", "weapon"]:
			b.demon_bonus = mode
		if mode == "weapon":
			notes.append("Demon bonus weapon proficiency: pick it again on the Proficiencies step.")
	if str(cs.get("race-%s-weapon-group" % rn, "")) != "":
		notes.append("%s weapon proficiency (%s): pick it again on the Proficiencies step." % [rn.capitalize(), cs["race-%s-weapon-group" % rn]])
	# classes: progress = steps bought (key ability = 1 ... ultimate = 8); 0 = only planned
	var prog: Dictionary = bl.get("classAbilityProgress", {}) if bl.get("classAbilityProgress") is Dictionary else {}
	var free_class := b.free_class_id()
	var prof_note := false
	for cid in (bl.get("selectedClassIds", []) if bl.get("selectedClassIds") is Array else []):
		var steps := _int(prog.get(str(cid), 1), 1)
		if steps <= 0:
			if str(cid) == free_class:
				steps = 1
			else:
				var pc := match(rd, "classes", "classId", str(cid))
				notes.append("%s was only planned there (nothing bought), so it wasn't added." % pc.get("name", cid))
				continue
		var e := _add_class(b, rd, str(cid), "", steps, notes)
		if e.is_empty():
			continue
		for k in ["heart", "soul"]:
			var st_pick := str(cs.get("class-%s-%s-stat" % [cid, k], "")).to_lower()
			if st_pick != "" and int(e.steps) >= (5 if k == "heart" else 7):
				e[k] = st_pick
		for key in cs:
			if str(key).begins_with("class-%s-" % cid) and "proficiency" in str(key) and str(cs[key]) != "":
				prof_note = true
	if prof_note:
		notes.append("Class weapon proficiency picks: choose them again on the Proficiencies step.")
	# breakthroughs, with their choices (the Nth copy of one uses the suffix -N)
	var seen := {}
	for bid in (bl.get("selectedBreakthroughIds", []) if bl.get("selectedBreakthroughIds") is Array else []):
		var id := str(bid).split("::")[0]
		var nth := int(seen.get(id, 0)) + 1
		seen[id] = nth
		var before := b.breakthroughs.size()
		_add_breakthrough(b, rd, id, "", "", notes)
		if b.breakthroughs.size() > before:
			_vb_bt_choice(b, before, id, nth, cs, notes)
	# skills: the free points (SkillPointN), racial pools and class pools (fields "...:<pool>:<row>")
	var pts := {}
	for i in VB_SKILLS.size():
		var v := _int(f.get("SkillPoint%d" % (i + 1), 0))
		if v > 0:
			pts[VB_SKILLS[i]] = v
	for key in f:
		var parts := str(key).split(":")
		if parts.size() != 3 or _int(f[key]) <= 0:
			continue
		var row := int(parts[2]) - 1
		if row < 0 or row >= VB_SKILLS.size():
			continue
		var skill: String = VB_SKILLS[row]
		var v := _int(f[key])
		var pool := parts[1]
		if parts[0] == "RacialSkillPoint":
			if pool == "race-demon-clan-skill" or (pool == "race-demon-skill" and b.demon_bonus == "skill" and b.race_skill != ""):
				b.demon_bonus_skill = skill
			else:
				b.race_skill = skill
		elif parts[0] == "ClassSkillPoint":
			var m := RegEx.create_from_string("^class-(.+?)-(key-)?skill-pool-\\d+$").search(pool)
			if m == null:
				continue
			var e := b.class_entry(m.get_string(1))
			if e.is_empty():
				continue
			var field := "key_skills" if m.get_string(2) != "" else "skills"
			if not e.has(field) or not e[field] is Dictionary:
				e[field] = {}
			e[field][skill] = int(e[field].get(skill, 0)) + v
	var exps := {}
	for e in (bl.get("skillExpertiseEntries", []) if bl.get("skillExpertiseEntries") is Array else []):
		if e is Dictionary:
			var sk := str(e.get("skill", e.get("skillName", "")))
			var nm := str(e.get("name", e.get("expertise", e.get("specialty", ""))))
			var p := _int(e.get("points", e.get("value", 0)))
			if sk != "" and nm != "" and p > 0:
				exps["%s: %s" % [sk, nm]] = {"skill": sk, "points": p}
	_set_skills(b, pts, exps, false, notes)
	# a key ability's fixed points ("+5 Roguecraft") are given by the creator itself: not twice
	for e in b.classes:
		var fixed: Dictionary = b.key_skill_grant(b.class_data(e.id)).get("fixed", {})
		var ks: Dictionary = e.get("key_skills", {})
		for sk in fixed:
			if ks.has(sk):
				ks[sk] = int(ks[sk]) - int(fixed[sk])
				if int(ks[sk]) <= 0:
					ks.erase(sk)
	_trim_to_cap(b, notes)
	# items: the play inventory when it has them (quantities, custom items), else the builder cart
	var inv: Array = []
	var play: Dictionary = st.get("play", {}) if st.get("play") is Dictionary else {}
	if play.get("inventoryItems") is Array:
		inv = play.inventoryItems
	if not inv.is_empty():
		for it in inv:
			if it is Dictionary:
				_add_item(b, rd, str(it.get("itemId", it.get("id", ""))), str(it.get("name", "")), _int(it.get("quantity", 1), 1), notes)
	else:
		var q: Dictionary = bl.get("itemQuantities", {}) if bl.get("itemQuantities") is Dictionary else {}
		for iid in (bl.get("selectedItemIds", []) if bl.get("selectedItemIds") is Array else []):
			_add_item(b, rd, str(iid), "", maxi(1, _int(q.get(str(iid), 1), 1)), notes)
	var pn := str(play.get("playerNotes", "")).strip_edges()
	if pn != "":
		b.notes = pn
	if str(bl.get("startMode", "")) == "mirane":
		notes.append("It was made as a Mirane Expedition start: Lyrian Tablet uses the standard start budgets.")
	if str(bl.get("portraitDataUrl", "")) != "":
		notes.append("The portrait picture wasn't brought over: pick a mini on the Review step.")
	return _done(b, KIND_VB, notes)


# ---------------------------------------------------------------- shared steps

static func _set_race(b: CharacterBuilder, rd: RulesData, rid: String, rname: String, aid: String, aname: String, house: String, notes: Array) -> void:
	var r := match(rd, "primary_races", "primaryRaceId", rid, rname)
	var a := {}
	if aid != "" or aname != "":
		a = match(rd, "ancestries", "ancestryId", aid, aname)
	if r.is_empty() and not a.is_empty():
		r = match(rd, "primary_races", "primaryRaceId", "", str(a.get("primaryRace", "")))
	if r.is_empty():
		if rid != "" or rname != "":
			notes.append("Race “%s” isn't in rules %s: pick it on the Race step." % [rname if rname != "" else rid, rd.version])
		return
	b.set_race(str(r.primaryRaceId))
	if not a.is_empty():
		b.subrace_id = str(a.ancestryId)
	elif aid != "" or aname != "":
		notes.append("Sub-race “%s” isn't in rules %s: pick it on the Race step." % [aname if aname != "" else aid, rd.version])
	if house != "" and b.is_demon():
		var want := _key(house)
		for k in CharacterBuilder.CLAN_KEYS:
			var e = b.race().get(k)
			if e is Dictionary and (_key(k) == want or _key(str(e.get("text", "")).split(" - ")[0]) == want):
				b.clan = k
				break
		if b.clan == "":
			notes.append("Demon house “%s”: pick it on the Race step." % house)


static func _set_stats(b: CharacterBuilder, main, sub) -> void:
	if main is Dictionary:
		for k in MAIN_KEYS:
			b.main[k] = _int(main.get(k, main.get(k.capitalize(), 0)))
	if sub is Dictionary:
		for k in SUB_KEYS:
			b.sub[k] = _int(sub.get(k, sub.get(k.capitalize(), 0)))


static func _add_class(b: CharacterBuilder, rd: RulesData, cid: String, nm: String, steps: int, notes: Array) -> Dictionary:
	var cd := match(rd, "classes", "classId", cid, nm)
	if cd.is_empty():
		notes.append("Class “%s” isn't in rules %s and was left out." % [nm if nm != "" else cid, rd.version])
		return {}
	b.set_class_steps(str(cd.classId), clampi(steps, 1, 8))
	var e := b.class_entry(str(cd.classId))
	e.req_ok = true     # it was allowed where it was made; the creator still shows unmet requirements
	# a Heart / Soul with only one stat to pick ("You gain +1 to Cunning") is set straight away
	for k in ["heart", "soul"]:
		if int(e.steps) >= (5 if k == "heart" else 7) and str(e.get(k, "")) == "":
			var opts := CharacterBuilder.stats_in(CharacterBuilder.text_of(cd, k))
			if opts.size() == 1:
				e[k] = opts[0]
	return e


## Choices for the breakthrough at index i (VerboseBard's builder keys: breakthrough-<id>-<slot>[-N]).
static func _vb_bt_choice(b: CharacterBuilder, i: int, id: String, nth: int, cs: Dictionary, notes: Array) -> void:
	var suf := "" if nth == 1 else "-%d" % nth
	var get_c := func(slot: String) -> String: return str(cs.get("breakthrough-%s-%s%s" % [id, slot, suf], "")).strip_edges()
	var fx := b.bt_effects(id)
	var ch: Dictionary = b.bt_choice(i)
	if fx.has("main") and get_c.call("main-stat") != "":
		ch["main"] = get_c.call("main-stat").to_lower()
	if fx.has("main") and get_c.call("primary-stat") != "":
		ch["main"] = get_c.call("primary-stat").to_lower()
	if fx.has("sub") and get_c.call("secondary-stat") != "":
		ch["sub"] = get_c.call("secondary-stat").to_lower()
	if fx.has("skill_points"):
		var mode: String = get_c.call("skill-mode")
		var pts := int(fx.skill_points)
		if mode == "skill" and get_c.call("skill-target") != "":
			ch["skills"] = {get_c.call("skill-target"): pts}
		elif mode == "expertise" and get_c.call("expertise-target") != "":
			var sk: String = get_c.call("expertise-target")
			var sp: String = get_c.call("expertise-specialty")
			ch["expertises"] = {"%s: %s" % [sk, sp]: {"skill": sk, "points": maxi(1, pts / 2)}}
		elif mode != "":
			notes.append("%s: set its skill points again on the Breakthroughs step." % b.breakthrough(id).get("name", id))
	if fx.has("language") and get_c.call("languages") != "":
		ch["language"] = get_c.call("languages")
	if id == "elemental-affinity" and get_c.call("elements") != "":
		ch["element"] = get_c.call("elements").split(",")[mini(nth - 1, get_c.call("elements").split(",").size() - 1)].strip_edges().capitalize()


static func _add_breakthrough(b: CharacterBuilder, rd: RulesData, bid: String, nm: String, choice: String, notes: Array) -> void:
	var bt := match(rd, "breakthroughs", "breakthroughId", bid, nm)
	if bt.is_empty():
		notes.append("Breakthrough “%s” isn't in rules %s and was left out." % [nm if nm != "" else bid, rd.version])
		return
	b.add_breakthrough(str(bt.breakthroughId))
	if choice != "" and not _aschar_bt_choice(b, b.breakthroughs.size() - 1, str(bt.breakthroughId), choice):
		notes.append("%s: its choice was “%s”; set it again on the Breakthroughs step." % [bt.name, choice])


## The official model's breakthrough "choice" text: a stat, a skill, "Skill expertise: Name",
## an element or a language. True when it was applied.
static func _aschar_bt_choice(b: CharacterBuilder, i: int, id: String, choice: String) -> bool:
	var fx := b.bt_effects(id)
	var ch: Dictionary = b.bt_choice(i)
	var c := choice.strip_edges()
	var low := c.to_lower()
	if fx.has("main") and MAIN_KEYS.has(low):
		ch["main"] = low
		return true
	if fx.has("sub") and SUB_KEYS.has(low):
		ch["sub"] = low
		return true
	if fx.has("skill_points"):
		var m := RegEx.create_from_string("^(.+?) expertise(?::\\s*(.+))?$").search(c)
		if m:
			ch["expertises"] = {"%s: %s" % [m.get_string(1), m.get_string(2)]: {"skill": m.get_string(1), "points": maxi(1, int(fx.skill_points) / 2)}}
			return true
		if RulesConst.SKILLS.has(c):
			ch["skills"] = {c: int(fx.skill_points)}
			return true
	if id == "elemental-affinity":
		ch["element"] = c.capitalize()
		return true
	if fx.has("language"):
		ch["language"] = c
		return true
	return false


## pts: points per skill. total = they include racial / class points (the official model), so the
## racial +5 is taken off (it comes back from the race step).
static func _set_skills(b: CharacterBuilder, pts: Dictionary, exps: Dictionary, total: bool, notes: Array) -> void:
	var race_opts := b.race_skill_options()
	if total and race_opts.size() >= 1:
		var best := ""
		for s in race_opts:
			if int(pts.get(s, 0)) >= 5 and (best == "" or int(pts[s]) > int(pts[best])):
				best = s
		if best != "":
			b.race_skill = best
			pts[best] = int(pts[best]) - 5
	for s in pts:
		if int(pts[s]) > 0:
			b.free_skills[str(s)] = int(pts[s])
	for k in exps:
		b.free_expertises[k] = exps[k]
	if total and not pts.is_empty():
		notes.append("Skill points came over as totals: on the Skills step, move any that came from classes or breakthroughs.")


## That builder shows a skill's points capped at the cap (the rest is lost there): take the extra
## off the free points so the totals match what the player saw.
static func _trim_to_cap(b: CharacterBuilder, notes: Array) -> void:
	var c := b.build()
	var cap := c.skill_cap()
	for s in c.skills:
		var over := int(c.skills[s]) - cap
		if over <= 0:
			continue
		var take := mini(over, int(b.free_skills.get(s, 0)))
		if take > 0:
			b.free_skills[s] = int(b.free_skills[s]) - take
			if int(b.free_skills[s]) <= 0:
				b.free_skills.erase(s)
		notes.append("%s had %d point%s over the cap of %d; %s" % [s, over, "" if over == 1 else "s", cap,
			"the extra free point%s were taken off (spend them elsewhere on the Skills step)." % ("" if take == 1 else "s") if take == over else "move the rest on the Skills step."])


static func _add_item(b: CharacterBuilder, rd: RulesData, iid: String, nm: String, qty: int, notes: Array) -> void:
	var it := match(rd, "items", "itemId", iid, nm)
	if it.is_empty():
		if nm != "" or iid != "":
			notes.append("Item “%s” isn't in rules %s (a custom item?) and was left out." % [nm if nm != "" else iid, rd.version])
		return
	var id := str(it.itemId)
	b.items[id] = int(b.items.get(id, 0)) + maxi(1, qty)


static func _awards_from(b: CharacterBuilder, res: Dictionary, notes: Array) -> void:
	# unspent Clim beyond the creation budget is kept as awarded Clim (Established characters)
	var clim := _int(res.get("clim", 0))
	var left := b.clim_left()
	if clim > left:
		b.awards.clim = clim - left


static func _done(b: CharacterBuilder, kind: String, notes: Array) -> Dictionary:
	if b.name == "":
		notes.append("It had no name: type one on the Review step.")
	var errs := b.all_errors()
	var n := 0
	for k in errs:
		n += (errs[k] as Array).size()
	if n > 0:
		notes.append("The creator lists %d thing%s to fix before it's complete." % [n, "" if n == 1 else "s"])
	return {"ok": true, "kind": kind, "builder": b, "notes": notes}

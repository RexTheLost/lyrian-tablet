extends SceneTree
## PRIVATE BUILD 2026-12-17 (builder pieces, piece 1; Claude Opus). The automatic starting mini:
##   every race and sub-race x every class x both figures gives a legal, dressed figure from the live pack;
##   the same character gives the same mini; "Different look" gives another; REJECT pairs from the verdicts are
##   passed over when another outfit fits; and in the creator: new characters get it, saving makes it the
##   character's mini, it follows race and class until the player edits or chooses one, which is never replaced;
##   the author's stock "Automatic (matches the race)" stays a choice and old characters keep it.
##   godot --headless --path <copy> --script res://tests/regress_mini_auto.gd -- <pack>
## Lines "NEAREST:" list where the table uses the nearest part (for the report). Minis go to this copy's saves/minis.

var passed := 0
var failed := 0
var pack := {}
var dir := ""
var rd: RulesData
var host: Control
const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0] if args.size() > 0 and not args[0].begins_with("--") else OS.get_environment("LYRIAN_MINI_PACK").replace("\\", "/")
	pack = MiniAssembler.load_pack(dir)
	MiniWorkshop.default_pack = dir
	rd = RulesData.open()
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads (%s)" % dir)
	if pack.is_empty():
		_end()
		return
	host = Control.new()
	host.theme = UiTheme.parchment(18)
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	test_table_covers_the_rules()
	test_every_race_and_class()
	test_same_and_different_looks()
	test_spiderfolk_bodies()
	test_person_stays()
	test_avoid_list()
	test_bakes()
	await test_creator_flow()
	await test_edit_this_mini()
	await test_old_characters_and_stock()
	_end()


func _end() -> void:
	print("MINI AUTO: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## The races the creator offers: each main race alone, and with each of its sub-races (homebrew too).
func race_pairs() -> Array:
	var out := []
	for r in rd.get_list("primary_races"):
		out.append([str(r.primaryRaceId), ""])
		for a in rd.get_list("ancestries"):
			if str(a.get("primaryRace", "")) == str(r.name):
				out.append([str(r.primaryRaceId), str(a.ancestryId)])
	return out


func test_table_covers_the_rules() -> void:
	var t := MiniAuto.table()
	check(not t.is_empty(), "mini_auto.json reads")
	for r in rd.get_list("primary_races"):
		check((t.races as Dictionary).has(str(r.primaryRaceId)), "the table has the race %s" % r.primaryRaceId)
	for a in rd.get_list("ancestries"):
		check((t.races as Dictionary).has(str(a.ancestryId)), "the table has the sub-race %s" % a.ancestryId)
	for c in rd.get_list("classes"):
		check((t.classes as Dictionary).has(str(c.classId)), "the table has the class %s" % c.classId)
	for c in t.classes:
		check((t.looks as Dictionary).has(str(t.classes[c])), "class %s wears a look that exists (%s)" % [c, t.classes[c]])
	for k in t.races:
		var r: Dictionary = t.races[k]
		for fig in ["f", "m"]:
			for b in r.get(fig, []):
				check((pack.bodies as Dictionary).has(str(b)), "race %s: body %s is in the pack" % [k, b])
			for bt in r.get("breakthrough", {}):          # (bug fix 2026-12-18) a breakthrough's own body
				check(not rd.find("breakthroughs", "breakthroughId", str(bt)).is_empty(), "race %s: breakthrough %s is in the rules" % [k, bt])
				for b in r.breakthrough[bt].get(fig, []):
					check((pack.bodies as Dictionary).has(str(b)), "race %s with %s: body %s is in the pack" % [k, bt, b])
		for slot in MiniAuto.NOTE_SLOTS:
			for id in r.get(slot, []):
				check((pack.parts as Dictionary).has(str(id)), "race %s: part %s is in the pack" % [k, id])
		if str(r.get("note", "")) != "":
			print("NEAREST: %s: %s" % [k, r.note])
	for l in t.looks:
		for ex in t.looks[l].get("extra", []):
			check((pack.parts as Dictionary).has(str(ex[1])), "look %s: extra %s is in the pack" % [l, ex[1]])


func test_every_race_and_class() -> void:
	var classes := [""]
	for c in rd.get_list("classes"):
		classes.append(str(c.classId))
	var n := 0
	var bad := 0
	var bodies := {}
	var t0 := Time.get_ticks_msec()
	for pr in race_pairs():
		var rkey := MiniAuto.race_key(pr[0], pr[1])
		var forms := [[]]           # (bug fix 2026-12-18) and with each breakthrough that changes the body
		for bt in (MiniAuto.table().races as Dictionary).get(rkey, {}).get("breakthrough", {}):
			forms.append([bt])
		for cid in classes:
			for fig in ["f", "m"]:
				for bts in forms:
					var ins := {"race": rkey, "class": cid, "figure": fig, "look": 7}
					if not bts.is_empty():
						ins["breakthroughs"] = bts
					var res := MiniAuto.recipe(pack, ins, rd)
					var rec: Dictionary = res.recipe
					n += 1
					var why := _illegal(rec)
					if why != "":
						bad += 1
						if bad <= 20:
							check(false, "%s/%s %s %s %s: %s" % [pr[0], pr[1], cid, fig, bts, why])
					bodies[rec.body] = true
	check(bad == 0, "every race x class x figure gives a legal, dressed figure (%d made, %d not)" % [n, bad])
	print("made %d recipes in %d ms; bodies used: %s" % [n, Time.get_ticks_msec() - t0, ", ".join(bodies.keys())])
	for b in ["std_f", "std_m", "centaur_f", "lamia_m", "arachne_f", "arachne_m", "spider_f", "heavy_bear_m", "heavy_bull_m", "heavy_boar_m", "lizard_m"]:
		check(bodies.has(b), "some race gets the %s body" % b)


## "" when the recipe is a legal, dressed figure; else why not.
func _illegal(rec: Dictionary) -> String:
	if not (pack.bodies as Dictionary).has(str(rec.get("body", ""))):
		return "no body"
	var parts: Dictionary = rec.get("parts", {})
	if str(parts.get("outfit", "")) == "":
		return "no outfit (not clothed)"
	for s in parts:
		var e: Dictionary = pack.parts.get(parts[s], {})
		if e.is_empty():
			return "unknown part %s" % parts[s]
		if not MiniAssembler.fits(pack, e, rec.body):
			return "%s does not fit %s" % [parts[s], rec.body]
	var again := MiniAssembler.resolve(pack, rec)
	if JSON.stringify(again.parts) != JSON.stringify(parts):
		return "parts clash (%s)" % ", ".join(MiniAssembler.notes)
	if str(rec.body).ends_with("_f") and not str(parts.get("outfit", "")).begins_with("outfit/"):
		return "a female body without an outfit"
	if (parts.has("ears") or parts.has("horns")) and not (pack.parts.get(str(parts.get("headgear", "")), {}) as Dictionary).get("hides_areas", []).is_empty():
		return "a hat hides the race's own ears or horns (%s)" % parts.headgear
	if (parts.has("ears") or parts.has("horns")) and parts.has("headgear"):
		return "a hat with the race's own ears or horns (%s)" % parts.headgear
	if parts.has("headgear") and not (MiniAuto.table().get("hats_allowed", []) as Array).has(str(parts.headgear)):
		return "a hat that is not fitted to the heads yet (%s)" % parts.headgear
	if parts.has("headgear") and (MiniAuto.table().get("hat_bad_hair", []) as Array).has("%s %s" % [parts.headgear, MiniAuto._hair_of(parts)]):
		return "a hat that sits badly on this hair (%s on %s)" % [parts.headgear, MiniAuto._hair_of(parts)]
	return ""


func test_same_and_different_looks() -> void:
	var ins := {"race": "catfolk", "class": "fighter", "figure": "", "look": 41}
	var a := MiniAuto.recipe(pack, ins, rd)
	var b := MiniAuto.recipe(pack, ins.duplicate(), rd)
	eq(JSON.stringify(b.recipe), JSON.stringify(a.recipe), "the same character gives the same mini")
	var seen := {}
	for look in 12:
		var r := MiniAuto.recipe(pack, {"race": "catfolk", "class": "fighter", "figure": "f", "look": look}, rd)
		seen[JSON.stringify(r.recipe)] = true
	check(seen.size() >= 6, "different look numbers give different minis (%d of 12 differ)" % seen.size())
	var cat: Dictionary = MiniAuto.recipe(pack, {"race": "catfolk", "class": "fighter", "figure": "f", "look": 3}, rd).recipe
	eq(str(cat.parts.get("ears", "")), "ears/ear-cat", "a catfolk has cat ears")
	eq(str(cat.parts.get("tail", "")), "tail/tail-cat", "and a cat tail")
	var cen: Dictionary = MiniAuto.recipe(pack, {"race": "centaur", "class": "archer", "figure": "m", "look": 3}, rd).recipe
	eq(str(cen.body), "centaur_m", "a male centaur stands on the centaur body")
	check(str(cen.parts.get("outfit", "")).ends_with("_upper"), "and wears a top-only outfit (%s)" % cen.parts.get("outfit", ""))
	var yuki: Dictionary = MiniAuto.recipe(pack, {"race": "yuki-onna", "class": "mage", "figure": "m", "look": 3}, rd).recipe
	eq(str(yuki.body), "std_f", "a Yuki-Onna is always a woman")
	var ara: Dictionary = MiniAuto.recipe(pack, {"race": "spiderfolk", "class": "rogue", "figure": "f", "look": 3, "breakthroughs": ["arachne--spiderfolk-"]}, rd).recipe
	eq(str(ara.body), "arachne_f", "an Arachne spiderfolk stands on the Arachne body")
	check(str(ara.parts.get("outfit", "")) != "", "and are dressed (%s)" % ara.parts.get("outfit", ""))
	var mage := MiniAuto.recipe(pack, {"race": "human", "class": "pyromancer", "figure": "f", "look": 3}, rd)
	eq(mage.look, "mage", "a pyromancer wears the mage look")
	check(str(mage.recipe.parts.get("outfit", "")).begins_with("outfit/acolyte"), "in a robe (%s)" % mage.recipe.parts.get("outfit", ""))
	eq(str(mage.recipe.get("paint", "")), "defaults", "an automatic mini starts in its parts' and set's colours")
	check((mage.recipe.colours as Dictionary).has("skin"), "with a skin colour from the race")


## (bug fix 2026-12-18) Only a Spiderfolk who took the Arachne breakthrough gets the half-spider Arachne body. A plain
## Spiderfolk woman is the two-legged spider body; a plain man the ordinary male body (no two-legged male spider
## body yet), which says so. Made through the creator's builder, like a player would; always clothed.
func test_spiderfolk_bodies() -> void:
	for c in [["f", false, "spider_f"], ["m", false, "std_m"], ["f", true, "arachne_f"], ["m", true, "arachne_m"]]:
		var b := CharacterBuilder.new(rd)
		b.set_race("chimera")
		b.subrace_id = "spiderfolk"
		if c[1]:
			b.add_breakthrough("arachne--spiderfolk-")
		var what := "a %s spiderfolk %s the Arachne breakthrough" % ["female" if c[0] == "f" else "male", "with" if c[1] else "without"]
		var ins := MiniAuto.inputs_of(b, c[0], 3)
		eq(ins.get("breakthroughs", []), ["arachne--spiderfolk-"] if c[1] else [], what + ": the breakthrough is read off the character")
		var res := MiniAuto.recipe(pack, ins, rd)
		eq(str(res.recipe.body), c[2], what + ": body")
		eq(_illegal(res.recipe), "", what + ": a legal, clothed figure (%s)" % res.recipe.parts.get("outfit", ""))
		eq(FormSize.of_body(str(res.recipe.body), rd) == "Large", c[1], what + ": a Large body only with the breakthrough (rules size)")
		var said := (res.nearest as Array).any(func(l): return str(l).contains("still being worked on"))
		eq(said, c[0] == "m" and not c[1], what + ": says when the body is still being worked on")
	# another breakthrough does not change the body, nor the mini's inputs
	var other := CharacterBuilder.new(rd)
	other.set_race("chimera")
	other.subrace_id = "spiderfolk"
	other.add_breakthrough("fast-movement--centaur-")
	check(not MiniAuto.inputs_of(other, "f", 3).has("breakthroughs"), "an unrelated breakthrough is not among what the mini is made from")
	eq(str(MiniAuto.recipe(pack, MiniAuto.inputs_of(other, "f", 3), rd).recipe.body), "spider_f", "and the body stays two-legged")


## The person (body, skin, hair style and colour, eyes, ears, horns, tail, wings) depends only on the race, the
## figure and the look number: every race walked through many classes and gear sets keeps the same person. Class
## and gear may change only the clothes, the hat, worn items and their colours. The name never matters.
func test_person_stays() -> void:
	var t := MiniAuto.table()
	var classes: Array = (t.classes as Dictionary).keys()
	classes.sort()
	var walk := [""]
	for i in range(0, classes.size(), 6):
		walk.append(classes[i])
	var gears := [{}, {"main": "longsword--one-handed-two-handed-", "shield": "shield"}, {"main": "bow--two-handed-"},
		{"main": "staff--two-handed-", "armor": "armor--light-"}, {"main": "axe--two-handed-", "armor": "armor--heavy-"},
		{"main": "small-weapons--one-handed-", "armor": "armor--medium-"}]
	var bad := 0
	var tried := 0
	for race in (t.races as Dictionary).keys():
		for fig in ["", "f", "m"]:
			for lk in [0, 7]:
				var first := ""
				var first_what := ""
				for cls in walk:
					for g in gears:
						var rec: Dictionary = MiniAuto.recipe(pack, {"race": race, "class": cls, "figure": fig, "look": lk}, rd).recipe
						var dressed := MiniEquip.dress(pack, rec, g)
						var who := _person(dressed)
						tried += 1
						if first == "":
							first = who
							first_what = "%s / %s" % [cls, JSON.stringify(g)]
						elif who != first:
							bad += 1
							if bad <= 8:
								print("PERSON CHANGED: %s %s look %d: %s with %s\n  was %s (%s)" % [race, fig, lk, cls, JSON.stringify(g), first, first_what])
								print("  now %s" % who)
	eq(bad, 0, "the person stays the same through %d class and gear changes (50 races, 3 figure choices, 2 looks)" % tried)
	# the name is not among what the mini is made from
	var b := CharacterBuilder.new(rd)
	b.set_race("human")
	b.name = "Anna"
	var i1 := MiniAuto.inputs_of(b, "", 3)
	b.name = "Bartholomew"
	eq(MiniAuto.inputs_of(b, "", 3), i1, "the name does not change the mini")


## The person's parts and colours in a recipe, as one string.
func _person(rec: Dictionary) -> String:
	var p: Dictionary = rec.get("parts", {})
	var c: Dictionary = rec.get("colours", {})
	var keep := {"body": rec.get("body", "")}
	for s in ["ears", "horns", "tail", "wings", "hair", "head"]:
		keep[s] = p.get(s, "")
	for a in MiniAuto.PERSON_AREAS:
		keep["c_" + a] = c.get(a, "")
	return JSON.stringify(keep)


func test_avoid_list() -> void:
	var t := MiniAuto.table()
	check(not (t.avoid as Array).is_empty(), "the avoid list from the verdicts is in the table (%d pairs)" % (t.avoid as Array).size())
	var hits := 0
	for c in t.classes:
		for race in ["bearfolk", "bullfolk", "pigfolk"]:
			var r := MiniAuto.recipe(pack, {"race": race, "class": str(c), "figure": "m", "look": 1}, rd)
			var o := str(r.recipe.parts.get("outfit", "")).trim_prefix("outfit/").trim_suffix("_upper")
			if (t.avoid as Array).has("%s %s" % [r.recipe.body, o]):
				# allowed only when every outfit that fits is on the list
				var any_ok := false
				for x in t.fallback_outfits:
					if MiniAssembler.fits(pack, pack.parts.get("outfit/" + x, {}), r.recipe.body) and not (t.avoid as Array).has("%s %s" % [r.recipe.body, x]):
						any_ok = true
				if any_ok:
					hits += 1
	eq(hits, 0, "no REJECT body + outfit pair is picked while another outfit fits")
	var bear: Dictionary = MiniAuto.recipe(pack, {"race": "bearfolk", "class": "fighter", "figure": "m", "look": 1}, rd).recipe
	print("bearfolk fighter wears %s (avoided: %s)" % [bear.parts.get("outfit", ""), ", ".join(MiniAuto.recipe(pack, {"race": "bearfolk", "class": "fighter", "figure": "m", "look": 1}, rd).avoided)])


func test_bakes() -> void:
	for d in [["human", "fighter", "f"], ["catfolk", "rogue", "m"], ["centaur", "archer", "f"], ["lamiafolk", "mage", "f"], ["spiderfolk", "priest", "f"],
			["bearfolk", "berserker", "m"], ["lizardfolk", "ranger", "m"], ["mothfolk", "bard", "f"]]:
		var rec: Dictionary = MiniAuto.recipe(pack, {"race": d[0], "class": d[1], "figure": d[2], "look": 5}, rd).recipe
		var t0 := Time.get_ticks_msec()
		var r := MiniAssembler.bake_recipe(pack, dir, rec, 1.0)
		check(not (r.bytes as PackedByteArray).is_empty(), "%s %s bakes (%d ms, %s)" % [d[0], d[1], Time.get_ticks_msec() - t0, "rigged" if r.skinned else "still"])
		check(r.skinned, "%s %s bakes rigged (it can move)" % [d[0], d[1]])


# ---------------------------------------------------------------- in the creator

func _creator() -> Control:
	var cr = load("res://ui/creator/creator.tscn").instantiate()
	host.add_child(cr)
	await process_frame
	return cr


func _make(cr, race: String, sub: String, cls: String) -> void:
	cr.b.set_race(race)
	if sub != "":
		cr.b.subrace_id = sub
	for c in cr.b.classes.duplicate():
		cr.b.set_class_steps(str(c.id), 0)
	if cls != "":
		cr.b.set_class_steps(cls, 2)
	cr._refresh()


func test_creator_flow() -> void:
	var cr = await _creator()
	var p := CreatorMini.of(cr)
	check(p != null, "the creator has the mini column")
	if p == null:
		cr.queue_free()
		return
	eq(p.mode, "auto", "a new character starts with a mini built for it")
	cr.b.name = "Auto Mini Test %d" % OS.get_process_id()
	_make(cr, "chimera", "catfolk", "fighter")
	cr._show_step(cr.STEPS.size() - 1)
	await process_frame
	check(cr.find_child("MiniRow", true, false) != null, "the Review step shows the mini row")
	var kind := cr.find_child("MiniKind", true, false) as OptionButton
	check(kind != null and kind.get_item_text(kind.selected).begins_with("Built for this character"), "it says Built for this character")
	check(kind != null and kind.get_item_text(1).begins_with("Stock mini"), "the stock mini (matches the race) is the other choice")
	cr._save()
	var id := str(cr.keep.get("mini", ""))
	check(id.begins_with("user:"), "saving makes it the character's mini (%s)" % id)
	var meta := UserMinis.meta(UserMinis.hash_of(id))
	check(meta.get("auto") is Dictionary, "the saved mini is marked automatic")
	eq(str(meta.get("made", "")), "parts", "it is a parts mini (the table dresses it in the gear)")
	var want: Dictionary = MiniAuto.recipe(pack, p.inputs(), rd).recipe
	var got: Dictionary = (meta.recipe as Dictionary).duplicate(true)
	got.erase("name")
	eq(MiniAuto.norm(got), MiniAuto.norm(want), "the saved mini is the automatic recipe")
	var file := JSON.parse_string(FileAccess.get_file_as_string(cr.file_path)) as Dictionary
	eq(str(file.get("mini", "")), id, "the character file names it")
	check(file.get("mini_file") is Dictionary, "and carries it (another PC sees the same mini)")
	# the same again: no new mini
	cr._save()
	eq(str(cr.keep.mini), id, "saving again unchanged keeps the same mini")
	# a new class: a new automatic mini
	_make(cr, "chimera", "catfolk", "pyromancer")
	cr._save()
	var id2 := str(cr.keep.get("mini", ""))
	check(id2 != id and not CreatorMini._auto_meta(id2).is_empty(), "a new class gives a new automatic mini")
	var look_was: int = p.look
	# reopen
	var path: String = cr.file_path
	cr.load_file(path)
	await process_frame
	cr._refresh()
	eq(p.mode, "auto", "reopened, it is still the automatic mini")
	eq(p.look, look_was, "with the same look")
	eq(str(cr.keep.get("mini", "")), id2, "and the same mini")
	# Different look
	p.look += 1
	cr._save()
	check(str(cr.keep.mini) != id2, "Different look makes another mini")
	# the table: the sheet's mini is this one, and it can be dressed in gear
	var ch := Character.from_dict(JSON.parse_string(FileAccess.get_file_as_string(cr.file_path)))
	eq(str(ch.mini), str(cr.keep.mini), "the table gets the character's mini from the sheet")
	check(MiniEquip.dressable(str(ch.mini)), "and can dress it in what the character holds")
	var dressed := MiniEquip.dress(pack, UserMinis.meta(UserMinis.hash_of(str(ch.mini))).recipe, {"main": "longsword--one-handed-two-handed-", "off": "", "shield": "shield", "armor": "armor--light-"}, "")
	eq(str(dressed.parts.get("hand_r", "")), "hand/sword_long", "dressed: the sword in the right hand")
	eq(str(dressed.parts.get("hand_l", "")), "hand/shield", "the shield in the left")
	# a chosen mini is never replaced
	cr.keep["mini"] = "poly/adventurer_a"
	cr._refresh()
	eq(p.mode, "chosen", "a mini picked in the picker is the player's choice")
	_make(cr, "fae", "pixie", "bard")
	cr._save()
	eq(str(cr.keep.get("mini", "")), "poly/adventurer_a", "a chosen mini is not replaced when race and class change")
	DirAccess.remove_absolute(cr.file_path)
	cr.queue_free()
	await process_frame


func test_edit_this_mini() -> void:
	var cr = await _creator()
	var p := CreatorMini.of(cr)
	cr.b.name = "Edit Mini Test %d" % OS.get_process_id()
	_make(cr, "youkai", "kitsune", "monk")
	cr._show_step(cr.STEPS.size() - 1)
	await process_frame
	var ed := cr.find_child("EditMini", true, false) as Button
	check(ed != null, "the row has Edit this mini")
	var ws: MiniWorkshop = p.edit_mini()
	await process_frame
	var auto: Dictionary = MiniAuto.recipe(pack, p.inputs(), rd).recipe
	eq(str(ws.recipe.body), str(auto.body), "the builder opens with the automatic mini's body")
	eq(JSON.stringify(ws.recipe.parts), JSON.stringify(auto.parts), "and its parts")
	eq(JSON.stringify(ws.recipe.colours), JSON.stringify(auto.colours), "and its colours")
	ws.recipe.colours["cloth1"] = "#123456"
	ws.colours_changed()
	var made := ws._save(true)
	await process_frame
	eq(str(cr.keep.get("mini", "")), made, "Use this mini makes it the character's own mini")
	eq(p.mode, "chosen", "an edited mini is the player's own")
	check(CreatorMini._auto_meta(made).is_empty(), "it is not marked automatic")
	_make(cr, "youkai", "kitsune", "priest")
	cr._save()
	eq(str(cr.keep.get("mini", "")), made, "an edited mini is not replaced when the class changes")
	DirAccess.remove_absolute(cr.file_path)
	cr.queue_free()
	await process_frame


func test_old_characters_and_stock() -> void:
	var cr = await _creator()
	var p := CreatorMini.of(cr)
	cr.b.name = "Old Mini Test %d" % OS.get_process_id()
	_make(cr, "human", "", "fighter")
	p.set_mode("stock")
	eq(p.mode, "stock", "the stock mini can be chosen")
	cr._save()
	var path: String = cr.file_path
	var file := JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary
	check(str(file.get("mini", "")) == "", "stock: the file keeps no mini, as before (the table matches the race)")
	cr.load_file(path)
	cr._refresh()
	eq(p.mode, "stock", "an old character without a mini keeps the stock one when opened")
	cr._save()
	file = JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary
	check(str(file.get("mini", "")) == "", "and saving it again does not give it an automatic mini")
	p.build_now()
	check(p.shown_id != "" and not p.shown_id.begins_with("user:"), "the preview shows the stock mini the table picks (%s)" % p.shown_id)
	# the picker's own Automatic button gives the stock mini too
	p.set_mode("auto")
	eq(p.mode, "auto", "back to built for this character")
	cr.keep["mini"] = "poly/hooded"
	cr._refresh()
	cr.keep.erase("mini")
	cr._refresh()
	eq(p.mode, "stock", "the picker's Automatic (match race / type) means the stock mini")
	DirAccess.remove_absolute(path)
	cr.queue_free()
	await process_frame

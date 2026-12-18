extends SceneTree
## PRIVATE BUILD 2026-12-17 (hat fitting; Claude Opus). The head gear fitted per hair:
##   every hat has a fitted copy for every hair (and none) on every body that wears it, the files are there and
##   bake; the mini takes the copy for the hair it wears (the tail add-on looks past to the head; an unknown hair
##   takes the plain file, which fits the widest hair); pairs marked as not fitting ("clash" by part id) are not
##   offered by the builder, are left off by resolve(), the armour's helmet is not put over them, and the
##   automatic mini never picks them; the automatic mini picks only the hats on its list, now the fitted ones.
## (helper 2, 2026-12-17) The travel hat and the wizard hat keep their ORIGINAL files: a copy only for the hairs that
##   come through the original (bob, ponytail). The open helmet is never refused for a hair: a hair that comes
##   through it ("covers_parts") is worn shorter under it (long-m -> short-m) or tucked away (bob, ponytail, the tied tail).
##   godot --headless --path <copy> --script res://tests/regress_hat_fit.gd -- <pack>

var passed := 0
var failed := 0
var pack := {}
var dir := ""
const MiniEquip := preload("res://ui/mini_workshop/mini_equip.gd")
const HATS := ["headgear/circlet", "headgear/goggles", "headgear/headband", "headgear/open-helmet", "headgear/travel-hat", "headgear/wizard-hat"]
const FIT_ALL := ["headgear/circlet", "headgear/goggles", "headgear/headband", "headgear/open-helmet"]      # a copy for every hair
const FIT_SOME := {"headgear/travel-hat": ["hair/hair-ponytail"], "headgear/wizard-hat": ["hair/hair-bob", "hair/hair-ponytail"]}
const HAIRS := {"f": ["hair/hair-bob", "hair/hair-ponytail", "bald"],
	"m": ["head/hair-short", "head/hair-tied", "hair/hair-short-m", "hair/hair-medium-m", "hair/hair-long-m", "hair/hair-long-back-m", "bald"]}
const LONG := ["lamia", "centaur", "arachne"]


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
	_run.call_deferred()


func _run() -> void:
	await process_frame
	check(not pack.is_empty(), "the pack reads")
	test_files()
	test_lookup()
	test_bakes()
	test_not_allowed()
	test_helmet_covers()
	test_auto()
	print("HAT FIT: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func test_files() -> void:
	for hat in FIT_SOME:
		var e: Dictionary = pack.parts[hat]
		var fh: Dictionary = e.get("fit_hair", {}) if e.get("fit_hair") is Dictionary else {}
		eq(fh.keys().size(), FIT_SOME[hat].size(), "%s: copies only for the hairs that come through the original" % hat)
		check(not e.has("fit_hair_pass"), "%s: no tail rule (the original file is the rule)" % hat)
		for hair in FIT_SOME[hat]:
			var f: Dictionary = fh.get(hair, {})
			check(FileAccess.file_exists(dir.path_join(str(f.get("file", {}).get("std_f", "")))), "%s %s: the still file" % [hat, hair])
			for b in ["std_f"] + LONG.map(func(x): return x + "_f"):
				var rel := str(f.get("skinned", {}).get(b, ""))
				check(rel != "" and not rel.contains("..") and FileAccess.file_exists(dir.path_join(rel)), "%s %s: the skinned file for %s" % [hat, hair, b])
		for b in e.get("skinned", {}):
			check(FileAccess.file_exists(dir.path_join(str(e.skinned[b]))), "%s: the original skinned file for %s" % [hat, b])
	for hat in FIT_ALL:
		var e: Dictionary = pack.parts[hat]
		check(e.get("fit_hair") is Dictionary, "%s has its fitted copies" % hat)
		if not (e.get("fit_hair") is Dictionary):
			continue
		for sex in ["f", "m"]:
			for hair in HAIRS[sex]:
				var f: Dictionary = e.fit_hair.get(hair, {})
				check(not f.is_empty(), "%s: a copy for %s" % [hat, hair])
				var std: String = "std_" + str(sex)
				check(FileAccess.file_exists(dir.path_join(str(f.get("file", {}).get(std, "")))), "%s %s: the still file for %s" % [hat, hair, std])
				for b in [std] + LONG.map(func(x): return x + "_" + sex):
					var rel := str(f.get("skinned", {}).get(b, ""))
					check(rel != "" and FileAccess.file_exists(dir.path_join(rel)), "%s %s: the skinned file for %s" % [hat, hair, b])
					check(not rel.contains(".."), "%s: no way out of the pack in its file names" % hat)


func test_lookup() -> void:
	var e: Dictionary = pack.parts["headgear/circlet"]
	eq(MiniAssembler.fitted_file(e, {"hair": "hair/hair-bob"}, "skinned", "lamia_f"), str(e.fit_hair["hair/hair-bob"].skinned.lamia_f), "a hair: its own copy")
	eq(MiniAssembler.fitted_file(e, {"head": "head/hair-short"}, "skinned", "std_m"), str(e.fit_hair["head/hair-short"].skinned.std_m), "a hair-cut head: its copy")
	eq(MiniAssembler.fitted_file(e, {"head": "head/hair-short", "hair": "hair/hair-long-m"}, "file", "std_m"), str(e.fit_hair["hair/hair-long-m"].file.std_m), "long hair over a short-hair head: the long hair's copy")
	eq(MiniAssembler.fitted_file(e, {}, "skinned", "std_f"), str(e.fit_hair["bald"].skinned.std_f), "no hair: the bald copy")
	eq(MiniAssembler.fitted_file(e, {"hair": "hair/hair-tied"}, "skinned", "std_m"), str(e.fit_hair["bald"].skinned.std_m), "the tail alone: the bald head under it")
	eq(MiniAssembler.fitted_file(e, {"hair": "hair/hair-tied", "head": "head/hair-tied"}, "skinned", "std_m"), str(e.fit_hair["head/hair-tied"].skinned.std_m), "the tail on the tied head: the tied head's copy")
	eq(MiniAssembler.fitted_file(e, {"hair": "hair/hair-from-a-newer-pack"}, "skinned", "std_m"), "", "an unknown hair: the plain file")
	eq(MiniAssembler.fitted_file(pack.parts["outfit/fighter"], {"hair": "hair/hair-bob"}, "file", "std_f"), "", "a part without copies: its plain file")
	var th: Dictionary = pack.parts["headgear/travel-hat"]
	eq(MiniAssembler.fitted_file(th, {"hair": "hair/hair-bob"}, "skinned", "std_f"), "", "the travel hat on the bob: its original file")
	eq(MiniAssembler.fitted_file(th, {"hair": "hair/hair-long-m"}, "file", "std_m"), "", "the travel hat on long hair: its original file")
	eq(MiniAssembler.fitted_file(th, {"hair": "hair/hair-ponytail"}, "skinned", "centaur_f"), str(th.fit_hair["hair/hair-ponytail"].skinned.centaur_f), "the travel hat on the ponytail: its copy")
	eq(MiniAssembler.fitted_file(pack.parts["headgear/wizard-hat"], {}, "skinned", "std_m"), "", "the wizard hat on no hair: its original file")


## Every hat with every hair on every body bakes skinned, from the fitted file.
func test_bakes() -> void:
	var n := 0
	for hat in HATS:
		for sex in ["f", "m"]:
			for hair in HAIRS[sex]:
				for b in ["std_" + sex] + LONG.map(func(x): return x + "_" + sex):
					var parts := {"headgear": hat}
					if hair != "bald":
						parts[str(pack.parts[hair].slot)] = hair
					var rec := MiniAssembler.resolve(pack, {"v": 1, "body": b, "parts": parts})
					check((rec.parts as Dictionary).has("headgear"), "%s %s %s: the hat stays on" % [b, hat, hair])
					var cp: Dictionary = pack.parts[hat].get("covers_parts", {})
					if cp.has(hair):
						var want := str(cp[hair])
						eq(str(rec.parts.get("hair", "")), want, "%s %s %s: the hair under it is %s" % [b, hat, hair, want if want != "" else "tucked away"])
					var why := [""]
					var top := MiniAssembler.assemble_skinned(pack, dir, rec, why)
					check(top != null, "%s %s %s: assembles skinned (%s)" % [b, hat, hair, why[0]])
					if top:
						top.free()
					n += 1
	print("baked %d hat x hair x body" % n)


func test_not_allowed() -> void:
	var cat := {"hair": "hair/hair-bob", "ears": "ears/ear-cat"}
	for hat in ["headgear/travel-hat", "headgear/wizard-hat", "headgear/open-helmet"]:
		check(not MiniAssembler.allowed_with(pack, hat, cat), "%s is not allowed with cat ears" % hat)
		check(not MiniParts.for_slot(pack, "headgear", "std_f", "", "", cat).has(hat), "the builder does not offer %s with cat ears" % hat)
		var rec := MiniAssembler.resolve(pack, {"body": "std_f", "parts": {"hair": "hair/hair-bob", "ears": "ears/ear-cat", "headgear": hat}}, "ears")
		check(not (rec.parts as Dictionary).has("headgear") and (rec.parts as Dictionary).has("ears"), "%s and cat ears in an old recipe: the hat is left off, the ears stay" % hat)
		check(not MiniAssembler.allowed_with(pack, hat, {"horns": "horns/horn-ram"}), "%s is not allowed with ram horns" % hat)
	for hat in ["headgear/circlet", "headgear/goggles", "headgear/headband"]:
		check(MiniParts.for_slot(pack, "headgear", "std_f", "", "", cat).has(hat), "the builder still offers %s with cat ears" % hat)
		for h in ["horns/horn-demon-long", "horns/horn-ram"]:
			check(not MiniAssembler.allowed_with(pack, hat, {"horns": h}), "%s is not offered with %s (they grow where the band runs)" % [hat, h])
		check(MiniAssembler.allowed_with(pack, hat, {"horns": "horns/horn-oni"}), "%s is offered with oni horns" % hat)
	check(MiniParts.for_slot(pack, "headgear", "std_f", "", "", {"hair": "hair/hair-bob"}).has("headgear/travel-hat"), "with no ears the travel hat is offered")
	check(MiniAssembler.allowed_with(pack, "headgear/open-helmet", {"ears": "ears/ear-fae"}), "the helmet is allowed with fae (side) ears")
	var fae := MiniAssembler.resolve(pack, {"body": "std_f", "parts": {"hair": "hair/hair-bob", "ears": "ears/ear-fae", "headgear": "headgear/open-helmet"}}, "ears")
	check((fae.parts as Dictionary).has("headgear") and not (fae.parts as Dictionary).has("ears"), "fae ears under the helmet: the helmet stays, the side ears go under it")
	check(MiniAssembler.allowed_with(pack, "headgear/travel-hat", {"ears": "ears/ear-fae"}), "the travel hat is allowed with fae ears")
	# the heavy armour's helmet is not put over cat ears
	var dressed := MiniEquip.dress(pack, {"body": "std_f", "parts": cat}, {"armor": "armor--heavy-"})
	check(not (dressed.parts as Dictionary).has("headgear") or MiniAssembler.allowed_with(pack, str(dressed.parts.headgear), cat), "the armour's helmet is not put over cat ears")


## The open helmet is worn whatever the hair: bob, ponytail and the tied tail are tucked away under it, long-m is worn short under it; the
## recipe keeps the hair (off with the helmet, the hair is back); the armour's helmet goes on over both.
func test_helmet_covers() -> void:
	var cp: Dictionary = pack.parts["headgear/open-helmet"].get("covers_parts", {})
	eq(cp, {"hair/hair-bob": "", "hair/hair-ponytail": "", "hair/hair-tied": "", "hair/hair-long-m": "hair/hair-short-m"}, "the helmet's covers_parts")
	for hair in ["hair/hair-bob", "hair/hair-ponytail", "hair/hair-long-m"]:
		var w := {"hair": hair}
		check(MiniAssembler.allowed_with(pack, "headgear/open-helmet", w), "the helmet is allowed with %s" % hair)
		var body := "std_m" if hair == "hair/hair-long-m" else "std_f"
		check(MiniParts.for_slot(pack, "headgear", body, "", "", w).has("headgear/open-helmet"), "the builder offers the helmet with %s" % hair)
		var recipe := {"body": body, "parts": {"hair": hair, "headgear": "headgear/open-helmet"}}
		for keep in ["", "hair", "headgear"]:
			var rec := MiniAssembler.resolve(pack, recipe, keep)
			check((rec.parts as Dictionary).has("headgear"), "%s, kept %s: the helmet stays" % [hair, keep])
			eq(str(rec.parts.get("hair", "")), str(cp[hair]), "%s, kept %s: the hair under it" % [hair, keep])
		eq(str(recipe.parts.hair), hair, "%s: the recipe itself keeps the hair" % hair)
		var off := MiniAssembler.resolve(pack, {"body": body, "parts": {"hair": hair}})
		eq(str(off.parts.get("hair", "")), hair, "%s: without the helmet the hair is back" % hair)
		var e: Dictionary = pack.parts["headgear/open-helmet"]
		var rec2 := MiniAssembler.resolve(pack, recipe)
		var want := str(e.fit_hair["hair/hair-short-m" if hair == "hair/hair-long-m" else "bald"].skinned[body])
		eq(MiniAssembler.fitted_file(e, rec2.parts, "skinned", body), want, "%s under the helmet: the helmet's copy for the hair actually worn" % hair)
		var dressed := MiniEquip.dress(pack, {"body": body, "parts": w}, {"armor": "armor--heavy-"})
		var hg := str((dressed.parts as Dictionary).get("headgear", ""))
		if hg == "headgear/open-helmet":
			eq(str(MiniAssembler.resolve(pack, dressed).parts.get("hair", "")), str(cp[hair]), "%s in heavy armour: helmet on, hair under it" % hair)
		else:
			print("note: heavy armour on %s gave headgear '%s'" % [hair, hg])
	# the tied tail on the tied head: the tail is tucked away, the tied head stays and wears its own copy
	var tied := {"body": "std_m", "parts": {"head": "head/hair-tied", "hair": "hair/hair-tied", "headgear": "headgear/open-helmet"}}
	check(MiniAssembler.allowed_with(pack, "headgear/open-helmet", {"head": "head/hair-tied", "hair": "hair/hair-tied"}), "the helmet is allowed with the tied head and tail")
	var rt := MiniAssembler.resolve(pack, tied)
	check((rt.parts as Dictionary).has("headgear") and not (rt.parts as Dictionary).has("hair"), "tied head + tail under the helmet: helmet on, tail tucked away")
	eq(str(rt.parts.get("head", "")), "head/hair-tied", "tied head + tail under the helmet: the tied head stays")
	var he: Dictionary = pack.parts["headgear/open-helmet"]
	eq(MiniAssembler.fitted_file(he, rt.parts, "skinned", "std_m"), str(he.fit_hair["head/hair-tied"].skinned.std_m), "tied head + tail under the helmet: the tied head's copy")


func test_auto() -> void:
	var t := MiniAuto.table()
	var allowed: Array = t.get("hats_allowed", [])
	for h in allowed:
		check(HATS.has(h), "the automatic mini's hat list has only fitted hats (%s)" % h)
	check(allowed.size() >= 3, "the automatic mini's hat list is wider again (%d)" % allowed.size())
	var rd := RulesData.open()
	var seen := {}
	var bad := 0
	for race in ["human", "catfolk", "kitsune", "elf", "dwarf", "oni"]:
		for cls in ["fighter", "wizard", "rogue", "ranger", "cleric", "pyromancer"]:
			for look in range(0, 40):
				var ins := {"race": race, "class": cls, "figure": "", "look": look}
				var r: Dictionary = MiniAuto.recipe(pack, ins, rd).recipe
				var hg := str(r.parts.get("headgear", ""))
				if hg != "":
					seen[hg] = true
					var others: Dictionary = (r.parts as Dictionary).duplicate()
					others.erase("headgear")
					if not MiniAssembler.allowed_with(pack, hg, others) or not allowed.has(hg):
						bad += 1
	eq(bad, 0, "the automatic mini never picks a hat that cannot fit or is not on its list")
	print("automatic hats seen: ", seen.keys())

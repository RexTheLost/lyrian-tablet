extends SceneTree
## Class Skills-step expertise (Saboteur, Hydromancer). Synthetic offline fixtures.
## Each case is written to a file as JSON and read back before it is checked.

var passed := 0
var failed := 0
var rd := RulesData.open("0.13.3")
var work := ""


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func character(id: String, steps: int) -> CharacterBuilder:
	var b := CharacterBuilder.new(rd)
	b.name = "Test %s" % id
	b.set_class_steps(id, steps)
	b.class_entry(id).req_ok = true
	return b


## Save the creation data to a file and load it again, the way a character file is stored.
func through_file(data: Dictionary, file_name: String) -> CharacterBuilder:
	var path := work.path_join(file_name)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	var read = JSON.parse_string(FileAccess.get_file_as_string(path))
	return CharacterBuilder.from_dict(read, rd)


func skill_problems(b: CharacterBuilder, class_name_text: String) -> Array:
	return b.class_errors().filter(func(e): return str(e).begins_with(class_name_text) and ("skill" in str(e).to_lower() or "expertise" in str(e).to_lower() or "Allocated" in str(e)))


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(2)
		return
	work = args[0].path_join("class-expertise")
	DirAccess.make_dir_recursive_absolute(work)

	# ---- Saboteur: "You gain +5 skill in Stealth or Stealth Expertise"
	var grant := CharacterBuilder.class_skill_grant(character("saboteur", 3).class_data("saboteur"))
	check(int(grant.points) == 5 and grant.allowed == ["Stealth"], "Saboteur offers 5 points for Stealth")
	check(bool(grant.allows_expertise), "Saboteur's Skills step allows an expertise")

	var plain := character("saboteur", 3)
	plain.class_entry("saboteur").skills = {"Stealth": 5}
	var plain_loaded := through_file(plain.to_dict(), "saboteur-skill.json")
	var plain_sheet := plain_loaded.build()
	check(plain_sheet.skills.get("Stealth", 0) == 5, "Saboteur choice 1: +5 Stealth survives save and reload")
	check(plain_sheet.expertises.is_empty(), "Saboteur choice 1 adds no expertise")
	check(skill_problems(plain_loaded, "Saboteur").is_empty(), "Saboteur choice 1 has no skill error")
	check(Character.from_dict(plain_sheet.to_dict()).skills.get("Stealth", 0) == 5, "Saboteur choice 1 sheet round trip")

	var special := character("saboteur", 3)
	special.class_entry("saboteur").expertises = {"Stealth: Sabotage": {"skill": "Stealth", "points": 5}}
	var special_loaded := through_file(special.to_dict(), "saboteur-expertise.json")
	var special_sheet := special_loaded.build()
	check(special_sheet.expertise_bonus("Stealth", "Stealth: Sabotage") == 10, "Saboteur choice 2: Stealth expertise +10 survives save and reload")
	check(special_sheet.skills.get("Stealth", 0) == 0, "Saboteur choice 2 gives no main Stealth points")
	check(skill_problems(special_loaded, "Saboteur").is_empty(), "Saboteur choice 2 has no skill error")
	check(Character.from_dict(special_sheet.to_dict()).expertise_bonus("Stealth", "Stealth: Sabotage") == 10, "Saboteur choice 2 sheet round trip")

	var both := character("saboteur", 3)
	both.class_entry("saboteur").skills = {"Stealth": 5}
	both.class_entry("saboteur").expertises = {"Stealth: Sabotage": {"skill": "Stealth", "points": 5}}
	var both_loaded := through_file(both.to_dict(), "saboteur-both.json")
	check(not skill_problems(both_loaded, "Saboteur").is_empty(), "Saboteur cannot take both in full")
	check(both_loaded.build().skills.get("Stealth", 0) == 0 and both_loaded.build().expertises.is_empty(), "An over-budget Saboteur allocation is not applied")

	var stray := character("saboteur", 3)
	stray.class_entry("saboteur").expertises = {"Magic: Wards": {"skill": "Magic", "points": 5}}
	check(not skill_problems(stray, "Saboteur").is_empty() and stray.build().expertises.is_empty(), "Saboteur expertise must be a Stealth expertise")

	# ---- Hydromancer: an existing save with an expertise in its Skills step
	var hydro := character("hydromancer", 3)
	hydro.class_entry("hydromancer").skills = {"Magic": 3}
	hydro.class_entry("hydromancer").expertises = {"Magic: Water": {"skill": "Magic", "points": 2}}
	var old_save := hydro.to_dict()
	for entry in old_save.classes:      # a file written before this patch has no key_expertises
		entry.erase("key_expertises")
	var hydro_loaded := through_file(old_save, "hydromancer-existing.json")
	var hydro_sheet := hydro_loaded.build()
	check(hydro_sheet.skills.get("Magic", 0) == 3, "Existing Hydromancer keeps its 3 Magic points")
	check(hydro_sheet.expertise_bonus("Magic", "Magic: Water") == 4, "Existing Hydromancer keeps its Skills-step expertise")
	check(skill_problems(hydro_loaded, "Hydromancer").is_empty(), "Existing Hydromancer has no skill error")
	var hydro_again := through_file(hydro_loaded.to_dict(), "hydromancer-resaved.json")
	check(hydro_again.build().expertise_bonus("Magic", "Magic: Water") == 4 and hydro_again.build().skills.get("Magic", 0) == 3, "Hydromancer allocation survives a second save and reload")

	var hydro_off := character("hydromancer", 3)
	hydro_off.class_entry("hydromancer").expertises = {"Athletics: Swimming": {"skill": "Athletics", "points": 5}}
	check(not skill_problems(hydro_off, "Hydromancer").is_empty(), "Hydromancer expertise must be in a Reason, Awareness or Presence skill")

	# ---- Guard: a fixed single-skill grant with no exchange sentence gives no free expertise
	var smith := character("alchemeister", 3)
	smith.class_entry("alchemeister").expertises = {"Alchemy: Potions": {"skill": "Alchemy", "points": 5}}
	check(smith.build().expertises.is_empty() and smith.build().skills.get("Alchemy", 0) == 5, "A fixed +5 grant does not also give an expertise")

	print("Class-step expertise: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

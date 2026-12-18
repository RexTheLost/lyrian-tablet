extends SceneTree
## Audit helper (private working copy only). Runs on 0.28.14 and 0.28.15.
## For each character file in <in_dir>: build it with his CharacterBuilder, write the built sheet to
## <out_dir>/sheets/<name>.json and one summary row (sheet numbers, live combat numbers, errors,
## weapons, ability cards) into <out_dir>/summary.json.
## If <old_sheets_dir> is given, each BUILT sheet found there (made by the older version) is also
## loaded as a saved file (Character.from_dict, no rebuild) and its live numbers are recorded:
## this is what a player's existing saved character gets after updating.
## Usage: g.sh <14|15> battery_dump.gd <in_dir> <out_dir> [old_sheets_dir]


func live(rd: RulesData, ch: Character) -> Dictionary:
	var s := TableState.new()
	s.map = BattleMap.new(12, 8)
	var pc := s.add_token({"name": "Hero", "kind": "pc", "side": "party", "cell": [2, 2], "size": ch.size,
		"hp": ch.max_hp(), "max_hp": ch.max_hp(), "speed": ch.speed()})
	var c := Combat.new(s, Dice.new(7), rd, {int(pc.id): ch})
	var p := c.profile(pc)
	var out := {"evasion": c.evasion_of(pc), "dodge": c.dodge_of(pc), "guard": c.guard_of(pc), "block": c.block_of(pc),
		"max_rp": int(p.get("max_rp", -1)), "max_ap": int(p.get("max_ap", -1)), "max_mana": int(p.get("max_mana", -1)),
		"init_bonus": int(p.get("init_bonus", -99)), "speed_of": c.speed_of(pc)}
	var a := Abilities.new(c)
	var cards := []
	for cd in a.list_for(pc):
		var sp := a.spec(cd)
		cards.append("%s|%s|ap%s rp%s mana%s|%s%s" % [str(cd.name), str(cd.kind), str(cd.ap), str(cd.rp), str(cd.mana),
			"auto" if a.automated(cd) else "manual", "|attack" if sp.has("attack") else ""])
	cards.sort()
	out["cards"] = cards
	var weapons := []
	for w in Combat.weapons_for(ch, rd):
		weapons.append(str(w.get("name", "")))
	out["weapons"] = weapons
	return out


func sheet_numbers(ch: Character) -> Dictionary:
	return {"hp": ch.max_hp(), "mana": ch.max_mana(), "rp": ch.max_rp(), "ap": ch.max_ap(), "evasion": ch.evasion(),
		"guard": ch.guard(), "block_guard": ch.block_guard(), "initiative": ch.initiative(), "potency": ch.potency(),
		"save": ch.save_bonus(), "speed": ch.speed(), "size": ch.size,
		"main": {"power": ch.stat("power"), "focus": ch.stat("focus"), "agility": ch.stat("agility"), "toughness": ch.stat("toughness")},
		"sub": {"fitness": ch.stat("fitness"), "cunning": ch.stat("cunning"), "reason": ch.stat("reason"), "awareness": ch.stat("awareness"), "presence": ch.stat("presence")},
		"skills": ch.skills, "expertises": ch.expertises, "extra": ch.extra, "has_shield": ch.has_shield,
		"shield_block": ch.shield_block, "guard_bonus": ch.guard_bonus, "armor_guard": ch.armor_guard,
		"armor_block": ch.armor_block, "armor_penalty": ch.armor_penalty, "abilities": ch.abilities.size(),
		"proficiencies": ch.proficiencies if "proficiencies" in ch else []}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var in_dir := str(args[0])
	var out_dir := str(args[1])
	var old_dir := str(args[2]) if args.size() > 2 else ""
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("sheets"))
	var rd := RulesData.open()
	var report := {}
	var names := Array(DirAccess.get_files_at(in_dir))
	names.sort()
	for fn in names:
		if not str(fn).ends_with(".json"):
			continue
		var d = JSON.parse_string(FileAccess.get_file_as_string(in_dir.path_join(fn)))
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var b := CharacterBuilder.from_dict(d.get("creation", d), rd)
		var ch := b.build()
		var row := {"sheet": sheet_numbers(ch), "live": live(rd, ch), "errors": b.all_errors(), "complete": b.is_complete()}
		var sd := ch.to_dict()
		sd["creation"] = b.to_dict()
		var f := FileAccess.open(out_dir.path_join("sheets").path_join(fn), FileAccess.WRITE)
		f.store_string(JSON.stringify(sd, "\t"))
		f.close()
		# save -> load round trip of the built sheet
		var back := Character.from_dict(JSON.parse_string(JSON.stringify(sd)))
		row["roundtrip_same"] = JSON.stringify(sheet_numbers(back)) == JSON.stringify(sheet_numbers(ch))
		if old_dir != "" and FileAccess.file_exists(old_dir.path_join(fn)):
			var od = JSON.parse_string(FileAccess.get_file_as_string(old_dir.path_join(fn)))
			var och := Character.from_dict(od)
			row["old_file"] = {"sheet": sheet_numbers(och), "live": live(rd, och)}
		report[fn] = row
	var fo := FileAccess.open(out_dir.path_join("summary.json"), FileAccess.WRITE)
	fo.store_string(JSON.stringify(report, "  "))
	fo.close()
	print("BATTERY_DONE ", report.size())
	quit()

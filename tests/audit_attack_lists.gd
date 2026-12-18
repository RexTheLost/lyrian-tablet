extends SceneTree
## Audit helper (private copy only): for each character file in a folder, build it with his own
## CharacterBuilder and list what his table would offer: weapons, ability cards, passives.
## Usage: godot --headless --path . -s tests/audit_attack_lists.gd -- <in_dir> <out_json>

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var in_dir := str(args[0])
	var out_path := str(args[1])
	var rd := RulesData.open()
	var report := {}
	var names := Array(DirAccess.get_files_at(in_dir))
	names.sort()
	for fn in names:
		if not str(fn).ends_with(".json"):
			continue
		var txt := FileAccess.get_file_as_string(in_dir.path_join(fn))
		var d = JSON.parse_string(txt)
		if typeof(d) != TYPE_DICTIONARY:
			report[fn] = {"error": "not a dictionary"}
			continue
		var ch: Character
		if d.has("abilities") and d.has("items"):
			ch = Character.from_dict(d)
		else:
			var b := CharacterBuilder.from_dict(d.get("creation", {}), rd)
			ch = b.build()
		var s := TableState.new()
		s.map = BattleMap.new(12, 8)
		var pc := s.add_token({"name": "Hero", "kind": "pc", "side": "party", "cell": [2, 2], "hp": 50, "max_hp": 50, "speed": 20})
		var c := Combat.new(s, Dice.new(7), rd, {int(pc.id): ch})
		var a := Abilities.new(c)
		var row := {"owned_ability_ids": ch.abilities.size(), "unknown_ids": [], "weapons": [], "usable": [], "passive": [],
			"items": ch.items, "has_shield": ch.has_shield, "armor_guard": ch.armor_guard, "armor_block": ch.armor_block,
			"shield_block": ch.shield_block, "guard_bonus": ch.guard_bonus, "armor_penalty": ch.armor_penalty,
			"focus": ch.stat("focus"), "power": ch.stat("power")}
		var resolved := 0
		for idx in ch.abilities:
			var e := rd.by_index(str(idx))
			if e.is_empty():
				row.unknown_ids.append(str(idx))
			else:
				resolved += 1
		row.resolved = resolved
		for w in Combat.weapons_for(ch, rd):
			row.weapons.append({"name": str(w.get("name", "")), "ranged": w.get("ranged", false), "range": w.get("range", 0),
				"two_handed": w.get("two_handed", false), "dtype": str(w.get("dtype", "")), "improvised": w.get("improvised", false)})
		for cd in a.list_for(pc):
			var sp := a.spec(cd)
			var e2 := {"name": str(cd.name), "id": str(cd.id), "kind": str(cd.kind), "ap": cd.ap, "rp": cd.rp, "mana": cd.mana,
				"keywords": cd.keywords, "automated": a.automated(cd), "attack": sp.has("attack"), "trick": sp.has("trick"),
				"spec_keys": sp.keys(), "requirement": str(cd.requirement), "range": str(cd.range_text)}
			if not (cd.kind in ["passive", "interlude"]) or sp.has("as_action"):
				row.usable.append(e2)
			else:
				row.passive.append(e2)
		report[fn] = row
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	print("AUDIT_DONE ", report.size())
	quit()

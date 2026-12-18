extends SceneTree

var passed := 0
var failed := 0

func expect(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)

func _initialize() -> void:
	verify.call_deferred()

func verify() -> void:
	var rd := RulesData.open()
	var b := CharacterBuilder.new(rd)
	var one := "light-sword--one-handed-"
	var two := "heavy-blade--two-handed-"
	var armor := "armor--heavy-"
	b.items = {one: 1, two: 1, "shield": 1, armor: 1, "shielding-potion": 1}
	var legacy := b.build()
	expect(legacy.equipped.is_empty(), "original sheet uses carried gear by default")
	expect(Combat.weapons_for(legacy, rd).size() == 3, "legacy attacks include both carried weapons and unarmed")
	b.equipped = {"main": one, "off": "", "shield": "shield", "armor": ""}
	var ch := b.build()
	expect(ch.has_shield and ch.armor_block == 0, "worn shield counts, packed armor does not")
	expect(ch.items.has(armor) and ch.items.has(two), "unequipped possessions stay in inventory")
	expect(Combat.weapons_for(ch, rd).size() == 1, "a sword and shield leave no free hand for unarmed attacks")
	var restored := Character.from_dict(JSON.parse_string(JSON.stringify(ch.to_dict())))
	expect(restored.equipped == ch.equipped, "built character JSON round trip")
	var reopened := CharacterBuilder.from_dict(restored.creation, rd)
	expect(reopened.build().equipped == ch.equipped, "creator reopen keeps worn equipment")
	b.equipped = {"main": two, "off": one, "shield": "shield", "armor": armor}
	ch = b.build()
	expect(ch.equipped.off == "" and not ch.has_shield and ch.armor_block > 0, "two-handed weapon reserves both hands")
	b.equipped = {"main": one, "off": one, "shield": "", "armor": ""}
	expect(b.build().equipped.off == "", "one owned copy cannot fill both hands")
	b.awards.items[one] = 1
	ch = b.build()
	expect(ch.equipped.off == one and Combat.weapons_for(ch, rd).size() == 2, "second awarded weapon can be held off hand")
	b.equipped = {"main": "shielding-potion", "off": "", "shield": "shielding-potion", "armor": "missing"}
	ch = b.build()
	expect(not ch.has_shield and Combat.weapons_for(ch, rd).size() == 1, "explicit empty hands and invalid item types")
	b.equipped = {}
	for id in ["fighter", "acolyte"]:
		b.set_class_steps(id, 1)
		b.class_entry(id).req_ok = true
	ch = b.build()
	var state := TableState.new()
	var t := state.add_token({"name":"Test adventurer", "side":"party", "cell":[0,0], "hp":40})
	var abilities := Abilities.new(Combat.new(state, Dice.new(1), rd, {int(t.id):ch}))
	var keys := abilities.key_cards_for(t)
	expect(keys.size() == 2, "both earned class features have a reference card")
	expect(keys.any(func(k): return k.name == "Fighter's Journey" and "HP" in k.text), "fighter feature includes its actual benefit text")
	expect(not abilities.list_for(t).any(func(k): return str(k.id).begins_with("key:")), "reference cards cannot be cast as actions")
	var creator = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(creator)
	creator.b = b
	creator.step = 6
	creator._rebuild()
	await process_frame
	await process_frame
	var switches: Array = creator.content.find_children("*", "CheckButton", true, false)
	var equip_switch = null
	for switch in switches:
		if switch.text == "Choose equipped gear":
			equip_switch = switch
	expect(equip_switch != null, "loadout control is reachable from the creator Equipment step")
	if equip_switch:
		equip_switch.button_pressed = true
		await process_frame
		await process_frame
		var picks: Array = creator.content.find_children("*", "OptionButton", true, false)
		var wield = null
		for pick in picks:
			if pick.get_item_text(0) == "Empty" and pick.item_count > 1 and pick.get_item_metadata(1) == one:
				wield = pick
				break
		expect(wield != null, "main-hand picker offers purchased sword")
		if wield:
			wield.item_selected.emit(1)
			await process_frame
			expect(b.build().equipped.main == one, "selecting a weapon changes the built sheet")
	creator.queue_free()
	await process_frame
	var table = load("res://ui/table/table.tscn").instantiate()
	root.add_child(table)
	await process_frame
	var pc: Dictionary = table.state.add_token({"name":"Class card fixture","side":"party","cell":[0,0],"hp":40})
	table.characters[int(pc.id)] = ch
	table._ability_list(pc)
	var feature_buttons: Array = table.info_box.find_children("*", "Button", true, false)
	var fighter_card = null
	for btn in feature_buttons:
		if btn.text == "Fighter's Journey":
			fighter_card = btn
	expect(fighter_card != null, "earned class feature appears on the table panel")
	if fighter_card:
		fighter_card.pressed.emit()
		var details: Array = table.find_children("*", "RichTextLabel", true, false)
		expect(details.any(func(lbl): return "Fighter's Journey" in lbl.text and "HP" in lbl.text), "opening class card shows its rules")
	table.queue_free()
	await process_frame
	print("Equipment and class features: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)

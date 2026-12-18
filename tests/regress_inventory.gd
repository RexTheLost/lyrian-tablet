extends "res://tests/regress_weapon_groups.gd"
## PRIVATE BUILD (not the author's code), 2026-12-11: the inventory (rules/inventory.gd,
## ui/table/inventory_panel.gd and the fixes in table.gd, combat.gd, crafting.gd, gm_tools.gd,
## rest.gd, sheet_pages.gd). Played on the real table like the hands suite. Every fixed fault has a
## check that fails on the stock 0.28.15 behaviour.

const POTION := "healing-potion"
const MASK := "breathing-mask"
const SWORD := "light-sword--one-handed-"
const STOCK := "gourmet-cooking-stock"


## me with `items` on a sheet without a creation record (so the counts are the sheet's own).
func bag(items: Dictionary, extra := {}) -> void:
	arm(SWORD)
	me.sheet.erase("creation")
	me.sheet.items = items.duplicate()
	me.sheet.items[SWORD] = 1
	me.sheet.erase("inventory")
	me.sheet.crafted = []
	me.sheet.materials = {}
	for k in extra:
		me.sheet[k] = extra[k]
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))


var REST = load("res://rules/rest.gd")


func ground() -> Array:
	var g = table.state.get("ground")
	return g if g is Array else []


func sheet() -> Dictionary:
	return table.sheet_of(me)


func count(id: String) -> int:
	return int((sheet().get("items", {}) as Dictionary).get(id, 0))


func item_card(id: String, copy := "") -> Dictionary:
	for cd in table._item_cards(me):
		if str(cd.item) == id and str(cd.get("copy", "")) == copy:
			return cd
	return {}


func use_item(cd: Dictionary, targets := []) -> void:
	await table._execute_ability(me, cd, targets if not targets.is_empty() else [me], 0)


func inv(m: Dictionary, gm := true) -> Dictionary:
	if table.get("inv") == null:
		return {"ok": false, "why": "no inventory on this table", "lines": []}      # the stock table (run against the backup)
	return table.inv.act(me, m, gm)


func out_of_fight() -> void:
	table.state.combat = {}


func run() -> void:
	create_timer(400.0).timeout.connect(func():
		print("FAIL: timed out")
		print("%d passed, %d failed" % [passed, failed + 1])
		quit(1))
	rd = RulesData.open()
	table = load("res://ui/table/table.tscn").instantiate()
	table.set_script(load("res://tests/weapon_group_fixture.gd"))
	root.add_child(table)
	await process_frame
	table.dice = dice
	for part in [data_model, all_items, consumables, crafted_copies, elements, shells, burden_and_containers, materials_and_tools,
			stock_servings, crafting_records, gm_run_use, rest_actions, selling, equip_and_worn, drop_and_pick, joined_player, saving, sheet_box]:
		await part.call()
	print("Inventory: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


# ---------------------------------------------------------------- data model

func data_model() -> void:
	var x := {"items": {POTION: 3}}
	check(Inventory.plain_count(x, POTION) == 3 and Inventory.groups(x).size() == 1, "no record: every copy is plain")
	x.inventory = {"v": 1, "copies": [{"uid": "k1", "item": POTION, "n": 5, "note": "x"}]}
	var recs := Inventory.records(x)
	check(recs.size() == 1 and int(recs[0].n) == 3 and Inventory.plain_count(x, POTION) == 0, "records shrink to what is owned (never add items)")
	x.items[POTION] = 0
	check(Inventory.records(x).is_empty(), "a record for an item no longer owned is dropped")
	var old := {"items": {POTION: 5}, "crafted": [{"item": POTION, "name": "Healing Potion", "mods": ["Distillation"]}]}
	var g := Inventory.groups(old)
	check(Inventory.plain_count(old, POTION) == 2 and g.any(func(e): return str(e.uid) == "c0" and int(e.n) == 3),
		"an old crafted alchemy entry becomes a stack of 3 crafted copies (rulebook: at least 3)")
	var t1 := Inventory.take(old, POTION, 1, "c0")
	check(int(Inventory.record(t1.sheet, "c0").n) == 2 and Inventory.plain_count({"items": {POTION: 4}, "inventory": t1.sheet.inventory, "crafted": old.crafted}, POTION) == 2,
		"taking a crafted copy leaves the plain ones")
	var ch = Character.new()      # untyped: the suite also runs against the stock backup
	check(not ch.to_dict().has("inventory"), "a sheet without inventory data saves exactly as before (no new key)")
	check(Character.CAMPAIGN_KEYS.has("inventory"), "the inventory survives a rebuild (campaign keys)")
	ch.inventory = {"v": 1, "copies": [{"uid": "k1", "item": POTION, "n": 1}]}
	var back = Character.from_dict(JSON.parse_string(JSON.stringify(ch.to_dict())))
	check(str(back.inventory.copies[0].uid) == "k1", "the inventory saves and loads")
	# through the real rebuild from the creator record
	arm(SWORD)
	var owned: Array = CharacterBuilder.from_dict(me.sheet.creation, rd).items.keys()
	me.sheet.inventory = {"v": 1, "copies": [{"uid": "k9", "item": str(owned[0]), "n": 1, "note": "grandfather's"}]}
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))
	table.adjust_character(me, 10, 0, 0, {})
	check(not owned.is_empty() and str(Inventory.record(sheet(), "k9").get("note", "")) == "grandfather's", "the inventory survives adjust_sheet's rebuild")


func all_items() -> void:
	var bad := Inventory.coverage(rd)
	check(bad.is_empty(), "every one of the items has an automatic path or is GM-run: %s" % str(bad))
	check(rd.get_list("items").size() == 208 and Inventory.kinds().size() == 208, "208 items, 208 kinds")
	var gm_run := Inventory.kinds().keys().filter(func(k): return bool(Inventory.spec(str(k)).gm_run))
	check(gm_run.all(func(k): return str(Inventory.spec(str(k)).activation) != ""), "every GM-run item has a Use button")
	var wi := func(id: String) -> Dictionary: return Combat.weapon_info(rd.find("items", "itemId", id))
	check(str(wi.call("refractor-gun").dtype) == "arcane" and str(wi.call("adjustable-lens-refractor-gun").dtype) == "arcane", "fault 9: refractor guns deal Arcane (their text)")
	check(str(wi.call("stun-gun").dtype) == "lightning" and int(wi.call("stun-gun").range) == 60, "fault 9: the Stun Gun deals Lightning, 60 ft")
	check(str(wi.call("shock-stick").dtype) == "physical" and str(wi.call(SWORD).dtype) == "physical", "the Shock Stick (only once activated) and plain weapons stay Physical")


# ---------------------------------------------------------------- consumables (faults 1, 2)

func consumables() -> void:
	bag({POTION: 2, MASK: 1})
	out_of_fight()
	var cd := item_card(POTION)
	check(not cd.is_empty() and str(cd.id) == "item:" + POTION, "a plain potion keeps its old card id")
	await use_item(cd)
	check(count(POTION) == 1, "a potion is used up")
	await use_item(item_card(MASK))
	check(count(MASK) == 1, "fault 1: the Breathing Mask is not used up when activated")
	check(Inventory.used_up_on_use({"items": {"return-stone": 1}}, "return-stone", {}), "a Return Stone is used up")
	var rs := {"items": {"return-stone": 1}, "crafted": [{"item": "return-stone", "name": "Return Stone", "mods": ["Re-usable+"]}]}
	check(not Inventory.used_up_on_use(rs, "return-stone", Inventory.record(rs, "c0")), "a Re-usable+ Return Stone is not (ruling 9)")


func crafted_copies() -> void:
	bag({POTION: 4})
	me.sheet.crafted = [{"item": POTION, "name": "Healing Potion", "mods": ["Distillation"]}]
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))
	out_of_fight()
	var plain := item_card(POTION)
	var crafted := item_card(POTION, "c0")
	check(int(plain.count) == 1 and int(crafted.count) == 3 and "Distillation" in str(crafted.name), "a crafted stack has its own card with its mods")
	table.state.roll_log.clear()
	await use_item(plain)
	check(not log_has("crafted: Distillation"), "fault 2: a bought potion does not get the crafted copies' mods")
	check(count(POTION) == 3 and int(item_card(POTION, "c0").count) == 3, "and it is the plain copy that is used")
	await use_item(item_card(POTION, "c0"))
	check(log_has("crafted: Distillation"), "the crafted copy keeps its mods")
	check(count(POTION) == 2 and int(Inventory.record(sheet(), "c0").n) == 2, "and the crafted stack goes down by one")


func elements() -> void:
	bag({"elemental-mixture-flask": 2})
	out_of_fight()
	var r := inv({"act": "element", "item": "elemental-mixture-flask", "uid": "", "element": "fire", "n": 1})
	check(r.ok, "an element is fixed on a flask")
	var cds: Array = table._item_cards(me).filter(func(c): return str(c.item) == "elemental-mixture-flask")
	var fixed: Array = cds.filter(func(c): return str(c.get("copy", "")) != "")
	check(cds.size() == 2 and fixed.size() == 1 and (fixed[0].item_spec.element.from as Array) == ["fire"], "its card offers only that element (ruling 6)")
	var uid := str(fixed[0].copy)
	check(not inv({"act": "element", "item": "elemental-mixture-flask", "uid": uid, "element": "frost"}).ok, "and it can't be changed")


# ---------------------------------------------------------------- shells (fault 3)

func shells() -> void:
	arm(SWORD)
	me.sheet.erase("creation")
	me.sheet.items["blaster-weapon"] = 1
	me.sheet.items["small-shell"] = 1
	me.sheet.attachments = {"Light Sword (One-Handed)": {"item": "blaster-weapon", "element": "fire"}}
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))
	var c: Combat = table.cmb()
	var wn := "Light Sword (One-Handed)"
	me.ap = 4
	c.use_attachment(me, "blaster", wn)
	c.use_attachment(me, "blaster", wn)
	var acts := c.attachment_actions(me)
	var rl: Array = acts.filter(func(a): return str(a.id) == "reload")
	check(not rl.is_empty() and int(rl[0].cost) == 2, "fault 3: reloading a Small Shell costs 2 AP (rulebook), not 1")
	me.ap = 4
	c.use_attachment(me, "reload", wn)
	if table.get("inv") != null:
		table.inv.take_reload_shells(me)
	check(int(me.ap) == 2 and count("small-shell") == 0, "and takes the shell from the bag")
	me.shell_spent = {wn: true}
	me.ap = 4
	var lines := c.use_attachment(me, "reload", wn)
	check(int(me.ap) == 4 and "no Small Shell" in str(lines), "no shell in the bag: no reload, no AP spent")
	# an item that runs on a shell: Double Barrel = 2 loaded
	var x := {"items": {"shell-converter": 1}, "crafted": [{"item": "blaster-weapon", "name": "Blaster", "mods": ["Double Barrel"]}]}
	check(Inventory.shell_cap({"items": {"blaster-weapon": 1}, "crafted": x.crafted}, {"crafted": 0}) == 2, "Double Barrel holds 2 shells")
	# a GM "spend a shell" for an hour / day item (ruling 11)
	bag({"fire-robe": 1, "small-shell": 1})
	out_of_fight()
	check(not inv({"act": "spend_shell", "item": "fire-robe", "uid": ""}, false).ok, "a player can't spend a shell by hand")
	var r := inv({"act": "spend_shell", "item": "fire-robe", "uid": ""})
	var rec: Dictionary = Inventory.records(sheet()).filter(func(e): return str(e.item) == "fire-robe")[0]
	check(r.ok and int(rec.loaded) == 0, "the GM spends the robe's shell")
	r = inv({"act": "reload", "item": "fire-robe", "uid": str(rec.uid)})
	check(r.ok and count("small-shell") == 0 and int(Inventory.record(sheet(), str(rec.uid)).loaded) == 1, "reloading it out of a fight takes a shell from the bag")


# ---------------------------------------------------------------- burden (fault 11)

func burden_and_containers() -> void:
	var x := {"items": {"small-shell": 25}}
	check(int(Inventory.burden_relief(x, rd).relief) == 0, "no fuel pack: shells weigh what they weigh")
	x.items["fuel-cartridge-pack"] = 1
	check(int(Inventory.burden_relief(x, rd).relief) == 20, "a Fuel Cartridge Pack: up to 20 burden of shells weigh 0")
	bag({"small-shell": 25, "fuel-cartridge-pack": 1})
	var c: Combat = table.cmb()
	var with_pack := int(c.burden_of(me).carried)
	bag({"small-shell": 25})
	var without := int(c.burden_of(me).carried)
	check(without - with_pack == 20 - Inventory._burden_of_item(rd, "fuel-cartridge-pack"), "the fight's burden uses it (%d with the pack, %d without)" % [with_pack, without])
	# rig: stores, burden unchanged (ruling 1)
	bag({"alchemy-rig": 1, POTION: 3, SWORD: 1})
	out_of_fight()
	check(Inventory.can_stow(sheet(), rd, POTION, "rig").ok and not Inventory.can_stow(sheet(), rd, SWORD, "rig").ok, "a rig takes potions, not swords")
	var b0 := int(Inventory.burden_relief(sheet(), rd).relief)
	check(inv({"act": "stow", "item": POTION, "uid": "", "where": "rig"}).ok and inv({"act": "stow", "item": POTION, "uid": "", "where": "rig"}).ok, "two potions go in the rig")
	check(not Inventory.can_stow(sheet(), rd, POTION, "rig").ok, "a rig holds 2 burden")
	check(int(Inventory.burden_relief(sheet(), rd).relief) == b0, "a rig doesn't change burden (ruling 1)")
	# backpack: 4 AP to take out in a fight, its items have no card in a fight (ruling 2)
	bag({"backpack": 1, POTION: 1})
	out_of_fight()
	check(inv({"act": "stow", "item": POTION, "uid": "", "where": "pack"}).ok, "a potion goes in the backpack")
	var uid := str(Inventory.records(sheet()).filter(func(e): return str(e.get("in", "")) == "pack")[0].uid)
	arm_fight()
	check(item_card(POTION, uid).is_empty(), "in a fight a packed potion has no card")
	me.ap = 4
	check(inv({"act": "take_out", "item": POTION, "uid": uid}).ok and int(me.ap) == 0, "taking it out costs 4 AP")
	check(not item_card(POTION, uid).is_empty() or not item_card(POTION).is_empty(), "then it can be used")
	# adventurer's kit: 5 burden of essentials stowed weigh 0
	bag({"adventurer-s-kit": 1, "torch": 2})
	out_of_fight()
	check(inv({"act": "stow", "item": "torch", "uid": "", "where": "kit"}).ok, "a torch goes in the adventurer's kit")
	check(int(Inventory.burden_relief(sheet(), rd).relief) == Inventory._burden_of_item(rd, "torch"), "and weighs 0 there")


func arm_fight() -> void:
	var cur: Dictionary = table.sheet_of(me)
	table.state.combat = {"active": true, "phase": "turns", "mode": "combat", "round": 1, "order": [2, 1, 3, 4], "turn": 0, "concluded": []}
	me.sheet = cur
	table.characters[ME] = Character.from_dict(cur.duplicate(true))
	check(table.in_combat() and table.cmb().is_current(me), "(set-up) a fight on my turn")


# ---------------------------------------------------------------- materials and tools (faults 6, 7)

func materials_and_tools() -> void:
	var x := {"items": {}}
	check(Inventory.material_cap(x, "Pine") == 1000, "1000 units of a material without bags")
	x.items["botany-bag"] = 1
	check(Inventory.material_cap(x, "Pine") == 3000 and Inventory.material_cap(x, "Iron") == 1000, "a Botany Bag adds 2000 for wood, not for iron")
	x.items["cart"] = 1
	check(Inventory.material_cap(x, "Iron") == 3000, "a cart adds 2000 for everything")
	var sh := {"items": {"mining-bag": 1}, "materials": {"Iron": 900}}
	var got: Dictionary = Crafting.add_materials(sh, {"Iron": 1500})
	check(int((got.get("materials", {}) as Dictionary).get("Iron", 0)) == 2400, "fault 7: gathering past 1000 with a Mining Bag")
	check(Inventory.missing_tool({"items": {}}, "Alchemy") != "" and Inventory.missing_tool({"items": {"alchemist-s-alembic": 1}}, "Alchemy") == "",
		"crafting warns without its core tool (ruling 5: warn, don't block)")
	check(Inventory.gathering_tools({"items": {"pickaxe--one-handed-": 1}}, rd, "Mining").size() == 1, "a pickaxe is named for Mining (the GM sets the bonus)")
	var o := {"id": "o1", "name": "Rock", "variation": "Normal", "np": 10, "lp": 0, "skill": "Mining"}
	check(int(Crafting.start_gather(o, {"skills": {}}, 4).bonus) - int(Crafting.start_gather(o, {"skills": {}}, 0).bonus) == 4, "the GM's gathering bonus reaches the roll")


# ---------------------------------------------------------------- stock servings (fault 5, ruling 3)

func stock_servings() -> void:
	var x := {"items": {STOCK: 1}}
	var r := Inventory.serve(x, STOCK, 3)
	check(r.ok and int(r.spent) == 0, "one stock serves 3 meals and is not gone")
	var rec: Dictionary = Inventory.records(r.sheet)[0]
	check(int(rec.left) == 7, "7 servings left")
	var y: Dictionary = r.sheet.duplicate(true)
	check(not Inventory.serve(y, STOCK, 8).ok, "8 more is too many")
	var r2 := Inventory.serve(y, STOCK, 7)
	check(r2.ok and int(r2.spent) == 1, "the last 7 use the stock up")
	var cr := {"items": {STOCK: 1}, "crafted": [{"item": STOCK, "name": "Gourmet Cooking Stock", "mods": ["Meaty Stock"]}]}
	var r3 := Inventory.serve(cr, STOCK, 1)
	check(r3.ok and (r3.mods as Array).has("Meaty Stock") and REST.stock_buff_mods(r3.mods).has("power"), "the stock's flavour comes with the servings")


func crafting_records() -> void:
	var s := {"success": true, "item": POTION, "name": "Healing Potion", "type": "Alchemy", "mods": ["Distillation"]}
	var out := Crafting.craft_result(rd, {"items": {POTION: 2}}, s)
	check(int(out.items[POTION]) == 5 and Inventory.plain_count(out, POTION) == 2, "an alchemy craft: 3 more, the 2 bought stay plain")
	var g: Array = Inventory.groups(out).filter(func(e): return str(e.uid) != "")
	check(g.size() == 1 and int(g[0].n) == 3 and Inventory.mods_of(out, g[0].rec) == ["Distillation"], "the 3 crafted carry their mods")
	var st := {"success": true, "item": STOCK, "name": "Gourmet Cooking Stock", "type": "Culinary", "mods": ["Use Every Last Drop", "Fish Stock"]}
	var o2 := Crafting.craft_result(rd, {"items": {}}, st)
	var sg: Array = Inventory.groups(o2)
	check(int(o2.items[STOCK]) == 1 and sg.size() == 1 and int(Inventory.uses_left(STOCK, sg[0].rec, 1)) == 12, "a stock is one pack of 10 servings, 12 with Use Every Last Drop")


# ---------------------------------------------------------------- selling (fault 4)

func selling() -> void:
	bag({POTION: 3}, {"clim": 100})
	out_of_fight()
	var r := inv({"act": "sell", "item": POTION, "uid": "", "n": 2})
	check(not r.ok and count(POTION) == 3, "fault 4: nothing is sold or paid until a price is typed")
	r = inv({"act": "sell", "item": POTION, "uid": "", "n": 2, "price": "250"})
	check(r.ok and count(POTION) == 1 and int(sheet().clim) == 350, "selling 2 for a typed 250 Clim")
	check(log_has("sold 2× Healing Potion for 250 Clim (standard"), "the log names the price and the standard price")
	bag({}, {"materials": {"Pine": 100}, "clim": 0})
	check(not inv({"act": "sell_material", "material": "Pine", "units": 50}).ok, "materials: nothing without a typed price (ruling 4)")
	check(inv({"act": "sell_material", "material": "Pine", "units": 50, "price": "20"}).ok and int(sheet().materials.Pine) == 50 and int(sheet().clim) == 20,
		"50 Pine sold for a typed 20")
	check(Inventory.material_reference("Junk", 40) == 10 and Inventory.material_reference("Pine", 40) == 20, "reference: 2 units a Clim, junk 4")


# ---------------------------------------------------------------- equip / worn

func equip_and_worn() -> void:
	bag({"cloak": 1, "armor--light-": 1})
	out_of_fight()
	check(inv({"act": "equip", "item": "cloak", "uid": ""}).ok and str(sheet().inventory.worn.cloak) == "cloak", "a cloak is worn (a slot his loadout can't hold)")
	check(inv({"act": "equip", "item": "armor--light-", "uid": ""}).ok and str(sheet().equipped.armor) == "armor--light-", "armor goes into the loadout")
	arm_fight()
	check(not inv({"act": "unequip", "item": "armor--light-", "uid": ""}).ok, "armor can't be changed in a fight")


# ---------------------------------------------------------------- the ground (out of a fight)

func drop_and_pick() -> void:
	bag({POTION: 2})
	me.sheet.crafted = [{"item": POTION, "name": "Healing Potion", "mods": ["Distillation"]}]
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))
	out_of_fight()
	check(inv({"act": "drop", "item": POTION, "uid": "c0", "n": 1}).ok and count(POTION) == 1 and ground().size() == 1, "out of a fight an item is put down on the table")
	save_and_load()
	check(ground().size() == 1 and (ground()[0].rec.mods as Array) == ["Distillation"], "the ground is saved with the table, with the crafted mods")
	var pal_id := int(pal.id)
	pal.cell = [40, 20]
	check(table.get("inv") != null and not table.inv.act(pal, {"act": "pick", "index": 0}, false).ok, "someone far away can't pick it up")
	check(inv({"act": "pick", "index": 0}).ok and count(POTION) == 2 and ground().is_empty(), "picked up again")
	var crafted_n := 0
	for e in Inventory.groups(sheet()):
		if Inventory.mods_of(sheet(), e.rec) == ["Distillation"]:
			crafted_n += int(e.n)
	check(crafted_n == 2 and Inventory.plain_count(sheet(), POTION) == 0, "and it is still a crafted one")


# ---------------------------------------------------------------- online

func joined_player() -> void:
	bag({POTION: 2}, {"clim": 0})
	out_of_fight()
	table.state.seats = {"key1": {"name": "Ann", "tokens": [ME]}}
	await table.remote_intent(0, "key1", {"what": "inv", "id": ME, "act": "sell", "item": POTION, "uid": "", "n": 1, "price": "60"})
	check(count(POTION) == 1 and int(sheet().clim) == 60, "a joined player's sell goes through the host")
	var told = load("res://tests/hands_told.gd").new(table)
	table.net = told
	await table.remote_intent(0, "key1", {"what": "inv", "id": ME, "act": "gm_add", "item": POTION, "n": 5})
	check(count(POTION) == 1 and told.said.size() == 1, "a player can't use the GM's add (and is told why)")
	await table.remote_intent(0, "key1", {"what": "inv", "id": FOE, "act": "drop", "item": POTION})
	check(count(POTION) == 1 and told.said.size() == 2, "nor touch another token")
	table.net = null
	told.free()
	table.state.seats = {}


# ---------------------------------------------------------------- saving

func saving() -> void:
	bag({POTION: 4, "fuel-cartridge-pack": 1, "small-shell": 3, "elemental-grease": 1, "backpack": 1, "minor-item": 1})
	out_of_fight()
	inv({"act": "element", "item": "elemental-grease", "uid": "", "element": "frost", "n": 1})
	inv({"act": "stow", "item": POTION, "uid": "", "where": "pack"})
	inv({"act": "note", "item": "minor-item", "uid": "", "note": "Rope, 50 ft"})
	var before: Dictionary = sheet()
	save_and_load()
	table.characters[ME] = Character.from_dict(me.sheet.duplicate(true))
	var after: Dictionary = sheet()
	var norm := func(v): return JSON.stringify(JSON.parse_string(JSON.stringify(v)))
	check(before.has("inventory") and norm.call(before.get("inventory")) == norm.call(after.get("inventory")) and norm.call(before.items) == norm.call(after.items),
		"every kind of record saves and loads unchanged")
	var c := Character.from_dict(JSON.parse_string(JSON.stringify(after)))
	check(Inventory.groups(c).any(func(e): return str(e.rec.get("note", "")) == "Rope, 50 ft"), "a note on a Minor Item")


# ---------------------------------------------------------------- printed sheet

func sheet_box() -> void:
	arm(SWORD)
	var b := CharacterBuilder.from_dict(me.sheet.creation, rd)
	var first := str(b.items.keys()[0]) if not b.items.is_empty() else SWORD
	var d := SheetPages.sheet_data(b, {"crafted": [{"item": first, "name": "x", "mods": ["Recurve"]}]})
	check((d.items as Array).any(func(r): return "—" in str(r[1])) and (d.items as Array).any(func(r): return str(r[1]).begins_with("Burden ")),
		"the printed Equipment box is grouped and has a burden line")
	check((d.items as Array).any(func(r): return "crafted: Recurve" in str(r[1])), "a crafted copy shows its mods on the printed sheet")


# ---------------------------------------------------------------- GM-run items, rest actions (fault 8)

func gm_run_use() -> void:
	bag({"torch": 2})
	me.ap = 4
	table.state.roll_log.clear()
	var r := inv({"act": "use", "item": "torch", "uid": ""}, false)
	check(r.ok and int(me.ap) == 4 - Inventory.activation_ap("torch") and count("torch") == 1, "a GM-run torch: its AP paid in a fight, one used up")
	check(log_has("GM resolves:"), "and the log hands it to the GM")
	var gm_items: Array = Inventory.kinds().keys().filter(func(k): return bool(Inventory.spec(str(k)).gm_run) and not Inventory.consumable(str(k)))
	check(not gm_items.is_empty(), "(there are GM-run items that are not used up)")


func rest_actions() -> void:
	bag({"shell-converter": 1, "culinary-kit": 1, STOCK: 1}, {"materials": {"Magical Fuel": 120, "Food": 400}})
	out_of_fight()
	var party: Array = table.gm._party()
	check(party.any(func(o): return int(o.id) == ME), "(set-up) I am in the party")
	table.gm.rest_plan = {}
	for o in party:
		table.gm.rest_plan[int(o.id)] = {"action": "none", "target": str(o.name), "food": "none"}
	table.gm.rest_plan[ME] = {"action": "make_shell", "target": str(me.name), "food": "none"}
	table.gm._do_rest()
	check(count("small-shell") == 1 and int(sheet().materials.get("Magical Fuel", 0)) == 120 - int(REST.get_script_constant_map().get("SHELL_FUEL", 50)), "fault 8: the kit's rest action makes a Small Shell from Magical Fuel")
	table.gm.rest_plan[ME] = {"action": "cook", "target": str(me.name), "food": "none"}
	table.gm._do_rest()
	check(count(STOCK) == 1 and Inventory.groups(sheet()).any(func(e): return str(e.item) == STOCK and Inventory.uses_left(STOCK, e.rec, int(e.n)) == 10 - party.size()),
		"fault 5: cooking for the party takes one serving each from the stock's 10, not one stock each")

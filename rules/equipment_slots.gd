extends RefCounted
## A missing or empty slot dictionary keeps the carried-equipment rules of older sheets.
## Four named slots, even if all are empty, mean the player chose a specific loadout.

const SLOTS := ["main", "off", "shield", "armor"]

static func two_hands(item: Dictionary) -> bool:
	var n := str(item.get("name", "")).to_lower()
	return "two-handed" in n and not "one-handed" in n

static func accepts(slot: String, item: Dictionary) -> bool:
	var id := str(item.get("itemId", ""))
	match slot:
		"armor":
			return CharacterBuilder.ARMOR.has(item.get("name", ""))
		"shield":
			return id in ["shield", "shield--great-"]
		"main", "off":
			return Combat.is_weapon(item) and (slot == "main" or not two_hands(item))
	return false

static func resolve(slots: Dictionary, owned: Dictionary, rd: RulesData) -> Dictionary:
	if slots.is_empty():
		return {}
	var out := {"main": "", "off": "", "shield": "", "armor": ""}
	var used := {}
	for slot in SLOTS:
		var id := str(slots.get(slot, ""))
		if id == "" or int(owned.get(id, 0)) <= int(used.get(id, 0)):
			continue
		var item := rd.find("items", "itemId", id)
		if not accepts(slot, item):
			continue
		if slot in ["off", "shield"] and two_hands(rd.find("items", "itemId", out.main)):
			continue
		if slot == "shield" and out.off != "":
			continue
		out[slot] = id
		used[id] = int(used.get(id, 0)) + 1
	return out
